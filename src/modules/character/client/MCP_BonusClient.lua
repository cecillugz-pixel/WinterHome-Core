local MCP=require 'MewrenCharacterPanel/MCP_Core'
if MCP.BonusClient then return MCP.BonusClient end
local B=require 'MewrenCharacterPanel/MCP_Bonuses'
local C={requestId=0,lastAt=-10000,receivedAt=0}
MCP.BonusClient=C
local function visible()
 local w=MCP.window
 return w and not w.readOnly and w.current=='overview' and w:getIsVisible()
end
function C.request(defer)
 if not visible() then return end
 C.pending=true
 if not defer then C.flush() end
end
function C.flush()
 if not C.pending or not visible() then return end
 local player=getPlayer and getPlayer();if not player then return end
 local at=MCP.now()
 -- Retain the server's two-second guard; defer an actual invalidation once.
 if at>=C.lastAt and at-C.lastAt<2500 then return end
 C.pending=false
 C.lastAt=at;C.requestId=C.requestId+1
 if C.requestId>2147483647 then C.requestId=1 end
 local faction=Faction and Faction.getPlayerFaction and Faction.getPlayerFaction(player)
 C.guildName=faction and faction:getName() or nil
 local args={requestId=C.requestId}
 if isClient and isClient()then sendClientCommand(B.MODULE,'bonuses',args)
 else
  require 'MewrenCharacterPanel/MCP_BonusServer'
  triggerEvent('OnClientCommand',B.MODULE,'bonuses',player,args)
 end
end
function C.now(snapshot,window)
 if window.bonusOffline then return getTimestamp() end
 return snapshot.capturedAt+math.max(0,(MCP.now()-(window.bonusReceivedAt or MCP.now()))/1000)
end
local function receive(module,action,args)
 if module~=B.MODULE or action~='bonuses' or type(args)~='table' then return end
 local window=MCP.window;local player=getPlayer and getPlayer()
 if not window or window.readOnly or not player or args.username~=player:getUsername()
  or args.requestId~=C.requestId or type(args.data)~='table' or args.data.schemaVersion~=1
  or type(args.data.capturedAt)~='number' or type(args.data.contributions)~='table' then return end
 window.bonusSnapshot=args.data;window.bonusReceivedAt=MCP.now();window.bonusOffline=false
 for _,row in ipairs(args.data.contributions) do
  if row.source=='guild' then C.guildName=row.sourceName;break end
 end
end
Events.OnServerCommand.Add(receive)
-- React to the existing membership broadcasts and actual guild-level changes.
Events.OnServerCommand.Add(function(module,action,args)
 if module~='Mewren_GuildSystem' or not visible() or type(args)~='table' then return end
 local player=getPlayer and getPlayer();if not player then return end
 if action=='bonusChanged' then
  local faction=Faction and Faction.getPlayerFaction and Faction.getPlayerFaction(player)
  if args.name==C.guildName or (faction and args.name==faction:getName()) then C.request(true) end
 elseif action=='nativeFaction' then
  local name=player:getUsername()
  local member=not args.removed and args.owner==name
  if not member and not args.removed then
   for _,user in ipairs(args.members or {}) do if user==name then member=true;break end end
  end
  if (member and args.name~=C.guildName) or (not member and args.name==C.guildName) then C.request(true) end
 end
end)
function C.cancel()
 C.pending=false
end
function C.invalidate()
 C.cancel()
 C.requestId=C.requestId+1
 C.guildName=nil
end
local function reset()
 C.invalidate();C.lastAt=-10000
 if MCP.window then MCP.window.bonusSnapshot=nil;MCP.window.bonusReceivedAt=nil end
end
if Events.OnDisconnect then Events.OnDisconnect.Add(reset)end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(i)if i==0 then reset()end end)end
return C
