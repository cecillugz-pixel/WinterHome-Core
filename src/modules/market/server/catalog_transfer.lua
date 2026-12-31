require "MewrenTrading/protocol"

YeseMarketServer = YeseMarketServer or {}
if YeseMarketServer.ManagedCatalogTransferLoaded then
    return
end
YeseMarketServer.ManagedCatalogTransferLoaded = true

-- The implementation only reads and writes this fixed file below cachedir/Lua.
-- Client commands never provide a path or catalog records.
local TEMPLATE_FILE = "ManagedCatalog.txt"

local FORMAT_NAME = "managed_catalog"
local FORMAT_VERSION = 4
local LEGACY_FORMAT_VERSION = 1
local LEGACY_HEADER = "FullType\tMarketChannel\tBasePrice\tDailyStock\tRecycleEnabled\tRecyclePrice"
local V2_HEADER = LEGACY_HEADER .. "\tAlwaysAvailable"
local V3_HEADER = V2_HEADER .. "\tPriceCurrency"
local HEADER = V3_HEADER .. "\tRotationGroups"
local MAX_BYTES = 2 * 1024 * 1024
local MAX_LINES = 20003
local MAX_LINE_LENGTH = 4096
local PREVIEW_TTL_MS = 120000
local MAX_PRICE = tonumber((YeseMarket.Const or {}).MAX_ADMIN_MARKET_PRICE) or 999999
local MAX_STOCK = tonumber((YeseMarket.Const or {}).MAX_MANAGED_DAILY_STOCK) or 100000
local S2C = ((YeseMarket and YeseMarket.Protocol) and YeseMarket.Protocol.S2C) or {}
local M = YeseMarket.ManagedCatalog
local previews = {}
local completedImports = {}
local tokenSequence = 0

local function nowMs()
    if getTimestampMs then
        local ok, value = pcall(getTimestampMs)
        value = ok and tonumber(value) or nil
        if value ~= nil then
            return math.floor(value)
        end
    end
    if os and os.time then
        local ok, value = pcall(os.time)
        value = ok and tonumber(value) or nil
        if value ~= nil then
            return math.floor(value * 1000)
        end
    end
    return math.floor((YeseMarketServer.CurrentDay and YeseMarketServer.CurrentDay() or 0) * 86400000)
end

local function fingerprintText(text)
    text = tostring(text or "")
    local hash = 5381
    for index = 1, string.len(text) do
        hash = (hash * 33 + string.byte(text, index)) % 4294967296
    end
    return string.format("%08x", hash)
end

local function linesFingerprint(lines)
    return fingerprintText(table.concat(lines or {}, "\n"))
end

local function splitTsv(line)
    line = tostring(line or "")
    local fields = {}
    local startAt = 1
    while true do
        local tabAt = string.find(line, "\t", startAt, true)
        if tabAt == nil then
            table.insert(fields, string.sub(line, startAt))
            break
        end
        table.insert(fields, string.sub(line, startAt, tabAt - 1))
        startAt = tabAt + 1
    end
    return fields
end

local function strictInteger(value, maximum)
    if type(value) ~= "string" or value == "" or string.match(value, "^%d+$") == nil then
        return nil
    end
    local number = tonumber(value)
    if number == nil or number < 1 or math.floor(number) ~= number then
        return nil
    end
    if maximum ~= nil and number > maximum then
        return nil
    end
    return number
end

local function readLines(path, missingKey)
    local WH_Storage = require "Core/WH_Storage"
    local opened, reader = pcall(function()
        return WH_Storage.openTextReader("market/tables/" .. tostring(path), path)
    end)
    if not opened or reader == nil then
        return nil, missingKey or "ManagedCatalogTransferFileMissing"
    end

    local lines = {}
    local bytes = 0
    local ok, errorKey = pcall(function()
        local line = reader:readLine()
        while line ~= nil do
            line = tostring(line)
            bytes = bytes + string.len(line) + 1
            if bytes > MAX_BYTES or #lines >= MAX_LINES or string.len(line) > MAX_LINE_LENGTH then
                error("ManagedCatalogTransferTooLarge")
            end
            table.insert(lines, line)
            line = reader:readLine()
        end
    end)
    if reader.close then
        pcall(function() reader:close() end)
    end
    if not ok then
        errorKey = tostring(errorKey or "")
        if string.find(errorKey, "ManagedCatalogTransferTooLarge", 1, true) then
            return nil, "ManagedCatalogTransferTooLarge"
        end
        return nil, "ManagedCatalogTransferReadFailed"
    end
    return lines, nil
end

local function writeLines(path, lines)
    local WH_Storage = require "Core/WH_Storage"
    local opened, writer = pcall(function()
        return WH_Storage.openTextWriter("market/tables/" .. tostring(path))
    end)
    if not opened or writer == nil then
        return false
    end
    local ok = pcall(function()
        for _, line in ipairs(lines or {}) do
            writer:write(tostring(line or "") .. "\r\n")
        end
    end)
    if writer.close then
        local closed = pcall(function() writer:close() end)
        ok = ok and closed
    end
    return ok
end

local function copyRecord(record)
    if M.IsExtraLifeServiceId(record.serviceId) then
        local serviceRecord = M.NormalizeExtraLifeServiceRecord(record.serviceId, record)
        return serviceRecord
    end
    if M.IsEmoteProductId(record.emoteId or record.fullType) then
        local emoteRecord = M.NormalizeEmoteRecord(record.emoteId or record.fullType, record)
        return emoteRecord
    end
    return {
        fullType = record.fullType,
        marketChannel = record.marketChannel,
        priceCurrency = record.priceCurrency,
        basePrice = record.basePrice,
        dailyStock = record.dailyStock,
        recycleEnabled = record.recycleEnabled == true,
        recyclePrice = record.recyclePrice,
        alwaysAvailable = record.alwaysAvailable == true,
    }
end

local function recordLine(record)
    if M.IsEmoteProductId(record.emoteId or record.fullType) then
        local emoteRecord = M.NormalizeEmoteRecord(record.emoteId or record.fullType, record)
        return table.concat({
            emoteRecord.fullType,
            emoteRecord.marketChannel or "none",
            emoteRecord.basePrice and tostring(emoteRecord.basePrice) or "",
            "",
            "false",
            "",
            "false",
            "mew",
            M.FormatRotationGroups(emoteRecord.rotationGroups),
        }, "\t")
    end
    if M.IsExtraLifeServiceId(record.serviceId) then
        local serviceRecord = M.NormalizeExtraLifeServiceRecord(record.serviceId, record)
        return table.concat({
            serviceRecord.serviceId,
            serviceRecord.marketChannel or "none",
            serviceRecord.basePrice and tostring(serviceRecord.basePrice) or "",
            "",
            "false",
            "",
            "false",
            serviceRecord.priceCurrency or "mew",
            "",
        }, "\t")
    end
    local channel = record.marketChannel or "none"
    local basePrice = record.basePrice ~= nil and tostring(record.basePrice) or ""
    local dailyStock = record.marketChannel and tostring(record.dailyStock) or ""
    local recycleEnabled = record.recycleEnabled == true and "true" or "false"
    local recyclePrice = record.recycleEnabled == true and tostring(record.recyclePrice) or ""
    return table.concat({
        tostring(record.fullType or ""),
        channel,
        basePrice,
        dailyStock,
        recycleEnabled,
        recyclePrice,
        record.alwaysAvailable == true and "true" or "false",
        record.priceCurrency or M.ChannelCurrency(record.marketChannel),
        "",
    }, "\t")
end

local function canonicalLines(generation, records, scope)
    local sorted = {}
    for _, record in ipairs(records or {}) do
        table.insert(sorted, copyRecord(record))
    end
    YeseMarketServer.SortRowsByTextKey(sorted, function(record)
        local isService = M.IsExtraLifeServiceId(record and record.serviceId)
        local identity = isService and record.serviceId or (record and record.fullType)
        return (isService and "0\t" or "1\t") .. tostring(identity or "")
    end)
    local lines = {
        FORMAT_NAME .. "\t" .. tostring(FORMAT_VERSION),
        "Generation\t" .. tostring(math.max(1, math.floor(tonumber(generation) or 1))),
        "Scope\t" .. tostring(scope or "all"),
        HEADER,
    }
    for _, record in ipairs(sorted) do
        table.insert(lines, recordLine(record))
    end
    return lines
end

local function parseCatalog(lines)
    if type(lines) ~= "table" or #lines < 3 then return nil,nil,nil,"ManagedCatalogTransferInvalidFormat" end
    local format = splitTsv(lines[1])
    local version = strictInteger(format[2])
    if format[1] ~= FORMAT_NAME or #format ~= 2 then return nil,nil,nil,"ManagedCatalogTransferInvalidFormat" end
    if version ~= 1 and version ~= 2 and version ~= 3 and version ~= FORMAT_VERSION then return nil,nil,nil,"ManagedCatalogTransferUnsupportedVersion" end
    local gen = splitTsv(lines[2])
    local generation = gen[1] == "Generation" and #gen == 2 and strictInteger(gen[2]) or nil
    if not generation then return nil,nil,nil,"ManagedCatalogTransferInvalidFormat" end
    local scope,headerLine = "all",3
    if version >= 3 then
        local fields = splitTsv(lines[3])
        scope = fields[2]
        if #fields ~= 2 or fields[1] ~= "Scope" or (scope ~= "all" and scope ~= "goods" and scope ~= "mew" and scope ~= "none") then
            return nil,nil,nil,"ManagedCatalogTransferInvalidFormat"
        end
        headerLine=4
    end
    local expected = version==1 and LEGACY_HEADER or (version==2 and V2_HEADER or (version==3 and V3_HEADER or HEADER))
    if lines[headerLine] ~= expected then return nil,nil,nil,"ManagedCatalogTransferInvalidFormat" end
    local records,seen,pruned = {},{},0
    local counts={goods=0,mew=0,none=0,services=0}
    local expectedFields = version==1 and 6 or (version==2 and 7 or (version==3 and 8 or 9))
    for i=headerLine+1,#lines do
        local f=splitTsv(lines[i])
        if #f ~= expectedFields then return nil,nil,nil,"ManagedCatalogTransferInvalidFormat" end
        local id=f[1]
        if id=="" or #id>128 or id:match("^%s*(.-)%s*$")~=id then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
        if seen[id] then return nil,nil,nil,"ManagedCatalogTransferDuplicateFullType" end
        seen[id]=true
        local oldChannel=f[2]
        local channel=M.CanonicalChannel(oldChannel)
        if channel~=nil and not M.IsMarketChannel(channel) then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
        if version<3 and channel=="mew" then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
        local currency=version>=3 and f[8] or "coins"
        if currency~="coins" and currency~="mew" then return nil,nil,nil,"ManagedCatalogInvalidCurrency" end
        local price=f[3]~="" and strictInteger(f[3],MAX_PRICE) or nil
        if f[3]~="" and not price then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
        local always=false
        if version>=2 then
            if f[7]~="true" and f[7]~="false" then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
            always=f[7]=="true"
        end
        local rawRotationGroups = version>=4 and f[9] or nil
        local record,why
        if M.IsExtraLifeServiceId(id) then
            if f[4]~="" or f[5]~="false" or f[6]~="" or always or (version>=4 and f[9]~="") then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
            if version<3 then
                if oldChannel~="black" or not price then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
                channel=nil -- legacy Winter price retained as an unlisted draft
            end
            record,why=M.NormalizeExtraLifeServiceRecord(id,{marketChannel=channel,basePrice=price,priceCurrency=currency})
            counts.services=counts.services+1
        elseif M.IsEmoteProductId(id) then
            if f[4]~="" or f[5]~="false" or f[6]~="" then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
            record,why=M.NormalizeEmoteRecord(id,{
                marketChannel=channel,
                basePrice=price,
                priceCurrency="mew",
                rotationGroups=rawRotationGroups,
            })
        else
            if version>=4 and f[9]~="" then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
            local stock=f[4]~="" and strictInteger(f[4],MAX_STOCK) or nil
            if (channel~=nil and (not price or not stock)) or (channel==nil and f[4]~="") then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
            if f[5]~="true" and f[5]~="false" then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
            local recycle=f[5]=="true"
            local recyclePrice=f[6]~="" and strictInteger(f[6],MAX_PRICE) or nil
            if (recycle and not recyclePrice) or (not recycle and f[6]~="") then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
            local resolved,script
            resolved,script=YeseMarketServer.ResolveManagedCatalogItem(id)
            if resolved~=id or script==nil then pruned=pruned+1 else
                record,why=YeseMarketServer.NormalizeManagedCatalogRecord(id,{marketChannel=channel,priceCurrency=currency,
                    basePrice=price,dailyStock=stock,recycleEnabled=recycle,recyclePrice=recyclePrice,alwaysAvailable=always},script)
                if not record and not why then why="ManagedCatalogNoEnabledPurpose" end
            end
        end
        if why then return nil,nil,nil,why end
        if record then
            local rowChannel=record.marketChannel or "none"
            if scope~="all" and rowChannel~=scope then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
            counts[rowChannel]=counts[rowChannel]+1
            records[#records+1]=record
        elseif M.IsExtraLifeServiceId(id) then return nil,nil,nil,"ManagedCatalogTransferInvalidValue" end
    end
    if #records==0 and scope=="all" then return nil,nil,nil,"ManagedCatalogInvalidItem" end
    return records,generation,pruned,nil,scope,counts
end

local function currentRecords()
    local records = {}
    local seen = {}
    local data = YeseMarketServer.ManagedCatalogData()
    local resolver = YeseMarketServer.ManagedCatalogRecordForTransfer or YeseMarketServer.ManagedCatalogRecord
    for fullType, _ in pairs(data.items) do
        local record = resolver(fullType)
        if record ~= nil then
            seen[fullType] = true
            table.insert(records, record)
        end
    end
    -- Low-frequency admin export: include all 297 static-default emotes with their effective config.
    local allEmotes = M.AllPaidEmoteIds and M.AllPaidEmoteIds() or {}
    for i = 1, #allEmotes do
        local emoteId = allEmotes[i]
        if not seen[emoteId] then
            local record = resolver(emoteId)
            if record ~= nil then
                seen[emoteId] = true
                table.insert(records, record)
            end
        end
    end
    return records
end

local function catalogFingerprint()
    local data = YeseMarketServer.ManagedCatalogData()
    local parts = {}
    for fullType, raw in pairs(data.items) do
        raw = type(raw) == "table" and raw or {}
        table.insert(parts, table.concat({
            tostring(fullType),
            tostring(raw.marketChannel or ""),
            tostring(raw.basePrice or ""),
            tostring(raw.priceCurrency or ""),
            tostring(raw.dailyStock or ""),
            tostring(raw.recycleEnabled == true),
            tostring(raw.recyclePrice or ""),
            tostring(raw.alwaysAvailable == true),
            M.FormatRotationGroups(raw.rotationGroups),
        }, "\t"))
    end
    YeseMarketServer.SortRowsByTextKey(parts, function(part)
        return part
    end)
    return fingerprintText(table.concat(parts, "\n"))
end

local function playerIdentity(player)
    if YeseMarketServer.PlayerKey then
        return tostring(YeseMarketServer.PlayerKey(player) or "")
    end
    return tostring(player or "")
end

local PLAYER_ERROR_KEYS = {
    ManagedCatalogTransferInvalidFormat = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogTransferDuplicateFullType = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogTransferInvalidValue = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogTransferTooLarge = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogTransferReadFailed = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogTransferFileMissing = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogTransferUnavailable = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogInvalidItem = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogInvalidChannel = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogInvalidBasePrice = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogInvalidRotationGroups = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogInvalidDailyStock = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogInvalidRecyclePrice = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogRecyclePriceTooHigh = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogRecycleConflict = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogNoEnabledPurpose = "CatalogAdmin_ImportFailedFormat",
    ManagedCatalogTransferUnsupportedVersion = "CatalogAdmin_ImportFailedVersion",
    AdminOnly = "CatalogAdmin_ImportFailedPermission",
    ManagedCatalogTransferPreviewExpired = "CatalogAdmin_ImportFailedStateChanged",
    ManagedCatalogTransferCatalogChanged = "CatalogAdmin_ImportFailedStateChanged",
    ManagedCatalogTransferWriteFailed = "CatalogAdmin_ImportFailedWrite",
    ManagedCatalogTransferCommitFailed = "CatalogAdmin_ImportFailedWrite",
}

local function playerErrorKey(errorKey)
    return PLAYER_ERROR_KEYS[errorKey] or "CatalogAdmin_ImportFailedWrite"
end

local function transferRequest(args)
    args = YeseMarketServer.CommandArgs(args)
    local requestId = args.transferRequestId
    if type(requestId) ~= "string" or requestId == "" or string.len(requestId) > 64 then
        return args, nil
    end
    return args, requestId
end

local function sendResult(player, operation, ok, errorKey, previewToken, expiresAt, transferRequestId, prunedCount)
    local payload = {
        operation = operation,
        ok = ok == true,
        transferRequestId = transferRequestId or "",
    }
    if not ok then
        payload.errorKey = playerErrorKey(errorKey)
    else
        -- 服务端剪掉的本服无脚本商品行数：管理员必须能看到哪些行没进目录
        payload.prunedCount = math.max(0, math.floor(tonumber(prunedCount) or 0))
        if operation == "preview" then
            payload.previewToken = previewToken
            payload.expiresAt = expiresAt
            local preview=previews[playerIdentity(player)]
            payload.scope=preview and preview.scope or "all"
            payload.counts=preview and preview.counts or nil
        end
    end
    YeseMarketServer.SendToPlayer(
        player,
        S2C.ManagedCatalogTransferResult or "ManagedCatalogTransferResult",
        payload
    )
    YeseMarketServer.StateSentInCommand = true
end

local function requireAdmin(player, operation, transferRequestId)
    if YeseMarketServer.RequireCatalogAdmin(player) then
        return true
    end
    sendResult(player, operation, false, "AdminOnly", nil, nil, transferRequestId)
    return false
end

local function nextGeneration()
    local candidate = math.floor(nowMs())
    if candidate < 1 then
        candidate = math.floor(YeseMarketServer.ManagedCatalogData().catalogVersion or 0) + 1
    end
    return math.max(1, candidate)
end

local function newPreviewToken(identity, generation, templateFingerprint, catalogVersion, currentFingerprint)
    tokenSequence = tokenSequence + 1
    return fingerprintText(table.concat({
        identity,
        tostring(generation),
        templateFingerprint,
        tostring(catalogVersion),
        currentFingerprint,
        tostring(nowMs()),
        tostring(tokenSequence),
    }, "|")) .. "-" .. tostring(tokenSequence)
end

local function replaceCatalog(records, catalogVersion, scope)
    if not YeseMarketServer.ReplaceManagedCatalogFromTransfer then
        return false
    end
    local called, replaced = pcall(function()
        return YeseMarketServer.ReplaceManagedCatalogFromTransfer(records, catalogVersion, scope)
    end)
    return called and replaced == true
end

function YeseMarketServer.RecoverManagedCatalogTransfer(player)
    return false, nil
end

function YeseMarketServer.ExportManagedCatalog(player, args)
    local requestArgs, transferRequestId = transferRequest(args)
    args = requestArgs
    if transferRequestId == nil then
        sendResult(player, "export", false, "ManagedCatalogTransferInvalidFormat", nil, nil, "")
        return
    end
    if not requireAdmin(player, "export", transferRequestId) then
        return
    end
    local scope=tostring(args.scope or "all")
    if scope~="all" and scope~="goods" and scope~="mew" and scope~="none" then
        sendResult(player,"export",false,"ManagedCatalogTransferInvalidFormat",nil,nil,transferRequestId);return
    end
    local records={}
    for _,record in ipairs(currentRecords()) do
        if scope=="all" or tostring(record.marketChannel or "none")==scope then records[#records+1]=record end
    end
    local lines = canonicalLines(nextGeneration(), records, scope)
    if not writeLines(TEMPLATE_FILE, lines) then
        sendResult(player, "export", false, "ManagedCatalogTransferWriteFailed", nil, nil, transferRequestId)
        return
    end
    sendResult(player, "export", true, nil, nil, nil, transferRequestId)
end

function YeseMarketServer.PreviewManagedCatalogImport(player, args)
    local requestArgs, transferRequestId = transferRequest(args)
    args = requestArgs
    if transferRequestId == nil then
        sendResult(player, "preview", false, "ManagedCatalogTransferInvalidFormat", nil, nil, "")
        return
    end
    if not requireAdmin(player, "preview", transferRequestId) then
        return
    end
    local lines, readError = readLines(TEMPLATE_FILE, "ManagedCatalogTransferFileMissing")
    if lines == nil then
        sendResult(player, "preview", false, readError, nil, nil, transferRequestId)
        return
    end
    local records, generation, prunedCount, parseError, scope, counts = parseCatalog(lines)
    if records == nil then
        sendResult(player, "preview", false, parseError, nil, nil, transferRequestId)
        return
    end
    local identity = playerIdentity(player)
    local data = YeseMarketServer.ManagedCatalogData()
    local currentFingerprint = catalogFingerprint()
    local templateFingerprint = linesFingerprint(lines)
    local expiresAt = nowMs() + PREVIEW_TTL_MS
    local token = newPreviewToken(
        identity,
        generation,
        templateFingerprint,
        data.catalogVersion,
        currentFingerprint
    )
    previews[identity] = {
        token = token,
        generation = generation,
        templateFingerprint = templateFingerprint,
        catalogFingerprint = currentFingerprint,
        expiresAt = expiresAt,
        scope = scope,
        counts = counts,
    }
    sendResult(player, "preview", true, nil, token, expiresAt, transferRequestId, prunedCount)
end

function YeseMarketServer.ConfirmManagedCatalogImport(player, args)
    local requestArgs, transferRequestId = transferRequest(args)
    args = requestArgs
    if transferRequestId == nil then
        sendResult(player, "import", false, "ManagedCatalogTransferInvalidFormat", nil, nil, "")
        return
    end
    if not requireAdmin(player, "import", transferRequestId) then
        return
    end
    local identity = playerIdentity(player)
    local submittedToken = type(args.previewToken) == "string" and args.previewToken or ""
    local completed = completedImports[identity]
    if type(completed) == "table" and nowMs() > (tonumber(completed.expiresAt) or 0) then
        completedImports[identity] = nil
        completed = nil
    end
    if type(completed) == "table" and submittedToken ~= "" and submittedToken == completed.token then
        sendResult(player, "import", true, nil, nil, nil, transferRequestId, completed.prunedCount)
        return
    end
    local preview = previews[identity]
    if type(preview) ~= "table" or submittedToken == "" or submittedToken ~= preview.token then
        sendResult(player, "import", false, "ManagedCatalogTransferPreviewExpired", nil, nil, transferRequestId)
        return
    end
    previews[identity] = nil
    if nowMs() > preview.expiresAt then
        sendResult(player, "import", false, "ManagedCatalogTransferPreviewExpired", nil, nil, transferRequestId)
        return
    end
    if catalogFingerprint() ~= preview.catalogFingerprint then
        sendResult(player, "import", false, "ManagedCatalogTransferCatalogChanged", nil, nil, transferRequestId)
        return
    end

    local lines, readError = readLines(TEMPLATE_FILE, "ManagedCatalogTransferFileMissing")
    if lines == nil then
        sendResult(player, "import", false, readError, nil, nil, transferRequestId)
        return
    end
    if linesFingerprint(lines) ~= preview.templateFingerprint then
        sendResult(player, "import", false, "ManagedCatalogTransferPreviewExpired", nil, nil, transferRequestId)
        return
    end
    local records, generation, prunedCount, parseError, scope, counts = parseCatalog(lines)
    if records == nil then
        sendResult(player, "import", false, parseError, nil, nil, transferRequestId)
        return
    end
    if generation ~= preview.generation then
        sendResult(player, "import", false, "ManagedCatalogTransferPreviewExpired", nil, nil, transferRequestId)
        return
    end

    local canonical = canonicalLines(generation, records, scope)
    if scope ~= "all" then
        -- A scoped file replaces only that market and preserves other channels.
        local incoming={}
        for _,record in ipairs(records) do incoming[record.serviceId or record.fullType]=true end
        for _,record in ipairs(currentRecords()) do
            if tostring(record.marketChannel or "none")~=scope and not incoming[record.serviceId or record.fullType] then
                records[#records+1]=record
            end
        end
    end
    if not writeLines(TEMPLATE_FILE, canonical) then
        sendResult(player, "import", false, "ManagedCatalogTransferWriteFailed", nil, nil, transferRequestId)
        return
    end
    local currentVersion = math.max(0, math.floor(tonumber(
        YeseMarketServer.ManagedCatalogData().catalogVersion
    ) or 0))
    if not replaceCatalog(records, currentVersion + 1, scope) then
        writeLines(TEMPLATE_FILE, lines)
        sendResult(player, "import", false, "ManagedCatalogTransferCommitFailed", nil, nil, transferRequestId)
        return
    end
    if YeseMarketServer.PublishManagedCatalogTransfer then
        YeseMarketServer.PublishManagedCatalogTransfer(player)
    end
    completedImports[identity] = {
        token = submittedToken,
        expiresAt = preview.expiresAt,
        prunedCount = prunedCount,
    }
    sendResult(player, "import", true, nil, nil, nil, transferRequestId, prunedCount)
end
