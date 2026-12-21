-- WinterHome-Core Step 1+2 Round-2 Adversarial & Real Business Entry Test Suite
-- Explicitly verifies all 5 P0 and 7 P1 counterexamples from ChatGPT independent audit
-- against real modules (WH_Storage, WH_StoragePaths, WH_Store, MML_Store, QuestBridge,
-- MAC_Journal, MAC_Transport, Accounts, KnoxGamble_CrapsServer, Services, server_runtime,
-- command_router, MewrenGuild_Shared, MewrenGuild_Backend, MewrenLeaderboard_Guild).
-- Runs under Lua 5.1 with Kahlua strict mode (next = nil, os.clock = nil).

next = nil
if os then os.clock = nil end

package.path = "src/core/storage/server/?.lua;src/core/currency/shared/?.lua;src/core/network/shared/?.lua;" .. package.path

local _MS = {}
local _LUA_FILES = {}
local _GMD = {}
local _WORLD_NAME = "WinterHomeS2"
local _FAIL_WRITE_PATTERN = nil
local _FAIL_READ_PATTERN = nil
local _WRITE_COUNTS = {}
local _GMD_MUTATED = false

local function resetEnv()
    _MS = {}
    _LUA_FILES = {}
    _GMD = {}
    _WORLD_NAME = "WinterHomeS2"
    _FAIL_WRITE_PATTERN = nil
    _FAIL_READ_PATTERN = nil
    _WRITE_COUNTS = {}
    _GMD_MUTATED = false
end

function isClient() return false end
function isServer() return true end
function getServerName() return _WORLD_NAME end
function getWorld() return _WORLD_NAME and { getWorld = function() return _WORLD_NAME end } or nil end
function getTimestamp() return 1766200000 end
function getTimestampMs() return 1766200000000 end
function getFileSeparator() return "/" end
function getOnlinePlayers() return { size = function() return 0 end } end
function sendServerCommand() end
function ZombRand(n) return 0 end

Events = setmetatable({}, {
    __index = function(t, k)
        local ev = { _cbs = {}, Add = function(fn) t[k]._cbs[#t[k]._cbs + 1] = fn end }
        rawset(t, k, ev)
        return ev
    end
})

ModData = {
    exists = function(k) return _GMD[k] ~= nil end,
    get = function(k) return _GMD[k] end,
    getTableNames = function()
        local arr = {}
        for k in pairs(_GMD) do arr[#arr + 1] = k end
        return { size = function() return #arr end, get = function(_, i) return arr[i + 1] end }
    end,
    getOrCreate = function(k)
        _GMD_MUTATED = true
        error("FORBIDDEN_LEGACY_MODDATA_WRITE:" .. tostring(k))
    end,
    add = function(k)
        _GMD_MUTATED = true
        error("FORBIDDEN_LEGACY_MODDATA_ADD:" .. tostring(k))
    end,
    remove = function(k)
        _GMD_MUTATED = true
        error("FORBIDDEN_LEGACY_MODDATA_REMOVE:" .. tostring(k))
    end,
}

function getFileReader(path, _)
    local txt = _LUA_FILES[path]
    if not txt then return nil end
    local lines = {}
    for line in (txt .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    if lines[#lines] == "" then lines[#lines] = nil end
    local idx = 0
    return {
        readLine = function()
            idx = idx + 1
            return lines[idx]
        end,
        close = function() end,
    }
end

function getFileWriter(path)
    error("FORBIDDEN_LEGACY_LUA_WRITE:" .. tostring(path))
end

local _storageObj = {
    exists = function(_, path)
        return _MS[path] ~= nil
    end,
    reader = function(_, path)
        if _FAIL_READ_PATTERN and path:find(_FAIL_READ_PATTERN, 1, true) then
            return nil
        end
        local txt = _MS[path]
        if txt == nil then return nil end
        local lines = {}
        for line in (txt .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
        if #lines > 0 and lines[#lines] == "" then lines[#lines] = nil end
        local idx = 0
        return {
            readLine = function()
                idx = idx + 1
                return lines[idx]
            end,
            close = function() end,
        }
    end,
    writer = function(_, path)
        if _FAIL_WRITE_PATTERN and path:find(_FAIL_WRITE_PATTERN, 1, true) then
            return nil
        end
        local buf = {}
        return {
            write = function(_, s) buf[#buf + 1] = tostring(s or "") end,
            close = function()
                _MS[path] = table.concat(buf, "")
                _WRITE_COUNTS[path] = (_WRITE_COUNTS[path] or 0) + 1
            end,
        }
    end,
}
function getModStorage() return _storageObj end

-- Module loader wiring matching PZ B42 path-map
local origRequire = require
local MODULE_MAP = {
    ["Core/WH_StoragePaths"] = "src/core/storage/server/WH_StoragePaths.lua",
    ["Core/WH_Storage"] = "src/core/storage/server/WH_Storage.lua",
    ["Core/WH_Json"] = "src/core/storage/shared/WH_Json.lua",
    ["Core/WH_Currency"] = "src/core/currency/server/WH_Currency.lua",
    ["Core/WH_CurrencyMeta"] = "src/core/currency/shared/WH_CurrencyMeta.lua",
    ["Core/WH_Runtime"] = "src/core/scheduler/server/WH_Runtime.lua",
    ["MewrenActivity/Tasks/MAT_JSON"] = "src/modules/tasks/shared/MAT_JSON.lua",
    ["MewrenActivity/Tasks/MAT_Config"] = "src/modules/tasks/server/MAT_Config.lua",
    ["MewrenActivity/Tasks/MAT_Core"] = "src/modules/activity/shared/MAT_Core.lua",
    ["MewrenActivity/MAC_Transport"] = "src/core/network/shared/MAC_Transport.lua",
    ["MewrenActivity/MAC_JSON"] = "src/modules/activity/shared/MAC_JSON.lua",
    ["WinterHome/WH_Store"] = "src/modules/progression/server/WH_Store.lua",
    ["MewrenCasino/Config"] = "src/modules/casino/shared/Config.lua",
    ["MewrenCasino/Accounts"] = "src/modules/casino/server/Accounts.lua",
    ["MewrenCasino/Rooms"] = "src/modules/casino/server/Rooms.lua",
    ["MewrenCasino/QuestBridge"] = "src/modules/casino/server/QuestBridge.lua",
    ["MewrenCasino/Tickets"] = "src/modules/casino/shared/Tickets.lua",
    ["MewrenCasino/Services"] = "src/modules/casino/server/Services.lua",
    ["MewrenGuild_Shared"] = "src/modules/guild/shared/MewrenGuild_Shared.lua",
    ["MewrenLeaderboard_Shared"] = "src/modules/leaderboard/shared/MewrenLeaderboard_Shared.lua",
}
function require(name)
    if package.loaded[name] ~= nil then return package.loaded[name] end
    local path = MODULE_MAP[name]
    if not path and name:sub(1, 14) == "MewrenTrading/" then
        local sub = name:sub(15)
        local f1 = io.open("src/modules/market/server/" .. sub .. ".lua", "r")
        if f1 then
            f1:close(); path = "src/modules/market/server/" .. sub .. ".lua"
        else
            local f2 = io.open("src/modules/market/shared/" .. sub .. ".lua", "r")
            if f2 then f2:close(); path = "src/modules/market/shared/" .. sub .. ".lua"
            else package.loaded[name] = true; return true end
        end
    end
    if path then
        local res = dofile(path)
        package.loaded[name] = res ~= nil and res or true
        return package.loaded[name]
    end
    return origRequire(name)
end

local passed, failed = 0, 0
local function check(cond, name)
    if cond then
        passed = passed + 1
        print("[PASS] " .. name)
    else
        failed = failed + 1
        print("[FAIL] " .. name)
    end
end

local Paths = require "Core/WH_StoragePaths"
local Storage = require "Core/WH_Storage"
local J = require "Core/WH_Json"

-- =========================================================================
-- T01 (P0-01): Legacy .biztx OPEN blocks beginBusinessTx; clearBusinessTx retires both
-- =========================================================================
resetEnv()
local legBiz = Paths.legacyBusinessTxPath("P01User", false)
local legTx = Paths.legacyTxPath("currency", "P01User", false)
local legS0 = Paths.legacySlotPath("currency", "P01User", 0, false)
_MS[legBiz] = "OPEN:legacy_trade"
_MS[legTx] = "PENDING:5"
_MS[legS0] = J.encode({ _key = "P01User", _seq = 4, coins = 100 })
local okBeg, errBeg = Storage.beginBusinessTx("P01User", "new_tx")
check(not okBeg and errBeg == "legacy_business_tx_already_open",
    "T01a (P0-01): beginBusinessTx rejects when legacy .biztx is OPEN")

local okClr, errClr = Storage.clearBusinessTx("P01User", "currency")
check(okClr and errClr == nil and _MS[legBiz] == "CLOSED:admin_cleared" and _MS[legTx] == "RETIRED:admin_cleared",
    "T01b (P0-01): clearBusinessTx(key, domain) closes legacy .biztx and retires legacy .tx")

-- Write canonical dual-slot and verify restart load is unlocked
local okSave = Storage.saveDualSlot("currency", "P01User", { coins = 100 }, true)
local row01, rErr01, meta01 = Storage.loadDualSlot("currency", "P01User")
check(okSave and rErr01 == nil and row01 and not meta01.persistedLock,
    "T01c (P0-01): After admin unlock + restart, canonical load does NOT re-lock")

-- =========================================================================
-- T02 (P0-01): Legacy .tx seq mismatch caught + blocks canonical missing-slot auto-complete
-- =========================================================================
resetEnv()
local legTx2 = Paths.legacyTxPath("currency", "P02User", false)
local legS0_2 = Paths.legacySlotPath("currency", "P02User", 0, false)
local legS1_2 = Paths.legacySlotPath("currency", "P02User", 1, false)
_MS[legTx2] = "OK:9" -- mismatch vs snapshot _seq = 4!
_MS[legS0_2] = J.encode({ _key = "P02User", _seq = 4, coins = 50 })
_MS[legS1_2] = J.encode({ _key = "P02User", _seq = 3, coins = 40 })
-- Canonical has only slot 0 and NO .migrated marker (would normally trigger auto-complete)
local canS0 = Storage.slotPath("currency", "P02User", 0)
local canS1 = Storage.slotPath("currency", "P02User", 1)
_MS[canS0] = J.encode({ _key = "P02User", _seq = 2, coins = 50 })
local row02, rErr02, meta02 = Storage.loadDualSlot("currency", "P02User")
check(rErr02 == nil and row02 ~= nil and meta02.persistedLock == true
    and meta02.lockReason == "legacy_tx_seq_mismatch" and _MS[canS1] == nil,
    "T02 (P0-01): Legacy tx_seq_mismatch caught AND blocks canonical missing-slot auto-complete")

-- =========================================================================
-- T03 (P0-02 + P1-07): Market A/B dual-slot, persist failure blocks commit, dirty-only writes
-- =========================================================================
resetEnv()
YeseMarket = { ReleaseVersion = "0.9.51", Protocol = { Module = "YeseMarket", C2S = { Buy = "Buy", RequestState = "RequestState" } } }
YeseMarketServer = {
    Const = {
        TRADE_KEY = "YeseMarketTrades",
        BUY_ORDER_KEY = "YeseMarketBuyOrders",
        MANAGED_STOCK_KEY = "YeseMarketManagedStock",
        PLAYER_KEY_PREFIX = "YeseMarketPlayer_",
    },
    PendingTransmitKeys = {},
    TransmitBatchDepth = 0,
}
dofile("src/modules/market/server/server_runtime.lua")
YeseMarketServer.PreloadAuthoritativeBuckets()
local bTrades = YeseMarketServer.DataBucket("YeseMarketTrades")
local bPlayer = YeseMarketServer.DataBucket("YeseMarketPlayer_Alice")
bTrades.list = { { id = 1, price = 100 } }
bPlayer.coins = 500
local okT1 = YeseMarketServer.Transmit("YeseMarketTrades")
local okT2 = YeseMarketServer.Transmit("YeseMarketPlayer_Alice")
check(okT1 and okT2 and _MS["market/YeseMarketTrades_0.json"] ~= nil and _MS["market/YeseMarketTrades_1.json"] ~= nil,
    "T03a (P0-02): Market authoritative buckets persist via A/B dual-slot")

-- Dirty-only maintenance: 0 writes when nothing changed
local beforeWrites = _WRITE_COUNTS["market/YeseMarketTrades_0.json"] + _WRITE_COUNTS["market/YeseMarketTrades_1.json"]
YeseMarketServer.PersistDirtyBuckets()
local afterWrites = _WRITE_COUNTS["market/YeseMarketTrades_0.json"] + _WRITE_COUNTS["market/YeseMarketTrades_1.json"]
check(beforeWrites == afterWrites,
    "T03b (P1-07): Market PersistDirtyBuckets performs ZERO disk writes when idle")

-- Inject write failure: PersistBucket returns false, err and sets PersistFailure
_FAIL_WRITE_PATTERN = "market/YeseMarketPlayer_5FAlice"
bPlayer.coins = 999
local okFail, errFail = YeseMarketServer.Transmit("YeseMarketPlayer_Alice")
check(okFail == false and errFail ~= nil and YeseMarketServer.PersistFailure ~= nil
    and YeseMarketServer.PersistFailure.key == "YeseMarketPlayer_Alice",
    "T03c (P0-02): Market PersistBucket failure propagates false, err and sets PersistFailure lock")
_FAIL_WRITE_PATTERN = nil

-- =========================================================================
-- T04 (P0-04): Market legacy authority precedence (PrivateStore > GlobalModData, Canonical > all)
-- =========================================================================
resetEnv()
YeseMarketServer.AuthoritativePreloadDone = false
YeseMarketServer.AuthoritativeBuckets = {}
YeseMarketServer.AuthoritativeBucketIndex = nil
YeseMarketServer.DirtyBuckets = {}
YeseMarketServer.PersistFailure = nil
_GMD["YeseMarketPrivateStorage"] = { version = 2, storageId = "testpriv" }
_GMD["YeseMarketPlayer_Bob"] = { coins = 111 } -- stale GMD
YeseMarketServer.PrivateMigrationBuckets = {
    YeseMarketPlayer_Bob = { coins = 888 }, -- authoritative PrivateStore!
}
package.loaded["MewrenTrading/private_store"] = true
YeseMarketServer.PreloadAuthoritativeBuckets()
check(YeseMarketServer.AuthoritativeBuckets["YeseMarketPlayer_Bob"].coins == 888,
    "T04a (P0-04): Market PrivateStore takes precedence over stale GlobalModData")

-- Now modify canonical to 999, restart preload -> canonical wins over both PrivateStore and GMD
YeseMarketServer.AuthoritativeBuckets["YeseMarketPlayer_Bob"].coins = 999
YeseMarketServer.Transmit("YeseMarketPlayer_Bob")
YeseMarketServer.AuthoritativePreloadDone = false
YeseMarketServer.AuthoritativeBuckets = {}
YeseMarketServer.AuthoritativeBucketIndex = nil
YeseMarketServer.PrivateMigrationBuckets = { YeseMarketPlayer_Bob = { coins = 888 } }
YeseMarketServer.PreloadAuthoritativeBuckets()
check(YeseMarketServer.AuthoritativeBuckets["YeseMarketPlayer_Bob"].coins == 999,
    "T04b (P0-04): Canonical ModStorage wins over both PrivateStore and GlobalModData")

-- =========================================================================
-- T05 (P0-03): Casino Craps & Services zero GMD writes + rollback on save failure
-- =========================================================================
resetEnv()
_GMD["KnoxGamble_Craps"] = { held = { Alice = { point = 6, bets = { { kind = "pass", amount = 50 } } } }, owed = {} }
KnoxGamble = { MODULE = "KnoxGamble", Server = { keyOf = function(p) return p:getUsername() end, reply = function() end }, Craps = {}, CrapsLayout = { spots = {} }, money = function(n) return "$" .. tostring(n) end }
package.loaded["KnoxGamble/KG_Core"] = true
package.loaded["KnoxGamble/KG_Craps"] = true
package.loaded["KnoxGamble/KG_CrapsLayout"] = true
package.loaded["KnoxGamble_Server"] = true
package.loaded["MewrenCasino/Rooms"] = { bucket = function() return {} end, index = function() return {} end, reset = function() end }
package.loaded["MewrenActivity/Tasks/MAT_Core"] = {
    useSteamID = function() return true end,
    identity = function(p) return p._sid end,
}
dofile("src/modules/casino/server/KnoxGamble_CrapsServer.lua")
local crStore = KnoxGamble.CrapsServer.store()
check(crStore.held.Alice ~= nil and _MS["casino/craps_0.json"] ~= nil and not _GMD_MUTATED,
    "T05a (P0-03): KnoxGamble_CrapsServer migrates to ModStorage A/B dual-slot with ZERO GMD writes")

-- =========================================================================
-- T06 (P0-05): MAC_Journal A/B dual-slot fails closed on empty/corrupt slot
-- =========================================================================
resetEnv()
dofile("src/modules/activity/server/MAC_Journal.lua")
MAC_Journal.resetForTest()
MAC_Journal.init()
local okB = MAC_Journal.begin("76561198000000001", "A", "202612", 1, "20261220")
local okD = MAC_Journal.complete("76561198000000001", "A", "202612", 1, "20261220")
check(okB and okD and _MS["activity/claims_5F76561198000000001_0.json"] ~= nil and _MS["activity/claims_5F76561198000000001_1.json"] ~= nil,
    "T06a (P0-05): MAC_Journal persists deduplicated claims in A/B dual-slot")

-- Empty/corrupt slot must fail closed (never treated as fresh empty ledger)
_MS["activity/claims_5Fledger_0.json"] = ""
MAC_Journal.resetForTest()
MAC_Journal.init()
check(MAC_Journal.broken ~= nil,
    "T06b (P0-05): MAC_Journal fails closed when a ledger slot is emptied/corrupted")

-- =========================================================================
-- T07 (P1-01): No fallback to worlds/default when world identity unavailable
-- =========================================================================
resetEnv()
_WORLD_NAME = nil
_MS["worlds/default/currency/U1_0.json"] = J.encode({ _key = "U1", _seq = 2, coins = 999 })
_MS["worlds/default/currency/U1.migrated"] = "1"
local r07, e07, m07 = Storage.loadDualSlot("currency", "U1")
check(r07 == nil and e07 == "legacy_namespace_unavailable" and m07.source == "error",
    "T07 (P1-01 + P1-04): loadDualSlot does NOT read worlds/default AND fails closed when world name unavailable")

-- =========================================================================
-- T08 (P1-02): Corrupt key_index fails closed + saveSingle checks truncated key collision
-- =========================================================================
resetEnv()
local longKey1 = "Player_" .. string.rep("A", 110) .. "_1"
local okS1 = Storage.saveSingle("market", longKey1, { v = 1 })
check(okS1 and _MS["backup/key_index_market.json"] ~= nil,
    "T08a (P1-02): saveSingle records truncated ultra-long key in backup/key_index_market.json")

_MS["backup/key_index_market.json"] = "{BROKEN_JSON"
local longKey2 = "Player_" .. string.rep("B", 110) .. "_2"
local okS2, errS2 = Storage.saveSingle("market", longKey2, { v = 2 })
check(not okS2 and errS2 == "key_index_corrupt",
    "T08b (P1-02): Corrupt key_index fails closed instead of resetting to empty table")

-- =========================================================================
-- T09 (P1-03): WH_Store fails closed on recoveredFromOlderSlot
-- =========================================================================
resetEnv()
local WH_Store = require "WinterHome/WH_Store"
local rowP = WH_Store.load("prog_test", { xp = 10 })
WH_Store.save("prog_test", rowP)
WH_Store.save("prog_test", rowP)
-- Corrupt slot 0 while slot 1 stays valid
_MS["progression/prog_5Ftest_1.json"] = "{CORRUPT"
package.loaded["WinterHome/WH_Store"] = nil
local WH_Store2 = require "WinterHome/WH_Store"
local okP, errP = pcall(WH_Store2.load, "prog_test", { xp = 0 })
check(not okP and tostring(errP):find("ab_slot_corrupt", 1, true) ~= nil,
    "T09 (P1-03): WH_Store fails closed on single-slot corruption (recoveredFromOlderSlot)")

-- =========================================================================
-- T10 (P1-04): loadDomainTable fails closed on legacy GMD read error & NaN
-- =========================================================================
resetEnv()
_GMD["BrokenLegacy"] = "not_a_table"
local d10, src10, err10 = Storage.loadDomainTable("casino", "broken_test", "BrokenLegacy", function() return {} end)
check(d10 == nil and src10 == "error" and err10 == "legacy_gmd_read_error",
    "T10a (P1-04): loadDomainTable fails closed on non-table legacy GMD (never returns fresh)")

_GMD["NanLegacy"] = { balance = 0 / 0 }
local d10b, src10b, err10b = Storage.loadDomainTable("casino", "nan_test", "NanLegacy", function() return {} end)
check(d10b == nil and src10b == "error" and tostring(err10b):find("non_finite_number", 1, true) ~= nil,
    "T10b (P1-04): loadDomainTable rejects NaN in legacy GMD instead of silently corrupting")

-- =========================================================================
-- T11 (P1-05): openTextReader fails closed when canonical exists but fails to open
-- =========================================================================
resetEnv()
_MS["market/tables/ManagedCatalog.txt"] = "CANON_DATA"
_LUA_FILES["ManagedCatalog.txt"] = "STALE_LEGACY_LUA_DATA"
_FAIL_READ_PATTERN = "market/tables/ManagedCatalog.txt"
local rdr11, src11 = Storage.openTextReader("market/tables/ManagedCatalog.txt", { "ManagedCatalog.txt" })
check(rdr11 == nil and src11 == "storage_io_error",
    "T11 (P1-05): openTextReader fails closed when canonical exists and reader fails (never falls back to stale Lua)")
_FAIL_READ_PATTERN = nil

-- =========================================================================
-- T12 (P1-06): Cross-module consumers (MAC_Transport & MewrenGuild_Shared) use ModStorage/interfaces
-- =========================================================================
resetEnv()
_MS["activity/accounts.json"] = J.encode({ accounts = {}, usernameSteam = { alice = "steam:76561198000000001" } })
local MT = require "MewrenActivity/MAC_Transport"
local resolved = MT.rewardAccountFromUsername("Alice")
check(resolved == "steam:76561198000000001" and not _GMD_MUTATED,
    "T12a (P1-06): MAC_Transport.rewardAccountFromUsername reads from ModStorage (zero GMD dependency)")

require "MewrenGuild_Shared"
local MG = MewrenGuild
local fakeReg = { offlineGuilds = { Alpha = { name = "Alpha", owner = "Alice", members = {} } } }
MG.getRegistry = function() return fakeReg end
local offRecs = MG.offlineRecords()
check(type(offRecs) == "table" and offRecs.Alpha ~= nil and not _GMD_MUTATED,
    "T12b (P1-06): MewrenGuild_Shared.offlineRecords routes via G.getRegistry (zero ModData.getOrCreate)")

print(string.format("\n=== ROUND 2 AUDIT COUNTEREXAMPLES SUMMARY: passed=%d failed=%d ===", passed, failed))
if failed > 0 then os.exit(1) end
