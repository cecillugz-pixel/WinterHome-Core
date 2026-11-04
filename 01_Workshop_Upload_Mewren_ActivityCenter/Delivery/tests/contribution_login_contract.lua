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

local identities=Core.identity
local players={owner,officer}
for i=3,12 do
 local p={name='loginmember'..i,steam=string.format('7656119802000%04d',i),coins=10000,getUsername=owner.getUsername,isDead=owner.isDead,getInventory=owner.getInventory}
 p.inventory={items={},AddItem=owner.inventory.AddItem};guild:addPlayer(p.name);players[#players+1]=p
end
local function fresh()
 files={};world={};response=nil;Core.identity=identities
 for _,p in ipairs(players)do p.coins=10000;p.inventory.items={}end
 local contrib={}
 for i,p in ipairs(players)do
  local key=i%2==0 and ('legacy_'..p.name:gsub('.',function(c)return string.format('%02x',string.byte(c))end)) or p.name
  contrib[key]={total=200+i,available=100+i,weekly=0,week=G.weekKey()}
 end
 world[G.DATA_KEY]={guilds={[guild.name]={progressId='guild_1',reputation=10000,contributions=contrib}}}
 files['MewrenGuild/MewrenGuildShop.txt']='first\tBase.TestItem\t1\t3\t2\t100\n'
 for _,name in ipairs({'WinterHome/WH_Store','WinterHome/WH_Progress','WinterHome/WH_Rewards','MewrenGuild/MewrenGuild_Backend','MewrenGuild/MewrenGuild_Contributions','MewrenGuild/MewrenGuild_ContributionRecovery'})do package.loaded[name]=nil end
 MewrenGuildServer=nil;require 'MewrenGuild/MewrenGuild_Backend'
 return MewrenGuildServer,world[G.DATA_KEY].guilds[guild.name],require('WinterHome/WH_Progress'),require('WinterHome/WH_Store')
end
local function request(S,p,cmd,args)at=at+1;S.process(p,cmd,args or {});return response end
for _,pending in ipairs({false,true})do
 local S,m,W=fresh()
 if pending then Core.identity=function()return nil,'steam_pending'end end
 request(S,owner,'sync') -- exact command sent automatically at OnGameStart/OnCreatePlayer
 if pending then for _,p in ipairs(players)do assert(m.contributions[p.steam]==nil)end end
 Core.identity=identities
 for i,p in ipairs(players)do assert(request(S,p,'sync').state.mine.me.available==100+i)end
 for i=#players,1,-1 do assert(request(S,players[i],'sync').state.mine.me.available==100+i)end
 print('PASS 12-member automatic login sync, first identity '..(pending and 'pending' or 'ready')..': 0 cleared balances, repeat/reverse login order stable')
end
local S,m,W,Store=fresh()
assert(not W.accountForName(owner.name))
assert(request(S,owner,'buy',{id='first'}).ok)
assert(#owner.inventory.items==1 and request(S,owner,'sync').state.mine.me.available==98)
assert(m.contributions[owner.name].available==101,'original balance must remain available for audit')
print('PASS first request purchase binds identity, imports old101 and persists debit3 before showing98')
S,m,W,Store=fresh();Core.identity=function()return nil,'steam_pending'end
local priorCoins=owner.coins
assert(not request(S,owner,'buy',{id='first'}).ok)
assert(not request(S,owner,'donate').ok)
assert(#owner.inventory.items==0 and owner.coins==priorCoins and m.contributions[owner.name].available==101)
assert(m.contributions[owner.steam]==nil)
Core.identity=identities
assert(request(S,owner,'donate').ok)
assert(request(S,owner,'sync').state.mine.me.available==111)
print('PASS pending identity blocks all contribution purchase/donation mutations; ready first donation inherits101 then adds10')
S,m,W,Store=fresh()
-- A divergent same-SteamID mirror must not be silently overwritten or summed.
m.contributions[owner.steam]={total=300,available=180,weekly=0,week=G.weekKey()}
local ledger=Store.load('contribution_guild_1_'..owner.steam,{value={total=0,available=0,weekly=0,week=G.weekKey()}})
Store.save('contribution_guild_1_'..owner.steam,ledger)
local shown=request(S,owner,'sync').state.mine.me
assert(shown.available==0,'different old snapshots require review, not a guessed amount')
local saved=Store.load('contribution_guild_1_'..owner.steam,{})
assert(saved.migrationMirror and saved.migrationMirror.value.available==180 and saved.migrationMirror.canonicalValue.available==0 and m.contributions[owner.name].available==101)
assert(saved.value.available==0)
local backupSeq=saved.seq;request(S,owner,'sync');assert(saved.seq==backupSeq)
local Contributions=require 'MewrenGuild/MewrenGuild_Contributions'
local preview=Contributions.preview(m,owner.name,owner.steam);local mirrorSource
for _,source in ipairs(preview.sources)do if source.key=='steam-mirror:'..owner.steam then mirrorSource=source end end
assert(mirrorSource and mirrorSource.reviewOnly and mirrorSource.value.available==180)
assert(S.exportContributionRecovery())
print('PASS divergent old same-account snapshot archived once before replacement; no blind summing or unbounded history growth')
