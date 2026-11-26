-- Run from repository root: lua tests/modules/vehicles/ui_verification/claim_sync.lua
local root = 'src/modules/vehicles/'
local now, clientSide = 1000, false
local player = { getUsername = function() return 'owner' end, isDriving = function() return false end }
function isClient() return clientSide end
function isServer() return not clientSide end
function getPlayer() return player end
function getTimestamp() return now end
function ZombRand() return 42 end
function writeLog() end
local event = { Add = function() end, Remove = function() end }
Events = { OnTick = event, OnInitGlobalModData = event, OnClientCommand = event,
    OnServerCommand = event, OnReceiveGlobalModData = event, OnEnterVehicle = event }
ModData = { request = function() error('oversized legacy request') end,
    add = function() error('sync must not persist') end }
for _, name in ipairs({'VCMQuotaPersistence','VCMClaimExpiry','VCMStorage/Controller','VCMStorage/Effects'}) do
    package.loaded[name] = true
end
local requests, replies = {}, {}
function sendClientCommand(_, module, command, payload)
    assert(module == 'VCM')
    if command ~= 'requestQuota' then requests[#requests+1] = {command, payload} end
end
function sendServerCommand(_, module, command, payload)
    assert(module == 'VCM')
    if command == 'claimSyncPage' then
        assert(#payload.rows <= 24)
        for _, row in ipairs(payload.rows) do
            assert(row.LastPartStates == nil and row.snapshot == nil)
        end
    end
    replies[#replies+1] = {command, payload}
end
VCM = {UI = {}}
dofile(root .. 'shared/common/VCMShared.lua')
dofile(root .. 'server/common/VCMServer.lua')
local server = VCM
server.dbByVehicleID = {}
local world = server.dbByVehicleID
local count = 1000
for id = 1, count do
    world[id] = { OwnerPlayerID = 'owner', CarModel = 'Base.CarNormal', LastLocationX = id,
        AllowDrive = true, AllowPassenger = false, AllowFactionAccess = true,
        LastPartStates = { nested = string.rep('x', 2048) }, snapshot = { hidden = true } }
end
local refreshes = 0
VCM = {UI = {UserInstance = {listVehicles = {}, updateListVehicles = function() refreshes = refreshes + 1 end}}}
clientSide = true
dofile(root .. 'shared/common/VCMShared.lua')
dofile(root .. 'client/common/VCMClient.lua')
local client = VCM
local function tick() VCM = client; clientSide = true; client.trackVehicleStateTick() end
local function request()
    local msg = assert(table.remove(requests,1), 'no request')
    VCM = server; clientSide = false
    assert(server[msg[1]], msg[1])(player, msg[2])
    VCM = client; clientSide = true
    return msg
end
local function deliver(msg)
    msg = msg or assert(table.remove(replies,1), 'no reply')
    VCM = client; clientSide = true
    client.OnServerCommand('VCM',msg[1],msg[2])
end
local function drain()
    local guard = 0
    while #requests > 0 or #replies > 0 do
        guard = guard + 1; assert(guard < 500)
        if #requests > 0 then request() end
        if #replies > 0 then deliver() end
    end
end
client.AfterGameStart()
assert(client.dbByVehicleID == nil)
local first = request()
local lostFirst = table.remove(replies,1)
assert(lostFirst[2].total == count)
now = now + 4; tick()
local second = request()
assert(second[2].token ~= first[2].token, 'first-page retry must have fresh token')
deliver(lostFirst); assert(client.dbByVehicleID == nil and #requests == 0)
local pageOne = table.remove(replies,1)
deliver(pageOne); assert(client.dbByVehicleID == nil and #requests == 1)
deliver(pageOne); assert(#requests == 1, 'duplicate page accepted')
world[1].AllowDrive = nil
world[2] = nil
world[1001] = {OwnerPlayerID='other',CarModel='Base.CarNormal',AllowSafehouseAccess=true}
deliver({'updateClientSpecifyVehicleUserPermission',{VehicleID=1,AllowDrive=false}})
deliver({'updateClientUnclaimVehicle',{VehicleID=2}})
deliver({'updateClientClaimVehicle',{VehicleID=1001,OwnerPlayerID='other',CarModel='Base.CarNormal',AllowSafehouseAccess=true}})
assert(client.dbByVehicleID == nil, 'partial data published')
local secondPage = request()
local lostPage = table.remove(replies,1)
assert(lostPage[2].page == 2)
now = now + 4; tick()
local retry = request()
assert(retry[2].token == secondPage[2].token and retry[2].page == 2)
local properPage = table.remove(replies,1)
local malformed = {token=properPage[2].token,page=2,total=count,pages=properPage[2].pages,rows={}}
deliver({'claimSyncPage',malformed}); assert(#requests == 0 and client.dbByVehicleID == nil)
deliver(properPage)
drain()
assert(client.dbByVehicleID and client.dbByVehicleID[1].AllowDrive == nil)
assert(client.dbByVehicleID[1].AllowPassenger == false and client.dbByVehicleID[1].AllowFactionAccess == true)
assert(client.dbByVehicleID[1].LastPartStates == nil and world[1].LastPartStates.nested ~= nil)
assert(client.dbByVehicleID[2] == nil and client.dbByVehicleID[1001].AllowSafehouseAccess == true)
local actual=0; for _ in pairs(client.dbByVehicleID) do actual=actual+1 end
assert(actual == count and refreshes == 1)
now = now + 60; tick(); assert(#requests == 0, 'idle client resynchronized')
-- Existing complete cache stays usable during the legacy forced refresh.
local previous = client.dbByVehicleID
client.forcesyncClientGlobalModData({})
assert(client.dbByVehicleID == previous)
request(); deliver()
world[1].AllowDrive = true
deliver({'updateClientSpecifyVehicleUserPermission',{VehicleID=1,AllowDrive=true}})
assert(client.dbByVehicleID[1].AllowDrive == true)
drain()
assert(client.dbByVehicleID ~= previous and client.dbByVehicleID[1].AllowDrive == true)
-- Live storage/permission delta for a record absent from the stale cache must
-- not abort an already-running refresh; it replays onto the completed snapshot.
world[1002] = {OwnerPlayerID='other',CarModel='Base.CarNormal',StorageState='PACKED'}
now = now + 4
previous = client.dbByVehicleID
client.forcesyncClientGlobalModData({})
assert(client.dbByVehicleID == previous)
request(); deliver()
world[1002].StorageState = nil
world[1002].AllowDrive = true
deliver({'updateClientStorageState',{VehicleID=1002,StorageState='WORLD',StorageUpdatedAt=now}})
deliver({'updateClientSpecifyVehicleUserPermission',{VehicleID=1002,AllowDrive=true}})
local refreshesBefore = refreshes
drain()
assert(client.dbByVehicleID ~= previous and refreshes == refreshesBefore + 1)
assert(client.dbByVehicleID[1002] and client.dbByVehicleID[1002].StorageState == nil and client.dbByVehicleID[1002].AllowDrive == true)
-- Backwards clock adjustment during an active transfer must not stall retries.
server.dbByVehicleID = {}
now = now + 4
previous = client.dbByVehicleID
client.forcesyncClientGlobalModData({})
assert(client.dbByVehicleID == previous)
table.remove(requests, 1) -- simulate lost initial request before clock step
now = now - 100; tick()
now = now + 4; tick()
drain()
local empty = true
for _ in pairs(client.dbByVehicleID or {}) do empty = false break end
assert(client.dbByVehicleID and empty)
print('claim sync regression: 1000 records, lost first/page two, stale/duplicate/malformed replies, deltas, empty table, idle, no persistence: PASS')
