require "MewrenTrading/settings"
require "MewrenTrading/client_api"

YeseMarket = YeseMarket or {}
if YeseMarket.UIStoreLoaded then
    return YeseMarket.UIStore
end
YeseMarket.UIStoreLoaded = true

local Store = {}
YeseMarket.UIStore = Store

local function copyValue(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local result = {}
    seen[value] = result
    for key, item in pairs(value) do
        result[copyValue(key, seen)] = copyValue(item, seen)
    end
    return result
end

local function bucket(key)
    if not key or not YeseMarket.DataBucket then
        return {}
    end
    return copyValue(YeseMarket.DataBucket(key) or {})
end

local function dynamicRows(getter, fallback, day)
    if type(getter) == "function" then
        local ok, rows = pcall(function() return getter(day) end)
        if ok and type(rows) == "table" then
            return copyValue(rows)
        end
    end
    return copyValue(type(fallback) == "table" and fallback or {})
end

function Store.EnsureManagedCatalog(force)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.EnsureCandidateScan == nil then
        return false
    end
    return client.EnsureCandidateScan(force == true)
end

function Store.ManagedCatalogView()
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.GetView == nil then
        return {
            scanState = "idle",
            generation = 0,
            rowsVersion = 0,
            mutationVersion = 0,
            resultVersion = 0,
            transferVersion = 0,
            processed = 0,
            total = 0,
            hasReady = false,
            readyRows = {},
            readyByFullType = {},
            unavailableRows = {},
            lastResult = {},
            lastMutation = nil,
            transfer = {
                version = 0,
                phase = "idle",
                pending = false,
            },
        }
    end
    return client.GetView()
end

function Store.QueryManagedCatalog(query, channel)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.Query == nil then
        return {
            rows = {},
            generation = 0,
            rowsVersion = 0,
            queryKey = "",
            scanState = "idle",
            hasReady = false,
        }
    end
    return client.Query(query, channel)
end

function Store.LocalizedManagedCatalogSearchFullTypes(query)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.LocalizedSearchFullTypes == nil then
        return {}
    end
    return client.LocalizedSearchFullTypes(query)
end

function Store.MatchManagedCatalogRow(row, query, channelFilter, categoryFilter, recycleFilter)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.MatchManagedCatalogRow == nil then
        return false
    end
    return client.MatchManagedCatalogRow(row, query, channelFilter, categoryFilter, recycleFilter)
end

function Store.ManagedCatalogTransferState()
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.GetTransferState == nil then
        return {
            version = 0,
            phase = "idle",
            pending = false,
        }
    end
    return client.GetTransferState()
end

function Store.BeginManagedCatalogTransferSession()
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.BeginTransferSession == nil then
        return false
    end
    return client.BeginTransferSession()
end

function Store.EndManagedCatalogTransferSession()
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.EndTransferSession == nil then
        return false
    end
    return client.EndTransferSession()
end

function Store.RequestManagedCatalogExport(scope)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.RequestManagedCatalogExport == nil then
        return false
    end
    return client.RequestManagedCatalogExport(scope)
end

function Store.RequestManagedCatalogImportPreview()
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.RequestManagedCatalogImportPreview == nil then
        return false
    end
    return client.RequestManagedCatalogImportPreview()
end

function Store.ConfirmManagedCatalogImport()
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.ConfirmManagedCatalogImport == nil then
        return false
    end
    return client.ConfirmManagedCatalogImport()
end

function Store.ManagedCatalogRowRank(row)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.ManagedCatalogRowRank == nil then
        return nil
    end
    return client.ManagedCatalogRowRank(row)
end

function Store.AnimalCatalogView()
    local client = YeseMarket.AnimalCatalogClient
    if client == nil or client.GetView == nil then
        return { rows = {}, rowsVersion = 0, resultVersion = 0, requestPending = false, transfer = { version = 0, pending = false } }
    end
    return client.GetView()
end

function Store.RequestAnimalCatalog(force)
    local client = YeseMarket.AnimalCatalogClient
    return client ~= nil and client.Request ~= nil and client.Request(force == true) or false
end

function Store.SaveAnimalCatalogEntry(id, basePrice, enabled)
    local client = YeseMarket.AnimalCatalogClient
    return client ~= nil and client.Save ~= nil and client.Save(id, basePrice, enabled) or false
end

function Store.BeginAnimalCatalogTransferSession()
    local client = YeseMarket.AnimalCatalogClient
    return client ~= nil and client.BeginTransferSession ~= nil and client.BeginTransferSession() or false
end

function Store.EndAnimalCatalogTransferSession()
    local client = YeseMarket.AnimalCatalogClient
    return client ~= nil and client.EndTransferSession ~= nil and client.EndTransferSession() or false
end

function Store.RequestAnimalCatalogExport()
    local client = YeseMarket.AnimalCatalogClient
    return client ~= nil and client.Export ~= nil and client.Export() or false
end

function Store.RequestAnimalCatalogImportPreview()
    local client = YeseMarket.AnimalCatalogClient
    return client ~= nil and client.PreviewImport ~= nil and client.PreviewImport() or false
end

function Store.ConfirmAnimalCatalogImport()
    local client = YeseMarket.AnimalCatalogClient
    return client ~= nil and client.ConfirmImport ~= nil and client.ConfirmImport() or false
end

function Store.Snapshot(player)
    local C = YeseMarket.Const or {}
    local economy = bucket(C.ECONOMY_KEY)
    local day = economy.day
    local playerState = copyValue(YeseMarket.PlayerData and YeseMarket.PlayerData(player) or {})
    local snapshot = {
        economy = economy,
        stats = bucket(C.STATS_KEY),
        trade = bucket(C.TRADE_KEY),
        auctions = bucket(C.AUCTION_KEY),
        player = playerState,
        goods = dynamicRows(YeseMarket.GetMarketGoods, YeseMarket.DynamicGoods, day),
        recycleGoods = dynamicRows(YeseMarket.GetRecycleGoods, YeseMarket.DynamicRecycleGoods, day),
        mewGoods = dynamicRows(YeseMarket.GetMewMarketGoods, YeseMarket.DynamicMewGoods, day),
        emoteRotation = copyValue(YeseMarket.EmoteRotation or (YeseMarket.ManagedCatalog and YeseMarket.ManagedCatalog.CurrentRotationMeta and YeseMarket.ManagedCatalog.CurrentRotationMeta()) or nil),
        vehicles = copyValue(YeseMarket.Vehicles or {}),
        vehicleServices = copyValue(YeseMarket.VehicleServices or {}),
        vehicleGoods = copyValue(YeseMarket.VehicleGoods or {}),
        animals = copyValue(YeseMarket.Animals or {}),
        furnitureCatalog = copyValue(YeseMarket.FurnitureGoods or {}),
        managedCatalog = Store.ManagedCatalogView(),
        animalCatalog = Store.AnimalCatalogView(),
        adminAccounts = { rows = copyValue(YeseMarket.AdminAccountRows or {}) },
    }
    return snapshot
end

function Store.Status(player)
    local C = YeseMarket.Const or {}
    local economy = YeseMarket.DataBucket and YeseMarket.DataBucket(C.ECONOMY_KEY) or {}
    local playerState = YeseMarket.PlayerData and YeseMarket.PlayerData(player) or {}
    return {
        coins = math.max(0, math.floor(tonumber(playerState.coins) or 0)),
        mewCoins = math.max(0, math.floor(tonumber(playerState.mewCoins) or 0)),
        fuelPrice = tonumber(economy.fuelPrice) or 0,
    }
end

function Store.Copy(value)
    return copyValue(value)
end


function Store.IsEmoteUnlocked(emoteId)
    if YeseMarket.IsEmoteUnlocked then
        return YeseMarket.IsEmoteUnlocked(emoteId) == true
    end
    return false
end

function Store.EmoteEntitlementsVersion()
    local state = YeseMarket.EmoteEntitlements
    return type(state) == "table" and (tonumber(state.version) or 0) or 0
end

return Store
