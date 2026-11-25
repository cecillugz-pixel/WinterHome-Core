-- Execute the real saved-catalog and rendering code with native API mocks.
local src=ROOT..'/src/modules/npc/'
local noop=function()end
function isServer()return true end
function isClient()return false end
local N={MODULE='npc',Admin=function(p)return p.admin end,Near=function()return false end,Localize=function(v)return v end,
    Copy=function(v)return v end,Position=function(p)if type(p)=='table' and type(p.x)=='number' and type(p.y)=='number' and type(p.z)=='number' then return p end end,
    Config={interactRadius=3,interestRadius=64,ticketMS=1000},Stationary={protocol='test',retryMS=60000},Services={}}
local W=dofile(src..'shared/StationaryAnchor.lua');local P=dofile(src..'shared/WorldPoses.lua')
local mods={['MewrenBandit/API']=N,['MewrenBandit/StationaryAnchor']=W,['MewrenBandit/WorldPoses']=P,['MewrenBandit/WorldCarrier']={},['MewrenBandit/SavedCarrier']={},['MewrenBandit/StoryLibrary']={},['MewrenBandit/StoryServer']={Invalidate=noop}}
function require(name)return assert(mods[name],name)end
function getCell()return {getGridSquare=function()return nil end}end
Events={};for _,k in ipairs({'OnClientCommand','OnTick','OnZombieUpdate','LoadGridsquare'})do Events[k]={Add=noop}end
local count,last=0,nil
function sendServerCommand(_,_,cmd,args)count=count+1;last=args;assert(cmd=='snapshot')end
local S=dofile(src..'server/StationaryServer.lua')
local function player(i)return {getOnlineID=function()return i end,getUsername=function()return 'player'..i end}end
local a,b=player(1),player(2)
local d={id='casino.npc.1',name='NPC',position={x=9000,y=9000,z=0}}
S.db={entries={[d.id]=d},worldRemovedPosts={}};S.anchors={};S.presentation={};S.worldRetry={};S.snapshotTokens={};S.epoch='world';S.retiredCarriers={};S.retiredLegacy={}
S.Snapshot(a);assert(count==1 and #last.entries==0 and #last.mapMarkers==1 and last.mapMarkers[1].position.x==9000)
local first=S.MapCatalog();assert(first==S.MapCatalog());S.Snapshot(a);assert(count==1)
S.Snapshot(b);assert(count==2 and #last.mapMarkers==1)
-- A forced existing sync restores the map catalog after a client reset.
S.Snapshot(a,true);assert(count==3 and #last.mapMarkers==1)
d.name='Renamed';S.InvalidateMapMarkers();S.Snapshot(a);assert(count==4 and last.mapMarkers[1].name=='Renamed')
S.Snapshot(b);assert(count==5 and last.mapMarkers[1].name=='Renamed')
S.Remove(d.id);S.Snapshot(a);assert(count==6 and #last.mapMarkers==0)
-- Client renders the native size and color, retains labels when enabled,
-- clips to both viewports, and never saves or modifies user annotations.
local M=dofile(src..'client/MapMarkers.lua')
M.Replace({{id='one',name='NPC',position={x=20,y=20,z=0}},{id='one',name='dup',position={x=40,y=40,z=0}},
    {id='off',name='far',position={x=400,y=400,z=0}},{id='bad',name='bad',position={x='bad'}}})
assert(#M.rows==2)
local draw,orig={},0;local opts={Players=true,PlayerNames=true}
UIFont={Small='small'};function getTextManager()return {getFontHeight=function()return 12 end,MeasureStringX=function()return 24 end}end
local map={width=100,height=100,mapAPI={getBoolean=function(_,k)return opts[k]end,worldToUIX=function(_,x)return x end,worldToUIY=function(_,x,y)return y end},
    drawRect=function(_,...)draw[#draw+1]={...}end,drawTextCentre=function(_,...)draw[#draw+1]={...}end}
ISWorldMap={render=function()orig=orig+1 end};ISMiniMapInner={render=function()orig=orig+1 end}
mods['ISUI/Maps/ISWorldMap']={};mods['ISUI/Maps/ISMiniMap']={}
M.Install();M.Install();ISWorldMap.render(map);assert(orig==1 and #draw==3)
assert(draw[1][1]==17 and draw[1][2]==17 and draw[1][3]==6 and draw[1][4]==6 and draw[1][6]==1 and draw[1][7]==.72)
assert(draw[3][1]=='NPC');draw={};opts.PlayerNames=false;ISMiniMapInner.render(map);assert(orig==2 and #draw==1)
opts.Players=false;draw={};M.Draw(map);assert(#draw==0)
opts.Players=true;M.Clear();M.Draw(map);assert(#draw==0)
print('NPC map: global unloaded catalog, cache, rename/delete, resync, both renderers, viewport, options passed')
