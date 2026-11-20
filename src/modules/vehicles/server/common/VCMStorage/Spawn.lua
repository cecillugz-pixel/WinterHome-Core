-- Vehicle-only adaptation of MinidoracatPackThrow/Unpack.lua: Unpack.spawn.
if isClient() then return end
require "VCMStorage/Core"
require "VCMStorage/Snapshot"
local M, Snapshot = VCMStorage, VCMStorage.Snapshot
local Spawn = {}
M.Spawn = Spawn
local spawning = false
Events.OnSpawnVehicleEnd.Add(function(vehicle)
    if spawning then vehicle:setPreviouslyMoved(true) end
end)
function Spawn.spawn(snap, square, dir, opts)
    opts = opts or {}
    local bad = Snapshot.missing(snap)
    if bad then
        M.log("snapshot missing " .. bad .. ", not spawning")
        return nil, "CORRUPT"
    end
    if not getScriptManager():getVehicle(snap.script) then return nil, "SCRIPT_MISSING" end
    if not square then return nil, "BLOCKED" end
    -- SP and hosted games run damnlib's client Init inside addVehicleDebug, before the snapshot is written back: each
    -- slot empty in the fresh spawn gets a random default sent as a queued silentPartInstall command, which lands
    -- after Snapshot.restore and replaces the restored part (KI5 bull bar). Skip those defaults while we spawn; after
    -- the restore every slot holds its part or a defaultPartSet_ flag (damnlib DAMN_Parts.lua:345-408).
    local facing = IsoDirections[dir or "N"] or IsoDirections.N
    local damn = DAMN and DAMN.Parts
    local defaults = damn and damn.processDefaults
    if defaults then damn.processDefaults = function() end end -- nothing may throw before it is put back
    spawning = true
    local ok, vehicle = pcall(addVehicleDebug, snap.script, facing, nil, square)
    spawning = false
    if defaults then damn.processDefaults = defaults end
    -- An invalid spot (indoors outside a vehicle zone; Footprint.clear refuses it first, the debug commands skip that)
    -- skips addToWorld and VehiclesDB2.addVehicle yet returns the vehicle (LuaManager.java:10817-10828,
    -- IsoChunk.java:1240-1268); its sqlId stays -1, since only VehiclesDB2 numbers one (VehiclesDB2.java:301-320).
    -- getSquare() is no test: it is worked out from x, y, z (BaseVehicle.java:9769-9771). Check before exit(nil), which
    -- would number it (VehiclesDB2.java:333-336).
    if not ok then
        M.log("addVehicleDebug failed: " .. tostring(vehicle))
        return nil, "SPAWN_UNCERTAIN"
    end
    if not vehicle or vehicle:getSqlId() == -1 then
        M.log("engine did not place " .. snap.script)
        return nil, "BLOCKED"
    end
    local restored, errorMessage = pcall(function()
        Snapshot.restore(vehicle, snap, opts)
        if opts.persist ~= false then vehicle:exit(nil) end
    end)
    if not restored then
        M.log("restore failed for " .. snap.script .. ": " .. tostring(errorMessage))
        local removed = pcall(function() vehicle:permanentlyRemove() end)
        if removed and vehicle:isRemovedFromWorld() then return nil, "CORRUPT" end
        return nil, "SPAWN_UNCERTAIN"
    end
    return vehicle, { home = 0, other = 0, ground = 0 }
end
return Spawn
