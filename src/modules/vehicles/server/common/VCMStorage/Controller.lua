-- One durable archive per vehicle identity. World ModData projects active claims only.
if isClient() then return end
require "VCMStorage/Core"
require "VCMStorage/Json"
require "VCMStorage/Footprint"
require "VCMStorage/Eligibility"
require "VCMStorage/Store"
require "VCMStorage/Snapshot"
require "VCMStorage/Spawn"
require "VCMStorage/Fx"
local M = VCMStorage
local Store, Snapshot, Footprint, Json = M.Store, M.Snapshot, M.Footprint, M.Json
local Play = {}
M.Play = Play
local intents, busy, origins, originSqls, mutations, pendingScraps = {}, {}, {}, {}, {}, {}
local SCRAP_RETRY_INTERVAL_MS = 5000
local ready = false

local function tell(player, mode, why)
    if player and isServer() then
        sendServerCommand(player, "VCM", "storageResult", { mode = mode, ok = why == nil, why = why })
    end
end
local function log(event, id, user, why)
    local line = M.LOG_PREFIX .. event .. " claim=" .. tostring(id) .. " by=" .. tostring(user)
        .. (why and " reason=" .. tostring(why) or "")
    print(line)
    writeLog("VCMStorage", line)
end
local function equal(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do if not equal(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local function complete(s)
    return type(s) == "table" and not Snapshot.missing(s) and not s.scrapped and not s.released
end
local function identity(sql, script, key)
    if type(sql) ~= "number" or sql < 0 or type(script) ~= "string" or type(key) ~= "number" then return nil end
    return tostring(sql) .. ":" .. script .. ":" .. tostring(key)
end
local function indexOrigin(id, s)
    local k = identity(s.originSql, s.originScript, s.originKey)
    if k then
        originSqls[s.originSql] = true
        if origins[k] and origins[k] ~= id then origins[k] = false
        elseif origins[k] == nil then origins[k] = id end
    end
end
local function write(id, s)
    local ok, why = Store.write(id, s)
    if ok then indexOrigin(id, s) end
    return ok, why
end
local function project(id, rec, broadcast)
    VCM.dbByVehicleID[id] = rec and Json.copy(rec) or nil
    ModData.add("VCMByVehicleID", VCM.dbByVehicleID)
    if broadcast and isServer() then
        if rec then
            sendServerCommand("VCM", "updateClientClaimVehicle", VCM.claimProjection(id, rec))
        else
            sendServerCommand("VCM", "updateClientUnclaimVehicle", { VehicleID = id })
        end
    end
end
local function stateClaim(s, rec)
    s.claim = Json.copy(rec)
    s.claim.StorageState = (s.state == "PACKED" or s.state == "RECOVERING") and "PACKED" or nil
    s.claim.StorageUpdatedAt = getTimestamp()
end
local function stamp(vehicle, id, s)
    local md = vehicle:getModData()
    local gen = tonumber(s.recoveryGeneration) or 0
    local rev = tonumber(s.revision) or 0
    local identityChanged = md.VCMVehicleID ~= id or md.VCMRecoveryGeneration ~= gen or md.VCMArchiveRevision ~= rev
    md.VCMVehicleID, md.VCMRecoveryGeneration, md.VCMArchiveRevision = id, gen, rev
    if identityChanged and vehicle.transmitModData then vehicle:transmitModData() end
end
local function stampSnapshot(id, s)
    s.modData = s.modData or {}
    s.modData.VCMVehicleID = id
    s.modData.VCMRecoveryGeneration = tonumber(s.recoveryGeneration) or 0
    s.modData.VCMArchiveRevision = tonumber(s.revision) or 0
end
local function capture(vehicle, id, prev)
    local ok, s, status = pcall(Snapshot.capture, vehicle)
    if not ok or not complete(s) then
        log("SNAPSHOT_FAILED", id, "-", tostring(s))
        return nil, "SNAPSHOT_FAILED"
    end
    s.modData = Json.copy(s.modData or {})
    if prev then
        for _, k in ipairs({ "claim", "originSql", "originScript", "originKey", "entitySql",
            "recoveryGeneration", "revision", "state", "settled", "history", "packedBy",
            "archiveVersion", "mutationPending" }) do s[k] = Json.copy(prev[k]) end
    end
    s.archiveVersion = 1
    s.recoveryGeneration = math.max(tonumber(s.recoveryGeneration) or 0,
        tonumber(vehicle:getModData().VCMRecoveryGeneration) or 0)
    s.revision = tonumber(s.revision) or 0
    s.entitySql = vehicle:getSqlId()
    if not s.originSql then s.originSql, s.originScript, s.originKey = s.entitySql, s.script, s.keyId end
    stampSnapshot(id, s)
    return s, nil, status
end
local function changedBody(a, b)
    if not complete(b) then return true end
    for _, k in ipairs({ "script", "skin", "hsv", "rust", "blood", "engine", "keyId",
        "ignition", "keyName", "hotwired", "alarmed", "headlights", "parts", "modData" }) do
        if not equal(a[k], b[k]) then return true end
    end
    return false
end
local function changedInstalledParts(a, b)
    if not complete(b) then return true end
    for partId, part in pairs(a.parts) do
        local prior = b.parts[partId]
        if (part.item or false) ~= (prior and prior.item or false) then return true end
    end
    for partId, part in pairs(b.parts) do
        if part.item and not a.parts[partId] then return true end
    end
    return false
end
local function owner(player, id, admin)
    local rec = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if rec and not rec.PendingScrapConfirmed and not pendingScraps[id] and player
        and (rec.OwnerPlayerID == player:getUsername() or (admin and VCM.isFullAdmin(player))) then return rec end
end

-- A single startup migration: first canonical records, then the existing
-- claim IDs which can locate old overflow buckets exactly. No filesystem scan
-- or recurring migration. Preserve the old A/B copies as read-only evidence.
local function queuePendingScrap(id, rec, who, why)
    pendingScraps[id] = { at = getTimestampMs(), by = who or (rec and rec.OwnerPlayerID) or "-" }
    if rec then
        rec.PendingScrapConfirmed = true
        rec.PendingScrapAt = rec.PendingScrapAt or getTimestamp()
        rec.StorageState = nil
    end
    log("SCRAP_RETRY_QUEUED", id, who or (rec and rec.OwnerPlayerID) or "-", why or "WRITE_FAILED")
end

local function migrateRecord(id, s, world, mustWrite, recovered)
    local rec = world[id]
    if rec and rec.PendingScrapConfirmed and not s.scrapped then
        -- The server previously confirmed physical dismantling before a Store
        -- write failure/restart. Finalize SCRAPPED now instead of resurrecting.
        local ok, why = Play.retire(id, true)
        if ok then
            world[id] = nil
            indexOrigin(id, s)
            log("PENDING_SCRAP_FINALIZED", id, rec.OwnerPlayerID or "-")
            return true
        end
        if why ~= "CORRUPT" then
            queuePendingScrap(id, rec, rec.OwnerPlayerID, why)
        else
            log("PENDING_SCRAP_CORRUPT", id, rec.OwnerPlayerID or "-", why)
        end
        indexOrigin(id, s)
        return false
    end
    if s.scrapped or s.released then
        -- A detached archive is historical data, never an ownership source.
        -- Always drop any stale world ModData projection first, and sanitize
        -- older records that may still contain an embedded claim or flag.
        world[id] = nil
        indexOrigin(id, s)
        if s.claim ~= nil or s.packedBy ~= nil or s.mutationPending ~= nil or s.legacyNeedsSample ~= nil then
            s.claim, s.packedBy, s.mutationPending, s.legacyNeedsSample = nil, nil, nil, nil
            mustWrite = true
        end
        if mustWrite and not write(id, s) then return false end
        return true
    end
    if not s.archiveVersion then
        local savedClaim = s.claim
        if type(savedClaim) == "table" and type(savedClaim.OwnerPlayerID) == "string" then
            if rec and rec.OwnerPlayerID ~= savedClaim.OwnerPlayerID then
                log("ARCHIVE_OWNER_CONFLICT", id, "-", "ADMIN_REVIEW")
                return false
            end
            rec = savedClaim
        end
        if not rec then
            if complete(s) then log("LEGACY_ORPHAN", id, tostring(s.packedBy or "-"), "ADMIN_VERIFY_OWNER") end
            return false
        end
        if complete(s) and s.script ~= rec.CarModel then
            log("ARCHIVE_MODEL_CONFLICT", id, rec.OwnerPlayerID, "ADMIN_REVIEW")
            return false
        end
        local at = Store.recordedCar(s)
        s.entitySql = s.state == "UNPACKED" and at.car or nil
        s.originSql, s.originScript, s.originKey = s.originSql or at.car, s.originScript or s.script, s.originKey or s.keyId
        s.archiveVersion = 1
        s.revision = tonumber(s.revision) or 0
        s.recoveryGeneration = tonumber(s.recoveryGeneration) or 0
        s.legacyNeedsSample = s.state == "UNPACKED" and true or nil
        if s.state ~= "UNPACKED" and s.state ~= "PACKED" then s.state = "RECOVERING" end
        if s.state == "PACKED" and s.settled ~= true then s.state = "RECOVERING" end
        -- A newer world PACKED marker with an older UNPACKED body needs force,
        -- not ordinary summon; never claim that the older body is current.
        if world[id] and world[id].StorageState == "PACKED" and s.state == "UNPACKED" then
            s.state, s.settled = "RECOVERING", nil
        end
        stateClaim(s, rec)
        stampSnapshot(id, s)
        mustWrite = true
    elseif type(s.claim) ~= "table" or type(s.claim.OwnerPlayerID) ~= "string" then
        log("ARCHIVE_OWNER_INVALID", id, "-", "ADMIN_REVIEW")
        return false
    elseif not complete(s) and rec and rec.StorageState == "PACKED" and s.legacyNeedsSample
        and s.claim.OwnerPlayerID == rec.OwnerPlayerID and s.state == "UNPACKED" then
        -- The bad migration erased the stored marker. Preserve the known
        -- ownership and recovery eligibility even if the body is unavailable.
        s.state, s.settled = "RECOVERING", nil
        stateClaim(s, s.claim)
        mustWrite = true
    end
    if mustWrite then
        local ok, why = write(id, s)
        if not ok then log("MIGRATION_WRITE_FAILED", id, "-", why or "WRITE_FAILED"); return false end
    end
    indexOrigin(id, s)
    world[id] = Json.copy(s.claim)
    if s.mutationPending then
        world[id].MutationPending = true
        log("MUTATION_RECONCILE_REQUIRED", id, s.claim and s.claim.OwnerPlayerID or "-", "INTERRUPTED_ACTION")
    else
        world[id].MutationPending = nil
    end
    if recovered then log("LEGACY_AB_RECOVERED", id, s.claim.OwnerPlayerID, s.state) end
    if not complete(s) and s.claim.StorageState == "PACKED" then
        log("PACKED_BODY_MISSING", id, s.claim.OwnerPlayerID, "NO_SNAPSHOT")
    end
    return true
end

function Play.initialize()
    ready = false
    origins, originSqls, mutations, pendingScraps = {}, {}, {}, {}
    local world = VCM.dbByVehicleID
    local seen, migrated, recovered = {}, 0, 0
    for b = 0, Store.BUCKETS - 1 do
        local records, why, repaired = Store.records(b)
        if records then
            for id, s in pairs(records) do
                seen[id] = true
                local fixed = repaired and repaired[id]
                if migrateRecord(id, s, world, fixed, fixed) and fixed then recovered = recovered + 1 end
            end
        else log("ARCHIVE_BUCKET_UNREADABLE", b, "-", why) end
    end
    -- Snapshot the keys before projection updates; do not mutate the table
    -- while walking it. Unknown legacy orphans still require verified owner.
    local pending = {}
    for id in pairs(world) do
        if type(id) == "number" and not seen[id] then pending[#pending + 1] = id end
    end
    for _, id in ipairs(pending) do
        local rec = world[id]
        local old, why, fixed = Store.readLegacy(id)
        if old then
            if migrateRecord(id, old, world, true, fixed) then
                migrated = migrated + 1
                if fixed then recovered = recovered + 1 end
            end
        elseif why == "NO_SNAPSHOT" then
            if rec.PendingScrapConfirmed then
                local ok, rwhy = Play.retire(id, true)
                if ok then
                    world[id] = nil
                    log("PENDING_SCRAP_FINALIZED", id, rec.OwnerPlayerID or "-")
                elseif rwhy ~= "CORRUPT" then
                    queuePendingScrap(id, rec, rec.OwnerPlayerID, rwhy)
                end
            else
                local packed = rec.StorageState == "PACKED"
                local s = { archiveVersion = 1, state = packed and "RECOVERING" or "UNPACKED",
                    settled = not packed, recoveryGeneration = 0, revision = 0,
                    claim = Json.copy(rec), legacyNeedsSample = true }
                stateClaim(s, rec)
                if write(id, s) then world[id] = Json.copy(s.claim)
                else log("CLAIM_MIGRATION_FAILED", id, rec.OwnerPlayerID, "WRITE_FAILED") end
                if packed then log("PACKED_BODY_MISSING", id, rec.OwnerPlayerID, "NO_SNAPSHOT") end
            end
        else
            log("LEGACY_ARCHIVE_UNREADABLE", id, rec.OwnerPlayerID, why)
        end
    end
    Store.finishIndex()
    ModData.add("VCMByVehicleID", world)
    ready = true
    local pendingReconcile = 0
    for _, rec in pairs(world) do
        if type(rec) == "table" and rec.MutationPending == true then
            pendingReconcile = pendingReconcile + 1
        end
    end
    log("ARCHIVE_MIGRATION_DONE", "-", "-", "legacy=" .. tostring(migrated)
        .. " abRecovered=" .. tostring(recovered)
        .. " pendingReconcile=" .. tostring(pendingReconcile))
end

function Play.persistClaim(id, rec)
    if pendingScraps[id] or (VCM.dbByVehicleID and VCM.dbByVehicleID[id] and VCM.dbByVehicleID[id].PendingScrapConfirmed) then
        return false, "SCRAP_PENDING"
    end
    local s, why = Store.read(id)
    if not s or s.scrapped or s.released or s.mutationPending or not s.archiveVersion or not s.claim
        or s.claim.OwnerPlayerID ~= rec.OwnerPlayerID then return false, why or "STORAGE_CONFLICT" end
    local claim = Json.copy(rec)
    claim.StorageState = s.claim and s.claim.StorageState or nil
    claim.StorageUpdatedAt = s.claim and s.claim.StorageUpdatedAt or nil
    if equal(s.claim, claim) then return true end
    s.claim = claim
    return write(id, s)
end

local function matchingOrigin(vehicle)
    if not ready or not vehicle.getSqlId then return nil end
    local sql = vehicle:getSqlId()
    if not originSqls[sql] or not vehicle.getKeyId or not vehicle.getScriptName then return nil end
    return origins[identity(sql, vehicle:getScriptName(), vehicle:getKeyId()) or ""]
end
function Play.hasOriginConflict(vehicle)
    if not vehicle then return false end
    local md = vehicle:getModData()
    if type(md and md.VCMVehicleID) == "number" then return false end
    return matchingOrigin(vehicle) == false
end
function Play.resolveClaimID(vehicle)
    if not vehicle then return nil end
    local md = vehicle:getModData()
    local id = md and md.VCMVehicleID
    if type(id) == "number" then return id end
    local origin = matchingOrigin(vehicle)
    if type(origin) == "number" then return origin end
    return nil
end
function Play.isMutationPending(id)
    if type(id) ~= "number" then return false end
    if pendingScraps[id] then return true end
    local rec = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if rec and (rec.PendingScrapConfirmed or rec.MutationPending) then return true end
    local st = Store.status(id)
    return st and st.mutationPending == true or false
end
function Play.isStaleVehicle(vehicle)
    if not ready or not vehicle then return false end
    local md = vehicle:getModData()
    local id = md.VCMVehicleID
    local st = type(id) == "number" and Store.status(id) or nil
    if not st then
        local origin = matchingOrigin(vehicle)
        if origin then
            st = Store.status(origin)
            if st and st.scrapped then return true end
            if st and st.archiveVersion and st.hasSnapshot and not st.released
                and (st.state ~= "UNPACKED" or st.recoveryGeneration > 0) then return true end
        end
        return false
    end
    if st.scrapped then return true end
    local generation = tonumber(md.VCMRecoveryGeneration) or 0
    if st.released then return generation < st.recoveryGeneration end
    if st.archiveVersion then
        if st.hasSnapshot and st.state ~= "UNPACKED" then return true end
        if generation ~= st.recoveryGeneration and not (st.legacyNeedsSample and not st.hasSnapshot) then return true end
        if st.entitySql and vehicle:getSqlId() ~= st.entitySql then return true end
        return false -- same-incarnation old asset state is fenced, not auto-deleted
    end
    local expected = st.recoveryGeneration
    if st.state == "PACKED" and not st.settled then expected = st.priorRecoveryGeneration or expected end
    return generation < expected
end

function Play.canInteract(vehicle)
    if Play.isStaleVehicle(vehicle) then return false end
    if not ready or not vehicle then return true end
    local id = vehicle:getModData().VCMVehicleID
    local st = type(id) == "number" and Store.status(id)
    if not st then
        local origin = matchingOrigin(vehicle)
        local original = origin and Store.status(origin)
        if original and original.archiveVersion and original.hasSnapshot and not original.released then return false end
    end
    if st and st.archiveVersion and not st.released then
        if (tonumber(vehicle:getModData().VCMArchiveRevision) or 0) < (st.revision or 0) then return false end
        if st.mutationPending and not mutations[id] then return false end
    end
    return true
end

function Play.allocateID(vehicle)
    if not ready then return nil end
    -- Integers remain exact in Lua's double representation; SQL IDs alone
    -- are reusable. Keep every existing legacy ID and probe only on creation.
    local id = math.floor(getTimestamp()) * 1000000 + math.abs(vehicle:getSqlId()) % 1000000
    while VCM.dbByVehicleID[id] or Store.status(id) do id = id + 1 end
    return id
end

function Play.createClaim(vehicle, id, rec)
    if not ready then return false, "BUSY" end
    local prev, why = Store.read(id)
    if not prev and why ~= "NO_SNAPSHOT" then return false, why end
    if prev and (prev.scrapped or not prev.released) then return false, "STORAGE_CONFLICT" end
    local s, err, status = capture(vehicle, id, prev)
    if not s then return false, err end
    for k, v in pairs(status or {}) do rec[k] = v end
    s.released, s.scrapped = nil, nil
    s.state, s.settled = "UNPACKED", true
    if prev then s.recoveryGeneration = (tonumber(prev.recoveryGeneration) or 0) + 1 end
    stateClaim(s, rec)
    stampSnapshot(id, s)
    local ok, werr = write(id, s)
    if ok then
        stamp(vehicle, id, s)
        rec.StorageUpdatedAt = s.claim.StorageUpdatedAt
    end
    return ok, werr
end

-- Existing state refresh is the only recurring sampling entry. The summary
-- comes from the same part traversal as the recovery snapshot.
function Play.refresh(vehicle, includeStatus, changedPart)
    local id = vehicle:getModData().VCMVehicleID
    local rec = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if not ready or not rec or rec.PendingScrapConfirmed or pendingScraps[id] or busy[id] or not Play.canInteract(vehicle) then return false end
    local prev = Store.read(id)
    if not prev or prev.scrapped or prev.released or not prev.archiveVersion or prev.state ~= "UNPACKED"
        or not prev.claim or prev.claim.OwnerPlayerID ~= rec.OwnerPlayerID then return false end
    if prev.mutationPending and not mutations[id] then return false end
    local s, status
    local full = includeStatus or changedPart ~= nil or not complete(prev) or prev.legacyNeedsSample or prev.mutationPending
    if full then
        local captured, err, sampled = capture(vehicle, id, prev)
        if not captured then return false end
        s, status = captured, sampled
    else
        s = Json.copy(prev)
        local fuel, tankId, amount = Snapshot.fuelStatus(vehicle)
        status = fuel
        if tankId and s.parts[tankId] and s.parts[tankId].amount ~= nil then
            s.parts[tankId].amount = amount
            if s.parts[tankId].modData and s.parts[tankId].modData.contentAmount ~= nil then
                s.parts[tankId].modData.contentAmount = amount
            end
        end
    end
    local before = Json.copy(rec)
    local delta = VCM.getVehicleStateSnapshot(vehicle, id, full or status ~= nil, changedPart, status or {})
    if delta then VCM.updateVehicleState(delta) end
    local body = changedBody(s, prev)
    local pending = prev.mutationPending
    s.mutationPending = nil
    if pending or changedInstalledParts(s, prev) then s.revision = (tonumber(prev.revision) or 0) + 1 end
    stampSnapshot(id, s)
    s.claim = Json.copy(rec)
    if body or pending or not equal(prev.claim, s.claim) or prev.legacyNeedsSample then
        local ok, err = write(id, s)
        if not ok then
            VCM.dbByVehicleID[id] = before
            log("REFRESH_WRITE_FAILED", id, rec.OwnerPlayerID, err)
            return false
        end
        if body or pending or prev.legacyNeedsSample then stamp(vehicle, id, s) end
    end
    mutations[id] = nil
    if delta then sendServerCommand("VCM", "updateClientVehicleState", delta) end
    return delta ~= nil or body or pending == true
end

-- Only actions which can move recoverable assets out of the car need a durable
-- pre-operation marker. After a process crash, never guess whether transfer committed.
function Play.beginMutation(vehicle, allowMissingSnapshot)
    if not vehicle or not Play.canInteract(vehicle) then return false end
    if Play.hasOriginConflict(vehicle) then
        log("MUTATION_BLOCKED_ORIGIN_CONFLICT", "-", "-", tostring(vehicle.getSqlId and vehicle:getSqlId() or "-"))
        return false
    end
    local id = Play.resolveClaimID(vehicle)
    local rec = id and VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if not id or not rec then return true end
    if rec.PendingScrapConfirmed or pendingScraps[id] or busy[id] then return false end

    local s, why = Store.read(id)
    if not s then
        if why == "CORRUPT" then
            log("MUTATION_BLOCKED_CORRUPT", id, rec.OwnerPlayerID or "-", "CORRUPT")
            return false
        end
        if not allowMissingSnapshot or why ~= "NO_SNAPSHOT" then
            return false
        end
        -- Destructive salvage on a genuinely missing-archive legacy claim:
        -- try capturing a fresh snapshot first; if capture fails, fence with a
        -- minimal UNPACKED placeholder so dismantling is not permanently blocked.
        local captured = capture(vehicle, id, nil)
        if captured then
            s = captured
            s.state, s.settled = "UNPACKED", true
        else
            s = {
                archiveVersion = 1,
                state = "UNPACKED",
                settled = true,
                recoveryGeneration = tonumber(vehicle:getModData().VCMRecoveryGeneration) or 0,
                revision = tonumber(vehicle:getModData().VCMArchiveRevision) or 0,
                entitySql = vehicle.getSqlId and vehicle:getSqlId() or nil,
                legacyNeedsSample = true,
            }
        end
        stateClaim(s, rec)
        s.mutationPending = true
        if not write(id, s) then return false end
        mutations[id] = true
        return true
    end

    if not complete(s) or s.legacyNeedsSample then
        Play.refresh(vehicle, true)
        s, why = Store.read(id)
        if not s then
            if why == "CORRUPT" then log("MUTATION_BLOCKED_CORRUPT", id, rec.OwnerPlayerID or "-", "CORRUPT") end
            return false
        end
    end

    if s.scrapped or s.released or s.state ~= "UNPACKED" or s.mutationPending or not s.claim
        or s.claim.OwnerPlayerID ~= rec.OwnerPlayerID then
        return false
    end
    if not complete(s) and not allowMissingSnapshot then
        return false
    end

    s.mutationPending = true
    if not write(id, s) then return false end
    mutations[id] = true
    return true
end

function Play.abortMutation(vehicle)
    if not vehicle then return false end
    local id = Play.resolveClaimID(vehicle)
    if type(id) ~= "number" or not mutations[id] then return false end
    local s = Store.read(id)
    if s and not s.scrapped and not s.released and s.mutationPending then
        s.mutationPending = nil
        if not write(id, s) then return false end
    end
    mutations[id] = nil
    return true
end

local function placement(player, args, scriptName)
    local x, y, z, dir = args.x, args.y, args.z, args.dir
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number"
        or x ~= math.floor(x) or y ~= math.floor(y) or z ~= math.floor(z)
        or (dir ~= "N" and dir ~= "E" and dir ~= "S" and dir ~= "W") then return nil, "BAD_POSITION" end
    local dx, dy = player:getX() - x, player:getY() - y
    if math.floor(player:getZ()) ~= z or dx * dx + dy * dy > M.PACK_RANGE * M.PACK_RANGE then return nil, "TOO_FAR" end
    local square = getCell():getGridSquare(x, y, z)
    if not square then return nil, "UNLOADED" end
    local script = type(scriptName) == "string" and getScriptManager():getVehicle(scriptName) or nil
    if not script then return nil, "SCRIPT_MISSING" end
    local why = Footprint.clear(script, x, y, z, dir)
    if why then return nil, why end
    return square
end
local function currentlyLoaded(id)
    local matched = {}
    local cell = getCell()
    local vehicles = cell and cell:getVehicles()
    if not vehicles then return matched end
    local it = vehicles:iterator()
    while it:hasNext() do
        local vehicle = it:next()
        local stamped = vehicle:getModData().VCMVehicleID
        local other = type(stamped) == "number" and Store.status(stamped)
        if not vehicle:isRemovedFromWorld() and (stamped == id or (not other and matchingOrigin(vehicle) == id)) then
            matched[#matched + 1] = vehicle
        end
    end
    return matched
end
local function hasLiveLoadedVehicle(id)
    for _, vehicle in ipairs(currentlyLoaded(id)) do
        if not Play.isStaleVehicle(vehicle) then
            return true
        end
    end
    return false
end
local function safeRemove(vehicle)
    for seat = 0, vehicle:getMaxPassengers() - 1 do if vehicle:getCharacter(seat) then return false, "OCCUPIED" end end
    if vehicle:getVehicleTowing() or vehicle:getVehicleTowedBy() then return false, "TOWING" end
    local animals = vehicle:getAnimals()
    if animals and animals:size() > 0 then return false, "ANIMALS" end
    return true
end
local function remove(vehicle)
    local ok = pcall(function() vehicle:permanentlyRemove() end)
    return ok and vehicle:isRemovedFromWorld()
end
local function publishState(id, s)
    project(id, s.claim)
    if isServer() then
        sendServerCommand("VCM", "updateClientStorageState", { VehicleID = id,
            StorageState = s.claim.StorageState or "WORLD", StorageUpdatedAt = s.claim.StorageUpdatedAt })
    end
end
local function reserve(id, s, rec, old)
    local gen = tonumber(s.recoveryGeneration) or 0
    for _, vehicle in ipairs(old) do gen = math.max(gen, tonumber(vehicle:getModData().VCMRecoveryGeneration) or 0) end
    s.archiveVersion, s.state, s.settled = 1, "RECOVERING", nil
    s.legacyNeedsSample = nil
    s.recoveryGeneration = gen + 1
    s.revision = (tonumber(s.revision) or 0) + 1
    s.entitySql = nil
    stateClaim(s, rec)
    stampSnapshot(id, s)
    return write(id, s)
end
local function finish(id, s, rec, state)
    s.state, s.settled = state, true
    stateClaim(s, rec)
    if not write(id, s) then return false end
    publishState(id, s)
    return true
end
local function fail(player, mode, id, why)
    busy[id] = nil
    tell(player, mode, why)
    log("OPERATION_FAILED", id, player:getUsername(), why)
    return false
end
function Play.intent(player, args)
    local id = type(args) == "table" and args.vehicle or nil
    if player and type(id) == "number" then intents[player:getUsername()] = { id = id, untilMs = getTimestampMs() + 60000 } end
end
function Play.pack(player, vehicle)
    if not ready or not player or not vehicle then return false end
    if isServer() then
        local it = intents[player:getUsername()]
        intents[player:getUsername()] = nil
        if not it or it.id ~= vehicle:getId() or it.untilMs < getTimestampMs() then tell(player, "pack", "NO_INTENT"); return false end
    end
    local id = vehicle:getModData().VCMVehicleID
    local rec = type(id) == "number" and owner(player, id, true)
    if not rec then tell(player, "pack", "NOT_OWNER"); return false end
    if busy[id] then tell(player, "pack", "BUSY"); return false end
    local prev, why = Store.read(id)
    if not prev or prev.state ~= "UNPACKED" or prev.mutationPending or not Play.canInteract(vehicle)
        or not prev.claim or prev.claim.OwnerPlayerID ~= rec.OwnerPlayerID then
        tell(player, "pack", why or "STORAGE_CONFLICT"); return false
    end
    why = M.Eligibility.vehicleWhyNot(player, vehicle)
    if why then tell(player, "pack", why); return false end
    local s, err = capture(vehicle, id, prev)
    if not s then tell(player, "pack", err); return false end
    local at = { x = vehicle:getX(), y = vehicle:getY(), z = vehicle:getZ(), style = 1 }
    s.packedBy = player:getUsername()
    s.history = { { t = getTimestampMs(), ev = "PACKED", by = s.packedBy,
        x = at.x, y = at.y, z = at.z, car = vehicle:getSqlId() } }
    busy[id] = true
    if not reserve(id, s, rec, { vehicle }) then return fail(player, "pack", id, "WRITE_FAILED") end
    publishState(id, s)
    if not remove(vehicle) then return fail(player, "pack", id, "REMOVE_UNCERTAIN") end
    if not finish(id, s, rec, "PACKED") then return fail(player, "pack", id, "WRITE_FAILED") end
    busy[id] = nil
    if MML_Server and type(MML_Server.confirmedVehicleStorage)=="function" then
        local ok,err=pcall(MML_Server.confirmedVehicleStorage,player)
        if not ok then print("[MewrenMainline] storage-event error: "..tostring(err)) end
    end
    M.Fx.broadcast("pack", at)
    tell(player, "pack")
    log("PACKED", id, player:getUsername())
    return true
end

-- One reconstruction transaction. Persist the next generation BEFORE deletion.
-- A failure leaves a reusable archive; ordinary summon alone requires PACKED.
local function rebuild(player, args, mode)
    local id = type(args) == "table" and args.VehicleID or nil
    local rec = type(id) == "number" and owner(player, id, mode == "summon")
    if not ready or not rec then tell(player, mode, "NOT_OWNER"); return false end
    if busy[id] then tell(player, mode, "BUSY"); return false end
    local prev, why = Store.read(id)
    if not prev or prev.scrapped or prev.released or not prev.archiveVersion then
        local reason = why or "NO_SNAPSHOT"
        log("RECOVERY_REJECTED", id, player:getUsername(), reason)
        tell(player, mode, reason); return false
    end
    if not prev.claim or prev.claim.OwnerPlayerID ~= rec.OwnerPlayerID then tell(player, mode, "NOT_OWNER"); return false end
    if prev.mutationPending then tell(player, mode, "UNCERTAIN"); return false end
    if mode == "summon" and prev.state ~= "PACKED" then
        local reason = complete(prev) and "NOT_PACKED" or "NO_SNAPSHOT"
        log("RECOVERY_REJECTED", id, player:getUsername(), reason)
        tell(player, mode, reason); return false
    end
    local old = currentlyLoaded(id)
    local source, ambiguous
    for _, vehicle in ipairs(old) do
        local safe, reason = safeRemove(vehicle)
        if not safe then tell(player, mode, reason); return false end
        if Play.canInteract(vehicle) then
            if source then ambiguous = true else source = vehicle end
        end
    end
    local s = prev
    if source and not ambiguous and (prev.state == "UNPACKED" or not complete(prev)) then
        local fresh, err = capture(source, id, prev)
        if not fresh then tell(player, mode, err); return false end
        s = fresh
    end
    if not complete(s) then
        log("RECOVERY_REJECTED", id, player:getUsername(), "NO_SNAPSHOT")
        tell(player, mode, "NO_SNAPSHOT"); return false
    end
    local square, reason = placement(player, args, s.script)
    if not square then tell(player, mode, reason); return false end
    busy[id] = true
    if not reserve(id, s, rec, old) then return fail(player, mode, id, "WRITE_FAILED") end
    publishState(id, s)
    for _, vehicle in ipairs(old) do
        if not remove(vehicle) then return fail(player, mode, id, "REMOVE_UNCERTAIN") end
    end
    local ok, vehicle, err = pcall(M.Spawn.spawn, s, square, args.dir, {})
    if not ok or not vehicle then return fail(player, mode, id, not ok and "SPAWN_UNCERTAIN" or err or "BLOCKED") end
    local md = vehicle:getModData()
    if md.VCMVehicleID ~= id or md.VCMRecoveryGeneration ~= s.recoveryGeneration then
        remove(vehicle)
        return fail(player, mode, id, "IDENTITY_UNCERTAIN")
    end
    s.entitySql = vehicle:getSqlId()
    local updated = Json.copy(rec)
    updated.LastLocationX, updated.LastLocationY, updated.LastLocationZ =
        math.floor(vehicle:getX()), math.floor(vehicle:getY()), math.floor(vehicle:getZ())
    updated.LastLocationUpdateDateTime = getTimestamp()
    s.history = { { t = getTimestampMs(), ev = "UNPACKED", by = player:getUsername(),
        x = updated.LastLocationX, y = updated.LastLocationY, z = updated.LastLocationZ, car = s.entitySql } }
    if not finish(id, s, updated, "UNPACKED") then
        remove(vehicle)
        return fail(player, mode, id, "WRITE_FAILED")
    end
    busy[id] = nil
    if isServer() then sendServerCommand("VCM", "updateClientClaimVehicle", VCM.claimProjection(id, s.claim)) end
    M.Fx.broadcast("unpack", { x = updated.LastLocationX, y = updated.LastLocationY, z = updated.LastLocationZ, style = 1 })
    tell(player, mode)
    log(mode == "force" and "FORCE_RECOVERED" or "SUMMONED", id, player:getUsername())
    if mode == "summon" and MML_Server and type(MML_Server.confirmedVehicleSummon)=="function" then
        local ok,err=pcall(MML_Server.confirmedVehicleSummon,player)
        if not ok then print("[MewrenMainline] summon-event error: "..tostring(err)) end
    end
    return true
end
function Play.summon(player, args) return rebuild(player, args, "summon") end
function Play.forceRestore(player, args) return rebuild(player, args, "force") end
function Play.hasPackedSnapshot(id)
    local st = type(id) == "number" and Store.status(id)
    return st and not st.scrapped and not st.released and (st.state == "PACKED" or st.state == "RECOVERING") or false
end

-- Detach the player relationship without deleting the vehicle archive.
-- The snapshot body remains available for historical/admin diagnostics only;
-- scrapped/released flags and the missing claim make it non-recoverable.
function Play.retire(id, scrapped)
    local s, why = Store.read(id)
    local now = getTimestampMs()
    if not s then
        if why == "NO_SNAPSHOT" and scrapped then
            s = {
                archiveVersion = 1,
                recoveryGeneration = 0,
                revision = 0,
                history = {},
            }
        else
            return false, why
        end
    end

    -- Never let an ordinary RELEASED unclaim (player or expiry) overwrite an
    -- active mutationPending reconciliation or a confirmed pending scrap.
    local rec = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if not scrapped and (s.mutationPending or pendingScraps[id] or (rec and (rec.PendingScrapConfirmed or rec.MutationPending))) then
        return false, "UNCERTAIN"
    end

    -- SCRAPPED is an irreversible terminal state; never downgrade to RELEASED.
    local detachAsScrapped = s.scrapped == true or scrapped == true
    local event = detachAsScrapped and "SCRAPPED" or "RELEASED"

    local alreadyClean = s.archiveVersion == 1
        and s.state == event
        and ((detachAsScrapped and s.scrapped == true and s.released == nil)
            or (not detachAsScrapped and s.scrapped == nil and s.released == true))
        and s.settled == true
        and s.claim == nil
        and s.packedBy == nil
        and s.mutationPending == nil
        and s.legacyNeedsSample == nil
    if alreadyClean then
        mutations[id] = nil
        return true
    end

    s.archiveVersion = 1
    s.state = event
    if detachAsScrapped then
        s.scrapped, s.released = true, nil
    else
        s.scrapped, s.released = nil, true
    end
    s.settled = true
    s.mutationPending = nil
    s.legacyNeedsSample = nil

    -- claim is the active ownership link. Remove it; retain parts, condition,
    -- model, position, and prior history in the durable archive.
    s.claim = nil
    s.packedBy = nil
    s.detachedAt = s.detachedAt or now
    s.detachedReason = event
    s.history = type(s.history) == "table" and s.history or {}
    local last = s.history[#s.history]
    if not last or last.ev ~= event then
        s.history[#s.history + 1] = { t = now, ev = event, car = s.entitySql }
    end

    local ok, err = write(id, s)
    if not ok then return false, err end
    -- Store.write alternates A/B copies with read-back verification and
    -- monotonic generation numbers; a second write mirrors the detached
    -- archive to the other copy. Even if the mirror fails, the newest
    -- verified copy already fences all recovery operations on restart.
    local mirrored, mirrorWhy = write(id, s)
    if not mirrored then log("ARCHIVE_MIRROR_FAILED", id, "-", mirrorWhy or "WRITE_FAILED") end
    mutations[id] = nil
    return true
end
function Play.retireSalvagedClaim(vehicle, player, preIdentity)
    if not vehicle or not vehicle:isRemovedFromWorld() then return false end
    if Play.hasOriginConflict(vehicle) then
        log("SCRAP_REJECTED_ORIGIN_CONFLICT", "-", player and player:getUsername() or "-")
        return false
    end
    local md = vehicle:getModData()
    local id = Play.resolveClaimID(vehicle)
    if type(id) ~= "number" then return true end
    local rec = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    local st = Store.status(id)
    if not rec and not st then return true end
    local who = player and player:getUsername() or (rec and rec.OwnerPlayerID) or "-"

    -- Verify pre- and post-removal vehicle identity & recovery generation so a
    -- stale previous-generation entity (e.g., left behind after forceRestore)
    -- can never scrap or detach a newer active incarnation of the same claim ID.
    if type(preIdentity) ~= "table" or preIdentity.wasPresent ~= true then
        log("SCRAP_REJECTED_NO_PRE_PROOF", id, who)
        return false
    end
    local postGen = tonumber(md and md.VCMRecoveryGeneration) or 0
    local postSql = vehicle.getSqlId and vehicle:getSqlId() or nil
    if type(preIdentity) == "table" then
        if preIdentity.runtimeId ~= nil and vehicle.getId and vehicle:getId() ~= preIdentity.runtimeId then
            log("SCRAP_REJECTED_IDENTITY_MISMATCH", id, who, "RUNTIME_ID")
            return false
        end
        if preIdentity.claimId ~= nil and id ~= preIdentity.claimId then
            log("SCRAP_REJECTED_IDENTITY_MISMATCH", id, who, "CLAIM_ID")
            return false
        end
        if preIdentity.generation ~= nil and postGen ~= preIdentity.generation then
            log("SCRAP_REJECTED_IDENTITY_MISMATCH", id, who, "GENERATION")
            return false
        end
        if preIdentity.entitySql ~= nil and postSql ~= nil and postSql ~= preIdentity.entitySql then
            log("SCRAP_REJECTED_IDENTITY_MISMATCH", id, who, "ENTITY_SQL")
            return false
        end
    end

    if st and st.archiveVersion and not st.scrapped then
        if st.state == "PACKED" or st.state == "RECOVERING" or (rec and rec.StorageState == "PACKED") then
            log("SCRAP_REJECTED_STORED", id, who, st.state or "PACKED")
            return false
        end
        if postGen ~= (st.recoveryGeneration or 0) and not (st.legacyNeedsSample and not st.hasSnapshot) then
            log("SCRAP_REJECTED_STALE_GENERATION", id, who, tostring(postGen) .. "!=" .. tostring(st.recoveryGeneration or 0))
            return false
        end
        if st.entitySql and postSql and postSql ~= st.entitySql then
            log("SCRAP_REJECTED_STALE_ENTITY", id, who, tostring(postSql) .. "!=" .. tostring(st.entitySql))
            return false
        end
    end

    if hasLiveLoadedVehicle(id) then
        log("SCRAP_REJECTED_LIVE_ENTITY_EXISTS", id, who)
        return false
    end

    local ok, why = Play.retire(id, true)
    if not ok then
        log("SCRAP_RECORD_FAILED", id, who, why or "WRITE_FAILED")
        if rec and why ~= "CORRUPT" then
            -- Entity removal is already confirmed. Persist the confirmed-scrap
            -- marker in ModData so restart finalizes it, hide it from clients
            -- immediately, and retry the Store write automatically in OnTick.
            queuePendingScrap(id, rec, who, why)
            ModData.add("VCMByVehicleID", VCM.dbByVehicleID)
            if isServer() then
                sendServerCommand("VCM", "updateClientUnclaimVehicle", {
                    VehicleID = id,
                    OwnerPlayerID = rec.OwnerPlayerID,
                })
            end
        end
        return false
    end
    pendingScraps[id] = nil
    if not rec then return true end
    rec.PendingScrapConfirmed = nil
    rec.PendingScrapAt = nil
    rec.StorageState = nil
    return VCM.unclaimVehicle(nil, id, true)
end

function Play.retryPendingScraps(forceNow)
    if not ready then return 0 end
    local now = getTimestampMs()
    local ids = {}
    for id in pairs(pendingScraps) do ids[#ids + 1] = id end
    local finalized = 0
    for _, id in ipairs(ids) do
        local entry = pendingScraps[id]
        if entry and (forceNow or now - (entry.lastTry or 0) >= SCRAP_RETRY_INTERVAL_MS) then
            entry.lastTry = now
            local ok, why = Play.retire(id, true)
            if ok then
                pendingScraps[id] = nil
                local rec = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
                if rec then
                    rec.PendingScrapConfirmed = nil
                    rec.PendingScrapAt = nil
                    rec.StorageState = nil
                    VCM.unclaimVehicle(nil, id, true)
                end
                finalized = finalized + 1
                log("SCRAP_RETRY_SUCCEEDED", id, entry.by or "-")
            elseif why == "CORRUPT" then
                pendingScraps[id] = nil
                log("SCRAP_RETRY_ABORTED_CORRUPT", id, entry.by or "-", why)
            end
        end
    end
    return finalized
end

-- Administrator verifies an old orphan against historical claim logs.
function Play.adoptLegacy(player, args)
    if not player or not VCM.isFullAdmin(player) or type(args) ~= "table" then return false end
    local id, name = args.VehicleID, args.OwnerPlayerID
    if type(id) ~= "number" or type(name) ~= "string" or name == "" or VCM.dbByVehicleID[id] then return false end
    local s, why = Store.read(id)
    if not s and why == "NO_SNAPSHOT" then s = Store.readLegacy(id) end
    if not complete(s) or s.archiveVersion then return false end
    local at = Store.recordedCar(s)
    s.originSql, s.originScript, s.originKey = at.car, s.script, s.keyId
    s.archiveVersion, s.state, s.settled = 1, "RECOVERING", nil
    s.revision = tonumber(s.revision) or 0
    local rec = { OwnerPlayerID = name, CarModel = s.script, ClaimDateTime = getTimestamp() }
    rec.LastLocationX, rec.LastLocationY, rec.LastLocationZ = at.x, at.y, at.z
    rec.LastOwnerSeenAt = getTimestamp()
    local days = tonumber(VCM.getSetting("ClaimRetentionDays")) or 0
    rec.ClaimExpiresAt = days > 0 and rec.LastOwnerSeenAt + days * 86400 or 0
    stateClaim(s, rec)
    stampSnapshot(id, s)
    if not write(id, s) then return false end
    project(id, s.claim, true)
    VCM.indexExpiryClaim(id, name)
    log("LEGACY_ADOPTED", id, player:getUsername(), name)
    return true
end

-- Unified server-side safety guard for both admin SCRAPPED entry points.
-- Never scrap a vehicle that still has a live loaded entity or is normally
-- PACKED / RECOVERING. Absence of a loaded entity alone is only one signal;
-- human verification of dismantling evidence is still required.
local function validateAdminScrap(id, rec, s, player)
    if busy[id] then return false, "BUSY" end
    if hasLiveLoadedVehicle(id) then
        log("ADMIN_SCRAP_REJECTED_LOADED", id, player:getUsername())
        return false, "VEHICLE_LOADED"
    end
    if (rec and rec.StorageState == "PACKED")
        or (s and (s.state == "PACKED" or s.state == "RECOVERING"))
        or Play.hasPackedSnapshot(id) then
        log("ADMIN_SCRAP_REJECTED_STORED", id, player:getUsername(), s and s.state or "PACKED")
        return false, "VEHICLE_PACKED"
    end
    return true
end

-- Only an administrator may resolve an interrupted transfer, after checking
-- the actual vehicle/player inventories. This cannot be called by its owner.
function Play.resolveMutation(player, args)
    if not player or not VCM.isFullAdmin(player) or type(args) ~= "table" then return false end
    local id = args.VehicleID
    local rec = type(id) == "number" and VCM.dbByVehicleID[id]
    local s = rec and Store.read(id)
    if not s or not s.mutationPending or busy[id] then return false end
    if args.Resolution == "captureLive" then
        local source
        for _, vehicle in ipairs(currentlyLoaded(id)) do
            if not Play.isStaleVehicle(vehicle) then
                if source then return false end
                source = vehicle
            end
        end
        if not source then return false end
        mutations[id] = true
        local ok = Play.refresh(source, true)
        if not ok then mutations[id] = nil; return false end
    elseif args.Resolution == "useArchive" then
        s.mutationPending = nil
        if s.claim then s.claim.MutationPending = nil end
        if not write(id, s) then return false end
        mutations[id] = nil
        rec.MutationPending = nil
        project(id, rec, true)
    elseif args.Resolution == "scrapped" then
        if not validateAdminScrap(id, rec, s, player) then return false end
        if not Play.retire(id, true) then return false end
        rec.MutationPending = nil
        rec.PendingScrapConfirmed = nil
        rec.PendingScrapAt = nil
        rec.StorageState = nil
        VCM.unclaimVehicle(nil, id, true)
    else return false end
    if args.Resolution == "captureLive" then
        local current = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
        if current then current.MutationPending = nil; project(id, current, true) end
    end
    log("MUTATION_RESOLVED", id, player:getUsername(), args.Resolution)
    return true
end

-- List vehicles currently fenced in interrupted-mutation reconciliation state
-- (e.g., crash before world ModData saved). Never auto-scraps unloaded cars.
function Play.listPendingMutations(player)
    if player and not VCM.isFullAdmin(player) then return nil end
    local out = {}
    for id, rec in pairs(VCM.dbByVehicleID or {}) do
        if type(id) == "number" and type(rec) == "table" then
            local st = Store.status(id)
            if rec.MutationPending == true or (st and st.mutationPending == true) then
                out[#out + 1] = {
                    VehicleID = id,
                    OwnerPlayerID = rec.OwnerPlayerID,
                    CarModel = rec.CarModel,
                    LastLocationX = rec.LastLocationX,
                    LastLocationY = rec.LastLocationY,
                    LastLocationZ = rec.LastLocationZ,
                }
            end
        end
    end
    return out
end

-- Explicit admin-only SCRAPPED finalization for vehicles verified as dismantled
-- (e.g., pre-fix historical claims or post-crash pending reconciliations).
-- Applies the same server-side guard as resolveMutation("scrapped"): rejects
-- live loaded entities, PACKED/RECOVERING vehicles, and CORRUPT archives.
function Play.adminMarkScrapped(player, args)
    if not player or not VCM.isFullAdmin(player) or type(args) ~= "table" then return false end
    local id = args.VehicleID
    if type(id) ~= "number" or busy[id] then return false end
    local rec = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if not rec and not Store.status(id) then return false end
    local s, readWhy = Store.read(id)
    if not s and readWhy == "CORRUPT" then
        log("ADMIN_SCRAP_REJECTED_CORRUPT", id, player:getUsername(), "CORRUPT")
        return false
    end
    if not validateAdminScrap(id, rec, s, player) then return false end
    local ok, why = Play.retire(id, true)
    if not ok then
        log("ADMIN_SCRAP_FAILED", id, player:getUsername(), why or "WRITE_FAILED")
        return false
    end
    pendingScraps[id] = nil
    if rec then
        rec.MutationPending = nil
        rec.PendingScrapConfirmed = nil
        rec.PendingScrapAt = nil
        rec.StorageState = nil
        VCM.unclaimVehicle(nil, id, true)
    end
    log("ADMIN_MARKED_SCRAPPED", id, player:getUsername())
    return true
end

-- Reuse the original chunk-triggered loaded-vehicle pass. No separate poll.
local loadedChunkPending = true
if Events.LoadChunk then Events.LoadChunk.Add(function() loadedChunkPending = true end) end
local function reconcileLoaded()
    local cell = getCell()
    local vehicles = cell and cell:getVehicles()
    if not vehicles then return end
    local stale = {}
    local it = vehicles:iterator()
    while it:hasNext() do
        local vehicle = it:next()
        local id = vehicle:getModData().VCMVehicleID
        if Play.isStaleVehicle(vehicle) then
            stale[#stale + 1] = vehicle
        elseif not (type(id) == "number" and Store.status(id)) then
            local origin = matchingOrigin(vehicle)
            local st = origin and Store.status(origin)
            if st and st.archiveVersion and st.hasSnapshot and not st.released and st.state == "UNPACKED"
                and st.recoveryGeneration == 0 and st.revision == 0 and VCM.dbByVehicleID[origin] then
                local snap = Store.read(origin)
                if snap then stamp(vehicle, origin, snap) end
            end
        elseif id and VCM.dbByVehicleID[id] then
            local st = Store.status(id)
            if st and st.archiveVersion and st.state == "UNPACKED" and (not st.hasSnapshot or st.legacyNeedsSample) then
                Play.refresh(vehicle, true)
            end
        end
    end
    for _, vehicle in ipairs(stale) do
        if safeRemove(vehicle) and remove(vehicle) then
            log("STALE_VEHICLE_REMOVED", vehicle:getModData().VCMVehicleID, "-")
        end
    end
end
local function _vcmStorageTick()
    if not ready then return end
    if loadedChunkPending then loadedChunkPending = false; reconcileLoaded() end
    Play.retryPendingScraps(false)
end
local okRt, rt = pcall(require, "Core/WH_Runtime")
if okRt and type(rt) == "table" and type(rt.registerTask) == "function" then
    if type(rt.onStartupRetry) == "function" then
        rt.onStartupRetry(function() return rt.registerTask("vcm_storage_ctrl", 1000, _vcmStorageTick) end)
    else
        rt.registerTask("vcm_storage_ctrl", 1000, _vcmStorageTick)
    end
else
    local last = 0
    Events.OnTick.Add(function()
        local now = getTimestampMs()
        if now - last < 1000 then return end
        last = now
        _vcmStorageTick()
    end)
end
return Play
