require "VCMShared"

-- The locally supplied Build 42 compatibility patch targets only this Mod ID
-- and this timed-action constructor. Do not load or override anything when the
-- external salvage mod is absent.
local activatedMods = getActivatedMods and getActivatedMods() or nil
if not activatedMods or not activatedMods:contains("VehicleSalvageOverhaulB42") then
    return
end

local loaded = pcall(require, "TimedActions/ISVehicleSalvage")
if not loaded or not ISVehicleSalvage or type(ISVehicleSalvage.new) ~= "function" then
    return
end

VCM.Compatibility = VCM.Compatibility or {}

if type(VCM.checkPermission) == "function" and type(VCM.getSimpleBooleanPermission) == "function"
    and not VCM.Compatibility.originalISVehicleSalvageNew then
	VCM.Compatibility.originalISVehicleSalvageNew = ISVehicleSalvage.new

    function ISVehicleSalvage:new(character, vehicle)
        if not character or not vehicle then
            return VCM.Compatibility.originalISVehicleSalvageNew(self, character, vehicle)
        end

        local vehicleID = vehicle:getModData() and vehicle:getModData().VCMVehicleID
        local claim = vehicleID and VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID]
        local allowed
        if claim then
            -- Whole-vehicle dismantling is an ownership mutation, not shared use.
            allowed = VCM.canManageVehiclePermissions
                and VCM.canManageVehiclePermissions(character, vehicleID) == true
        else
            local checkResult = VCM.checkPermission(character, vehicle)
            allowed = VCM.getSimpleBooleanPermission(checkResult)
        end

        if allowed then
            return VCM.Compatibility.originalISVehicleSalvageNew(self, character, vehicle)
        else
            character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
            local temp = {
                ignoreAction = true
            }
            return temp
        end
    end
end

-- The server is the authority for dismantling and ownership detachment.
-- Never trust the client-side timed-action permission check.
if isClient() or VCM.Compatibility.originalVROVehicleRemoval then return end

local serverLoaded, serverLoadError = pcall(require, "VRO_SalvageCommands")
local commands = VRO_SalvageCommands
if not serverLoaded or not commands or type(commands.removeVehicle) ~= "function" then
    print("[VCM] VRO salvage integration unavailable: " .. tostring(serverLoadError or "removeVehicle missing"))
    return
end

local removeVehicle = commands.removeVehicle
VCM.Compatibility.originalVROVehicleRemoval = removeVehicle

local function closeEnough(player, vehicle)
    local px, py = player:getX(), player:getY()
    local vx, vy = vehicle:getX(), vehicle:getY()
    if type(px) ~= "number" or type(py) ~= "number"
        or type(vx) ~= "number" or type(vy) ~= "number" then
        return false
    end
    -- Match VRO's own server-side guard (10 tiles); do not narrow its
    -- interaction range or add a z-level restriction.
    local dx, dy = px - vx, py - vy
    return dx * dx + dy * dy <= 100
end

function commands.removeVehicle(player, args)
    local id = type(args) == "table" and tonumber(args.vehicle) or nil
    if not player or type(id) ~= "number" or id ~= math.floor(id)
        or type(getVehicleById) ~= "function" then return false end

    local vehicle = getVehicleById(id)
    if not vehicle or vehicle:getId() ~= id or vehicle:isRemovedFromWorld()
        or not closeEnough(player, vehicle) then return false end

    local modData = vehicle:getModData()
    local claimID = modData and modData.VCMVehicleID
    local claim = claimID and VCM.dbByVehicleID and VCM.dbByVehicleID[claimID]
    local storage = VCMStorage and VCMStorage.Play

    if storage and not storage.canInteract(vehicle) then return false end
    if claim then
        -- Only the actual owner or an administrator may destroy a claimed car.
        -- Faction/safehouse sharing is deliberately not destructive authority.
        if not storage or not VCM.canManageVehiclePermissions
            or not VCM.canManageVehiclePermissions(player, claimID) then
            print("[VCM] VRO salvage rejected: ownership check failed vehicle=" .. tostring(claimID)
                .. " player=" .. tostring(player:getUsername()))
            return false
        end
    end

    if storage and not storage.beginMutation(vehicle) then return false end
    local wasPresent = not vehicle:isRemovedFromWorld()
    local ok, result = pcall(removeVehicle, player, args)

    if storage and wasPresent and vehicle:isRemovedFromWorld() then
        if not storage.retireSalvagedClaim(vehicle, player) then
            print("[VCM] VRO salvage detached archive write failed vehicle=" .. tostring(claimID))
        end
    elseif storage and wasPresent then
        -- Removal failed or was cancelled: capture the live state and clear the
        -- mutation fence so the owner can continue using the still-existing car.
        if type(VCM.refreshVehicleState) == "function" then
            VCM.refreshVehicleState(vehicle, true)
        end
    end

    if not ok then
        print("[VCM] VRO salvage command failed: " .. tostring(result))
        return false
    end
    return result
end

print("[VCM] VRO server salvage ownership hook installed")
