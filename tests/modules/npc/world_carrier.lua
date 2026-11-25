-- Pure Lua contract; intentionally does not simulate native rendering.
local square,objects
function getCell() return {getGridSquare=function() return square end} end
function instanceof(o,t) return o.kind==t end
local W=dofile(ROOT.."/src/modules/npc/shared/StationaryAnchor.lua")
local function mannequin(id,rev)
 local data={}
 if id then data[W.KEY]={version=W.VERSION,id=id,revision=rev} end
 return {kind="IsoMannequin",getModData=function()return data end,getSquare=function()return square end}
end
local d={id="casino.npc.1",position={x=1.5,y=2.5,z=0},appearanceRevision=2}
local body=mannequin(d.id,2)
local plain=mannequin()
local list={size=function()return #objects end,get=function(_,i)return objects[i+1]end}
square={getObjects=function()return list end}
objects={plain,body}
assert(W.Find(d)==body and W.Ready(d)==body)
local a=W.New(d);assert(a:getSquare()==square)
objects={plain};local o,s=W.Find(d);assert(not o and s=="missing" and not a:getSquare())
objects={body,mannequin(d.id,2)};o,s=W.Find(d);assert(not o and s=="duplicate")
objects={mannequin(d.id,1)};o,s=W.Ready(d);assert(not o and s=="appearance_pending")
square=nil;o,s=W.Find(d);assert(not o and s=="unloaded")
print("NPC world identity contract passed")
