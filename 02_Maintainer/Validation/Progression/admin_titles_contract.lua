local root=assert(arg[1])
local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'shared/?.lua;'..base..'server/?.lua;'..package.path
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local function copy(v)return J.decode(J.encode(v))end
local files={}
package.loaded['MewrenActivity/Tasks/MAT_Config']={read=function(path)return files[path]end,write=function(path,text)files[path]=text end}
package.loaded['MewrenActivity/Tasks/MAT_Core']={copy=copy,identity=function(p)return p.steam end}
local defs=require 'WinterHome/WH_TitleDefinitions'
package.loaded['WinterHome/WH_Config']={reload=function()return {titles=copy(defs.defaults),packs={},weeklyRewards={kills={['1']=200}},weeklyCurrencies={kills='MewCoins'}} end}
local at=1793700000
function getTimestamp()return at end
function getTimestampMs()return at*1000 end
function isClient()return false end
local function player(id,name,role)
 return {steam=id,getUsername=function()return name end,getAccessLevel=function()return role end}
end
local admin=player('76561198000000001','admin-user','admin')
local target=player('76561198000000002','target','')
local normal=player('76561198000000003','normal','')
local mod=player('76561198000000004','moderator','moderator')
local overseer=player('76561198000000005','overseer','overseer')
local W=require 'WinterHome/WH_Progress'
local S=require 'WinterHome/WH_Store'
W.bind(target)
local key=tostring(W.week()-1)..':kills'
local other=tostring(W.week()-1)..':guild'
local h=S.load('honor_'..target.steam,{badges={personalTop3=3,personalTop10=4,guildTop3=5},applied={},titles={},equipped={}})
h.equipmentVersion=2;h.titles[key]={board='kills',rank=1,claimed=true,expires=at+1000};h.titles[other]={board='guild',rank=2,claimed=true,expires=at+1000};h.equipped.title=key
S.save('honor_'..target.steam,h)
for _,p in ipairs({normal,mod,overseer}) do
 local ok,code=W.removeTitle(p,'target',key);assert(not ok and code=='admin_required')
 ok,code=W.addTitle(p,'target','kills',1);assert(not ok and code=='admin_required')
 assert(not W.adminTitles(p,'target'))
end
assert(not W.removeTitle(admin,'../../invalid',key))
assert(not W.removeTitle(admin,'target','nonexistent'))
assert(not W.addTitle(admin,'target','invalid',1))
assert(not W.addTitle(admin,'missing','kills',1))
local ok,_,rows,catalog=W.adminTitles(admin,'target');assert(ok and #rows==2 and #catalog==9)
local added,addCode=W.addTitle(admin,'target','survival',3);assert(added and addCode=='title_added')
local adminKey='admin:'..tostring(W.week())..':survival:3'
local granted=W.honor(target).titles[adminKey]
assert(granted and granted.claimed and granted.adminGrant.by=='admin-user' and granted.expires==W.ends(W.week()))
added,addCode=W.addTitle(admin,'target','survival',3);assert(added and addCode=='title_already_added')
assert(W.removeTitle(admin,'target',key))
local view=W.honor(target)
assert(not view.equipped.title and view.titles[key].revoked.by=='admin-user')
assert(view.badges.personalTop3==3 and view.badges.personalTop10==4 and view.badges.guildTop3==5)
assert(not W.equip(target,key));assert(W.equip(target,other))
assert(not W.claim(target,key,200,'MewCoins'))
local seq=h.seq;assert(W.removeTitle(admin,'target',key));assert(h.seq==seq)
assert(next(W.publicHonorForId(target.steam).titles)~=nil) -- the other title remains equipped
print('PASS strict admin role, specific-title revocation, auto unequip, untouched badges and payment receipt, idempotency')
-- Simulated restart loses all store/module caches but retains serialized ledgers.
package.loaded['WinterHome/WH_Store']=nil;package.loaded['WinterHome/WH_Progress']=nil
W=require 'WinterHome/WH_Progress';S=require 'WinterHome/WH_Store'
assert(W.honor(target).titles[key].revoked and not W.equip(target,key))
-- Revoking an unclaimed title preserves its currency claim but never its title.
local pending='pending:kills'
h=S.load('honor_'..target.steam,{})
h.titles[pending]={board='kills',rank=1,claimed=false,expires=at+1000};S.save('honor_'..target.steam,h)
assert(W.removeTitle(admin,'target',pending))
local money=0
YeseMarketServer={GetMewCoins=function()return money end,AddMewCoins=function(_,n)money=money+n end,MAX_ACCOUNT_BALANCE=100000}
assert(W.claim(target,pending,200,'MewCoins'));assert(money==200 and not W.equip(target,pending))
assert(not W.claim(target,pending,200,'MewCoins'));assert(money==200)
print('PASS persisted removal after restart and unclaimed currency paid once without restoring revoked title')
local handlers={};local replies={}
Events={OnClientCommand={Add=function(fn)handlers[#handlers+1]=fn end}}
package.loaded['MewrenActivity/MAC_Transport']={registerServer=function()end,reply=function(p,m,c,a)replies[#replies+1]={player=p,command=c,args=a}end}
local players={target};function getOnlinePlayers()return {size=function()return #players end,get=function(_,i)return players[i+1]end}end
local R=require 'WinterHome/WH_Rewards'
MewrenGuildServer={weeklyActivity=function()return 0 end}
local command=handlers[1]
command('WinterHomeProgress','removeTitle',normal,{username='target',key=other,accessLevel='admin'})
assert(not W.honor(target).titles[other].revoked)
at=at+1
command('WinterHomeProgress','addTitle',normal,{username='target',board='kills',rank=2,accessLevel='admin'})
assert(not W.honor(target).titles['admin:'..tostring(W.week())..':kills:2'])
at=at+1
command('WinterHomeProgress','adminTitles',normal,{username='target'})
for _,r in ipairs(replies) do assert(r.command~='adminTitles') end
command('WinterHomeProgress','removeTitle',admin,{username='target',key=other})
assert(W.honor(target).titles[other].revoked and not W.honor(target).equipped.title)
local synced=false
for _,r in ipairs(replies) do if r.player==target and r.command=='honor' then assert(not r.args.honor.equipped.title);synced=true end end
assert(synced)
at=at+1
command('WinterHomeProgress','addTitle',admin,{username='target',board='kills',rank=2})
local grantedByCommand=W.honor(target).titles['admin:'..tostring(W.week())..':kills:2']
assert(grantedByCommand and grantedByCommand.adminGrant.by=='admin-user')
local addSynced,addReplied=false,false
for _,r in ipairs(replies) do
 if r.player==target and r.command=='honor' and r.args.code=='title_added' then addSynced=true end
 if r.player==admin and r.command=='adminTitleAdded' and r.args.ok then addReplied=true end
end
assert(addSynced and addReplied)
-- Offline bound account can still be managed without an online player object.
players={};at=at+1
command('WinterHomeProgress','adminTitles',admin,{username='target'})
assert(replies[#replies-1].command=='adminTitles' and replies[#replies-1].args.ok)
print('PASS server command spoof rejection, online add/remove sync and offline account administration')
-- Client/API contract: no revoked entry in equip menu or guild XP consumers.
local function read(path)local f=assert(io.open(base..path));local s=f:read('*a');f:close();return s end
assert(read('client/WinterHome/WH_HonorClient.lua'):find('not t.revoked',1,true))
assert(read('client/MewrenGuild/MewrenGuild_Client.lua'):find('not title.revoked',1,true))
assert(read('server/WinterHome/WH_Effects.lua'):find('not title.revoked',1,true))
assert(read('server/WinterHome/WH_Display.lua'):find('not title.revoked',1,true))
print('PASS revoked-title guards cover equip menu, XP, damage/endurance and overhead title')
