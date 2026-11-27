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

-- Keep the cache unavailable until every page is present. Replay ordered
-- incremental updates received during the transfer before publishing it.
local sync
local sequence = 0
local retrySeconds = 4
local pageSize = VCM.CLAIM_SYNC_PAGE or 24
local maxDeltas = 8192
local syncEnabled = false
local deltaCommands = {
    updateClientClaimVehicle = true, updateClientUnclaimVehicle = true,
    updateClientSpecifyVehicleUserPermission = true, updateClientClaimExpiry = true,
    updateClientVehicleState = true, updateClientStorageState = true
}
local replaying = false
local pendingRefresh = false

local function requestPage()
    local player = getPlayer()
    if not player or not sync then return end
    sync.sent = getTimestamp()
    sendClientCommand(player, "VCM", "requestClaimSyncPage", { token = sync.token, page = sync.page })
end
local function beginSync()
    if not syncEnabled or not isClient() or not getPlayer() or sync then return end
    sequence = sequence + 1
    sync = { token = tostring(getTimestamp()) .. "_" .. tostring(ZombRand(1000000000))
        .. "_" .. tostring(sequence), page = 1, records = {}, count = 0, deltas = {}, retries = 0 }
    requestPage()
end
local function refreshWindows()
    if VCM.UI.UserInstance and VCM.UI.UserInstance.listVehicles then
        VCM.UI.UserInstance:updateListVehicles()
    end
    if VCM.UI.AdminInstance and VCM.UI.AdminInstance.reloadData then
        VCM.UI.AdminInstance:reloadData()
    end
end
function VCM.claimSyncReset(args)
    if sync and type(args) == "table" and args.token == sync.token then
        sync = nil
        pendingRefresh = false
        beginSync()
    end
end
function VCM.claimSyncPage(args)
    local s = sync
    if not s or type(args) ~= "table" or args.token ~= s.token or args.page ~= s.page
        or type(args.rows) ~= "table" or type(args.total) ~= "number"
        or args.total ~= args.total or args.total < 0 or math.floor(args.total) ~= args.total
        or args.pages ~= math.max(1, math.ceil(args.total / pageSize)) then return end
    if s.total ~= nil and s.total ~= args.total then return end
    local expected = math.min(pageSize, math.max(0, args.total - (s.page - 1) * pageSize))
    if #args.rows ~= expected then return end
    local page = {}
    for _, row in ipairs(args.rows) do
        if type(row) ~= "table" or type(row.VehicleID) ~= "number"
            or type(row.OwnerPlayerID) ~= "string" or s.records[row.VehicleID]
            or page[row.VehicleID] then return end
        local rec = {}
        for k, v in pairs(row) do if k ~= "VehicleID" then rec[k] = v end end
        page[row.VehicleID] = rec
    end
    s.total = args.total
    s.retries = 0
    for id, rec in pairs(page) do s.records[id] = rec end
    s.count = s.count + expected
    if s.page < args.pages then
        s.page = s.page + 1
        requestPage()
        return
    end
    if s.count ~= s.total then return end
    sync = nil
    local player = getPlayer()
    if player then sendClientCommand(player, "VCM", "finishClaimSync", { token = s.token }) end
    if pendingRefresh then
        pendingRefresh = false
        beginSync()
        return
    end
    local previous = VCM.dbByVehicleID
    VCM.dbByVehicleID = s.records
    replaying = true
    for _, delta in ipairs(s.deltas) do VCM[delta.command](delta.payload) end
    replaying = false
    if pendingRefresh then
        pendingRefresh = false
        VCM.dbByVehicleID = previous
        beginSync()
        return
    end
    refreshWindows()
    print("[VCM] CLAIM_SYNC_DONE records=" .. tostring(s.count) .. " pages=" .. tostring(args.pages))
end
local function claimSyncTick()
    if not getPlayer() then return end
    if not sync then
        if not VCM.dbByVehicleID then beginSync() end
        return
    end
    local now = getTimestamp()
    if now < sync.sent then sync.sent = now end
    if now - sync.sent >= math.min(30, retrySeconds * (2 ^ sync.retries)) then
        print("[VCM] CLAIM_SYNC_RETRY page=" .. tostring(sync.page))
        if sync.page == 1 or sync.retries >= 5 then
            -- A lost first page must use a fresh snapshot/token, not an old
            -- snapshot with no known delta boundary. Later pages are immutable.
            local retries = math.min(5, sync.retries + 1)
            sync = nil
            pendingRefresh = false
            beginSync()
            if sync then sync.retries = retries end
        else
            sync.retries = sync.retries + 1
            requestPage()
        end
    end
end


-- The original client FX renderer listens on the existing VCM server-command route.
function VCM.fx(args)
    if VCMStorage and VCMStorage.Effects then VCMStorage.Effects.play(args or {}) end
end
function VCM.updateClientStorageState(args)
    if type(args) ~= "table" or type(args.VehicleID) ~= "number" then return end
    local record = VCM.dbByVehicleID and VCM.dbByVehicleID[args.VehicleID]
    if not record then
        if not sync then VCM.forcesyncClientGlobalModData({}) end
        return
    end
    record.StorageState = args.StorageState == "PACKED" and "PACKED" or nil
    record.StorageUpdatedAt = args.StorageUpdatedAt
    if replaying then return end
    if VCM.UI.UserInstance and VCM.UI.UserInstance.updateListVehicles then
        VCM.UI.UserInstance:updateListVehicles(args.VehicleID)
    end
    if VCM.UI.AdminInstance and VCM.UI.AdminInstance.reloadData then
        VCM.UI.AdminInstance:reloadData(args.VehicleID)
    end
end
function VCM.pendingMutations(args)
    local records = type(args) == "table" and type(args.records) == "table" and args.records or {}
    print("[VCM] Pending mutation reconciliations count=" .. tostring(#records))
    for _, row in ipairs(records) do
        print("[VCM]   VehicleID=" .. tostring(row.VehicleID)
            .. " Owner=" .. tostring(row.OwnerPlayerID)
            .. " Model=" .. tostring(row.CarModel)
            .. " Loc=" .. tostring(row.LastLocationX) .. "," .. tostring(row.LastLocationY) .. "," .. tostring(row.LastLocationZ))
    end
    local player = getPlayer()
    if player and player.setHaloNote then
        player:setHaloNote("VCM Pending Reconcile: " .. tostring(#records), 250, 220, 140, 300)
    end
end

function VCM.storageResult(args)
    local player = getPlayer()
    if not player or type(args) ~= "table" then return end
    local key = args.ok and (args.mode == "pack" and "PackedOK"
        or args.mode == "force" and "RecoveredOK" or "SummonedOK")
        or tostring(args.why or "UNKNOWN")
    local translation = "IGUI_VCM_Storage_" .. key
    local message = getText(translation)
    if message == translation then message = getText("IGUI_VCM_Storage_UNKNOWN") end
    player:setHaloNote(message,
        args.ok and 140 or 250, args.ok and 225 or 180, args.ok and 140 or 140, 300)
end

function VCM.checkClientGlobalDbExist()
	if not VCM.dbByVehicleID then
		beginSync()
		return false
	end

	return true
end

function VCM.updateClientClaimVehicle(arg)
	if not VCM.checkClientGlobalDbExist() then return end

    if type(arg) ~= "table" or type(arg.VehicleID) ~= "number" then return end
    local record = {}
    for k, v in pairs(arg) do if k ~= "VehicleID" then record[k] = v end end
    VCM.dbByVehicleID[arg.VehicleID] = record
    if replaying then return end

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
    if replaying then return end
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
    if replaying then return end

	if VCM.UI.UserInstance and VCM.UI.UserInstance.listVehicles then
		VCM.UI.UserInstance:updateListVehicles()
	end
	if VCM.UI.AdminInstance and VCM.UI.AdminInstance.reloadData then
		VCM.UI.AdminInstance:reloadData()
	end
end

function VCM.updateClientVehicleState(arg)
	if not VCM.checkClientGlobalDbExist() then return end

    local updated = VCM.updateVehicleState(arg)
    if replaying then return end
	if updated and VCM.UI.UserInstance and VCM.UI.UserInstance.listVehicles then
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
    if not isClient() then return end
    if replaying or sync then pendingRefresh = true; return end
    -- As before, keep the last complete cache during an ordinary refresh.
    -- The server still owns all authorization decisions.
    beginSync()
end

function VCM.updateClientSpecifyVehicleUserPermission(arg)
	if not VCM.checkClientGlobalDbExist() then return end
	if type(arg) ~= "table" or type(arg.VehicleID) ~= "number" then return end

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
		if not sync then VCM.forcesyncClientGlobalModData(nil) end
		return
	end

    if replaying then return end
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
        local payload = args or payloadOrPlayer
        if deltaCommands[command] then
            -- Page one is the ordered server-command boundary of the snapshot.
            -- Before it arrives, the new snapshot already includes earlier updates.
            if sync and sync.page > 1 and not pendingRefresh and type(payload) == "table" then
                if #sync.deltas >= maxDeltas then
                    pendingRefresh = true
                    sync.deltas = {}
                else
                    sync.deltas[#sync.deltas + 1] = { command = command, payload = payload }
                end
            end
            if not VCM.dbByVehicleID then return end
        end
        VCM[command](payload)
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

local function requestLoadedVehicleState(player, vehicle)
	if not vehicle then return end
	local vehicleID = VCM.getVehicleID(vehicle)
	if vehicleID and VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID] then
		sendClientCommand(player, "VCM", "updateServerVehicleState", { vehicle = vehicle:getId() })
	end
end

function VCM.onEnterVehicle(player)
	if not player then return end
	requestLoadedVehicleState(player, player:getVehicle())
end

function VCM.trackVehicleStateTick()
    if syncEnabled then claimSyncTick() end
	local player = getPlayer()
	if not player or not VCM.trackVehicleStateDateTime then return end
	if player:isDriving() and getTimestamp() - VCM.trackVehicleStateDateTime >= VCM.getSetting("VehicleCoordinateUpdateThrottle") then
		local vehicle = player:getVehicle()
		if vehicle then
			requestLoadedVehicleState(player, vehicle)
			requestLoadedVehicleState(player, vehicle:getVehicleTowing())
		end
		VCM.trackVehicleStateDateTime = getTimestamp()
	end
end

function VCM.AfterGameStart()
    Events.OnServerCommand.Add(VCM.OnServerCommand)
    if isClient() then
        sync, pendingRefresh, replaying = nil, false, false
        syncEnabled = true
        VCM.dbByVehicleID = nil
        beginSync()
    end
    VCM.requestClaimQuota()
	VCM.trackVehicleStateDateTime = getTimestamp()
    Events.OnTick.Add(VCM.trackVehicleStateTick)
	Events.OnTick.Remove(VCM.AfterGameStart)
end

if not isClient() then Events.OnReceiveGlobalModData.Add(VCM.ClientOnReceiveGlobalModData) end
Events.OnTick.Add(VCM.AfterGameStart)
Events.OnEnterVehicle.Add(VCM.onEnterVehicle)
