-- One title above each character. Uses the supplied Satou reference's native
-- name-coordinate convention without importing its unavailable server stub.
if isServer() and not isClient() then return end
require 'ISUI/ISUIElement'
local H=require 'WinterHome/WH_HonorClient'
local Layer=ISUIElement:derive('WinterHomeTitleLayer')
local targets,packet={},nil
local function rebuild()
 local data=H.displays
 if data==packet then return end
 packet=data;targets={}
 local byID={}
 local online=getOnlinePlayers and getOnlinePlayers()
 if online then for i=0,online:size()-1 do
  local p=online:get(i);byID[tostring(p:getOnlineID())]=p
 end end
 for id,entry in pairs(data and data.entries or {}) do
  local player=byID[id]
  local own=getSpecificPlayer(0)
  if not player and own and tostring(own:getOnlineID())==id then player=own end
  if player and entry.lines and entry.lines[1] then targets[#targets+1]={player=player,title=entry.lines[1]} end
 end
end
local function visible(viewer,target)
 if target:isDead() then return false end
 if target~=viewer then
  if target.isInvisible and target:isInvisible() or target.isDisguised and target:isDisguised() then return false end
  local dx,dy=target:getX()-viewer:getX(),target:getY()-viewer:getY()
  if dx*dx+dy*dy>400 or math.abs(target:getZ()-viewer:getZ())>1 then return false end
  local square=target:getCurrentSquare()
  if not square or not square:getCanSee(0) then return false end
 end
 return true
end
function Layer:render()
 rebuild()
 local viewer=getSpecificPlayer(0)
 if not viewer or not H.displays or getTimestampMs()-(H.displaysAt or 0)>7500 then return end
 local serverNow=H.displays.serverTime+math.max(0,(getTimestampMs()-H.displaysAt)/1000)
 local zoom=getCore():getZoom(0);if not zoom or zoom<=0 then zoom=1 end
 local font=UIFont.Small;local height=getTextManager():getFontHeight(font)
 for _,entry in ipairs(targets) do
  local target,title=entry.player,entry.title
  if title.expiresAt>serverNow and visible(viewer,target) then
   local x=isoToScreenX(0,target:getX(),target:getY(),target:getZ())-(target.getOffsetX and target:getOffsetX() or 0)/zoom
   local y=isoToScreenY(0,target:getX(),target:getY(),target:getZ())-((target.getOffsetY and target:getOffsetY() or 0)+128)/zoom
   local nameH=target.getUserNameHeight and target:getUserNameHeight() or height
   y=y-math.max(height,nameH)-height-8
   local label=title.name or getText(title.labelKey)
   local color=title.color or {r=.88,g=.74,b=.46}
   self:drawTextCentre(label,x+1,y+1,0,0,0,.95,font)
   self:drawTextCentre(label,x,y,color.r,color.g,color.b,1,font)
  end
 end
end
local layer
local function ensure()
 if layer then return end
 layer=Layer:new(0,0,1,1);layer:initialise();layer:instantiate();layer:addToUIManager();layer:setVisible(true)
end
local function reset()
 if layer then layer:removeFromUIManager() end
 layer=nil;targets={};packet=nil
end
Events.OnGameStart.Add(ensure)
Events.OnCreatePlayer.Add(function(index)if index==0 then reset();ensure()end end)
if Events.OnDisconnect then Events.OnDisconnect.Add(reset)end
