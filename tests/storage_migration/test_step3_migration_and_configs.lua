-- WinterHome-Core Step 3 Round-4 Portable Real-Runtime Verification Suite
-- Zero hardcoded absolute paths (resolves repo root from script path or CWD).
-- Tests real runtime execution & fault injection for ALL 8 P0 + 6 P1 + 2 P2 audit findings.

local function detectRepoRoot()
    local src = debug and debug.getinfo and debug.getinfo(1, "S").source or ""
    if src:sub(1, 1) == "@" then
        local dir = src:sub(2):gsub("\\", "/")
        local root = dir:match("^(.*)/tests/storage_migration/[^/]+$")
        if root and root ~= "" then return root end
    end
    return "."
end

local REPO = detectRepoRoot()
package.path = REPO .. "/src/core/storage/server/?.lua;"
    .. REPO .. "/src/core/storage/shared/?.lua;"
    .. REPO .. "/src/core/currency/server/?.lua;"
    .. REPO .. "/src/core/currency/shared/?.lua;"
    .. REPO .. "/src/core/resources/shared/?.lua;"
    .. REPO .. "/src/modules/casino/server/?.lua;"
    .. REPO .. "/src/modules/casino/shared/?.lua;"
    .. REPO .. "/src/modules/activity/server/?.lua;"
    .. REPO .. "/src/modules/market/server/?.lua;"
    .. REPO .. "/src/modules/market/shared/?.lua;"
    .. REPO .. "/src/modules/guild/server/?.lua;"
    .. REPO .. "/src/modules/notices/server/?.lua;"
    .. REPO .. "/src/modules/appearance/server/?.lua;"
    .. package.path

-- Minimal PZ/Kahlua globals mock
local _ts = 1700000000
function getTimestamp() _ts = _ts + 1; return _ts end
function getTimestampMs() return getTimestamp() * 1000 end
function isClient() return false end
function isServer() return true end
function getWorld() return { getWorld = function() return "WinterHomeTest" end } end
function getServerName() return "WinterHomeTest" end
function getFileSeparator() return "/" end

-- Track startup event hooks (P1-03)
local startupCallbacks = {}
Events = {
    OnSave = { Add = function() end },
    OnServerStarted = { Add = function(fn) startupCallbacks[#startupCallbacks + 1] = fn end },
}

-- In-memory ModStorage mock with per-path fault injection
local msFiles = {}
local msFailWritePath = nil
local msFailAllWrites = false
local msMaxBytes = 1024 * 1024

local function makeMockStorage()
    return {
        files = msFiles,
        exists = function(_, path) return msFiles[path] ~= nil end,
        reader = function(_, path)
            local content = msFiles[path]
            if content == nil then return nil end
            local lines = {}
            for line in (content .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
            if #lines > 0 and lines[#lines] == "" and content:sub(-1) ~= "\n" then table.remove(lines) end
            local idx = 0
            return {
                readLine = function() idx = idx + 1; return lines[idx] end,
                close = function() end,
            }
        end,
        writer = function(_, path)
            local buf = {}
            return {
                write = function(_, s)
                    if msFailAllWrites or (msFailWritePath and path == msFailWritePath) then
                        error("injected_write_fail:" .. tostring(path))
                    end
                    buf[#buf + 1] = tostring(s)
                end,
                close = function()
                    if msFailAllWrites or (msFailWritePath and path == msFailWritePath) then
                        error("injected_close_fail:" .. tostring(path))
                    end
                    local data = table.concat(buf)
                    if #data > msMaxBytes then error("file_too_large") end
                    msFiles[path] = data
                end,
            }
        end,
        listFiles = function(_, dir)
            local out = {}
            local prefix = (dir ~= "" and (dir .. "/") or "")
            for p in pairs(msFiles) do
                if p:sub(1, #prefix) == prefix then
                    local rest = p:sub(#prefix + 1)
                    if rest ~= "" and not rest:find("/", 1, true) then out[#out + 1] = rest end
                end
            end
            table.sort(out)
            return out
        end,
    }
end

local _storageObj = makeMockStorage()
function getModStorage() return _storageObj end

local gmdTables = {}
local gmdFailEnum = false
ModData = {
    exists = function(name) return gmdTables[name] ~= nil end,
    get = function(name) return gmdTables[name] end,
    getOrCreate = function(name)
        if not gmdTables[name] then gmdTables[name] = {} end
        return gmdTables[name]
    end,
    remove = function(name) gmdTables[name] = nil end,
    getTableNames = function()
        if gmdFailEnum then error("injected_gmd_enum_fail") end
        local list = {}
        for k in pairs(gmdTables) do list[#list + 1] = k end
        table.sort(list)
        return { size = function() return #list end, get = function(_, i) return list[i + 1] end }
    end,
}

local legacyLuaFiles = {}
function getFileReader(path)
    local content = legacyLuaFiles[path]
    if not content then return nil end
    local lines = {}
    for line in (content .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
    if #lines > 0 and lines[#lines] == "" and content:sub(-1) ~= "\n" then table.remove(lines) end
    local idx = 0
    return { readLine = function() idx = idx + 1; return lines[idx] end, close = function() end }
end

package.preload["Core/WH_Json"] = function() return dofile(REPO .. "/src/core/storage/shared/WH_Json.lua") end
package.preload["Core/WH_StoragePaths"] = function() return dofile(REPO .. "/src/core/storage/server/WH_StoragePaths.lua") end
package.preload["Core/WH_Storage"] = function() return dofile(REPO .. "/src/core/storage/server/WH_Storage.lua") end
package.preload["Core/WH_StorageMigration"] = function() return dofile(REPO .. "/src/core/storage/server/WH_StorageMigration.lua") end
package.preload["Core/WH_Runtime"] = function() return dofile(REPO .. "/src/core/scheduler/server/WH_Runtime.lua") end
package.preload["Core/WH_CurrencyMeta"] = function() return dofile(REPO .. "/src/core/currency/shared/WH_CurrencyMeta.lua") end
package.preload["Core/WH_Currency"] = function() return dofile(REPO .. "/src/core/currency/server/WH_Currency.lua") end
package.preload["MewrenAssets/AssetCore"] = function() return dofile(REPO .. "/src/core/resources/shared/AssetCore.lua") end
package.preload["WinterHomeAppearance/Appearance"] = function() return dofile(REPO .. "/src/modules/appearance/shared/Appearance.lua") end

local WH_Storage = require "Core/WH_Storage"
local J = require "Core/WH_Json"
local Mig = require "Core/WH_StorageMigration"

local function resetEnv()
    for k in pairs(msFiles) do msFiles[k] = nil end
    for k in pairs(gmdTables) do gmdTables[k] = nil end
    for k in pairs(legacyLuaFiles) do legacyLuaFiles[k] = nil end
    msFailWritePath = nil
    msFailAllWrites = false
    gmdFailEnum = false
    WH_Storage.setMigrationBypass(false)
    WH_Storage.invalidateMaintenanceCache()
    if type(WH_Storage.invalidatePersistentLockCache) == "function" then
        WH_Storage.invalidatePersistentLockCache(nil, nil, true)
    end
    MewrenGuildServer = {
        currencyShopTotalsReadOnly = function() return { recipePages = 0, researchData = 0 }, nil end,
    }
    if type(package.loaded["Core/WH_Currency"]) == "table" and package.loaded["Core/WH_Currency"].resetCache then package.loaded["Core/WH_Currency"].resetCache() end
    YeseMarketServer = nil
    MAC_Journal = nil
end

local passed, failed = 0, 0
local function runTest(name, fn)
    resetEnv()
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("[PASS] " .. name)
    else
        failed = failed + 1
        print("[FAIL] " .. name .. " -> " .. tostring(err))
    end
end

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected=%s actual=%s", tostring(msg), tostring(expected), tostring(actual)))
    end
end

-- =============================================================================
-- P0-01: Exact unified business paths (activity/events, activity/accounts, character/npc_services, progression/appearance_config)
-- =============================================================================
runTest("R4-01 (P0-01): Migration writes exact business module paths & appearance Config reads ModStorage", function()
    gmdTables["NoticeBoardActivities_v1"] = { activities = { ["ev1"] = { title = "Winter" } }, claims = { ["u1"] = true } }
    gmdTables["MewrenActivityCenter_v1"] = { accounts = { ["steam_1"] = { pts = 10 } }, usernameSteam = { ["alice"] = "steam_1" } }
    gmdTables["MewrenBanditServices_v1"] = { entries = { ["npc_1"] = { role = "trader" } }, carriers = {} }
    gmdTables["WinterHomeAppearance_Config_v1"] = { prices = { hairModel = 250 } }

    local manifest, err = Mig.runOfflineMigration({ autoBackup = true })
    assert(manifest and not err and manifest.status == "verified", "migration failed: " .. tostring(err))
    assert(msFiles[WH_Storage.singlePath("activity", "events")] ~= nil, "activity/events must exist")
    assert(msFiles[WH_Storage.singlePath("activity", "accounts")] ~= nil, "activity/accounts must exist")
    assert(msFiles[WH_Storage.singlePath("character", "npc_services")] ~= nil, "character/npc_services must exist")
    assert(msFiles[WH_Storage.singlePath("progression", "appearance_config")] ~= nil, "progression/appearance_config must exist")

    -- Verify appearance Config.lua reads canonical ModStorage (and not GlobalModData!)
    gmdTables["WinterHomeAppearance_Config_v1"].prices.hairModel = 999
    local AppCfg = dofile(REPO .. "/src/modules/appearance/server/Config.lua")
    local prices = AppCfg.GetPrices()
    assertEq(prices.hairModel, 250, "Appearance Config must read canonical ModStorage 250, not GMD 999")
end)

-- =============================================================================
-- P0-02: Real Casino V1 schema ("steam:<sid>", rec.balance) -> V2 schema (<sid>, r/b)
-- =============================================================================
runTest("R4-02 (P0-02): Real Casino V1 (steam:76561198000000001, balance=88) converts to V2 schema & V2 (200) wins on conflict", function()
    gmdTables["MewrenCasino_V1"] = {
        accounts = {
            ["steam:76561198000000001"] = { balance = 88 },
            ["steam:76561198000000002"] = { balance = 20 },
        }
    }
    gmdTables["MewrenCasino_V2"] = {
        accounts = {
            ["76561198000000002"] = { sid = "76561198000000002", r = 200, b = 0 },
        },
        tickets = { ["t1"] = { kind = "gold", prize = 500, status = "scratched" } },
    }
    local manifest, err = Mig.runOfflineMigration({ autoBackup = true })
    assert(manifest and not err and manifest.status == "verified", "migration failed: " .. tostring(err))
    local row = WH_Storage.loadDualSlotReadOnly("casino", "accounts")
    assert(row and row.accounts["76561198000000001"], "V1 steam: prefix stripped")
    assertEq(row.accounts["76561198000000001"].r, 88, "V1 balance converted to r=88")
    assertEq(row.accounts["76561198000000001"].importedV1, true, "importedV1 marker set")
    assertEq(row.accounts["76561198000000002"].r, 200, "V2 (200) must beat V1 (20)")
end)

-- =============================================================================
-- P0-03: Inner record-ID verification catches empty canonical container
-- =============================================================================
runTest("R4-03 (P0-03): Empty canonical profiles={} container fails dryRun when legacy has offline player", function()
    gmdTables["Mewren_CharacterProfiles_v1"] = { profiles = { ["OfflineAlice"] = { bio = "hello" } } }
    WH_Storage.saveSingle("character", "profiles", { profiles = {} })
    local dr = assert(Mig.dryRun())
    assertEq(dr.status, "pending", "empty profiles container must NOT be verified")
    assertEq(dr.summary.unmigratedKeys, 1, "profiles key must be unmigrated")
end)

-- =============================================================================
-- P0-04: Full offline 6-currency extraction + guild_contrib ID + 0-balance casino shell blocked
-- =============================================================================
runTest("R4-04 (P0-04): Offline migration creates canonical currency/<player> & uses guild_contrib & blocks 0-balance casino shell", function()
    gmdTables["YeseMarketPlayer_OfflineBob"] = {
        coins = 500,
        mewCoins = 30,
        winterHomeGunsmith = { recipePages = 77, researchData = 9 },
    }
    local manifest, err = Mig.runOfflineMigration({ autoBackup = true })
    assert(manifest and not err and manifest.status == "verified", "offline currency migration failed: " .. tostring(err))
    assert(manifest.currencyReconciliation.currencies.guild_contrib ~= nil, "currency ID must be guild_contrib")
    local curRow, cErr, cMeta = WH_Storage.loadDualSlotReadOnly("currency", "OfflineBob")
    assert(curRow and not cErr and cMeta.source == "modstorage", "canonical currency/OfflineBob must be created")
    assertEq(curRow.balances.coins, 500, "coins")
    assertEq(curRow.balances.mew_coins, 30, "mew_coins")
    assertEq(curRow.balances.recipe_pages, 77, "recipe_pages")
    assertEq(curRow.balances.research_data, 9, "research_data")

    -- Counterexample: legacy casino balance=100 vs canonical 0-balance shell (seq=0, audit={}) -> MUST block!
    resetEnv()
    gmdTables["MewrenCasino_V2"] = { accounts = { ["s1"] = { sid = "s1", r = 100, b = 0 } } }
    WH_Storage.saveDualSlot("casino", "accounts", { accounts = { ["s1"] = { sid = "s1", r = 0, b = 0 } }, seq = 0, audit = {} }, true)
    local dr = assert(Mig.dryRun())
    assertEq(dr.currencyReconciliation.status, "blocked", "0-balance casino shell against legacy=100 must block")
end)

-- =============================================================================
-- P0-05: Real PrivateStorage marker (storageId) fails closed when unreadable; repeatable ReadOnly()
-- =============================================================================
runTest("R4-05 (P0-05): Real PrivateStorage storageId marker fails closed when PrivateStore unreadable", function()
    gmdTables["YeseMarketPrivateStorage"] = { version = 2, storageId = "world_abc_123" }
    -- Deliberately provide NO PrivateStore files -> must fail closed, NEVER treat as empty {}!
    local dr, err = Mig.dryRun()
    assert(dr == nil and err ~= nil, "unreadable PrivateStorage marker must fail closed, got err=" .. tostring(err))
end)

-- =============================================================================
-- P0-06: Craps finishBusinessTx + lock-before-mutation + closeTable/leave coverage
-- =============================================================================
runTest("R4-06 (P0-06): WH_Storage.beginBusinessTx + finishBusinessTx lifecycle blocks double open & closes cleanly", function()
    local ok1 = WH_Storage.beginBusinessTx("craps:Alice", "casino")
    assert(ok1, "beginBusinessTx succeeded")
    local ok2, e2 = WH_Storage.beginBusinessTx("craps:Alice", "casino")
    assert(not ok2 and e2 == "business_tx_already_open", "re-entrant open must be blocked")
    local ok3 = WH_Storage.finishBusinessTx("craps:Alice", "casino")
    assert(ok3, "finishBusinessTx succeeded")
    local ok4 = WH_Storage.beginBusinessTx("craps:Alice", "casino")
    assert(ok4, "can reopen after finishBusinessTx")
    WH_Storage.finishBusinessTx("craps:Alice", "casino")
end)

-- =============================================================================
-- P0-07: Real runtime execution of Services.lua:V.cashTickets() with duplicate ticket IDs + save failure rollback!
-- =============================================================================
runTest("R4-07 (P0-07): Real Services.cashTickets runtime deduplicates ticket IDs, pays pendingLegacyClaims & rolls back on save failure", function()
    local saveCalls = 0
    local forceSaveFail = true
    local db = {
        accounts = { ["s1"] = { sid = "s1", r = 10, b = 0, holds = {}, stacks = {}, stats = {} } },
        tickets = {},
        migratedLegacyTickets = {},
        migratedLegacyClaims = {},
        pendingLegacyClaims = { ["Alice"] = 250 },
        audit = {},
    }
    gmdTables["KnoxGamble_Tickets"] = {
        open = {
            ["tk_1"] = { type = "bronze", prize = 100 },
            ["tk_2"] = { type = "bronze", prize = 50 },
        }
    }
    local removedItems = {}
    local C = {
        usesSteamIdentity = function() return true end,
        text = function(k) return k end,
        Config = { ticketPrices = {}, pointScale = 10 },
        Accounts = {
            db = function() return db end,
            id = function() return "s1" end,
            card = function() return true end,
            account = function() return db.accounts["s1"] end,
            saveDb = function()
                saveCalls = saveCalls + 1
                if forceSaveFail then return false, "disk_full" end
                return true, nil
            end,
            scan = function(inv) return inv end,
            uid = function(p) return p .. "_1" end,
            log = function() end,
            isLocked = function() return false end,
        },
        Tickets = {
            INFO = { bronze = { item = "Base.T1", scratched = "Base.T1S" } },
            kindOf = function(ft) return (ft == "Base.T1S") and "bronze" or nil end,
            topPrize = function() return 100 end,
        },
        QuestBridge = { restore = function() end, ticketChanged = function() end },
    }
    package.loaded["MewrenCasino/Config"] = C
    package.loaded["MewrenCasino/Accounts"] = C.Accounts
    package.loaded["MewrenCasino/Tickets"] = C.Tickets
    package.loaded["MewrenCasino/QuestBridge"] = C.QuestBridge
    local prevCur = package.loaded["Core/WH_Currency"]
    assert(WH_Storage.saveDualSlot("currency", "Alice", {
        _key = "Alice", _seq = 0, schema = 4, coinsMigrated = true,
        balances = { coins = 0, mew_coins = 0, recipe_pages = 0, research_data = 0 },
        guildShopGranted = { recipePages = 0, researchData = 0 },
        ledger = {}, ledgerHead = 0, ledgerCount = 0, receipts = {}, dirtyReceiptOrder = {},
        sidecarCleanupPending = false, recoveryLock = false, recoveryReason = "", revision = 1,
    }, true))
    package.loaded["Core/WH_Currency"] = { isRecoveryLocked = function() return false end }
    package.loaded["Core/WH_NotifyServer"] = { reward = function() end }
    package.loaded["KnoxGamble/KG_Core"] = {}
    package.loaded["KnoxGamble/KG_Tickets"] = {}
    package.loaded["KnoxGamble/KG_Rewards"] = {}
    KnoxGamble = { money = function(n) return "$" .. tostring(n) end, Tickets = C.Tickets }

    local V = dofile(REPO .. "/src/modules/casino/server/Services.lua")
    V.remove = function(item) removedItems[#removedItems + 1] = item end

    local function mkItem(tid)
        return {
            getModData = function() return { kgTicket = tid } end,
            getFullType = function() return "Base.T1S" end,
        }
    end
    -- Include DUPLICATE tk_1 item in inventory!
    local inv = { mkItem("tk_1"), mkItem("tk_1"), mkItem("tk_2") }
    local player = {
        getUsername = function() return "Alice" end,
        getInventory = function() return inv end,
    }

    -- 1. Inject E.saveDb() failure: must call saveDb ONLY ONCE (no mid-loop saves!) and roll back 100%
    local ok1, msg1 = V.cashTickets(player)
    assert(not ok1, "cashTickets must fail when saveDb fails")
    assertEq(saveCalls, 1, "must NOT call E.saveDb() mid-loop during V.ticket (msg=" .. tostring(msg1) .. ")")
    assertEq(db.accounts["s1"].r, 10, "balance rolled back to 10")
    assertEq(db.pendingLegacyClaims["Alice"], 250, "pendingLegacyClaims restored on rollback")
    assert(db.tickets["tk_1"] == nil and db.tickets["tk_2"] == nil, "imported legacy tickets rolled back")
    assertEq(#removedItems, 0, "no items removed on save failure")

    -- 2. Now allow saveDb to succeed: tk_1 (100, deduplicated!) + tk_2 (50) + pendingLegacyClaims (250) = +400 -> 410
    forceSaveFail = false
    local ok2 = V.cashTickets(player)
    assert(ok2, "cashTickets succeeded")
    assertEq(db.accounts["s1"].r, 410, "exact deduplicated payout: 10 + 100 + 50 + 250 = 410")
    assert(db.pendingLegacyClaims["Alice"] == nil, "pendingLegacyClaims cleared")
    assertEq(db.migratedLegacyClaims["Alice"], "s1", "migratedLegacyClaims recorded")
    package.loaded["Core/WH_Currency"] = prevCur
end)

-- =============================================================================
-- P0-08: Corrupt/empty maintenance lock fails closed; non-authoritative YeseMarket* key excluded
-- =============================================================================
runTest("R4-08 (P0-08): Empty/corrupt maintenance lock fails closed & non-authoritative YeseMarketCustom key excluded", function()
    msFiles["backup/migration_maintenance.lock"] = ""
    WH_Storage.invalidateMaintenanceCache()
    local locked, reason = WH_Storage.isMaintenanceLocked(true)
    assert(locked == true and reason == "maintenance_lock_corrupt", "empty lock must fail closed")
    local okW, errW = WH_Storage.saveSingle("guild", "registry", { guilds = {} })
    assert(not okW and tostring(errW):find("maintenance_locked", 1, true), "writes blocked on corrupt lock")

    -- Reset lock and verify non-authoritative YeseMarketCustom is NOT matched as whitelisted market key
    msFiles["backup/migration_maintenance.lock"] = nil
    WH_Storage.invalidateMaintenanceCache()
    gmdTables["YeseMarketCustomScratch"] = { foo = "bar" }
    local dr = assert(Mig.dryRun())
    assertEq(dr.summary.totalWhitelistedKeys, 0, "YeseMarketCustomScratch must NOT match broad prefix")
    assertEq(dr.summary.unknownKeysCount, 1, "classified as unknown key")
end)

-- =============================================================================
-- P1-01: >1.2 MB nested MewrenCasino_V2.accounts sharded cold backup succeeds!
-- =============================================================================
runTest("R4-09 (P1-01): >1.2 MB nested MewrenCasino_V2.accounts table shards cleanly under 256 KB per file", function()
    local accounts = {}
    local pad = string.rep("X", 2500)
    for i = 1, 500 do
        accounts["steam_" .. tostring(i)] = { sid = "steam_" .. tostring(i), r = i * 10, note = pad }
    end
    gmdTables["MewrenCasino_V2"] = { accounts = accounts, seq = 1 }
    local bDoc, bErr = Mig.createColdBackup()
    assert(bDoc and not bErr, "nested sharded backup failed: " .. tostring(bErr))
    assert(bDoc.shardCount >= 5, "expected >=5 shards for 1.25 MB nested accounts, got " .. tostring(bDoc.shardCount))
    local vOk, vErr = Mig.verifyColdBackup(bDoc.backupId)
    assert(vOk and not vErr, "nested sharded backup verify failed: " .. tostring(vErr))
end)

-- =============================================================================
-- P1-02 & P1-03: Command file write failure cannot re-execute + OnServerStarted hook registered
-- =============================================================================
runTest("R4-10 (P1-02 + P1-03): Command lock blocks duplicate execution when COMMAND_PATH write fails & OnServerStarted hooked", function()
    assert(#startupCallbacks >= 1, "Events.OnServerStarted must be hooked by WH_StorageMigration")
    WH_Storage.writeText("backup/migration_command.txt", "DRY_RUN")
    -- Inject write failure specifically on COMMAND_PATH so DONE marker only lands in COMMAND_LOCK_PATH!
    msFailWritePath = "backup/migration_command.txt"
    local ok1, res1 = Mig.processCommandFile()
    assert(ok1 and type(res1) == "table" and res1.mode == "dry_run", "first DRY_RUN ran")
    msFailWritePath = nil
    -- Second startup sees un-updated COMMAND_PATH, but COMMAND_LOCK_PATH has DONE:DRY_RUN:<fp> -> MUST NOT re-run!
    local ok2, res2 = Mig.processCommandFile()
    assert(ok2 and res2 == "command_already_executed_by_lock", "expected command_already_executed_by_lock, got: " .. tostring(res2))
end)

-- =============================================================================
-- P1-04: Offline migration invokes MAC_Journal.migrateAllLegacyToShards()
-- =============================================================================
runTest("R4-11 (P1-04): runOfflineMigration invokes MAC_Journal.migrateAllLegacyToShards automatically", function()
    legacyLuaFiles["MewrenActivityCenter/claims.journal"] = "D\tAlice\tS\t202601\t1\t10\n"
    MAC_Journal = dofile(REPO .. "/src/modules/activity/server/MAC_Journal.lua")
    gmdTables["Mewren_CharacterProfiles_v1"] = { profiles = { ["Alice"] = { bio = "hi" } } }
    local manifest, err = Mig.runOfflineMigration({ autoBackup = true })
    assert(manifest and not err and manifest.status == "verified", "migration failed: " .. tostring(err))
    local shard, sErr, sMeta = WH_Storage.loadDualSlotReadOnly("activity", "claims_Alice")
    assert(shard and not sErr and sMeta.source == "modstorage", "MAC_Journal shard must be created during offline migration")
    assert(shard.entries["Alice|S|202601|1"] ~= nil, "legacy claim migrated into Alice shard")
end)

-- =============================================================================
-- P1-05 & P1-06: Guild recovery writes to ModStorage & fails closed on corrupt canonical ledger + prune persists result
-- =============================================================================
runTest("R4-12 (P1-05 + P1-06): Guild recovery fails closed on corrupt canonical ledger & prune persists result JSON", function()
    -- Seed corrupt canonical guild ledger -> MewrenGuild_ContributionRecovery must error (NOT fallback to stale legacy!)
    msFiles[WH_Storage.slotPath("guild", "contribution_g1_76561198000000001", 0)] = "{corrupt_json"
    msFiles[WH_Storage.slotPath("guild", "contribution_g1_76561198000000001", 1)] = "{corrupt_json"
    package.loaded["MewrenActivity/Tasks/MAT_Config"] = { read = function() return nil end, write = function() error("legacy write forbidden") end }
    package.loaded["MewrenActivity/Tasks/MAT_JSON"] = J
    package.loaded["MewrenActivity/Tasks/MAT_Core"] = { copy = function(t) return t end }
    package.loaded["MewrenGuild/MewrenGuild_Contributions"] = {
        legacyKey = function(u) return "legacy_" .. u end,
        donationKey = function(u) return "donation_" .. u end,
    }
    local Rec = dofile(REPO .. "/src/modules/guild/server/MewrenGuild_ContributionRecovery.lua")
    local okExp = pcall(Rec.export, { ["Iron"] = { progressId = "g1", contributions = { ["76561198000000001"] = { available = 10 } } } })
    assert(not okExp, "Rec.export must fail closed on corrupt canonical guild ledger")

    -- Clean env: end-to-end prune persists backup/migration_prune_result.json & preserves VCM redline
    resetEnv()
    gmdTables["Mewren_CharacterProfiles_v1"] = { profiles = { ["Alice"] = { bio = "ok" } } }
    gmdTables["VCMVehicleStorage"] = { cars = { ["c1"] = true } }
    local bDoc = assert(Mig.createColdBackup())
    local manifest = assert(Mig.runOfflineMigration({ backupId = bDoc.backupId }))
    assertEq(manifest.status, "verified", "verified before prune")
    local pRes, pErr = Mig.pruneLegacy({ confirm = "PRUNE_LEGACY_VERIFIED" })
    assert(pRes and not pErr and pRes.status == "pruned", "prune succeeded")
    assert(msFiles["backup/migration_prune_result.json"] ~= nil, "prune result JSON persisted")
    assert(gmdTables["VCMVehicleStorage"] ~= nil, "VCM redline untouched")
end)


-- =============================================================================
-- ROUND 5 TARGETED REMEDIATION TESTS (R5-01 ~ R5-12)
-- =============================================================================

-- R5-01 (P0-01): Offline currency migration preserves legacy_modstorage (900 > 50) & canonical market (90 > 50) + guild shop delta
runTest("R5-01 (P0-01): WH_Currency authority priority (legacy_modstorage 900 > 50; canonical market 90 > 50; guildShopTotals)", function()
    resetEnv()
    local WH_Paths = require "Core/WH_StoragePaths"
    -- Case A: PlayerA has legacy_modstorage authoritative currency account with 900 coins, legacy GMD market has 50 coins
    local legRow = {
        _key = "PlayerA", _seq = 2, schema = 4, coinsMigrated = true, revision = 5,
        balances = { coins = 900, mew_coins = 20, recipe_pages = 3, research_data = 4 },
        guildShopGranted = { recipePages = 0, researchData = 0 },
        ledger = {}, ledgerHead = 0, ledgerCount = 0, receipts = {}, dirtyReceiptOrder = {},
        sidecarCleanupPending = false, recoveryLock = false, recoveryReason = "",
    }
    local legSlot0 = WH_Paths.legacySlotPath("currency", "PlayerA", 0, false)
    local legSlot1 = WH_Paths.legacySlotPath("currency", "PlayerA", 1, false)
    local legMk    = WH_Paths.legacyMarkerPath("currency", "PlayerA", false)
    local legTx    = WH_Paths.legacyTxPath("currency", "PlayerA", false)
    msFiles[legSlot0] = J.encode(legRow)
    legRow._seq = 1
    msFiles[legSlot1] = J.encode(legRow)
    msFiles[legMk] = "1"
    msFiles[legTx] = "OK:2"
    gmdTables["YeseMarketPlayer_PlayerA"] = { coins = 50, mewCoins = 1 }

    -- Case B: PlayerB has canonical market bucket updated to 90 coins, legacy GMD market has 50 coins, + guild shop totals
    assert(WH_Storage.saveDualSlot("market", "YeseMarketPlayer_PlayerB", {
        coins = 90, mewCoins = 5,
        winterHomeGunsmith = { recipePages = 2, researchData = 1, guildShopGranted = { recipePages = 1, researchData = 0 } },
    }, true))
    assert(WH_Storage.saveSingle("market", "_bucket_index", { schema = 1, keys = { ["YeseMarketPlayer_PlayerB"] = true } }))
    gmdTables["YeseMarketPlayer_PlayerB"] = { coins = 50, mewCoins = 2 }

    local function mockGuildTotals(u)
        if u == "PlayerB" then return { recipePages = 6, researchData = 4 }, nil end
        return { recipePages = 0, researchData = 0 }, nil
    end
    MewrenGuildServer = {
        currencyShopTotals = mockGuildTotals,
        currencyShopTotalsReadOnly = mockGuildTotals,
    }

    local bDoc = assert(Mig.createColdBackup())
    local manifest, mErr = Mig.runOfflineMigration({ backupId = bDoc.backupId })
    assert(manifest and not mErr, "R5-01 migration failed: " .. tostring(mErr))
    assertEq(manifest.status, "verified", "R5-01 verified")

    local rowA, errA, metaA = WH_Storage.loadDualSlotReadOnly("currency", "PlayerA")
    assert(not errA and rowA and metaA.source == "modstorage", "PlayerA promoted to canonical modstorage")
    assertEq(rowA.balances.coins, 900, "PlayerA keeps 900 coins from legacy_modstorage")

    local rowB, errB, metaB = WH_Storage.loadDualSlotReadOnly("currency", "PlayerB")
    assert(not errB and rowB and metaB.source == "modstorage", "PlayerB canonical currency created")
    assertEq(rowB.balances.coins, 90, "PlayerB uses canonical market 90 coins, NOT legacy 50")
    assertEq(rowB.balances.recipe_pages, 7, "PlayerB includes guildShopTotals delta (2 + (6-1))")
    assertEq(rowB.balances.research_data, 5, "PlayerB includes guildShopTotals delta (1 + (4-0))")
    MewrenGuildServer = nil
end)

-- R5-02 (P0-02): Guild purchases + shopAccounts per-player limits inspection & non-overwriting merge
runTest("R5-02 (P0-02): Guild purchases & shopAccounts limits verified and merged without overwrite", function()
    resetEnv()
    gmdTables["Mewren_GuildSystem_v020"] = {
        guilds = {
            ["Alpha"] = {
                progressId = "g1",
                contributions = { ["Alice"] = { available = 100, total = 100 } },
                purchases = { ["Alice"] = { ["item_sword"] = { day = 10, used = 2 }, ["item_axe"] = { day = 10, used = 1 } } },
                members = { ["Alice"] = { role = "leader" } },
            },
        },
        shopAccounts = {
            ["Alice"] = { day = 10, items = { ["item_sword"] = 2, ["item_potion"] = 1 } },
            ["Bob"]   = { day = 10, items = { ["item_sword"] = 1 } },
        },
        shopSold = { ["item_sword"] = 3 },
    }
    -- Seed canonical guild/registry missing purchases and Bob's shopAccounts
    assert(WH_Storage.saveSingle("guild", "registry", {
        guilds = {
            ["Alpha"] = {
                progressId = "g1",
                contributions = { ["Alice"] = { available = 100, total = 100 } },
                purchases = { ["Alice"] = { ["item_sword"] = { day = 10, used = 5 } } },
                members = { ["Alice"] = { role = "leader" } },
            },
        },
        shopAccounts = { ["Alice"] = { day = 10, items = { ["item_sword"] = 5 } } },
    }))
    local dry1 = assert(Mig.dryRun())
    assertEq(dry1.status, "pending", "missing guild purchases/shopAccounts blocks verified")
    local bDoc = assert(Mig.createColdBackup())
    local manifest, mErr = Mig.runOfflineMigration({ backupId = bDoc.backupId })
    assert(manifest and not mErr and manifest.status == "verified", "guild records migrated & verified: " .. tostring(mErr))
    local reg = assert(WH_Storage.loadSingleCanonicalReadOnly("guild", "registry"))
    assertEq(reg.guilds["Alpha"].purchases["Alice"]["item_sword"].used, 5, "canonical purchase preserved")
    assertEq(reg.guilds["Alpha"].purchases["Alice"]["item_axe"].used, 1, "missing legacy purchase merged")
    assertEq(reg.shopAccounts["Alice"].items["item_sword"], 5, "canonical shopAccount preserved")
    assertEq(reg.shopAccounts["Alice"].items["item_potion"], 1, "missing shopAccount item merged")
    assertEq(reg.shopAccounts["Bob"].items["item_sword"], 1, "missing Bob shopAccount merged")
    assertEq(reg.shopSold["item_sword"], 3, "shopSold merged")
end)

-- R5-03 (P0-03): MewrenMarketMewLedger counters not mistaken for players + per-account casino zero-balance check
runTest("R5-03 (P0-03): MewLedger counters ignored as players + per-account casino zero-balance check", function()
    resetEnv()
    gmdTables["MewrenMarketMewLedger"] = { count = 42, nextAccount = 7 }
    gmdTables["MewrenCasino_V2"] = {
        accounts = {
            ["76561198000000001"] = { sid = "76561198000000001", r = 500, b = 0, holds = {} },
            ["76561198000000002"] = { sid = "76561198000000002", r = 100, b = 0, holds = {} },
        },
        seq = 1,
        audit = {},
    }
    -- Canonical casino has 0 balance for victim ...001, while OTHER player ...002 has audit + seq=10
    assert(WH_Storage.saveDualSlot("casino", "accounts", {
        accounts = {
            ["76561198000000001"] = { sid = "76561198000000001", r = 0, b = 0, holds = {} },
            ["76561198000000002"] = { sid = "76561198000000002", r = 100, b = 0, holds = {} },
        },
        seq = 10,
        aliases = {},
        audit = { { sid = "76561198000000002", kind = "house", r = 50, b = 0, time = 1000 } },
    }, true))
    local dry = assert(Mig.dryRun())
    assertEq(dry.currencyReconciliation.currencies.mew_coins.legacyTotal, 0, "MewLedger count/nextAccount not treated as player balances")
    assertEq(dry.currencyReconciliation.currencies.mew_coins.unmigrated, 0, "no fake players from MewLedger")
    assertEq(dry.currencyReconciliation.currencies.casino_chips.unverifiable, 1, "victim 0-balance blocked despite other player's audit")
    assertEq(dry.status, "pending", "overall dryRun blocked")
end)

-- R5-04 (P0-04): REAL KnoxGamble_CrapsServer business execution (roll/settleOne, leave, closeTable) under tx lock & save failure
runTest("R5-04 (P0-04): REAL Craps settleOne/leave/closeTable enforce tx lock before mutation & rollback on save failure", function()
    resetEnv()
    local crapsResultCalls = 0
    local resetCacheCalls = 0
    local failSaveDb = false
    local rewardCalls = 0
    local fakeAcc = { sid = "76561198000000099", r = 100, b = 0, holds = { ["craps:k1"] = { r = 50, b = 0 } } }

    -- Mock Craps dependencies so we load and execute the REAL KnoxGamble_CrapsServer.lua
    local savedLoaded = {}
    for _, k in ipairs({ "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout", "KnoxGamble_Server", "MewrenCasino/Accounts", "MewrenCasino/Rooms", "KnoxGamble/KnoxGamble_CrapsServer" }) do
        savedLoaded[k] = package.loaded[k]
    end
    local prevKG = _G.KnoxGamble
    local prevGetTsMs = _G.getTimestampMs
    _G.getTimestampMs = function() return 100000 end

    _G.KnoxGamble = {
        M = function(k) return k end,
        money = function(n) return tostring(n) end,
        Server = {
            random = function() return 4 end, -- d1=4, d2=4 (total=8)
            keyOf = function(p) return p and p:getUsername() or "" end,
            reply = function() end,
            rewards = function() rewardCalls = rewardCalls + 1 end,
        },
        Craps = {
            nextPoint = function(pt, tot) return pt, false end,
            settle = function(bets, d1, d2, pt)
                return {}, { { outcome = "win", win = 50, back = 100, bet = bets[1] } }
            end,
            canTakeDown = function() return true end,
            spotOf = function() return "pass" end,
        },
        CrapsLayout = { spots = {} },
    }
    package.loaded["KnoxGamble/KG_Core"] = true
    package.loaded["KnoxGamble/KG_Craps"] = true
    package.loaded["KnoxGamble/KG_CrapsLayout"] = true
    package.loaded["KnoxGamble_Server"] = true
    local buckets = {}
    local indices = {}
    package.loaded["MewrenCasino/Rooms"] = {
        bucket = function(k) buckets[k] = buckets[k] or {}; return buckets[k] end,
        index  = function(k) indices[k] = indices[k] or {}; return indices[k] end,
        begin  = function() end,
        reset  = function(k) buckets[k] = {}; indices[k] = {} end,
    }
    package.loaded["MewrenCasino/Accounts"] = {
        crapsResult = function(u, r, pt) crapsResultCalls = crapsResultCalls + 1 end,
        mergeHolds = function() end,
        saveDb = function()
            if failSaveDb then return false, "injected_acc_save_fail" end
            return true, nil
        end,
        resetCache = function() resetCacheCalls = resetCacheCalls + 1 end,
        byName = function() return fakeAcc end,
        total = function(h) return (h.r or 0) + (h.b or 0) end,
        refund = function(a, k) a.holds[k] = nil end,
        player = function() return nil end,
        push = function() end,
    }

    local chunk, loadErr = loadfile(REPO .. "/src/modules/casino/server/KnoxGamble_CrapsServer.lua")
    assert(chunk, "load real KnoxGamble_CrapsServer.lua failed: " .. tostring(loadErr))
    chunk()
    local CS = _G.KnoxGamble.CrapsServer
    CS.resetStoreForTest()

    -- (a) Pre-lock craps:Alice -> rollForTest MUST NOT call E.crapsResult or mutate p.bets!
    assert(WH_Storage.beginBusinessTx("craps:Alice", "casino"))
    local tbl = {
        key = "10,10,0", phase = "betting", roll = 0, point = 6, history = {},
        order = { "Alice" },
        players = { Alice = { name = "Alice", colour = 1, bets = { { kind = "pass", amount = 50, mcKey = "k1" } } } },
        riding = {}, bots = {}, seats = {}, shooterIndex = 1,
    }
    indices["cr"]["Alice"] = tbl.key
    CS.rollForTest(tbl)
    assertEq(crapsResultCalls, 0, "locked player must NOT mutate assets in settleOne")
    assertEq(#tbl.players.Alice.bets, 1, "locked player bets untouched")
    assert(tbl.lastResults["Alice"] == nil, "locked player has no settlement result")
    assertEq(rewardCalls, 0, "locked player gets no rewards")
    assert(WH_Storage.finishBusinessTx("craps:Alice", "casino"))

    -- (b) Unlocked, but E.saveDb() fails -> rollForTest MUST rollback p.bets, call resetCache, emit no result/reward
    failSaveDb = true
    tbl.phase = "betting"
    CS.rollForTest(tbl)
    assertEq(crapsResultCalls, 1, "unlocked player attempted settle")
    assertEq(#tbl.players.Alice.bets, 1, "p.bets rolled back on save failure")
    assert(resetCacheCalls >= 1, "E.resetCache called on save failure")
    assert(tbl.lastResults["Alice"] == nil, "no settlement result recorded on save failure")
    assertEq(rewardCalls, 0, "no rewards granted on save failure")

    -- (c) Clear tx lock from (b) so leave() enters saveWithinTx and hits E.saveDb() failure -> MUST restore p.bets & keep Alice!
    assert(WH_Storage.clearBusinessTx("craps:Alice", "casino"))
    local prevReset = resetCacheCalls
    local leftOk = CS.leave(tbl, "Alice", "bye", true)
    assertEq(leftOk, false, "leave returns false on save failure")
    assert(tbl.players["Alice"] ~= nil, "Alice NOT removed from table on leave save failure")
    assertEq(#tbl.players["Alice"].bets, 1, "Alice bets restored on leave save failure")
    assert(resetCacheCalls > prevReset, "E.resetCache called on leave save failure")

    -- (d) Clear tx lock from (c) so closeTableForTest() enters saveDb failure -> MUST NOT clear p.bets or CS.has("Alice")!
    assert(WH_Storage.clearBusinessTx("craps:Alice", "casino"))
    CS.closeTableForTest(tbl, "closed", false)
    assertEq(#tbl.players["Alice"].bets, 1, "closeTable did NOT clear bets on save failure")
    assertEq(CS.has("Alice"), true, "closeTable did NOT remove member on save failure")

    -- Restore globals
    _G.KnoxGamble = prevKG
    _G.getTimestampMs = prevGetTsMs
    for k, v in pairs(savedLoaded) do package.loaded[k] = v end
end)

-- R5-05 (P0-05): Startup migration ordering & post-migration business cache invalidation
runTest("R5-05 (P0-05): Startup ensureStartupMigration runs before preload & runOfflineMigration invalidates caches", function()
    resetEnv()
    local order = {}
    local marketCacheReset = false
    YeseMarketServer = {
        ResetAuthoritativeCache = function() marketCacheReset = true end,
    }
    gmdTables["Mewren_CharacterProfiles_v1"] = { profiles = { ["Alice"] = { bio = "migrated" } } }
    msFiles["backup/migration_command.txt"] = "MIGRATE"
    Mig.resetStartupGuardForTest()
    -- Simulate command_router / MAC_Server startup calling ensureStartupMigration BEFORE preload
    local okS = Mig.ensureStartupMigration()
    order[#order + 1] = "migration_done"
    local prof = assert(WH_Storage.loadSingleCanonicalReadOnly("character", "profiles"))
    order[#order + 1] = "preload_saw_migrated"
    assert(okS, "startup migration executed")
    assertEq(prof.profiles["Alice"].bio, "migrated", "preload reads migrated canonical data")
    assertEq(marketCacheReset, true, "runOfflineMigration invalidated YeseMarketServer cache")
    YeseMarketServer = nil
end)

-- R5-06 (P0-06): Maintenance lock MUST remain held when post-migration verification is pending
runTest("R5-06 (P0-06): Maintenance lock retained when post-migration verification returns pending", function()
    resetEnv()
    gmdTables["MewrenCasino_V2"] = {
        accounts = { ["76561198000000011"] = { sid = "76561198000000011", r = 300, b = 0, holds = {} } },
        seq = 1, audit = {},
    }
    -- Pre-existing 0-balance canonical shell (no per-account audit) forces post-migration dryRun -> pending
    assert(WH_Storage.saveDualSlot("casino", "accounts", {
        accounts = { ["76561198000000011"] = { sid = "76561198000000011", r = 0, b = 0, holds = {} } },
        seq = 0, aliases = {}, audit = {},
    }, true))
    local bDoc = assert(Mig.createColdBackup())
    local manifest, mErr = Mig.runOfflineMigration({ backupId = bDoc.backupId })
    assert(manifest and manifest.status == "pending", "post-migration status is pending")
    assertEq(mErr, "migration_verification_pending", "returns pending error")
    local locked = WH_Storage.isMaintenanceLocked(true)
    assertEq(locked, true, "maintenance lock MUST stay locked on pending verification")
end)

-- R5-07 (P0-07): Corrupt market/_bucket_index.json fails closed and is NEVER overwritten
runTest("R5-07 (P0-07): Corrupt market/_bucket_index.json fails closed without overwrite", function()
    resetEnv()
    local idxPath = WH_Storage.singlePath("market", "_bucket_index")
    msFiles[idxPath] = "{BROKEN_CORRUPT_INDEX"
    gmdTables["YeseMarketStats"] = { volume = 123 }
    local bDoc = assert(Mig.createColdBackup())
    local manifest, mErr = Mig.runOfflineMigration({ backupId = bDoc.backupId })
    assert(manifest == nil and tostring(mErr):find("market_index_corrupt", 1, true), "corrupt index blocked migration: " .. tostring(mErr))
    assertEq(msFiles[idxPath], "{BROKEN_CORRUPT_INDEX", "corrupt index file NOT overwritten")
end)

-- R5-08 (P1-01): pruneLegacy fails closed and retains maintenance lock if PRUNE_RESULT_PATH write fails
runTest("R5-08 (P1-01): pruneLegacy checks prune result write failure & retains maintenance lock", function()
    resetEnv()
    gmdTables["Mewren_CharacterProfiles_v1"] = { profiles = { ["Alice"] = { bio = "ok" } } }
    local bDoc = assert(Mig.createColdBackup())
    local manifest = assert(Mig.runOfflineMigration({ backupId = bDoc.backupId }))
    assertEq(manifest.status, "verified", "verified before prune")
    -- Inject write failure specifically for backup/migration_prune_result.json
    msFailWritePath = "backup/migration_prune_result.json"
    local pRes, pErr = Mig.pruneLegacy({ confirm = "PRUNE_LEGACY_VERIFIED" })
    msFailWritePath = nil
    assert(pErr and tostring(pErr):find("prune_result_write_failed", 1, true), "prune reported write failure: " .. tostring(pErr))
    assertEq(WH_Storage.isMaintenanceLocked(true), true, "maintenance lock retained on prune result write failure")
end)

-- R5-09 (P1-02): WH_Storage.listFiles error return propagated (never silently treated as empty)
runTest("R5-09 (P1-02): WH_Storage.listFiles error return detected by callers", function()
    resetEnv()
    local prevStorage = _G.getModStorage
    _G.getModStorage = function() return nil end
    local list, err = WH_Storage.listFiles("activity/events")
    _G.getModStorage = prevStorage
    assert(type(list) == "table" and #list == 0 and err ~= nil, "listFiles returns non-nil err when storage unavailable")
end)

-- R5-10 (P1-03): YeseMarketAuctions (plural) accepted; YeseMarketAuction rejected; non-authoritative PrivateStorage bucket fails closed
runTest("R5-10 (P1-03): Exact Market keys (YeseMarketAuctions) & PrivateStorage authoritative bucket enforcement", function()
    resetEnv()
    gmdTables["YeseMarketAuctions"] = { lots = { l1 = { price = 50 } } }
    gmdTables["YeseMarketAuction"] = { fake = true }
    local dry = assert(Mig.dryRun())
    local foundAuctions, foundBogus = false, false
    for _, k in ipairs(dry.keys) do
        if k.gmdKey == "YeseMarketAuctions" then foundAuctions = true end
        if k.gmdKey == "YeseMarketAuction" then foundBogus = true end
    end
    assertEq(foundAuctions, true, "YeseMarketAuctions recognized")
    assertEq(foundBogus, false, "YeseMarketAuction rejected from authoritative list")

    -- Non-authoritative key inside YeseMarketPrivateStorage must fail closed
    YeseMarketServer = {
        PrivateStore = {
            ReadOnly = function() return { ["EvilUnrelatedKey"] = { x = 1 } } end,
        },
    }
    gmdTables["YeseMarketPrivateStorage"] = { storageId = "priv_bad" }
    local dryBad = assert(Mig.dryRun())
    assertEq(dryBad.status, "pending", "non-authoritative private bucket blocks dryRun")
    local bDoc = assert(Mig.createColdBackup())
    local migRes, migErr = Mig.runOfflineMigration({ backupId = bDoc.backupId })
    assert(migRes == nil and tostring(migErr):find("non_authoritative_private_bucket", 1, true), "migration rejected non-authoritative private bucket: " .. tostring(migErr))
    YeseMarketServer = nil
end)

-- R5-11 (P1-04): Nested sharded cold backup reassembly & tamper detection
runTest("R5-11 (P1-04): Nested sharded cold backup reassembles identically & catches shard tampering", function()
    resetEnv()
    local bigAccounts = {}
    local pad = string.rep("Z", 1024)
    for i = 1, 350 do
        bigAccounts["765611980000" .. string.format("%05d", i)] = { sid = tostring(i), r = i * 5, b = 0, memo = pad }
    end
    gmdTables["MewrenCasino_V2"] = { accounts = bigAccounts, seq = 99, aliases = {}, audit = {} }
    local bDoc, bErr = Mig.createColdBackup({ backupId = "r5_reassemble" })
    assert(bDoc and not bErr, "sharded backup created: " .. tostring(bErr))
    assert(bDoc.shardCount >= 2, "split into multiple shards")
    local reassembled, rErr = Mig.reassembleColdBackup("r5_reassemble")
    assert(reassembled and not rErr, "reassembled cleanly: " .. tostring(rErr))
    assertEq(reassembled["MewrenCasino_V2"].accounts["76561198000000350"].r, 350 * 5, "350th account intact after reassembly")
    -- Tamper with one shard's bytes -> verifyColdBackup must fail
    local firstShard = bDoc.shards[1].path
    msFiles[firstShard] = msFiles[firstShard]:gsub("ZZZZ", "XXXX", 1)
    local okV, vErr = Mig.verifyColdBackup("r5_reassemble")
    assertEq(okV, false, "tampered shard rejected: " .. tostring(vErr))
end)

-- R5-12 (P2-01): Explicit one-time JOB=<id> token allows intentional admin re-run while blocking replay
runTest("R5-12 (P2-01): processCommandFile supports JOB=<id> intentional re-run while blocking accidental replay", function()
    resetEnv()
    gmdTables["Mewren_CharacterProfiles_v1"] = { profiles = { ["Alice"] = { bio = "ok" } } }
    msFiles["backup/migration_command.txt"] = "DRY_RUN JOB=20261220_01"
    local ok1, res1 = Mig.processCommandFile()
    assert(ok1 and type(res1) == "table", "JOB=01 ran")
    -- Simulate crash where command.txt was not overwritten to DONE, but lock recorded DONE:DRY_RUN:<fp>
    msFiles["backup/migration_command.txt"] = "DRY_RUN JOB=20261220_01"
    local ok2, res2 = Mig.processCommandFile()
    assert(ok2 and res2 == "command_already_executed_by_lock", "same JOB=01 blocked against replay")
    -- Admin intentionally submits a new JOB=02
    msFiles["backup/migration_command.txt"] = "DRY_RUN JOB=20261220_02"
    local ok3, res3 = Mig.processCommandFile()
    assert(ok3 and type(res3) == "table", "new JOB=02 intentionally executed")
end)


-- =============================================================================
-- ROUND 6 TARGETED REMEDIATION TESTS (R6-01 ~ R6-06)
-- =============================================================================

-- R6-01 (P0-01): Legacy ModStorage market bucket (900) preserved over legacy GMD (50) for BOTH market & currency
runTest("R6-01 (P0-01): Legacy ModStorage market bucket (900) wins over GMD (50) in market AND currency", function()
    resetEnv()
    local WH_Paths = require "Core/WH_StoragePaths"
    local legMkt = { _key = "YeseMarketPlayer_MktHero", _seq = 2, coins = 900, mewCoins = 15 }
    msFiles[WH_Paths.legacySlotPath("market", "YeseMarketPlayer_MktHero", 0, false)] = J.encode(legMkt)
    legMkt._seq = 1
    msFiles[WH_Paths.legacySlotPath("market", "YeseMarketPlayer_MktHero", 1, false)] = J.encode(legMkt)
    msFiles[WH_Paths.legacyMarkerPath("market", "YeseMarketPlayer_MktHero", false)] = "1"
    msFiles[WH_Paths.legacyTxPath("market", "YeseMarketPlayer_MktHero", false)] = "OK:2"
    gmdTables["YeseMarketPlayer_MktHero"] = { coins = 50, mewCoins = 1 }

    local bDoc = assert(Mig.createColdBackup())
    local manifest, mErr = Mig.runOfflineMigration({ backupId = bDoc.backupId })
    assert(manifest and not mErr and manifest.status == "verified", "R6-01 migration failed: " .. tostring(mErr))

    local mRow, mLoadErr, mMeta = WH_Storage.loadDualSlotReadOnly("market", "YeseMarketPlayer_MktHero")
    assert(not mLoadErr and mRow and mMeta.source == "modstorage", "market bucket promoted to canonical")
    assertEq(mRow.coins, 900, "canonical market bucket preserves 900 coins from legacy_modstorage")

    local cRow, cLoadErr, cMeta = WH_Storage.loadDualSlotReadOnly("currency", "MktHero")
    assert(not cLoadErr and cRow and cMeta.source == "modstorage", "currency account created from promoted market")
    assertEq(cRow.balances.coins, 900, "canonical currency preserves 900 coins (NOT 50)")
end)

-- R6-02 (P0-02a): dryRun strictly calls currencyShopTotalsReadOnly and NEVER write-capable currencyShopTotals
runTest("R6-02 (P0-02a): dryRun uses pure read-only currencyShopTotalsReadOnly (0 calls to write-capable API)", function()
    resetEnv()
    local writeApiCalls = 0
    local readOnlyApiCalls = 0
    MewrenGuildServer = {
        currencyShopTotals = function(u)
            writeApiCalls = writeApiCalls + 1
            return { recipePages = 10, researchData = 10 }
        end,
        currencyShopTotalsReadOnly = function(u)
            readOnlyApiCalls = readOnlyApiCalls + 1
            return { recipePages = 0, researchData = 0 }, nil
        end,
    }
    gmdTables["YeseMarketPlayer_DryUser"] = { coins = 10, winterHomeGunsmith = { recipePages = 1, researchData = 1 } }
    local dry = assert(Mig.dryRun())
    assertEq(writeApiCalls, 0, "dryRun must NEVER invoke write-capable currencyShopTotals")
    assert(readOnlyApiCalls >= 1, "dryRun invoked currencyShopTotalsReadOnly")
    MewrenGuildServer = nil
end)

-- R6-03 (P0-02b): Guild shop read-only error / unresolved pending blocks reconciliation (NEVER verified)
runTest("R6-03 (P0-02b): Guild shop read-only error blocks dryRun reconciliation (never verified)", function()
    resetEnv()
    gmdTables["YeseMarketPlayer_ErrUser"] = { coins = 10, winterHomeGunsmith = { recipePages = 5, researchData = 2 } }
    assert(WH_Storage.saveDualSlot("market", "YeseMarketPlayer_ErrUser", { coins = 10, winterHomeGunsmith = { recipePages = 5, researchData = 2 } }, true))
    assert(WH_Storage.saveSingle("market", "_bucket_index", { schema = 1, keys = { ["YeseMarketPlayer_ErrUser"] = true } }))
    assert(WH_Storage.saveDualSlot("currency", "ErrUser", {
        _key = "ErrUser", _seq = 0, schema = 4, coinsMigrated = true, revision = 1,
        balances = { coins = 10, mew_coins = 0, recipe_pages = 5, research_data = 2 },
        guildShopGranted = { recipePages = 0, researchData = 0 },
        ledger = {}, ledgerHead = 0, ledgerCount = 0, receipts = {}, dirtyReceiptOrder = {},
        sidecarCleanupPending = false, recoveryLock = false, recoveryReason = "",
    }, true))
    MewrenGuildServer = {
        currencyShopTotalsReadOnly = function(u)
            return nil, "currency_shop_pending_unresolved"
        end,
    }
    local dry = assert(Mig.dryRun())
    assertEq(dry.currencyReconciliation.status, "blocked", "pending/error guild shop blocks reconciliation")
    assertEq(dry.status, "pending", "overall dryRun blocked (never verified)")
    MewrenGuildServer = nil
end)

-- R6-04 (P0-03): REAL Craps partial commit (Accounts succeeds, persistCraps fails) freezes table & persists recovery lock
runTest("R6-04 (P0-03): REAL Craps partial commit freezes table, blocks phase advance, defers push & locks casino/craps", function()
    resetEnv()
    local accSaveCalls = 0
    local pushCalls = 0
    local rewardCalls = 0
    local savedLoaded = {}
    for _, k in ipairs({ "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout", "KnoxGamble_Server", "MewrenCasino/Accounts", "MewrenCasino/Rooms" }) do
        savedLoaded[k] = package.loaded[k]
    end
    local prevKG = _G.KnoxGamble
    local prevGetTsMs = _G.getTimestampMs
    _G.getTimestampMs = function() return 200000 end
    _G.KnoxGamble = {
        M = function(k) return k end,
        money = function(n) return tostring(n) end,
        Server = {
            random = function() return 4 end,
            keyOf = function(p) return p and p:getUsername() or "" end,
            reply = function() end,
            rewards = function() rewardCalls = rewardCalls + 1 end,
        },
        Craps = {
            nextPoint = function(pt, tot) return pt, false end,
            settle = function(bets) return {}, { { outcome = "win", win = 50, back = 100, bet = bets[1] } } end,
            canTakeDown = function() return true end,
            spotOf = function() return "pass" end,
        },
        CrapsLayout = { spots = {} },
    }
    package.loaded["KnoxGamble/KG_Core"] = true
    package.loaded["KnoxGamble/KG_Craps"] = true
    package.loaded["KnoxGamble/KG_CrapsLayout"] = true
    package.loaded["KnoxGamble_Server"] = true
    local buckets, indices = {}, {}
    package.loaded["MewrenCasino/Rooms"] = {
        bucket = function(k) buckets[k] = buckets[k] or {}; return buckets[k] end,
        index  = function(k) indices[k] = indices[k] or {}; return indices[k] end,
        begin  = function() end,
        reset  = function(k) buckets[k] = {}; indices[k] = {} end,
    }
    package.loaded["MewrenCasino/Accounts"] = {
        crapsResult = function(u, r, pt, deferPush)
            if not deferPush then pushCalls = pushCalls + 1 end
        end,
        mergeHolds = function() end,
        saveDb = function() accSaveCalls = accSaveCalls + 1; return true, nil end,
        resetCache = function() end,
        byName = function() return { sid = "s1", r = 100, b = 0, holds = {} } end,
        total = function(h) return (h.r or 0) + (h.b or 0) end,
        refund = function() end,
        player = function() return { isDead = function() return false end } end,
        push = function() pushCalls = pushCalls + 1 end,
    }

    local chunk = assert(loadfile(REPO .. "/src/modules/casino/server/KnoxGamble_CrapsServer.lua"))
    chunk()
    local CS = _G.KnoxGamble.CrapsServer
    CS.resetStoreForTest()
    -- Seed initial canonical casino/craps so next save targets slot 1
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = { Alice = { point = 6, bets = {} } }, owed = {} }, true))
    CS.store()

    -- Inject failure specifically on the exact next craps slot write (while E.saveDb() SUCCEEDS!)
    local curSeq = tonumber(CS.store()._seq) or 0
    local nextSlot = (curSeq + 1) % 2
    msFailWritePath = WH_Storage.slotPath("casino", "craps", nextSlot)
    local tbl = {
        key = "10,10,0", phase = "betting", roll = 0, point = 6, history = {},
        order = { "Alice" },
        players = { Alice = { name = "Alice", colour = 1, bets = { { kind = "pass", amount = 50, mcKey = "k1" } } } },
        riding = {}, bots = {}, seats = {}, shooterIndex = 1,
    }
    CS.rollForTest(tbl)
    msFailWritePath = nil

    assertEq(accSaveCalls, 1, "Accounts saveDb succeeded once")
    assertEq(tbl.frozen, true, "table frozen on partial commit")
    assertEq(tbl.phase, "betting", "table phase did NOT advance to results on partial commit")
    assertEq(tbl.roll, 0, "table roll counter did NOT advance on partial commit")
    assertEq(pushCalls, 0, "E.push deferred and NOT sent on partial commit")
    assertEq(rewardCalls, 0, "rewards NOT granted on partial commit")
    local _, _, cMeta = WH_Storage.loadDualSlotReadOnly("casino", "craps")
    assert(cMeta and cMeta.persistedLock == true, "casino/craps has persistent recovery lock after partial commit")

    -- Subsequent roll on frozen table must be completely blocked
    CS.rollForTest(tbl)
    assertEq(accSaveCalls, 1, "frozen table blocks subsequent rolls")

    _G.KnoxGamble = prevKG
    _G.getTimestampMs = prevGetTsMs
    for k, v in pairs(savedLoaded) do package.loaded[k] = v end
end)

-- R6-05 (P0-04): ensureStartupMigration retains failed state on repeat calls & engages maintenance lock
runTest("R6-05 (P0-04): ensureStartupMigration preserves failed state & locks maintenance before business init", function()
    resetEnv()
    gmdTables["Mewren_CharacterProfiles_v1"] = { profiles = { ["Alice"] = { bio = "x" } } }
    msFiles["backup/migration_command.txt"] = "MIGRATE nonexistent_backup_id"
    Mig.resetStartupGuardForTest()
    local ok1, err1 = Mig.ensureStartupMigration()
    assertEq(ok1, false, "first call fails on invalid backup")
    local ok2, err2 = Mig.ensureStartupMigration()
    assertEq(ok2, false, "second call MUST still return false (never true, already_ran!)")
    assertEq(err2, err1, "second call returns preserved startup error")
    assertEq(WH_Storage.isMaintenanceLocked(true), true, "maintenance lock engaged on startup failure")
end)

-- R6-06 (P1-01): WH_Storage.listFiles distinguishes missing API / nil result from empty directory
runTest("R6-06 (P1-01): WH_Storage.listFiles returns explicit errors for unsupported API and nil result", function()
    resetEnv()
    local prevStorage = _G.getModStorage
    -- Case 1: storage object has no listFiles / getFileList / files
    _G.getModStorage = function() return { exists = function() return false end } end
    local l1, e1 = WH_Storage.listFiles("activity/events")
    assertEq(#l1, 0, "empty list on unsupported")
    assertEq(e1, "list_files_unsupported", "explicit list_files_unsupported error")
    -- Case 2: storage:listFiles returns nil
    _G.getModStorage = function() return { listFiles = function() return nil end } end
    local l2, e2 = WH_Storage.listFiles("activity/events")
    assertEq(#l2, 0, "empty list on nil result")
    assertEq(e2, "list_files_nil_result", "explicit list_files_nil_result error")
    -- Case 3: storage:listFiles returns invalid format (number)
    _G.getModStorage = function() return { listFiles = function() return 123 end } end
    local l3, e3 = WH_Storage.listFiles("activity/events")
    assertEq(#l3, 0, "empty list on invalid format")
    assertEq(e3, "list_files_invalid_format", "explicit list_files_invalid_format error")
    _G.getModStorage = prevStorage
end)

-- =============================================================================
-- Round 7 Targeted Remediation Tests (P0-01 ~ P0-03)
-- =============================================================================

-- R7-01 (P0-01a): Normal OnSave / persistStore / saveDualSlot MUST NOT clear casino/craps persistent recovery lock
runTest("R7-01 (P0-01a): Craps persistent recovery lock survives Events.OnSave, persistStore & direct saveDualSlot", function()
    resetEnv()
    local prevKG = _G.KnoxGamble
    local prevGetTsMs = _G.getTimestampMs
    local prevEvents = _G.Events
    local onSaveHandlers = {}
    _G.Events = {
        OnSave = { Add = function(fn) onSaveHandlers[#onSaveHandlers + 1] = fn end },
    }
    _G.getTimestampMs = function() return 10000 end
    local savedLoaded = {}
    for _, mod in ipairs({
        "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout",
        "KnoxGamble_Server", "MewrenCasino/Rooms", "MewrenCasino/Accounts"
    }) do
        savedLoaded[mod] = package.loaded[mod]
    end
    _G.KnoxGamble = {
        maxBet = 1000, funStack = 100,
        M = function(k) return tostring(k) end,
        money = function(n) return tostring(n) end,
        Server = {
            keyOf = function() return "Alice" end,
            random = function() return 3 end,
            cashOf = function() return 100 end,
            plaquesOf = function() return 0 end,
            reply = function() end,
            rewards = function() end,
            noCash = function(m) return m end,
        },
        Craps = {
            rollSeconds = 30, computers = 0,
            nextPoint = function() return nil, false end,
            settle = function(bets)
                return {}, { { outcome = "win", back = 100, win = 50, bet = bets[1] } }
            end,
            canTakeDown = function() return true end,
            distance = function() return 0 end,
            clean = function(b) return b end,
            canBet = function() return true end,
            spotOf = function() return "pass" end,
            numberOf = function() return 6 end,
            oddsUnit = function() return 10 end,
            oddsLimit = function() return 200 end,
        },
        CrapsLayout = { spots = {} },
    }
    for _, mod in ipairs({ "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout", "KnoxGamble_Server" }) do
        package.loaded[mod] = true
    end
    package.loaded["MewrenCasino/Rooms"] = {
        bucket = function() return {} end,
        index = function() return {} end,
        reset = function() end,
        begin = function() end,
        allReady = function() return true end,
        allDecided = function() return true end,
        ready = function() end,
    }
    package.loaded["MewrenCasino/Accounts"] = {
        crapsResult = function() end,
        mergeHolds = function() end,
        saveDb = function() return true, nil end,
        resetCache = function() end,
        byName = function() return { sid = "s1", r = 100, b = 0, holds = {} } end,
        total = function(h) return (h.r or 0) + (h.b or 0) end,
        refund = function() end,
        player = function() return { isDead = function() return false end, getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end } end,
        push = function() end,
    }

    local chunk = assert(loadfile(REPO .. "/src/modules/casino/server/KnoxGamble_CrapsServer.lua"))
    chunk()
    local CS = _G.KnoxGamble.CrapsServer
    CS.resetStoreForTest()
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = { Alice = { point = 6, bets = {} } }, owed = {} }, true))
    CS.store()

    -- Trigger partial commit failure -> persistent lock on casino/craps
    local curSeq = tonumber(CS.store()._seq) or 0
    msFailWritePath = WH_Storage.slotPath("casino", "craps", (curSeq + 1) % 2)
    local tbl = {
        key = "10,10,0", x = 10, y = 10, z = 0, phase = "betting", roll = 0, point = 6, history = {},
        order = { "Alice" },
        players = { Alice = { name = "Alice", colour = 1, bets = { { kind = "pass", amount = 50, mcKey = "k1" } } } },
        riding = {}, bots = {}, seats = {}, shooterIndex = 1,
    }
    CS.rollForTest(tbl)
    msFailWritePath = nil

    local lockedBefore = WH_Storage.getPersistentLock("casino", "craps")
    assertEq(lockedBefore, true, "recovery lock persisted after partial commit")

    -- Simulate normal world save (Events.OnSave)
    for _, fn in ipairs(onSaveHandlers) do fn() end
    local lockedAfterOnSave = WH_Storage.getPersistentLock("casino", "craps")
    assertEq(lockedAfterOnSave, true, "recovery lock MUST survive Events.OnSave")

    -- Direct persistStore and direct saveDualSlot without admin override MUST be rejected
    local okP, errP = CS.persistStore()
    assertEq(okP, false, "persistStore blocked while recovery lock active")
    assert(tostring(errP):find("persisted_lock", 1, true) ~= nil, "persistStore reports persisted_lock")
    local okDirect, errDirect = WH_Storage.saveDualSlot("casino", "craps", CS.store(), false)
    assertEq(okDirect, false, "direct saveDualSlot blocked while recovery lock active")
    assert(tostring(errDirect):find("persisted_lock", 1, true) ~= nil, "saveDualSlot reports persisted_lock")
    local _, _, metaAfter = WH_Storage.loadDualSlotReadOnly("casino", "craps")
    assert(metaAfter and metaAfter.persistedLock == true, "loadDualSlotReadOnly still sees persistedLock=true")

    _G.KnoxGamble = prevKG
    _G.getTimestampMs = prevGetTsMs
    _G.Events = prevEvents
    for k, v in pairs(savedLoaded) do package.loaded[k] = v end
end)

-- R7-02 (P0-01b): Frozen / locked Craps blocks bet, odds, takedown, roll, ready, leave, open, refund, closeTable & tickTable
runTest("R7-02 (P0-01b): Frozen/locked Craps blocks all bet/odds/takedown/leave/open/refund/close/tick entrypoints", function()
    resetEnv()
    local prevKG = _G.KnoxGamble
    local prevGetTsMs = _G.getTimestampMs
    local prevGetCell = _G.getCell
    _G.getTimestampMs = function() return 10000 end
    _G.getCell = function() return { getGridSquare = function() return {} end } end
    local savedLoaded = {}
    for _, mod in ipairs({
        "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout",
        "KnoxGamble_Server", "MewrenCasino/Rooms", "MewrenCasino/Accounts"
    }) do
        savedLoaded[mod] = package.loaded[mod]
    end
    local holdCalls, refundCalls, saveCalls, replies = 0, 0, 0, {}
    _G.KnoxGamble = {
        maxBet = 1000, funStack = 100,
        M = function(k) return tostring(k) end,
        money = function(n) return tostring(n) end,
        Server = {
            keyOf = function() return "Alice" end,
            random = function() return 3 end,
            cashOf = function() return 500 end,
            plaquesOf = function() return 0 end,
            reply = function(_, cmd, payload) replies[#replies + 1] = { cmd = cmd, msg = payload and payload.message } end,
            rewards = function() end,
            noCash = function(m) return m end,
            inAnyGame = function() return nil end,
            refundLeftover = function() end,
        },
        Craps = {
            rollSeconds = 30, computers = 0,
            nextPoint = function() return nil, false end,
            settle = function(bets) return bets, {} end,
            canTakeDown = function() return true end,
            distance = function() return 0 end,
            clean = function(b) return b end,
            canBet = function() return true end,
            spotOf = function() return "pass" end,
            numberOf = function() return 6 end,
            oddsUnit = function() return 10 end,
            oddsLimit = function() return 200 end,
            tableAt = function() return { x = 10, y = 10, z = 0, nx = 10, ny = 10, face = "N" } end,
        },
        CrapsLayout = { spots = {} },
    }
    for _, mod in ipairs({ "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout", "KnoxGamble_Server" }) do
        package.loaded[mod] = true
    end
    local roomTables, roomMembers = {}, {}
    package.loaded["MewrenCasino/Rooms"] = {
        bucket = function() return roomTables end,
        index = function() return roomMembers end,
        reset = function() end,
        begin = function() end,
        allReady = function() return true end,
        allDecided = function() return true end,
        ready = function() end,
    }
    package.loaded["MewrenCasino/Accounts"] = {
        uid = function(p) return p .. "_1" end,
        hold = function() holdCalls = holdCalls + 1; return true end,
        refundPlayer = function() refundCalls = refundCalls + 1 end,
        crapsResult = function() end,
        mergeHolds = function() end,
        saveDb = function() saveCalls = saveCalls + 1; return true, nil end,
        resetCache = function() end,
        byName = function() return { sid = "s1", r = 500, b = 0, holds = { ["craps:k1"] = { r = 50, b = 0 } } } end,
        total = function(h) return (h.r or 0) + (h.b or 0) end,
        refund = function() refundCalls = refundCalls + 1 end,
        player = function() return { isDead = function() return false end, getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end } end,
        push = function() end,
    }

    local chunk = assert(loadfile(REPO .. "/src/modules/casino/server/KnoxGamble_CrapsServer.lua"))
    chunk()
    local CS = _G.KnoxGamble.CrapsServer
    CS.resetStoreForTest()
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = { Alice = { point = 6, bets = { { kind = "pass", amount = 50, mcKey = "k1" } } } }, owed = {} }, true))
    assert(WH_Storage.setPersistentLock("casino", "craps", "craps_partial_commit:Alice"))

    local player = { isDead = function() return false end, getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end }
    local tbl = {
        key = "10,10,0", x = 10, y = 10, z = 0, phase = "betting", roll = 0, point = 6, history = {},
        order = { "Alice" },
        players = { Alice = { name = "Alice", colour = 1, bets = { { kind = "pass", amount = 50, mcKey = "k1", mcOdds = "o1" } } } },
        riding = {}, bots = {}, seats = { { username = "Alice" } }, shooterIndex = 1,
    }
    roomTables["10,10,0"] = tbl
    roomMembers["Alice"] = "10,10,0"

    -- Every single player action and table maintenance entry MUST be blocked
    CS.handle(player, "cr_bet", { roll = 0, bet = { kind = "field", amount = 25 } })
    CS.handle(player, "cr_odds", { roll = 0, kind = "pass", amount = 20 })
    CS.handle(player, "cr_takedown", { roll = 0, kind = "pass" })
    CS.handle(player, "cr_roll", { roll = 0 })
    CS.handle(player, "cr_ready", { roll = 0 })
    CS.handle(player, "cr_leave", {})
    CS.refund(player)
    CS.closeTableForTest(tbl, "gone", true)
    CS.tickTable(tbl, 99999999)
    roomMembers["Alice"] = nil
    CS.handle(player, "cr_open", { x = 10, y = 10, z = 0 })

    assertEq(holdCalls, 0, "no E.hold mutations allowed while locked")
    assertEq(refundCalls, 0, "no E.refund mutations allowed while locked")
    assertEq(saveCalls, 0, "no E.saveDb mutations allowed while locked")
    assertEq(tbl.frozen, true, "table remains frozen")
    assert(roomTables["10,10,0"] == tbl, "closeTable/tickTable did not drop frozen table")
    assertEq(#tbl.players.Alice.bets, 1, "existing bets untouched while locked")

    _G.KnoxGamble = prevKG
    _G.getTimestampMs = prevGetTsMs
    _G.getCell = prevGetCell
    for k, v in pairs(savedLoaded) do package.loaded[k] = v end
end)

-- R7-03 (P0-02): Missing MewrenGuildServer (nil) MUST classify reconciliation as unverifiable (never verified!)
runTest("R7-03 (P0-02): Missing MewrenGuildServer (nil) blocks dryRun reconciliation as unverifiable", function()
    resetEnv()
    MewrenGuildServer = nil
    gmdTables["YeseMarketPlayer_NoGuildUser"] = {
        coins = 100, mewCoins = 5,
        winterHomeGunsmith = { recipePages = 10, researchData = 4 },
    }
    assert(WH_Storage.saveDualSlot("market", "YeseMarketPlayer_NoGuildUser", {
        coins = 100, mewCoins = 5,
        winterHomeGunsmith = { recipePages = 10, researchData = 4 },
    }, true))
    assert(WH_Storage.saveDualSlot("currency", "NoGuildUser", {
        schema = 4, version = 2, coinsMigrated = true,
        balances = { coins = 100, mew_coins = 5, guild_contrib = 0, casino_chips = 0, recipe_pages = 10, research_data = 4 },
    }, true))

    local report, err = Mig.dryRun({ writeReport = false })
    assertEq(err, nil, "dryRun completes without crashing")
    assertEq(report.currencyReconciliation.status, "blocked", "nil MewrenGuildServer MUST block reconciliation (never verified)")
    assertEq(report.currencyReconciliation.currencies.recipe_pages.unverifiable, 1, "recipe_pages marked unverifiable")
    assertEq(report.currencyReconciliation.currencies.research_data.unverifiable, 1, "research_data marked unverifiable")
end)

-- R7-04 (P0-03): Failed startup migration persists failure across restarts even if maintenance lock write fails
runTest("R7-04 (P0-03): Failed startup migration stays failed across restarts even when maintenance lock write fails", function()
    resetEnv()
    gmdTables["Mewren_CharacterProfiles_v1"] = { profiles = { ["Alice"] = { bio = "x" } } }
    msFiles["backup/migration_command.txt"] = "MIGRATE nonexistent_backup_id"
    -- Inject write failure specifically on backup/migration_maintenance.lock!
    msFailWritePath = "backup/migration_maintenance.lock"
    Mig.resetStartupGuardForTest()
    local ok1, err1 = Mig.ensureStartupMigration()
    msFailWritePath = nil
    assertEq(ok1, false, "first startup migration fails")
    assert(tostring(err1):find("maintenance_lock_write_failed", 1, true) ~= nil, "maintenance lock write failure explicitly reported")
    assert(tostring(msFiles["backup/migration_command.txt"]):sub(1, 7) == "FAILED:", "command file marked FAILED:, not DONE:")
    assert(tostring(msFiles["backup/migration_command_lock.txt"]):sub(1, 7) == "FAILED:", "command lock marked FAILED:, not DONE:")

    -- Simulate full server restart (in-memory guard reset)
    Mig.resetStartupGuardForTest()
    local ok2, err2 = Mig.ensureStartupMigration()
    assertEq(ok2, false, "restart MUST still return false (never true, no_pending_command!)")
    assert(tostring(err2):find("previous_command_failed", 1, true) ~= nil, "restart reports previous_command_failed")
    assertEq(WH_Storage.isMaintenanceLocked(true), true, "restart re-attempts and persists maintenance lock once I/O recovers")

    -- Even if command file & lock are cleared while maintenance lock remains active, restart MUST stay failed
    msFiles["backup/migration_command.txt"] = nil
    msFiles["backup/migration_command_lock.txt"] = nil
    Mig.resetStartupGuardForTest()
    local ok3, err3 = Mig.ensureStartupMigration()
    assertEq(ok3, false, "active maintenance lock keeps restart blocked even when command files removed")
    assert(tostring(err3):find("maintenance_locked", 1, true) ~= nil, "restart reports maintenance_locked")
end)

-- =============================================================================
-- Round 8 Targeted Remediation Tests (P0-01 ~ P0-02, P1-01)
-- =============================================================================

-- R8-01 (P0-01a): REAL Accounts.lua E.recover() MUST skip craps:* holds while casino/craps persistent recovery lock is active
runTest("R8-01 (P0-01a): REAL Accounts.recover preserves craps holds when casino/craps recovery lock is active", function()
    resetEnv()
    local prevMC = _G.MewrenCasino
    local prevZombRand = _G.ZombRand
    local prevGetTsMs = _G.getTimestampMs
    local prevIsServer = _G.isServer
    _G.ZombRand = function() return 42 end
    _G.getTimestampMs = function() return 20000 end
    _G.isServer = function() return true end
    _G.MewrenCasino = {
        emit = function() end,
        cfg = function() return {} end,
        Config = { read = function() return {} end },
    }
    local savedLoaded = {
        ["MewrenCasino/Accounts"] = package.loaded["MewrenCasino/Accounts"],
        ["MewrenCasino/Config"] = package.loaded["MewrenCasino/Config"],
        ["MewrenActivity/Tasks/MAT_Core"] = package.loaded["MewrenActivity/Tasks/MAT_Core"],
    }
    package.loaded["MewrenCasino/Config"] = {
        usesSteamIdentity = function() return true end,
        useSteamID = function() return true end,
        cfg = function() return {} end,
        emit = function() end,
    }
    package.loaded["MewrenActivity/Tasks/MAT_Core"] = {
        useSteamID = function() return true end,
        identity = function() return "76561198000001001" end,
    }
    package.loaded["MewrenCasino/Accounts"] = nil

    assert(WH_Storage.saveDualSlot("casino", "accounts", {
        accounts = {
            ["76561198000001001"] = {
                sid = "76561198000001001", name = "Alice", r = 100, b = 0,
                holds = {
                    ["craps:k1"] = { r = 50, b = 0, eligible = 50 },
                    ["blackjack:b1"] = { r = 20, b = 0, eligible = 20 },
                },
                stacks = {},
            },
        },
        seq = 1, audit = {},
    }, true))
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = { Alice = { point = 6, bets = {} } }, owed = {} }, true))
    assert(WH_Storage.setPersistentLock("casino", "craps", "craps_partial_commit:Alice"))

    assert(WH_Storage.saveDualSlot("currency", "Alice", {
        schema = 4, version = 2, coinsMigrated = true,
        balances = { coins = 0, mew_coins = 0, guild_contrib = 0, casino_chips = 0, recipe_pages = 0, research_data = 0 },
    }, true))
    local WH_Currency = require "Core/WH_Currency"
    if WH_Currency.resetCache then WH_Currency.resetCache() end
    local E = assert(loadfile(REPO .. "/src/modules/casino/server/Accounts.lua"))()
    local player = {
        getUsername = function() return "Alice" end,
        getSteamID = function() return "1001" end,
    }
    assertEq(WH_Storage.isAccountRecoveryLocked("Alice"), false, "Alice currency account is unlocked")
    E.recover(player)

    local acc = E.account(player)
    assertEq(acc.r, 120, "only non-craps blackjack hold (20) recovered; craps hold (50) NOT refunded into balance")
    assert(acc.holds["craps:k1"] ~= nil and acc.holds["craps:k1"].r == 50, "craps hold remains intact for admin review")
    assertEq(acc.holds["blackjack:b1"], nil, "non-craps hold recovered cleanly")
    assertEq(WH_Storage.getPersistentLock("casino", "craps"), true, "craps persistent recovery lock still active")

    _G.MewrenCasino = prevMC
    _G.ZombRand = prevZombRand
    _G.getTimestampMs = prevGetTsMs
    _G.isServer = prevIsServer
    for k, v in pairs(savedLoaded) do package.loaded[k] = v end
end)

-- R8-02 (P0-01b): Multi-player closeTable stops immediately on first partial commit failure (never mutates next player/rider)
runTest("R8-02 (P0-01b): Multi-player closeTable halts immediately after first partial commit without mutating next player", function()
    resetEnv()
    local prevKG = _G.KnoxGamble
    local prevGetTsMs = _G.getTimestampMs
    _G.getTimestampMs = function() return 10000 end
    local savedLoaded = {}
    for _, mod in ipairs({
        "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout",
        "KnoxGamble_Server", "MewrenCasino/Rooms", "MewrenCasino/Accounts"
    }) do
        savedLoaded[mod] = package.loaded[mod]
    end
    local accSaveCalls = 0
    _G.KnoxGamble = {
        maxBet = 1000, funStack = 100,
        M = function(k) return tostring(k) end,
        money = function(n) return tostring(n) end,
        Server = {
            keyOf = function(p) return p and p.name or "Alice" end,
            random = function() return 3 end,
            cashOf = function() return 100 end,
            plaquesOf = function() return 0 end,
            reply = function() end,
            rewards = function() end,
            noCash = function(m) return m end,
        },
        Craps = {
            rollSeconds = 30, computers = 0,
            nextPoint = function() return nil, false end,
            settle = function(bets) return bets, {} end,
            canTakeDown = function() return true end,
            distance = function() return 0 end,
            clean = function(b) return b end,
            canBet = function() return true end,
            spotOf = function() return "pass" end,
            numberOf = function() return 6 end,
            oddsUnit = function() return 10 end,
            oddsLimit = function() return 200 end,
        },
        CrapsLayout = { spots = {} },
    }
    for _, mod in ipairs({ "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout", "KnoxGamble_Server" }) do
        package.loaded[mod] = true
    end
    package.loaded["MewrenCasino/Rooms"] = {
        bucket = function() return {} end,
        index = function() return {} end,
        reset = function() end,
        begin = function() end,
        allReady = function() return true end,
        allDecided = function() return true end,
        ready = function() end,
    }
    package.loaded["MewrenCasino/Accounts"] = {
        crapsResult = function() end,
        mergeHolds = function() end,
        saveDb = function() accSaveCalls = accSaveCalls + 1; return true, nil end,
        resetCache = function() end,
        byName = function() return { sid = "s1", r = 100, b = 0, holds = { ["craps:k1"] = { r = 50, b = 0 }, ["craps:k2"] = { r = 50, b = 0 }, ["craps:k3"] = { r = 50, b = 0 } } } end,
        total = function(h) return (h.r or 0) + (h.b or 0) end,
        refund = function() end,
        player = function() return nil end,
        push = function() end,
    }

    local chunk = assert(loadfile(REPO .. "/src/modules/casino/server/KnoxGamble_CrapsServer.lua"))
    chunk()
    local CS = _G.KnoxGamble.CrapsServer
    CS.resetStoreForTest()
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = { Alice = {}, Bob = {}, Carol = {} }, owed = {} }, true))
    CS.store()

    -- Fail craps write on Alice (first player)
    local curSeq = tonumber(CS.store()._seq) or 0
    msFailWritePath = WH_Storage.slotPath("casino", "craps", (curSeq + 1) % 2)
    local tbl = {
        key = "10,10,0", phase = "betting", roll = 0, point = 6, history = {},
        order = { "Alice", "Bob" },
        players = {
            Alice = { name = "Alice", colour = 1, bets = { { kind = "pass", amount = 50, mcKey = "k1" } } },
            Bob = { name = "Bob", colour = 2, bets = { { kind = "pass", amount = 50, mcKey = "k2" } } },
        },
        riding = {
            Carol = { name = "Carol", colour = 3, bets = { { kind = "pass", amount = 50, mcKey = "k3" } } },
        },
        bots = {}, seats = {}, shooterIndex = 1,
    }
    CS.closeTableForTest(tbl, "gone", true)
    msFailWritePath = nil

    assertEq(accSaveCalls, 1, "closeTable MUST stop immediately after Alice partial commit (never save Bob/Carol)")
    assertEq(tbl.frozen, true, "table frozen after partial commit")
    assertEq(#tbl.players.Bob.bets, 1, "Bob bets untouched")
    assertEq(#tbl.riding.Carol.bets, 1, "Carol rider bets untouched")
    assertEq(WH_Storage.getPersistentLock("casino", "craps"), true, "persistent lock active")

    _G.KnoxGamble = prevKG
    _G.getTimestampMs = prevGetTsMs
    for k, v in pairs(savedLoaded) do package.loaded[k] = v end
end)

-- R8-03 (P0-02): Successful read-only DRY_RUN while maintenance lock is active MUST still block business init
runTest("R8-03 (P0-02): ensureStartupMigration stays blocked after successful DRY_RUN when maintenance lock is active", function()
    resetEnv()
    msFiles["backup/migration_maintenance.lock"] = "LOCKED:previous_migration_failed:1700000001"
    msFiles["backup/migration_command.txt"] = "DRY_RUN"
    Mig.resetStartupGuardForTest()

    local ok, err = Mig.ensureStartupMigration()
    assertEq(ok, false, "ensureStartupMigration MUST return false while maintenance lock remains active")
    assert(tostring(err):find("maintenance_locked", 1, true) ~= nil, "reports maintenance_locked")
    assert(tostring(msFiles["backup/migration_command.txt"]):sub(1, 5) == "DONE:", "DRY_RUN itself executed cleanly")
    assertEq(WH_Storage.isMaintenanceLocked(true), true, "maintenance lock still active")
end)

-- R8-04 (P1-01): Normal idle Craps tickTable (8 ticks) incurs ZERO repeated disk reads of casino/craps.tx
runTest("R8-04 (P1-01): Idle Craps tickTable uses in-memory persistent lock cache (0 repeated disk reads over 8 ticks)", function()
    resetEnv()
    local prevKG = _G.KnoxGamble
    local prevGetTsMs = _G.getTimestampMs
    local prevGetCell = _G.getCell
    local prevGetModStorage = _G.getModStorage
    _G.getTimestampMs = function() return 10000 end
    _G.getCell = function() return { getGridSquare = function() return {} end } end
    local savedLoaded = {}
    for _, mod in ipairs({
        "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout",
        "KnoxGamble_Server", "MewrenCasino/Rooms", "MewrenCasino/Accounts"
    }) do
        savedLoaded[mod] = package.loaded[mod]
    end
    _G.KnoxGamble = {
        maxBet = 1000, funStack = 100,
        M = function(k) return tostring(k) end,
        money = function(n) return tostring(n) end,
        Server = { keyOf = function() return "Alice" end, random = function() return 3 end, cashOf = function() return 100 end, plaquesOf = function() return 0 end, reply = function() end, rewards = function() end, noCash = function(m) return m end },
        Craps = { rollSeconds = 30, computers = 0, nextPoint = function() return nil, false end, settle = function(bets) return bets, {} end, canTakeDown = function() return true end, distance = function() return 0 end, clean = function(b) return b end, canBet = function() return true end, spotOf = function() return "pass" end, numberOf = function() return 6 end, oddsUnit = function() return 10 end, oddsLimit = function() return 200 end, tableAt = function() return { x = 10, y = 10, z = 0 } end },
        CrapsLayout = { spots = {} },
    }
    for _, mod in ipairs({ "KnoxGamble/KG_Core", "KnoxGamble/KG_Craps", "KnoxGamble/KG_CrapsLayout", "KnoxGamble_Server" }) do
        package.loaded[mod] = true
    end
    local roomTables = {}
    package.loaded["MewrenCasino/Rooms"] = {
        bucket = function() return roomTables end,
        index = function() return {} end,
        reset = function() end, begin = function() end,
        allReady = function() return false end, allDecided = function() return false end, ready = function() end,
    }
    package.loaded["MewrenCasino/Accounts"] = {
        crapsResult = function() end, mergeHolds = function() end, saveDb = function() return true, nil end,
        resetCache = function() end, byName = function() return nil end, total = function() return 0 end,
        refund = function() end, push = function() end,
        player = function() return { isDead = function() return false end, getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end } end,
    }

    local chunk = assert(loadfile(REPO .. "/src/modules/casino/server/KnoxGamble_CrapsServer.lua"))
    chunk()
    local CS = _G.KnoxGamble.CrapsServer
    CS.resetStoreForTest()
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {} }, true))

    -- Wrap storage:reader to count disk opens on casino/craps.tx
    local baseStorage = prevGetModStorage()
    local txReadCount = 0
    local wrapped = {}
    for k, v in pairs(baseStorage) do wrapped[k] = v end
    wrapped.reader = function(self, path)
        if path == "casino/craps.tx" then txReadCount = txReadCount + 1 end
        return baseStorage:reader(path)
    end
    _G.getModStorage = function() return wrapped end

    local tbl = {
        key = "10,10,0", x = 10, y = 10, z = 0, phase = "betting", roll = 0, point = nil, history = {},
        order = { "Alice" },
        players = { Alice = { name = "Alice", colour = 1, ready = false, bets = {} } },
        riding = {}, bots = {}, seats = { { username = "Alice" } }, shooterIndex = 1,
    }
    roomTables["10,10,0"] = tbl

    for i = 1, 8 do
        CS.tickTable(tbl, 10000 + i * 250)
    end
    assertEq(txReadCount, 0, "8 idle tickTable calls MUST perform 0 disk reads of casino/craps.tx")

    _G.getModStorage = prevGetModStorage
    _G.KnoxGamble = prevKG
    _G.getTimestampMs = prevGetTsMs
    _G.getCell = prevGetCell
    for k, v in pairs(savedLoaded) do package.loaded[k] = v end
end)

-- =============================================================================
-- Round 9 Targeted Remediation Tests (P0-01, P1-01)
-- =============================================================================

-- R9-01 (P0-01): Repeated E.recover() while craps recovery lock is active MUST NOT refund live non-craps bets
runTest("R9-01 (P0-01): Repeated E.recover() with deferred craps lock never refunds live non-craps holds/stacks", function()
    resetEnv()
    local prevMC = _G.MewrenCasino
    local prevZombRand = _G.ZombRand
    local prevGetTsMs = _G.getTimestampMs
    local prevIsServer = _G.isServer
    _G.ZombRand = function() return 42 end
    _G.getTimestampMs = function() return 30000 end
    _G.isServer = function() return true end
    _G.MewrenCasino = { emit = function() end, cfg = function() return {} end, Config = { read = function() return {} end } }
    local savedLoaded = {
        ["MewrenCasino/Accounts"] = package.loaded["MewrenCasino/Accounts"],
        ["MewrenCasino/Config"] = package.loaded["MewrenCasino/Config"],
        ["MewrenActivity/Tasks/MAT_Core"] = package.loaded["MewrenActivity/Tasks/MAT_Core"],
    }
    package.loaded["MewrenCasino/Config"] = {
        usesSteamIdentity = function() return true end,
        useSteamID = function() return true end,
        cfg = function() return {} end,
        emit = function() end,
    }
    package.loaded["MewrenActivity/Tasks/MAT_Core"] = {
        useSteamID = function() return true end,
        identity = function() return "76561198000001001" end,
    }
    package.loaded["MewrenCasino/Accounts"] = nil

    assert(WH_Storage.saveDualSlot("currency", "Alice", {
        schema = 4, version = 2, coinsMigrated = true,
        balances = { coins = 0, mew_coins = 0, guild_contrib = 0, casino_chips = 0, recipe_pages = 0, research_data = 0 },
    }, true))
    local WH_Currency = require "Core/WH_Currency"
    if WH_Currency.resetCache then WH_Currency.resetCache() end

    assert(WH_Storage.saveDualSlot("casino", "accounts", {
        accounts = {
            ["76561198000001001"] = {
                sid = "76561198000001001", name = "Alice", r = 100, b = 0,
                holds = { ["craps:k1"] = { r = 50, b = 0, eligible = 50 } },
                stacks = {},
            },
        },
        seq = 1, audit = {},
    }, true))
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = { Alice = { point = 6, bets = {} } }, owed = {} }, true))
    assert(WH_Storage.setPersistentLock("casino", "craps", "craps_partial_commit:Alice"))

    local E = assert(loadfile(REPO .. "/src/modules/casino/server/Accounts.lua"))()
    local player = { getUsername = function() return "Alice" end, getSteamID = function() return "76561198000001001" end }

    -- Pass 1: boot recovery runs once, keeps craps:k1 locked
    E.recover(player)
    local acc = E.account(player)
    assertEq(acc.r, 100, "initial boot recovery leaves craps hold untouched")
    assert(acc.holds["craps:k1"] ~= nil, "craps hold kept")

    -- Player now starts a live Blackjack hand & Poker stack in this boot
    acc.holds["blackjack:live_hand"] = { r = 30, b = 0, eligible = 30 }
    acc.stacks["poker"] = { r = 40, b = 0 }

    -- Pass 2: repeated E.recover() call (as done by KnoxGamble_Server.handle) MUST NOT touch live blackjack/poker!
    E.recover(player)
    assertEq(acc.r, 100, "repeated E.recover() MUST NOT refund live blackjack/poker into balance")
    assert(acc.holds["blackjack:live_hand"] ~= nil and acc.holds["blackjack:live_hand"].r == 30, "live blackjack hold intact")
    assert(acc.stacks["poker"] ~= nil and acc.stacks["poker"].r == 40, "live poker stack intact")
    assert(acc.holds["craps:k1"] ~= nil and acc.holds["craps:k1"].r == 50, "frozen craps hold intact")

    _G.MewrenCasino = prevMC
    _G.ZombRand = prevZombRand
    _G.getTimestampMs = prevGetTsMs
    _G.isServer = prevIsServer
    for k, v in pairs(savedLoaded) do package.loaded[k] = v end
end)

-- R9-02 (P1-01): Persistent lock cache MUST fail closed when forceRefresh read fails or setPersistentLock fails due to storage error
runTest("R9-02 (P1-01): Persistent lock cache fails closed on forceRefresh IO error and setPersistentLock storage error", function()
    resetEnv()
    local prevGetModStorage = _G.getModStorage
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {} }, true))
    -- Warm cache with unlocked=false
    local l0 = WH_Storage.getPersistentLock("casino", "craps")
    assertEq(l0, false, "cache warmed with unlocked state")

    -- Case A: forceRefresh hits IO error -> cache invalidated so subsequent cached call MUST NOT return stale false
    local baseStorage = prevGetModStorage()
    local failStorage = {}
    for k, v in pairs(baseStorage) do failStorage[k] = v end
    failStorage.reader = function(self, path)
        if path == "casino/craps.tx" then error("injected_tx_read_io_error") end
        return baseStorage:reader(path)
    end
    _G.getModStorage = function() return failStorage end
    local lForce, rForce = WH_Storage.getPersistentLock("casino", "craps", true)
    assertEq(lForce, true, "forceRefresh IO error fails closed")
    assertEq(rForce, "storage_io_error", "reports storage_io_error")
    local lNext = WH_Storage.getPersistentLock("casino", "craps")
    assertEq(lNext, true, "subsequent call MUST NOT return stale unlocked cache while IO fails")

    -- Restore healthy storage -> re-warms unlocked=false
    _G.getModStorage = prevGetModStorage
    assertEq(WH_Storage.getPersistentLock("casino", "craps"), false, "recovers once IO healthy")

    -- Case B: setPersistentLock fails because storage unavailable -> cache MUST immediately fail closed (locked=true)
    _G.getModStorage = function() return nil end
    local okSet = WH_Storage.setPersistentLock("casino", "craps", "partial_commit")
    assertEq(okSet, false, "setPersistentLock reports failure when storage unavailable")
    _G.getModStorage = prevGetModStorage
    local lAfterFail, rAfterFail = WH_Storage.getPersistentLock("casino", "craps")
    assertEq(lAfterFail, true, "subsequent cached call MUST return locked=true after failed setPersistentLock")
    assert(tostring(rAfterFail):find("lock_storage_unavailable", 1, true) ~= nil, "records fail-closed lock reason")
end)

-- S4-01 (P1-01): Sticky in-memory recovery lock (from failed setPersistentLock) cannot be cleared by forceRefresh or normal saveDualSlot
runTest("S4-01 (P1-01): Sticky failed setPersistentLock survives forceRefresh & blocks normal saveDualSlot until explicit override", function()
    resetEnv()
    local prevGetModStorage = _G.getModStorage
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {} }, true))
    assertEq(WH_Storage.getPersistentLock("casino", "craps"), false, "initially unlocked")

    -- Fail setPersistentLock on disk while disk still contains OK:2
    msFailWritePath = "casino/craps.tx"
    local okSet = WH_Storage.setPersistentLock("casino", "craps", "partial_commit_test")
    msFailWritePath = nil
    assertEq(okSet, false, "setPersistentLock reports disk write failure")

    -- forceRefresh MUST NOT clear the sticky fail-closed lock even though disk still has OK:2
    local lockedAfterForce, reasonForce = WH_Storage.getPersistentLock("casino", "craps", true)
    assertEq(lockedAfterForce, true, "forceRefresh MUST preserve sticky fail-closed lock")
    assert(tostring(reasonForce):find("lock_write_failed", 1, true) ~= nil, "reason preserves lock_write_failed")

    -- Normal saveDualSlot MUST be blocked and MUST NOT clear the sticky lock
    local okNorm, errNorm = WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {}, _seq = 2 }, false)
    assertEq(okNorm, false, "normal saveDualSlot blocked by sticky lock")
    assert(tostring(errNorm):find("persisted_lock", 1, true) ~= nil, "reports persisted_lock")
    assertEq(WH_Storage.getPersistentLock("casino", "craps"), true, "sticky lock still active after blocked normal save")

    -- Only explicit admin recovery override clears the sticky lock on clean commit
    local okAdmin, errAdmin = WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {}, _seq = 2 }, false, { allowLockedOverride = true })
    assertEq(okAdmin, true, "explicit admin allowLockedOverride succeeds: " .. tostring(errAdmin))
    assertEq(WH_Storage.getPersistentLock("casino", "craps"), false, "sticky lock cleanly cleared after admin recovery")
    _G.getModStorage = prevGetModStorage
end)

-- S4R2-01 (P1-01): Cross-account writeText(.tx) MUST NOT wipe another account's sticky recovery lock
runTest("S4R2-01 (P1-01): Writing another account .tx via writeText preserves sticky recovery lock", function()
    resetEnv()
    assert(WH_Storage.saveDualSlot("currency", "player_a", { coins = 100 }, true))
    assert(WH_Storage.saveDualSlot("currency", "player_b", { coins = 200 }, true))

    -- Trigger sticky lock on player_a by failing setPersistentLock disk write
    msFailWritePath = WH_Storage.txPath("currency", "player_a")
    local okSet = WH_Storage.setPersistentLock("currency", "player_a", "sticky_isolation_test")
    msFailWritePath = nil
    assertEq(okSet, false, "setPersistentLock fails on disk and activates sticky lock")
    assertEq(WH_Storage.getPersistentLock("currency", "player_a"), true, "player_a is sticky-locked")

    -- Writing player_b.tx via WH_Storage.writeText MUST NOT clear player_a's sticky lock
    assert(WH_Storage.writeText(WH_Storage.txPath("currency", "player_b"), "OK:2"))
    local lockedA, reasonA = WH_Storage.getPersistentLock("currency", "player_a", true)
    assertEq(lockedA, true, "player_a sticky lock survives cross-account writeText(.tx)")
    assert(tostring(reasonA):find("lock_write_failed", 1, true) ~= nil, "reason preserved")

    -- Normal save on player_a still blocked
    local okNorm = WH_Storage.saveDualSlot("currency", "player_a", { coins = 150, _seq = 2 }, false)
    assertEq(okNorm, false, "normal saveDualSlot still blocked after cross-account .tx write")

    -- Clean up via explicit override
    assert(WH_Storage.saveDualSlot("currency", "player_a", { coins = 150, _seq = 2 }, false, { allowLockedOverride = true }))
    assertEq(WH_Storage.getPersistentLock("currency", "player_a"), false, "cleared after explicit override")
end)

-- S4R2-02 (P1-01): Failed admin allowLockedOverride saveDualSlot MUST NOT clear sticky recovery lock
runTest("S4R2-02 (P1-01): Failed admin allowLockedOverride saveDualSlot preserves sticky recovery lock", function()
    resetEnv()
    assert(WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {} }, true))

    msFailWritePath = "casino/craps.tx"
    local okSet = WH_Storage.setPersistentLock("casino", "craps", "failed_override_test")
    msFailWritePath = nil
    assertEq(okSet, false, "sticky lock engaged")
    assertEq(WH_Storage.getPersistentLock("casino", "craps"), true, "locked before override")

    -- Fail Phase 1 PENDING write during admin allowLockedOverride attempt
    msFailWritePath = "casino/craps.tx"
    local okOv1 = WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {}, _seq = 2 }, false, { allowLockedOverride = true })
    msFailWritePath = nil
    assertEq(okOv1, false, "admin override fails when PENDING write fails")
    assertEq(WH_Storage.getPersistentLock("casino", "craps", true), true, "sticky lock MUST remain active after failed Phase 1 override")

    -- Fail Phase 2 slot write during admin allowLockedOverride attempt
    msFailWritePath = "casino/craps_1.json"
    local okOv2 = WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {}, _seq = 2 }, false, { allowLockedOverride = true })
    msFailWritePath = nil
    assertEq(okOv2, false, "admin override fails when slot write fails")
    assertEq(WH_Storage.getPersistentLock("casino", "craps", true), true, "sticky lock MUST remain active after failed Phase 2 override")

    -- Only a fully committed Phase 3 admin override clears the sticky lock
    local okOv3, errOv3 = WH_Storage.saveDualSlot("casino", "craps", { held = {}, owed = {}, _seq = 2 }, false, { allowLockedOverride = true })
    assertEq(okOv3, true, "clean Phase 3 override succeeds: " .. tostring(errOv3))
    assertEq(WH_Storage.getPersistentLock("casino", "craps"), false, "sticky lock cleared after committed override")
end)

-- S4R2-03 (P1-04): runRetentionCleanup invokes real PersistDirtyBuckets & handles casino stripped-only tickets
runTest("S4R2-03 (P1-04): runRetentionCleanup uses real PersistDirtyBuckets and persists casino stripped>0 tickets", function()
    resetEnv()
    local prevMkt = _G.YeseMarketServer
    local prevCas = _G.MewrenCasino

    local calls = {}
    _G.YeseMarketServer = {
        SweepStaleAccountFlowLedgers = function()
            calls[#calls + 1] = "sweep_flow"
            return 2, 15
        end,
        PruneSettledBuyOrders = function()
            calls[#calls + 1] = "prune_buy_orders"
            return 4, 10
        end,
        PersistDirtyBuckets = function()
            calls[#calls + 1] = "persist_dirty_buckets"
            return true, nil
        end,
    }
    _G.MewrenCasino = {
        Services = {
            pruneTerminalTickets = function()
                calls[#calls + 1] = "prune_tickets"
                return 0, 5, 12 -- deleted=0, stripped=5, remaining=12
            end,
        },
        Accounts = {
            saveDb = function()
                calls[#calls + 1] = "casino_save_db"
                return true, nil
            end,
        },
    }

    local rep = Mig.runRetentionCleanup()
    assertEq(rep.ok, true, "retention cleanup succeeds")
    assertEq(rep.marketFlowBucketsCleaned, 2, "buckets cleaned")
    assertEq(rep.marketFlowRowsPruned, 15, "flow rows pruned")
    assertEq(rep.marketBuyOrdersPruned, 4, "settled buy orders pruned")
    assertEq(rep.marketPersisted, true, "market PersistDirtyBuckets confirmed")
    assertEq(rep.casinoTicketsPruned, 0, "deleted=0")
    assertEq(rep.casinoTicketsStripped, 5, "stripped=5")
    assertEq(rep.casinoPersisted, true, "casino saveDb MUST run when stripped>0 even if deleted==0")
    assertEq(#calls, 5, "all 5 real functions invoked")

    -- Verify missing PersistDirtyBuckets fails closed (ok=false) when market data was mutated
    _G.YeseMarketServer.PersistDirtyBuckets = nil
    local repNoPersist = Mig.runRetentionCleanup()
    assertEq(repNoPersist.ok, false, "reports ok=false when PersistDirtyBuckets is unavailable")

    -- Verify casino saveDb failure is reported
    _G.YeseMarketServer.PersistDirtyBuckets = function() return true, nil end
    _G.MewrenCasino.Accounts.saveDb = function() return false, "disk_full" end
    local repFail = Mig.runRetentionCleanup()
    assertEq(repFail.ok, false, "reports ok=false when casino saveDb fails")
    assert(#repFail.errors >= 1, "records persistence error")

    _G.YeseMarketServer = prevMkt
    _G.MewrenCasino = prevCas
end)

-- Incident regression: live Kahlua recursive quicksort stack exhaustion on a wide nested map.
runTest("Sparse ledger rows survive backup, verification and readback", function()
    local a, b = "MewrenMarketMewFlow_account1_1", "MewrenMarketMewFlow_account2_1"
    gmdTables[a] = { rows = { [3] = { id = 7 } } }
    gmdTables[b] = { rows = {} }
    for i = 2, 18 do gmdTables[b].rows[i] = { id = i + 100 } end
    local list = {}
    for i = 1, 206 do list[i] = { id = i, note = string.rep("a", 2300) } end
    list[134].note = string.rep("ledger-data-", 100000)
    gmdTables.YeseMarketTrades = { list = list }
    local idx, err = Mig.createColdBackup({ backupId = "sparse" })
    assert(idx, tostring(err))
    local ok, why, _, data = Mig.verifyColdBackup("sparse")
    assert(ok, tostring(why))
    assert(idx.shardCount > 1)
    for i = 1, 206 do assert(data.YeseMarketTrades.list[i].id == i) end
    assert(data.YeseMarketTrades.list[134].note == list[134].note)
    for _, sh in ipairs(idx.shards) do assert(sh.bytes <= 262144) end
    assert(data[a].rows[1] == nil and data[a].rows[2] == nil and data[a].rows[3].id == 7)
    assert(data[b].rows[1] == nil)
    for i = 2, 18 do assert(data[b].rows[i].id == i + 100) end
    assert(not pcall(J.encode, { [99999999] = 1 }))
    assert(not pcall(J.encode, { [1] = true, name = "mixed" }))
    assert(J.encode({ [3] = 1 }) == "[null,null,1]")
    local exact = 450.00000000000006
    assert(J.decode(J.encode(exact)) == exact)
    local ctrl = ""
    for i = 0, 31 do ctrl = ctrl .. string.char(i) end
    local raw = J.encode({ [ctrl] = ctrl })
    for i = 0, 31 do assert(not raw:find(string.char(i), 1, true)) end
    assert(J.decode(raw)[ctrl] == ctrl)
end)

runTest("Large single: alternate banks, retain last pointer on torn part, reject corruption", function()
    local S = WH_Storage
    local path = S.singlePath("character","profiles")
    local body = string.rep("abcd",300000)
    assert(S.saveSingle("character","profiles",{body=body}))
    local header = msFiles[path]
    assert(#header < 1024)
    for _,bytes in pairs(msFiles) do assert(#bytes < 1048576) end
    msFailWritePath = path .. ".whb_2.txt"
    assert(not S.saveSingle("character","profiles",{body=body.."changed"}))
    assertEq(header, msFiles[path])
    assertEq(S.loadSingle("character","profiles").body,body)
    msFailWritePath=nil
    assert(S.saveSingle("character","profiles",{body=body.."changed"}))
    assertEq(S.loadSingleCanonicalReadOnly("character","profiles").body,body.."changed")
    local part=path..".whb_2.txt"
    msFiles[part]="x"..msFiles[part]:sub(2)
    local v,err=S.loadSingle("character","profiles")
    assert(not v and err)
    msFiles[part]=nil
    assert(not S.loadSingleCanonicalReadOnly("character","profiles"))
end)

runTest("Large dual: staged failure rolls back tx and slot, damaged current generation blocks writes",function()
    local S=WH_Storage
    local data={body=string.rep("1234",300000)}
    assert(S.saveDualSlot("market","huge",data,true))
    local seq=data._seq
    local p=S.slotPath("market","huge",(seq+1)%2)
    msFailWritePath=p..".whb_3.txt"
    data.body=data.body.."new"
    assert(not S.saveDualSlot("market","huge",data,false))
    assertEq(data._seq,seq)
    assertEq(msFiles[S.txPath("market","huge")],"OK:"..tostring(seq))
    assertEq(S.loadDualSlotReadOnly("market","huge").body,string.rep("1234",300000))
    msFailWritePath=nil
    assert(S.saveDualSlot("market","huge",data,false))
    assertEq(S.loadDualSlotReadOnly("market","huge").body,data.body)
    msFiles[p..".whb_1.txt"]=nil
    local _,err,meta=S.loadDualSlot("market","huge")
    assert(err or (meta and meta.persistedLock and meta.recoveredFromOlderSlot))
    assert(not S.saveDualSlot("market","huge",data,false))
end)

runTest("HOTFIX-01: wide-map DRY_RUN and cold BACKUP do not use native recursive sort", function()
    local accounts = {}
    for i = 2048, 1, -1 do
        local sid = "steam_" .. tostring(i)
        accounts[sid] = { sid = sid, r = i, note = string.rep("X", 180) }
    end
    gmdTables["MewrenCasino_V2"] = { accounts = accounts, seq = 1 }
    local nativeSort = table.sort
    table.sort = function(a, cmp)
        if #a > 128 then error("simulated_kahlua_recursive_sort_limit") end
        return nativeSort(a, cmp)
    end
    local ok, err = pcall(function()
        local report, rErr = Mig.dryRun({ writeReport = true })
        assert(report and not rErr, tostring(rErr))
        assert(msFiles["backup/migration_report.json"], "report missing")
        local backup, bErr = Mig.createColdBackup({ backupId = "wide_sort" })
        assert(backup and not bErr, tostring(bErr))
        assert(backup.shardCount > 1, "expected sharded backup")
        assertEq(backup.overallSourceFingerprint, report.sourceFingerprint, "same source fingerprint")
        local verified, vErr = Mig.verifyColdBackup("wide_sort")
        assert(verified and not vErr, tostring(vErr))
        assertEq(accounts.steam_2048.r, 2048, "source unchanged")
    end)
    table.sort = nativeSort
    assert(ok, tostring(err))
end)

runTest("HOTFIX-02: canonical sort order and JSON bytes match native sort for unique keys", function()
    local values = { "2", "10", "a", "A", "", "01", "1", "Z" }
    local expected = {}
    for i = 1, #values do expected[i] = values[i] end
    table.sort(expected)
    J.sortInPlace(values)
    assertEq(table.concat(values, "|"), table.concat(expected, "|"), "string ordering")
    local mixed = { 2, "10", 1, "z", "A" }
    local ref = {}
    for i = 1, #mixed do ref[i] = mixed[i] end
    local cmp = function(a, b) return tostring(a) < tostring(b) end
    table.sort(ref, cmp)
    J.sortInPlace(mixed, cmp)
    for i = 1, #ref do assertEq(mixed[i], ref[i], "canonical key order") end
    assertEq(J.encode({ z = 5, a = 1, b = 2 }), '{"a":1,"b":2,"z":5}', "JSON bytes")
end)

runTest("HOTFIX-03: retry of failed DRY_RUN cannot clear maintenance lock", function()
    local marker = "FAILED:DRY_RUN:old_fingerprint:ERR:sort_error:1700000001"
    msFiles["backup/migration_command.txt"] = marker
    msFiles["backup/migration_command_lock.txt"] = marker
    msFiles["backup/migration_maintenance.lock"] = "LOCKED:startup_migration_failed:1700000002"
    Mig.resetStartupGuardForTest()
    assertEq(Mig.ensureStartupMigration(), false, "old failed command blocked")
    msFiles["backup/migration_command.txt"] = "DRY_RUN JOB=retry_02"
    Mig.resetStartupGuardForTest()
    assertEq(Mig.ensureStartupMigration(), false, "successful retry still blocks business")
    assert(msFiles["backup/migration_command.txt"]:find("DONE:DRY_RUN:", 1, true) == 1)
    assert(msFiles["backup/migration_report.json"])
    assertEq(WH_Storage.isMaintenanceLocked(true), true, "maintenance lock remains")
    local b, bErr = Mig.createColdBackup({ backupId = "retry_backup" })
    assert(b and not bErr, tostring(bErr))
    local result, err = Mig.runOfflineMigration({ backupId = "retry_backup" })
    assert(not result and tostring(err):find("maintenance_already_locked:", 1, true), tostring(err))
    assertEq(WH_Storage.isMaintenanceLocked(true), true, "MIGRATE does not bypass lock")
end)

runTest("HOTFIX-04: regressed guild shop ledger warns without blocking migration or mutating authoritative currency", function()
    local WH_Paths = require "Core/WH_StoragePaths"
    local cur = require "Core/WH_Currency"
    cur.resetCache()
    -- Seed authoritative currency in pre-normalization legacy ModStorage path (simulating live worlds/<w>/currency)
    local authAcc = {
        _key = "RegressedHero",
        _seq = 2,
        schema = 4,
        coinsMigrated = true,
        balances = { coins = 1234, mew_coins = 56, recipe_pages = 7, research_data = 19 },
        guildShopGranted = { recipePages = 3, researchData = 5 },
        ledger = { { dir = "in", currency = "coins", amount = 1234, balance = 1234, reason = "seed" } },
        ledgerHead = 1,
        ledgerCount = 1,
        receipts = {},
        dirtyReceiptOrder = {},
        sidecarCleanupPending = false,
        recoveryLock = false,
        recoveryReason = "",
        revision = 4,
    }
    msFiles[WH_Paths.legacySlotPath("currency", "RegressedHero", 0, false)] = J.encode(authAcc)
    msFiles[WH_Paths.legacySlotPath("currency", "RegressedHero", 1, false)] = J.encode({ _key = "RegressedHero", _seq = 1, schema = 4, coinsMigrated = true, balances = authAcc.balances, guildShopGranted = authAcc.guildShopGranted, ledger = {}, ledgerHead = 0, ledgerCount = 0, receipts = {}, revision = 3 })
    msFiles[WH_Paths.legacyTxPath("currency", "RegressedHero", false)] = "OK:2"
    msFiles[WH_Paths.legacyMarkerPath("currency", "RegressedHero", false)] = "1"

    -- Legacy GMD has older/different market bucket + older watermark
    gmdTables["YeseMarketPlayer_RegressedHero"] = {
        coins = 500,
        mewCoins = 10,
        winterHomeGunsmith = {
            recipePages = 2,
            researchData = 4,
            guildShopGranted = { recipePages = 3, researchData = 5 },
        },
    }

    -- Old guild shop ledger is behind authoritative guildShopGranted (0/2 < 3/5)
    local prevGuild = MewrenGuildServer
    MewrenGuildServer = {
        currencyShopTotals = function(u) return { recipePages = 0, researchData = 2 } end,
        currencyShopTotalsReadOnly = function(u) return { recipePages = 0, researchData = 2 }, nil end,
    }

    local bDoc, bErr = Mig.createColdBackup({ backupId = "hotfix04_bak" })
    assert(bDoc and not bErr, "backup failed: " .. tostring(bErr))
    local manifest, mErr = Mig.runOfflineMigration({ backupId = "hotfix04_bak" })
    assert(manifest and not mErr, "migration should succeed with warning: " .. tostring(mErr))
    assertEq(manifest.status, "verified", "manifest verified despite historical guild ledger lag")
    assertEq(manifest.currencyReconciliation.status, "verified", "currencyReconciliation verified")
    assertEq(manifest.currencyReconciliation.mismatchCount, 0, "zero blocking mismatches")
    assert((manifest.currencyReconciliation.warningCount or 0) >= 2, "regressed guild totals recorded as warnings")
    assertEq(WH_Storage.isMaintenanceLocked(true), false, "maintenance lock released after verified migration")

    -- Verify all 6 fields preserved with ZERO mutation and ZERO fake ledger entries
    local canon, cErr, cMeta = WH_Storage.loadDualSlotReadOnly("currency", "RegressedHero")
    assert(canon and not cErr and cMeta and cMeta.source == "modstorage", "canonical currency promoted")
    assertEq(canon.balances.coins, 1234, "coins unchanged")
    assertEq(canon.balances.mew_coins, 56, "mew_coins unchanged")
    assertEq(canon.balances.recipe_pages, 7, "recipe_pages unchanged")
    assertEq(canon.balances.research_data, 19, "research_data unchanged")
    assertEq(canon.guildShopGranted.recipePages, 3, "guildShopGranted.recipePages preserved")
    assertEq(canon.guildShopGranted.researchData, 5, "guildShopGranted.researchData preserved")
    assertEq(canon.ledgerCount, 1, "no fake ledger entries created")

    -- Live purchase guard MUST still fail closed on regressed guild shop ledger
    local liveState, liveErr = cur.reconcileGuildShop("RegressedHero")
    assertEq(liveState, nil, "live guild shop purchase reconciliation still fails closed")
    assertEq(liveErr, "guild_totals_regressed", "live error remains guild_totals_regressed")

    MewrenGuildServer = prevGuild
end)

runTest("HOTFIX-05: fresh legacy extraction with regressed guild shop ledger preserves balance and watermark", function()
    local cur = require "Core/WH_Currency"
    cur.resetCache()
    local prevGuild = MewrenGuildServer
    MewrenGuildServer = {
        currencyShopTotals = function(u) return { recipePages = 1, researchData = 6 } end,
        currencyShopTotalsReadOnly = function(u) return { recipePages = 1, researchData = 6 }, nil end,
    }
    local marketBucket = {
        coins = 888,
        mewCoins = 22,
        winterHomeGunsmith = {
            recipePages = 10,
            researchData = 20,
            guildShopGranted = { recipePages = 4, researchData = 6 },
        },
    }
    local ok, err = cur.migrateOfflineAccount("FreshRegressed", marketBucket)
    assert(ok and not err, "fresh extract should not fail on regressed guild shop ledger: " .. tostring(err))
    local canon, cErr = WH_Storage.loadDualSlotReadOnly("currency", "FreshRegressed")
    assert(canon and not cErr, "canonical currency written")
    assertEq(canon.balances.coins, 888, "coins exact")
    assertEq(canon.balances.mew_coins, 22, "mew_coins exact")
    assertEq(canon.balances.recipe_pages, 10, "recipe_pages not deducted")
    assertEq(canon.balances.research_data, 20, "research_data not deducted")
    assertEq(canon.guildShopGranted.recipePages, 4, "watermark kept at authoritative max(4, 1)")
    assertEq(canon.guildShopGranted.researchData, 6, "watermark kept at 6")
    MewrenGuildServer = prevGuild
end)

runTest("HOTFIX-06: genuine guild shop pending/corrupt ledger still blocks reconciliation", function()
    gmdTables["YeseMarketPlayer_PendingShopUser"] = {
        coins = 100,
        mewCoins = 0,
        winterHomeGunsmith = { recipePages = 5, researchData = 5, guildShopGranted = { recipePages = 2, researchData = 2 } },
    }
    local prevGuild = MewrenGuildServer
    MewrenGuildServer = {
        currencyShopTotalsReadOnly = function(u) return nil, "currency_shop_pending_unresolved" end,
    }
    local rep, err = Mig.dryRun({ writeReport = false })
    assert(rep and not err, tostring(err))
    assertEq(rep.currencyReconciliation.status, "blocked", "pending shop ledger MUST still block")
    assertEq(rep.status, "pending", "overall dryRun status stays pending on real shop error")
    MewrenGuildServer = prevGuild
end)


runTest("HOTFIX-07: operational configs use Zomboid/Lua paths and ignore ModStorage list_files_unsupported", function()
    local AssetCore = dofile(REPO .. "/src/core/resources/shared/AssetCore.lua")
    assertEq(AssetCore.ROOT.activity, "MewrenActivityCenter/activities/images", "activity image root restored")
    assertEq(AssetCore.ROOT.notice, "MewrenActivityCenter/notices/images", "notice image root restored")
    assertEq(AssetCore.CACHE, "MewrenActivityCenter/cache/images", "image cache root restored")
    assertEq(AssetCore.path("notice/poster.png"), "MewrenActivityCenter/notices/images/poster.png", "notice image path restored")

    -- Simulate B42.23.0 ModStorage without listFiles API
    local prevGetModStorage = _G.getModStorage
    _G.getModStorage = function() return { exists = function() return false end } end
    local l1, e1 = WH_Storage.listFiles("notices/10_settings")
    assertEq(e1, "list_files_unsupported", "B42 ModStorage listFiles remains unsupported")

    -- Verify operational config modules no longer call WH_Storage.listFiles or WH_Storage.openTextReader
    local opsFiles = {
        "src/modules/notices/server/MNC_Server.lua",
        "src/modules/activity/server/MACE_ConfigFiles.lua",
        "src/modules/activity/server/MAC_Config.lua",
        "src/modules/progression/server/00_WinterHome_ConfigDefaults.lua",
        "src/modules/progression/server/WH_Config.lua",
        "src/modules/safehouse/server/Transactions.lua",
    }
    for _, rel in ipairs(opsFiles) do
        local f = assert(io.open(REPO .. "/" .. rel, "r"))
        local body = f:read("*a")
        f:close()
        assert(not body:find("WH_Storage%.listFiles"), rel .. " must not call WH_Storage.listFiles")
        assert(not body:find("WH_Storage%.openTextReader"), rel .. " must not call WH_Storage.openTextReader")
        assert(not body:find("WH_Storage%.readText"), rel .. " must not call WH_Storage.readText")
    end

    local fCore = assert(io.open(REPO .. "/src/modules/notices/shared/MNC_Core.lua", "r"))
    local coreBody = fCore:read("*a")
    fCore:close()
    assert(coreBody:find('K%.ROOT="MewrenActivityCenter/notices"'), "MNC_Core.ROOT restored to MewrenActivityCenter/notices")
    _G.getModStorage = prevGetModStorage
end)

runTest("HOTFIX-08: WH_Storage dual-source coexistence logs at most once without per-account spam", function()
    -- Fresh WH_Storage module instance to test once-per-boot coexistence log
    package.loaded["Core/WH_Storage"] = nil
    local FreshStorage = dofile(REPO .. "/src/core/storage/server/WH_Storage.lua")
    local captured = {}
    local origPrint = _G.print
    _G.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
        captured[#captured + 1] = table.concat(parts, "	")
    end

    local okRun, runErr = pcall(function()
        local users = { "CoexistA", "CoexistB", "CoexistC" }
        for _, u in ipairs(users) do
            local okS, sErr = FreshStorage.saveDualSlot("currency", u, {
                balances = { coins = 500, mew_coins = 0, recipe_pages = 0, research_data = 0 },
                guildShopGranted = { recipePages = 0, researchData = 0 },
            }, true)
            assert(okS and not sErr, "canonical save failed: " .. tostring(sErr))
            local P = require("Core/WH_StoragePaths")
            local legA = P.legacySlotPath("currency", u, 0, false)
            assert(legA, "legacy slotA path resolved")
            msFiles[legA] = J.encode({
                _seq = 1,
                balances = { coins = 100 },
            })
        end
        for _, u in ipairs(users) do
            local row, err = FreshStorage.loadDualSlot("currency", u)
            assert(row and not err, "loadDualSlot failed: " .. tostring(err))
            assertEq(row.balances.coins, 500, "canonical authority preserved for " .. u)
        end
    end)
    _G.print = origPrint
    package.loaded["Core/WH_Storage"] = WH_Storage
    assert(okRun, tostring(runErr))

    local coexistCount = 0
    for _, line in ipairs(captured) do
        if line:find("using canonical authority", 1, true) then
            coexistCount = coexistCount + 1
            assert(not line:find("CoexistA", 1, true) and not line:find("CoexistB", 1, true), "must not log per-account names")
        end
    end
    assertEq(coexistCount, 1, "coexistence INFO logged exactly once across multiple accounts")
end)

print(string.format("\n=== STEP 3+4 STORAGE SUITE SUMMARY: passed=%d failed=%d ===", passed, failed))
if failed > 0 then os.exit(1) end
