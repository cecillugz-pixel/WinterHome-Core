-- Regression for the native carrier boundary and loot/HUD lifecycle.
-- Pure Lua mocks the documented Java signatures, not the game's GPU or packets.
local source=ROOT..'/src/modules/npc/'
function instanceof(o,t) return o and o.kind==t end
local W=dofile(source..'shared/StationaryAnchor.lua')
local nativeRequire=require
local modules={['MewrenBandit/StationaryAnchor']=W}
function require(name) return modules[name] or {} end
local tag={version=W.VERSION,id='casino.npc.1',revision=2}
local object={kind='IsoMannequin',getModData=function()return {[W.KEY]=tag}end}
local normal={kind='IsoMannequin',getModData=function()return {}end}
local function container(parent,root)
    return {getParent=function()return parent end,getContainingItem=function()return root and {}end,
        getOutermostContainer=function()return root end}
end
local hidden=container(object);local nested=container(nil,hidden)
local ordinary=container(normal);local floor=container(nil)
local calls={}
function object:setOutlineHighlight(i,v) assert(v==false);calls.outline=(calls.outline or 0)+1 end
function object:setHighlightColor(i,r,g,b,a) assert(i==0 and b==1 and a==1);calls.color=(calls.color or 0)+1 end
function object:setHighlighted(i,v,once) assert(i==0 and once==false);calls.tint=v end
ISInventoryPage={GetFloorContainer=function()return floor end,OnObjectHighlighted=function(i,o,v)assert(o==object);calls.owner=v end}
local filter,registrations
Events={OnRefreshInventoryWindowContainers={Add=function(f)filter=f;registrations=(registrations or 0)+1 end}}
ISInventoryTransferAction={isValid=function()return 'base' end}
local function handler()return {shouldBeVisible=function()return true end,perform=function()return 'performed' end,handleJoypadContextMenu=function()return 'menu' end}end
ISLootWindowObjectControlHandler_MannequinWearAll=handler();ISLootWindowObjectControlHandler_MannequinSwitchOutfit=handler()
local P=dofile(source..'client/WorldPresentation.lua')
modules['MewrenBandit/WorldPresentation']=P
P.Install();P.Install();assert(registrations==1 and filter==P.FilterLoot)
assert(P.Locked(hidden) and P.Locked(nested) and not P.Locked(ordinary) and not P.Locked(nil))
local function button(c) return {inventory=c,setY=function(self,y)self.y=y end}end
local b1,b2,b3,b4=button(hidden),button(ordinary),button(nested),button(floor)
local removed={}
local page={onCharacter=false,player=0,backpacks={b1,b2,b3,b4},buttonPool={},buttonSize=40,
    containerButtonPanel={removeChild=function(_,b)removed[b]=true end},
    inventoryPane={inventory=hidden,lastinventory=nested},inventory=hidden,forceSelectedContainer=nested,
    selectedButton=b1,mouseOverButton=b3,coloredInv=hidden,mouseOverColoredContainer=object}
filter(page,'beforeFloor');assert(#page.backpacks==4)
filter(page,'buttonsAdded');assert(#page.backpacks==2 and page.backpacks[1]==b2 and page.backpacks[2]==b4)
assert(removed[b1] and removed[b3] and #page.buttonPool==2 and b2.y==-1 and b4.y==39)
assert(page.inventory==floor and page.inventoryPane.inventory==floor and page.inventoryPane.lastinventory==floor)
assert(not page.forceSelectedContainer and not page.selectedButton and not page.mouseOverButton and not page.coloredInv)
assert(not page.mouseOverColoredContainer)
filter(page,'buttonsAdded');assert(#page.buttonPool==2)
page.onCharacter=true;page.backpacks={b1};filter(page,'buttonsAdded');assert(#page.backpacks==1)
assert(ISInventoryTransferAction.isValid({srcContainer=hidden,destContainer=ordinary})==false)
assert(ISInventoryTransferAction.isValid({srcContainer=ordinary,destContainer=nested})==false)
assert(ISInventoryTransferAction.isValid({srcContainer=ordinary,destContainer=floor})=='base')
for _,h in ipairs({ISLootWindowObjectControlHandler_MannequinWearAll,ISLootWindowObjectControlHandler_MannequinSwitchOutfit})do
    assert(h.shouldBeVisible({object=object})==false and h.perform({object=object})==false and h.handleJoypadContextMenu({object=object})==false)
    assert(h.shouldBeVisible({object=normal}) and h.perform({object=normal})=='performed' and h.handleJoypadContextMenu({object=normal})=='menu')
end
assert(P.Highlight==nil, 'NPC tint implementation removed')
-- Real HUD source: only acquire/release custom tint on target transitions.
local now=0;local player={isDead=function()return false end};function getTimestampMs()return now end
function getSpecificPlayer()return player end;function getNumActivePlayers()return 1 end
function isIngameState()return true end;function isServer()return false end
function getPlayerScreenWidth()return 1000 end;function getPlayerScreenHeight()return 800 end
function getPlayerScreenLeft()return 0 end;function getPlayerScreenTop()return 0 end
UIFont={Small='small'};function getTextManager()return {MeasureStringX=function()return 80 end}end
local nop=function()end
ISButton={new=function()return setmetatable({},{__index=function()return nop end})end}
modules['MewrenIntegrated/NPC/UI']={Clip=function(v)return v end};Events.OnTick={Add=nop};Events.OnGameStart={Add=nop}
MewrenInteractionQuickAccess=nil
local H=dofile(ROOT..'/src/modules/world/client/QuickAccess.lua')
-- Use the real NPC resolver, not an invented tint callback.
local n={Client={Nearby=function()return {{id='npc1',name='npc',position={x=0,y=0}}}end,Body=function()return {getObject=function()return object end}end,RequestDialogue=nop},Localize=function(v)return v end}
modules['MewrenBandit/API']=n;modules['MewrenInteraction/QuickAccess']=H
function getText(k)return k end
function player:getX()return 0 end;function player:getY()return 0 end
local Q=dofile(source..'client/QuickAccess.lua')
local target=Q.Resolve(player,0);assert(target and not target.outline and not target.highlight)
H.Register('npc',function()return target end,nop)
H.Tick();assert(not calls.tint and not calls.outline);now=10;H.Tick();now=500;H.Tick();assert(not calls.outline)
target=nil;now=1000;H.Tick();assert(not calls.tint and not calls.owner)
-- Ordinary quick access providers keep their existing outline path.
local native={setOutlineHighlightCol=nop,setOutlineHighlight=function(_,i,v)calls.native=v end}
target={id='other',label='other',outline=native};now=1500;H.Tick();assert(calls.native);H.Hide(0);assert(not calls.native)
-- Model creation: the engine puts generated clothing into its inventory when
-- selecting a script. Simulate that native behavior to reproduce the defect.
local editorItem={id='editor'};local oldItem={id='generated'}
local function worn(rows)
    return {rows=rows,clear=function(self)self.rows={}end,size=function(self)return #self.rows end,
        get=function(self,i)return self.rows[i+1]end,setFromItemVisuals=function(self,visuals)
            for _,row in ipairs(visuals.rows) do self:setItem(row:getLocation(),row:getItem()) end
        end,setItem=function(self,loc,item)
            self.rows[#self.rows+1]={getLocation=function()return loc end,getItem=function()return item end}
        end}
end
local descWorn=worn({{getLocation=function()return 'Shirt'end,getItem=function()return editorItem end}})
local hv={getSkinTexture=function()return 'MaleBody01'end};local desc={isFemale=function()return false end,getHumanVisual=function()return hv end,getWornItems=function()return descWorn end,
    getItemVisuals=function(_,visuals)visuals.rows=descWorn.rows end}
ItemVisuals={new=function()return {rows={}}end}
modules['MewrenBandit/StationaryAppearance']={Build=function()return desc end}
modules['MewrenBandit/WorldPoses']=dofile(source..'shared/WorldPoses.lua')
local function buildNative()
    local data={};local w=worn({});local c={items={},clear=function(self)self.items={}end,AddItem=function(self,item)self.items[#self.items+1]=item end}
    local visual={copyFrom=function(_,v)assert(v==hv)end,setSkinTextureName=nop}
    return {kind='IsoMannequin',getModData=function()return data end,setSquare=nop,
        setMannequinScriptName=function(self,script)self.script=script;c.items={oldItem};w:setItem('Shirt',oldItem)end,
        getMannequinScriptName=function(self)return self.script end,getHumanVisual=function()return visual end,
        getContainer=function()return c end,getWornItems=function()return w end,
        setForwardIsoDirection=function(self,d)self.direction=d end,getForwardIsoDirection=function(self)return self.direction end,
        setDir=function(self,d)self.direction=d end,getDir=function(self)return self.direction end,
        rotate=function(self,d)self.direction=d end}
end
IsoMannequin={new=buildNative};IsoDirections={N='N',NE='NE',E='E',SE='SE',S='S',SW='SW',W='W',NW='NW'};function getSprite()return {}end;function getCell()return {}end
local Carrier=dofile(source..'server/WorldCarrier.lua')
for _,pose in ipairs({'pose01','chair1','hold_rifle'})do
    local d={id='casino.npc.1',pose=pose,appearanceRevision=2,position={x=1,y=2,z=0}}
    local man=Carrier.Create(d,{})
    assert(#man:getContainer().items==1 and man:getContainer().items[1]==editorItem)
    assert(man:getWornItems():size()==1 and man:getWornItems():get(0):getItem()==editorItem)
    assert(man:getMannequinScriptName()==modules['MewrenBandit/WorldPoses'].Resolve(pose,'Male01'))
    assert(W.Tag(man).pose==pose and W.Tag(man).appearanceFormat==W.APPEARANCE_FORMAT)
    assert(man.direction=='S');W.FixDirection(d,'E');Carrier.ApplyDirection(d,man);assert(man.direction=='E')
end
print('NPC button-only interaction, loot filtering, transfer guards and independent appearance contracts passed')
