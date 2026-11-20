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
function getCell()
    return {
        getGridSquare = function() return square end,
        getVehicles = function() return { iterator = function() return { hasNext = function() return false end } end } end,
    }
end
function getScriptManager() return { getVehicle = function() return {} end } end
IsoDirections = { N = 'N' }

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
local function settle()
    now = now + 6000
    Store.settleDue(now)
end

local spawnMode, spawnCalls = 'blocked', 0
function addVehicleDebug()
    spawnCalls = spawnCalls + 1
    if spawnMode == 'error' then error('unconfirmed engine result') end
    if spawnMode == 'ok' then return car(2) end
end

local failed = car(1, true)
assert(not pack(failed))
settle()
assert(not Store.read(1).settled and not Play.isStaleVehicle(failed))
assert(not summon(1) and spawnCalls == 0)
assert(not Play.forceRestore(player, { VehicleID = 1 }) and spawnCalls == 0)
assert(not Play.forceRestore(player, { VehicleID = car(7):getId() }) and spawnCalls == 0)

local original = car(2)
assert(pack(original))
assert(not summon(2) and spawnCalls == 0)
settle()
local rolledBack = car(2)
assert(Play.isStaleVehicle(rolledBack) and not Play.canSalvage(rolledBack))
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

-- Third-party completion on the server pays only after physical removal and persisted release.
local target = car(4)
local drops, torch, allowRemoval = 0, 0, false
function getActivatedMods() return { contains = function(_, id) return id == 'VehicleSalvageOverhaulB42' end } end
Perks = { MetalWelding = {} }
function ZombRand() return 0 end
function ZombRandFloat() return 0 end
package.preload['TimedActions/ISVehicleSalvage'] = function()
    ISVehicleSalvage = { new = function() end, isValid = function() return true end }
end
package.preload['VRO_SalvageCommands'] = function()
    VRO_SalvageCommands = {
        removeVehicle = function() if allowRemoval then target:permanentlyRemove() end end,
        dropSalvage = function(_, args)
            assert(target.removed and not VCM.dbByVehicleID[4] and Store.read(4).scrapped)
            drops = drops + #args.items
        end,
        drainTorch = function() torch = torch + 1 end,
        addXp = function() end,
    }
end
require 'TimedActions/ISVehicleSalvage_VCM_Patch'
local action = setmetatable({ vehicle = target, character = player }, { __index = ISVehicleSalvage })
assert(VRO_SalvageCommands.dropSalvage == nil and VRO_SalvageCommands.removeVehicle == nil)
assert(not action:complete() and drops == 0 and torch == 0 and VCM.dbByVehicleID[4])
allowRemoval = true
assert(action:complete() and drops > 0 and torch == 1)
assert(not action:complete() and torch == 1)
assert(Play.isStaleVehicle(car(4)) and not summon(4))
print('PASS pack removal failure, one-use summon, known and uncertain spawn failures, rollback, and authoritative whole-car salvage')
