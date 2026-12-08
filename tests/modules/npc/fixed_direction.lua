-- Execute production direction, NPC server, admin command and proximity modules.
local src=ROOT..'/src/modules/npc/'
local noop=function()end
function isServer()return true end
function isClient()return false end
IsoDirections={N='N',NE='NE',E='E',SE='SE',S='S',SW='SW',W='W',NW='NW'}
function instanceof(o,t)return o and o.kind==t end
local W=dofile(src..'shared/StationaryAnchor.lua')
local P=dofile(src..'shared/WorldPoses.lua')
local data={};local turns=0;local loaded=true;local objects={}
local square={getObjects=function()return {size=function()return #objects end,get=function(_,i)return objects[i+1]end}end}
local body={kind='IsoMannequin',getModData=function()return data end,getSquare=function()return square end,
    direction='NW',getForwardIsoDirection=function(self)return self.direction end,
    rotate=function(self,d)turns=turns+1;self.direction=d end}
function getCell()return {getGridSquare=function()if loaded then return square end end}end
local mods={['MewrenBandit/StationaryAnchor']=W,['MewrenBandit/WorldPoses']=P,['MewrenBandit/StationaryAppearance']={}}
function require(name)return assert(mods[name],name)end
local Carrier=dofile(src..'server/WorldCarrier.lua');mods['MewrenBandit/WorldCarrier']=Carrier
local function player(admin,id,x,y)
    return {admin=admin,getX=function()return x end,getY=function()return y end,getZ=function()return 0 end,
        getUsername=function()return 'player'..id end,getOnlineID=function()return id end,isDead=function()return false end}
end
local a,b,admin=player(false,1,0,1),player(false,2,2,1),player(true,3,1,1)
local N={MODULE='npc',Admin=function(p)return p.admin end,Near=function()return true end,Localize=function(v)return v end,
    Copy=function(v)return v end,Config={interactRadius=3,interestRadius=64,ticketMS=1000},Stationary={protocol='test',retryMS=60000},
    Services={shop={onOpen=function()return {view='shop'}end}},ActionCatalog=function()return {{id='shop',service='shop',label='Shop'}}end,
    ValidName=function(v)return v end}
mods['MewrenBandit/API']=N;mods['MewrenBandit/SavedCarrier']={};mods['MewrenBandit/StoryLibrary']={Catalog=function()return {}end}
mods['MewrenBandit/StoryServer']={sessions={},StartInteraction=function()return true end,Open=function()return false end,Invalidate=noop}
mods['MewrenBandit/CasinoStoryAccess']={allowed=function()return true end,visible=function()return true end,opened=noop}
mods['MewrenBandit/Presentation']={default='portrait',DefaultText=function()return 'hello' end}
mods['MewrenBandit/Appearance']={Default=function()return {}end};mods['MewrenBandit/NativeAppearance']={};mods['MewrenBandit/Story']={};mods['MewrenActivity/MAC_JSON']={}
Events={};for _,k in ipairs({'OnClientCommand','OnTick','OnZombieUpdate','LoadGridsquare'})do Events[k]={Add=noop}end
local serial=0;function getTimestampMs()return 1 end;function getRandomUUID()serial=serial+1;return tostring(serial)end
local last;function sendServerCommand(_,_,cmd,args)last={cmd=cmd,args=args}end
local S=dofile(src..'server/StationaryServer.lua');local Admin=dofile(src..'server/AdminServer.lua');mods['MewrenBandit/AdminServer']=Admin
local d={id='casino.npc.1',name='NPC',position={x=1,y=1,z=0},facing={x=2,y=1,z=0},faceOnUse=true,facingRevision=8,
    worldCarrierVersion=W.VERSION,appearanceRevision=2,pose='chair1',appearance={schema=2},lease=1,actions={{id='shop',service='shop',label='Shop'}}}
data[W.KEY]={version=W.VERSION,id=d.id,revision=2,pose='chair1',appearanceFormat=W.APPEARANCE_FORMAT}
objects={body};S.db={entries={[d.id]=d}};S.anchors={};S.presentation={};S.worldRetry={};S.snapshotTokens={}
Carrier.Place=function()error('direction-only edit must not recreate native carrier')end
assert(S.EnsureWorld(d)==body and d.direction=='NW' and not d.facing and not d.faceOnUse and turns==0)
assert(W.DirectionID({position={x=1,y=1},facing={x=2,y=1}})=='E')
assert(W.DirectionID({})=='S' and not W.ValidDirection('360') and not W.ValidDirection(false))
local edit={id=d.id,expectedLease=1,operation='update',name='NPC',actionIDs={'shop'},outfit='keep',direction='E'}
S.Command(N.MODULE,'admin',a,edit);assert(last.args.reason=='admin_required' and d.direction=='NW')
edit.direction='invalid';S.Command(N.MODULE,'admin',admin,edit);assert(last.args.reason=='invalid_direction' and d.direction=='NW')
for _,dir in ipairs(W.DIRECTIONS)do
    edit.direction=dir;edit.expectedLease=d.lease;local old=turns
    S.Command(N.MODULE,'admin',admin,edit)
    assert(d.direction==dir and body.direction==dir and d.pose=='chair1' and d.appearanceRevision==2)
    assert(turns==old+1);S.EnsureWorld(d);assert(turns==old+1)
    for _,p in ipairs({a,b})do
        S.Command(N.MODULE,'dialogue',p,{id=d.id,request=1,face=true,direction='S'})
        assert(last.cmd=='dialogue');assert(d.direction==dir and turns==old+1)
        S.Command(N.MODULE,'open',p,{id=d.id,action='shop',lease=d.lease,request=2,face=true,direction='S'})
        assert(last.cmd=='open');assert(d.direction==dir and turns==old+1)
    end
end
loaded=false;edit.direction='SE';edit.expectedLease=d.lease;local old=turns
S.Command(N.MODULE,'admin',admin,edit);assert(d.direction=='SE' and turns==old)
loaded=true;assert(S.EnsureWorld(d)==body and body.direction=='SE' and turns==old+1)
-- Relocation uses exact source/destination squares, keeps the same NPC ID and
-- config, and never touches the saved definition when placement fails.
local oldPos=d.position;local oldLease=d.lease;local oldAppearance=d.appearance;local oldActions=d.actions
local targetObjects={};local targetLoaded=true;local placed=0
local targetSquare={getObjects=function()return {size=function()return #targetObjects end,get=function(_,i)return targetObjects[i+1]end}end}
function getCell()return {getGridSquare=function(_,x,y,z)
    if x==math.floor(oldPos.x) then return square end
    if x==3 and targetLoaded then return targetSquare end
end}end
N.Position=function(pos)
    if type(pos)~='table' or type(pos.x)~='number' or type(pos.y)~='number' or type(pos.z)~='number' or pos.z~=math.floor(pos.z) then return nil end
    return {x=pos.x,y=pos.y,z=pos.z}
end
local move={operation='move',id=d.id,expectedLease=oldLease,position={x=3,y=1,z=0}}
S.Command(N.MODULE,'admin',a,move);assert(last.args.reason=='admin_required' and d.position==oldPos)
move.expectedLease=oldLease-1;S.Command(N.MODULE,'admin',admin,move);assert(d.position==oldPos and d.lease==oldLease)
move.expectedLease=oldLease
targetLoaded=false;S.Command(N.MODULE,'admin',admin,move);assert(last.args.reason=='move_load_both' and d.position==oldPos)
targetLoaded=true
Carrier.Place=function()error('simulated native publication failure')end
S.Command(N.MODULE,'admin',admin,move);assert(last.args.reason=='service_error' and d.position==oldPos and #objects==1)
local ticket={id=d.id};S.tickets.keep=ticket
local oldMap=S.MapCatalog()
Carrier.Place=function(candidate,sq,previous)
    assert(candidate~=d and candidate.id==d.id and candidate.position.x==3.5 and candidate.direction=='SE')
    assert(sq==targetSquare and previous==body)
    placed=placed+1;objects={};targetObjects={body}
    body.getSquare=function()return targetSquare end
    return body
end
S.Command(N.MODULE,'admin',admin,move)
assert(placed==1 and d.position.x==3.5 and d.position.y==1.5 and d.lease==oldLease+1)
assert(d.appearance==oldAppearance and d.actions==oldActions and d.pose=='chair1' and d.appearanceRevision==2)
assert(#objects==0 and #targetObjects==1 and S.Body(d.id) and S.tickets.keep==nil)
assert(S.MapCatalog()~=oldMap and S.MapCatalog().rows[1].position.x==3.5)
move.expectedLease=d.lease;S.Command(N.MODULE,'admin',admin,move);assert(placed==1 and d.lease==oldLease+1)
targetObjects={};local o,status=S.EnsureWorld(d);assert(not o and status=='missing')
-- Proximity resolver keeps interaction without exposing any outline/tint handle.
function isServer()return false end
mods['MewrenInteraction/QuickAccess']={buttons={},Register=noop,Block=noop}
N.Client={Nearby=function()return {d}end,Body=function()return {getObject=function()return body end}end}
function getText(k)return k end
local Q=dofile(src..'client/QuickAccess.lua');local t=Q.Resolve(a,0)
assert(t and t.id==d.id and not t.outline and not t.highlight)
N.Client.Body=function()return nil end;assert(not Q.Resolve(a,0))
print('Fixed direction: eight choices, admin authority, dialogue/service stability, unloaded save, missing carrier, button only passed')
