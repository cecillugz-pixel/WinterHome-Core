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
    -- Preserve the independent recovery generation when a restored car is
    -- packed normally, otherwise a later rollback could revive older copies.
    local previous = Store.read(id)
    local generation = previous and tonumber(previous.recoveryGeneration) or 0
    if generation and generation > 0 then
        snap.recoveryGeneration = generation
        snap.modData = snap.modData or {}
        snap.modData.VCMRecoveryGeneration = generation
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


-- User-triggered emergency reset. The old entity's passengers, engine,
-- towing, cargo, position, and previous storage state are NEVER eligibility
-- conditions: those fields can themselves be corrupted by a world rollback.
local function recoveryOwner(player, id)
    local r = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    return player and r and r.OwnerPlayerID == player:getUsername() and r or nil
end

local function currentlyLoaded(id)
    local matched = {}
    local vehicles = getCell() and getCell():getVehicles()
    if not vehicles then return matched end
    local it = vehicles:iterator()
    while it:hasNext() do
        local v = it:next()
        local md = v:getModData()
        if md and md.VCMVehicleID == id then matched[#matched + 1] = v end
    end
    return matched
end

local function removeLoadedPreviousGeneration(id, generation)
    for _, vehicle in ipairs(currentlyLoaded(id)) do
        if (tonumber(vehicle:getModData().VCMRecoveryGeneration) or 0) < generation then
            -- The B42 engine's permanentlyRemove() ejects occupants itself.
            local ok, err = pcall(function() vehicle:permanentlyRemove() end)
            if not ok then
                log("FORCE_REMOVE_UNCERTAIN", id, "-", err)
                return false
            end
        end
    end
    return true
end

function Play.forceRestore(player, args)
    local id = type(args) == "table" and args.VehicleID or nil
    local record = type(id) == "number" and recoveryOwner(player, id) or nil
    if not record then tell(player, "force", "NOT_OWNER"); return false end
    if busy[id] then tell(player, "force", "BUSY"); return false end

    local x, y, z, dir = args.x, args.y, args.z, args.dir
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number"
        or x ~= math.floor(x) or y ~= math.floor(y) or z ~= math.floor(z)
        or (dir ~= "N" and dir ~= "E" and dir ~= "S" and dir ~= "W") then
        tell(player, "force", "BAD_POSITION"); return false
    end
    if not near(player, x, y, z, M.PACK_RANGE) then tell(player, "force", "TOO_FAR"); return false end
    local square = getCell():getGridSquare(x, y, z)
    if not square then tell(player, "force", "UNLOADED"); return false end

    local snap, readWhy = Store.read(id)
    if not snap and readWhy ~= "NO_SNAPSHOT" then
        tell(player, "force", readWhy or "CORRUPT"); return false
    end
    if not snap then
        local old = currentlyLoaded(id)
        if #old > 0 then
            local ok, captured = pcall(Snapshot.capture, old[1])
            if ok then snap = captured end
        end
    end
    local scriptName = snap and snap.script or record.CarModel
    local script = type(scriptName) == "string" and getScriptManager():getVehicle(scriptName) or nil
    if not script then tell(player, "force", "SCRIPT_MISSING"); return false end
    -- A free physical destination is necessary to avoid overlapping an
    -- unrelated player's car; this does not inspect the old car's state.
    local placeWhy = Footprint.clear(script, x, y, z, dir)
    if placeWhy then tell(player, "force", placeWhy); return false end

    busy[id] = true
    snap = snap or { script = scriptName, history = {}, modData = {} }
    local generation = (tonumber(snap.recoveryGeneration) or 0) + 1
    snap.recoveryGeneration = generation
    snap.modData = snap.modData or {}
    snap.modData.VCMVehicleID = id
    snap.modData.VCMRecoveryGeneration = generation
    snap.state = "UNPACKED"
    snap.settled = nil
    -- Independent bucket files are not rolled back with the world. Commit
    -- the new version first, then delete the old entity and create its heir.
    local wrote, writeWhy = Store.write(id, snap)
    if not wrote then
        busy[id] = nil
        tell(player, "force", writeWhy or "WRITE_FAILED")
        return false
    end
    if not removeLoadedPreviousGeneration(id, generation) then
        busy[id] = nil
        tell(player, "force", "REMOVE_UNCERTAIN")
        return false
    end

    local snapshotComplete = Snapshot.missing(snap) == nil
    local ok, vehicle, spawnWhy
    if snapshotComplete then
        ok, vehicle, spawnWhy = pcall(M.Spawn.spawn, snap, square, dir, {})
    else
        -- A claim without a usable old capsule is reconstructed as a fresh
        -- factory vehicle of that claim's model instead of staying stuck.
        ok, vehicle = pcall(addVehicleDebug, scriptName, IsoDirections[dir], nil, square)
        if ok and vehicle and vehicle:getSqlId() ~= -1 then
            vehicle:getModData().VCMVehicleID = id
            vehicle:getModData().VCMRecoveryGeneration = generation
            vehicle:transmitModData()
            vehicle:exit(nil)
        else
            spawnWhy = "BLOCKED"
        end
    end
    if not ok or not vehicle or vehicle:getSqlId() == -1 then
        busy[id] = nil
        tell(player, "force", ok and (spawnWhy or "BLOCKED") or "SPAWN_UNCERTAIN")
        log("FORCE_SPAWN_UNCERTAIN", id, player:getUsername(), ok and spawnWhy or tostring(vehicle))
        return false
    end

    local md = vehicle:getModData()
    md.VCMVehicleID = id
    md.VCMRecoveryGeneration = generation
    vehicle:transmitModData()
    local captured, fresh = pcall(Snapshot.capture, vehicle)
    local stored
    if captured then
        fresh.state = "UNPACKED"
        fresh.recoveryGeneration = generation
        fresh.settled = nil
        fresh.history = snap.history or {}
        local at = { x = math.floor(vehicle:getX()), y = math.floor(vehicle:getY()),
            z = math.floor(vehicle:getZ()), car = vehicle:getSqlId() }
        stored = Store.event(id, fresh, "FORCE_RECOVERED", player, at)
    else
        log("FORCE_POST_SNAPSHOT_FAILED", id, player:getUsername(), fresh)
    end
    Store.schedule(id)
    updateClaim(id, record, "WORLD")
    VCM.refreshVehicleState(vehicle, true)
    M.Fx.broadcast("unpack", { x = math.floor(vehicle:getX()), y = math.floor(vehicle:getY()),
        z = math.floor(vehicle:getZ()), style = 1 })
    busy[id] = nil
    tell(player, "force", stored and nil or "WRITE_FAILED")
    log("FORCE_RECOVERED", id, player:getUsername(), "generation=" .. tostring(generation))
    return true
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
        local md = vehicle:getModData()
        local id = md and md.VCMVehicleID
        if type(id) == "number" then
            local st = Store.status(id)
            local active = st and tonumber(st.recoveryGeneration) or 0
            if active and active > 0 and (tonumber(md.VCMRecoveryGeneration) or 0) < active then
                stale[#stale + 1] = vehicle
            end
        end
    end
    for _, vehicle in ipairs(stale) do
        local id = vehicle:getModData().VCMVehicleID
        local ok, err = pcall(function() vehicle:permanentlyRemove() end)
        if ok then log("STALE_VEHICLE_REMOVED", id, "-")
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
