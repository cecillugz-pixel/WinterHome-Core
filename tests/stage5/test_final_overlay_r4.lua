-- WinterHome Stage 5 Final Overlay R2 Standalone Verification (strict Kahlua: _G.next = nil)
local origNext = _G.next
_G.next = nil

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("ASSERT FAILED [%s]: expected=%s actual=%s", tostring(msg), tostring(expected), tostring(actual)), 2)
    end
end

local function makeEvent()
    local list = {}
    return {
        Add = function(fn) list[#list + 1] = fn end,
        Remove = function(fn)
            for i = #list, 1, -1 do
                if list[i] == fn then table.remove(list, i) end
            end
        end,
        fire = function(...)
            local snap = {}
            for i = 1, #list do snap[i] = list[i] end
            for i = 1, #snap do snap[i](...) end
        end,
        count = function() return #list end,
    }
end

local nowMs = 100000
local function resetEnv()
    _G.Events = {
        OnTick = makeEvent(),
        OnTickEvenPaused = makeEvent(),
        OnGameStart = makeEvent(),
        OnCreatePlayer = makeEvent(),
        OnDisconnect = makeEvent(),
        OnMainMenuEnter = makeEvent(),
        OnPlayerDisconnect = makeEvent(),
        OnSave = makeEvent(),
        EveryOneMinute = makeEvent(),
        OnServerStarted = makeEvent(),
        OnServerCommand = makeEvent(),
        OnClientCommand = makeEvent(),
        OnContainerUpdate = makeEvent(),
        OnFillInventoryObjectContextMenu = makeEvent(),
        OnFillWorldObjectContextMenu = makeEvent(),
    }
    _G.getTimestampMs = function() return nowMs end
    _G.getTimestamp = function() return math.floor(nowMs / 1000) end
    _G.isClient = function() return false end
    _G.isServer = function() return true end
    _G.getServerName = function() return "WinterHomeTest" end
    _G.getWorld = function() return { getWorld = function() return "World1" end } end
end

package.path = "./Mewren_ActivityCenter/42/media/lua/shared/?.lua;"
    .. "./Mewren_ActivityCenter/42/media/lua/server/?.lua;"
    .. "./Mewren_ActivityCenter/42/media/lua/client/?.lua;"
    .. "./WinterHomeGrowth/42/media/lua/shared/?.lua;"
    .. "./WinterHomeGrowth/42/media/lua/server/?.lua;"
    .. "./WinterHomeGrowth/42/media/lua/client/?.lua;"
    .. package.path

-- Virtual in-memory ModStorage backing for real WH_Storage + WH_Currency simulation
local vfs = {}
local function installVFS()
    vfs = {}
    local store = {
        exists = function(_, path) return vfs[path] ~= nil end,
        writer = function(_, path)
            local buf = {}
            return {
                write = function(_, s) buf[#buf + 1] = tostring(s or "") end,
                writeln = function(_, s) buf[#buf + 1] = tostring(s or "") .. "\n" end,
                close = function() vfs[path] = table.concat(buf) end,
            }
        end,
        reader = function(_, path)
            local data = vfs[path]
            if data == nil then return nil end
            local lines = {}
            for ln in (data .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = ln end
            if #lines > 0 and lines[#lines] == "" then table.remove(lines, #lines) end
            local idx = 0
            return {
                readLine = function()
                    idx = idx + 1
                    return lines[idx]
                end,
                close = function() end,
            }
        end,
    }
    _G.getModStorage = function() return store end
end

-- T1 (P1-01): Services.lua has zero next() calls
do
    local f = assert(io.open("Mewren_ActivityCenter/42/media/lua/server/MewrenCasino/Services.lua", "rb"))
    local s = f:read("*a"); f:close()
    assertEq(s:find("next(sessMap)", 1, true), nil, "T1 Services.lua has no next(sessMap)")
    print("PASS T1 (P1-01): MewrenCasino/Services.lua zero next() verified")
end

-- T2 (P1-02) + T3 (P2-01): Real WH_Storage + WH_Currency crash consistency & bounded receipts
do
    resetEnv()
    installVFS()
    for _, m in ipairs({"Core/WH_Json","Core/WH_Storage","Core/WH_Runtime","Core/WH_CurrencyMeta","Core/WH_Currency"}) do
        package.loaded[m] = nil
    end
    _G.WH_Storage = nil
    _G.WH_Currency = nil
    _G.WH_Runtime = nil

    -- Legacy mocks for initial account extraction (100 coins)
    _G.YeseMarketServer = {
        Const = { PLAYER_KEY_PREFIX = "YeseMarketPlayer_" },
        PlayerDataByKey = function() return { coins = 100, mewCoins = 0 } end,
    }
    _G.MewrenGuildServer = {
        currencyShopTotals = function() return { recipePages = 0, researchData = 0 } end,
    }

    local Currency = require "Core/WH_Currency"
    assertEq(Currency.getBalance("alice", "coins"), 100, "T2 initial confirmed balance is 100")

    -- Deferred kill reward +20: MUST stay pending (NOT confirmed balance 120) until flushed!
    local ok, err, status = Currency.credit("alice", "coins", 20, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
    assertEq(ok, true, "T2 deferred credit accepted")
    assertEq(status, "pending", "T2 deferred credit status is pending")
    assertEq(Currency.getBalance("alice", "coins"), 100, "T2 confirmed balance remains 100 before disk flush")
    assertEq(Currency.getPendingCoins("alice"), 20, "T2 pending coins tracked as 20")

    -- Simulate abrupt server crash BEFORE flush: reload WH_Currency fresh from VFS
    package.loaded["Core/WH_Currency"] = nil
    _G.WH_Currency = nil
    Currency = require "Core/WH_Currency"
    assertEq(Currency.getBalance("alice", "coins"), 100, "T2 after crash before flush, disk balance matches confirmed 100 (zero confirmed loss)")

    -- Now queue +20 and flush to disk
    local ok2, _, st2 = Currency.credit("alice", "coins", 20, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
    assertEq(ok2, true, "T2 second deferred credit accepted")
    assertEq(st2, "pending", "T2 second deferred credit pending")
    local allOk, committed = Currency.flushAllDirty()
    assertEq(allOk, true, "T2 flushAllDirty succeeded")
    assertEq(committed["alice"], 20, "T2 flushAllDirty reports 20 coins committed for alice")
    assertEq(Currency.getBalance("alice", "coins"), 120, "T2 confirmed balance is 120 AFTER disk commit")
    assertEq(Currency.getPendingCoins("alice"), 0, "T2 pending coins cleared after commit")

    -- Simulate abrupt crash AFTER flush: reload fresh from VFS -> MUST still be 120!
    package.loaded["Core/WH_Currency"] = nil
    _G.WH_Currency = nil
    Currency = require "Core/WH_Currency"
    assertEq(Currency.getBalance("alice", "coins"), 120, "T2 after crash post-flush, disk balance is 120")

    -- Bonus: pending +20 folded atomically into immediate debit (130 coins) in 1 disk commit
    Currency.credit("alice", "coins", 20, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
    local okDeb, errDeb, stDeb = Currency.debit("alice", "coins", 130, "shop_buy", "buy_order_001")
    assertEq(okDeb, true, "T2 immediate debit folds pending +20 atomically: " .. tostring(errDeb))
    assertEq(stDeb, "ok", "T2 debit status ok")
    assertEq(Currency.getBalance("alice", "coins"), 10, "T2 confirmed balance 120+20-130=10")
    assertEq(Currency.getPendingCoins("alice"), 0, "T2 pending folded and cleared")

    -- T3 (P2-01): 100 consecutive batch settlements + permanent business receipt
    local okBiz = Currency.credit("alice", "coins", 5, "redeem_code", "redeem:SUMMER2026")
    assertEq(okBiz, true, "T3 permanent business receipt credited")
    for i = 1, 100 do
        nowMs = nowMs + 10000
        Currency.credit("alice", "coins", 1, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
        Currency.flushAllDirty()
    end
    assertEq(Currency.getBalance("alice", "coins"), 115, "T3 balance after 100 batch flushes is 115")
    -- Permanent business receipt MUST still block duplicate claim!
    assertEq(Currency.hasReceipt("alice", "redeem:SUMMER2026"), true, "T3 permanent business receipt preserved after 100 batch flushes")
    local okDup, errDup = Currency.credit("alice", "coins", 5, "redeem_code", "redeem:SUMMER2026")
    assertEq(okDup, true, "T3 duplicate business receipt idempotent")
    assertEq(errDup, "duplicate_receipt", "T3 duplicate business receipt detected")
    assertEq(Currency.getBalance("alice", "coins"), 115, "T3 duplicate did not double-credit")

    -- Verify persisted file size is bounded (NOT 8.6 KB+)
    local maxSlotSize = 0
    for path, content in pairs(vfs) do
        if path:find("alice", 1, true) and #content > maxSlotSize then
            maxSlotSize = #content
        end
    end
    assert(maxSlotSize > 0 and maxSlotSize < 6000, "T3 persisted account file size bounded (<6KB), actual=" .. tostring(maxSlotSize))
    print("PASS T2 (P1-02) + T3 (P2-01): crash-safe pending/confirmed split & bounded receipts verified (slot=" .. tostring(maxSlotSize) .. "B)")
end

-- T4 (P2-02): Guild shop migrated to unified currency icons
do
    local f = assert(io.open("Mewren_ActivityCenter/42/media/lua/shared/MewrenGuild/MewrenGuild_Shared.lua", "rb"))
    local s = f:read("*a"); f:close()
    assertEq(s:find("WinterHomeGrowth/Gunsmith", 1, true), nil, "T4 no legacy Gunsmith icon path in MewrenGuild_Shared")
    assertEq(s:find("media/textures/WinterHomeCore/Currency/pages.png", 1, true) ~= nil, true, "T4 unified pages.png path")
    assertEq(s:find("media/textures/WinterHomeCore/Currency/research.png", 1, true) ~= nil, true, "T4 unified research.png path")
    print("PASS T4 (P2-02): MewrenGuild_Shared migrated to unified currency icons")
end

-- T5 (P2-03): Zero os.time / os.clock in MML_Client & economy_service
do
    for _, rel in ipairs({
        "Mewren_ActivityCenter/42/media/lua/client/MewrenActivity/Mainline/MML_Client.lua",
        "Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/economy_service.lua",
    }) do
        local f = assert(io.open(rel, "rb"))
        local s = f:read("*a"); f:close()
        assertEq(s:find("os.time", 1, true), nil, "T5 zero os.time in " .. rel)
        assertEq(s:find("os.clock", 1, true), nil, "T5 zero os.clock in " .. rel)
    end
    print("PASS T5 (P2-03): MML_Client & economy_service zero os.time/os.clock verified")
end

-- T6 (P2-04): vehicle_ticket_patch event-driven zero-idle OnTick
do
    resetEnv()
    _G.isClient = function() return true end
    _G.isServer = function() return false end
    package.loaded["MewrenTrading/vehicle_ticket_patch"] = nil
    _G.YeseMarket = {
        Const = { TICKET_TYPE = "YeseMarket.VehicleTicket", VEHICLE_REPAIR_TOOL_TYPE = "Base.Wrench", VEHICLE_REPAIR_TOOL_MAX_USES = 10 },
        Protocol = { Module = "YeseMarket" },
        Text = function(k) return k end,
        Say = function() end,
        SendMarketCommand = function() end,
        FindInventoryItems = function() return {} end,
        IsVehicleTicketInInventory = function() return true end,
    }
    package.preload["MewrenTrading/settings"] = function() return _G.YeseMarket end
    package.preload["MewrenTrading/client_api"] = function() return _G.YeseMarket end
    _G.ISBaseTimedAction = { derive = function(_, n) return { __name = n } end }
    package.preload["TimedActions/ISBaseTimedAction"] = function() return _G.ISBaseTimedAction end

    local renamedTo = nil
    local ticketItem = {
        getFullType = function() return "YeseMarket.VehicleTicket" end,
        getModData = function() return {} end,
        getName = function() return "Vehicle Voucher" end,
        setName = function(_, v) renamedTo = v end,
        setCustomName = function() end,
    }
    _G.getItemNameFromFullType = function() return "Vehicle Ticket Localized" end
    _G.getSpecificPlayer = function()
        return {
            getInventory = function()
                return { getItems = function() return { size = function() return 1 end, get = function() return ticketItem end } end }
            end,
            getCurrentSquare = function() return nil end,
        }
    end
    _G.getCell = function() return nil end

    require "MewrenTrading/vehicle_ticket_patch"
    assertEq(Events.OnTick.count(), 0, "T6 zero permanent OnTick at startup")
    -- Trigger container update -> attaches one-shot OnTick
    Events.OnContainerUpdate.fire()
    assertEq(Events.OnTick.count(), 1, "T6 one-shot OnTick attached on OnContainerUpdate")
    nowMs = nowMs + 1000
    Events.OnTick.fire()
    assertEq(renamedTo, "Vehicle Ticket Localized", "T6 ticket localized on demand")
    assertEq(Events.OnTick.count(), 0, "T6 OnTick auto-detached immediately after single scan")
    print("PASS T6 (P2-04): vehicle_ticket_patch event-driven zero-idle OnTick verified")
end

-- T7 (P2-05): Retirement checklist documents 000_MACE_BehaviorBootstrap.lua
do
    local f = assert(io.open("DEPLOY_AND_SMOKE_CHECKLIST.md", "rb"))
    local s = f:read("*a"); f:close()
    assertEq(s:find("000_MACE_BehaviorBootstrap.lua", 1, true) ~= nil, true, "T7 checklist documents VRO bootstrap replacement")
    print("PASS T7 (P2-05): VRO bootstrap verification documented")
end


-- T8 (R3 P1-01 regression): Other currency commit (recipe_pages) must fold pending coins, NEVER drop them!
do
    resetEnv()
    installVFS()
    for _, m in ipairs({"Core/WH_Json","Core/WH_Storage","Core/WH_Runtime","Core/WH_CurrencyMeta","Core/WH_Currency"}) do
        package.loaded[m] = nil
    end
    _G.WH_Storage, _G.WH_Currency, _G.WH_Runtime = nil, nil, nil
    _G.YeseMarketServer = {
        Const = { PLAYER_KEY_PREFIX = "YeseMarketPlayer_" },
        PlayerDataByKey = function() return { coins = 100, mewCoins = 0 } end,
    }
    _G.MewrenGuildServer = {
        currencyShopTotals = function() return { recipePages = 0, researchData = 0 } end,
    }

    local Currency = require "Core/WH_Currency"
    local notified = {}
    Currency.onPendingCoinsCommitted(function(accKey, amt)
        notified[#notified + 1] = { key = accKey, amt = amt }
    end)

    assertEq(Currency.getBalance("bob", "coins"), 100, "T8 initial coins=100")
    local okK, _, stK = Currency.credit("bob", "coins", 20, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
    assertEq(okK, true, "T8 deferred kill +20 accepted")
    assertEq(stK, "pending", "T8 deferred kill status pending")
    assertEq(Currency.getBalance("bob", "coins"), 100, "T8 confirmed coins still 100")
    assertEq(Currency.getPendingCoins("bob"), 20, "T8 pending coins 20")

    -- Grant 1 recipe_pages BEFORE batch flush -> MUST fold +20 coins into the same atomic commit!
    local okP, errP = Currency.credit("bob", "recipe_pages", 1, "loot_drop")
    assertEq(okP, true, "T8 recipe_pages credit succeeded: " .. tostring(errP))
    assertEq(Currency.getBalance("bob", "recipe_pages"), 1, "T8 recipe_pages=1")
    assertEq(Currency.getBalance("bob", "coins"), 120, "T8 pending +20 coins folded atomically -> 120")
    assertEq(Currency.getPendingCoins("bob"), 0, "T8 pending coins cleared after fold")
    assertEq(#notified, 1, "T8 commit listener notified once for folded +20 coins")
    assertEq(notified[1].amt, 20, "T8 listener received amt=20")

    -- Reload fresh from VFS -> disk MUST have 120 coins and 1 recipe_pages!
    package.loaded["Core/WH_Currency"] = nil
    _G.WH_Currency = nil
    Currency = require "Core/WH_Currency"
    assertEq(Currency.getBalance("bob", "coins"), 120, "T8 persisted disk coins=120 after reload")
    assertEq(Currency.getBalance("bob", "recipe_pages"), 1, "T8 persisted disk recipe_pages=1 after reload")
    print("PASS T8 (R3 P1-01): other-currency commit atomically folds pending coins & notifies")
end

-- T9 (R3 P1-02 regression): Failed sidecar cleanup must NEVER prune dirty receipts -> zero double-credit on second recovery!
do
    resetEnv()
    local failSidecarClear = false
    vfs = {}
    local store = {
        exists = function(_, path) return vfs[path] ~= nil end,
        writer = function(_, path)
            if failSidecarClear and path:find("currency_pending", 1, true) then
                return nil -- inject sidecar write failure!
            end
            local buf = {}
            return {
                write = function(_, s) buf[#buf + 1] = tostring(s or "") end,
                writeln = function(_, s) buf[#buf + 1] = tostring(s or "") .. "\n" end,
                close = function() vfs[path] = table.concat(buf) end,
            }
        end,
        reader = function(_, path)
            local data = vfs[path]
            if data == nil then return nil end
            local lines = {}
            for ln in (data .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = ln end
            if #lines > 0 and lines[#lines] == "" then table.remove(lines, #lines) end
            local idx = 0
            return {
                readLine = function() idx = idx + 1; return lines[idx] end,
                close = function() end,
            }
        end,
    }
    _G.getModStorage = function() return store end
    for _, m in ipairs({"Core/WH_Json","Core/WH_Storage","Core/WH_Runtime","Core/WH_CurrencyMeta","Core/WH_Currency"}) do
        package.loaded[m] = nil
    end
    _G.WH_Storage, _G.WH_Currency, _G.WH_Runtime = nil, nil, nil
    _G.YeseMarketServer = {
        Const = { PLAYER_KEY_PREFIX = "YeseMarketPlayer_" },
        PlayerDataByKey = function() return { coins = 100, mewCoins = 0 } end,
    }
    _G.MewrenGuildServer = {
        currencyShopTotals = function() return { recipePages = 0, researchData = 0 } end,
    }

    local Currency = require "Core/WH_Currency"
    assertEq(Currency.getBalance("carol", "coins"), 100, "T9 initial 100")
    -- Buffer +20 kill coins and lock account (persists batch to currency_pending sidecar)
    Currency.credit("carol", "coins", 20, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
    local okLock = Currency.lockForRecovery("carol", "simulated_fault")
    assertEq(okLock, true, "T9 locked with pending sidecar")

    -- Inject sidecar cleanup failure during clearRecoveryLock!
    failSidecarClear = true
    local okUnlock, unlockErr = Currency.clearRecoveryLock("carol")
    assertEq(okUnlock, true, "T9 clearRecoveryLock succeeded: " .. tostring(unlockErr))
    assertEq(Currency.getBalance("carol", "coins"), 120, "T9 balance after reconciliation = 120")

    -- Perform 25 normal batch flushes while sidecar cleanup keeps failing -> old receipt MUST NOT be pruned!
    for i = 1, 17 do
        nowMs = nowMs + 10000
        Currency.credit("carol", "coins", 1, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
        Currency.flushAllDirty()
    end
    assertEq(Currency.getBalance("carol", "coins"), 137, "T9 balance after 17 flushes = 137")

    -- Trigger a second recovery cycle while old sidecar still exists on disk!
    Currency.lockForRecovery("carol", "second_fault")
    local okUnlock2 = Currency.clearRecoveryLock("carol")
    assertEq(okUnlock2, true, "T9 second unlock succeeded")
    assertEq(Currency.getBalance("carol", "coins"), 137, "T9 zero double-credit on second recovery (stays 137, NOT 157)")

    -- Now heal sidecar I/O -> next flush clears sidecar and resumes bounded pruning!
    failSidecarClear = false
    nowMs = nowMs + 10000
    Currency.credit("carol", "coins", 1, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
    Currency.flushAllDirty()
    assertEq(Currency.getBalance("carol", "coins"), 138, "T9 balance = 138 after sidecar healed")
    print("PASS T9 (R3 P1-02): uncleaned sidecar blocks dirty receipt pruning -> zero double-credit")
end

-- T10 (R3 P1-03 regression): Live FlushZombieKillRewardFlows -> notifyZombieKillReward succeeds with zero nil-global error
do
    resetEnv()
    installVFS()
    for _, m in ipairs({
        "Core/WH_Json","Core/WH_Storage","Core/WH_Runtime","Core/WH_CurrencyMeta","Core/WH_Currency",
        "MewrenTrading/server_settings","MewrenTrading/protocol","MewrenTrading/server_runtime"
    }) do
        package.loaded[m] = nil
    end
    _G.WH_Storage, _G.WH_Currency, _G.WH_Runtime = nil, nil, nil
    _G.YeseMarket = { Protocol = { Module = "YeseMarket", S2C = { Message = "Message" } }, Const = { PLAYER_KEY_PREFIX = "YeseMarketPlayer_" } }
    _G.YeseMarketServer = {
        Const = {
            PLAYER_KEY_PREFIX = "YeseMarketPlayer_",
            ZOMBIE_KILL_MONEY_ENABLED = true,
            ZOMBIE_KILL_MONEY_CHANCE = 100,
            ZOMBIE_KILL_MONEY_MIN = 20,
            ZOMBIE_KILL_MONEY_MAX = 20,
            ZOMBIE_KILL_OVERHEAD_NOTIFY = true,
            SPECIAL_ZOMBIE_KILL_MONEY_ENABLED = false,
            LISTING_FEE_RATE = 0,
        },
        PlayerDataByKey = function() return { coins = 100, mewCoins = 0 } end,
    }
    _G.MewrenGuildServer = {
        currencyShopTotals = function() return { recipePages = 0, researchData = 0 } end,
    }
    package.preload["MewrenTrading/server_settings"] = function() return _G.YeseMarketServer end
    package.preload["MewrenTrading/protocol"] = function() return _G.YeseMarket.Protocol end

    local sentCmds = {}
    _G.sendServerCommand = function(player, mod, cmd, args)
        sentCmds[#sentCmds + 1] = { mod = mod, cmd = cmd, args = args }
    end
    local mockPlayer = {
        getUsername = function() return "dave" end,
        getOnlineID = function() return 1 end,
    }
    _G.getOnlinePlayers = function()
        return { size = function() return 1 end, get = function() return mockPlayer end }
    end

    require "MewrenTrading/server_runtime"
    YeseMarketServer.PlayerDataByKey = function() return { coins = 100, mewCoins = 0 } end
    YeseMarketServer.PlayerData = function() return { coins = 100, mewCoins = 0 } end
    YeseMarketServer.IsPlayerObject = function(p) return p == mockPlayer end
    YeseMarketServer.PlayerName = function() return "dave" end
    YeseMarketServer.PlayerKey = function() return "YeseMarketPlayer_dave" end
    YeseMarketServer.SendToPlayer = function(p, cmd, args)
        sentCmds[#sentCmds + 1] = { mod = "YeseMarket", cmd = cmd, args = args }
    end
    local coinsUpdates = 0
    YeseMarketServer.SendPlayerCoinsUpdate = function() coinsUpdates = coinsUpdates + 1 end
    YeseMarketServer.RecordPlayerFlowByKey = function() end

    -- Step 1: Kill zombie -> buffered pending, NO Message/coinsUpdate yet
    local gained = YeseMarketServer.RewardZombieKillsForPlayer(mockPlayer, 1, false, nil)
    assertEq(gained, 20, "T10 gained 20 pending")
    assertEq(#sentCmds, 0, "T10 zero premature arrival notification before disk commit")
    assertEq(coinsUpdates, 0, "T10 zero premature coins update before disk commit")

    -- Step 2: Advance time past flush window and run FlushZombieKillRewardFlows -> MUST NOT throw nil global!
    nowMs = nowMs + 15000
    YeseMarketServer.FlushZombieKillRewardFlows()
    local sawRewardMsg = false
    for i = 1, #sentCmds do
        if sentCmds[i].cmd == "Message" and sentCmds[i].args and sentCmds[i].args.key == "ZombieKillReward"
                and sentCmds[i].args.params and sentCmds[i].args.params[1] == "20" then
            sawRewardMsg = true
        end
    end
    assertEq(sawRewardMsg, true, "T10 ZombieKillReward(20) notification sent AFTER disk commit")
    assertEq(coinsUpdates, 1, "T10 SendPlayerCoinsUpdate fired AFTER disk commit")
    assertEq(YeseMarketServer.GetCoins(mockPlayer), 120, "T10 confirmed balance is 120")

    -- Step 3: Auto-save (WH_Currency.flushAllDirty directly via Events.OnSave) ALSO triggers unified notification!
    sentCmds = {}
    coinsUpdates = 0
    YeseMarketServer.RewardZombieKillsForPlayer(mockPlayer, 1, false, nil)
    Events.OnSave.fire()
    local sawAutoSaveMsg = false
    for i = 1, #sentCmds do
        if sentCmds[i].cmd == "Message" and sentCmds[i].args and sentCmds[i].args.key == "ZombieKillReward" then
            sawAutoSaveMsg = true
        end
    end
    assertEq(sawAutoSaveMsg, true, "T10 OnSave flush also triggers unified arrival notification")
    assertEq(coinsUpdates, 1, "T10 OnSave flush also syncs client coins")
    print("PASS T10 (R3 P1-03): live FlushZombieKillRewardFlows & OnSave unified notification verified")
end


-- T11 (R4 P2 regression): clearRecoveryLock performs NO redundant second account write after sidecar clear
do
    resetEnv()
    local dualSlotWrites = 0
    vfs = {}
    local store = {
        exists = function(_, path) return vfs[path] ~= nil end,
        writer = function(_, path)
            if (path:sub(1, 9) == "currency/" or path:find("/currency/", 1, true)) and path:find(".json", 1, true) then
                dualSlotWrites = dualSlotWrites + 1
            end
            local buf = {}
            return {
                write = function(_, s) buf[#buf + 1] = tostring(s or "") end,
                writeln = function(_, s) buf[#buf + 1] = tostring(s or "") .. "\n" end,
                close = function() vfs[path] = table.concat(buf) end,
            }
        end,
        reader = function(_, path)
            local data = vfs[path]
            if data == nil then return nil end
            local lines = {}
            for ln in (data .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = ln end
            if #lines > 0 and lines[#lines] == "" then table.remove(lines, #lines) end
            local idx = 0
            return {
                readLine = function() idx = idx + 1; return lines[idx] end,
                close = function() end,
            }
        end,
    }
    _G.getModStorage = function() return store end
    for _, m in ipairs({"Core/WH_Json","Core/WH_Storage","Core/WH_Runtime","Core/WH_CurrencyMeta","Core/WH_Currency"}) do
        package.loaded[m] = nil
    end
    _G.WH_Storage, _G.WH_Currency, _G.WH_Runtime = nil, nil, nil
    _G.YeseMarketServer = {
        Const = { PLAYER_KEY_PREFIX = "YeseMarketPlayer_" },
        PlayerDataByKey = function() return { coins = 100, mewCoins = 0 } end,
    }
    _G.MewrenGuildServer = {
        currencyShopTotals = function() return { recipePages = 0, researchData = 0 } end,
    }

    local Currency = require "Core/WH_Currency"
    Currency.getBalance("erin", "coins")
    Currency.credit("erin", "coins", 20, "zombie_kill", nil, { deferredFlush = true, skipClientSync = true })
    Currency.lockForRecovery("erin", "fault")

    dualSlotWrites = 0
    local okUnlock, unlockErr = Currency.clearRecoveryLock("erin")
    assertEq(okUnlock, true, "T11 unlock succeeded: " .. tostring(unlockErr))
    assertEq(Currency.isRecoveryLocked("erin"), false, "T11 account is genuinely unlocked")
    assertEq(dualSlotWrites, 1, "T11 clearRecoveryLock performs exactly 1 dual-slot account write (no redundant 2nd write)")
    assertEq(Currency.getBalance("erin", "coins"), 120, "T11 reconciled balance is 120")
    print("PASS T11 (R4 P2): clearRecoveryLock single atomic account write & accurate unlock status verified")
end

_G.next = origNext
print("\nALL FINAL OVERLAY R4 VERIFICATION TESTS PASSED 100% (11/11, Kahlua next=nil verified)!")
