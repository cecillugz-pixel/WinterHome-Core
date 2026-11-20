--[[
	Some codes referenced from
	CarWanna - https://steamcommunity.com/workshop/filedetails/?id=2801264901
	Vehicle Recycling - https://steamcommunity.com/sharedfiles/filedetails/?id=2289429759
	K15's Mods - https://steamcommunity.com/id/KI5/myworkshopfiles/?appid=108600
--]]

if not isClient() and isServer() then
	return
end

require "VCMStorage/Effects"
VCM.trackVehicleStateDateTime = VCM.trackVehicleStateDateTime or nil

-- The original client FX renderer listens on the existing VCM server-command route.
function VCM.fx(args)
    if VCMStorage and VCMStorage.Effects then VCMStorage.Effects.play(args or {}) end
end
function VCM.updateClientStorageState(args)
    local record = VCM.dbByVehicleID and args and VCM.dbByVehicleID[args.VehicleID]
    if not record then return VCM.forcesyncClientGlobalModData({}) end
    record.StorageState = args.StorageState == "PACKED" and "PACKED" or nil
    record.StorageUpdatedAt = args.StorageUpdatedAt
    if VCM.UI.UserInstance and VCM.UI.UserInstance.updateListVehicles then
        VCM.UI.UserInstance:updateListVehicles(args.VehicleID)
    end
    if VCM.UI.AdminInstance and VCM.UI.AdminInstance.reloadData then
        VCM.UI.AdminInstance:reloadData(args.VehicleID)
    end
end
function VCM.storageResult(args)
    local player = getPlayer()
    if not player or type(args) ~= "table" then return end
    local key = args.ok and (args.mode == "pack" and "PackedOK"
        or args.mode == "force" and "RecoveredOK" or "SummonedOK")
        or tostring(args.why or "UNKNOWN")
    player:setHaloNote(getText("IGUI_VCM_Storage_" .. key),
        args.ok and 140 or 250, args.ok and 225 or 180, args.ok and 140 or 140, 300)
end

function VCM.checkClientGlobalDbExist()
	if not VCM.dbByVehicleID then
		ModData.request("VCMByVehicleID")
		return false
	end

	return true
end

function VCM.updateClientClaimVehicle(arg)
	if not VCM.checkClientGlobalDbExist() then return end

	VCM.dbByVehicleID[arg.VehicleID] = {
		OwnerPlayerID = arg.OwnerPlayerID,
		ClaimDateTime = arg.ClaimDateTime,
		ClaimExpiresAt = arg.ClaimExpiresAt,
		CarModel = arg.CarModel,
		LastLocationX = arg.LastLocationX,
		LastLocationY = arg.LastLocationY,
		LastLocationZ = arg.LastLocationZ,
		LastLocationUpdateDateTime = arg.LastLocationUpdateDateTime,
		AllowFactionAccess = arg.AllowFactionAccess,
		AllowSafehouseAccess = arg.AllowSafehouseAccess,
		LastConditionPercent = arg.LastConditionPercent,
		LastFuelAmount = arg.LastFuelAmount,
		LastFuelCapacity = arg.LastFuelCapacity,
		LastFuelPercent = arg.LastFuelPercent,
		LastStatusUpdateDateTime = arg.LastStatusUpdateDateTime,
        StorageState = arg.StorageState,
        StorageUpdatedAt = arg.StorageUpdatedAt
	}

	if VCM.UI.UserInstance and VCM.UI.UserInstance.listVehicles then
		VCM.UI.UserInstance:updateListVehicles(arg.VehicleID)
	end
	if VCM.UI.AdminInstance and VCM.UI.AdminInstance.reloadData then
		VCM.UI.AdminInstance:reloadData(arg.VehicleID)
	end
end

function VCM.updateClientClaimExpiry(args)
    if not VCM.checkClientGlobalDbExist() then return end
    if type(args) ~= "table" or type(args.records) ~= "table" then return end
    for _, update in ipairs(args.records) do
        if type(update.VehicleID) == "number" and type(update.ClaimExpiresAt) == "number" then
            local record = VCM.dbByVehicleID[update.VehicleID]
            if record then record.ClaimExpiresAt = update.ClaimExpiresAt end
        end
    end
    if VCM.UI.UserInstance and VCM.UI.UserInstance.selectedVehicleID then
        VCM.UI.UserInstance:setVehiclePreview(VCM.UI.UserInstance.selectedVehicleID)
    end
end

function VCM.updateClientUnclaimVehicle(arg)
	if not VCM.checkClientGlobalDbExist() then return end
	if type(arg) ~= "table" or type(arg.VehicleID) ~= "number" then return end
	-- The server's vehicle ID is sufficient. This also repairs a client whose
	-- previous claim event or legacy owner index was incomplete.
	VCM.dbByVehicleID[arg.VehicleID] = nil

	if VCM.UI.UserInstance and VCM.UI.UserInstance.listVehicles then
		VCM.UI.UserInstance:updateListVehicles()
	end
	if VCM.UI.AdminInstance and VCM.UI.AdminInstance.reloadData then
		VCM.UI.AdminInstance:reloadData()
	end
end

function VCM.updateClientVehicleState(arg)
	if not VCM.checkClientGlobalDbExist() then return end

	if VCM.updateVehicleState(arg) and VCM.UI.UserInstance and VCM.UI.UserInstance.listVehicles then
		local selected = VCM.UI.UserInstance.listVehicles.items[VCM.UI.UserInstance.listVehicles.selected]
		if selected and selected.item == arg.VehicleID then
			VCM.UI.UserInstance:setVehiclePreview(arg.VehicleID)
		end
	end
	if VCM.UI.AdminInstance and VCM.UI.AdminInstance.refreshSelectedVehicleState then
		VCM.UI.AdminInstance:refreshSelectedVehicleState(arg.VehicleID)
	end
end

function VCM.forcesyncClientGlobalModData(arg)
	ModData.request("VCMByVehicleID")
end

function VCM.updateClientSpecifyVehicleUserPermission(arg)
	if not VCM.checkClientGlobalDbExist() then return end

	if VCM.dbByVehicleID[arg.VehicleID] then
		for k, v in pairs(arg) do
			if k ~= "VehicleID" then
				if v then
					VCM.dbByVehicleID[arg.VehicleID][k] = v
				else
					VCM.dbByVehicleID[arg.VehicleID][k] = nil
				end
			end
		end
	else
		VCM.forcesyncClientGlobalModData(nil)
		return
	end

	-- Keep an open faction/safehouse list in sync when a vehicle is shared or
	-- unshared. Personal lists are harmlessly rebuilt as well.
	if VCM.UI.UserInstance and VCM.UI.UserInstance.listVehicles then
		VCM.UI.UserInstance:updateListVehicles()
	end
	if VCM.UI.AdminInstance and VCM.UI.AdminInstance.refreshSelectedVehicleState then
		VCM.UI.AdminInstance:refreshSelectedVehicleState(arg.VehicleID)
	end
end

function VCM.claimQuota(args)
    if not args or not getPlayer() or args.username ~= getPlayer():getUsername() then return end
    VCM.clientQuota = args
    if VCM.purchasePending and args.requestID == VCM.purchasePending and args.outcome then
        VCM.purchasePending = nil
        VCM.purchasePendingAt = nil
        VCM.purchaseQuote = nil
        if args.outcome == "success" then
            getPlayer():setHaloNote(getText("IGUI_VCM_BuySuccess"), 130, 230, 150, 300)
        elseif args.outcome ~= "duplicate" then
            local keys = { nomoney = "IGUI_VCM_BuyNoMoney", limit = "IGUI_VCM_BuyLimit", changed = "IGUI_VCM_BuyChanged" }
            local key = keys[args.outcome] or "IGUI_VCM_BuyFailed"
            getPlayer():setHaloNote(getText(key), 250, 200, 150, 300)
        end
    end
end

function VCM.requestClaimQuota()
    local player = getPlayer()
    if player and isClient() then sendClientCommand(player, "VCM", "requestQuota", {}) end
end

-- OnServerCommand delivers (module, command, args) on B42 clients.
-- Accept a fourth-argument payload as well for compatibility with wrappers.
VCM.OnServerCommand = function(moduleName, command, payloadOrPlayer, args)
    if moduleName == "VCM" and type(VCM[command]) == "function" then
        VCM[command](args or payloadOrPlayer)
    end
end

function VCM.openClientUserManager()
    if VCM.UI.UserInstance ~= nil then
        VCM.UI.UserInstance:close()
    end

    -- Per-window fixed 2K reference. The constructor adds title-bar height.
    local screenWidth, screenHeight = getCore():getScreenWidth(), getCore():getScreenHeight()
    local width,fullHeight=require("MewrenUI/ResolutionScale").window(1400,930,screenWidth,screenHeight,30)
    local headerHeight = (VCMWinterHomeSkin and VCMWinterHomeSkin.headerInset and VCMWinterHomeSkin.headerInset(width / 1400)) or 82
    local height = math.max(1, fullHeight - headerHeight)
    local x, y = (screenWidth - width) / 2, (screenHeight - height) / 2

    VCM.UI.UserInstance = VCM.UI.UserManagerMain:new(x, y, width, height)
    VCM.UI.UserInstance:initialise()
    VCM.UI.UserInstance:addToUIManager()
    VCM.UI.UserInstance:setVisible(true)
end

function VCM.openClientAdminManager()
    if not VCM.isFullAdmin(getPlayer()) then return end
    if VCM.UI.AdminInstance ~= nil then
        VCM.UI.AdminInstance:close()
    end

    local screenWidth, screenHeight = getCore():getScreenWidth(), getCore():getScreenHeight()
    local width,fullHeight=require("MewrenUI/ResolutionScale").window(1280,864,screenWidth,screenHeight,30)
    local headerHeight = (VCMWinterHomeSkin and VCMWinterHomeSkin.headerInset and VCMWinterHomeSkin.headerInset(require("MewrenUI/ResolutionScale").fit(1280,864,screenWidth,screenHeight,30))) or 60
    local height = math.max(1, fullHeight - headerHeight)
    local x, y = (screenWidth - width) / 2, (screenHeight - height) / 2

    VCM.UI.AdminInstance = VCM.UI.AdminManagerMain:new(x, y, width, height)
    VCM.UI.AdminInstance:initialise()
    VCM.UI.AdminInstance:addToUIManager()
    VCM.UI.AdminInstance:setVisible(true)
end

function VCM.ClientOnReceiveGlobalModData(key, modData)
	if key == "VCMByVehicleID" and type(modData) == "table" then
		VCM.dbByVehicleID = modData
		if VCM.UI.UserInstance and VCM.UI.UserInstance.listVehicles then
			VCM.UI.UserInstance:updateListVehicles()
		end
		if VCM.UI.AdminInstance and VCM.UI.AdminInstance.reloadData then
			VCM.UI.AdminInstance:reloadData()
		end
	end
end

function VCM.requestLoadedVehicleState(player, vehicle)
	if not vehicle or vehicle:isRemovedFromWorld() then return end
	local vehicleID = VCM.getVehicleID(vehicle)
	if vehicleID and VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID] then
        local args = { vehicle = vehicle:getId() }
        if isClient() then
            sendClientCommand(player, "VCM", "updateServerVehicleState", args)
        elseif VCM.updateServerVehicleState then
            VCM.updateServerVehicleState(player, args)
        end
	end
end

function VCM.onEnterVehicle(player)
	if not player then return end
	VCM.requestLoadedVehicleState(player, player:getVehicle())
end

local trackedVehicle, trackedTrailer

function VCM.trackVehicleStateTick()
    local player = getPlayer()
    if not player or not VCM.trackVehicleStateDateTime then return end
    local vehicle = player:isDriving() and player:getVehicle() or nil
    local trailer = vehicle and vehicle:getVehicleTowing()
    if trackedVehicle and trackedVehicle ~= vehicle then VCM.requestLoadedVehicleState(player, trackedVehicle) end
    if trackedTrailer and trackedTrailer ~= trailer then VCM.requestLoadedVehicleState(player, trackedTrailer) end
    trackedVehicle, trackedTrailer = vehicle, trailer

    local now = getTimestamp()
    if vehicle and now - VCM.trackVehicleStateDateTime >= VCM.getSetting("VehicleCoordinateUpdateThrottle") then
        VCM.requestLoadedVehicleState(player, vehicle)
        VCM.requestLoadedVehicleState(player, trailer)
        VCM.trackVehicleStateDateTime = now
    end
end

function VCM.AfterGameStart()
	ModData.request("VCMByVehicleID")
	Events.OnServerCommand.Add(VCM.OnServerCommand)
    VCM.requestClaimQuota()
	VCM.trackVehicleStateDateTime = getTimestamp()
    Events.OnTick.Add(VCM.trackVehicleStateTick)
	Events.OnTick.Remove(VCM.AfterGameStart)
end

Events.OnReceiveGlobalModData.Add(VCM.ClientOnReceiveGlobalModData)
Events.OnTick.Add(VCM.AfterGameStart)
Events.OnEnterVehicle.Add(VCM.onEnterVehicle)
