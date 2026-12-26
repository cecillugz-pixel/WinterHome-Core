require "MewrenTrading/server_settings"
require "MewrenTrading/protocol"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/trade_service"
require "MewrenTrading/state_sync"

if YeseMarketServer.AuctionLoaded then
    return
end
YeseMarketServer.AuctionLoaded = true

local C = YeseMarketServer.Const
local MAX_COMMAND_NUMBER = YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647

local function auctionEnabled()
    return C.AUCTION_ENABLED == true
end

local function auctionReply(player, action, key, params, sync)
    local taggedSync = {}
    for field, value in pairs(sync or { player = true }) do
        taggedSync[field] = value
    end
    taggedSync.messageAction = action
    YeseMarketServer.Reply(player, key, params, taggedSync)
end

local function auctionDurationSeconds(durationHours)
    durationHours = YeseMarketServer.SafeInt(durationHours, 0, 0, 8760)
    local options = type(C.AUCTION_DURATION_OPTIONS) == "table" and C.AUCTION_DURATION_OPTIONS or { 2, 4, 6, 12, 24, 48, 72 }
    for _, option in ipairs(options) do
        if math.floor(tonumber(option) or 0) == durationHours then
            return durationHours * 3600
        end
    end
    return 0
end

local function activeAuction(row)
    return type(row) == "table" and row.status == "active"
end

local function countActiveAuctions(data)
    local count = 0
    for _, row in ipairs((data and data.list) or {}) do
        if activeAuction(row) then
            count = count + 1
        end
    end
    return count
end

local function findAuction(data, id)
    id = YeseMarketServer.SafeInt(id, 0, 0, MAX_COMMAND_NUMBER)
    if id <= 0 then
        return nil
    end
    for _, row in ipairs((data and data.list) or {}) do
        if activeAuction(row) and YeseMarketServer.SafeInt(row.id, 0, 0, MAX_COMMAND_NUMBER) == id then
            return row
        end
    end
    return nil
end

local function bidStepAmount(basePrice)
    basePrice = YeseMarketServer.SafeInt(basePrice, 1, 1, MAX_COMMAND_NUMBER)
    local stepRate = tonumber(C.AUCTION_BID_STEP_RATE) or 0.10
    local stepFlat = YeseMarketServer.SafeInt(C.AUCTION_MIN_BID_STEP, 1, 1, MAX_COMMAND_NUMBER)
    local stepRateAmount = math.floor(basePrice * stepRate + 0.999)
    return math.max(1, stepFlat, stepRateAmount)
end

local function minBidFor(auction)
    local startPrice = YeseMarketServer.SafeInt(auction and auction.startPrice, 1, 1, MAX_COMMAND_NUMBER)
    local currentBid = YeseMarketServer.SafeInt(auction and auction.currentBid, 0, 0, MAX_COMMAND_NUMBER)
    local bidCount = YeseMarketServer.SafeInt(auction and auction.bidCount, 0, 0, MAX_COMMAND_NUMBER)
    local basePrice = startPrice
    if bidCount > 0 and currentBid > 0 then
        basePrice = currentBid
    end
    local step = bidStepAmount(basePrice)
    return YeseMarketServer.SafeInt(basePrice + step, basePrice + 1, 1, MAX_COMMAND_NUMBER)
end

local function auctionMaxLotTypes()
    return math.max(1, math.floor(tonumber(C.AUCTION_MAX_LOT_TYPES) or 16))
end

local function auctionMaxLineAmount()
    return 10000
end

local function snapshotFullType(snapshot, fallback)
    local fullType = YeseMarketServer.SafeTrimmedString(snapshot and snapshot.item, 128)
    if fullType == "" then
        fullType = YeseMarketServer.SafeTrimmedString(fallback, 128)
    end
    return fullType
end

local function itemNumericId(item)
    if not item or not item.getID then
        return 0
    end
    local ok, value = pcall(function()
        return item:getID()
    end)
    return ok and YeseMarketServer.SafeInt(value, 0, 0, MAX_COMMAND_NUMBER) or 0
end

function YeseMarketServer.AuctionPublicItems(row)
    local items = {}
    local snapshots = type(row and row.itemSnapshots) == "table" and row.itemSnapshots or nil
    if snapshots ~= nil and #snapshots > 0 then
        local grouped = {}
        local order = {}
        for index = 1, #snapshots do
            local fullType = snapshotFullType(snapshots[index], row and row.item)
            if fullType ~= "" then
                local group = grouped[fullType]
                if group == nil then
                    group = { item = fullType, amount = 0 }
                    grouped[fullType] = group
                    table.insert(order, group)
                end
                group.amount = group.amount + 1
            end
        end
        for _, group in ipairs(order) do
            if #items >= auctionMaxLotTypes() then
                break
            end
            local amount = YeseMarketServer.SafeInt(group.amount, 0, 0, auctionMaxLineAmount())
            if amount > 0 then
                table.insert(items, { item = group.item, amount = amount })
            end
        end
        if #items > 0 then
            return items
        end
    end
    if type(row and row.items) == "table" then
        local seen = {}
        local limit = math.min(#row.items, auctionMaxLotTypes())
        for index = 1, limit do
            local entry = row.items[index]
            local fullType = YeseMarketServer.SafeTrimmedString(entry and entry.item, 128)
            local amount = YeseMarketServer.SafeInt(entry and entry.amount, 0, 0, auctionMaxLineAmount())
            if fullType ~= "" and amount > 0 and seen[fullType] ~= true then
                seen[fullType] = true
                table.insert(items, { item = fullType, amount = amount })
            end
        end
        if #items > 0 then
            return items
        end
    end
    local fallbackType = YeseMarketServer.SafeTrimmedString(row and row.item, 128)
    local fallbackAmount = YeseMarketServer.SafeInt(row and row.amount, 1, 1, auctionMaxLineAmount())
    if fallbackType ~= "" then
        table.insert(items, { item = fallbackType, amount = fallbackAmount })
    end
    return items
end

function YeseMarketServer.NormalizeAuctionLotRow(row)
    if type(row) ~= "table" then
        return false
    end
    local items = YeseMarketServer.AuctionPublicItems(row)
    if #items <= 0 then
        return false
    end
    local total = 0
    for _, line in ipairs(items) do
        total = total + line.amount
    end
    row.items = items
    row.item = items[1].item
    row.amount = YeseMarketServer.SafeInt(total, 1, 1, MAX_COMMAND_NUMBER)
    row.itemSnapshots = type(row.itemSnapshots) == "table" and row.itemSnapshots or {}
    return true
end

local function auctionPrimaryItem(row)
    local items = YeseMarketServer.AuctionPublicItems(row)
    if #items > 0 then
        return items[1].item, #items
    end
    return YeseMarketServer.SafeTrimmedString(row and row.item, 128), 1
end

local function auctionLotTotal(row)
    local items = YeseMarketServer.AuctionPublicItems(row)
    local total = 0
    for _, line in ipairs(items) do
        total = total + line.amount
    end
    if total > 0 then
        return total
    end
    return YeseMarketServer.SafeInt(row and row.amount, 1, 1, MAX_COMMAND_NUMBER)
end

local function parseAuctionLotRequests(args)
    local requests = {}
    local seenIds = {}
    local rawItems = type(args and args.items) == "table" and args.items or nil
    if rawItems ~= nil then
        local limit = math.min(#rawItems, auctionMaxLotTypes() + 8)
        for index = 1, limit do
            local entry = rawItems[index]
            local itemId = YeseMarketServer.SafeInt(entry and entry.itemId, 0, 0, MAX_COMMAND_NUMBER)
            local amount = YeseMarketServer.SafeInt(entry and entry.amount, 1, 1, auctionMaxLineAmount())
            if itemId > 0 and seenIds[itemId] ~= true then
                seenIds[itemId] = true
                table.insert(requests, { itemId = itemId, amount = amount })
            end
        end
    end
    if #requests <= 0 then
        local itemId = YeseMarketServer.SafeInt(args and args.itemId, 0, 0, MAX_COMMAND_NUMBER)
        local amount = YeseMarketServer.SafeInt(args and args.amount, 1, 1, auctionMaxLineAmount())
        if itemId > 0 then
            table.insert(requests, { itemId = itemId, amount = amount })
        end
    end
    return requests
end

local function queueAuctionWinnings(bidderKey, snapshots, fallbackType)
    bidderKey = YeseMarketServer.SafeTrimmedString(bidderKey, 128)
    if bidderKey == "" or type(snapshots) ~= "table" or #snapshots <= 0 then
        return false
    end
    local grouped = {}
    local order = {}
    for index = 1, #snapshots do
        local fullType = snapshotFullType(snapshots[index], fallbackType)
        if fullType == "" then
            return false
        end
        local group = grouped[fullType]
        if group == nil then
            group = { item = fullType, snapshots = {} }
            grouped[fullType] = group
            table.insert(order, group)
        end
        table.insert(group.snapshots, snapshots[index])
    end
    if #order <= 0 then
        return false
    end
    local data = YeseMarketServer.PlayerDataByKey(bidderKey)
    data.returns = data.returns or {}
    local startCount = #data.returns
    for _, group in ipairs(order) do
        if not YeseMarketServer.GetScriptItem or not YeseMarketServer.GetScriptItem(group.item) or #group.snapshots <= 0 then
            while #data.returns > startCount do table.remove(data.returns, #data.returns) end
            return false
        end
        table.insert(data.returns, {
            item = group.item,
            amount = #group.snapshots,
            snapshots = group.snapshots,
            source = "auction_won",
        })
    end
    if YeseMarketServer.PersistBucket then
        local okP, pErr, pMeta = YeseMarketServer.PersistBucket(bidderKey)
        if not okP then
            if type(pMeta) == "table" and (pMeta.uncertain == true or pMeta.status == "review") then
                print(string.format("[YeseMarket] CRITICAL: queueAuctionWinnings persist uncertain for %s: %s", tostring(bidderKey), tostring(pErr)))
                return false, pErr, pMeta
            end
            while #data.returns > startCount do table.remove(data.returns, #data.returns) end
            print(string.format("[YeseMarket] queueAuctionWinnings persist failed for %s: %s", tostring(bidderKey), tostring(pErr)))
            return false, pErr, pMeta or { status = "failed", uncertain = false }
        end
    end
    YeseMarketServer.Transmit(bidderKey)
    return true, nil, { status = "ok", uncertain = false }
end

YeseMarketServer.AuctionMinBid = minBidFor

local function refundAuctionBid(bidderKey, bidderName, fullType, amount, typeCount, receiptId)
    bidderKey = YeseMarketServer.SafeTrimmedString(bidderKey, 128)
    amount = YeseMarketServer.SafeInt(amount, 0, 0, MAX_COMMAND_NUMBER)
    typeCount = YeseMarketServer.SafeInt(typeCount, 1, 1, auctionMaxLotTypes())
    if bidderKey == "" or amount <= 0 then
        return true, nil, "ok"
    end
    local opts = (type(receiptId) == "string" and receiptId ~= "") and { receiptId = receiptId } or nil
    local _, okRef, refErr, refStatus = YeseMarketServer.AddCoinsByKey(bidderKey, amount, "auction_refund", opts)
    if not okRef then
        print("[MewrenMarket][Auction] CRITICAL: refundAuctionBid failed for " .. tostring(bidderKey) .. " amount=" .. tostring(amount) .. " err=" .. tostring(refErr))
        return false, refErr, refStatus or "failed"
    end
    if YeseMarketServer.RecordPlayerFlowByKey then
        YeseMarketServer.RecordPlayerFlowByKey(bidderKey, "in", "auction_refund", fullType, 1, amount, { labelKey = "AuctionRefund" })
    end
    local onlinePlayer = YeseMarketServer.GetOnlinePlayerByKey and YeseMarketServer.GetOnlinePlayerByKey(bidderKey) or nil
    if onlinePlayer then
        YeseMarketServer.SendPlayerState(onlinePlayer)
        if typeCount > 1 then
            YeseMarketServer.SendNotice(onlinePlayer, "AuctionOutbidMore", { fullType, typeCount, amount }, YeseMarketServer.NOTICE_COLOR_RADIO)
        else
            YeseMarketServer.SendNotice(onlinePlayer, "AuctionOutbid", { fullType, amount }, YeseMarketServer.NOTICE_COLOR_RADIO)
        end
    end
    return true, nil, "ok"
end

local function removeAuctionAt(data, index)
    if index and index >= 1 and index <= #data.list then
        table.remove(data.list, index)
    end
end

-- M2-R7 Unified Authoritative Auction State Guard (Single Definition)
local function ensureAuctionAuthoritative(auction, data)
    if type(auction) ~= "table" then return false, "missing" end
    if auction.auditLocked == true then return false, "audit_locked" end
    local WH_Storage = require "Core/WH_Storage"
    local WH_Currency = require "Core/WH_Currency"
    local auctionStateId = tostring(auction.id or "a")
    local st, rec = WH_Storage.lookupBusinessSettlement("auction_state", auctionStateId)
    if st == "review" then
        return false, "review"
    elseif st == "absent" then
        return true, nil
    end
    if type(rec) ~= "table" or tostring(rec.auctionId or "") ~= auctionStateId then
        return false, "review"
    end
    if rec.auditLocked == true then
        auction.auditLocked = true
        return false, "audit_locked", rec
    end
    if rec.state == "settled" then
        -- Winner winnings were queued before crash while auction still appears in ModData:
        -- preserve auction & lock winner account for audit instead of re-queueing or deleting.
        auction.auditLocked = true
        if type(rec.winner) == "string" and rec.winner ~= "" then
            pcall(WH_Currency.lockForRecovery, rec.winner, "auction_settled_moddata_lag:" .. auctionStateId)
        end
        YeseMarketServer.Transmit(C.AUCTION_KEY)
        return false, "audit_locked", rec
    end
    if rec.state == "cancelled" or rec.state == "expired" then
        if data and type(data.list) == "table" then
            for idx, row in ipairs(data.list) do
                if row == auction then table.remove(data.list, idx); break end
            end
        end
        YeseMarketServer.Transmit(C.AUCTION_KEY)
        return false, rec.state, rec
    end
    local curCount = YeseMarketServer.SafeInt(auction.bidCount, 0, 0, MAX_COMMAND_NUMBER)
    local recCount = YeseMarketServer.SafeInt(rec.bidCount, 0, 0, MAX_COMMAND_NUMBER)
    if recCount > curCount then
        if rec.bidAmount then auction.currentBid = rec.bidAmount end
        if rec.bidder then auction.currentBidder = rec.bidder end
        if rec.bidderKey then auction.currentBidderKey = rec.bidderKey end
        auction.bidCount = recCount
        if rec.expiresAt then auction.expiresAt = rec.expiresAt end
        YeseMarketServer.Transmit(C.AUCTION_KEY)
        return true, "reconciled", rec
    end
    return true, nil, rec
end

function YeseMarketServer.SettleAuctions()
    local data = YeseMarketServer.DataBucket(C.AUCTION_KEY)
    data.list = type(data.list) == "table" and data.list or {}
    local now = YeseMarketServer.RealTimeSeconds and YeseMarketServer.RealTimeSeconds() or 0
    if now <= 0 then
        return false
    end
    local settled = false
    local index = 1
    while index <= #data.list do
        local row = data.list[index]
        local expiresAt = activeAuction(row) and YeseMarketServer.SafeInt(row.expiresAt, 0, 0, MAX_COMMAND_NUMBER) or 0
        if activeAuction(row) and expiresAt > 0 and now >= expiresAt then
            local okAuth, authState = ensureAuctionAuthoritative(row, data)
            if not okAuth then
                if authState == "cancelled" or authState == "expired" then
                    settled = true
                else
                    index = index + 1
                end
            else
            local newExpiresAt = YeseMarketServer.SafeInt(row.expiresAt, 0, 0, MAX_COMMAND_NUMBER)
            if newExpiresAt > now then
                index = index + 1
            else
            local WH_Storage = require "Core/WH_Storage"
            local auctionId = tostring(row.id or "a")
            local fullType, typeCount = auctionPrimaryItem(row)
            local amount = auctionLotTotal(row)
            local bidCount = YeseMarketServer.SafeInt(row.bidCount, 0, 0, MAX_COMMAND_NUMBER)
            local currentBid = YeseMarketServer.SafeInt(row.currentBid, 0, 0, MAX_COMMAND_NUMBER)
            local bidderKey = YeseMarketServer.SafeTrimmedString(row.currentBidderKey, 128)
            if bidCount <= 0 or currentBid <= 0 or bidderKey == "" then
                -- 流拍：持久化 expired 终态后再移除单据，避免重启后复活
                local okSettle = WH_Storage.recordBusinessSettlement("auction_state", auctionId, {
                    state = "expired", auctionId = row.id, bidCount = 0,
                })
                if okSettle then
                    removeAuctionAt(data, index)
                    settled = true
                    if typeCount > 1 then
                        YeseMarketServer.BroadcastNotice("AuctionFailedBroadcastMore", nil, { fullType, typeCount }, YeseMarketServer.NOTICE_COLOR_GOLD)
                    else
                        YeseMarketServer.BroadcastNotice("AuctionFailedBroadcast", nil, { fullType }, YeseMarketServer.NOTICE_COLOR_GOLD)
                    end
                else
                    index = index + 1
                end
            else
                local snapshots = type(row.itemSnapshots) == "table" and row.itemSnapshots or {}
                local winnerAccKey = YeseMarketServer.AccountNameFromKey(bidderKey)
                local queued = false
                local txOk = WH_Storage.runBusinessTx(winnerAccKey, "auction_settle_" .. auctionId, function()
                    local qOk, _, qMeta = queueAuctionWinnings(bidderKey, snapshots, fullType)
                    if not qOk then
                        if type(qMeta) == "table" and (qMeta.uncertain == true or qMeta.status == "review") then
                            row.auditLocked = true
                            return "review"
                        end
                        return "failed"
                    end
                    local okSettle = WH_Storage.recordBusinessSettlement("auction_state", auctionId, {
                        state = "settled", auctionId = row.id, winner = winnerAccKey,
                        winnerKey = bidderKey, bidAmount = currentBid, bidCount = bidCount,
                    })
                    if not okSettle then
                        row.auditLocked = true
                        return "review"
                    end
                    queued = true
                    return "ok"
                end)
                if txOk and queued then
                    local winnerName = YeseMarketServer.SafeString(row.currentBidder, 64)
                    removeAuctionAt(data, index)
                    settled = true
                    if YeseMarketServer.RecordMarketEvent then
                        YeseMarketServer.RecordMarketEvent("auction", nil, fullType, amount, currentBid, winnerName)
                    end
                    local onlineWinner = YeseMarketServer.GetOnlinePlayerByKey and YeseMarketServer.GetOnlinePlayerByKey(bidderKey) or nil
                    if onlineWinner then
                        YeseMarketServer.SendPlayerState(onlineWinner)
                        if typeCount > 1 then
                            YeseMarketServer.SendNotice(onlineWinner, "AuctionWonMore", { fullType, typeCount, currentBid }, YeseMarketServer.NOTICE_COLOR_RADIO)
                        else
                            YeseMarketServer.SendNotice(onlineWinner, "AuctionWon", { fullType, currentBid }, YeseMarketServer.NOTICE_COLOR_RADIO)
                        end
                    end
                    if typeCount > 1 then
                        YeseMarketServer.BroadcastNotice("AuctionWonBroadcastMore", nil, { winnerName, fullType, typeCount, currentBid }, YeseMarketServer.NOTICE_COLOR_GOLD)
                    else
                        YeseMarketServer.BroadcastNotice("AuctionWonBroadcast", nil, { winnerName, fullType, currentBid }, YeseMarketServer.NOTICE_COLOR_GOLD)
                    end
                else
                    -- 待领队列写入失败：保留单据，下次结算重试，避免物品丢失
                    index = index + 1
                end
            end
            end
            end
        else
            index = index + 1
        end
    end
    if settled then
        YeseMarketServer.Transmit(C.AUCTION_KEY)
        if YeseMarketServer.BroadcastAuctionsState then
            YeseMarketServer.BroadcastAuctionsState(nil)
        end
        if YeseMarketServer.BroadcastStatsState then
            YeseMarketServer.BroadcastStatsState(nil)
        end
    end
    return settled
end

local function findTargetItemInMainInventory(player, itemId)
    local inventory = player and player.getInventory and player:getInventory() or nil
    if not inventory then
        return nil
    end
    if inventory.getItemWithID then
        local okItem, foundItem = pcall(function()
            return inventory:getItemWithID(itemId)
        end)
        if okItem and foundItem then
            return foundItem
        end
    end
    if inventory.getItems then
        local okItems, items = pcall(function()
            return inventory:getItems()
        end)
        if okItems and items and items.size then
            for index = 0, items:size() - 1 do
                local candidate = items:get(index)
                local okId, candidateId = pcall(function()
                    return candidate and candidate:getID()
                end)
                if okId and tonumber(candidateId) == itemId then
                    return candidate
                end
            end
        end
    end
    return nil
end

local function auctionableItem(player, item)
    return item
            and not YeseMarketServer.IsEquippedItem(player, item)
            and YeseMarketServer.IsFullCondition(item)
            and not YeseMarketServer.IsRotten(item)
            and not YeseMarketServer.IsNonEmptyItemContainer(item)
end

function YeseMarketServer.CreateAuction(player, args)
    local action = "CreateAuction"
    args = YeseMarketServer.CommandArgs(args)
    YeseMarketServer.SettleAuctions()
    if not auctionEnabled() then
        auctionReply(player, action, "AuctionDisabled")
        return
    end
    if not YeseMarketServer.IsAdmin(player) then
        auctionReply(player, action, "AuctionNotAdmin")
        return
    end
    local startPrice = YeseMarketServer.SafeInt(args.startPrice, 0, 0, C.AUCTION_MAX_START_PRICE or 999999)
    local durationSeconds = auctionDurationSeconds(args.durationHours)
    local requests = parseAuctionLotRequests(args)

    if startPrice <= 0 then
        auctionReply(player, action, "AuctionInvalidPrice")
        return
    end
    if durationSeconds <= 0 then
        auctionReply(player, action, "AuctionInvalidDuration")
        return
    end
    if #requests <= 0 then
        auctionReply(player, action, "HoldItemFirst")
        return
    end
    if #requests > auctionMaxLotTypes() then
        auctionReply(player, action, "AuctionLotTooMany", { tostring(auctionMaxLotTypes()) })
        return
    end

    local data = YeseMarketServer.DataBucket(C.AUCTION_KEY)
    data.list = type(data.list) == "table" and data.list or {}
    data.nextId = YeseMarketServer.SafeInt(data.nextId, 1, 1, MAX_COMMAND_NUMBER)
    local maxConcurrent = math.max(1, math.floor(tonumber(C.AUCTION_MAX_CONCURRENT) or 5))
    if countActiveAuctions(data) >= maxConcurrent then
        auctionReply(player, action, "AuctionConcurrentLimit", { tostring(maxConcurrent) })
        return
    end

    local inventory = player:getInventory()
    if not inventory then
        auctionReply(player, action, "NotEnoughHeld")
        return
    end

    local lines = {}
    local byType = {}
    for _, request in ipairs(requests) do
        local targetItem = findTargetItemInMainInventory(player, request.itemId)
        if not targetItem then
            auctionReply(player, action, "NotEnoughHeld")
            return
        end
        if targetItem.getContainer then
            local okContainer, itemContainer = pcall(function()
                return targetItem:getContainer()
            end)
            if not okContainer or itemContainer ~= inventory then
                auctionReply(player, action, "NotEnoughHeld")
                return
            end
        end
        local okFullType, selectedFullType = pcall(function()
            return targetItem:getFullType()
        end)
        local fullType = tostring(okFullType and selectedFullType or "")
        if fullType == "" or not YeseMarketServer.GetScriptItem(fullType) then
            auctionReply(player, action, "HoldItemFirst")
            return
        end
        if not auctionableItem(player, targetItem) then
            auctionReply(player, action, "NotFullCondition")
            return
        end
        local line = byType[fullType]
        if line == nil then
            if #lines >= auctionMaxLotTypes() then
                auctionReply(player, action, "AuctionLotTooMany", { tostring(auctionMaxLotTypes()) })
                return
            end
            line = { fullType = fullType, amount = 0, itemIds = {} }
            byType[fullType] = line
            table.insert(lines, line)
        end
        line.amount = YeseMarketServer.SafeInt(line.amount + request.amount, 1, 1, auctionMaxLineAmount())
        table.insert(line.itemIds, request.itemId)
    end

    local reserved = {}
    local validItems = {}
    local publicItems = {}
    for _, line in ipairs(lines) do
        local collected = {}
        for _, itemId in ipairs(line.itemIds) do
            if #collected >= line.amount then
                break
            end
            local preferred = findTargetItemInMainInventory(player, itemId)
            local preferredId = itemNumericId(preferred)
            if preferred and preferredId > 0 and reserved[preferredId] ~= true and auctionableItem(player, preferred) then
                local okType, preferredType = pcall(function()
                    return preferred:getFullType()
                end)
                if okType and tostring(preferredType or "") == line.fullType then
                    table.insert(collected, preferred)
                    reserved[preferredId] = true
                end
            end
        end
        if #collected < line.amount then
            local extras = YeseMarketServer.FindMainInventoryItems(player, line.fullType, line.amount + 16)
            for _, inventoryItem in ipairs(extras or {}) do
                if #collected >= line.amount then
                    break
                end
                local extraId = itemNumericId(inventoryItem)
                if extraId > 0 and reserved[extraId] ~= true and auctionableItem(player, inventoryItem) then
                    table.insert(collected, inventoryItem)
                    reserved[extraId] = true
                end
            end
        end
        if #collected < line.amount then
            auctionReply(player, action, "NotEnoughHeld")
            return
        end
        for _, collectedItem in ipairs(collected) do
            table.insert(validItems, collectedItem)
        end
        table.insert(publicItems, { item = line.fullType, amount = #collected })
    end
    if #validItems <= 0 or #publicItems <= 0 then
        auctionReply(player, action, "HoldItemFirst")
        return
    end

    local itemSnapshots = {}
    for i = 1, #validItems do
        local okSnapshot, snapshot = pcall(function()
            return YeseMarketServer.CaptureListingItemData(validItems[i])
        end)
        if not okSnapshot or not snapshot then
            auctionReply(player, action, "AuctionSnapshotFailed")
            return
        end
        table.insert(itemSnapshots, snapshot)
    end

    local removedSnapshots = {}
    for i = 1, #validItems do
        if not YeseMarketServer.RemoveInventoryItem(player, validItems[i]) then
            for _, snapshot in ipairs(removedSnapshots) do
                YeseMarketServer.AddInventoryItemFromSnapshot(player, snapshot, snapshotFullType(snapshot, publicItems[1].item))
            end
            auctionReply(player, action, "NotEnoughHeld")
            return
        end
        table.insert(removedSnapshots, itemSnapshots[i])
    end

    local now = YeseMarketServer.RealTimeSeconds()
    local auction = {
        id = data.nextId,
        item = publicItems[1].item,
        amount = #validItems,
        items = publicItems,
        itemSnapshots = itemSnapshots,
        startPrice = startPrice,
        currentBid = 0,
        currentBidder = "",
        currentBidderKey = "",
        bidCount = 0,
        createdBy = YeseMarketServer.PlayerName(player),
        createdByKey = YeseMarketServer.PlayerKey(player),
        createdAt = now,
        expiresAt = now + durationSeconds,
        status = "active",
    }
    data.nextId = data.nextId + 1
    table.insert(data.list, auction)
    YeseMarketServer.Transmit(C.AUCTION_KEY)

    auctionReply(player, action, "AuctionCreated", { tostring(startPrice) }, { player = true, auction = true })
    if YeseMarketServer.BroadcastAuctionsState then
        YeseMarketServer.BroadcastAuctionsState(player)
    end
    local typeCount = #publicItems
    local noticeName = YeseMarketServer.PlayerName(player)
    if typeCount > 1 then
        local noticeParams = { noticeName, publicItems[1].item, typeCount, startPrice }
        YeseMarketServer.SendNotice(player, "AuctionCreatedBroadcastMore", noticeParams, YeseMarketServer.NOTICE_COLOR_RADIO)
        YeseMarketServer.BroadcastNotice("AuctionCreatedBroadcastMore", player, noticeParams, YeseMarketServer.NOTICE_COLOR_GOLD)
    else
        local noticeParams = { noticeName, publicItems[1].item, startPrice }
        YeseMarketServer.SendNotice(player, "AuctionCreatedBroadcast", noticeParams, YeseMarketServer.NOTICE_COLOR_RADIO)
        YeseMarketServer.BroadcastNotice("AuctionCreatedBroadcast", player, noticeParams, YeseMarketServer.NOTICE_COLOR_GOLD)
    end
end

function YeseMarketServer.BidAuction(player, args)
    local action = "BidAuction"
    args = YeseMarketServer.CommandArgs(args)
    YeseMarketServer.SettleAuctions()
    if not auctionEnabled() then
        auctionReply(player, action, "AuctionDisabled")
        return
    end
    local data = YeseMarketServer.DataBucket(C.AUCTION_KEY)
    data.list = type(data.list) == "table" and data.list or {}
    local auction = findAuction(data, args.id)
    if not auction then
        auctionReply(player, action, "AuctionNotFound")
        return
    end
    local minBid = minBidFor(auction)
    local bidAmount = YeseMarketServer.SafeInt(args.amount, 0, 0, MAX_COMMAND_NUMBER)
    if bidAmount < minBid then
        auctionReply(player, action, "AuctionBidTooLow", { tostring(minBid) })
        return
    end

    local playerKey = YeseMarketServer.PlayerKey(player)
    local lotItem, typeCount = auctionPrimaryItem(auction)
    local oldBid = YeseMarketServer.SafeInt(auction.currentBid, 0, 0, MAX_COMMAND_NUMBER)
    local oldBidderKey = YeseMarketServer.SafeTrimmedString(auction.currentBidderKey, 128)
    local isSelfRaise = oldBidderKey ~= "" and oldBidderKey == playerKey
    local delta = bidAmount
    if isSelfRaise then
        delta = bidAmount - oldBid
    end
    if delta <= 0 then
        auctionReply(player, action, "AuctionBidTooLow", { tostring(minBid) })
        return
    end
    local WH_Currency = require "Core/WH_Currency"
    local WH_Storage = require "Core/WH_Storage"
    local bidderAccKey = YeseMarketServer.PlayerName(player)
    local hasOldBidder = (oldBidderKey ~= "" and not isSelfRaise)
    local oldAccKey = hasOldBidder and YeseMarketServer.AccountNameFromKey(oldBidderKey) or nil
    if WH_Currency.isRecoveryLocked(bidderAccKey) then
        auctionReply(player, action, "NoMoney"); return
    end
    if hasOldBidder and (WH_Currency.isRecoveryLocked(oldAccKey) or YeseMarketServer.CoinRoomByKey(oldBidderKey) < oldBid) then
        auctionReply(player, action, "AuctionNotFound"); return
    end
    local auctionStateId = tostring(auction.id or "a")
    local okAuth, authState = ensureAuctionAuthoritative(auction, data)
    if not okAuth then
        auctionReply(player, action, "AuctionNotFound"); return
    elseif authState == "reconciled" then
        auctionReply(player, action, "AuctionBidTooLow", { tostring(minBidFor(auction)) }, { player = true, auction = true })
        return
    end
    -- P1-01 (R5): NEVER pass reusable receiptId on rollbackable Pay/refundAuctionBid!
    local txKeys = hasOldBidder and { bidderAccKey, oldAccKey } or bidderAccKey
    local txTag = "auction_bid_" .. auctionStateId
    local failKey = "NoMoney"
    local txOk = WH_Storage.runBusinessTx(txKeys, txTag, function()
        local okPay, _, payStatus = YeseMarketServer.Pay(player, delta, "auction_bid")
        if not okPay then
            failKey = "NoMoney"
            return payStatus == "review" and "review" or "failed"
        end
        if hasOldBidder then
            local okRef, _, refStatus = refundAuctionBid(oldBidderKey, auction.currentBidder, lotItem, oldBid, typeCount)
            if not okRef then
                failKey = "AuctionNotFound"
                if refStatus == "review" then return "review" end
                local _, okBack, _, backStatus = YeseMarketServer.AddCoins(player, delta, "auction_bid_rollback")
                if not okBack or backStatus == "review" then return "review" end
                return "failed"
            end
        end

        auction.currentBid = bidAmount
        auction.currentBidder = YeseMarketServer.PlayerName(player)
        auction.currentBidderKey = playerKey
        auction.bidCount = YeseMarketServer.SafeInt(auction.bidCount, 0, 0, MAX_COMMAND_NUMBER) + 1
        local now = YeseMarketServer.RealTimeSeconds()
        if C.AUCTION_ANTISNIPE_ENABLED == true and now > 0 then
            local windowSeconds = math.max(0, math.floor(tonumber(C.AUCTION_ANTISNIPE_WINDOW_MIN) or 0)) * 60
            local extendSeconds = math.max(1, math.floor(tonumber(C.AUCTION_ANTISNIPE_EXTEND_MIN) or 5)) * 60
            local expiresAt = YeseMarketServer.SafeInt(auction.expiresAt, 0, 0, MAX_COMMAND_NUMBER)
            if windowSeconds > 0 and expiresAt > 0 and expiresAt - now <= windowSeconds then
                auction.expiresAt = math.max(expiresAt, now + extendSeconds)
            end
        end

        local okSettle = WH_Storage.recordBusinessSettlement("auction_state", auctionStateId, {
            state = "active", auctionId = auction.id, bidder = bidderAccKey, bidderKey = playerKey, oldBidder = oldAccKey, bidAmount = bidAmount, bidCount = auction.bidCount, expiresAt = auction.expiresAt,
        })
        if not okSettle then return "review" end
        return "ok"
    end)
    if not txOk then
        auctionReply(player, action, failKey)
        return
    end
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "auction_bid", lotItem, 1, delta, { labelKey = "AuctionBid" })
    end

    YeseMarketServer.Transmit(C.AUCTION_KEY)
    auctionReply(player, action, "AuctionBidPlaced", { tostring(bidAmount) }, { player = true, auction = true })
    if YeseMarketServer.BroadcastAuctionsState then
        YeseMarketServer.BroadcastAuctionsState(player)
    end
end

function YeseMarketServer.CancelAuction(player, args)
    local action = "CancelAuction"
    args = YeseMarketServer.CommandArgs(args)
    YeseMarketServer.SettleAuctions()
    if not auctionEnabled() then
        auctionReply(player, action, "AuctionDisabled")
        return
    end
    if not YeseMarketServer.IsAdmin(player) then
        auctionReply(player, action, "AuctionNotAdmin")
        return
    end
    local data = YeseMarketServer.DataBucket(C.AUCTION_KEY)
    data.list = type(data.list) == "table" and data.list or {}
    local auction = findAuction(data, args.id)
    if not auction then
        auctionReply(player, action, "AuctionNotFound")
        return
    end

    local okAuth, authState = ensureAuctionAuthoritative(auction, data)
    if not okAuth then
        if authState == "cancelled" then
            auctionReply(player, action, "AuctionCancelled", nil, { auction = true })
            return
        end
        auctionReply(player, action, "AuctionNotFound")
        return
    end
    local fullType, typeCount = auctionPrimaryItem(auction)
    -- 取消即销毁：物品快照直接丢弃，不恢复、不入任何待领队列
    local oldBid = YeseMarketServer.SafeInt(auction.currentBid, 0, 0, MAX_COMMAND_NUMBER)
    local oldBidderKey = YeseMarketServer.SafeTrimmedString(auction.currentBidderKey, 128)
    if oldBidderKey ~= "" and oldBid > 0 then
        local WH_Storage = require "Core/WH_Storage"
        local oldAccKey = YeseMarketServer.AccountNameFromKey(oldBidderKey)
        local cancelSettleId = tostring(auction.id or "a")
        local txOk = WH_Storage.runBusinessTx(oldAccKey, "auction_cancel_" .. cancelSettleId, function()
            local okRef, _, refStatus = refundAuctionBid(oldBidderKey, auction.currentBidder, fullType, oldBid, typeCount, "auction_cancel_ref:" .. cancelSettleId)
            if not okRef then
                return refStatus == "review" and "review" or "failed"
            end
            for index, row in ipairs(data.list) do
                if row == auction then
                    table.remove(data.list, index)
                    break
                end
            end
            local okSettle = WH_Storage.recordBusinessSettlement("auction_state", cancelSettleId, {
                state = "cancelled", auctionId = auction.id, refundedTo = oldAccKey, amount = oldBid,
            })
            if not okSettle then return "review" end
            return "ok"
        end)
        if not txOk then
            auctionReply(player, action, "AuctionNotFound")
            return
        end
    else
        local WH_Storage = require "Core/WH_Storage"
        local cancelSettleId = tostring(auction.id or "a")
        local okSettle = WH_Storage.recordBusinessSettlement("auction_state", cancelSettleId, {
            state = "cancelled", auctionId = auction.id, amount = 0,
        })
        if not okSettle then
            auctionReply(player, action, "AuctionNotFound")
            return
        end
        for index, row in ipairs(data.list) do
            if row == auction then
                table.remove(data.list, index)
                break
            end
        end
    end
    YeseMarketServer.Transmit(C.AUCTION_KEY)

    auctionReply(player, action, "AuctionCancelled", nil, { player = true, auction = true })
    if YeseMarketServer.BroadcastAuctionsState then
        YeseMarketServer.BroadcastAuctionsState(player)
    end
    if typeCount > 1 then
        YeseMarketServer.BroadcastNotice("AuctionCancelledBroadcastMore", player, { fullType, typeCount }, YeseMarketServer.NOTICE_COLOR_GOLD)
    else
        YeseMarketServer.BroadcastNotice("AuctionCancelledBroadcast", player, { fullType }, YeseMarketServer.NOTICE_COLOR_GOLD)
    end
end
