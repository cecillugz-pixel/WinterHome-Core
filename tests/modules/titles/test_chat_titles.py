"""Event-driven title transport and optional chat provider regression (offline)."""
from pathlib import Path
from test_title_align import run_lua
ROOT = Path(__file__).resolve().parents[3]
def load(path):
    return 'assert(load(' + repr((ROOT/path).read_text()) + '))()\n'

def preload(path, module):
    return "package.preload[" + repr(module) + "]=function()return assert(load(" + repr((ROOT/path).read_text()) + "))() end\n"

def server():
    run_lua(r'''
local now=100
getTimestamp=function()return now end
isClient=function()return false end
local headers,broadcasts,reads,rosters={}, {},0,0
local honors={a={equipped={title='one'},titles={one={board='kills',rank=1,claimed=true,expires=200}}}}
local function player(name,id)
 return {getUsername=function()return name end,account=id}
end
local a,alt,b=player('Alice','a'),player('Alt','a'),player('Bob','b')
local list={a,alt,b}
getOnlinePlayers=function()
 rosters=rosters+1
 return {size=function()return #list end,get=function(_,i)return list[i+1]end}
end
local W={accountForName=function(n)return ({Alice='a',Alt='a',Bob='b'})[n]end,
 publicHonorForId=function(id)reads=reads+1;return honors[id]end}
W.bind=function(p)WinterHomeChatTitlesServer.join(p,p.account);return p.account end
local cfg={titles={kills={{name='King',enabled=true,bonus=0.1}}}}
package.preload['WinterHome/WH_Progress']=function()return W end
package.preload['WinterHome/WH_Config']=function()return {reload=function()return cfg end}end
package.preload['MewrenActivity/MAC_Transport']=function()return {isLocal=function()return false end}end
sendServerCommand=function(module,command,args)
 assert(module=='WinterHomeProgress' and command=='chatTitles')
 broadcasts[#broadcasts+1]=args
end
''' + "getText=function(key)return key end\n" + preload('src/modules/titles/shared/WH_TitleDefinitions.lua', 'WinterHome/WH_TitleDefinitions') + load('src/modules/titles/server/WH_ChatTitlesServer.lua') + r'''
local S=WinterHomeChatTitlesServer
S.join(a,'a');assert(#broadcasts==1 and broadcasts[1].entries.Alice.rank==1)
local initialReads=reads
for i=1,1000 do S.join(a,'a')end
assert(#broadcasts==1 and reads==initialReads and rosters==0,'steady binds: no roster/title reads or packets')
S.join(alt,'a');S.join(b,'b');assert(broadcasts[3].entries.Bob==false,'no title explicitly clears old login state')
local p=S.snapshot(a)
assert(p.entries.Alice and p.entries.Alt and not p.entries.Bob,'snapshot includes distant aliases regardless of world coordinates')
assert(p.definitions.kills[1].name=='King' and p.definitions.kills[1].bonus==nil,'public definitions only')
local cachedReads=reads;S.snapshot(a);assert(reads==cachedReads,'bootstrap reuses published public records, no ledger reads')
local before=rosters
-- Reproduce a live Kahlua runtime without global next.
local originalNext=next;next=nil
list={alt,b}
honors.a.titles.one.rank=2;S.changed('a',honors.a,a)
local delta=broadcasts[#broadcasts]
assert(delta.entries.Alice.rank==2 and delta.entries.Alt.rank==2 and not delta.entries.Bob,'notify the actor even if the roster omits them, plus account aliases')
assert(rosters==before+1,'roster traversed only by actual change')
list={a,alt,b}
honors.a.titles.one.revoked={};S.changed('a',honors.a)
assert(broadcasts[#broadcasts].entries.Alice==false,'revocation clears public state')
honors.a.titles.two={board='survival',rank=3,claimed=true,expires=200}
honors.a.equipped.title='two';S.changed('a',honors.a,a)
assert(broadcasts[#broadcasts].entries.Alice.board=='survival' and broadcasts[#broadcasts].entries.Alt.board=='survival','re-equip notifies actor and aliases')
honors.a.equipped={};S.changed('a',honors.a,a)
assert(broadcasts[#broadcasts].entries.Alice==false and broadcasts[#broadcasts].entries.Alt==false,'unequip broadcasts tombstones')
honors.a.equipped.title='one';next=originalNext
local oldReads,oldRosters=reads,rosters
S.configChanged({kills={{name='New',enabled=false}}})
assert(reads==oldReads and rosters==oldRosters,'config broadcast needs no player/ledger traversal')
assert(broadcasts[#broadcasts].definitions.kills[1].enabled==false)
honors.a.titles.one.revoked=nil;now=201
assert(not S.snapshot(a).entries.Alice,'expired ownership excluded from new snapshot')
local newAlice=player('Alice','b');S.join(newAlice,'b')
assert(broadcasts[#broadcasts].entries.Alice==false,'reused username/new session replaces prior account title')
print('event server: initial snapshot, constant-time steady binds, account aliases, revoke, config, expiry passed')
''')

def client():
    run_lua(r'''
local now=100
getTimestamp=function()return now end;getTimestampMs=function()return now*1000 end
isServer=function()return false end;isClient=function()return true end
local function ev()return {handlers={}}end
Events={OnTick=ev(),OnServerCommand=ev(),OnDisconnect=ev(),OnCreatePlayer=ev(),OnGameStart=ev(),OnMiniScoreboardUpdate=ev()}
for _,e in pairs(Events)do e.Add=function(fn)e.handlers[#e.handlers+1]=fn end end
local function trigger(e,...)for _,f in ipairs(e.handlers)do f(...)end end
package.preload['ISUI/ISContextMenu']=function()return {}end
local sends={}
package.preload['MewrenActivity/MAC_Transport']=function()return {registerClient=function()end,
 send=function(p,m,c,args)sends[#sends+1]={command=c,args=args} end}end
getText=function(s)return s end
local onlineId=-1
local own={getUsername=function()return 'Alice' end,getOnlineID=function()return onlineId end}
getSpecificPlayer=function()return own end
''' + 'local H=(function()\n' + (ROOT/'src/modules/progression/client/WH_HonorClient.lua').read_text() + '\nend)()\n' + r'''
package.preload['WinterHome/WH_HonorClient']=function()return H end
local tm={MeasureStringX=function(_,font,text)return #text*10 end,getFontHeight=function()return 18 end}
getTextManager=function()return tm end
''' + load('src/modules/titles/client/WH_ChatTitles.lua') + r'''
assert(not MMORPGChat,'Core tolerates absent chat')
trigger(Events.OnCreatePlayer,0);trigger(Events.OnGameStart)
trigger(Events.OnTick)
assert(#sends==0,'wait until the server assigns the online ID')
onlineId=42;trigger(Events.OnTick);trigger(Events.OnTick)
assert(#sends==1 and sends[1].command=='titles','one initial request even without MMORPGChat')
H.receive('WinterHomeProgress','titles',{})
now=101;trigger(Events.OnTick)
assert(#sends==1,'respect the retry interval while awaiting a valid snapshot')
now=102;trigger(Events.OnTick)
assert(#sends==2 and sends[2].command=='titles','recover a missed response during login')
local registrations=0
MMORPGChat={inlineProviders={},registerInlineProvider=function(id,fn)
 registrations=registrations+1;MMORPGChat.inlineProviders[id]=fn end}
trigger(Events.OnGameStart)
local provider=MMORPGChat.inlineProviders['WinterHome.equippedTitle']
local initialCount=#sends
now=100
local function packet()
 return {serverTime=now,chatTitles={
 entries={Alice={board='kills',rank=1,expiresAt=200},Bob={board='kills',rank=1,expiresAt=200}},
 definitions={kills={{name='称号',enabled=true},{name='新称号',enabled=true}}}}}
end
H.receive('WinterHomeProgress','titles',packet());assert(H.chatTitles.Bob and H.titleRevision)
for i=1,1000 do now=now+3;trigger(Events.OnTick) end
assert(#sends==initialCount,'idle ticks send no title traffic once the snapshot arrives')
now=100
local function equipReply(revision,rank,ok)
 H.receive('WinterHomeProgress','honor',{request='equip',ok=ok,serverTime=now,
  honor={revision=revision,equipped={title='equipped'},titles={
   equipped={board='kills',rank=rank,claimed=true,expires=200}}}})
end
equipReply(2,2,true)
assert(H.chatTitles.Alice.rank==2 and H.chatTitles.Bob.rank==1,'successful equip response refreshes only the local title without a broadcast')
local revision=H.titleRevision
equipReply(1,1,true);equipReply(2,1,false)
assert(H.chatTitles.Alice.rank==2 and H.titleRevision==revision,'old or unsuccessful equip replies do not change visible titles')
H.receive('WinterHomeProgress','titles',packet())
assert(H.chatTitles.Alice.rank==2 and H.titleRevision==revision,'duplicate initial response cannot replace the updated display')
MMORPGChat.needsRebuild=false
trigger(Events.OnGameStart)
assert(#sends==initialCount and registrations==1,'repeated lifecycle event does not request snapshot or register again')
assert(not provider({author='bob'},'font'),'no lowercase/display-name guessing')
assert(not provider({author='Bob',isServer=true},'font'),'server text has no borrowed card')
local item=provider({author='Bob'},'font');assert(item and item.width<=512 and item.height==22)
local texts,rects={},{}
local panel={drawRect=function(_,...)rects[#rects+1]={...}end,drawText=function(_,...)texts[#texts+1]={...}end}
item.draw(panel,10,20,item.width,item.height,0.5)
assert(#texts==1 and texts[1][1]=='称号' and texts[1][7]==0.5,'client paints using authoritative name and chat alpha')
assert(#rects==5 and texts[1][4]==1 and texts[1][5]==0.84,'rank color retained')
H.receive('WinterHomeProgress','chatTitles',{entries={Bob=false},serverTime=now})
assert(not provider({author='Bob'},'font'),'delta tombstone clears cache')
H.receive('WinterHomeProgress','chatTitles',{entries={Bob={board='kills',rank=1,expiresAt=101}},serverTime=now})
item=provider({author='Bob'},'font');local count=#texts;now=102
item.draw(panel,0,0,item.width,item.height,1)
assert(#texts==count and not provider({author='Bob'},'font'),'expiry handled locally without new packet')
H.receive('WinterHomeProgress','chatTitles',{entries={Bob={board='kills',rank=1,expiresAt=200}}})
H.receive('WinterHomeProgress','chatTitles',{definitions={kills={{name='New',enabled=false}}}})
assert(not provider({author='Bob'},'font'),'config disable needs no server player scan')
H.receive('WinterHomeProgress','chatTitles',{definitions={kills={{name=string.rep('称',32),enabled=true}}}})
item=provider({author='Bob'},'font');assert(item.width<=512)
item.draw(panel,0,0,item.width,item.height,1);assert(utf8.len(texts[#texts][1]),'whole UTF-8 truncation')
local far={getUsername=function()return 'Bob' end,getX=function()error('no world position lookup')end}
getOnlinePlayers=function()return {size=function()return 1 end,get=function()return far end}end
trigger(Events.OnMiniScoreboardUpdate);assert(H.chatTitles.Bob,'full native online list does not apply range filters')
getOnlinePlayers=function()return {size=function()return 0 end}end
local sent=#sends;trigger(Events.OnMiniScoreboardUpdate)
assert(H.chatTitles.Bob and #sends==sent,'partial/empty client player list must not erase server-authoritative title')
getOnlinePlayers=function()return {size=function()return 1 end,get=function()return far end}end
trigger(Events.OnMiniScoreboardUpdate);assert(provider({author='Bob'},'font'),'moving back into relevance needs no title re-request')
trigger(Events.OnDisconnect);assert(next(H.chatTitles)==nil and H.initialPlayer==nil)
onlineId=-1;trigger(Events.OnCreatePlayer,0);trigger(Events.OnGameStart);trigger(Events.OnTick)
assert(#sends==initialCount,'a new session waits for its own online ID')
onlineId=43
for i=1,8 do now=now+2;trigger(Events.OnTick) end
assert(#sends==initialCount+3,'unanswered bootstrap is retried only a bounded number of times')
MMORPGChat.inlineProviders={}
''' + load('src/modules/titles/client/WH_ChatTitles.lua') + r'''
assert(MMORPGChat.inlineProviders['WinterHome.equippedTitle'],'both load orders supported')
assert(#Events.OnTick.handlers==1,'no new polling loop')
print('event client: bootstrap, deltas, no periodic title traffic, exact identity, expiry, config, partial player lists, local reset and load order passed')
''')

def mutations():
    run_lua(r'''
isClient=function()return false end
getTimestamp=function()return 100 end
local ledgers,writes={},0
local S={characterKey=function(n)return n end,load=function(k,initial)
 ledgers[k]=ledgers[k] or initial;return ledgers[k]end,
 save=function(k,h)h.seq=(h.seq or 0)+1;writes=writes+1 end}
local C={identity=function(p)return p.id end}
package.preload['WinterHome/WH_Store']=function()return S end
package.preload['MewrenActivity/Tasks/MAT_Core']=function()return C end
local joins,changes=0,0
WinterHomeChatTitlesServer={join=function(p,id)assert(id=='account');joins=joins+1 end,
 changed=function(id,h,actor)
  assert(id=='account')
  if h.equipped.title then assert(actor and actor:getUsername()=='Alice','equip forwards the authenticated actor') end
  changes=changes+1
 end}
''' + 'local W=(function()\n' + (ROOT/'src/modules/progression/server/WH_Progress.lua').read_text() + '\nend)()\n' + r'''
W.titleDefinition=function()return {enabled=true}end
local p={id=nil,getUsername=function()return 'Alice' end,getAccessLevel=function()return 'admin' end}
assert(W.bind(p)==nil and joins==0,'pending identity does not publish')
p.id='account';W.bind(p);assert(joins==1,'first successful existing bind invokes join')
local h=S.load('honor_account',{equipmentVersion=2,equipped={},titles={
 one={board='kills',rank=1,claimed=true,expires=200},two={board='kills',rank=2,claimed=true,expires=200}}})
assert(W.equip(p,'one'));assert(changes==1)
local before=writes;assert(W.equip(p,'one'));assert(changes==1 and writes==before,'repeat equip causes neither disk write nor notification')
assert(W.equip(p,'two'));assert(changes==2 and h.equipped.title=='two')
assert(W.removeTitle(p,'Alice','two'));assert(changes==3 and not h.equipped.title,'real revoke reaches notification after committed save')
assert(W.removeTitle(p,'Alice','two'));assert(changes==3,'repeat revoke does not notify')
print('real progression hooks: pending identity, equip, switch, revoke and no-op operations passed')
''')

if __name__=='__main__':
    server()
    client()
    mutations()
