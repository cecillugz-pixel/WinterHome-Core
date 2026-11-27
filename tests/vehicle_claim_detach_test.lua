-- Automated Lua 5.1 verification suite for WinterHome-Core vehicle claim detachment.
-- Loads the actual WinterHome-Core vehicle module Lua files against a lightweight
-- Project Zomboid B42.22.2 runtime mock (in-memory VFS, ModData, Events, ServerCommands).

local REPO = arg and arg[1] or "src/modules/vehicles"
package.path = table.concat({
    REPO .. "/shared/common/?.lua",
    REPO .. "/server/common/?.lua",
    REPO .. "/client/common/?.lua",
    package.path,
}, ";")

-- ---- Minimal PZ B42.22.2 runtime mocks ----
local simClient, simServer = false, true
function isClient() return simClient end
function isServer() return simServer end

local nowSec = 1000000
function getTimestamp() return nowSec end
function getTimestampMs() return nowSec * 1000 end
function ZombRand(n) return 42 % n end
function getText(k) return k end
function getTextOrNull(k) return nil end
function writeLog(tag, msg) if tostring(msg):find("Warning") or tostring(msg):find("FAILED") then print("LOG["..tostring(tag).."] "..tostring(msg)) end end

SandboxVars = { VCM = { MaxVehicle = 5, ClaimRetentionDays = 14 } }

local function makeEvent()
    local listeners = {}
    return {
        Add = function(fn) listeners[#listeners + 1] = fn end,
        Remove = function(fn)
            for i = #listeners, 1, -1 do
                if listeners[i] == fn then table.remove(listeners, i) end
            end
        end,
        Fire = function(...)
            local snapshot = {}
            for i, fn in ipairs(listeners) do snapshot[i] = fn end
            for _, fn in ipairs(snapshot) do fn(...) end
        end,
    }
end

Events = setmetatable({
    OnInitGlobalModData = makeEvent(),
    OnClientCommand = makeEvent(),
    OnServerCommand = makeEvent(),
    OnTick = makeEvent(),
    LoadChunk = makeEvent(),
    OnGameBoot = makeEvent(),
    OnServerStarted = makeEvent(),
    OnGameStart = makeEvent(),
    OnGameTimeLoaded = makeEvent(),
    OnFillWorldObjectContextMenu = makeEvent(),
    OnEnterVehicle = makeEvent(),
    OnExitVehicle = makeEvent(),
    OnSwitchVehicleSeat = makeEvent(),
}, { __index = function(t, k) local e = makeEvent(); rawset(t, k, e); return e end })

local globalModData = {}
ModData = {
    getOrCreate = function(key)
        globalModData[key] = globalModData[key] or {}
        return globalModData[key]
    end,
    add = function(key, tbl)
        globalModData[key] = tbl
    end,
}

local files = {}
local failWriteOnCount = nil
local writeCount = 0
function getFileReader(path)
    local content = files[path]
    if not content then return nil end
    local lines = {}
    for line in (content .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = line
    end
    local idx = 0
    return {
        readLine = function()
            idx = idx + 1
            return lines[idx]
        end,
        close = function() end,
    }
end

function getFileWriter(path)
    writeCount = writeCount + 1
    if failWriteOnCount and writeCount == failWriteOnCount then
        return nil
    end
    local buf = {}
    return {
        write = function(_, text) buf[#buf + 1] = text end,
        close = function() files[path] = table.concat(buf) end,
    }
end

function getWorld() return { getWorld = function() return "WinterHomeTest" end } end
function getCore() return { getGameMode = function() return "Multiplayer" end, getOptionFontSize = function() return 1 end } end

local serverCommands = {}
function sendServerCommand(a, b, c, d)
    if type(a) == "string" then
        serverCommands[#serverCommands + 1] = { target = "ALL", module = a, command = b, args = c }
    else
        serverCommands[#serverCommands + 1] = { target = a, module = b, command = c, args = d }
    end
end
function sendClientCommand() end

local function makeList(arr)
    return {
        size = function() return #arr end,
        get = function(_, i) return arr[i + 1] end,
        isEmpty = function() return #arr == 0 end,
        iterator = function()
            local i = 0
            return {
                hasNext = function() return i < #arr end,
                next = function() i = i + 1; return arr[i] end,
            }
        end,
    }
end

-- Faction / Safehouse mocks so we can test shared-access players!
local factionMembers = { owner = { "factionMate" } }
Faction = {
    getPlayerFaction = function(ownerName)
        local members = factionMembers[ownerName]
        if not members then return nil end
        return {
            getOwner = function() return ownerName end,
            getPlayers = function() return makeList(members) end,
        }
    end,
}
local safehouseMembers = { owner = { "safehouseMate" } }
SafeHouse = {
    getSafehouseByOwner = function(ownerName)
        local members = safehouseMembers[ownerName]
        if not members then return nil end
        return {
            getOwner = function() return ownerName end,
            getPlayers = function() return makeList(members) end,
        }
    end,
}

local function makePlayer(name, access, x, y, z)
    return {
        haloNotes = {},
        getUsername = function() return name end,
        getAccessLevel = function() return access or "none" end,
        getRole = function() return { getName = function() return access or "user" end, hasCapability = function() return false end } end,
        getX = function() return x or 10 end,
        getY = function() return y or 10 end,
        getZ = function() return z or 0 end,
        getSquare = function() return getCell():getGridSquare(x or 10, y or 10, z or 0) end,
        DistToSquared = function() return 1 end,
        getVehicle = function() return nil end,
        isDriving = function() return false end,
        setHaloNote = function(self, msg) self.haloNotes[#self.haloNotes + 1] = msg end,
    }
end

local loadedVehicles = {}
local nextRuntimeId = 1000
local function makeVehicle(sqlId, scriptName, x, y, z)
    nextRuntimeId = nextRuntimeId + 1
    local rid = nextRuntimeId
    local md = {}
    local parts = {
        {
            getId = function() return "TireFrontLeft" end,
            getCondition = function() return 88 end,
            getInventoryItem = function()
                return {
                    getFullType = function() return "Base.NormalTire1" end,
                    getCondition = function() return 88 end,
                    hasModData = function() return false end,
                    IsDrainable = function() return false end,
                }
            end,
            getItemType = function() return makeList({ "Base.NormalTire1" }) end,
            hasModData = function() return false end,
            getItemContainer = function() return nil end,
            isContainer = function() return false end,
            getDoor = function() return nil end,
            getWindow = function() return nil end,
            getLight = function() return nil end,
        },
        {
            getId = function() return "GasTank" end,
            getCondition = function() return 95 end,
            getInventoryItem = function()
                return {
                    getFullType = function() return "Base.NormalGasTank1" end,
                    getCondition = function() return 95 end,
                    hasModData = function() return false end,
                    IsDrainable = function() return false end,
                }
            end,
            getItemType = function() return makeList({ "Base.NormalGasTank1" }) end,
            hasModData = function() return false end,
            getItemContainer = function() return nil end,
            isContainer = function() return true end,
            getContainerContentAmount = function() return 20 end,
            getContainerCapacity = function() return 40 end,
            getDoor = function() return nil end,
            getWindow = function() return nil end,
            getLight = function() return nil end,
        },
    }
    local v = {
        removed = false,
        _x = x or 10, _y = y or 10, _z = z or 0,
        _sqlId = sqlId,
        _rid = rid,
        _script = scriptName or "Base.CarNormal",
        getId = function(self) return self._rid end,
        getSqlId = function(self) return self._sqlId end,
        getScriptName = function(self) return self._script end,
        getScript = function(self)
            return {
                getName = function() return self._script:match("%.(.+)$") or self._script end,
                getFullName = function() return self._script end,
                getCarModelName = function() return "CarNormal" end,
            }
        end,
        getX = function(self) return self._x end,
        getY = function(self) return self._y end,
        getZ = function(self) return self._z end,
        getSquare = function(self) return getCell():getGridSquare(self._x, self._y, self._z) end,
        getCurrentSpeedKmHour = function() return 0 end,
        isEngineRunning = function() return false end,
        hasModData = function() return true end,
        getModData = function() return md end,
        transmitModData = function() end,
        isRemovedFromWorld = function(self) return self.removed end,
        permanentlyRemove = function(self) self.removed = true end,
        getMaxPassengers = function() return 4 end,
        getCharacter = function() return nil end,
        getVehicleTowing = function() return nil end,
        getVehicleTowedBy = function() return nil end,
        getAnimals = function() return makeList({}) end,
        getCurrentKey = function() return nil end,
        getSkinIndex = function() return 0 end,
        getColorHue = function() return 0.5 end,
        getColorSaturation = function() return 0.5 end,
        getColorValue = function() return 0.5 end,
        getRust = function() return 0.1 end,
        getBloodIntensity = function() return 0 end,
        getEngineQuality = function() return 80 end,
        getEngineLoudness = function() return 40 end,
        getEnginePower = function() return 3000 end,
        getKeyId = function() return 777 + sqlId end,
        isHotwired = function() return false end,
        isAlarmed = function() return false end,
        getHeadlightsOn = function() return false end,
        getPartCount = function() return #parts end,
        getPartByIndex = function(_, idx) return parts[idx + 1] end,
        getPartById = function(_, pid)
            for _, p in ipairs(parts) do if p:getId() == pid then return p end end
        end,
        getGasTank = function() return parts[2] end,
    }
    loadedVehicles[#loadedVehicles + 1] = v
    return v
end

function getVehicleById(rid)
    for _, v in ipairs(loadedVehicles) do
        if v:getId() == rid then return v end
    end
    return nil
end

function getCell()
    return {
        getGridSquare = function(_, x, y, z)
            return { getX = function() return x end, getY = function() return y end, getZ = function() return z end }
        end,
        getVehicles = function() return makeList(loadedVehicles) end,
    }
end
function getScriptManager()
    return { getVehicle = function(_, name) return { name = name } end }
end
function getOnlinePlayers() return makeList({}) end
function getPlayer() return nil end

-- Load actual VCM server/shared modules
require "VCMShared"
require "VCMServer"

-- Stub Footprint.clear and Spawn.spawn for clean unit testing of rebuild/summon/forceRestore
VCMStorage.Footprint.clear = function() return nil end
VCMStorage.Fx.broadcast = function() end
local spawnedVehicles = {}
VCMStorage.Spawn.spawn = function(s, square, dir)
    local v = makeVehicle((s.entitySql or 1) + 500, s.script, square:getX(), square:getY(), square:getZ())
    local md = v:getModData()
    md.VCMVehicleID = s.modData and s.modData.VCMVehicleID
    md.VCMRecoveryGeneration = s.recoveryGeneration
    md.VCMArchiveRevision = s.revision
    spawnedVehicles[#spawnedVehicles + 1] = v
    return v
end

local Play = VCMStorage.Play
local Store = VCMStorage.Store
local Json = VCMStorage.Json

-- Initialize server state
VCM.OnServerInitGlobalModData(false)

local owner = makePlayer("owner", "none", 10, 10, 0)
local factionMate = makePlayer("factionMate", "none", 10, 10, 0)
local safehouseMate = makePlayer("safehouseMate", "none", 10, 10, 0)
local intruder = makePlayer("intruder", "none", 10, 10, 0)
local farOwner = makePlayer("owner", "none", 50, 50, 0)
local admin = makePlayer("admin", "admin", 10, 10, 0)

local function claimCar(p, sqlId)
    local v = makeVehicle(sqlId, "Base.CarNormal", 10, 10, 0)
    assert(VCM.claimVehicle(p, { vehicle = v:getId() }) == true, "claimVehicle failed")
    local claimId = v:getModData().VCMVehicleID
    assert(type(claimId) == "number", "VCMVehicleID not stamped")
    assert(VCM.dbByVehicleID[claimId] ~= nil, "claim not in dbByVehicleID")
    return v, claimId
end

local function restartServer(staleWorldModData)
    Store._resetForTests()
    globalModData["VCMByVehicleID"] = staleWorldModData or {}
    VCM.OnServerInitGlobalModData(false)
end

local function tryForce(p, claimId)
    return Play.forceRestore(p, { VehicleID = claimId, x = 10, y = 10, z = 0, dir = "N" })
end

local function trySummon(p, claimId)
    return Play.summon(p, { VehicleID = claimId, x = 10, y = 10, z = 0, dir = "N" })
end

local passed = 0
local function check(name, fn)
    fn()
    passed = passed + 1
    print("PASS [" .. passed .. "]: " .. name)
end

-- ============================================================================
-- TEST 1: B42 leading-backslash mod ID (\VehicleRepairOverhaul) + server-only
--         boot where client TimedActions/ISVehicleSalvage is absent + late load
-- ============================================================================
check("B42 \\VehicleRepairOverhaul mod detection & late VRO_SalvageCommands hook without ISVehicleSalvage", function()
    local activeMods = { ["\\VehicleRepairOverhaul"] = true }
    function getActivatedMods()
        return { contains = function(_, id) return activeMods[id] == true end }
    end
    -- Intentionally DO NOT preload TimedActions/ISVehicleSalvage OR VRO_SalvageCommands yet!
    package.loaded["TimedActions/ISVehicleSalvage_VCM_Patch"] = nil
    require "TimedActions/ISVehicleSalvage_VCM_Patch"
    -- Now VRO loads its server commands later (simulating mod load order)
    local origCalls = 0
    VRO_SalvageCommands = {
        removeVehicle = function(p, args)
            origCalls = origCalls + 1
            local target = getVehicleById(args.vehicle)
            if target then target.removed = true end
            return "vro_ok"
        end,
    }
    Events.OnServerStarted.Fire()
    assert(VCM.Compatibility.originalVROVehicleRemoval ~= nil, "late VRO_SalvageCommands hook was not installed")

    local car, claimId = claimCar(owner, 1)
    -- Enable faction & safehouse sharing to verify shared users CANNOT dismantle!
    assert(VCM.updateSpecifyVehicleUserPermission(owner, { VehicleID = claimId, AllowFactionAccess = true, AllowSafehouseAccess = true }))
    assert(VCM.getSimpleBooleanPermission(VCM.checkPermission(factionMate, car)) == true, "factionMate should have normal access")
    assert(VCM.getSimpleBooleanPermission(VCM.checkPermission(safehouseMate, car)) == true, "safehouseMate should have normal access")

    -- Intruder, factionMate, safehouseMate, and farOwner must all be rejected by server!
    assert(VRO_SalvageCommands.removeVehicle(intruder, { vehicle = car:getId() }) == false)
    assert(VRO_SalvageCommands.removeVehicle(factionMate, { vehicle = car:getId() }) == false)
    assert(VRO_SalvageCommands.removeVehicle(safehouseMate, { vehicle = car:getId() }) == false)
    assert(VRO_SalvageCommands.removeVehicle(farOwner, { vehicle = car:getId() }) == false)
    assert(origCalls == 0 and not car.removed and VCM.dbByVehicleID[claimId] ~= nil)
    assert(not Store.read(claimId).mutationPending)

    -- Owner dismantles the car!
    local oldClaimSnapshot = Json.copy(VCM.dbByVehicleID[claimId])
    serverCommands = {}
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() }) == "vro_ok")
    assert(origCalls == 1 and car.removed == true)

    -- Claim detached from server DB, broadcast to clients, snapshot preserved without claim!
    assert(VCM.dbByVehicleID[claimId] == nil, "claim still in VCM.dbByVehicleID")
    local sawUnclaimBroadcast = false
    for _, cmd in ipairs(serverCommands) do
        if cmd.module == "VCM" and cmd.command == "updateClientUnclaimVehicle" and cmd.args.VehicleID == claimId then
            sawUnclaimBroadcast = true
        end
    end
    assert(sawUnclaimBroadcast, "updateClientUnclaimVehicle not broadcast")

    local arch = Store.read(claimId)
    assert(arch and arch.scrapped == true and arch.state == "SCRAPPED")
    assert(arch.claim == nil and arch.packedBy == nil and arch.mutationPending == nil)
    assert(arch.parts and arch.parts.TireFrontLeft and arch.parts.TireFrontLeft.item == "Base.NormalTire1", "parts snapshot lost")
    assert(arch.script == "Base.CarNormal")

    -- Both A/B copies must be SCRAPPED, retain parts, and contain no OwnerPlayerID
    local b = Store.bucketOf(claimId)
    for _, side in ipairs({ "a", "b" }) do
        local text = files[Store.path(b, side)]
        assert(text and text:find('"scrapped":true', 1, true), "copy " .. side .. " missing scrapped")
        assert(text:find('"parts"', 1, true), "copy " .. side .. " missing parts")
        assert(not text:find('"OwnerPlayerID"', 1, true), "copy " .. side .. " leaked OwnerPlayerID")
    end

    -- Force restore & summon blocked
    assert(not tryForce(owner, claimId), "forceRestore should fail after salvage")
    assert(not trySummon(owner, claimId), "summon should fail after salvage")

    -- Even if VCM.dbByVehicleID[claimId] were artificially injected, forceRestore & summon STILL fail!
    VCM.dbByVehicleID[claimId] = Json.copy(oldClaimSnapshot)
    assert(not tryForce(owner, claimId), "forceRestore must still fail even with stale dbByVehicleID")
    assert(not trySummon(owner, claimId), "summon must still fail even with stale dbByVehicleID")
    VCM.dbByVehicleID[claimId] = nil

    -- Restart with stale world ModData: claim must NOT resurrect!
    restartServer({ [claimId] = oldClaimSnapshot })
    assert(VCM.dbByVehicleID[claimId] == nil, "stale ModData resurrected claim after restart")
    assert(Store.read(claimId).scrapped == true and Store.read(claimId).claim == nil)
    assert(Store.read(claimId).parts.TireFrontLeft.item == "Base.NormalTire1")
    assert(Play.isStaleVehicle(car) == true, "scrapped vehicle must be stale")
    assert(not tryForce(owner, claimId) and not trySummon(owner, claimId))
    assert(not Play.adoptLegacy(admin, { VehicleID = claimId, OwnerPlayerID = "owner" }))
    local okReclaim = Play.createClaim(car, claimId, Json.copy(oldClaimSnapshot))
    assert(not okReclaim, "scrapped vehicle ID must not be reclaimable")
end)

-- ============================================================================
-- TEST 2: Client ISVehicleSalvage:new & Admin dismantling + Unclaimed vehicle
-- ============================================================================
check("ISVehicleSalvage:new client/owner/faction/admin permission boundaries & unclaimed salvage", function()
    ISVehicleSalvage = { new = function() return { ok = true } end }
    Events.OnGameStart.Fire() -- hooks ISVehicleSalvage.new

    local car, claimId = claimCar(owner, 2)
    assert(VCM.updateSpecifyVehicleUserPermission(owner, { VehicleID = claimId, AllowFactionAccess = true }))

    assert(ISVehicleSalvage:new(intruder, car).ignoreAction == true)
    assert(ISVehicleSalvage:new(factionMate, car).ignoreAction == true)
    assert(ISVehicleSalvage:new(owner, car).ignoreAction ~= true)
    assert(ISVehicleSalvage:new(admin, car).ignoreAction ~= true)

    -- Admin dismantles owner's claimed car on server
    assert(VRO_SalvageCommands.removeVehicle(admin, { vehicle = car:getId() }) == "vro_ok")
    assert(car.removed and VCM.dbByVehicleID[claimId] == nil and Store.read(claimId).scrapped == true)

    -- Unclaimed car can still be salvaged by anyone
    local wildCar = makeVehicle(3, "Base.CarNormal", 10, 10, 0)
    assert(ISVehicleSalvage:new(intruder, wildCar).ignoreAction ~= true)
    assert(VRO_SalvageCommands.removeVehicle(intruder, { vehicle = wildCar:getId() }) == "vro_ok")
    assert(wildCar.removed == true)
end)

-- ============================================================================
-- TEST 3: Failed / Cancelled / Throwing VRO dismantling does NOT detach claim
-- ============================================================================
check("Failed, cancelled, and throwing VRO salvage preserves claim and clears mutationPending", function()
    local mode = "cancel"
    VRO_SalvageCommands = {
        removeVehicle = function(p, args)
            if mode == "throw" then error("simulated VRO crash") end
            if mode == "cancel" then return false end
            local target = getVehicleById(args.vehicle)
            if target then target.removed = true end
            return true
        end,
    }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()

    local car, claimId = claimCar(owner, 4)
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() }) == false)
    assert(not car.removed and VCM.dbByVehicleID[claimId] ~= nil)
    assert(not Store.read(claimId).scrapped and not Store.read(claimId).mutationPending)

    mode = "throw"
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() }) == false)
    assert(not car.removed and VCM.dbByVehicleID[claimId] ~= nil)
    assert(not Store.read(claimId).scrapped and not Store.read(claimId).mutationPending)

    -- Subsequent real dismantle succeeds cleanly
    mode = "ok"
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() }) == true)
    assert(car.removed and VCM.dbByVehicleID[claimId] == nil and Store.read(claimId).scrapped == true)
end)

-- ============================================================================
-- TEST 4: A/B Mirror Write #2 Failure still fences restart (gen N+1 > gen N)
-- ============================================================================
check("Partial A/B mirror failure (write #2 fails) still fences recovery after restart", function()
    local car, claimId = claimCar(owner, 5)
    local oldClaim = Json.copy(VCM.dbByVehicleID[claimId])
    -- Next write is beginMutation (writeCount+1), then Play.retire write #1 (writeCount+2),
    -- then Play.retire mirror write #2 (writeCount+3) -> make write #2 fail!
    failWriteOnCount = writeCount + 3
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() }) == true)
    failWriteOnCount = nil
    assert(VCM.dbByVehicleID[claimId] == nil and Store.read(claimId).scrapped == true)

    -- Restart with stale ModData: higher-gen SCRAPPED copy wins over older active copy!
    restartServer({ [claimId] = oldClaim })
    assert(VCM.dbByVehicleID[claimId] == nil)
    assert(Store.read(claimId).scrapped == true and Store.read(claimId).claim == nil)
    assert(not tryForce(owner, claimId) and not trySummon(owner, claimId))
end)

-- ============================================================================
-- TEST 5: Vanilla ISRemoveBurntVehicle:new() and :complete()
-- ============================================================================
check("Vanilla ISRemoveBurntVehicle:new() and :complete() enforce ownership, detach, and handle failure", function()
    local function stubAction()
        return { new = function() return {} end, complete = function() return true end }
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

    local burntShouldRemove = true
    local burntCalls = 0
    ISRemoveBurntVehicle = {
        new = function(self, character, vehicle) return { character = character, vehicle = vehicle } end,
        complete = function(self)
            burntCalls = burntCalls + 1
            if burntShouldRemove then self.vehicle.removed = true end
            return burntShouldRemove
        end,
    }
    require "VCMSharedOverrideVanilla"

    local car, claimId = claimCar(owner, 6)
    assert(VCM.updateSpecifyVehicleUserPermission(owner, { VehicleID = claimId, AllowFactionAccess = true }))

    -- New & complete reject intruder and factionMate
    assert(ISRemoveBurntVehicle:new(intruder, car).ignoreAction == true)
    assert(ISRemoveBurntVehicle:new(factionMate, car).ignoreAction == true)
    assert(ISRemoveBurntVehicle.complete({ character = intruder, vehicle = car }) == false)
    assert(ISRemoveBurntVehicle.complete({ character = factionMate, vehicle = car }) == false)
    assert(burntCalls == 0 and not car.removed and not Store.read(claimId).mutationPending)

    -- Cancelled/failed removal keeps claim and clears mutationPending
    burntShouldRemove = false
    assert(ISRemoveBurntVehicle.complete({ character = owner, vehicle = car }) == false)
    assert(burntCalls == 1 and not car.removed and VCM.dbByVehicleID[claimId] ~= nil)
    assert(not Store.read(claimId).scrapped and not Store.read(claimId).mutationPending)

    -- Successful removal detaches claim & preserves snapshot
    local oldClaim = Json.copy(VCM.dbByVehicleID[claimId])
    burntShouldRemove = true
    assert(ISRemoveBurntVehicle.complete({ character = owner, vehicle = car }) == true)
    assert(burntCalls == 2 and car.removed and VCM.dbByVehicleID[claimId] == nil)
    assert(Store.read(claimId).scrapped == true and Store.read(claimId).claim == nil)
    assert(Store.read(claimId).parts.TireFrontLeft.item == "Base.NormalTire1")
    assert(not tryForce(owner, claimId) and not trySummon(owner, claimId))

    restartServer({ [claimId] = oldClaim })
    assert(VCM.dbByVehicleID[claimId] == nil and not tryForce(owner, claimId))
end)

-- ============================================================================
-- TEST 6: OnClientCommand fallback observer catches local VRO command handlers
-- ============================================================================
check("OnClientCommand fallback observer detaches claim even if VRO uses a local handler", function()
    local car, claimId = claimCar(owner, 7)
    -- Register a local handler directly on Events.OnClientCommand (bypassing VRO_SalvageCommands)
    local localHandler = function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" then
            local target = getVehicleById(args.vehicle)
            if target then target.removed = true end
        end
    end
    Events.OnClientCommand.Add(localHandler)
    -- Re-run OnServerStarted so afterObserver moves to the end
    Events.OnServerStarted.Fire()

    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = car:getId() })
    Events.OnClientCommand.Remove(localHandler)

    assert(car.removed == true)
    assert(VCM.dbByVehicleID[claimId] == nil, "fallback observer failed to unclaim")
    assert(Store.read(claimId).scrapped == true and Store.read(claimId).claim == nil)
    assert(not tryForce(owner, claimId))
end)

-- ============================================================================
-- TEST 7: Duplicate retire cannot downgrade SCRAPPED to RELEASED & RELEASED allows reclaim
-- ============================================================================
check("SCRAPPED is irreversible; normal RELEASED preserves snapshot & allows legitimate re-claim", function()
    local car1, id1 = claimCar(owner, 8)
    assert(Play.retire(id1, true))
    assert(Play.retire(id1, false)) -- must NOT downgrade SCRAPPED -> RELEASED
    local a1 = Store.read(id1)
    assert(a1.scrapped == true and a1.released == nil and a1.state == "SCRAPPED")

    -- Normal voluntary unclaim -> RELEASED -> cannot forceRestore -> CAN legitimately re-claim
    local car2, id2 = claimCar(owner, 9)
    assert(VCM.unclaimVehicle(owner, id2) == true)
    assert(VCM.dbByVehicleID[id2] == nil)
    local a2 = Store.read(id2)
    assert(a2.released == true and a2.scrapped == nil and a2.claim == nil)
    assert(a2.parts.TireFrontLeft.item == "Base.NormalTire1")
    assert(not tryForce(owner, id2))
    assert(VCM.claimVehicle(intruder, { vehicle = car2:getId() }) == true)
    assert(VCM.dbByVehicleID[id2].OwnerPlayerID == "intruder")
end)

-- ============================================================================
-- TEST 8: Normal vehicle management (pack -> summon -> forceRestore) unaffected
-- ============================================================================
check("Normal claim -> pack -> summon -> forceRestore workflow remains intact", function()
    local car, claimId = claimCar(owner, 10)
    Play.intent(owner, { vehicle = car:getId() })
    assert(Play.pack(owner, car) == true, "pack failed")
    assert(car.removed == true and VCM.dbByVehicleID[claimId].StorageState == "PACKED")
    assert(trySummon(owner, claimId) == true, "summon failed")
    assert(VCM.dbByVehicleID[claimId].StorageState == nil)
    assert(tryForce(owner, claimId) == true, "forceRestore failed on active claim")
    assert(VCM.dbByVehicleID[claimId] ~= nil)
end)

-- ============================================================================
-- TEST 9: Client-side VCMClient.updateClientUnclaimVehicle removes vehicle from UI
-- ============================================================================
check("Client updateClientUnclaimVehicle clears client cache & triggers UI list refresh", function()
    local uiRefreshed, adminRefreshed = false, false
    VCM.UI = {
        UserInstance = { listVehicles = {}, updateListVehicles = function() uiRefreshed = true end },
        AdminInstance = { reloadData = function() adminRefreshed = true end },
    }
    simClient, simServer = true, false
    require "VCMClient"
    VCM.dbByVehicleID = { [999] = { OwnerPlayerID = "owner", CarModel = "Base.CarNormal" } }
    VCM.updateClientUnclaimVehicle({ VehicleID = 999, OwnerPlayerID = "owner" })
    assert(VCM.dbByVehicleID[999] == nil, "client cache not cleared")
    assert(uiRefreshed and adminRefreshed, "client UIs not refreshed")
    simClient, simServer = false, true
end)


-- ============================================================================
-- TEST 10: B42 ISVehicleSalvage:complete() server-side path & NO_SNAPSHOT scrap
-- ============================================================================
check("B42 ISVehicleSalvage:complete() server-side dismantling & NO_SNAPSHOT salvage edge case", function()
    local compCalls = 0
    ISVehicleSalvage = {
        new = function(self, ch, v) return { character = ch, vehicle = v } end,
        complete = function(self)
            compCalls = compCalls + 1
            self.vehicle.removed = true
            return true
        end,
    }
    VCM.Compatibility.wrappedISVehicleSalvageNew = nil
    VCM.Compatibility.wrappedISVehicleSalvageComplete = nil
    Events.OnServerStarted.Fire()

    local car, claimId = claimCar(owner, 11)
    assert(ISVehicleSalvage.complete({ character = intruder, vehicle = car }) == false)
    assert(compCalls == 0 and not car.removed)
    assert(ISVehicleSalvage.complete({ character = owner, vehicle = car }) == true)
    assert(compCalls == 1 and car.removed and VCM.dbByVehicleID[claimId] == nil)
    assert(Store.read(claimId).scrapped == true and Store.read(claimId).claim == nil)

    -- Claim with missing archive file (NO_SNAPSHOT) still durably scraps & unclaims
    local ghostCar = makeVehicle(12, "Base.CarNormal", 10, 10, 0)
    local ghostId = 555555
    ghostCar:getModData().VCMVehicleID = ghostId
    VCM.dbByVehicleID[ghostId] = { OwnerPlayerID = "owner", CarModel = "Base.CarNormal" }
    ghostCar.removed = true
    assert(Play.retireSalvagedClaim(ghostCar, owner, {
        wasPresent = true, runtimeId = ghostCar:getId(), claimId = ghostId, generation = 0, entitySql = ghostCar:getSqlId()
    }) == true)
    assert(VCM.dbByVehicleID[ghostId] == nil)
    assert(Store.read(ghostId).scrapped == true and Store.read(ghostId).claim == nil)
end)


-- ============================================================================
-- TEST 11: Issue 1 - OnClientCommand fallback blocks intruder/faction/safehouse
--          BEFORE local VRO handler can remove the vehicle entity
-- ============================================================================
check("Fallback OnClientCommand observer rejects intruder, factionMate, safehouseMate & farOwner BEFORE removal", function()
    local savedCommands = VRO_SalvageCommands
    local savedWrapped = VCM.Compatibility.wrappedVROVehicleRemoval
    VRO_SalvageCommands = nil
    VCM.Compatibility.wrappedVROVehicleRemoval = nil

    local localCalls = 0
    local localHandler = function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" then
            if type(args) ~= "table" or type(args.vehicle) ~= "number" then return end
            localCalls = localCalls + 1
            local target = getVehicleById(args.vehicle)
            if target then target.removed = true end
        end
    end
    Events.OnClientCommand.Add(localHandler)
    Events.OnServerStarted.Fire() -- keeps afterObserver at the end

    local car, claimId = claimCar(owner, 21)
    assert(VCM.updateSpecifyVehicleUserPermission(owner, {
        VehicleID = claimId, AllowFactionAccess = true, AllowSafehouseAccess = true
    }))

    -- Normal intruder, faction member, safehouse member, and out-of-range owner MUST be blocked before removal!
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", intruder, { vehicle = car:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", factionMate, { vehicle = car:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", safehouseMate, { vehicle = car:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", farOwner, { vehicle = car:getId() })
    assert(localCalls == 0, "local VRO handler should not have removed vehicle for unauthorized players")
    assert(not car.removed and VCM.dbByVehicleID[claimId] ~= nil)
    assert(not Store.read(claimId).mutationPending)

    -- Owner succeeds through the same local handler and claim is detached!
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = car:getId() })
    Events.OnClientCommand.Remove(localHandler)
    VRO_SalvageCommands = savedCommands
    VCM.Compatibility.wrappedVROVehicleRemoval = savedWrapped
    Events.OnServerStarted.Fire()

    assert(localCalls == 1 and car.removed == true)
    assert(VCM.dbByVehicleID[claimId] == nil)
    assert(Store.read(claimId).scrapped == true and Store.read(claimId).claim == nil)
    assert(not tryForce(owner, claimId) and not trySummon(owner, claimId))
end)

-- ============================================================================
-- TEST 12: Issue 2A - First SCRAPPED write failure -> hidden from clients,
--          blocked from recovery, auto-finalized on OnTick retry
-- ============================================================================
check("First SCRAPPED write failure hides claim immediately and auto-finalizes via OnTick retry", function()
    local car, claimId = claimCar(owner, 22)
    serverCommands = {}
    -- writeCount+1 = beginMutation, writeCount+2 = Play.retire Write #1 -> FAIL Write #1!
    failWriteOnCount = writeCount + 2
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() }) == true)
    failWriteOnCount = nil

    assert(car.removed == true)
    assert(VCM.dbByVehicleID[claimId] and VCM.dbByVehicleID[claimId].PendingScrapConfirmed == true)
    assert(VCM.getOwnClaimCount("owner") == 0, "confirmed pending scrap must not consume quota")

    -- Immediately broadcast unclaim to clients & excluded from requestClaimSyncPage!
    local sawUnclaim = false
    for _, cmd in ipairs(serverCommands) do
        if cmd.module == "VCM" and cmd.command == "updateClientUnclaimVehicle" and cmd.args.VehicleID == claimId then
            sawUnclaim = true
        end
    end
    assert(sawUnclaim, "expected immediate updateClientUnclaimVehicle broadcast")

    serverCommands = {}
    VCM.requestClaimSyncPage(owner, { token = "tok_pending_1", page = 1 })
    local sawPage = false
    for _, cmd in ipairs(serverCommands) do
        if cmd.command == "claimSyncPage" then
            sawPage = true
            for _, row in ipairs(cmd.args.rows) do
                assert(row.VehicleID ~= claimId, "PendingScrapConfirmed car leaked into claimSyncPage")
            end
        end
    end
    assert(sawPage)
    assert(not tryForce(owner, claimId) and not trySummon(owner, claimId))

    -- Advance clock by 6 seconds and fire OnTick -> automatic retry finalizes SCRAPPED & removes claim!
    nowSec = nowSec + 6
    Events.OnTick.Fire()
    assert(VCM.dbByVehicleID[claimId] == nil, "OnTick retry did not finalize and unclaim")
    local arch = Store.read(claimId)
    assert(arch and arch.scrapped == true and arch.claim == nil)
    assert(arch.parts and arch.parts.TireFrontLeft.item == "Base.NormalTire1")
    assert(not tryForce(owner, claimId) and not trySummon(owner, claimId))
end)

-- ============================================================================
-- TEST 13: Issue 2B - First SCRAPPED write failure + restart auto-finalizes,
--          while uncertain mutationPending (no PendingScrapConfirmed) does NOT auto-scrap
-- ============================================================================
check("Restart auto-finalizes confirmed PendingScrapConfirmed while preserving uncertain mutationPending", function()
    -- Car A: confirmed dismantle whose first Store write failed before restart
    local carA, idA = claimCar(owner, 23)
    failWriteOnCount = writeCount + 2 -- fail Play.retire Write #1
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = carA:getId() }) == true)
    failWriteOnCount = nil
    assert(VCM.dbByVehicleID[idA] and VCM.dbByVehicleID[idA].PendingScrapConfirmed == true)

    -- Car B: interrupted action (mutationPending=true on disk, entity state uncertain -> NO PendingScrapConfirmed)
    local carB, idB = claimCar(owner, 24)
    assert(Play.beginMutation(carB) == true)
    assert(Store.read(idB).mutationPending == true)
    assert(VCM.dbByVehicleID[idB].PendingScrapConfirmed == nil)

    -- Simulate restart with current ModData
    local savedModData = Json.copy(VCM.dbByVehicleID)
    restartServer(savedModData)

    -- Car A MUST be auto-finalized to SCRAPPED and removed from VCM.dbByVehicleID!
    assert(VCM.dbByVehicleID[idA] == nil, "confirmed pending scrap was not auto-finalized on restart")
    local archA = Store.read(idA)
    assert(archA and archA.scrapped == true and archA.claim == nil)
    assert(archA.parts and archA.parts.TireFrontLeft.item == "Base.NormalTire1")
    assert(not tryForce(owner, idA) and not trySummon(owner, idA))

    -- Car B MUST NOT be auto-scrapped; stays in VCM.dbByVehicleID with mutationPending blocking recovery until admin resolves!
    assert(VCM.dbByVehicleID[idB] ~= nil, "uncertain mutationPending car must NOT be auto-unclaimed")
    local archB = Store.read(idB)
    assert(archB and not archB.scrapped and archB.mutationPending == true)
    assert(not tryForce(owner, idB) and not trySummon(owner, idB))
    assert(Play.resolveMutation(admin, { VehicleID = idB, Resolution = "useArchive" }) == true)
    assert(not Store.read(idB).mutationPending)
    -- Clean up Car B so quota stays tidy
    assert(VCM.unclaimVehicle(owner, idB) == true)
end)

-- ============================================================================
-- TEST 14: Issue 3A - NO_SNAPSHOT & snapshot-capture-failing legacy claim
--          works through NORMAL VRO & vanilla burnt salvage entries (and rollback)
-- ============================================================================
check("NO_SNAPSHOT claim (even when Snapshot.capture fails) succeeds through normal VRO & burnt salvage entries", function()
    local origCapture = VCMStorage.Snapshot.capture
    -- Force Snapshot.capture to fail to simulate broken/legacy vehicle where re-sampling fails
    VCMStorage.Snapshot.capture = function() error("simulated broken vehicle part") end

    -- 14a: VRO normal server entry with NO_SNAPSHOT + capture failure + cancel/rollback first, then succeed
    local car1 = makeVehicle(25, "Base.CarNormal", 10, 10, 0)
    local id1 = 777001
    car1:getModData().VCMVehicleID = id1
    VCM.dbByVehicleID[id1] = { OwnerPlayerID = "owner", CarModel = "Base.CarNormal", ClaimDateTime = nowSec }

    -- Test cancel/fail path: VRO does not remove vehicle -> abortMutation clears mutationPending
    local origVRO = VCM.Compatibility.originalVROVehicleRemoval
    local allowRemove = false
    VRO_SalvageCommands = {
        removeVehicle = function(p, args)
            local target = getVehicleById(args.vehicle)
            if allowRemove and target then target.removed = true end
            return allowRemove
        end,
    }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()

    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car1:getId() }) == false)
    assert(not car1.removed and VCM.dbByVehicleID[id1] ~= nil)
    assert(not Store.read(id1).mutationPending, "abortMutation failed to clear mutationPending on cancelled NO_SNAPSHOT salvage")

    -- Now allow removal through normal VRO entry -> succeeds & durably scraps!
    allowRemove = true
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car1:getId() }) == true)
    assert(car1.removed and VCM.dbByVehicleID[id1] == nil)
    assert(Store.read(id1).scrapped == true and Store.read(id1).claim == nil)

    -- 14b: Vanilla ISRemoveBurntVehicle:complete() with NO_SNAPSHOT + capture failure
    local car2 = makeVehicle(26, "Base.CarNormal", 10, 10, 0)
    local id2 = 777002
    car2:getModData().VCMVehicleID = id2
    VCM.dbByVehicleID[id2] = { OwnerPlayerID = "owner", CarModel = "Base.CarNormal", ClaimDateTime = nowSec }
    assert(ISRemoveBurntVehicle.complete({ character = owner, vehicle = car2 }) == true)
    assert(car2.removed and VCM.dbByVehicleID[id2] == nil)
    assert(Store.read(id2).scrapped == true and Store.read(id2).claim == nil)

    -- Restore Snapshot.capture & VRO_SalvageCommands
    VCMStorage.Snapshot.capture = origCapture
    VRO_SalvageCommands = { removeVehicle = origVRO }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()

    -- Verify restart keeps both NO_SNAPSHOT scrapped claims dead
    restartServer({ [id1] = { OwnerPlayerID = "owner" }, [id2] = { OwnerPlayerID = "owner" } })
    assert(VCM.dbByVehicleID[id1] == nil and VCM.dbByVehicleID[id2] == nil)
    assert(not tryForce(owner, id1) and not tryForce(owner, id2))
end)

-- ============================================================================
-- TEST 15: Issue 3B - CORRUPT archive is blocked before removal & preserved intact
-- ============================================================================
check("CORRUPT archive blocks both VRO and vanilla dismantling before removal and stays untouched on disk", function()
    local car, claimId = claimCar(owner, 27)
    local b = Store.bucketOf(claimId)
    local corruptContent = "MVC1 999\n" .. tostring(claimId) .. " {BROKEN_JSON\nEND 999 1"
    files[Store.path(b, "a")] = corruptContent
    files[Store.path(b, "b")] = corruptContent
    Store._resetForTests()
    -- Re-point VCM.dbByVehicleID without wiping it (simulate runtime corruption detection)
    local okVRO = VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() })
    assert(okVRO == false, "VRO salvage must reject CORRUPT archive")
    assert(not car.removed, "vehicle must NOT be removed when archive is CORRUPT")

    local okBurnt = ISRemoveBurntVehicle.complete({ character = owner, vehicle = car })
    assert(okBurnt == false, "burnt salvage must reject CORRUPT archive")
    assert(not car.removed, "burnt vehicle must NOT be removed when archive is CORRUPT")

    -- Verify corrupt files on disk are preserved verbatim for admin investigation
    assert(files[Store.path(b, "a")] == corruptContent, "corrupt copy A was modified")
    assert(files[Store.path(b, "b")] == corruptContent, "corrupt copy B was modified")
end)


-- ============================================================================
-- TEST 16: Sudden crash BEFORE world ModData save (using LAST FLUSHED ModData)
--          -> enters explicit MutationPending reconciliation state, blocks
--          recovery, visible via Play.listPendingMutations, resolvable to
--          SCRAPPED by admin; plus adminMarkScrapped for pre-fix historical cars
-- ============================================================================
check("Sudden crash before ModData save enters MutationPending reconciliation & admin SCRAPPED workflow", function()
    local car, id = claimCar(owner, 28)
    -- Snapshot the LAST FLUSHED ModData BEFORE dismantling (no PendingScrapConfirmed!)
    local lastFlushedModData = Json.copy(VCM.dbByVehicleID)

    -- Owner dismantles, but Store.write Write #1 fails AND server crashes BEFORE ModData saves
    failWriteOnCount = writeCount + 2
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() }) == true)
    failWriteOnCount = nil
    assert(car.removed == true)

    -- Restart using LAST FLUSHED ModData (simulating power loss before world save)
    restartServer(lastFlushedModData)

    -- Must NOT silently auto-scrap; must explicitly surface MutationPending reconciliation state!
    assert(VCM.dbByVehicleID[id] ~= nil, "unconfirmed crash state must remain for admin reconciliation")
    assert(VCM.dbByVehicleID[id].MutationPending == true, "MutationPending flag must be surfaced on claim")
    assert(Store.read(id).mutationPending == true and not Store.read(id).scrapped)
    assert(not tryForce(owner, id) and not trySummon(owner, id), "recovery must stay blocked in reconciliation state")

    -- Non-admin cannot query or resolve; admin sees it in listPendingMutations()
    assert(Play.listPendingMutations(intruder) == nil)
    local pending = Play.listPendingMutations(admin)
    local found = false
    for _, item in ipairs(pending) do
        if item.VehicleID == id and item.OwnerPlayerID == "owner" then found = true end
    end
    assert(found, "admin listPendingMutations() must include interrupted vehicle")
    assert(Play.resolveMutation(intruder, { VehicleID = id, Resolution = "scrapped" }) == false)

    -- Admin resolves verified-dismantled vehicle as SCRAPPED
    assert(Play.resolveMutation(admin, { VehicleID = id, Resolution = "scrapped" }) == true)
    assert(VCM.dbByVehicleID[id] == nil)
    assert(Store.read(id).scrapped == true and Store.read(id).claim == nil)
    assert(Store.read(id).parts and Store.read(id).parts.TireFrontLeft.item == "Base.NormalTire1")
    assert(not tryForce(owner, id) and not trySummon(owner, id))

    -- Historical pre-fix dismantled car (no mutationPending) via adminMarkScrapped:
    -- Refuses while live entity is loaded; succeeds once entity is absent and writes SCRAPPED (not RELEASED)
    local histCar, histId = claimCar(owner, 29)
    assert(Play.adminMarkScrapped(intruder, { VehicleID = histId }) == false)
    assert(Play.adminMarkScrapped(admin, { VehicleID = histId }) == false, "must refuse while live car is loaded")
    histCar.removed = true
    assert(Play.adminMarkScrapped(admin, { VehicleID = histId }) == true)
    assert(VCM.dbByVehicleID[histId] == nil)
    local histArch = Store.read(histId)
    assert(histArch.scrapped == true and histArch.released == nil and histArch.claim == nil)
    assert(histArch.parts and histArch.parts.TireFrontLeft.item == "Base.NormalTire1")
    assert(not tryForce(owner, histId))
end)

-- ============================================================================
-- TEST 17: Global VRO wrapper AND local OnClientCommand handler coexisting:
--          - shared/unauthorized players rejected BEFORE entity removal
--          - owner dismantling persists beginMutation() BEFORE local removal
--          - single beginMutation + single retireSalvagedClaim on BOTH paths
-- ============================================================================
check("Coexisting global VRO wrapper + local handler: pre-removal auth, pre-removal mutationPending, single registration/finalization", function()
    assert(VRO_SalvageCommands and VRO_SalvageCommands.removeVehicle == VCM.Compatibility.wrappedVROVehicleRemoval,
        "global VRO wrapper must be installed for coexistence test")

    local beginCalls, retireCalls = 0, 0
    local origBegin = Play.beginMutation
    local origRetireSalvaged = Play.retireSalvagedClaim
    Play.beginMutation = function(...)
        beginCalls = beginCalls + 1
        return origBegin(...)
    end
    Play.retireSalvagedClaim = function(...)
        retireCalls = retireCalls + 1
        return origRetireSalvaged(...)
    end

    -- 17A + 17B: Local handler bypasses global VRO_SalvageCommands.removeVehicle while global wrapper is installed
    local localCalls, sawMutationPendingBeforeRemoval = 0, false
    local localHandler = function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" then
            if type(args) ~= "table" or type(args.vehicle) ~= "number" then return end
            localCalls = localCalls + 1
            local target = getVehicleById(args.vehicle)
            if target then
                local cid = target:getModData().VCMVehicleID
                sawMutationPendingBeforeRemoval = cid ~= nil and Store.read(cid).mutationPending == true
                target.removed = true
            end
        end
    end
    Events.OnClientCommand.Add(localHandler)
    Events.OnServerStarted.Fire() -- keeps afterObserver at the end

    local car1, id1 = claimCar(owner, 30)
    assert(VCM.updateSpecifyVehicleUserPermission(owner, {
        VehicleID = id1, AllowFactionAccess = true, AllowSafehouseAccess = true
    }))

    -- Intruder, factionMate, safehouseMate rejected BEFORE local handler runs
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", intruder, { vehicle = car1:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", factionMate, { vehicle = car1:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", safehouseMate, { vehicle = car1:getId() })
    assert(localCalls == 0 and beginCalls == 0 and not car1.removed)

    -- Owner dismantles through local handler: MUST have mutationPending BEFORE removal, 1 begin, 1 retire
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = car1:getId() })
    Events.OnClientCommand.Remove(localHandler)
    assert(localCalls == 1 and car1.removed == true)
    assert(sawMutationPendingBeforeRemoval == true, "mutationPending was NOT persisted before local handler removed car")
    assert(beginCalls == 1, "expected exactly 1 beginMutation call, got " .. tostring(beginCalls))
    assert(retireCalls == 1, "expected exactly 1 retireSalvagedClaim call, got " .. tostring(retireCalls))
    assert(VCM.dbByVehicleID[id1] == nil and Store.read(id1).scrapped == true and not tryForce(owner, id1))

    -- 17C: OnClientCommand dispatches to wrapped global VRO_SalvageCommands.removeVehicle -> still 1 begin, 1 retire!
    beginCalls, retireCalls = 0, 0
    local dispatchHandler = function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" and VRO_SalvageCommands and VRO_SalvageCommands.removeVehicle then
            VRO_SalvageCommands.removeVehicle(p, args)
        end
    end
    Events.OnClientCommand.Add(dispatchHandler)
    Events.OnServerStarted.Fire()

    local car2, id2 = claimCar(owner, 31)
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = car2:getId() })
    Events.OnClientCommand.Remove(dispatchHandler)
    assert(car2.removed == true)
    assert(beginCalls == 1, "expected exactly 1 beginMutation call via global dispatch, got " .. tostring(beginCalls))
    assert(retireCalls == 1, "expected exactly 1 retireSalvagedClaim call via global dispatch, got " .. tostring(retireCalls))
    assert(VCM.dbByVehicleID[id2] == nil and Store.read(id2).scrapped == true and not tryForce(owner, id2))

    Play.beginMutation = origBegin
    Play.retireSalvagedClaim = origRetireSalvaged
end)


-- ============================================================================
-- TEST 18: Same VRO OnClientCommand passes through a non-removing global
--          wrapper FIRST, then a later local handler removes the entity:
--          - mutationPending stays armed between global wrapper and local handler
--          - single beginMutation + single retireSalvagedClaim
--          - standalone wrapper & TimedAction complete() still finalize immediately
-- ============================================================================
check("Single OnClientCommand: non-removing global wrapper followed by removing local handler keeps fence & retires once", function()
    local savedOrigVRO = VCM.Compatibility.originalVROVehicleRemoval
    local globalCalls, localCalls = 0, 0
    local sawFenceInLocal = false

    -- Global VRO_SalvageCommands.removeVehicle runs FIRST and does NOT remove the car
    VRO_SalvageCommands = {
        removeVehicle = function(p, args)
            globalCalls = globalCalls + 1
            return false
        end,
    }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()

    local beginCalls, retireCalls = 0, 0
    local origBegin = Play.beginMutation
    local origRetireSalvaged = Play.retireSalvagedClaim
    Play.beginMutation = function(...)
        beginCalls = beginCalls + 1
        return origBegin(...)
    end
    Play.retireSalvagedClaim = function(...)
        retireCalls = retireCalls + 1
        return origRetireSalvaged(...)
    end

    local globalDispatcher = function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" and VRO_SalvageCommands then
            VRO_SalvageCommands.removeVehicle(p, args)
        end
    end
    local laterLocalRemover = function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" then
            if type(args) ~= "table" or type(args.vehicle) ~= "number" then return end
            localCalls = localCalls + 1
            local target = getVehicleById(args.vehicle)
            if target then
                local cid = target:getModData().VCMVehicleID
                sawFenceInLocal = cid ~= nil and Store.read(cid).mutationPending == true
                target.removed = true
            end
        end
    end

    Events.OnClientCommand.Add(globalDispatcher)
    Events.OnClientCommand.Add(laterLocalRemover)
    Events.OnServerStarted.Fire() -- keeps afterVROClientCommand at the very end

    local car, id = claimCar(owner, 32)
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = car:getId() })

    Events.OnClientCommand.Remove(globalDispatcher)
    Events.OnClientCommand.Remove(laterLocalRemover)

    assert(globalCalls == 1 and localCalls == 1 and car.removed == true)
    assert(sawFenceInLocal == true, "mutationPending was cleared prematurely after non-removing global wrapper")
    assert(beginCalls == 1, "expected 1 beginMutation, got " .. tostring(beginCalls))
    assert(retireCalls == 1, "expected 1 retireSalvagedClaim, got " .. tostring(retireCalls))
    assert(VCM.dbByVehicleID[id] == nil and Store.read(id).scrapped == true)
    assert(not tryForce(owner, id) and not trySummon(owner, id))

    -- Standalone non-removing global call (outside OnClientCommand) still rolls back immediately
    beginCalls, retireCalls = 0, 0
    local car2, id2 = claimCar(owner, 33)
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car2:getId() }) == false)
    assert(beginCalls == 1 and retireCalls == 0 and not car2.removed)
    assert(not Store.read(id2).mutationPending, "standalone non-removing wrapper must clear mutationPending")
    assert(VCM.unclaimVehicle(owner, id2) == true)

    -- Restore original spies & VRO_SalvageCommands
    Play.beginMutation = origBegin
    Play.retireSalvagedClaim = origRetireSalvaged
    VRO_SalvageCommands = { removeVehicle = savedOrigVRO }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()
end)

-- ============================================================================
-- TEST 19: Unified admin SCRAPPED server guards:
--          - rejects normal PACKED / RECOVERING vehicles
--          - rejects pending-reconciliation vehicle that still has a live loaded entity
--          - succeeds for verified-dismantled historical vehicle (writes SCRAPPED)
-- ============================================================================
check("Unified admin SCRAPPED guards reject PACKED/RECOVERING & loaded pending cars, allow verified dismantled history", function()
    -- 19A: Normal PACKED vehicle must be rejected by storageAdminMarkScrapped
    local packedCar, packedId = claimCar(owner, 34)
    Play.intent(owner, { vehicle = packedCar:getId() })
    assert(Play.pack(owner, packedCar) == true)
    assert(VCM.dbByVehicleID[packedId].StorageState == "PACKED")
    assert(Play.adminMarkScrapped(admin, { VehicleID = packedId }) == false, "must reject PACKED vehicle")
    assert(VCM.dbByVehicleID[packedId] ~= nil and VCM.dbByVehicleID[packedId].StorageState == "PACKED")
    assert(trySummon(owner, packedId) == true, "PACKED vehicle must remain summonable after rejected admin scrap")
    assert(VCM.unclaimVehicle(owner, packedId) == true)

    -- 19B: Pending-reconciliation vehicle WITH a live loaded entity must be rejected by BOTH admin scrap entries
    local liveCar, liveId = claimCar(owner, 35)
    assert(Play.beginMutation(liveCar) == true)
    assert(Store.read(liveId).mutationPending == true)
    assert(Play.resolveMutation(admin, { VehicleID = liveId, Resolution = "scrapped" }) == false,
        "resolveMutation('scrapped') must reject while live entity is loaded")
    assert(Play.adminMarkScrapped(admin, { VehicleID = liveId }) == false,
        "adminMarkScrapped must reject while live entity is loaded")
    assert(VCM.dbByVehicleID[liveId] ~= nil and Store.read(liveId).mutationPending == true)

    -- Once entity is actually absent, resolveMutation('scrapped') succeeds
    liveCar.removed = true
    assert(Play.resolveMutation(admin, { VehicleID = liveId, Resolution = "scrapped" }) == true)
    assert(VCM.dbByVehicleID[liveId] == nil and Store.read(liveId).scrapped == true and Store.read(liveId).claim == nil)
    assert(not tryForce(owner, liveId) and not trySummon(owner, liveId))

    -- 19C: Verified-dismantled historical vehicle (UNPACKED, no mutationPending, entity absent) -> SCRAPPED
    local histCar, histId = claimCar(owner, 36)
    local oldHistClaim = Json.copy(VCM.dbByVehicleID[histId])
    histCar.removed = true
    assert(Play.adminMarkScrapped(admin, { VehicleID = histId }) == true)
    assert(VCM.dbByVehicleID[histId] == nil)
    local arch = Store.read(histId)
    assert(arch and arch.scrapped == true and arch.released == nil and arch.claim == nil)
    assert(arch.parts and arch.parts.TireFrontLeft.item == "Base.NormalTire1")
    assert(not tryForce(owner, histId) and not trySummon(owner, histId))
    restartServer({ [histId] = oldHistClaim })
    assert(VCM.dbByVehicleID[histId] == nil and not tryForce(owner, histId))
end)


-- ============================================================================
-- TEST 20: VRO registers a LOCAL OnClientCommand callback DURING require("VRO_SalvageCommands")
--          -> beforeVROClientCommand MUST already be registered ahead of it!
-- ============================================================================
check("VRO registering local OnClientCommand during require() still gets pre-removal auth, mutationPending & single retire", function()
    local savedEvent = Events.OnClientCommand
    local savedCompat = VCM.Compatibility
    local savedPreload = package.preload["VRO_SalvageCommands"]
    local savedLoadedVRO = package.loaded["VRO_SalvageCommands"]
    local savedLoadedPatch = package.loaded["TimedActions/ISVehicleSalvage_VCM_Patch"]
    local savedGlobalVRO = VRO_SalvageCommands

    Events.OnClientCommand = makeEvent()
    VCM.Compatibility = {}
    VRO_SalvageCommands = nil
    package.loaded["VRO_SalvageCommands"] = nil
    package.loaded["TimedActions/ISVehicleSalvage_VCM_Patch"] = nil

    local localCalls, sawFenceBeforeRemoval = 0, false
    package.preload["VRO_SalvageCommands"] = function()
        -- Simulate VRO registering a local closure directly during require()
        Events.OnClientCommand.Add(function(mod, cmd, p, args)
            if mod == "vro_salvage" and cmd == "removeVehicle" then
                if type(args) ~= "table" or type(args.vehicle) ~= "number" then return end
                localCalls = localCalls + 1
                local target = getVehicleById(args.vehicle)
                if target then
                    local cid = target:getModData().VCMVehicleID
                    sawFenceBeforeRemoval = cid ~= nil and Store.read(cid).mutationPending == true
                    target.removed = true
                end
            end
        end)
        return {}
    end

    require "TimedActions/ISVehicleSalvage_VCM_Patch"

    local beginCalls, retireCalls = 0, 0
    local origBegin, origRetire = Play.beginMutation, Play.retireSalvagedClaim
    Play.beginMutation = function(...) beginCalls = beginCalls + 1; return origBegin(...) end
    Play.retireSalvagedClaim = function(...) retireCalls = retireCalls + 1; return origRetire(...) end

    local car, id = claimCar(owner, 37)
    assert(VCM.updateSpecifyVehicleUserPermission(owner, {
        VehicleID = id, AllowFactionAccess = true, AllowSafehouseAccess = true
    }))

    -- Intruder and shared members MUST be rejected BEFORE VRO's require-time callback runs
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", intruder, { vehicle = car:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", factionMate, { vehicle = car:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", safehouseMate, { vehicle = car:getId() })
    assert(localCalls == 0 and beginCalls == 0 and not car.removed)

    -- Owner dismantles -> fence armed BEFORE removal, single beginMutation, single retireSalvagedClaim
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = car:getId() })
    assert(localCalls == 1 and car.removed == true)
    assert(sawFenceBeforeRemoval == true, "mutationPending not armed before VRO require-time callback removed car")
    assert(beginCalls == 1, "expected 1 beginMutation, got " .. tostring(beginCalls))
    assert(retireCalls == 1, "expected 1 retireSalvagedClaim, got " .. tostring(retireCalls))
    assert(VCM.dbByVehicleID[id] == nil and Store.read(id).scrapped == true)
    assert(not tryForce(owner, id) and not trySummon(owner, id))

    -- Restore environment
    Play.beginMutation, Play.retireSalvagedClaim = origBegin, origRetire
    Events.OnClientCommand = savedEvent
    VCM.Compatibility = savedCompat
    package.preload["VRO_SalvageCommands"] = savedPreload
    package.loaded["VRO_SalvageCommands"] = savedLoadedVRO
    package.loaded["TimedActions/ISVehicleSalvage_VCM_Patch"] = savedLoadedPatch
    VRO_SalvageCommands = savedGlobalVRO
end)

-- ============================================================================
-- TEST 21: VRO OnClientCommand callback was ALREADY registered BEFORE patch loaded
--          21A: Pre-registered callback dispatches to VRO_SalvageCommands.removeVehicle
--          21B: Pre-registered LOCAL closure bypasses VRO_SalvageCommands (late-catch detach + PACKED safety)
-- ============================================================================
check("Pre-registered VRO callbacks (before patch load): global dispatch fully guarded; local closure still detached safely", function()
    local savedEvent = Events.OnClientCommand
    local savedCompat = VCM.Compatibility
    local savedPreload = package.preload["VRO_SalvageCommands"]
    local savedLoadedVRO = package.loaded["VRO_SalvageCommands"]
    local savedLoadedPatch = package.loaded["TimedActions/ISVehicleSalvage_VCM_Patch"]
    local savedGlobalVRO = VRO_SalvageCommands

    -- ---- 21A: Pre-registered dispatcher calling VRO_SalvageCommands.removeVehicle ----
    Events.OnClientCommand = makeEvent()
    VCM.Compatibility = {}
    package.loaded["VRO_SalvageCommands"] = true
    package.loaded["TimedActions/ISVehicleSalvage_VCM_Patch"] = nil

    local preGlobalCalls, sawFence21A = 0, false
    VRO_SalvageCommands = {
        removeVehicle = function(p, args)
            preGlobalCalls = preGlobalCalls + 1
            local target = getVehicleById(args.vehicle)
            if target then
                local cid = target:getModData().VCMVehicleID
                sawFence21A = cid ~= nil and Store.read(cid).mutationPending == true
                target.removed = true
            end
            return true
        end,
    }
    -- Register VRO's OnClientCommand listener BEFORE loading ISVehicleSalvage_VCM_Patch!
    Events.OnClientCommand.Add(function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" and VRO_SalvageCommands[cmd] then
            VRO_SalvageCommands[cmd](p, args)
        end
    end)

    require "TimedActions/ISVehicleSalvage_VCM_Patch"

    local beginCalls, retireCalls = 0, 0
    local origBegin, origRetire = Play.beginMutation, Play.retireSalvagedClaim
    Play.beginMutation = function(...) beginCalls = beginCalls + 1; return origBegin(...) end
    Play.retireSalvagedClaim = function(...) retireCalls = retireCalls + 1; return origRetire(...) end

    local carA, idA = claimCar(owner, 38)
    assert(VCM.updateSpecifyVehicleUserPermission(owner, { VehicleID = idA, AllowFactionAccess = true }))
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", intruder, { vehicle = carA:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", factionMate, { vehicle = carA:getId() })
    assert(preGlobalCalls == 0 and beginCalls == 0 and not carA.removed)

    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = carA:getId() })
    assert(preGlobalCalls == 1 and carA.removed == true and sawFence21A == true)
    assert(beginCalls == 1 and retireCalls == 1)
    assert(VCM.dbByVehicleID[idA] == nil and Store.read(idA).scrapped == true)
    assert(not tryForce(owner, idA) and not trySummon(owner, idA))

    -- ---- 21B: Pre-registered LOCAL closure bypassing VRO_SalvageCommands ----
    Events.OnClientCommand = makeEvent()
    VCM.Compatibility = {}
    VRO_SalvageCommands = nil
    package.preload["VRO_SalvageCommands"] = nil
    package.loaded["VRO_SalvageCommands"] = nil
    package.loaded["TimedActions/ISVehicleSalvage_VCM_Patch"] = nil

    Events.OnClientCommand.Add(function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" and type(args) == "table" and type(args.vehicle) == "number" then
            local target = getVehicleById(args.vehicle)
            if target then target.removed = true end
        end
    end)
    require "TimedActions/ISVehicleSalvage_VCM_Patch"

    retireCalls = 0
    local carB, idB = claimCar(owner, 39)
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = carB:getId() })
    assert(carB.removed == true)
    -- Without a trusted pre-removal record, never auto-scrap: log reconciliation & preserve claim/snapshot!
    assert(retireCalls == 0, "must not auto-scrap without trusted pre-removal record, got " .. tostring(retireCalls))
    assert(VCM.dbByVehicleID[idB] ~= nil and not Store.read(idB).scrapped and Store.read(idB).claim ~= nil)
    assert(VCM.unclaimVehicle(owner, idB) == true)

    -- Forged command referencing a PACKED vehicle's old runtime ID must NOT scrap the PACKED car!
    local packedCar, packedId = claimCar(owner, 40)
    Play.intent(owner, { vehicle = packedCar:getId() })
    assert(Play.pack(owner, packedCar) == true)
    retireCalls = 0
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", intruder, { vehicle = packedCar:getId() })
    assert(retireCalls == 0 and VCM.dbByVehicleID[packedId] ~= nil and VCM.dbByVehicleID[packedId].StorageState == "PACKED")
    assert(trySummon(owner, packedId) == true)
    assert(VCM.unclaimVehicle(owner, packedId) == true)

    -- Restore environment
    Play.beginMutation, Play.retireSalvagedClaim = origBegin, origRetire
    Events.OnClientCommand = savedEvent
    VCM.Compatibility = savedCompat
    package.preload["VRO_SalvageCommands"] = savedPreload
    package.loaded["VRO_SalvageCommands"] = savedLoadedVRO
    package.loaded["TimedActions/ISVehicleSalvage_VCM_Patch"] = savedLoadedPatch
    VRO_SalvageCommands = savedGlobalVRO
end)


-- ============================================================================
-- TEST 22: After forceRestore, old entity (Gen 0, removed) still returned by
--          getVehicleById() while new entity (Gen 1, UNPACKED) is live:
--          - vro_salvage.removeVehicle targeting old entity MUST NOT scrap new car
--          - direct Play.retireSalvagedClaim(oldEntity) MUST also reject stale generation/entity
--          - new entity remains non-stale, claimed, UNPACKED, and can be dismantled normally once
-- ============================================================================
check("Force-restored UNPACKED car is protected against stale old-entity removal commands & retires cleanly when new entity is dismantled", function()
    local oldCar, id = claimCar(owner, 41)
    assert((tonumber(oldCar:getModData().VCMRecoveryGeneration) or 0) == 0)

    local beforeSpawnCount = #spawnedVehicles
    assert(tryForce(owner, id) == true, "forceRestore failed")
    assert(oldCar.removed == true, "old entity should be removed by forceRestore")
    assert(#spawnedVehicles == beforeSpawnCount + 1)
    local newCar = spawnedVehicles[#spawnedVehicles]
    assert(not newCar.removed)
    assert(newCar:getModData().VCMVehicleID == id)
    assert(tonumber(newCar:getModData().VCMRecoveryGeneration) == 1)
    assert(Store.read(id).state == "UNPACKED" and Store.read(id).recoveryGeneration == 1)

    -- Confirm getVehicleById(oldCar:getId()) still returns the removed Gen-0 entity
    assert(getVehicleById(oldCar:getId()) == oldCar)

    local beginCalls, retireCalls = 0, 0
    local origBegin, origRetire = Play.beginMutation, Play.retireSalvagedClaim
    Play.beginMutation = function(...) beginCalls = beginCalls + 1; return origBegin(...) end
    Play.retireSalvagedClaim = function(...) retireCalls = retireCalls + 1; return origRetire(...) end

    -- 22A: Sending vro_salvage.removeVehicle with oldCar's runtime ID (by owner OR intruder)
    -- MUST NOT scrap, unclaim, or mark newCar stale!
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = oldCar:getId() })
    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", intruder, { vehicle = oldCar:getId() })
    assert(beginCalls == 0 and retireCalls == 0)
    assert(VCM.dbByVehicleID[id] ~= nil and VCM.dbByVehicleID[id].OwnerPlayerID == "owner")
    local arch = Store.read(id)
    assert(arch and not arch.scrapped and arch.state == "UNPACKED" and arch.recoveryGeneration == 1)
    assert(arch.claim and arch.claim.OwnerPlayerID == "owner")
    assert(Play.isStaleVehicle(newCar) == false, "newCar must NOT be marked stale")

    -- 22B: Even a direct call to Play.retireSalvagedClaim(oldCar, owner) MUST be rejected!
    assert(origRetire(oldCar, owner) == false, "stale oldCar must be rejected by retireSalvagedClaim")
    assert(VCM.dbByVehicleID[id] ~= nil and not Store.read(id).scrapped)
    assert(Play.isStaleVehicle(newCar) == false)

    -- 22C: Now owner legitimately dismantles newCar (Gen 1) via OnClientCommand -> retires ONCE!
    local dispatcher = function(mod, cmd, p, args)
        if mod == "vro_salvage" and cmd == "removeVehicle" and VRO_SalvageCommands then
            VRO_SalvageCommands.removeVehicle(p, args)
        end
    end
    Events.OnClientCommand.Add(dispatcher)
    Events.OnServerStarted.Fire()

    Events.OnClientCommand.Fire("vro_salvage", "removeVehicle", owner, { vehicle = newCar:getId() })
    Events.OnClientCommand.Remove(dispatcher)

    assert(newCar.removed == true)
    assert(beginCalls == 1, "expected 1 beginMutation, got " .. tostring(beginCalls))
    assert(retireCalls == 1, "expected 1 retireSalvagedClaim, got " .. tostring(retireCalls))
    assert(VCM.dbByVehicleID[id] == nil and Store.read(id).scrapped == true and Store.read(id).claim == nil)
    assert(not tryForce(owner, id) and not trySummon(owner, id))

    Play.beginMutation, Play.retireSalvagedClaim = origBegin, origRetire
end)


-- ============================================================================
-- TEST 23: Cross-entry consistency for MutationPending & PendingScrapConfirmed:
--          ordinary unclaim, inactivity expiry, permission update, pack, summon,
--          forceRestore, refresh, and retire(false) MUST NOT downgrade to RELEASED
-- ============================================================================
check("MutationPending & PendingScrapConfirmed cannot be downgraded to RELEASED by unclaim, expiry, or permission updates", function()
    -- 23A: MutationPending vehicle (post-crash uncertain state)
    local carM, idM = claimCar(owner, 42)
    assert(Play.beginMutation(carM) == true)
    local savedModData = Json.copy(VCM.dbByVehicleID)
    restartServer(savedModData)
    assert(VCM.dbByVehicleID[idM].MutationPending == true)

    assert(VCM.canUnclaimVehicle(owner, idM) == false)
    assert(VCM.unclaimVehicle(owner, idM) == false, "owner unclaim must not turn MutationPending into RELEASED")
    assert(Play.retire(idM, false) == false, "Play.retire(false) must reject MutationPending")
    assert(VCM.updateSpecifyVehicleUserPermission(owner, { VehicleID = idM, AllowDrive = true }) == false)
    assert(not tryForce(owner, idM) and not trySummon(owner, idM))

    -- Simulate inactivity expiry deadline passed -> VCM.claimExpiryTick() MUST NOT release it!
    VCM.dbByVehicleID[idM].ClaimExpiresAt = nowSec - 100
    VCM.dbByVehicleID[idM].LastOwnerSeenAt = nowSec - 999999
    nowSec = nowSec + 120
    VCM.claimExpiryTick()
    assert(VCM.dbByVehicleID[idM] ~= nil and Store.read(idM).released == nil and Store.read(idM).mutationPending == true)

    -- Admin resolves cleanly
    assert(Play.resolveMutation(admin, { VehicleID = idM, Resolution = "useArchive" }) == true)
    assert(VCM.unclaimVehicle(owner, idM) == true)

    -- 23B: PendingScrapConfirmed vehicle (confirmed dismantle waiting on Store retry)
    local carP, idP = claimCar(owner, 43)
    failWriteOnCount = writeCount + 2
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = carP:getId() }) == true)
    failWriteOnCount = nil
    assert(VCM.dbByVehicleID[idP].PendingScrapConfirmed == true)

    assert(VCM.canUnclaimVehicle(owner, idP) == false)
    assert(VCM.unclaimVehicle(owner, idP) == false, "unclaim must not downgrade PendingScrapConfirmed to RELEASED")
    assert(Play.retire(idP, false) == false)
    assert(VCM.updateSpecifyVehicleUserPermission(owner, { VehicleID = idP, AllowDrive = true }) == false)
    VCM.dbByVehicleID[idP].ClaimExpiresAt = nowSec - 100
    nowSec = nowSec + 120
    VCM.claimExpiryTick()
    assert(VCM.dbByVehicleID[idP] ~= nil and VCM.dbByVehicleID[idP].PendingScrapConfirmed == true)

    -- Retry succeeds -> SCRAPPED & unclaimed
    Play.retryPendingScraps(true)
    assert(VCM.dbByVehicleID[idP] == nil and Store.read(idP).scrapped == true and Store.read(idP).released == nil)
end)

-- ============================================================================
-- TEST 24: Mandatory preIdentity proof, beginMutation write failure abort,
--          and multi-attempt online retry (fails once, succeeds once, unclaims once)
-- ============================================================================
check("Mandatory preIdentity proof, beginMutation write failure abort, and multi-attempt retry single-unclaim", function()
    -- 24A: Calling retireSalvagedClaim without preIdentity or with wasPresent=false is rejected
    local carA, idA = claimCar(owner, 44)
    carA.removed = true
    assert(Play.retireSalvagedClaim(carA, owner) == false, "missing preIdentity must be rejected")
    assert(Play.retireSalvagedClaim(carA, owner, { wasPresent = false, runtimeId = carA:getId(), claimId = idA }) == false)
    assert(VCM.dbByVehicleID[idA] ~= nil and not Store.read(idA).scrapped)
    assert(Play.adminMarkScrapped(admin, { VehicleID = idA }) == true)

    -- 24B: beginMutation write failure aborts dismantling BEFORE entity removal
    local carB, idB = claimCar(owner, 45)
    failWriteOnCount = writeCount + 1 -- fail beginMutation write!
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = carB:getId() }) == false)
    failWriteOnCount = nil
    assert(not carB.removed and VCM.dbByVehicleID[idB] ~= nil and not Store.read(idB).mutationPending)

    -- 24C: First SCRAPPED write fails, first online retry ALSO fails, second retry succeeds & unclaims ONCE
    local unclaimCalls = 0
    local origUnclaim = VCM.unclaimVehicle
    VCM.unclaimVehicle = function(...)
        unclaimCalls = unclaimCalls + 1
        return origUnclaim(...)
    end

    failWriteOnCount = writeCount + 2 -- fail initial retire Write #1
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = carB:getId() }) == true)
    failWriteOnCount = nil
    assert(carB.removed and VCM.dbByVehicleID[idB].PendingScrapConfirmed == true and unclaimCalls == 0)

    -- First online retry fails -> stays queued
    failWriteOnCount = writeCount + 1
    nowSec = nowSec + 6
    assert(Play.retryPendingScraps(false) == 0)
    failWriteOnCount = nil
    assert(VCM.dbByVehicleID[idB] ~= nil and VCM.dbByVehicleID[idB].PendingScrapConfirmed == true and unclaimCalls == 0)

    -- Second online retry succeeds -> unclaims EXACTLY ONCE!
    nowSec = nowSec + 6
    assert(Play.retryPendingScraps(false) == 1)
    assert(unclaimCalls == 1, "expected exactly 1 unclaimVehicle call, got " .. tostring(unclaimCalls))
    assert(VCM.dbByVehicleID[idB] == nil and Store.read(idB).scrapped == true)
    VCM.unclaimVehicle = origUnclaim
end)

-- ============================================================================
-- TEST 25: Exception during salvage when live refresh also fails keeps
--          mutationPending armed; admin queries via storageListPendingMutations
-- ============================================================================
check("Throwing salvage with failed live refresh keeps mutationPending armed & visible via storageListPendingMutations", function()
    local savedOrigVRO = VCM.Compatibility.originalVROVehicleRemoval
    local origCapture = VCMStorage.Snapshot.capture
    VRO_SalvageCommands = {
        removeVehicle = function() error("mid-salvage crash after loot drop") end,
    }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()

    local car, id = claimCar(owner, 46)
    VCMStorage.Snapshot.capture = function() error("cannot sample damaged car") end
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = car:getId() }) == false)
    VCMStorage.Snapshot.capture = origCapture

    assert(not car.removed and Store.read(id).mutationPending == true,
        "mutationPending must stay armed after exception + failed live refresh")
    assert(not tryForce(owner, id) and not trySummon(owner, id))

    -- Admin queries via VCM client command route storageListPendingMutations
    serverCommands = {}
    VCM.onClientCommand("VCM", "storageListPendingMutations", admin, {})
    local sawPendingCmd = false
    for _, cmd in ipairs(serverCommands) do
        if cmd.command == "pendingMutations" then
            for _, row in ipairs(cmd.args.records or {}) do
                if row.VehicleID == id then sawPendingCmd = true end
            end
        end
    end
    assert(sawPendingCmd, "storageListPendingMutations did not return pending vehicle")

    -- Restore & clean up
    assert(Play.resolveMutation(admin, { VehicleID = id, Resolution = "useArchive" }) == true)
    assert(VCM.unclaimVehicle(owner, id) == true)
    VRO_SalvageCommands = { removeVehicle = savedOrigVRO }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()
end)


-- ============================================================================
-- TEST 26: Unstamped (VCMVehicleID == nil) missing-snapshot legacy vehicle
--          resolved ONLY by origin (originSql:originScript:originKey):
--          - VRO & vanilla burnt entries enforce auth, persist mutationPending
--            BEFORE removal, abort cleanly on write failure / cancel, and
--            retire ONCE on success
-- ============================================================================
check("Origin-only unstamped missing-snapshot legacy car: pre-removal mutationPending, write-fail abort, cancel rollback, single retire", function()
    local function seedOriginLegacyClaim(claimId, sqlId)
        local rec = { OwnerPlayerID = "owner", CarModel = "Base.CarNormal", ClaimDateTime = nowSec, AllowFactionAccess = true }
        local placeholder = {
            archiveVersion = 1, state = "UNPACKED", settled = true,
            recoveryGeneration = 0, revision = 0,
            originSql = sqlId, originScript = "Base.CarNormal", originKey = 777 + sqlId,
            claim = Json.copy(rec), legacyNeedsSample = true,
        }
        assert(Store.write(claimId, placeholder))
        VCM.dbByVehicleID[claimId] = rec
    end

    local idVRO, idBurnt = 888001, 888002
    seedOriginLegacyClaim(idVRO, 881)
    seedOriginLegacyClaim(idBurnt, 882)
    restartServer(Json.copy(VCM.dbByVehicleID))

    -- 26A-C: VRO entry on unstamped origin-matched car (with Snapshot.capture failing so it stays missing-snapshot)
    local origCapture = VCMStorage.Snapshot.capture
    VCMStorage.Snapshot.capture = function() error("cannot capture legacy car") end

    local carVRO = makeVehicle(881, "Base.CarNormal", 10, 10, 0)
    assert(carVRO:getModData().VCMVehicleID == nil)
    assert(Play.canInteract(carVRO) == true)
    assert(Play.resolveClaimID(carVRO) == idVRO)

    local savedOrigVRO = VCM.Compatibility.originalVROVehicleRemoval
    local sawFenceInVRO = false
    VRO_SalvageCommands = {
        removeVehicle = function(p, args)
            local target = getVehicleById(args.vehicle)
            if target then
                sawFenceInVRO = Store.read(idVRO).mutationPending == true
                target.removed = true
            end
            return true
        end,
    }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()

    -- Unauthorized players blocked before removal
    assert(VRO_SalvageCommands.removeVehicle(intruder, { vehicle = carVRO:getId() }) == false)
    assert(VRO_SalvageCommands.removeVehicle(factionMate, { vehicle = carVRO:getId() }) == false)
    assert(not carVRO.removed and not Store.read(idVRO).mutationPending)

    -- Write failure during beginMutation keeps entity intact!
    failWriteOnCount = writeCount + 1
    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = carVRO:getId() }) == false)
    failWriteOnCount = nil
    assert(not carVRO.removed and not Store.read(idVRO).mutationPending)

    -- Successful VRO dismantle: mutationPending armed BEFORE removal, single retire!
    local retireCalls = 0
    local origRetire = Play.retireSalvagedClaim
    Play.retireSalvagedClaim = function(...) retireCalls = retireCalls + 1; return origRetire(...) end

    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = carVRO:getId() }) == true)
    assert(carVRO.removed == true and sawFenceInVRO == true, "mutationPending was NOT persisted before removal for origin-matched car")
    assert(retireCalls == 1, "expected 1 retireSalvagedClaim, got " .. tostring(retireCalls))
    assert(VCM.dbByVehicleID[idVRO] == nil and Store.read(idVRO).scrapped == true)
    assert(not tryForce(owner, idVRO) and not trySummon(owner, idVRO))

    -- 26D: Vanilla ISRemoveBurntVehicle:complete() on unstamped origin-matched car (cancel rollback + success)
    local carBurnt = makeVehicle(882, "Base.CarNormal", 10, 10, 0)
    assert(carBurnt:getModData().VCMVehicleID == nil and Play.resolveClaimID(carBurnt) == idBurnt)
    local savedOrigBurnt = VCM.oISRemoveBurntVehicleComplete
    local burntRemove, sawFenceInBurnt = false, false
    VCM.oISRemoveBurntVehicleComplete = function(self)
        sawFenceInBurnt = Store.read(idBurnt).mutationPending == true
        if burntRemove then self.vehicle.removed = true end
        return burntRemove
    end

    assert(ISRemoveBurntVehicle.complete({ character = factionMate, vehicle = carBurnt }) == false)
    assert(ISRemoveBurntVehicle.complete({ character = owner, vehicle = carBurnt }) == false)
    assert(not carBurnt.removed and sawFenceInBurnt == true)
    assert(not Store.read(idBurnt).mutationPending, "abortMutation failed to clear mutationPending on origin-matched burnt car")

    retireCalls = 0
    burntRemove = true
    assert(ISRemoveBurntVehicle.complete({ character = owner, vehicle = carBurnt }) == true)
    assert(carBurnt.removed == true and retireCalls == 1)
    assert(VCM.dbByVehicleID[idBurnt] == nil and Store.read(idBurnt).scrapped == true)
    assert(not tryForce(owner, idBurnt) and not trySummon(owner, idBurnt))

    -- Restore
    VCM.oISRemoveBurntVehicleComplete = savedOrigBurnt
    Play.retireSalvagedClaim = origRetire
    VCMStorage.Snapshot.capture = origCapture
    VRO_SalvageCommands = { removeVehicle = savedOrigVRO }
    VCM.Compatibility.wrappedVROVehicleRemoval = nil
    Events.OnServerStarted.Fire()
end)

-- ============================================================================
-- TEST 27: Origin identity conflict (two claims share same originSql/script/key)
--          -> both VRO & vanilla salvage reject before removal & preserve both archives
-- ============================================================================
check("Origin identity conflict blocks both VRO and vanilla dismantling and preserves both original archives", function()
    local id1, id2 = 889001, 889002
    for _, cid in ipairs({ id1, id2 }) do
        local rec = { OwnerPlayerID = "owner", CarModel = "Base.CarNormal", ClaimDateTime = nowSec }
        local s = {
            archiveVersion = 1, state = "UNPACKED", settled = true,
            recoveryGeneration = 0, revision = 0,
            originSql = 889, originScript = "Base.CarNormal", originKey = 777 + 889,
            claim = Json.copy(rec), legacyNeedsSample = true,
        }
        assert(Store.write(cid, s))
        VCM.dbByVehicleID[cid] = rec
    end
    restartServer(Json.copy(VCM.dbByVehicleID))

    local conflictCar = makeVehicle(889, "Base.CarNormal", 10, 10, 0)
    assert(conflictCar:getModData().VCMVehicleID == nil)
    assert(Play.hasOriginConflict(conflictCar) == true)

    assert(VRO_SalvageCommands.removeVehicle(owner, { vehicle = conflictCar:getId() }) == false)
    assert(ISRemoveBurntVehicle.complete({ character = owner, vehicle = conflictCar }) == false)
    assert(not conflictCar.removed)
    assert(VCM.dbByVehicleID[id1] ~= nil and not Store.read(id1).scrapped)
    assert(VCM.dbByVehicleID[id2] ~= nil and not Store.read(id2).scrapped)

    -- Clean up
    assert(VCM.unclaimVehicle(owner, id1) == true)
    assert(VCM.unclaimVehicle(owner, id2) == true)
end)

print("ALL " .. tostring(passed) .. " TEST SUITES PASSED")
