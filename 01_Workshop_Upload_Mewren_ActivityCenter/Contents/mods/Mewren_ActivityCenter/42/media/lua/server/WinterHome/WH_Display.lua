-- Display protocol informed by the supplied SatouTitles v1.2.0 client:
-- server epoch, session+sequence, online IDs and one equipped title per account.
-- No reference admin/grant endpoint or unavailable server stub is imported.
if isClient and isClient() then return end
local W=require 'WinterHome/WH_Progress'
local D={sequence=0,session=tostring(getTimestampMs())}
function D.build(viewer)
 D.sequence=D.sequence+1
 local entries={}
 local players=getOnlinePlayers and getOnlinePlayers()
 local function add(player)
  if player:isDead() then return end
  local privileged=viewer.getAccessLevel and tostring(viewer:getAccessLevel()):lower()=='admin'
  if player~=viewer then
   if (player.isInvisible and player:isInvisible() or player.isDisguised and player:isDisguised()) and not privileged then return end
   local dx,dy=viewer:getX()-player:getX(),viewer:getY()-player:getY()
   if dx*dx+dy*dy>400 or math.abs(viewer:getZ()-player:getZ())>1 then return end
  end
  local h=W.honor(player);if not h then return end
  local lines={}
  local key=h.equipped.title;local title=key and h.titles[key]
  if title and not title.revoked and title.claimed and title.rank<=3 and title.enabled~=false then lines[1]={labelKey='IGUI_WH_title_'..title.board..title.rank,expiresAt=title.expires,name=title.name,color=title.color} end
  if #lines>0 then entries[tostring(player:getOnlineID())]={lines=lines} end
 end
 if players then for i=0,players:size()-1 do add(players:get(i)) end else add(viewer) end
 return {session=D.session,sequence=D.sequence,serverTime=getTimestamp(),entries=entries,honor=W.honor(viewer)}
end
return D
