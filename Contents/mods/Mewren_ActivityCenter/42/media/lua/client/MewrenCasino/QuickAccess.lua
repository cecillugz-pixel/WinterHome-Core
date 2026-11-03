if isServer() then return end
-- NPC offers the shared button host when present. Casino also owns an independent fallback.
local H=MewrenInteractionQuickAccess
if type(H)~="table" then H=require "MewrenCasino/QuickHostFallback" end
local Choices=require "MewrenInteraction/Choices"
local KG=KnoxGamble;local C=KG.Client
local Q={};C.proximityInteraction=true
MewrenCasinoQuickAccess=Q
local function capture()
 local context={mcQuick=true,rows={}}
 function context:addOption(label,target,fn,...)
  local row={label=label,target=target,fn=fn,args={...},mcQuick=true};self.rows[#self.rows+1]=row;return row
 end
 return context
end
function Q.Find(player,i)
 if i~=0 then return end -- Existing game windows address the primary local player.
 if C.activeWindow() then return end
 local cell=getCell();if not cell then return end
 local px,py,z=math.floor(player:getX()),math.floor(player:getY()),math.floor(player:getZ())
 local objects={}
 -- Only currently loaded cells within four tiles, twice per second; no world scan.
 for dx=-4,4 do for dy=-4,4 do
  local square=cell:getGridSquare(px+dx,py+dy,z)
  if square then local list=square:getObjects();for n=0,list:size()-1 do
   local object=list:get(n)
   if object and object.getSquare then objects[#objects+1]=object end
  end end
 end end
 table.sort(objects,function(a,b)
  local x,y=a:getSquare(),b:getSquare()
  local da=(player:getX()-x:getX()-.5)^2+(player:getY()-x:getY()-.5)^2
  local db=(player:getX()-y:getX()-.5)^2+(player:getY()-y:getY()-.5)^2
  if da==db then if x:getX()==y:getX() then return x:getY()<y:getY()end;return x:getX()<y:getX()end
  return da<db
 end)
 local groups={}
 for _,build in ipairs(C.interactionBuilders or {})do
  local context=capture();build(i,context,objects,false)
  for _,row in ipairs(context.rows)do
   local square=row.args[1]
   if row.fn and not row.notAvailable and square and square.getX then
    local id=square:getX()..","..square:getY()..","..square:getZ()
    local g=groups[id]
    if not g then g={id=id,square=square,actions={},distance=(player:getX()-square:getX()-.5)^2+(player:getY()-square:getY()-.5)^2};groups[id]=g end
    g.actions[#g.actions+1]=row
   end
  end
 end
 local best
 for _,g in pairs(groups)do if not best or g.distance<best.distance or (g.distance==best.distance and g.id<best.id)then best=g end end
 if best then best.label=#best.actions==1 and best.actions[1].label or getText("IGUI_MewrenCasino_GameTableInteract") end
 return best
end
function Q.Activate(player,i,t)
 local function run(row)
  local fresh=Q.Find(player,i);if not fresh or fresh.id~=t.id then return end
  for _,a in ipairs(fresh.actions)do if a.fn==row.fn and a.label==row.label then a.fn(a.target,unpack(a.args));return end end
 end
 if #t.actions==1 then run(t.actions[1])
 else
  t.valid=function()local fresh=Q.Find(player,i);return fresh and fresh.id==t.id end
  Choices.Open(player,i,t,run)
 end
end
H.Register("casino",Q.Find,Q.Activate)
H.Block("casino",function(player,i)return C.activeWindow()~=nil or Choices.panels[i]~=nil end)
return Q
