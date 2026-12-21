require "MewrenTrading/protocol"

YeseMarketServer = YeseMarketServer or {}
if YeseMarketServer.AnimalCatalogTransferLoaded then
    return
end
YeseMarketServer.AnimalCatalogTransferLoaded = true

local TEMPLATE_FILE = "AnimalCatalog.txt"
local FORMAT_NAME = "animal_catalog"
local FORMAT_VERSION = 1
local HEADER = "id\tspecies\tname\tage\tsex\tanimalType\tbreed\tbasePrice\tenabled"
local MAX_BYTES = 256 * 1024
local MAX_LINES = 64
local MAX_LINE_LENGTH = 2048
local PREVIEW_TTL_MS = 120000
local S2C = ((YeseMarket and YeseMarket.Protocol) and YeseMarket.Protocol.S2C) or {}
local previews = {}
local usedTokens = {}
local tokenSequence = 0

local function canonicalAnimals()
    if YeseMarketServer.AnimalCatalogCanonicalRows then
        return YeseMarketServer.AnimalCatalogCanonicalRows()
    end
    return {}
end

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
    local fields = {}
    local startAt = 1
    line = tostring(line or "")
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

local function readLines()
    local WH_Storage = require "Core/WH_Storage"
    local opened, reader = pcall(function()
        return WH_Storage.openTextReader("market/tables/" .. TEMPLATE_FILE, TEMPLATE_FILE)
    end)
    if not opened or reader == nil then
        return nil, "AnimalCatalogTransferFileMissing"
    end
    local lines = {}
    local bytes = 0
    local ok, errorKey = pcall(function()
        local line = reader:readLine()
        while line ~= nil do
            line = tostring(line)
            bytes = bytes + string.len(line) + 1
            if bytes > MAX_BYTES or #lines >= MAX_LINES or string.len(line) > MAX_LINE_LENGTH then
                error("AnimalCatalogTransferTooLarge")
            end
            table.insert(lines, line)
            line = reader:readLine()
        end
    end)
    if reader.close then
        pcall(function() reader:close() end)
    end
    if not ok then
        if string.find(tostring(errorKey or ""), "AnimalCatalogTransferTooLarge", 1, true) then
            return nil, "AnimalCatalogTransferTooLarge"
        end
        return nil, "AnimalCatalogTransferReadFailed"
    end
    return lines, nil
end

local function writeLines(lines)
    local WH_Storage = require "Core/WH_Storage"
    local opened, writer = pcall(function()
        return WH_Storage.openTextWriter("market/tables/" .. TEMPLATE_FILE)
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
        ok = pcall(function() writer:close() end) and ok
    end
    return ok
end

local function strictPrice(value)
    if type(value) ~= "string" or string.match(value, "^%d+$") == nil then
        return nil
    end
    return YeseMarketServer.ValidAnimalCatalogPrice(tonumber(value))
end

local function strictBoolean(value)
    if value == "true" then
        return true
    end
    if value == "false" then
        return false
    end
    return nil
end

local function recordLine(record)
    return table.concat({
        record.id,
        record.species,
        record.name,
        record.age,
        record.sex,
        record.animalType,
        record.breed,
        tostring(record.basePrice),
        record.enabled == true and "true" or "false",
    }, "\t")
end

local function currentRecords()
    local records = {}
    for _, seed in ipairs(canonicalAnimals()) do
        local record = YeseMarketServer.AnimalCatalogRecord(seed.id)
        if record ~= nil then
            table.insert(records, record)
        end
    end
    table.sort(records, function(left, right)
        return left.id < right.id
    end)
    return records
end

local function canonicalLines(catalogVersion, records)
    local sorted = {}
    for _, record in ipairs(records or {}) do
        table.insert(sorted, record)
    end
    table.sort(sorted, function(left, right)
        return tostring(left.id or "") < tostring(right.id or "")
    end)
    local lines = {
        FORMAT_NAME .. "\t" .. tostring(FORMAT_VERSION),
        "CatalogVersion\t" .. tostring(math.max(1, math.floor(tonumber(catalogVersion) or 1))),
        HEADER,
    }
    for _, record in ipairs(sorted) do
        table.insert(lines, recordLine(record))
    end
    return lines
end

local function seedMap()
    local byId = {}
    for _, seed in ipairs(canonicalAnimals()) do
        byId[seed.id] = seed
    end
    return byId
end

local function parseCatalog(lines)
    local expectedCount = #canonicalAnimals()
    if type(lines) ~= "table" or #lines ~= expectedCount + 3 then
        return nil, nil, "AnimalCatalogTransferInvalidFormat"
    end
    local format = splitTsv(lines[1])
    local version = splitTsv(lines[2])
    if #format ~= 2 or format[1] ~= FORMAT_NAME then
        return nil, nil, "AnimalCatalogTransferInvalidFormat"
    end
    if tonumber(format[2]) ~= FORMAT_VERSION then
        return nil, nil, "AnimalCatalogTransferUnsupportedVersion"
    end
    if #version ~= 2 or version[1] ~= "CatalogVersion" or string.match(version[2], "^%d+$") == nil then
        return nil, nil, "AnimalCatalogTransferInvalidFormat"
    end
    local catalogVersion = tonumber(version[2])
    if catalogVersion == nil or catalogVersion < 1 or lines[3] ~= HEADER then
        return nil, nil, "AnimalCatalogTransferInvalidFormat"
    end

    local canonical = seedMap()
    local records = {}
    local count = 0
    for lineIndex = 4, #lines do
        local fields = splitTsv(lines[lineIndex])
        if #fields ~= 9 then
            return nil, nil, "AnimalCatalogTransferInvalidFormat"
        end
        local id = fields[1]
        local seed = canonical[id]
        if seed == nil then
            return nil, nil, "AnimalCatalogTransferUnknownId"
        end
        if records[id] ~= nil then
            return nil, nil, "AnimalCatalogTransferDuplicateId"
        end
        if fields[2] ~= seed.species or fields[3] ~= seed.name or fields[4] ~= seed.age
                or fields[5] ~= seed.sex or fields[6] ~= seed.animalType or fields[7] ~= seed.breed then
            return nil, nil, "AnimalCatalogTransferIdentityChanged"
        end
        local price = strictPrice(fields[8])
        local enabled = strictBoolean(fields[9])
        if price == nil or enabled == nil then
            return nil, nil, "AnimalCatalogTransferInvalidValue"
        end
        records[id] = { basePrice = price, enabled = enabled }
        count = count + 1
    end
    if count ~= expectedCount then
        return nil, nil, "AnimalCatalogTransferMissingId"
    end
    return records, catalogVersion, nil
end

local function catalogFingerprint()
    return linesFingerprint(canonicalLines(
        YeseMarketServer.AnimalCatalogData().catalogVersion,
        currentRecords()
    ))
end

local function playerIdentity(player)
    return tostring(YeseMarketServer.PlayerKey and YeseMarketServer.PlayerKey(player) or player or "")
end

local ERROR_KEYS = {
    AnimalCatalogTransferUnsupportedVersion = "AnimalCatalog_ImportFailedVersion",
    AdminOnly = "AnimalCatalog_ImportFailedPermission",
    AnimalCatalogTransferPreviewExpired = "AnimalCatalog_ImportFailedStateChanged",
    AnimalCatalogTransferCatalogChanged = "AnimalCatalog_ImportFailedStateChanged",
    AnimalCatalogTransferWriteFailed = "AnimalCatalog_ImportFailedWrite",
    AnimalCatalogTransferCommitFailed = "AnimalCatalog_ImportFailedWrite",
}

local function playerErrorKey(errorKey)
    return ERROR_KEYS[errorKey] or "AnimalCatalog_ImportFailedFormat"
end

local function transferRequest(args)
    args = YeseMarketServer.CommandArgs(args)
    local requestId = args.transferRequestId
    if type(requestId) ~= "string" or requestId == "" or string.len(requestId) > 64 then
        return args, nil
    end
    return args, requestId
end

local function sendResult(player, operation, ok, errorKey, previewToken, expiresAt, requestId)
    local payload = {
        operation = operation,
        ok = ok == true,
        transferRequestId = requestId or "",
    }
    if ok ~= true then
        payload.errorKey = playerErrorKey(errorKey)
    elseif operation == "preview" then
        payload.previewToken = previewToken
        payload.expiresAt = expiresAt
    end
    YeseMarketServer.SendToPlayer(player, S2C.AnimalCatalogTransferResult or "AnimalCatalogTransferResult", payload)
    YeseMarketServer.StateSentInCommand = true
end

local function requireAdmin(player, operation, requestId)
    if YeseMarketServer.RequireAnimalCatalogAdmin(player) then
        return true
    end
    sendResult(player, operation, false, "AdminOnly", nil, nil, requestId)
    return false
end

local function newToken(identity, fileFingerprint, currentFingerprint, catalogVersion)
    tokenSequence = tokenSequence + 1
    local randomPart = 0
    if ZombRand then
        randomPart = ZombRand(2147483647)
    else
        randomPart = math.random(1, 2147483646)
    end
    return fingerprintText(table.concat({
        identity,
        fileFingerprint,
        currentFingerprint,
        tostring(catalogVersion),
        tostring(nowMs()),
        tostring(randomPart),
        tostring(tokenSequence),
    }, "|")) .. "-" .. tostring(randomPart) .. "-" .. tostring(tokenSequence)
end

function YeseMarketServer.RecoverAnimalCatalogTransfer(player)
    return false, nil
end

function YeseMarketServer.ExportAnimalCatalog(player, args)
    local _, requestId = transferRequest(args)
    if requestId == nil then
        sendResult(player, "export", false, "AnimalCatalogTransferInvalidFormat", nil, nil, "")
        return
    end
    if not requireAdmin(player, "export", requestId) then
        return
    end
    local previousLines = readLines()
    local data = YeseMarketServer.AnimalCatalogData()
    if not writeLines(canonicalLines(data.catalogVersion, currentRecords())) then
        if previousLines ~= nil then
            writeLines(previousLines)
        end
        sendResult(player, "export", false, "AnimalCatalogTransferWriteFailed", nil, nil, requestId)
        return
    end
    sendResult(player, "export", true, nil, nil, nil, requestId)
end

function YeseMarketServer.PreviewAnimalCatalogImport(player, args)
    local _, requestId = transferRequest(args)
    if requestId == nil then
        sendResult(player, "preview", false, "AnimalCatalogTransferInvalidFormat", nil, nil, "")
        return
    end
    if not requireAdmin(player, "preview", requestId) then
        return
    end
    local lines, readError = readLines()
    if lines == nil then
        sendResult(player, "preview", false, readError, nil, nil, requestId)
        return
    end
    local records, fileVersion, parseError = parseCatalog(lines)
    if records == nil then
        sendResult(player, "preview", false, parseError, nil, nil, requestId)
        return
    end
    local identity = playerIdentity(player)
    local fileFingerprint = linesFingerprint(lines)
    local currentFingerprint = catalogFingerprint()
    local expiresAt = nowMs() + PREVIEW_TTL_MS
    local token = newToken(identity, fileFingerprint, currentFingerprint, fileVersion)
    previews[identity] = {
        token = token,
        fileFingerprint = fileFingerprint,
        catalogFingerprint = currentFingerprint,
        catalogVersion = YeseMarketServer.AnimalCatalogData().catalogVersion,
        expiresAt = expiresAt,
    }
    sendResult(player, "preview", true, nil, token, expiresAt, requestId)
end

function YeseMarketServer.ConfirmAnimalCatalogImport(player, args)
    local requestArgs, requestId = transferRequest(args)
    if requestId == nil then
        sendResult(player, "import", false, "AnimalCatalogTransferInvalidFormat", nil, nil, "")
        return
    end
    if not requireAdmin(player, "import", requestId) then
        return
    end
    local identity = playerIdentity(player)
    local token = type(requestArgs.previewToken) == "string" and requestArgs.previewToken or ""
    local preview = previews[identity]
    previews[identity] = nil
    local currentTime = nowMs()
    for usedToken, expiresAt in pairs(usedTokens) do
        if currentTime > (tonumber(expiresAt) or 0) then
            usedTokens[usedToken] = nil
        end
    end
    if token == "" or usedTokens[token] ~= nil or type(preview) ~= "table" or token ~= preview.token
            or nowMs() > preview.expiresAt then
        sendResult(player, "import", false, "AnimalCatalogTransferPreviewExpired", nil, nil, requestId)
        return
    end
    usedTokens[token] = preview.expiresAt
    local data = YeseMarketServer.AnimalCatalogData()
    if data.catalogVersion ~= preview.catalogVersion or catalogFingerprint() ~= preview.catalogFingerprint then
        sendResult(player, "import", false, "AnimalCatalogTransferCatalogChanged", nil, nil, requestId)
        return
    end
    local lines, readError = readLines()
    if lines == nil then
        sendResult(player, "import", false, readError, nil, nil, requestId)
        return
    end
    if linesFingerprint(lines) ~= preview.fileFingerprint then
        sendResult(player, "import", false, "AnimalCatalogTransferPreviewExpired", nil, nil, requestId)
        return
    end
    local records, _, parseError = parseCatalog(lines)
    if records == nil then
        sendResult(player, "import", false, parseError, nil, nil, requestId)
        return
    end

    local oldRecords = {}
    for _, record in ipairs(currentRecords()) do
        oldRecords[record.id] = { basePrice = record.basePrice, enabled = record.enabled }
    end
    local oldVersion = data.catalogVersion
    local oldCanonical = canonicalLines(oldVersion, currentRecords())
    local canonical = canonicalLines(oldVersion + 1, (function()
        local list = {}
        for _, seed in ipairs(canonicalAnimals()) do
            local raw = records[seed.id]
            table.insert(list, {
                id = seed.id, species = seed.species, name = seed.name, age = seed.age,
                sex = seed.sex, animalType = seed.animalType, breed = seed.breed,
                basePrice = raw.basePrice, enabled = raw.enabled,
            })
        end
        return list
    end)())
    if not writeLines(canonical) then
        writeLines(lines)
        sendResult(player, "import", false, "AnimalCatalogTransferWriteFailed", nil, nil, requestId)
        return
    end
    local replaced = YeseMarketServer.ReplaceAnimalCatalogFromTransfer(records, oldVersion + 1)
    local published = replaced and YeseMarketServer.PublishAnimalCatalogTransfer(player)
    if not replaced or not published then
        YeseMarketServer.ReplaceAnimalCatalogFromTransfer(oldRecords, oldVersion)
        YeseMarketServer.PublishAnimalCatalogTransfer(player)
        writeLines(oldCanonical)
        sendResult(player, "import", false, "AnimalCatalogTransferCommitFailed", nil, nil, requestId)
        return
    end
    sendResult(player, "import", true, nil, nil, nil, requestId)
end
