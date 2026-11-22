-- Shared overhead/chat titles: initial connection and existing honor changes.
-- No tick, scheduled task, per-message lookup or periodic roster work.
if isClient and isClient() then return end
local W=require 'WinterHome/WH_Progress'
local F=require 'WinterHome/WH_Config'
local T=require 'MewrenActivity/MAC_Transport'
local S={}
WinterHomeChatTitlesServer=S
local joined=setmetatable({},{__mode='k'})

local function publish(args)
 args.serverTime=getTimestamp()
 if T.isLocal() then
  local player=getSpecificPlayer(0)
  if player then T.reply(player,'WinterHomeProgress','chatTitles',args) end
 else
  sendServerCommand('WinterHomeProgress','chatTitles',args)
 end
end
local function public(h)
 local key=h and h.equipped and h.equipped.title
 local t=key and h.titles and h.titles[key]
 if t and not t.revoked and t.claimed and (t.board=='special' or t.rank<=3) and t.expires>getTimestamp() then
  -- Definitions (name/enabled) are sent separately. A config edit updates all
  -- clients without walking players or reading/copying every honor ledger.
  return {board=t.board,rank=t.rank,expiresAt=t.expires}
 end
 return false
end
local function definitions(config)
 local titleDefs=require('WinterHome/WH_TitleDefinitions')
 local result={}
 for board,rows in pairs(config or titleDefs.defaults) do
  result[board]={}
  for rank,d in ipairs(rows) do
   local entry={name=d.name,enabled=d.enabled}
   if board=='special' then entry.color=d.color end
   result[board][rank]=entry
  end
 end
 -- Standalone callers without a loaded configuration retain the old fallback;
 -- the live server config always supplies bundled or operator-defined names.
 if not result.special then
  result.special={}
  for rank,item in ipairs(titleDefs.special) do
   result.special[rank]={name=item.name,enabled=item.enabled,color=item.color}
  end
 end
 return result
end
function S.join(player,id)
 -- Called by the existing account bind, only on its first successful identity
 -- for this player object. Steam-pending logins need no retry timer here.
 local name=player:getUsername()
 local old=joined[player]
 if old and old.id==id and old.name==name then return end
 local record={id=id,name=name}
 joined[player]=record
 record.title=public(W.publicHonorForId(id))
 publish({entries={[name]=record.title}})
end
function S.changed(id,h,actor)
 -- An actual equip/revoke operation, not a poll. Include online alts sharing
 -- the existing honor account; never accept a client-provided account ID.
 local entries={}
 local title=public(h)
 local hasEntries=false
 local function update(player,name)
  joined[player]={id=id,name=name,title=title};entries[name]=title;hasEntries=true
 end
 if actor then update(actor,actor:getUsername()) end
 local online=getOnlinePlayers and getOnlinePlayers()
 if online then for i=0,online:size()-1 do
  local p=online:get(i)
  local name=p:getUsername()
  local record=joined[p]
  if p~=actor and (record and record.id or W.accountForName(name))==id then
   update(p,name)
  end
 end end
 if T.isLocal() then
  local p=getSpecificPlayer(0)
  if p and p~=actor and W.accountForName(p:getUsername())==id then update(p,p:getUsername()) end
 end
 if hasEntries then publish({entries=entries}) end
end
function S.snapshot(viewer)
 local entries={}
 local function add(p)
  local record=joined[p]
  if not record then W.bind(p);record=joined[p] end
  local title=record and record.title
  if title and title.expiresAt>getTimestamp() then entries[record.name]=title end
 end
 local online=getOnlinePlayers and getOnlinePlayers()
 if online then for i=0,online:size()-1 do
  add(online:get(i))
 end end
 add(viewer)
 return {entries=entries,definitions=definitions(F.reload().titles)}
end
function S.configChanged(config)
 publish({definitions=definitions(config)})
end
return S
