if isServer() then return end
local R=require "MewrenCasino/NPCDefinitions"
local U=require "MewrenCasino_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Roulette"
require "KnoxGamble_Slots"
require "KnoxGamble_Board"
require "KnoxGamble_Darts"
require "KnoxGamble_Craps"
require "KnoxGamble_Tickets"
require "KnoxGamble_Wheel"
require "KnoxGamble_Mahjong"
require "KnoxGamble_Rewards"
require "MewrenCasino/GameUIAdapter"
require "MewrenCasino/RoomUI"
local linked=false
local function linkNPC()
 if linked then return end
 local N=MewrenNPC
 if type(N)~="table" or type(N.RegisterView)~="function" then return end
 if not R.Register(N) then return end
 N.RegisterView("casino.counter",U.openServices)
 linked=true
 print("[MewrenCasino] optional NPC client view registered")
end
-- Once on game startup; harmless when NPC is absent.
Events.OnGameStart.Add(linkNPC)
local C=KnoxGamble.Client
function C.dispatchGame(command,args)
 local handlers={tc=C.onTableCommand,pk=C.onTableCommand,rl=C.onRouletteState,sl=C.onSlotCommand,
  bg=C.onBoardCommand,dt=C.onDartCommand,cr=C.onCrapsCommand,sc=C.onTicketCommand,pw=C.onWheelCommand,
  mj=C.onMahjongCommand,rw=C.onRewardsCommand}
 local handler=handlers[string.sub(command,1,2)];if handler then return handler(command,args) end
end
require "MewrenCasino/QuickAccess"
return U
