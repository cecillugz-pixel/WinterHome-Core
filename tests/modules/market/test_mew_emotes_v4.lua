-- WinterHome Mew Emotes V3 Reproducible Test Suite (Lua 5.1)
-- Runs against actual V2 WinterHome-Core and WinterHome-ServerGameplayExpansion source files.

local passed = 0
local failed = 0
local function check(name, cond, detail)
    if cond then
        passed = passed + 1
        print(string.format("[PASS] %s", name))
    else
        failed = failed + 1
        print(string.format("[FAIL] %s :: %s", name, tostring(detail or "")))
    end
end

-- 1. Minimal PZ B42.23.0 Kahlua/Lua 5.1 Mock Environment
local ROOT = "."
local CORE_DIR = ROOT .. "/work/core/src"
local SGE_DIR = ROOT .. "/work/sge/lua"

local mockNowSec = 1767542400 -- Monday 2026-01-05 00:00:00 UTC+8 (Week 0 => Group 1)
local mockNowMs = mockNowSec * 1000
local mockIsServer = false
local mockIsClient = false
local mockTextures = {
    ["media/ui/TooManyEmotes/category.png"] = { id = "TEX_CATEGORY_FALLBACK" },
    ["media/ui/TooManyEmotes/icons/TME_jug_band_layer_0_fiddle.png"] = { id = "TEX_JUG_BAND" },
    ["media/ui/TooManyEmotes/icons/TME_gangnam_style.png"] = { id = "TEX_GANGNAM" },
}
local textureCalls = {}

function getTimestamp() return mockNowSec end
function getTimestampMs() return mockNowMs end
function isServer() return mockIsServer end
function isClient() return mockIsClient end
function getText(k) return k end
function getTextOrNull(k) return nil end
function ZombRand(n) return 0 end
function getTexture(path)
    textureCalls[path] = (textureCalls[path] or 0) + 1
    return mockTextures[path]
end
function getCore() return { getKey = function() return 0 end } end
function getSpecificPlayer() return nil end

Events = {
    OnKeyStartPressed = { Add = function() end },
    OnRightMouseDown = { Add = function() end },
    OnClientCommand = { Add = function(fn) Events._onClientCommand = fn end },
    OnServerCommand = { Add = function() end },
    OnGameStart = { Add = function() end },
    OnTick = { Add = function() end },
    OnDisconnect = { Add = function() end },
    OnMainMenuEnter = { Add = function() end },
    OnFillInventoryObjectContextMenu = { Add = function() end },
    OnServerStarted = { Add = function() end },
    OnGameTimeLoaded = { Add = function() end },
}

ISEmoteRadialMenu = {
    icons = { back = { id = "TEX_BACK" } },
    fillMenu = function() end,
}

local radialSlices = {}
function getPlayerRadialMenu()
    return {
        clear = function() radialSlices = {} end,
        addSlice = function(_, label, tex, fn, a, b)
            radialSlices[#radialSlices + 1] = { label = label, tex = tex, a = a, b = b }
        end,
    }
end

-- Custom require router mapping PZ virtual paths to workspace files
local loadedMods = {}
local mockAccounts = {}
local mockLoadFailure = false
local mockCommitMode = "ok" -- "ok" | "duplicate_receipt" | "review_done" | "review_unpaid" | "review_unknown"
local mockSpawnedItems = {}
local mockLedgerPublishes = 0

local mockCurrency = {}
function mockCurrency.lookupReceipt(accKey, receiptId)
    if mockLoadFailure then return "review" end
    local acc = mockAccounts[accKey]
    if not acc then return "unpaid" end
    if acc.receipts[receiptId] == true then return "done", receiptId end
    return "unpaid"
end
function mockCurrency.hasReceipt(accKey, receiptId)
    return mockCurrency.lookupReceipt(accKey, receiptId) == "done"
end
function mockCurrency.listOwnedReceipts(accKey, prefix, candidateIds)
    if mockLoadFailure then return false, nil, "account_load_failed" end
    local acc = mockAccounts[accKey]
    if not acc then return true, {}, nil end
    local out = {}
    for i = 1, #candidateIds do
        local id = candidateIds[i]
        if acc.receipts[prefix .. id] == true then
            out[#out + 1] = id
        end
    end
    return true, out, nil
end

local mockStorage
mockStorage = {
    files = {},
    runBusinessTx = function(accKey, name, fn)
        local status = fn()
        return status == "ok"
    end,
    openTextWriter = function(path)
        local buf = {}
        return {
            write = function(_, s) buf[#buf + 1] = s end,
            close = function() mockStorage.files[path] = table.concat(buf, ""); return true end,
        }
    end,
    openTextReader = function(path)
        local content = mockStorage.files[path]
        if not content then return nil end
        local lines = {}
        for line in string.gmatch(content .. "\n", "(.-)\r?\n") do
            lines[#lines + 1] = line
        end
        if lines[#lines] == "" then table.remove(lines) end
        local idx = 0
        return {
            readLine = function()
                idx = idx + 1
                return lines[idx]
            end,
            close = function() return true end,
        }
    end,
}

local origRequire = require
function require(mod)
    if loadedMods[mod] ~= nil then return loadedMods[mod] end
    if mod == "ISUI/ISEmoteRadialMenu" or mod == "ISUI/ISPanel" or mod == "ISUI/ISCollapsableWindow" then
        loadedMods[mod] = true
        return true
    end
    if mod == "Core/WH_Currency" then
        loadedMods[mod] = mockCurrency
        return mockCurrency
    end
    if mod == "Core/WH_Storage" then
        loadedMods[mod] = mockStorage
        return mockStorage
    end
    if mod == "TooManyEmotes/EmoteLibrary" then
        dofile(SGE_DIR .. "/shared/TooManyEmotes/EmoteLibrary.lua")
        loadedMods[mod] = TooManyEmotes
        return TooManyEmotes
    end
    if mod == "TooManyEmotes/TMESources" then
        dofile(SGE_DIR .. "/client/TooManyEmotes/TMESources.lua")
        loadedMods[mod] = TooManyEmotes.Sources
        return TooManyEmotes.Sources
    end
    if mod == "TooManyEmotes/TMEFavorites" then
        local favKeys = {}
        TooManyEmotes.Favorites = {
            keys = function() return favKeys end,
            setKeys = function(k) favKeys = k end,
            has = function(k)
                for i = 1, #favKeys do if favKeys[i] == k then return true end end
                return false
            end,
        }
        loadedMods[mod] = TooManyEmotes.Favorites
        return TooManyEmotes.Favorites
    end
    if mod == "TooManyEmotes/TMEBrowser" then
        TMEBrowser = { refreshCalls = 0, refreshIfOpen = function() TMEBrowser.refreshCalls = TMEBrowser.refreshCalls + 1 end, toggle = function() end }
        loadedMods[mod] = TMEBrowser
        return TMEBrowser
    end
    if mod == "MewrenTrading/settings" then
        YeseMarket = YeseMarket or {}
        YeseMarket.Const = {
            MAX_ADMIN_MARKET_PRICE = 999999,
            MAX_MANAGED_DAILY_STOCK = 100000,
            MAX_TRADE_AMOUNT = 1000,
            DAILY_MEW_MARKET_ITEM_COUNT = 6,
            DAILY_GOODS_ITEM_COUNT = 12,
            MEW_MARKET_ENABLED = true,
            EXTRA_LIFE_ENABLED = true,
            EXTRA_LIFE_MAX = 5,
            MANAGED_CATALOG_KEY = "ManagedCatalog",
            MANAGED_STOCK_KEY = "ManagedStock",
            VEHICLE_REPAIR_TOOL_TYPE = "Base.Wrench",
        }
        YeseMarket.SortRowsByTextKey = function(list, fn)
            table.sort(list, function(a, b) return tostring(fn(a)) < tostring(fn(b)) end)
        end
        loadedMods[mod] = true
        return true
    end
    if mod == "MewrenTrading/protocol" then
        dofile(CORE_DIR .. "/modules/market/shared/protocol.lua")
        loadedMods[mod] = true
        return true
    end
    if string.sub(mod, 1, 14) == "MewrenTrading/" or string.sub(mod, 1, 5) == "Core/" or string.sub(mod, 1, 10) == "WinterHome" then
        loadedMods[mod] = true
        return true
    end
    return origRequire(mod)
end

-- Load SGE modules
dofile(SGE_DIR .. "/shared/TooManyEmotes/EmoteLibrary.lua")
dofile(SGE_DIR .. "/client/TooManyEmotes/TMEClient.lua")

-- Load Core shared/managed_catalog.lua & protocol.lua
dofile(CORE_DIR .. "/modules/market/shared/protocol.lua")
dofile(CORE_DIR .. "/modules/market/shared/managed_catalog.lua")

local M = YeseMarket.ManagedCatalog

-- ============================================================================
-- TEST GROUP 1: 317 / 20 / 297 & 10x30=300 Invariants
-- ============================================================================
local allPaid = M.AllPaidEmoteIds()
check("T01: Total library emotes == 317", #TooManyEmotes.Library == 317, #TooManyEmotes.Library)
check("T02: Paid emotes count == 297", #allPaid == 297, #allPaid)

local freeCount = 0
for i = 1, #TooManyEmotes.Library do
    if TooManyEmotes.IsFreeEmote(TooManyEmotes.Library[i].id) then
        freeCount = freeCount + 1
    end
end
check("T03: Default free emotes == 20", freeCount == 20, freeCount)

local groupCounts = {}
local priceCounts = { [40] = 0, [50] = 0, [60] = 0, [80] = 0 }
local totalSlots = 0
local dupInGroup = false
for g = 1, 10 do groupCounts[g] = 0 end
for i = 1, #allPaid do
    local id = allPaid[i]
    local def = M.DefaultEmoteRecord(id)
    priceCounts[def.basePrice] = (priceCounts[def.basePrice] or 0) + 1
    local seen = {}
    for j = 1, #def.rotationGroups do
        local g = def.rotationGroups[j]
        if seen[g] then dupInGroup = true end
        seen[g] = true
        groupCounts[g] = groupCounts[g] + 1
        totalSlots = totalSlots + 1
    end
end
local allGroups30 = true
for g = 1, 10 do
    if groupCounts[g] ~= 30 then allGroups30 = false end
end
check("T04: Every rotation group 1..10 has exactly 30 items", allGroups30, table.concat(groupCounts, ","))
check("T05: Total rotation slots == 300 with zero in-group duplicates", totalSlots == 300 and not dupInGroup, totalSlots)
check("T06: Price tier 50 is largest primary tier (40/50/60/80)", priceCounts[50] > priceCounts[40] and priceCounts[50] > priceCounts[60] and priceCounts[80] == 18,
    string.format("40=%d 50=%d 60=%d 80=%d", priceCounts[40], priceCounts[50], priceCounts[60], priceCounts[80]))

-- ============================================================================
-- TEST GROUP 2: Beijing Time UTC+8 Weekly Rotation Math
-- ============================================================================
local ANCHOR = M.EMOTE_ROTATION_ANCHOR_UNIX
local WEEK = M.EMOTE_ROTATION_WEEK_SECONDS
check("T07: Anchor Monday 2026-01-05 00:00 UTC+8 => Group 1", M.CurrentRotationGroup(ANCHOR) == 1)
check("T08: Sunday 2026-01-11 23:59:59 UTC+8 => still Group 1", M.CurrentRotationGroup(ANCHOR + WEEK - 1) == 1)
check("T09: Monday 2026-01-12 00:00:00 UTC+8 => Group 2", M.CurrentRotationGroup(ANCHOR + WEEK) == 2)
check("T10: Group 10 wraps to Group 1 after 10 weeks", M.CurrentRotationGroup(ANCHOR + 9 * WEEK) == 10 and M.CurrentRotationGroup(ANCHOR + 10 * WEEK) == 1)
check("T11: Multi-week downtime (+23 weeks) lands directly on Group 4", M.CurrentRotationGroup(ANCHOR + 23 * WEEK) == 4)
check("T12: FormatBeijingTime formats anchor next rollover accurately", M.CurrentRotationMeta(ANCHOR).nextRotationText == "2026-01-12 00:00", M.CurrentRotationMeta(ANCHOR).nextRotationText)

-- ============================================================================
-- TEST GROUP 3: Server Catalog Service (Defaults, Overrides, Delist, Rotation)
-- ============================================================================
-- Mock ScriptManager for normal item test ("Base.Axe")
local mockAxeScript = {
    getFullName = function() return "Base.Axe" end,
    getObsolete = function() return false end,
    isHidden = function() return false end,
    canSpawnAsLoot = function() return true end,
    getDisplayName = function() return "Axe" end,
    getDisplayCategory = function() return "Weapon" end,
    getIcon = function() return "Axe" end,
}
local buckets = {}
local sentPackets = {}
YeseMarketServer = {
    Const = YeseMarket.Const,
    SortRowsByTextKey = YeseMarket.SortRowsByTextKey,
    CurrentDay = function() return 1 end,
    DataBucket = function(k)
        buckets[k] = buckets[k] or {}
        return buckets[k]
    end,
    Transmit = function() end,
    IsPlayerObject = function(p) return type(p) == "table" end,
    PlayerName = function(p) return p.username or "" end,
    PlayerKey = function(p) return "YeseMarketPlayer_" .. tostring(p.username or "") end,
    PlayerData = function(p)
        p._data = p._data or { extraLifeCharges = 0, mewPurchaseReceipts = {} }
        return p._data
    end,
    CommandArgs = function(a) return type(a) == "table" and a or {} end,
    SafeTrimmedString = function(s, maxLen)
        if type(s) ~= "string" then return "" end
        s = s:match("^%s*(.-)%s*$") or ""
        if maxLen and #s > maxLen then s = string.sub(s, 1, maxLen) end
        return s
    end,
    ValidMarketMutationToken = function(t) return type(t) == "string" and #t >= 4 end,
    SendToPlayer = function(p, cmd, payload)
        sentPackets[#sentPackets + 1] = { player = p, cmd = cmd, payload = payload }
    end,
    SendPlayerState = function() end,
    SendSharedState = function() end,
    SendScopedState = function(p) sentPackets[#sentPackets + 1] = { player = p, cmd = "ScopedState" } end,
    SelectDailyMarketRows = function(data, channel, candidates, count)
        data.marketRotation = data.marketRotation or {}
        data.marketRotation[channel] = { today = candidates }
    end,
    GetMewCoins = function(p)
        local acc = mockAccounts[p.username]
        return acc and acc.mew or 0
    end,
    PrepareMewCoinChange = function(pk, delta, reason, tag)
        local uname = string.gsub(pk, "^YeseMarketPlayer_", "")
        local acc = mockAccounts[uname]
        if not acc or acc.mew + delta < 0 then return nil, "MewInsufficient" end
        return { accKey = uname, delta = delta, reason = reason, tag = tag }, nil
    end,
    CommitMewCoinChange = function(plan)
        local acc = mockAccounts[plan.accKey]
        if mockCommitMode == "review_done" then
            -- REAL WH_Currency.commitDraft signature on uncertain_write: returns (false, "uncertain_write", "failed")!
            acc.mew = acc.mew + plan.delta
            acc.receipts[plan.receiptId] = true
            return false, "uncertain_write", "failed"
        elseif mockCommitMode == "review_unpaid" then
            return false, "uncertain_write", "failed"
        elseif mockCommitMode == "review_unknown" then
            mockLoadFailure = true
            return false, "uncertain_write", "failed"
        elseif mockCommitMode == "duplicate_receipt" then
            return true, "duplicate_receipt", "ok"
        end
        if acc.receipts[plan.receiptId] == true then
            return true, "duplicate_receipt", "ok"
        end
        acc.mew = acc.mew + plan.delta
        acc.receipts[plan.receiptId] = true
        return true, nil, "ok"
    end,
    PublishMewCoinChange = function() mockLedgerPublishes = mockLedgerPublishes + 1 end,
    AddInventoryItem = function(p, fullType)
        local it = { fullType = fullType, id = #mockSpawnedItems + 1 }
        mockSpawnedItems[#mockSpawnedItems + 1] = it
        return it
    end,
    RemoveInventoryItem = function(p, it)
        for i = #mockSpawnedItems, 1, -1 do
            if mockSpawnedItems[i] == it then
                table.remove(mockSpawnedItems, i)
                return true
            end
        end
        return false
    end,
    IsAdmin = function() return true end,
    RequireAdmin = function() return true end,
    CanEditAdminPrices = function() return true end,
    SendMessage = function() end,
    RollEconomy = function() end,
    BroadcastSharedState = function() end,
    BuildSharedState = function() return {} end,
    BeginTransmitBatch = function() end,
    EndTransmitBatch = function() end,
    FlushTransmitBatch = function() end,
    AdminPriceOverrides = function() return { service = {}, vehicle = {} } end,
    DefaultExtraLifePrice = function() return 100 end,
    Economy = function() return { day = 1, seasonFactor = 1.0 } end,
    InvalidateSharedStateCache = function() end,
    GetScriptItem = function(ft) return ft == "Base.Axe" and mockAxeScript or nil end,
}


function getScriptManager()
    return {
        FindItem = function(_, ft) return ft == "Base.Axe" and mockAxeScript or nil end,
        getItem = function(_, ft) return ft == "Base.Axe" and mockAxeScript or nil end,
        getAllItems = function() return { size = function() return 1 end, get = function() return mockAxeScript end } end,
    }
end

dofile(CORE_DIR .. "/modules/market/server/catalog_service.lua")
dofile(CORE_DIR .. "/modules/market/server/catalog_transfer.lua")
dofile(CORE_DIR .. "/modules/market/server/mew_market_service.lua")

-- Check default active without admin setup
mockNowSec = ANCHOR -- Week 1 (Group 1)
local w1Rows = YeseMarketServer.ManagedPublicRows("mew")
local w1Emotes = {}
for i = 1, #w1Rows do
    if w1Rows[i].isEmote then w1Emotes[#w1Emotes + 1] = w1Rows[i] end
end
check("T13: Default active Week 1 has 30 emotes with 0 persisted overrides", #w1Emotes == 30 and YeseMarketServer.ManagedCatalogData().items["TME_jug_band_layer_0_fiddle"] == nil, #w1Emotes)

-- Find a Group 1-only emote and a cross-group emote (TME_jug_band_layer_0_fiddle is [1, 10])
local g1OnlyId = nil
for i = 1, #w1Emotes do
    local r = w1Emotes[i]
    if #r.rotationGroups == 1 and r.rotationGroups[1] == 1 then
        g1OnlyId = r.id
        break
    end
end
check("T14: Group 1-only emote active in Week 1, inactive in Week 2",
    YeseMarketServer.IsManagedMarketActive("mew", g1OnlyId, ANCHOR) == true
    and YeseMarketServer.IsManagedMarketActive("mew", g1OnlyId, ANCHOR + WEEK) == false, g1OnlyId)

-- Admin override + explicit delist persistence across simulated restart
local adminPlayer = { username = "Admin", getUsername = function() return "Admin" end }
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = g1OnlyId, marketChannel = "mew", basePrice = 75, rotationGroups = "1,2" })
local recEdited = YeseMarketServer.ManagedCatalogRecord(g1OnlyId)
check("T15: Admin price & multi-group override takes effect", recEdited.basePrice == 75 and M.FormatRotationGroups(recEdited.rotationGroups) == "1,2")
check("T16: Edited emote now active in Week 2", YeseMarketServer.IsManagedMarketActive("mew", g1OnlyId, ANCHOR + WEEK) == true)

-- Delist via Remove => stores explicit empty rotationGroups override
YeseMarketServer.RemoveManagedCatalogItem(adminPlayer, { fullType = g1OnlyId })
local recDelisted = YeseMarketServer.ManagedCatalogRecord(g1OnlyId)
check("T17: Admin delist stores explicit override and stays delisted after cache/restart",
    recDelisted ~= nil and recDelisted.marketChannel == nil and #recDelisted.rotationGroups == 0
    and YeseMarketServer.IsManagedMarketActive("mew", g1OnlyId, ANCHOR) == false
    and type(YeseMarketServer.ManagedCatalogData().items[g1OnlyId]) == "table")

-- TSV v4 export/import round-trip
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = "TME_gangnam_style", marketChannel = "mew", basePrice = 95, rotationGroups = "1,10" })
YeseMarketServer.ExportManagedCatalog(adminPlayer, { scope = "all", transferRequestId = "exp_1" })
local exportedTsv = mockStorage.files["market/tables/ManagedCatalog.txt"]
check("T18: TSV v4 export includes RotationGroups header & emote multi-group + delist",
    type(exportedTsv) == "string"
    and string.find(exportedTsv, "managed_catalog\t4", 1, true) ~= nil
    and string.find(exportedTsv, "RotationGroups", 1, true) ~= nil
    and string.find(exportedTsv, "TME_gangnam_style\tmew\t95\t\tfalse\t\tfalse\tmew\t1,10", 1, true) ~= nil
    and string.find(exportedTsv, g1OnlyId .. "\tnone\t75\t\tfalse\t\tfalse\tmew\t\r\n", 1, true) ~= nil, tostring(exportedTsv))

-- Preview & commit TSV v4 import round-trip
sentPackets = {}
YeseMarketServer.PreviewManagedCatalogImport(adminPlayer, { transferRequestId = "imp_prev_1" })
local previewToken = nil
for i = #sentPackets, 1, -1 do
    if sentPackets[i].payload and sentPackets[i].payload.previewToken then
        previewToken = sentPackets[i].payload.previewToken
        break
    end
end
YeseMarketServer.ConfirmManagedCatalogImport(adminPlayer, { transferRequestId = "imp_commit_1", previewToken = previewToken })
local recAfterImp = YeseMarketServer.ManagedCatalogRecord("TME_gangnam_style")
local delAfterImp = YeseMarketServer.ManagedCatalogRecord(g1OnlyId)
check("T18b: TSV v4 import round-trip preserves multi-group price & explicit delist",
    previewToken ~= nil
    and recAfterImp and recAfterImp.basePrice == 95 and M.FormatRotationGroups(recAfterImp.rotationGroups) == "1,10"
    and delAfterImp and delAfterImp.marketChannel == nil and #delAfterImp.rotationGroups == 0)

-- Restore g1OnlyId back to default & confirm sparse override pruned!
local origDef = M.DefaultEmoteRecord(g1OnlyId)
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = g1OnlyId, marketChannel = "mew", basePrice = origDef.basePrice, rotationGroups = origDef.rotationGroups })
check("T19: Restoring emote to exact default prunes sparse override from save",
    YeseMarketServer.ManagedCatalogData().items[g1OnlyId] == nil)

-- Restore TME_gangnam_style to default too
local gDef = M.DefaultEmoteRecord("TME_gangnam_style")
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = "TME_gangnam_style", marketChannel = "mew", basePrice = gDef.basePrice, rotationGroups = gDef.rotationGroups })

-- ============================================================================
-- TEST GROUP 4: Purchases, Cross-Week Rejection, Cross-Group Dedup, P1-03
-- ============================================================================
local alice = { username = "Alice", getUsername = function() return "Alice" end }
mockAccounts["Alice"] = { mew = 500, receipts = {} }
local function buy(p, id, amount, unitPrice)
    local nonce = YeseMarketServer.GetMewCheckoutNonce(p)
    sentPackets = {}
    YeseMarketServer.BuyMewMarket(p, { id = id, amount = amount, unitPrice = unitPrice, token = nonce })
    for i = #sentPackets, 1, -1 do
        if sentPackets[i].cmd == "MewMarketResult" then return sentPackets[i].payload end
    end
    return nil
end

-- Week 1: buy cross-group band emote TME_jug_band_layer_0_fiddle (80)
mockNowSec = ANCHOR
local r1 = buy(alice, "TME_jug_band_layer_0_fiddle", 1, 80)
check("T20: Buy Week 1 emote succeeds & debits 80 Mew Coins", r1 and r1.ok == true and r1.key == "MewShopEmoteUnlocked" and r1.emoteId == "TME_jug_band_layer_0_fiddle" and mockAccounts["Alice"].mew == 420)

-- Week 10: attempt to re-buy same cross-group emote => rejected as already owned!
mockNowSec = ANCHOR + 9 * WEEK
local r2 = buy(alice, "TME_jug_band_layer_0_fiddle", 1, 80)
check("T21: Cross-group re-purchase in Week 10 rejected (MewShopEmoteAlreadyOwned, 0 debit)",
    r2 and r2.ok == false and r2.key == "MewShopEmoteAlreadyOwned" and mockAccounts["Alice"].mew == 420)

-- Week 2: attempt to buy Week 1-only emote => server-authoritative rejection!
mockNowSec = ANCHOR + WEEK
local r3 = buy(alice, g1OnlyId, 1, origDef.basePrice)
check("T22: Cross-week stale purchase of Week 1 emote in Week 2 rejected (NeedSelect, 0 debit)",
    r3 and r3.ok == false and r3.key == "NeedSelect" and mockAccounts["Alice"].mew == 420)

-- P1-03: Normal item duplicate_receipt => 0 spawned items, 0 stock decrement, 0 ledger publish
mockNowSec = ANCHOR
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = "Base.Axe", marketChannel = "mew", basePrice = 30, dailyStock = 5, priceCurrency = "mew" })
mockSpawnedItems = {}
mockLedgerPublishes = 0
local dupNonce = YeseMarketServer.GetMewCheckoutNonce(alice)
mockAccounts["Alice"].receipts["mew_shop:" .. dupNonce] = true
local rDup = buy(alice, "Base.Axe", 2, 30)
local axeSold = (YeseMarketServer.ManagedStockData().soldByType["Base.Axe"] or 0)
check("T23: P1-03 Normal item pre-existing duplicate receipt spawns 0 items, 0 stock, 0 ledger",
    rDup and rDup.ok == true and #mockSpawnedItems == 0 and axeSold == 0 and mockLedgerPublishes == 0 and mockAccounts["Alice"].mew == 420)

-- Normal item genuine purchase still works (regression check)
local rAxe = buy(alice, "Base.Axe", 1, 30)
check("T24: Normal Mew item purchase works (regression check)", rAxe and rAxe.ok == true and #mockSpawnedItems == 1 and mockAccounts["Alice"].mew == 390)

-- Extra Life service still works (regression check)
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { serviceId = M.EXTRA_LIFE_SERVICE_ID, marketChannel = "mew", basePrice = 100, priceCurrency = "mew" })
local rLife = buy(alice, M.EXTRA_LIFE_SERVICE_ID, 1, 100)
check("T25: Extra Life service purchase works (regression check)", rLife and rLife.ok == true and alice._data.extraLifeCharges == 1 and mockAccounts["Alice"].mew == 290)

-- P1-03: Emote uncertain_write 3-way recovery
local g1EmoteA, g1EmoteB, g1EmoteC
for i = 1, #w1Emotes do
    local id = w1Emotes[i].id
    if id ~= "TME_jug_band_layer_0_fiddle" and id ~= g1OnlyId then
        if not g1EmoteA then g1EmoteA = w1Emotes[i]
        elseif not g1EmoteB then g1EmoteB = w1Emotes[i]
        elseif not g1EmoteC then g1EmoteC = w1Emotes[i]; break end
    end
end
mockCommitMode = "review_done"
local rRecDone = buy(alice, g1EmoteA.id, 1, g1EmoteA.marketPrice)
check("T26: P1-03 Emote uncertain_write with receipt=done recovers as unlocked",
    rRecDone and rRecDone.ok == true and rRecDone.key == "MewShopEmoteUnlocked")

mockCommitMode = "review_unpaid"
local rRecUnpaid = buy(alice, g1EmoteB.id, 1, g1EmoteB.marketPrice)
check("T27: P1-03 Emote uncertain_write with receipt=unpaid fails cleanly",
    rRecUnpaid and rRecUnpaid.ok == false and rRecUnpaid.key == "DeliveryFailed")

mockCommitMode = "review_unknown"
local rRecUnk = buy(alice, g1EmoteC.id, 1, g1EmoteC.marketPrice)
mockLoadFailure = false
mockCommitMode = "ok"
check("T28: P1-03 Emote uncertain_write with receipt=review returns MewShopPendingConfirm",
    rRecUnk and rRecUnk.ok == false and rRecUnk.key == "MewShopPendingConfirm")

-- ============================================================================
-- TEST GROUP 5: P1-01 Throttle Isolation & P1-02 Read Failure Protection
-- ============================================================================
dofile(CORE_DIR .. "/modules/market/server/command_router.lua")
mockIsServer = true
mockNowMs = 5000000
sentPackets = {}
Events._onClientCommand("YeseMarket", YeseMarket.Protocol.C2S.RequestState, alice, {})
local sawScoped, sawEnt = false, false
for i = 1, #sentPackets do
    if sentPackets[i].cmd == "ScopedState" then sawScoped = true end
    if sentPackets[i].cmd == "EmoteEntitlements" then sawEnt = true end
end
check("T29: P1-01 RequestState pushes both ScopedState and EmoteEntitlements in 1 login sync", sawScoped and sawEnt)

-- Calling RequestEmoteEntitlements 50ms later is NOT throttled by RequestState bucket
mockNowMs = 5000050
sentPackets = {}
Events._onClientCommand("YeseMarket", YeseMarket.Protocol.C2S.RequestEmoteEntitlements, alice, {})
check("T30: P1-01 RequestEmoteEntitlements has isolated throttle bucket (succeeds 50ms after RequestState)",
    #sentPackets == 1 and sentPackets[1].cmd == "EmoteEntitlements" and sentPackets[1].payload.ok == true)

-- Calling RequestEmoteEntitlements again 50ms later IS throttled by its own 1000ms bucket
mockNowMs = 5000100
sentPackets = {}
Events._onClientCommand("YeseMarket", YeseMarket.Protocol.C2S.RequestEmoteEntitlements, alice, {})
check("T31: P1-01 Rapid repeat RequestEmoteEntitlements is throttled by its own bucket", #sentPackets == 0)

-- P1-02: MP player without authoritative getUsername() rejected
local badPlayer = { displayName = "Spoofed" }
local okBad, _, errBad = YeseMarketServer.GetUnlockedEmotes(badPlayer)
check("T32: P1-02 MP player without getUsername() rejected (no displayName fallback)", okBad == false and errBad == "invalid_account")
mockIsServer = false

-- ============================================================================
-- TEST GROUP 6: Client API, P1-02, P1-04, P2-01, Icons, Favorites
-- ============================================================================
-- Load client_api.lua (provide minimal stubs)
dofile(CORE_DIR .. "/modules/market/client/client_api.lua")
YeseMarket.PlayerData = function(p)
    p._pdata = p._pdata or {}
    return p._pdata
end

-- Initial fail-closed state
TooManyEmotes.ResetEntitlements()
YeseMarket.ResetEmoteEntitlements()
local firstFreeId = nil
for i = 1, #TooManyEmotes.Library do
    if TooManyEmotes.IsFreeEmote(TooManyEmotes.Library[i].id) then
        firstFreeId = TooManyEmotes.Library[i].id
        break
    end
end
check("T33: Unsynced client fails closed to 20 free emotes",
    firstFreeId ~= nil
    and TooManyEmotes.IsEmoteUnlocked(firstFreeId) == true
    and TooManyEmotes.IsEmoteUnlocked("TME_jug_band_layer_0_fiddle") == false)

-- Apply valid entitlements + band variant inheritance
local c1 = YeseMarket.ApplyEmoteEntitlements({ ok = true, unlocked = { "TME_jug_band_layer_0_fiddle" } })
check("T34: Band main emote unlocks all 4 instrument variants",
    c1 == true
    and TooManyEmotes.IsEmoteUnlocked("TME_jug_band_layer_0_fiddle") == true
    and TooManyEmotes.IsEmoteUnlocked("TME_jug_band_layer_1_jug") == true
    and TooManyEmotes.IsEmoteUnlocked("TME_jug_band_layer_2_banjo") == true
    and TooManyEmotes.IsEmoteUnlocked("TME_jug_band_layer_3_guitar") == true)

-- P1-02: Read failure packet { ok = false } NEVER overwrites confirmed entitlements
local revBefore = TooManyEmotes.GetEntitlementRevision()
local cFail = YeseMarket.ApplyEmoteEntitlements({ ok = false, err = "account_load_failed" })
check("T35: P1-02 Read failure never wipes already-confirmed entitlements",
    cFail == false
    and TooManyEmotes.IsEmoteUnlocked("TME_jug_band_layer_0_fiddle") == true
    and TooManyEmotes.GetEntitlementRevision() == revBefore)

-- P2-01: Identical re-sync is a no-op (zero revision bump, zero global _G.buckets pollution)
local verBefore = YeseMarket.EmoteEntitlements.version
local cSame = YeseMarket.ApplyEmoteEntitlements({ ok = true, unlocked = { "TME_jug_band_layer_0_fiddle" } })
check("T36: P2-01 No-op re-sync does not bump revision/version & zero _G.buckets pollution",
    cSame == false
    and TooManyEmotes.GetEntitlementRevision() == revBefore
    and YeseMarket.EmoteEntitlements.version == verBefore
    and _G.buckets == nil)

-- P1-04: Closed-page MewMarketResult settlement heals entitlement, nonce, and pending state
YeseMarket.ActiveMewMarketPage = nil
YeseMarket.StartMewPendingPurchase({ id = "TME_gangnam_style", amount = 1, token = "tok_999", sentAtMs = mockNowMs, isEmote = true })
local healed = YeseMarket.SettleMewMarketResult(alice, {
    token = "tok_999", ok = true, key = "MewShopEmoteUnlocked", nonce = "next_nonce_888", emoteId = "TME_gangnam_style"
})
check("T37: P1-04 Closed-page settlement clears pending, updates nonce, heals entitlement",
    healed == true
    and YeseMarket.MewPendingPurchase == nil
    and alice._pdata.mewCheckoutNonce == "next_nonce_888"
    and TooManyEmotes.IsEmoteUnlocked("TME_gangnam_style") == true)

-- Favorites: locked favorite is hidden, not deleted; reappears on unlock
TooManyEmotes.Favorites.setKeys({ "tme:TME_floss", "tme:TME_gangnam_style" })
local favFloss = TooManyEmotes.Sources.byKey("tme:TME_floss")
local favGangnam = TooManyEmotes.Sources.byKey("tme:TME_gangnam_style")
local hiddenBefore = (TooManyEmotes.Sources.isItemAvailable(favFloss) == false)
    and (TooManyEmotes.Favorites.has("tme:TME_floss") == true)
    and (TooManyEmotes.Sources.isItemAvailable(favGangnam) == true)
YeseMarket.ApplyEmoteUnlocked("TME_floss")
local visibleAfter = (TooManyEmotes.Sources.isItemAvailable(favFloss) == true)
check("T38: Locked favorite is hidden (not deleted) and reappears after unlock", hiddenBefore and visibleAfter)

-- Section 7: 64x64 Icon lazy cache, variant sharing, and missing icon fallback
textureCalls = {}
TooManyEmotes.ClearEmoteIconCache()
local iconMain = TooManyEmotes.GetEmoteIcon("TME_jug_band_layer_0_fiddle")
local iconVar = TooManyEmotes.GetEmoteIcon("TME_jug_band_layer_2_banjo")
check("T39: Band variant shares main emote 64x64 icon with single lazy load",
    iconMain and iconMain.id == "TEX_JUG_BAND"
    and iconVar == iconMain
    and textureCalls["media/ui/TooManyEmotes/icons/TME_jug_band_layer_0_fiddle.png"] == 1)

local iconMiss1 = TooManyEmotes.GetEmoteIcon("TME_floss")
local iconMiss2 = TooManyEmotes.GetEmoteIcon("TME_floss")
check("T40: Missing icon falls back to category.png and caches miss (no per-frame re-fetch)",
    iconMiss1 and iconMiss1.id == "TEX_CATEGORY_FALLBACK"
    and iconMiss2 == iconMiss1
    and textureCalls["media/ui/TooManyEmotes/icons/TME_floss.png"] == 1)

-- ============================================================================
-- TEST GROUP 7: V3 Audit Fixes Regression (V2-P1-01..04, V2-P2-01..03)
-- ============================================================================

-- T41 (V2-P1-04): Core standalone without SGE forbids selling/buying emotes while preserving overrides, receipts & normal goods
local savedTME = TooManyEmotes
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = "TME_gangnam_style", basePrice = 88, rotationGroups = "1,10" })
TooManyEmotes = nil
local standaloneRows = YeseMarketServer.ManagedPublicRows("mew", ANCHOR)
local standaloneEmoteCount = 0
for i = 1, #standaloneRows do
    if standaloneRows[i].isEmote then standaloneEmoteCount = standaloneEmoteCount + 1 end
end
local rStandaloneBuy = buy(alice, "TME_gangnam_style", 1, 88)
local rStandaloneAxe = buy(alice, "Base.Axe", 1, 30)
check("T41: V2-P1-04 Core standalone without SGE blocks emote listing/purchase, keeps normal goods & saved overrides",
    M.IsEmoteProductId("TME_gangnam_style") == true
    and M.IsEmoteAvailable("TME_gangnam_style") == false
    and #M.GetPaidEmotes() == 0
    and standaloneEmoteCount == 0
    and rStandaloneBuy and rStandaloneBuy.ok == false and rStandaloneBuy.key == "NeedSelect"
    and rStandaloneAxe and rStandaloneAxe.ok == true
    and type(YeseMarketServer.ManagedCatalogData().items["TME_gangnam_style"]) == "table"
    and mockAccounts["Alice"].receipts["mew_emote:TME_jug_band_layer_0_fiddle"] == true)

-- T42 (V2-P2-02): Export & import while SGE is unloaded still preserves all 297 emotes & admin overrides
YeseMarketServer.ExportManagedCatalog(adminPlayer, { scope = "all", transferRequestId = "exp_standalone" })
local standaloneTsv = mockStorage.files["market/tables/ManagedCatalog.txt"]
local tsvEmoteLines = 0
for line in string.gmatch(standaloneTsv or "", "[^\r\n]+") do
    if string.sub(line, 1, 4) == "TME_" then tsvEmoteLines = tsvEmoteLines + 1 end
end
check("T42: V2-P2-02 Full export includes all 297 effective emotes even when SGE is unloaded",
    tsvEmoteLines == 297 and string.find(standaloneTsv, "TME_gangnam_style\tmew\t88\t\tfalse\t\tfalse\tmew\t1,10", 1, true) ~= nil,
    tsvEmoteLines)

-- Goods-only import preserves existing emote overrides
local okGoodsReplace = YeseMarketServer.ReplaceManagedCatalogFromTransfer({}, 99, "goods")
check("T43: V2-P2-02 Goods-only scoped import preserves existing emote overrides",
    okGoodsReplace == true and type(YeseMarketServer.ManagedCatalogData().items["TME_gangnam_style"]) == "table")

-- Reload SGE => emote sales & saved override resume automatically!
TooManyEmotes = savedTME
check("T44: V2-P1-04 Reloading SGE restores emote availability & preserved override",
    M.IsEmoteAvailable("TME_gangnam_style") == true
    and YeseMarketServer.ManagedCatalogRecord("TME_gangnam_style").basePrice == 88)
local gDefReset = M.DefaultEmoteRecord("TME_gangnam_style")
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = "TME_gangnam_style", basePrice = gDefReset.basePrice, rotationGroups = gDefReset.rotationGroups })

-- T45 (V2-P1-01): Real mew_currency_service.lua CommitMewCoinChange does NOT write ledger on duplicate_receipt
local savedCommit = YeseMarketServer.CommitMewCoinChange
local savedGetMew = YeseMarketServer.GetMewCoins
local savedPrepMew = YeseMarketServer.PrepareMewCoinChange
local savedPubMew = YeseMarketServer.PublishMewCoinChange
mockCurrency.getBalance = function(accKey) local a = mockAccounts[accKey]; return a and a.mew or 0 end
YeseMarketServer.MewCurrencyLoaded = nil
mockCurrency.debit = function(accKey, cid, amt, reason, receiptId)
    if receiptId == "dup_test_receipt" then
        return true, "duplicate_receipt", "ok"
    end
    return true, nil, "ok"
end
dofile(CORE_DIR .. "/modules/market/server/mew_currency_service.lua")
local fakePlan = {
    key = "YeseMarketPlayer_Alice",
    data = { mewLedgerId = 0, mewFlowCount = 0 },
    index = { count = 0, nextAccount = 1 },
    accountId = 1,
    global = { rows = {} },
    personal = { rows = {} },
    globalSlot = 1,
    personalSlot = 1,
    globalNumber = 1,
    personalNumber = 1,
    row = { delta = -50, reason = "test" },
    receiptId = "dup_test_receipt",
}
local okRealDup, errRealDup = YeseMarketServer.CommitMewCoinChange(fakePlan)
check("T45: V2-P1-01 Real mew_currency_service CommitMewCoinChange skips ledger write on duplicate_receipt",
    okRealDup == true and errRealDup == "duplicate_receipt"
    and fakePlan.global.rows[1] == nil and fakePlan.personal.rows[1] == nil and fakePlan.index.count == 0)
YeseMarketServer.CommitMewCoinChange = savedCommit
YeseMarketServer.GetMewCoins = savedGetMew
YeseMarketServer.PrepareMewCoinChange = savedPrepMew
YeseMarketServer.PublishMewCoinChange = savedPubMew

-- T46 (V2-P1-02): Normal item uncertain_write (false, "uncertain_write", "failed") with receipt=done keeps delivered items!
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = "Base.Axe", marketChannel = "mew", basePrice = 30, dailyStock = 10, priceCurrency = "mew" })
mockNowSec = ANCHOR
mockSpawnedItems = {}
mockCommitMode = "review_done"
local rAxeUncertainDone = buy(alice, "Base.Axe", 1, 30)
mockCommitMode = "ok"
check("T46: V2-P1-02 Normal item uncertain_write (failed) with disk receipt=done recovers & keeps delivered item",
    rAxeUncertainDone and rAxeUncertainDone.ok == true and rAxeUncertainDone.key == "MewShopBought" and #mockSpawnedItems == 1)

-- T47 (V2-P1-02): Normal item pre-spawn lookupReceipt == review stops BEFORE spawning any item!
mockSpawnedItems = {}
mockLoadFailure = true
local rAxePreReview = buy(alice, "Base.Axe", 2, 30)
mockLoadFailure = false
check("T47: V2-P1-02 Normal item pre-spawn review stops before spawning any item (MewShopPendingConfirm)",
    rAxePreReview and rAxePreReview.ok == false and rAxePreReview.key == "MewShopPendingConfirm" and #mockSpawnedItems == 0)

-- T48 (V2-P1-02): duplicate_receipt with failed item rollback returns MewShopPendingConfirm (not fake success)
local savedRemove = YeseMarketServer.RemoveInventoryItem
YeseMarketServer.RemoveInventoryItem = function() return false end
mockCommitMode = "duplicate_receipt"
mockSpawnedItems = {}
local rDupRbFail = buy(alice, "Base.Axe", 1, 30)
mockCommitMode = "ok"
YeseMarketServer.RemoveInventoryItem = savedRemove
check("T48: V2-P1-02 duplicate_receipt with failed rollback returns MewShopPendingConfirm",
    rDupRbFail and rDupRbFail.ok == false and rDupRbFail.key == "MewShopPendingConfirm")

-- T49 (V2-P1-03): Editing only price preserves rotationGroups; delisting & re-entering groups restores sales
local editTestId = "TME_backflip"
local origBackflip = M.DefaultEmoteRecord(editTestId)
local origGroupsStr = M.FormatRotationGroups(origBackflip.rotationGroups)
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = editTestId, basePrice = 99, rotationGroups = origGroupsStr })
local afterPrice = YeseMarketServer.ManagedCatalogRecord(editTestId)
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = editTestId, basePrice = 99, rotationGroups = "" })
local afterDelist = YeseMarketServer.ManagedCatalogRecord(editTestId)
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = editTestId, basePrice = 99, rotationGroups = origGroupsStr })
local afterRelist = YeseMarketServer.ManagedCatalogRecord(editTestId)
check("T49: V2-P1-03 Price-only edit preserves groups; blank groups delists; re-entering groups relists",
    afterPrice.basePrice == 99 and M.FormatRotationGroups(afterPrice.rotationGroups) == origGroupsStr
    and afterDelist.marketChannel == nil and #afterDelist.rotationGroups == 0
    and afterRelist.marketChannel == "mew" and M.FormatRotationGroups(afterRelist.rotationGroups) == origGroupsStr)
-- Restore default
YeseMarketServer.SaveManagedCatalogItem(adminPlayer, { fullType = editTestId, basePrice = origBackflip.basePrice, rotationGroups = origBackflip.rotationGroups })

-- T50 (V2-P2-01): Tab switch does NOT prematurely clear YeseMarket.MewPendingPurchase; nonce rotation clears it
YeseMarket.StartMewPendingPurchase({ id = "TME_backflip", amount = 1, token = "tok_tab_1", sentAtMs = mockNowMs, isEmote = true })
local stillPendingSameNonce = YeseMarket.GetMewPendingPurchase("tok_tab_1")
local clearedRotatedNonce = YeseMarket.GetMewPendingPurchase("tok_tab_2")
check("T50: V2-P2-01 Pending purchase survives tab switch (same nonce) and clears on rotated nonce",
    stillPendingSameNonce ~= nil and stillPendingSameNonce.token == "tok_tab_1"
    and clearedRotatedNonce == nil and YeseMarket.MewPendingPurchase == nil)


-- ============================================================================
-- TEST GROUP 8: V4 Final Closure Regression (P1-01 & P2-01)
-- ============================================================================

-- T51 & T52 (P1-01): Real mew_market.lua idle & active pending checks trigger 0 Store.Snapshot() calls
do
    local savedRequire = require
    local savedISPanel = ISPanel
    local savedRegistry = YeseMarket.UIPageRegistry
    local snapshotCalls = 0
    local capturedGridOpts = nil
    local sentActions = {}

    local function makeDummyWidget()
        local w = {}
        function w:initialise() end
        function w:instantiate() end
        function w:addChild() end
        function w:setVisible(v) self._visible = v end
        function w:setEnable(v) self._enabled = v end
        function w:setTitle(v) self._title = v end
        function w:setTone() end
        function w:setX() end
        function w:setY() end
        function w:setWidth() end
        function w:setHeight() end
        function w:removeFromUIManager() end
        return w
    end

    ISPanel = { new = function() return makeDummyWidget() end }
    YeseMarket.UIPageRegistry = { Register = function() end }

    local fakeGridModule = {
        Create = function(ctx, opts)
            capturedGridOpts = opts
            local g = makeDummyWidget()
            g.active = true
            g.requestPending = false
            g.retryReady = false
            g.rebuildCount = 0
            function g:rebuild() self.rebuildCount = self.rebuildCount + 1 end
            function g:refresh() end
            function g:purchase() end
            function g:prerender() end
            function g:activate() end
            function g:deactivate() end
            function g:destroy() end
            function g:relayout() end
            return g
        end
    }
    local fakeGoodsModule = { ProductView = function(_, row) return { id = row.id, raw = row } end }

    require = function(mod)
        if mod == "ISUI/ISPanel" or mod == "MewrenTrading/ui/page_registry" then return true end
        if mod == "MewrenTrading/ui/components/catalogue_grid" then return fakeGridModule end
        if mod == "MewrenTrading/ui/pages/goods" then return fakeGoodsModule end
        return savedRequire(mod)
    end

    local mewPageMod = dofile(CORE_DIR .. "/modules/market/client/ui/pages/mew_market.lua")
    require = savedRequire
    YeseMarket.UIPageRegistry = savedRegistry

    local ctx = {
        player = alice,
        text = function(k) return tostring(k) end,
        theme = { Metrics = { FormControlHeight = 30, SmallFontHeight = 16 } },
        primitives = { CreateButton = function() return makeDummyWidget() end },
        actions = {
            Send = function(cmd, args)
                sentActions[#sentActions + 1] = { cmd = cmd, args = args }
                return true
            end
        },
        store = {
            Snapshot = function()
                snapshotCalls = snapshotCalls + 1
                return { player = { mewCheckoutNonce = "SHOULD_NOT_BE_CALLED" } }
            end,
            IsEmoteUnlocked = function(id) return YeseMarket.IsEmoteUnlocked(id) end,
        },
    }

    local container = mewPageMod.Create(ctx)
    ISPanel = savedISPanel
    local grid = container.grid
    local dummyCard = { buy = makeDummyWidget() }
    local dummyView = { id = "TME_backflip", price = 50, valid = true, unlocked = false, raw = { isEmote = true } }

    -- T51: 120 idle prerenders + 30 idle syncCard calls => 0 Snapshot calls
    YeseMarket.ClearMewPendingPurchase()
    YeseMarket.ClientPlayerData = YeseMarket.ClientPlayerData or {}
    YeseMarket.ClientPlayerData.mewCheckoutNonce = "tok_v4_idle"
    snapshotCalls = 0
    for _ = 1, 120 do
        grid:prerender()
    end
    for _ = 1, 30 do
        capturedGridOpts.syncCard(dummyCard, dummyView, grid)
    end
    check("T51: V4-P1-01 120 idle prerenders + 30 syncCard calls trigger 0 Store.Snapshot() calls",
        snapshotCalls == 0 and YeseMarket.MewPendingPurchase == nil,
        "snapshotCalls=" .. tostring(snapshotCalls))

    -- T52: Active pending purchase (sendPurchase + 60 prerenders + 12s retryReady + nonce rotation) => 0 Snapshot calls
    mockNowMs = 500000
    YeseMarket.ClientPlayerData.mewCheckoutNonce = "tok_v4_active_1"
    snapshotCalls = 0
    local sentOk = grid:sendPurchase(dummyView, 1)
    for i = 1, 60 do
        mockNowMs = 500000 + i * 100
        grid:prerender()
    end
    local stillPendingBefore12s = (YeseMarket.MewPendingPurchase ~= nil and grid.retryReady == false)
    -- Advance past 12s retry threshold (< 15s timeout)
    mockNowMs = 512500
    grid:prerender()
    local retryReadyAt12s = (grid.retryReady == true and YeseMarket.MewPendingPurchase ~= nil)
    -- Rotate nonce on ClientPlayerData => pending clears cleanly on next prerender
    YeseMarket.ClientPlayerData.mewCheckoutNonce = "tok_v4_active_2"
    grid:prerender()
    local clearedOnNonce = (YeseMarket.MewPendingPurchase == nil and grid.retryReady == false and grid.requestPending == false)
    check("T52: V4-P1-01 Active pending purchase + 60 prerenders + 12s retryReady + nonce clear trigger 0 Store.Snapshot() calls",
        sentOk == true and stillPendingBefore12s and retryReadyAt12s and clearedOnNonce and snapshotCalls == 0,
        "snapshotCalls=" .. tostring(snapshotCalls))

    -- UX hotfix: action cards contain no purchase/ownership description; retain unlock badge,
    -- price and purchase availability. The banner receives only the next rotation timestamp.
    local bannerArgs = nil
    ctx.text = function(k, ...)
        if k == "MewEmoteRotationBanner" then
            bannerArgs = {...}
            return tostring(bannerArgs[1] or "")
        end
        return tostring(k)
    end
    ctx.store.IsEmoteUnlocked = function(id) return id == "TME_gangnam_style" end
    container.activeSubTab = "emotes"
    local nextRotationText = "2027-01-04 00:00"
    local views = capturedGridOpts.rows({
        emoteRotation = { group = 2, totalGroups = 10, nextRotationText = nextRotationText },
        mewGoods = {
            { id = "TME_backflip", isEmote = true, marketPrice = 50 },
            { id = "TME_gangnam_style", isEmote = true, marketPrice = 80 },
        },
    }, ctx)
    check("T56: Emote cards omit description and preserve price, lock state and ownership badge",
        #views == 2 and views[1].description == nil and views[2].description == nil
        and views[1].price == 50 and views[1].valid == true and views[1].badge == nil
        and views[2].price == 80 and views[2].valid == false and views[2].badge == "MewEmoteUnlocked")
    check("T57: Emote banner receives exactly the next rotation time, not group numbers",
        bannerArgs ~= nil and #bannerArgs == 1 and bannerArgs[1] == nextRotationText
        and container.rotationBannerText == nextRotationText)

end

-- T53, T54, T55 (P2-01): Full default TSV import clears stale overrides & delists, while legacy goods-only import preserves them
do
    -- Ensure clean default state for TME_gangnam_style before exporting baseline default TSV
    local gDef = M.DefaultEmoteRecord("TME_gangnam_style")
    YeseMarketServer.SaveManagedCatalogItem(adminPlayer, {
        fullType = "TME_gangnam_style",
        basePrice = gDef.basePrice,
        rotationGroups = gDef.rotationGroups,
    })

    -- Export full default TSV (all 297 emotes + goods)
    YeseMarketServer.ExportManagedCatalog(adminPlayer, { scope = "all", transferRequestId = "v4_exp_default" })
    local defaultFullTsv = mockStorage.files["market/tables/ManagedCatalog.txt"]

    local function runTransferImport(tsvContent, reqPrefix)
        mockStorage.files["market/tables/ManagedCatalog.txt"] = tsvContent
        sentPackets = {}
        YeseMarketServer.PreviewManagedCatalogImport(adminPlayer, { transferRequestId = reqPrefix .. "_prev" })
        local prevToken = nil
        for i = #sentPackets, 1, -1 do
            if sentPackets[i].payload and sentPackets[i].payload.previewToken then
                prevToken = sentPackets[i].payload.previewToken
                break
            end
        end
        if not prevToken then return false, "preview_failed" end
        sentPackets = {}
        YeseMarketServer.ConfirmManagedCatalogImport(adminPlayer, { previewToken = prevToken, transferRequestId = reqPrefix .. "_conf" })
        for i = #sentPackets, 1, -1 do
            if sentPackets[i].cmd == "ManagedCatalogTransferResult" and sentPackets[i].payload then
                return sentPackets[i].payload.ok == true, sentPackets[i].payload.errorKey
            end
        end
        return false, "no_confirm_reply"
    end

    -- T53: Modify TME_gangnam_style 80 -> 99, then import original default TSV => restored to 80 & sparse override deleted
    YeseMarketServer.SaveManagedCatalogItem(adminPlayer, {
        fullType = "TME_gangnam_style",
        basePrice = 99,
        rotationGroups = M.FormatRotationGroups(gDef.rotationGroups),
    })
    local beforeImportRec = YeseMarketServer.ManagedCatalogRecord("TME_gangnam_style")
    local hadOverrideBefore = (type(YeseMarketServer.ManagedCatalogData().items["TME_gangnam_style"]) == "table")
    local okImport1, errImport1 = runTransferImport(defaultFullTsv, "v4_imp_reset_price")
    local afterImportRec = YeseMarketServer.ManagedCatalogRecord("TME_gangnam_style")
    local sparseCleared1 = (YeseMarketServer.ManagedCatalogData().items["TME_gangnam_style"] == nil)
    check("T53: V4-P2-01 Full default TSV import restores modified emote price (99->80) and deletes sparse override",
        beforeImportRec.basePrice == 99 and hadOverrideBefore
        and okImport1 == true and afterImportRec.basePrice == gDef.basePrice and sparseCleared1,
        "err=" .. tostring(errImport1) .. " price=" .. tostring(afterImportRec and afterImportRec.basePrice))

    -- T54: Explicitly delist TME_gangnam_style, then import original default TSV => restored to active mew listing & sparse override deleted
    YeseMarketServer.SaveManagedCatalogItem(adminPlayer, {
        fullType = "TME_gangnam_style",
        basePrice = gDef.basePrice,
        rotationGroups = "",
    })
    local delistedRec = YeseMarketServer.ManagedCatalogRecord("TME_gangnam_style")
    local okImport2, errImport2 = runTransferImport(defaultFullTsv, "v4_imp_restore_delist")
    local restoredRec = YeseMarketServer.ManagedCatalogRecord("TME_gangnam_style")
    local sparseCleared2 = (YeseMarketServer.ManagedCatalogData().items["TME_gangnam_style"] == nil)
    check("T54: V4-P2-01 Full default TSV import restores previously explicitly delisted emote and deletes sparse override",
        delistedRec.marketChannel == nil and #delistedRec.rotationGroups == 0
        and okImport2 == true and restoredRec.marketChannel == "mew"
        and restoredRec.basePrice == gDef.basePrice and sparseCleared2,
        "err=" .. tostring(errImport2))

    -- T55: Legacy goods-only TSV (zero emote rows, scope=all) preserves existing emote overrides
    YeseMarketServer.SaveManagedCatalogItem(adminPlayer, {
        fullType = "TME_gangnam_style",
        basePrice = 99,
        rotationGroups = "1,10",
    })
    local goodsOnlyLines = {}
    for line in string.gmatch(defaultFullTsv or "", "[^\r\n]+") do
        if string.sub(line, 1, 4) ~= "TME_" then
            goodsOnlyLines[#goodsOnlyLines + 1] = line
        end
    end
    local legacyGoodsTsv = table.concat(goodsOnlyLines, "\n") .. "\n"
    local okImport3, errImport3 = runTransferImport(legacyGoodsTsv, "v4_imp_legacy_goods")
    local keptRec = YeseMarketServer.ManagedCatalogRecord("TME_gangnam_style")
    check("T55: V4-P2-01 Legacy goods-only TSV import (0 emote rows) preserves existing emote overrides",
        okImport3 == true and keptRec.basePrice == 99
        and M.FormatRotationGroups(keptRec.rotationGroups) == "1,10"
        and type(YeseMarketServer.ManagedCatalogData().items["TME_gangnam_style"]) == "table",
        "err=" .. tostring(errImport3))

    -- Clean up override back to default
    YeseMarketServer.SaveManagedCatalogItem(adminPlayer, {
        fullType = "TME_gangnam_style",
        basePrice = gDef.basePrice,
        rotationGroups = gDef.rotationGroups,
    })
end

print(string.format("\n=== SUMMARY: %d passed, %d failed ===", passed, failed))
if failed > 0 then os.exit(1) end
