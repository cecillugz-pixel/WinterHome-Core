-- Server-owned real-world inactivity expiry. No client timestamp is accepted.
if isClient() and not isServer() then return end
require "VCMShared"

local CHECK_SECONDS = 60
local BATCH_SIZE = 50
local onlineOwners = {}
local ownerIndex = {}
local lastPoll, lastCheck = nil, nil

local function retentionDays()
    local value = tonumber(VCM.getSetting("ClaimRetentionDays")) or 14
    if value ~= value or value < 0 or value > 3650 then return 0 end
    return math.floor(value)
end

local function broadcastUpdates(updates, initializing)
    if #updates == 0 then return end
    ModData.add("VCMByVehicleID", VCM.dbByVehicleID)
    if not isServer() or initializing then return end
    for first = 1, #updates, BATCH_SIZE do
        local batch = {}
        for i = first, math.min(first + BATCH_SIZE - 1, #updates) do
            batch[#batch + 1] = updates[i]
        end
        sendServerCommand("VCM", "updateClientClaimExpiry", { records = batch })
    end
end

local function setExpiry(id, record, seen, deadline, updates)
    local play = VCMStorage and VCMStorage.Play
    if play and VCM.dbByVehicleID[id] == record then
        local changed = VCMStorage.Json.copy(record)
        changed.LastOwnerSeenAt, changed.ClaimExpiresAt = seen, deadline
        if not play.persistClaim(id, changed) then
            writeLog("VCM", "Archive expiry write failed vehicleID=" .. tostring(id))
            return false
        end
    end
    record.LastOwnerSeenAt, record.ClaimExpiresAt = seen, deadline
    if updates then updates[#updates + 1] = { VehicleID = id, ClaimExpiresAt = deadline } end
    return true
end
local function setActivity(id, record, now, days, updates)
    return setExpiry(id, record, now, days > 0 and now + days * 86400 or 0, updates)
end

function VCM.indexExpiryClaim(vehicleID, owner)
    if type(owner) ~= "string" then return end
    ownerIndex[owner] = ownerIndex[owner] or {}
    ownerIndex[owner][vehicleID] = true
end

function VCM.forgetExpiryClaim(vehicleID, owner)
    local ids = ownerIndex[owner]
    if ids then
        ids[vehicleID] = nil
        -- Kahlua does not expose the global next function on the target build.
        -- pairs is supported, including for this private Lua table.
        local empty = true
        for _ in pairs(ids) do empty = false break end
        if empty then ownerIndex[owner] = nil end
    end
end

-- On first enable, grant all legacy/current claims a full interval. Restarting
-- while enabled preserves their saved timestamps. Changing a positive duration
-- recalculates deadlines from activity; disabling does not remove any claims.
local function syncPolicy(now, initializing)
    if not VCM.dbByVehicleID or not VCM.dbClaimExpiry then return 0 end
    local days = retentionDays()
    if VCM.dbClaimExpiry.days == days then return days end
    local firstEnable = days > 0 and (tonumber(VCM.dbClaimExpiry.days) or 0) <= 0
    local updates = {}
    for id, record in pairs(VCM.dbByVehicleID) do
        if firstEnable or type(record.LastOwnerSeenAt) ~= "number" then
            setActivity(id, record, now, days, updates)
        else
            setExpiry(id, record, record.LastOwnerSeenAt,
                days > 0 and record.LastOwnerSeenAt + days * 86400 or 0, updates)
        end
    end
    VCM.dbClaimExpiry.days = days
    ModData.add("VCMClaimExpiry", VCM.dbClaimExpiry)
    broadcastUpdates(updates, initializing)
    lastCheck = nil
    return days
end

function VCM.initClaimExpiry()
    VCM.dbClaimExpiry = ModData.getOrCreate("VCMClaimExpiry")
    onlineOwners, ownerIndex = {}, {}
    lastPoll, lastCheck = nil, nil
    for id, record in pairs(VCM.dbByVehicleID) do
        VCM.indexExpiryClaim(id, record.OwnerPlayerID)
    end
    -- Global moddata initializes before the dedicated server networking is
    -- ready. Persist deadlines here; joining clients fetch the full records.
    syncPolicy(getTimestamp(), true)
end

function VCM.initializeClaimActivity(vehicleID, record)
    local days = syncPolicy(getTimestamp())
    setActivity(vehicleID, record, getTimestamp(), days)
    VCM.indexExpiryClaim(vehicleID, record.OwnerPlayerID)
end

local function releaseExpired(vehicleID, record, now)
    -- A stored vehicle, pending-reconciliation record, or confirmed pending scrap
    -- must never be downgraded to RELEASED by inactivity expiry.
    if not record or record.StorageState == "PACKED"
        or record.PendingScrapConfirmed or record.MutationPending
        or (VCMStorage and VCMStorage.Play and VCMStorage.Play.isMutationPending(vehicleID)) then return end
    writeLog("VCM", "[" .. tostring(now) .. "] Claim expired vehicleID=" .. tostring(vehicleID)
        .. " owner=" .. tostring(record.OwnerPlayerID) .. " deadline=" .. tostring(record.ClaimExpiresAt))
    -- Clears the whole claim, including sharing and public permission fields,
    -- and uses the existing broadcast; never removes the physical vehicle.
    VCM.unclaimVehicle(nil, vehicleID)
end

local function renewOwner(owner, now, days, wasOnline)
    local ids = ownerIndex[owner]
    if not ids then return end
    local updates, expired = {}, {}
    for id in pairs(ids) do
        local record = VCM.dbByVehicleID[id]
        if record then
            local deadline = record.ClaimExpiresAt
            if not wasOnline and type(deadline) == "number" and deadline > 0 and deadline <= now
                and record.StorageState ~= "PACKED"
                and not (VCMStorage and VCMStorage.Play and VCMStorage.Play.hasPackedSnapshot(id)) then
                expired[#expired + 1] = id
            else
                setActivity(id, record, now, days, updates)
            end
        end
    end
    -- Collect first; unclaim modifies the owner index.
    for _, id in ipairs(expired) do releaseExpired(id, VCM.dbByVehicleID[id], now) end
    broadcastUpdates(updates)
end

-- Authenticated commands provide immediate login renewal before quota replies.
-- A returning owner cannot revive claims whose saved deadline already passed.
function VCM.refreshClaimExpiryForPlayer(player)
    if not player or not VCM.dbClaimExpiry then return end
    local now = getTimestamp()
    local days = syncPolicy(now)
    if days <= 0 then return end
    local owner = player:getUsername()
    if not onlineOwners[owner] then renewOwner(owner, now, days, false) end
    onlineOwners[owner] = true
end

function VCM.claimExpiryTick()
    if not VCM.dbByVehicleID or not VCM.dbClaimExpiry then return end
    local now = getTimestamp()
    if now == lastPoll then return end
    lastPoll = now
    local days = syncPolicy(now)
    local current = {}
    if isServer() then
        local players = getOnlinePlayers()
        if not players then return end -- Never expire based on an unavailable roster.
        for i = 0, players:size() - 1 do
            local player = players:get(i)
            if player then current[player:getUsername()] = player end
        end
    else
        local player = getPlayer()
        if player then current[player:getUsername()] = player end
    end

    if VCM.flushParkedVehicleStates then VCM.flushParkedVehicleStates(current) end
    if days <= 0 then
        onlineOwners = {}
        return
    end

    for owner in pairs(current) do
        if not onlineOwners[owner] then renewOwner(owner, now, days, false) end
    end
    for owner in pairs(onlineOwners) do
        if not current[owner] then
            -- Capture departure to start a full offline interval, within one poll.
            renewOwner(owner, now, days, true)
        end
    end
    onlineOwners = current

    if lastCheck and now >= lastCheck and now - lastCheck < CHECK_SECONDS then return end
    lastCheck = now
    local expired, updates = {}, {}
    for id, record in pairs(VCM.dbByVehicleID) do
        if type(record.ClaimExpiresAt) ~= "number" or type(record.LastOwnerSeenAt) ~= "number" then
            setActivity(id, record, now, days, updates)
        elseif not current[record.OwnerPlayerID] and record.ClaimExpiresAt > 0 and record.ClaimExpiresAt <= now then
            expired[#expired + 1] = id
        end
    end
    for _, id in ipairs(expired) do releaseExpired(id, VCM.dbByVehicleID[id], now) end
    broadcastUpdates(updates)
end

local okRt, rt = pcall(require, "Core/WH_Runtime")
if okRt and type(rt) == "table" and type(rt.registerTask) == "function" then
    if type(rt.onStartupRetry) == "function" then
        rt.onStartupRetry(function() return rt.registerTask("vcm_claim_expiry", 1000, VCM.claimExpiryTick) end)
    else
        rt.registerTask("vcm_claim_expiry", 1000, VCM.claimExpiryTick)
    end
else
    Events.OnTick.Add(VCM.claimExpiryTick)
end
