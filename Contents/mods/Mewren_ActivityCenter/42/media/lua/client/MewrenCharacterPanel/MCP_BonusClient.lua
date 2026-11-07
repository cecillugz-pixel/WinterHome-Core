local MCP=require 'MewrenCharacterPanel/MCP_Core'
if MCP.BonusClient then return MCP.BonusClient end
local B=require 'MewrenCharacterPanel/MCP_Bonuses'
local C={requestId=0,lastAt=-10000,receivedAt=0}
MCP.BonusClient=C
function C.request()
 local window=MCP.window
 if not window or window.readOnly then return end
 local player=getPlayer and getPlayer();if not player then return end
 local at=MCP.now()
 if at>=C.lastAt and at-C.lastAt<5000 then return end
 C.lastAt=at;C.requestId=C.requestId+1
 if C.requestId>2147483647 then C.requestId=1 end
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
end
Events.OnServerCommand.Add(receive)
function C.invalidate()
 C.lastAt=-10000
 C.requestId=C.requestId+1
end
local function reset()
 C.invalidate()
 if MCP.window then MCP.window.bonusSnapshot=nil;MCP.window.bonusReceivedAt=nil end
end
if Events.OnDisconnect then Events.OnDisconnect.Add(reset)end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(i)if i==0 then reset()end end)end
return C
