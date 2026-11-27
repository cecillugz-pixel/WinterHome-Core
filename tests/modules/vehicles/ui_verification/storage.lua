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
local modData, files, failWrite = {}, {}, false
ModData = {
    add = function(k, data) modData[k] = data end,
    getOrCreate = function(k) modData[k] = modData[k] or {}; return modData[k] end,
}
function getFileWriter(path)
    if failWrite then return nil end
    return { write = function(_, value) files[path] = value end, close = function() end }
end
function getFileReader(path)
    if not files[path] then return nil end
    local lines = files[path]:gmatch('[^\n]+')
    return { readLine = function() return lines() end, close = function() end }
end
function getWorld() return { getWorld = function() return 'test' end } end
local function square(x, y, z)
    return { getX = function() return x end, getY = function() return y end, getZ = function() return z end }
end
local player = {
    getUsername = function() return 'owner' end,
    getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end,
    getAccessLevel = function() return 'none' end,
}
local admin = { getUsername = function() return 'admin' end, getAccessLevel = function() return 'admin' end }
local loadedVehicles, salvageTarget = {}, nil
function getVehicleById(id)
    if salvageTarget and salvageTarget:getId() == id then return salvageTarget end
    for _, vehicle in ipairs(loadedVehicles) do
        if vehicle:getId() == id then return vehicle end
    end
end
function getCell()
    return {
        getGridSquare = function(_, x, y, z) return square(x, y, z) end,
        getVehicles = function()
            return { iterator = function()
                local i = 0
                return { hasNext = function() return i < #loadedVehicles end,
                    next = function() i = i + 1; return loadedVehicles[i] end }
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
VCM.indexExpiryClaim = function() end
VCM.refreshVehicleState = function(vehicle, full) return Play.refresh(vehicle, full) end
VCM.unclaimVehicle = function(_, id, retired)
    assert(retired == true); VCM.dbByVehicleID[id] = nil; return true
end
local nextSQL = 100
local function car(id, options)
    options = options or {}
    nextSQL = nextSQL + 1
    local sql = options.sql or nextSQL
    local at = options.square or square(0, 0, 0)
    local data = { VCMVehicleID = id }
    local vehicle = {
        removed = false, failRemove = options.failRemove,
        parts = { TireFrontLeft = { cond = 100, item = 'Base.NormalTire1' } },
        getModData = function() return data end, getSquare = function() return at end,
        getId = function() return sql end, getSqlId = function() return sql end,
        getScriptName = function() return 'Base.Car' end, getKeyId = function() return 42 end,
        getX = at.getX, getY = at.getY, getZ = at.getZ,
        getMaxPassengers = function() return 0 end, getPartCount = function() return 0 end,
        getVehicleTowing = function() end, getVehicleTowedBy = function() end,
        getAnimals = function() end, isEngineRunning = function() return false end,
        isRemovedFromWorld = function(self) return self.removed end,
        permanentlyRemove = function(self)
            if self.failRemove then error('removal failed') end
            self.removed = true
        end,
        exit = function() end,
    }
    return vehicle
end
M.Snapshot.capture = function(vehicle)
    return { script = 'Base.Car', keyId = 42, rust = 0, parts = M.Json.copy(vehicle.parts),
        hsv = { 0, 0, 0 }, engine = { 0, 0, 0 }, modData = M.Json.copy(vehicle:getModData()) },
        { LastConditionPercent = 100, LastStatusUpdateDateTime = getTimestamp() }
end
M.Snapshot.fuelStatus = function() end
M.Snapshot.restore = function(vehicle, snap)
    vehicle.parts = M.Json.copy(snap.parts)
    for k, v in pairs(snap.modData) do vehicle:getModData()[k] = v end
end
local spawnMode, spawned, spawnCalls = 'ok', nil, 0
function addVehicleDebug(_, _, _, landing)
    spawnCalls = spawnCalls + 1
    if spawnMode == 'error' then error('unconfirmed engine result') end
    if spawnMode == 'blocked' then return nil end
    spawned = car(nil, { square = landing })
    return spawned
end
local function claim(id, v)
    local rec = { OwnerPlayerID = 'owner', CarModel = 'Base.Car', ClaimDateTime = getTimestamp() }
    assert(Play.createClaim(v, id, rec))
    VCM.dbByVehicleID[id] = rec
    return v
end
local function pack(v)
    Play.intent(player, { vehicle = v:getId() })
    return Play.pack(player, v)
end
local function force(id)
    return Play.forceRestore(player, { VehicleID = id, x = 4, y = 2, z = 0, dir = 'E' })
end
local function summon(id)
    return Play.summon(player, { VehicleID = id, x = 1, y = 0, z = 0, dir = 'N' })
end
local function restart(world)
    Store._resetForTests()
    VCM.dbByVehicleID = world or {}
    Play.initialize()
end
Play.initialize()

-- Claim must have a full durable archive before the world projection exists.
local original = car(101)
claim(101, original)
assert(Store.read(101).claim.OwnerPlayerID == 'owner')
assert(Store.read(101).parts.TireFrontLeft.item == 'Base.NormalTire1')
local preClaimCopy = car(nil, { sql = original:getSqlId() })
restart({})
assert(VCM.dbByVehicleID[101].OwnerPlayerID == 'owner')
assert(not Play.canInteract(preClaimCopy) and not Play.isStaleVehicle(preClaimCopy))
loadedVehicles = {}
assert(force(101) and Store.read(101).state == 'UNPACKED')
assert(Play.isStaleVehicle(original))
local first = spawned
local generation = Store.read(101).recoveryGeneration
assert(force(101) and Store.read(101).recoveryGeneration == generation + 1)
assert(Play.isStaleVehicle(first))
local current = spawned
assert(not summon(101))

-- Pack and summon use the same durable generation fence, not a consuming record.
loadedVehicles = { current }
assert(pack(current) and current.removed and Store.read(101).state == 'PACKED')
restart({})
assert(VCM.dbByVehicleID[101].StorageState == 'PACKED')
loadedVehicles = { first, original }
assert(summon(101) and first.removed and original.removed)
assert(Store.read(101).state == 'UNPACKED' and not summon(101))
current = spawned

-- A known failure must not consume the only snapshot. Recovery is safe to retry.
loadedVehicles = { current }
current.failRemove = true
assert(not pack(current) and not current.removed)
assert(Store.read(101).state == 'RECOVERING')
assert(not force(101))
current.failRemove = false
spawnMode = 'error'
assert(not force(101) and current.removed)
assert(Store.read(101).state == 'RECOVERING')
loadedVehicles, spawnMode = {}, 'ok'
assert(force(101))
current = spawned
assert(Store.read(101).state == 'UNPACKED')
loadedVehicles = { current }
failWrite = true
assert(not force(101) and not current.removed)
failWrite = false

-- Transfer markers prevent a pre-action snapshot from regenerating removed parts.
local previousRev = Store.read(101).revision
assert(Play.beginMutation(current))
current.parts.TireFrontLeft = { cond = 0 }
assert(Play.refresh(current, true))
assert(Store.read(101).parts.TireFrontLeft.item == nil)
assert(Store.read(101).revision > previousRev and not Store.read(101).mutationPending)
assert(Play.beginMutation(current))
restart({})
assert(Store.read(101).mutationPending and not force(101))
assert(not Play.canInteract(current))
assert(not Play.resolveMutation(player, { VehicleID = 101, Resolution = 'captureLive' }))
assert(Play.resolveMutation(admin, { VehicleID = 101, Resolution = 'captureLive' }))
assert(Play.canInteract(current))
loadedVehicles = {}
assert(force(101) and spawned.parts.TireFrontLeft.item == nil)

-- Retired claims cannot reappear even if world ModData rolls back.
local oldClaim = M.Json.copy(VCM.dbByVehicleID[101])
assert(Play.retire(101, true))
restart({ [101] = oldClaim })
assert(not VCM.dbByVehicleID[101] and Store.read(101).scrapped)
assert(Play.isStaleVehicle(spawned) and not force(101))
assert(Store.read(101).parts.TireFrontLeft.item == 'Base.NormalTire1')
assert(Store.read(101).claim == nil)
local released = claim(102, car(102))
local rec = M.Json.copy(VCM.dbByVehicleID[102])
assert(Play.retire(102, false))
restart({ [102] = rec })
assert(not VCM.dbByVehicleID[102] and not Play.isStaleVehicle(released))
assert(not force(102))
assert(Store.read(102).claim == nil and Store.read(102).parts.TireFrontLeft.item == 'Base.NormalTire1')
claim(102, released)
assert(Store.read(102).claim.OwnerPlayerID == 'owner')

-- Exercise the real VRO integration boundary: a client-side permission bypass
-- must still be rejected by the server before the original destructive command.
local salvageOriginalCalls, salvageAllowRemoval = 0, true
function getActivatedMods()
    return { contains = function(_, id) return id == 'VehicleSalvageOverhaulB42' end }
end
package.preload['TimedActions/ISVehicleSalvage'] = function()
    ISVehicleSalvage = { new = function() return {} end }
    return ISVehicleSalvage
end
package.preload['VRO_SalvageCommands'] = function()
    VRO_SalvageCommands = {
        removeVehicle = function(actualPlayer, args)
            salvageOriginalCalls = salvageOriginalCalls + 1
            local target = getVehicleById(args.vehicle)
            if salvageAllowRemoval and target then target.removed = true end
            return 'original removal result'
        end
    }
    return VRO_SalvageCommands
end
require 'TimedActions/ISVehicleSalvage_VCM_Patch'

local intruder = {
    getUsername = function() return 'intruder' end,
    getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end,
    getAccessLevel = function() return 'none' end,
}
local salvageCar = claim(105, car(105))
salvageTarget = salvageCar
local oldSalvageClaim = M.Json.copy(VCM.dbByVehicleID[105])
local deniedSalvageAction = ISVehicleSalvage:new(intruder, salvageCar)
assert(deniedSalvageAction.ignoreAction == true)
local ownerSalvageAction = ISVehicleSalvage:new(player, salvageCar)
assert(ownerSalvageAction.ignoreAction ~= true)
assert(VRO_SalvageCommands.removeVehicle(intruder, { vehicle = salvageCar:getId() }) == false)
assert(salvageOriginalCalls == 0 and not salvageCar.removed)
assert(VCM.dbByVehicleID[105].OwnerPlayerID == 'owner')
assert(not Store.read(105).mutationPending)
assert(VRO_SalvageCommands.removeVehicle(player, { vehicle = salvageCar:getId() }) == 'original removal result')
assert(salvageOriginalCalls == 1 and salvageCar.removed)
local detached = Store.read(105)
assert(detached.scrapped and detached.claim == nil)
assert(detached.parts.TireFrontLeft.item == 'Base.NormalTire1')
assert(VCM.dbByVehicleID[105] == nil and not force(105))
restart({ [105] = oldSalvageClaim })
assert(VCM.dbByVehicleID[105] == nil)
assert(Store.read(105).scrapped and Store.read(105).claim == nil)
assert(Store.read(105).parts.TireFrontLeft.item == 'Base.NormalTire1')
assert(not force(105))

-- A failed/cancelled VRO removal must keep the claim and clear its mutation
-- fence so the vehicle remains usable rather than becoming a false scrap.
local cancelledCar = claim(107, car(107))
salvageTarget = cancelledCar
salvageAllowRemoval = false
assert(VRO_SalvageCommands.removeVehicle(player, { vehicle = cancelledCar:getId() }) == 'original removal result')
assert(not cancelledCar.removed and not Store.read(107).scrapped)
assert(not Store.read(107).mutationPending)
salvageAllowRemoval = true
assert(VRO_SalvageCommands.removeVehicle(player, { vehicle = cancelledCar:getId() }) == 'original removal result')
assert(cancelledCar.removed and Store.read(107).scrapped and VCM.dbByVehicleID[107] == nil)
salvageTarget = nil

-- The vanilla burnt-wreck removal path must enforce the same ownership
-- rule and detach the claim only after the authoritative removal succeeds.
local function stubAction()
    return {
        new = function() return {} end,
        complete = function() return true end,
    }
end
ISUninstallVehiclePart = stubAction()
ISTakeGasolineFromVehicle = stubAction()
ISTakeEngineParts = stubAction()
ISInflateTire = stubAction()
ISDeflateTire = stubAction()
ISSmashWindow = stubAction()
ISOpenVehicleDoor = stubAction()
ISAddGasolineToVehicle = stubAction()
ISInstallVehiclePart = stubAction()
ISRepairEngine = stubAction()
ISRepairLightbar = stubAction()
local burntRemovalCalls = 0
ISRemoveBurntVehicle = {
    complete = function(action)
        burntRemovalCalls = burntRemovalCalls + 1
        action.vehicle.removed = true
        return true
    end
}
require 'VCMSharedOverrideVanilla'

local burntWreck = claim(106, car(106))
assert(ISRemoveBurntVehicle.complete({ vehicle = burntWreck, character = intruder }) == false)
assert(burntRemovalCalls == 0 and not burntWreck.removed)
assert(not Store.read(106).mutationPending)
assert(ISRemoveBurntVehicle.complete({ vehicle = burntWreck, character = player }) == true)
assert(burntRemovalCalls == 1 and burntWreck.removed)
assert(VCM.dbByVehicleID[106] == nil and not force(106))
assert(Store.read(106).scrapped and Store.read(106).claim == nil)
assert(Store.read(106).parts.TireFrontLeft.item == 'Base.NormalTire1')

-- Legacy orphan is preserved, but packedBy is not proof of ownership.
local orphan = car(103)
local legacy = M.Snapshot.capture(orphan)
legacy.state, legacy.settled, legacy.packedBy = 'PACKED', true, 'owner'
legacy.history = { { ev = 'PACKED', car = orphan:getSqlId(), x = 0, y = 0, z = 0 } }
assert(Store.write(103, legacy))
restart({})
assert(not VCM.dbByVehicleID[103] and Store.read(103))
assert(not Play.adoptLegacy(player, { VehicleID = 103, OwnerPlayerID = 'owner' }))
assert(Play.adoptLegacy(admin, { VehicleID = 103, OwnerPlayerID = 'owner' }))
assert(VCM.dbByVehicleID[103].StorageState == 'PACKED')
loadedVehicles = {}
assert(force(103))

-- Legacy claimed vehicles without a snapshot get a complete one at first sample.
restart({ [104] = { OwnerPlayerID = 'owner', CarModel = 'Base.Car' } })
assert(VCM.dbByVehicleID[104] and not force(104))
local oldLive = car(104)
assert(Play.refresh(oldLive, true))
assert(Store.read(104).parts.TireFrontLeft.item == 'Base.NormalTire1')
loadedVehicles = {}
assert(force(104))

-- Both A/B copies retain the complete historical body but no player link.
assert(Play.retire(104, true))
local detachedArchive = Store.read(104)
assert(detachedArchive.scrapped and detachedArchive.claim == nil)
assert(detachedArchive.parts.TireFrontLeft.item == 'Base.NormalTire1')
local b = Store.bucketOf(104)
for _, side in ipairs({ 'a', 'b' }) do
    local text = files[Store.path(b, side)]
    assert(text and text:find('"scrapped":true', 1, true))
    assert(text:find('"parts"', 1, true))
    assert(not text:find('"OwnerPlayerID"', 1, true))
end
-- Reproduce the production Kahlua overflow with exact historical ID and
-- A/B layout. Newest copy is the bad migration's claim-only placeholder.
local big = 1793974634258
local legacyBucket = 1244218820626
assert(Store.bucketOf(big) == 18 and Store.legacyBucketOf(big) == legacyBucket)
local legacyCar = car(big)
local body = M.Snapshot.capture(legacyCar)
body.modData.VCMVehicleID = big
body.state, body.settled, body.recoveryGeneration = "PACKED", true, 2
body.history = { { ev = "PACKED", t = 2000, car = legacyCar:getSqlId(), x = 0, y = 0, z = 0 } }
local claimRecord = { OwnerPlayerID = "owner", CarModel = "Base.Car", ClaimDateTime = 1, StorageState = "PACKED" }
local bad = { archiveVersion = 1, legacyNeedsSample = true, state = "UNPACKED", claim = M.Json.copy(claimRecord),
    recoveryGeneration = 0, revision = 0 }
bad.claim.StorageState = nil
local function rawBucket(bucket, side, gen, id, snapshot)
    files[Store.path(bucket, side)] = "MVC1 " .. gen .. "\n" .. id .. " " ..
        assert(M.Json.encode(snapshot)) .. "\nEND " .. gen .. " 1"
end
rawBucket(legacyBucket, "a", 173, big, body)
rawBucket(legacyBucket, "b", 174, big, bad)
restart({ [big] = claimRecord })
assert(Store.read(big).state == "PACKED" and Store.read(big).parts)
assert(VCM.dbByVehicleID[big].StorageState == "PACKED")
loadedVehicles = {}
assert(summon(big))
restart({})
assert(VCM.dbByVehicleID[big] and Store.read(big).parts)
assert(force(big))
assert(Play.retire(big, true))
restart({ [big] = claimRecord })
assert(not VCM.dbByVehicleID[big] and Store.read(big).scrapped)

-- If both copies really lack a body, retain ownership and the stored marker,
-- never create fake parts or consume that vehicle's recovery eligibility.
local noBody = big + 1
local noBodyBucket = Store.legacyBucketOf(noBody)
rawBucket(noBodyBucket, "a", 1, noBody, bad)
rawBucket(noBodyBucket, "b", 2, noBody, bad)
restart({ [noBody] = claimRecord })
assert(VCM.dbByVehicleID[noBody].StorageState == "PACKED")
assert(Store.read(noBody).state == "RECOVERING" and not force(noBody))
print('PASS permanent archive, detached ownership, VRO server authorization, full snapshot retention, A/B repair, canonical restart, missing-body preservation')
