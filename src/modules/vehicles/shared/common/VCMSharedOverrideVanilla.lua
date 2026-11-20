VCM = VCM or {}

-- Copy and override the vanilla ISUninstallVehiclePart to block unauthorized users
if not VCM.oISUninstallVehiclePart then
    VCM.oISUninstallVehiclePart = ISUninstallVehiclePart.new
end

function ISUninstallVehiclePart:new(character, part, workTime)
	local checkResult = VCM.getPublicPermission(part:getVehicle(), "AllowUninstallParts")

	if checkResult then
		return VCM.oISUninstallVehiclePart(self, character, part, workTime)
	end

	checkResult = VCM.checkPermission(character, part:getVehicle())
	checkResult = VCM.getSimpleBooleanPermission(checkResult)

	if checkResult then
		return VCM.oISUninstallVehiclePart(self, character, part, workTime)
	end
	if isClient() then
		character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	end
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISTakeGasolineFromVehicle to block unauthorized users
if not VCM.oISTakeGasolineFromVehicle then
    VCM.oISTakeGasolineFromVehicle = ISTakeGasolineFromVehicle.new
end

function ISTakeGasolineFromVehicle:new(character, part, item, otherItems)
	local checkResult = VCM.getPublicPermission(part:getVehicle(), "AllowSiphonFuel")

	if checkResult then
		return VCM.oISTakeGasolineFromVehicle(self, character, part, item, otherItems)
	end

	checkResult = VCM.checkPermission(character, part:getVehicle())
	checkResult = VCM.getSimpleBooleanPermission(checkResult)

	if checkResult then
		return VCM.oISTakeGasolineFromVehicle(self, character, part, item, otherItems)
	end
	if isClient() then
		character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	end
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISTakeEngineParts to block unauthorized users
if not VCM.oISTakeEngineParts then
    VCM.oISTakeEngineParts = ISTakeEngineParts.new
end

function ISTakeEngineParts:new(character, part, item, maxTime)
	local checkResult = VCM.getPublicPermission(part:getVehicle(), "AllowTakeEngineParts")

	if checkResult then
		return VCM.oISTakeEngineParts(self, character, part, item, maxTime)
	end

	checkResult = VCM.checkPermission(character, part:getVehicle())
	checkResult = VCM.getSimpleBooleanPermission(checkResult)

	if checkResult then
		return VCM.oISTakeEngineParts(self, character, part, item, maxTime)
	end
	if isClient() then
		character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	end
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISDeflateTire to block unauthorized users
if not VCM.oISInflateTire then
    VCM.oISInflateTire = ISInflateTire.new
end

function ISInflateTire:new(character, part, item, psiTarget)
	local checkResult = VCM.getPublicPermission(part:getVehicle(), "AllowInflatTires")

	if checkResult then
		return VCM.oISInflateTire(self, character, part, item, psiTarget)
	end

	checkResult = VCM.checkPermission(character, part:getVehicle())
	checkResult = VCM.getSimpleBooleanPermission(checkResult)

	if checkResult then
		return VCM.oISInflateTire(self, character, part, item, psiTarget)
	end
	if isClient() then
		character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	end
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISDeflateTire to block unauthorized users
if not VCM.oISDeflateTire then
    VCM.oISDeflateTire = ISDeflateTire.new
end

function ISDeflateTire:new(character, part, psiTarget)
	local checkResult = VCM.getPublicPermission(part:getVehicle(), "AllowDeflatTires")

	if checkResult then
		return VCM.oISDeflateTire(self, character, part, psiTarget)
	end

	checkResult = VCM.checkPermission(character, part:getVehicle())
	checkResult = VCM.getSimpleBooleanPermission(checkResult)

	if checkResult then
		return VCM.oISDeflateTire(self, character, part, psiTarget)
	end
	if isClient() then
		character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	end
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISSmashWindow to block unauthorized users
if not VCM.oISSmashWindow then
    VCM.oISSmashWindow = ISSmashWindow.new
end

function ISSmashWindow:new(character, window, vehiclePart)
	local checkResult = VCM.checkPermission(character, vehiclePart:getVehicle())
	checkResult = VCM.getSimpleBooleanPermission(checkResult)

	if checkResult then
		return VCM.oISSmashWindow(self, character, window, vehiclePart)
	end
	if isClient() then
		character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	end
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISOpenVehicleDoor to block unauthorized users
if not VCM.oISOpenVehicleDoor then
    VCM.oISOpenVehicleDoor = ISOpenVehicleDoor.new
end

function ISOpenVehicleDoor:new(character, vehicle, part)
    -- A separate cosmetic cargo lid may not itself own the item container.
    -- Never block passenger doors merely because their ID contains "rear".
    if VCM.isVehicleStoragePart(part) and not VCM.canUseVehicleStorage(character, vehicle) then
        if isClient() then character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300) end
        return { ignoreAction = true }
    end
    return VCM.oISOpenVehicleDoor(self, character, vehicle, part)
end

-- Keep the persistent "last recorded state" current immediately after the
-- standard authoritative actions that can change fuel or overall condition.
-- The guard keeps this harmless if a class is absent or another optional mod
-- does not load that action.  It never scans vehicles or trusts client values.
local function wrapVehicleStateRefresh(actionClass, originalKey, recordPart)
	if not actionClass or type(actionClass.complete) ~= "function" or VCM[originalKey] then
		return
	end

	VCM[originalKey] = actionClass.complete
	actionClass.complete = function(self, ...)
        local vehicle = self.vehicle
        if vehicle and (vehicle:isRemovedFromWorld() or (VCMStorage and VCMStorage.Play
            and VCMStorage.Play.isStaleVehicle(vehicle))) then
            return false
        end
        local result = VCM[originalKey](self, ...)
        if result ~= false and vehicle and type(VCM.refreshVehicleState) == "function" then
            VCM.refreshVehicleState(vehicle, true, recordPart and self.part or nil)
        end
		return result
	end
end

wrapVehicleStateRefresh(ISAddGasolineToVehicle, "oISAddGasolineToVehicleComplete")
wrapVehicleStateRefresh(ISTakeGasolineFromVehicle, "oISTakeGasolineFromVehicleComplete")
wrapVehicleStateRefresh(ISInstallVehiclePart, "oISInstallVehiclePartComplete", true)
wrapVehicleStateRefresh(ISUninstallVehiclePart, "oISUninstallVehiclePartComplete", true)
wrapVehicleStateRefresh(ISRepairEngine, "oISRepairEngineComplete")
wrapVehicleStateRefresh(ISRepairLightbar, "oISRepairLightbarComplete")
wrapVehicleStateRefresh(ISTakeEngineParts, "oISTakeEnginePartsComplete", true)

-- Vanilla wreck dismantling can also reach a claim after a vehicle became a wreck.
if ISRemoveBurntVehicle and type(ISRemoveBurntVehicle.complete) == "function"
    and not VCM.oISRemoveBurntVehicleComplete then
    VCM.oISRemoveBurntVehicleComplete = ISRemoveBurntVehicle.complete
    function ISRemoveBurntVehicle:complete()
        local play = VCMStorage and VCMStorage.Play
        local vehicle = self.vehicle
        if play and vehicle and (vehicle:isRemovedFromWorld() or not play.canSalvage(vehicle)
            or not VCM.getSimpleBooleanPermission(VCM.checkPermission(self.character, vehicle))) then
            return false
        end
        local result = VCM.oISRemoveBurntVehicleComplete(self)
        if result ~= false and play and vehicle and vehicle:isRemovedFromWorld() then
            return play.finishSalvage(vehicle, self.character)
        end
        return result
    end
end
