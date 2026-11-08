-- One roster snapshot per second; share title lines across viewers by account
-- ledger/config revision. Range, concealment, death and expiry stay live checks.
if isClient and isClient() then return end
local W=require 'WinterHome/WH_Progress'
local Config=require 'WinterHome/WH_Config'
local D={sequence=0,session=tostring(getTimestampMs())}
local roster,rosterAt={},-math.huge
local lines=setmetatable({},{__mode='k'})
local function players()
 local at=getTimestampMs()
 if at<rosterAt or at-rosterAt>=1000 then
  roster={};rosterAt=at
  local online=getOnlinePlayers and getOnlinePlayers()
  if online then for i=0,online:size()-1 do roster[#roster+1]=online:get(i) end end
 end
 return roster
end
local function line(h)
 local key=h and h.equipped and h.equipped.title
 local t=key and h.titles[key]
 if t and not t.revoked and t.claimed and t.rank<=3 and t.enabled~=false and t.expires>getTimestamp() then
  return {labelKey='IGUI_WH_title_'..t.board..t.rank,expiresAt=t.expires,name=t.name,color=t.color,board=t.board,rank=t.rank}
 end
end
local function otherLine(player)
 local id,revision=W.honorVersion(player)
 if not id then return nil end
 local cached=lines[player]
 if not cached or cached.id~=id or cached.revision~=revision or cached.config~=Config.revision then
  cached={id=id,revision=revision,config=Config.revision,line=line(W.honor(player))};lines[player]=cached
 end
 local t=cached.line
 return t and t.expiresAt>getTimestamp() and t or nil
end
function D.build(viewer)
 Config.reload()
 D.sequence=D.sequence+1
 local entries={}
 local own=W.honor(viewer)
 local privileged=viewer.getAccessLevel and tostring(viewer:getAccessLevel()):lower()=='admin'
 local function add(player)
  if player:isDead() then return end
  if player~=viewer then
   if (player.isInvisible and player:isInvisible() or player.isDisguised and player:isDisguised()) and not privileged then return end
   local dx,dy=viewer:getX()-player:getX(),viewer:getY()-player:getY()
   if dx*dx+dy*dy>400 or math.abs(viewer:getZ()-player:getZ())>1 then return end
  end
  local t
  if player==viewer then t=line(own) else t=otherLine(player) end
  if t then entries[tostring(player:getOnlineID())]={lines={t}} end
 end
 local found=false
 for _,player in ipairs(players()) do add(player);if player==viewer then found=true end end
 if not found then add(viewer) end
 return {session=D.session,sequence=D.sequence,serverTime=getTimestamp(),entries=entries,honor=own}
end
return D
