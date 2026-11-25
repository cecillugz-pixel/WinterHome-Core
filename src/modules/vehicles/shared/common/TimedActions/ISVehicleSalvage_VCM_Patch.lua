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

        local checkResult = VCM.checkPermission(character, vehicle)
        checkResult = VCM.getSimpleBooleanPermission(checkResult)

        if checkResult then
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

-- Observe the original server removal. Salvage materials, tool use and XP
-- stay with Vehicle Salvage Overhaul.
if isClient() or VCM.Compatibility.originalVROVehicleRemoval then return end
local serverLoaded = pcall(require, "VRO_SalvageCommands")
local commands = VRO_SalvageCommands
if not serverLoaded or not commands or type(commands.removeVehicle) ~= "function" then return end

local removeVehicle = commands.removeVehicle
VCM.Compatibility.originalVROVehicleRemoval = removeVehicle
function commands.removeVehicle(player, args)
    local id = type(args) == "table" and tonumber(args.vehicle) or nil
    local vehicle = id and getVehicleById(id) or nil
    local wasPresent = vehicle and not vehicle:isRemovedFromWorld()
    local play = VCMStorage and VCMStorage.Play
    if play and wasPresent and not play.beginMutation(vehicle) then return false end
    local result = removeVehicle(player, args)
    local storage = VCMStorage and VCMStorage.Play
    if storage and wasPresent and vehicle:isRemovedFromWorld() then
        storage.retireSalvagedClaim(vehicle, player)
    elseif storage and wasPresent then
        VCM.refreshVehicleState(vehicle, true)
    end
    return result
end
