-- Authoritative Mew Coin purchases. A per-account nonce prevents replay even
-- after the bounded receipt cache retires older requests.
if isClient and isClient() then return end
require "MewrenTrading/server_runtime"
require "MewrenTrading/catalog_service"
require "MewrenTrading/mew_currency_service"
YeseMarketServer = YeseMarketServer or {}
local S, M = YeseMarketServer, YeseMarket.ManagedCatalog
if S.MewMarketLoaded then return end
S.MewMarketLoaded = true
local C = S.Const
local function nextNonce(data)
    local sequence = math.max(0, math.floor(tonumber(data.mewCheckoutSequence) or 0)) + 1
    local now = getTimestampMs and getTimestampMs() or (getTimestamp and getTimestamp() or 0)
    -- Generate before assigning so a native API failure cannot partially rotate
    -- the persisted sequence. Keep the account nonce and replay receipts intact.
    local nonce = tostring(now) .. ":" .. tostring(sequence) .. ":" .. tostring(100000 + ZombRand(900000))
    data.mewCheckoutSequence = sequence
    data.mewCheckoutNonce = nonce
    return data.mewCheckoutNonce
end
function S.GetMewCheckoutNonce(player)
    local data = S.PlayerData(player)
    if not S.ValidMarketMutationToken(data.mewCheckoutNonce) then
        nextNonce(data)
        S.Transmit(S.PlayerKey(player))
    end
    return data.mewCheckoutNonce
end
local function safePublish(fn, ...)
    if not fn then return end
    local args = {...}
    local unpackArgs = unpack or table.unpack
    local ok, why = pcall(function() fn(unpackArgs(args)) end)
    if not ok then print("[MewrenMarket][MewShop] post-commit notification error: " .. tostring(why)) end
end
local function respond(player, receipt)
    safePublish(S.SendPlayerState, player)
    safePublish(S.SendSharedState, player)
    safePublish(S.SendToPlayer, player, "MewMarketResult", { token=S.ValidMarketMutationToken(receipt.token) and receipt.token or nil, ok=receipt.ok,
        key=receipt.key, balance=S.GetMewCoins(player), nonce=S.GetMewCheckoutNonce(player), amount=receipt.amount })
    S.StateSentInCommand = true
end
local function receiptFor(data, token)
    for _, receipt in ipairs(data.mewPurchaseReceipts or {}) do
        if receipt.token == token then return receipt end
    end
end
local function finish(player, data, token, id, amount, ok, key)
    local receipt = {token=token,id=id,amount=amount,ok=ok==true,key=key}
    data.mewPurchaseReceipts = type(data.mewPurchaseReceipts)=="table" and data.mewPurchaseReceipts or {}
    data.mewPurchaseReceipts[#data.mewPurchaseReceipts+1] = receipt
    if #data.mewPurchaseReceipts > 128 then table.remove(data.mewPurchaseReceipts,1) end
    nextNonce(data)
    safePublish(S.Transmit,S.PlayerKey(player))
    respond(player,receipt)
end
function S.BuyMewMarket(player,args)
    args = S.CommandArgs(args)
    local token = args.token
    if not S.ValidMarketMutationToken(token) then
        respond(player,{token=token,ok=false,key="MewShopInvalidRequest"}); return
    end
    local data = S.PlayerData(player)
    local old = receiptFor(data,token)
    if old then respond(player,old); return end
    if token ~= S.GetMewCheckoutNonce(player) then
        respond(player,{token=token,ok=false,key="MewShopExpiredRequest"}); return
    end
    local id = S.SafeTrimmedString(args.id,128)
    local amount = tonumber(args.amount)
    local function reject(key) finish(player,data,token,id,amount or 0,false,key) end
    if C.MEW_MARKET_ENABLED == false then reject("MewShopDisabled");return end
    local max = tonumber(C.MAX_TRADE_AMOUNT) or 1000
    if not amount or amount~=amount or amount%1~=0 or amount<1 or amount>max then reject("MewShopInvalidRequest");return end
    local record = S.ManagedCatalogRecord(id)
    if not record or record.marketChannel~="mew" or record.priceCurrency~="mew" then reject("NeedSelect");return end
    if not S.IsManagedMarketActive("mew",id) then reject("NeedSelect");return end
    local service = M.IsExtraLifeServiceId(id)
    if service then
        if C.EXTRA_LIFE_ENABLED == false then reject("ExtraLifeDisabled");return end
        if amount~=1 then reject("MewShopInvalidRequest");return end
        if math.max(0,tonumber(data.extraLifeCharges) or 0) >= (C.EXTRA_LIFE_MAX or 5) then reject("ExtraLifeFull");return end
    end
    local price = tonumber(record.basePrice)
    if not price or price%1~=0 or price<1 or price>(C.MAX_ADMIN_MARKET_PRICE or 999999) then reject("NeedSelect");return end
    if tonumber(args.unitPrice) ~= price then reject("MewShopPriceChanged");return end
    local total = price * amount
    local stock
    if not service then
        stock = S.ManagedStockData()
        if amount>M.RemainingStock(record,stock.soldByType[id] or 0) then reject("MewShopSoldOut");return end
    end
    local WH_Storage = require "Core/WH_Storage"
    local accKey = S.PlayerName(player)
    local WH_Currency = require "Core/WH_Currency"
    local settleState, settledRec = WH_Storage.lookupBusinessSettlement("mew_shop", token)
    if settleState == "settled" then
        -- P1-03 (R5): ModStorage already settled this token, yet ModData purchase receipt is absent
        -- (pre-save crash; extraLifeCharges/stock may have rolled back). Lock for manual review!
        if type(settledRec) == "table" and settledRec.account == accKey then
            pcall(WH_Currency.lockForRecovery, accKey, "mew_shop_moddata_mismatch:" .. tostring(token))
        end
        reject("DeliveryFailed"); return
    elseif settleState ~= "absent" then
        reject("DeliveryFailed"); return
    end
    local reason = getText("IGUI_WinterHome0844_6088b612e7bd") .. id .. getText("IGUI_WinterHome0844_4d4655d116f7") .. tostring(amount)
    local plan,why = S.PrepareMewCoinChange(S.PlayerKey(player),-total,reason,"mew_shop")
    if not plan then reject(why or "MewInsufficient");return end

    -- P1-03 + P1-04 + P1-06: Open .biztx BEFORE item delivery; persist settlement record BEFORE closing .biztx.
    local receipt = nil
    local txOk = WH_Storage.runBusinessTx(accKey, "mew_shop_" .. tostring(id), function()
        local delivered = {}
        local failed = false
        if not service then
            for _=1,amount do
                local ok,item = pcall(S.AddInventoryItem,player,id)
                if not ok or not item then failed=true;break end
                delivered[#delivered+1]=item
                if id==C.VEHICLE_REPAIR_TOOL_TYPE then
                    local initialized = pcall(function()
                        if not S.InitializeVehicleRepairTool or not S.InitializeVehicleRepairTool(item) then error("repair initialization failed") end
                    end)
                    if not initialized then failed=true;break end
                end
            end
        end
        local chargedUnits = amount
        if failed then
            local retained=0
            for _,item in ipairs(delivered) do
                local ok,removed=pcall(S.RemoveInventoryItem,player,item)
                if not ok or removed~=true then retained=retained+1 end
            end
            if retained==0 then return "failed" end
            chargedUnits=retained
            plan,why=S.PrepareMewCoinChange(S.PlayerKey(player),-price*retained,
                getText("IGUI_WinterHome0844_552a23b40050")..id..getText("IGUI_WinterHome0844_4d4655d116f7")..retained,"mew_shop")
            if not plan then return "review" end
        end
        plan.receiptId = "mew_shop:" .. tostring(token)
        local okCommit, _, commitStatus = S.CommitMewCoinChange(plan)
        if not okCommit then
            if commitStatus == "review" then
                return "review"
            end
            local rollbackFailed = false
            for _, item in ipairs(delivered) do
                local okRm, removed = pcall(S.RemoveInventoryItem, player, item)
                if not okRm or removed ~= true then rollbackFailed = true end
            end
            return rollbackFailed and "review" or "failed"
        end
        if service then data.extraLifeCharges=math.max(0,math.floor(tonumber(data.extraLifeCharges) or 0))+1 end
        if stock then
            stock.soldByType[id]=math.max(0,tonumber(stock.soldByType[id]) or 0)+chargedUnits
            stock.revision=math.max(0,math.floor(tonumber(stock.revision) or 0))+1
            if S.InvalidateSharedStateCache then S.InvalidateSharedStateCache() end
        end
        receipt={token=token,id=id,amount=chargedUnits,ok=not failed,key=failed and "MewShopPartialDelivery" or "MewShopBought"}
        data.mewPurchaseReceipts=type(data.mewPurchaseReceipts)=="table" and data.mewPurchaseReceipts or {}
        data.mewPurchaseReceipts[#data.mewPurchaseReceipts+1]=receipt
        if #data.mewPurchaseReceipts>128 then table.remove(data.mewPurchaseReceipts,1) end
        nextNonce(data)
        local okSettle = WH_Storage.recordBusinessSettlement("mew_shop", token, {
            account = accKey, id = id, amount = chargedUnits, total = price * chargedUnits,
        })
        if not okSettle then return "review" end
        return "ok"
    end)
    if not txOk or not receipt then
        reject("DeliveryFailed")
        return
    end
    safePublish(S.PublishMewCoinChange,plan)
    if stock then safePublish(S.Transmit,C.MANAGED_STOCK_KEY) end
    if S.ActivityBridge then S.ActivityBridge.mew(player,receipt) end
    respond(player,receipt)
end
