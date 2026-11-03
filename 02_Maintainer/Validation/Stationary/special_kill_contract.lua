local root=assert(arg[1],"project root required")
local repo=root.."/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/"
package.path=repo.."server/?.lua;"..repo.."shared/?.lua;"..package.path

local total=0
local function check(ok,message)
    total=total+1
    if not ok then error(message,2) end
end

local Daily=require "MewrenActivity/Events/MACE_DailyGoals"
local C={
    integer=function(value,lo,hi)
        return type(value)=="number" and value==math.floor(value) and value>=lo and value<=hi
    end,
    validId=function(value)
        return type(value)=="string" and value:match("^[%w_]+$")~=nil
    end,
}
local goal={utcOffsetMinutes=480,personalTarget=1,requirements={
    {id="ordinary",type="KILL_ZOMBIE",excludeSpecial=true,label="ordinary",amount=2},
    {id="boss",type="KILL_BOSS_ZOMBIE",label="boss",amount=1},
    {id="future",type="KILL_SPECIAL_ZOMBIE",specialTypes={"BruteZombie","ScreamerZombie"},label="future",amount=1},
}}
Daily.validate(goal,"goal",function(ok,path,why) if not ok then error(path..": "..why) end end,C,{})
local dailyRow={players={},global=0}
Daily.add(dailyRow,goal,"player","KILL",nil,1000,1)
local counts=Daily.today(dailyRow,goal,"player",1000)
check(counts.ordinary==1 and counts.boss==nil and counts.future==nil,"ordinary classification failed")
Daily.add(dailyRow,goal,"player","KILL","BossZombie",1000,1)
counts=Daily.today(dailyRow,goal,"player",1000)
check(counts.ordinary==1 and counts.boss==1 and counts.future==nil,"Boss classification failed")
Daily.add(dailyRow,goal,"player","KILL","BruteZombie",1000,1)
counts=Daily.today(dailyRow,goal,"player",1000)
check(counts.ordinary==1 and counts.boss==1 and counts.future==1,"generic special classification failed")

BossZombie={Internal={isBossZombie=function() return false end}}
local Special=require "MewrenActivity/Events/MACE_Boss"
local function identityZombie(md,outfit)
    return {getModData=function() return md end,shouldDressInRandomOutfit=function() return false end,
        getOutfitName=function() return outfit end}
end
check(Special.specialType(identityZombie({WHZI_specialType="BruteZombie"}))=="BruteZombie",
    "WHZI special type not preferred")
check(Special.specialType(identityZombie({WHZI_ExternalOwner="ScreamerZombie"}))=="ScreamerZombie",
    "provider special type not used")
check(Special.specialType(identityZombie({ProjectALifeOwned=true,WHZI_specialType="BruteZombie"}))==nil,
    "excluded zombie classified as special")

getText=function(key) return key end
getTimestamp=function() return 1000 end
instanceof=function(object,className) return object and object.class==className end
local player={class="IsoPlayer",account="steam:1"}
local online={size=function() return 1 end,get=function(_,index) if index==0 then return player end end}
package.loaded["MewrenActivity/MAC_Transport"]={rewardAccountId=function(p) return p and p.account end,
    players=function() return online end}
MACE_Core={integer=C.integer,validId=C.validId,MAX_ITEMS=100}
package.loaded["MewrenActivity/Events/MACE_Core"]=MACE_Core
MACE_Behavior={types={},interested=function() return false end,matches=function() return false end}
package.loaded["MewrenActivity/Events/MACE_Behavior"]=MACE_Behavior
package.loaded["MewrenActivity/Events/MACE_Rewards"]={preview=function() return {} end}
package.loaded["MewrenActivity/MAC_ActionInventory"]={collectPlayer=function() return {} end}
package.loaded["MewrenActivity/Events/MACE_Campaign"]=nil
local Campaign=require "MewrenActivity/Events/MACE_Campaign"
local definition={id="event",enabled=true,title="event",mode="PERSONAL",startAt=0,endAt=2000,stages={{
    id="stage",label="stage",goals={{id="days",type="DAILY_GOALS",label="days",personalTarget=3,
        utcOffsetMinutes=0,requirements={
            {id="ordinary",type="KILL_ZOMBIE",excludeSpecial=true,label="ordinary",amount=2},
            {id="boss",type="KILL_BOSS_ZOMBIE",label="boss",amount=1},
        }}}
}},finalRewardLabel="reward",finalRewards={{item="Base.Axe",amount=1}}}
local data={}
Campaign.configure({event=definition},data,function() return true end)
local function zombie(specialType)
    local md={WHZI_specialType=specialType}
    return {class="IsoZombie",md=md,getModData=function(self) return self.md end,
        getX=function() return 10 end,getY=function() return 20 end,getZ=function() return 0 end}
end
local boss=zombie("BossZombie")
Campaign.onZombieCreate(boss)
Campaign.onWeaponHit(player,boss)
Campaign.onZombieDead(boss)
Campaign.onZombieDead(boss)
Campaign.onConfirmedKill(player,boss)
local row=data.campaigns.event.goals.stage.days
counts=row.dailyPlayers[player.account]["0"].counts
check(counts.boss==1,"one Boss death did not count exactly once")
check(counts.ordinary==nil,"Boss counted as ordinary despite excludeSpecial")
local ordinary=zombie(nil)
Campaign.onZombieCreate(ordinary)
Campaign.onHitZombie(ordinary,player)
Campaign.onZombieDead(ordinary)
Campaign.onZombieDead(ordinary)
counts=row.dailyPlayers[player.account]["0"].counts
check(counts.ordinary==1,"one ordinary death did not count exactly once")
ordinary.md.WHZI_specialType=nil
Campaign.onZombieCreate(ordinary)
Campaign.onHitZombie(ordinary,player)
Campaign.onZombieDead(ordinary)
counts=row.dailyPlayers[player.account]["0"].counts
check(counts.ordinary==2,"pooled zombie's new life was not countable")

print("PASS total="..total)
