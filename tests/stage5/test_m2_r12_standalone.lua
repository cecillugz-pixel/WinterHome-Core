_G.next = nil
-- M2-R12 Standalone Zero-External-Dependency Fault-Injection Verification Suite
-- Run directly from the unzipped archive root:
--   lua tests/test_m2_r12_standalone.lua
-- Exercises the REAL packaged Core/WH_Storage, Core/WH_Currency, MewrenTrading/*,
-- MewrenCasino/Accounts.lua, and MewrenCasino/Services.lua.

local scriptDir = (debug and debug.getinfo and debug.getinfo(1, "S").source:match("^@(.*/)")) or "./"
local baseDir = scriptDir:gsub("tests/$", "")
if baseDir == "" then baseDir = "./" end
local LUA_ROOT = baseDir .. "Mewren_ActivityCenter/42/media/lua"
package.path = table.concat({
    LUA_ROOT .. "/server/?.lua",
    LUA_ROOT .. "/shared/?.lua",
    LUA_ROOT .. "/client/?.lua",
    package.path,
}, ";")

-- Minimal pure-Lua JSON shim (used only if M1's Core/WH_Json.lua is not alongside this M2 archive)
local function encodeJson(v)
    local t = type(v)
    if t == "nil" then return "null"
    elseif t == "boolean" then return v and "true" or "false"
    elseif t == "number" then return tostring(v)
    elseif t == "string" then
        return '"' .. v:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r') .. '"'
    elseif t == "table" then
        local isArr, n = true, 0
        for k in pairs(v) do
            if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then isArr = false; break end
            if k > n then n = k end
        end
        if isArr and n > 0 then
            local parts = {}
            for i = 1, n do parts[i] = encodeJson(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            for k, val in pairs(v) do
                parts[#parts + 1] = encodeJson(tostring(k)) .. ":" .. encodeJson(val)
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

local function decodeJson(s)
    local pos = 1
    local function skip() pos = s:match("^%s*()", pos) end
    local parseVal
    local function parseStr()
        pos = pos + 1
        local out = {}
        while pos <= #s do
            local c = s:sub(pos, pos)
            if c == '"' then pos = pos + 1; return table.concat(out) end
            if c == '\\' then
                pos = pos + 1
                local e = s:sub(pos, pos)
                if e == 'n' then out[#out + 1] = '\n'
                elseif e == 'r' then out[#out + 1] = '\r'
                else out[#out + 1] = e end
            else
                out[#out + 1] = c
            end
            pos = pos + 1
        end
        error("unterminated string")
    end
    parseVal = function()
        skip()
        local c = s:sub(pos, pos)
        if c == '"' then return parseStr()
        elseif c == '{' then
            pos = pos + 1; skip()
            local obj = {}
            if s:sub(pos, pos) == '}' then pos = pos + 1; return obj end
            while true do
                skip(); local k = parseStr(); skip()
                assert(s:sub(pos, pos) == ':'); pos = pos + 1
                obj[k] = parseVal(); skip()
                local sep = s:sub(pos, pos); pos = pos + 1
                if sep == '}' then return obj end
                assert(sep == ',')
            end
        elseif c == '[' then
            pos = pos + 1; skip()
            local arr = {}
            if s:sub(pos, pos) == ']' then pos = pos + 1; return arr end
            while true do
                arr[#arr + 1] = parseVal(); skip()
                local sep = s:sub(pos, pos); pos = pos + 1
                if sep == ']' then return arr end
                assert(sep == ',')
            end
        elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else
            local num = s:match("^%-?%d+%.?%d*[eE]?[%+%-]?%d*", pos)
            assert(num and #num > 0, "invalid json at " .. pos)
            pos = pos + #num
            return tonumber(num)
        end
    end
    return parseVal()
end

package.preload["Core/WH_Json"] = function()
    return { encode = encodeJson, decode = decodeJson }
end
package.preload["Core/WH_Runtime"] = function()
    return {
        isServer = function() return true end,
        nowMs = function() return _G.getTimestampMs() end,
        nowSec = function() return math.floor(_G.getTimestampMs() / 1000) end,
        registerCommand = function() end,
        sendToPlayer = function() end,
        isAdmin = function() return false end,
        getOnlinePlayer = function() return nil end,
        playerKey = function(p)
            if type(p) == "string" then return p end
            if type(p) == "table" and type(p.getUsername) == "function" then return p:getUsername() end
            return nil
        end,
    }
end
package.preload["Core/WH_CurrencyMeta"] = function()
    local valid = { coins = "coins", mew_coins = "mew_coins", recipe_pages = "recipe_pages", research_data = "research_data" }
    return {
        ALL = { "coins", "mew_coins", "recipe_pages", "research_data" },
        KEYS = { "coins", "mew_coins", "recipe_pages", "research_data" },
        isValid = function(k) return valid[k] ~= nil end,
        normalize = function(k) return valid[k] end,
    }
end
package.preload["MewrenTrading/protocol"] = function() return {} end
package.preload["MewrenTrading/server_settings"] = function() return {} end
package.preload["MewrenTrading/private_store"] = function() return {} end
package.preload["MewrenTrading/catalog"] = function() return {} end
package.preload["MewrenTrading/market_rotation"] = function() return {} end
package.preload["Core/WH_NotifyServer"] = function() return { reward = function() end } end
package.preload["KnoxGamble/KG_Core"] = function() _G.KnoxGamble = _G.KnoxGamble or { money = tostring }; return _G.KnoxGamble end
package.preload["KnoxGamble/KG_Rewards"] = function() return {} end
package.preload["KnoxGamble/KG_Tickets"] = function()
    _G.KnoxGamble = _G.KnoxGamble or { money = tostring }
    _G.KnoxGamble.Tickets = {
        enabled = true,
        INFO = { lucky = { item = "KnoxGamble.TicketLucky", scratched = "KnoxGamble.TicketLuckyScratched" } },
        kindOf = function() return nil end,
        newTicket = function() return { grid = { 1, 2, 3 }, prize = 0 } end,
        topPrize = function() return 100 end,
    }
    return _G.KnoxGamble.Tickets
end
package.preload["MewrenCasino/QuestBridge"] = function()
    return { record = function() end, ticketChanged = function() end, restore = function() end }
end
package.preload["MewrenActivity/Tasks/MAT_Core"] = function()
    return { useSteamID = function() return false end, identity = function() return nil end }
end

local VFS = {}
local faultHook = nil
local nowMs = 1766000000000
local onlinePlayers = {}

_G.isServer = function() return true end
_G.isClient = function() return false end
_G.getTimestampMs = function() return nowMs end
_G.getTimestamp = function() return math.floor(nowMs / 1000) end
_G.getText = function(k) return tostring(k) end
_G.ZombRand = function() return 0 end
_G.instanceof = function() return false end
_G.instanceItem = function(t)
    local md = {}
    return {
        getFullType = function() return t end,
        fullType = t,
        getID = function() return 101 end,
        getCondition = function() return 10 end,
        getConditionMax = function() return 10 end,
        getModData = function() return md end,
    }
end
_G.getSteamIDFromUsername = function(u) return "sid_" .. tostring(u) end
_G.getSteamModeActive = function() return false end
_G.getWorld = function() return { getWorld = function() return "default" end } end
_G.getOnlinePlayers = function()
    return {
        size = function() return #onlinePlayers end,
        get = function(_, i) return onlinePlayers[i + 1] end,
    }
end
_G.sendServerCommand = function() end
_G.sendAddItemToContainer = function() end
_G.sendRemoveItemFromContainer = function() end
_G.syncItemModData = function() end
_G.Events = setmetatable({}, {
    __index = function(t, k)
        local ev = { _fns = {}, Add = function(fn) t[k]._fns[#t[k]._fns + 1] = fn end, Remove = function() end }
        rawset(t, k, ev)
        return ev
    end
})

local function fireOnSave()
    if Events.OnSave and Events.OnSave._fns then
        for i = 1, #Events.OnSave._fns do Events.OnSave._fns[i]() end
    end
end

local modStorageObj = {
    exists = function(_, path) return VFS[path] ~= nil end,
    writer = function(_, path)
        if faultHook and faultHook("write_open", path) == "fail" then return nil end
        local buf = {}
        return {
            write = function(_, s) buf[#buf + 1] = tostring(s) end,
            close = function(_)
                if faultHook and faultHook("write_close", path) == "fail" then error("writer_close_failed") end
                VFS[path] = table.concat(buf)
            end,
        }
    end,
    reader = function(_, path)
        if faultHook and faultHook("read", path) == "fail" then return nil end
        local content = VFS[path]
        if content == nil then return nil end
        local lines = {}
        for line in (content .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
        if #lines > 0 and lines[#lines] == "" then table.remove(lines, #lines) end
        local idx = 0
        return {
            readLine = function(_) idx = idx + 1; return lines[idx] end,
            close = function(_) end,
        }
    end,
}
_G.getModStorage = function() return modStorageObj end

local MODDATA = {}
_G.ModData = {
    getOrCreate = function(key) MODDATA[key] = MODDATA[key] or {}; return MODDATA[key] end,
    get = function(key) return MODDATA[key] end,
    exists = function(key) return MODDATA[key] ~= nil end,
    transmit = function() end,
}
_G.YeseMarket = {
    Version = 1,
    WorldDay = function() return 10 end,
    SortRowsByTextKey = function(rows) return rows end,
    Const = {
        PLAYER_KEY_PREFIX = "YeseMarketPlayer_",
        BUY_ORDER_KEY = "YeseMarketBuyOrders",
        TRADE_KEY = "YeseMarketTrades",
        AUCTION_KEY = "YeseMarketAuctions",
        STATS_KEY = "YeseMarketStats",
        ALLOW_TRANSFERS = true,
        TRANSFER_FEE_RATE = 0,
        MEW_LEDGER_KEY = "YeseMarketMewLedger",
        MEW_FLOW_PREFIX = "YeseMarketMewFlow_",
        MEW_MARKET_ENABLED = true,
        MANAGED_CATALOG_KEY = "YeseMarketManagedCatalog",
        MANAGED_STOCK_KEY = "YeseMarketManagedStock",
        ADMIN_PRICE_OVERRIDES_KEY = "YeseMarketAdminPriceOverrides",
        LISTING_FEE_RATE = 0.05,
        EXTRA_LIFE_MAX = 5,
        AUCTION_ENABLED = true,
    },
}
_G.YeseMarketServer = { Const = _G.YeseMarket.Const }
_G.MewrenGuildServer = {
    currencyShopTotals = function() return { recipePages = 0, researchData = 0 } end,
}

local nextDescId = 100
local function makePlayer(username, fixedDescId)
    nextDescId = nextDescId + 1
    local descId = fixedDescId or nextDescId
    local invItems = {}
    local p = {
        _inv = invItems,
        getUsername = function() return username end,
        getDisplayName = function() return username end,
        getSteamID = function() return "sid_" .. username end,
        getDescriptor = function() return { getID = function() return descId end } end,
        getInventory = function()
            return {
                AddItem = function(_, itemOrType)
                    local item = type(itemOrType) == "string" and _G.instanceItem(itemOrType) or itemOrType
                    invItems[#invItems + 1] = item
                    return item
                end,
                getItems = function()
                    return {
                        size = function() return #invItems end,
                        get = function(_, i) return invItems[i + 1] end,
                    }
                end,
            }
        end,
    }
    onlinePlayers[#onlinePlayers + 1] = p
    return p
end

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("ASSERT FAILED [%s]: expected=%s actual=%s", tostring(msg), tostring(expected), tostring(actual)))
    end
end

local WH_Storage = require "Core/WH_Storage"
local WH_Currency = require "Core/WH_Currency"
require "MewrenTrading/server_runtime"
YeseMarketServer.IsPlayerObject = function(p) return type(p) == "table" and type(p.getUsername) == "function" end
YeseMarketServer.PlayerName = function(p) return p:getUsername() end
YeseMarketServer.PlayerKey = function(p) return "YeseMarketPlayer_" .. p:getUsername() end
YeseMarketServer.DataBucket = function(key) return ModData.getOrCreate(key) end
YeseMarketServer.Transmit = function() end
YeseMarketServer.Reply = function() end
YeseMarketServer.SendNotice = function() end
YeseMarketServer.BroadcastNotice = function() end
YeseMarketServer.BroadcastTradeState = function() end
YeseMarketServer.SendPlayerState = function() end
YeseMarketServer.SendPlayerStateByPlayerKey = function() end
YeseMarketServer.RecordPlayerFlowByKey = function() end
YeseMarketServer.RecordMarketEvent = function() end
YeseMarketServer.GetOnlinePlayerByKey = function() return nil end
YeseMarketServer.HasExistingPlayerAccount = function() return true end
YeseMarketServer.GetScriptItem = function(t) return { getFullName = function() return t end } end
YeseMarketServer.AddInventoryItem = function(p, itemType)
    local item = type(itemType) == "table" and itemType or _G.instanceItem(itemType)
    p._inv[#p._inv + 1] = item
    return item
end
YeseMarketServer.RemoveInventoryItem = function(p, item)
    for i = #p._inv, 1, -1 do
        if p._inv[i] == item then table.remove(p._inv, i); return true end
    end
    return false
end
YeseMarketServer.RealTimeSeconds = function() return math.floor(nowMs / 1000) end

require "MewrenTrading/state_sync"
require "MewrenTrading/trade_service"

local returnedQueue = {}
YeseMarketServer.QueueReturnedItems = function(playerKey, fullType, amount, snapshots, extra, reason)
    returnedQueue[playerKey] = returnedQueue[playerKey] or {}
    returnedQueue[playerKey][#returnedQueue[playerKey] + 1] = { item = fullType, amount = amount, reason = reason }
    return true
end

-- Load REAL MewrenCasino/Accounts.lua & MewrenCasino/Services.lua!
package.loaded["MewrenCasino/Config"] = {
    Config = {
        maxTransaction = 100000, maxBalance = 1000000, pointScale = 1, pointsPer = 10,
        cardPrice = 50, reissuePrice = 10, ticketPrices = { lucky = 10 },
        tiers = { { id = 1, name = "Bronze", at = 0, second = 2 } },
        zones = {}, servicePoints = {},
    },
    text = function(k) return k end,
    tier = function() return { id = 1, name = "Bronze", at = 0, second = 2 } end,
    usesSteamIdentity = function() return false end,
    emit = function() end,
}
_G.MewrenCasino = package.loaded["MewrenCasino/Config"]
local E = require "MewrenCasino/Accounts"
local V = require "MewrenCasino/Services"
V.Gifts = { hat = { price = 10, item = "Base.Hat" } }

-- ============================================================================
-- TEST 1 (R9 P1-01A): ClaimPendingItems & ClaimAllPendingItems block locked accounts
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_ClaimLocked"] = {
        coins = 100, mewCoins = 0,
        returns = {
            { id = 1, item = "Base.Axe", amount = 1, snapshots = { { snapshotFormat = "YeseMarket.structured.v1", item = "Base.Axe" } } }
        },
    }
    assertEq(WH_Currency.getBalance("ClaimLocked", "coins"), 100, "T1 init")
    local p = makePlayer("ClaimLocked")
    WH_Currency.lockForRecovery("ClaimLocked", "audit_hold")
    YeseMarketServer.ClaimPendingItems(p, { id = 1, amount = 1 })
    YeseMarketServer.ClaimAllPendingItems(p, {})
    assertEq(#p._inv, 0, "T1 locked account claimed 0 items")
    assertEq(#MODDATA["YeseMarketPlayer_ClaimLocked"].returns, 1, "T1 returns preserved")
    print("PASS T1 (R9 P1-01A): ClaimPendingItems & ClaimAllPendingItems block recovery-locked accounts")
end

-- ============================================================================
-- TEST 2 (R9 P2-01): Temporarily locked expired listing resumes automatically after unlock
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_TempLockExp"] = { coins = 100, mewCoins = 0 }
    assertEq(WH_Currency.getBalance("TempLockExp", "coins"), 100, "T2 init")
    local trades = ModData.getOrCreate("YeseMarketTrades")
    trades.list = {
        {
            id = "list_r10_temp", seller = "TempLockExp", sellerKey = "YeseMarketPlayer_TempLockExp",
            item = "Base.Hammer", amount = 1, price = 10, sold = false, cancelled = false, stateVer = 0,
            expiresAt = math.floor(nowMs / 1000) - 10,
            itemSnapshots = { { snapshotFormat = "YeseMarket.structured.v1", item = "Base.Hammer" } },
        }
    }
    YeseMarketServer.RebuildTradeExpiryIndex()
    returnedQueue["YeseMarketPlayer_TempLockExp"] = {}
    WH_Currency.lockForRecovery("TempLockExp", "temp_hold")
    YeseMarketServer.ProcessTradeExpiryIndex(math.floor(nowMs / 1000), 20)
    assertEq(#trades.list, 1, "T2 listing preserved while locked")
    WH_Currency.clearRecoveryLock("TempLockExp")
    nowMs = nowMs + 310000
    YeseMarketServer.ProcessTradeExpiryIndex(math.floor(nowMs / 1000), 20)
    assertEq(#trades.list, 0, "T2 listing settled automatically after unlock")
    assertEq(#returnedQueue["YeseMarketPlayer_TempLockExp"], 1, "T2 item queued once")
    print("PASS T2 (R9 P2-01): Temporarily locked expired listing resumes after admin unlock")
end

-- ============================================================================
-- TEST 3 (R10 P1-01): Temporary recovery lock MUST NOT cause permanent casino lock
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_TempCasLock"] = { coins = 100, mewCoins = 0 }
    assertEq(WH_Currency.getBalance("TempCasLock", "coins"), 100, "T3 init")
    local p = makePlayer("TempCasLock")
    local a = E.account(p)
    a.r = 50

    -- Step 1: Temporarily lock account -> call V.reconcile & V.exchange
    WH_Currency.lockForRecovery("TempCasLock", "temp_admin_hold")
    V.reconcile(p)
    assertEq(a.exchangeConflict, nil, "T3 temporary lock MUST NOT poison a.exchangeConflict")
    local okLocked = V.exchange(p, 20, "in", "ex_while_locked")
    assertEq(okLocked, false, "T3 V.exchange blocked while locked")
    assertEq(a.exchangeConflict, nil, "T3 V.exchange while locked MUST NOT poison a.exchangeConflict")

    -- Step 2: Admin clears temporary recovery lock -> V.reconcile & V.exchange MUST succeed immediately!
    WH_Currency.clearRecoveryLock("TempCasLock")
    V.reconcile(p)
    assertEq(a.exchangeConflict, nil, "T3 post-unlock reconcile clean")
    local okAfter = V.exchange(p, 20, "in", "ex_after_unlock")
    assertEq(okAfter, true, "T3 V.exchange succeeds immediately after admin unlock")
    assertEq(a.r, 70, "T3 chips updated 50 -> 70")
    assertEq(WH_Currency.getBalance("TempCasLock", "coins"), 80, "T3 coins updated 100 -> 80")
    print("PASS T3 (R10 P1-01): Temporary recovery lock never causes permanent casino lock")
end

-- ============================================================================
-- TEST 4 (R9 P1-02): Real data corruption STILL sets exchangeConflict & halts reconcile
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_RealCorrupt"] = {
        coins = 100, mewCoins = 0,
        mcCasinoTransfers = {
            ex_unapplied = {
                sid = "", ref = "ex_unapplied", marketKey = "YeseMarketPlayer_RealCorrupt",
                delta = 25, beforeCasino = 50, afterCasino = 75, beforeMarket = 125, afterMarket = 100,
            }
        }
    }
    assertEq(WH_Currency.getBalance("RealCorrupt", "coins"), 100, "T4 init")
    local p = makePlayer("RealCorrupt")
    local a = E.account(p)
    a.r = 50
    MODDATA["YeseMarketPlayer_RealCorrupt"].mcCasinoTransfers.ex_unapplied.sid = a.sid
    WH_Storage.saveSingle("casino_ex_idx", "RealCorrupt", { broken = true })
    V.reconcile(p)
    assertEq(a.r, 50, "T4 reconcile halted immediately (a.r stays 50)")
    assertEq(a.exchangeConflict, "corrupt_idx", "T4 real corruption sets a.exchangeConflict")
    assertEq(WH_Currency.isRecoveryLocked("RealCorrupt"), true, "T4 real corruption locks account")
    print("PASS T4 (R9 P1-02): Real index corruption halts V.reconcile and sets exchangeConflict")
end

-- ============================================================================
-- TEST 5 (R10 P1-02A): V.handshake freezes E.recover & pendingTickets while locked,
-- and resumes cleanly once admin unlocks!
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_HandshakeLock"] = { coins = 100, mewCoins = 0 }
    assertEq(WH_Currency.getBalance("HandshakeLock", "coins"), 100, "T5 init")
    local p = makePlayer("HandshakeLock")
    local a = E.account(p)
    a.r = 40
    a.holds["bj:prev"] = { r = 15, b = 0, eligible = 0, game = "bj", id = "h1" }
    a.stacks["poker"] = { r = 25, b = 0, eligible = 0 }
    a.pendingTickets = { "lucky" }

    -- Locked: V.handshake MUST NOT run E.recover or issue pendingTickets
    WH_Currency.lockForRecovery("HandshakeLock", "audit_hold")
    V.handshake(p)
    assertEq(a.r, 40, "T5 chips untouched during locked handshake")
    assertEq(a.holds["bj:prev"] ~= nil, true, "T5 holds preserved untouched during lock")
    assertEq(a.stacks["poker"] ~= nil, true, "T5 stacks preserved untouched during lock")
    assertEq(a.recoveredBoot, nil, "T5 recoveredBoot NOT stamped while locked")
    assertEq(#p._inv, 0, "T5 pendingTickets NOT issued while locked")
    assertEq(a.pendingTickets ~= nil and #a.pendingTickets == 1, true, "T5 pendingTickets preserved")

    -- Unlocked: V.handshake recovers holds/stacks & issues pendingTickets cleanly!
    WH_Currency.clearRecoveryLock("HandshakeLock")
    V.handshake(p)
    assertEq(a.r, 80, "T5 chips recovered 40+15+25=80 after unlock")
    assertEq(a.holds["bj:prev"], nil, "T5 holds recovered after unlock")
    assertEq(a.stacks["poker"], nil, "T5 stacks recovered after unlock")
    assertEq(#p._inv, 1, "T5 pendingTicket issued after unlock")
    assertEq(a.pendingTickets, nil, "T5 pendingTickets cleared after issuance")
    print("PASS T5 (R10 P1-02A): V.handshake freezes asset mutations while locked and resumes after unlock")
end

-- ============================================================================
-- TEST 6 (R10 P1-02B): Accounts.lua blocks NEW wagers/buy-ins while locked,
-- yet preserves legal settlement of ALREADY-ACTIVE bets & table stacks!
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_ActiveGame"] = { coins = 100, mewCoins = 0 }
    assertEq(WH_Currency.getBalance("ActiveGame", "coins"), 100, "T6 init")
    local p = makePlayer("ActiveGame")
    local a = E.account(p)
    a.r = 100

    -- Before lock: player places an active blackjack bet (20) and buys into poker table (30)
    assertEq((E.hold(p, 20, "bj", "active")), true, "T6 pre-lock hold ok")
    assertEq(E.buyIn(p, 30, "poker"), 30, "T6 pre-lock buyIn ok")
    assertEq(a.r, 50, "T6 wallet now 50")

    -- Account becomes locked mid-game!
    WH_Currency.lockForRecovery("ActiveGame", "mid_game_lock")

    -- NEW wagers, NEW buy-ins, direct E.recover, and Services asset ops MUST be blocked:
    assertEq((E.hold(p, 10, "bj", "newbet")), false, "T6 new E.hold blocked while locked")
    assertEq(E.buyIn(p, 10, "mahjong"), nil, "T6 new E.buyIn blocked while locked")
    E.recover(p)
    assertEq(a.holds["bj:active"] ~= nil, true, "T6 direct E.recover blocked while locked")
    assertEq((V.gift(p, "hat")), false, "T6 V.gift blocked while locked")
    assertEq((V.cashTickets(p)), false, "T6 V.cashTickets blocked while locked")
    assertEq((V.redeemPoints(p, "lucky")), false, "T6 V.redeemPoints blocked while locked")
    assertEq((V.tradeLosers(p)), false, "T6 V.tradeLosers blocked while locked")
    assertEq((V.card(p)), false, "T6 V.card blocked while locked")
    assertEq(a.r, 50, "T6 wallet still 50")

    -- ALREADY-ACTIVE game settlements MUST succeed without losing staked chips!
    E.house(p, "bj", 40, "active") -- player won 40 on their 20 wager
    assertEq(a.r, 90, "T6 active bj bet settled cleanly (+40 -> 90)")
    assertEq(a.holds["bj:active"], nil, "T6 active bj hold cleared")
    E.cashOut("ActiveGame", "poker") -- player leaves poker table with their 30 stack
    assertEq(a.r, 120, "T6 active poker stack cashed out cleanly (+30 -> 120)")
    assertEq(a.stacks["poker"], nil, "T6 poker stack cleared")
    print("PASS T6 (R10 P1-02B): New wagers/buy-ins blocked while active game settlements preserve chips")
end

-- ============================================================================
-- TEST 7 (R10 P1-02C): Fail-closed in Accounts.lua & WH_Storage when lock module throws
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_FailClosed"] = { coins = 100, mewCoins = 0 }
    local p = makePlayer("FailClosed")
    local a = E.account(p)
    a.r = 100
    local origFn = WH_Currency.isRecoveryLocked
    WH_Currency.isRecoveryLocked = function() error("simulated_lock_check_crash") end
    assertEq((E.hold(p, 10, "bj", "fc")), false, "T7 E.hold fail-closed")
    assertEq(E.buyIn(p, 10, "poker"), nil, "T7 E.buyIn fail-closed")
    local okTx, errTx = WH_Storage.runBusinessTx("FailClosed", "test_fc", function() return "ok" end)
    assertEq(okTx, false, "T7 runBusinessTx fail-closed")
    assertEq(errTx, "recovery_locked", "T7 errTx=recovery_locked")
    WH_Currency.isRecoveryLocked = origFn
    print("PASS T7 (R10 P1-02C): Fail-closed recovery lock gate enforced across Accounts & WH_Storage")
end

-- ============================================================================
-- TEST 8 (R9 P2-02 + Double-Crash): Double crash before OnSave preserves 30 chips,
-- AND OnSave clears session refs & bounds casino_ex_idx
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_DoubleCrash"] = { coins = 100, mewCoins = 0 }
    local p = makePlayer("DoubleCrash", 9001)
    local a = E.account(p)
    a.r = 0
    assertEq((V.exchange(p, 30, "in", "ex_dc_1")), true, "T8 exchange +30 ok")
    assertEq(a.r, 30, "T8 chips=30")

    -- Crash #1 before world save: ModData rolls back (a.r=0, journals empty), ModStorage keeps proof+idx
    a.r = 0; a.exchangeJournal = {}; MODDATA["YeseMarketPlayer_DoubleCrash"].mcCasinoTransfers = {}
    -- Clear reconciledSession cache by simulating fresh player object with same character ID on restart
    local p2 = makePlayer("DoubleCrash", 9001)
    V.reconcile(p2)
    assertEq(E.account(p2).r, 30, "T8 Crash #1 recovered 30 chips")

    -- Crash #2 STILL before OnSave: ModData rolls back AGAIN -> index MUST NOT have been pruned!
    E.account(p2).r = 0; E.account(p2).exchangeJournal = {}; MODDATA["YeseMarketPlayer_DoubleCrash"].mcCasinoTransfers = {}
    local p3 = makePlayer("DoubleCrash", 9001)
    V.reconcile(p3)
    assertEq(E.account(p3).r, 30, "T8 Crash #2 STILL recovered 30 chips (zero chip loss)")

    -- Now world saves (OnSave) -> next exchange prunes ex_dc_1 cleanly!
    fireOnSave()
    assertEq((V.exchange(p3, 10, "in", "ex_dc_2")), true, "T8 post-OnSave exchange +10 ok")
    local idx = WH_Storage.loadSingle("casino_ex_idx", "DoubleCrash")
    assertEq(idx.refs["ex_dc_1"], nil, "T8 ex_dc_1 pruned after OnSave")
    assertEq(type(idx.refs["ex_dc_2"]), "number", "T8 unsaved ex_dc_2 retained")
    print("PASS T8 (Double-Crash + OnSave): Double crash preserves 30 chips & OnSave bounds index")
end

-- ============================================================================
-- TEST 9 (R11 P1-01): Unlocked player logs in with corrupt casino_ex_idx ->
-- V.handshake runs V.reconcile FIRST, detects anomaly & triggers recovery lock,
-- and IMMEDIATELY aborts E.recover, Quest.restore, and pendingTickets issuance!
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_LoginCorrupt"] = { coins = 100, mewCoins = 0 }
    assertEq(WH_Currency.getBalance("LoginCorrupt", "coins"), 100, "T9 init")
    local p = makePlayer("LoginCorrupt", 9100)
    local a = E.account(p)
    a.r = 40
    a.holds["bj:prev"] = { r = 15, b = 0, eligible = 0, game = "bj", id = "h_t9" }
    a.stacks["poker"] = { r = 25, b = 0, eligible = 0 }
    a.pendingTickets = { "lucky" }

    -- Account is UNLOCKED at login entry, but casino_ex_idx is corrupt on disk!
    assertEq(WH_Currency.isRecoveryLocked("LoginCorrupt"), false, "T9 unlocked at entry")
    WH_Storage.saveSingle("casino_ex_idx", "LoginCorrupt", { broken = true })

    V.handshake(p)

    -- V.reconcile detected corruption, set exchangeConflict & locked account;
    -- V.handshake MUST have aborted BEFORE E.recover, Quest.restore, and pendingTickets!
    assertEq(WH_Currency.isRecoveryLocked("LoginCorrupt"), true, "T9 newly locked during handshake reconcile")
    assertEq(a.exchangeConflict, "corrupt_idx", "T9 exchangeConflict recorded")
    assertEq(a.r, 40, "T9 chips untouched (E.recover did NOT run)")
    assertEq(a.holds["bj:prev"] ~= nil, true, "T9 holds preserved untouched")
    assertEq(a.stacks["poker"] ~= nil, true, "T9 stacks preserved untouched")
    assertEq(a.recoveredBoot, nil, "T9 recoveredBoot NOT stamped")
    assertEq(#p._inv, 0, "T9 pendingTickets NOT issued")
    assertEq(a.pendingTickets ~= nil and #a.pendingTickets == 1, true, "T9 pendingTickets preserved")
    print("PASS T9 (R11 P1-01): Handshake aborts E.recover & pendingTickets when reconcile discovers anomaly")
end

-- ============================================================================
-- TEST 10 (R12 boundary): V.reconcile cached-success branch MUST re-check
-- a.exchangeConflict == nil and not isCasinoAccountLocked(p) before returning true!
-- ============================================================================
do
    MODDATA["YeseMarketPlayer_CacheConflict"] = { coins = 100, mewCoins = 0 }
    assertEq(WH_Currency.getBalance("CacheConflict", "coins"), 100, "T10 init")
    local p = makePlayer("CacheConflict", 9200)
    local a = E.account(p)
    a.r = 50

    -- Step 1: Initial reconcile succeeds cleanly and populates reconciledSession cache (conflict=false)
    assertEq(V.reconcile(p), true, "T10 initial reconcile succeeds and caches")

    -- Step 2: Later in the SAME session, a conflict occurs (a.exchangeConflict set)
    a.exchangeConflict = "late_conflict_ref"
    a.pendingTickets = { "lucky" }
    assertEq(V.reconcile(p), false, "T10 cached reconcile MUST return false when a.exchangeConflict ~= nil")
    V.handshake(p)
    assertEq(#p._inv, 0, "T10 handshake aborts pendingTickets when cached reconcile sees conflict")

    -- Step 3: Clear conflict, set temporary recovery lock -> cached reconcile MUST return false
    a.exchangeConflict = nil
    WH_Currency.lockForRecovery("CacheConflict", "late_temp_lock")
    assertEq(V.reconcile(p), false, "T10 cached reconcile MUST return false when account is locked")

    -- Step 4: Clear temporary lock -> cached reconcile immediately returns true again!
    WH_Currency.clearRecoveryLock("CacheConflict")
    assertEq(V.reconcile(p), true, "T10 cached reconcile returns true once conflict & lock are clear")
    print("PASS T10 (R12 boundary): V.reconcile cached-success branch enforces conflict & lock check")
end

print("\nALL M2-R12 STANDALONE VERIFICATION TESTS PASSED 100% (10/10)!")
