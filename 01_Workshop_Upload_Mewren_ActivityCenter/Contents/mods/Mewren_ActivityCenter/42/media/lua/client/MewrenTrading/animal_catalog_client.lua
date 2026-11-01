require "MewrenTrading/protocol"
require "MewrenTrading/client_api"

YeseMarket = YeseMarket or {}
if YeseMarket.AnimalCatalogClientLoaded then
    return
end
YeseMarket.AnimalCatalogClientLoaded = true

YeseMarket.AnimalCatalogClient = YeseMarket.AnimalCatalogClient or {}
local Client = YeseMarket.AnimalCatalogClient
local Protocol = YeseMarket.Protocol or { C2S = {}, S2C = {} }
local C2S = Protocol.C2S or {}
local S2C = Protocol.S2C or {}
local TRANSFER_TIMEOUT_MS = 15000

Client.rows = Client.rows or {}
Client.rowsVersion = tonumber(Client.rowsVersion) or 0
Client.resultVersion = tonumber(Client.resultVersion) or 0
Client.requestPending = Client.requestPending == true
Client.requestStartedAt = nil
Client.lastResult = Client.lastResult or {}
Client.transferVersion = tonumber(Client.transferVersion) or 0
Client.transferPending = Client.transferPending == true
Client.transferOperation = Client.transferOperation
Client.transferOk = Client.transferOk
Client.transferErrorKey = Client.transferErrorKey
Client.transferSerial = tonumber(Client.transferSerial) or 0
Client.pendingTransferId = nil
Client.pendingTransferStartedAt = nil
Client.previewToken = nil
Client.previewExpiresAt = nil

local function nowMs()
    if getTimestampMs then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) ~= nil then
            return tonumber(value)
        end
    end
    return 0
end

local function copyRows(rows)
    local result = {}
    for _, source in ipairs(type(rows) == "table" and rows or {}) do
        local row = {}
        for key, value in pairs(type(source) == "table" and source or {}) do
            row[key] = value
        end
        table.insert(result, row)
    end
    return result
end

local function send(command, args)
    return YeseMarket.SendMarketCommand ~= nil and YeseMarket.SendMarketCommand(command, args or {}) == true
end

function Client.Request(force)
    if Client.requestPending == true and force ~= true then
        return false
    end
    Client.requestPending = true
    Client.requestStartedAt = nowMs()
    if not send(C2S.RequestAnimalCatalog or "RequestAnimalCatalog", {}) then
        Client.requestPending = false
        Client.requestStartedAt = nil
        return false
    end
    return true
end

function Client.Save(id, basePrice, enabled)
    if Client.requestPending == true then
        return false
    end
    Client.requestPending = true
    Client.requestStartedAt = nowMs()
    if not send(C2S.SaveAnimalCatalogEntry or "SaveAnimalCatalogEntry", {
        id = tostring(id or ""),
        basePrice = basePrice,
        enabled = enabled == true,
    }) then
        Client.requestPending = false
        Client.requestStartedAt = nil
        return false
    end
    return true
end

function Client.ApplyState(args)
    args = type(args) == "table" and args or {}
    Client.requestPending = false
    Client.requestStartedAt = nil
    Client.rows = copyRows(args.rows)
    Client.rowsVersion = Client.rowsVersion + 1
    Client.resultVersion = Client.resultVersion + 1
    Client.lastResult = {
        ok = args.ok == true,
        errorKey = args.errorKey,
        id = args.id,
        catalogVersion = tonumber(args.catalogVersion) or 0,
    }
    return true
end

local function clearPreview()
    Client.previewToken = nil
    Client.previewExpiresAt = nil
end

local function beginTransfer(command, operation, args)
    if Client.transferPending == true then
        return false
    end
    clearPreview()
    Client.transferSerial = Client.transferSerial + 1
    local requestId = tostring(Client.transferSerial)
    local payload = {}
    for key, value in pairs(type(args) == "table" and args or {}) do
        payload[key] = value
    end
    payload.transferRequestId = requestId
    Client.transferPending = true
    Client.transferOperation = operation
    Client.pendingTransferId = requestId
    Client.pendingTransferStartedAt = nowMs()
    Client.transferOk = nil
    Client.transferErrorKey = nil
    Client.transferVersion = Client.transferVersion + 1
    if not send(command, payload) then
        Client.transferPending = false
        Client.pendingTransferId = nil
        Client.transferOk = false
        Client.transferErrorKey = "AnimalCatalog_TransferUnavailable"
        Client.transferVersion = Client.transferVersion + 1
        return false
    end
    return true
end

function Client.BeginTransferSession()
    Client.transferPending = false
    Client.pendingTransferId = nil
    Client.transferOperation = nil
    Client.transferOk = nil
    Client.transferErrorKey = nil
    clearPreview()
    Client.transferVersion = Client.transferVersion + 1
    return true
end

function Client.EndTransferSession()
    return Client.BeginTransferSession()
end

function Client.Export()
    return beginTransfer(C2S.ExportAnimalCatalog or "ExportAnimalCatalog", "export", {})
end

function Client.PreviewImport()
    return beginTransfer(C2S.PreviewAnimalCatalogImport or "PreviewAnimalCatalogImport", "preview", {})
end

function Client.ConfirmImport()
    if Client.transferPending == true or Client.previewToken == nil or tostring(Client.previewToken) == "" then
        return false
    end
    local token = Client.previewToken
    clearPreview()
    return beginTransfer(C2S.ConfirmAnimalCatalogImport or "ConfirmAnimalCatalogImport", "import", {
        previewToken = token,
    })
end

function Client.ApplyTransferResult(args)
    args = type(args) == "table" and args or {}
    local requestId = tostring(args.transferRequestId or "")
    local operation = tostring(args.operation or "")
    if Client.transferPending ~= true or requestId == "" or requestId ~= tostring(Client.pendingTransferId or "")
            or operation ~= tostring(Client.transferOperation or "") then
        return false
    end
    Client.transferPending = false
    Client.pendingTransferId = nil
    Client.pendingTransferStartedAt = nil
    Client.transferOk = args.ok == true
    Client.transferErrorKey = args.errorKey
    clearPreview()
    if operation == "preview" and args.ok == true and tostring(args.previewToken or "") ~= "" then
        Client.previewToken = tostring(args.previewToken)
        Client.previewExpiresAt = tonumber(args.expiresAt)
    end
    Client.transferVersion = Client.transferVersion + 1
    return true
end

function Client.GetView()
    if Client.requestPending == true then
        local started = tonumber(Client.requestStartedAt)
        local now = nowMs()
        if started ~= nil and started > 0 and now > 0 and now - started >= TRANSFER_TIMEOUT_MS then
            Client.requestPending = false
            Client.requestStartedAt = nil
            Client.resultVersion = Client.resultVersion + 1
            Client.lastResult = { ok = false, errorKey = "AnimalCatalog_RequestTimeout" }
        end
    end
    if Client.transferPending == true then
        local started = tonumber(Client.pendingTransferStartedAt)
        local now = nowMs()
        if started ~= nil and started > 0 and now > 0 and now - started >= TRANSFER_TIMEOUT_MS then
            Client.transferPending = false
            Client.pendingTransferId = nil
            Client.transferOk = false
            Client.transferErrorKey = "AnimalCatalog_RequestTimeout"
            Client.transferVersion = Client.transferVersion + 1
        end
    end
    if Client.previewToken ~= nil and tonumber(Client.previewExpiresAt) ~= nil
            and nowMs() >= tonumber(Client.previewExpiresAt) then
        clearPreview()
        Client.transferVersion = Client.transferVersion + 1
    end
    return {
        rows = copyRows(Client.rows),
        rowsVersion = Client.rowsVersion,
        resultVersion = Client.resultVersion,
        requestPending = Client.requestPending == true,
        lastResult = Client.lastResult,
        transfer = {
            version = Client.transferVersion,
            pending = Client.transferPending == true,
            operation = Client.transferOperation,
            ok = Client.transferOk,
            errorKey = Client.transferErrorKey,
            previewToken = Client.previewToken,
            previewExpiresAt = Client.previewExpiresAt,
        },
    }
end

function Client.TransferResultCommand()
    return S2C.AnimalCatalogTransferResult or "AnimalCatalogTransferResult"
end
