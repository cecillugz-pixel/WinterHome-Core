local root=assert(arg[1],'repository root required')
local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'shared/?.lua;'..base..'server/?.lua;'..package.path
local JSON=require 'MewrenActivity/Tasks/MAT_JSON'
local function copy(v)return JSON.decode(JSON.encode(v))end
math.randomseed(7421)
local Draw=require 'MewrenActivity/Tasks/MAT_Draw'
local tasks={}
for _,category in ipairs({'COMBAT','DELIVERY','CRAFT'}) do for i=1,8 do
 tasks[#tasks+1]={id=category..i,category=category,weight=i,objective={target=10}}
end end
assert(Draw.valid(tasks,7))
assert(not Draw.valid(tasks,5))
local function quota(rows)
 assert(#rows==7)
 local counts={COMBAT=0,DELIVERY=0,CRAFT=0};local seen={}
 for _,t in ipairs(rows) do
  local d=t.definition;assert(not seen[d.id]);seen[d.id]=true
  counts[d.category]=counts[d.category]+1
 end
 assert(counts.COMBAT>=1 and counts.DELIVERY>=1 and counts.CRAFT>=1)
end
for i=1,1000 do
 local rows=Draw.draw({tasks=tasks},math.random,copy);quota(rows)
 local keep={}
 for j=1,i%3 do rows[j].progress=10;rows[j].claimed=j==1;keep[j]=rows[j] end
 local rerolled=Draw.draw({tasks=tasks},math.random,copy,keep);quota(rerolled)
 for _,old in ipairs(keep) do
  local found=false
  for _,new in ipairs(rerolled) do if new.definition.id==old.definition.id then assert(new.progress==10 and new.claimed==old.claimed);found=true end end
  assert(found)
 end
end
print('PASS 1000 randomized arbitrary-ratio draws with three-category coverage and completed-task preservation')
local files={}
local injected
package.loaded['MewrenActivity/Tasks/MAT_Config']={
 read=function(path)return files[path]end,
 write=function(path,text)
  if injected and injected(path) then error('injected disk failure') end
  files[path]=text
 end,
}
local at=1793548798 -- arbitrary real UTC clock, changed below for boundary tests
function getTimestamp()return at end
function isClient()return false end
package.loaded['MewrenActivity/Tasks/MAT_Core']={copy=copy,identity=function(p)return p.steam end}
local function boot()
 for _,name in ipairs({'WinterHome/WH_Store','WinterHome/WH_Progress'}) do package.loaded[name]=nil end
 return require 'WinterHome/WH_Progress'
end
local W=boot()
local function player(id,name)
 return {steam=id,name=name,dead=false,getUsername=function(p)return p.name end,isDead=function(p)return p.dead end}
end
local p=player('76561198000000001','alice')
local q=player('76561198000000002','bob')
local v=player('76561198000000003','cara')
local x=player('76561198000000004','dan')
local ranks=W.rank({a={n=10},b={n=9},c={n=9},d={n=8}},'n')
assert(ranks[1].rank==1 and ranks[2].rank==2 and ranks[3].rank==2 and ranks[4].rank==4)
print('PASS deterministic competition ranks 1,2,2,4')
local week=W.week();at=W.ends(week)-10
W.kill(p);W.kill(p);W.kill(q);W.kill(v)
W.bind(x)
W.reputation('g',1000,{guildName='guild',members={p.steam,q.steam}},'donation1')
W.reputation('g',1000,{},'donation1');assert(W.guildActivity('g')==1000)
W.reputation('g',1000,{},'donation2');assert(W.guildActivity('g')==2000)
W.reputation('g',1000,{},'donation3');assert(W.guildActivity('g')==3000)
W.online(p,at);at=at+2;W.online(p,at)
p.dead=true;at=at+2;W.online(p,at)
p=player(p.steam,'renamed');at=at+2;W.online(p,at);at=at+2;W.online(p,at)
local boards=W.snapshot(p);assert(boards.weeklySurvival.rows[1].value==4/3600)
print('PASS account identity across character replacement, no dead/offline survival credit, reputation idempotence and 1:1 activity')
at=W.ends(week)
-- Crash after first account award but before all frozen results are applied.
local once=true
injected=function(path)if once and path:find('honor_'..q.steam,1,true) then once=false;return true end end
assert(not pcall(W.rotate));injected=nil
W=boot();W.rotate()
local hp=W.honor(p);local hq=W.honor(q)
assert(hp.badges.personalTop3==2 and hp.badges.personalTop10==0 and hp.badges.guildTop3==1)
assert(hq.badges.personalTop3==1 and hq.badges.personalTop10==0 and hq.badges.guildTop3==1)
W=boot();W.rotate();assert(W.honor(p).badges.personalTop3==2)
assert(W.guildActivity('g')==0)
print('PASS Monday boundary, frozen settlement resumes after crash, badges neither overlap nor duplicate, weekly activity reset')
local key=tostring(week)..':kills'
assert(not W.equip(p,key))
local money=0
YeseMarketServer={PlayerData=function()return {coins=money}end,CoinRoom=function()return 100000 end,AddCoins=function(_,amount)money=money+amount end}
assert(W.claim(p,key,50));assert(money==50);assert(not W.claim(p,key,50));assert(money==50)
assert(W.equip(p,key));assert(not W.equip(p,key,'guild'))
W=boot();assert(not W.claim(p,key,50));assert(money==50)
at=W.ends(week+1);assert(not W.equip(p,key));assert(next(W.honor(p).titles)==nil)
print('PASS manual claim, one equipped title, ownership validation, duplicate claim across reboot and Monday expiry')
-- Corrupt a snapshot: never silently fall back to an unpaid earlier state.
local Store=require 'WinterHome/WH_Store'
local row=Store.load('corruption',{});Store.save('corruption',row);Store.save('corruption',row)
files['WinterHome/corruption_0.json']='damaged'
package.loaded['WinterHome/WH_Store']=nil
assert(not pcall(require('WinterHome/WH_Store').load,'corruption',{}))
print('PASS corrupt durable slot fails closed')
print('ALL PROGRESSION CONTRACTS PASSED (stubbed PZ APIs; not multiplayer acceptance)')
-- Exercise the actual daily server and persistence code, not a copied algorithm.
package.loaded['MewrenActivity/Tasks/MAT_Core']=nil
local Core=require 'MewrenActivity/Tasks/MAT_Core'
Core.identity=function(player)return player.steam end
function getTimestampMs()return at*1000 end
function getText(key)return key end
function ZombRand(n)return 0 end
Events=setmetatable({},{__index=function(t,k)local e={Add=function()end};rawset(t,k,e);return e end})
local response
local commands
local F=package.loaded['MewrenActivity/Tasks/MAT_Config']
MAT_Config=F
local pool={enabled=true,rules={taskCount=7,maxRewardClaims=3,reward={amount=50,currency='YeseMarket'}},tasks={}}
for i,d in ipairs(tasks) do
 local def=copy(d);def.title=def.id;def.body='body';def.rewards={guildReputation=def.category=='COMBAT' and 20 or 0}
 def.objective.type=def.category=='COMBAT' and 'KILL_ZOMBIE' or (def.category=='CRAFT' and 'CRAFT_RECIPE' or 'TURN_IN_ITEM')
 pool.tasks[i]=def
end
F.load=function()return copy(pool),'valid' end
package.loaded['MewrenActivity/MAC_Transport']={
 registerServer=function(module,fn)if module==Core.MODULE then commands=fn end end,
 reply=function(_,_,_,args)response=args end,
 players=function()return nil end,
}
package.loaded['MewrenActivity/MAC_ProgressBanners']={prime=function()end,observe=function()end}
package.loaded['MewrenActivity/Events/MACE_Behavior']={matchesAction=function()return true end}
package.loaded['MewrenActivity/MAC_ConfigScheduler']={register=function()end}
package.loaded['MewrenActivity/MAC_KillRouter']={marketEnabled=function()return false end,subscribe=function()end}
package.loaded['MewrenActivity/MAC_ActionCore']={inventory={},subscribe=function()end}
package.loaded['MewrenActivity/MAC_TaskRewardState']={annotate=function()end}
package.loaded['MewrenActivity/MAC_Conditions']={}
local reputation=0
MewrenGuild={playerFaction=function()return true end}
MewrenGuildServer={addReputation=function(_,amount)reputation=reputation+amount;return true end}
local function dailyBoot()
 MAT_Server=nil;package.loaded['MewrenActivity/Tasks/MAT_Server']=nil
 return require 'MewrenActivity/Tasks/MAT_Server'
end
local daily=dailyBoot()
local a=player('76561198000000011','taskuser');a.kills=0
function a:getZombieKills()return self.kills end
local function request(command,args)
 at=at+1;commands(Core.MODULE,command,a,args or {});return response
end
-- Load the real activity service beside the real task service, so quota
-- changes must satisfy both sides of their existing public API contract.
local activityResponse,activityCommand
local activityInventory={count=0,AddItem=function(self)self.count=self.count+1;return {}end}
ScriptManager={instance={getItem=function()return {}end}}
package.loaded['MewrenUI/BannerServer']={reward=function()end}
local transport=package.loaded['MewrenActivity/MAC_Transport']
local priorRegister=transport.registerServer
transport.registerServer=function(module,fn,init)
 if module=='MewrenActivityCenter' then activityCommand=fn else priorRegister(module,fn,init) end
end
transport.rewardAccountId=function(player)return 'steam:'..player.steam end
transport.accountId=function(player)return 'username:'..player:getUsername()end
transport.reply=function(_,module,command,args)
 if module=='MewrenActivityCenter' then
  if command=='status' then activityResponse=args end
 else response=args end
end
local activityWorld={};ModData={getOrCreate=function(key)activityWorld[key]=activityWorld[key] or {};return activityWorld[key]end}
local activityConfig={options={enabled=true,activity_enabled=true,sign_in_enabled=false,target_activity=100,utc_offset_minutes=480},
 actions={{id='daily_tasks_2',type='DAILY_TASKS_COMPLETED',target=2,points=30,label='two tasks'}},sign={},milestones={{points=20,items={{item='Base.WaterBottle',amount=1}}}}}
MAC_Config={get=function()return activityConfig end,load=function()end}
MAC_Journal={init=function()end,reconcile=function()end,begin=function()return true end,complete=function()return true end}
package.loaded['MewrenActivity/MAC_Config']=MAC_Config;package.loaded['MewrenActivity/MAC_Journal']=MAC_Journal
require 'MewrenActivity/MAC_Server'
local function checkActivity(completed)
 MewrenActivityServer.status(a)
 assert(activityResponse and not activityResponse.error)
 local action=activityResponse.actions[1]
 assert(action.current==math.min(completed,2) and action.done==(completed>=2))
 assert(activityResponse.activity==(completed>=2 and 30 or 0))
end
local first=request('status');assert(#first.tasks==7 and first.maxClaims==3)
checkActivity(0)
local original=JSON.encode(first.tasks)
a=player(a.steam,'newcharacter');a.kills=0
function a:getZombieKills()return self.kills end
assert(JSON.encode(request('status').tasks)==original)
-- Persist progress through the actual service, then reconstruct server module.
daily.recordBehavior(a,'CRAFT_RECIPE','any',10)
local before=request('status');local completeIds={}
for _,task in ipairs(before.tasks)do if task.progress>=10 then completeIds[task.id]=true end end
request('reroll',{day=before.day})
assert(response.rerolls==1 and #response.tasks==7)
for id in pairs(completeIds)do local found=false;for _,task in ipairs(response.tasks)do if task.id==id then assert(task.progress==10);found=true end end;assert(found)end
local rerolled=JSON.encode(response.tasks)
request('reroll',{day=before.day});assert(JSON.encode(response.tasks)==rerolled)
daily=dailyBoot();local reboot=request('status');assert(reboot.rerolls==1 and JSON.encode(reboot.tasks)==rerolled)
-- Claim configured craft rewards: no reputation for non-combat tasks.
daily.recordBehavior(a,'CRAFT_RECIPE','any',10)
local state=request('status');local claimed=0;local moneyBefore=money
for _,task in ipairs(state.tasks)do
 if task.category=='CRAFT' and claimed<3 then
  request('claim',{day=state.day,id=task.id});assert(response.error=='claimed');claimed=claimed+1
  checkActivity(claimed)
  if claimed>=2 then
   function a:getInventory()return activityInventory end
   at=at+1;activityCommand('MewrenActivityCenter','claim',a,{kind='activity',points=20})
   assert(activityInventory.count==1,'completed daily activity must unlock its configured milestone exactly once')
  end
 end
end
assert(claimed==3 and response.claims==3 and money==moneyBefore+150 and reputation==0)
local paidTotal=money
daily=dailyBoot();local after=request('status');assert(after.claims==3)
checkActivity(3)
MewrenActivityServer=nil;package.loaded['MewrenActivity/MAC_Server']=nil
require 'MewrenActivity/MAC_Server';checkActivity(3)
at=at+1;activityCommand('MewrenActivityCenter','claim',a,{kind='activity',points=20})
assert(activityInventory.count==1 and activityResponse.milestoneClaims['20'])
print('PASS actual activity milestone: two task claims unlock configured water reward; third task claim and activity-service restart cannot duplicate the item')
print('PASS real task/activity integration: 0/1 incomplete; 2/3 complete with30 points; third claim and task-service restart never undo completion')
request('claim',{day=state.day,id=state.tasks[1].id});assert(money==paidTotal)
print('PASS actual daily server: shared account, seven tasks, three-claim cap, one reroll, completed preservation, reboot persistence and no non-combat reputation')
-- New real day uses a new task set, with combat reward from its saved config.
at=at+86400
local combatDay=request('status');checkActivity(0)
a.kills=10;request('status')
local combat
for _,task in ipairs(response.tasks)do if task.category=='COMBAT' then combat=task;break end end
assert(combat and combat.progress==10)
local beforeCombat=money
request('claim',{day=combatDay.day,id=combat.id})
assert(response.error=='claimed' and money==beforeCombat+50 and reputation==20)
checkActivity(1)
print('PASS actual combat claim: configured 50 coins plus configured 20 guild reputation; new-day activity resets without yesterday task credit')
-- Exercise resource claims with real entitlement and durable receipt code.
package.loaded['WinterHome/WH_Config']={reload=function()return {packs={{threshold=1000,items={{type='Base.TestItem',count=2}}},{threshold=2000,items={}},{threshold=3000,items={}}}}end}
local inventory={count=0,AddItem=function(self)self.count=self.count+1;return {}end}
function a:getInventory()return inventory end
function getScriptManager()return {FindItem=function()return {}end}end
function isServer()return false end
MewrenGuildServer.weeklyActivity=function()return 1000 end
local Rewards=require 'WinterHome/WH_Rewards'
assert(Rewards.claimPack(a,1));assert(inventory.count==2)
assert(not Rewards.claimPack(a,1));assert(inventory.count==2)
local replacement=player(a.steam,'replacement');replacement.getInventory=a.getInventory
assert(Rewards.claimPack(replacement,1));assert(inventory.count==4)
assert(not Rewards.claimPack(replacement,1))
assert(not Rewards.claimPack(a,2))
print('PASS actual resource bundle: threshold, one claim per native character, independent roles without identity binding, empty unconfigured bundle rejected')
-- Deferred offline roster qualifications survive settlement and later binding.
local startWeek=W.week()
local u=player('76561198000000091','later_join')
W.reputation('offline_guild',500,{guildName='late guild',members={},unresolved={'later_join'}},'offline_case')
W.kill(q);W.online(q,at);at=at+2;W.online(q,at)
at=W.ends(startWeek);W.rotate()
assert(W.honor(u).badges.guildTop3==1)
W=boot();assert(W.honor(u).badges.guildTop3==1)
print('PASS deferred offline member badge and title eligibility; binding/restart do not duplicate')
-- Exact percentage math and ownership/equipment/expiry use actual effects module.
local titleKey=tostring(startWeek)..':kills'
assert(W.claim(q,titleKey,0));assert(W.equip(q,titleKey))
function instanceof(object,kind)return object and object.kind==kind end
q.kind='IsoPlayer'
local zombie={kind='IsoZombie',health=10,getHealth=function(z)return z.health end,setHealth=function(z,n)z.health=n end}
local Effects=require 'WinterHome/WH_Effects'
assert(Effects.forPlayer(q).damage==0.10)
Effects.onWeaponHit(q,zombie,nil,nil,10);assert(math.abs(zombie.health-9.0)<0.0000001)
local human={kind='IsoPlayer',health=10,getHealth=zombie.getHealth,setHealth=zombie.setHealth}
Effects.onWeaponHit(q,human,nil,nil,10);assert(human.health==10)
assert(not W.equip(q,''));assert(not W.equip(q,titleKey,'personal'))
local survivalKey=tostring(startWeek)..':survival'
assert(W.claim(q,survivalKey,0));assert(W.equip(q,survivalKey))
CharacterStat={ENDURANCE='endurance'}
local stats={value=0.5,get=function(s)return s.value end,set=function(s,_,value)s.value=value end}
function q:getStats()return stats end
Effects.sampleEndurance(q);stats.value=0.6;Effects.sampleEndurance(q);assert(math.abs(stats.value-0.610)<0.0000001)
Effects.sampleEndurance(q);assert(math.abs(stats.value-0.610)<0.0000001)
at=W.ends(startWeek+1);assert(Effects.forPlayer(q).endurance==0)
print('PASS equipped percentage damage only against zombies, endurance recovery without feedback, expiry stops effects')
-- Review is admin-only, requires fresh receipt sequence and records audit intent.
local Recovery=require 'WinterHome/WH_Recovery'
local actor=player('76561198000000099','admin')
function actor:getAccessLevel()return 'admin' end
function a:getAccessLevel()return 'user' end
local receiptStore=require 'MewrenActivity/Tasks/MAT_Store'
request('status')
local saved=receiptStore.load(a.steam,Core.day())
local task=saved.tasks[1];task.progress=task.definition.objective.target
saved.pending={kind='CLAIM',task=task.definition.id,amount=50,before=money}
receiptStore.save(saved);daily=dailyBoot()
assert(not pcall(Recovery.inspect,a,a,'daily'))
local review=Recovery.inspect(actor,a,'daily');assert(review.pending)
local args={scope='daily',expectedSeq=review.seq,decision='delivered',reason='Wallet confirmed paid by test ledger'}
assert(Recovery.resolve(actor,a,args));assert(not pcall(Recovery.resolve,actor,a,args))
assert(require('WinterHome/WH_Store').load('recovery_audit',{}).entries[1].status=='done')
print('PASS admin permission, confirmed delivery recovery, stale-review rejection and durable audit')
-- Final approved rules: top-ten cash entitlements, nine top-three titles,
-- a single equipped title, and one-key claiming all three boards.
W=boot();W.rotate()
local awardWeek=W.week();at=W.ends(awardWeek)-5
local winners={}
for i=1,12 do
 local user=player('765611980200000'..string.format('%02d',i),'winner'..i);winners[i]=user
 for j=1,13-i do W.kill(user)end
end
for i=1,3 do W.online(winners[i],at);W.reputation('final_guild'..i,(4-i)*100,{guildName='final guild'..i,members={winners[i].steam}},'final rep'..i)end
at=at+1;for i=1,3 do W.online(winners[i],at)end
winners[3].dead=true;W.online(winners[3],at)
at=at+1;for i=1,2 do W.online(winners[i],at)end
winners[2].dead=true;W.online(winners[2],at)
at=at+2;W.online(winners[1],at)
at=W.ends(awardWeek);W.rotate()
for i=1,3 do
 local h=W.honor(winners[i]);assert(h.badges.personalTop3==2 and h.badges.personalTop10==0 and h.badges.guildTop3==1)
 for _,board in ipairs({'kills','survival','guild'})do local t=h.titles[awardWeek..':'..board];assert(t.rank==i and t.hasTitle==true and not t.claimed)end
end
for i=4,10 do
 local h=W.honor(winners[i]);assert(h.badges.personalTop10==1 and h.badges.personalTop3==0)
 local key=awardWeek..':kills';assert(h.titles[key].rank==i and h.titles[key].hasTitle==false)
 assert(not W.equip(winners[i],key))
end
assert(next(W.honor(winners[11]).titles)==nil and W.honor(winners[11]).badges.personalTop10==0)
local cfg={weeklyRewards={kills={},survival={},guild={}},packs={{threshold=1000,items={}},{threshold=2000,items={}},{threshold=3000,items={}}}}
for i=1,10 do cfg.weeklyRewards.kills[tostring(i)]=10+i;cfg.weeklyRewards.survival[tostring(i)]=20+i end
for i=1,3 do cfg.weeklyRewards.guild[tostring(i)]=30+i end
package.loaded['WinterHome/WH_Config']={reload=function()return cfg end}
package.loaded['WinterHome/WH_Rewards']=nil
Rewards=require 'WinterHome/WH_Rewards'
local beforeAll=money
assert(Rewards.claimAll(winners[2]));assert(money==beforeAll+66)
assert(not Rewards.claimAll(winners[2]));assert(money==beforeAll+66)
assert(W.equip(winners[2],awardWeek..':kills'));assert(W.equip(winners[2],awardWeek..':guild'))
local h=W.honor(winners[2]);assert(h.equipped.title==awardWeek..':guild' and not h.equipped.personal and not h.equipped.guild)
local n=0;for _ in pairs(h.equipped)do n=n+1 end;assert(n==1)
assert(W.claim(winners[4],awardWeek..':kills',14));assert(not W.equip(winners[4],awardWeek..':kills'))
print('PASS all nine top-three title definitions/entitlements, personal ranks 4-10 cash-only rewards, rank 11 no reward, non-overlapping badge counts and one-key three-board payment')
-- A missing amount grants the earned title but defers only that currency.
cfg.weeklyRewards.survival['1']=false
beforeAll=money;assert(Rewards.claimAll(winners[1]));assert(money==beforeAll+11+31)
assert(W.honor(winners[1]).titles[awardWeek..':survival'].currencyUnconfigured)
cfg.weeklyRewards.survival['1']=21
assert(Rewards.claimAll(winners[1]));assert(money==beforeAll+11+31+21)
assert(not Rewards.claimAll(winners[1]));assert(money==beforeAll+11+31+21)
print('PASS one-key claim partial configuration and later hot-configured currency: completed boards are never paid twice')
-- Deterministic, non-destructive migration from the previous two-slot test build.
local ledger=require('WinterHome/WH_Store').load('honor_'..winners[2].steam,{})
ledger.equipmentVersion=nil;ledger.equipped={personal=awardWeek..':kills',guild=awardWeek..':guild'}
require('WinterHome/WH_Store').save('honor_'..winners[2].steam,ledger)
W=boot();h=W.honor(winners[2]);assert(h.equipped.title==awardWeek..':kills' and h.badges.guildTop3==1 and h.titles[awardWeek..':guild'].claimed)
print('PASS dual-slot test data migrates to one equipped title while retaining every owned title and permanent badge count')
local viewer=winners[1];function viewer:getOnlineID()return 17 end
assert(W.equip(viewer,awardWeek..':survival'))
local Display=require 'WinterHome/WH_Display'
local packet=Display.build(viewer);assert(#packet.entries['17'].lines==1 and packet.entries['17'].lines[1].labelKey=='IGUI_WH_title_survival1')
at=W.ends(awardWeek+1);assert(next(Display.build(viewer).entries)==nil)
print('PASS authoritative overhead protocol exposes exactly one equipped title and removes it at the next Beijing Monday')
-- All three tiers use hot configuration and independent per-account receipts.
local active=0
cfg.packs={{threshold=1000,items={{type='Base.TestItem',count=2}}},{threshold=2500,items={{type='Base.TestItem',count=2}}},{threshold=5000,items={{type='Base.TestItem',count=2}}}}
MewrenGuildServer.weeklyActivity=function()return active end
MewrenGuild.playerFaction=function(p)return not p.leftGuild end
package.loaded['WinterHome/WH_Rewards']=nil;Rewards=require 'WinterHome/WH_Rewards'
local bundle=player('76561198030000001','bundleuser')
local inv={count=0,AddItem=function(self)self.count=self.count+1;if self.failAt==self.count then return nil end;return {}end}
function bundle:getInventory()return inv end
active=999;assert(not Rewards.packs(bundle)[1].unlocked)
active=1000;assert(Rewards.packs(bundle)[1].unlocked and not Rewards.packs(bundle)[2].unlocked)
assert(Rewards.claimPack(bundle,1) and inv.count==2);assert(not Rewards.claimPack(bundle,1))
active=2499;assert(not Rewards.packs(bundle)[2].unlocked)
active=2500;assert(Rewards.packs(bundle)[2].unlocked and not Rewards.packs(bundle)[3].unlocked)
active=4999;assert(not Rewards.packs(bundle)[3].unlocked)
active=5000;assert(Rewards.packs(bundle)[3].unlocked)
-- Validate the actual shipped firearm reward configuration through real claims.
local configFile=assert(io.open(root..'/03_Server_Config/MewrenGuild/WeeklyActivity/config.json'))
local configured=JSON.decode(configFile:read('*a'));configFile:close()
local priorPacks=cfg.packs;cfg.packs=configured.packs
local gunUser=player('76561198030000002','gunrewards')
local issued={};local gunInventory={AddItem=function(_,item)issued[item]=(issued[item] or 0)+1;return {}end}
function gunUser:getInventory()return gunInventory end
for tier=1,3 do assert(Rewards.claimPack(gunUser,tier));assert(not Rewards.claimPack(gunUser,tier)) end
assert(issued['Base.M9A4_cat']==1 and issued['Base.mp5_cat']==1 and issued['Base.HK416_cat']==1)
assert(issued['Base.9mmClip']==1 and issued['Base.9mmClip25']==1 and issued['Base.556Clip']==1)
assert(issued['Base.Bullets9mmBox']==4 and issued['Base.556Box']==2)
local unavailable=player('76561198030000003','missinggunmod');unavailable.getInventory=gunUser.getInventory
local scriptManagerBefore=getScriptManager
getScriptManager=function()return {FindItem=function(_,item)if item=='Base.HK416_cat' then return nil end;return {}end}end
local deliveredBefore=issued['Base.556Box'];local allowed,why=Rewards.claimPack(unavailable,3)
assert(not allowed and why=='missing_item' and issued['Base.556Box']==deliveredBefore)
getScriptManager=scriptManagerBefore
assert(Rewards.claimPack(unavailable,3)) -- missing dependency did not consume claim eligibility
cfg.packs=priorPacks
print('PASS actual firearm pack config: one gun, matching magazine, two boxes per tier, no repeat payout; missing gun blocks whole bundle without consuming eligibility')
inv.failAt=4;assert(not Rewards.claimPack(bundle,2));assert(Rewards.packs(bundle)[2].status=='pending')
local beforeRetry=inv.count;assert(not Rewards.claimPack(bundle,2));assert(inv.count==beforeRetry)
local pendingWeek=W.week();at=W.ends(pendingWeek);active=0
assert(not Rewards.packs(bundle)[1].unlocked)
local receipts=require('WinterHome/WH_Store').load(Rewards.packKey(bundle),{})
assert(receipts.pendingArchive[pendingWeek..':2'].status=='pending' and next(receipts.claimed)==nil)
active=3000;inv.failAt=nil;assert(Rewards.claimPack(bundle,1))
bundle.leftGuild=true;assert(not Rewards.claimPack(bundle,3))
print('PASS all three configured pack thresholds, independent weekly tier locks, partial item-delivery failure locked without retry duplication, pending journal retained across Monday and ex-member rejection')
-- Real reported failure: half-initialized guild registry and reply-time faults.
local liveGuild=MewrenGuildServer;MewrenGuildServer={}
local responseCode
package.loaded['MewrenActivity/MAC_Transport'].reply=function(_,_,_,payload)responseCode=payload.code end
local rewardCommand
Events.OnClientCommand.Add=function(fn)rewardCommand=fn end
package.loaded['WinterHome/WH_Rewards']=nil;Rewards=require 'WinterHome/WH_Rewards'
local rows,why=Rewards.packs(bundle);assert(#rows==0 and why=='guild_unavailable')
for i=1,100 do at=at+1;assert(pcall(rewardCommand,'WinterHomeProgress','status',bundle,{}));assert(responseCode=='guild_unavailable')end
local originalHonor=W.honor;W.honor=function()error('injected reply ledger failure')end
at=at+1;assert(pcall(rewardCommand,'WinterHomeProgress','status',bundle,{}));assert(responseCode=='storage_or_delivery_error')
W.honor=originalHonor;MewrenGuildServer=liveGuild
print('PASS reported half-initialized guild: 100 repeated status requests return unavailable without Lua exceptions; reply ledger failures are protected')
-- Final operator amounts and two distinct existing currencies.
local cf=assert(io.open(root..'/01_Workshop_Upload_Mewren_ActivityCenter/ServerConfig/WinterHome/config.json'))
local approved=JSON.decode(cf:read('*a'));cf:close()
package.loaded['WinterHome/WH_Config']={reload=function()return approved end}
package.loaded['WinterHome/WH_Rewards']=nil;Rewards=require 'WinterHome/WH_Rewards'
local mewMoney=0
YeseMarketServer.MAX_ACCOUNT_BALANCE=1000000000
YeseMarketServer.GetMewCoins=function()return mewMoney end
YeseMarketServer.AddMewCoins=function(_,amount,reason)assert(reason:find('WinterHome weekly',1,true));mewMoney=mewMoney+amount;return true,mewMoney end
for rank=1,10 do
 local user=player('765611980400000'..string.format('%02d',rank),'currency'..rank)
 local ledger=require('WinterHome/WH_Store').load('honor_'..user.steam,{badges={},titles={},equipped={},applied={},equipmentVersion=2})
 ledger.titles={kills={board='kills',rank=rank,claimed=false,expires=at+10000},survival={board='survival',rank=rank,claimed=false,expires=at+10000}}
 if rank<=3 then ledger.titles.guild={board='guild',rank=rank,claimed=false,expires=at+10000}end
 require('WinterHome/WH_Store').save('honor_'..user.steam,ledger)
 local winterBefore,mewBefore=money,mewMoney
 assert(Rewards.claimAll(user))
 local expected=({200,150,100})[rank] or 50
 assert(mewMoney==mewBefore+expected*2)
 assert(money==winterBefore+(({500,400,300})[rank] or 0))
 assert(not Rewards.claimAll(user));assert(mewMoney==mewBefore+expected*2)
end
print('PASS approved ranks 1-10 in both personal boards pay Mew Coins 200/150/100/50; guild ranks 1-3 pay Winter Coins 500/400/300 independently; repeat claims do not pay twice')
-- Existing ownership follows live title definitions without new acquisition rules.
approved.titles=copy(require('WinterHome/WH_TitleDefinitions').defaults)
local hotUser=player('76561198040000001','currency1')
assert(W.equip(hotUser,'kills'))
package.loaded['WinterHome/WH_Effects']=nil;local liveEffects=require 'WinterHome/WH_Effects'
local winterBefore,mewBefore=money,mewMoney
approved.titles.kills[1].name='测试称号';approved.titles.kills[1].bonus=.25;approved.titles.kills[1].color={r=.2,g=.3,b=.4}
local hotHonor=W.honor(hotUser)
assert(hotHonor.titles.kills.name=='测试称号' and liveEffects.forPlayer(hotUser).damage==.25)
assert(W.publicHonor(hotUser).titles.kills.color.r==.2 and W.publicHonor(hotUser).titles.kills.color.a==1)
approved.titles.kills[1].enabled=false
assert(liveEffects.forPlayer(hotUser).damage==0 and not W.equip(hotUser,'kills'))
assert(W.honor(hotUser).titles.kills.claimed)
approved.titles.kills[1].enabled=true
assert(liveEffects.forPlayer(hotUser).damage==.25)
assert(not Rewards.claimAll(hotUser) and money==winterBefore and mewMoney==mewBefore)
print('PASS live title name/color/bonus/enable changes affect existing equipped titles without changing ownership, expiry, acquisition rules or payment receipts')
-- A missing daily pool must be an explicit response, not a fabricated task set
-- or a zeroed saved account; installing valid content can recover via the
-- existing configuration scheduler without replacing the service.
do
 local savedA=a;local savedLoad=F.load;local savedReply=transport.reply
 transport.reply=function(_,_,_,args)response=args end
 local scheduler=package.loaded['MewrenActivity/MAC_ConfigScheduler'];local savedRegister=scheduler.register;local reloadTasks
 scheduler.register=function(id,_,_,fn)if id=='tasks' then reloadTasks=fn end end
 local savedScan=F.scan;F.scan=function(commit)commit()end
 F.load=function()return nil end
 a=player('76561198000009991','missing-pool-test');a.kills=0
 function a:getZombieKills()return self.kills end
 daily=dailyBoot()
 local function writes()local n=0;for _ in pairs(files)do n=n+1 end;return n end
 local fileCount=writes();assert(daily.completedDailyCount(a)==0 and writes()==fileCount)
 local missing=request('status');assert(missing.error=='daily_empty' and #missing.tasks==0,JSON.encode(missing))
 F.load=savedLoad;assert(reloadTasks);reloadTasks()
 local ready=request('status');assert(not ready.error and #ready.tasks==7 and ready.maxClaims==3)
 local savedTasks=JSON.encode(ready.tasks)
 -- A saved day remains readable even if its external pool later disappears.
 F.load=function()return nil end;daily=dailyBoot()
 local retained=request('status');assert(not retained.error and JSON.encode(retained.tasks)==savedTasks)
 F.load=savedLoad;F.scan=savedScan;scheduler.register=savedRegister;transport.reply=savedReply;a=savedA
 print('PASS task loading lifecycle: missing pool reported, read-only activity allocates nothing, scheduled content recovery works, existing saved tasks survive missing external config')
end
