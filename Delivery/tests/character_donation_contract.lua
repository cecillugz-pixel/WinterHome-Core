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
-- Regression fixture: different roles, same authenticated SteamID, two guilds.
officer.steam=owner.steam;guild.players={}
local other=setmetatable({name='OtherGuild',owner=officer.name,players={},tag='OT'},{__index=guild})
local factions={guild,other}
Faction.getFactions=function()return list(factions)end
Faction.getFaction=function(name)for _,f in ipairs(factions)do if f.name==name then return f end end end
Faction.getPlayerFaction=function(p)for _,f in ipairs(factions)do if f.owner==p.name then return f end;for _,n in ipairs(f.players)do if n==p.name then return f end end end end
Faction.isAlreadyInFaction=function(name)return Faction.getPlayerFaction({name=name})~=nil end
world[G.DATA_KEY]={guilds={
 [guild.name]={progressId='guild_1',reputation=1000,contributions={[owner.name]={total=200,available=120,weekly=0,week=G.weekKey()}},donations={[owner.name]=G.dayKey()}},
 [other.name]={progressId='guild_2',reputation=500,contributions={[officer.name]={total=80,available=70,weekly=0,week=G.weekKey()}},donations={[officer.name]=G.dayKey()-1}}
},dailyAccounts={[owner.name]=G.dayKey()}}
local Store=require 'WinterHome/WH_Store'
local old=Store.load('donation_'..owner.steam,{day=G.dayKey(),lastUsername=owner.name,lastGuild='guild_1'})
Store.save('donation_'..owner.steam,old)
local oldRaw=files['WinterHome/donation_'..owner.steam..'_1.json']
require 'MewrenGuild/MewrenGuild_Backend';local S=MewrenGuildServer
local function send(p,cmd,args)at=at+1;response=nil;S.process(p,cmd,args or {});assert(response);return response end
local primary=send(owner,'sync').state.mine;local secondary=send(officer,'sync').state.mine
assert(primary.dayDonated and not secondary.dayDonated,'shared Steam receipt must not mark an alt donated')
assert(primary.me.available==120 and secondary.me.available==70,'role histories must remain independent across guilds')
local mainCoins,altCoins=owner.coins,officer.coins
assert(not send(owner,'donate').ok)
assert(send(officer,'donate').ok);assert(owner.coins==mainCoins and officer.coins==altCoins-100)
assert(send(owner,'sync').state.mine.me.available==120)
assert(send(officer,'sync').state.mine.me.available==80)
assert(not send(officer,'donate').ok)
assert(send(owner,'sync').state.mine.reputation==1000 and send(officer,'sync').state.mine.reputation==600)
assert(files['WinterHome/donation_'..owner.steam..'_1.json']==oldRaw,'old shared receipt must remain untouched')
print('PASS actual same-Steam two-guild regression: primary already donated, alt independently pays100/earns10, only its guild receives100 reputation, both old balances preserved')
local function reboot()
 for _,name in ipairs({'WinterHome/WH_Store','WinterHome/WH_Progress','WinterHome/WH_Rewards','MewrenGuild/MewrenGuild_Backend','MewrenGuild/MewrenGuild_Contributions','MewrenGuild/MewrenGuild_ContributionRecovery'})do package.loaded[name]=nil end
 MewrenGuildServer=nil;require 'MewrenGuild/MewrenGuild_Backend';S=MewrenGuildServer;Store=require 'WinterHome/WH_Store'
end
reboot();assert(send(owner,'sync').state.mine.me.available==120);assert(send(officer,'sync').state.mine.me.available==80)
assert(not send(officer,'donate').ok and officer.coins==altCoins-100)
-- A new native object for the SAME role must retain its once/day receipt.
local replacement=setmetatable({name=officer.name,steam=officer.steam,coins=officer.coins},{__index=officer})
assert(not send(replacement,'donate').ok)
-- Switching guild is not a new role and cannot reset today's donation.
other.owner='offline-owner';guild:addPlayer(officer.name)
assert(not send(officer,'donate').ok)
at=at+86400
assert(not send(owner,'sync').state.mine.dayDonated and not send(officer,'sync').state.mine.dayDonated)
assert(send(owner,'donate').ok and send(officer,'donate').ok)
assert(send(owner,'sync').state.mine.me.available==130)
assert(send(officer,'sync').state.mine.me.available==10)
assert(world[G.DATA_KEY].guilds[other.name].contributions[officer.name].available==70,'old source must not be overwritten')
print('PASS independent character cooldown survives restart/reconnect and guild switching; next day both roles donate in the same guild with distinct reputation receipts')
-- A paid legacy pending receipt belongs only to its recorded character.
local pendingOwner=setmetatable({name='pending_owner',steam='76561198010000991',coins=9900,inventory={items={},AddItem=owner.inventory.AddItem}},{__index=owner})
local pendingAlt=setmetatable({name='pending_alt',steam=pendingOwner.steam,coins=10000,inventory={items={},AddItem=owner.inventory.AddItem}},{__index=owner})
local third=setmetatable({name='ReceiptGuild',owner=pendingOwner.name,players={pendingAlt.name},tag='RC'},{__index=guild});factions[#factions+1]=third
world[G.DATA_KEY].guilds[third.name]={progressId='guild_3',reputation=0,contributions={},donations={}}
local W=require 'WinterHome/WH_Progress';W.bind(pendingOwner);W.bind(pendingAlt)
local priorKey='legacy_'..pendingOwner.name:gsub('.',function(c)return string.format('%02x',string.byte(c))end)
local oldRole=Store.load('contribution_guild_3_'..pendingOwner.steam,{characterSchema=2,value={total=0,available=0,weekly=0,week=G.weekKey()},characters={[priorKey:sub(8)]={username=pendingOwner.name,value={total=0,available=0,weekly=0,week=G.weekKey()},revision=0,sources={},requests={}}}})
Store.save('contribution_guild_3_'..pendingOwner.steam,oldRole)
world[G.DATA_KEY].guilds[third.name].contributions[pendingOwner.steam]={total=0,available=0}
local receipt=Store.load('donation_'..pendingOwner.steam,{pending={username=pendingOwner.name,day=G.dayKey(),week=G.weekKey(),guild='guild_3',paid=true,info={guildName=third.name,members={pendingOwner.steam}}}})
Store.save('donation_'..pendingOwner.steam,receipt)
assert(not send(pendingAlt,'sync').state.mine.dayDonated)
assert(send(pendingAlt,'donate').ok and pendingAlt.coins==9900)
local Parts=require 'MewrenGuild/MewrenGuild_Contributions'
Parts.creditDonation(world[G.DATA_KEY].guilds[third.name],pendingOwner.name,pendingOwner.steam,G.dayKey(),G.weekKey())
S.addGuildReputation('guild_3',100,'donation:'..pendingOwner.steam..':'..G.dayKey(),receipt.pending.info)
assert(send(pendingOwner,'donate').ok and pendingOwner.coins==9900)
assert(send(pendingOwner,'sync').state.mine.me.available==10)
assert(send(pendingAlt,'sync').state.mine.me.available==10)
assert(send(pendingOwner,'sync').state.mine.reputation==200,'legacy replay must retain its original reputation token')
assert(not send(pendingOwner,'donate').ok)
owner.getAccessLevel=function()return 'admin'end
local Recovery=require 'WinterHome/WH_Recovery'
assert(Recovery.inspect(owner,pendingOwner,'donation').username==pendingOwner.name)
assert(Recovery.inspect(owner,pendingAlt,'donation').username==pendingAlt.name)
print('PASS legacy paid pending resumes only for its owner, sibling role is not blocked, no repeat debit/credit/reputation, admin recovery uses character-specific receipt')

local unmatched=Store.load('donation_76561198010000992',{day=G.dayKey(),pending={paid=true,day=G.dayKey(),guild='guild_3'}})
Store.save('donation_76561198010000992',unmatched)
local safe=Parts.donation('unrelated_role','76561198010000992')
assert(not safe.day and not safe.pending and unmatched.pending.paid,'unowned legacy receipt must not block or be claimed by an arbitrary alt')
print('PASS unowned legacy paid receipt remains intact and is never copied to an arbitrary character')

-- Steam is authentication only: an authenticated reconnection under a different
-- Steam identity for the SAME server login name does not choose a new wallet.
local changedAuth=setmetatable({name=officer.name,steam='76561198010000888',coins=officer.coins},{__index=officer})
assert(send(changedAuth,'sync').state.mine.me.available==10)
assert(not send(changedAuth,'donate').ok)
files['MewrenGuild/MewrenGuildShop.txt']='role	Base.TestItem	1	3	10	100\n'
assert(send(changedAuth,'buy',{id='role'}).ok)
assert(send(changedAuth,'sync').state.mine.me.available==7)
assert(send(owner,'sync').state.mine.me.available==130)
reboot()
assert(send(changedAuth,'sync').state.mine.me.available==7)
assert(not send(changedAuth,'donate').ok)
assert(files['WinterHome/contribution_guild_1_'..changedAuth.steam..'_0.json']==nil and files['WinterHome/contribution_guild_1_'..changedAuth.steam..'_1.json']==nil)
print('PASS role storage remains stable when authentication Steam changes: same balance/cooldown, spending survives reload, no new Steam wallet or sibling balance changes')
-- Existing isolated legacy rows are located by role name and referenced in
-- place, not copied or overwritten with an older raw-username snapshot.
local legacyPlayer=setmetatable({name='legacy_character',steam='76561198010000777',coins=1000,inventory={items={},AddItem=owner.inventory.AddItem}},{__index=owner})
local legacyGuild=setmetatable({name='LegacyGuild',owner=legacyPlayer.name,players={},tag='LG'},{__index=guild});factions[#factions+1]=legacyGuild
local m={progressId='guild_4',reputation=0,contributions={['76561198010000666']={total=0,available=0},[legacyPlayer.name]={total=10,available=10,week=G.weekKey(),weekly=0}},donations={}}
world[G.DATA_KEY].guilds[legacyGuild.name]=m
Parts=require 'MewrenGuild/MewrenGuild_Contributions'
local role=Parts.legacyKey(legacyPlayer.name):sub(8)
local oldLedger=Store.load('contribution_guild_4_76561198010000666',{characterSchema=2,value={total=0,available=0},characters={[role]={username=legacyPlayer.name,steamId='76561198010000666',value={total=100,available=87,weekly=10,week=G.weekKey()},revision=3,requests={},sources={}}}})
Store.save('contribution_guild_4_76561198010000666',oldLedger)
assert(send(legacyPlayer,'sync').state.mine.me.available==87)
assert(send(legacyPlayer,'buy',{id='role'}).ok)
assert(send(legacyPlayer,'sync').state.mine.me.available==84)
assert(oldLedger.characters[role].value.available==84)
assert(m.contributions[legacyPlayer.name].available==10,'legacy evidence must remain unchanged')
reboot();assert(send(legacyPlayer,'sync').state.mine.me.available==84)
assert(S.exportContributionRecovery())
print('PASS pre-index historical role remains accessible across authentication identity, old-row spending persists in place and stale legacy evidence is never added again')

local never=function()error('guild must not request or register Steam identity')end
Core.identity=never
W=require 'WinterHome/WH_Progress';W.bind=never;W.accountForName=never
getSteamIDFromUsername=never
local native=setmetatable({name='native_only',coins=1000,inventory={items={},AddItem=owner.inventory.AddItem}},{__index=owner})
local nf=setmetatable({name='NativeOnlyGuild',owner=native.name,players={},tag='NO'},{__index=guild});factions[#factions+1]=nf
assert(send(native,'sync').state.mine.me.available==0)
assert(send(native,'donate').ok and native.coins==900)
assert(send(native,'buy',{id='role'}).ok)
assert(send(native,'sync').state.mine.me.available==7 and send(native,'sync').state.mine.dayDonated)
assert(not send(native,'donate').ok)
assert(S.captureGuild(native).info.unresolved[1]==native.name)
assert(S.donationState(native).username==native.name)
S.addReputation(native,900,'native-test')
local cfg=package.loaded['WinterHome/WH_Config']
local oldReload=cfg.reload
cfg.reload=function()return {packs={{threshold=1000,items={{type='Base.TestItem',count=1}}}},weeklyRewards={}}end
local R=require 'WinterHome/WH_Rewards'
assert(R.packs(native)[1].unlocked)
assert(R.claimPack(native,1));assert(not R.claimPack(native,1))
local nativeAlt=setmetatable({name='native_alt',coins=1000,inventory={items={},AddItem=owner.inventory.AddItem}},{__index=owner});nf:addPlayer(nativeAlt.name)
assert(R.claimPack(nativeAlt,1))
local recovered=require 'WinterHome/WH_Recovery';assert(recovered.inspect(owner,native,'pack').username==native.name)
local packet
package.loaded['MewrenActivity/MAC_Transport'].reply=function(_,_,_,args)packet=args end
local handler;Events.OnClientCommand.Add=function(fn)handler=fn end
package.loaded['WinterHome/WH_Rewards']=nil;R=require 'WinterHome/WH_Rewards'
at=at+1;handler('WinterHomeProgress','guildStatus',native,{})
assert(packet and packet.ok and packet.honor==nil and packet.packs[1].claimed)
packet=nil;handler('WinterHomeProgress','pack',native,{tier=1})
assert(packet and not packet.ok and packet.code=='already_claimed' and packet.honor==nil,'guild polling must not throttle a reward action')
cfg.reload=oldReload
print('PASS guild view, donate, buy, capture, native cooldown and guild reward query/claim all succeed with Steam helpers forbidden; guild reply performs no honor authentication')
