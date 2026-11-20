--[[
	Some codes referenced from
	CarWanna - https://steamcommunity.com/workshop/filedetails/?id=2801264901
	Vehicle Recycling - https://steamcommunity.com/sharedfiles/filedetails/?id=2289429759
	K15's Mods - https://steamcommunity.com/id/KI5/myworkshopfiles/?appid=108600
]]--

if not isClient() and isServer() then
	return
end

require "luautils"
require "TimedActions/ISVCMStoragePackAction"
require "VCMStorage/Eligibility"

local function claimVehicle(player, vehicle)
    if not vehicle or vehicle:isRemovedFromWorld() then return end
    if luautils.walkAdj(player, vehicle:getSquare()) then
        ISTimedActionQueue.add(ISVCMVehicleClaimAction:new(player, vehicle))
    end
end

local function unclaimVehicle(player, vehicle)
    if not vehicle or vehicle:isRemovedFromWorld() then return end
    if luautils.walkAdj(player, vehicle:getSquare()) then
        ISTimedActionQueue.add(ISVCMVehicleUnclaimAction:new(player, vehicle))
    end
end

-- Keep VCM claim controls and add the original 10s pack action only for the owner.
local function packClaimedVehicle(player, vehicle)
    if not vehicle or vehicle:isRemovedFromWorld() then return end
    if player:DistToSquared(vehicle) > 9 then
        ISTimedActionQueue.add(ISPathFindAction:pathToVehicleAdjacent(player, vehicle))
    end
    if isClient() then
        sendClientCommand(player, "VCM", "storageIntent", { vehicle = vehicle:getId() })
    end
    ISTimedActionQueue.add(ISVCMStoragePackAction:new(player, vehicle))
end

local lastClaimStateRuntimeID
local lastClaimStateRequestAt

local function requestClaimStateIfNeeded(player, vehicle)
	if not isClient() or not player or not vehicle then return end
	local runtimeID = vehicle:getId()
	local now = getTimestamp()
	if type(runtimeID) ~= "number" or (lastClaimStateRuntimeID == runtimeID
		and lastClaimStateRequestAt and now - lastClaimStateRequestAt < 2) then return end
	lastClaimStateRuntimeID = runtimeID
	lastClaimStateRequestAt = now
	sendClientCommand(player, "VCM", "requestVehicleClaimState", { vehicle = runtimeID })
end

-- Copy and override the vanilla menu to add our context menu in
function VCM.addOptionToMenuOutsideVehicle(player, context, vehicle)
	-- Ignore wrecks
	if VCM.isVehicleClaimForbidden(vehicle) then
		return
	end
	if type(VCM.dbByVehicleID) ~= "table" then
		VCM.checkClientGlobalDbExist()
		return
	end

	local checkResult = VCM.checkPermission(player, vehicle)
	local option
	local reason
	if checkResult == true then
		option = context:addOption(getText("ContextMenu_VCM_ClaimVehicle"), player, claimVehicle, vehicle)
		if not VCM.checkMaxClaim(player) then
			reason = "<RGB:1,0.2,0.2>" .. getText("Tooltip_VCM_ExceedLimit")
			option.notAvailable = true
		end
	elseif type(checkResult) == "table" then
		-- Verify an already-claimed vehicle on the server in case a release
		-- broadcast was missed. The reply corrects this cache without a relog.
		requestClaimStateIfNeeded(player, vehicle)
		option = context:addOption(getText("ContextMenu_VCM_UnclaimVehicle"), player, unclaimVehicle, vehicle)
		reason = getText("IGUI_VCM_Common_OwnerFormat", tostring(checkResult.ownerid or "-"))
		option.notAvailable = not VCM.canUnclaimVehicle(player, VCM.getVehicleID(vehicle))
	end
    if type(checkResult) == "table" and VCM.canManageVehiclePermissions(player, VCM.getVehicleID(vehicle)) then
        local claimID = VCM.getVehicleID(vehicle)
        local rec = VCM.dbByVehicleID[claimID]
        if rec and rec.StorageState ~= "PACKED" then
            local storage = context:addOption(getText("ContextMenu_VCM_StoreVehicle"),
                player, packClaimedVehicle, vehicle)
            local why = VCMStorage.Eligibility.vehicleWhyNot(player, vehicle)
            if why then
                storage.notAvailable = true
                local tip = ISToolTip:new()
                tip:initialise()
                tip:setVisible(false)
                tip.description = getText("IGUI_VCM_Storage_" .. why)
                storage.toolTip = tip
            end
        end
    end
	if not option then return end

	-- Must not be towing or towed
	if vehicle:getVehicleTowedBy() ~= nil or vehicle:getVehicleTowing() ~= nil then
		reason = getText("Tooltip_VCM_Towed")
		option.notAvailable = true
	end
	if reason then
		local toolTip = ISToolTip:new()
		toolTip:initialise()
		toolTip:setVisible(false)
		toolTip.description = reason
		option.toolTip = toolTip
	end
end

if not VCM.oMenuOutsideVehicle then
    VCM.oMenuOutsideVehicle = ISVehicleMenu.FillMenuOutsideVehicle
end

function ISVehicleMenu.FillMenuOutsideVehicle(player, context, vehicle, test)
    VCM.oMenuOutsideVehicle(player, context, vehicle, test)
    VCM.addOptionToMenuOutsideVehicle(getSpecificPlayer(player), context, vehicle)
end

-- Clear a persistent claim immediately before the vanilla administrator
-- permanently removes that vehicle. The server independently verifies the
-- administrator capability and resolves the runtime vehicle object.
if ISVehicleMechanics and type(ISVehicleMechanics.onCheatRemoveAux) == "function"
		and not VCM.oVehicleMechanicsCheatRemoveAux then
	VCM.oVehicleMechanicsCheatRemoveAux = ISVehicleMechanics.onCheatRemoveAux

	function ISVehicleMechanics.onCheatRemoveAux(dummy, button, playerObj, vehicle)
		if button and button.internal ~= "NO" and playerObj and vehicle then
			if isClient() then
				sendClientCommand(playerObj, "VCM", "prepareAdminVehicleRemoval", { vehicle = vehicle:getId() })
			else
				local vehicleID = VCM.getVehicleID(vehicle)
				if vehicleID and VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID] then
					VCM.unclaimVehicle(playerObj, vehicleID)
				end
			end
		end

		return VCM.oVehicleMechanicsCheatRemoveAux(dummy, button, playerObj, vehicle)
	end
end

--[[
Overriding vanilla actions functions by copying the orginal functions then check permissions before calling the original
Avoid overriding isValid as that function is called on every validation which happen on every tick until action is completed
--]]

-- Copy and override the vanilla ISEnterVehicle to block unauthorized users
if not VCM.oIsEnterVehicle then
    VCM.oIsEnterVehicle = ISEnterVehicle.new
end

function ISEnterVehicle:new(character, vehicle, seat)
    if VCM.canEnterVehicle(character, vehicle, seat) then
        return VCM.oIsEnterVehicle(self, character, vehicle, seat)
    end

	character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISSwitchVehicleSeat to block unauthorized users
if not VCM.oISSwitchVehicleSeat then
    VCM.oISSwitchVehicleSeat = ISSwitchVehicleSeat.new
end

function ISSwitchVehicleSeat:new(character, seatTo, seatFrom)
	if not character:getVehicle() then
		return VCM.oISSwitchVehicleSeat(self, character, seatTo, seatFrom)
	end

    if VCM.canEnterVehicle(character, character:getVehicle(), seatTo) then
        return VCM.oISSwitchVehicleSeat(self, character, seatTo, seatFrom)
    end

	character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISAttachTrailerToVehicle to block unauthorized users
if not VCM.oISAttachTrailerToVehicle then
    VCM.oISAttachTrailerToVehicle = ISAttachTrailerToVehicle.new
end

function ISAttachTrailerToVehicle:new(character, vehicleA, vehicleB, attachmentA, attachmentB)
	local checkResultA = VCM.getPublicPermission(vehicleA, "AllowAttachVehicle")
	local checkResultB = VCM.getPublicPermission(vehicleB, "AllowAttachVehicle")

	if checkResultA and checkResultB then
		return VCM.oISAttachTrailerToVehicle(self, character, vehicleA, vehicleB, attachmentA, attachmentB)
	end

	checkResultA = VCM.checkPermission(character, vehicleA)
	checkResultB = VCM.checkPermission(character, vehicleB)
	checkResultA = VCM.getSimpleBooleanPermission(checkResultA)
	checkResultB = VCM.getSimpleBooleanPermission(checkResultB)

	if checkResultA and checkResultB then
		return VCM.oISAttachTrailerToVehicle(self, character, vehicleA, vehicleB, attachmentA, attachmentB)
	end

	character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	local temp = {
		ignoreAction = true
	}
	return temp
end

-- Copy and override the vanilla ISDetachTrailerFromVehicle to block unauthorized users
if not VCM.oISDetachTrailerFromVehicle then
    VCM.oISDetachTrailerFromVehicle = ISDetachTrailerFromVehicle.new
end

function ISDetachTrailerFromVehicle:new(character, vehicle, attachment)
	local checkResult = VCM.getPublicPermission(vehicle, "AllowDetechVehicle")

	if checkResult then
		return VCM.oISDetachTrailerFromVehicle(self, character, vehicle, attachment)
	end

	checkResult = VCM.checkPermission(character, vehicle)
	checkResult = VCM.getSimpleBooleanPermission(checkResult)

	if checkResult then
		return VCM.oISDetachTrailerFromVehicle(self, character, vehicle, attachment)
	end

	character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
	local temp = {
		ignoreAction = true
	}
	return temp
end

if not VCM.oISDetachTrailerPerform then
    VCM.oISDetachTrailerPerform = ISDetachTrailerFromVehicle.perform
    function ISDetachTrailerFromVehicle:perform()
        local trailer = self.vehicle and self.vehicle:getVehicleTowing()
        local result = VCM.oISDetachTrailerPerform(self)
        if trailer and VCM.requestLoadedVehicleState then
            VCM.requestLoadedVehicleState(self.character, self.vehicle)
            VCM.requestLoadedVehicleState(self.character, trailer)
        end
        return result
    end
end

-- World right-click administration remains independent of the personal HUD.
function VCM.addAdminWorldContextMenu(playerNum, context, worldObjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    if not VCM.isFullAdmin(player) then return end
    context:addOption(getText("ContextMenu_VCM_AdminUserUI"), nil, VCM.openClientAdminManager)
end
Events.OnFillWorldObjectContextMenu.Add(VCM.addAdminWorldContextMenu)
