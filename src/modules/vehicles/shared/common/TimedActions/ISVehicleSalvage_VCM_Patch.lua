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

-- The upstream whole-car action issues separate client commands for the payout
-- and removal. Use the B42 timed-action completion on the server for both.
local dropSalvage, removeVehicle, drainTorch, addSalvageXp
if not isClient() then
    local serverLoaded = pcall(require, "VRO_SalvageCommands")
    local commands = VRO_SalvageCommands
    if not serverLoaded or not commands or type(commands.dropSalvage) ~= "function"
        or type(commands.removeVehicle) ~= "function" or type(commands.drainTorch) ~= "function"
        or type(commands.addXp) ~= "function" then
        print("[VCM] Vehicle Salvage Overhaul completion interface unavailable")
        return
    end
    dropSalvage, removeVehicle, drainTorch, addSalvageXp =
        commands.dropSalvage, commands.removeVehicle, commands.drainTorch, commands.addXp
    commands.dropSalvage, commands.removeVehicle, commands.drainTorch, commands.addXp = nil, nil, nil, nil
end

-- Match the whole-car material probabilities of Vehicle Salvage Overhaul.
local materialRolls = {
    { "MetalBar", 15, 20 },
    { "ElectricWire", 15 },
    { "Wire", 20 },
    { "MetalPipe", 15, 20 },
    { "ElectronicsScrap", 15, 15 },
    { "SheetMetal", 12, 15, 20 },
    { "SmallSheetMetal", 12, 15, 20 },
    { "ScrapMetal", 12, 12, 12 },
    { "Screws", 12, 12 },
    { "LeatherStripsDirty", 15 },
    { "RippedSheetsDirty", 15 },
    { "LightBulb", 20 },
    { "Amplifier", 20 },
    { "EngineParts", 28 },
    { "UnusableMetal", 12 },
    { "CopperScrap", 12 },
    { "AluminumScrap", 15, 10 },
    { "SteelScrap", 12, 15, 20 },
    { "IronScrap", 12 },
    { "IronBand", 15 },
    { "IronBandSmall", 12 },
    { "SteelBar", 15 },
    { "SteelBarHalf", 12 },
    { "SteelBarQuarter", 12 },
    { "NutsBolts", 12, 12, 12 },
}

function ISVehicleSalvage:serverStart()
    self.item = self.character:getPrimaryHandItem()
end

function ISVehicleSalvage:perform()
    if self.sound and self.sound ~= 0 then self.character:getEmitter():stopSound(self.sound) end
    if self.item then self.item:setJobDelta(0) end
    ISBaseTimedAction.perform(self)
end

function ISVehicleSalvage:complete()
    local vehicle = self.vehicle
    local player = self.character
    local storage = VCMStorage and VCMStorage.Play
    if not player or not vehicle or not storage or not self:isValid() then return false end
    local square = vehicle:getSquare()
    if not square or math.floor(player:getZ()) ~= square:getZ() then return false end
    if not VCM.getSimpleBooleanPermission(VCM.checkPermission(player, vehicle))
        or not storage.canSalvage(vehicle) then return false end

    local removed = pcall(removeVehicle, player, { vehicle = vehicle:getId() })
    if not removed or not storage.finishSalvage(vehicle, player) then return false end
    drainTorch(player, { uses = 10 })

    local level = player:getPerkLevel(Perks.MetalWelding)
    local items, xp = {}, 10
    for _ = 1, math.max(6, level) do
        for _, row in ipairs(materialRolls) do
            local item = row[1]
            for i = 2, #row do
                if ZombRand(math.max(1, row[i] - level)) == 0 then
                    items[#items + 1] = { t = item, ox = ZombRandFloat(0, 0.9), oy = ZombRandFloat(0, 0.9) }
                    xp = xp + (item == "EngineParts" and 3 or 2)
                end
            end
        end
    end
    dropSalvage(player, { items = items, x = square:getX(), y = square:getY(), z = square:getZ() })
    addSalvageXp(player, { perk = "MetalWelding", amount = xp })
    return true
end
