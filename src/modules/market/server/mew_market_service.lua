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
local P = (YeseMarket and YeseMarket.Protocol) or { S2C = {} }
local WH_Currency = require "Core/WH_Currency"

local function authoritativeAccountKey(player)
    if not S.IsPlayerObject(player) then
        return ""
    end
    if type(isServer) == "function" and isServer() then
        if type(player.getUsername) == "function" then
            local ok, uname = pcall(function() return player:getUsername() end)
            if ok and type(uname) == "string" then
                uname = S.SafeTrimmedString(uname, 128)
                if uname ~= "" then
                    return uname
                end
            end
        end
        return ""
    end
    return S.PlayerName(player)
end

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
    safePublish(S.SendToPlayer, player, "MewMarketResult", {
        token = S.ValidMarketMutationToken(receipt.token) and receipt.token or nil,
        ok = receipt.ok,
        key = receipt.key,
        balance = S.GetMewCoins(player),
        nonce = S.GetMewCheckoutNonce(player),
        amount = receipt.amount,
        emoteId = receipt.emoteId,
    })
    S.StateSentInCommand = true
end
local function receiptFor(data, token)
    for _, receipt in ipairs(data.mewPurchaseReceipts or {}) do
        if receipt.token == token then return receipt end
    end
end
local function finish(player, data, token, id, amount, ok, key, emoteId)
    local receipt = {token=token,id=id,amount=amount,ok=ok==true,key=key,emoteId=emoteId}
    data.mewPurchaseReceipts = type(data.mewPurchaseReceipts)=="table" and data.mewPurchaseReceipts or {}
    data.mewPurchaseReceipts[#data.mewPurchaseReceipts+1] = receipt
    if #data.mewPurchaseReceipts > 128 then table.remove(data.mewPurchaseReceipts,1) end
    nextNonce(data)
    safePublish(S.Transmit,S.PlayerKey(player))
    respond(player,receipt)
end

-- Tri-state entitlement read: returns ok (boolean), unlockedList (table|nil), err (string|nil).
-- Bounded O(297) lookup against WH_Currency account receipts (no unbounded receipt scan).
function S.GetUnlockedEmotes(player)
    local accKey = authoritativeAccountKey(player)
    if accKey == "" then
        return false, nil, "invalid_account"
    end
    local ok, owned, err = WH_Currency.listOwnedReceipts(accKey, M.EMOTE_RECEIPT_PREFIX, M.AllPaidEmoteIds())
    if not ok then
        return false, nil, err or "account_load_failed"
    end
    return true, owned or {}, nil
end

function S.SendEmoteEntitlements(player)
    if not S.IsPlayerObject(player) then return end
    local ok, unlocked, err = S.GetUnlockedEmotes(player)
    S.SendToPlayer(player, P.S2C.EmoteEntitlements or "EmoteEntitlements", {
        ok = ok == true,
        unlocked = ok and unlocked or nil,
        err = ok and nil or err,
    })
    S.StateSentInCommand = true
end

function S.SendEmoteUnlocked(player, emoteId)
    if not S.IsPlayerObject(player) then return end
    emoteId = S.SafeTrimmedString(emoteId, 160)
    if emoteId == "" then return end
    S.SendToPlayer(player, P.S2C.EmoteUnlocked or "EmoteUnlocked", {
        emoteId = emoteId,
    })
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
    local emote = M.IsEmoteProductId(id)
    local function reject(key) finish(player,data,token,id,amount or 0,false,key,emote and id or nil) end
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
    elseif emote then
        if not M.IsEmoteAvailable(id) then reject("MewShopInvalidRequest");return end
        if amount~=1 then reject("MewShopInvalidRequest");return end
    end
    local price = tonumber(record.basePrice)
    if not price or price%1~=0 or price<1 or price>(C.MAX_ADMIN_MARKET_PRICE or 999999) then reject("NeedSelect");return end
    if tonumber(args.unitPrice) ~= price then reject("MewShopPriceChanged");return end
    local total = price * amount
    local stock
    if not service and not emote then
        stock = S.ManagedStockData()
        if amount>M.RemainingStock(record,stock.soldByType[id] or 0) then reject("MewShopSoldOut");return end
    end
    local WH_Storage = require "Core/WH_Storage"
    local accKey = authoritativeAccountKey(player)
    if accKey == "" then
        reject("MewShopInvalidRequest")
        return
    end
    if emote then
        local preState = WH_Currency.lookupReceipt(accKey, M.EmoteReceiptId(id))
        if preState == "done" then
            S.SendEmoteUnlocked(player, id)
            reject("MewShopEmoteAlreadyOwned")
            return
        elseif preState == "review" then
            reject("MewShopPendingConfirm")
            return
        end
    end
    local reason = getText("IGUI_WinterHome0844_6088b612e7bd") .. id .. getText("IGUI_WinterHome0844_4d4655d116f7") .. tostring(amount)
    local plan,why = S.PrepareMewCoinChange(S.PlayerKey(player),-total,reason,"mew_shop")
    if not plan then reject(why or "MewInsufficient");return end

    -- Serialize per-account purchase business tx in memory (WH_Storage.runBusinessTx).
    local receipt = nil
    local duplicateCommit = false
    local skipLedgerPublish = false
    local alreadyOwnedInTx = false
    local pendingConfirm = false
    local shopReceiptId = emote and M.EmoteReceiptId(id) or ("mew_shop:" .. tostring(token))
    local txOk = WH_Storage.runBusinessTx(accKey, "mew_shop_" .. tostring(id), function()
        local function rollbackDelivered(items)
            local rollbackFailed = false
            for _, item in ipairs(items) do
                local okRm, removed = pcall(S.RemoveInventoryItem, player, item)
                if not okRm or removed ~= true then rollbackFailed = true end
            end
            return not rollbackFailed
        end

        local function recordSettledReceipt(chargedUnits, deliveryFailed)
            local resultKey = deliveryFailed and "MewShopPartialDelivery" or (emote and "MewShopEmoteUnlocked" or "MewShopBought")
            receipt = {token=token,id=id,amount=chargedUnits,ok=not deliveryFailed,key=resultKey,emoteId=emote and id or nil}
            data.mewPurchaseReceipts = type(data.mewPurchaseReceipts)=="table" and data.mewPurchaseReceipts or {}
            data.mewPurchaseReceipts[#data.mewPurchaseReceipts+1] = receipt
            if #data.mewPurchaseReceipts > 128 then table.remove(data.mewPurchaseReceipts,1) end
            nextNonce(data)
        end

        if emote then
            local txState = WH_Currency.lookupReceipt(accKey, shopReceiptId)
            if txState == "done" then
                alreadyOwnedInTx = true
                return "failed"
            elseif txState == "review" then
                pendingConfirm = true
                return "review"
            end
        else
            -- Check receipt BEFORE spawning items: stop immediately on done (replay) or review (unreadable).
            local preNormal = WH_Currency.lookupReceipt(accKey, shopReceiptId)
            if preNormal == "done" then
                duplicateCommit = true
                skipLedgerPublish = true
                recordSettledReceipt(amount, false)
                return "ok"
            elseif preNormal == "review" then
                pendingConfirm = true
                return "review"
            end
        end

        local delivered = {}
        local failed = false
        if not service and not emote then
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
            if not plan then
                pendingConfirm = true
                return "review"
            end
        end
        plan.receiptId = shopReceiptId
        local okCommit, commitErr, commitStatus = S.CommitMewCoinChange(plan)
        if not okCommit then
            -- WH_Currency.commitDraft returns (false, "uncertain_write", "failed"); recognize both commitErr and commitStatus.
            if commitStatus == "review" or commitErr == "uncertain_write" then
                local postState = WH_Currency.lookupReceipt(accKey, shopReceiptId)
                if postState == "done" then
                    -- Authoritative receipt confirmed on disk: do NOT roll back delivered items; finalize settlement.
                    skipLedgerPublish = true
                    if service then
                        data.extraLifeCharges = math.max(0, math.floor(tonumber(data.extraLifeCharges) or 0)) + 1
                    end
                    if stock then
                        stock.soldByType[id] = math.max(0, tonumber(stock.soldByType[id]) or 0) + chargedUnits
                        stock.revision = math.max(0, math.floor(tonumber(stock.revision) or 0)) + 1
                        if S.InvalidateSharedStateCache then S.InvalidateSharedStateCache() end
                    end
                    recordSettledReceipt(chargedUnits, failed)
                    return "ok"
                elseif postState == "unpaid" then
                    if not rollbackDelivered(delivered) then
                        pendingConfirm = true
                        return "review"
                    end
                    return "failed"
                else
                    pendingConfirm = true
                    return "review"
                end
            end
            if not rollbackDelivered(delivered) then
                pendingConfirm = true
                return "review"
            end
            return "failed"
        end
        duplicateCommit = (commitErr == "duplicate_receipt")
        skipLedgerPublish = duplicateCommit
        if duplicateCommit and #delivered > 0 then
            if not rollbackDelivered(delivered) then
                pendingConfirm = true
                return "review"
            end
        end
        if service and not duplicateCommit then data.extraLifeCharges=math.max(0,math.floor(tonumber(data.extraLifeCharges) or 0))+1 end
        if stock and not duplicateCommit then
            stock.soldByType[id]=math.max(0,tonumber(stock.soldByType[id]) or 0)+chargedUnits
            stock.revision=math.max(0,math.floor(tonumber(stock.revision) or 0))+1
            if S.InvalidateSharedStateCache then S.InvalidateSharedStateCache() end
        end
        recordSettledReceipt(chargedUnits, failed)
        return "ok"
    end)
    if alreadyOwnedInTx then
        S.SendEmoteUnlocked(player, id)
        reject("MewShopEmoteAlreadyOwned")
        return
    end
    if pendingConfirm then
        reject("MewShopPendingConfirm")
        return
    end
    if not txOk or not receipt then
        reject("DeliveryFailed")
        return
    end
    if not skipLedgerPublish then
        safePublish(S.PublishMewCoinChange,plan)
    end
    if stock then safePublish(S.Transmit,C.MANAGED_STOCK_KEY) end
    if emote then safePublish(S.SendEmoteUnlocked, player, id) end
    if S.ActivityBridge and not duplicateCommit then S.ActivityBridge.mew(player,receipt) end
    respond(player,receipt)
end
