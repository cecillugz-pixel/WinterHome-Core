--[[
	Some codes referenced from
	CarWanna - https://steamcommunity.com/workshop/filedetails/?id=2801264901
	Vehicle Recycling - https://steamcommunity.com/sharedfiles/filedetails/?id=2289429759
	K15's Mods - https://steamcommunity.com/id/KI5/myworkshopfiles/?appid=108600
--]]

-- Generic Functions that can be used by either client or server
VCM = VCM or {}
VCM.UI = VCM.UI or {}

-- Configuration is never a source of purchased capacity. Fill only missing or
-- blank options from the documented defaults; respect explicit false / zero.
local vcmDefaults = {
    MaxVehicle = 1, AllowBuyClaimSlots = true, EnableAutodriveNavigation = true,
    ClaimSlotPrice = 500, VehicleCoordinateUpdateThrottle = 10,
    ClaimRetentionDays = 14, ClaimSlotMaxTotal = 5, AllowBuySecondClaimSlots = true,
    ClaimSlotSecondPrice = 500, ClaimSlotSecondMaxTotal = 10,
    ClaimSlotSecondCurrency = "mewCoins"
}
function VCM.getSetting(key)
    local raw = SandboxVars and SandboxVars.VCM
    local value = raw and raw[key]
    if value == nil or (type(value) == "string" and value:match("^%s*$")) then return vcmDefaults[key] end
    return value
end
function VCM.getSettings()
    local settings = {}
    for key in pairs(vcmDefaults) do settings[key] = VCM.getSetting(key) end
    return settings
end

function VCM.formatBeijingTime(timestamp)
    if type(timestamp) ~= "number" then return "-" end
    -- Force UTC formatting after adding UTC+8, independent of host timezone.
    return os.date("!%Y-%m-%d %H:%M", timestamp + 28800)
end


-- In multiplayer, only the highest admin role can manage another player's
-- ownership or permissions.
function VCM.isFullAdmin(playerObj)
    if not playerObj then return false end
    if not isClient() and not isServer() then return true end
    local ok, roleName = pcall(function()
        local role = playerObj:getRole()
        return role and role:getName()
    end)
    if ok and roleName ~= nil then
        return string.lower(tostring(roleName)) == "admin"
    end
    local accessOK, access = pcall(function() return playerObj:getAccessLevel() end)
    return accessOK and string.lower(tostring(access or "")) == "admin"
end

-- The driving bypass also grants unlimited personal claim slots.
function VCM.hasVehicleDrivingBypass(playerObj)
    if VCM.isFullAdmin(playerObj) then return true end
    if not playerObj or not Capability or not Capability.CantBeKickedByAnticheat then return false end
    local ok, allowed = pcall(function()
        local role = playerObj:getRole()
        return role and role:hasCapability(Capability.CantBeKickedByAnticheat)
    end)
    return ok and allowed == true
end

--[[
Global variables that is accessed frequently
Both client-side and server-side have this same name variables
Important to initialise these variables accordingly in both side
dbByVehicleID stores the authoritative VCMByVehicleID ModData.
]]
VCM.dbByVehicleID = nil

-- These are public-use switches, not per-player grants.  Keep the whitelist in
-- shared code so both the UI and the authoritative server use the same field set.
VCM.PUBLIC_PERMISSION_KEYS = {
	AllowDrive = true,
	AllowPassenger = true,
	AllowSiphonFuel = true,
	AllowUninstallParts = true,
	AllowAttachVehicle = true,
	AllowDetechVehicle = true,
	AllowTakeEngineParts = true,
	AllowInflatTires = true,
	AllowDeflatTires = true
}

-- Full-use sharing is configured independently for every claimed vehicle.
-- These fields are deliberately separate from the public operation switches.
VCM.GROUP_SHARING_KEYS = {
	AllowFactionAccess = true,
	AllowSafehouseAccess = true
}

function VCM.isVehiclePermissionField(field)
	return VCM.PUBLIC_PERMISSION_KEYS[field] == true or VCM.GROUP_SHARING_KEYS[field] == true
end

-- Network-only projection. The authoritative record and its nested archive
-- metadata are never changed or included in the initial permission sync.
VCM.CLAIM_SYNC_PAGE = 24
local claimSyncFields = {
    "OwnerPlayerID", "ClaimDateTime", "ClaimExpiresAt", "CarModel",
    "LastLocationX", "LastLocationY", "LastLocationZ", "LastLocationUpdateDateTime",
    "LastConditionPercent", "LastFuelAmount", "LastFuelCapacity", "LastFuelPercent",
    "LastStatusUpdateDateTime", "StorageState", "StorageUpdatedAt"
}
function VCM.claimProjection(id, rec)
    local row = { VehicleID = id }
    for _, key in ipairs(claimSyncFields) do
        local v = rec[key]
        local t = type(v)
        if t == "number" or t == "boolean" or t == "string" then row[key] = v end
    end
    for _, keys in ipairs({ VCM.PUBLIC_PERMISSION_KEYS, VCM.GROUP_SHARING_KEYS }) do
        for key in pairs(keys) do
            if type(rec[key]) == "boolean" then row[key] = rec[key] end
        end
    end
    return row
end

function VCM.getVehicleID(vehicleObj, create)
    if not vehicleObj then return nil end

    local vehicleID = vehicleObj:getModData().VCMVehicleID
    if vehicleID then
        return vehicleID
    elseif create and not isClient() then
        if VCMStorage and VCMStorage.Play then
            vehicleID = VCMStorage.Play.allocateID(vehicleObj)
        else
            vehicleID = tonumber(getTimestamp() .. vehicleObj:getSqlId())
        end
        if not vehicleID then return nil end
        vehicleObj:getModData().VCMVehicleID = vehicleID
        vehicleObj:transmitModData()
        return vehicleID
    end

    return nil
end

-- The vehicle record is authoritative; a shared vehicle never consumes its user's quota.
function VCM.getOwnClaimCount(username)
    local count = 0
    for _, record in pairs(VCM.dbByVehicleID or {}) do
        if record and not record.PendingScrapConfirmed and record.OwnerPlayerID == username then count = count + 1 end
    end
    return count
end

function VCM.getBaseClaimLimit()
    local n = tonumber(VCM.getSetting("MaxVehicle"))
    return n and math.max(1, math.floor(n)) or 1
end

function VCM.getExtraClaimLimit(username)
    if isClient() and not isServer() then
        local state = VCM.clientQuota
        if state and state.username == username then return state.extra or 0 end
        return 0
    end
    local entry = VCM.dbQuota and VCM.dbQuota[username]
    local n = entry and tonumber(entry.extra) or 0
    return n and math.max(0, math.floor(n)) or 0
end

function VCM.checkMaxClaim(playerObj)
    if not playerObj then return false end
    if VCM.hasVehicleDrivingBypass(playerObj) then
        return true
    end
    if not VCM.dbByVehicleID then return false end
    local name = playerObj:getUsername()
    return VCM.getOwnClaimCount(name) < VCM.getBaseClaimLimit() + VCM.getExtraClaimLimit(name)
end

-- The supplied AVCS code excluded burnt and smashed vehicle scripts from claiming.
-- Keep that rule shared so the client menu and authoritative server check agree.
function VCM.isVehicleClaimForbidden(vehicleObj)
	if not vehicleObj or vehicleObj:isRemovedFromWorld() or not vehicleObj:getScript() then
		return true
	end

	local scriptName = string.lower(vehicleObj:getScript():getName() or "")
	return string.find(scriptName, "burnt", 1, true) ~= nil
		or string.find(scriptName, "smashed", 1, true) ~= nil
end

function VCM.getPublicPermission(vehicleObj, type)
    if VCMStorage and VCMStorage.Play and not VCMStorage.Play.canInteract(vehicleObj) then return false end
	local vehicleSQL = VCM.getVehicleID(vehicleObj)
	if vehicleSQL then
		if not VCM.dbByVehicleID then
			return false
		elseif VCM.dbByVehicleID[vehicleSQL] then
			if VCM.dbByVehicleID[vehicleSQL][type] then
				return VCM.dbByVehicleID[vehicleSQL][type]
			else
				return false
			end
		else
			return true
		end
	else
		return true
	end
end

-- Return true for an unclaimed vehicle; claimed vehicles return an owner and
-- access decision for the context menu and operation hooks.

function VCM.checkPermission(playerObj, vehicleObj)
    if type(vehicleObj) ~= "number" and VCMStorage and VCMStorage.Play and not VCMStorage.Play.canInteract(vehicleObj) then
        return { permissions = false, ownerid = nil }
    end
	if not playerObj or not VCM.dbByVehicleID then
		return { permissions = false, ownerid = nil }
	end

	local vehicleSQL = nil
	if type(vehicleObj) ~= "number" then
		vehicleSQL = VCM.getVehicleID(vehicleObj)
	else
		vehicleSQL = vehicleObj
	end

	-- If doesn't contain server-side record ID ModData,  it means yet to be imprinted therefore naturally unclaimed
	if vehicleSQL == nil then
		return true
	end

	-- Ownerless
	if VCM.dbByVehicleID[vehicleSQL] == nil then
		return true
	end

	if VCM.isFullAdmin(playerObj) then
		local details = {
			permissions = true,
			ownerid = VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID
		}
		return details
	end

	-- Owner
	if VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID == playerObj:getUsername() then
		local details = {
			permissions = true,
			ownerid = playerObj:getUsername()
		}
		return details
	end
	
	-- Faction sharing is an owner-controlled per-vehicle setting.
	if VCM.dbByVehicleID[vehicleSQL].AllowFactionAccess then
		local factionObj = Faction.getPlayerFaction(VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID)
		if factionObj then
			if factionObj:getOwner() == playerObj:getUsername() then
				local details = {
					permissions = true,
					ownerid = VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID
				}
				return details
			end

			local tempPlayers = factionObj:getPlayers()
			for i = 0, tempPlayers:size() - 1 do
				if tempPlayers:get(i) == playerObj:getUsername() then
					local details = {
						permissions = true,
						ownerid = VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID
					}
					return details
				end
			end
		end
	end
	
	-- Safehouse sharing is an owner-controlled per-vehicle setting.
	if VCM.dbByVehicleID[vehicleSQL].AllowSafehouseAccess then
		local safehouseObj = SafeHouse.getSafehouseByOwner(VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID)
		if safehouseObj then
			if safehouseObj:getOwner() == playerObj:getUsername() then
				local details = {
					permissions = true,
					ownerid = VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID
				}
				return details
			end

			local tempPlayers = safehouseObj:getPlayers()
			for i = 0, tempPlayers:size() - 1 do
				if tempPlayers:get(i) == playerObj:getUsername() then
					local details = {
						permissions = true,
						ownerid = VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID
					}
					return details
				end
			end
		end
	end
	
	-- No permission
	local details = {
		permissions = false,
		ownerid = VCM.dbByVehicleID[vehicleSQL].OwnerPlayerID
	}
	return details
end

-- Shared vehicle access does not grant ownership-management rights.
-- Only the recorded owner or a vehicle administrator may release a claim.
local function canManageClaim(playerObj, vehicleID)
	if not playerObj or not vehicleID or not VCM.dbByVehicleID or not VCM.dbByVehicleID[vehicleID] then
		return false
	end

	if VCM.isFullAdmin(playerObj) then
		return true
	end

	return VCM.dbByVehicleID[vehicleID].OwnerPlayerID == playerObj:getUsername()
end

function VCM.canUnclaimVehicle(playerObj, vehicleID)
    local record = VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID]
    return record and record.StorageState ~= "PACKED"
        and not record.PendingScrapConfirmed and not record.MutationPending
        and canManageClaim(playerObj, vehicleID) or false
end

-- Faction and safehouse sharing grants use of a vehicle, not the right to
-- change its public switches.  Only the owner or a vehicle administrator may
-- manage those settings.
function VCM.canManageVehiclePermissions(playerObj, vehicleID)
	return canManageClaim(playerObj, vehicleID)
end

-- Simple function to convert detailed result of checkPermission into simple true or false
-- Mainly used by override functions to check basic access to vehicle
-- Retain the old false-as-unrestricted behavior for existing operation hooks.
function VCM.getSimpleBooleanPermission(details)
	-- The original API uses false to mean an unsupported-but-unrestricted
	-- vehicle and true to mean unclaimed. Detailed records use a table.
	if details == false or details == true then return true end
	if type(details) == "table" then
		return details.permissions == true
	end
	return false
end

-- The driving bypass skips the ownership check for entering and switching seats.
function VCM.canEnterVehicle(playerObj, vehicleObj, seat)
    if not playerObj or not vehicleObj then return false end
    if VCMStorage and VCMStorage.Play and not VCMStorage.Play.canInteract(vehicleObj) then return false end
    if VCM.hasVehicleDrivingBypass(playerObj) then return true end
    local publicKey = seat == 0 and "AllowDrive" or "AllowPassenger"
    if VCM.getPublicPermission(vehicleObj, publicKey) then return true end
    return VCM.getSimpleBooleanPermission(VCM.checkPermission(playerObj, vehicleObj))
end

-- All claimed vehicle storage is private regardless of retired public switches.
-- Unclaimed vehicles retain the vanilla behavior. Group sharing grants full use.
function VCM.canUseVehicleStorage(playerObj, vehicleObj)
    if not playerObj or not vehicleObj then return false end
    return VCM.getSimpleBooleanPermission(VCM.checkPermission(playerObj, vehicleObj))
end

function VCM.isVehicleStoragePart(part)
    if not part then return false end
    -- Cargo containers have no dependency on their part ID. A separate trunk
    -- lid may be a door without a container: recognize common trunk/boot IDs,
    -- while leaving rear passenger doors alone.
    local ok, container = pcall(function() return part:getItemContainer() end)
    if ok and container ~= nil then return true end
    local idOK, id = pcall(function() return part:getId() end)
    if idOK and type(id) == "string" then
        id = string.lower(id)
        return string.find(id, "trunk", 1, true) ~= nil or string.find(id, "boot", 1, true) ~= nil
    end
    return false
end

local function roundToOneDecimal(value)
	return math.floor((value * 10) + 0.5) / 10
end

local function clampPercentage(value)
	return math.max(0, math.min(100, roundToOneDecimal(value)))
end

-- Match the overall-condition calculation used by the vanilla mechanics UI:
-- average every vehicle part and count an installable-but-missing item as 0.
function VCM.getVehicleStatus(vehicleObj)
	if not vehicleObj or vehicleObj:isRemovedFromWorld() then return nil end

	local status = {}
	local hasStatus = false
	local okGeneral, runtimeCondition = pcall(function()
		local totalCondition = 0
		local totalParts = 0
		local partCount = tonumber(vehicleObj:getPartCount()) or 0
		for index = 0, partCount - 1 do
			local part = vehicleObj:getPartByIndex(index)
			if part then
				local condition = tonumber(part:getCondition())
				if condition then
					local itemType = part:getItemType()
					if itemType and not itemType:isEmpty() and not part:getInventoryItem() then
						condition = 0
					end
					totalCondition = totalCondition + condition
					totalParts = totalParts + 1
				end
			end
		end
		if totalParts > 0 then
			return totalCondition / totalParts
		end
		return nil
	end)
	local generalCondition = okGeneral and tonumber(runtimeCondition) or nil

	if generalCondition then
		status.LastConditionPercent = clampPercentage(generalCondition)
		hasStatus = true
	end

	local gasTank = nil
	local okGasTank, runtimeGasTank = pcall(function()
		return vehicleObj:getGasTank()
	end)
	if okGasTank then gasTank = runtimeGasTank end
	if not gasTank then gasTank = vehicleObj:getPartById("GasTank") end

	if gasTank then
		local fuelAmount = tonumber(gasTank:getContainerContentAmount())
		local fuelCapacity = tonumber(gasTank:getContainerCapacity())
		if fuelAmount and fuelCapacity and fuelCapacity > 0 then
			status.LastFuelAmount = roundToOneDecimal(math.max(0, fuelAmount))
			status.LastFuelCapacity = roundToOneDecimal(fuelCapacity)
			status.LastFuelPercent = clampPercentage((fuelAmount / fuelCapacity) * 100)
			hasStatus = true
		end
	end

	if not hasStatus then return nil end
	status.LastStatusUpdateDateTime = getTimestamp()
	return status
end

-- Build a server-originated snapshot for one loaded claimed vehicle. Location
-- and status timestamps change only when a recorded value changes.
function VCM.getVehicleStateSnapshot(vehicleObj, vehicleID, includeStatus, changedPart, sampledStatus)
	if not vehicleObj or vehicleObj:isRemovedFromWorld() then return nil end
	vehicleID = vehicleID or VCM.getVehicleID(vehicleObj)
	if not vehicleID or not VCM.dbByVehicleID or not VCM.dbByVehicleID[vehicleID] then return nil end

	local record = VCM.dbByVehicleID[vehicleID]
	local curX = math.floor(vehicleObj:getX())
	local curY = math.floor(vehicleObj:getY())
	local curZ = math.floor(vehicleObj:getZ())
	local snapshot = { VehicleID = vehicleID }

	if record.LastLocationX ~= curX or record.LastLocationY ~= curY or record.LastLocationZ ~= curZ then
		snapshot.LastLocationX = curX
		snapshot.LastLocationY = curY
		snapshot.LastLocationZ = curZ
		snapshot.LastLocationUpdateDateTime = getTimestamp()
	end

    if includeStatus then
        local status = sampledStatus or VCM.getVehicleStatus(vehicleObj)
        if status then
            for k, v in pairs(status) do
                if k ~= "LastStatusUpdateDateTime" and record[k] ~= v then
                    snapshot[k] = v
                    snapshot.LastStatusUpdateDateTime = status.LastStatusUpdateDateTime
                end
            end
        end
    end

    if changedPart then
        local partID = changedPart:getId()
        local item = changedPart:getInventoryItem()
        local fullType = item and item:getFullType() or false
        local condition = changedPart:getCondition()
        local old = record.LastPartStates and record.LastPartStates[partID]
        if not old or old.item ~= fullType or old.condition ~= condition then
            snapshot.ChangedPartID = partID
            snapshot.ChangedPartItem = fullType
            snapshot.ChangedPartCondition = condition
        end
    end

    if not snapshot.LastLocationUpdateDateTime and not snapshot.LastStatusUpdateDateTime
        and not snapshot.ChangedPartID then return nil end
	return snapshot
end

function VCM.updateVehicleState(args)
	if type(args) ~= "table" or type(args.VehicleID) ~= "number" then return false end
	if not VCM.dbByVehicleID or not VCM.dbByVehicleID[args.VehicleID] then return false end

	local record = VCM.dbByVehicleID[args.VehicleID]
	if type(args.LastLocationX) == "number" and type(args.LastLocationY) == "number"
		and type(args.LastLocationZ) == "number" and type(args.LastLocationUpdateDateTime) == "number" then
		record.LastLocationX = args.LastLocationX
		record.LastLocationY = args.LastLocationY
		record.LastLocationZ = args.LastLocationZ
		record.LastLocationUpdateDateTime = args.LastLocationUpdateDateTime
	end

	if type(args.LastConditionPercent) == "number" then
		record.LastConditionPercent = clampPercentage(args.LastConditionPercent)
	end
	if type(args.LastFuelAmount) == "number" then
		record.LastFuelAmount = roundToOneDecimal(math.max(0, args.LastFuelAmount))
	end
	if type(args.LastFuelCapacity) == "number" and args.LastFuelCapacity > 0 then
		record.LastFuelCapacity = roundToOneDecimal(args.LastFuelCapacity)
	end
	if type(args.LastFuelPercent) == "number" then
		record.LastFuelPercent = clampPercentage(args.LastFuelPercent)
	end
	if type(args.LastStatusUpdateDateTime) == "number" then
		record.LastStatusUpdateDateTime = args.LastStatusUpdateDateTime
	end

    if type(args.ChangedPartID) == "string" and type(args.ChangedPartCondition) == "number" then
        record.LastPartStates = record.LastPartStates or {}
        record.LastPartStates[args.ChangedPartID] = {
            item = args.ChangedPartItem or false, condition = args.ChangedPartCondition
        }
    end

	-- Exclude pure clients; dedicated servers and single-player persist the data.
	if not (isClient() and not isServer()) then
		ModData.add("VCMByVehicleID", VCM.dbByVehicleID)
	end
	return true
end

function VCM.getUIFontScale()
	-- Size 1 is 100% aka default
	-- Size 2 is 125% aka 1x
	-- Size 3 is 150% aka 2x
	-- Size 4 is 175% aka 3x
	-- Size 5 is 200% aka 4x
	return 1 + (getCore():getOptionFontSize() - 1) / 4
end
