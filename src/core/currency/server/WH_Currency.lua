-- WinterHome Core: server-authoritative currency engine (M2).
-- Native authoritative currencies in ModStorage:
--   recipe_pages, research_data, coins (winter coins), mew_coins (mew coins).
-- Supports:
--   1. Unified tri-state return: ok (bool), err (string|nil), status ("ok" | "failed" | "review")
--   2. Automatic one-time legacy extraction for both fresh accounts and M1->M2 schema 3->4 upgrades
--      (online & offline accounts via YeseMarketServer.PlayerDataByKey)
--   3. Controlled dirty-flush batching for high-frequency zombie-kill coin inflows (opts.deferredFlush=true),
--      while all trades, debits, mew_coins, rewards with receipts, and admin adjustments commit immediately.
if isClient and isClient() then return {} end

local Meta = require "Core/WH_CurrencyMeta"
local Storage = require "Core/WH_Storage"
local Runtime = require "Core/WH_Runtime"

WH_Currency = WH_Currency or {}
local C = WH_Currency

local DOMAIN = "currency"
local MAX_BALANCE = 9007199254740991
local MAX_COIN_BALANCE = 2147483647
local MAX_LEDGER_ROWS = 50
local MAX_DIRTY_RECEIPTS = 16
local DIRTY_RECEIPT_PREFIX = "wh_dirty:"
local CMD_MODULE = "WH_Currency"

local AUTHORITY = {
    recipe_pages  = "native",
    research_data = "native",
    coins         = "native",
    mew_coins     = "native",
    guild_contrib = "pending",
    casino_chips  = "pending",
}

local CURRENCY_CAP = {
    recipe_pages  = MAX_BALANCE,
    research_data = MAX_BALANCE,
    coins         = MAX_COIN_BALANCE,
    mew_coins     = MAX_COIN_BALANCE,
}

local cache = {}
local runtimeLocks = {}
local dirtyAccounts = {}
local dirtyBatches = {}
local dirtyBatchSeq = 0
local dirtyCount = 0
local pendingCommitListeners = {}

local function deepCopy(val)
    if type(val) ~= "table" then return val end
    local out = {}
    for k, v in pairs(val) do
        out[k] = deepCopy(v)
    end
    return out
end

local function nowSec()
    if type(getTimestamp) == "function" then
        return math.floor(getTimestamp())
    end
    return math.floor(Runtime.nowMs() / 1000)
end

local function capFor(cid)
    return CURRENCY_CAP[cid] or MAX_BALANCE
end

local function isValidAmount(n, cap)
    local lim = cap or MAX_BALANCE
    return type(n) == "number" and n == n and n > 0 and n == math.floor(n) and n <= lim
end

local function safeNonNegInt(n, cap)
    local lim = cap or MAX_BALANCE
    local v = tonumber(n)
    if not v or v ~= v or v < 0 or v == math.huge then return 0 end
    return math.min(lim, math.floor(v))
end

local function marketKeyPrefix()
    if YeseMarketServer and YeseMarketServer.Const and type(YeseMarketServer.Const.PLAYER_KEY_PREFIX) == "string" then
        return YeseMarketServer.Const.PLAYER_KEY_PREFIX
    end
    if YeseMarket and YeseMarket.Const and type(YeseMarket.Const.PLAYER_KEY_PREFIX) == "string" then
        return YeseMarket.Const.PLAYER_KEY_PREFIX
    end
    return "YeseMarketPlayer_"
end

local function stripMarketPrefix(raw)
    local prefix = marketKeyPrefix()
    if #raw > #prefix and raw:sub(1, #prefix) == prefix then
        return raw:sub(#prefix + 1)
    end
    return raw
end

function C.fromMarketKey(marketKey)
    if type(marketKey) ~= "string" then return nil end
    local stripped = stripMarketPrefix(marketKey)
    if stripped == "" then return nil end
    return stripped
end

-- P1-01: WH_Currency accepts ONLY canonical account usernames (string, used verbatim)
-- or online player objects. Callers converting ModData bucket keys must call C.fromMarketKey once.
local function playerKey(playerOrKey)
    if type(playerOrKey) == "string" then
        if playerOrKey == "" then return nil end
        return playerOrKey
    end
    if playerOrKey and type(playerOrKey.getUsername) == "function" then
        local ok, u = pcall(function() return playerOrKey:getUsername() end)
        if ok and type(u) == "string" and u ~= "" then return u end
    end
    return nil
end

local function tradingBank()
    if YeseMarketServer and (type(YeseMarketServer.PlayerDataByKey) == "function" or type(YeseMarketServer.PlayerData) == "function") then
        return YeseMarketServer
    end
    return nil
end

local function readLegacyMarketData(key, playerObj)
    local bank = tradingBank()
    if not bank then return nil, "bank_unavailable_for_migration" end
    if playerObj and type(playerObj) ~= "string" and type(bank.PlayerData) == "function" then
        local okData, data = pcall(bank.PlayerData, playerObj)
        if okData and type(data) == "table" then return data, nil end
    end
    if type(bank.PlayerDataByKey) == "function" then
        local okData, data = pcall(bank.PlayerDataByKey, marketKeyPrefix() .. key)
        if okData and type(data) == "table" then return data, nil end
    end
    return nil, "legacy_read_failed"
end

local function readGuildShopTotals(key)
    if not MewrenGuildServer or type(MewrenGuildServer.currencyShopTotals) ~= "function" then
        return nil, "guild_unavailable"
    end
    local ok, totals = pcall(MewrenGuildServer.currencyShopTotals, key)
    if not ok or type(totals) ~= "table" then
        return nil, "guild_read_failed"
    end
    local pTot = tonumber(totals.recipePages)
    local rTot = tonumber(totals.researchData)
    if type(pTot) ~= "number" or pTot < 0 or pTot ~= math.floor(pTot) or pTot > MAX_BALANCE then
        return nil, "guild_invalid_totals"
    end
    if type(rTot) ~= "number" or rTot < 0 or rTot ~= math.floor(rTot) or rTot > MAX_BALANCE then
        return nil, "guild_invalid_totals"
    end
    return { recipePages = pTot, researchData = rTot }, nil
end

local function makeFreshAccount(key)
    return {
        _key = key,
        _seq = 0,
        schema = 4,
        coinsMigrated = true,
        balances = {
            recipe_pages = 0,
            research_data = 0,
            coins = 0,
            mew_coins = 0,
        },
        guildShopGranted = {
            recipePages = 0,
            researchData = 0,
        },
        ledger = {},
        ledgerHead = 0,
        ledgerCount = 0,
        receipts = {},
        dirtyReceiptOrder = {},
        sidecarCleanupPending = false,
        recoveryLock = false,
        recoveryReason = "",
        revision = 0,
    }
end

local function extractLegacyAccount(key, playerObj, overrideMarketData, allowMissingGuild)
    local data, mErr
    if type(overrideMarketData) == "table" then
        data, mErr = overrideMarketData, nil
    else
        data, mErr = readLegacyMarketData(key, playerObj)
    end
    if not data then return nil, mErr end
    local totals, gErr = readGuildShopTotals(key)
    if not totals then
        if allowMissingGuild and gErr == "guild_unavailable" then
            local leg = type(data.winterHomeGunsmith) == "table" and data.winterHomeGunsmith or nil
            local gsg = (leg and type(leg.guildShopGranted) == "table") and leg.guildShopGranted or nil
            totals = {
                recipePages = safeNonNegInt(gsg and gsg.recipePages, MAX_BALANCE),
                researchData = safeNonNegInt(gsg and gsg.researchData, MAX_BALANCE),
            }
        else
            return nil, gErr or "guild_unavailable_for_migration"
        end
    end

    local row = makeFreshAccount(key)
    local legacy = data.winterHomeGunsmith
    local pages, research = 0, 0
    local markP, markR = 0, 0

    if type(legacy) == "table" then
        pages = safeNonNegInt(legacy.recipePages, MAX_BALANCE)
        research = safeNonNegInt(legacy.researchData, MAX_BALANCE)
        if type(legacy.guildShopGranted) == "table" then
            markP = safeNonNegInt(legacy.guildShopGranted.recipePages, MAX_BALANCE)
            markR = safeNonNegInt(legacy.guildShopGranted.researchData, MAX_BALANCE)
        end
        if type(legacy.rewardReceipts) == "table" then
            for rKey, val in pairs(legacy.rewardReceipts) do
                if val and type(rKey) == "string" and rKey ~= "" then
                    row.receipts[rKey] = true
                end
            end
        end
    end

    if type(data.whCoreCoinReceipts) == "table" then
        for rKey, val in pairs(data.whCoreCoinReceipts) do
            if val and type(rKey) == "string" and rKey ~= "" then
                row.receipts[rKey] = true
            end
        end
    end

    if totals.recipePages < markP or totals.researchData < markR then
        print("[WH_Currency][WARN] historical guild shop ledger behind watermark during extract for " .. tostring(key)
            .. " (shop=" .. tostring(totals.recipePages) .. "/" .. tostring(totals.researchData)
            .. ", mark=" .. tostring(markP) .. "/" .. tostring(markR) .. "); keeping authoritative balance and watermark")
    end
    local deltaP = math.max(0, totals.recipePages - markP)
    local deltaR = math.max(0, totals.researchData - markR)
    if pages + deltaP > MAX_BALANCE or research + deltaR > MAX_BALANCE then
        return nil, "balance_overflow"
    end

    row.balances.recipe_pages = pages + deltaP
    row.balances.research_data = research + deltaR
    row.balances.coins = safeNonNegInt(data.coins, MAX_COIN_BALANCE)
    row.balances.mew_coins = safeNonNegInt(data.mewCoins, MAX_COIN_BALANCE)
    row.guildShopGranted.recipePages = math.max(markP, totals.recipePages)
    row.guildShopGranted.researchData = math.max(markR, totals.researchData)

    print("[WH_Currency] extracted legacy balances for " .. tostring(key)
        .. " (coins=" .. tostring(row.balances.coins)
        .. ", mew=" .. tostring(row.balances.mew_coins)
        .. ", pages=" .. tostring(row.balances.recipe_pages)
        .. ", research=" .. tostring(row.balances.research_data) .. ")")
    return row, nil
end

local function normalizeAccount(acc, key)
    acc._key = key
    acc.schema = tonumber(acc.schema) or 3
    acc.coinsMigrated = (acc.coinsMigrated == true)
    acc.balances = acc.balances or {}
    for cid, mode in pairs(AUTHORITY) do
        if mode == "native" then
            acc.balances[cid] = safeNonNegInt(acc.balances[cid], capFor(cid))
        end
    end
    acc.guildShopGranted = type(acc.guildShopGranted) == "table" and acc.guildShopGranted or {}
    acc.guildShopGranted.recipePages = safeNonNegInt(acc.guildShopGranted.recipePages, MAX_BALANCE)
    acc.guildShopGranted.researchData = safeNonNegInt(acc.guildShopGranted.researchData, MAX_BALANCE)
    acc.ledger = acc.ledger or {}
    acc.ledgerHead = tonumber(acc.ledgerHead) or 0
    acc.ledgerCount = tonumber(acc.ledgerCount) or 0
    acc.receipts = acc.receipts or {}
    acc.dirtyReceiptOrder = type(acc.dirtyReceiptOrder) == "table" and acc.dirtyReceiptOrder or {}
    acc.sidecarCleanupPending = (acc.sidecarCleanupPending == true)
    acc.recoveryLock = (acc.recoveryLock == true)
    acc.recoveryReason = tostring(acc.recoveryReason or "")
    acc.pendingDirtyCoins = safeNonNegInt(acc.pendingDirtyCoins, MAX_COIN_BALANCE)
    acc.revision = tonumber(acc.revision) or 0
    return acc
end

local function markDirty(key)
    if not dirtyAccounts[key] then
        dirtyAccounts[key] = true
        dirtyCount = dirtyCount + 1
    end
end

local function clearDirty(key, clearBatch)
    if dirtyAccounts[key] then
        dirtyAccounts[key] = nil
        dirtyCount = math.max(0, dirtyCount - 1)
    end
    if clearBatch ~= false then
        dirtyBatches[key] = nil
    end
end

local PENDING_DIRTY_DOMAIN = "currency_pending"

local function loadPendingDirtyBatchesDisk(key)
    local rec, err = Storage.loadSingle(PENDING_DIRTY_DOMAIN, key)
    if err then return nil, err end
    if type(rec) ~= "table" then return {}, nil end
    local out = {}
    if type(rec.batches) == "table" then
        for bid, amt in pairs(rec.batches) do
            local n = safeNonNegInt(amt, MAX_COIN_BALANCE)
            if type(bid) == "string" and bid ~= "" and n > 0 then
                out[bid] = n
            end
        end
    end
    return out, nil
end

-- Returns true if sidecar write succeeded (safe to clear in-memory batch), false if batch must stay in memory.
local function persistDirtyBatchToSidecar(key)
    local batch = dirtyBatches[key]
    if type(batch) ~= "table" or safeNonNegInt(batch.coins, MAX_COIN_BALANCE) <= 0
            or type(batch.id) ~= "string" or batch.id == "" then
        return true
    end
    local existing, loadErr = loadPendingDirtyBatchesDisk(key)
    local merged = (not loadErr and type(existing) == "table") and existing or {}
    merged[batch.id] = safeNonNegInt(batch.coins, MAX_COIN_BALANCE)
    local okP = Storage.saveSingle(PENDING_DIRTY_DOMAIN, key, { batches = merged })
    return okP == true
end

local function isDirtyReceiptId(id)
    return type(id) == "string" and id:sub(1, #DIRTY_RECEIPT_PREFIX) == DIRTY_RECEIPT_PREFIX
end

local function notifyPendingCommitted(key, amt)
    if (amt or 0) <= 0 then return end
    for i = 1, #pendingCommitListeners do
        pcall(pendingCommitListeners[i], key, amt)
    end
end

function C.onPendingCoinsCommitted(fn)
    if type(fn) == "function" then
        pendingCommitListeners[#pendingCommitListeners + 1] = fn
    end
end

local function tryClearSidecar(key)
    local okCall, okSave = pcall(Storage.saveSingle, PENDING_DIRTY_DOMAIN, key, { batches = {} })
    return okCall and okSave == true
end

local function recordDirtyReceipt(draft, bid, protectedSet)
    if not isDirtyReceiptId(bid) then return end
    draft.receipts = draft.receipts or {}
    draft.dirtyReceiptOrder = type(draft.dirtyReceiptOrder) == "table" and draft.dirtyReceiptOrder or {}
    if draft.receipts[bid] ~= true then
        draft.receipts[bid] = true
        draft.dirtyReceiptOrder[#draft.dirtyReceiptOrder + 1] = bid
    end
    -- R3 P1-02: NEVER prune wh_dirty:* receipts while sidecar cleanup is unconfirmed!
    if draft.sidecarCleanupPending == true then return end
    local order = draft.dirtyReceiptOrder
    while #order > MAX_DIRTY_RECEIPTS do
        local oldest = order[1]
        if oldest == bid or (protectedSet and protectedSet[oldest]) then
            break
        end
        table.remove(order, 1)
        if isDirtyReceiptId(oldest) then
            draft.receipts[oldest] = nil
        end
    end
end

local applyPendingDirtyToDraft

-- Returns: ok (bool), err (string|nil), status ("ok" | "failed" | "review"), foldedPendingCoins (number)
local function commitDraft(key, draft, opts)
    local protectedDirtyIds = (type(opts) == "table") and opts.protectedDirtyIds or nil
    local preFolded = (type(opts) == "table" and tonumber(opts.preFoldedCoins)) or 0
    local skipFold = (type(opts) == "table" and opts.skipPendingFold == true)
    local foldedNow = preFolded

    -- R3 P1-01: Any commit (coins, mew_coins, recipe_pages, research_data, reconcile) MUST fold pending
    -- dirty coins into draft before clearDirty() so pending kill rewards can NEVER be dropped.
    if not skipFold and foldedNow == 0 and draft.coinsMigrated and (draft.schema or 0) >= 4 then
        foldedNow = applyPendingDirtyToDraft(key, draft)
    end

    -- R3 P1-02: If previous sidecar cleanup failed, retry clearing it before allowing receipt pruning.
    if draft.sidecarCleanupPending == true and not (type(opts) == "table" and opts.deferSidecarClear == true) then
        if tryClearSidecar(key) then
            draft.sidecarCleanupPending = false
        end
    end

    draft.revision = (draft.revision or 0) + 1
    local activeBatch = dirtyBatches[key]
    if type(activeBatch) == "table" and type(activeBatch.id) == "string" and activeBatch.id ~= ""
            and safeNonNegInt(activeBatch.coins, MAX_COIN_BALANCE) > 0 then
        recordDirtyReceipt(draft, activeBatch.id, protectedDirtyIds)
    end
    local saveOpts = (type(opts) == "table" and opts.allowLockedOverride == true) and { allowLockedOverride = true } or nil
    local ok, err, meta = Storage.saveDualSlot(DOMAIN, key, draft, false, saveOpts)
    if not ok then
        local status = (meta and (meta.status == "review" or meta.uncertain)) and "review" or "failed"
        if status == "review" then
            runtimeLocks[key] = "uncertain_write"
            -- P1-04 (R5): NEVER discard dirtyBatches[key] on uncertain write! Persist to sidecar or keep in memory.
            local persisted = persistDirtyBatchToSidecar(key)
            clearDirty(key, persisted)
            if cache[key] then
                cache[key].recoveryLock = true
                cache[key].recoveryReason = "uncertain_write"
            end
            print("[WH_Currency] CRITICAL: uncertain write locked account " .. tostring(key))
            return false, "account_recovery_locked", "review", 0
        end
        return false, err or "save_failed", "failed", 0
    end
    cache[key] = draft
    clearDirty(key, true)
    if foldedNow > 0 then
        notifyPendingCommitted(key, foldedNow)
    end
    return true, nil, "ok", foldedNow
end

local function appendLedger(draft, kind, currencyId, amount, balanceAfter, reason, receiptId)
    local nextHead = (draft.ledgerHead % MAX_LEDGER_ROWS) + 1
    draft.ledgerHead = nextHead
    if draft.ledgerCount < MAX_LEDGER_ROWS then
        draft.ledgerCount = draft.ledgerCount + 1
    end
    draft.ledger[nextHead] = {
        ts = nowSec(),
        k = kind,
        c = currencyId,
        a = amount,
        b = balanceAfter,
        r = tostring(reason or ""),
        id = receiptId and tostring(receiptId) or "",
    }
end

local function upgradeSchemaToV4(key, row, playerObj, overrideMarketData)
    if row.coinsMigrated and (row.schema or 0) >= 4 then
        return row, nil
    end
    if row.recoveryLock or runtimeLocks[key] then
        return row, nil
    end
    local data, mErr
    if type(overrideMarketData) == "table" then
        data, mErr = overrideMarketData, nil
    else
        data, mErr = readLegacyMarketData(key, playerObj)
    end
    if not data then
        return nil, mErr or "bank_unavailable_for_migration"
    end
    local draft = deepCopy(row)
    draft.balances.coins = safeNonNegInt(data.coins, MAX_COIN_BALANCE)
    draft.balances.mew_coins = safeNonNegInt(data.mewCoins, MAX_COIN_BALANCE)
    if type(data.whCoreCoinReceipts) == "table" then
        for rKey, val in pairs(data.whCoreCoinReceipts) do
            if val and type(rKey) == "string" and rKey ~= "" then
                draft.receipts[rKey] = true
            end
        end
    end
    draft.schema = 4
    draft.coinsMigrated = true
    local ok, err = commitDraft(key, draft)
    if not ok then
        return nil, err or "coin_migration_save_failed"
    end
    print("[WH_Currency] upgraded M1->M2 schema for " .. tostring(key)
        .. " (coins=" .. tostring(draft.balances.coins)
        .. ", mew=" .. tostring(draft.balances.mew_coins) .. ")")
    return cache[key], nil
end

local function reconcileGuildShopInternal(key, acc)
    if acc.recoveryLock or runtimeLocks[key] then return acc, "account_recovery_locked" end
    local totals, totalsErr = readGuildShopTotals(key)
    if not totals then return acc, totalsErr end
    local markP = safeNonNegInt(acc.guildShopGranted and acc.guildShopGranted.recipePages, MAX_BALANCE)
    local markR = safeNonNegInt(acc.guildShopGranted and acc.guildShopGranted.researchData, MAX_BALANCE)
    local deltaP = totals.recipePages - markP
    local deltaR = totals.researchData - markR
    if deltaP < 0 or deltaR < 0 then return acc, "guild_totals_regressed" end
    if deltaP == 0 and deltaR == 0 then return acc end
    if acc.balances.recipe_pages + deltaP > MAX_BALANCE
            or acc.balances.research_data + deltaR > MAX_BALANCE then
        return acc, "balance_overflow"
    end

    local draft = deepCopy(acc)
    if deltaP > 0 then
        draft.balances.recipe_pages = draft.balances.recipe_pages + deltaP
        draft.guildShopGranted.recipePages = totals.recipePages
        appendLedger(draft, "in", "recipe_pages", deltaP, draft.balances.recipe_pages, "guild_shop_reconcile", "")
    end
    if deltaR > 0 then
        draft.balances.research_data = draft.balances.research_data + deltaR
        draft.guildShopGranted.researchData = totals.researchData
        appendLedger(draft, "in", "research_data", deltaR, draft.balances.research_data, "guild_shop_reconcile", "")
    end
    local ok, err = commitDraft(key, draft)
    if ok then return cache[key] end
    return acc, err or "guild_reconcile_failed"
end

local function loadAccount(key, playerObj)
    if not key then return nil, "invalid_account" end
    if cache[key] then
        local cached = cache[key]
        if not cached.recoveryLock and runtimeLocks[key] == nil
                and (not cached.coinsMigrated or (cached.schema or 0) < 4) then
            local upgraded, upErr = upgradeSchemaToV4(key, cached, playerObj)
            if not upgraded then return nil, upErr end
            cache[key] = upgraded
        end
        return cache[key], nil
    end
    local row, err, meta = Storage.loadDualSlot(DOMAIN, key)
    if err then
        print("[WH_Currency] load failed for " .. tostring(key) .. ": " .. tostring(err))
        return nil, err
    end
    if not row then
        local extRow, extErr = extractLegacyAccount(key, playerObj)
        if not extRow then return nil, extErr end
        local ok, sErr, sMeta = Storage.saveDualSlot(DOMAIN, key, extRow, true)
        if not ok then
            if sMeta and (sMeta.status == "review" or sMeta.uncertain) then
                runtimeLocks[key] = "uncertain_init"
            end
            return nil, sErr or "init_save_failed"
        end
        row = extRow
    else
        normalizeAccount(row, key)
        if meta and meta.persistedLock then
            local lockReason = (meta.lockReason and meta.lockReason ~= "") and meta.lockReason or "persisted_tx_lock"
            row.recoveryLock = true
            row.recoveryReason = lockReason
            runtimeLocks[key] = lockReason
            print("[WH_Currency] CRITICAL: account locked from persistent tx state (" .. tostring(lockReason) .. "): " .. tostring(key))
        elseif meta and meta.recoveredFromOlderSlot and not row.recoveryLock then
            row.recoveryLock = true
            row.recoveryReason = "ab_slot_failover"
            runtimeLocks[key] = "ab_slot_failover"
            pcall(Storage.setPersistentLock, DOMAIN, key, "ab_slot_failover")
            print("[WH_Currency] CRITICAL: account recovered from partner A/B slot and locked for audit: " .. tostring(key))
        elseif row.recoveryLock then
            runtimeLocks[key] = row.recoveryReason ~= "" and row.recoveryReason or "persisted_lock"
        end
        if not row.recoveryLock and (not row.coinsMigrated or (row.schema or 0) < 4) then
            local upgraded, upErr = upgradeSchemaToV4(key, row, playerObj)
            if not upgraded then return nil, upErr end
            row = upgraded
        end
    end
    cache[key] = row
    cache[key] = reconcileGuildShopInternal(key, cache[key])
    return cache[key], nil
end

applyPendingDirtyToDraft = function(key, draft)
    local batch = dirtyBatches[key]
    if type(batch) ~= "table" then return 0 end
    local amt = safeNonNegInt(batch.coins, MAX_COIN_BALANCE)
    if amt <= 0 then return 0 end
    local cur = safeNonNegInt(draft.balances.coins, MAX_COIN_BALANCE)
    local room = math.max(0, MAX_COIN_BALANCE - cur)
    local creditAmt = math.min(amt, room)
    if creditAmt > 0 then
        draft.balances.coins = cur + creditAmt
        appendLedger(draft, "in", "coins", creditAmt, draft.balances.coins, batch.reason or "zombie_kill", "")
    end
    return creditAmt
end

function C.getPendingCoins(playerOrKey)
    local key = playerKey(playerOrKey)
    if not key then return 0 end
    local batch = dirtyBatches[key]
    if type(batch) ~= "table" then return 0 end
    return safeNonNegInt(batch.coins, MAX_COIN_BALANCE)
end

-- Flush dirty deferred-coin balance for a single account to ModStorage atomically.
-- Confirmed balance (acc.balances.coins) only advances AFTER disk commit succeeds.
function C.flushDirty(playerOrKey)
    local key = playerKey(playerOrKey)
    if not key or not dirtyAccounts[key] then return true, nil, "ok", 0 end
    local acc = cache[key]
    if not acc then
        return false, "dirty_cache_missing", "review", 0
    end
    if runtimeLocks[key] ~= nil or acc.recoveryLock then
        return false, "account_recovery_locked", "failed", 0
    end
    local draft = deepCopy(acc)
    local ok, err, status, committedAmt = commitDraft(key, draft)
    if not ok then return false, err, status, 0 end
    return true, nil, "ok", committedAmt
end

function C.hasDirty()
    return dirtyCount > 0
end

function C.flushAllDirty()
    if dirtyCount <= 0 then return true, {} end
    local keys = {}
    for key in pairs(dirtyAccounts) do
        keys[#keys + 1] = key
    end
    local allOk = true
    local committedByKey = {}
    for i = 1, #keys do
        local k = keys[i]
        local ok, _, _, amt = C.flushDirty(k)
        if not ok then
            allOk = false
        elseif (amt or 0) > 0 then
            committedByKey[k] = amt
        end
    end
    return allOk, committedByKey
end

-- Public authoritative guild-shop reconciliation API for MewrenGuild_Backend.
function C.reconcileGuildShop(player)
    local key = playerKey(player)
    local acc, err = loadAccount(key, player)
    if not acc then return nil, err end
    if runtimeLocks[key] or acc.recoveryLock then return nil, "account_recovery_locked" end
    -- loadAccount only reconciles on a cold load. Explicit shop calls must
    -- also apply newly proved entitlements when the account is already cached.
    local reconciled, reconcileErr = reconcileGuildShopInternal(key, acc)
    if reconcileErr then return nil, reconcileErr end
    acc = reconciled
    return {
        recipePages = acc.balances.recipe_pages or 0,
        researchData = acc.balances.research_data or 0,
        guildShopGranted = {
            recipePages = acc.guildShopGranted.recipePages or 0,
            researchData = acc.guildShopGranted.researchData or 0,
        },
    }, nil
end

function C.isRecoveryLocked(playerOrKey)
    local key = playerKey(playerOrKey)
    if not key then return false end
    if runtimeLocks[key] ~= nil then return true end
    local acc, err = loadAccount(key, playerOrKey)
    if err ~= nil then return true end
    return acc ~= nil and acc.recoveryLock == true
end

-- P1-01 (R4) + P1-04 (R5): lockForRecovery NEVER overwrites dual-slot JSON with stale cache.
-- Confirmed unpersisted dirty coins are persisted with a unique batchId in sidecar currency_pending.
function C.lockForRecovery(playerOrKey, reason)
    local key = playerKey(playerOrKey)
    if not key then return false, "invalid_account" end
    local r = tostring(reason or "manual_review")
    runtimeLocks[key] = r
    if cache[key] then
        cache[key].recoveryLock = true
        cache[key].recoveryReason = r
    end
    local persisted = persistDirtyBatchToSidecar(key)
    clearDirty(key, persisted)
    local ok, err = Storage.setPersistentLock(DOMAIN, key, r)
    if not ok then
        print("[WH_Currency] WARN: runtimeLock active for " .. tostring(key) .. " (persistent .tx lock failed: " .. tostring(err) .. ")")
        return true, "runtime_locked_only"
    end
    return true, nil
end

-- ALWAYS reload authoritative data directly from disk before unlocking
-- so stale pre-fault in-memory cache can NEVER overwrite newer disk balances/receipts.
function C.clearRecoveryLock(playerOrKey)
    local key = playerKey(playerOrKey)
    if not key then return false, "invalid_account" end
    local diskRow, err = Storage.loadDualSlot(DOMAIN, key)
    if err then return false, err end
    if not diskRow then return false, "account_not_found" end
    normalizeAccount(diskRow, key)

    local diskBatches, sideErr = loadPendingDirtyBatchesDisk(key)
    if sideErr then
        return false, "pending_sidecar_read_failed:" .. tostring(sideErr)
    end

    local draft = deepCopy(diskRow)
    draft.recoveryLock = false
    draft.recoveryReason = ""

    -- P1-01 (R4): Deduplicate disk sidecar batches + in-memory batch by unique batchId,
    -- and reconcile atomically with draft.receipts[batchId] = true inside the authoritative slot!
    local mergedBatches = {}
    local hasDiskBatches = false
    for bid, amt in pairs(diskBatches) do
        mergedBatches[bid] = amt
        hasDiskBatches = true
    end
    local memBatch = dirtyBatches[key]
    if type(memBatch) == "table" and type(memBatch.id) == "string" and memBatch.id ~= "" then
        local memAmt = safeNonNegInt(memBatch.coins, MAX_COIN_BALANCE)
        if memAmt > 0 then
            -- Same batchId overwrites (never sums!), preventing double-credit on uncertain sidecar writes.
            mergedBatches[memBatch.id] = memAmt
        end
    end

    local batchIds = {}
    for bid in pairs(mergedBatches) do batchIds[#batchIds + 1] = bid end
    table.sort(batchIds)

    if draft.coinsMigrated and (draft.schema or 0) >= 4 then
        for i = 1, #batchIds do
            local bid = batchIds[i]
            local amt = mergedBatches[bid]
            if amt > 0 and draft.receipts[bid] ~= true then
                local room = math.max(0, MAX_COIN_BALANCE - safeNonNegInt(draft.balances.coins, MAX_COIN_BALANCE))
                local creditAmt = math.min(amt, room)
                if creditAmt > 0 then
                    draft.balances.coins = safeNonNegInt(draft.balances.coins, MAX_COIN_BALANCE) + creditAmt
                    appendLedger(draft, "in", "coins", creditAmt, draft.balances.coins, "pending_dirty_reconciled", bid)
                end
                -- Mark reconciled atomically in authoritative dual-slot account BEFORE committing!
                recordDirtyReceipt(draft, bid, mergedBatches)
            end
        end
        draft.pendingDirtyCoins = 0
    end

    if hasDiskBatches then
        draft.sidecarCleanupPending = true
    end
    local ok, sErr = commitDraft(key, draft, { protectedDirtyIds = mergedBatches, skipPendingFold = true, deferSidecarClear = true, allowLockedOverride = true })
    if not ok then return false, sErr end
    if hasDiskBatches then
        -- R4 P2: Clear sidecar on disk directly without a redundant second account write.
        -- On success, clear in-memory flag (persisted naturally on next commit); on failure,
        -- sidecarCleanupPending remains true and commitDraft retries safely later.
        if tryClearSidecar(key) and cache[key] then
            cache[key].sidecarCleanupPending = false
        end
    end

    local bizOk, bizErr = Storage.clearBusinessTx(key, DOMAIN)
    if not bizOk then
        runtimeLocks[key] = "biztx_clear_failed"
        cache[key].recoveryLock = true
        cache[key].recoveryReason = "biztx_clear_failed"
        return false, bizErr or "biztx_clear_failed"
    end

    runtimeLocks[key] = nil
    -- P1-02: ensure unlocked M1 schema-3 accounts complete M2 schema-4 migration immediately
    -- (and never remain in cache as un-upgraded schema 3).
    if not cache[key].coinsMigrated or (cache[key].schema or 0) < 4 then
        local playerObj = (type(playerOrKey) ~= "string") and playerOrKey or nil
        local upgraded, upErr = upgradeSchemaToV4(key, cache[key], playerObj)
        if not upgraded then
            cache[key] = nil
            return false, upErr or "schema_upgrade_failed"
        end
        cache[key] = upgraded
    end
    if type(playerOrKey) ~= "string" then pcall(C.syncClient, playerOrKey) end
    return true, nil
end

function C.getBalance(playerOrKey, rawCurrencyId)
    local cid = Meta.normalize(rawCurrencyId)
    if not cid then return 0, "invalid_currency" end
    if AUTHORITY[cid] ~= "native" then return 0, "currency_not_migrated_yet" end

    local key = playerKey(playerOrKey)
    local acc, err = loadAccount(key, playerOrKey)
    if not acc then return 0, err end
    return acc.balances[cid] or 0, nil
end

function C.getAllBalances(playerOrKey)
    local key = playerKey(playerOrKey)
    local acc, err = loadAccount(key, playerOrKey)
    if not acc then return nil, err end
    local out = {}
    for i = 1, #Meta.ORDER do
        local cid = Meta.ORDER[i]
        if AUTHORITY[cid] == "native" then
            out[cid] = acc.balances[cid] or 0
        else
            out[cid] = 0
        end
    end
    return out, nil, acc.revision
end

-- Pure in-memory read of cached authoritative balances without triggering disk I/O or migration.
-- Returns: balances (table|nil), status ("authoritative" | "pending_review" | "unloaded" | "invalid_account"), revision (number|nil)
function C.peekCachedBalances(playerOrKey)
    local key = playerKey(playerOrKey)
    if not key then return nil, "invalid_account", nil end
    local acc = cache[key]
    if runtimeLocks[key] ~= nil or (acc ~= nil and acc.recoveryLock == true) then
        return nil, "pending_review", nil
    end
    if not acc or not acc.coinsMigrated or (acc.schema or 0) < 4 then
        return nil, "unloaded", nil
    end
    local out = {}
    for i = 1, #Meta.ORDER do
        local cid = Meta.ORDER[i]
        if AUTHORITY[cid] == "native" then
            out[cid] = acc.balances[cid] or 0
        else
            out[cid] = 0
        end
    end
    return out, "authoritative", acc.revision
end

function C.lookupReceipt(playerOrKey, receiptId)
    if type(receiptId) ~= "string" or receiptId == "" then return "review" end
    local key = playerKey(playerOrKey)
    if key and runtimeLocks[key] ~= nil then return "review" end
    local acc, err = loadAccount(key, playerOrKey)
    if err or not acc or acc.recoveryLock then return "review" end
    if acc.receipts[receiptId] == true then return "done", receiptId end
    return "unpaid"
end

function C.hasReceipt(playerOrKey, receiptId)
    return C.lookupReceipt(playerOrKey, receiptId) == "done"
end

-- Unified tri-state return: ok (bool), err (string|nil), status ("ok" | "failed" | "review")
-- opts.deferredFlush=true is permitted ONLY for receipt-less high-frequency coins inflows (e.g. zombie kills).
function C.credit(playerOrKey, rawCurrencyId, amount, reason, receiptId, opts)
    local cid = Meta.normalize(rawCurrencyId)
    if not cid then return false, "invalid_currency", "failed" end
    local cap = capFor(cid)
    if not isValidAmount(amount, cap) then return false, "invalid_amount", "failed" end

    if AUTHORITY[cid] ~= "native" then return false, "currency_not_migrated_yet", "failed" end

    local key = playerKey(playerOrKey)
    if not key then return false, "invalid_account", "failed" end
    if runtimeLocks[key] ~= nil then return false, "account_recovery_locked", "failed" end

    local acc, accErr = loadAccount(key, playerOrKey)
    if not acc then return false, accErr, "failed" end
    if runtimeLocks[key] ~= nil or acc.recoveryLock then
        return false, "account_recovery_locked", "failed"
    end
    if not acc.coinsMigrated or (acc.schema or 0) < 4 then
        return false, "schema_upgrade_required", "failed"
    end

    local hasReceipt = (type(receiptId) == "string" and receiptId ~= "")
    if hasReceipt and acc.receipts[receiptId] == true then
        return true, "duplicate_receipt", "ok"
    end

    local pendingCoins = (cid == "coins") and C.getPendingCoins(key) or 0
    local prev = acc.balances[cid] or 0
    if prev + pendingCoins + amount > cap then
        return false, (cid == "coins" or cid == "mew_coins") and "balance_full" or "balance_overflow", "failed"
    end

    -- High-frequency deferred flush path (coins without receipt only):
    -- Buffer strictly in dirtyBatches[key] WITHOUT advancing confirmed acc.balances.coins
    -- until flushDirty/commitDraft persists to disk, preventing loss of confirmed assets on crash.
    if cid == "coins" and not hasReceipt and type(opts) == "table" and opts.deferredFlush == true then
        local b = dirtyBatches[key]
        if type(b) ~= "table" then
            dirtyBatchSeq = dirtyBatchSeq + 1
            b = {
                id = DIRTY_RECEIPT_PREFIX .. tostring(key) .. ":" .. tostring(acc.revision or 0) .. ":" .. tostring(nowSec()) .. ":" .. tostring(dirtyBatchSeq),
                coins = 0,
                reason = tostring(reason or "zombie_kill"),
            }
            dirtyBatches[key] = b
        end
        b.coins = math.min(MAX_COIN_BALANCE, safeNonNegInt(b.coins, MAX_COIN_BALANCE) + amount)
        markDirty(key)
        return true, nil, "pending"
    end

    local draft = deepCopy(acc)
    local preFolded = 0
    if pendingCoins > 0 then
        preFolded = applyPendingDirtyToDraft(key, draft)
    end
    draft.balances[cid] = (draft.balances[cid] or 0) + amount
    if hasReceipt then
        draft.receipts[receiptId] = true
    end
    appendLedger(draft, "in", cid, amount, draft.balances[cid], reason, receiptId)

    local okSave, saveErr, saveStatus = commitDraft(key, draft, { preFoldedCoins = preFolded })
    if not okSave then return false, saveErr, saveStatus end

    if type(playerOrKey) ~= "string" and not (type(opts) == "table" and opts.skipClientSync == true) then
        pcall(C.syncClient, playerOrKey)
    end
    return true, nil, "ok"
end

-- Unified tri-state return: ok (bool), err (string|nil), status ("ok" | "failed" | "review")
function C.debit(playerOrKey, rawCurrencyId, amount, reason, receiptId, opts)
    local cid = Meta.normalize(rawCurrencyId)
    if not cid then return false, "invalid_currency", "failed" end
    local cap = capFor(cid)
    if not isValidAmount(amount, cap) then return false, "invalid_amount", "failed" end

    if AUTHORITY[cid] ~= "native" then return false, "currency_not_migrated_yet", "failed" end

    local key = playerKey(playerOrKey)
    if not key then return false, "invalid_account", "failed" end
    if runtimeLocks[key] ~= nil then return false, "account_recovery_locked", "failed" end

    local acc, accErr = loadAccount(key, playerOrKey)
    if not acc then return false, accErr, "failed" end
    if runtimeLocks[key] ~= nil or acc.recoveryLock then
        return false, "account_recovery_locked", "failed"
    end
    if not acc.coinsMigrated or (acc.schema or 0) < 4 then
        return false, "schema_upgrade_required", "failed"
    end

    local hasReceipt = (type(receiptId) == "string" and receiptId ~= "")
    if hasReceipt and acc.receipts[receiptId] == true then
        return true, "duplicate_receipt", "ok"
    end

    local pendingCoins = (cid == "coins") and C.getPendingCoins(key) or 0
    local prev = acc.balances[cid] or 0
    if prev + pendingCoins < amount then return false, "insufficient_balance", "failed" end

    local draft = deepCopy(acc)
    local preFolded = 0
    if pendingCoins > 0 then
        preFolded = applyPendingDirtyToDraft(key, draft)
    end
    draft.balances[cid] = (draft.balances[cid] or 0) - amount
    if hasReceipt then
        draft.receipts[receiptId] = true
    end
    appendLedger(draft, "out", cid, amount, draft.balances[cid], reason, receiptId)

    local okSave, saveErr, saveStatus = commitDraft(key, draft, { preFoldedCoins = preFolded })
    if not okSave then return false, saveErr, saveStatus end

    if type(playerOrKey) ~= "string" and not (type(opts) == "table" and opts.skipClientSync == true) then
        pcall(C.syncClient, playerOrKey)
    end
    return true, nil, "ok"
end

function C.getLedger(playerOrKey, limit)
    local key = playerKey(playerOrKey)
    local acc = loadAccount(key, playerOrKey)
    if not acc then return {} end
    local count = acc.ledgerCount or 0
    local maxOut = math.min(count, math.max(1, math.floor(tonumber(limit) or MAX_LEDGER_ROWS)))
    local out = {}
    local idx = acc.ledgerHead
    for i = 1, maxOut do
        local row = acc.ledger[idx]
        if row then out[#out + 1] = row end
        idx = idx - 1
        if idx < 1 then idx = MAX_LEDGER_ROWS end
    end
    return out
end

-- Decoupled best-effort client sync: network errors MUST NEVER throw or alter server commit outcomes.
function C.syncClient(player)
    if not player or type(player) == "string" then return false end
    local okBal, balances = pcall(C.getAllBalances, player)
    if not okBal or not balances then return false end
    local payload = { balances = balances }
    if isServer and isServer() and type(sendServerCommand) == "function" then
        local okSend, errSend = pcall(sendServerCommand, player, CMD_MODULE, "Balances", payload)
        if not okSend then
            print("[WH_Currency] WARN: client sync failed (server commit unaffected): " .. tostring(errSend))
            return false
        end
        return true
    elseif WH_CurrencyClient and type(WH_CurrencyClient.receive) == "function" then
        local okRecv, errRecv = pcall(WH_CurrencyClient.receive, CMD_MODULE, "Balances", payload)
        if not okRecv then
            print("[WH_Currency] WARN: local client sync failed (server commit unaffected): " .. tostring(errRecv))
            return false
        end
        return true
    end
    return false
end

function C.evictCache(playerOrKey)
    local key = playerKey(playerOrKey)
    if not key then return false, "invalid_account", "failed" end
    if dirtyAccounts[key] then
        local ok, err, status = C.flushDirty(key)
        if not ok then
            -- P1-01: NEVER evict cache or drop dirty coins when flush fails!
            return false, err or "flush_failed", status or "failed"
        end
    end
    cache[key] = nil
    return true, nil, "ok"
end

Runtime.registerCommand(CMD_MODULE, "Sync", function(player)
    C.syncClient(player)
end, { cooldownMs = 500 })

if Events and not C._m2EventsAttached then
    C._m2EventsAttached = true
    if Events.OnPlayerDisconnect then
        Events.OnPlayerDisconnect.Add(C.evictCache)
    end
    if Events.OnSave then
        Events.OnSave.Add(C.flushAllDirty)
    end
    if Events.EveryOneMinute then
        Events.EveryOneMinute.Add(C.flushAllDirty)
    end
end

-- P0-01: Single authoritative offline currency migration entry reusing WH_Currency's
-- own dual-slot priority (canonical modstorage > legacy_modstorage > canonical market bucket)
-- and M1->M2 upgrade / guild-shop reconciliation logic.
function C.migrateOfflineAccount(keyOrPlayer, canonicalMarketBucket)
    local key = playerKey(keyOrPlayer)
    if not key then return false, "invalid_account" end
    local row, err, meta = Storage.loadDualSlot(DOMAIN, key)
    if err then
        return false, "currency_load_err:" .. key .. ":" .. tostring(err)
    end
    if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
        return false, "currency_locked:" .. key .. ":" .. tostring(meta.lockReason or "ab_slot_corrupt")
    end
    if type(row) == "table" then
        normalizeAccount(row, key)
        if row.recoveryLock then
            return false, "currency_locked:" .. key .. ":" .. tostring(row.recoveryReason or "recovery_lock")
        end
        -- Promote pre-normalization legacy_modstorage authoritative account directly to canonical flat path!
        if meta and meta.source == "legacy_modstorage" then
            local okP, pErr = Storage.saveDualSlot(DOMAIN, key, row, true)
            if not okP then
                return false, "currency_promote_err:" .. key .. ":" .. tostring(pErr)
            end
        end
        if not row.coinsMigrated or (row.schema or 0) < 4 then
            if type(canonicalMarketBucket) == "table" or tradingBank() then
                local upgraded, upErr = upgradeSchemaToV4(key, row, nil, canonicalMarketBucket)
                if not upgraded then
                    return false, "currency_upgrade_err:" .. key .. ":" .. tostring(upErr)
                end
                row = upgraded
            end
        end
        if MewrenGuildServer and type(MewrenGuildServer.currencyShopTotals) == "function" then
            local recRow, recErr = reconcileGuildShopInternal(key, row)
            if recErr == "guild_totals_regressed" then
                print("[WH_Currency][WARN] historical guild shop ledger behind authoritative currency during offline migration for "
                    .. tostring(key) .. "; preserving authoritative balances and watermark")
            elseif recErr then
                return false, "currency_guild_reconcile_err:" .. key .. ":" .. tostring(recErr)
            else
                row = recRow
            end
        end
        cache[key] = row
        return true, nil
    end
    if type(canonicalMarketBucket) ~= "table" then
        return true, nil
    end
    local extRow, extErr = extractLegacyAccount(key, nil, canonicalMarketBucket, true)
    if not extRow then
        return false, "currency_extract_err:" .. key .. ":" .. tostring(extErr)
    end
    local hasReceipts = false
    for _ in pairs(extRow.receipts or {}) do hasReceipts = true; break end
    if (extRow.balances.coins or 0) == 0
        and (extRow.balances.mew_coins or 0) == 0
        and (extRow.balances.recipe_pages or 0) == 0
        and (extRow.balances.research_data or 0) == 0
        and not hasReceipts then
        return true, nil
    end
    extRow.revision = 1
    local okS, sErr = Storage.saveDualSlot(DOMAIN, key, extRow, true)
    if not okS then
        return false, "currency_save_err:" .. key .. ":" .. tostring(sErr)
    end
    cache[key] = extRow
    return true, nil
end

function C.resetCache()
    cache = {}
    dirtyAccounts = {}
    dirtyCount = 0
    dirtyBatches = {}
    runtimeLocks = {}
end

return C
