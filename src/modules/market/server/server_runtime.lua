require "MewrenTrading/server_settings"
require "MewrenTrading/protocol"
local WH_Currency = require "Core/WH_Currency"
local WH_Storage = require "Core/WH_Storage"

if YeseMarketServer.CoreLoaded then
    return
end
YeseMarketServer.CoreLoaded = true

local C = YeseMarketServer.Const
local P = (YeseMarket and YeseMarket.Protocol) or { Module = "YeseMarket" }
local MAX_ACCOUNT_BALANCE = 2147483647
local MAX_COMMAND_NUMBER = 2147483647

YeseMarketServer.MAX_ACCOUNT_BALANCE = MAX_ACCOUNT_BALANCE
YeseMarketServer.MAX_COMMAND_NUMBER = MAX_COMMAND_NUMBER

YeseMarketServer.TransmitBatchDepth = YeseMarketServer.TransmitBatchDepth or 0
YeseMarketServer.PendingTransmitKeys = YeseMarketServer.PendingTransmitKeys or {}
YeseMarketServer.AuthoritativeBuckets = YeseMarketServer.AuthoritativeBuckets or {}
YeseMarketServer.AuthoritativePreloadDone = YeseMarketServer.AuthoritativePreloadDone == true

function YeseMarketServer.CommandArgs(args)
    if type(args) == "table" then
        return args
    end
    return {}
end

function YeseMarketServer.SafeNumber(value, fallback, minValue, maxValue)
    local number = tonumber(value)
    if number == nil or number ~= number or number == math.huge or number == -math.huge then
        number = tonumber(fallback) or 0
    end
    minValue = tonumber(minValue)
    maxValue = tonumber(maxValue)
    if minValue ~= nil and number < minValue then
        number = minValue
    end
    if maxValue ~= nil and number > maxValue then
        number = maxValue
    end
    return number
end

function YeseMarketServer.SafeInt(value, fallback, minValue, maxValue)
    local number = YeseMarketServer.SafeNumber(value, fallback, minValue, maxValue)
    number = math.floor(number)
    minValue = tonumber(minValue)
    maxValue = tonumber(maxValue)
    if minValue ~= nil and number < minValue then
        number = math.floor(minValue)
    end
    if maxValue ~= nil and number > maxValue then
        number = math.floor(maxValue)
    end
    return number
end

function YeseMarketServer.ClampCoins(value)
    return YeseMarketServer.SafeInt(value, 0, 0, MAX_ACCOUNT_BALANCE)
end

function YeseMarketServer.GetCoins(player)
    if not YeseMarketServer.IsPlayerObject(player) then
        return 0
    end
    return YeseMarketServer.ClampCoins(WH_Currency.getBalance(player, "coins") or 0)
end

function YeseMarketServer.AccountNameFromKey(playerKey)
    playerKey = YeseMarketServer.SafeTrimmedString(playerKey, 128)
    if playerKey == "" then return "" end
    local prefix = tostring(C.PLAYER_KEY_PREFIX or "YeseMarketPlayer_")
    if #playerKey > #prefix and string.sub(playerKey, 1, #prefix) == prefix then
        return string.sub(playerKey, #prefix + 1)
    end
    return playerKey
end

function YeseMarketServer.GetCoinsByKey(playerKey)
    local accName = YeseMarketServer.AccountNameFromKey(playerKey)
    if accName == "" then
        return 0
    end
    return YeseMarketServer.ClampCoins(WH_Currency.getBalance(accName, "coins") or 0)
end

function YeseMarketServer.CoinRoom(player)
    if not YeseMarketServer.IsPlayerObject(player) then
        return 0
    end
    return math.max(0, MAX_ACCOUNT_BALANCE - YeseMarketServer.GetCoins(player))
end

function YeseMarketServer.CoinRoomByKey(playerKey)
    playerKey = YeseMarketServer.SafeTrimmedString(playerKey, 128)
    if playerKey == "" then
        return 0
    end
    return math.max(0, MAX_ACCOUNT_BALANCE - YeseMarketServer.GetCoinsByKey(playerKey))
end

function YeseMarketServer.SafeString(value, maxLength)
    if value == nil then
        return ""
    end
    local text = tostring(value or "")
    maxLength = YeseMarketServer.SafeInt(maxLength, 128, 1, 4096)
    if string.len(text) > maxLength then
        text = string.sub(text, 1, maxLength)
    end
    return text
end

function YeseMarketServer.SafeTrimmedString(value, maxLength)
    return YeseMarketServer.SafeString(value, maxLength):match("^%s*(.-)%s*$") or ""
end

function YeseMarketServer.SortRowsByTextKey(rows, keyFunction)
    return YeseMarket.SortRowsByTextKey(rows, keyFunction)
end

function YeseMarketServer.IsAuthoritativeDataKey(key)
    key = tostring(key or "")
    if key == "" then
        return false
    end
    if C.PLAYER_KEY_PREFIX and string.sub(key, 1, string.len(C.PLAYER_KEY_PREFIX)) == C.PLAYER_KEY_PREFIX then
        return true
    end
    return key == C.REDEEM_CODE_KEY
            or key == C.EXCHANGE_KEY
            or key == C.MEW_LEDGER_KEY
            or (C.MEW_FLOW_PREFIX and string.sub(key, 1, #C.MEW_FLOW_PREFIX) == C.MEW_FLOW_PREFIX)
            or key == C.ECONOMY_KEY
            or key == C.STATS_KEY
            or key == C.TRADE_KEY
            or key == C.BUY_ORDER_KEY
            or key == C.VEHICLE_POOL_KEY
            or key == C.ADMIN_PRICE_OVERRIDES_KEY
            or key == C.ANIMAL_CATALOG_KEY
            or key == C.FURNITURE_CATALOG_KEY
            or key == C.MANAGED_CATALOG_KEY
            or key == C.MANAGED_STOCK_KEY
            or key == C.LOTTERY_KEY
            or key == C.AUCTION_KEY
            or key == (C.PLAYER_INDEX_KEY or "YeseMarketPlayerIndex")
end

local function modDataBucket(key)
    if not key or key == "" or not ModData or not ModData.getOrCreate then
        return {}
    end
    local ok, data = pcall(function()
        return ModData.getOrCreate(key)
    end)
    if ok and type(data) == "table" then
        return data
    end
    return {}
end

local function marketStorage()
    return require "Core/WH_Storage"
end

local function loadBucketIndex(storage)
    local idx, err = storage.loadSingle("market", "_bucket_index")
    if err then error("[YeseMarket] corrupt market/_bucket_index.json: " .. tostring(err)) end
    if type(idx) ~= "table" then return { keys = {} } end
    if type(idx.keys) ~= "table" then idx.keys = {} end
    return idx
end

local function saveBucketIndex(storage, idx)
    local ok, err = storage.saveSingle("market", "_bucket_index", idx)
    if not ok then error("[YeseMarket] failed saving market/_bucket_index.json: " .. tostring(err)) end
end


local SHARDED_COLLECTION_SPECS = {
    [C.TRADE_KEY]     = { domain = "market_listings",  prefix = "L-" },
    [C.BUY_ORDER_KEY] = { domain = "market_buyorders", prefix = "B-" },
}

YeseMarketServer.ShardedMeta = YeseMarketServer.ShardedMeta or {}
YeseMarketServer.QuarantinedShardIds = YeseMarketServer.QuarantinedShardIds or {}
YeseMarketServer.ShardPersistFailures = YeseMarketServer.ShardPersistFailures or {}

function YeseMarketServer.IsShardedDataKey(key)
    key = tostring(key or "")
    return SHARDED_COLLECTION_SPECS[key] ~= nil
end

local function shardedSpec(key)
    return SHARDED_COLLECTION_SPECS[tostring(key or "")]
end

local function shardedRecordIdString(id)
    if id == nil then return nil end
    local s = tostring(id)
    if s == "" then return nil end
    return s
end

local function copyStringSet(src)
    local out = {}
    if type(src) == "table" then
        for k, v in pairs(src) do
            if v == true then out[tostring(k)] = true end
        end
    end
    return out
end

local function getQuarantinedMap(key)
    YeseMarketServer.QuarantinedShardIds = YeseMarketServer.QuarantinedShardIds or {}
    if type(YeseMarketServer.QuarantinedShardIds[key]) ~= "table" then
        YeseMarketServer.QuarantinedShardIds[key] = {}
    end
    return YeseMarketServer.QuarantinedShardIds[key]
end

function YeseMarketServer.IsShardQuarantined(key, id)
    local idStr = shardedRecordIdString(id)
    if not idStr then return false end
    local q = YeseMarketServer.QuarantinedShardIds and YeseMarketServer.QuarantinedShardIds[tostring(key or "")]
    return type(q) == "table" and q[idStr] ~= nil
end

function YeseMarketServer.HasShardOnDisk(key, id)
    local spec = shardedSpec(key)
    local idStr = shardedRecordIdString(id)
    if not spec or not idStr then return false, nil end
    local storage = marketStorage()
    return storage.hasDualSlotOrSingle(spec.domain, spec.prefix .. idStr)
end

local function loadSingleShardRecord(storage, spec, idStr)
    local recKey = spec.prefix .. idStr
    local row, err, info = storage.loadDualSlotCanonicalReadOnly(spec.domain, recKey)
    if err then
        return nil, tostring(err), "corrupt"
    end
    if info and (info.persistedLock == true or info.recoveredFromOlderSlot == true) then
        return nil, tostring(info.lockReason or "ab_slot_damage_or_lock"), "corrupt"
    end
    -- P0-04 (R9): Enforce canonical positive integer IDs for buy orders so B-01 and B-1 can never collide.
    if spec.prefix == "B-" then
        local numId = tonumber(idStr)
        if not numId or numId < 1 or math.floor(numId) ~= numId or tostring(math.floor(numId)) ~= tostring(idStr) then
            return nil, "non_canonical_buy_order_id", "corrupt"
        end
    end
    if type(row) == "table" then
        if row._deleted == true then
            return nil, "deleted_tombstone", "deleted"
        end
        if row.id == nil or tostring(row.id) ~= tostring(idStr) then
            return nil, "record_id_mismatch", "corrupt"
        end
        return row, nil, "ok"
    end
    -- Backward-compatible read fallback for R6 single-file shards
    local sRow, sErr, sState = storage.loadSingleCanonicalReadOnly(spec.domain, recKey)
    if sState == "modstorage" and type(sRow) == "table" then
        if sRow._deleted == true then
            return nil, "deleted_tombstone", "deleted"
        end
        if sRow.id == nil or tostring(sRow.id) ~= tostring(idStr) then
            return nil, "record_id_mismatch", "corrupt"
        end
        return sRow, nil, "ok"
    elseif sState == "missing" then
        return nil, "missing_shard", "missing"
    else
        return nil, tostring(sErr or "corrupt_save"), "corrupt"
    end
end

-- P0-02 (R12): Strict unified sharded meta structural validator shared by startup & recovery.
local function validateShardedMeta(spec, metaRow)
    if type(metaRow) ~= "table" then
        return false, "meta_not_table"
    end
    local ver = metaRow.version
    if type(ver) ~= "number" or ver < 1 or math.floor(ver) ~= ver then
        return false, "invalid_meta_version"
    end
    local nid = metaRow.nextId
    if type(nid) ~= "number" or nid < 1 or math.floor(nid) ~= nid then
        return false, "invalid_meta_nextId"
    end
    if type(metaRow.ids) ~= "table" then
        return false, "invalid_meta_ids_table"
    end
    for k, v in pairs(metaRow.ids) do
        if type(k) ~= "string" or shardedRecordIdString(k) ~= k then
            return false, "invalid_meta_id_key:" .. tostring(k)
        end
        if spec and spec.prefix == "B-" then
            local numK = tonumber(k)
            if not numK or numK < 1 or math.floor(numK) ~= numK or tostring(math.floor(numK)) ~= k then
                return false, "non_canonical_buy_order_meta_key:" .. k
            end
        end
        if v ~= true then
            return false, "invalid_meta_id_value:" .. k
        end
    end
    return true, nil
end

local function loadExistingShardedBucket(storage, key)
    local spec = shardedSpec(key)
    if not spec then return nil, false end
    local metaRow, metaErr, metaInfo = storage.loadDualSlotCanonicalReadOnly(spec.domain, "meta")
    if metaErr then
        error("[YeseMarket] corrupt sharded meta " .. tostring(spec.domain) .. "/meta: " .. tostring(metaErr))
    end
    if metaInfo and (metaInfo.persistedLock or metaInfo.recoveredFromOlderSlot) then
        error("[YeseMarket] locked sharded meta " .. tostring(spec.domain) .. "/meta: " .. tostring(metaInfo.lockReason or "ab_slot_corrupt"))
    end
    if type(metaRow) ~= "table" then
        local migFlag, migErr = storage.readText(spec.domain .. "/migrated.flag")
        if migErr and migErr ~= "missing" then
            error("[YeseMarket] failed reading " .. tostring(spec.domain) .. "/migrated.flag: " .. tostring(migErr))
        end
        if migFlag and migFlag ~= "" then
            error("[YeseMarket] sharded meta missing after completed migration in " .. tostring(spec.domain) .. "; refusing silent re-migration")
        end
        return nil, false
    end
    -- P0-02 (R12): Strict unified meta validation (version, nextId, ids keys & boolean true values).
    local metaValid, metaValidErr = validateShardedMeta(spec, metaRow)
    if not metaValid then
        error("[YeseMarket] corrupt sharded meta (" .. tostring(metaValidErr) .. ") in " .. tostring(spec.domain) .. "/meta")
    end
    -- P1-02 (R10): Backfill migrated.flag for R6/R7 upgrades fail-closed so missing meta can never resurrect R4.
    local existingFlag, existingFlagErr = storage.readText(spec.domain .. "/migrated.flag")
    if existingFlagErr == "missing" or (not existingFlagErr and (not existingFlag or existingFlag == "")) then
        local okBf, bfErr = storage.writeText(spec.domain .. "/migrated.flag", "1")
        if not okBf then
            error("[YeseMarket] failed backfilling " .. tostring(spec.domain) .. "/migrated.flag: " .. tostring(bfErr))
        end
    elseif existingFlagErr then
        error("[YeseMarket] failed reading " .. tostring(spec.domain) .. "/migrated.flag: " .. tostring(existingFlagErr))
    end
    local idsMap = metaRow.ids
    local idList = {}
    for idStr, active in pairs(idsMap) do
        if active == true then
            idList[#idList + 1] = tostring(idStr)
        end
    end
    table.sort(idList, function(a, b)
        local na, nb = tonumber(a), tonumber(b)
        if na and nb and na ~= nb then return na < nb end
        return tostring(a) < tostring(b)
    end)
    local nextId = math.max(1, math.floor(tonumber(metaRow.nextId) or 1))
    local list = {}
    local quarantined = getQuarantinedMap(key)
    local qCount = 0
    for i = 1, #idList do
        local idStr = idList[i]
        local numId = tonumber(idStr)
        if numId and numId >= nextId then
            nextId = math.floor(numId) + 1
        end
        local rec, recErr, recState = loadSingleShardRecord(storage, spec, idStr)
        if recState == "ok" and type(rec) == "table" then
            list[#list + 1] = rec
            local recNumId = tonumber(rec.id)
            if recNumId and recNumId >= nextId then
                nextId = math.floor(recNumId) + 1
            end
        else
            -- P0-04: Quarantine unreadable/missing/corrupt records referenced by meta; NEVER auto-delete!
            quarantined[idStr] = tostring(recErr or recState or "unreadable")
            qCount = qCount + 1
            print(string.format("[YeseMarket][CRITICAL] quarantined sharded record %s/%s%s (state=%s err=%s); original file & meta entry preserved",
                spec.domain, spec.prefix, idStr, tostring(recState), tostring(recErr)))
        end
    end
    metaRow.version = tonumber(metaRow.version) or 1
    metaRow.nextId = nextId
    metaRow.ids = idsMap
    YeseMarketServer.ShardedMeta[key] = metaRow
    local bucket = {
        nextId = nextId,
        list = list,
        version = YeseMarket.Version or 1,
    }
    print(string.format("[YeseMarket] Loaded sharded %s from %s/: records=%d quarantined=%d nextId=%d",
        tostring(key), spec.domain, #list, qCount, nextId))
    return bucket, true
end

local function compactSparseList(list)
    local out = {}
    if type(list) ~= "table" then return out end
    local maxIdx = 0
    for k, _ in pairs(list) do
        if type(k) == "number" and k >= 1 and math.floor(k) == k and k > maxIdx then
            maxIdx = k
        end
    end
    for i = 1, maxIdx do
        if list[i] ~= nil then
            out[#out + 1] = list[i]
        end
    end
    return out
end

local function deepBusinessEqual(a, b, depth)
    if a == b then return true end
    local ta, tb = type(a), type(b)
    if ta ~= tb then return false end
    if ta ~= "table" then return false end
    depth = (depth or 0) + 1
    if depth > 32 then return false end
    for k, va in pairs(a) do
        if not deepBusinessEqual(va, b[k], depth) then
            return false
        end
    end
    for k, vb in pairs(b) do
        if a[k] == nil and vb ~= nil then
            return false
        end
    end
    return true
end

-- P0-01 + P1-01 (R11): Deterministic recursive business-state equality for migration re-entry.
-- Compares ALL business fields (auditLocked, sold, cancelled, expired, expiresAt, completed,
-- refundPending, refunded, forfeited, snapshots, etc.), excluding only storage-layer _seq.
local function shardedRecordMatchesForMigration(key, rec, exRow)
    if type(rec) ~= "table" or type(exRow) ~= "table" then return false end
    if key ~= C.TRADE_KEY and key ~= C.BUY_ORDER_KEY then return false end
    if tostring(rec.id or "") ~= tostring(exRow.id or "") then return false end
    for k, va in pairs(rec) do
        if k ~= "_seq" and k ~= "_key" and k ~= "id" then
            if not deepBusinessEqual(va, exRow[k], 0) then
                return false
            end
        end
    end
    for k, vb in pairs(exRow) do
        if k ~= "_seq" and k ~= "_key" and k ~= "id" then
            if rec[k] == nil and vb ~= nil then
                return false
            end
        end
    end
    return true
end

local function migrateBucketToSharded(storage, key, bucket)
    local spec = shardedSpec(key)
    if not spec then return bucket end
    if type(bucket) ~= "table" then
        bucket = { nextId = 1, list = {} }
    end
    local rawRows = compactSparseList(bucket.list)
    local nowMs = type(getTimestampMs) == "function" and getTimestampMs or nil
    local tStart = nowMs and nowMs() or 0
    local nextId = math.max(1, math.floor(tonumber(bucket.nextId) or 1))
    -- First pass: compute upper bound nextId so duplicate/missing IDs never collide with existing ones.
    for i = 1, #rawRows do
        local rec = rawRows[i]
        if type(rec) == "table" then
            local numId = tonumber(rec.id)
            if numId and numId >= nextId then
                nextId = math.floor(numId) + 1
            end
        end
    end
    local idsMap = {}
    local cleanList = {}
    local written = 0
    for i = 1, #rawRows do
        local rec = rawRows[i]
        if type(rec) == "table" then
            local idStr = shardedRecordIdString(rec.id)
            if not idStr then
                error("[YeseMarket] migration refused: record missing valid ID in legacy bucket " .. tostring(key))
            end
            if idsMap[idStr] == true then
                -- P0-04 (R10): Never silently renumber duplicate IDs (would sever settlement proof mapping).
                error("[YeseMarket] migration refused: duplicate record ID " .. idStr .. " in legacy bucket " .. tostring(key))
            end
            local hasExisting, exErr = storage.hasDualSlotOrSingle(spec.domain, spec.prefix .. idStr)
            if exErr then
                error("[YeseMarket] failed probing existing shard during migration " .. spec.domain .. "/" .. spec.prefix .. idStr .. ": " .. tostring(exErr))
            end
            if hasExisting then
                -- P0-01 (R10): True idempotent re-entry requires full business-content match (owner, item, qty, price, snapshots/escrow).
                local exRow, exLoadErr, exState = loadSingleShardRecord(storage, spec, idStr)
                if exState == "ok" and shardedRecordMatchesForMigration(key, rec, exRow) then
                    idsMap[idStr] = true
                    cleanList[#cleanList + 1] = exRow
                else
                    error("[YeseMarket] migration refused: existing shard content mismatch or corrupt for " .. spec.domain .. "/" .. spec.prefix .. idStr .. ": " .. tostring(exLoadErr or "content_mismatch"))
                end
            else
                rec._seq = nil
                local okRec, recErr = storage.saveDualSlot(spec.domain, spec.prefix .. idStr, rec, true)
                if not okRec then
                    error("[YeseMarket] failed migrating sharded record " .. spec.domain .. "/" .. spec.prefix .. idStr .. ": " .. tostring(recErr))
                end
                idsMap[idStr] = true
                cleanList[#cleanList + 1] = rec
                written = written + 1
            end
        end
    end
    bucket.list = cleanList
    bucket.nextId = nextId
    local metaRow = {
        version = 1,
        nextId = nextId,
        ids = idsMap,
    }
    local okMeta, metaErr = storage.saveDualSlot(spec.domain, "meta", metaRow, true)
    if not okMeta then
        error("[YeseMarket] failed saving sharded meta " .. spec.domain .. "/meta: " .. tostring(metaErr))
    end
    local okFlag, flagErr = storage.writeText(spec.domain .. "/migrated.flag", "1")
    if not okFlag then
        error("[YeseMarket] failed writing " .. spec.domain .. "/migrated.flag: " .. tostring(flagErr))
    end
    YeseMarketServer.ShardedMeta[key] = metaRow
    local elapsedMs = nowMs and math.max(0, nowMs() - tStart) or 0
    print(string.format("[YeseMarket] Migrated %s -> %s/ (records=%d nextId=%d ms=%d)",
        tostring(key), spec.domain, written, nextId, elapsedMs))
    return bucket
end

local function ensureShardedMeta(storage, key, bucket)
    local meta = YeseMarketServer.ShardedMeta[key]
    if type(meta) ~= "table" then
        meta = {
            version = 1,
            nextId = math.max(1, math.floor(tonumber(bucket and bucket.nextId) or 1)),
            ids = {},
        }
        if type(bucket) == "table" and type(bucket.list) == "table" then
            for _, rec in ipairs(bucket.list) do
                if type(rec) == "table" then
                    local idStr = shardedRecordIdString(rec.id)
                    if idStr then meta.ids[idStr] = true end
                end
            end
        end
        YeseMarketServer.ShardedMeta[key] = meta
    end
    if type(meta.ids) ~= "table" then meta.ids = {} end
    return meta
end

-- P0-02: Commit a draft copy of meta to disk BEFORE mutating in-memory authoritative ShardedMeta.
local function commitShardedMetaDraft(storage, spec, key, baseMeta, nextIdsMap, nextId)
    local draftMeta = {
        version = tonumber(baseMeta.version) or 1,
        nextId = math.max(1, math.floor(tonumber(nextId) or 1)),
        ids = nextIdsMap,
        _seq = tonumber(baseMeta._seq) or 0,
    }
    local initBoth = (draftMeta._seq == 0)
    local ok, err, metaRes = storage.saveDualSlot(spec.domain, "meta", draftMeta, initBoth)
    if not ok then
        YeseMarketServer.RecordPersistFailure(key .. ":meta", err or "sharded_meta_save_failed")
        print(string.format("[YeseMarket] CRITICAL: commitShardedMetaDraft failed for %s/meta: %s", spec.domain, tostring(err)))
        return false, err or "sharded_meta_save_failed", metaRes
    end
    YeseMarketServer.ShardedMeta[key] = draftMeta
    YeseMarketServer.ClearPersistFailure(key .. ":meta")
    return true, nil, metaRes
end

function YeseMarketServer.SaveShardedRecord(key, record, bucket)
    if isClient and isClient() then return true, nil end
    local spec = shardedSpec(key)
    if not spec or type(record) ~= "table" then return true, nil end
    local idStr = shardedRecordIdString(record.id)
    if not idStr then return false, "missing_record_id" end
    if YeseMarketServer.IsShardQuarantined and YeseMarketServer.IsShardQuarantined(key, idStr) then
        return false, "shard_quarantined", { status = "failed", uncertain = false }
    end
    local storage = marketStorage()
    local initBoth = (tonumber(record._seq) or 0) == 0
    local okRec, recErr, recMeta = storage.saveDualSlot(spec.domain, spec.prefix .. idStr, record, initBoth)
    local recFailKey = key .. ":" .. idStr
    if not okRec then
        YeseMarketServer.ShardPersistFailures = YeseMarketServer.ShardPersistFailures or {}
        YeseMarketServer.ShardPersistFailures[recFailKey] = tostring(recErr or "sharded_record_save_failed")
        print(string.format("[YeseMarket] CRITICAL: SaveShardedRecord failed for %s/%s%s: %s",
            spec.domain, spec.prefix, idStr, tostring(recErr)))
        return false, recErr or "sharded_record_save_failed", recMeta or { status = "failed", uncertain = false }
    end
    if YeseMarketServer.ShardPersistFailures then
        YeseMarketServer.ShardPersistFailures[recFailKey] = nil
    end
    local meta = ensureShardedMeta(storage, key, bucket)
    local desiredNextId = math.max(
        tonumber(meta.nextId) or 1,
        math.floor(tonumber(bucket and bucket.nextId) or 1),
        (tonumber(idStr) and (math.floor(tonumber(idStr)) + 1) or 1)
    )
    local metaChanged = (meta.ids[idStr] ~= true) or (desiredNextId ~= tonumber(meta.nextId))
    if metaChanged then
        local nextIds = copyStringSet(meta.ids)
        nextIds[idStr] = true
        local okMeta, metaErr = commitShardedMetaDraft(storage, spec, key, meta, nextIds, desiredNextId)
        if not okMeta then
            -- P0-02 (R9): Shard file already persisted on disk; meta failure is a partial commit, NEVER deterministic clean failure.
            return false, metaErr, { status = "review", uncertain = true, shardPersisted = true }
        end
    end
    return true, nil, recMeta
end

function YeseMarketServer.RemoveShardedRecordsBatch(key, ids, bucket)
    if isClient and isClient() then return true, nil end
    local spec = shardedSpec(key)
    if not spec or type(ids) ~= "table" or #ids == 0 then return true, nil end
    local storage = marketStorage()
    local meta = ensureShardedMeta(storage, key, bucket)
    local nextIds = copyStringSet(meta.ids)
    local toDelete = {}
    local metaChanged = false
    for i = 1, #ids do
        local idStr = shardedRecordIdString(ids[i])
        if idStr then
            if YeseMarketServer.IsShardQuarantined and YeseMarketServer.IsShardQuarantined(key, idStr) then
                return false, "shard_quarantined", { status = "failed", uncertain = false }
            end
            toDelete[#toDelete + 1] = idStr
            if nextIds[idStr] ~= nil then
                nextIds[idStr] = nil
                metaChanged = true
            end
        end
    end
    local desiredNextId = math.max(tonumber(meta.nextId) or 1, math.floor(tonumber(bucket and bucket.nextId) or 1))
    if desiredNextId ~= tonumber(meta.nextId) then
        metaChanged = true
    end
    if metaChanged then
        local okMeta, metaErr, metaRes = commitShardedMetaDraft(storage, spec, key, meta, nextIds, desiredNextId)
        if not okMeta then return false, metaErr, metaRes end
    end
    for i = 1, #toDelete do
        local okDel, delErr = storage.deleteDualSlotOrSingle(spec.domain, spec.prefix .. toDelete[i])
        if not okDel then
            print(string.format("[YeseMarket][WARN] deleteDualSlotOrSingle failed for %s/%s%s (meta already committed): %s",
                spec.domain, spec.prefix, toDelete[i], tostring(delErr)))
        end
    end
    return true, nil
end

function YeseMarketServer.RemoveShardedRecord(key, id, bucket)
    local idStr = shardedRecordIdString(id)
    if not idStr then return true, nil end
    return YeseMarketServer.RemoveShardedRecordsBatch(key, { idStr }, bucket)
end

function YeseMarketServer.SyncShardedMeta(key, bucket)
    if isClient and isClient() then return true, nil end
    local spec = shardedSpec(key)
    if not spec or type(bucket) ~= "table" then return true, nil end
    local storage = marketStorage()
    local meta = ensureShardedMeta(storage, key, bucket)
    local quarantined = getQuarantinedMap(key)
    local liveIds = {}
    local nextId = math.max(tonumber(meta.nextId) or 1, math.floor(tonumber(bucket.nextId) or 1))
    for _, rec in ipairs(type(bucket.list) == "table" and bucket.list or {}) do
        if type(rec) == "table" then
            local idStr = shardedRecordIdString(rec.id)
            if idStr then
                liveIds[idStr] = true
                local numId = tonumber(idStr)
                if numId and numId >= nextId then nextId = math.floor(numId) + 1 end
            end
        end
    end
    -- P0-04: Always preserve quarantined shard IDs in meta and NEVER delete their files!
    for qId, _ in pairs(quarantined) do
        liveIds[qId] = true
        local numId = tonumber(qId)
        if numId and numId >= nextId then nextId = math.floor(numId) + 1 end
    end
    local removedIds = {}
    local metaChanged = (nextId ~= tonumber(meta.nextId))
    for oldId, _ in pairs(meta.ids) do
        if not liveIds[oldId] then
            removedIds[#removedIds + 1] = oldId
            metaChanged = true
        end
    end
    for newId, _ in pairs(liveIds) do
        if meta.ids[newId] ~= true then
            metaChanged = true
        end
    end
    if not metaChanged then return true, nil end
    local okMeta, metaErr = commitShardedMetaDraft(storage, spec, key, meta, liveIds, nextId)
    if not okMeta then return false, metaErr end
    for i = 1, #removedIds do
        local okDel, delErr = storage.deleteDualSlotOrSingle(spec.domain, spec.prefix .. removedIds[i])
        if not okDel then
            print(string.format("[YeseMarket][WARN] SyncShardedMeta deleteDualSlotOrSingle failed for %s/%s%s (meta already committed): %s",
                spec.domain, spec.prefix, removedIds[i], tostring(delErr)))
        end
    end
    return true, nil
end

-- P1-01 (R10): Independent meta failure recovery entry.
-- Verifies disk meta health first (refuses to overwrite corrupt/locked A/B meta);
-- only when disk meta is healthy/unlocked does it reconcile and clear PersistFailure.
function YeseMarketServer.RecoverFailedShardedMeta()
    if isClient and isClient() then return true, nil end
    local failures = YeseMarketServer.PersistFailures
    if type(failures) ~= "table" then return true, nil end
    local storage = marketStorage()
    local allOk = true
    local firstErr = nil
    local keys = { C.TRADE_KEY, C.BUY_ORDER_KEY }
    for i = 1, #keys do
        local key = keys[i]
        local failKey = key .. ":meta"
        if failures[failKey] ~= nil then
            local spec = shardedSpec(key)
            local metaRow, metaErr, metaInfo = storage.loadDualSlotCanonicalReadOnly(spec.domain, "meta")
            local refuseReason = nil
            if metaErr or (metaInfo and (metaInfo.persistedLock == true or metaInfo.recoveredFromOlderSlot == true)) then
                refuseReason = tostring(metaErr or (metaInfo and metaInfo.lockReason) or "sharded_meta_locked")
            elseif type(metaRow) ~= "table" then
                -- P1-02 (R11): Enforce same fail-closed standard as loadExistingShardedBucket:
                -- if migrated.flag exists (or cannot be read), NEVER silently rebuild missing meta!
                local migFlag, migErr = storage.readText(spec.domain .. "/migrated.flag")
                if migErr and migErr ~= "missing" then
                    refuseReason = "migrated_flag_read_error:" .. tostring(migErr)
                elseif migFlag and migFlag ~= "" then
                    refuseReason = "sharded_meta_missing_after_migration"
                end
            else
                -- P0-02 (R12): Enforce identical strict meta structure check as startup.
                local metaValid, metaValidErr = validateShardedMeta(spec, metaRow)
                if not metaValid then
                    refuseReason = "corrupt_sharded_meta_structure:" .. tostring(metaValidErr)
                end
            end
            if refuseReason then
                allOk = false
                firstErr = firstErr or refuseReason
                print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta refused for %s/meta: %s",
                    spec.domain, tostring(refuseReason)))
            else
                local bucket = YeseMarketServer.AuthoritativeBuckets and YeseMarketServer.AuthoritativeBuckets[key]
                local baseMeta = ensureShardedMeta(storage, key, bucket)
                if type(metaRow) == "table" and tonumber(metaRow._seq) and tonumber(metaRow._seq) > (tonumber(baseMeta._seq) or 0) then
                    baseMeta._seq = tonumber(metaRow._seq)
                end
                local nextIds = {}
                local nextId = math.max(
                    tonumber(baseMeta.nextId) or 1,
                    type(metaRow) == "table" and (tonumber(metaRow.nextId) or 1) or 1,
                    type(bucket) == "table" and math.floor(tonumber(bucket.nextId) or 1) or 1
                )
                local inMemoryIds = {}
                if type(bucket) == "table" and type(bucket.list) == "table" then
                    for _, rec in ipairs(bucket.list) do
                        local idStr = type(rec) == "table" and shardedRecordIdString(rec.id) or nil
                        if idStr then
                            nextIds[idStr] = true
                            inMemoryIds[idStr] = true
                            local n = tonumber(idStr)
                            if n and n >= nextId then nextId = math.floor(n) + 1 end
                        end
                    end
                end
                local quarantined = getQuarantinedMap(key)
                for qId, _ in pairs(quarantined) do
                    nextIds[qId] = true
                    local n = tonumber(qId)
                    if n and n >= nextId then nextId = math.floor(n) + 1 end
                end
                -- P0-02 (R12) + P1-02 (R13): Reconcile against authoritative disk metaRow.ids AND
                -- verify shard availability/integrity even for records still present in memory.
                -- Low-frequency recovery-only path (never executed on normal trade hot path).
                local probeFailed = false
                local checkedIds = {}
                if type(metaRow) == "table" and type(metaRow.ids) == "table" then
                    for diskId, active in pairs(metaRow.ids) do
                        if active == true then
                            local dId = tostring(diskId)
                            checkedIds[dId] = true
                            if not inMemoryIds[dId] then
                                local hasDisk, pErr = storage.hasDualSlotOrSingle(spec.domain, spec.prefix .. dId)
                                if pErr then
                                    probeFailed = true
                                    allOk = false
                                    firstErr = firstErr or tostring(pErr)
                                    print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta shard probe failed for %s/%s%s: %s",
                                        spec.domain, spec.prefix, dId, tostring(pErr)))
                                    break
                                else
                                    nextIds[dId] = true
                                    quarantined[dId] = hasDisk and "recovered_disk_only_shard" or "recovered_missing_disk_shard"
                                    local n = tonumber(dId)
                                    if n and n >= nextId then nextId = math.floor(n) + 1 end
                                    print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta quarantined disputed shard %s/%s%s (hasDisk=%s)",
                                        spec.domain, spec.prefix, dId, tostring(hasDisk)))
                                end
                            elseif not quarantined[dId] then
                                local _, recErr, recState = loadSingleShardRecord(storage, spec, dId)
                                if recErr == "storage_io_error" then
                                    probeFailed = true
                                    allOk = false
                                    firstErr = firstErr or tostring(recErr)
                                    print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta shard read IO error for %s/%s%s: %s",
                                        spec.domain, spec.prefix, dId, tostring(recErr)))
                                    break
                                elseif recState ~= "ok" then
                                    nextIds[dId] = true
                                    quarantined[dId] = "recovered_in_memory_" .. tostring(recState or "corrupt")
                                    print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta quarantined in-memory shard with %s disk state: %s/%s%s (%s)",
                                        tostring(recState), spec.domain, spec.prefix, dId, tostring(recErr)))
                                end
                            end
                        end
                    end
                end
                if not probeFailed then
                    for memId, _ in pairs(inMemoryIds) do
                        if not checkedIds[memId] and not quarantined[memId] then
                            local _, recErr, recState = loadSingleShardRecord(storage, spec, memId)
                            if recErr == "storage_io_error" then
                                probeFailed = true
                                allOk = false
                                firstErr = firstErr or tostring(recErr)
                                print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta shard read IO error for %s/%s%s: %s",
                                    spec.domain, spec.prefix, memId, tostring(recErr)))
                                break
                            elseif recState ~= "ok" then
                                nextIds[memId] = true
                                quarantined[memId] = "recovered_in_memory_" .. tostring(recState or "corrupt")
                                print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta quarantined in-memory shard with %s disk state: %s/%s%s (%s)",
                                    tostring(recState), spec.domain, spec.prefix, memId, tostring(recErr)))
                            end
                        end
                    end
                end
                -- P0 + P1 (R14): Before removing ANY quarantined record from active bucket.list
                -- (covering the COMPLETE quarantined map, not just newly quarantined IDs),
                -- durably persist the complete in-memory record snapshot(s) to an independent
                -- quarantine evidence record in "backup" without touching original shards.
                local function deepExactSnapEqual(a, b, depth)
                    if a == b then return true end
                    local ta, tb = type(a), type(b)
                    if ta ~= tb or ta ~= "table" then return false end
                    depth = (depth or 0) + 1
                    if depth > 32 then return false end
                    for k, va in pairs(a) do
                        if not deepExactSnapEqual(va, b[k], depth) then return false end
                    end
                    for k, vb in pairs(b) do
                        if a[k] == nil and vb ~= nil then return false end
                    end
                    return true
                end
                local function quarantineEvidenceMatches(exRow, expectedDraft)
                    if type(exRow) ~= "table" or type(expectedDraft) ~= "table" then return false end
                    for k, ve in pairs(expectedDraft) do
                        if not deepExactSnapEqual(exRow[k], ve, 0) then return false end
                    end
                    for k, vx in pairs(exRow) do
                        if k ~= "_seq" and k ~= "_key" then
                            if expectedDraft[k] == nil and vx ~= nil then return false end
                        end
                    end
                    return true
                end
                local pendingCleanList = nil
                if not probeFailed and type(bucket) == "table" and type(bucket.list) == "table" then
                    local quarantinedRecsById = {}
                    local quarantinedIdOrder = {}
                    local cleanList = {}
                    for _, rec in ipairs(bucket.list) do
                        local idStr = type(rec) == "table" and shardedRecordIdString(rec.id) or nil
                        if idStr and quarantined[idStr] ~= nil then
                            if not quarantinedRecsById[idStr] then
                                quarantinedRecsById[idStr] = {}
                                quarantinedIdOrder[#quarantinedIdOrder + 1] = idStr
                            end
                            local qList = quarantinedRecsById[idStr]
                            qList[#qList + 1] = rec
                        else
                            cleanList[#cleanList + 1] = rec
                        end
                    end
                    if #quarantinedIdOrder > 0 then
                        for i = 1, #quarantinedIdOrder do
                            local qId = quarantinedIdOrder[i]
                            local qRecs = quarantinedRecsById[qId]
                            local qKey = "qsnap-" .. spec.prefix .. qId
                            local evidenceDraft = {
                                version = 1,
                                bucketKey = key,
                                domain = spec.domain,
                                prefix = spec.prefix,
                                id = qId,
                                reason = tostring(quarantined[qId]),
                                record = qRecs[1],
                                records = qRecs,
                            }
                            local exQ, exQErr, exQInfo = storage.loadDualSlotCanonicalReadOnly("backup", qKey)
                            if exQErr or (exQInfo and (exQInfo.persistedLock or exQInfo.recoveredFromOlderSlot)) then
                                probeFailed = true
                                allOk = false
                                firstErr = firstErr or tostring(exQErr or "quarantine_evidence_read_failed")
                                print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta quarantine evidence unreadable for backup/%s (%s); keeping in-memory record & lock",
                                    qKey, tostring(firstErr)))
                                break
                            elseif exQ == nil then
                                local okEv, evErr = storage.saveDualSlot("backup", qKey, evidenceDraft, true)
                                if not okEv then
                                    probeFailed = true
                                    allOk = false
                                    firstErr = firstErr or tostring(evErr or "quarantine_evidence_save_failed")
                                    print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta failed persisting quarantine snapshot backup/%s (%s); keeping in-memory record & lock",
                                        qKey, tostring(firstErr)))
                                    break
                                end
                            elseif not quarantineEvidenceMatches(exQ, evidenceDraft) then
                                probeFailed = true
                                allOk = false
                                firstErr = firstErr or "quarantine_evidence_conflict"
                                print(string.format("[YeseMarket][CRITICAL] RecoverFailedShardedMeta quarantine evidence conflict for backup/%s; refusing overwrite & keeping in-memory record & lock",
                                    qKey))
                                break
                            end
                        end
                        if not probeFailed then
                            pendingCleanList = cleanList
                        end
                    end
                end
                if not probeFailed then
                    local okCommit, cErr = commitShardedMetaDraft(storage, spec, key, baseMeta, nextIds, nextId)
                    if not okCommit then
                        allOk = false
                        firstErr = firstErr or tostring(cErr or "sharded_meta_recover_failed")
                    else
                        if pendingCleanList ~= nil and type(bucket) == "table" then
                            bucket.list = pendingCleanList
                        end
                        print(string.format("[YeseMarket] RecoverFailedShardedMeta succeeded for %s/meta (nextId=%d)", spec.domain, nextId))
                    end
                end
            end
        end
    end
    return allOk, firstErr
end

function YeseMarketServer.SaveListingRecord(listing, trades)
    return YeseMarketServer.SaveShardedRecord(C.TRADE_KEY, listing, trades)
end

function YeseMarketServer.RemoveListingRecord(id, trades)
    return YeseMarketServer.RemoveShardedRecord(C.TRADE_KEY, id, trades)
end

function YeseMarketServer.RemoveListingRecordsBatch(ids, trades)
    return YeseMarketServer.RemoveShardedRecordsBatch(C.TRADE_KEY, ids, trades)
end

function YeseMarketServer.SaveBuyOrderRecord(order, orders)
    return YeseMarketServer.SaveShardedRecord(C.BUY_ORDER_KEY, order, orders)
end

function YeseMarketServer.RemoveBuyOrderRecord(id, orders)
    return YeseMarketServer.RemoveShardedRecord(C.BUY_ORDER_KEY, id, orders)
end

function YeseMarketServer.RemoveBuyOrderRecordsBatch(ids, orders)
    return YeseMarketServer.RemoveShardedRecordsBatch(C.BUY_ORDER_KEY, ids, orders)
end

function YeseMarketServer.ResetAuthoritativeCache()
    YeseMarketServer.AuthoritativeBuckets = {}
    YeseMarketServer.AuthoritativeBucketIndex = nil
    YeseMarketServer.AuthoritativePreloadDone = false
    YeseMarketServer.ShardedMeta = {}
    YeseMarketServer.QuarantinedShardIds = {}
end

function YeseMarketServer.PreloadAuthoritativeBuckets()
    if isClient and isClient() then return end
    if YeseMarketServer.AuthoritativePreloadDone then return end
    local storage = marketStorage()
    local idx = loadBucketIndex(storage)
    local buckets = {}
    local idxDirty = false

    -- 0. Load per-record sharded collections first (skips monolithic load once migrated)
    local shardedLoaded = {}
    for sKey, _ in pairs(SHARDED_COLLECTION_SPECS) do
        local sBucket, found = loadExistingShardedBucket(storage, sKey)
        if found and type(sBucket) == "table" then
            buckets[sKey] = sBucket
            shardedLoaded[sKey] = true
        end
    end

    -- 1. Load all remaining authoritative buckets persisted in flat ModStorage market/ (A/B dual-slot)
    for key, active in pairs(idx.keys) do
        if active == true and YeseMarketServer.IsAuthoritativeDataKey(key) and buckets[key] == nil then
            local data, err, meta = storage.loadDualSlot("market", key)
            if err then error("[YeseMarket] corrupt ModStorage bucket " .. tostring(key) .. ": " .. tostring(err)) end
            if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
                error("[YeseMarket] locked ModStorage bucket " .. tostring(key) .. ": " .. tostring(meta.lockReason or "ab_slot_corrupt"))
            end
            if type(data) == "table" then
                buckets[key] = data
            end
        end
    end

    -- 2. P0-04: Preserve baseline legacy authority precedence:
    --    YeseMarketPrivateStorage (when present) takes precedence over legacy GlobalModData.
    if type(ModData) == "table" and type(ModData.exists) == "function" then
        local okPrivEx, hasPriv = pcall(ModData.exists, "YeseMarketPrivateStorage")
        if not okPrivEx then
            error("[YeseMarket] failed checking YeseMarketPrivateStorage marker")
        end
        if hasPriv == true then
            require "MewrenTrading/private_store"
            local restored = YeseMarketServer.PrivateMigrationBuckets
            if restored == nil then
                restored = YeseMarketServer.PrivateStore.Load()
                if type(restored) ~= "table" then error("[YeseMarket] private migration data unavailable") end
                YeseMarketServer.PrivateMigrationBuckets = restored
            end
            for key, data in pairs(restored) do
                if not YeseMarketServer.IsAuthoritativeDataKey(key) or type(data) ~= "table" then
                    error("[YeseMarket] invalid private migration bucket: " .. tostring(key))
                end
                if buckets[key] == nil then
                    -- P0-05: Check canonical A/B dual-slot FIRST even if _bucket_index missed this key.
                    local abRow, abErr, abMeta = storage.loadDualSlot("market", key)
                    if abErr then error("[YeseMarket] corrupt ModStorage bucket " .. tostring(key) .. ": " .. tostring(abErr)) end
                    if abMeta and (abMeta.persistedLock or abMeta.recoveredFromOlderSlot) then
                        error("[YeseMarket] locked ModStorage bucket " .. tostring(key) .. ": " .. tostring(abMeta.lockReason or "ab_slot_corrupt"))
                    end
                    if type(abRow) == "table" and abMeta and abMeta.source == "modstorage" then
                        buckets[key] = abRow
                        idx.keys[key] = true
                        idxDirty = true
                    else
                        buckets[key] = data
                        idx.keys[key] = true
                        idxDirty = true
                        local okS, sErr = storage.saveDualSlot("market", key, data, true)
                        if not okS then error("[YeseMarket] failed migrating private bucket " .. tostring(key) .. ": " .. tostring(sErr)) end
                    end
                end
            end
            YeseMarketServer.PrivateMigrationBuckets = nil
        end
    end

    -- 3. One-time read-only extraction of remaining unmigrated authoritative buckets from GlobalModData
    --    P0-04: Always check canonical A/B dual-slot FIRST even if _bucket_index missed this key.
    if type(ModData) == "table" and type(ModData.getTableNames) == "function" and type(ModData.get) == "function" then
        local okNames, names = pcall(ModData.getTableNames)
        if not okNames then
            error("[YeseMarket] failed enumerating GlobalModData table names")
        end
        if names and type(names.size) == "function" then
            for i = 0, names:size() - 1 do
                local key = names:get(i)
                if YeseMarketServer.IsAuthoritativeDataKey(key) and buckets[key] == nil then
                    local abRow, abErr, abMeta = storage.loadDualSlot("market", key)
                    if abErr then error("[YeseMarket] corrupt ModStorage bucket " .. tostring(key) .. ": " .. tostring(abErr)) end
                    if abMeta and (abMeta.persistedLock or abMeta.recoveredFromOlderSlot) then
                        error("[YeseMarket] locked ModStorage bucket " .. tostring(key) .. ": " .. tostring(abMeta.lockReason or "ab_slot_corrupt"))
                    end
                    if type(abRow) == "table" then
                        buckets[key] = abRow
                        idx.keys[key] = true
                        idxDirty = true
                    else
                        local loaded, srcTag, err = storage.loadDomainTable("market", key, key, nil)
                        if err then error("[YeseMarket] failed loading bucket " .. tostring(key) .. ": " .. tostring(err)) end
                        if type(loaded) == "table" then
                            buckets[key] = loaded
                            idx.keys[key] = true
                            idxDirty = true
                            if srcTag == "legacy_gmd" or srcTag == "modstorage" then
                                local okS, sErr = storage.saveDualSlot("market", key, loaded, true)
                                if not okS then error("[YeseMarket] failed migrating bucket " .. tostring(key) .. ": " .. tostring(sErr)) end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 4. One-time automatic migration of monolithic trades/buy-orders into per-record shards.
    -- P0-05: Even if _bucket_index omitted sKey, explicitly probe canonical market/<sKey> BEFORE creating empty!
    for sKey, _ in pairs(SHARDED_COLLECTION_SPECS) do
        if not shardedLoaded[sKey] then
            if buckets[sKey] == nil then
                local abRow, abErr, abMeta = storage.loadDualSlot("market", sKey)
                if abErr then
                    error("[YeseMarket] corrupt monolithic bucket before sharded migration " .. tostring(sKey) .. ": " .. tostring(abErr))
                end
                if abMeta and (abMeta.persistedLock or abMeta.recoveredFromOlderSlot) then
                    error("[YeseMarket] locked monolithic bucket before sharded migration " .. tostring(sKey) .. ": " .. tostring(abMeta.lockReason or "ab_slot_corrupt"))
                end
                if type(abRow) == "table" then
                    buckets[sKey] = abRow
                else
                    local sRow, sErr, sState = storage.loadSingleCanonicalReadOnly("market", sKey)
                    if sState == "error" then
                        error("[YeseMarket] corrupt single monolithic bucket before sharded migration " .. tostring(sKey) .. ": " .. tostring(sErr))
                    elseif sState == "modstorage" and type(sRow) == "table" then
                        buckets[sKey] = sRow
                    end
                end
            end
            buckets[sKey] = migrateBucketToSharded(storage, sKey, buckets[sKey])
        end
    end

    if idxDirty then saveBucketIndex(storage, idx) end
    YeseMarketServer.AuthoritativeBucketIndex = idx
    YeseMarketServer.AuthoritativeBuckets = buckets
    YeseMarketServer.DirtyBuckets = YeseMarketServer.DirtyBuckets or {}
    for sKey, _ in pairs(SHARDED_COLLECTION_SPECS) do
        YeseMarketServer.DirtyBuckets[sKey] = nil
    end
    YeseMarketServer.PersistFailures = {}
    YeseMarketServer.PersistFailure = nil
    YeseMarketServer.AuthoritativePreloadDone = true
end

function YeseMarketServer.IsPlayerObject(player)
    if not player then
        return false
    end
    if instanceof then
        local ok, result = pcall(function()
            return instanceof(player, "IsoPlayer")
        end)
        if ok then
            return result == true
        end
    end
    return player.getUsername ~= nil and player.getInventory ~= nil and player.isDead ~= nil
end

function YeseMarketServer.PlayerName(player)
    if not player then
        return "LocalPlayer"
    end
    if not YeseMarketServer.IsPlayerObject(player) then
        return "LocalPlayer"
    end
    local ok, username = pcall(function() return player:getUsername() end)
    if ok and username and username ~= "" then
        return username
    end
    ok, username = pcall(function() return player:getDisplayName() end)
    if ok and username and username ~= "" then
        return username
    end
    return "LocalPlayer"
end

function YeseMarketServer.PlayerKey(player)
    return C.PLAYER_KEY_PREFIX .. YeseMarketServer.PlayerName(player)
end

function YeseMarketServer.HasExistingPlayerAccount(playerKey)
    playerKey = YeseMarketServer.SafeTrimmedString(playerKey, 128)
    local prefix = tostring(C.PLAYER_KEY_PREFIX or "YeseMarketPlayer_")
    return playerKey ~= ""
            and string.sub(playerKey, 1, string.len(prefix)) == prefix
            and type((YeseMarketServer.AuthoritativeBuckets or {})[playerKey]) == "table"
end

function YeseMarketServer.DataBucket(key)
    key = tostring(key or "")
    if key == "" then
        return {}
    end
    if YeseMarketServer.IsAuthoritativeDataKey(key) then
        if isClient and isClient() then return {} end
        if not YeseMarketServer.AuthoritativePreloadDone then
            YeseMarketServer.PreloadAuthoritativeBuckets()
        end
        if not YeseMarketServer.AuthoritativeBuckets[key] then
            local storage = marketStorage()
            if YeseMarketServer.IsShardedDataKey(key) then
                local sBucket, found = loadExistingShardedBucket(storage, key)
                if found and type(sBucket) == "table" then
                    YeseMarketServer.AuthoritativeBuckets[key] = sBucket
                else
                    local abRow, abErr, abMeta = storage.loadDualSlot("market", key)
                    if abErr then error("[YeseMarket] corrupt monolithic bucket " .. tostring(key) .. ": " .. tostring(abErr)) end
                    if abMeta and (abMeta.persistedLock or abMeta.recoveredFromOlderSlot) then
                        error("[YeseMarket] locked monolithic bucket " .. tostring(key) .. ": " .. tostring(abMeta.lockReason or "ab_slot_corrupt"))
                    end
                    YeseMarketServer.AuthoritativeBuckets[key] = migrateBucketToSharded(storage, key, abRow or { nextId = 1, list = {} })
                end
                return YeseMarketServer.AuthoritativeBuckets[key]
            end
            -- P0-04: Always check canonical A/B dual-slot FIRST; missing index entry must never mean data is absent.
            local abRow, abErr, abMeta = storage.loadDualSlot("market", key)
            if abErr then
                error("[YeseMarket] cannot load dual-slot bucket " .. tostring(key) .. ": " .. tostring(abErr))
            end
            if abMeta and (abMeta.persistedLock or abMeta.recoveredFromOlderSlot) then
                error("[YeseMarket] locked dual-slot bucket " .. tostring(key) .. ": " .. tostring(abMeta.lockReason or "ab_slot_corrupt"))
            end
            local loaded, srcTag, err
            if type(abRow) == "table" then
                loaded, srcTag, err = abRow, "dual_slot", nil
            else
                loaded, srcTag, err = storage.loadDomainTable("market", key, key, function() return {} end)
                if err or type(loaded) ~= "table" then
                    error("[YeseMarket] cannot load bucket " .. tostring(key) .. ": " .. tostring(err))
                end
            end
            YeseMarketServer.AuthoritativeBuckets[key] = loaded
            local idx = YeseMarketServer.AuthoritativeBucketIndex or loadBucketIndex(storage)
            YeseMarketServer.AuthoritativeBucketIndex = idx
            if srcTag == "legacy_gmd" or srcTag == "modstorage" then
                local okS, sErr = storage.saveDualSlot("market", key, loaded, true)
                if not okS then
                    YeseMarketServer.AuthoritativeBuckets[key] = nil
                    error("[YeseMarket] cannot upgrade bucket " .. tostring(key) .. " to dual-slot: " .. tostring(sErr))
                end
            end
            if not idx.keys[key] then
                idx.keys[key] = true
                saveBucketIndex(storage, idx)
            end
        end
        return YeseMarketServer.AuthoritativeBuckets[key]
    end
    return modDataBucket(key)
end

YeseMarketServer.DirtyBuckets = YeseMarketServer.DirtyBuckets or {}

function YeseMarketServer.MarkBucketDirty(key)
    key = tostring(key or "")
    if key ~= "" and YeseMarketServer.IsAuthoritativeDataKey(key) and not YeseMarketServer.IsShardedDataKey(key) then
        YeseMarketServer.DirtyBuckets[key] = true
    end
end

YeseMarketServer.PersistFailures = YeseMarketServer.PersistFailures or {}

local function syncPersistFailureHead()
    local firstKey, firstErr = nil, nil
    for k, e in pairs(YeseMarketServer.PersistFailures or {}) do
        firstKey, firstErr = k, e
        break
    end
    if firstKey then
        YeseMarketServer.PersistFailure = { key = firstKey, err = tostring(firstErr) }
    else
        YeseMarketServer.PersistFailure = nil
    end
end

function YeseMarketServer.HasPersistFailure()
    syncPersistFailureHead()
    return YeseMarketServer.PersistFailure ~= nil
end

function YeseMarketServer.RecordPersistFailure(key, err)
    YeseMarketServer.PersistFailures = YeseMarketServer.PersistFailures or {}
    YeseMarketServer.PersistFailures[tostring(key or "unknown")] = tostring(err or "storage_io_error")
    syncPersistFailureHead()
end

function YeseMarketServer.ClearPersistFailure(key)
    if key ~= nil then
        if YeseMarketServer.PersistFailures then
            YeseMarketServer.PersistFailures[tostring(key)] = nil
        end
    else
        YeseMarketServer.PersistFailures = {}
    end
    syncPersistFailureHead()
end

function YeseMarketServer.RegisterAuthoritativeBucketKey(storage, key)
    if not key or key == "" then return false, "empty_key" end
    storage = storage or marketStorage()
    local idx = YeseMarketServer.AuthoritativeBucketIndex or loadBucketIndex(storage)
    YeseMarketServer.AuthoritativeBucketIndex = idx
    if not idx.keys[key] then
        idx.keys[key] = true
        local okIdx, idxErr = pcall(saveBucketIndex, storage, idx)
        if not okIdx then
            idx.keys[key] = nil
            return false, tostring(idxErr or "bucket_index_save_failed")
        end
    end
    return true, nil
end

function YeseMarketServer.PersistBucket(key)
    if isClient and isClient() then return true, nil end
    key = tostring(key or "")
    if key == "" or not YeseMarketServer.IsAuthoritativeDataKey(key) then
        return true, nil
    end
    if YeseMarketServer.IsShardedDataKey(key) then
        YeseMarketServer.DirtyBuckets[key] = nil
        return true, nil
    end
    if not YeseMarketServer.AuthoritativePreloadDone then
        YeseMarketServer.PreloadAuthoritativeBuckets()
    end
    local data = YeseMarketServer.AuthoritativeBuckets[key]
    if type(data) ~= "table" then
        return true, nil
    end
    local storage = marketStorage()
    local idx = YeseMarketServer.AuthoritativeBucketIndex or loadBucketIndex(storage)
    YeseMarketServer.AuthoritativeBucketIndex = idx
    local initBoth = (tonumber(data._seq) or 0) == 0
    local ok, err, saveMeta = storage.saveDualSlot("market", key, data, initBoth)
    if not ok then
        YeseMarketServer.DirtyBuckets[key] = true
        YeseMarketServer.RecordPersistFailure(key, err or "storage_io_error")
        print("[YeseMarket] CRITICAL: PersistBucket failed for " .. key .. ": " .. tostring(err))
        return false, err or "storage_io_error", saveMeta or { status = "failed", uncertain = false }
    end
    if not idx.keys[key] then
        idx.keys[key] = true
        local okIdx, idxErr = pcall(saveBucketIndex, storage, idx)
        if not okIdx then
            idx.keys[key] = nil
            YeseMarketServer.DirtyBuckets[key] = true
            YeseMarketServer.RecordPersistFailure(key, idxErr or "bucket_index_save_failed")
            print("[YeseMarket] CRITICAL: saveBucketIndex failed for " .. key .. ": " .. tostring(idxErr))
            -- Data A/B slot is ALREADY written on disk; return uncertain/review so callers NEVER blindly roll back!
            return false, tostring(idxErr or "bucket_index_save_failed"), { status = "review", uncertain = true }
        end
    end
    YeseMarketServer.DirtyBuckets[key] = nil
    YeseMarketServer.ClearPersistFailure(key)
    return true, nil, { status = "ok", uncertain = false }
end

local function persistBucketSafe(key)
    local callOk, pOk, pErr = pcall(YeseMarketServer.PersistBucket, key)
    if not callOk then
        local errMsg = "persist_exception:" .. tostring(pOk)
        YeseMarketServer.DirtyBuckets[key] = true
        YeseMarketServer.RecordPersistFailure(key, errMsg)
        print("[YeseMarket] CRITICAL: PersistBucket threw for " .. tostring(key) .. ": " .. tostring(pOk))
        return false, errMsg
    end
    return pOk == true, pErr
end

function YeseMarketServer.PersistDirtyBuckets()
    if isClient and isClient() then return true, nil end
    if not YeseMarketServer.AuthoritativePreloadDone then return true, nil end
    local dirtyKeys = {}
    for key, dirty in pairs(YeseMarketServer.DirtyBuckets or {}) do
        if dirty then dirtyKeys[#dirtyKeys + 1] = key end
    end
    if #dirtyKeys == 0 then
        return true, nil
    end
    local nowMs = type(getTimestampMs) == "function" and getTimestampMs or nil
    local totalStart = nowMs and nowMs() or 0
    local maxKey, maxMs = "", -1
    local allOk, firstErr = true, nil
    for i = 1, #dirtyKeys do
        local key = dirtyKeys[i]
        local bStart = nowMs and nowMs() or 0
        local ok, err = persistBucketSafe(key)
        if nowMs then
            local bElapsed = math.max(0, nowMs() - bStart)
            if bElapsed > maxMs then
                maxMs = bElapsed
                maxKey = key
            end
        end
        if not ok and allOk then
            allOk = false
            firstErr = err
        end
    end
    if nowMs then
        local totalMs = math.max(0, nowMs() - totalStart)
        print(string.format("[YeseMarket] PersistDirtyBuckets: count=%d totalMs=%d maxBucket=%s maxMs=%d ok=%s",
            #dirtyKeys, totalMs, tostring(maxKey), maxMs, tostring(allOk)))
    end
    return allOk, firstErr
end

function YeseMarketServer.PersistAllBuckets(forceAll)
    if isClient and isClient() then return true, nil end
    if not YeseMarketServer.AuthoritativePreloadDone then return true, nil end
    if not forceAll then
        return YeseMarketServer.PersistDirtyBuckets()
    end
    local allOk, firstErr = true, nil
    for key in pairs(YeseMarketServer.AuthoritativeBuckets) do
        local ok, err = persistBucketSafe(key)
        if not ok and allOk then
            allOk = false
            firstErr = err
        end
    end
    return allOk, firstErr
end

-- Authoritative market buckets are marked dirty here and persisted on OnSave / EveryDays
-- (matching pre-migration GlobalModData cadence) to avoid multi-second main-thread stalls per command.
function YeseMarketServer.Transmit(key)
    if not key or key == "" then
        return true, nil
    end
    if YeseMarketServer.IsAuthoritativeDataKey(key) then
        if not YeseMarketServer.IsShardedDataKey(key) then
            YeseMarketServer.DirtyBuckets[key] = true
        end
        return true, nil
    end
    if (YeseMarketServer.TransmitBatchDepth or 0) > 0 then
        YeseMarketServer.PendingTransmitKeys[key] = true
        return true, nil
    end
    if ModData and ModData.transmit then
        pcall(function() ModData.transmit(key) end)
    end
    return true, nil
end

function YeseMarketServer.BeginTransmitBatch()
    YeseMarketServer.TransmitBatchDepth = math.max(0, math.floor(tonumber(YeseMarketServer.TransmitBatchDepth) or 0)) + 1
end

-- Flushes queued non-authoritative ModData transmits; authoritative market buckets remain dirty
-- until PersistDirtyBuckets() runs on OnSave / EveryDays (returns true, nil on normal deferred path).
function YeseMarketServer.FlushPendingTransmitKeys()
    local pending = YeseMarketServer.PendingTransmitKeys or {}
    YeseMarketServer.PendingTransmitKeys = {}
    for key, dirty in pairs(pending) do
        if dirty and key and key ~= "" then
            if YeseMarketServer.IsAuthoritativeDataKey(key) then
                if not YeseMarketServer.IsShardedDataKey(key) then
                    YeseMarketServer.DirtyBuckets[key] = true
                end
            elseif ModData and ModData.transmit then
                pcall(function() ModData.transmit(key) end)
            end
        end
    end
    return true, nil
end

function YeseMarketServer.EndTransmitBatch()
    local depth = math.max(0, math.floor(tonumber(YeseMarketServer.TransmitBatchDepth) or 0) - 1)
    YeseMarketServer.TransmitBatchDepth = depth
    if depth == 0 then
        return YeseMarketServer.FlushPendingTransmitKeys()
    end
    return true, nil
end

local function compactArray(list)
    local compacted = {}
    if type(list) ~= "table" then
        return compacted
    end
    local numericKeys = {}
    for key, row in pairs(list or {}) do
        if type(key) == "number" and row ~= nil then
            table.insert(numericKeys, key)
        end
    end
    table.sort(numericKeys)
    for _, key in ipairs(numericKeys) do
        table.insert(compacted, list[key])
    end
    return compacted
end

function YeseMarketServer.NormalizeEconomyData()
    local data = YeseMarketServer.DataBucket(C.ECONOMY_KEY)
    data.day = math.floor(tonumber(data.day) or -1)
    data.prices = type(data.prices) == "table" and data.prices or {}
    data.trends = type(data.trends) == "table" and data.trends or {}
    data.previous = type(data.previous) == "table" and data.previous or {}
    data.fuelPriceFactor = tonumber(data.fuelPriceFactor) or 1
    data.fuelPricePeriod = math.floor(tonumber(data.fuelPricePeriod) or -1)
    data.fuelPrice = tonumber(data.fuelPrice) or (C.GAS_PUMP_BASE_PRICE or 0.8)
    data.fuelPriceTrend = tostring(data.fuelPriceTrend or "flat")
    data.version = YeseMarket.Version or data.version or 1
    YeseMarketServer.Transmit(C.ECONOMY_KEY)
end

local function normalizePriceOverrideTable(source)
    local normalized = {}
    if type(source) ~= "table" then
        return normalized
    end
    for id, price in pairs(source) do
        id = tostring(id or "")
        price = math.floor(tonumber(price) or 0)
        if id ~= "" and price > 0 then
            normalized[id] = math.min(C.MAX_ADMIN_MARKET_PRICE or 999999, math.max(1, price))
        end
    end
    return normalized
end

function YeseMarketServer.NormalizeAdminPriceOverridesData()
    local data = YeseMarketServer.DataBucket(C.ADMIN_PRICE_OVERRIDES_KEY)
    data.goods = nil
    data.black = nil
    data.recycle = nil
    data.service = normalizePriceOverrideTable(data.service)
    data.vehicle = normalizePriceOverrideTable(data.vehicle)
    data.animalFeed = nil
    data.version = YeseMarket.Version or data.version or 1
    YeseMarketServer.Transmit(C.ADMIN_PRICE_OVERRIDES_KEY)
end

local VEHICLE_SERVICE_SPECS = {
    { id = C.VEHICLE_REPAIR_TOOL_ID, item = C.VEHICLE_REPAIR_TOOL_TYPE },
    { id = C.VEHICLE_LICENSE_ID, item = C.VEHICLE_LICENSE_TYPE },
    { id = C.VEHICLE_SKIN_TOOL_ID, item = C.VEHICLE_SKIN_TOOL_TYPE, defaultBase = C.VEHICLE_SKIN_TOOL_DEFAULT_PRICE },
}

local function vehicleServiceSpec(id)
    id = tostring(id or "")
    for _, spec in ipairs(VEHICLE_SERVICE_SPECS) do
        if spec.id == id then
            return spec
        end
    end
    return nil
end

local function storedVehicleService(source, spec)
    if type(source) ~= "table" or type(spec) ~= "table" then
        return nil
    end
    local previous = source[spec.id]
    if type(previous) ~= "table" then
        for _, candidate in pairs(source) do
            if type(candidate) == "table" and tostring(candidate.id or "") == spec.id then
                previous = candidate
                break
            end
        end
    end
    if type(previous) ~= "table" or type(previous.enabled) ~= "boolean" then
        return nil
    end
    local rawPrice = tonumber(previous.base or previous.price)
    local price = rawPrice ~= nil and math.floor(rawPrice) or 0
    if rawPrice == nil or rawPrice ~= price or price <= 0 or price > C.MAX_VEHICLE_PRICE then
        return nil
    end
    return {
        id = spec.id,
        item = spec.item,
        enabled = previous.enabled,
        base = price,
    }
end

function YeseMarketServer.NormalizeVehiclePoolData()
    local data = YeseMarketServer.DataBucket(C.VEHICLE_POOL_KEY)
    local seen = {}
    local list = {}
    local source = type(data.list) == "table" and data.list or {}
    for _, row in ipairs(source) do
        local script = tostring(row and row.script or row and row.id or row and row.ID or "")
        local price = math.floor(tonumber(row and (row.base or row.price)) or 0)
        if script ~= "" and price > 0 and not seen[script] and YeseMarketServer.GetVehicleScript(script) then
            seen[script] = true
            table.insert(list, {
                id = script,
                name = YeseMarketServer.VehicleDisplayName(script),
                script = script,
                base = math.min(C.MAX_VEHICLE_PRICE, math.max(1, price)),
                category = "vehicle",
                desc = row and row.desc or nil,
            })
        end
    end
    data.list = list
    local sourceServices = type(data.services) == "table" and data.services or {}
    local services = {}
    for _, spec in ipairs(VEHICLE_SERVICE_SPECS) do
        local service = storedVehicleService(sourceServices, spec)
        if service ~= nil then
            services[spec.id] = service
        end
    end
    data.services = services
    data.version = YeseMarket.Version or data.version or 1
    YeseMarketServer.Transmit(C.VEHICLE_POOL_KEY)
end

local function maxStoredTradeAmount()
    return 10000
end

local function maxStoredBuyOrderAmount()
    return YeseMarketServer.SafeInt(C.MAX_BUY_ORDER_AMOUNT or 100, 100, 1, 10000)
end

function YeseMarketServer.NormalizeTradeData()
    local data = YeseMarketServer.DataBucket(C.TRADE_KEY)
    data.nextId = YeseMarketServer.SafeInt(data.nextId, 1, 1, MAX_COMMAND_NUMBER)
    local rows = compactArray(data.list)
    local list = {}
    local dirtyRows = {}
    local idCounts = {}
    local quarantined = getQuarantinedMap(C.TRADE_KEY)
    -- P0-04 (R10): Pass 1 - detect ALL duplicate IDs upfront so BOTH/ALL colliding records are quarantined.
    for _, row in ipairs(rows) do
        local rawIdStr = (type(row) == "table" and row.id ~= nil) and tostring(row.id) or ""
        if rawIdStr ~= "" then
            idCounts[rawIdStr] = (idCounts[rawIdStr] or 0) + 1
        end
    end
    for _, row in ipairs(rows) do
        local itemType = YeseMarketServer.SafeTrimmedString(row and row.item, 128)
        local price = YeseMarketServer.SafeInt(row and row.price, 0, nil, C.MAX_TRADE_PRICE or 9999)
        local rawIdStr = (type(row) == "table" and row.id ~= nil) and tostring(row.id) or ""
        local normAmt = YeseMarketServer.SafeInt(row and row.amount, 1, 1, maxStoredTradeAmount())
        -- P0-04 (R10): Strict snapshot integrity: itemSnapshots must be a table with exact count == normAmt.
        local snapsBroken = (type(row) ~= "table" or type(row.itemSnapshots) ~= "table" or #row.itemSnapshots ~= normAmt)
        local isDup = (rawIdStr ~= "" and (idCounts[rawIdStr] or 0) > 1)
        if isDup then
            quarantined[rawIdStr] = "normalize_duplicate_id"
            print("[YeseMarket][CRITICAL] quarantined ALL colliding listing records for duplicate ID during normalize: id=" .. rawIdStr)
        elseif row and itemType ~= "" and price > 0 and row.sold ~= true and row.cancelled ~= true and not snapsBroken then
            local origId, origAmt, origPrice, origFee = row.id, row.amount, row.price, row.fee
            local origListed, origUpd, origExp, origMedia = row.listedAt, row.updatedAt, row.expiresAt, row.recordedMediaIndex
            local origDay, origSeller, origSellerKey = row.day, row.seller, row.sellerKey
            local origUsedDelta, origUsesFloat = row.usedDelta, row.currentUsesFloat
            local origSold, origCancelled = row.sold, row.cancelled
            local hadLegacyFields = (row.name ~= nil or row.itemName ~= nil or row.listName ~= nil or row.displayName ~= nil
                or row.sellerIsAdmin ~= nil or row.sellerReputationOrders ~= nil or row.sellerReputation ~= nil)
            local normId = YeseMarketServer.SafeString(row.id, 128)
            if rawIdStr == "" or normId ~= rawIdStr or quarantined[rawIdStr] ~= nil then
                if rawIdStr ~= "" and quarantined[rawIdStr] == nil then
                    quarantined[rawIdStr] = "normalize_invalid_id"
                    print("[YeseMarket][CRITICAL] quarantined invalid listing ID during normalize: id=" .. rawIdStr)
                end
            else
                row.id = normId
                local numericId = tonumber(row.id)
                if numericId and numericId >= data.nextId then
                    data.nextId = math.floor(numericId) + 1
                end
                row.seller = YeseMarketServer.SafeString(row.seller, 64)
                row.sellerKey = YeseMarketServer.SafeString(row.sellerKey, 128)
                row.name = nil
                row.itemName = nil
                row.listName = nil
                row.displayName = nil
                row.item = itemType
                row.amount = normAmt
                row.price = price
                row.fee = YeseMarketServer.SafeInt(row.fee, 0, 0, MAX_COMMAND_NUMBER)
                row.day = math.floor(tonumber(row.day) or 0)
                row.listedAt = YeseMarketServer.SafeInt(row.listedAt, 0, 0, MAX_COMMAND_NUMBER)
                row.updatedAt = YeseMarketServer.SafeInt(row.updatedAt, 0, 0, MAX_COMMAND_NUMBER)
                row.expiresAt = YeseMarketServer.SafeInt(row.expiresAt, 0, 0, MAX_COMMAND_NUMBER)
                if row.usedDelta ~= nil then
                    row.usedDelta = math.max(0, math.min(1, tonumber(row.usedDelta) or 0))
                end
                if row.currentUsesFloat ~= nil then
                    row.currentUsesFloat = math.max(0, tonumber(row.currentUsesFloat) or 0)
                end
                row.sellerIsAdmin = nil
                row.sellerReputationOrders = nil
                row.sellerReputation = nil
                row.recordedMediaIndex = tonumber(row.recordedMediaIndex or -1) or -1
                row.sold = row.sold == true
                row.cancelled = row.cancelled == true
                if row.sellerKey ~= "" then
                    table.insert(list, row)
                    if hadLegacyFields or row.id ~= origId or row.amount ~= origAmt or row.price ~= origPrice
                            or row.fee ~= origFee or row.listedAt ~= origListed or row.updatedAt ~= origUpd
                            or row.expiresAt ~= origExp or row.recordedMediaIndex ~= origMedia
                            or row.day ~= origDay or row.seller ~= origSeller or row.sellerKey ~= origSellerKey
                            or row.usedDelta ~= origUsedDelta or row.currentUsesFloat ~= origUsesFloat
                            or row.sold ~= origSold or row.cancelled ~= origCancelled then
                        dirtyRows[#dirtyRows + 1] = row
                    end
                else
                    quarantined[rawIdStr] = "normalize_missing_seller_key"
                    print("[YeseMarket][CRITICAL] quarantined invalid listing record during normalize: id=" .. rawIdStr)
                end
            end
        elseif rawIdStr ~= "" then
            quarantined[rawIdStr] = snapsBroken and "normalize_snapshot_shortage" or "normalize_invalid_listing_fields"
            print("[YeseMarket][CRITICAL] quarantined invalid listing record during normalize: id=" .. rawIdStr)
        end
    end
    data.list = list
    data.version = YeseMarket.Version or data.version or 1
    local failedIds = {}
    for i = 1, #dirtyRows do
        local okS, sErr = YeseMarketServer.SaveListingRecord(dirtyRows[i], data)
        if not okS then
            local fid = tostring(dirtyRows[i].id or "")
            if fid ~= "" then
                quarantined[fid] = "normalize_save_failed:" .. tostring(sErr)
                failedIds[fid] = true
            end
            print("[YeseMarket][CRITICAL] NormalizeTradeData failed saving L-" .. fid .. "; quarantined: " .. tostring(sErr))
        end
    end
    local hasFailed = false
    for _ in pairs(failedIds) do hasFailed = true; break end
    if hasFailed then
        local kept = {}
        for i = 1, #data.list do
            local r = data.list[i]
            if not failedIds[tostring(r and r.id or "")] then
                kept[#kept + 1] = r
            end
        end
        data.list = kept
    end
    local okM, mErr = YeseMarketServer.SyncShardedMeta(C.TRADE_KEY, data)
    if not okM then
        print("[YeseMarket][CRITICAL] NormalizeTradeData SyncShardedMeta failed: " .. tostring(mErr))
    end
    YeseMarketServer.Transmit(C.TRADE_KEY)
end

function YeseMarketServer.NormalizeBuyOrderData()
    local data = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    local rows = compactArray(data.list)
    local list = {}
    local dirtyRows = {}
    local idCounts = {}
    local quarantined = getQuarantinedMap(C.BUY_ORDER_KEY)
    data.nextId = YeseMarketServer.SafeInt(data.nextId, 1, 1, MAX_COMMAND_NUMBER)
    -- P0-04 (R10): Pass 1 - detect ALL duplicate IDs upfront so BOTH/ALL colliding records are quarantined.
    for _, row in ipairs(rows) do
        local rawIdStr = (type(row) == "table" and row.id ~= nil) and tostring(row.id) or ""
        if rawIdStr ~= "" then
            idCounts[rawIdStr] = (idCounts[rawIdStr] or 0) + 1
        end
    end
    for _, row in ipairs(rows) do
        local origId, origRem, origEsc, origPrune = row and row.id, row and row.remaining, row and row.escrow, row and row.pruneHold
        local origExp, origComp, origCan = row and row.expired, row and row.completed, row and row.cancelled
        local origListed, origUpd, origExpires, origExpiredAt = row and row.listedAt, row and row.updatedAt, row and row.expiresAt, row and row.expiredAt
        local origRef, origForf, origRefPend = row and row.refunded, row and row.forfeited, row and row.refundPending
        local origDay, origAmt, origPrice, origBuyer, origBuyerKey = row and row.day, row and row.amount, row and row.price, row and row.buyer, row and row.buyerKey
        local rawIdStr = (type(row) == "table" and row.id ~= nil) and tostring(row.id) or ""
        local hadName = row and (row.name ~= nil or row.itemName ~= nil)
        local itemType = YeseMarketServer.SafeTrimmedString(row and row.item, 128)
        local buyerKey = YeseMarketServer.SafeString(row and row.buyerKey, 128)
        local price = YeseMarketServer.SafeInt(row and row.price, 0, nil, C.MAX_TRADE_PRICE or 9999)
        local amount = YeseMarketServer.SafeInt(row and row.amount, 0, 0, maxStoredBuyOrderAmount())
        local remaining = YeseMarketServer.SafeInt(row and row.remaining, amount, 0, amount)
        local isDup = (rawIdStr ~= "" and (idCounts[rawIdStr] or 0) > 1)
        if isDup then
            quarantined[rawIdStr] = "normalize_duplicate_id"
            print("[YeseMarket][CRITICAL] quarantined ALL colliding buy orders for duplicate ID during normalize: id=" .. rawIdStr)
        elseif itemType ~= "" and buyerKey ~= "" and price > 0 and amount > 0 then
            local id = YeseMarketServer.SafeInt(row.id, 0, nil, MAX_COMMAND_NUMBER)
            if id <= 0 or tostring(id) ~= rawIdStr or quarantined[rawIdStr] ~= nil then
                if rawIdStr ~= "" and quarantined[rawIdStr] == nil then
                    quarantined[rawIdStr] = "normalize_non_canonical_id"
                    print("[YeseMarket][CRITICAL] quarantined non-canonical buy order ID during normalize: id=" .. rawIdStr)
                end
            else
                if id >= data.nextId then
                    data.nextId = id + 1
                end
                local origEscrow = row.escrow
                local rawEscrow = tonumber(origEscrow)
                local rawMissingOrBadEscrow = (origEscrow == nil or rawEscrow == nil)
                local rawPositiveEscrow = (rawEscrow ~= nil and rawEscrow > 0)
                local rawRefunded = math.max(0, math.floor(tonumber(row.refunded) or 0))
                local rawForfeited = math.max(0, math.floor(tonumber(row.forfeited) or 0))
                local rawFullySettledCancel = (rawEscrow ~= nil and (rawEscrow <= 0 or (rawRefunded + rawForfeited) >= rawEscrow)) or row.adminDelisted == true
                local holdPrune = (row.pruneHold == true)
                if origEscrow ~= nil and rawEscrow == nil then
                    holdPrune = true
                elseif (row.completed == true or remaining <= 0) and (rawMissingOrBadEscrow or rawPositiveEscrow) then
                    holdPrune = true
                elseif row.cancelled == true and not rawFullySettledCancel then
                    holdPrune = true
                elseif row.expired == true and row.refundPending ~= true and (rawMissingOrBadEscrow or rawPositiveEscrow) then
                    holdPrune = true
                end
                local maxEscrow = YeseMarketServer.SafeInt(price * remaining, 0, 0, MAX_COMMAND_NUMBER)
                row.id = id
                row.buyer = YeseMarketServer.SafeString(row.buyer, 64)
                row.buyerKey = buyerKey
                row.item = itemType
                row.name = nil
                row.itemName = nil
                row.amount = amount
                row.remaining = remaining
                row.price = price
                if holdPrune then
                    row.pruneHold = true
                    if row.rawEscrow == nil then row.rawEscrow = origEscrow end
                    row.escrow = rawEscrow ~= nil and math.max(0, math.floor(rawEscrow)) or origEscrow
                else
                    row.escrow = YeseMarketServer.SafeInt(origEscrow, maxEscrow, 0, maxEscrow)
                end
                row.day = YeseMarketServer.SafeInt(row.day, 0, 0, MAX_COMMAND_NUMBER)
                row.listedAt = YeseMarketServer.SafeInt(row.listedAt, 0, 0, MAX_COMMAND_NUMBER)
                row.updatedAt = YeseMarketServer.SafeInt(row.updatedAt, 0, 0, MAX_COMMAND_NUMBER)
                row.expiresAt = YeseMarketServer.SafeInt(row.expiresAt, 0, 0, MAX_COMMAND_NUMBER)
                row.expiredAt = YeseMarketServer.SafeInt(row.expiredAt, 0, 0, MAX_COMMAND_NUMBER)
                row.cancelled = row.cancelled == true
                row.completed = row.completed == true or remaining <= 0
                row.expired = row.expired == true
                row.refunded = YeseMarketServer.SafeInt(row.refunded, 0, 0, MAX_COMMAND_NUMBER)
                row.forfeited = YeseMarketServer.SafeInt(row.forfeited, 0, 0, MAX_COMMAND_NUMBER)
                row.refundPending = row.refundPending == true
                if row.expired and row.refundPending ~= true and not holdPrune then
                    row.escrow = 0
                end
                table.insert(list, row)
                if hadName or row.id ~= origId or row.remaining ~= origRem or row.escrow ~= origEsc
                        or row.pruneHold ~= origPrune or row.expired ~= origExp or row.completed ~= origComp
                        or row.cancelled ~= origCan or row.listedAt ~= origListed or row.updatedAt ~= origUpd
                        or row.expiresAt ~= origExpires or row.expiredAt ~= origExpiredAt
                        or row.refunded ~= origRef or row.forfeited ~= origForf or row.refundPending ~= origRefPend
                        or row.day ~= origDay or row.amount ~= origAmt or row.price ~= origPrice
                        or row.buyer ~= origBuyer or row.buyerKey ~= origBuyerKey then
                    dirtyRows[#dirtyRows + 1] = row
                end
            end
        elseif rawIdStr ~= "" then
            quarantined[rawIdStr] = "normalize_invalid_buy_order_fields"
            print("[YeseMarket][CRITICAL] quarantined invalid buy order during normalize: id=" .. rawIdStr)
        end
    end
    data.list = list
    data.version = YeseMarket.Version or data.version or 1
    local failedIds = {}
    for i = 1, #dirtyRows do
        local okS, sErr = YeseMarketServer.SaveBuyOrderRecord(dirtyRows[i], data)
        if not okS then
            local fid = tostring(dirtyRows[i].id or "")
            if fid ~= "" then
                quarantined[fid] = "normalize_save_failed:" .. tostring(sErr)
                failedIds[fid] = true
            end
            print("[YeseMarket][CRITICAL] NormalizeBuyOrderData failed saving B-" .. fid .. "; quarantined: " .. tostring(sErr))
        end
    end
    local hasFailed = false
    for _ in pairs(failedIds) do hasFailed = true; break end
    if hasFailed then
        local kept = {}
        for i = 1, #data.list do
            local r = data.list[i]
            if not failedIds[tostring(r and r.id or "")] then
                kept[#kept + 1] = r
            end
        end
        data.list = kept
    end
    local okM, mErr = YeseMarketServer.SyncShardedMeta(C.BUY_ORDER_KEY, data)
    if not okM then
        print("[YeseMarket][CRITICAL] NormalizeBuyOrderData SyncShardedMeta failed: " .. tostring(mErr))
    end
    YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
end

function YeseMarketServer.NormalizeAuctionData()
    local data = YeseMarketServer.DataBucket(C.AUCTION_KEY)
    local list = {}
    data.nextId = YeseMarketServer.SafeInt(data.nextId, 1, 1, MAX_COMMAND_NUMBER)
    for _, row in ipairs(compactArray(data.list)) do
        local itemType = YeseMarketServer.SafeTrimmedString(row and row.item, 128)
        local createdByKey = YeseMarketServer.SafeString(row and row.createdByKey, 128)
        local status = YeseMarketServer.SafeString(row and row.status, 16)
        local lotOk = true
        if YeseMarketServer.NormalizeAuctionLotRow then
            lotOk = YeseMarketServer.NormalizeAuctionLotRow(row) == true
            itemType = YeseMarketServer.SafeTrimmedString(row and row.item, 128)
        end
        if lotOk and itemType ~= "" and createdByKey ~= "" and status == "active" then
            local id = YeseMarketServer.SafeInt(row.id, 0, nil, MAX_COMMAND_NUMBER)
            if id <= 0 then
                id = data.nextId
            end
            if id >= data.nextId then
                data.nextId = id + 1
            end
            row.id = id
            row.item = itemType
            row.amount = YeseMarketServer.SafeInt(row.amount, 1, 1, MAX_COMMAND_NUMBER)
            row.items = type(row.items) == "table" and row.items or { { item = itemType, amount = row.amount } }
            row.itemSnapshots = type(row.itemSnapshots) == "table" and row.itemSnapshots or {}
            row.startPrice = YeseMarketServer.SafeInt(row.startPrice, 1, 1, MAX_COMMAND_NUMBER)
            row.currentBid = YeseMarketServer.SafeInt(row.currentBid, 0, 0, MAX_COMMAND_NUMBER)
            row.currentBidder = YeseMarketServer.SafeString(row.currentBidder, 64)
            row.currentBidderKey = YeseMarketServer.SafeString(row.currentBidderKey, 128)
            row.bidCount = YeseMarketServer.SafeInt(row.bidCount, 0, 0, MAX_COMMAND_NUMBER)
            row.createdBy = YeseMarketServer.SafeString(row.createdBy, 64)
            row.createdByKey = createdByKey
            row.createdAt = YeseMarketServer.SafeInt(row.createdAt, 0, 0, MAX_COMMAND_NUMBER)
            row.expiresAt = YeseMarketServer.SafeInt(row.expiresAt, 0, 0, MAX_COMMAND_NUMBER)
            row.status = "active"
            table.insert(list, row)
        end
    end
    data.list = list
    data.version = YeseMarket.Version or data.version or 1
    YeseMarketServer.Transmit(C.AUCTION_KEY)
end

function YeseMarketServer.NormalizeStatsData()
    local data = YeseMarketServer.DataBucket(C.STATS_KEY)
    data.day = math.floor(tonumber(data.day) or math.floor(YeseMarketServer.CurrentDay and YeseMarketServer.CurrentDay() or 0))
    data.todayVolume = math.max(0, math.floor(tonumber(data.todayVolume) or 0))
    data.yesterdayVolume = math.max(0, math.floor(tonumber(data.yesterdayVolume) or 0))
    data.soldItems = type(data.soldItems) == "table" and data.soldItems or {}
    data.recentEvents = type(data.recentEvents) == "table" and data.recentEvents or {}
    data.version = YeseMarket.Version or data.version or 1
    YeseMarketServer.Transmit(C.STATS_KEY)
end

function YeseMarketServer.NormalizeServerData()
    if YeseMarket.ClearCatalogCache then
        YeseMarket.ClearCatalogCache()
    end
    YeseMarketServer.NormalizeEconomyData()
    YeseMarketServer.NormalizeAdminPriceOverridesData()
    YeseMarketServer.NormalizeVehiclePoolData()
    YeseMarketServer.NormalizeTradeData()
    YeseMarketServer.NormalizeBuyOrderData()
    YeseMarketServer.NormalizeStatsData()
    YeseMarketServer.NormalizeAuctionData()
end

function YeseMarketServer.SendToPlayer(player, command, args)
    if sendServerCommand and YeseMarketServer.IsPlayerObject(player) then
        sendServerCommand(player, P.Module or "YeseMarket", command, args or {})
    end
end

function YeseMarketServer.PlayerData(player)
    if not YeseMarketServer.IsPlayerObject(player) and player ~= nil then
        return {
            coins = 0,
            mewCoins = 0,
            flowDay = 0,
            flowIncome = 0,
            flowExpense = 0,
            accountFlowLedgerDay = 0,
            accountFlowLedger = {},
            extraLifeCharges = 0,
            traitShopAddedCount = 0,
            traitShopAddedTraits = {},
            skillRestorePool = { skills = {}, skillOrder = {}, recipes = {}, autoRecipes = {} },
            version = YeseMarket.Version or 1,
        }
    end
    local data = YeseMarketServer.DataBucket(YeseMarketServer.PlayerKey(player))
    -- M2: coins and mew_coins are authoritative in Core/WH_Currency (ModStorage).
    -- Legacy data.coins / data.mewCoins are left untouched for one-time migration only.
    data.flowDay = math.floor(tonumber(data.flowDay) or 0)
    data.flowIncome = math.max(0, math.floor(tonumber(data.flowIncome) or 0))
    data.flowExpense = math.max(0, math.floor(tonumber(data.flowExpense) or 0))
    data.accountFlowLedgerDay = math.max(0, math.floor(tonumber(data.accountFlowLedgerDay) or 0))
    data.accountFlowLedger = type(data.accountFlowLedger) == "table" and data.accountFlowLedger or {}
    data.returns = type(data.returns) == "table" and data.returns or nil
    data.tradeReputationOrders = nil
    data.tradeReputation = nil
    data.tradeBanUntilDay = nil
    data.tradePairDay = nil
    data.tradePairCounts = nil
    data.extraLifeCharges = math.max(0, math.min(C.EXTRA_LIFE_MAX or 5, math.floor(tonumber(data.extraLifeCharges) or 0)))
    data.extraLifeLastNonce = data.extraLifeLastNonce and tostring(data.extraLifeLastNonce) or nil
    data.traitShopAddedCount = math.max(0, math.floor(tonumber(data.traitShopAddedCount) or 0))
    data.traitShopAddedTraits = type(data.traitShopAddedTraits) == "table" and data.traitShopAddedTraits or {}
    if type(data.skillRestorePool) ~= "table" then
        data.skillRestorePool = { skills = {}, skillOrder = {}, recipes = {}, autoRecipes = {} }
    end
    data.version = YeseMarket.Version or data.version or 1
    return data
end

function YeseMarketServer.PlayerDataByKey(playerKey)
    local data = YeseMarketServer.DataBucket(playerKey)
    -- M2: coins and mew_coins are authoritative in Core/WH_Currency (ModStorage).
    data.flowDay = math.floor(tonumber(data.flowDay) or 0)
    data.flowIncome = math.max(0, math.floor(tonumber(data.flowIncome) or 0))
    data.flowExpense = math.max(0, math.floor(tonumber(data.flowExpense) or 0))
    data.accountFlowLedgerDay = math.max(0, math.floor(tonumber(data.accountFlowLedgerDay) or 0))
    data.accountFlowLedger = type(data.accountFlowLedger) == "table" and data.accountFlowLedger or {}
    data.tradeReputationOrders = nil
    data.tradeReputation = nil
    data.tradeBanUntilDay = nil
    data.tradePairDay = nil
    data.tradePairCounts = nil
    data.extraLifeCharges = math.max(0, math.min(C.EXTRA_LIFE_MAX or 5, math.floor(tonumber(data.extraLifeCharges) or 0)))
    data.extraLifeLastNonce = data.extraLifeLastNonce and tostring(data.extraLifeLastNonce) or nil
    data.traitShopAddedCount = math.max(0, math.floor(tonumber(data.traitShopAddedCount) or 0))
    data.traitShopAddedTraits = type(data.traitShopAddedTraits) == "table" and data.traitShopAddedTraits or {}
    if type(data.skillRestorePool) ~= "table" then
        data.skillRestorePool = { skills = {}, skillOrder = {}, recipes = {}, autoRecipes = {} }
    end
    data.version = YeseMarket.Version or data.version or 1
    return data
end

function YeseMarketServer.TradeFeeRate(stars)
    return C.LISTING_FEE_RATE
end

function YeseMarketServer.AddCoinsByKey(playerKey, amount, reason, opts)
    local accName = YeseMarketServer.AccountNameFromKey(playerKey)
    if accName == "" then
        return 0, false, "invalid_account", "failed"
    end
    amount = YeseMarketServer.SafeInt(amount, 0, -MAX_COMMAND_NUMBER, MAX_COMMAND_NUMBER)
    if amount == 0 then
        return YeseMarketServer.GetCoinsByKey(playerKey), true, nil, "ok"
    end
    local receiptId = type(opts) == "table" and opts.receiptId or nil
    local ok, err, status
    if amount > 0 then
        ok, err, status = WH_Currency.credit(accName, "coins", amount, reason or "market_credit", receiptId, opts)
    else
        ok, err, status = WH_Currency.debit(accName, "coins", -amount, reason or "market_debit", receiptId, opts)
    end
    return YeseMarketServer.GetCoinsByKey(playerKey), ok == true, err, status or (ok and "ok" or "failed")
end

function YeseMarketServer.AddCoins(player, amount, reason, opts)
    if not YeseMarketServer.IsPlayerObject(player) then
        return 0, false, "invalid_player", "failed"
    end
    amount = YeseMarketServer.SafeInt(amount, 0, -MAX_COMMAND_NUMBER, MAX_COMMAND_NUMBER)
    if amount == 0 then
        return YeseMarketServer.GetCoins(player), true, nil, "ok"
    end
    local receiptId = type(opts) == "table" and opts.receiptId or nil
    local ok, err, status
    if amount > 0 then
        ok, err, status = WH_Currency.credit(player, "coins", amount, reason or "market_credit", receiptId, opts)
    else
        ok, err, status = WH_Currency.debit(player, "coins", -amount, reason or "market_debit", receiptId, opts)
    end
    return YeseMarketServer.GetCoins(player), ok == true, err, status or (ok and "ok" or "failed")
end

function YeseMarketServer.Pay(player, price, reason, opts)
    if not YeseMarketServer.IsPlayerObject(player) then
        return false, "invalid_player", "failed"
    end
    price = YeseMarketServer.SafeInt(price, 0, nil, MAX_COMMAND_NUMBER)
    if price <= 0 then
        return false, "invalid_amount", "failed"
    end
    local receiptId = type(opts) == "table" and opts.receiptId or nil
    local ok, err, status = WH_Currency.debit(player, "coins", price, reason or "market_pay", receiptId, opts)
    return ok == true, err, status or (ok and "ok" or "failed")
end

function YeseMarketServer.PayByKey(playerKey, price, reason, opts)
    local accName = YeseMarketServer.AccountNameFromKey(playerKey)
    if accName == "" then
        return false, "invalid_account", "failed"
    end
    price = YeseMarketServer.SafeInt(price, 0, nil, MAX_COMMAND_NUMBER)
    if price <= 0 then
        return false, "invalid_amount", "failed"
    end
    local receiptId = type(opts) == "table" and opts.receiptId or nil
    local ok, err, status = WH_Currency.debit(accName, "coins", price, reason or "market_pay", receiptId, opts)
    return ok == true, err, status or (ok and "ok" or "failed")
end

local function collectInventoryItems(container, fullType, found, limit)
    if not container then
        return
    end

    local ok, items = pcall(function() return container:getItems() end)
    if not ok or not items then
        return
    end

    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            if item.getFullType and (fullType == nil or item:getFullType() == fullType) then
                table.insert(found, item)
                if limit and #found >= limit then
                    return
                end
            end
        end
    end
end

local function collectContainerItemsRecursive(container, fullType, found, limit, visited)
    if not container or (limit and #found >= limit) then
        return
    end
    visited = visited or {}
    if visited[container] then
        return
    end
    visited[container] = true

    local ok, items = pcall(function() return container:getItems() end)
    if not ok or not items then
        return
    end

    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            if item.getFullType and (fullType == nil or item:getFullType() == fullType) then
                table.insert(found, item)
                if limit and #found >= limit then
                    return
                end
            end
            if item.getInventory then
                local inventoryOk, itemInventory = pcall(function() return item:getInventory() end)
                if inventoryOk and itemInventory then
                    collectContainerItemsRecursive(itemInventory, fullType, found, limit, visited)
                    if limit and #found >= limit then
                        return
                    end
                end
            end
        end
    end
end

local function visitContainerItemsRecursive(container, visitor, visited)
    if not container or type(visitor) ~= "function" then
        return true
    end
    visited = visited or {}
    if visited[container] then
        return true
    end
    visited[container] = true

    local ok, items = pcall(function() return container:getItems() end)
    if not ok or not items then
        return true
    end
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            if visitor(item) == false then
                return false
            end
            if item.getInventory then
                local inventoryOk, itemInventory = pcall(function() return item:getInventory() end)
                if inventoryOk and itemInventory and visitContainerItemsRecursive(itemInventory, visitor, visited) == false then
                    return false
                end
            end
        end
    end
    return true
end

local function countInventoryItems(container, fullType, limit)
    if not container then
        return 0
    end

    local ok, items = pcall(function() return container:getItems() end)
    if not ok or not items then
        return 0
    end

    local count = 0
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item and item.getFullType and item:getFullType() == fullType then
            count = count + 1
            if limit and count >= limit then
                break
            end
        end
    end
    return count
end

local function collectMainInventoryItemObjects(player, fullType, limit)
    local found = {}
    if not player or not player.getInventory then
        return found
    end
    collectInventoryItems(player:getInventory(), fullType, found, limit)
    return found
end

local function collectWornContainerItems(player, fullType, found, limit)
    if not player or not player.getWornItems or (limit and #found >= limit) then
        return
    end
    local ok, wornItems = pcall(function() return player:getWornItems() end)
    if not ok or not wornItems or not wornItems.size or not wornItems.get then
        return
    end
    for index = 0, wornItems:size() - 1 do
        local wornItem = wornItems:get(index)
        local item = wornItem and wornItem.getItem and wornItem:getItem() or nil
        if item and item.getInventory then
            local inventoryOk, inventory = pcall(function() return item:getInventory() end)
            if inventoryOk and inventory then
                collectContainerItemsRecursive(inventory, fullType, found, limit)
                if limit and #found >= limit then
                    return
                end
            end
        end
    end
end

local function collectTradeInventoryItemObjects(player, fullType, limit)
    local found = collectMainInventoryItemObjects(player, fullType, limit)
    if C.TRADE_SCAN_WORN_CONTAINERS == true and (not limit or #found < limit) then
        collectWornContainerItems(player, fullType, found, limit)
    end
    return found
end

function YeseMarketServer.FindVehicleTickets(player)
    local found={}
    if not player or not player.getInventory then return found end
    collectContainerItemsRecursive(player:getInventory(), C.TICKET_TYPE, found)
    collectWornContainerItems(player, C.TICKET_TYPE, found)
    return found
end

function YeseMarketServer.FindMainInventoryItems(player, fullType, limit)
    return collectMainInventoryItemObjects(player, fullType, limit)
end

function YeseMarketServer.FindTradeInventoryItems(player, fullType, limit)
    return collectTradeInventoryItemObjects(player, fullType, limit)
end

function YeseMarketServer.IsTradeInventoryItem(player, item)
    if not player or not item then
        return false
    end
    for _, candidate in ipairs(collectTradeInventoryItemObjects(player, nil)) do
        if candidate == item then
            return true
        end
    end
    return false
end

function YeseMarketServer.FindRecycleInventoryItems(player, fullType, limit)
    if C.RECYCLE_SCAN_ALL_CONTAINERS ~= true then
        return collectMainInventoryItemObjects(player, fullType, limit)
    end

    local found = {}
    if not player or not player.getInventory then
        return found
    end
    collectContainerItemsRecursive(player:getInventory(), fullType, found, limit)
    return found
end

function YeseMarketServer.VisitRecycleInventoryItems(player, visitor)
    if not player or not player.getInventory or type(visitor) ~= "function" then
        return true
    end
    local inventory = player:getInventory()
    if not inventory then
        return true
    end
    if C.RECYCLE_SCAN_ALL_CONTAINERS == true then
        return visitContainerItemsRecursive(player:getInventory(), visitor)
    end
    local found = collectMainInventoryItemObjects(player, nil)
    for _, item in ipairs(found) do
        if visitor(item) == false then return false end
    end
    return true
end

function YeseMarketServer.FindInventoryItems(player, fullType, limit)
    local found = {}
    if not player or not player.getInventory then
        return found
    end
    local inventory = player:getInventory()
    if not inventory then
        return found
    end

    collectInventoryItems(inventory, fullType, found, limit)
    return found
end

function YeseMarketServer.IsEquippedItem(player, item)
    if not player or not item then
        return false
    end
    if player.getPrimaryHandItem then
        local ok, handItem = pcall(function() return player:getPrimaryHandItem() end)
        if ok and handItem == item then
            return true
        end
    end
    if player.getSecondaryHandItem then
        local ok, handItem = pcall(function() return player:getSecondaryHandItem() end)
        if ok and handItem == item then
            return true
        end
    end
    if player.isEquipped then
        local ok, equipped = pcall(function() return player:isEquipped(item) end)
        if ok and equipped then
            return true
        end
    end
    if item.isEquipped then
        local ok, equipped = pcall(function() return item:isEquipped() end)
        if ok and equipped then
            return true
        end
    end
    if item.isAttached then
        local ok, attached = pcall(function() return item:isAttached() end)
        if ok and attached then
            return true
        end
    end
    if item.getAttachedSlot then
        local ok, slot = pcall(function() return item:getAttachedSlot() end)
        if ok and slot ~= nil and tonumber(slot) ~= -1 then
            return true
        end
    end
    return false
end

function YeseMarketServer.IsFavoriteItem(item)
    if not item or not item.isFavorite then
        return false
    end
    local ok, favorite = pcall(function() return item:isFavorite() end)
    return ok and favorite == true
end

function YeseMarketServer.CountMainInventoryItemObjects(player, fullType, limit)
    limit = math.max(1, math.floor(tonumber(limit) or 2147483647))
    if not player or not player.getInventory then
        return 0
    end
    return countInventoryItems(player:getInventory(), fullType, limit)
end

function YeseMarketServer.RemoveMainInventoryItemObjects(player, fullType, amount)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    if amount <= 0 then
        return true
    end

    local items = collectMainInventoryItemObjects(player, fullType, amount)
    if #items < amount then
        return false
    end

    local container = player and player:getInventory() or nil
    for i = 1, amount do
        if not YeseMarketServer.RemoveInventoryItem(player, items[i], true) then
            if container and container.setDrawDirty then
                pcall(function()
                    container:setDrawDirty(true)
                end)
            end
            if player and sendServerCommand then
                pcall(function()
                    sendServerCommand(player, "ui", "DirtyUI", {})
                end)
            end
            return false
        end
    end
    if container and container.setDrawDirty then
        pcall(function()
            container:setDrawDirty(true)
        end)
    end
    if player and sendServerCommand then
        pcall(function()
            sendServerCommand(player, "ui", "DirtyUI", {})
        end)
    end
    return true
end

function YeseMarketServer.SyncInventoryAdd(player, item)
    if not player or not item or not sendAddItemToContainer then
        return
    end
    pcall(function()
        sendAddItemToContainer(player:getInventory(), item)
    end)
end

local function containerForItem(player, item)
    if item and item.getContainer then
        local ok, container = pcall(function() return item:getContainer() end)
        if ok and container then
            return container
        end
    end
    return player and player:getInventory() or nil
end

function YeseMarketServer.SyncInventoryRemove(player, item, container)
    if not player or not item or not sendRemoveItemFromContainer then
        return
    end
    container = container or containerForItem(player, item)
    if not container then
        return
    end
    pcall(function()
        sendRemoveItemFromContainer(container, item)
    end)
end

local function markInventoryDirty(player, container)
    if container and container.setDrawDirty then
        pcall(function()
            container:setDrawDirty(true)
        end)
    end
    if player and sendServerCommand then
        pcall(function()
            sendServerCommand(player, "ui", "DirtyUI", {})
        end)
    end
end

function YeseMarketServer.MarkInventoryDirty(player, container)
    markInventoryDirty(player, container or (player and player:getInventory() or nil))
end

function YeseMarketServer.SyncInventoryStats(item)
    if not item or not sendItemStats then
        return
    end
    pcall(function()
        sendItemStats(item)
    end)
end

function YeseMarketServer.AddInventoryItem(player, fullType)
    if not YeseMarketServer.IsPlayerObject(player) or not player.getInventory then
        return nil
    end
    fullType = YeseMarketServer.SafeTrimmedString(fullType, 128)
    if fullType == "" or not YeseMarketServer.GetScriptItem or not YeseMarketServer.GetScriptItem(fullType) then
        return nil
    end
    local item = player:getInventory():AddItem(fullType)
    YeseMarketServer.SyncInventoryAdd(player, item)
    return item
end

function YeseMarketServer.RemoveInventoryItem(player, item, suppressDirty)
    local container = containerForItem(player, item)
    if not container or not item then
        return false
    end

    local ok = pcall(function()
        if container.DoRemoveItem then
            container:DoRemoveItem(item)
        else
            container:Remove(item)
        end
    end)
    if not ok then
        return false
    end

    YeseMarketServer.SyncInventoryRemove(player, item, container)
    if not suppressDirty then
        markInventoryDirty(player, container)
    end
    return true
end

function YeseMarketServer.IsRotten(item)
    if not item then
        return false
    end
    if item.isRotten then
        local ok, rotten = pcall(function() return item:isRotten() end)
        if ok and rotten then return true end
    end
    if item.IsRotten then
        local ok, rotten = pcall(function() return item:IsRotten() end)
        if ok and rotten then return true end
    end
    return false
end

local function isFullFluidContainer(item)
    if not item or not item.getFluidContainer then
        return true
    end
    local ok, container = pcall(function() return item:getFluidContainer() end)
    if not ok or not container then
        return true
    end
    local okAmount, amount, capacity = pcall(function()
        return container:getAmount(), container:getCapacity()
    end)
    amount = tonumber(okAmount and amount or nil)
    capacity = tonumber(okAmount and capacity or nil)
    if not amount or not capacity or capacity <= 0 then
        return false
    end
    return amount >= capacity - 0.0001
end

local function isFullDrainableItem(item)
    if not item or not item.IsDrainable then return true end
    local okType, drainable = pcall(function() return item:IsDrainable() end)
    if not okType or drainable ~= true then return true end
    if not item.getCurrentUsesFloat then return false end
    local okUses, remaining = pcall(function() return item:getCurrentUsesFloat() end)
    remaining = tonumber(okUses and remaining or nil)
    if remaining == nil or remaining ~= remaining or remaining == math.huge or remaining == -math.huge then
        return false
    end
    return remaining >= 0.999
end

function YeseMarketServer.IsFullCondition(item)
    if not isFullDrainableItem(item) then return false end
    if not item or not item.getCondition or not item.getConditionMax then
        if item and item.getUsedDelta then
            local ok, usedDelta = pcall(function() return item:getUsedDelta() end)
            usedDelta = tonumber(ok and usedDelta or nil)
            if usedDelta ~= nil and usedDelta < 0.999 then
                return false
            end
        end
        return isFullFluidContainer(item)
    end
    local ok, condition, maxCondition = pcall(function()
        return item:getCondition(), item:getConditionMax()
    end)
    if not ok or not condition or not maxCondition then
        if item.getUsedDelta then
            local okDelta, usedDelta = pcall(function() return item:getUsedDelta() end)
            usedDelta = tonumber(okDelta and usedDelta or nil)
            if usedDelta ~= nil and usedDelta < 0.999 then
                return false
            end
        end
        return isFullFluidContainer(item)
    end
    if condition < maxCondition then
        return false
    end
    return isFullFluidContainer(item)
end

function YeseMarketServer.IsAdmin(player)
    if YeseMarket and YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() then
        return true
    end
    if not player or not player.getAccessLevel then
        return false
    end
    local ok, accessLevel = pcall(function() return player:getAccessLevel() end)
    if not ok or not accessLevel then
        return false
    end
    accessLevel = string.lower(tostring(accessLevel))
    return accessLevel == "admin" or accessLevel == "moderator" or accessLevel == "overseer"
end

function YeseMarketServer.IsFullAdmin(player)
    if YeseMarket and YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() then
        return true
    end
    if not player or not player.getAccessLevel then
        return false
    end
    local ok, accessLevel = pcall(function() return player:getAccessLevel() end)
    if not ok or not accessLevel then
        return false
    end
    return string.lower(tostring(accessLevel)) == "admin"
end

local VEHICLE_POOL_FILE = "YeseMarket_VehiclePool.txt"
local VEHICLE_POOL_HEADER = "# YeseMarket Vehicle Pool v2"

local function trim(value)
    return tostring(value or ""):match("^%s*(.-)%s*$")
end

local function isIgnoredImportLine(line)
    line = trim(line)
    return line == "" or string.sub(line, 1, 1) == "#" or string.sub(line, 1, 2) == "//"
end

local function writeLinesToFile(fileName, lines)
    local WH_Storage = require "Core/WH_Storage"
    local cleanName = tostring(fileName or ""):gsub("^YeseMarket_", "")
    local writer = WH_Storage.openTextWriter("market/tables/" .. cleanName)
    if not writer then
        return false
    end
    for _, line in ipairs(lines or {}) do
        writer:write(tostring(line or "") .. "\r\n")
    end
    if writer.close then
        writer:close()
    end
    return true
end

local function readLinesFromFile(fileName)
    local WH_Storage = require "Core/WH_Storage"
    local cleanName = tostring(fileName or ""):gsub("^YeseMarket_", "")
    local reader = WH_Storage.openTextReader("market/tables/" .. cleanName, fileName)
    if not reader then
        return nil
    end
    local lines = {}
    local line = reader:readLine()
    while line do
        table.insert(lines, tostring(line))
        line = reader:readLine()
    end
    if reader.close then
        reader:close()
    end
    return lines
end

local function poolImportMode(args)
    args = YeseMarketServer.CommandArgs(args)
    local mode = YeseMarketServer.SafeTrimmedString(args.mode, 16)
    if mode == "replace" then
        return "replace"
    end
    return "merge"
end

local function replyPoolImportResult(player, key, added, skipped, invalid)
    YeseMarketServer.Reply(player, key, {
        math.floor(tonumber(added) or 0),
        math.floor(tonumber(skipped) or 0),
        math.floor(tonumber(invalid) or 0),
    }, { player = true, shared = true })
end

local function ensurePoolAdmin(player)
    if YeseMarketServer.IsFullAdmin(player) then
        return true
    end
    YeseMarketServer.Reply(player, "AdminOnly")
    return false
end

local function exportPoolFile(player, spec)
    if not ensurePoolAdmin(player) then
        return
    end

    spec.sync()
    local lines = spec.buildLines()
    local cleanName = tostring(spec.fileName or ""):gsub("^YeseMarket_", "")
    if not writeLinesToFile(spec.fileName, lines) then
        YeseMarketServer.Reply(player, "PoolExportFailed", { cleanName }, { player = true })
        return
    end
    YeseMarketServer.Reply(player, "PoolExported", { cleanName, #lines }, { player = true })
end

local function importPoolFile(player, args, spec)
    if not ensurePoolAdmin(player) then
        return
    end

    local lines = readLinesFromFile(spec.fileName)
    if not lines then
        YeseMarketServer.Reply(player, "PoolImportFileMissing", { spec.fileName }, { player = true })
        return
    end

    local mode = poolImportMode(args)
    local data = spec.getData()
    local plan = spec.parseLines(lines, mode, data)
    local resultKey = mode == "replace" and spec.replaceResultKey or spec.mergeResultKey
    if type(plan) ~= "table" or plan.valid ~= true then
        local skipped = type(plan) == "table" and plan.skipped or 0
        local invalid = type(plan) == "table" and plan.invalid or 1
        replyPoolImportResult(player, resultKey, 0, skipped, invalid)
        return
    end

    data.list = plan.list
    if plan.services ~= nil then
        data.services = plan.services
    end
    if spec.afterAssign then
        spec.afterAssign(data.list)
    end
    spec.sync()
    YeseMarketServer.RollEconomy(true)
    replyPoolImportResult(player, resultKey, plan.added, plan.skipped, plan.invalid)
    YeseMarketServer.BroadcastSharedState(player)
    if spec.afterImport then
        spec.afterImport(player, plan)
    end
end

function YeseMarketServer.VehiclePoolData()
    local data = YeseMarketServer.DataBucket(C.VEHICLE_POOL_KEY)
    data.list = type(data.list) == "table" and data.list or {}
    data.services = type(data.services) == "table" and data.services or {}
    return data
end

function YeseMarketServer.GetVehiclePool()
    return YeseMarketServer.VehiclePoolData().list
end

function YeseMarketServer.GetVehicleServiceConfig(id)
    local services = YeseMarketServer.VehiclePoolData().services or {}
    return services[tostring(id or "")]
end

local function vehicleServiceFallback(spec)
    local price = math.floor(tonumber(spec and spec.defaultBase) or 1)
    local maximum = tonumber(C.MAX_VEHICLE_PRICE) or 999999
    if price < 1 then
        price = 1
    end
    if price > maximum then
        price = maximum
    end
    return {
        id = spec.id,
        item = spec.item,
        enabled = false,
        base = price,
    }
end

function YeseMarketServer.GetVehicleServices()
    -- Physical service items are configured exclusively in Product Management.
    return {}
end

local VEHICLE_CATALOG_PAGE_SIZE = 50
local VEHICLE_CATALOG_PAGE_SIZE_MAX = 100
local VEHICLE_CATALOG_PAGE_QUERY_MAX = 64
local VEHICLE_CATALOG_LOCALIZED_SEARCH_IDS_MAX = 1024
local vehicleCatalogPageQueryByKey = {}

local function vehicleCatalogScriptValue(script, methodName, fallback)
    if script == nil or script[methodName] == nil then return fallback end
    local ok, value = pcall(function() return script[methodName](script) end)
    if ok and value ~= nil then return value end
    return fallback
end

local function vehicleCatalogCategory(script)
    local name = tostring(vehicleCatalogScriptValue(script, "getName", "") or "")
    if string.find(name, "Burnt", 1, true) ~= nil then return "burnt" end
    if string.find(name, "Smashed", 1, true) ~= nil then return "smashed" end
    local mechanicType = math.floor(tonumber(vehicleCatalogScriptValue(script, "getMechanicType", -1)) or -1)
    if mechanicType == 2 then return "commercial" end
    if mechanicType == 3 then return "performance" end
    if mechanicType == 0 then return "burnt" end
    if mechanicType == 1 then return "standard" end
    return "standard"
end

local function vehicleCatalogLocalizedSearchIds(args)
    local ids = {}
    local canonicalIds = {}
    local values = type(args) == "table" and args.localizedVehicleIds or nil
    if type(values) ~= "table" then return ids, canonicalIds end
    local count = 0
    for _, value in ipairs(values) do
        if count >= VEHICLE_CATALOG_LOCALIZED_SEARCH_IDS_MAX then break end
        local requestedId = YeseMarketServer.SafeTrimmedString(value, 128)
        local script = requestedId ~= "" and YeseMarketServer.GetVehicleScript(requestedId) or nil
        local canonicalId = nil
        if script ~= nil then
            canonicalId = tostring(vehicleCatalogScriptValue(script, "getFullName", requestedId) or requestedId)
        elseif vehicleServiceSpec(requestedId) ~= nil then
            canonicalId = requestedId
        end
        if canonicalId ~= nil and canonicalId ~= "" and ids[canonicalId] ~= true then
            ids[canonicalId] = true
            table.insert(canonicalIds, canonicalId)
            count = count + 1
        end
    end
    return ids, canonicalIds
end

local function vehicleCatalogPageArgs(args)
    args = type(args) == "table" and args or {}
    local category = tostring(args.category or "all")
    if category ~= "all" and category ~= "standard" and category ~= "commercial" and category ~= "performance"
            and category ~= "smashed" and category ~= "burnt" and category ~= "service" then category = "all" end
    local status = tostring(args.status or "all")
    if status ~= "all" and status ~= "listed" and status ~= "unlisted" then status = "all" end
    local localizedSearchIds, localizedVehicleIds = vehicleCatalogLocalizedSearchIds(args)
    return {
        page = YeseMarketServer.SafeInt(args.page, 1, 1, 100000),
        pageSize = YeseMarketServer.SafeInt(args.pageSize, VEHICLE_CATALOG_PAGE_SIZE, 10, VEHICLE_CATALOG_PAGE_SIZE_MAX),
        category = category,
        status = status,
        query = string.lower(YeseMarketServer.SafeTrimmedString(args.query, VEHICLE_CATALOG_PAGE_QUERY_MAX)),
        localizedSearchIds = localizedSearchIds,
        localizedVehicleIds = localizedVehicleIds,
        includeSearchIds = args.includeSearchIds == true,
    }
end

local function vehicleCatalogPageMatches(row, args)
    if args.category ~= "all" and row.category ~= args.category then return false end
    if args.status == "listed" and row.enabled ~= true then return false end
    if args.status == "unlisted" and row.enabled == true then return false end
    if args.query == "" then return true end
    if args.localizedSearchIds[tostring(row.id or "")] == true then return true end
    return string.find(string.lower(tostring(row.id or "")), args.query, 1, true) ~= nil
        or string.find(string.lower(tostring(row.displayName or "")), args.query, 1, true) ~= nil
end

function YeseMarketServer.RequestVehicleCatalogPage(player, args)
    if not ensurePoolAdmin(player) then return end
    local request = vehicleCatalogPageArgs(args)
    local includeSearchIds = request.includeSearchIds == true
    local playerKey = YeseMarketServer.PlayerKey and tostring(YeseMarketServer.PlayerKey(player) or "") or ""
    if playerKey ~= "" then
        request.includeSearchIds = false
        vehicleCatalogPageQueryByKey[playerKey] = request
    end
    local configured = {}
    for _, row in ipairs(YeseMarketServer.GetVehiclePool()) do
        local id = tostring(row and (row.script or row.id) or "")
        if id ~= "" then configured[id] = row end
    end
    local rows = {}
    local searchIds = includeSearchIds and {} or nil
    local scripts = ScriptManager and ScriptManager.instance and ScriptManager.instance.getAllVehicleScripts
            and ScriptManager.instance:getAllVehicleScripts() or nil
    if scripts ~= nil then
        local index = 0
        while index < scripts:size() do
            local script = scripts:get(index)
            local id = tostring(vehicleCatalogScriptValue(script, "getFullName", "") or "")
            if id ~= "" then
                if searchIds ~= nil then table.insert(searchIds, id) end
                local listed = configured[id]
                local row = {
                    id = id,
                    kind = "vehicle",
                    category = vehicleCatalogCategory(script),
                    displayName = YeseMarketServer.VehicleDisplayName(id),
                    enabled = listed ~= nil,
                    base = math.floor(tonumber(listed and listed.base) or 0),
                    storage = listed and listed.storage or nil,
                }
                if vehicleCatalogPageMatches(row, request) then table.insert(rows, row) end
            end
            index = index + 1
        end
    end
    for _, service in ipairs(YeseMarketServer.GetVehicleServices()) do
        local row = { id = service.id, item = service.item, kind = "service", category = "service",
            displayName = tostring(service.id or ""), enabled = service.enabled == true, base = math.floor(tonumber(service.base) or 0) }
        if vehicleCatalogPageMatches(row, request) then table.insert(rows, row) end
    end
    YeseMarketServer.SortRowsByTextKey(rows, function(row)
        local prefix = row and row.kind == "service" and "0" or "1"
        return prefix .. "\t" .. string.lower(tostring(row and row.displayName or "")) .. "\t" .. tostring(row and row.id or "")
    end)
    local total = #rows
    local totalPages = total > 0 and math.floor((total + request.pageSize - 1) / request.pageSize) or 1
    local page = math.min(request.page, totalPages)
    local first = (page - 1) * request.pageSize + 1
    local last = math.min(total, first + request.pageSize - 1)
    local pageRows = {}
    for index = first, last do table.insert(pageRows, rows[index]) end
    YeseMarketServer.SendToPlayer(player, "VehicleCatalogState", { pageReady = true, page = page, pageSize = request.pageSize,
        total = total, totalPages = totalPages, category = request.category, status = request.status, query = request.query,
        pageRows = pageRows, searchIds = searchIds })
    YeseMarketServer.StateSentInCommand = true
end

function YeseMarketServer.SendVehicleCatalogPage(player)
    local playerKey = YeseMarketServer.PlayerKey and tostring(YeseMarketServer.PlayerKey(player) or "") or ""
    local request = playerKey ~= "" and vehicleCatalogPageQueryByKey[playerKey] or nil
    if request ~= nil then YeseMarketServer.RequestVehicleCatalogPage(player, request) end
end

function YeseMarketServer.SyncVehiclePool()
    YeseMarket.Vehicles = YeseMarketServer.GetVehiclePool()
    YeseMarketServer.Vehicles = YeseMarket.Vehicles
    YeseMarket.VehicleServices = YeseMarketServer.GetVehicleServices()
    YeseMarketServer.Transmit(C.VEHICLE_POOL_KEY)
end

function YeseMarketServer.GetVehicleScript(scriptName)
    if not scriptName or scriptName == "" or not ScriptManager or not ScriptManager.instance then
        return nil
    end
    local candidates = { scriptName }
    local shortName = string.match(scriptName, "%.([^%.]+)$")
    if shortName and shortName ~= scriptName then
        table.insert(candidates, shortName)
    end

    for _, candidate in ipairs(candidates) do
        if ScriptManager.instance.getVehicle then
            local ok, script = pcall(function()
                return ScriptManager.instance:getVehicle(candidate)
            end)
            if ok and script then
                return script
            end
        end
        if ScriptManager.instance.getVehicleScript then
            local ok, script = pcall(function()
                return ScriptManager.instance:getVehicleScript(candidate)
            end)
            if ok and script then
                return script
            end
        end
    end
    return nil
end

function YeseMarketServer.VehicleDisplayName(scriptName)
    local script = YeseMarketServer.GetVehicleScript(scriptName)
    if not script then
        return tostring(scriptName or "")
    end

    local scriptShortName = tostring(scriptName or "")
    if script.getName then
        local ok, value = pcall(function() return script:getName() end)
        if ok and value and tostring(value) ~= "" then
            scriptShortName = tostring(value)
        end
    end

    local modelName = scriptShortName
    if script.getCarModelName then
        local ok, value = pcall(function() return script:getCarModelName() end)
        if ok and value and tostring(value) ~= "" then
            modelName = tostring(value)
        end
    end

    local translated = nil
    if getText then
        local ok, value = pcall(function() return getText("IGUI_VehicleName" .. modelName) end)
        if ok and value and value ~= "" and value ~= "IGUI_VehicleName" .. modelName then
            translated = value
        end
    end
    if translated and string.find(scriptShortName, "Burnt") and getText then
        local ok, value = pcall(function() return getText("IGUI_VehicleNameBurntCar", translated) end)
        if ok and value and value ~= "" then
            translated = value
        end
    end

    return translated or modelName or scriptShortName
end

function YeseMarketServer.AddVehiclePoolItem(player, args)
    if not ensurePoolAdmin(player) then return end

    args = YeseMarketServer.CommandArgs(args)
    local script = YeseMarketServer.SafeTrimmedString(args.script, 128)
    local price = YeseMarketServer.SafeInt(args.price, 0, nil, C.MAX_VEHICLE_PRICE or 999999)
    if script == "" or price <= 0 or not YeseMarketServer.GetVehicleScript(script) then
        YeseMarketServer.Reply(player, "VehiclePoolInvalid")
        return
    end

    local data = YeseMarketServer.VehiclePoolData()
    for _, row in ipairs(data.list) do
        if row and row.script == script then
            YeseMarketServer.Reply(player, "VehiclePoolAlreadyAdded")
            return
        end
    end

    table.insert(data.list, {
        id = script,
        name = YeseMarketServer.VehicleDisplayName(script),
        script = script,
        base = price,
        category = "vehicle",
        desc = nil,
    })
    YeseMarketServer.SyncVehiclePool()
    YeseMarketServer.RollEconomy(true)
    YeseMarketServer.Reply(player, "VehiclePoolAdded", nil, { player = true, shared = true })
    YeseMarketServer.BroadcastSharedState(player)
end

function YeseMarketServer.RemoveVehiclePoolItem(player, args)
    if not ensurePoolAdmin(player) then return end

    args = YeseMarketServer.CommandArgs(args)
    local id = YeseMarketServer.SafeTrimmedString(args.id, 128)
    if id == "" then
        YeseMarketServer.Reply(player, "NeedSelect")
        return
    end

    local data = YeseMarketServer.VehiclePoolData()
    local removed = false
    for index = #data.list, 1, -1 do
        if data.list[index] and data.list[index].id == id then
            table.remove(data.list, index)
            removed = true
        end
    end

    if not removed then
        YeseMarketServer.Reply(player, "VehiclePoolNotFound")
        return
    end

    if YeseMarketServer.PruneVehicleAdminPriceOverrides then
        YeseMarketServer.PruneVehicleAdminPriceOverrides(data.list)
    end
    YeseMarketServer.SyncVehiclePool()
    YeseMarketServer.RollEconomy(true)
    YeseMarketServer.Reply(player, "VehiclePoolRemoved", nil, { player = true, shared = true })
    YeseMarketServer.BroadcastSharedState(player)
end

-- 手动录入的车辆储物容量：四个固定键，自由文本（如 "55"、"39~59"），空值不落表
local VEHICLE_STORAGE_KEYS = { "trunk", "truckbed", "roof", "gastank" }

local function sanitizeVehicleStorage(raw)
    if type(raw) ~= "table" then return nil end
    local result = nil
    for _, key in ipairs(VEHICLE_STORAGE_KEYS) do
        local value = YeseMarketServer.SafeTrimmedString(raw[key], 16)
        if value ~= "" then
            result = result or {}
            result[key] = value
        end
    end
    return result
end

local function vehicleStorageEquals(a, b)
    for _, key in ipairs(VEHICLE_STORAGE_KEYS) do
        local left = type(a) == "table" and tostring(a[key] or "") or ""
        local right = type(b) == "table" and tostring(b[key] or "") or ""
        if left ~= right then return false end
    end
    return true
end

function YeseMarketServer.SetVehicleCatalogEntry(player, args)
    if not ensurePoolAdmin(player) then return end

    args = YeseMarketServer.CommandArgs(args)
    local kind = YeseMarketServer.SafeTrimmedString(args.kind, 16)
    local id = YeseMarketServer.SafeTrimmedString(args.id, 128)
    local enabled = args.enabled == true
    local rawPrice = tonumber(args.price)
    local price = rawPrice ~= nil and math.floor(rawPrice) or 0
    local maximumPrice = tonumber(C.MAX_VEHICLE_PRICE) or 999999
    if type(args.enabled) ~= "boolean" or rawPrice == nil or rawPrice ~= price
            or price <= 0 or price > maximumPrice
            or kind ~= "vehicle" or id == "" then
        YeseMarketServer.Reply(player, "VehicleCatalogInvalid")
        return
    end
    -- storage 未下发（如旧客户端）时保持现值，下发时以下发内容为准（可清空）
    local storageProvided = type(args.storage) == "table"
    local storage = sanitizeVehicleStorage(args.storage)

    local data = YeseMarketServer.VehiclePoolData()
    local changed = false
    if kind == "vehicle" then
        local script = YeseMarketServer.GetVehicleScript(id)
        if script == nil then
            YeseMarketServer.Reply(player, "VehicleCatalogInvalid")
            return
        end
        local fullName = tostring(script.getFullName and script:getFullName() or id)
        local existingIndex = nil
        for index, row in ipairs(data.list) do
            if row and (tostring(row.id or "") == id or tostring(row.script or "") == id
                    or tostring(row.id or "") == fullName or tostring(row.script or "") == fullName) then
                existingIndex = index
                break
            end
        end
        if enabled then
            local previous = existingIndex ~= nil and data.list[existingIndex] or nil
            -- 注意不能写 and/or：下发全空（= 清空）时 storage 是 nil，会被错误回退成旧值
            local nextStorage = storage
            if not storageProvided and previous ~= nil then nextStorage = previous.storage end
            local replacement = {
                id = fullName,
                name = YeseMarketServer.VehicleDisplayName(fullName),
                script = fullName,
                base = price,
                category = "vehicle",
                desc = nil,
                storage = nextStorage,
            }
            if existingIndex == nil then
                table.insert(data.list, replacement)
                changed = true
            else
                if tonumber(previous.base) ~= price or tostring(previous.script or "") ~= fullName
                        or not vehicleStorageEquals(previous.storage, nextStorage) then
                    data.list[existingIndex] = replacement
                    changed = true
                end
            end
        elseif existingIndex ~= nil then
            table.remove(data.list, existingIndex)
            changed = true
        end
    else
        local spec = vehicleServiceSpec(id)
        if spec == nil then
            YeseMarketServer.Reply(player, "VehicleCatalogInvalid")
            return
        end
        local row = data.services[id]
        if type(row) ~= "table" or row.enabled ~= enabled or tonumber(row.base) ~= price then
            data.services[id] = {
                id = spec.id,
                item = spec.item,
                enabled = enabled,
                base = price,
            }
            changed = true
        end
    end

    if changed then
        YeseMarketServer.SyncVehiclePool()
        if YeseMarketServer.PruneVehicleAdminPriceOverrides then
            YeseMarketServer.PruneVehicleAdminPriceOverrides(data.list)
        end
        YeseMarketServer.RollEconomy(true)
        YeseMarketServer.BroadcastSharedState(player)
        YeseMarketServer.SendVehicleCatalogPage(player)
    end
    local resultKey = enabled and "VehicleCatalogSaved" or "VehicleCatalogRemoved"
    YeseMarketServer.Reply(player, resultKey, nil, { player = true, shared = changed })
end

local BATCH_VEHICLE_CATALOG_LIMIT = 50

-- 批量车辆目录修改的核心校验与落表（权限检查之后、Sync 之前）：
-- 校验语义与单条 SetVehicleCatalogEntry 一致，未下发字段保持不变，
-- enabled 下发时必须是严格布尔。返回 ok, changed。
local function applyBatchVehicleCatalogEntry(data, entry)
    local kind = YeseMarketServer.SafeTrimmedString(entry and entry.kind, 16)
    local id = YeseMarketServer.SafeTrimmedString(entry and entry.id, 128)
    if kind ~= "vehicle" or id == "" then
        return false, false
    end
    if entry.enabled ~= nil and type(entry.enabled) ~= "boolean" then
        return false, false
    end
    local maximumPrice = tonumber(C.MAX_VEHICLE_PRICE) or 999999
    local price = nil
    if entry.price ~= nil then
        local rawPrice = tonumber(entry.price)
        local floored = rawPrice ~= nil and math.floor(rawPrice) or 0
        if rawPrice == nil or rawPrice ~= floored or floored <= 0 or floored > maximumPrice then
            return false, false
        end
        price = floored
    end

    if kind == "vehicle" then
        local script = YeseMarketServer.GetVehicleScript(id)
        if script == nil then
            return false, false
        end
        local fullName = tostring(script.getFullName and script:getFullName() or id)
        local existingIndex = nil
        for index, row in ipairs(data.list) do
            if row and (tostring(row.id or "") == id or tostring(row.script or "") == id
                    or tostring(row.id or "") == fullName or tostring(row.script or "") == fullName) then
                existingIndex = index
                break
            end
        end
        local current = existingIndex ~= nil and data.list[existingIndex] or nil
        -- enabled 默认沿用现状（已上架视为 true），显式下发时以补丁为准（false 也必须生效）
        local enabled = current ~= nil
        if entry.enabled ~= nil then
            enabled = entry.enabled == true
        end
        local basePrice = price or (current and math.floor(tonumber(current.base or current.price) or 0) or 0)
        if enabled then
            -- 新上架必须有可用价格（未下发且无历史价格视为无效行）
            if basePrice <= 0 then
                return false, false
            end
            local replacement = {
                id = fullName,
                name = YeseMarketServer.VehicleDisplayName(fullName),
                script = fullName,
                base = basePrice,
                category = "vehicle",
                desc = nil,
                -- 批量接口不改储物容量，沿用现值
                storage = current and current.storage or nil,
            }
            if current == nil then
                table.insert(data.list, replacement)
                return true, true
            end
            if tonumber(current.base) ~= basePrice or tostring(current.script or "") ~= fullName then
                data.list[existingIndex] = replacement
                return true, true
            end
            return true, false
        end
        if current ~= nil then
            table.remove(data.list, existingIndex)
            return true, true
        end
        return true, false
    end

    local spec = vehicleServiceSpec(id)
    if spec == nil then
        return false, false
    end
    local current = data.services[id]
    -- enabled 默认沿用现状，显式下发时以补丁为准（false 也必须生效）
    local enabled = type(current) == "table" and current.enabled == true
    if entry.enabled ~= nil then
        enabled = entry.enabled == true
    end
    local basePrice = price or (type(current) == "table" and math.floor(tonumber(current.base) or 0) or 0)
    basePrice = math.max(1, basePrice)
    if type(current) ~= "table" or current.enabled ~= enabled or tonumber(current.base) ~= basePrice then
        data.services[id] = {
            id = spec.id,
            item = spec.item,
            enabled = enabled,
            base = basePrice,
        }
        return true, true
    end
    return true, false
end

-- 批量车辆目录：权限一次检查，逐行复用单条校验语义，结束时一次 Sync + 广播 + 一条汇总 Reply。
function YeseMarketServer.BatchSetVehicleCatalogEntries(player, args)
    if not ensurePoolAdmin(player) then return end

    args = YeseMarketServer.CommandArgs(args)
    local entries = type(args.entries) == "table" and args.entries or {}
    local data = YeseMarketServer.VehiclePoolData()
    local saved = 0
    local failed = 0
    local changedAny = false
    local processed = 0
    for _, entry in ipairs(entries) do
        if processed >= BATCH_VEHICLE_CATALOG_LIMIT then
            -- 单命令上限 50 条，超出部分直接截断
            break
        end
        processed = processed + 1
        if type(entry) ~= "table" then
            failed = failed + 1
        else
            local ok, changed = applyBatchVehicleCatalogEntry(data, entry)
            if ok then
                saved = saved + 1
                changedAny = changedAny or changed == true
            else
                failed = failed + 1
            end
        end
    end

    -- 先回执让客户端立即收尾，再把重量级同步广播放后面，避免阻塞回包
    YeseMarketServer.Reply(player, "VehicleCatalogBatchResult", { tostring(saved), tostring(failed) }, { player = true })
    if changedAny then
        YeseMarketServer.SyncVehiclePool()
        if YeseMarketServer.PruneVehicleAdminPriceOverrides then
            YeseMarketServer.PruneVehicleAdminPriceOverrides(data.list)
        end
        YeseMarketServer.RollEconomy(true)
        -- 广播含请求者本人（不再经 Reply 单独发 SharedState，避免重复）
        YeseMarketServer.BroadcastSharedState()
        YeseMarketServer.SendVehicleCatalogPage(player)
    end
end

function YeseMarketServer.ExportVehiclePool(player, args)
    exportPoolFile(player, {
        fileName = VEHICLE_POOL_FILE,
        sync = YeseMarketServer.SyncVehiclePool,
        buildLines = function()
            local lines = { VEHICLE_POOL_HEADER }
            for _, service in ipairs(YeseMarketServer.GetVehicleServices()) do
                local enabled = service.enabled == true and "true" or "false"
                local price = math.min(C.MAX_VEHICLE_PRICE, math.max(1, math.floor(tonumber(service.base) or 1)))
                table.insert(lines, "@service\t" .. tostring(service.id) .. "\t" .. enabled .. "\t" .. tostring(price))
            end
            for _, row in ipairs(YeseMarketServer.GetVehiclePool() or {}) do
                if row and row.script and row.script ~= "" then
                    local price = math.min(C.MAX_VEHICLE_PRICE, math.max(1, math.floor(tonumber(row.base or row.price) or 1)))
                    table.insert(lines, tostring(row.script) .. "=" .. tostring(price))
                end
            end
            return lines
        end,
    })
end

local function vehiclePoolRow(script, price)
    return {
        id = script,
        name = YeseMarketServer.VehicleDisplayName(script),
        script = script,
        base = math.min(C.MAX_VEHICLE_PRICE, math.max(1, math.floor(tonumber(price) or 1))),
        category = "vehicle",
        desc = nil,
    }
end

local function validVehiclePoolRow(script, price)
    script = trim(script)
    price = math.floor(tonumber(price) or 0)
    if script == "" or price <= 0 or not YeseMarketServer.GetVehicleScript(script) then
        return nil, nil
    end
    return script, vehiclePoolRow(script, price)
end

local function vehiclePoolImportPlan(lines, mode, data)
    local seen = {}
    local imported = {}
    local skipped = 0
    local invalid = 0
    if mode ~= "replace" then
        for _, current in ipairs(data.list or {}) do
            local key, row = validVehiclePoolRow(current and (current.script or current.id), current and (current.base or current.price))
            if key ~= nil and row ~= nil and not seen[key] then
                seen[key] = true
                table.insert(imported, row)
            end
        end
    end

    local before = #imported
    local headerCount = 0
    local hasServiceBlock = false
    local servicesValid = true
    local services = {}
    local serviceSeen = {}
    for _, rawLine in ipairs(lines or {}) do
        local line = tostring(rawLine or "")
        if line == VEHICLE_POOL_HEADER then
            headerCount = headerCount + 1
        elseif not isIgnoredImportLine(line) then
            local trimmedLine = trim(line)
            if string.sub(trimmedLine, 1, 8) == "@service" then
                hasServiceBlock = true
                local id, enabledText, priceText = string.match(line, "^@service\t([^\t]+)\t([^\t]+)\t(%d+)$")
                local spec = vehicleServiceSpec(id)
                local price = tonumber(priceText)
                if spec == nil or serviceSeen[id] == true
                        or (enabledText ~= "true" and enabledText ~= "false")
                        or price == nil or price ~= math.floor(price)
                        or price <= 0 or price > C.MAX_VEHICLE_PRICE then
                    invalid = invalid + 1
                    servicesValid = false
                else
                    serviceSeen[id] = true
                    services[id] = {
                        id = spec.id,
                        item = spec.item,
                        enabled = enabledText == "true",
                        base = price,
                    }
                end
            else
                local script, priceText = string.match(line, "^%s*([^=]+)%s*=%s*(%d+)%s*$")
                local key, row = validVehiclePoolRow(script, priceText)
                if key == nil or row == nil then
                    invalid = invalid + 1
                elseif seen[key] then
                    skipped = skipped + 1
                else
                    seen[key] = true
                    table.insert(imported, row)
                end
            end
        end
    end

    local isVersionTwo = hasServiceBlock and headerCount == 1
            and tostring(lines[1] or "") == VEHICLE_POOL_HEADER
    if hasServiceBlock then
        if not isVersionTwo then
            invalid = invalid + 1
            servicesValid = false
        end
        for _, spec in ipairs(VEHICLE_SERVICE_SPECS) do
            if serviceSeen[spec.id] ~= true then
                invalid = invalid + 1
                servicesValid = false
            end
        end
    end

    return {
        valid = true,
        list = imported,
        services = isVersionTwo and servicesValid and services or nil,
        added = #imported - before,
        skipped = skipped,
        invalid = invalid,
    }
end

function YeseMarketServer.ImportVehiclePool(player, args)
    importPoolFile(player, args, {
        fileName = VEHICLE_POOL_FILE,
        getData = YeseMarketServer.VehiclePoolData,
        parseLines = vehiclePoolImportPlan,
        afterAssign = function(list)
            if YeseMarketServer.PruneVehicleAdminPriceOverrides then
                YeseMarketServer.PruneVehicleAdminPriceOverrides(list)
            end
        end,
        afterImport = function(player)
            YeseMarketServer.SendVehicleCatalogPage(player)
        end,
        sync = YeseMarketServer.SyncVehiclePool,
        mergeResultKey = "VehiclePoolImportedMerge",
        replaceResultKey = "VehiclePoolImportedReplace",
    })
end

function YeseMarketServer.DepositMoney(player, args)
    local moneyPerCoin = math.max(1, math.floor(tonumber(C.MONEY_PER_COIN) or 100))
    local depositLimit = math.max(moneyPerCoin, math.floor(tonumber(C.MONEY_DEPOSIT_LIMIT) or 1000))
    local inventory = player and player:getInventory() or nil
    if not inventory then
        YeseMarketServer.Reply(player, "NotEnoughCash")
        return
    end

    local moneyCount = YeseMarketServer.CountMainInventoryItemObjects(player, C.MONEY_TYPE, depositLimit)
    local usableMoney = math.floor(moneyCount / moneyPerCoin) * moneyPerCoin

    if usableMoney < moneyPerCoin then
        YeseMarketServer.Reply(player, "NotEnoughCash")
        return
    end

    local coinRoom = YeseMarketServer.CoinRoom(player)
    if coinRoom <= 0 then
        YeseMarketServer.Reply(player, "BalanceFull")
        return
    end
    usableMoney = math.floor(math.min(usableMoney, coinRoom * moneyPerCoin) / moneyPerCoin) * moneyPerCoin
    if usableMoney < moneyPerCoin then
        YeseMarketServer.Reply(player, "BalanceFull")
        return
    end

    -- 删除前真实盘点(不限上限)，用于删除失败时折算实际删除数
    local beforeTotal = YeseMarketServer.CountMainInventoryItemObjects(player, C.MONEY_TYPE, nil)
    local removedAll = YeseMarketServer.RemoveMainInventoryItemObjects(player, C.MONEY_TYPE, usableMoney)
    YeseMarketServer.MarkInventoryDirty(player, inventory)

    -- 逐件精确删除固定数量，不用 RemoveAll：它是"尽量删"语义，可能多删或少删，
    -- 且事后按上限复核数量会在持有数超过上限时少算入账。
    -- 仅当引擎删件中途报错(removedAll=false)时按盘点差折算实际删除数，
    -- 避免没删够仍按预期数全额入账的刷钱口
    local removedMoney = usableMoney
    if not removedAll then
        local afterTotal = YeseMarketServer.CountMainInventoryItemObjects(player, C.MONEY_TYPE, nil)
        removedMoney = math.max(0, math.min(beforeTotal - afterTotal, usableMoney))
    end
    local creditedMoney = math.floor(removedMoney / moneyPerCoin) * moneyPerCoin
    if creditedMoney < moneyPerCoin then
        YeseMarketServer.Reply(player, "NotEnoughCash")
        return
    end
    local creditedCoins = math.floor(creditedMoney / moneyPerCoin)
    YeseMarketServer.AddCoins(player, creditedCoins)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "in", "deposit", C.MONEY_TYPE, creditedCoins, creditedCoins, {
            cash = creditedMoney,
        })
    end
    YeseMarketServer.Reply(player, "DepositMoneyDone", nil, { player = true })
end

local function randomInt(minValue, maxValue)
    minValue = math.floor(tonumber(minValue) or 1)
    maxValue = math.floor(tonumber(maxValue) or minValue)
    if maxValue < minValue then
        maxValue = minValue
    end
    if ZombRand then
        return ZombRand(minValue, maxValue + 1)
    end
    return minValue + math.floor(math.random() * (maxValue - minValue + 1))
end

local function percentRoll(chance)
    chance = math.max(0, math.min(100, math.floor(tonumber(chance) or 0)))
    if chance <= 0 then
        return false
    end
    if chance >= 100 then
        return true
    end
    if ZombRand then
        return ZombRand(100) < chance
    end
    return math.random(0, 99) < chance
end

local ZOMBIE_REWARD_FLOW_WINDOW_MS = 60 * 1000
local ZOMBIE_REWARD_FLOW_MAX_COUNT = 20
local ZOMBIE_REWARD_FLOW_COUNT_LIMIT = 2000

YeseMarketServer.ZombieRewardFlowBatches = YeseMarketServer.ZombieRewardFlowBatches or {}
YeseMarketServer.ZombieRewardFlowNextFlushAt = YeseMarketServer.ZombieRewardFlowNextFlushAt or 0
YeseMarketServer.ZombieRewardFlowBatchCount = YeseMarketServer.ZombieRewardFlowBatchCount or 0
YeseMarketServer.CurrencyDirtyNextFlushAt = YeseMarketServer.CurrencyDirtyNextFlushAt or 0
YeseMarketServer.ZombieFlushTickAttached = YeseMarketServer.ZombieFlushTickAttached == true
local CURRENCY_DIRTY_FLUSH_INTERVAL_MS = 10 * 1000

local function attachZombieFlushTick()
    if YeseMarketServer.ZombieFlushTickAttached then return end
    if Events and Events.OnTick and Events.OnTick.Add then
        Events.OnTick.Add(YeseMarketServer.FlushZombieKillRewardFlows)
        YeseMarketServer.ZombieFlushTickAttached = true
    end
end

local function detachZombieFlushTickIfIdle()
    if not YeseMarketServer.ZombieFlushTickAttached then return end
    if YeseMarketServer.ZombieRewardFlowBatchCount > 0 then return end
    if WH_Currency.hasDirty and WH_Currency.hasDirty() then return end
    if Events and Events.OnTick and Events.OnTick.Remove then
        Events.OnTick.Remove(YeseMarketServer.FlushZombieKillRewardFlows)
        YeseMarketServer.ZombieFlushTickAttached = false
    end
end

local function zombieRewardFlowTimestamp()
    if getTimestampMs == nil then
        return nil
    end
    local ok, value = pcall(getTimestampMs)
    value = tonumber(ok and value or nil)
    if value == nil or value <= 0 then
        return nil
    end
    return math.floor(value)
end

local function flushZombieRewardFlow(playerKey)
    local batch = YeseMarketServer.ZombieRewardFlowBatches[playerKey]
    if type(batch) ~= "table" then
        return false
    end
    local count = YeseMarketServer.SafeInt(batch.count, 0, 0, ZOMBIE_REWARD_FLOW_COUNT_LIMIT)
    local coins = YeseMarketServer.SafeInt(batch.coins, 0, 0, YeseMarketServer.MAX_ACCOUNT_BALANCE or 2147483647)
    if count <= 0 or coins <= 0 or YeseMarketServer.RecordPlayerFlowByKey == nil then
        return false
    end
    YeseMarketServer.RecordPlayerFlowByKey(playerKey, "in", "zombie_kill_reward", "YeseMarket.ZombieKillReward", count, coins)
    YeseMarketServer.ZombieRewardFlowBatches[playerKey] = nil
    if YeseMarketServer.ZombieRewardFlowBatchCount > 0 then
        YeseMarketServer.ZombieRewardFlowBatchCount = YeseMarketServer.ZombieRewardFlowBatchCount - 1
    end
    return true
end

function YeseMarketServer.FlushZombieKillRewardFlows()
    -- O(1) idle fast-path: skip timestamp pcall and table iteration when nothing is queued.
    local hasFlowBatches = YeseMarketServer.ZombieRewardFlowBatchCount > 0
    local hasDirtyCurrency = WH_Currency.hasDirty and WH_Currency.hasDirty()
    if not hasFlowBatches and not hasDirtyCurrency then
        detachZombieFlushTickIfIdle()
        return
    end
    local now = zombieRewardFlowTimestamp()
    if now == nil then
        return
    end
    if hasFlowBatches and now >= YeseMarketServer.ZombieRewardFlowNextFlushAt then
        YeseMarketServer.ZombieRewardFlowNextFlushAt = now + 1000
        for playerKey, batch in pairs(YeseMarketServer.ZombieRewardFlowBatches) do
            local firstAt = math.floor(tonumber(batch and batch.firstAt) or 0)
            if firstAt <= 0 or now - firstAt >= ZOMBIE_REWARD_FLOW_WINDOW_MS then
                flushZombieRewardFlow(playerKey)
            end
        end
    end
    if hasFlowBatches and now < YeseMarketServer.ZombieRewardFlowNextFlushAt - 1000 then
        YeseMarketServer.ZombieRewardFlowNextFlushAt = now
    end
    if hasDirtyCurrency and now < YeseMarketServer.CurrencyDirtyNextFlushAt - CURRENCY_DIRTY_FLUSH_INTERVAL_MS then
        YeseMarketServer.CurrencyDirtyNextFlushAt = now
    end
    if hasDirtyCurrency and now >= YeseMarketServer.CurrencyDirtyNextFlushAt then
        YeseMarketServer.CurrencyDirtyNextFlushAt = now + CURRENCY_DIRTY_FLUSH_INTERVAL_MS
        WH_Currency.flushAllDirty()
    end
    detachZombieFlushTickIfIdle()
end

function YeseMarketServer.QueueZombieKillRewardFlow(player, amount, rewardedKillCount)
    if not YeseMarketServer.IsPlayerObject(player) then
        return
    end
    local playerKey = YeseMarketServer.PlayerKey(player)
    local coins = YeseMarketServer.SafeInt(amount, 0, 0, YeseMarketServer.MAX_ACCOUNT_BALANCE or 2147483647)
    local count = YeseMarketServer.SafeInt(rewardedKillCount, 1, 1, 1000)
    if playerKey == "" or coins <= 0 then
        return
    end
    local now = zombieRewardFlowTimestamp() or 0
    local batches = YeseMarketServer.ZombieRewardFlowBatches
    local batch = batches[playerKey]
    if type(batch) ~= "table" then
        batch = { firstAt = now, count = 0, coins = 0 }
        batches[playerKey] = batch
        YeseMarketServer.ZombieRewardFlowBatchCount = YeseMarketServer.ZombieRewardFlowBatchCount + 1
    end
    batch.count = YeseMarketServer.SafeInt(batch.count, 0, 0, ZOMBIE_REWARD_FLOW_COUNT_LIMIT) + count
    batch.coins = YeseMarketServer.SafeInt(batch.coins, 0, 0, YeseMarketServer.MAX_ACCOUNT_BALANCE or 2147483647) + coins
    if batch.count >= ZOMBIE_REWARD_FLOW_MAX_COUNT then
        flushZombieRewardFlow(playerKey)
    end
    if YeseMarketServer.ZombieRewardFlowBatchCount > 0 or (WH_Currency.hasDirty and WH_Currency.hasDirty()) then
        attachZombieFlushTick()
    end
end

local function zombieRewardModData(zombie)
    if not zombie or not zombie.getModData then
        return nil
    end
    local ok, modData = pcall(function() return zombie:getModData() end)
    if ok and modData then
        return modData
    end
    return nil
end

local function zombieRewardAttackerKey(zombie)
    local modData = zombieRewardModData(zombie)
    local attackerKey = modData and modData.YeseMarketKillRewardPlayerKey or nil
    if attackerKey and attackerKey ~= "" then
        return attackerKey
    end
    return nil
end

local function zombieRewardSinglePlayerAttacker(zombie)
    if not YeseMarket or not YeseMarket.IsSinglePlayer or not YeseMarket.IsSinglePlayer() then
        return nil
    end
    if not zombie or not zombie.getAttackedBy then
        return nil
    end
    local ok, attacker = pcall(function()
        return zombie:getAttackedBy()
    end)
    if ok and YeseMarketServer.IsPlayerObject(attacker) then
        return attacker
    end
    return nil
end

local function clearZombieRewardAttackerKey(zombie)
    local modData = zombieRewardModData(zombie)
    if modData then
        modData.YeseMarketKillRewardPlayerKey = nil
    end
end

function YeseMarketServer.MarkZombieKillRewardAttacker(zombie, attacker)
    if not zombie or not YeseMarketServer.IsPlayerObject(attacker) then
        return
    end

    local attackerKey = YeseMarketServer.PlayerKey(attacker)
    if not attackerKey or attackerKey == "" then
        return
    end

    local modData = zombieRewardModData(zombie)
    if modData then
        modData.YeseMarketKillRewardPlayerKey = attackerKey
    end
end

local function zombieRewardAlreadyPaid(zombie)
    local modData = zombieRewardModData(zombie)
    if not modData then
        return true
    end
    if modData.YeseMarketKillRewarded then
        return true
    end
    modData.YeseMarketKillRewarded = true
    return false
end

function YeseMarketServer.RewardZombieKill(zombie)
    local killerKey = zombieRewardAttackerKey(zombie)
    local fallbackKiller = zombieRewardSinglePlayerAttacker(zombie)
    if (not killerKey or killerKey == "") and fallbackKiller then
        killerKey = YeseMarketServer.PlayerKey(fallbackKiller)
    end

    if not killerKey or killerKey == "" then
        clearZombieRewardAttackerKey(zombie)
        return
    end

    local killer = YeseMarketServer.GetOnlinePlayerByKey(killerKey)
    if not YeseMarketServer.IsPlayerObject(killer)
            and YeseMarket and YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer()
            and fallbackKiller
            and YeseMarketServer.PlayerKey(fallbackKiller) == killerKey then
        killer = fallbackKiller
    end
    if not YeseMarketServer.IsPlayerObject(killer) then
        clearZombieRewardAttackerKey(zombie)
        return
    end

    if zombieRewardAlreadyPaid(zombie) then
        clearZombieRewardAttackerKey(zombie)
        return
    end

    clearZombieRewardAttackerKey(zombie)
    -- Optional observer only. Never change the market's owner, dedup or payout.
    -- Activity progress is independent from the random currency reward roll.
    local feed = MewrenActivityKillFeed
    if feed and type(feed.publish) == "function" then
        local ok, err = pcall(feed.publish, killer, zombie)
        if not ok then
            print("[YeseMarket] activity kill observer failed: " .. tostring(err))
        end
    end
    -- Only select the payment rule after the unmodified kill ownership and
    -- duplicate checks above. Never award both ordinary and special payouts.
    local payoutCategory = nil
    if C.SPECIAL_ZOMBIE_KILL_MONEY_ENABLED == true then
        local conditions = MAC_Conditions
        if type(conditions) ~= "table" or type(conditions.killRewardCategory) ~= "function" then
            local ok, loaded = pcall(require, "MewrenActivity/MAC_Conditions")
            if ok then conditions = loaded end
        end
        if type(conditions) == "table" and type(conditions.killRewardCategory) == "function" then
            local ok, category = pcall(conditions.killRewardCategory, zombie)
            if ok and (category == "special" or category == "boss") then
                payoutCategory = "special"
            end
        end
    end
    YeseMarketServer.RewardZombieKillForPlayer(killer, nil, payoutCategory)
end

local function notifyZombieKillReward(player, amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then
        return
    end
    local s2c = (P and P.S2C) or {}
    YeseMarketServer.SendToPlayer(player, s2c.Message or "Message", {
        key = "ZombieKillReward",
        params = { tostring(amount) },
        say = C.ZOMBIE_KILL_OVERHEAD_NOTIFY == true,
    })
end

-- R3 P1-03: Unified post-commit notification listener covers 10s batch flush,
-- OnSave/EveryOneMinute auto-save, and cross-currency/trade fold-in commits.
if WH_Currency and type(WH_Currency.onPendingCoinsCommitted) == "function" and not YeseMarketServer._pendingCoinsListenerRegistered then
    YeseMarketServer._pendingCoinsListenerRegistered = true
    WH_Currency.onPendingCoinsCommitted(function(accKey, committedAmt)
        if (committedAmt or 0) <= 0 or not YeseMarketServer.GetOnlinePlayerByKey then return end
        local prefix = tostring(C.PLAYER_KEY_PREFIX or "YeseMarketPlayer_")
        local onlinePlayer = YeseMarketServer.GetOnlinePlayerByKey(prefix .. tostring(accKey))
        if not onlinePlayer then return end
        notifyZombieKillReward(onlinePlayer, committedAmt)
        pcall(WH_Currency.syncClient, onlinePlayer)
        if YeseMarketServer.SendPlayerCoinsUpdate then
            YeseMarketServer.SendPlayerCoinsUpdate(onlinePlayer)
        elseif YeseMarketServer.SendPlayerState then
            YeseMarketServer.SendPlayerState(onlinePlayer)
        end
    end)
end

function YeseMarketServer.RewardZombieKillsForPlayer(player, killCount, deferState, rewardCategory)
    if not YeseMarketServer.IsPlayerObject(player) then
        return 0
    end

    killCount = YeseMarketServer.SafeInt(killCount, 1, 0, 1000)
    if killCount <= 0 then
        return 0
    end

    local amount = 0
    local rewardedKillCount = 0
    local special = rewardCategory == "special" and C.SPECIAL_ZOMBIE_KILL_MONEY_ENABLED == true
    local chance = special and C.SPECIAL_ZOMBIE_KILL_MONEY_CHANCE or C.ZOMBIE_KILL_MONEY_CHANCE
    local minimum = special and C.SPECIAL_ZOMBIE_KILL_MONEY_MIN or C.ZOMBIE_KILL_MONEY_MIN
    local maximum = special and C.SPECIAL_ZOMBIE_KILL_MONEY_MAX or C.ZOMBIE_KILL_MONEY_MAX
    for index = 1, killCount do
        if percentRoll(chance) then
            amount = amount + randomInt(minimum, maximum)
            rewardedKillCount = rewardedKillCount + 1
        end
    end

    if amount <= 0 then
        return 0
    end

    local _, okCredit, _, creditStatus = YeseMarketServer.AddCoins(player, amount, "zombie_kill", {
        deferredFlush = true,
        skipClientSync = true,
    })
    if not okCredit then
        return 0
    end
    attachZombieFlushTick()
    YeseMarketServer.QueueZombieKillRewardFlow(player, amount, rewardedKillCount)
    -- P1-02: Only notify arrival and push updated balance once persisted to disk.
    -- When creditStatus == "pending", notification fires in FlushZombieKillRewardFlows after commit.
    if creditStatus ~= "pending" then
        notifyZombieKillReward(player, amount)
        if not deferState then
            if YeseMarketServer.SendPlayerCoinsUpdate then
                YeseMarketServer.SendPlayerCoinsUpdate(player)
            else
                YeseMarketServer.SendPlayerState(player)
            end
        end
    end
    return amount
end

function YeseMarketServer.RewardZombieKillForPlayer(player, deferState, rewardCategory)
    return YeseMarketServer.RewardZombieKillsForPlayer(player, 1, deferState, rewardCategory)
end

-- P2-03: FlushZombieKillRewardFlows is dynamically attached only when flow batches or dirty coins exist.

function YeseMarketServer.GetOnlinePlayerByKey(targetKey)
    if YeseMarket and YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() and getSpecificPlayer then
        local localPlayer = getSpecificPlayer(0)
        if localPlayer and YeseMarketServer.PlayerKey(localPlayer) == targetKey then
            return localPlayer
        end
    end
    if not getOnlinePlayers then
        return nil
    end
    local players = getOnlinePlayers()
    if not players then
        return nil
    end
    for i = 0, players:size() - 1 do
        local onlinePlayer = players:get(i)
        if onlinePlayer and YeseMarketServer.PlayerKey(onlinePlayer) == targetKey then
            return onlinePlayer
        end
    end
    return nil
end

function YeseMarketServer.TransferCoins(player, args)
    if C.ALLOW_TRANSFERS ~= true then
        YeseMarketServer.Reply(player, "TransferDisabled")
        return
    end

    args = YeseMarketServer.CommandArgs(args)
    local targetName = YeseMarketServer.SafeTrimmedString(args.target, 64)
    local amountNumber = tonumber(args.amount)
    if targetName == ""
            or amountNumber == nil
            or amountNumber ~= amountNumber
            or amountNumber == math.huge
            or amountNumber == -math.huge
            or amountNumber ~= math.floor(amountNumber)
            or amountNumber < 1
            or amountNumber > MAX_ACCOUNT_BALANCE then
        YeseMarketServer.Reply(player, "TransferInvalid")
        return
    end

    local amount = amountNumber
    -- 转账手续费：费率大于 0 时向转出方额外收取，按转账金额比例向下取整（至少 1），
    -- 手续费由系统回收（记 transfer_fee 流水），收款方仍足额到账
    local feeRate = tonumber(C.TRANSFER_FEE_RATE) or 0
    local fee = 0
    if feeRate > 0 then
        fee = math.max(1, math.floor(amount * feeRate))
    end
    local totalDebit = amount + fee
    local senderKey = YeseMarketServer.PlayerKey(player)
    local targetKey = tostring(C.PLAYER_KEY_PREFIX or "YeseMarketPlayer_") .. targetName
    if not YeseMarketServer.HasExistingPlayerAccount(targetKey) then
        YeseMarketServer.Reply(player, "TransferPlayerNotFound")
        return
    end
    if targetKey == senderKey then
        YeseMarketServer.Reply(player, "TransferSelf")
        return
    end

    local senderAccKey = YeseMarketServer.PlayerName(player)
    local targetAccKey = YeseMarketServer.AccountNameFromKey(targetKey)
    if WH_Currency.isRecoveryLocked(senderAccKey) or WH_Currency.isRecoveryLocked(targetAccKey) then
        YeseMarketServer.Reply(player, "TransferInvalid")
        return
    end
    if YeseMarketServer.GetCoins(player) < totalDebit then
        YeseMarketServer.Reply(player, "NoMoney")
        return
    end
    if YeseMarketServer.CoinRoomByKey(targetKey) < amount then
        YeseMarketServer.Reply(player, "TransferTargetBalanceFull")
        return
    end

    local txStamp = zombieRewardFlowTimestamp() or 0
    local txTag = "transfer_" .. tostring(senderAccKey) .. "_" .. tostring(targetAccKey) .. "_" .. tostring(txStamp)
    local replyKey = "TransferInvalid"
    local txOk = WH_Storage.runBusinessTx({ senderAccKey, targetAccKey }, txTag, function()
        local okDebit, _, debitStatus = WH_Currency.debit(player, "coins", totalDebit, "transfer_out")
        if not okDebit then
            replyKey = "NoMoney"
            return debitStatus == "review" and "review" or "failed"
        end
        local okCredit, creditErr, creditStatus = WH_Currency.credit(targetAccKey, "coins", amount, "transfer_in")
        if not okCredit then
            replyKey = creditErr == "balance_full" and "TransferTargetBalanceFull" or "TransferInvalid"
            if creditStatus == "review" then
                return "review"
            end
            local okRefund, _, refStatus = WH_Currency.credit(player, "coins", totalDebit, "transfer_rollback")
            if not okRefund or refStatus == "review" then
                return "review"
            end
            return "failed"
        end
        return "ok"
    end)
    if not txOk then
        YeseMarketServer.Reply(player, replyKey)
        return
    end
    YeseMarketServer.RecordPlayerFlowByKey(senderKey, "out", "transfer", "", 1, amount, {
        peer = targetName,
    })
    if fee > 0 then
        YeseMarketServer.RecordPlayerFlowByKey(senderKey, "out", "transfer_fee", "", 1, fee, {
            peer = targetName,
        })
    end
    YeseMarketServer.RecordPlayerFlowByKey(targetKey, "in", "transfer", "", 1, amount, {
        peer = YeseMarketServer.PlayerName(player),
    })
    YeseMarketServer.Reply(player, "TransferSent", nil, { player = true })

    local onlineTarget = YeseMarketServer.GetOnlinePlayerByKey(targetKey)
    if onlineTarget then
        YeseMarketServer.Reply(onlineTarget, "TransferReceived", nil, { player = true })
    end
end
