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
local function storageFileConflicts(id)
    local old, reason = Store.read(id)
    if not old then return reason == "CORRUPT" or reason == "WRITE_FAILED" end
    return old.state ~= "UNPACKED" or old.settled ~= true
end
local function updateClaim(id, record, state)
    record.StorageState = state == "PACKED" and "PACKED" or nil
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
    local why
    if not rec then why = "NOT_OWNER"
    elseif rec.StorageState == "PACKED" or busy[id] then why = "ALREADY_PACKED"
    elseif storageFileConflicts(id) then why = "STORAGE_CONFLICT"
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
    -- As in Pack.pack: the snapshot is durably written *before* removing the car.
    -- A crash in this window is deliberately treated as uncertain rather than
    -- permitting an automatic duplicate.
    Store.schedule(id)
    local removed, removeErr = pcall(function() vehicle:permanentlyRemove() end)
    if not removed then
        busy[id] = nil
        tell(player, "pack", "REMOVE_UNCERTAIN")
        log("PACK_UNCERTAIN", id, player:getUsername(), removeErr)
        return false
    end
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
    elseif rec.StorageState ~= "PACKED" then why = "NOT_PACKED"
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
        if not snap or snap.state ~= "PACKED" then why = readWhy or "NOT_PACKED" end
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
    if not ok then
        -- Spawn may already have created a vehicle. Keep the record UNPACKED
        -- and mark it uncertain, rather than restoring PACKED and duplicating it.
        busy[id] = nil
        tell(player, "summon", "SPAWN_UNCERTAIN")
        log("SUMMON_UNCERTAIN", id, player:getUsername(), tostring(vehicle))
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
        local removed = pcall(function() vehicle:permanentlyRemove() end)
        if removed then Store.release(id, claimed, player, "IDENTITY_UNCERTAIN") end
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

local last = 0
Events.OnTick.Add(function()
    local now = getTimestampMs()
    if now - last < 1000 then return end
    last = now
    Store.settleDue(now)
end)
return Play
