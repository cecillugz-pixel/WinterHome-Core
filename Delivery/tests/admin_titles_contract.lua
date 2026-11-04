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
 assert(not W.adminTitles(p,'target'))
end
assert(not W.removeTitle(admin,'../../invalid',key))
assert(not W.removeTitle(admin,'target','nonexistent'))
local ok,_,rows=W.adminTitles(admin,'target');assert(ok and #rows==2)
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
command('WinterHomeProgress','adminTitles',normal,{username='target'})
for _,r in ipairs(replies) do assert(r.command~='adminTitles') end
command('WinterHomeProgress','removeTitle',admin,{username='target',key=other})
assert(W.honor(target).titles[other].revoked and not W.honor(target).equipped.title)
local synced=false
for _,r in ipairs(replies) do if r.player==target and r.command=='honor' then assert(not r.args.honor.equipped.title);synced=true end end
assert(synced)
-- Offline bound account can still be managed without an online player object.
players={};at=at+1
command('WinterHomeProgress','adminTitles',admin,{username='target'})
assert(replies[#replies-1].command=='adminTitles' and replies[#replies-1].args.ok)
print('PASS server command spoof rejection, online target honor sync and offline account administration')
-- Client/API contract: no revoked entry in equip menu or guild XP consumers.
local function read(path)local f=assert(io.open(base..path));local s=f:read('*a');f:close();return s end
assert(read('client/WinterHome/WH_HonorClient.lua'):find('not t.revoked',1,true))
assert(read('client/MewrenGuild/MewrenGuild_Client.lua'):find('not title.revoked',1,true))
assert(read('server/WinterHome/WH_Effects.lua'):find('not title.revoked',1,true))
assert(read('server/WinterHome/WH_Display.lua'):find('not t.revoked',1,true))
print('PASS revoked-title guards cover equip menu, XP, damage/endurance and overhead title')
-- Admin grant uses only the existing nine configured definitions; it never
-- manufactures leaderboard entitlements, currency, badges or client bonuses.
for _,p in ipairs({normal,mod,overseer})do
 local ok,code=W.grantTitle(p,'target','kills',1);assert(not ok and code=='admin_required')
end
assert(not W.grantTitle(admin,'unknown','kills',1))
assert(not W.grantTitle(admin,'target','invalid',1))
assert(not W.grantTitle(admin,'target','kills',1.5))
assert(not W.grantTitle(admin,'target','kills',4))
defs.defaults.kills[2].enabled=false
assert(not W.grantTitle(admin,'target','kills',2));defs.defaults.kills[2].enabled=true
local prior=W.honor(target);local _,_,owned,catalog=W.adminTitles(admin,'target');assert(#catalog==9)
local granted,code,manual=W.grantTitle(admin,'target','kills',1);assert(granted and code=='title_added')
local after=W.honor(target);assert(after.titles[manual].claimed and after.titles[manual].expires==W.ends(W.week()))
assert(not after.equipped.title and after.titles[key].revoked,'weekly revocation tombstone must survive a manual grant')
assert(J.encode(prior.badges)==J.encode(after.badges) and money==200)
assert(not W.claim(target,manual,200,'MewCoins') and money==200)
h=S.load('honor_'..target.steam,{});local beforeSeq=h.seq
assert(W.grantTitle(admin,'target','kills',1));assert(h.seq==beforeSeq)
assert(W.equip(target,manual));assert(W.removeTitle(admin,'target',manual))
assert(not W.honor(target).equipped.title)
assert(W.grantTitle(admin,'target','kills',1));assert(not W.honor(target).titles[manual].revoked)
print('PASS configured admin grant: strict role, disabled/invalid titles rejected, weekly expiry, no auto-equip/currency/badges, duplicate idempotency and remove/re-add')
-- Online target sync; request-supplied role, expiry and stats are never trusted.
players={target};at=at+1
command('WinterHomeProgress','grantTitle',normal,{username='target',board='kills',rank=2,accessLevel='admin'})
local _,_,_,beforeCatalog=W.adminTitles(admin,'target');assert(not beforeCatalog[2].owned)
at=at+1
command('WinterHomeProgress','grantTitle',admin,{username='target',board='kills',rank=2,expires=at+99999999,bonus=999})
local sent=false;for _,r in ipairs(replies)do if r.player==target and r.command=='honor' and r.args.request=='grantTitle' then sent=true end end
assert(sent)
local _,_,_,afterCatalog=W.adminTitles(admin,'target');assert(afterCatalog[2].owned)
players={};at=at+1
command('WinterHomeProgress','grantTitle',admin,{username='target',board='guild',rank=3})
assert(replies[#replies-1].command=='adminTitleGranted' and replies[#replies-1].args.ok)
package.loaded['WinterHome/WH_Store']=nil;package.loaded['WinterHome/WH_Progress']=nil
W=require 'WinterHome/WH_Progress'
assert(W.honor(target).titles['admin:'..W.week()..':guild:3'])
print('PASS grant command spoof rejection, online target sync, offline known-account grant and persistence')
-- Exercise the real client menu and confirmation, rather than source matching.
function isServer()return false end
function isClient()return true end
local current=admin;function getSpecificPlayer()return current end
function getText(k)return k end
Events=setmetatable({},{__index=function(t,k)local e={Add=function()end};rawset(t,k,e);return e end})
local requests={};package.loaded['MewrenActivity/MAC_Transport']={registerClient=function()end,send=function(_,_,c,a)requests[#requests+1]={command=c,args=a}end}
local menu
ISContextMenu={get=function()menu={options={},addOption=function(self,label,_,callback)local o={label=label,callback=callback};table.insert(self.options,o);return o end};return menu end}
package.loaded['ISUI/ISContextMenu']=true;package.loaded['ISUI/ISModalDialog']=true
local modal
ISModalDialog={new=function(_,_,_,_,_,text,_,_,callback)modal={text=text,callback=callback,initialise=function()end,addToUIManager=function()end};return modal end}
package.path=base..'client/?.lua;'..package.path
local H=require 'WinterHome/WH_HonorClient'
local button={getAbsoluteX=function()return 0 end,getAbsoluteY=function()return 0 end,getHeight=function()return 26 end,getIsVisible=function()return true end}
H.adminTitleMenu(button,'target','add');assert(requests[#requests].args.action=='add')
H.receive('WinterHomeProgress','adminTitles',{ok=true,username='target',action='remove',titles={},catalog={}});assert(menu==nil,'late response for another action must not replace the menu')
H.receive('WinterHomeProgress','adminTitles',{ok=true,username='target',action='add',catalog={{board='kills',rank=1,name='configured',enabled=true},{board='guild',rank=1,name='owned',enabled=true,owned=true}}})
assert(#menu.options==2 and not menu.options[1].notAvailable and menu.options[2].notAvailable)
menu.options[1].callback();assert(modal)
local n=#requests;modal.callback(nil,{internal='NO'});assert(#requests==n)
modal.callback(nil,{internal='YES'});assert(requests[#requests].command=='grantTitle' and requests[#requests].args.board=='kills' and requests[#requests].args.rank==1)
current=normal;n=#requests;modal.callback(nil,{internal='YES'});H.adminTitleMenu(button,'target','add');assert(#requests==n)
print('PASS real client add menu, server catalog ownership flags, native confirmation, action-race guard and live admin-role recheck')
