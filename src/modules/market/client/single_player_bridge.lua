require "MewrenTrading/settings"
require "MewrenTrading/catalog"
require "MewrenTrading/protocol"

YeseMarket = YeseMarket or {}
if YeseMarket.SinglePlayerLoaded then
    return
end
YeseMarket.SinglePlayerLoaded = true

local P = YeseMarket.Protocol or { Module = "YeseMarket", C2S = {}, S2C = {} }
local C2S = P.C2S or {}
local function isMpClient()
    return isClient and isClient()
end

function YeseMarket.IsSinglePlayer()
    return not isMpClient()
end

local function loadServerModules()
    if YeseMarket.SinglePlayerServerLoaded then
        return true
    end

    local modules = {
        "MewrenTrading/server_settings",
        "MewrenTrading/server_runtime",
        "MewrenTrading/economy_service",
        "MewrenTrading/trait_service",
        "MewrenTrading/trait_restore_service",
        "MewrenTrading/skill_restore_service",
        "MewrenTrading/scratch_service",
        "MewrenTrading/mystery_box_service",
        "MewrenTrading/catalog_service",
        "MewrenTrading/catalog_transfer",
        "MewrenTrading/state_sync",
        "MewrenTrading/trade_service",
        "MewrenTrading/auction_service",
        "MewrenTrading/vehicle_service",
        "MewrenTrading/animal_service",
        "MewrenTrading/fuel_service",
        "MewrenTrading/extra_life_service",
        "MewrenTrading/admin_commands",
        "MewrenTrading/mew_currency_service",
        "MewrenTrading/mew_market_service",
        "MewrenTrading/redeem_code_service",
    }

    for _, moduleName in ipairs(modules) do
        local ok, err = pcall(require, moduleName)
        if not ok then
            print(string.format("[YeseMarket][SP] failed to load %s: %s", tostring(moduleName), tostring(err)))
            return false
        end
    end

    if not YeseMarketServer then
        print("[YeseMarket][SP] server runtime unavailable")
        return false
    end

    YeseMarketServer.SendToPlayer = function(player, command, args)
        if YeseMarket.HandleServerCommand then
            YeseMarket.HandleServerCommand(command, args or {}, player)
        end
    end

    YeseMarket.SinglePlayerServerLoaded = true
    return true
end

local handlers = nil

local function buildHandlers()
    if handlers then
        return handlers
    end
    handlers = {
        [C2S.RequestRedeemAdmin] = YeseMarketServer.RequestRedeemAdmin,
        [C2S.CreateRedeemBatch] = YeseMarketServer.CreateRedeemBatch,
        [C2S.SaveRedeemTemplate] = YeseMarketServer.SaveRedeemTemplate,
        [C2S.SetRedeemStatus] = YeseMarketServer.SetRedeemStatus,
        [C2S.RedeemCode] = YeseMarketServer.RedeemCode,
        [C2S.AdjustAdminMewCoins] = YeseMarketServer.AdjustAdminMewCoins,
        [C2S.RequestMewLedgerPage] = YeseMarketServer.RequestMewLedgerPage,
        [C2S.RequestAdminAccounts] = YeseMarketServer.RequestAdminAccounts,
        [C2S.RequestState] = function(player)
            YeseMarketServer.SendScopedState(player)
            if YeseMarketServer.SendEmoteEntitlements then
                YeseMarketServer.SendEmoteEntitlements(player)
            end
        end,
        [C2S.RequestTradePage] = YeseMarketServer.RequestTradePage,
        [C2S.BuyGoods] = YeseMarketServer.BuyGoods,
    [C2S.BuyMewMarket] = YeseMarketServer.BuyMewMarket,
    [C2S.RequestEmoteEntitlements] = YeseMarketServer.SendEmoteEntitlements,
        [C2S.Recycle] = YeseMarketServer.Recycle,
        [C2S.RecycleAllToday] = YeseMarketServer.RecycleAllToday,
        [C2S.BuyVehicle] = YeseMarketServer.BuyVehicle,
        [C2S.BuyAnimal] = YeseMarketServer.BuyAnimal,
        [C2S.SpawnVehicle] = YeseMarketServer.SpawnVehicle,
        [C2S.RepairVehiclePart] = YeseMarketServer.RepairVehiclePart,
        [C2S.ChangeVehicleSkin] = YeseMarketServer.ChangeVehicleSkin,
        [C2S.AddVehiclePoolItem] = YeseMarketServer.AddVehiclePoolItem,
        [C2S.RemoveVehiclePoolItem] = YeseMarketServer.RemoveVehiclePoolItem,
        [C2S.ExportVehiclePool] = YeseMarketServer.ExportVehiclePool,
        [C2S.ImportVehiclePool] = YeseMarketServer.ImportVehiclePool,
        [C2S.SetVehicleCatalogEntry] = YeseMarketServer.SetVehicleCatalogEntry,
        [C2S.BatchSetVehicleCatalogEntries] = YeseMarketServer.BatchSetVehicleCatalogEntries,
        [C2S.SetAdminPriceOverride] = YeseMarketServer.SetAdminPriceOverride,
        [C2S.ClearAdminPriceOverride] = YeseMarketServer.ClearAdminPriceOverride,
        [C2S.RequestManagedCatalog] = YeseMarketServer.RequestManagedCatalog,
        [C2S.RequestManagedCatalogPage] = YeseMarketServer.RequestManagedCatalogPage,
        [C2S.RequestVehicleCatalogPage] = YeseMarketServer.RequestVehicleCatalogPage,
        [C2S.SaveManagedCatalogItem] = YeseMarketServer.SaveManagedCatalogItem,
        [C2S.RemoveManagedCatalogItem] = YeseMarketServer.RemoveManagedCatalogItem,
        [C2S.BatchSaveManagedCatalogItems] = YeseMarketServer.BatchSaveManagedCatalogItems,
        [C2S.BatchRemoveManagedCatalogItems] = YeseMarketServer.BatchRemoveManagedCatalogItems,
        [C2S.ExportManagedCatalog] = YeseMarketServer.ExportManagedCatalog,
        [C2S.PreviewManagedCatalogImport] = YeseMarketServer.PreviewManagedCatalogImport,
        [C2S.ConfirmManagedCatalogImport] = YeseMarketServer.ConfirmManagedCatalogImport,
        [C2S.RequestAnimalCatalog] = YeseMarketServer.RequestAnimalCatalog,
        [C2S.SaveAnimalCatalogEntry] = YeseMarketServer.SaveAnimalCatalogEntry,
        [C2S.BatchSaveAnimalCatalogEntries] = YeseMarketServer.BatchSaveAnimalCatalogEntries,
        [C2S.ExportAnimalCatalog] = YeseMarketServer.ExportAnimalCatalog,
        [C2S.PreviewAnimalCatalogImport] = YeseMarketServer.PreviewAnimalCatalogImport,
        [C2S.ConfirmAnimalCatalogImport] = YeseMarketServer.ConfirmAnimalCatalogImport,
        [C2S.BuyFurniture] = YeseMarketServer.BuyFurniture,
        [C2S.SaveFurnitureCatalogEntry] = YeseMarketServer.SaveFurnitureCatalogEntry,
        [C2S.RemoveFurnitureCatalogEntry] = YeseMarketServer.RemoveFurnitureCatalogEntry,
        [C2S.BatchSaveFurnitureCatalogEntries] = YeseMarketServer.BatchSaveFurnitureCatalogEntries,
        [C2S.ExportFurnitureCatalog] = YeseMarketServer.ExportFurnitureCatalog,
        [C2S.ImportFurnitureCatalog] = YeseMarketServer.ImportFurnitureCatalog,
        [C2S.DepositMoney] = YeseMarketServer.DepositMoney,
        [C2S.FuelPumpPrepay] = YeseMarketServer.FuelPumpPrepay,
        [C2S.FuelPumpSettle] = YeseMarketServer.FuelPumpSettle,
        [C2S.ConsumeExtraLife] = YeseMarketServer.ConsumeExtraLife,
        [C2S.RollRandomTrait] = YeseMarketServer.RollRandomTrait,
        [C2S.RerollRandomTrait] = YeseMarketServer.RerollRandomTrait,
        [C2S.ConfirmTraitRoll] = YeseMarketServer.ConfirmTraitRoll,
        [C2S.CancelTraitRoll] = YeseMarketServer.CancelTraitRoll,
        [C2S.RemoveTrait] = YeseMarketServer.RemoveTrait,
        [C2S.StoreTraitSnapshot] = YeseMarketServer.StoreTraitSnapshot,
        [C2S.RestoreTraitSnapshot] = YeseMarketServer.RestoreTraitSnapshot,
        [C2S.StoreSkillRestorePool] = YeseMarketServer.StoreSkillRestorePool,
        [C2S.RestoreSkillPool] = YeseMarketServer.RestoreSkillPool,
        [C2S.RestoreRecipePool] = YeseMarketServer.RestoreRecipePool,
        [C2S.SettleScratchTicket] = YeseMarketServer.SettleScratchTicket,
        [C2S.RedeemScratchWinner] = YeseMarketServer.RedeemScratchWinner,
        [C2S.RecycleScratchLosers] = YeseMarketServer.RecycleScratchLosers,
        [C2S.OpenMysteryBox] = YeseMarketServer.OpenMysteryBox,
        [C2S.ClaimPendingItems] = YeseMarketServer.ClaimPendingItems,
        [C2S.ClaimAllPendingItems] = YeseMarketServer.ClaimAllPendingItems,
    }
    return handlers
end

local multiplayerOnlyCommands = {
    [C2S.ListItem] = true,
    [C2S.BuyTrade] = true,
    [C2S.CancelTrade] = true,
    [C2S.CreateBuyOrder] = true,
    [C2S.CancelBuyOrder] = true,
    [C2S.FulfillBuyOrder] = true,
    [C2S.TransferCoins] = true,
    [C2S.CreateAuction] = true,
    [C2S.BidAuction] = true,
    [C2S.CancelAuction] = true,
}

function YeseMarket.InitializeSinglePlayerBackend(player, sendState)
    if not YeseMarket.IsSinglePlayer or not YeseMarket.IsSinglePlayer() then
        return false
    end
    if not loadServerModules() then
        return false
    end

    local firstInit = YeseMarket.SinglePlayerBackendInitialized ~= true
    if firstInit then
        print("[MewrenSurvivorMarket] v" .. tostring(YeseMarket.ReleaseVersion) .. ": daily markets and trait backup loaded (SP)")
        if YeseMarket.ApplySandboxOptions then
            YeseMarket.ApplySandboxOptions()
        end
        if YeseMarketServer.PreloadAuthoritativeBuckets then
            YeseMarketServer.PreloadAuthoritativeBuckets()
        end
        YeseMarketServer.NormalizeServerData()
        if not YeseMarketServer.NormalizeAnimalCatalog() then
            print("[YeseMarket][SP] animal catalog normalization failed")
        end
        if YeseMarketServer.RecoverManagedCatalogTransfer then
            local _, recoveryError = YeseMarketServer.RecoverManagedCatalogTransfer()
            if recoveryError ~= nil then
                print("[YeseMarket][SP] managed catalog recovery failed: " .. tostring(recoveryError))
            end
        end
        if YeseMarketServer.RecoverAnimalCatalogTransfer then
            local _, recoveryError = YeseMarketServer.RecoverAnimalCatalogTransfer()
            if recoveryError ~= nil then
                print("[YeseMarket][SP] animal catalog recovery failed: " .. tostring(recoveryError))
            end
        end
        YeseMarketServer.SyncVehiclePool()
        YeseMarketServer.RollEconomy(true)

        if YeseMarketServer.ExpireTradeListings then
            YeseMarketServer.ExpireTradeListings()
        end
        YeseMarket.SinglePlayerBackendInitialized = true
    else
        YeseMarketServer.RollEconomy(false)

        if YeseMarketServer.ExpireTradeListings then
            YeseMarketServer.ExpireTradeListings()
        end
    end

    if sendState == nil then
        sendState = true
    end
    if sendState and player and YeseMarketServer.SendScopedState then
        YeseMarketServer.SendScopedState(player)
    end
    return true
end

function YeseMarket.DispatchSinglePlayerCommand(command, args)
    if not YeseMarket.IsSinglePlayer or not YeseMarket.IsSinglePlayer() then
        return false
    end
    if multiplayerOnlyCommands[command] then
        return false
    end
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not player then
        return false
    end
    if not loadServerModules() then
        return false
    end

    local commandHandlers = buildHandlers()
    local handler = commandHandlers[command]
    if not handler then
        return false
    end

    YeseMarketServer.BeginTransmitBatch()
    local ok, err = pcall(function()
        YeseMarketServer.RollEconomy(false)

        if YeseMarketServer.ExpireTradeListings then
            YeseMarketServer.ExpireTradeListings()
        end
        YeseMarketServer.CommandEconomyRolled = true
        YeseMarketServer.StateSentInCommand = false
        handler(player, args or {})
        if not YeseMarketServer.StateSentInCommand then
            YeseMarketServer.SendScopedState(player)
        end
        YeseMarketServer.StateSentInCommand = false
    end)
    YeseMarketServer.CommandEconomyRolled = false
    YeseMarketServer.EndTransmitBatch()

    if not ok then
        print(string.format("[YeseMarket][SP] command '%s' failed: %s", tostring(command), tostring(err)))
        return false
    end
    return true
end

local function localPlayer()
    return getSpecificPlayer and getSpecificPlayer(0) or nil
end

local function refreshSinglePlayerState(player)
    player = player or localPlayer()
    if player and YeseMarketServer and YeseMarketServer.SendScopedState then
        YeseMarketServer.SendScopedState(player)
    end
end

local function onSinglePlayerDay()
    if not YeseMarket.IsSinglePlayer or not YeseMarket.IsSinglePlayer() then
        return
    end
    if not loadServerModules() then
        return
    end
    local ok, err = pcall(function()
        YeseMarketServer.RollEconomy(true)

        if YeseMarketServer.ExpireTradeListings then
            YeseMarketServer.ExpireTradeListings()
        end
        refreshSinglePlayerState()
    end)
    if not ok then
        print("[YeseMarket][SP] daily refresh failed: " .. tostring(err))
    end
end

local function onSinglePlayerMarketMaintenanceTimer()
    if not YeseMarket.IsSinglePlayer or not YeseMarket.IsSinglePlayer() then
        return
    end
    if not loadServerModules() then
        return
    end
    local ok, err = pcall(function()
        local drew = false -- lottery retired; only market maintenance remains
        local expired = YeseMarketServer.ExpireTradeListings and YeseMarketServer.ExpireTradeListings()
        if drew then
            YeseMarketServer.RollEconomy(false)
        end
        if drew or expired then
            refreshSinglePlayerState()
        end
    end)
    if not ok then
        print("[YeseMarket][SP] market maintenance failed: " .. tostring(err))
    end
end

local function onSinglePlayerHitZombie(zombie, attacker, bodyPart, weapon)
    if not YeseMarket.IsSinglePlayer or not YeseMarket.IsSinglePlayer() then
        return
    end
    if not loadServerModules() then
        return
    end

    local ok, err = pcall(function()
        YeseMarketServer.MarkZombieKillRewardAttacker(zombie, attacker)
    end)
    if not ok then
        print("[YeseMarket][SP] zombie hit reward marker failed: " .. tostring(err))
    end
end

local function onSinglePlayerZombieDead(zombie)
    if not YeseMarket.IsSinglePlayer or not YeseMarket.IsSinglePlayer() then
        return
    end
    if not loadServerModules() then
        return
    end
    local ok, err = pcall(function()
        YeseMarketServer.RewardZombieKill(zombie)
    end)
    if not ok then
        print("[YeseMarket][SP] zombie reward failed: " .. tostring(err))
    end
end

if Events.EveryDays then
    Events.EveryDays.Add(onSinglePlayerDay)
end
if Events.EveryTenMinutes then
    Events.EveryTenMinutes.Add(onSinglePlayerMarketMaintenanceTimer)
end
if Events.OnHitZombie then
    Events.OnHitZombie.Add(onSinglePlayerHitZombie)
end
if Events.OnZombieDead then
    Events.OnZombieDead.Add(onSinglePlayerZombieDead)
end
