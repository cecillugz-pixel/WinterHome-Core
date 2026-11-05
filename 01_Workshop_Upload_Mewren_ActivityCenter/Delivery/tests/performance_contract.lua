local root=assert(arg[1]);local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'shared/?.lua;'..base..'server/?.lua;'..package.path
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local function copy(v)return J.decode(J.encode(v))end
local at=1793700000
function getTimestamp()return at end
function getTimestampMs()return at*1000 end
function isClient()return false end
function isServer()return true end
local configTick,command
Events={OnTickEvenPaused={Add=function(fn)configTick=fn end},OnClientCommand={Add=function(fn)command=fn end}}
local files,reads,writes,bytes={},0,{},0
package.loaded['MewrenActivity/Tasks/MAT_Config']={read=function(p)reads=reads+1;return files[p]end,write=function(p,s)files[p]=s;writes[#writes+1]=p;bytes=bytes+#s end}
package.loaded['MewrenActivity/Tasks/MAT_Core']={identity=function(p)return p.id end,copy=copy}
local function loadConfig(path)local f=assert(io.open(root..'/'..path));local v=J.decode(f:read('*a'));f:close();return v end
local cfg=loadConfig('01_Workshop_Upload_Mewren_ActivityCenter/ServerConfig/WinterHome/config.json')
local packs=loadConfig('03_Server_Config/MewrenGuild/WeeklyActivity/config.json')
local defs=require 'WinterHome/WH_TitleDefinitions';local titles={schemaVersion=1,titles=copy(defs.defaults)}
files['WinterHome/config.json']=J.encode(cfg);files['MewrenGuild/WeeklyActivity/config.json']=J.encode(packs);files['Titles/titles.json']=J.encode(titles)
local F=require 'WinterHome/WH_Config';F.reload(true);assert(configTick)
local Scheduler=require 'MewrenActivity/MAC_ConfigScheduler'
Scheduler.tick();reads=0
for i=1,1000 do F.reload() end
assert(reads==0,'cached consumers must not read configuration from disk')
local rev=F.revision;at=at+16;Scheduler.tick();assert(reads==3 and F.revision==rev)
reads=0;titles.titles.kills[1].name='热更新称号';files['Titles/titles.json']=J.encode(titles)
at=at+15;Scheduler.tick();assert(reads==3 and F.current.titles.kills[1].name=='热更新称号' and F.revision>rev)
print('PASS shared config scheduler: 1000 cached reads cause 0 disk reads; one 15-second job reads 3 files and applies live title changes')
local W=require 'WinterHome/WH_Progress';local Store=require 'WinterHome/WH_Store'
local players={}
for i=1,100 do
 players[i]={id=string.format('765611980%08d',i),name='player'..i,index=i,
  getUsername=function(p)return p.name end,isDead=function(p)return p.dead==true end,
  getOnlineID=function(p)return p.index end,getX=function(p)return p.x or 0 end,getY=function()return 0 end,getZ=function()return 0 end,
  getAccessLevel=function(p)return p.role or '' end,isInvisible=function(p)return p.hidden==true end}
end
local function each(visit)for _,p in ipairs(players)do visit(p)end end
W.sampleOnline(each,at);at=at+2;W.sampleOnline(each,at)
writes={};bytes=0;at=at+2;W.sampleOnline(each,at)
assert(#writes==1 and writes[1]:find('weeks_',1,true));local batchBytes=bytes
local data=Store.load('weeks',{});for _,p in ipairs(players)do assert(data.players[p.id].seconds==4)end
print('PASS 100-player online sample: 1 weekly snapshot write, '..batchBytes..' JSON bytes; all 100 time counters remain correct')
-- Even an observer error must synchronously flush the samples already accepted.
writes={};at=at+2
assert(not pcall(W.sampleOnline,function(visit)visit(players[1]);error('injected sample observer failure')end,at))
assert(#writes==1 and data.players[players[1].id].seconds==6)
writes={};W.kill(players[1]);assert(#writes==1 and data.players[players[1].id].kills==1)
local info={guildName='g',members={players[1].id}};W.reputation('g',100,info,'once')
writes={};W.updateGuildInfo('g',copy(info));assert(#writes==0)
W.updateGuildInfo('g',{guildName='renamed',members={players[1].id}});assert(#writes==1)
print('PASS observer failures flush accepted samples; kill/reputation writes remain immediate; unchanged guild sync causes no weekly rewrite')
local scans=0
function getOnlinePlayers()scans=scans+1;return {size=function()return #players end,get=function(_,i)return players[i+1]end}end
for i=1,3 do
 W.honor(players[i]);local h=Store.load('honor_'..players[i].id,{})
 h.titles.award={board='kills',rank=1,claimed=true,expires=at+200};h.equipped.title='award';Store.save('honor_'..players[i].id,h)
end
local honorCalls=0;local originalHonor=W.honor
W.honor=function(p)honorCalls=honorCalls+1;return originalHonor(p)end
local D=require 'WinterHome/WH_Display'
for i=1,50 do D.build(players[i]) end
assert(scans==1 and honorCalls<=151,'same-frame viewers must share online roster/title reconstruction')
print('PASS 50 simultaneous display viewers: '..scans..' native online-list scan, '..honorCalls..' honor copies (previous path: 50 scans, 5050 copies)')
players[2].hidden=true;assert(not D.build(players[1]).entries['2']);players[2].hidden=false
players[2].x=30;assert(not D.build(players[1]).entries['2']);players[2].x=0
players[3].role='admin';assert(W.removeTitle(players[3],players[2].name,'award'));assert(not D.build(players[1]).entries['2'])
titles.titles.kills[1].enabled=false;files['Titles/titles.json']=J.encode(titles);at=at+16;Scheduler.tick()
assert(not D.build(players[1]).entries['1'] and not D.build(players[1]).entries['3'])
titles.titles.kills[1].enabled=true;files['Titles/titles.json']=J.encode(titles);at=at+16;Scheduler.tick()
assert(D.build(players[1]).entries['1']);players[1].dead=true;assert(not D.build(players[1]).entries['1']);players[1].dead=false
at=at+201;assert(next(D.build(players[1]).entries)==nil)
print('PASS display cache invalidation: movement, concealment, death, admin revocation, hot-enabled/disabled titles and expiry remain authoritative')
local packets={};local guildQueries=0
package.loaded['MewrenActivity/MAC_Transport']={registerServer=function(_,fn)command=fn end,reply=function(p,m,c,a)packets[#packets+1]={p=p,command=c,args=a}end}
MewrenGuildServer={weeklyActivity=function()guildQueries=guildQueries+1;return 0 end}
require 'WinterHome/WH_Rewards'
command('WinterHomeProgress','displays',players[1],{})
assert(#packets==1 and packets[1].command=='displays' and guildQueries==0)
at=at+1;packets={};command('WinterHomeProgress','equip',players[1],{key='award'})
assert(#packets==1 and packets[1].args.request=='equip' and packets[1].args.packs==nil and guildQueries==0)
packets={};command('WinterHomeProgress','status',players[1],{})
assert(#packets==1 and #packets[1].args.packs==3 and guildQueries==1)
print('PASS display request produces exactly 1 packet; non-resource actions skip guild/pack collection; explicit status still returns all tiers')
-- Real client polling and result ownership with a minimal native event adapter.
package.path=base..'client/?.lua;'..package.path
function isServer()return false end
function isClient()return true end
local uiTick
Events.OnTick={Add=function(fn)uiTick=fn end};Events.OnServerCommand={Add=function()end};Events.OnGameStart={Add=function()end};Events.OnCreatePlayer={Add=function()end};Events.OnDisconnect={Add=function()end}
package.loaded['ISUI/ISContextMenu']=true
local sent={};package.loaded['MewrenActivity/MAC_Transport'].registerClient=function()end
package.loaded['MewrenActivity/MAC_Transport'].send=function(_,_,cmd)sent[#sent+1]=cmd end
function getSpecificPlayer()return players[1]end
function getText(k)return k end
local guildVisible=false
MewrenGuildClient={window={getIsVisible=function()return guildVisible end,visibleChildren=function()end}}
MewrenCharacterPanel={window={getIsVisible=function()return true end}}
MewrenLeaderboard={Window={getIsVisible=function()return true end}}
local H=require 'WinterHome/WH_HonorClient'
uiTick();assert(#sent==1 and sent[1]=='displays')
sent={};at=at+3;uiTick();assert(#sent==1 and sent[1]=='displays')
sent={};guildVisible=true;at=at+3;uiTick();assert(#sent==2 and sent[1]=='guildStatus' and sent[2]=='displays')
H.claimPending=true;H.packPending=true
H.receive('WinterHomeProgress','honor',{request='status',code='status_ready'})
assert(H.claimPending and H.packPending and H.claimCode==nil)
H.receive('WinterHomeProgress','honor',{request='equip',code='equipped'})
assert(H.claimPending and H.packPending and H.claimCode==nil)
H.receive('WinterHomeProgress','honor',{request='claimAll',code='claim_complete'})
assert(not H.claimPending and H.packPending and H.claimCode=='claim_complete')
H.receive('WinterHomeProgress','honor',{request='pack',code='already_claimed'})
assert(not H.packPending and H.claimCode=='claim_complete')
H.honor={week=10,revision=1};H.receive('WinterHomeProgress','displays',{session='test',sequence=1,serverTime=at,honor={week=11,revision=2}})
assert(H.claimCode==nil and H.honor.week==11)
print('PASS real client: resource polling only for visible guild; claim/pack states isolated; cross-week clears stale reward message')
