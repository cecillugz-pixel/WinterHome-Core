local base = assert(io.popen("find work -path '*/common/media/lua/server/VCMServer.lua' -print")):read('*l')
base = base:gsub('/common/media/lua/server/VCMServer.lua', '')
package.path = base .. '/common/media/lua/shared/?.lua;' .. base .. '/common/media/lua/server/?.lua;' .. package.path

local now = 100000
function isClient() return false end
function isServer() return true end
function getTimestampMs() return now end
function getTimestamp() return math.floor(now / 1000) end
function writeLog() end
function sendServerCommand() end

local event = { Add = function() end }
Events = { OnTick = event, OnSpawnVehicleEnd = event }
SandboxVars = {}
local modData = {}
ModData = {
    add = function(k, data) modData[k] = data end,
    getOrCreate = function(k) modData[k] = modData[k] or {}; return modData[k] end,
}

local files = {}
function getFileWriter(path)
    return { write = function(_, text) files[path] = text end, close = function() end }
end
function getFileReader(path)
    if not files[path] then return nil end
    local lines = files[path]:gmatch('[^\n]+')
    return { readLine = function() return lines() end, close = function() end }
end
function getWorld() return { getWorld = function() return 'test' end } end

local square = { getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end }
local player = {
    getUsername = function() return 'owner' end,
    getX = square.getX, getY = square.getY, getZ = square.getZ,
    getPerkLevel = function() return 0 end,
}
local loadedVehicles = {}
function getCell()
    return {
        getGridSquare = function(_, x, y, z)
            return { getX = function() return x end, getY = function() return y end, getZ = function() return z end }
        end,
        getVehicles = function()
            return { iterator = function()
                local i = 0
                return {
                    hasNext = function() return i < #loadedVehicles end,
                    next = function() i = i + 1; return loadedVehicles[i] end,
                }
            end }
        end,
    }
end
function getScriptManager() return { getVehicle = function() return {} end } end
IsoDirections = { N = 'N', E = 'E' }

require 'VCMShared'
require 'VCMStorage/Controller'
local M = VCMStorage
local Play, Store = M.Play, M.Store
M.Footprint.clear = function() end
M.Fx.broadcast = function() end
VCM.dbByVehicleID = {}
VCM.refreshVehicleState = function() end
VCM.unclaimVehicle = function(_, id) VCM.dbByVehicleID[id] = nil; return true end
VCM.checkPermission = function() return true end

local function car(id, failRemove)
    local data = { VCMVehicleID = id }
    local vehicle = {
        removed = false,
        getModData = function() return data end, getSquare = function() return square end,
        getId = function() return id end, getSqlId = function() return id end,
        getScriptName = function() return 'Base.Car' end,
        getX = square.getX, getY = square.getY, getZ = square.getZ,
        getMaxPassengers = function() return 0 end, getPartCount = function() return 0 end,
        getVehicleTowing = function() end, getVehicleTowedBy = function() end,
        getAnimals = function() end, isEngineRunning = function() return false end,
        isRemovedFromWorld = function(self) return self.removed end,
        permanentlyRemove = function(self)
            if failRemove then error('removal failed') end
            self.removed = true
        end,
        exit = function() end,
    }
    VCM.dbByVehicleID[id] = VCM.dbByVehicleID[id] or { OwnerPlayerID = 'owner', CarModel = 'Base.Car' }
    return vehicle
end
M.Snapshot.capture = function(vehicle)
    return { script = 'Base.Car', keyId = 42, rust = 0, parts = { TireFrontLeft = { cond = 0 } },
        hsv = { 0, 0, 0 }, engine = { 0, 0, 0 }, modData = vehicle:getModData() }
end
M.Snapshot.restore = function(vehicle, snap)
    assert(snap.parts.TireFrontLeft.item == nil, 'empty slot unexpectedly filled')
    for k, v in pairs(snap.modData) do vehicle:getModData()[k] = v end
end
local function pack(vehicle)
    Play.intent(player, { vehicle = vehicle:getId() })
    return Play.pack(player, vehicle)
end
local function summon(id)
    return Play.summon(player, { VehicleID = id, x = 1, y = 0, z = 0, dir = 'N' })
end
local function force(id)
    return Play.forceRestore(player, { VehicleID = id, x = 4, y = 2, z = 0, dir = 'E' })
end
local function settle()
    now = now + 6000
    Store.settleDue(now)
end

local spawnMode, spawnCalls = 'blocked', 0
local destination, facing, source
function addVehicleDebug(_, direction, _, landing)
    spawnCalls = spawnCalls + 1
    destination, facing = landing, direction
    if source then assert(source.removed, 'the original must be removed before placement') end
    if spawnMode == 'error' then error('unconfirmed engine result') end
    if spawnMode == 'ok' then return car(2) end
end

local failed = car(1, true)
assert(not pack(failed))
settle()
assert(not Store.read(1).settled and not Play.isStaleVehicle(failed))
assert(not summon(1) and spawnCalls == 0)
assert(not force(1) and spawnCalls == 0)
assert(not force(car(7):getId()) and spawnCalls == 0)

local original = car(2)
assert(pack(original))
assert(not summon(2) and spawnCalls == 0)
settle()
local rolledBack = car(2)
assert(Play.isStaleVehicle(rolledBack))
assert(not summon(2) and Store.read(2).state == 'PACKED')
spawnMode = 'ok'
assert(summon(2) and Store.read(2).state == 'UNPACKED')
assert(not summon(2) and spawnCalls == 2)

assert(pack(car(3)))
settle()
spawnMode = 'error'
assert(not summon(3))
settle()
local uncertain = Store.read(3)
assert(uncertain.state == 'UNPACKED' and Store.uncertain(3, uncertain))
assert(not summon(3) and spawnCalls == 3)

-- Forced recovery keeps the selected position and takes only the live car's current parts.
local live = car(5)
local prior = M.Snapshot.capture(live)
prior.state, prior.settled = 'UNPACKED', true
prior.parts.TireFrontLeft.item = 'Base.NormalTire1'
assert(Store.write(5, prior))
loadedVehicles, spawnMode, source = { live }, 'ok', live
assert(not Play.forceRestore(player, { VehicleID = 5 }) and not live.removed and spawnCalls == 3)
assert(force(5) and live.removed)
assert(destination:getX() == 4 and destination:getY() == 2 and facing == 'E')
assert(Store.read(5).parts.TireFrontLeft.item == nil and Store.read(5).state == 'UNPACKED')
assert(not force(5) and spawnCalls == 4)

-- A valid packed source can be placed once through either UI command.
source = nil
assert(pack(car(6)))
settle()
local oldCopy1, oldCopy2 = car(6), car(6)
loadedVehicles = { oldCopy1, oldCopy2 }
assert(force(6) and destination:getX() == 4 and facing == 'E')
assert(oldCopy1.removed and oldCopy2.removed and Play.isStaleVehicle(car(6)))
assert(not force(6) and not summon(6) and spawnCalls == 5)

-- A failed live removal never leads to placement, even after the settle window.
local stuck = car(8, true)
loadedVehicles = { stuck }
assert(not force(8) and not stuck.removed)
settle()
assert(not force(8) and not summon(8) and spawnCalls == 5)

-- A known blocked placement keeps the just-removed live source available after settling.
local blocked = car(9)
loadedVehicles, spawnMode, source = { blocked }, 'blocked', blocked
assert(not force(9) and blocked.removed and spawnCalls == 6)
assert(not summon(9) and Store.read(9).settled ~= true)
settle()
spawnMode, source = 'ok', nil
assert(summon(9) and spawnCalls == 7)
loadedVehicles = {}

-- A legacy snapshot and several old entities still produce exactly one vehicle.
local legacy1, legacy2 = car(10), car(10)
local legacy = M.Snapshot.capture(legacy1)
legacy.state, legacy.settled = 'PACKED', true
assert(Store.write(10, legacy))
loadedVehicles = { legacy1, legacy2 }
assert(force(10) and legacy1.removed and legacy2.removed and spawnCalls == 8)
assert(Store.read(10).recoveryGeneration > 0 and Play.isStaleVehicle(car(10)))

-- An exception after the native spawn removes the incomplete entity.
local original = car(11)
loadedVehicles = { original }
local spawned
function addVehicleDebug()
    spawned = car(99)
    return spawned
end
M.Snapshot.restore = function() error('restore failed after creation') end
assert(not force(11) and original.removed and spawned.removed)
assert(Store.read(11).state == 'PACKED')
loadedVehicles = {}

-- Observe third-party removal without changing calls, rewards or return values.
local target = car(4)
local allowRemoval = false
function getActivatedMods() return { contains = function(_, id) return id == 'VehicleSalvageOverhaulB42' end } end
function getVehicleById(id) if id == 4 then return target end end
package.preload['TimedActions/ISVehicleSalvage'] = function()
    ISVehicleSalvage = { new = function() end }
end
local function drop() return 'original rewards' end
local function consumeTorch() return 'original tool use' end
local function grantXp() return 'original XP' end
package.preload['VRO_SalvageCommands'] = function()
    VRO_SalvageCommands = {
        removeVehicle = function(actualPlayer, args)
            assert(actualPlayer == player and args.vehicle == 4)
            if allowRemoval then target:permanentlyRemove() end
            return 'original removal result'
        end,
        dropSalvage = drop, drainTorch = consumeTorch, addXp = grantXp,
    }
end
require 'TimedActions/ISVehicleSalvage_VCM_Patch'
assert(VRO_SalvageCommands.dropSalvage == drop and VRO_SalvageCommands.drainTorch == consumeTorch
    and VRO_SalvageCommands.addXp == grantXp)
assert(VRO_SalvageCommands.removeVehicle(player, { vehicle = 4 }) == 'original removal result')
assert(VCM.dbByVehicleID[4] and not Store.read(4))
local oldStored = M.Snapshot.capture(target)
oldStored.state, oldStored.settled = 'UNPACKED', true
assert(Store.write(4, oldStored))
allowRemoval = true
assert(VRO_SalvageCommands.removeVehicle(player, { vehicle = 4 }) == 'original removal result')
assert(not VCM.dbByVehicleID[4] and not Store.read(4))
local bucket = Store.bucketOf(4)
for _, side in ipairs({ 'a', 'b' }) do
    assert(not files[Store.path(bucket, side)]:find('\n4 ', 1, true))
end
assert(not summon(4))
print('PASS selected forced placement, current parts, one-use storage, failure recovery, rollback, and salvage claim cleanup')
