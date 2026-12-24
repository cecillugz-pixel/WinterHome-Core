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
local function isDamnManagedVehicle(vehicle, md)
    if not (DAMN and DAMN.Parts) then return false end
    if md and md["damnlib_migrated"] then return true end
    local script = vehicle and vehicle:getScript()
    if not script then return false end
    local fullName = script:getFullName()
    if fullName and DAMN.vehicleIsManaged and DAMN:vehicleIsManaged(fullName) then
        return true
    end
    local loaded = DAMN.Parts.loadedByVehicleScript
    if loaded then
        if fullName and loaded[fullName] ~= nil then return true end
        local shortName = script:getName()
        if shortName and loaded[shortName] ~= nil then return true end
    end
    return false
end

local function stampDamnUninstalledSlot(vehicle, part)
    if not (vehicle and part and DAMN and DAMN.Parts) then return end
    if part:getInventoryItem() then return end
    local md = vehicle:getModData()
    if not (md and isDamnManagedVehicle(vehicle, md)) then return end
    local partId = part:getId()
    if not partId then return end
    local key = "defaultPartSet_" .. partId
    if md[key] then return end
    md[key] = "true"
    if vehicle.transmitModData then
        vehicle:transmitModData()
    end
end

local function wrapVehicleStateRefresh(actionClass, originalKey, recordPart, transfersAssets, stampDamnUninstall)
	if not actionClass or type(actionClass.complete) ~= "function" or VCM[originalKey] then
		return
	end

	VCM[originalKey] = actionClass.complete
	actionClass.complete = function(self, ...)
        local vehicle = self.vehicle or (self.part and self.part:getVehicle())
        local play = VCMStorage and VCMStorage.Play
        if play and vehicle then
            if not play.canInteract(vehicle) then return false end
            if transfersAssets and not play.beginMutation(vehicle) then return false end
        end
        local result = VCM[originalKey](self, ...)
        if stampDamnUninstall and not isClient() and result ~= false and vehicle and self.part then
            stampDamnUninstalledSlot(vehicle, self.part)
        end
        if (result ~= false or transfersAssets) and vehicle and type(VCM.refreshVehicleState) == "function" then
            VCM.refreshVehicleState(vehicle, true, recordPart and self.part or nil)
        end
		return result
	end
end

wrapVehicleStateRefresh(ISAddGasolineToVehicle, "oISAddGasolineToVehicleComplete")
wrapVehicleStateRefresh(ISTakeGasolineFromVehicle, "oISTakeGasolineFromVehicleComplete", false, true)
wrapVehicleStateRefresh(ISInstallVehiclePart, "oISInstallVehiclePartComplete", true)
wrapVehicleStateRefresh(ISUninstallVehiclePart, "oISUninstallVehiclePartComplete", true, true, true)
wrapVehicleStateRefresh(ISRepairEngine, "oISRepairEngineComplete")
wrapVehicleStateRefresh(ISRepairLightbar, "oISRepairLightbarComplete")
wrapVehicleStateRefresh(ISTakeEngineParts, "oISTakeEnginePartsComplete", true, true)
wrapVehicleStateRefresh(ISInflateTire, "oISInflateTireComplete")
wrapVehicleStateRefresh(ISDeflateTire, "oISDeflateTireComplete")
wrapVehicleStateRefresh(ISSmashWindow, "oISSmashWindowComplete")

-- Vanilla wreck dismantling is another destructive path. Apply the same
-- owner/admin boundary as VRO on both action construction and authoritative
-- completion, and retire the archive only after removal succeeds.
local function resolveDismantleClaimID(vehicle)
    local modData = vehicle and vehicle:getModData()
    local vehicleID = modData and modData.VCMVehicleID
    if type(vehicleID) == "number" then return vehicleID end
    local play = VCMStorage and VCMStorage.Play
    if play and type(play.resolveClaimID) == "function" then
        return play.resolveClaimID(vehicle)
    end
    return nil
end

local function canDismantleClaimedVehicle(character, vehicle)
    local play = VCMStorage and VCMStorage.Play
    if play and type(play.hasOriginConflict) == "function" and play.hasOriginConflict(vehicle) then
        return false, nil
    end
    local vehicleID = resolveDismantleClaimID(vehicle)
    local claim = vehicleID and VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID]
    if not claim then return true, vehicleID end
    if character and VCM.canManageVehiclePermissions
        and VCM.canManageVehiclePermissions(character, vehicleID) then
        return true, vehicleID
    end
    return false, vehicleID
end

if ISRemoveBurntVehicle and type(ISRemoveBurntVehicle.new) == "function"
    and not VCM.oISRemoveBurntVehicleNew then
    VCM.oISRemoveBurntVehicleNew = ISRemoveBurntVehicle.new
    function ISRemoveBurntVehicle:new(character, vehicle)
        if vehicle and not canDismantleClaimedVehicle(character, vehicle) then
            if isClient() and character and character.setHaloNote then
                character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
            end
            return { ignoreAction = true }
        end
        return VCM.oISRemoveBurntVehicleNew(self, character, vehicle)
    end
end

if ISRemoveBurntVehicle and type(ISRemoveBurntVehicle.complete) == "function"
    and not VCM.oISRemoveBurntVehicleComplete then
    VCM.oISRemoveBurntVehicleComplete = ISRemoveBurntVehicle.complete
    function ISRemoveBurntVehicle:complete()
        local vehicle = self.vehicle
        local wasPresent = vehicle and not vehicle:isRemovedFromWorld()
        local play = VCMStorage and VCMStorage.Play
        if wasPresent then
            local allowed = canDismantleClaimedVehicle(self.character, vehicle)
            if not allowed then
                if isClient() and self.character and self.character.setHaloNote then
                    self.character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
                end
                return false
            end
        end
        if play and wasPresent then
            if not play.canInteract(vehicle) then return false end
            if not play.beginMutation(vehicle, true) then return false end
        end

        local md = wasPresent and vehicle:getModData() or nil
        local preIdentity = wasPresent and {
            wasPresent = true,
            runtimeId = vehicle.getId and vehicle:getId() or nil,
            claimId = resolveDismantleClaimID(vehicle),
            generation = tonumber(md and md.VCMRecoveryGeneration) or 0,
            revision = tonumber(md and md.VCMArchiveRevision) or 0,
            entitySql = vehicle.getSqlId and vehicle:getSqlId() or nil,
        } or nil
        local ok, result = pcall(VCM.oISRemoveBurntVehicleComplete, self)
        if play and wasPresent and vehicle:isRemovedFromWorld() then
            if not play.retireSalvagedClaim(vehicle, self.character, preIdentity) then
                if type(writeLog) == "function" then
                    writeLog("VCM", "Burnt vehicle removed but claim/archive retirement failed vehicleID="
                        .. tostring(vehicle:getModData() and vehicle:getModData().VCMVehicleID))
                end
            end
        elseif play and wasPresent then
            local refreshed = type(VCM.refreshVehicleState) == "function"
                and VCM.refreshVehicleState(vehicle, true) == true
            if not refreshed and ok and type(play.abortMutation) == "function" then
                play.abortMutation(vehicle)
            end
        end
        if not ok then
            if type(writeLog) == "function" then
                writeLog("VCM", "Burnt vehicle removal action failed: " .. tostring(result))
            end
            return false
        end
        return result
    end
end
