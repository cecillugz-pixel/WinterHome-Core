-- Step 1 Foundation & M1/M2 Recovery Regression Suite
-- Directly tests every P0-04 and P1-01 counterexample from the independent audit.
package.path = "src/core/storage/server/?.lua;src/core/json/server/?.lua;src/modules/progression/server/?.lua;" .. package.path

-- Wire module paths matching PZ runtime require names
package.preload["Core/WH_Json"] = function()
    return dofile("src/core/storage/shared/WH_Json.lua")
end
package.preload["Core/WH_StoragePaths"] = function()
    return dofile("src/core/storage/server/WH_StoragePaths.lua")
end
package.preload["Core/WH_Storage"] = function()
    return dofile("src/core/storage/server/WH_Storage.lua")
end
package.preload["MewrenActivity/Tasks/MAT_JSON"] = function()
    return dofile("src/core/storage/shared/WH_Json.lua")
end

local _LUA_FILES = {}
package.preload["MewrenActivity/Tasks/MAT_Config"] = function()
    return {
        read = function(path) return _LUA_FILES[path] end,
        write = function(path, text) _LUA_FILES[path] = text end,
    }
end

local _MS = {}
local _MS_AVAILABLE = true
local _SERVER_NAME = "WinterHomeS2"

_G.getServerName = function() return _SERVER_NAME end
_G.getWorld = function() return { getWorld = function() return _SERVER_NAME end } end
_G.getModStorage = function()
    if not _MS_AVAILABLE then return nil end
    return {
        exists = function(_, p) return _MS[p] ~= nil end,
        reader = function(_, p)
            if _MS[p] == nil then return nil end
            local lines = {}
            for line in (_MS[p] .. "\n"):gmatch("(.-)\n") do
                lines[#lines + 1] = line
            end
            if #lines > 0 and lines[#lines] == "" then table.remove(lines, #lines) end
            local i = 0
            return {
                readLine = function()
                    i = i + 1
                    return lines[i]
                end,
                close = function() end,
            }
        end,
        writer = function(_, p)
            local buf = {}
            return {
                write = function(_, s) buf[#buf + 1] = tostring(s) end,
                close = function() _MS[p] = table.concat(buf) end,
            }
        end,
    }
end

local J = require "Core/WH_Json"
local Paths = require "Core/WH_StoragePaths"
local Storage = require "Core/WH_Storage"
local WH_Store = dofile("src/modules/progression/server/WH_Store.lua")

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

local function reset()
    _MS = {}
    _LUA_FILES = {}
    _MS_AVAILABLE = true
    _SERVER_NAME = "WinterHomeS2"
    WH_Store.clearCache()
end

-- 1. Flat 1-module-1-folder canonical paths (NO worlds/<ns>/data/ nesting)
reset()
check(Storage.slotPath("currency", "Alice", 0) == "currency/Alice_0.json", "S1-01: flat currency slot path")
check(Storage.txPath("currency", "Alice") == "currency/Alice.tx", "S1-02: flat currency tx path")
check(Storage.businessTxPath("Alice") == "tx/Alice.biztx", "S1-03: flat biztx path")
check(Storage.singlePath("settlement_casino", "ex_1") == "settlements/casino/ex_5F1.json", "S1-04: flat settlements path")
check(Paths.moduleConfigPath("activity", "config.json") == "activity/config.json", "S1-05: module-local config path")
check(Paths.marketTablePath("ManagedCatalog.txt") == "market/tables/ManagedCatalog.txt", "S1-06: unified market tables path")

-- 2. P1-01 counterexamples: empty key vs "default", ultra-long key, unavailable world
local eEmpty, errEmpty = Paths.encodeKey("")
local eDef = Paths.encodeKey("default")
check(eEmpty == nil and errEmpty == "empty_key" and eDef == "default", "S1-07: empty key rejected (zero collision with 'default')")

local longKey = "Player_" .. string.rep("冬日测试账号名", 10) .. "_END"
local encLong, errLong, isTrunc = Paths.encodeKey(longKey)
check(encLong ~= nil and errLong == nil and isTrunc == true and #encLong <= 96,
    "S1-08: ultra-long key bounded <=96 bytes with readable prefix (" .. tostring(encLong) .. ")")

local okSaveLong = Storage.saveDualSlot("currency", longKey, { coins = 1234 }, true)
check(okSaveLong == true and _MS["backup/key_index_currency.json"] ~= nil,
    "S1-09: truncated key persists reverse mapping in backup/key_index_currency.json")

_SERVER_NAME = ""
local nsStrict, nsErr = Paths.legacyNamespace(false)
check(nsStrict == nil and nsErr == "world_name_unavailable",
    "S1-10: strict legacyNamespace fails closed when world name unavailable")
_SERVER_NAME = "WinterHomeS2"

-- 3. P0-04 counterexample 1: reading CLOSED legacy .biztx MUST NOT throw Lua error
reset()
local legSlot0 = Paths.legacySlotPath("currency", "Bob", 0, true)
local legSlot1 = Paths.legacySlotPath("currency", "Bob", 1, true)
local legTx    = Paths.legacyTxPath("currency", "Bob", true)
local legBiz   = Paths.legacyBusinessTxPath("Bob", true)
local legMk    = Paths.legacyMarkerPath("currency", "Bob", true)
_MS[legSlot0] = J.encode({ _key = "Bob", _seq = 2, coins = 500 })
_MS[legSlot1] = J.encode({ _key = "Bob", _seq = 1, coins = 400 })
_MS[legTx]    = "OK:2"
_MS[legBiz]   = "CLOSED:trade_buy"
_MS[legMk]    = "1"

local okCall, row, err, meta = pcall(Storage.loadDualSlot, "currency", "Bob")
check(okCall == true and row ~= nil and err == nil and row.coins == 500
    and meta.source == "legacy_modstorage" and meta.persistedLock == false,
    "S1-11: legacy CLOSED .biztx loads cleanly with zero Lua error")

-- 4. P0-04 counterexample 2: legacy OPEN .biztx raises persistedLock=true
_MS[legBiz] = "OPEN:casino_exchange"
local rowOpen, errOpen, metaOpen = Storage.loadDualSlot("currency", "Bob")
check(rowOpen ~= nil and errOpen == nil and metaOpen.persistedLock == true,
    "S1-12: legacy OPEN .biztx raises persistedLock=true")

-- 5. P0-04 counterexample 3: legacy double-slot corruption MUST return corrupt_save (NEVER fresh!)
reset()
_MS[Paths.legacySlotPath("currency", "CorruptUser", 0, true)] = "{broken_json"
_MS[Paths.legacySlotPath("currency", "CorruptUser", 1, true)] = "WH_ABORTED_SLOT"
local cRow, cErr = Storage.loadDualSlot("currency", "CorruptUser")
check(cRow == nil and cErr == "corrupt_save",
    "S1-13: legacy double-slot corruption returns corrupt_save (not fresh)")

-- 6. P0-04 counterexample 4: legacy single-slot corruption preserves recoveredFromOlderSlot=true
reset()
_MS[Paths.legacySlotPath("currency", "HalfUser", 0, true)] = J.encode({ _key = "HalfUser", _seq = 2, coins = 888 })
_MS[Paths.legacySlotPath("currency", "HalfUser", 1, true)] = "{corrupt"
_MS[Paths.legacyMarkerPath("currency", "HalfUser", true)] = "1"
local hRow, hErr, hMeta = Storage.loadDualSlot("currency", "HalfUser")
check(hRow ~= nil and hErr == nil and hRow.coins == 888 and hMeta.recoveredFromOlderSlot == true,
    "S1-14: legacy single-slot corruption preserves recoveredFromOlderSlot=true")

-- 7. P0-04 counterexample 5: canonical exists BUT legacy .tx is still PENDING -> raises persistedLock!
reset()
Storage.saveDualSlot("currency", "LockTest", { coins = 1000 }, true)
_MS[Paths.legacyTxPath("currency", "LockTest", true)] = "PENDING:9"
local lRow, lErr, lMeta = Storage.loadDualSlot("currency", "LockTest")
check(lRow ~= nil and lErr == nil and lMeta.persistedLock == true,
    "S1-15: open legacy .tx lock still triggers persistedLock even when canonical exists")

-- 8. P0-04 counterexample 6: WH_Store reads legacy Lua fallback, writes strictly to ModStorage, fails closed if ModStorage unavailable
reset()
_LUA_FILES["WinterHome/titles_0.json"] = J.encode({ seq = 2, unlocked = { "Hero" } })
local tRow = WH_Store.load("titles", {})
check(tRow.unlocked and tRow.unlocked[1] == "Hero", "S1-16: WH_Store reads legacy Lua fallback")
WH_Store.save("titles", tRow)
check(_LUA_FILES["WinterHome/titles_1.json"] == nil and _MS["progression/titles_1.json"] ~= nil,
    "S1-17: WH_Store writes strictly to flat progression/ (zero legacy Lua write)")

_MS_AVAILABLE = false
local okFail = pcall(WH_Store.save, "titles", tRow)
check(okFail == false and tRow.broken == true and _LUA_FILES["WinterHome/titles_0.json"] ~= nil and _LUA_FILES["WinterHome/titles_1.json"] == nil,
    "S1-18: WH_Store fails closed when ModStorage unavailable (never writes legacy Lua)")

print(string.format("\n=== STEP 1 SUMMARY: passed=%d failed=%d ===", passed, failed))
if failed > 0 then os.exit(1) end
