local function assert(v) if not v then error("bad argument") end end
local username=...
function isServer() return true end
local p={getUsername=function() return username end,isDead=function() return false end}
function getOnlinePlayers() return {size=function() return 1 end,get=function() return p end} end
local b={coins=50,mew_coins=10}
local pending=5
local function add(player,id,n)
 if n==777 then return false,"io","review" end
 b.coins=b.coins+pending
 pending=0
 b[id]=b[id]+n
 return true,nil,"ok"
end
WH_Currency={
 isRecoveryLocked=function() return b.mew_coins==99 end,
 getAllBalances=function() return b end,
 getBalance=function(player,id) return b[id] end,
 getPendingCoins=function() return pending end,
 credit=add,debit=function(player,id,n) return add(player,id,-n) end
}
YeseMarketServer={
 SendPlayerState=function() return true end,
 SyncInventoryAdd=function() end,
 GetVehicleScript=function(id)
  if id=="Base.78lamboCountachLP400" or id:match("%.78lamboCountachLP400$") then
   return {getFullName=function() return "Base.78lamboCountachLP400" end}
  end
  return nil
 end
}
function require(path)
 assert(path=="MewrenActivity/MAC_RewardGrant")
 return {grantItem=function(player,e)
  assert(player==p and e.vehicleScript=="Base.78lamboCountachLP400" and e.amount==1 and e.item=="YeseMarket.VehicleTicket" and e.ticketName==nil)
  return true
 end}
end
ScriptManager={instance={getItem=function(self,id) return id=="YeseMarket.VehicleTicket" end}}
local inv={}
function p:getInventory() return inv end
function inv:AddItem(id)
 if id~="YeseMarket.VehicleTicket" then return nil end
 local md={}
 return {getModData=function() return md end,setName=function(self,n) md.name=n end}
end
local synced=0
function YeseMarketServer.SyncInventoryAdd(player,obj)
 local md=obj:getModData()
 assert(player==p and md.vehicleScript=="Base.78lamboCountachLP400" and md.name==nil)
 synced=synced+1
end
function checkTickets() return synced end
return "ready"
