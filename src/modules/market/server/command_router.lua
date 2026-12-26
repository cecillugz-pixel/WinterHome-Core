-- B42 also loads server Lua on MP clients; do not register server timers there.
if isClient and isClient() then return end

require "MewrenTrading/server_settings"
require "MewrenTrading/protocol"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/trait_service"
require "MewrenTrading/trait_restore_service"
require "MewrenTrading/skill_restore_service"
require "MewrenTrading/scratch_service"
require "MewrenTrading/mystery_box_service"
require "MewrenTrading/catalog_service"
require "MewrenTrading/state_sync"
require "MewrenTrading/trade_service"
require "MewrenTrading/auction_service"
require "MewrenTrading/vehicle_service"
require "MewrenTrading/animal_service"
require "MewrenTrading/furniture_service"
require "MewrenTrading/fuel_service"
require "MewrenTrading/extra_life_service"
require "MewrenTrading/admin_commands"
require "MewrenTrading/mew_currency_service"
require "MewrenTrading/mew_market_service"
require "MewrenTrading/redeem_code_service"

if YeseMarketServer.EventsLoaded then
    return
end
YeseMarketServer.EventsLoaded = true
local P = (YeseMarket and YeseMarket.Protocol) or { Module = "YeseMarket", C2S = {} }
local C2S = P.C2S or {}

local function persistAuthoritativeBuckets()
    local fn = YeseMarketServer.PersistDirtyBuckets or YeseMarketServer.PersistAllBuckets
    if fn then
        local ok, pOk, pErr = pcall(fn)
        if not ok then
            print(string.format("[YeseMarket] authoritative state persist crashed: %s", tostring(pOk)))
            return false, tostring(pOk)
        end
        if pOk == false then
            print(string.format("[YeseMarket] authoritative state persist failed: %s", tostring(pErr)))
            return false, tostring(pErr)
        end
    end
    if YeseMarketServer.HasPersistFailure and YeseMarketServer.HasPersistFailure()
            and YeseMarketServer.RecoverFailedShardedMeta then
        local okM, mOk, mErr = pcall(YeseMarketServer.RecoverFailedShardedMeta)
        if not okM then
            print(string.format("[YeseMarket] sharded meta recovery crashed: %s", tostring(mOk)))
            return false, tostring(mOk)
        end
        if mOk == false then
            print(string.format("[YeseMarket] sharded meta recovery failed: %s", tostring(mErr)))
            return false, tostring(mErr)
        end
    end
    return true, nil
end

local function expireTradeListings()
    if YeseMarketServer.MaybeProcessTradeExpiryIndex then
        local ok, err = pcall(function()
            YeseMarketServer.MaybeProcessTradeExpiryIndex()
        end)
        if not ok then
            print(string.format("[YeseMarket] trade listing expiry failed: %s", tostring(err)))
        end
    end
end

local function onTradeExpiryTick()
    if YeseMarketServer.HasPersistFailure and YeseMarketServer.HasPersistFailure() then
        return
    end
    expireTradeListings()
end

local function settleAuctions()
    if YeseMarketServer.SettleAuctions then
        local ok, err = pcall(function()
            YeseMarketServer.SettleAuctions()
        end)
        if not ok then
            print(string.format("[YeseMarket] auction settle failed: %s", tostring(err)))
        end
    end
end

local handlers = {
    [C2S.RequestRedeemAdmin] = YeseMarketServer.RequestRedeemAdmin,
    [C2S.CreateRedeemBatch] = YeseMarketServer.CreateRedeemBatch,
    [C2S.SaveRedeemTemplate] = YeseMarketServer.SaveRedeemTemplate,
    [C2S.SetRedeemStatus] = YeseMarketServer.SetRedeemStatus,
    [C2S.RedeemCode] = YeseMarketServer.RedeemCode,
        [C2S.AdjustAdminMewCoins] = YeseMarketServer.AdjustAdminMewCoins,
        [C2S.RequestMewLedgerPage] = YeseMarketServer.RequestMewLedgerPage,

    [C2S.RequestState] = function(player)
        YeseMarketServer.SendScopedState(player)
    end,
    [C2S.RequestTradePage] = YeseMarketServer.RequestTradePage,
    [C2S.BuyGoods] = YeseMarketServer.BuyGoods,
    [C2S.BuyMewMarket] = YeseMarketServer.BuyMewMarket,
    [C2S.Recycle] = YeseMarketServer.Recycle,
    [C2S.RecycleAllToday] = YeseMarketServer.RecycleAllToday,
    [C2S.BuyVehicle] = YeseMarketServer.BuyVehicle,
    [C2S.BuyAnimal] = YeseMarketServer.BuyAnimal,
    [C2S.ListItem] = YeseMarketServer.ListItem,
    [C2S.BuyTrade] = YeseMarketServer.BuyTrade,
    [C2S.CancelTrade] = YeseMarketServer.CancelTrade,
    [C2S.CreateBuyOrder] = YeseMarketServer.CreateBuyOrder,
    [C2S.CancelBuyOrder] = YeseMarketServer.CancelBuyOrder,
    [C2S.FulfillBuyOrder] = YeseMarketServer.FulfillBuyOrder,
    [C2S.ClaimPendingItems] = YeseMarketServer.ClaimPendingItems,
    [C2S.ClaimAllPendingItems] = YeseMarketServer.ClaimAllPendingItems,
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
    [C2S.RequestAdminAccounts] = YeseMarketServer.RequestAdminAccounts,
    [C2S.ExportAdminAccounts] = YeseMarketServer.ExportAdminAccounts,
    [C2S.RequestAdminAccountFlowPage] = YeseMarketServer.RequestAdminAccountFlowPage,
    [C2S.AdjustAdminBalance] = YeseMarketServer.AdjustAdminBalance,
    [C2S.AdminDelistTrade] = YeseMarketServer.AdminDelistTrade,
    [C2S.AdminDelistBuyOrder] = YeseMarketServer.AdminDelistBuyOrder,
    [C2S.DepositMoney] = YeseMarketServer.DepositMoney,
    [C2S.TransferCoins] = YeseMarketServer.TransferCoins,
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
    [C2S.CreateAuction] = YeseMarketServer.CreateAuction,
    [C2S.BidAuction] = YeseMarketServer.BidAuction,
    [C2S.CancelAuction] = YeseMarketServer.CancelAuction,
}

-- 每玩家命令节流：高频重放刷不了钱（服务端重校验），但广播型命令可被放大成全服流量
local COMMAND_MIN_INTERVAL_MS = 200
local REQUEST_STATE_MIN_INTERVAL_MS = 1000
local lastCommandAt = {}

local function onClientCommand(module, command, player, args)
    if module ~= (P.Module or "YeseMarket")
            or type(command) ~= "string"
            or command == ""
            or not YeseMarketServer.IsPlayerObject(player) then
        return
    end
    args = YeseMarketServer.CommandArgs and YeseMarketServer.CommandArgs(args) or (type(args) == "table" and args or {})

    -- 触发节流的命令静默丢弃：不回复、不广播，不给攻击者反馈放大
    local throttleKey = YeseMarketServer.PlayerKey and YeseMarketServer.PlayerKey(player) or nil
    local nowMs = getTimestampMs and getTimestampMs() or nil
    if throttleKey and nowMs then
        local bucketKey = throttleKey
        local minInterval = COMMAND_MIN_INTERVAL_MS
        if command == C2S.RedeemCode then
            bucketKey = throttleKey .. ":redeem"
            minInterval = 1200
        elseif command == C2S.RequestRedeemAdmin then
            bucketKey = throttleKey .. ":redeemAdmin"
            minInterval = 600
        elseif command == C2S.RequestState then
            minInterval = REQUEST_STATE_MIN_INTERVAL_MS
        elseif command == C2S.RequestMewLedgerPage then
            bucketKey = throttleKey .. ":mewLedger"
        elseif command == C2S.RequestAdminAccounts then
            bucketKey = throttleKey .. ":adminAccounts"
        elseif command == C2S.RequestTradePage then
            bucketKey = throttleKey .. ":tradePage"
        elseif command == C2S.RequestManagedCatalogPage then
            bucketKey = throttleKey .. ":managedCatalogPage"
        elseif command == C2S.RequestVehicleCatalogPage then
            bucketKey = throttleKey .. ":vehicleCatalogPage"
        end
        local lastAt = lastCommandAt[bucketKey]
        if lastAt and nowMs - lastAt < minInterval then
            return
        end
        lastCommandAt[bucketKey] = nowMs
    end

    -- P0-02: Fail closed on mutating commands if a previous authoritative bucket persist failed.
    local isReadOnlyCmd = (command == C2S.RequestState or command == C2S.RequestMewLedgerPage
        or command == C2S.RequestAdminAccounts or command == C2S.RequestTradePage
        or command == C2S.RequestManagedCatalogPage or command == C2S.RequestVehicleCatalogPage
        or command == C2S.RequestRedeemAdmin)
    local hasLock = (YeseMarketServer.HasPersistFailure and YeseMarketServer.HasPersistFailure()) or (YeseMarketServer.PersistFailure ~= nil)
    if hasLock and not isReadOnlyCmd then
        local pf = YeseMarketServer.PersistFailure or {}
        print(string.format("[YeseMarket] blocked command '%s' due to storage persist lock (%s: %s)",
            tostring(command), tostring(pf.key), tostring(pf.err)))
        if YeseMarketServer.SendNotice then
            pcall(YeseMarketServer.SendNotice, player, "IGUI_YeseMarket_StorageLocked", true)
        end
        return
    end

    YeseMarketServer.BeginTransmitBatch()
    local needScopedState = false
    local ok, err = pcall(function()
        YeseMarketServer.RollEconomy(false)

        expireTradeListings()
        settleAuctions()
        YeseMarketServer.CommandEconomyRolled = true

        local handler = handlers[command]
        if handler then
            YeseMarketServer.StateSentInCommand = false
            local handled, handledErr = pcall(function()
                handler(player, args)
            end)
            if not handled then
                print(string.format("[YeseMarket] command '%s' failed: %s", tostring(command), tostring(handledErr)))
            end
            if not YeseMarketServer.StateSentInCommand then
                needScopedState = true
            end
            YeseMarketServer.StateSentInCommand = false
        else
            print(string.format("[YeseMarket] unknown client command: %s", tostring(command)))
        end
    end)
    YeseMarketServer.CommandEconomyRolled = false
    -- Authoritative market buckets are deferred to OnSave/EveryDays; flushOk stays true unless a non-deferred path fails.
    local flushOk, flushErr = YeseMarketServer.EndTransmitBatch()
    if flushOk == false then
        if YeseMarketServer.RecordPersistFailure and not YeseMarketServer.HasPersistFailure() then
            YeseMarketServer.RecordPersistFailure("command:" .. tostring(command), flushErr or "batch_flush_failed")
        end
        print(string.format("[YeseMarket] CRITICAL: command '%s' persist failed: %s", tostring(command), tostring(flushErr)))
        if YeseMarketServer.SendNotice then
            pcall(YeseMarketServer.SendNotice, player, "IGUI_YeseMarket_StorageLocked", true)
        end
    elseif needScopedState then
        pcall(YeseMarketServer.SendScopedState, player)
    end
    if not ok then
        print(string.format("[YeseMarket] command dispatch crashed: %s", tostring(err)))
    end
end

-- One-time compatibility cleanup for old saves; NO buy/cancel/refund.
-- Previously queued automation is retired; existing listings remain tradable.
local function clearRetiredListingAutomationState()
    local C = YeseMarketServer.Const
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    if type(trades) ~= "table" then return end
    local changed = trades.lowPriceRecycleQueue ~= nil
    trades.lowPriceRecycleQueue = nil
    for _, listing in ipairs(type(trades.list) == "table" and trades.list or {}) do
        if type(listing) == "table" then
            if listing.lowPriceRecycleVersion ~= nil or listing.lowPriceRecycleDueAt ~= nil then
                changed = true
                listing.lowPriceRecycleVersion = nil
                listing.lowPriceRecycleDueAt = nil
                if YeseMarketServer.SaveListingRecord then
                    local okS, sErr = YeseMarketServer.SaveListingRecord(listing, trades)
                    if not okS then
                        print(string.format("[YeseMarket][CRITICAL] failed saving retired listing cleanup L-%s: %s", tostring(listing.id), tostring(sErr)))
                    end
                end
            end
        end
    end
    if changed then
        YeseMarketServer.Transmit(C.TRADE_KEY)
        print("[YeseMarket] retired listing automation metadata cleared; listings preserved")
    end
end

local function onServerStart()
    print("[MewrenSurvivorMarket] v" .. tostring(YeseMarket.ReleaseVersion) .. ": daily markets and trait backup loaded")
    local managedCatalogRecovered = false
    -- 世界已初始化（ItemPickerJava.Parse 完毕、全部 mod 脚本/掉落表就绪），
    -- 重建物品资格缓存，替换 mod 加载期构建的不完整版本
    if YeseMarket.ManagedCatalog and YeseMarket.ManagedCatalog.RefreshEligibleFullTypes then
        YeseMarket.ManagedCatalog.RefreshEligibleFullTypes()
    end
    if YeseMarket.ApplySandboxOptions then
        YeseMarket.ApplySandboxOptions()
    end
    if YeseMarketServer.PreloadAuthoritativeBuckets then
        YeseMarketServer.PreloadAuthoritativeBuckets()
    end
    YeseMarketServer.NormalizeServerData()
    clearRetiredListingAutomationState()
    if not YeseMarketServer.NormalizeAnimalCatalog() then
        print("[YeseMarket] animal catalog normalization failed")
    end
    if YeseMarketServer.RecoverManagedCatalogTransfer then
        local recovered, recoveryError = YeseMarketServer.RecoverManagedCatalogTransfer()
        if recoveryError ~= nil then
            print(string.format("[YeseMarket] managed catalog recovery failed: %s", tostring(recoveryError)))
        elseif recovered then
            managedCatalogRecovered = true
        end
    end
    if YeseMarketServer.RecoverAnimalCatalogTransfer then
        local _, recoveryError = YeseMarketServer.RecoverAnimalCatalogTransfer()
        if recoveryError ~= nil then
            print(string.format("[YeseMarket] animal catalog recovery failed: %s", tostring(recoveryError)))
        end
    end
    YeseMarketServer.SyncVehiclePool()
    YeseMarketServer.RollEconomy(true)

    expireTradeListings()
    if YeseMarketServer.PruneSettledBuyOrders then YeseMarketServer.PruneSettledBuyOrders() end
    if YeseMarketServer.SweepStaleAccountFlowLedgers then
        local okSweep = pcall(YeseMarketServer.SweepStaleAccountFlowLedgers)
        if okSweep and YeseMarketServer.AccountFlowLedgerNow then
            YeseMarketServer.LastLedgerSweepAt = YeseMarketServer.AccountFlowLedgerNow()
        end
    end
    settleAuctions()
    if managedCatalogRecovered then
        YeseMarketServer.BroadcastSharedState()
    end
    persistAuthoritativeBuckets()
end

local function onInitGlobalModData(isNewGame)
    local okMig, migMod = pcall(require, "Core/WH_StorageMigration")
    if okMig and type(migMod) == "table" and type(migMod.ensureStartupMigration) == "function" then
        local okCall, migOk, migErr = pcall(migMod.ensureStartupMigration)
        if not okCall or not migOk then
            error("[YeseMarket] startup migration failed; aborting preload: " .. tostring(okCall and migErr or migOk))
        end
    end
    if YeseMarketServer.PreloadAuthoritativeBuckets then
        YeseMarketServer.PreloadAuthoritativeBuckets()
    end
end

local function onZombieDead(zombie)
    YeseMarketServer.RewardZombieKill(zombie)
end

local function onHitZombie(zombie, attacker, bodyPart, weapon)
    YeseMarketServer.MarkZombieKillRewardAttacker(zombie, attacker)
end

local function onSave()
    persistAuthoritativeBuckets()
end

local function onReceiveGlobalModData(key, data)
    if YeseMarketServer.IsAuthoritativeDataKey and YeseMarketServer.IsAuthoritativeDataKey(key) then
        key = tostring(key or "")
        -- Native packet parsing only emits this event. Ignore its detached, untrusted table.
        print(string.format("[YeseMarket] ignored external GlobalModData update for authoritative key: %s", tostring(key)))
    end
end

local function onMarketMaintenanceTimer()
    if YeseMarketServer.HasPersistFailure and YeseMarketServer.HasPersistFailure() then
        print("[YeseMarket] market maintenance paused due to global storage persist failure; retrying dirty bucket persist")
        persistAuthoritativeBuckets()
        return
    end
    local ok, err = pcall(function()
        local drew = false -- lottery retired; only market maintenance remains
        expireTradeListings()
        if YeseMarketServer.PruneSettledBuyOrders then YeseMarketServer.PruneSettledBuyOrders() end
        if YeseMarketServer.AccountFlowLedgerNow and YeseMarketServer.SweepStaleAccountFlowLedgers then
            local nowSec = YeseMarketServer.AccountFlowLedgerNow()
            local lastAt = tonumber(YeseMarketServer.LastLedgerSweepAt) or 0
            if nowSec > 0 and (lastAt <= 0 or nowSec - lastAt >= 3600) then
                local okSweep = pcall(YeseMarketServer.SweepStaleAccountFlowLedgers)
                if okSweep then YeseMarketServer.LastLedgerSweepAt = nowSec end
            end
        end
        settleAuctions()
        if drew then
            YeseMarketServer.RollEconomy(false)
            YeseMarketServer.CommandEconomyRolled = true
            YeseMarketServer.BroadcastSharedState()
            YeseMarketServer.BroadcastPlayerState()
        end
    end)
    YeseMarketServer.CommandEconomyRolled = false
    if not ok then
        print(string.format("[YeseMarket] market maintenance failed: %s", tostring(err)))
    end
    persistAuthoritativeBuckets()
end

if Events.OnServerStarted then
    Events.OnServerStarted.Add(onServerStart)
end
if Events.OnInitGlobalModData then
    Events.OnInitGlobalModData.Add(onInitGlobalModData)
end
Events.OnClientCommand.Add(onClientCommand)
if Events.OnSave then
    Events.OnSave.Add(onSave)
end
if Events.OnReceiveGlobalModData then
    Events.OnReceiveGlobalModData.Add(onReceiveGlobalModData)
end
if Events.EveryTenMinutes then
    Events.EveryTenMinutes.Add(onMarketMaintenanceTimer)
end
local okRt, rt = pcall(require, "Core/WH_Runtime")
if okRt and type(rt) == "table" and type(rt.registerTask) == "function" then
    if type(rt.onStartupRetry) == "function" then
        rt.onStartupRetry(function() return rt.registerTask("trading_expiry", 1000, onTradeExpiryTick) end)
    else
        rt.registerTask("trading_expiry", 1000, onTradeExpiryTick)
    end
elseif Events.OnTick then
    Events.OnTick.Add(onTradeExpiryTick)
end
if Events.EveryDays then
    Events.EveryDays.Add(function()
        if YeseMarketServer.HasPersistFailure and YeseMarketServer.HasPersistFailure() then
            print("[YeseMarket] daily maintenance paused due to global storage persist failure; retrying dirty bucket persist")
            persistAuthoritativeBuckets()
            return
        end
        local ok, err = pcall(function()
            YeseMarketServer.RollEconomy(true)

            settleAuctions()
            YeseMarketServer.CommandEconomyRolled = true
            YeseMarketServer.BroadcastSharedState()
            YeseMarketServer.BroadcastStatsState()
            YeseMarketServer.BroadcastPlayerState()
        end)
        YeseMarketServer.CommandEconomyRolled = false
        if not ok then
            print(string.format("[YeseMarket] daily broadcast failed: %s", tostring(err)))
        end
        persistAuthoritativeBuckets()
    end)
end
if Events.OnZombieDead then
    Events.OnZombieDead.Add(onZombieDead)
end
if Events.OnHitZombie then
    Events.OnHitZombie.Add(onHitZombie)
end
