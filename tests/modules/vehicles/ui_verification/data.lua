local base=assert(io.popen("find work -path '*/common/media/lua/server/VCMServer.lua' -print")):read('*l'):gsub('/common/media/lua/server/VCMServer.lua','')
package.path=base..'/common/media/lua/shared/?.lua;'..base..'/common/media/lua/server/?.lua;'..package.path
function isClient()return false end
function isServer()return true end
local now=1794042000
function getTimestamp()return now end
function writeLog()end
Events={OnTick={Add=function()end},OnInitGlobalModData={Add=function()end},OnClientCommand={Add=function()end}}
package.loaded['VCMStorage/Controller']={}
local disk={};local failKey
ModData={getOrCreate=function(k)disk[k]=disk[k]or{};return disk[k]end,
 add=function(k,t)if k==failKey then error('simulated persistence failure')end;disk[k]=t end}
local reply
function sendServerCommand(p,m,c,data)reply=data end
require 'VCMServer'
local p={getUsername=function()return 'owner' end,getAccessLevel=function()return 'none' end}
local function eq(a,b,msg)assert(a==b,(msg or '')..' expected '..tostring(b)..' got '..tostring(a))end
-- Completely absent section, empty table, blank values: all documented defaults.
for _,setting in ipairs({false,{}, {AllowBuyClaimSlots='',ClaimRetentionDays=' ',VehicleCoordinateUpdateThrottle=''}})do
 SandboxVars=setting==false and {} or {VCM=setting}
 local s=VCM.getSettings()
 eq(s.MaxVehicle,1);eq(s.AllowBuyClaimSlots,true);eq(s.EnableAutodriveNavigation,true)
 eq(s.ClaimSlotPrice,500);eq(s.VehicleCoordinateUpdateThrottle,10);eq(s.ClaimRetentionDays,14)
 eq(s.ClaimSlotMaxTotal,5);eq(s.AllowBuySecondClaimSlots,true);eq(s.ClaimSlotSecondPrice,500)
 eq(s.ClaimSlotSecondMaxTotal,10);eq(s.ClaimSlotSecondCurrency,'mewCoins')
end
SandboxVars={VCM={AllowBuyClaimSlots=false,EnableAutodriveNavigation=false,ClaimRetentionDays=0}}
eq(VCM.getSetting('AllowBuyClaimSlots'),false);eq(VCM.getSetting('EnableAutodriveNavigation'),false);eq(VCM.getSetting('ClaimRetentionDays'),0)
-- Simulate existing paid slots, vehicle ownership, saved receipts and policy.
disk.VCMClaimQuota={owner={extra=7,requests={old_receipt=true},lastRequest='old_receipt'},frozen={extra=3,suspended=true,requests={}}}
disk.VCMByVehicleID={[42]={OwnerPlayerID='owner',LastOwnerSeenAt=now-1000,ClaimExpiresAt=0}}
disk.VCMClaimExpiry={days=0}
VCM.OnServerInitGlobalModData(false)
eq(VCM.getExtraClaimLimit('owner'),7);eq(disk.VCMClaimQuota.owner.requests.old_receipt,true)
eq(disk.VCMClaimQuota.frozen.suspended,true);eq(disk.VCMByVehicleID[42].OwnerPlayerID,'owner')
local saved=disk.VCMClaimQuota
-- Missing configuration after restart preserves paid capacities and enables full
-- grace interval when switching expiry from disabled to default fourteen days.
SandboxVars={}
VCM.OnServerInitGlobalModData(false)
eq(VCM.dbQuota,saved);eq(VCM.getExtraClaimLimit('owner'),7)
eq(disk.VCMByVehicleID[42].ClaimExpiresAt,now+14*86400)
-- Smaller caps never clamp existing purchases; no new purchase offered over cap.
SandboxVars={VCM={ClaimSlotMaxTotal=2,ClaimSlotSecondMaxTotal=3}}
VCM.sendQuota(p);eq(reply.extra,7);eq(reply.limitReached,true)
-- Copy is independent; only absent primary entries can restore from backup.
eq(disk.VCMClaimQuotaBackup.owner.extra,7)
disk.VCMClaimQuota.owner=nil
VCM.loadClaimQuota();eq(VCM.getExtraClaimLimit('owner'),7);eq(VCM.dbQuota.owner.requests.old_receipt,true)
VCM.dbQuota.owner.extra=6;eq(disk.VCMClaimQuotaBackup.owner.extra,7)
VCM.loadClaimQuota();eq(VCM.getExtraClaimLimit('owner'),6)
-- The complete primary missing can recover from a previously written backup.
disk.VCMClaimQuota=nil;VCM.loadClaimQuota();eq(VCM.getExtraClaimLimit('owner'),6)
-- End-to-end purchase: real server callback, simulated documented market API.
SandboxVars={}
local account={coins=5000};local mew=5000
YeseMarketServer={PlayerKey=function()return 'key' end,PlayerData=function()return account end,PersistBucket=function()end,
 Pay=function(_,n)account.coins=account.coins-n;return true end,
 AddCoins=function(_,n)account.coins=account.coins+n end,
 GetMewCoins=function()return mew end,AddMewCoins=function(_,n)mew=mew+n;return true end}
-- The same role capability grants access to seats and unlimited claim slots.
Capability = { CantBeKickedByAnticheat = {} }
local function playerWithRole(roleName, drivingBypass)
    local role = {
        getName = function() return roleName end,
        hasCapability = function(_, capability)
            return drivingBypass and capability == Capability.CantBeKickedByAnticheat
        end,
    }
    return {
        getRole = function() return role end,
        getUsername = function() return 'staff' end,
    }
end
local privateVehicle = { getModData = function() return { VCMVehicleID = 42 } end }
VCM.dbByVehicleID[43] = { OwnerPlayerID = 'staff' }
for _, case in ipairs({
    { role = 'player', bypass = false, unlimited = false, managesClaims = false },
    { role = 'moderator', bypass = true, unlimited = true, managesClaims = false },
    { role = 'admin', bypass = false, unlimited = true, managesClaims = true },
}) do
    local player = playerWithRole(case.role, case.bypass)
    eq(VCM.canEnterVehicle(player, privateVehicle, 0), case.unlimited, case.role)
    eq(VCM.checkMaxClaim(player), case.unlimited, case.role)
    eq(VCM.canManageVehiclePermissions(player, 42), case.managesClaims, case.role)
    VCM.sendQuota(player)
    eq(reply.unlimited, case.unlimited, case.role)
    eq(reply.enabled, not case.unlimited, case.role)
    if case.unlimited then
        VCM.buyClaimSlot(player, { requestID = 'staff_' .. case.role, currency = 'coins', price = 500 })
        eq(reply.outcome, 'failed', case.role)
        eq(account.coins, 5000, case.role)
        eq(VCM.getExtraClaimLimit('staff'), 0, case.role)
    end
end
VCM.dbByVehicleID[43] = nil
VCM.dbQuota.owner={extra=1,requests={}}
VCM.buyClaimSlot(p,{requestID='purchase_01',currency='coins',price=500})
eq(reply.outcome,'success');eq(account.coins,4500);eq(VCM.getExtraClaimLimit('owner'),2)
eq(disk.VCMClaimQuotaBackup.owner.extra,2)
VCM.buyClaimSlot(p,{requestID='purchase_01',currency='coins',price=500})
eq(reply.outcome,'duplicate');eq(account.coins,4500)
-- Primary failure refunds without granting a slot; backup failure does not
-- convert a committed purchase into an erroneous refund or suspended account.
failKey='VCMClaimQuota'
VCM.buyClaimSlot(p,{requestID='purchase_02',currency='coins',price=500})
eq(reply.outcome,'failed');eq(account.coins,4500);eq(VCM.getExtraClaimLimit('owner'),2)
failKey='VCMClaimQuotaBackup'
VCM.buyClaimSlot(p,{requestID='purchase_03',currency='coins',price=500})
eq(reply.outcome,'success');eq(account.coins,4000);eq(VCM.getExtraClaimLimit('owner'),3)
failKey=nil
VCM.dbQuota.owner.extra=4
VCM.buyClaimSlot(p,{requestID='purchase_04',currency='mewCoins',price=500})
eq(reply.outcome,'success');eq(mew,4500);eq(VCM.getExtraClaimLimit('owner'),5)
-- Owner activity writes at the session boundaries, not once per minute online.
local online = true
function getOnlinePlayers()
    return { size = function() return online and 1 or 0 end, get = function() return p end }
end
VCM.refreshClaimExpiryForPlayer(p)
local firstSeen = disk.VCMByVehicleID[42].LastOwnerSeenAt
now = now + 180
VCM.claimExpiryTick()
VCM.refreshClaimExpiryForPlayer(p)
eq(disk.VCMByVehicleID[42].LastOwnerSeenAt, firstSeen, 'online activity')
online = false
now = now + 1
VCM.claimExpiryTick()
eq(disk.VCMByVehicleID[42].LastOwnerSeenAt, now, 'logout activity')
eq(disk.VCMByVehicleID[42].ClaimExpiresAt, now + 14 * 86400)

-- Driving samples position independently from the coalesced condition scan.
local x, driving, scans = 0, true, 0
local player = {
    getUsername = function() return 'owner' end,
    getX = function() return x end, getY = function() return 0 end, getZ = function() return 0 end,
    isDriving = function() return driving end,
}
local moving = {
    getId = function() return 2 end, getModData = function() return { VCMVehicleID = 42 } end,
    getX = player.getX, getY = player.getY, getZ = player.getZ,
    isRemovedFromWorld = function() return false end,
    getVehicleTowing = function() end,
}
player.getVehicle = function() return driving and moving or nil end
function getVehicleById(id) if id == 2 then return moving end end
local condition = 92
VCM.getVehicleStatus = function()
    scans = scans + 1
    return { LastConditionPercent = condition, LastStatusUpdateDateTime = now }
end
VCM.updateServerVehicleState(player, { vehicle = 2 })
eq(scans, 0, 'position sample traversed parts')
for _ = 1, 50 do VCM.markVehicleWear(moving) end
x, now = x + 1, now + 10
VCM.updateServerVehicleState(player, { vehicle = 2 })
eq(scans, 1, 'wear events coalesced')
VCM.markVehicleWear(moving)
condition, now = 80, now + 1
VCM.updateServerVehicleState(player, { vehicle = 2 })
eq(scans, 1, 'per-vehicle wear limit')
x, driving = x + 1, false
VCM.flushParkedVehicleStates({ owner = player })
eq(scans, 2, 'parking final status')
eq(disk.VCMByVehicleID[42].LastConditionPercent, 80)
eq(disk.VCMByVehicleID[42].LastLocationX, x)
local emptyWheel = {
    getId = function() return 'TireFrontLeft' end, getCondition = function() return 0 end,
    getInventoryItem = function() return nil end,
}
eq(VCM.refreshVehicleState(moving, true, emptyWheel), true)
eq(disk.VCMByVehicleID[42].LastPartStates.TireFrontLeft.item, false)
eq(VCM.refreshVehicleState(moving, true, emptyWheel), false, 'unchanged part update')

-- Fixed timezone must never affect saved epochs, expiration intervals or local TZ.
eq(VCM.formatBeijingTime(0),'1970-01-01 08:00')
eq(VCM.formatBeijingTime(1794057900),'2026-11-07 21:25')
eq(VCM.formatBeijingTime(1794057900+86400),'2026-11-08 21:25')
print('PASS defaults, explicit false/zero, absent/blank configuration, retained paid slots/receipts, independent backup restore, cap reduction, expiry grace, both currencies, duplicate receipts, primary-write refund, backup-write failure, Beijing time')
