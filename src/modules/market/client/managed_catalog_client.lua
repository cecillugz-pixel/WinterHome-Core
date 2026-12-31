require "MewrenTrading/catalog"
require "MewrenTrading/managed_catalog"
require "MewrenTrading/client_api"

YeseMarket = YeseMarket or {}
if YeseMarket.ManagedCatalogClientLoaded then
    return
end
YeseMarket.ManagedCatalogClientLoaded = true

YeseMarket.ManagedCatalogClient = YeseMarket.ManagedCatalogClient or {}
local Client = YeseMarket.ManagedCatalogClient
local ManagedCatalog = YeseMarket.ManagedCatalog
local hasPinyin, toPinyin = pcall(require, "pinyin")
local Protocol = YeseMarket.Protocol or { C2S = {}, S2C = {} }
local C2S = Protocol.C2S or {}
local S2C = Protocol.S2C or {}
local TRANSFER_COMMANDS = {
    export = C2S.ExportManagedCatalog or "ExportManagedCatalog",
    preview = C2S.PreviewManagedCatalogImport or "PreviewManagedCatalogImport",
    confirm = C2S.ConfirmManagedCatalogImport or "ConfirmManagedCatalogImport",
    result = S2C.ManagedCatalogTransferResult or "ManagedCatalogTransferResult",
}
local TRANSFER_TIMEOUT_MS = 15000

Client.scanState = Client.scanState or "idle"
Client.stagingRows = nil
Client.stagingByFullType = nil
Client.readyRows = Client.readyRows
Client.readyByFullType = Client.readyByFullType
Client.generation = tonumber(Client.generation) or 0
Client.rowsVersion = tonumber(Client.rowsVersion) or 0
Client.mutationVersion = tonumber(Client.mutationVersion) or 0
Client.resultVersion = tonumber(Client.resultVersion) or 0
Client.sourceTotal = tonumber(Client.sourceTotal) or 0
Client.viewerTotal = tonumber(Client.viewerTotal) or 0
Client.transferVersion = tonumber(Client.transferVersion) or 0
Client.transferPhase = Client.transferPhase or "idle"
Client.transferPending = Client.transferPending == true
Client.transferOperation = Client.transferOperation
Client.transferOk = Client.transferOk
Client.transferErrorKey = Client.transferErrorKey
Client.transferPrunedCount = Client.transferPrunedCount
Client.transferRequestSerial = tonumber(Client.transferRequestSerial) or 0
Client.pendingTransferRequestId = nil
Client.pendingTransferOperation = nil
Client.pendingTransferStartedAt = nil
Client.previewToken = nil
Client.previewExpiresAt = nil

local FINGERPRINT_FIELDS = {
    "id", "item", "fullType", "serviceId", "isExtraLifeService", "displayName", "category", "marketChannel", "priceCurrency",
    "basePrice", "dailyStock", "rotationGroupsText", "recycleEnabled", "recyclePrice", "alwaysAvailable",
    "marketPrice", "marketStock", "scriptAvailable", "unavailable", "configured",
}

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function recordIdentity(row)
    if type(row) ~= "table" then
        return tostring(row or "")
    end
    if ManagedCatalog.IsExtraLifeServiceId(row.serviceId) then
        return row.serviceId
    end
    return tostring(row.fullType or row.item or row.id or "")
end

local function safeCall(object, methodName, fallback)
    if object == nil then
        return fallback
    end
    local method = object[methodName]
    if method == nil then
        return fallback
    end
    local ok, value = pcall(function()
        return method(object)
    end)
    if not ok or value == nil then
        return fallback
    end
    return value
end

-- 商品管理页在客户端也需要解析脚本物品以建立本地化搜索索引。优先沿用共享
-- 缓存；部分客户端环境未暴露 ScriptManager.instance 时，回退到原生全局
-- getScriptManager（物品列表查看器使用的同一路径）。
local function clientScriptItem(fullType)
    fullType = tostring(fullType or "")
    if fullType == "" then return nil end
    if YeseMarket.GetScriptItem ~= nil then
        local ok, item = pcall(function()
            return YeseMarket.GetScriptItem(fullType)
        end)
        if ok and item ~= nil then
            return item
        end
    end
    if getScriptManager == nil then return nil end
    local ok, manager = pcall(getScriptManager)
    if not ok or manager == nil or manager.getItem == nil then return nil end
    local itemOk, item = pcall(function()
        return manager:getItem(fullType)
    end)
    if itemOk then return item end
    return nil
end

local function fullTypeFor(scriptItem)
    return tostring(safeCall(scriptItem, "getFullName", "") or "")
end

local function categoryFor(scriptItem)
    local category = tostring(safeCall(scriptItem, "getDisplayCategory", "") or "")
    if category == "" then
        category = "other"
    end
    return category
end

local function displayNameFor(scriptItem, fullType)
    local displayName = tostring(safeCall(scriptItem, "getDisplayName", "") or "")
    if displayName == "" then
        return fullType
    end
    return displayName
end

local function appendSearchKey(keys, seen, value)
    value = lower(value)
    if value ~= "" and seen[value] ~= true then
        seen[value] = true
        table.insert(keys, value)
    end
end

local function buildSearchKeys(row)
    if row.searchKeys ~= nil then
        return row.searchKeys
    end
    local keys = {}
    local seen = {}
    appendSearchKey(keys, seen, row.displayName)
    appendSearchKey(keys, seen, recordIdentity(row))
    appendSearchKey(keys, seen, row.fullType)
    appendSearchKey(keys, seen, row.category)
    appendSearchKey(keys, seen, row.marketChannel)
    if hasPinyin == true and toPinyin ~= nil and toPinyin ~= false then
        local ok, pinyin = pcall(function()
            return toPinyin(tostring(row.displayName or ""), " ")
        end)
        if ok and pinyin ~= nil and pinyin ~= false then
            pinyin = lower(pinyin)
            appendSearchKey(keys, seen, pinyin)
            appendSearchKey(keys, seen, string.gsub(pinyin, "%s+", ""))
            local initials = ""
            for token in string.gmatch(pinyin, "[^%s]+") do
                initials = initials .. string.sub(token, 1, 1)
            end
            appendSearchKey(keys, seen, initials)
        end
    end
    row.searchKeys = keys
    return keys
end

local function copyConfig(target, source)
    source = type(source) == "table" and source or {}
    target.marketChannel = ManagedCatalog.CanonicalChannel(source.marketChannel)
    target.priceCurrency = source.priceCurrency or ManagedCatalog.ChannelCurrency(target.marketChannel)
    target.basePrice = tonumber(source.basePrice)
    target.dailyStock = tonumber(source.dailyStock)
    target.recycleEnabled = source.recycleEnabled == true
    target.recyclePrice = tonumber(source.recyclePrice)
    target.alwaysAvailable = source.alwaysAvailable == true
    target.rotationGroups = type(source.rotationGroups) == "table" and source.rotationGroups or {}
    target.rotationGroupsText = type(source.rotationGroupsText) == "string" and source.rotationGroupsText
        or (ManagedCatalog.FormatRotationGroups and ManagedCatalog.FormatRotationGroups(target.rotationGroups) or "")
    target.marketPrice = tonumber(source.marketPrice)
    target.marketStock = tonumber(source.marketStock)
    return target
end

local function copyRow(source)
    local row = {}
    for key, value in pairs(source or {}) do
        row[key] = value
    end
    return row
end

-- 分页回包不能序列化 Java ScriptItem；只在客户端为当前页补回脚本引用和本地化显示。
local function hydratePageRows(sourceRows)
    local rows = {}
    for _, source in ipairs(sourceRows or {}) do
        local row = copyRow(source)
        local fullType = tostring(row.fullType or row.item or row.id or "")
        -- 服务端分页回包显式携带 configured；此处保留对旧回包的兼容，
        -- 否则带有有效配置的行会被 UI 当成未配置，删除按钮无法启用。
        if row.configured == nil then
            row.configured = row.marketChannel ~= nil
                or row.recycleEnabled == true
                or tonumber(row.basePrice) ~= nil
        end
        if ManagedCatalog.IsExtraLifeServiceId(row.serviceId) or row.isExtraLifeService == true then
            row.displayName = YeseMarket.Text("ExtraLifeServiceName")
        elseif ManagedCatalog.IsEmoteProductId(fullType) or row.isEmote == true then
            local emoteId = tostring(row.emoteId or fullType)
            row.emoteId = emoteId
            row.isEmote = true
            row.category = ManagedCatalog.EMOTE_CATEGORY
            row.displayName = ManagedCatalog.GetEmoteDisplayName(emoteId)
            row.scriptAvailable = ManagedCatalog.IsEmoteAvailable(emoteId)
            row.unavailable = not row.scriptAvailable
        elseif fullType ~= "" and row.scriptAvailable ~= false then
            local scriptItem = clientScriptItem(fullType)
            if scriptItem ~= nil then
                row.scriptItem = scriptItem
                row.scriptAvailable = true
                row.unavailable = false
                row.displayName = YeseMarket.ItemDisplayName(fullType, row.displayName)
                row.category = categoryFor(scriptItem)
            else
                row.scriptAvailable = false
                row.unavailable = true
            end
        end
        table.insert(rows, row)
    end
    return rows
end

local function nowMilliseconds()
    if getTimestampMs then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) ~= nil then
            return tonumber(value)
        end
    end
    return 0
end

local function previewExpired()
    local expiresAt = tonumber(Client.previewExpiresAt)
    if Client.previewToken == nil or tostring(Client.previewToken) == "" then
        return true
    end
    return expiresAt ~= nil and expiresAt > 0 and nowMilliseconds() >= expiresAt
end

local function clearTransferPreview()
    local changed = Client.previewToken ~= nil or Client.previewExpiresAt ~= nil
    Client.previewToken = nil
    Client.previewExpiresAt = nil
    if changed then
        Client.transferVersion = Client.transferVersion + 1
    end
    return changed
end

local function setTransferState(phase, operation, pending, ok, errorKey, prunedCount)
    Client.transferPhase = tostring(phase or "idle")
    Client.transferOperation = operation
    Client.transferPending = pending == true
    Client.transferOk = ok
    Client.transferErrorKey = type(errorKey) == "string" and errorKey ~= "" and errorKey or nil
    prunedCount = math.floor(tonumber(prunedCount) or 0)
    Client.transferPrunedCount = prunedCount > 0 and prunedCount or nil
    Client.transferVersion = Client.transferVersion + 1
end

local function clearPendingTransferRequest()
    Client.pendingTransferRequestId = nil
    Client.pendingTransferOperation = nil
    Client.pendingTransferStartedAt = nil
end

local function nextTransferRequestId()
    Client.transferRequestSerial = (tonumber(Client.transferRequestSerial) or 0) + 1
    return tostring(Client.transferRequestSerial)
end

local function sendTransferRequest(command, operation, args)
    if Client.transferPending == true or Client.pendingTransferRequestId ~= nil then
        return false
    end
    clearTransferPreview()
    local requestId = nextTransferRequestId()
    local payload = {}
    for key, value in pairs(type(args) == "table" and args or {}) do
        payload[key] = value
    end
    payload.transferRequestId = requestId
    Client.pendingTransferRequestId = requestId
    Client.pendingTransferOperation = operation
    Client.pendingTransferStartedAt = nowMilliseconds()
    setTransferState("pending", operation, true, nil, nil)
    local sent = YeseMarket.SendMarketCommand ~= nil and YeseMarket.SendMarketCommand(command, payload) == true
    if sent ~= true then
        if Client.pendingTransferRequestId == requestId then
            clearPendingTransferRequest()
            setTransferState("result", operation, false, false, "ManagedCatalogTransferUnavailable")
            return false
        end
        return true
    end
    return true
end

function Client.TransferResultCommand()
    return TRANSFER_COMMANDS.result
end

function Client.BeginTransferSession()
    clearTransferPreview()
    clearPendingTransferRequest()
    setTransferState("idle", nil, false, nil, nil)
    return true
end

function Client.EndTransferSession()
    clearTransferPreview()
    clearPendingTransferRequest()
    setTransferState("idle", nil, false, nil, nil)
    return true
end

function Client.RequestManagedCatalogExport(scope)
    return sendTransferRequest(TRANSFER_COMMANDS.export, "export", { scope = scope or "all" })
end

function Client.RequestManagedCatalogImportPreview()
    return sendTransferRequest(TRANSFER_COMMANDS.preview, "preview", {})
end

function Client.ConfirmManagedCatalogImport()
    if Client.transferPending == true or Client.pendingTransferRequestId ~= nil then
        return false
    end
    if previewExpired() then
        clearTransferPreview()
        setTransferState("result", "import", false, false, "ManagedCatalogTransferPreviewExpired")
        return false
    end
    local token = tostring(Client.previewToken)
    clearTransferPreview()
    return sendTransferRequest(TRANSFER_COMMANDS.confirm, "import", { previewToken = token })
end

function Client.ApplyTransferResult(args)
    args = type(args) == "table" and args or {}
    local requestId = tostring(args.transferRequestId or "")
    local operation = tostring(args.operation or args.phase or "")
    if operation == "confirm" then
        operation = "import"
    end
    if Client.transferPending ~= true
            or Client.pendingTransferRequestId == nil
            or requestId == ""
            or requestId ~= tostring(Client.pendingTransferRequestId)
            or operation == ""
            or operation ~= tostring(Client.pendingTransferOperation or "") then
        return false
    end
    clearPendingTransferRequest()
    local ok = args.ok == true
    clearTransferPreview()
    if operation == "preview" and ok then
        local token = tostring(args.previewToken or "")
        local expiresAt = tonumber(args.expiresAt or args.previewExpiresAt)
        if token ~= "" then
            Client.previewToken = token
            Client.previewExpiresAt = expiresAt
            if previewExpired() then
                Client.previewToken = nil
                Client.previewExpiresAt = nil
            end
        end
    end
    setTransferState("result", operation ~= "" and operation or nil, false, ok, args.errorKey, args.prunedCount)
    Client.transferScope=args.scope; Client.transferCounts=args.counts
    return true
end

function Client.GetTransferState()
    if Client.transferPending == true and Client.pendingTransferRequestId ~= nil then
        local startedAt = tonumber(Client.pendingTransferStartedAt)
        local now = nowMilliseconds()
        if startedAt ~= nil and startedAt > 0 and now > 0 and now - startedAt >= TRANSFER_TIMEOUT_MS then
            local operation = Client.pendingTransferOperation
            clearPendingTransferRequest()
            setTransferState("result", operation, false, false, "CatalogAdmin_RequestTimeout")
        end
    end
    if previewExpired() and Client.previewToken ~= nil then
        clearTransferPreview()
    end
    return {
        version = Client.transferVersion,
        phase = Client.transferPhase,
        operation = Client.transferOperation,
        pending = Client.transferPending == true,
        ok = Client.transferOk,
        errorKey = Client.transferErrorKey,
        prunedCount = Client.transferPrunedCount,
            scope = Client.transferScope, counts = Client.transferCounts,
        previewToken = Client.previewToken,
        previewExpiresAt = Client.previewExpiresAt,
    }
end

local function stableSort(rows)
    for index, row in ipairs(rows) do
        row.scanOrder = index
    end
    YeseMarket.SortRowsByTextKey(rows, function(row)
        local order = tonumber(row.scanOrder) or 0
        return lower(row.displayName) .. "\t" .. recordIdentity(row) .. "\t" .. string.format("%09d", order)
    end)
end

local function failScan(errorKey)
    Client.scanState = "failed"
    Client.scanErrorKey = errorKey or "CatalogAdmin_ScanFailed"
    Client.stagingRows = nil
    Client.stagingByFullType = nil
    Client.scanViewerTotal = nil
    Client.scanItems = nil
    Client.scanTypes = nil
    Client.scanPhase = nil
    return true, "managedCatalogScan"
end

local function clearConfig(row)
    row.marketChannel = nil
    row.basePrice = nil
    row.dailyStock = nil
    row.recycleEnabled = false
    row.recyclePrice = nil
    row.alwaysAvailable = false
    row.rotationGroups = {}
    row.rotationGroupsText = ""
    row.marketPrice = nil
    row.marketStock = nil
    row.configured = false
    row.unavailable = false
    row.scriptAvailable = true
end

local function cloneCandidateRow(source)
    local row = copyRow(source)
    clearConfig(row)
    return row
end

local function buildUnavailableRow(fullType, state)
    local row = {
        id = fullType,
        item = fullType,
        fullType = fullType,
        displayName = fullType,
        category = "unavailable",
        scriptAvailable = false,
        unavailable = true,
        configured = true,
    }
    copyConfig(row, state)
    row.marketPrice = tonumber(state and state.marketPrice)
    row.marketStock = tonumber(state and state.marketStock)
    return row
end

local function normalizedServiceState(state)
    if type(state) ~= "table" or not ManagedCatalog.IsExtraLifeServiceId(state.serviceId) then
        return nil
    end
    local record, errorKey = ManagedCatalog.NormalizeExtraLifeServiceRecord(state.serviceId, state)
    if errorKey ~= nil or record == nil then
        return nil
    end
    record.id = record.serviceId
    record.category = "service"
    return record
end

local function buildServiceRow(state)
    local record = normalizedServiceState(state)
    if record == nil then
        return nil
    end
    return {
        id = record.serviceId,
        serviceId = record.serviceId,
        isExtraLifeService = true,
        displayName = YeseMarket.Text("ExtraLifeServiceName"),
        category = "service",
        marketChannel = record.marketChannel,
        priceCurrency = record.priceCurrency,
        basePrice = record.basePrice,
        recycleEnabled = false,
        configured = true,
        unavailable = false,
    }
end

local function buildPublishedRows(sourceRows, configured)
    configured = configured or {}
    local readyRows = {}
    local readyByFullType = {}
    for _, source in ipairs(sourceRows or {}) do
        local sourceId = recordIdentity(source)
        if not ManagedCatalog.IsExtraLifeServiceId(sourceId) then
            local row = cloneCandidateRow(source)
            local state = configured[sourceId]
            if state ~= nil then
                copyConfig(row, state)
                row.marketPrice = tonumber(state.marketPrice)
                row.marketStock = tonumber(state.marketStock)
                row.configured = true
            end
            table.insert(readyRows, row)
            readyByFullType[sourceId] = row
        end
    end

    local serviceId = ManagedCatalog.EXTRA_LIFE_SERVICE_ID
    local serviceRow = buildServiceRow(configured[serviceId])
    if serviceRow ~= nil then
        table.insert(readyRows, serviceRow)
        readyByFullType[serviceId] = serviceRow
    end

    local unavailable = {}
    for fullType, state in pairs(configured) do
        if not ManagedCatalog.IsExtraLifeServiceId(fullType) and readyByFullType[fullType] == nil then
            table.insert(unavailable, buildUnavailableRow(fullType, state))
        end
    end
    YeseMarket.SortRowsByTextKey(unavailable, function(row)
        return recordIdentity(row)
    end)
    return readyRows, readyByFullType, unavailable
end

local function rebuildPublishedRows(configured)
    local readyRows, readyByFullType, unavailable = buildPublishedRows(Client.readyRows, configured or Client.configuredByFullType)
    Client.readyRows = readyRows
    Client.readyByFullType = readyByFullType
    Client.unavailableRows = unavailable
    Client.rowsVersion = Client.rowsVersion + 1
end

local function publishReadyRows()
    stableSort(Client.stagingRows)
    local readyRows, readyByFullType, unavailable = buildPublishedRows(Client.stagingRows, Client.configuredByFullType)
    Client.readyRows = readyRows
    Client.readyByFullType = readyByFullType
    Client.unavailableRows = unavailable
    Client.generation = Client.generation + 1
    Client.rowsVersion = Client.rowsVersion + 1
    Client.viewerTotal = tonumber(Client.scanViewerTotal) or 0
    Client.stagingRows = nil
    Client.stagingByFullType = nil
    Client.scanViewerTotal = nil
    Client.scanItems = nil
    Client.scanTypes = nil
    Client.scanPhase = nil
    Client.scanState = "ready"
    Client.scanErrorKey = nil
    return true, "managedCatalogScan"
end

local function catalogTypes()
    local types = ManagedCatalog.EligibleFullTypesCache
    if types ~= nil then
        return types
    end
    return {}
end

local function abortLegacyScan()
    Client.stagingRows = nil
    Client.stagingByFullType = nil
    Client.scanViewerTotal = nil
    Client.scanItems = nil
    Client.scanTypes = nil
    Client.scanPhase = nil
    Client.scanIndex = 0
end

local function applyConfiguredState(row, recordId)
    if row == nil then
        return nil
    end
    if ManagedCatalog.IsExtraLifeServiceId(recordId) then
        return row
    end
    local state = (Client.configuredByFullType or {})[recordId]
    if state ~= nil then
        copyConfig(row, state)
        row.marketPrice = tonumber(state.marketPrice)
        row.marketStock = tonumber(state.marketStock)
        row.configured = true
        if row.scriptAvailable == false then
            row.unavailable = true
        end
    else
        clearConfig(row)
    end
    return row
end

local function rememberCategory(fullType, rawCategory)
    fullType = tostring(fullType or "")
    if fullType == "" then
        return
    end
    local raw = tostring(rawCategory or "")
    if string.gsub(raw, "%s", "") == "" then
        raw = "other"
    end
    Client.categoryByFullType = Client.categoryByFullType or {}
    Client.categoryByFullType[fullType] = raw
end

local function materializeItemRow(fullType)
    fullType = tostring(fullType or "")
    if fullType == "" or ManagedCatalog.IsExtraLifeServiceId(fullType) then
        return nil
    end
    Client.rowCache = Client.rowCache or {}
    local row = Client.rowCache[fullType]
    if row ~= nil then
        return applyConfiguredState(row, fullType)
    end
    local scriptItem = clientScriptItem(fullType)
    if scriptItem == nil then
        local state = (Client.configuredByFullType or {})[fullType]
        if state == nil then
            return nil
        end
        row = buildUnavailableRow(fullType, state)
        Client.rowCache[fullType] = row
        rememberCategory(fullType, row.category)
        return row
    end
    row = {
        id = fullType,
        item = fullType,
        fullType = fullType,
        displayName = displayNameFor(scriptItem, fullType),
        category = categoryFor(scriptItem),
        scriptItem = scriptItem,
        scriptAvailable = true,
        configured = false,
        recycleEnabled = false,
        alwaysAvailable = false,
        unavailable = false,
    }
    applyConfiguredState(row, fullType)
    Client.rowCache[fullType] = row
    rememberCategory(fullType, row.category)
    return row
end

local function materializeUnavailable(fullType)
    fullType = tostring(fullType or "")
    if fullType == "" then
        return nil
    end
    Client.rowCache = Client.rowCache or {}
    local row = Client.rowCache[fullType]
    if row ~= nil then
        return applyConfiguredState(row, fullType)
    end
    local state = (Client.configuredByFullType or {})[fullType]
    row = buildUnavailableRow(fullType, state)
    Client.rowCache[fullType] = row
    rememberCategory(fullType, row.category)
    return row
end

local function identitySetFor(types)
    if Client.identitySet ~= nil and Client.identitySetCount == #types then
        return Client.identitySet
    end
    local set = {}
    for index = 1, #types do
        set[types[index]] = true
    end
    Client.identitySet = set
    Client.identitySetCount = #types
    return set
end

local function unavailableIdentities(types)
    local set = identitySetFor(types)
    local list = {}
    for fullType, _ in pairs(Client.configuredByFullType or {}) do
        if not ManagedCatalog.IsExtraLifeServiceId(fullType) and set[fullType] ~= true then
            table.insert(list, fullType)
        end
    end
    YeseMarket.SortRowsByTextKey(list, function(value)
        return value
    end)
    return list
end

local function cheapReject(fullType, channel, recycle)
    local configured = (Client.configuredByFullType or {})[fullType]
    local rowChannel = "none"
    if configured ~= nil then
        rowChannel = tostring(configured.marketChannel or "none")
    end
    if channel ~= "all" and rowChannel ~= channel then
        return true
    end
    local recycleEnabled = configured ~= nil and configured.recycleEnabled == true
    if recycle == "enabled" and recycleEnabled ~= true then
        return true
    end
    if recycle == "disabled" and recycleEnabled == true then
        return true
    end
    return false
end

local function startLegacyScan()
    local cachedTypes = ManagedCatalog.EligibleFullTypesCache
    local items = nil
    local total = 0
    if cachedTypes ~= nil then
        total = #cachedTypes
    else
        local ok, found, foundTotal = pcall(function()
            local list = getAllItems()
            if list == nil then
                error("script items unavailable")
            end
            return list, list:size()
        end)
        if not ok or found == nil then
            failScan("CatalogAdmin_ScanFailed")
            return false
        end
        items = found
        total = foundTotal
    end
    Client.stagingRows = {}
    Client.stagingByFullType = {}
    Client.scanViewerTotal = 0
    Client.scanItems = items
    Client.scanTypes = cachedTypes
    Client.scanIndex = 0
    Client.processed = 0
    Client.sourceTotal = total
    Client.total = total
    Client.scanPhase = "items"
    Client.scanState = "scanning"
    Client.scanErrorKey = nil
    Client.indexReady = false
    return true
end

function Client.EnsureCandidateScan(force)
    if force ~= true and Client.indexReady == true and Client.scanState == "ready" then
        return false
    end
    if force ~= true and (Client.scanState == "scanning" or Client.scanState == "finalizing" or Client.scanState == "ready") then
        return false
    end
    if force == true then
        Client.rowCache = {}
        Client.categoryByFullType = {}
        Client.identitySet = nil
        Client.identitySetCount = nil
        Client.categoryIndexAt = 0
        Client.categoryIndexDone = false
        Client.generation = (tonumber(Client.generation) or 0) + 1
        Client.rowsVersion = (tonumber(Client.rowsVersion) or 0) + 1
    end
    return startLegacyScan()
end

local function updateCategoryIndex(budget)
    if Client.indexReady ~= true or Client.categoryIndexDone == true then
        return false, nil
    end
    local types = catalogTypes()
    if #types == 0 then
        Client.categoryIndexDone = true
        return false, nil
    end
    Client.categoryIndexAt = tonumber(Client.categoryIndexAt) or 0
    local remaining = math.max(1, math.floor(tonumber(budget) or 80))
    Client.categoryByFullType = Client.categoryByFullType or {}
    while remaining > 0 and Client.categoryIndexAt < #types do
        Client.categoryIndexAt = Client.categoryIndexAt + 1
        local fullType = types[Client.categoryIndexAt]
        if Client.categoryByFullType[fullType] == nil then
            local scriptItem = clientScriptItem(fullType)
            if scriptItem ~= nil then
                rememberCategory(fullType, categoryFor(scriptItem))
            end
        end
        remaining = remaining - 1
    end
    if Client.categoryIndexAt >= #types then
        Client.categoryIndexDone = true
        Client.categoryIndexVersion = (tonumber(Client.categoryIndexVersion) or 0) + 1
        return true, "managedCatalogScan"
    end
    return false, nil
end

function Client.UpdateCandidateScan(budget)
    if Client.indexReady == true then
        return updateCategoryIndex(budget)
    end
    if Client.scanState == "scanning" and Client.scanPhase == "items" then
        local remaining = math.max(1, math.floor(tonumber(budget) or 24))
        while remaining > 0 and Client.scanIndex < Client.total do
            local ok = pcall(function()
                -- 缓存路径：条目已通过资格过滤，直接按 fullType 取脚本，不再重复判定
                local scriptItem = nil
                if Client.scanTypes ~= nil then
                    scriptItem = clientScriptItem(Client.scanTypes[Client.scanIndex + 1])
                else
                    scriptItem = Client.scanItems:get(Client.scanIndex)
                end
                if scriptItem ~= nil then
                    local fullType = fullTypeFor(scriptItem)
                    local obsolete = safeCall(scriptItem, "getObsolete", false)
                    local hidden = safeCall(scriptItem, "isHidden", false)
                    if not obsolete and not hidden then
                        Client.scanViewerTotal = Client.scanViewerTotal + 1
                    end
                    if Client.scanTypes ~= nil or ManagedCatalog.IsEligibleScriptItem(scriptItem) then
                        if fullType ~= "" and Client.stagingByFullType[fullType] == nil then
                            local row = {
                                id = fullType,
                                item = fullType,
                                fullType = fullType,
                                displayName = displayNameFor(scriptItem, fullType),
                                category = categoryFor(scriptItem),
                                scriptItem = scriptItem,
                                scriptAvailable = true,
                                configured = false,
                                recycleEnabled = false,
                                alwaysAvailable = false,
                                unavailable = false,
                            }
                            table.insert(Client.stagingRows, row)
                            Client.stagingByFullType[fullType] = row
                        end
                    end
                end
            end)
            if not ok then
                return failScan("CatalogAdmin_ScanFailed")
            end
            Client.scanIndex = Client.scanIndex + 1
            Client.processed = Client.scanIndex
            remaining = remaining - 1
        end
        if Client.scanIndex >= Client.total then
            Client.scanPhase = nil
            Client.scanState = "finalizing"
        end
        return true, "managedCatalogScan"
    end
    if Client.scanState == "finalizing" then
        local ok, changed, domain = pcall(publishReadyRows)
        if not ok then
            return failScan("CatalogAdmin_ScanFailed")
        end
        return changed, domain
    end
    return false, nil
end

local function fingerprintValue(value)
    local text = value == nil and "#nil#" or tostring(value)
    return tostring(string.len(text)) .. ":" .. text
end

local function fingerprintAdminRows(rows)
    local ordered = {}
    for _, row in ipairs(rows or {}) do
        table.insert(ordered, row)
    end
    YeseMarket.SortRowsByTextKey(ordered, function(row)
        return recordIdentity(row)
    end)
    local parts = {}
    for _, row in ipairs(ordered) do
        for _, field in ipairs(FINGERPRINT_FIELDS) do
            table.insert(parts, fingerprintValue(row and row[field]))
        end
    end
    return table.concat(parts, "|")
end

local function fingerprintAdminRow(row)
    if row == nil then
        return "#missing#"
    end
    local parts = {}
    for _, field in ipairs(FINGERPRINT_FIELDS) do
        table.insert(parts, fingerprintValue(row[field]))
    end
    return table.concat(parts, "|")
end

local function indexConfiguredRows(rows)
    local indexed = {}
    for _, row in ipairs(rows or {}) do
        if type(row) == "table" and (row.serviceId ~= nil or row.isExtraLifeService == true) then
            local service = normalizedServiceState(row)
            if service ~= nil and indexed[service.serviceId] == nil then
                indexed[service.serviceId] = service
            end
        else
            local recordId = recordIdentity(row)
            if recordId ~= "" then
                local normalized = copyRow(row)
                normalized.alwaysAvailable = row.alwaysAvailable == true
                indexed[recordId] = normalized
            end
        end
    end
    return indexed
end

local function changedConfiguredIds(previous, incoming)
    previous = type(previous) == "table" and previous or {}
    incoming = type(incoming) == "table" and incoming or {}
    local changed = {}
    local seen = {}
    for fullType, row in pairs(previous) do
        seen[fullType] = true
        if fingerprintAdminRow(row) ~= fingerprintAdminRow(incoming[fullType]) then
            table.insert(changed, fullType)
        end
    end
    for fullType, row in pairs(incoming) do
        if seen[fullType] ~= true and fingerprintAdminRow(row) ~= fingerprintAdminRow(previous[fullType]) then
            table.insert(changed, fullType)
        end
    end
    YeseMarket.SortRowsByTextKey(changed, function(value)
        return value
    end)
    return changed
end

local function findUnavailableRow(recordId)
    for index, row in ipairs(Client.unavailableRows or {}) do
        if recordIdentity(row) == recordId then
            return index, row
        end
    end
    return nil, nil
end

local function unavailableInsertIndex(recordId)
    for index, row in ipairs(Client.unavailableRows or {}) do
        if recordId < recordIdentity(row) then
            return index
        end
    end
    return #(Client.unavailableRows or {}) + 1
end

local function stageSingleMutation(recordId, configured)
    local incoming = configured[recordId]
    local target = Client.readyByFullType and Client.readyByFullType[recordId] or nil
    if target ~= nil then
        local staged = nil
        if ManagedCatalog.IsExtraLifeServiceId(recordId) then
            staged = buildServiceRow(incoming)
            if staged == nil then
                return nil
            end
        else
            staged = cloneCandidateRow(target)
            if incoming ~= nil then
                copyConfig(staged, incoming)
                staged.configured = true
            end
        end
        return {
            fullType = recordId,
            kind = "update",
            source = "ready",
            target = target,
            staged = staged,
            previousRow = copyRow(target),
            configured = incoming,
        }
    end

    if ManagedCatalog.IsExtraLifeServiceId(recordId) then
        return nil
    end

    local unavailableIndex, unavailableRow = findUnavailableRow(recordId)
    if incoming == nil and unavailableRow ~= nil then
        return {
            fullType = recordId,
            kind = "remove",
            source = "unavailable",
            target = unavailableRow,
            unavailableIndex = unavailableIndex,
            previousRow = copyRow(unavailableRow),
            configured = nil,
        }
    end
    if incoming ~= nil then
        local staged = buildUnavailableRow(recordId, incoming)
        return {
            fullType = recordId,
            kind = unavailableRow ~= nil and "update" or "insert",
            source = "unavailable",
            target = unavailableRow,
            staged = staged,
            unavailableIndex = unavailableIndex or unavailableInsertIndex(recordId),
            previousRow = unavailableRow and copyRow(unavailableRow) or nil,
            configured = incoming,
        }
    end
    return nil
end

local function commitPublishedState(target, staged)
    if ManagedCatalog.IsExtraLifeServiceId(staged.serviceId) then
        target.id = staged.serviceId
        target.serviceId = staged.serviceId
        target.isExtraLifeService = true
        target.displayName = staged.displayName
        target.category = "service"
        target.marketChannel = staged.marketChannel
        target.priceCurrency = staged.priceCurrency
        target.basePrice = staged.basePrice
        target.recycleEnabled = false
        target.configured = true
        target.unavailable = false
        target.fullType = nil
        target.item = nil
        target.scriptItem = nil
        target.scriptAvailable = nil
        target.dailyStock = nil
        target.recyclePrice = nil
        target.marketPrice = nil
        target.marketStock = nil
        target.alwaysAvailable = nil
        target.searchKeys = nil
        return
    end
    target.marketChannel = staged.marketChannel
    target.priceCurrency = staged.priceCurrency
    target.basePrice = staged.basePrice
    target.dailyStock = staged.dailyStock
    target.recycleEnabled = staged.recycleEnabled == true
    target.recyclePrice = staged.recyclePrice
    target.alwaysAvailable = staged.alwaysAvailable == true
    target.rotationGroups = type(staged.rotationGroups) == "table" and staged.rotationGroups or {}
    target.rotationGroupsText = type(staged.rotationGroupsText) == "string" and staged.rotationGroupsText
        or (ManagedCatalog.FormatRotationGroups and ManagedCatalog.FormatRotationGroups(target.rotationGroups) or "")
    target.marketPrice = staged.marketPrice
    target.marketStock = staged.marketStock
    target.configured = staged.configured == true
    target.unavailable = staged.unavailable == true
    target.scriptAvailable = staged.scriptAvailable ~= false
end

local function commitSingleMutation(stagedMutation, configured, fingerprint, nextMutationVersion)
    local row = nil
    if stagedMutation.kind == "remove" then
        table.remove(Client.unavailableRows, stagedMutation.unavailableIndex)
    elseif stagedMutation.kind == "insert" then
        row = stagedMutation.staged
        table.insert(Client.unavailableRows, stagedMutation.unavailableIndex, row)
    else
        row = stagedMutation.target
        commitPublishedState(row, stagedMutation.staged)
    end

    if stagedMutation.configured == nil then
        Client.configuredByFullType[stagedMutation.fullType] = nil
    else
        Client.configuredByFullType[stagedMutation.fullType] = configured[stagedMutation.fullType]
    end
    Client.contentFingerprint = fingerprint
    Client.mutationVersion = nextMutationVersion
    Client.lastMutation = {
        version = nextMutationVersion,
        fullType = stagedMutation.fullType,
        kind = stagedMutation.kind,
        removed = stagedMutation.configured == nil,
        source = stagedMutation.source,
        row = row,
        previousRow = stagedMutation.previousRow,
    }
end

local function normalizeResult(args)
    args = type(args) == "table" and args or {}
    return {
        ok = args.ok == true,
        errorKey = args.errorKey,
        fullType = args.fullType or args.serviceId,
        day = tonumber(args.day),
    }
end

local function fingerprintResult(result)
    return fingerprintValue(result.ok) .. "|" .. fingerprintValue(result.errorKey) .. "|" .. fingerprintValue(result.fullType) .. "|" .. fingerprintValue(result.day)
end

function Client.ApplyAdminState(args)
    args = type(args) == "table" and args or {}
    if args.pageReady == true then
        Client.pageRows = hydratePageRows(args.pageRows)
        Client.page = math.max(1, math.floor(tonumber(args.page) or 1))
        Client.pageSize = math.max(1, math.floor(tonumber(args.pageSize) or 50))
        Client.pageTotal = math.max(0, math.floor(tonumber(args.total) or 0))
        Client.pageTotalPages = math.max(1, math.floor(tonumber(args.totalPages) or 1))
        Client.pageCategories = type(args.categories) == "table" and args.categories or {}
        Client.pageQuery = tostring(args.query or "")
        Client.rowsVersion = (tonumber(Client.rowsVersion) or 0) + 1
        local resultChanged = false
        if args.ok ~= nil or args.errorKey ~= nil or args.fullType ~= nil then
            Client.lastResult = normalizeResult(args)
            Client.resultFingerprint = fingerprintResult(Client.lastResult)
            Client.resultVersion = (tonumber(Client.resultVersion) or 0) + 1
            resultChanged = true
        end
        return true, resultChanged, false, false
    end
    local fingerprint = fingerprintAdminRows(args.rows or {})
    local requestedId = recordIdentity({
        fullType = args.fullType,
        serviceId = args.serviceId,
    })
    local catalogChanged = args.ok == true and fingerprint ~= Client.contentFingerprint
    local itemChanged = false
    local transferChanged = false
    if catalogChanged then
        transferChanged = clearTransferPreview()
        local configured = indexConfiguredRows(args.rows or {})
        local changedIds = changedConfiguredIds(Client.configuredByFullType, configured)
        local canPatchSingle = requestedId ~= ""
                and #changedIds == 1
                and changedIds[1] == requestedId
                and Client.readyRows ~= nil
                and Client.readyByFullType ~= nil
                and Client.unavailableRows ~= nil
                and Client.configuredByFullType ~= nil
        if canPatchSingle then
            local stagedMutation = stageSingleMutation(requestedId, configured)
            if stagedMutation ~= nil then
                local nextMutationVersion = (tonumber(Client.mutationVersion) or 0) + 1
                commitSingleMutation(stagedMutation, configured, fingerprint, nextMutationVersion)
                itemChanged = true
            else
                canPatchSingle = false
            end
        end
        if not canPatchSingle then
            if Client.readyRows ~= nil then
                rebuildPublishedRows(configured)
            end
            Client.contentFingerprint = fingerprint
            Client.configuredByFullType = configured
        end
    end

    local result = normalizeResult(args)
    local resultFingerprint = fingerprintResult(result)
    local resultChanged = resultFingerprint ~= Client.resultFingerprint or requestedId ~= ""
    Client.resultVersion = (tonumber(Client.resultVersion) or 0) + 1
    if resultChanged then
        Client.lastResult = result
        Client.resultFingerprint = resultFingerprint
    end
    return catalogChanged, resultChanged, itemChanged, transferChanged
end

local function catalogCategoryRaw()
    local version = tonumber(Client.categoryIndexVersion) or 0
    if Client.catalogCategoryCache ~= nil and Client.catalogCategoryCacheVersion == version then
        return Client.catalogCategoryCache
    end
    local rawByValue = {}
    for _, raw in pairs(Client.categoryByFullType or {}) do
        local text = tostring(raw or "")
        if string.gsub(text, "%s", "") == "" then
            text = "other"
        end
        rawByValue[lower(text)] = text
    end
    rawByValue.service = "service"
    Client.catalogCategoryCache = rawByValue
    Client.catalogCategoryCacheVersion = version
    return rawByValue
end

function Client.GetView()
    return {
        scanState = Client.scanState,
        generation = Client.generation,
        rowsVersion = Client.rowsVersion,
        mutationVersion = Client.mutationVersion,
        resultVersion = Client.resultVersion,
        transferVersion = Client.transferVersion,
        categoryIndexVersion = tonumber(Client.categoryIndexVersion) or 0,
        processed = Client.processed or 0,
        sourceTotal = Client.sourceTotal or Client.total or 0,
        viewerTotal = Client.viewerTotal or 0,
        total = Client.total or 0,
        pageReady = Client.pageRows ~= nil,
        pageRows = Client.pageRows or {},
        page = Client.page or 1,
        pageSize = Client.pageSize or 50,
        pageTotal = Client.pageTotal or 0,
        totalPages = Client.pageTotalPages or 1,
        pageCategories = Client.pageCategories or {},
        pageQuery = Client.pageQuery or "",
        hasReady = Client.indexReady == true or Client.readyRows ~= nil,
        readyRows = Client.readyRows or {},
        readyByFullType = Client.readyByFullType or {},
        unavailableRows = Client.unavailableRows or {},
        catalogCategories = catalogCategoryRaw(),
        lastResult = Client.lastResult or {},
        lastMutation = Client.lastMutation,
        scanErrorKey = Client.scanErrorKey,
        transfer = Client.GetTransferState(),
    }
end

local function normalizedQuery(value)
    return lower(string.match(tostring(value or ""), "^%s*(.-)%s*$") or "")
end

local function makeQueryKey(query, channel)
    return tostring(#query) .. ":" .. query .. "|" .. tostring(#channel) .. ":" .. channel .. "|" .. tostring(Client.generation) .. "|" .. tostring(Client.rowsVersion)
end

local function matches(row, query)
    if query == "" then
        return true
    end
    for _, key in ipairs(buildSearchKeys(row)) do
        if string.find(key, query, 1, true) then
            return true
        end
    end
    return false
end

-- 服务端无法得知每个玩家的界面语言。这里仅把本地化名称/拼音的命中项
-- 转为 canonical fullType，实际数据范围、其余筛选条件和分页仍由服务端处理。
function Client.LocalizedSearchFullTypes(query)
    query = normalizedQuery(query)
    if query == "" then return {} end
    local ids = {}
    local seen = {}
    local function append(fullType, scriptItem, displayName)
        fullType = tostring(fullType or "")
        if fullType == "" or seen[fullType] == true or scriptItem == nil then return end
        seen[fullType] = true
        -- fullType 两端一致，可省略；getDisplayName 已经过本机 Translator，
        -- 不能据此假设服务端也能匹配同一种语言的名称。
        if string.find(lower(fullType), query, 1, true) ~= nil then return end
        local row = { fullType = fullType, displayName = displayName }
        if matches(row, query) then table.insert(ids, fullType) end
    end
    if Client.indexReady == true then
        for _, row in ipairs(Client.readyRows or {}) do
            append(row.fullType, row.scriptItem, YeseMarket.ItemDisplayName(row.fullType, row.displayName))
        end
    else
        for _, fullType in ipairs(catalogTypes()) do
            local scriptItem = clientScriptItem(fullType)
            if scriptItem ~= nil then
                local rawName = displayNameFor(scriptItem, fullType)
                append(fullType, scriptItem, YeseMarket.ItemDisplayName(fullType, rawName))
            end
        end
    end
    return ids
end

function Client.Query(query, channel)
    query = normalizedQuery(query)
    channel = tostring(channel or "all")
    local rows = {}
    local function appendMatches(source)
        for _, row in ipairs(source or {}) do
            local rowChannel = tostring(row.marketChannel or "none")
            if (channel == "all" or rowChannel == channel) and matches(row, query) then
                table.insert(rows, row)
            end
        end
    end
    appendMatches(Client.readyRows)
    appendMatches(Client.unavailableRows)
    return {
        rows = rows,
        generation = Client.generation,
        rowsVersion = Client.rowsVersion,
        queryKey = makeQueryKey(query, channel),
        scanState = Client.scanState,
        hasReady = Client.readyRows ~= nil,
    }
end

local function normalizedCategory(value)
    local category = lower(string.match(tostring(value or ""), "^%s*(.-)%s*$") or "")
    if category == "" then
        return "other"
    end
    return category
end

function Client.MatchManagedCatalogRow(row, query, channelFilter, categoryFilter, recycleFilter)
    if row == nil then
        return false
    end
    query = normalizedQuery(query)
    local channel = tostring(channelFilter or "all")
    local category = tostring(categoryFilter or "all")
    local rowChannel = tostring(row.marketChannel or "none")
    if channel ~= "all" and rowChannel ~= channel then
        return false
    end
    if category ~= "all" and normalizedCategory(row.category) ~= normalizedCategory(category) then
        return false
    end
    local recycle = tostring(recycleFilter or "all")
    if recycle == "enabled" and row.recycleEnabled ~= true then
        return false
    end
    if recycle == "disabled" and row.recycleEnabled == true then
        return false
    end
    return matches(row, query)
end

function Client.ManagedCatalogRowRank(row)
    local recordId = recordIdentity(row)
    if recordId == "" then
        return nil
    end
    for index, candidate in ipairs(Client.readyRows or {}) do
        if recordIdentity(candidate) == recordId then
            return index
        end
    end
    local readyCount = #(Client.readyRows or {})
    for index, candidate in ipairs(Client.unavailableRows or {}) do
        if recordIdentity(candidate) == recordId then
            return readyCount + index
        end
    end
    return nil
end
