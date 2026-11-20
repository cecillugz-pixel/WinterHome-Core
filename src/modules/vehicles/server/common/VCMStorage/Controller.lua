-- VCM empty-vehicle storage: a thin owner/claim bridge around the original
-- Minidoracat snapshot/store/spawn/footprint/fx algorithms.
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
local Store, Snapshot, Footprint = M.Store, M.Snapshot, M.Footprint
M.Play = M.Play or {}
local Play = M.Play
local intents = {} -- username -> { vehicleId, untilMs }; matched to B42 server timed action
local busy = {} -- claim ID -> current save/spawn operation, no recurring scans

local function tell(player, mode, why)
    if not player then return end
    local result = { mode = mode, ok = why == nil, why = why }
    if isServer() then
        sendServerCommand(player, "VCM", "storageResult", result)
    elseif VCM.storageResult then
        VCM.storageResult(result)
    end
end
local function log(event, id, user, why)
    local line = M.LOG_PREFIX .. event .. " claim=" .. tostring(id) .. " by=" .. tostring(user)
        .. (why and " reason=" .. tostring(why) or "")
    print(line)
    writeLog("VCMStorage", line)
end
local function owner(player, id)
    local record = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if not record or not player then return nil end
    if record.OwnerPlayerID == player:getUsername() or VCM.isFullAdmin(player) then return record end
    return nil
end
local function near(player, x, y, z, r)
    local dx, dy = player:getX() - x, player:getY() - y
    return math.floor(player:getZ()) == math.floor(z) and dx * dx + dy * dy <= r * r
end
local function updateClaim(id, record, state)
    local packed = state == "PACKED" and "PACKED" or nil
    if record.StorageState == packed then return end
    record.StorageState = packed
    record.StorageUpdatedAt = getTimestamp()
    ModData.add("VCMByVehicleID", VCM.dbByVehicleID)
    sendServerCommand("VCM", "updateClientStorageState", {
        VehicleID = id, StorageState = state, StorageUpdatedAt = record.StorageUpdatedAt
    })
end

function Play.intent(player, args)
    local id = type(args) == "table" and args.vehicle or nil
    if not player or type(id) ~= "number" then return end
    intents[player:getUsername()] = { id = id, untilMs = getTimestampMs() + 60000 }
end

-- Called by ISVCMStoragePackAction.complete on the authoritative B42 server.
-- The client sends an intent before queuing the timed action, as in the original mod.
function Play.pack(player, vehicle)
    if not player then return false end
    local runtimeID = vehicle and vehicle:getId()
    if isServer() then
        local it = intents[player:getUsername()]
        intents[player:getUsername()] = nil
        if not it or it.id ~= runtimeID or it.untilMs < getTimestampMs() then
            tell(player, "pack", "NO_INTENT")
            return false
        end
    end
    local id = vehicle and vehicle:getModData().VCMVehicleID
    local rec = type(id) == "number" and owner(player, id) or nil
    local previous, readWhy
    if rec then previous, readWhy = Store.read(id) end
    local why
    if not rec then why = "NOT_OWNER"
    elseif busy[id] then why = "ALREADY_PACKED"
    elseif (previous and (previous.state ~= "UNPACKED" or previous.settled ~= true))
        or (not previous and readWhy ~= "NO_SNAPSHOT") then why = "STORAGE_CONFLICT"
    elseif Play.isStaleVehicle(vehicle) then why = "STORAGE_CONFLICT"
    else why = M.Eligibility.vehicleWhyNot(player, vehicle) end
    if why then tell(player, "pack", why); log("PACK_REJECT", id, player:getUsername(), why); return false end
    busy[id] = true
    local sq = vehicle:getSquare()
    local x, y, z = sq:getX(), sq:getY(), sq:getZ()
    local sql = vehicle:getSqlId()
    local ok, snap = pcall(Snapshot.capture, vehicle)
    if not ok then
        busy[id] = nil
        tell(player, "pack", "SNAPSHOT_FAILED")
        log("PACK_REJECT", id, player:getUsername(), tostring(snap))
        return false
    end
    -- The next generation belongs to the stored vehicle and its eventual summon.
    local priorGeneration = math.max(tonumber(previous and previous.recoveryGeneration) or 0,
        tonumber(vehicle:getModData().VCMRecoveryGeneration) or 0)
    local generation = priorGeneration + 1
    snap.priorRecoveryGeneration = priorGeneration
    snap.recoveryGeneration = generation
    snap.modData = snap.modData or {}
    snap.modData.VCMVehicleID = id
    snap.modData.VCMRecoveryGeneration = generation
    snap.state = "PACKED"
    snap.packedBy = player:getUsername()
    snap.history = { { t = getTimestampMs(), ev = "PACKED", by = snap.packedBy,
        x = x, y = y, z = z, car = sql } }
    local wrote, err = Store.write(id, snap)
    if not wrote then
        busy[id] = nil
        tell(player, "pack", err or "WRITE_FAILED")
        log("PACK_REJECT", id, player:getUsername(), err)
        return false
    end
    -- Persist the snapshot first. An unconfirmed removal leaves it unusable.
    local removed, removeErr = pcall(function() vehicle:permanentlyRemove() end)
    if not removed or not vehicle:isRemovedFromWorld() then
        busy[id] = nil
        tell(player, "pack", "REMOVE_UNCERTAIN")
        log("PACK_UNCERTAIN", id, player:getUsername(), removeErr)
        return false
    end
    Store.schedule(id)
    updateClaim(id, rec, "PACKED")
    M.Fx.broadcast("pack", { x = x, y = y, z = z, style = 1 })
    busy[id] = nil
    tell(player, "pack")
    log("PACKED", id, player:getUsername())
    return true
end

-- Called by the VCM list's world placement cursor. No capsule/inventory path.
function Play.summon(player, args)
    local id = type(args) == "table" and args.VehicleID or nil
    local rec = type(id) == "number" and owner(player, id) or nil
    local why
    if not rec then why = "NOT_OWNER"
    elseif busy[id] then why = "BUSY" end
    local x, y, z = args and args.x, args and args.y, args and args.z
    local dir = args and args.dir
    if not why and (type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number"
        or x ~= math.floor(x) or y ~= math.floor(y) or z ~= math.floor(z)
        or (dir ~= "N" and dir ~= "E" and dir ~= "S" and dir ~= "W")) then why = "BAD_POSITION" end
    if not why and not near(player, x, y, z, M.PACK_RANGE) then why = "TOO_FAR" end
    local square = not why and getCell():getGridSquare(x, y, z) or nil
    if not why and not square then why = "UNLOADED" end
    local snap, readWhy
    if not why then
        snap, readWhy = Store.read(id)
        if not snap or snap.state ~= "PACKED" then why = readWhy or "NOT_PACKED"
        elseif snap.settled ~= true then
            why = Store.uncertain(id, snap) and "UNCERTAIN" or "BUSY"
        end
    end
    if not why then
        local script = getScriptManager():getVehicle(snap.script)
        why = Footprint.clear(script, x, y, z, dir)
    end
    if why then tell(player, "summon", why); log("SUMMON_REJECT", id, player and player:getUsername(), why); return false end
    busy[id] = true
    local claimed, reason = Store.claim(id, player)
    if not claimed then
        busy[id] = nil
        tell(player, "summon", reason)
        log("SUMMON_REJECT", id, player:getUsername(), reason)
        return false
    end
    local ok, vehicle, whySpawn = pcall(M.Spawn.spawn, claimed, square, dir, {})
    if not ok or whySpawn == "SPAWN_UNCERTAIN" then
        -- The engine may already have placed a vehicle. Keep the snapshot consumed.
        Store.suspect(id, claimed, player)
        busy[id] = nil
        tell(player, "summon", "SPAWN_UNCERTAIN")
        log("SUMMON_UNCERTAIN", id, player:getUsername(), tostring(vehicle or whySpawn))
        return false
    end
    if not vehicle then
        Store.release(id, claimed, player, whySpawn)
        busy[id] = nil
        tell(player, "summon", whySpawn)
        return false
    end
    local actual = vehicle:getModData().VCMVehicleID
    if actual ~= id then
        -- If the vehicle wasn't restored under the same VCM ID, undo this
        -- freshly spawned entity before making the snapshot summonable again.
        local removed = pcall(function() vehicle:permanentlyRemove() end) and vehicle:isRemovedFromWorld()
        if removed then Store.release(id, claimed, player, "IDENTITY_UNCERTAIN")
        else Store.suspect(id, claimed, player) end
        busy[id] = nil
        tell(player, "summon", "IDENTITY_UNCERTAIN")
        log("SUMMON_UNCERTAIN", id, player:getUsername(), "restored VCMVehicleID=" .. tostring(actual)
            .. " duplicateRemoved=" .. tostring(removed))
        return false
    end
    local at = { x = math.floor(vehicle:getX()), y = math.floor(vehicle:getY()),
        z = math.floor(vehicle:getZ()), car = vehicle:getSqlId() }
    local logged, logReason = Store.event(id, claimed, "UNPACKED", player, at)
    if not logged then log("SUMMON_HISTORY_WRITE_FAILED", id, player:getUsername(), logReason) end
    updateClaim(id, rec, "WORLD")
    VCM.refreshVehicleState(vehicle, true)
    M.Fx.broadcast("unpack", { x = at.x, y = at.y, z = at.z, style = 1 })
    busy[id] = nil
    tell(player, "summon")
    log("SUMMONED", id, player:getUsername())
    return true
end

-- An active store record is authoritative even if the modData/world save was
-- rolled back separately. Used only during unclaim/expiry, not in a scan.
function Play.hasPackedSnapshot(id)
    if type(id) ~= "number" then return false end
    local s = Store.read(id)
    return s and s.state == "PACKED" or false
end


-- An old world save can bring back a vehicle that was packed or scrapped.
function Play.isStaleVehicle(vehicle)
    local data = vehicle:getModData()
    local id = data.VCMVehicleID
    if type(id) ~= "number" then return false end
    local status = Store.status(id)
    if not status then return false end
    if status.scrapped then return true end
    local generation = status.recoveryGeneration
    if status.state == "PACKED" and not status.settled then
        generation = status.priorRecoveryGeneration or generation
    end
    return (tonumber(data.VCMRecoveryGeneration) or 0) < generation
end

function Play.canSalvage(vehicle)
    local id = vehicle:getModData().VCMVehicleID
    if type(id) ~= "number" then return true end
    if busy[id] or Play.isStaleVehicle(vehicle) then return false end
    local stored = Store.status(id)
    return not stored or stored.state == "UNPACKED"
end

function Play.finishSalvage(vehicle, player)
    if not vehicle:isRemovedFromWorld() then return false end
    local data = vehicle:getModData()
    local id = data.VCMVehicleID
    local record = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if not record then return true end
    -- Save the terminal status before materials can be paid out.
    local terminal = { state = "VOID", settled = true, scrapped = true,
        recoveryGeneration = tonumber(data.VCMRecoveryGeneration) or 0 }
    if not Store.event(id, terminal, "SCRAPPED", player, { car = vehicle:getSqlId() }) then return false end
    -- Reconcile old claim ModData; the recovery store now owns the terminal state.
    record.StorageState = nil
    return VCM.unclaimVehicle(nil, id)
end

-- Repair the panel from the authoritative current vehicle or storage record.
-- Normal summon is the only path that creates an entity from a VCM snapshot.
function Play.forceRestore(player, args)
    local id = type(args) == "table" and args.VehicleID or nil
    local record = type(id) == "number" and VCM.dbByVehicleID and VCM.dbByVehicleID[id] or nil
    if not player or not record or record.OwnerPlayerID ~= player:getUsername() then
        tell(player, "force", "NOT_OWNER")
        return false
    end
    if busy[id] then tell(player, "force", "BUSY"); return false end
    local status, reason = Store.read(id)
    if not status and reason ~= "NO_SNAPSHOT" then tell(player, "force", reason); return false end
    if status and status.scrapped then
        updateClaim(id, record, "WORLD")
        VCM.unclaimVehicle(nil, id)
        tell(player, "force", "NO_VEHICLE")
        return false
    end
    if status and status.state == "PACKED" then
        if not status.settled then
            tell(player, "force", Store.uncertain(id, status) and "UNCERTAIN" or "BUSY")
            return false
        end
        updateClaim(id, record, "PACKED")
        tell(player, "force")
        return true
    end
    local cell = getCell()
    local vehicles = cell and cell:getVehicles()
    if vehicles then
        local it = vehicles:iterator()
        while it:hasNext() do
            local vehicle = it:next()
            if vehicle:getModData().VCMVehicleID == id and not vehicle:isRemovedFromWorld()
                and not Play.isStaleVehicle(vehicle) then
                updateClaim(id, record, "WORLD")
                VCM.refreshVehicleState(vehicle, true)
                tell(player, "force")
                return true
            end
        end
    end
    tell(player, "force", "NO_VEHICLE")
    return false
end

-- LoadChunk schedules a one-time inspection of *loaded* vehicles. The
-- version record is the only durable tombstone; there is no retry queue,
-- timer scan, or background search for nonexistent old cars.
local loadedChunkPending = true
if Events.LoadChunk then
    Events.LoadChunk.Add(function() loadedChunkPending = true end)
end
local function purgeStaleLoaded()
    local vehicles = getCell() and getCell():getVehicles()
    if not vehicles then return end
    local stale = {}
    local it = vehicles:iterator()
    while it:hasNext() do
        local vehicle = it:next()
        if Play.isStaleVehicle(vehicle) then stale[#stale + 1] = vehicle end
    end
    for _, vehicle in ipairs(stale) do
        local id = vehicle:getModData().VCMVehicleID
        local scrapped = Store.status(id).scrapped
        local ok, err = pcall(function() vehicle:permanentlyRemove() end)
        if ok and vehicle:isRemovedFromWorld() then
            if scrapped and VCM.dbByVehicleID and VCM.dbByVehicleID[id] then
                local record = VCM.dbByVehicleID[id]
                updateClaim(id, record, "WORLD")
                VCM.unclaimVehicle(nil, id)
            end
            log("STALE_VEHICLE_REMOVED", id, "-")
        else log("STALE_VEHICLE_REMOVE_FAILED", id, "-", err) end
    end
end

local last = 0
Events.OnTick.Add(function()
    local now = getTimestampMs()
    if now - last < 1000 then return end
    last = now
    Store.settleDue(now)
    if loadedChunkPending then
        loadedChunkPending = false
        purgeStaleLoaded()
    end
end)
return Play
