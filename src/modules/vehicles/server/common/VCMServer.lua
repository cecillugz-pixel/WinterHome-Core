require "VCMQuotaPersistence"
--[[
	Some codes referenced from
	CarWanna - https://steamcommunity.com/workshop/filedetails/?id=2801264901
	Vehicle Recycling - https://steamcommunity.com/sharedfiles/filedetails/?id=2289429759
	K15's Mods - https://steamcommunity.com/id/KI5/myworkshopfiles/?appid=108600
--]]

if isClient() and not isServer() then
	return
end

--[[
The global modData is basically the database for this vehicle claiming mod
This global moddata is actively shared with the clients
The clients will do most of the checking which help keep the server light

ModData VCMByVehicleID is stored like this
<Vehicle record ID>
- <OwnerPlayerID>
- <ClaimDateTime>
- <LastOwnerSeenAt> (server wall-clock seconds)
- <ClaimExpiresAt> (0 means disabled)
- <CarModel>
- <LastLocationX>
- <LastLocationY>
- <LastLocationUpdateDateTime>
- <AllowFactionAccess>
- <AllowSafehouseAccess>
- <LastConditionPercent>
- <LastFuelAmount>
- <LastFuelCapacity>
- <LastFuelPercent>
- <LastStatusUpdateDateTime>

The former VCMByPlayerID index is no longer read or written. Existing save
data under that key is left untouched for compatibility with old backups.
--]]

require "VCMClaimExpiry"
require "VCMStorage/Controller"

-- Read-only client projection: never transmit nested archive/part data.
local CLAIM_SYNC_PAGE = VCM.CLAIM_SYNC_PAGE or 24
local CLAIM_SYNC_TTL = 120
local syncSessions = {}
function VCM.requestClaimSyncPage(player, args)
    if not player or type(args) ~= "table" or type(args.token) ~= "string"
        or #args.token > 80 or #args.token == 0 or type(args.page) ~= "number"
        or args.page ~= args.page or args.page < 1 or args.page > 1000000
        or math.floor(args.page) ~= args.page then return end
    local name = player:getUsername()
    if not name or type(VCM.dbByVehicleID) ~= "table" then return end
    local now = getTimestamp()
    local s = syncSessions[name]
    if s and now >= s.touched and now - s.touched > CLAIM_SYNC_TTL then
        syncSessions[name] = nil
        s = nil
    end
    if not s or s.token ~= args.token or not s.rows then
        if args.page ~= 1 then
            sendServerCommand(player, "VCM", "claimSyncReset", { token = args.token })
            return
        end
        if s and now >= s.created and now - s.created < 3 then return end
        local expired = {}
        for key, session in pairs(syncSessions) do
            if now >= session.touched and now - session.touched > CLAIM_SYNC_TTL then
                expired[#expired + 1] = key
            end
        end
        for _, key in ipairs(expired) do syncSessions[key] = nil end
        local rows = {}
        for id, rec in pairs(VCM.dbByVehicleID) do
            if type(id) == "number" and type(rec) == "table" and type(rec.OwnerPlayerID) == "string"
                and not rec.PendingScrapConfirmed then
                rows[#rows + 1] = VCM.claimProjection(id, rec)
            end
        end
        s = { token = args.token, rows = rows, created = now, touched = now,
            pages = math.max(1, math.ceil(#rows / CLAIM_SYNC_PAGE)), lastPage = 0 }
        syncSessions[name] = s
        writeLog("VCM", "CLAIM_SYNC_START player=" .. name .. " records=" .. tostring(#rows))
    end
    if args.page > s.pages or args.page < s.lastPage or args.page > s.lastPage + 1 then return end
    if args.page == s.lastPage and now >= s.touched and now - s.touched < 1 then return end
    s.lastPage = args.page
    s.touched = now
    local rows = {}
    local first = (args.page - 1) * CLAIM_SYNC_PAGE + 1
    for i = first, math.min(first + CLAIM_SYNC_PAGE - 1, #s.rows) do
        rows[#rows + 1] = s.rows[i]
    end
    sendServerCommand(player, "VCM", "claimSyncPage", {
        token = s.token, page = args.page, pages = s.pages, total = #s.rows, rows = rows
    })
end
function VCM.finishClaimSync(player, args)
    if not player or type(args) ~= "table" then return end
    local name = player:getUsername()
    local s = syncSessions[name]
    if s and s.rows and s.token == args.token and s.lastPage == s.pages then
        writeLog("VCM", "CLAIM_SYNC_DONE player=" .. name .. " records=" .. tostring(#s.rows))
        s.rows = nil
        s.touched = getTimestamp()
    end
end

local CLAIM_MAX_DISTANCE = 5
local STATE_REFRESH_MAX_DISTANCE = 20
local pendingWear = {}
local lastWearSample = {}
local drivingByOwner = {}

local function rejectClaim(playerObj, requestedVehicleID, reason, vehicleObj)
	local username = playerObj and playerObj:getUsername() or "unknown"
	local vehicleName = "unknown"
	local vehicleLocation = "unknown"

	if vehicleObj then
		if vehicleObj:getScript() then
			vehicleName = vehicleObj:getScript():getFullName()
		end
		vehicleLocation = tostring(math.floor(vehicleObj:getX())) .. "," .. tostring(math.floor(vehicleObj:getY()))
	end

	writeLog("VCM", "[" .. getTimestamp() .. "] Warning: Claim rejected reason=" .. tostring(reason)
		.. " player=[" .. tostring(username) .. "] requestedVehicleID=[" .. tostring(requestedVehicleID)
		.. "] vehicle=[" .. tostring(vehicleName) .. "] location=[" .. vehicleLocation .. "]")

	if playerObj then
		sendServerCommand(playerObj, "VCM", "forcesyncClientGlobalModData", {})
	end

	return false
end

local function isPlayerNearVehicle(playerObj, vehicleObj, maxDistance)
	maxDistance = maxDistance or CLAIM_MAX_DISTANCE
	local deltaX = playerObj:getX() - vehicleObj:getX()
	local deltaY = playerObj:getY() - vehicleObj:getY()
	local deltaZ = math.abs(playerObj:getZ() - vehicleObj:getZ())
	return deltaZ <= 0.5 and ((deltaX * deltaX) + (deltaY * deltaY)) <= (maxDistance * maxDistance)
end

-- The client supplies only the currently loaded runtime vehicle ID. The player
-- identity and vehicle object are resolved and validated again by the server.
function VCM.claimVehicle(playerObj, args)
	if not playerObj then
		return rejectClaim(nil, nil, "missing-player", nil)
	end

	local requestedValue = type(args) == "table" and args.vehicle or nil
	if type(args) ~= "table" or type(args.vehicle) ~= "number" then
		return rejectClaim(playerObj, requestedValue, "invalid-request", nil)
	end

	local requestedVehicleID = args.vehicle
	local vehicleObj = getVehicleById(requestedVehicleID)
	if not vehicleObj then
		return rejectClaim(playerObj, requestedVehicleID, "vehicle-not-found", nil)
	end

	if vehicleObj:getId() ~= requestedVehicleID then
		return rejectClaim(playerObj, requestedVehicleID, "vehicle-id-mismatch", vehicleObj)
	end

	if vehicleObj:isRemovedFromWorld() then
		return rejectClaim(playerObj, requestedVehicleID, "vehicle-removed", vehicleObj)
	end

	if not VCM.dbByVehicleID then
		return rejectClaim(playerObj, requestedVehicleID, "database-not-ready", vehicleObj)
	end

	if not VCMStorage.Play.canInteract(vehicleObj) or VCM.isVehicleClaimForbidden(vehicleObj) then
		return rejectClaim(playerObj, requestedVehicleID, "forbidden-vehicle", vehicleObj)
	end

	if vehicleObj:getVehicleTowedBy() ~= nil or vehicleObj:getVehicleTowing() ~= nil then
		return rejectClaim(playerObj, requestedVehicleID, "vehicle-towing-or-towed", vehicleObj)
	end

	if not isPlayerNearVehicle(playerObj, vehicleObj) then
		return rejectClaim(playerObj, requestedVehicleID, "player-too-far", vehicleObj)
	end

	if not VCM.checkMaxClaim(playerObj) then
		return rejectClaim(playerObj, requestedVehicleID, "claim-limit-reached", vehicleObj)
	end

	local vehicleID = vehicleObj:getModData().VCMVehicleID
	if vehicleID and VCM.dbByVehicleID[vehicleID] then
		return rejectClaim(playerObj, requestedVehicleID, "already-claimed", vehicleObj)
	end

	vehicleID = VCM.getVehicleID(vehicleObj, true)
	if type(vehicleID) ~= "number" then
		return rejectClaim(playerObj, requestedVehicleID, "persistent-id-unavailable", vehicleObj)
	end

	-- Repeat the ownership check at the mutation boundary for simultaneous requests.
	if VCM.dbByVehicleID[vehicleID] then
		return rejectClaim(playerObj, requestedVehicleID, "already-claimed", vehicleObj)
	end

	local timestamp = getTimestamp()
	local username = playerObj:getUsername()
	local vehicleRecord = {
		OwnerPlayerID = username,
		ClaimDateTime = timestamp,
		CarModel = vehicleObj:getScript():getFullName(),
		LastLocationX = math.floor(vehicleObj:getX()),
		LastLocationY = math.floor(vehicleObj:getY()),
		LastLocationZ = math.floor(vehicleObj:getZ()),
		LastLocationUpdateDateTime = timestamp
	}
	VCM.initializeClaimActivity(vehicleID, vehicleRecord)
    local persisted, why = VCMStorage.Play.createClaim(vehicleObj, vehicleID, vehicleRecord)
    if not persisted then
        VCM.forgetExpiryClaim(vehicleID, username)
        return rejectClaim(playerObj, vehicleID, why or "snapshot-write-failed", vehicleObj)
    end
	VCM.dbByVehicleID[vehicleID] = vehicleRecord
	ModData.add("VCMByVehicleID", VCM.dbByVehicleID)

	sendServerCommand("VCM", "updateClientClaimVehicle", VCM.claimProjection(vehicleID, vehicleRecord))

	return true
end

-- vehicleID is record ID
function VCM.unclaimVehicle(playerObj, vehicleID, alreadyRetired)
    local rec = VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID]
    if not alreadyRetired and rec and (rec.PendingScrapConfirmed or rec.MutationPending
        or (VCMStorage and VCMStorage.Play and VCMStorage.Play.isMutationPending(vehicleID))) then
        if playerObj then sendServerCommand(playerObj, "VCM", "storageResult",
            { mode = "pack", ok = false, why = "UNCERTAIN" }) end
        return false
    end
    if not alreadyRetired and rec and (rec.StorageState == "PACKED" or VCMStorage.Play.hasPackedSnapshot(vehicleID)) then
        if playerObj then sendServerCommand(playerObj, "VCM", "storageResult",
            { mode = "pack", ok = false, why = "UNCLAIM_WHILE_PACKED" }) end
        return false
    end
	-- Keep the authority check at the mutation boundary as well as at command entry.
	-- A nil player is reserved for trusted server-side expiry/deletion cleanup.
	if playerObj and not alreadyRetired and not VCM.canUnclaimVehicle(playerObj, vehicleID) then
		sendServerCommand(playerObj, "VCM", "forcesyncClientGlobalModData", {})
		return false
	end

	if VCM.dbByVehicleID[vehicleID] then
        if not alreadyRetired and not VCMStorage.Play.retire(vehicleID, false) then return false end
		local ownerPlayerID = VCM.dbByVehicleID[vehicleID].OwnerPlayerID
		VCM.forgetExpiryClaim(vehicleID, ownerPlayerID)
        pendingWear[vehicleID], lastWearSample[vehicleID] = nil, nil
		VCM.dbByVehicleID[vehicleID] = nil
		ModData.add("VCMByVehicleID", VCM.dbByVehicleID)
		local payload = {
			VehicleID = vehicleID,
			OwnerPlayerID = ownerPlayerID
		}
		sendServerCommand("VCM", "updateClientUnclaimVehicle", payload)
		writeLog("VCM", "[" .. getTimestamp() .. "] Claim released vehicleID=" .. tostring(vehicleID)
			.. " owner=" .. tostring(ownerPlayerID))
		return true
	else
		if playerObj ~= nil then
			sendServerCommand(playerObj, "VCM", "forcesyncClientGlobalModData", {})
		end
	end

	return false
end

-- Reconcile one nearby vehicle without retransmitting every claim on the server.
-- The client supplies only a runtime ID; ownership is read from server state.
function VCM.requestVehicleClaimState(playerObj, args)
	local runtimeID = type(args) == "table" and args.vehicle or nil
	if not playerObj or type(runtimeID) ~= "number" then return false end
	local vehicleObj = getVehicleById(runtimeID)
	if not vehicleObj or vehicleObj:isRemovedFromWorld() or vehicleObj:getId() ~= runtimeID
		or not isPlayerNearVehicle(playerObj, vehicleObj) then return false end

	local vehicleID = vehicleObj:getModData().VCMVehicleID
	if type(vehicleID) ~= "number" then return false end
	local record = VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID]
	if not record or record.PendingScrapConfirmed then
		sendServerCommand(playerObj, "VCM", "updateClientUnclaimVehicle", { VehicleID = vehicleID })
	else
		local payload = VCM.claimProjection(vehicleID, record)
		sendServerCommand(playerObj, "VCM", "updateClientClaimVehicle", payload)
	end
	return true
end

local function rejectPermissionUpdate(playerObj, vehicleID, reason)
	local username = playerObj and playerObj:getUsername() or "unknown"
	writeLog("VCM", "[" .. getTimestamp() .. "] Warning: Permission update rejected reason="
		.. tostring(reason) .. " player=[" .. tostring(username) .. "] vehicleID=[" .. tostring(vehicleID) .. "]")
	if playerObj then
		sendServerCommand(playerObj, "VCM", "forcesyncClientGlobalModData", {})
	end
	return false
end

function VCM.updateSpecifyVehicleUserPermission(playerObj, arg)
	local requestedVehicleID = type(arg) == "table" and arg.VehicleID or nil
	if not playerObj or type(arg) ~= "table" or type(arg.VehicleID) ~= "number" then
		return rejectPermissionUpdate(playerObj, requestedVehicleID, "invalid-request")
	end

	local vehicleID = arg.VehicleID
	if not VCM.dbByVehicleID or not VCM.dbByVehicleID[vehicleID] then
		return rejectPermissionUpdate(playerObj, vehicleID, "vehicle-record-not-found")
	end

	-- Repeat ownership-management validation at the mutation boundary.  Shared
	-- faction/safehouse use never grants permission-management rights.
	if not VCM.canManageVehiclePermissions(playerObj, vehicleID) then
		return rejectPermissionUpdate(playerObj, vehicleID, "not-owner-or-admin")
	end

	local sanitized = { VehicleID = vehicleID }
	local fieldCount = 0
	for k, v in pairs(arg) do
		if k ~= "VehicleID" then
			if not VCM.isVehiclePermissionField(k) or type(v) ~= "boolean" then
				return rejectPermissionUpdate(playerObj, vehicleID, "invalid-permission-field")
			end
			sanitized[k] = v
			fieldCount = fieldCount + 1
		end
	end

	if fieldCount == 0 then
		return rejectPermissionUpdate(playerObj, vehicleID, "empty-permission-update")
	end

	local updated = VCMStorage.Json.copy(VCM.dbByVehicleID[vehicleID])
    for k, v in pairs(sanitized) do
        if k ~= "VehicleID" then updated[k] = v and true or nil end
    end
    if not VCMStorage.Play.persistClaim(vehicleID, updated) then
        return rejectPermissionUpdate(playerObj, vehicleID, "archive-write-failed")
    end
    VCM.dbByVehicleID[vehicleID] = updated

	ModData.add("VCMByVehicleID", VCM.dbByVehicleID)
	sendServerCommand("VCM", "updateClientSpecifyVehicleUserPermission", sanitized)
	return true
end

-- Refresh one loaded claimed vehicle using the authoritative server object.
function VCM.markVehicleWear(vehicleObj)
    local id = vehicleObj and vehicleObj:getModData().VCMVehicleID
    if id and VCM.dbByVehicleID and VCM.dbByVehicleID[id] then pendingWear[id] = true end
end

-- The server samples the actual vehicle, including any part changed by a completed action.
function VCM.refreshVehicleState(vehicleObj, includeStatus, changedPart)
	if not vehicleObj or vehicleObj:isRemovedFromWorld() then return false end
	local vehicleID = vehicleObj:getModData().VCMVehicleID
	if type(vehicleID) ~= "number" or not VCM.dbByVehicleID or not VCM.dbByVehicleID[vehicleID] then
		return false
	end

    if includeStatus then
        pendingWear[vehicleID] = nil
        lastWearSample[vehicleID] = getTimestamp()
    end
    if VCMStorage and VCMStorage.Play then
        return VCMStorage.Play.refresh(vehicleObj, includeStatus, changedPart)
    end
    local snapshot = VCM.getVehicleStateSnapshot(vehicleObj, vehicleID, includeStatus, changedPart)
	if not snapshot then return false end
	if not VCM.updateVehicleState(snapshot) then return false end
	sendServerCommand("VCM", "updateClientVehicleState", snapshot)
	return true
end

-- Sample the last driven vehicle once when the existing roster poll sees
-- the driver leave it. The client keeps its original position update protocol.
local function trackDriving(owner, vehicle, trailer)
    local previous = drivingByOwner[owner]
    if previous then
        if previous.vehicle ~= vehicle then VCM.refreshVehicleState(previous.vehicle, true) end
        if previous.trailer and previous.trailer ~= trailer then
            VCM.refreshVehicleState(previous.trailer, true)
        end
    end
    if vehicle then
        if not previous then
            drivingByOwner[owner] = { vehicle = vehicle, trailer = trailer }
        else
            previous.vehicle, previous.trailer = vehicle, trailer
        end
    else
        drivingByOwner[owner] = nil
    end
end

function VCM.flushParkedVehicleStates(onlinePlayers)
    for owner, recorded in pairs(drivingByOwner) do
        local player = onlinePlayers[owner]
        local vehicle = player and player:getVehicle()
        if vehicle == recorded.vehicle and player:isDriving() then
            trackDriving(owner, vehicle, vehicle:getVehicleTowing())
        else
            trackDriving(owner, nil, nil)
        end
    end
end

function VCM.updateServerVehicleState(playerObj, args)
	local runtimeVehicleID = type(args) == "table" and args.vehicle or nil
	if not playerObj or type(runtimeVehicleID) ~= "number" then return false end

	local vehicleObj = getVehicleById(runtimeVehicleID)
	if not vehicleObj or vehicleObj:isRemovedFromWorld() or vehicleObj:getId() ~= runtimeVehicleID then
		return false
	end
	if not isPlayerNearVehicle(playerObj, vehicleObj, STATE_REFRESH_MAX_DISTANCE) then
		return false
	end

    local id = vehicleObj:getModData().VCMVehicleID
    local now = getTimestamp()
    local last = lastWearSample[id]
    local active = playerObj:getVehicle()
    local driving = active and playerObj:isDriving()
    if driving then
        local trailer = active:getVehicleTowing()
        if active ~= vehicleObj and trailer ~= vehicleObj then return false end
        trackDriving(playerObj:getUsername(), active, trailer)
    elseif active and active ~= vehicleObj then
        return false
    end
    local includeStatus = not driving or (pendingWear[id] == true
        and (not last or now - last >= VCM.getSetting("VehicleCoordinateUpdateThrottle")))
    return VCM.refreshVehicleState(vehicleObj, includeStatus)
end

-- The vanilla mechanics admin UI sends its permanent-removal request through
-- the built-in vehicle command module. Its client wrapper sends this cleanup
-- command first so the persistent claim is removed before the vehicle object.
function VCM.prepareAdminVehicleRemoval(playerObj, args)
	local runtimeVehicleID = type(args) == "table" and args.vehicle or nil
	if not playerObj or type(runtimeVehicleID) ~= "number"
		or not VCM.isFullAdmin(playerObj) then
		return false
	end

	local vehicleObj = getVehicleById(runtimeVehicleID)
	if not vehicleObj or vehicleObj:isRemovedFromWorld() or vehicleObj:getId() ~= runtimeVehicleID then
		return false
	end

	local vehicleID = vehicleObj:getModData().VCMVehicleID
	if type(vehicleID) ~= "number" or not VCM.dbByVehicleID or not VCM.dbByVehicleID[vehicleID] then
		return true
	end

	if not VCMStorage.Play.retire(vehicleID, true) then return false end
    return VCM.unclaimVehicle(playerObj, vehicleID, true)
end

-- Purchases are stored separately from the ownership index. No quota data is
-- taken from clients or sent in global moddata; only the owner's snapshot is sent.
local purchaseLocks = {}

local function positiveInteger(value, default, maximum)
    if value == nil then value = default end
    value = tonumber(value)
    if value and value > 0 and value == math.floor(value) and value <= maximum then return value end
end

-- Caps are TOTAL capacity (base + purchased), never a rewrite of old extras.
local function purchaseOffer(playerObj)
    local settings = VCM.getSettings()
    local total = VCM.getBaseClaimLimit() + VCM.getExtraClaimLimit(playerObj:getUsername())
    local firstCap = positiveInteger(settings.ClaimSlotMaxTotal, 5, 999)
    local secondCap = positiveInteger(settings.ClaimSlotSecondMaxTotal, 10, 999)
    local offer = { configured = settings.AllowBuyClaimSlots == true,
        total = total, firstCap = firstCap, secondCap = secondCap }
    if not firstCap then return offer end
    if total < firstCap then
        offer.currency = "coins"
        offer.price = positiveInteger(settings.ClaimSlotPrice, 500, 1000000)
        offer.cap = firstCap
    elseif settings.AllowBuySecondClaimSlots ~= false then
        if not secondCap then return offer end
        if total >= secondCap then offer.limitReached = true return offer end
        offer.currency = settings.ClaimSlotSecondCurrency or "mewCoins"
        -- Only the documented market API is supported. Never execute sandbox text.
        if offer.currency ~= "mewCoins" then offer.currency = nil return offer end
        offer.price = positiveInteger(settings.ClaimSlotSecondPrice, 500, 1000000)
        offer.cap = secondCap
    else
        offer.limitReached = true
    end
    return offer
end

local function marketAPI(currency)
    local api = YeseMarketServer
    if type(api) ~= "table" or type(api.PlayerKey) ~= "function"
        or type(api.PersistBucket) ~= "function" then return nil end
    if currency == "coins" and type(api.GetCoins) == "function" and type(api.Pay) == "function" and type(api.AddCoins) == "function" then return api end
    if currency == "mewCoins" and type(api.GetMewCoins) == "function"
        and type(api.AddMewCoins) == "function" then return api end
end

local function readBalance(api, playerObj, currency)
    if currency == "mewCoins" then return tonumber(api.GetMewCoins(playerObj)) end
    return tonumber(api.GetCoins(playerObj))
end

local function changeBalance(api, playerObj, currency, amount, reason)
    if currency == "mewCoins" then
        return api.AddMewCoins(playerObj, amount, reason, "VehicleClaimManager")
    end
    if amount < 0 then return api.Pay(playerObj, -amount) end
    local _, ok, err, status = api.AddCoins(playerObj, amount)
    return ok, err, status
end

function VCM.sendQuota(playerObj, outcome, replyID)
    if not playerObj then return end
    local name = playerObj:getUsername()
    local offer = purchaseOffer(playerObj)
    local api = marketAPI(offer.currency)
    local balance = nil
    if api then
        local ok, value = pcall(readBalance, api, playerObj, offer.currency)
        if ok then balance = value end
    end
    local entry = VCM.dbQuota and VCM.dbQuota[name]
    local unlimited = VCM.hasVehicleDrivingBypass(playerObj)
    sendServerCommand(playerObj, "VCM", "claimQuota", {
        username = name, extra = VCM.getExtraClaimLimit(name),
        base = VCM.getBaseClaimLimit(), owned = VCM.getOwnClaimCount(name),
        unlimited = unlimited, configured = offer.configured,
        marketReady = api ~= nil,
        enabled = offer.configured and offer.price ~= nil and api ~= nil
            and not unlimited and not (entry and entry.suspended),
        price = offer.price, currency = offer.currency, balance = balance,
        cap = offer.cap, firstCap = offer.firstCap, secondCap = offer.secondCap,
        limitReached = offer.limitReached == true,
        requestID = replyID, outcome = outcome
    })
end

function VCM.buyClaimSlot(playerObj, args)
    if not playerObj or not VCM.dbQuota then return end
    local name = playerObj:getUsername()
    local id = type(args) == "table" and args.requestID or nil
    if type(id) ~= "string" or #id < 4 or #id > 80 or not id:match("^[%w_%-]+$") then
        VCM.sendQuota(playerObj, "failed", nil) return
    end
    local existing = VCM.dbQuota[name]
    local entry = existing or { extra = 0, requests = {} }
    entry.requests = type(entry.requests) == "table" and entry.requests or {}
    -- Legacy boolean receipts remain valid after upgrading.
    if entry.requests[id] or entry.lastRequest == id then VCM.sendQuota(playerObj, "duplicate", id) return end
    if purchaseLocks[name] or entry.suspended then VCM.sendQuota(playerObj, "failed", id) return end
    purchaseLocks[name] = true
    local outcome, api, before, charged, price, currency = "failed", nil, nil, false, nil, nil
    local function refund(amount, reason)
        local success, err, status = changeBalance(api, playerObj, currency, amount, reason .. " request=" .. id)
        if success ~= true or (currency == "coins" and status ~= "ok")
            or (currency ~= "coins" and readBalance(api, playerObj, currency) ~= before) then error("refund-balance-mismatch") end
    end
    local function suspend(reason)
        entry.suspended = true
        VCM.dbQuota[name] = entry
        pcall(VCM.persistClaimQuota)
        writeLog("VCM", "CRITICAL: purchase requires manual reconciliation player=" .. name
            .. " request=" .. id .. " currency=" .. tostring(currency) .. " error=" .. tostring(reason))
    end
    local ok, err = pcall(function()
        if VCM.hasVehicleDrivingBypass(playerObj) then return end
        local offer = purchaseOffer(playerObj)
        if offer.limitReached then outcome = "limit" return end
        if not offer.configured or not offer.price then return end
        price, currency = offer.price, offer.currency
        -- A stale Winter Coin button must never silently debit Mew Coins.
        if args.currency ~= currency or args.price ~= price then outcome = "changed" return end
        api = marketAPI(currency)
        if not api then return end
        local accountKey = api.PlayerKey(playerObj)
        if type(accountKey) ~= "string" or accountKey == "" then return end
        before = readBalance(api, playerObj, currency)
        if not before or before < price then outcome = "nomoney" return end
        api.PersistBucket(accountKey)
        local paid, result, paymentErr, status = pcall(changeBalance, api, playerObj, currency, -price, "Vehicle slot purchase request=" .. id)
        if currency == "coins" then
            if not (paid and result == true and status == "ok") then
                if not (paid and result == false and status == "failed") then suspend("unknown payment: " .. tostring(paymentErr or result)) end
                return
            end
        else
        local readOK, after = pcall(readBalance, api, playerObj, currency)
        local debit = readOK and after and before - after or nil
        if not paid or result ~= true or debit ~= price then
            local reverse = debit and math.max(0, debit) or (paid and result == true and price or 0)
            if reverse > 0 then
                local restored, restoreErr = pcall(refund, reverse, "Vehicle slot payment reversal")
                if not restored then suspend(restoreErr) end
            elseif not readOK then
                -- The payment outcome is unknown. Stop retries for reconciliation.
                suspend("balance unreadable after payment")
            end
            return
        end
        end
        charged = true
        local oldExtra, oldRequest = entry.extra, entry.lastRequest
        entry.extra = math.max(0, math.floor(tonumber(oldExtra) or 0)) + 1
        entry.requests[id] = { currency = currency, price = price, timestamp = getTimestamp(),
            base = VCM.getBaseClaimLimit(), extra = entry.extra }
        entry.lastRequest = id
        VCM.dbQuota[name] = entry
        local stored, storeErr = pcall(VCM.persistClaimQuota)
        if not stored then
            entry.extra, entry.requests[id], entry.lastRequest = oldExtra, nil, oldRequest
            VCM.dbQuota[name] = existing
            error(storeErr)
        end
        charged = false -- account and quota changes share this server event/save
        outcome = "success"
    end)
    if charged then
        local refunded, refundErr = pcall(refund, price, "Vehicle slot quota write refund")
        if not refunded then suspend(refundErr) end
    end
    purchaseLocks[name] = nil
    if not ok then
        writeLog("VCM", "Purchase failed player=" .. name .. " request=" .. id .. " error=" .. tostring(err))
    elseif outcome == "success" then
        writeLog("VCM", "Purchased claim slot player=" .. name .. " request=" .. id
            .. " currency=" .. currency .. " price=" .. tostring(price) .. " extra=" .. tostring(entry.extra))
    end
    VCM.sendQuota(playerObj, outcome, id)
end

VCM.onClientCommand = function(moduleName, command, playerObj, arg)
    if moduleName == "VCM" and command == "requestClaimSyncPage" then
        return VCM.requestClaimSyncPage(playerObj, arg)
    elseif moduleName == "VCM" and command == "finishClaimSync" then
        return VCM.finishClaimSync(playerObj, arg)
    end
    if moduleName == "VCM" then VCM.refreshClaimExpiryForPlayer(playerObj) end
	if moduleName == "VCM" and command == "requestQuota" then
        VCM.sendQuota(playerObj)
    elseif moduleName == "VCM" and command == "storageIntent" then
        VCMStorage.Play.intent(playerObj, arg)
    elseif moduleName == "VCM" and command == "storageSummon" then
        VCMStorage.Play.summon(playerObj, arg)
    elseif moduleName == "VCM" and command == "storageForceRestore" then
        VCMStorage.Play.forceRestore(playerObj, arg)
    elseif moduleName == "VCM" and command == "storageAdoptLegacy" then
        VCMStorage.Play.adoptLegacy(playerObj, arg)
    elseif moduleName == "VCM" and command == "storageResolveMutation" then
        VCMStorage.Play.resolveMutation(playerObj, arg)
    elseif moduleName == "VCM" and command == "storageAdminMarkScrapped" then
        VCMStorage.Play.adminMarkScrapped(playerObj, arg)
    elseif moduleName == "VCM" and command == "storageListPendingMutations" then
        local rows = VCMStorage.Play.listPendingMutations(playerObj)
        if rows and playerObj then
            sendServerCommand(playerObj, "VCM", "pendingMutations", { records = rows })
        end
    elseif moduleName == "VCM" and command == "buyClaimSlot" then
        VCM.buyClaimSlot(playerObj, arg)
    elseif moduleName == "VCM" and command == "claimVehicle" then
		VCM.claimVehicle(playerObj, arg)
	elseif moduleName == "VCM" and command == "unclaimVehicle" then
		local vehicleID = type(arg) == "table" and arg.VehicleID or nil
		if not VCM.canUnclaimVehicle(playerObj, vehicleID) then
			local record = vehicleID and VCM.dbByVehicleID[vehicleID] or nil
			local vehicleName = record and record.CarModel or "unknown"
			local vehicleLocation = record and (tostring(record.LastLocationX) .. "," .. tostring(record.LastLocationY)) or "unknown"
			writeLog("VCM", "[" .. getTimestamp() .. "] Warning: Attempting to unclaim without ownership-management permission [" .. playerObj:getUsername() .. "] [" .. vehicleName .. "] [" .. vehicleLocation .. "]")
			sendServerCommand(playerObj, "VCM", "forcesyncClientGlobalModData", {})
			return
		end
		VCM.unclaimVehicle(playerObj, vehicleID)
	elseif moduleName == "VCM" and command == "requestVehicleClaimState" then
		VCM.requestVehicleClaimState(playerObj, arg)
	elseif moduleName == "VCM" and command == "updateSpecifyVehicleUserPermission" then
		VCM.updateSpecifyVehicleUserPermission(playerObj, arg)
	elseif moduleName == "VCM" and command == "updateServerVehicleState" then
		VCM.updateServerVehicleState(playerObj, arg)
	elseif moduleName == "VCM" and command == "prepareAdminVehicleRemoval" then
		VCM.prepareAdminVehicleRemoval(playerObj, arg)
	end
end

function VCM.OnServerInitGlobalModData(isNewGame)
    syncSessions = {}
	-- Set global variable as this is frequently accessed
	VCM.dbByVehicleID = ModData.getOrCreate("VCMByVehicleID")
    if VCMStorage and VCMStorage.Play then VCMStorage.Play.initialize() end

    VCM.loadClaimQuota()
    VCM.initClaimExpiry()

end

Events.OnInitGlobalModData.Add(VCM.OnServerInitGlobalModData)
Events.OnClientCommand.Add(VCM.onClientCommand)
