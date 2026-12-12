if isServer() and not isClient() then return end
require 'MewrenGuild_Shared'
MewrenGuildClient=MewrenGuildClient or {}
local C=MewrenGuildClient
local G=MewrenGuild
C.data=C.data or {guilds={},username='',mine=nil,config={cost=100,contribution=10,reputation=100}}
C.notice=C.notice or ''
C.demo=false
C.window=nil
C._tick=0
C._lastSyncAt=0
C._syncAttempts=0
function C.send(command,args)
 local player=getSpecificPlayer(0)
 if not player then return end
 if isClient() then
  sendClientCommand(player,G.MODULE,command,args or {})
 else
  -- Single player uses exactly the same operations as multiplayer, in-process.
  if not (MewrenGuildServer and MewrenGuildServer.process) then
   pcall(require,'MewrenGuild/MewrenGuild_Backend')
  end
  if MewrenGuildServer and MewrenGuildServer.process then
   local success,err=pcall(MewrenGuildServer.process,player,command,args or {})
   if not success then
    C.notice=G.tr('IGUI_MewrenGuild_ServerError')
    print('[MewrenGuild] Local command failed: '..tostring(err))
   end
  else
   C.notice=G.tr('IGUI_MewrenGuild_ServerError')
  end
 end
end
function C.refresh() C._lastSyncAt=getTimestampMs and getTimestampMs() or 0;C.send('sync',{}) end
function C.receive(command,args)
 if type(args)~='table' then return end
 if command=='nativeCreate' then
  C.nativeCreation={name=args.name,tag=args.tag,tick=0}
  C.createInFlight=true
  local player=getSpecificPlayer(0)
  if player and sendFactionCreate then sendFactionCreate(args.name,player:getUsername()) end
  return
 elseif command=='abortNativeCreate' then
  local f=G.playerFaction(getSpecificPlayer(0))
  if f and G.factionName(f)==args.name and sendFactionDisband then sendFactionDisband(f) end
  C.nativeCreation=nil;C.createInFlight=false
  return
 elseif command=='nativeFaction' then
  C.applyNativeFaction(args)
  local affected=C.data.mine and C.data.mine.name==args.name
  for _,user in ipairs(args.members or {}) do if user==C.data.username then affected=true end end
  if affected or C.window and C.window:getIsVisible() then C.refresh() end
  return
 end
 if command~='state' or type(args)~='table' then return end
 if type(args.state)=='table' then
  C.data=args.state
  C.demo=false
  C.createInFlight=C.data.pendingCreate==true
  if not C.createInFlight then C.nativeCreation=nil end
  if C.data.nativeFaction then C.applyNativeFaction(C.data.nativeFaction) end
 end
 if args.message and args.message~='' then
  -- Server replies contain translation keys (sometimes joined with numbers);
  -- convert every key through the local game's getText() before displaying.
  C.notice=tostring(args.message):gsub('IGUI_MewrenGuild_[%w_]+',function(key) return G.tr(key) end)
 end
 if C.window and C.window.refresh then C.window:refresh() end
end
function C.applyNativeFaction(record)
 if not isClient() or not Faction or not record or not record.name then return end
 local ok,err=pcall(function()
  local f=Faction.getFaction(record.name)
  if record.removed then
   if f then Faction.getFactions():remove(f) end
   return
  end
  if not f and Faction.new then
   f=Faction.new(record.name,record.owner);Faction.getFactions():add(f)
  end
  if not f then return end
  if f.setOwner then f:setOwner(record.owner) end
  f:setTag(record.tag)
  if record.color and ColorInfo and f.setTagColor then
   f:setTagColor(ColorInfo.new(record.color.r,record.color.g,record.color.b,1))
  end
  local wanted={};for _,user in ipairs(record.members or {}) do wanted[user]=true end
  local players=f:getPlayers()
  for i=players:size()-1,0,-1 do
   local user=players:get(i);if not wanted[user] then f:removePlayer(user) end
  end
  for user in pairs(wanted) do if user~=record.owner and not G.isMember(f,user) then f:addPlayer(user) end end
 end)
 if not ok then print('[MewrenGuild] native membership sync failed: '..tostring(err)) end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~=G.MODULE then return end
 C.receive(command,args)
end)
function C.open()
 if C.window and C.window:getIsVisible() then C.window:close();return end
 require 'MewrenGuild_Window'
 local w,h=getCore():getScreenWidth(),getCore():getScreenHeight()
 local width,height=MewrenGuild.UILayout.WindowSize(w,h)
 C.window=MewrenGuildWindow:new(math.floor((w-width)/2),math.floor((h-height)/2),width,height)
 C.window:initialise();C.window:instantiate();C.window:addToUIManager();C.window:refresh()
 C.refresh()
end
-- Native invitation controls are redirected by MewrenGuild_NativeUI.
local xpLock=false
local function passive(perk)
 if not perk or not Perks then return false end
 if perk==Perks.Strength or perk==Perks.Fitness or perk==Perks.Passives then return true end
 if perk.getParent then
  local ok,parent=pcall(function() return perk:getParent() end)
  if ok and (parent==Perks.Passives or parent==Perks.Strength or parent==Perks.Fitness) then return true end
 end
 return false
end
Events.AddXP.Add(function(character,perk,amount)
 if xpLock or not character or not perk or passive(perk) then return end
 amount=tonumber(amount) or 0
 if amount<=0 then return end
 local p=getSpecificPlayer(0)
 if not p or character~=p or p:isDead() then return end
 local m=C.data and C.data.mine
 local f=G.playerFaction(p)
 local bonus=(m and f and G.factionName(f)==m.name) and G.bonus(m.reputation) or 0
 local honor=WinterHomeHonorClient and WinterHomeHonorClient.honor
 local key=honor and honor.equipped and honor.equipped.title
 local title=key and honor.titles and honor.titles[key]
 if title and not title.revoked and title.enabled~=false and title.board=='guild' and title.claimed and title.expires>(WinterHomeHonorClient and WinterHomeHonorClient.serverNow() or getTimestamp()) then
  bonus=bonus+(title.bonus and title.bonus*100 or ({5,4,3})[title.rank] or 0)
 end
 if bonus<=0 then return end
 local ok,xp=pcall(function() return character:getXp() end)
 if not ok or not xp then return end
 xpLock=true
 local success=pcall(function() xp:AddXP(perk,amount*bonus/100,false,false,false) end)
 if not success then pcall(function() xp:AddXP(perk,amount*bonus/100,false,false,false,false) end) end
 xpLock=false
end)
local function resetSync() C.data.username='';C._lastSyncAt=0;C._syncAttempts=0 end
Events.OnGameStart.Add(function() resetSync();C.refresh() end)
Events.OnCreatePlayer.Add(function(num,_player) if num==0 then resetSync();C.refresh() end end)
if Events.OnDisconnect then Events.OnDisconnect.Add(resetSync) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(resetSync) end
Events.OnTick.Add(function()
 local pending=C.nativeCreation
 if pending then
  pending.tick=pending.tick+1
  if pending.tick%60==0 then
   local f=G.playerFaction(getSpecificPlayer(0))
   if f and G.factionName(f)==pending.name then
    if G.factionTag(f)~=pending.tag then
     f:setTag(pending.tag)
     if sendFactionChangeTag then sendFactionChangeTag(f) end
    end
    C.send('finishCreate')
   end
  end
 end
 C._tick=C._tick+1
 if C._tick>=60 then
  C._tick=0
  if getSpecificPlayer(0) then
   local loaded=C.data and C.data.username and C.data.username~=''
   if not loaded and C._syncAttempts<3 then
    local now=getTimestampMs and getTimestampMs() or 0
    if C._lastSyncAt==0 or now<C._lastSyncAt or now-C._lastSyncAt>=15000 then
     C._syncAttempts=C._syncAttempts+1
     C.refresh()
    end
   end
  end
 end
end)
