local root=assert(arg[1]);local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'shared/?.lua;'..base..'server/?.lua;'..package.path
local files,world={},{};local at=1793635200
function getTimestamp()return at end
function getTimestampMs()return at*1000 end
function isClient()return false end
function isServer()return true end
function getText(key)return key end
Events=setmetatable({},{__index=function(t,k)local v={Add=function()end};rawset(t,k,v);return v end})
ModData={getOrCreate=function(key)world[key]=world[key] or {};return world[key]end}
local J=require 'MewrenActivity/Tasks/MAT_JSON'
package.loaded['MewrenActivity/Tasks/MAT_Config']={read=function(path)return files[path]end,write=function(path,raw)files[path]=raw end}
local Core=require 'MewrenActivity/Tasks/MAT_Core';Core.identity=function(p)return p.steam end
package.loaded['WinterHome/WH_Config']={reload=function()return {weeklyRewards={kills={},survival={},guild={}},packs={{threshold=1000,items={}},{threshold=2000,items={}},{threshold=3000,items={}}}}end}
package.loaded['MewrenActivity/MAC_Transport']={registerServer=function()end,reply=function()end}
local response
function sendServerCommand(p,m,c,args)if args and c=='state' then response=args end end
local online={}
function getPlayerFromUsername(name)return online[name]end
local function list(t)return {size=function()return #t end,get=function(_,i)return t[i+1]end}end
local owner={steam='76561198010000001',name='owner',coins=10000,dead=false}
local officer={steam='76561198010000002',name='officer',coins=10000}
local applicant={steam='76561198010000003',name='applicant',coins=10000}
for _,p in ipairs({owner,officer,applicant})do
 function p:getUsername()return self.name end
 function p:isDead()return self.dead==true end
 p.inventory={items={},AddItem=function(inv,t)local item={type=t};inv.items[#inv.items+1]=item;return item end}
 function p:getInventory()return self.inventory end
 online[p.name]=p
end
local guild={name='NativeGuild',owner=owner.name,players={officer.name},tag='WH'}
function guild:getName()return self.name end
function guild:getOwner()return self.owner end
function guild:setOwner(name)self.owner=name end
function guild:getPlayers()return list(self.players)end
function guild:getTag()return self.tag end
function guild:getTagColor()return nil end
function guild:syncFaction()end
function guild:addPlayer(name)for _,n in ipairs(self.players)do if n==name then return end end;self.players[#self.players+1]=name end
function guild:removePlayer(name)for i=#self.players,1,-1 do if self.players[i]==name then table.remove(self.players,i)end end end
function guild:setName(name)self.name=name end
Faction={getFactions=function()return list({guild})end,getFaction=function(name)if name==guild.name then return guild end end,
 getPlayerFaction=function(p)if guild.owner==p.name then return guild end;for _,n in ipairs(guild.players)do if n==p.name then return guild end end end,
 isAlreadyInFaction=function(name)return Faction.getPlayerFaction({name=name})~=nil end}
YeseMarketServer={PlayerData=function(p)return {coins=p.coins}end,
 Pay=function(p,n)if p.coins<n then return false end;p.coins=p.coins-n;return true end,
 AddCoins=function(p,n)p.coins=p.coins+n end,SyncInventoryAdd=function()end}
function getScriptManager()return {FindItem=function()return {}end}end
function getFileReader(path)
 local raw=files[path];if not raw then return nil end;local lines={};for line in (raw..'\n'):gmatch('(.-)\n')do lines[#lines+1]=line end;local i=0
 return {readLine=function()i=i+1;return lines[i]end,close=function()end}
end
function getFileWriter(path)return {write=function(_,raw)files[path]=raw end,close=function()end}end
require 'MewrenGuild/MewrenGuild_Shared';local G=MewrenGuild;package.loaded.MewrenGuild_Shared=G
require 'MewrenGuild/MewrenGuild_Backend';local S=MewrenGuildServer
local W=require 'WinterHome/WH_Progress'
local function send(p,cmd,args)at=at+1;S.process(p,cmd,args or {});assert(response);return response end
local st=send(owner,'sync');assert(st.state.mine.name=='NativeGuild' and st.state.mine.level==1)
send(officer,'sync');send(applicant,'sync')
local before=owner.coins
assert(send(owner,'donate').ok);assert(owner.coins==before-100)
st=send(owner,'sync');assert(st.state.mine.me.total==10 and st.state.mine.me.available==10 and st.state.mine.me.weekly==10 and st.state.mine.reputation==100 and st.state.weeklyActivity==100)
assert(not send(owner,'donate').ok);assert(owner.coins==before-100)
-- Reconnected native object with the same login name retains its daily receipt.
local replacement=setmetatable({name='owner',steam=owner.steam,coins=owner.coins},{__index=owner})
assert(not send(replacement,'donate').ok)
-- Reconstruction preserves receipt and contributions.
MewrenGuildServer=nil;package.loaded['MewrenGuild/MewrenGuild_Backend']=nil;require 'MewrenGuild/MewrenGuild_Backend';S=MewrenGuildServer
assert(not send(owner,'donate').ok);assert(send(owner,'sync').state.mine.me.total==10)
print('PASS actual guild donation: 100 -> 10 contribution + 100 reputation, once per character/day, reboot and same-character reconnect protected')
for i,threshold in ipairs(G.LEVEL_REPUTATION)do assert(G.level(threshold)==i and G.cap(threshold)==5+(i-1)*3 and G.bonus(threshold)==i*3);if i>1 then assert(G.level(threshold-1)==i-1)end end
assert(G.level(999999)==10)
assert(S.addReputation(owner,3400,'growth-test'));st=send(owner,'sync');assert(st.state.mine.level==2 and st.state.weeklyActivity==3500)
assert(S.addReputation(owner,3400,'growth-test'));assert(send(owner,'sync').state.weeklyActivity==3500)
print('PASS all ten cumulative level thresholds/caps/bonuses, server reputation idempotence and weekly 1:1 activity')
assert(send(applicant,'apply',{guild=guild.name}).ok)
assert(not send(officer,'approve',{user=applicant.name}).ok)
assert(send(owner,'setRank',{user=officer.name,role='officer'}).ok)
assert(send(officer,'approve',{user=applicant.name}).ok);assert(G.isMember(guild,applicant.name))
assert(not send(applicant,'setRoles',{id='officerKick',enabled=true}).ok)
assert(send(owner,'setRoles',{id='officerKick',enabled=true}).ok)
-- Hot-loaded catalog, available contribution consumption does not reduce total.
files['MewrenGuild/MewrenGuildShop.txt']='test\tBase.TestItem\t1\t3\t1\t4\n'
assert(send(owner,'buy',{id='test'}).ok)
st=send(owner,'sync');assert(st.state.mine.me.total==10 and st.state.mine.me.available==7 and #owner.inventory.items==1)
assert(not send(owner,'buy',{id='test'}).ok)
files['MewrenGuild/MewrenGuildShop.txt']='broken catalog'
assert(not send(owner,'buy',{id='test'}).ok);assert(#G.SHOP==1)
-- Owner may transfer to an offline native member; non-owners cannot.
online[officer.name]=nil
assert(not send(applicant,'transferOwner',{user=officer.name,expectedOwner=owner.name,confirm=true}).ok)
assert(send(owner,'transferOwner',{user=officer.name,expectedOwner=owner.name,confirm=true}).ok);assert(guild.owner==officer.name)
assert(not send(owner,'setRank',{user=applicant.name,role='officer'}).ok)
print('PASS actual guild applications, role permissions, hot-updated shop/limits/contribution accounting and offline native Faction ownership transfer')
at=at+86400;assert(send(owner,'donate').ok)
st=send(owner,'sync');assert(st.state.mine.me.total==20 and st.state.mine.me.available==17)
print('PASS Beijing daily donation reset; prior available and cumulative contributions preserved')
assert(send(officer,'rename',{name='NewGuild',expectedCost=500}).ok)
local boards=W.snapshot(officer);assert(boards.weeklyGuild.selfRow.guildName=='NewGuild' and boards.weeklyGuild.selfRow.owner==officer.name)
local repBefore=send(officer,'sync').state.mine.reputation
assert(send(applicant,'leave').ok)
local previous=W.week();at=W.ends(previous);W.rotate()
assert(W.honor(owner).badges.guildTop3==1 and W.honor(officer).badges.guildTop3==1 and W.honor(applicant).badges.guildTop3==0)
local after=send(owner,'sync').state
assert(after.mine.reputation==repBefore and after.weeklyActivity==0 and after.mine.me.total==20 and after.mine.me.weekly==0)
print('PASS native guild rename/owner change keep weekly self row, exiting members are excluded at freeze, permanent reputation/contribution survive weekly reset')
