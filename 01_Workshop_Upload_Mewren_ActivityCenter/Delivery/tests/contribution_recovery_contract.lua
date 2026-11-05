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

local recoveryPoll;local recoveryStarts={}
Events.OnServerStarted={Add=function(fn)recoveryStarts[#recoveryStarts+1]=fn end}
package.loaded['MewrenActivity/MAC_ConfigScheduler']={register=function(id,interval,phase,run)
 if id=='guild_contribution_recovery' then assert(interval()==15000);recoveryPoll=run end
end}
local C=require 'MewrenActivity/Tasks/MAT_Core'
local Store=require 'WinterHome/WH_Store'
local legacy='legacy_'..officer.name:gsub('.',function(c)return string.format('%02x',string.byte(c))end)
world[G.DATA_KEY]={guilds={[guild.name]={progressId='guild_1',reputation=2000,contributions={
 owner={total=100,available=70,weekly=0,week=G.weekKey()},
 [legacy]={total=200,available=160,weekly=33,week=G.weekKey()}
}}}}
-- Simulate a player who already earned 20 after the faulty migration and spent 7.
local saved=Store.load('contribution_guild_1_'..officer.steam,{value={total=20,available=13,weekly=20,week=G.weekKey(),donationDay=tonumber(G.dayKey())-1}})
Store.save('contribution_guild_1_'..officer.steam,saved)
local roleIndex=Store.load('contribution_roles_guild_1',{users={}})
roleIndex.users[officer.name]={username=officer.name,key='contribution_guild_1_'..officer.steam,legacyId=officer.steam}
Store.save('contribution_roles_guild_1',roleIndex)
require 'MewrenGuild/MewrenGuild_Backend';local S=MewrenGuildServer
local W=require 'WinterHome/WH_Progress'
local function send(p,cmd,args)at=at+1;S.process(p,cmd,args or {});return response end
owner.getAccessLevel=function()return 'admin'end;officer.getAccessLevel=function()return ''end
assert(send(owner,'sync').state.mine.me.available==70)
local m=world[G.DATA_KEY].guilds[guild.name]
assert(m.contributions.owner.available==70,'automatic seed must retain original data')
assert(m.contributions[legacy].available==160,'offline list must retain legacy record')
assert(send(officer,'sync').state.mine.me.available==0,'do not guess overlap or erase newly earned money')
local args={guild=guild.name,guildId=m.progressId,username=officer.name,steamId=officer.steam}
assert(not S.applyContributionRecovery(officer,args),'ordinary member must not repair balances')
local plan=assert(S.previewContributionRecovery(owner,args))
local source=assert(plan.sources[1]);assert(source.value.available==160)
local Contributions=require 'MewrenGuild/MewrenGuild_Contributions'
local function allocation(args,preview,source,token)
 local r=C.copy(args);r.accountVersion=2;r.mode='allocate_character';r.expectedSeq=preview.expectedSeq
 r.expectedPool=Contributions.signature(preview.pool);r.pool={total=0,available=0,weekly=0}
 r.sources={{key=source.key,signature=source.signature}};r.token=token;r.reason='reviewed independent character history and explicit shared-pool ownership'
 return r
end
local request=allocation(args,plan,source,'officer_history');request.pool={total=20,available=13,weekly=20};request.expectedSeq=plan.expectedSeq-1
local ok,why=S.applyContributionRecovery(owner,request);assert(not ok and why=='stale_recovery_plan')
assert(send(officer,'sync').state.mine.me.available==0)
request.expectedSeq=plan.expectedSeq
request.sources[1].signature='changed-source-sentinel'
local altered,code=S.applyContributionRecovery(owner,request);assert(not altered and code=='source_changed')
request.sources[1].signature=source.signature
local wrong=C.copy(request);wrong.guildId='wrong_guild'
local wrongOk,wrongCode=S.applyContributionRecovery(owner,wrong);assert(not wrongOk and wrongCode=='recovery_identity_changed')
-- Read-only export contains BOTH balances and does not write any source ledger.
local before={};for path,raw in pairs(files)do if path:sub(1,11)=='WinterHome/'then before[path]=raw end end
local indexPath=S.exportContributionRecovery();local index=J.decode(files[indexPath]);assert(#index.files==1)
local export=J.decode(files[index.files[1]])
assert(export.contributions[legacy].available==160 and export.ledgers['contribution_guild_1_'..officer.steam].characters[Contributions.legacyKey(officer.name):sub(8)].value.available==0)
for path,raw in pairs(before)do assert(files[path]==raw,'diagnostics must not rewrite source data')end
local rep=send(officer,'sync').state.mine.reputation;local activity=S.weeklyActivity(officer)
assert(S.applyContributionRecovery(owner,request))
local state=send(officer,'sync').state
assert(state.mine.me.total==220 and state.mine.me.available==173 and state.mine.me.weekly==20)
assert(state.mine.reputation==rep and S.weeklyActivity(officer)==activity,'restoration must not reissue reputation/activity')
assert(m.contributions[legacy].available==160,'old source remains available for audit')
assert(S.applyContributionRecovery(owner,request));assert(send(officer,'sync').state.mine.me.available==173)
files['MewrenGuild/MewrenGuildShop.txt']='restored\tBase.TestItem\t1\t3\t2\t10\n'
assert(send(officer,'buy',{id='restored'}).ok);assert(send(officer,'sync').state.mine.me.available==170)
assert(S.applyContributionRecovery(owner,request));assert(send(officer,'sync').state.mine.me.available==170)
print('PASS real guild repair: old160 + new13 =173, previous spending preserved, recovery/shop replay cannot duplicate, no reputation/activity regrant')
-- Fresh unresolved member must stay under the original username until binding.
local newcomer={name='newcomer',steam='76561198010000044',coins=1000,getUsername=owner.getUsername,isDead=owner.isDead,getInventory=owner.getInventory,inventory=owner.inventory}
guild:addPlayer(newcomer.name);m.contributions[newcomer.name]={total=80,available=65,weekly=0,week=G.weekKey()}
assert(not W.accountForName(newcomer.name));send(owner,'sync')
assert(m.contributions[newcomer.name].available==65)
assert(m.contributions['legacy_'..newcomer.name:gsub('.',function(c)return string.format('%02x',string.byte(c))end)]==nil)
assert(send(newcomer,'sync').state.mine.me.available==65)
assert(send(newcomer,'donate').ok);assert(send(newcomer,'sync').state.mine.me.available==75)
print('PASS unresolved/offline member list never moves or zeroes the old balance; later Steam binding seeds old money before a new donation')
-- Restart: both ModData and persisted receipts survive, and stale original rows remain uncounted.
for _,name in ipairs({'WinterHome/WH_Store','WinterHome/WH_Progress','WinterHome/WH_Rewards','MewrenGuild/MewrenGuild_Backend','MewrenGuild/MewrenGuild_Contributions','MewrenGuild/MewrenGuild_ContributionRecovery'})do package.loaded[name]=nil end
MewrenGuildServer=nil;require 'MewrenGuild/MewrenGuild_Backend';S=MewrenGuildServer
assert(send(officer,'sync').state.mine.me.available==170)
assert(S.applyContributionRecovery(owner,request));assert(send(officer,'sync').state.mine.me.available==170)
assert(send(owner,'sync').state.mine.me.available==70)
print('PASS restart keeps merged balance, consumed contribution and recovery idempotency; unaffected player remains unchanged')
-- A reviewed operator file uses the same guarded operation; no plan is generated automatically.
local Recovery=require 'MewrenGuild/MewrenGuild_ContributionRecovery'
assert(Recovery.applyFile(function()error('must not run')end)==nil)
files['MewrenGuild/Recovery/approved-contribution-merges.json']=J.encode({schemaVersion=1,approved=true,entries={request}})
local resultPath=Recovery.applyFile(function(entry)return S.applyContributionRecovery(owner,entry)end)
local result=J.decode(files[resultPath]);assert(result.entries[1].ok and result.entries[1].code=='already_recovered')
assert(send(officer,'sync').state.mine.me.available==170)
print('PASS reviewed recovery-file replay reports already_recovered without paying twice; diagnostic export is separate from active configuration')


-- Recovery is admin-triggered only: neither startup nor a periodic job applies money.
assert(recoveryPoll==nil,'contribution recovery must not register a scheduler poll')
local ids=world[G.DATA_KEY].guilds[guild.name]
local newLegacy='legacy_'..newcomer.name:gsub('.',function(c)return string.format('%02x',string.byte(c))end)
ids.contributions[newLegacy]={total=50,available=40,weekly=9,week=G.weekKey()}
local hotArgs={guild=guild.name,guildId=ids.progressId,username=newcomer.name,steamId=newcomer.steam}
local hot=assert(S.previewContributionRecovery(owner,hotArgs));local hotSource
for _,source in ipairs(hot.sources)do if not source.alreadyApplied then hotSource=source;break end end
assert(hotSource and hotSource.value.available==40)
local hotRequest=allocation(hotArgs,hot,hotSource,'newcomer_history')
local planFile='MewrenGuild/Recovery/approved-contribution-merges.json'
files[planFile]=J.encode({schemaVersion=1,approved=true,entries={hotRequest}})
local balanceBefore=send(newcomer,'sync').state.mine.me.available
recoveryStarts[#recoveryStarts-1]()
at=at+600
assert(send(newcomer,'sync').state.mine.me.available==balanceBefore,'placing a file/startup/time passing must not execute recovery')
assert(not send(officer,'recoveryRun',{confirmed=true}).ok)
assert(not S.runContributionRecoveryFile(officer))
assert(not send(owner,'recoveryRun',{}).ok)
assert(send(newcomer,'sync').state.mine.me.available==balanceBefore)
files[planFile]='{"schemaVersion":1'
assert(not send(owner,'recoveryRun',{confirmed=true}).ok)
assert(send(newcomer,'sync').state.mine.me.available==balanceBefore)
files[planFile]=J.encode({schemaVersion=1,approved=true,entries={hotRequest}})
assert(not send(owner,'recoveryRun',{confirmed=true}).ok,'rapid repeat operation must be throttled')
at=at+6
assert(send(owner,'recoveryRun',{confirmed=true}).ok)
assert(send(newcomer,'sync').state.mine.me.available==balanceBefore+40)
at=at+6;assert(send(owner,'recoveryRun',{confirmed=true}).ok)
assert(send(newcomer,'sync').state.mine.me.available==balanceBefore+40)
print('PASS admin-only manual live recovery: file placement/startup/time never pay; non-admin/unconfirmed/partial file rejected; confirmed click adds40 without restart; repeat click cannot duplicate')
at=at+6;assert(send(owner,'recoveryExport').ok)
assert(send(newcomer,'sync').state.mine.me.available==balanceBefore+40)
print('PASS admin may refresh read-only diagnostics online without any scheduled scan or money mutation')
-- Stale reviewed data produces a fresh diagnostic, never a guessed top-up.
guild:addPlayer(applicant.name);send(applicant,'sync');assert(send(applicant,'donate').ok)
local extraLegacy='legacy_'..applicant.name:gsub('.',function(c)return string.format('%02x',string.byte(c))end)
ids.contributions[extraLegacy]={total=9,available=8,weekly=0,week=G.weekKey()}
local extraArgs={guild=guild.name,guildId=ids.progressId,username=applicant.name,steamId=applicant.steam}
local extraPlan=S.previewContributionRecovery(owner,extraArgs);local extraSource
for _,source in ipairs(extraPlan.sources)do if not source.alreadyApplied then extraSource=source;break end end
assert(extraSource)
local rejected=allocation(extraArgs,extraPlan,extraSource,'stale_applicant');rejected.expectedSeq=extraPlan.expectedSeq-1
files[planFile]=J.encode({schemaVersion=1,approved=true,entries={rejected}})
local indexesBefore=0;for path in pairs(files)do if path:match('contributions%-.*%-index%.json$')then indexesBefore=indexesBefore+1 end end
local extraBefore=send(applicant,'sync').state.mine.me.available
at=at+6;assert(send(owner,'recoveryRun',{confirmed=true}).ok)
assert(send(applicant,'sync').state.mine.me.available==extraBefore)
local indexesAfter=0;for path in pairs(files)do if path:match('contributions%-.*%-index%.json$')then indexesAfter=indexesAfter+1 end end
assert(indexesAfter>=indexesBefore+2)
print('PASS stale manual plan preserves current balance and exports a fresh diagnostic online')

-- Distinct characters sharing one authenticated SteamID keep separate wallets.
local alt={name='officer_alt',steam=officer.steam,coins=1000,getUsername=owner.getUsername,isDead=owner.isDead,getInventory=owner.getInventory,inventory={items={},AddItem=owner.inventory.AddItem}}
guild:addPlayer(alt.name);ids.contributions[alt.name]={total=80,available=65,weekly=0,week=G.weekKey()}
local officerBefore=send(officer,'sync').state.mine.me.available
assert(send(alt,'sync').state.mine.me.available==65)
assert(send(alt,'donate').ok);assert(send(alt,'sync').state.mine.me.available==75)
assert(send(officer,'sync').state.mine.me.available==officerBefore)
assert(send(alt,'buy',{id='restored'}).ok);assert(send(alt,'sync').state.mine.me.available==72)
assert(send(officer,'sync').state.mine.me.available==officerBefore)
assert(send(officer,'donate').ok,'different characters sharing a SteamID each donate once')
officerBefore=officerBefore+10
assert(send(officer,'sync').state.mine.me.available==officerBefore)
assert(send(alt,'sync').state.mine.me.available==72)
for _,name in ipairs({'WinterHome/WH_Store','WinterHome/WH_Progress','WinterHome/WH_Rewards','MewrenGuild/MewrenGuild_Backend','MewrenGuild/MewrenGuild_Contributions','MewrenGuild/MewrenGuild_ContributionRecovery'})do package.loaded[name]=nil end
MewrenGuildServer=nil;require 'MewrenGuild/MewrenGuild_Backend';S=MewrenGuildServer
assert(send(alt,'sync').state.mine.me.available==72)
assert(send(officer,'sync').state.mine.me.available==officerBefore)
assert(not S.applyContributionRecovery(owner,{guild=guild.name,guildId=ids.progressId,username=alt.name,steamId=alt.steam,mode='add_disjoint'}))
print('PASS same Steam different characters: independent legacy import, donation recipient, spending and restart; old shared-wallet plans rejected')
-- Shared money is not owned by the first known login. Two authenticated roles
-- may be discovered at different times; claiming the pool requires review.
local Parts=require 'MewrenGuild/MewrenGuild_Contributions'
local pooled={progressId='guild_test',contributions={}}
local steam='76561198010000999'
local pooledKey='contribution_'..pooled.progressId..'_'..steam
local CurrentStore=require 'WinterHome/WH_Store'
local shared=CurrentStore.load(pooledKey,{value={total=10,available=10,weekly=10,week=G.weekKey(),donationDay=G.dayKey()}})
CurrentStore.save(pooledKey,shared)
assert(Parts.open(pooled,'charA',steam).available==0)
assert(Parts.open(pooled,'charB',steam).available==0)
local reviewed=Parts.preview(pooled,'charA',steam)
local transfer={accountVersion=2,mode='allocate_character',expectedRoleRevision=reviewed.roleRevision,expectedPoolRevision=reviewed.poolRevision,
 expectedRole=Parts.signature(reviewed.current),expectedPool=Parts.signature(reviewed.pool),pool={total=10,available=10,weekly=10},sources={},
 token='reviewed_pool_owner',reason='operator confirmed charA paid the historical donation; transfer pool once'}
Parts.creditDonation(pooled,'charB',steam,G.dayKey()+1,G.weekKey())
assert(Parts.apply(pooled,'charA',steam,transfer),'another role transaction must not invalidate this target or duplicate money')
assert(Parts.open(pooled,'charA',steam).available==10 and Parts.open(pooled,'charB',steam).available==10)
assert(CurrentStore.load(pooledKey,{}).value.available==0)
assert(Parts.apply(pooled,'charA',steam,transfer))
local conflict=C.copy(transfer);conflict.pool.available=9
local conflictOK,conflictCode=Parts.apply(pooled,'charA',steam,conflict);assert(not conflictOK and conflictCode=='recovery_token_conflict')
local changed=Parts.preview(pooled,'charA',steam)
local stale=C.copy(transfer);stale.token='stale_target';stale.expectedRoleRevision=changed.roleRevision;stale.expectedPoolRevision=changed.poolRevision
stale.expectedRole=Parts.signature(changed.current);stale.expectedPool=Parts.signature(changed.pool)
Parts.creditDonation(pooled,'charA',steam,G.dayKey()+1,G.weekKey())
local staleOK,staleCode=Parts.apply(pooled,'charA',steam,stale);assert(not staleOK and staleCode=='stale_recovery_plan')
print('PASS first-login cannot claim an unknown pool; atomic reviewed transfer conserves money; role/pool revisions reject target changes and allow independent alt operations')
