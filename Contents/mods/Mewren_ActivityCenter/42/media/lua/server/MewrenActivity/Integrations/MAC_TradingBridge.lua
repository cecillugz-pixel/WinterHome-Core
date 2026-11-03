-- 只观察服务器已提交结果；不改钱包、货物、账号标识或交易存档。
if isClient and isClient() then return end
local Actions=require "MewrenActivity/MAC_ActionCore"
YeseMarketServer=YeseMarketServer or {}
if YeseMarketServer.ActivityBridge then return YeseMarketServer.ActivityBridge end
local Bridge={}
YeseMarketServer.ActivityBridge=Bridge
local seen=setmetatable({},{__mode="k"})
local sequence=0
local session=tostring(getTimestampMs())..":"..tostring(ZombRand(1000000000))
local active
local flowKinds={
    goods={out="MARKET_PURCHASE_SETTLED"},black={out="MARKET_PURCHASE_SETTLED"},
    animal={out="MARKET_PURCHASE_SETTLED"},furniture={out="MARKET_PURCHASE_SETTLED"},
    vehicle={out="MARKET_PURCHASE_SETTLED"},
    recycle={['in']="MARKET_SELL_SETTLED"},player_trade={['in']="MARKET_SELL_SETTLED"},
    trade={out="PLAYER_LISTING_PURCHASE_SETTLED",['in']="MARKET_SELL_SETTLED"},
    buy_order={out="BUY_ORDER_FILLED",['in']="MARKET_SELL_SETTLED"},
    safehouse_buy={out="SAFEHOUSE_PURCHASE_CONFIRMED"},
}
local function contains(rows,row)
    for _,candidate in ipairs(rows or {}) do if candidate==row then return true end end
    return false
end
local function verify(player,event)
    -- The proof exists only while observing an actual row in native storage.
    -- Neither the command router nor a client progress packet creates it.
    local proof=active
    if not proof or proof.player~=player or proof.event~=event then return false end
    if YeseMarketServer.PlayerKey(player)~=proof.key then return false end
    return proof.check()==true
end
Actions.registerEventSource("market",{
    "MARKET_PURCHASE_SETTLED","MARKET_SELL_SETTLED","MARKET_BUY_ORDER_PUBLISHED",
    "MARKET_SELL_ORDER_PUBLISHED","PLAYER_LISTING_PURCHASE_SETTLED","BUY_ORDER_FILLED",
    "VEHICLE_VOUCHER_REDEEMED",
},verify)
Actions.registerEventSource("safehouse",{"SAFEHOUSE_PURCHASE_CONFIRMED"},verify)

local function publish(key,row,source,kind,data,check,receiptId)
    local S=YeseMarketServer
    local player=S.GetOnlinePlayerByKey and S.GetOnlinePlayerByKey(key)
    if not player then return false,"offline" end
    local record=seen[row]
    if record and record.done then return true end
    if not record then
        sequence=sequence+1
        if receiptId and #receiptId>128 then receiptId=nil end
        record={id=receiptId or ("flow:"..session..":"..sequence),at=getTimestamp()}
        seen[row]=record
    end
    local event={type=kind,receiptId=record.id,occurredAt=record.at,committed=true,amount=1,data=data}
    local previous=active
    active={player=player,key=key,event=event,check=check}
    local ok,accepted,reason=pcall(Actions.publishEvent,source,player,event)
    active=previous
    if not ok then error(accepted) end
    if accepted then record.done=true end
    return accepted,reason
end
local function observe(fn,...)
    local ok,accepted,reason=pcall(fn,...)
    if not ok then
        print("[MewrenActivity/Trading] Trade committed; task observer failed: "..tostring(accepted))
        return false
    end
    if accepted==false and reason~="offline" then
        print("[MewrenActivity/Trading] Trade committed; task event was not accepted: "..tostring(reason))
    end
    return accepted
end

local function recordFlow(key,row)
    local S=YeseMarketServer
    if type(row)~="table" then return false end
    local kind=flowKinds[row.kind] and flowKinds[row.kind][row.direction]
    if not kind or (tonumber(row.amount) or 0)<=0 then return end
    local source=row.kind=="safehouse_buy" and "safehouse" or "market"
    local function committed()
        local data=S.DataBucket(key)
        return contains(data.accountFlowLedger,row) and row.timestamp<=getTimestamp()
    end
    if not committed() then return false,"uncommitted_flow" end
    return publish(key,row,source,kind,{kind=row.kind,direction=row.direction,item=row.item,
        amount=row.amount,coins=row.coins,currency="YeseMarket"},committed)
end
function Bridge.flow(key,row) return observe(recordFlow,key,row) end

local function recordOrder(player,row,selling)
    local S=YeseMarketServer
    local key=S.PlayerKey(player)
    local bucket=selling and S.Const.TRADE_KEY or S.Const.BUY_ORDER_KEY
    local owner=selling and row.sellerKey or row.buyerKey
    local function committed()
        return owner==key and contains(S.DataBucket(bucket).list,row)
            and not row.cancelled and not row.sold and not row.completed and (row.amount or 0)>0
    end
    if not committed() then return false,"uncommitted_order" end
    return publish(key,row,"market",selling and "MARKET_SELL_ORDER_PUBLISHED" or "MARKET_BUY_ORDER_PUBLISHED",
        {kind=selling and "listing" or "buy_order",direction=selling and "in" or "out",
            item=row.item,amount=row.amount,orderId=tostring(row.id)},committed,
        (selling and "listing:" or "buy_order:")..tostring(row.id))
end
function Bridge.order(player,row,selling) return observe(recordOrder,player,row,selling) end

local function recordMew(player,receipt)
    local S=YeseMarketServer
    local key=S.PlayerKey(player)
    if receipt.ok~=true or (receipt.amount or 0)<=0 then return end
    local function committed() return contains(S.DataBucket(key).mewPurchaseReceipts,receipt) end
    if not committed() then return false,"uncommitted_mew_purchase" end
    return publish(key,receipt,"market","MARKET_PURCHASE_SETTLED",{kind="mew",direction="out",
        item=receipt.id,amount=receipt.amount,currency="MewCoins"},committed,"mew:"..receipt.token)
end
function Bridge.mew(player,receipt) return observe(recordMew,player,receipt) end

local function recordVehicle(player,vehicle,ledger,ticketId,ledgerId,ticketRow,grantKey)
    local S=YeseMarketServer
    local vehicleId=vehicle and vehicle:getId()
    if vehicleId==nil or not ticketRow then return false,"invalid_vehicle_result" end
    local function committed()
        local script=vehicle:getScript()
        return vehicle:getSquare()~=nil and script~=nil
            and script:getFullName()==(ticketRow.script or ticketRow.vehicleScript)
            and (ticketId==nil or ledger[ticketId]==nil)
            and (ledgerId==nil or ledger[ledgerId]==nil)
    end
    if not committed() then return false,"uncommitted_vehicle" end
    return publish(S.PlayerKey(player),ticketRow,"market","VEHICLE_VOUCHER_REDEEMED",
        {vehicleId=tostring(vehicleId),vehicleScript=ticketRow.script or ticketRow.vehicleScript,
            grantKey=grantKey or ""},committed,"voucher:"..tostring(ledgerId or ticketId))
end
-- Called only after the original ticket-removal routine returned success.
function Bridge.vehicle(player,vehicle,ledger,ticketId,ledgerId,ticketRow,grantKey)
    return observe(recordVehicle,player,vehicle,ledger,ticketId,ledgerId,ticketRow,grantKey)
end
return Bridge
