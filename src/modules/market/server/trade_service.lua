require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"
require "MewrenTrading/market_rotation"
require "MewrenTrading/economy_service"
require "MewrenTrading/state_sync"

if YeseMarketServer.TradesLoaded then
    return
end
YeseMarketServer.TradesLoaded = true

local C = YeseMarketServer.Const
local MAX_COMMAND_NUMBER = YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647
local indexListing
local indexBuyOrder
local function tradeExpirySeconds()
    local hours = YeseMarketServer.SafeInt(C.TRADE_LISTING_EXPIRY_HOURS or 72, 72, 1, 72)
    return hours * 60 * 60
end

function YeseMarketServer.TradeExpirySeconds()
    return tradeExpirySeconds()
end

function YeseMarketServer.TradeExpiryCheckIntervalSeconds()
    return YeseMarketServer.SafeInt(C.TRADE_EXPIRY_CHECK_INTERVAL_SECONDS or 600, 600, 1, 600)
end

local function maxTradeAmount()
    return YeseMarketServer.SafeInt(C.MAX_BUY_ORDER_AMOUNT or 100, 100, 1, 100)
end

local function maxRecycleAmount()
    return YeseMarketServer.SafeInt(C.MAX_RECYCLE_AMOUNT or 100, 100, 1, 10000)
end

local function recycleItemValue(unitPrice, inventoryItem)
    local weight = 1
    if inventoryItem ~= nil and inventoryItem.getActualWeight ~= nil then
        local ok, value = pcall(function()
            return inventoryItem:getActualWeight()
        end)
        if ok then
            weight = value
        end
    end
    return YeseMarket.ManagedCatalog.RecycleItemValue(unitPrice, weight)
end

local function recycleFlowItems(removedByType, removedTypeOrder)
    local rows = {}
    for _, fullType in ipairs(removedTypeOrder or {}) do
        local amount = math.max(0, math.floor(tonumber(removedByType and removedByType[fullType]) or 0))
        if fullType ~= "" and amount > 0 then
            table.insert(rows, { item = fullType, amount = amount })
        end
    end
    return rows
end

local function recycleLogItemDetails(items)
    local parts = {}
    for _, row in ipairs(items or {}) do
        local fullType = tostring(row and row.item or "")
        local amount = math.max(0, math.floor(tonumber(row and row.amount) or 0))
        if fullType ~= "" and amount > 0 then
            table.insert(parts, fullType .. " x" .. tostring(amount))
        end
    end
    return table.concat(parts, ", ")
end

local function safeTradePrice(value)
    return YeseMarketServer.SafeInt(value, 0, nil, C.MAX_TRADE_PRICE or 9999)
end

local function safeTotal(unitPrice, amount)
    unitPrice = YeseMarketServer.SafeInt(unitPrice, 0, nil, MAX_COMMAND_NUMBER)
    amount = YeseMarketServer.SafeInt(amount, 0, nil, MAX_COMMAND_NUMBER)
    if unitPrice <= 0 or amount <= 0 then
        return 0
    end
    return YeseMarketServer.SafeInt(unitPrice * amount, 0, 0, MAX_COMMAND_NUMBER)
end

local function realTimeSeconds()
    if getTimestamp then
        local ok, value = pcall(function()
            return getTimestamp()
        end)
        value = tonumber(ok and value or nil)
        if value and value > 0 then
            return math.floor(value)
        end
    end
    return 0
end

YeseMarketServer.RealTimeSeconds = realTimeSeconds

-- PZCalendar 使用服务器本地时区；Kahlua os.date 默认 UTC，不能用于本地零点额度。
local function recycleCalendarSnapshot()
    if PZCalendar == nil or PZCalendar.getInstance == nil then return nil end
    local ok, year, month, day, hour, minute, second = pcall(function()
        local calendar = PZCalendar.getInstance()
        return calendar:get(1), calendar:get(2) + 1, calendar:get(5), calendar:get(11), calendar:get(12), calendar:get(13)
    end)
    if ok and tonumber(year) ~= nil and tonumber(month) ~= nil and tonumber(day) ~= nil
            and tonumber(hour) ~= nil and tonumber(minute) ~= nil and tonumber(second) ~= nil then
        return math.floor(year) * 10000 + math.floor(month) * 100 + math.floor(day),
            math.floor(hour), math.floor(minute), math.floor(second)
    end
    return nil
end

local function recycleAllowance(player)
    local limit = YeseMarketServer.SafeInt(C.RECYCLE_REAL_DAY_LIMIT, 0, 0, 1000000)
    if limit <= 0 then return nil, nil end
    local day, hour, minute, second = recycleCalendarSnapshot()
    if day == nil then return 0, nil end
    local data = YeseMarketServer.PlayerData(player)
    local storedDay = tonumber(data.recycleRealDay) or 0
    local reset = false
    if day > storedDay then
        data.recycleRealDay = day
        data.recycleRealDayCount = 0
        reset = true
    end
    -- 系统时间倒退不重复发放已用额度。
    local used = YeseMarketServer.SafeInt(data.recycleRealDayCount, 0, 0, MAX_COMMAND_NUMBER)
    local now = realTimeSeconds()
    local untilReset = 86400 - hour * 3600 - minute * 60 - second
    local resetAt = now > 0 and now + math.max(1, untilReset) or 0
    return math.max(0, limit - used), { data = data, used = used, limit = limit, resetAt = resetAt, reset = reset }
end

local function recordRecycleAllowance(player, allowance, count)
    if allowance == nil then return end
    allowance.data.recycleRealDayCount = allowance.used + count
    YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
end

local function rejectRecycleAllowance(player, allowance)
    local key = allowance ~= nil and "RecycleQuotaReached" or "RecycleQuotaClockUnavailable"
    YeseMarketServer.Reply(player, key, nil, { player = true })
end

function YeseMarketServer.RecycleQuotaPlayerState(player)
    local remaining, allowance = recycleAllowance(player)
    if remaining == nil then return nil end
    if allowance == nil or allowance.resetAt <= 0 then return { enabled = true, available = false } end
    if allowance.reset == true then
        YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    end
    return {
        enabled = true,
        limit = allowance.limit,
        remaining = remaining,
        resetAt = allowance.resetAt,
    }
end

local function storedListingAmount(value)
    return YeseMarketServer.SafeInt(value, 0, 0, 10000)
end

local function activeTradeListing(listing)
    return type(listing) == "table"
            and listing.sold ~= true
            and listing.cancelled ~= true
            and listing.expired ~= true
            and storedListingAmount(listing.amount) > 0
end

local function resetListingExpiry(listing, now)
    if type(listing) ~= "table" then
        return
    end
    now = math.floor(tonumber(now) or realTimeSeconds())
    if now <= 0 then
        return
    end
    if math.floor(tonumber(listing.listedAt) or 0) <= 0 then
        listing.listedAt = now
    end
    listing.updatedAt = now
    listing.expiresAt = now + tradeExpirySeconds()
    if indexListing then
        indexListing(listing)
    end
end

local function ensureListingExpiry(listing, now)
    if not activeTradeListing(listing) then
        return false
    end
    if math.floor(tonumber(listing.expiresAt) or 0) > 0 then
        return false
    end
    resetListingExpiry(listing, now)
    return math.floor(tonumber(listing.expiresAt) or 0) > 0
end

local function activeBuyOrder(order)
    return type(order) == "table"
            and order.cancelled ~= true
            and order.completed ~= true
            and order.expired ~= true
            and YeseMarketServer.SafeInt(order.remaining, 0, 0, maxTradeAmount()) > 0
end

local function resetBuyOrderExpiry(order, now)
    if type(order) ~= "table" then
        return
    end
    now = math.floor(tonumber(now) or realTimeSeconds())
    if now <= 0 then
        return
    end
    if math.floor(tonumber(order.listedAt) or 0) <= 0 then
        order.listedAt = now
    end
    order.updatedAt = now
    order.expiresAt = now + tradeExpirySeconds()
    if indexBuyOrder then
        indexBuyOrder(order)
    end
end

local function ensureBuyOrderExpiry(order, now)
    if not activeBuyOrder(order) then
        return false
    end
    if math.floor(tonumber(order.expiresAt) or 0) > 0 then
        return false
    end
    resetBuyOrderExpiry(order, now)
    return math.floor(tonumber(order.expiresAt) or 0) > 0
end

local tradeExpiryIndex = { heap = {}, built = false }

local function expiryNodeDueAt(node)
    return node.retryAt or node.expiresAt
end

local function expiryNodeLess(left, right)
    if expiryNodeDueAt(left) ~= expiryNodeDueAt(right) then
        return expiryNodeDueAt(left) < expiryNodeDueAt(right)
    end
    return tostring(left.kind) < tostring(right.kind)
end

local function expiryHeapPush(node)
    local heap = tradeExpiryIndex.heap
    local index = #heap + 1
    heap[index] = node
    while index > 1 do
        local parent = math.floor(index / 2)
        if not expiryNodeLess(heap[index], heap[parent]) then break end
        heap[index], heap[parent] = heap[parent], heap[index]
        index = parent
    end
end

local function expiryHeapPop()
    local heap = tradeExpiryIndex.heap
    local first = heap[1]
    local last = table.remove(heap)
    if #heap > 0 and last then
        heap[1] = last
        local index = 1
        while true do
            local left = index * 2
            local right = left + 1
            local smallest = index
            if left <= #heap and expiryNodeLess(heap[left], heap[smallest]) then smallest = left end
            if right <= #heap and expiryNodeLess(heap[right], heap[smallest]) then smallest = right end
            if smallest == index then break end
            heap[index], heap[smallest] = heap[smallest], heap[index]
            index = smallest
        end
    end
    return first
end

indexListing = function(listing)
    local expiresAt = math.floor(tonumber(listing and listing.expiresAt) or 0)
    if tradeExpiryIndex.built and activeTradeListing(listing) and expiresAt > 0 then
        expiryHeapPush({ kind = "listing", record = listing, expiresAt = expiresAt })
    end
end

indexBuyOrder = function(order)
    local expiresAt = math.floor(tonumber(order and order.expiresAt) or 0)
    if tradeExpiryIndex.built and activeBuyOrder(order) and expiresAt > 0 then
        expiryHeapPush({ kind = "order", record = order, expiresAt = expiresAt })
    end
end

function YeseMarketServer.RebuildTradeExpiryIndex()
    tradeExpiryIndex.heap = {}
    tradeExpiryIndex.built = false
    local now = realTimeSeconds()
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    trades.list = trades.list or {}
    for _, listing in ipairs(trades.list) do
        if ensureListingExpiry(listing, now) and YeseMarketServer.SaveListingRecord then
            local okS, sErr = YeseMarketServer.SaveListingRecord(listing, trades)
            if not okS then
                print("[YeseMarket][CRITICAL] RebuildTradeExpiryIndex failed saving listing expiry L-" .. tostring(listing.id) .. ": " .. tostring(sErr))
            end
        end
        if activeTradeListing(listing) and math.floor(tonumber(listing.expiresAt) or 0) > 0 then
            expiryHeapPush({ kind = "listing", record = listing, expiresAt = math.floor(listing.expiresAt) })
        end
    end
    local orders = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    orders.list = orders.list or {}
    for _, order in ipairs(orders.list) do
        if ensureBuyOrderExpiry(order, now) and YeseMarketServer.SaveBuyOrderRecord then
            local okS, sErr = YeseMarketServer.SaveBuyOrderRecord(order, orders)
            if not okS then
                print("[YeseMarket][CRITICAL] RebuildTradeExpiryIndex failed saving buy order expiry B-" .. tostring(order.id) .. ": " .. tostring(sErr))
            end
        end
        if (activeBuyOrder(order) or order.refundPending == true) and math.floor(tonumber(order.expiresAt) or 0) > 0 then
            expiryHeapPush({ kind = "order", record = order, expiresAt = math.floor(order.expiresAt) })
        end
    end
    tradeExpiryIndex.built = true
end

local function comparableUsedDelta(value)
    value = tonumber(value)
    if value == nil then
        return nil
    end
    return math.floor((math.max(0, math.min(1, value)) * 10000) + 0.5)
end

local function sameListingUsedDelta(listing, expectedUsedDelta)
    return comparableUsedDelta(listing and listing.usedDelta) == comparableUsedDelta(expectedUsedDelta)
end

local function tradeAction(command, args)
    return {
        command = command,
        requestId = YeseMarketServer.SafeInt(args and args.tradeRequestId, 0, 0, 2147483647),
    }
end

local function tradeReply(player, action, key, params, sync)
    local taggedSync = {}
    for field, value in pairs(sync or { player = true }) do
        taggedSync[field] = value
    end
    taggedSync.messageAction = action.command
    if action.requestId > 0 then
        taggedSync.tradeRequestId = action.requestId
    end
    YeseMarketServer.Reply(player, key, params, taggedSync)
end

local function matchingRestockListing(listing, sellerKey, fullType, recordedMediaIndex, expectedUsedDelta)
    return activeTradeListing(listing)
            and tostring(listing.sellerKey or "") == tostring(sellerKey or "")
            and tostring(listing.item or "") == tostring(fullType or "")
            and math.floor(tonumber(listing.recordedMediaIndex or -1) or -1) == math.floor(tonumber(recordedMediaIndex or -1) or -1)
            and sameListingUsedDelta(listing, expectedUsedDelta)
end

local function findRestockListing(trades, sellerKey, fullType, price, recordedMediaIndex, expectedUsedDelta)
    local priceMismatch = nil
    for _, listing in ipairs((trades and trades.list) or {}) do
        if matchingRestockListing(listing, sellerKey, fullType, recordedMediaIndex, expectedUsedDelta) then
            if safeTradePrice(listing.price) == price then
                return listing, nil
            end
            priceMismatch = priceMismatch or listing
        end
    end
    return nil, priceMismatch
end

local MAX_SETTLEMENT_ID_PROBE = 256

local function lookupDurableSettlement(storage, domain, id)
    if type(storage) ~= "table" or type(storage.lookupBusinessSettlement) ~= "function" then
        return "review", nil, "storage_unavailable"
    end
    local callOk, st, rec, err = pcall(storage.lookupBusinessSettlement, domain, tostring(id))
    if not callOk then
        return "review", nil, tostring(st)
    end
    if st == "absent" or st == "settled" or st == "review" then
        return st, rec, err
    end
    return "review", nil, "invalid_settlement_state"
end

-- Resolves the next verified-absent trade listing ID without consuming it yet.
-- Advances trades.nextId only past in-memory duplicates or confirmed "settled" IDs;
-- aborts cleanly on "review", storage error, or excessive consecutive probes.
local function resolveNextTradeListingId(trades, storage)
    trades.nextId = YeseMarketServer.SafeInt(trades.nextId, 1, 1, MAX_COMMAND_NUMBER)
    local seen = {}
    for _, listing in ipairs(trades.list or {}) do
        if listing and listing.id ~= nil then
            seen[tostring(listing.id)] = true
        end
    end
    local candidate = trades.nextId
    local probes = 0
    while true do
        if candidate > MAX_COMMAND_NUMBER then
            return nil, nil, "id_exhausted"
        end
        local key = tostring(candidate)
        local isQuarantined = YeseMarketServer.IsShardQuarantined and YeseMarketServer.IsShardQuarantined(C.TRADE_KEY, key)
        if seen[key] or isQuarantined then
            candidate = candidate + 1
            trades.nextId = candidate
        else
            probes = probes + 1
            if probes > MAX_SETTLEMENT_ID_PROBE then
                return nil, nil, "id_probe_limit"
            end
            local hasDisk, diskErr = false, nil
            if YeseMarketServer.HasShardOnDisk then
                hasDisk, diskErr = YeseMarketServer.HasShardOnDisk(C.TRADE_KEY, key)
                if diskErr then return nil, nil, diskErr end
            end
            if hasDisk then
                print(string.format("[YeseMarket][WARN] skipping orphan listing shard on disk: id=%s", key))
                candidate = candidate + 1
                trades.nextId = candidate
            else
                local st, _, err = lookupDurableSettlement(storage, "trade_listing", key)
                if st == "absent" then
                    trades.nextId = candidate
                    return key, candidate, nil
                elseif st == "settled" then
                    candidate = candidate + 1
                    trades.nextId = candidate
                else
                    return nil, nil, err or "settlement_review"
                end
            end
        end
    end
end

local function findTradeListing(trades, args)
    args = YeseMarketServer.CommandArgs(args)
    trades.list = trades.list or {}
    local id = YeseMarketServer.SafeTrimmedString(args.id, 128)
    if id ~= "" then
        for index, listing in ipairs(trades.list) do
            if listing and tostring(listing.id or "") == id then
                return listing, index
            end
        end
        return nil, nil
    end
    local index = YeseMarketServer.SafeInt(args.index, 0, nil, MAX_COMMAND_NUMBER)
    if index > 0 then
        return trades.list[index], index
    end
    return nil, nil
end

local function tryGetRecordedMediaIndex(item)
    if not item then
        return -1
    end
    if item.getRecordedMediaIndexInteger then
        local ok, value = pcall(function()
            return item:getRecordedMediaIndexInteger()
        end)
        if ok and value ~= nil then
            return math.floor(tonumber(value) or -1)
        end
    end
    if item.getRecordedMediaIndex then
        local ok, value = pcall(function()
            return item:getRecordedMediaIndex()
        end)
        if ok and value ~= nil then
            return math.floor(tonumber(value) or -1)
        end
    end
    return -1
end

local snapshotItemType

local function logDeliveryFailure(stage, fullType, detail)
    stage = YeseMarketServer.SafeString(stage, 96)
    fullType = YeseMarketServer.SafeString(fullType, 128)
    detail = YeseMarketServer.SafeString(detail, 512)
    print("[YeseMarket] DeliveryFailed stage=" .. stage .. " item=" .. fullType .. " detail=" .. detail)
end

local function replyDeliveryFailed(player, stage, fullType, detail, action)
    logDeliveryFailure(stage, fullType, detail)
    if action then
        tradeReply(player, action, "DeliveryFailed")
    else
        YeseMarketServer.Reply(player, "DeliveryFailed")
    end
end

local function callItemGetter(item, methodName)
    if not item or not methodName then
        return false, nil
    end
    return pcall(function()
        local method = item[methodName]
        if not method then
            return nil
        end
        return method(item)
    end)
end

local function itemUsedDelta(item)
    local ok, value = callItemGetter(item, "getUsedDelta")
    value = tonumber(ok and value or nil)
    if value == nil then
        return nil
    end
    if value < 0 then
        return 0
    end
    if value > 1 then
        return 1
    end
    return value
end

local function clearRestoredItemDisplayName(item)
    if item and item.setCustomName then
        pcall(function()
            item:setCustomName(false)
        end)
    end
end

local function addRestoredItemToInventory(player, item)
    if not YeseMarketServer.IsPlayerObject(player) or not item or not player.getInventory then
        return nil
    end
    local inventory = player:getInventory()
    if not inventory or not inventory.AddItem then
        return nil
    end
    local ok, addedItem = pcall(function()
        return inventory:AddItem(item)
    end)
    if not ok or not addedItem then
        return nil
    end
    if YeseMarketServer.SyncInventoryAdd then
        YeseMarketServer.SyncInventoryAdd(player, addedItem)
    end
    if YeseMarketServer.MarkInventoryDirty then
        YeseMarketServer.MarkInventoryDirty(player, inventory)
    end
    if YeseMarketServer.SyncInventoryStats then
        YeseMarketServer.SyncInventoryStats(addedItem)
    end
    return addedItem
end

local function getItemFullType(item)
    if item and item.getFullType then
        local ok, fullType = pcall(function()
            return item:getFullType()
        end)
        if ok and fullType then
            return tostring(fullType)
        end
    end
    return ""
end

local function isNonEmptyItemContainer(item)
    if not item or not item.getInventory then
        return false
    end
    local okInventory, inventory = pcall(function()
        return item:getInventory()
    end)
    if not okInventory or not inventory then
        return false
    end
    if inventory.isEmpty then
        local okEmpty, empty = pcall(function()
            return inventory:isEmpty()
        end)
        if okEmpty then
            return empty ~= true
        end
    end
    if inventory.getItems then
        local okItems, items = pcall(function()
            return inventory:getItems()
        end)
        if okItems and items and items.size then
            return items:size() > 0
        end
    end
    return false
end

local STRUCTURED_SNAPSHOT_FORMAT = "YeseMarket.structured.v1"
local STRUCTURED_SNAPSHOT_MAX_DEPTH = 3
local STRUCTURED_STRING_LIMIT = 65535

local STRUCTURED_SCALAR_FIELDS = {}
local FIELD_PATTERNS = {
    i = { "int", "get" },
    f = { "float", "get" },
    s = { "string", "get" },
    b = { "boolean", "is" },
    g = { "boolean", "get" },
    p = { "boolean", "" },
}
local STRUCTURED_SCALAR_SCHEMA = [[
i:conditionMax i:condition i:headCondition f:sharpness i:haveBeenRepaired i:timesRepaired i:timesHeadRepaired b:broken
f:bloodLevel f:dirtiness f:wetness i:currentUses f:currentUsesFloat f:usedDelta f:useDelta i:uses
i:count f:ticks i:ticksPerEquipUse s:replaceOnDeplete s:onCooked s:onEat s:useOnConsume b:useWhileEquiped
b:useWhileUnequiped f:weightEmpty p:canConsolidate f:age f:lastAged b:isCookable f:cookingTime f:minutesToCook
f:minutesToBurn b:cooked b:burnt i:offAge i:offAgeMax b:badCold b:goodHot b:cookedInMicrowave
f:heat f:enduranceChange f:endChange f:hungChange f:baseHunger f:thirstChange f:unhappyChange f:boredomChange
f:stressChange b:rotten x:dangerousUncooked:isbDangerousUncooked:setbDangerousUncooked:boolean i:lastCookMinute b:spice b:poison i:poisonDetectionLevel i:poisonLevelForRecipe
i:useForPoison i:poisonPower s:foodType b:removeNegativeEffectOnCooked s:customEatSound s:chef s:herbalistType i:foodSicknessChange
i:fluReduction f:painReduction f:carbohydrates f:lipids f:proteins f:calories b:packaged f:freezingTime
b:frozen p:canBeFrozen s:replaceOnRotten f:rottenTime f:compostTime b:badInMicrowave b:tainted i:milkQty
s:milkType b:fertilized s:animalHatch s:animalHatchBreed i:timeToHatch i:fertilizedTime f:actualWeight f:weight
b:customWeight b:customColor f:colorRed f:colorGreen f:colorBlue b:activated p:canBeActivated f:lightStrength
i:lightDistance b:torchCone b:favorite b:wet f:wetCooldown s:itemWhenDry s:worker f:itemHeat
f:meltingTime s:evolvedRecipeName b:alcoholic f:alcoholPower f:bandagePower f:reduceInfectionPower b:beingFilled s:stashMap
i:keyId b:remoteController p:canBeRemote i:remoteControlID i:remoteRange s:countDownSound s:explosionSound i:maxCapacity
f:itemCapacity f:brakeForce f:durability i:chanceToSpawnDamaged f:conditionLowerNormal f:conditionLowerOffroad f:wheelFriction f:suspensionDamping
f:suspensionCompression f:engineLoudness b:infected s:worldTexture s:worldStaticItem s:worldStaticModel s:staticModel i:modelIndex
f:worldXRotation f:worldYRotation f:worldZRotation f:worldScale i:attachedSlot s:attachedSlotType s:attachmentType s:attachmentReplacement
s:attachedToModel i:maxAmmo i:currentAmmoCount x:recordedMediaIndex:getRecordedMediaIndexInteger:setRecordedMediaIndexInteger:int i:mediaType x:containerCapacity:getCapacity:setCapacity:int i:weightReduction f:maxItemSize
s:spriteName s:palette f:temperature f:weightWet f:insulation f:stompPower f:runSpeedModifier f:combatSpeedModifier
b:removeOnBroken g:canHaveHoles f:biteDefense f:scratchDefense f:bulletDefense f:neckProtectionModifier i:chanceToFall f:windresistance
f:waterResistance s:filterType s:tankType b:containsClip b:roundChambered b:spentRoundChambered i:spentRoundCount b:jammed
b:rackAfterShoot p:haveChamber s:fireMode i:triggerExplosionTimer i:explosionTimer i:explosionPower i:explosionRange i:fireRange
i:smokeRange i:noiseRange i:ammoPerShoot f:jamGunChance s:rackSound s:clickSound s:magazineType s:ammoBox
s:damageCategory s:hitFloorSound f:cyclicRateMultiplier x:weaponPartType:getPartType:setPartType:string x:weaponPartMinSightRange:getMinSightRange:setMinSightRange:float x:weaponPartMaxSightRange:getMaxSightRange:setMaxSightRange:float x:weaponPartLowLightBonus:getLowLightBonus:setLowLightBonus:float x:weaponPartMinRangeRanged:getMinRangeRanged:setMinRangeRanged:float
x:weaponPartMaxRange:getMaxRange:setMaxRange:float x:weaponPartRecoilDelay:getRecoilDelay:setRecoilDelay:float x:weaponPartClipSize:getClipSize:setClipSize:int x:weaponPartDamage:getDamage:setDamage:float x:weaponPartReloadTime:getReloadTime:setReloadTime:int x:weaponPartAimingTime:getAimingTime:setAimingTime:int x:weaponPartHitChance:getHitChance:setHitChance:int x:weaponPartAngle:getAngle:setAngle:float
x:weaponPartSpreadModifier:getSpreadModifier:setSpreadModifier:float x:weaponPartWeightModifier:getWeightModifier:setWeightModifier:float i:numberOfPages i:lvlSkillTrained i:numLevelsTrained s:skillTrained i:alreadyReadPages p:canBeWrite
s:lockedBy i:pageToWrite s:mapID
]]

for token in string.gmatch(STRUCTURED_SCALAR_SCHEMA, "%S+") do
    local code, key = string.match(token, "^([^:]+):([^:]+)")
    local field = nil
    if code == "x" then
        local get, set, kind
        key, get, set, kind = string.match(token, "^x:([^:]+):([^:]+):([^:]+):([^:]+)$")
        field = { key = key, get = get, set = set, kind = kind }
    else
        local pattern = FIELD_PATTERNS[code]
        local suffix = string.upper(string.sub(key, 1, 1)) .. string.sub(key, 2)
        local getter = code == "p" and key or pattern[2] .. suffix
        field = { key = key, get = getter, set = "set" .. suffix, kind = pattern[1] }
    end
    table.insert(STRUCTURED_SCALAR_FIELDS, field)
end

local STRUCTURED_STRING_LIST_FIELDS = {
    { key = "extraItems", get = "getExtraItems", mode = "addExtraItems" },
    { key = "requireInHandOrInventory", get = "getRequireInHandOrInventory", set = "setRequireInHandOrInventory" },
    { key = "spices", get = "getSpices", set = "setSpices" },
    { key = "learnedRecipes", get = "getLearnedRecipes", set = "setLearnedRecipes" },
    { key = "replaceOnCooked", get = "getReplaceOnCooked", set = "setReplaceOnCooked" },
    { key = "fireModePossibilities", get = "getFireModePossibilities", set = "setFireModePossibilities" },
    { key = "weaponSpritesByIndex", get = "getWeaponSpritesByIndex", set = "setWeaponSpritesByIndex" },
    { key = "staticModelsByIndex", get = "getStaticModelsByIndex", set = "setStaticModelsByIndex" },
    { key = "worldStaticModelsByIndex", get = "getWorldStaticModelsByIndex", set = "setWorldStaticModelsByIndex" },
    { key = "gunType", get = "getGunType", set = "setGunType" },
    { key = "mountOn", get = "getMountOn", set = "setMountOn" },
    { key = "attachmentsProvided", get = "getAttachmentsProvided", set = "setAttachmentsProvided" },
}

local function snapshotText(value, maxLength)
    if value == nil then
        return nil
    end
    local text = tostring(value)
    maxLength = math.floor(tonumber(maxLength) or STRUCTURED_STRING_LIMIT)
    if maxLength > 0 and string.len(text) > maxLength then
        text = string.sub(text, 1, maxLength)
    end
    return text
end

local function normalizeSnapshotScalar(value, kind)
    if value == nil then
        return nil
    end
    if kind == "boolean" then
        return value == true
    end
    if kind == "int" then
        value = tonumber(value)
        if value == nil or value ~= value or value == math.huge or value == -math.huge then
            return nil
        end
        return math.floor(value)
    end
    if kind == "float" then
        value = tonumber(value)
        if value == nil or value ~= value or value == math.huge or value == -math.huge then
            return nil
        end
        return value
    end
    return snapshotText(value)
end

local function callNoArgMethod(object, methodName)
    if not object or not methodName or not object[methodName] then
        return false, nil
    end
    return pcall(function()
        return object[methodName](object)
    end)
end

local function captureStructuredScalarFields(item)
    local fields = {}
    for _, field in ipairs(STRUCTURED_SCALAR_FIELDS) do
        local ok, value = callNoArgMethod(item, field.get)
        value = normalizeSnapshotScalar(ok and value or nil, field.kind)
        if value ~= nil then
            fields[field.key] = value
        end
    end
    return fields
end

local function applyStructuredScalarFields(item, fields)
    if not item or type(fields) ~= "table" then
        return
    end
    for _, field in ipairs(STRUCTURED_SCALAR_FIELDS) do
        local value = fields[field.key]
        if value ~= nil and field.set and item[field.set] then
            value = normalizeSnapshotScalar(value, field.kind)
            if value ~= nil or field.kind == "boolean" then
                pcall(function()
                    item[field.set](item, value)
                end)
            end
        end
    end
end

local function javaListToStringTable(list)
    if list == nil then
        return nil
    end
    local result = {}
    if type(list) == "table" then
        for _, value in ipairs(list) do
            local text = snapshotText(value, 512)
            if text ~= nil and text ~= "" then
                table.insert(result, text)
            end
        end
        return result
    end
    if list.size and list.get then
        local okSize, size = pcall(function()
            return list:size()
        end)
        size = math.floor(tonumber(okSize and size or nil) or 0)
        for index = 0, size - 1 do
            local okValue, value = pcall(function()
                return list:get(index)
            end)
            local text = snapshotText(okValue and value or nil, 512)
            if text ~= nil and text ~= "" then
                table.insert(result, text)
            end
        end
    end
    return result
end

local function createJavaStringList(values)
    if type(values) ~= "table" or not ArrayList then
        return nil
    end
    local ok, list = pcall(function()
        return ArrayList:new()
    end)
    if not ok or not list then
        return nil
    end
    for _, value in ipairs(values) do
        local text = snapshotText(value, 512)
        if text ~= nil and text ~= "" then
            pcall(function()
                list:add(text)
            end)
        end
    end
    return list
end

local function captureStructuredListFields(item)
    local lists = {}
    local hasLists = false
    for _, field in ipairs(STRUCTURED_STRING_LIST_FIELDS) do
        local ok, list = callNoArgMethod(item, field.get)
        local values = javaListToStringTable(ok and list or nil)
        if values and #values > 0 then
            lists[field.key] = values
            hasLists = true
        end
    end
    if hasLists then
        return lists
    end
    return nil
end

local function applyExtraItemList(item, values)
    if not item or type(values) ~= "table" or not item.addExtraItem then
        return
    end
    local existing = {}
    local okExisting, list = callNoArgMethod(item, "getExtraItems")
    local current = javaListToStringTable(okExisting and list or nil) or {}
    for _, value in ipairs(current) do
        existing[tostring(value)] = true
    end
    for _, value in ipairs(values) do
        value = snapshotText(value, 512)
        if value ~= nil and value ~= "" and not existing[value] then
            existing[value] = true
            pcall(function()
                item:addExtraItem(value)
            end)
        end
    end
end

local function applyStructuredListFields(item, lists)
    if not item or type(lists) ~= "table" then
        return
    end
    for _, field in ipairs(STRUCTURED_STRING_LIST_FIELDS) do
        local values = lists[field.key]
        if type(values) == "table" then
            if field.mode == "addExtraItems" then
                applyExtraItemList(item, values)
            elseif field.set and item[field.set] then
                local javaList = createJavaStringList(values)
                if javaList then
                    pcall(function()
                        item[field.set](item, javaList)
                    end)
                end
            end
        end
    end
end

local function cloneSerializableValue(value, depth, seen)
    local valueType = type(value)
    if valueType == "nil" then
        return nil
    end
    if valueType == "boolean" then
        return value == true
    end
    if valueType == "number" then
        if value ~= value or value == math.huge or value == -math.huge then
            return nil
        end
        return value
    end
    if valueType == "string" then
        return snapshotText(value, STRUCTURED_STRING_LIMIT)
    end
    if valueType ~= "table" then
        return nil
    end
    depth = math.floor(tonumber(depth) or 0)
    if depth <= 0 then
        return nil
    end
    seen = seen or {}
    if seen[value] then
        return nil
    end
    seen[value] = true
    local result = {}
    local hasValue = false
    for key, child in pairs(value) do
        local keyType = type(key)
        if keyType == "string" or keyType == "number" or keyType == "boolean" then
            local copied = cloneSerializableValue(child, depth - 1, seen)
            if copied ~= nil then
                result[key] = copied
                hasValue = true
            end
        end
    end
    seen[value] = nil
    if hasValue then
        return result
    end
    return nil
end

local function captureStructuredModData(item)
    if not item or not item.getModData then
        return nil
    end
    local ok, modData = pcall(function()
        return item:getModData()
    end)
    if not ok or type(modData) ~= "table" then
        return nil
    end
    return cloneSerializableValue(modData, 6)
end

local function replaceSerializableTable(target, source, depth)
    if type(target) ~= "table" or type(source) ~= "table" then
        return
    end
    for key in pairs(target) do
        target[key] = nil
    end
    local function copyInto(destination, input, remainingDepth)
        if remainingDepth <= 0 then
            return
        end
        for key, value in pairs(input) do
            local valueType = type(value)
            if valueType == "table" then
                local child = {}
                destination[key] = child
                copyInto(child, value, remainingDepth - 1)
            elseif valueType == "string" or valueType == "number" or valueType == "boolean" then
                destination[key] = value
            end
        end
    end
    copyInto(target, source, math.floor(tonumber(depth) or 6))
end

local function applyStructuredModData(item, modData)
    if not item or type(modData) ~= "table" or not item.getModData then
        return
    end
    local ok, target = pcall(function()
        return item:getModData()
    end)
    if ok and type(target) == "table" then
        replaceSerializableTable(target, modData, 6)
    end
end

-- 服装的破洞/血迹/污渍/补丁存放在 ItemVisual 与 Clothing.patches 中，
-- 不在标量字段或 modData 里；不单独快照的话，寄售取回后破洞和补丁会全部丢失（变成"新的"）。
local function clothingVisualForSnapshot(item)
    if not item or not instanceof then
        return nil
    end
    local okType, isClothing = pcall(function()
        return instanceof(item, "Clothing")
    end)
    if not okType or not isClothing or not item.getVisual then
        return nil
    end
    if not BloodBodyPartType or not BloodBodyPartType.FromIndex or not BloodBodyPartType.MAX then
        return nil
    end
    local okVisual, visual = pcall(function()
        return item:getVisual()
    end)
    if not okVisual or not visual then
        return nil
    end
    local okCount, partCount = pcall(function()
        return BloodBodyPartType.MAX:index()
    end)
    partCount = math.floor(tonumber(okCount and partCount or nil) or 0)
    if partCount <= 0 then
        return nil
    end
    return visual, partCount
end

local function captureStructuredClothing(item)
    local visual, partCount = clothingVisualForSnapshot(item)
    if not visual then
        return nil
    end
    local snapshot = nil
    for index = 0, partCount - 1 do
        local okPart, part = pcall(function()
            return BloodBodyPartType.FromIndex(index)
        end)
        if okPart and part then
            local okHole, hole = pcall(function()
                return visual:getHole(part)
            end)
            if okHole and tonumber(hole) and tonumber(hole) > 0 then
                snapshot = snapshot or {}
                snapshot.holes = snapshot.holes or {}
                table.insert(snapshot.holes, index)
            end
            local okBlood, blood = pcall(function()
                return visual:getBlood(part)
            end)
            blood = tonumber(okBlood and blood or nil) or 0
            if blood > 0 then
                snapshot = snapshot or {}
                snapshot.blood = snapshot.blood or {}
                table.insert(snapshot.blood, { index, math.min(1, blood) })
            end
            local okDirt, dirt = pcall(function()
                return visual:getDirt(part)
            end)
            dirt = tonumber(okDirt and dirt or nil) or 0
            if dirt > 0 then
                snapshot = snapshot or {}
                snapshot.dirt = snapshot.dirt or {}
                table.insert(snapshot.dirt, { index, math.min(1, dirt) })
            end
            if item.getPatchType then
                local okPatch, patch = pcall(function()
                    return item:getPatchType(part)
                end)
                if okPatch and patch then
                    local okFields, fields = pcall(function()
                        return {
                            math.floor(tonumber(patch.tailorLvl) or 1),
                            math.floor(tonumber(patch.fabricType) or 1),
                            patch.hasHole == true,
                        }
                    end)
                    if okFields and fields then
                        snapshot = snapshot or {}
                        snapshot.patches = snapshot.patches or {}
                        table.insert(snapshot.patches, { index, fields[1], fields[2], fields[3] })
                    end
                end
            end
        end
    end
    return snapshot
end

local function applyStructuredClothing(item, snapshot)
    if type(snapshot) ~= "table" then
        return
    end
    local visual = clothingVisualForSnapshot(item)
    if not visual then
        return
    end
    local function partFromIndex(value)
        local index = math.floor(tonumber(value) or -1)
        if index < 0 then
            return nil
        end
        local ok, part = pcall(function()
            return BloodBodyPartType.FromIndex(index)
        end)
        return ok and part or nil
    end
    for _, entry in ipairs(snapshot.holes or {}) do
        local part = partFromIndex(entry)
        if part then
            pcall(function()
                visual:setHole(part)
            end)
        end
    end
    for _, entry in ipairs(snapshot.blood or {}) do
        if type(entry) == "table" then
            local part = partFromIndex(entry[1])
            local amount = tonumber(entry[2]) or 0
            if part and amount > 0 then
                pcall(function()
                    visual:setBlood(part, math.min(1, amount))
                end)
            end
        end
    end
    for _, entry in ipairs(snapshot.dirt or {}) do
        if type(entry) == "table" then
            local part = partFromIndex(entry[1])
            local amount = tonumber(entry[2]) or 0
            if part and amount > 0 then
                pcall(function()
                    visual:setDirt(part, math.min(1, amount))
                end)
            end
        end
    end
    for _, entry in ipairs(snapshot.patches or {}) do
        if type(entry) == "table" then
            local index = math.floor(tonumber(entry[1]) or -1)
            local tailorLvl = math.max(1, math.floor(tonumber(entry[2]) or 1))
            local fabricType = math.max(1, math.floor(tonumber(entry[3]) or 1))
            local hasHole = entry[4] == true
            local part = partFromIndex(index)
            if part then
                -- 视觉上的补丁贴图与 patches 防御数据都要恢复（addPatchForSync 只写后者）
                pcall(function()
                    if fabricType == 2 then
                        visual:setDenimPatch(part)
                    elseif fabricType == 3 then
                        visual:setLeatherPatch(part)
                    else
                        visual:setBasicPatch(part)
                    end
                end)
                if item.addPatchForSync then
                    pcall(function()
                        item:addPatchForSync(index, tailorLvl, fabricType, hasHole)
                    end)
                end
            end
        end
    end
end

local function fluidIdentity(fluid)
    if not fluid then
        return nil, nil
    end
    local fluidType = nil
    if fluid.getFluidTypeString then
        local ok, value = pcall(function()
            return fluid:getFluidTypeString()
        end)
        fluidType = snapshotText(ok and value or nil, 128)
    end
    local scriptFullType = nil
    if fluid.getScript then
        local ok, script = pcall(function()
            return fluid:getScript()
        end)
        if ok and script and script.getScriptObjectFullType then
            local okFullType, value = pcall(function()
                return script:getScriptObjectFullType()
            end)
            scriptFullType = snapshotText(okFullType and value or nil, 128)
        end
    end
    return scriptFullType, fluidType
end

local function captureStructuredFluid(item)
    if not item or not item.getFluidContainer then
        return nil
    end
    local ok, container = pcall(function()
        return item:getFluidContainer()
    end)
    if not ok or not container then
        return nil
    end
    local snapshot = { components = {} }
    local okCapacity, capacity = pcall(function()
        return container:getCapacity()
    end)
    capacity = tonumber(okCapacity and capacity or nil)
    if capacity then
        snapshot.capacity = capacity
    end
    local okRain, rainCatcher = callNoArgMethod(container, "getRainCatcher")
    rainCatcher = tonumber(okRain and rainCatcher or nil)
    if rainCatcher then
        snapshot.rainCatcher = rainCatcher
    end
    local okLocked, inputLocked = callNoArgMethod(container, "isInputLocked")
    if okLocked and inputLocked ~= nil then
        snapshot.inputLocked = inputLocked == true
    end
    local okSample, sample = pcall(function()
        return container:createFluidSample()
    end)
    if okSample and sample then
        local okSize, size = pcall(function()
            return sample:size()
        end)
        size = math.floor(tonumber(okSize and size or nil) or 0)
        for index = 0, size - 1 do
            local okFluid, fluid = pcall(function()
                return sample:getFluid(index)
            end)
            if okFluid and fluid then
                local scriptFullType, fluidType = fluidIdentity(fluid)
                local okAmount, amount = pcall(function()
                    return container:getSpecificFluidAmount(fluid)
                end)
                amount = tonumber(okAmount and amount or nil)
                if amount and amount > 0 and (scriptFullType or fluidType) then
                    table.insert(snapshot.components, {
                        scriptFullType = scriptFullType,
                        fluidType = fluidType,
                        amount = amount,
                    })
                end
            end
        end
        if sample.release then
            pcall(function()
                sample:release()
            end)
        end
    end
    if #snapshot.components <= 0 and snapshot.capacity == nil and snapshot.rainCatcher == nil and snapshot.inputLocked == nil then
        return nil
    end
    return snapshot
end

local function applyStructuredFluid(item, snapshot)
    if not item or type(snapshot) ~= "table" or not item.getFluidContainer then
        return
    end
    local ok, container = pcall(function()
        return item:getFluidContainer()
    end)
    if not ok or not container then
        return
    end
    if snapshot.capacity ~= nil and container.setCapacity then
        local capacity = tonumber(snapshot.capacity)
        if capacity and capacity >= 0 then
            pcall(function()
                container:setCapacity(capacity)
            end)
        end
    end
    if container.Empty then
        pcall(function()
            container:Empty()
        end)
    end
    for _, component in ipairs(snapshot.components or {}) do
        local amount = tonumber(component and component.amount)
        if amount and amount > 0 and container.addFluid then
            local candidates = {
                snapshotText(component and component.fluidType, 128),
                snapshotText(component and component.scriptFullType, 128),
            }
            for _, fluidName in ipairs(candidates) do
                if fluidName and fluidName ~= "" then
                    local beforeAmount = 0
                    if container.getAmount then
                        local okBefore, value = pcall(function()
                            return container:getAmount()
                        end)
                        beforeAmount = tonumber(okBefore and value or nil) or 0
                    end
                    pcall(function()
                        container:addFluid(fluidName, amount)
                    end)
                    local afterAmount = beforeAmount
                    if container.getAmount then
                        local okAfter, value = pcall(function()
                            return container:getAmount()
                        end)
                        afterAmount = tonumber(okAfter and value or nil) or beforeAmount
                    end
                    if afterAmount > beforeAmount + 0.0001 then
                        break
                    end
                end
            end
        end
    end
    if snapshot.rainCatcher ~= nil and container.setRainCatcher then
        local rainCatcher = tonumber(snapshot.rainCatcher)
        if rainCatcher then
            pcall(function()
                container:setRainCatcher(rainCatcher)
            end)
        end
    end
    if snapshot.inputLocked ~= nil and container.setInputLocked then
        pcall(function()
            container:setInputLocked(snapshot.inputLocked == true)
        end)
    end
end

local captureStructuredItemSnapshot
local restoreStructuredItemObject

local function captureStructuredWeaponParts(item, depth)
    if not item or not item.getAllWeaponParts or depth >= STRUCTURED_SNAPSHOT_MAX_DEPTH then
        return nil
    end
    local ok, parts = pcall(function()
        return item:getAllWeaponParts()
    end)
    if not ok or not parts or not parts.size or not parts.get then
        return nil
    end
    local count = math.floor(tonumber(parts:size()) or 0)
    if count <= 0 then
        return nil
    end
    local snapshots = {}
    for index = 0, count - 1 do
        local okPart, part = pcall(function()
            return parts:get(index)
        end)
        if okPart and part then
            local snapshot = captureStructuredItemSnapshot(part, depth + 1)
            if snapshot then
                table.insert(snapshots, snapshot)
            end
        end
    end
    return #snapshots > 0 and snapshots or nil
end

local function applyStructuredWeaponParts(item, snapshots, depth)
    if not item or type(snapshots) ~= "table" or not item.attachWeaponPart or depth >= STRUCTURED_SNAPSHOT_MAX_DEPTH then
        return
    end
    if item.clearAllWeaponParts then
        pcall(function()
            item:clearAllWeaponParts()
        end)
    end
    for _, partSnapshot in ipairs(snapshots) do
        local part = restoreStructuredItemObject(partSnapshot, partSnapshot and partSnapshot.item, depth + 1)
        if part then
            pcall(function()
                item:attachWeaponPart(part)
            end)
        end
    end
end

local function createSnapshotItem(fullType)
    fullType = snapshotText(fullType, 128)
    if not fullType or fullType == "" or not YeseMarketServer.GetScriptItem(fullType) then
        return nil, "script_item_missing"
    end
    if not instanceItem then
        return nil, "instanceItem_unavailable"
    end
    local ok, item = pcall(function()
        return instanceItem(fullType)
    end)
    if ok and item then
        return item
    end
    return nil, tostring(item or "instanceItem_failed")
end

function captureStructuredItemSnapshot(item, depth)
    depth = math.floor(tonumber(depth) or 0)
    if depth > STRUCTURED_SNAPSHOT_MAX_DEPTH then
        return nil, "snapshot_depth_exceeded"
    end
    local fullType = getItemFullType(item)
    if fullType == "" then
        return nil, "listing_fulltype_missing"
    end
    local snapshot = {
        snapshotFormat = STRUCTURED_SNAPSHOT_FORMAT,
        item = fullType,
        fields = captureStructuredScalarFields(item),
        recordedMediaIndex = tryGetRecordedMediaIndex(item),
    }
    local lists = captureStructuredListFields(item)
    if lists then
        snapshot.lists = lists
    end
    local modData = captureStructuredModData(item)
    if modData then
        snapshot.modData = modData
    end
    local clothing = captureStructuredClothing(item)
    if clothing then
        snapshot.clothing = clothing
    end
    local fluid = captureStructuredFluid(item)
    if fluid then
        snapshot.fluid = fluid
    end
    local weaponParts = captureStructuredWeaponParts(item, depth)
    if weaponParts then
        snapshot.weaponParts = weaponParts
    end
    return snapshot
end

function restoreStructuredItemObject(snapshot, fallbackType, depth)
    if type(snapshot) ~= "table" or snapshot.snapshotFormat ~= STRUCTURED_SNAPSHOT_FORMAT then
        return nil, "structured_snapshot_invalid"
    end
    depth = math.floor(tonumber(depth) or 0)
    if depth > STRUCTURED_SNAPSHOT_MAX_DEPTH then
        return nil, "restore_depth_exceeded"
    end
    local fullType = snapshotItemType(snapshot, fallbackType)
    if fullType == "" then
        return nil, "snapshot_fulltype_missing"
    end
    local item, failure = createSnapshotItem(fullType)
    if not item then
        return nil, failure or "create_snapshot_item_failed"
    end
    clearRestoredItemDisplayName(item)
    applyStructuredScalarFields(item, snapshot.fields)
    applyStructuredListFields(item, snapshot.lists)
    applyStructuredModData(item, snapshot.modData)
    applyStructuredClothing(item, snapshot.clothing)
    applyStructuredFluid(item, snapshot.fluid)
    if snapshot.recordedMediaIndex ~= nil and item.setRecordedMediaIndexInteger then
        local mediaIndex = math.floor(tonumber(snapshot.recordedMediaIndex) or -1)
        if mediaIndex >= 0 then
            pcall(function()
                item:setRecordedMediaIndexInteger(mediaIndex)
            end)
        end
    end
    applyStructuredWeaponParts(item, snapshot.weaponParts, depth)
    clearRestoredItemDisplayName(item)
    return item
end

YeseMarketServer.IsNonEmptyItemContainer = isNonEmptyItemContainer

local function captureListingItemData(item)
    if not item then
        return nil, "listing_item_missing"
    end
    local fullType = getItemFullType(item)
    if fullType == "" then
        return nil, "listing_fulltype_missing"
    end
    local data, failure = captureStructuredItemSnapshot(item, 0)
    if not data then
        return nil, failure or "structured_snapshot_failed"
    end
    data.item = fullType
    data.recordedMediaIndex = tryGetRecordedMediaIndex(item)
    return data
end

function snapshotItemType(snapshot, fallback)
    local fullType = tostring(snapshot and snapshot.item or fallback or "")
    if fullType == "" then
        fullType = tostring(fallback or "")
    end
    return fullType
end

local function addInventoryItemFromSnapshot(player, snapshot, fallbackType)
    local fullType = snapshotItemType(snapshot, fallbackType)
    if fullType == "" then
        return nil, "snapshot_fulltype_missing"
    end
    local item, failure = restoreStructuredItemObject(snapshot, fullType, 0)
    if not item then
        return nil, failure or "snapshot_restore_failed"
    end
    local restoredFullType = getItemFullType(item)
    if restoredFullType ~= fullType then
        return nil, "snapshot_fulltype_mismatch:" .. tostring(restoredFullType)
    end
    local addedItem = addRestoredItemToInventory(player, item)
    if not addedItem then
        return nil, "inventory_add_failed"
    end
    return addedItem
end

YeseMarketServer.AddInventoryItemFromSnapshot = addInventoryItemFromSnapshot
YeseMarketServer.CaptureListingItemData = captureListingItemData

local function snapshotList(listing)
    if not listing then
        return nil
    end
    local snapshots = listing.itemSnapshots
    if type(snapshots) == "table" and #snapshots > 0 then
        return snapshots
    end
    return nil
end

local function takeListingSnapshot(listing)
    local snapshots = snapshotList(listing)
    if snapshots then
        local snapshot = snapshots[1]
        table.remove(snapshots, 1)
        return snapshot
    end
    return nil
end

local function restoreSnapshotsToFront(listing, removedSnapshots)
    if not listing or not removedSnapshots or #removedSnapshots <= 0 then
        return
    end
    listing.itemSnapshots = listing.itemSnapshots or {}
    local existing = listing.itemSnapshots
    local rebuilt = {}
    for _, snapshot in ipairs(removedSnapshots) do
        table.insert(rebuilt, snapshot)
    end
    for _, snapshot in ipairs(existing) do
        table.insert(rebuilt, snapshot)
    end
    listing.itemSnapshots = rebuilt
end

local function appendListingSnapshots(listing, itemSnapshots)
    if type(listing) ~= "table" or type(itemSnapshots) ~= "table" or #itemSnapshots <= 0 then
        return
    end
    listing.itemSnapshots = type(listing.itemSnapshots) == "table" and listing.itemSnapshots or {}
    for _, snapshot in ipairs(itemSnapshots) do
        table.insert(listing.itemSnapshots, snapshot)
    end
end

local function remainingListingSnapshots(listing, amount)
    local snapshots = snapshotList(listing)
    local result = {}
    amount = math.max(1, math.floor(tonumber(amount) or 1))
    if snapshots then
        for i = 1, math.min(amount, #snapshots) do
            table.insert(result, snapshots[i])
        end
    end
    return result
end

local function itemUsedDeltaMatches(item, expectedUsedDelta)
    if expectedUsedDelta == nil then
        return true
    end
    if not item or not item.getUsedDelta then
        return false
    end
    local ok, value = pcall(function()
        return item:getUsedDelta()
    end)
    value = tonumber(ok and value or nil)
    if value == nil then
        return false
    end
    return math.abs(value - expectedUsedDelta) < 0.0001
end

local function rollbackManagedItems(player, added)
    local allRemoved = true
    local failed = 0
    for index = #added, 1, -1 do
        local removed = YeseMarketServer.RemoveInventoryItem(player, added[index])
        if not removed then
            allRemoved = false
            failed = failed + 1
        end
    end
    if not allRemoved then
        print("[YeseMarket][ManagedPurchase] rollback failed player="
                .. tostring(YeseMarketServer.PlayerName(player))
                .. " failed=" .. tostring(failed)
                .. " delivered=" .. tostring(#added))
    end
    return allRemoved
end

function YeseMarketServer.BuyGoods(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local fullType = YeseMarketServer.SafeTrimmedString(args.id, 128)
    if not YeseMarketServer.IsManagedMarketActive
            or not YeseMarketServer.IsManagedMarketActive("goods", fullType) then
        YeseMarketServer.Reply(player, "NeedSelect")
        return
    end
    local record = YeseMarketServer.ManagedCatalogRecord(fullType)
    if not record or record.marketChannel ~= "goods" then
        YeseMarketServer.Reply(player, "NeedSelect")
        return
    end

    local amount = YeseMarketServer.SafeInt(args.amount, 1, 1, maxTradeAmount())
    local remaining = YeseMarketServer.ManagedRemainingStock(fullType, record)
    if amount > remaining then
        YeseMarketServer.Reply(player, "DeliveryFailed")
        return
    end

    local unitPrice = YeseMarketServer.ManagedDailyPrice(record)
    local total = safeTotal(unitPrice, amount)
    if total <= 0 then YeseMarketServer.Reply(player, "DeliveryFailed"); return end
    if not YeseMarketServer.Pay(player, total) then YeseMarketServer.Reply(player, "NoMoney"); return end

    local added = {}
    for _ = 1, amount do
        local addedItem = YeseMarketServer.AddInventoryItem(player, fullType)
        if not addedItem then
            if rollbackManagedItems(player, added) then
                YeseMarketServer.AddCoins(player, total)
            end
            YeseMarketServer.Reply(player, "DeliveryFailed")
            return
        end
        table.insert(added, addedItem)
        if fullType == C.VEHICLE_REPAIR_TOOL_TYPE then
            local ok=pcall(function()
                if not YeseMarketServer.InitializeVehicleRepairTool(addedItem) then error("repair tool initialization failed") end
            end)
            if not ok then
                if rollbackManagedItems(player,added) then YeseMarketServer.AddCoins(player,total) end
                YeseMarketServer.Reply(player,"DeliveryFailed");return
            end
        end
    end

    if not YeseMarketServer.RecordManagedSale(fullType, amount) then
        if rollbackManagedItems(player, added) then
            YeseMarketServer.AddCoins(player, total)
        end
        YeseMarketServer.Reply(player, "DeliveryFailed")
        return
    end

    YeseMarketServer.RecordMarketEvent("goods", player, fullType, amount, total)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "goods", fullType, amount, total)
    end
    YeseMarketServer.Reply(player, "Bought", nil, { player = true, stats = true, shared = true })
    YeseMarketServer.BroadcastSharedState(player)
    YeseMarketServer.BroadcastStatsState(player)
end

function YeseMarketServer.Recycle(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local fullType = YeseMarketServer.SafeTrimmedString(args.id, 128)
    local record = YeseMarketServer.ManagedCatalogRecord(fullType)
    local amount = YeseMarketServer.SafeInt(args.amount, 1, 1, maxRecycleAmount())
    if not record or record.recycleEnabled ~= true
            or not YeseMarketServer.IsManagedRecycleActive(fullType) then
        YeseMarketServer.Reply(player, "NeedSelect")
        return
    end

    local dailySalePrice = nil
    if record.marketChannel ~= nil then
        dailySalePrice = YeseMarketServer.ManagedDailyPrice(record)
    end
    local unitPrice = YeseMarket.ManagedCatalog.EffectiveRecyclePrice(record, dailySalePrice)
    if not unitPrice then YeseMarketServer.Reply(player, "NeedSelect"); return end

    local inventory = player and player:getInventory() or nil
    if not inventory then YeseMarketServer.Reply(player, "NoRecycleItem"); return end

    local remaining, allowance = recycleAllowance(player)
    if remaining ~= nil then
        if remaining <= 0 then rejectRecycleAllowance(player, allowance); return end
        amount = math.min(amount, remaining)
    end

    local allItems = YeseMarketServer.FindRecycleInventoryItems(player, fullType)
    local items = {}
    for _, inventoryItem in ipairs(allItems) do
        if not YeseMarketServer.IsEquippedItem(player, inventoryItem)
                and not YeseMarketServer.IsRotten(inventoryItem)
                and not isNonEmptyItemContainer(inventoryItem) then
            table.insert(items, inventoryItem)
        end
    end
    local available = #items
    if available <= 0 then YeseMarketServer.Reply(player, "NoRecycleItem"); return end

    local count = math.min(amount, available)
    local plan = {}
    local theoreticalTotal = 0
    for index = 1, count do
        local price = recycleItemValue(unitPrice, items[index])
        table.insert(plan, { item = items[index], price = price })
        theoreticalTotal = theoreticalTotal + price
    end
    if YeseMarketServer.CoinRoom(player) < theoreticalTotal then
        YeseMarketServer.Reply(player, "BalanceFull")
        return
    end
    local removedCount = 0
    local total = 0
    for _, entry in ipairs(plan) do
        if YeseMarketServer.RemoveInventoryItem(player, entry.item, true) then
            removedCount = removedCount + 1
            total = total + entry.price
        end
    end
    if removedCount <= 0 then
        YeseMarketServer.MarkInventoryDirty(player, inventory)
        YeseMarketServer.Reply(player, "NoRecycleItem")
        return
    end
    YeseMarketServer.MarkInventoryDirty(player, inventory)

    recordRecycleAllowance(player, allowance, removedCount)
    YeseMarketServer.AddCoins(player, total)
    YeseMarketServer.RecordMarketEvent("recycle", player, fullType, removedCount, total)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "in", "recycle", fullType, removedCount, total)
    end
    if allowance ~= nil then
        YeseMarketServer.Reply(player, "RecycledWithQuota", { removedCount, total, math.max(0, remaining - removedCount) }, { player = true, stats = true })
    else
        YeseMarketServer.Reply(player, "Recycled", nil, { player = true, stats = true })
    end
    YeseMarketServer.BroadcastStatsState(player)
end

function YeseMarketServer.RecycleAllToday(player, args)
    local inventory = player and player:getInventory() or nil
    if not inventory then YeseMarketServer.Reply(player, "NoRecycleAllItem"); return end

    local maxAmount = math.max(1, math.floor(tonumber(C.MAX_RECYCLE_AMOUNT) or 100))
    local remaining, allowance = recycleAllowance(player)
    if remaining ~= nil then
        if remaining <= 0 then rejectRecycleAllowance(player, allowance); return end
        maxAmount = math.min(maxAmount, remaining)
    end
    local plan = {}
    local plannedCoinTotal = 0
    local recycleGoods = YeseMarketServer.ManagedRecycleRows()
    local recyclePrices = {}
    for _, item in ipairs(recycleGoods) do
        local fullType = YeseMarketServer.ResolveItemType(item)
        if fullType and recyclePrices[fullType] == nil then
            local record = YeseMarketServer.ManagedCatalogRecord(fullType)
            if record ~= nil and record.recycleEnabled == true then
                local dailySalePrice = nil
                if record.marketChannel ~= nil then
                    dailySalePrice = YeseMarketServer.ManagedDailyPrice(record)
                end
                local unitPrice = YeseMarket.ManagedCatalog.EffectiveRecyclePrice(record, dailySalePrice)
                if unitPrice ~= nil then recyclePrices[fullType] = unitPrice end
            end
        end
    end

    YeseMarketServer.VisitRecycleInventoryItems(player, function(inventoryItem)
        if #plan >= maxAmount then return false end
        local fullType = inventoryItem and inventoryItem.getFullType and tostring(inventoryItem:getFullType() or "") or ""
        local unitPrice = recyclePrices[fullType]
        if unitPrice ~= nil
                and not YeseMarketServer.IsFavoriteItem(inventoryItem)
                and not YeseMarketServer.IsEquippedItem(player, inventoryItem)
                and not YeseMarketServer.IsRotten(inventoryItem)
                and not isNonEmptyItemContainer(inventoryItem) then
            local price = recycleItemValue(unitPrice, inventoryItem)
            table.insert(plan, { item = inventoryItem, price = price, fullType = fullType })
            plannedCoinTotal = plannedCoinTotal + price
        end
        return #plan < maxAmount
    end)

    if #plan <= 0 then
        YeseMarketServer.Reply(player, "NoRecycleAllItem")
        return
    end
    if YeseMarketServer.CoinRoom(player) < plannedCoinTotal then
        YeseMarketServer.Reply(player, "BalanceFull")
        return
    end

    local removedTotal = 0
    local coinTotal = 0
    local removedByType = {}
    local removedTypeOrder = {}
    for _, entry in ipairs(plan) do
        if YeseMarketServer.RemoveInventoryItem(player, entry.item, true) then
            removedTotal = removedTotal + 1
            coinTotal = coinTotal + entry.price
            local fullType = tostring(entry.fullType or "")
            if fullType ~= "" then
                if removedByType[fullType] == nil then
                    removedByType[fullType] = 0
                    table.insert(removedTypeOrder, fullType)
                end
                removedByType[fullType] = removedByType[fullType] + 1
            end
        end
    end

    if removedTotal <= 0 then
        YeseMarketServer.MarkInventoryDirty(player, inventory)
        YeseMarketServer.Reply(player, "NoRecycleAllItem")
        return
    end

    YeseMarketServer.MarkInventoryDirty(player, inventory)
    recordRecycleAllowance(player, allowance, removedTotal)
    YeseMarketServer.AddCoins(player, coinTotal)
    YeseMarketServer.RecordMarketEvent("recycle", player, "YeseMarket.RecycleAll", removedTotal, coinTotal)
    if YeseMarketServer.RecordPlayerFlow then
        local recycledItems = recycleFlowItems(removedByType, removedTypeOrder)
        YeseMarketServer.RecordPlayerFlow(player, "in", "recycle", "YeseMarket.RecycleAll", removedTotal, coinTotal, {
            label = "RecycleAll",
            logItem = recycleLogItemDetails(recycledItems),
            items = recycledItems,
        })
    end
    if allowance ~= nil then
        YeseMarketServer.Reply(player, "RecycledWithQuota", { removedTotal, coinTotal, math.max(0, remaining - removedTotal) }, { player = true, stats = true })
    else
        YeseMarketServer.Reply(player, "RecycleAllDone", { removedTotal, coinTotal }, { player = true, stats = true })
    end
    YeseMarketServer.BroadcastStatsState(player)
end

function YeseMarketServer.BuyVehicle(player, args)
    args = YeseMarketServer.CommandArgs(args)
    YeseMarketServer.SyncVehiclePool()
    local requestedId = YeseMarketServer.SafeTrimmedString(args.id, 128)
    local item = YeseMarketServer.FindById(YeseMarketServer.Vehicles, requestedId)
    if not item or not YeseMarketServer.IsVehicleMarketActive(requestedId) then YeseMarketServer.Reply(player, "NeedSelect"); return end
    if not item.script or item.script == "" then YeseMarketServer.Reply(player, "VehiclePoolInvalid"); return end

    local price = YeseMarketServer.MarketPrice(item)
    if not YeseMarketServer.GetScriptItem(C.TICKET_TYPE) then YeseMarketServer.Reply(player, "DeliveryFailed"); return end
    if not YeseMarketServer.Pay(player, price) then YeseMarketServer.Reply(player, "NoMoney"); return end

    local ticket = player:getInventory():AddItem(C.TICKET_TYPE)
    if not ticket then
        YeseMarketServer.AddCoins(player, price)
        YeseMarketServer.Reply(player, "DeliveryFailed")
        return
    end
    if ticket then
        local vehicleName = YeseMarketServer.VehicleDisplayName and YeseMarketServer.VehicleDisplayName(item.script) or tostring(item.name or item.script)
        ticket:getModData().vehicleScript = item.script
        ticket:getModData().vehicleNameKey = vehicleName
        -- 名称由购买方客户端按自己的语言拼好再传来。服务器 getText 用的是服务器语言，
        -- 写成 custom name 之后客户端不会再翻译，中文客户端就会一直看到 Vehicle Voucher。
        local ticketName = YeseMarketServer.SafeTrimmedString(args.ticketName, 80)
        if ticketName == "" or string.sub(ticketName, 1, 5) == "IGUI_" or string.find(ticketName, "%", 1, true) then
            ticketName = nil
        end
        if ticketName then
            ticket:getModData().YeseMarketTicketName = ticketName
            if ticket.setName then
                pcall(function()
                    ticket:setName(ticketName)
                end)
            end
            if ticket.setCustomName then
                pcall(function()
                    ticket:setCustomName(true)
                end)
            end
            if ticket.syncItemFields then
                pcall(function()
                    ticket:syncItemFields()
                end)
            end
        end
        YeseMarketServer.SyncInventoryAdd(player, ticket)
        if ticket.transmitModData then
            pcall(function()
                ticket:transmitModData()
            end)
        end
        YeseMarketServer.SyncInventoryStats(ticket)
    end
    YeseMarketServer.RecordMarketEvent("vehicle", player, item.script or item.id, 1, price)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "vehicle", item.script or item.id, 1, price, {
            label = YeseMarketServer.VehicleDisplayName(item.script or item.id),
        })
    end
    YeseMarketServer.Reply(player, "TicketBought", nil, { player = true, stats = true })
    YeseMarketServer.BroadcastStatsState(player)
end

-- ============================================================================
-- M2-R7 Unified Authoritative Object State Guards (Single Definition)
-- Single source of truth for EVERY listing / buy-order mutation entry point.
-- If ModData lagged behind ModStorage (pre-save crash), NEVER guess snapshots,
-- silently delete unconfirmed listings, or refund stale escrow: immediately
-- preserve state and lock object + involved accounts for manual audit.
-- ============================================================================
local function ensureListingAuthoritative(listing, trades, listingIndex)
    if type(listing) ~= "table" then return false, "missing" end
    if listing.auditLocked == true then return false, "audit_locked" end
    local listingId = tostring(listing.id or "")
    if listingId == "" then return true, nil end
    -- P0-04 + P1-03 (R10): Isolate quarantined or shard-persist-failed records immediately.
    if YeseMarketServer.IsShardQuarantined and YeseMarketServer.IsShardQuarantined(C.TRADE_KEY, listingId) then
        return false, "audit_locked"
    end
    if YeseMarketServer.ShardPersistFailures and YeseMarketServer.ShardPersistFailures[C.TRADE_KEY .. ":" .. listingId] then
        return false, "audit_locked"
    end
    local WH_Storage = require "Core/WH_Storage"
    local WH_Currency = require "Core/WH_Currency" 
    local st, rec = WH_Storage.lookupBusinessSettlement("trade_listing", listingId)
    if st == "review" then
        return false, "review"
    elseif st == "absent" then
        return true, nil
    end
    if type(rec) ~= "table" or tostring(rec.listingId or "") ~= listingId then
        return false, "review"
    end
    if rec.auditLocked == true then
        listing.auditLocked = true
        return false, "audit_locked", rec
    end
    local curAmt = storedListingAmount(listing.amount)
    local curVer = math.floor(tonumber(listing.stateVer) or 0)
    local recAmt = math.max(0, math.floor(tonumber(rec.remaining) or 0))
    local recVer = math.floor(tonumber(rec.version) or 0)
    local function removeStaleListingFromBucket()
        if type(trades) == "table" and type(trades.list) == "table" then
            if listingIndex and trades.list[listingIndex] == listing then
                table.remove(trades.list, listingIndex)
            else
                for idx = 1, #trades.list do
                    if trades.list[idx] == listing then
                        table.remove(trades.list, idx)
                        break
                    end
                end
            end
        end
        if YeseMarketServer.RemoveListingRecord then
            local okRem = YeseMarketServer.RemoveListingRecord(listing.id, trades)
            if not okRem then
                listing.auditLocked = true
                YeseMarketServer.Transmit(C.TRADE_KEY)
                return false
            end
        end
        YeseMarketServer.Transmit(C.TRADE_KEY)
        return true
    end
    local function isolateListingOnly()
        listing.auditLocked = true
        if YeseMarketServer.SaveListingRecord then
            YeseMarketServer.SaveListingRecord(listing, trades)
        end
        YeseMarketServer.Transmit(C.TRADE_KEY)
        return false, "audit_locked", rec
    end
    -- P1-01: Validate settlement state & remaining explicitly; never interpret invalid/missing fields as 0 stock.
    local recState = tostring(rec.state or "")
    local hasValidState = (recState == "active" or recState == "sold" or recState == "cancelled"
        or recState == "expired" or recState == "delisted" or recState == "audit_locked")
    if (not hasValidState) or (recState == "active" and tonumber(rec.remaining) == nil) then
        return isolateListingOnly()
    end
    if recState == "audit_locked" then
        return isolateListingOnly()
    end
    -- P0-06: Legacy R4 cancelled/expired/delisted proofs cannot prove returned items reached disk.
    -- Preserve snapshots & isolate the single listing without locking global wallet or deleting evidence.
    if (recState == "cancelled" or recState == "expired" or recState == "delisted")
            and rec.returnsDurable ~= true then
        return isolateListingOnly()
    end
    -- Confirmed terminal state with durable delivery proof (or sold) -> remove stale shard cleanly.
    if recState == "cancelled" or recState == "expired" or recState == "delisted"
            or recState == "sold" or rec.sold == true or (recState == "active" and recAmt <= 0) then
        listing.sold = (recState == "sold" or rec.sold == true or recAmt <= 0)
        listing.cancelled = (recState == "cancelled" or recState == "delisted")
        listing.expired = (recState == "expired")
        listing.amount = 0
        listing.stateVer = math.max(curVer, recVer)
        if not removeStaleListingFromBucket() then
            return false, "review", rec
        end
        return false, "already_terminal", rec
    end
    -- P1-01: Only trim front snapshots when provably a SINGLE-STEP partial buy (prevents restock+buy interleaving error).
    if recState == "active" and recVer == curVer + 1 and rec.lastAction == "buy"
            and recAmt > 0 and recAmt < curAmt
            and type(listing.itemSnapshots) == "table" and #listing.itemSnapshots == curAmt then
        local consumed = curAmt - recAmt
        local keptSnaps = {}
        for idx = consumed + 1, #listing.itemSnapshots do
            keptSnaps[#keptSnaps + 1] = listing.itemSnapshots[idx]
        end
        listing.itemSnapshots = keptSnaps
        listing.amount = recAmt
        listing.stateVer = recVer
        if tonumber(rec.updatedAt) and tonumber(rec.updatedAt) > 0 then
            listing.updatedAt = math.floor(tonumber(rec.updatedAt))
        end
        if tonumber(rec.expiresAt) and tonumber(rec.expiresAt) > 0 then
            listing.expiresAt = math.floor(tonumber(rec.expiresAt))
        end
        if YeseMarketServer.SaveListingRecord then
            local okS = YeseMarketServer.SaveListingRecord(listing, trades)
            if not okS then return false, "review", rec end
        end
        if indexListing then indexListing(listing) end
        YeseMarketServer.Transmit(C.TRADE_KEY)
        return true, nil, rec
    end
    -- Multi-step gap, restock lag, reverse version, or snapshot mismatch: isolate ONLY this listing (NEVER lock global wallet).
    if recVer ~= curVer or recAmt ~= curAmt then
        return isolateListingOnly()
    end
    return true, nil, rec
end

local function ensureBuyOrderAuthoritative(order)
    if type(order) ~= "table" then return false, "missing" end
    if order.auditLocked == true then return false, "audit_locked" end
    local orderId = tostring(order.id or "")
    if orderId == "" then return true, nil end
    -- P0-04 + P1-03 (R10): Isolate quarantined or shard-persist-failed records immediately.
    if YeseMarketServer.IsShardQuarantined and YeseMarketServer.IsShardQuarantined(C.BUY_ORDER_KEY, orderId) then
        return false, "audit_locked"
    end
    if YeseMarketServer.ShardPersistFailures and YeseMarketServer.ShardPersistFailures[C.BUY_ORDER_KEY .. ":" .. orderId] then
        return false, "audit_locked"
    end
    local WH_Storage = require "Core/WH_Storage"
    local WH_Currency = require "Core/WH_Currency" 
    local st, rec = WH_Storage.lookupBusinessSettlement("buy_order_state", orderId)
    if st == "review" then
        return false, "review"
    elseif st == "absent" then
        return true, nil
    end
    if type(rec) ~= "table" or tostring(rec.orderId or "") ~= orderId then
        return false, "review"
    end
    if rec.auditLocked == true then
        order.auditLocked = true
        return false, "audit_locked", rec
    end
    -- Terminal refund/delist already settled before crash -> idempotent state reconciliation (zero double refund).
    local ordersBucket = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    if rec.state == "cancelled" or rec.state == "expired" or rec.state == "delisted" then
        if rec.state == "cancelled" or rec.state == "delisted" then order.cancelled = true end
        if rec.state == "delisted" then order.adminDelisted = true end
        if rec.state == "expired" then order.expired = true end
        order.escrow = 0
        order.remaining = 0
        order.refundPending = false
        order.refunded = tonumber(rec.refund) or order.refunded or 0
        if rec.forfeited ~= nil then order.forfeited = tonumber(rec.forfeited) or 0 end
        if YeseMarketServer.SaveBuyOrderRecord then
            local okS = YeseMarketServer.SaveBuyOrderRecord(order, ordersBucket)
            if not okS then
                order.auditLocked = true
                YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
                return false, "review", rec
            end
        end
        YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
        return false, "already_terminal", rec
    end
    local curRem = YeseMarketServer.SafeInt(order.remaining, 0, 0, maxTradeAmount())
    local curEsc = YeseMarketServer.SafeInt(order.escrow, 0, 0, MAX_COMMAND_NUMBER)
    local rawRecRem = tonumber(rec.remaining)
    local rawRecEsc = tonumber(rec.escrow)
    local function isolateOrderOnly()
        order.auditLocked = true
        if YeseMarketServer.SaveBuyOrderRecord then
            YeseMarketServer.SaveBuyOrderRecord(order, ordersBucket)
        end
        YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
        return false, "audit_locked", rec
    end
    if rawRecRem == nil or rawRecEsc == nil or rawRecRem < 0 or rawRecEsc < 0 then
        return isolateOrderOnly()
    end
    local recRem = math.floor(rawRecRem)
    local recEsc = math.floor(rawRecEsc)
    -- P1-02: Never restore remaining or escrow upward from settlement!
    if recRem > curRem or recEsc > curEsc then
        return isolateOrderOnly()
    end
    local recUpdatedAt = math.floor(tonumber(rec.updatedAt) or 0)
    local recExpiresAt = math.floor(tonumber(rec.expiresAt) or 0)
    local curExpiresAt = math.floor(tonumber(order.expiresAt) or 0)
    local expiryChanged = (recExpiresAt > 0 and recExpiresAt ~= curExpiresAt)
    -- P1-03: Monotonic forward reconciliation + updatedAt/expiresAt sync (no global wallet lock).
    if recRem < curRem or recEsc < curEsc or expiryChanged or (rec.state == "completed" and order.completed ~= true) then
        order.remaining = recRem
        order.escrow = recEsc
        if recUpdatedAt > 0 then order.updatedAt = recUpdatedAt end
        if recExpiresAt > 0 then order.expiresAt = recExpiresAt end
        if rec.state == "completed" or recRem <= 0 then
            order.completed = true
            if YeseMarketServer.SaveBuyOrderRecord then
                local okS = YeseMarketServer.SaveBuyOrderRecord(order, ordersBucket)
                if not okS then return false, "review", rec end
            end
            YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
            return false, "already_terminal", rec
        end
        if indexBuyOrder then indexBuyOrder(order) end
        if YeseMarketServer.SaveBuyOrderRecord then
            local okS = YeseMarketServer.SaveBuyOrderRecord(order, ordersBucket)
            if not okS then return false, "review", rec end
        end
        YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
        return true, nil, rec
    end
    return true, nil, rec
end

function YeseMarketServer.ListItem(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local action = tradeAction("ListItem", args)
    YeseMarketServer.ExpireTradeListings()
    local itemId = YeseMarketServer.SafeInt(args.itemId, 0, 0, MAX_COMMAND_NUMBER)
    local amount = YeseMarketServer.SafeInt(args.amount, 1, 1, maxTradeAmount())
    local price = safeTradePrice(args.price)
    if price <= 0 then tradeReply(player, action, "NeedTradePrice"); return end

    if itemId <= 0 then tradeReply(player, action, "HoldItemFirst"); return end
    local inventory = player and player:getInventory() or nil
    if not inventory then tradeReply(player, action, "NotEnoughHeld"); return end

    local allTradeItems = YeseMarketServer.FindTradeInventoryItems(player)
    local targetItem = nil
    for _, candidate in ipairs(allTradeItems) do
        local okId, candidateId = pcall(function()
            return candidate and candidate:getID()
        end)
        if okId and tonumber(candidateId) == itemId then
            targetItem = candidate
            break
        end
    end
    if not targetItem then
        tradeReply(player, action, "NotEnoughHeld")
        return
    end

    local okFullType, selectedFullType = pcall(function()
        return targetItem:getFullType()
    end)
    local fullType = tostring(okFullType and selectedFullType or "")
    if fullType == "" then tradeReply(player, action, "HoldItemFirst"); return end
    if not YeseMarketServer.GetScriptItem(fullType) then
        replyDeliveryFailed(player, "list.script_item_missing", fullType, "itemId=" .. tostring(itemId), action)
        return
    end
    local expectedMediaIndex = tryGetRecordedMediaIndex(targetItem)
    local expectedUsedDelta = itemUsedDelta(targetItem)

    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    trades.list = trades.list or {}
    local sellerKey = YeseMarketServer.PlayerKey(player)
    local day = math.floor(YeseMarketServer.CurrentDay())
    local fee = YeseMarketServer.SafeInt(math.max(1, math.floor((price * amount * YeseMarketServer.TradeFeeRate(0)) + 0.999)), 1, 1, MAX_COMMAND_NUMBER)

    if YeseMarketServer.IsEquippedItem(player, targetItem) then
        tradeReply(player, action, "TradeEquippedBlocked")
        return
    end
    if YeseMarketServer.IsRotten(targetItem) then
        tradeReply(player, action, "TradeItemUnavailable")
        return
    end
    if isNonEmptyItemContainer(targetItem) then
        tradeReply(player, action, "TradeContainerNotEmpty")
        return
    end
    local allItems = allTradeItems
    local validItems = {}
    local function canListMatchingItem(inventoryItem)
        return inventoryItem
            and inventoryItem.getFullType and tostring(inventoryItem:getFullType() or "") == fullType
            and not YeseMarketServer.IsEquippedItem(player, inventoryItem)
            and not YeseMarketServer.IsRotten(inventoryItem)
            and not isNonEmptyItemContainer(inventoryItem)
            and tryGetRecordedMediaIndex(inventoryItem) == expectedMediaIndex
            and itemUsedDeltaMatches(inventoryItem, expectedUsedDelta)
    end
    if canListMatchingItem(targetItem) then
        table.insert(validItems, targetItem)
    end
    for _, inventoryItem in ipairs(allItems) do
        if inventoryItem ~= targetItem and canListMatchingItem(inventoryItem) then
            table.insert(validItems, inventoryItem)
        end
    end
    if #validItems < amount then
        tradeReply(player, action, "NotEnoughHeld")
        return
    end
    local existingListing, priceMismatchListing
    local existingId = YeseMarketServer.SafeTrimmedString(args.existingListingId, 128)
    if existingId ~= "" then
        existingListing = findTradeListing(trades, { id = existingId })
        if not existingListing
                or not matchingRestockListing(existingListing, sellerKey, fullType, expectedMediaIndex, expectedUsedDelta)
                or safeTradePrice(existingListing.price) ~= price then
            tradeReply(player, action, "TradeExistingListingChanged", nil, { player = true, trades = true })
            return
        end
    else
        existingListing, priceMismatchListing = findRestockListing(trades, sellerKey, fullType, price, expectedMediaIndex, expectedUsedDelta)
    end
    if priceMismatchListing then
        tradeReply(player, action, "TradePriceChangeRequiresRelist")
        return
    end
    local confirmRestock = args.confirmRestock == true
    if existingListing and confirmRestock ~= true then
        tradeReply(player, action, "TradeRestockNeedsConfirm")
        return
    end
    -- 玩家寄售总条数上限（沙盒 MAX_PLAYER_LISTINGS）：不区分物品种类，
    -- 已有条数 >= 上限时拒绝新建（补货不受此限，只是往现有条目追加）
    local maxListings = math.max(1, math.floor(tonumber(C.MAX_PLAYER_LISTINGS) or 10))
    if not existingListing then
        local playerListingCount = 0
        for _, entry in ipairs(trades.list) do
            if activeTradeListing(entry) and tostring(entry.sellerKey or "") == sellerKey then
                playerListingCount = playerListingCount + 1
            end
        end
        if playerListingCount >= maxListings then
            tradeReply(player, action, "TradePlayerListingLimit", { tostring(maxListings) })
            return
        end
    end
    -- 每种物品寄售数量上限（沙盒 MAX_TRADE_ITEM_AMOUNT）：按该玩家当前有效寄售中
    -- 同 fullType 的总件数计算，含本次上架数量，补货同样受限
    local maxPerItem = math.max(1, math.floor(tonumber(C.MAX_TRADE_ITEM_AMOUNT) or 10))
    local listedAmount = 0
    for _, entry in ipairs(trades.list) do
        if activeTradeListing(entry)
                and tostring(entry.sellerKey or "") == sellerKey
                and tostring(entry.item or "") == fullType then
            listedAmount = listedAmount + storedListingAmount(entry.amount)
        end
    end
    if listedAmount + amount > maxPerItem then
        tradeReply(player, action, "TradeListingLimit", { tostring(maxPerItem) })
        return
    end
    local itemSnapshots = {}
    for i = 1, amount do
        local okSnapshot, snapshot, snapshotFailure = pcall(function()
            return captureListingItemData(validItems[i])
        end)
        if not okSnapshot or not snapshot then
            replyDeliveryFailed(player, "list.capture_snapshot", fullType, okSnapshot and snapshotFailure or snapshot, action)
            return
        end
        snapshot.item = snapshotItemType(snapshot, fullType)
        table.insert(itemSnapshots, snapshot)
    end
    local listing = existingListing
    local restocked = listing ~= nil
    if restocked then
        -- P1-02: Authoritative check MUST run BEFORE any fee debit or inventory removal!
        local okAuth = ensureListingAuthoritative(listing, trades)
        if not okAuth then
            tradeReply(player, action, "TradeCancelFailed", nil, { trades = true })
            return
        end
        local WH_Storage = require "Core/WH_Storage"
        local WH_Currency = require "Core/WH_Currency"
        local sellerAccKey = YeseMarketServer.AccountNameFromKey(sellerKey)
        if WH_Currency.isRecoveryLocked(sellerAccKey) then
            tradeReply(player, action, "TradeCancelFailed")
            return
        end
        local listingId = tostring(listing.id or "l")
        local txReason = nil
        local txOk = WH_Storage.runBusinessTx(sellerAccKey, "trade_restock_" .. listingId, function()
            if fee > 0 then
                local paid, _, payStatus = YeseMarketServer.Pay(player, fee, "trade_restock_fee")
                if not paid then
                    txReason = "NoMoney"
                    return payStatus == "review" and "review" or "failed"
                end
            end
            local removedSnapshots = {}
            for i = 1, amount do
                local removeItem = validItems[i]
                if not YeseMarketServer.RemoveInventoryItem(player, removeItem) then
                    local rollbackFailed = false
                    for _, snapshot in ipairs(removedSnapshots) do
                        if not addInventoryItemFromSnapshot(player, snapshot, fullType) then
                            rollbackFailed = true
                        end
                    end
                    if fee > 0 then
                        local _, okRef = YeseMarketServer.AddCoins(player, fee, "trade_restock_rollback")
                        if not okRef then rollbackFailed = true end
                    end
                    txReason = "NotEnoughHeld"
                    return rollbackFailed and "review" or "failed"
                end
                table.insert(removedSnapshots, itemSnapshots[i])
            end
            local prevAmt = storedListingAmount(listing.amount)
            local prevVer = math.floor(tonumber(listing.stateVer) or 0)
            local prevFee = listing.fee
            local prevDay = listing.day
            local prevExpiresAt = listing.expiresAt
            local prevSnapCount = type(listing.itemSnapshots) == "table" and #listing.itemSnapshots or 0
            appendListingSnapshots(listing, itemSnapshots)
            listing.seller = YeseMarketServer.PlayerName(player)
            listing.amount = prevAmt + amount
            listing.stateVer = prevVer + 1
            listing.fee = YeseMarketServer.SafeInt((tonumber(prevFee) or 0) + fee, 0, 0, MAX_COMMAND_NUMBER)
            listing.day = day
            resetListingExpiry(listing)
            local okSettle = WH_Storage.recordBusinessSettlement("trade_listing", listingId, {
                listingId = listing.id, seller = sellerAccKey, remaining = listing.amount,
                version = listing.stateVer, sold = false, state = "active", lastAction = "restock",
            })
            if not okSettle then
                listing.auditLocked = true
                txReason = "TradeCancelFailed"
                return "review"
            end
            local okShard = true
            if YeseMarketServer.SaveListingRecord then
                okShard = YeseMarketServer.SaveListingRecord(listing, trades)
            end
            if not okShard then
                -- P0-02 (R9): Authoritative settlement already committed on disk; NEVER refund items/fee or roll back.
                -- Isolate listing and leave .biztx open for manual review so no duplicate asset can occur.
                listing.auditLocked = true
                txReason = "TradeCancelFailed"
                return "review"
            end
            return "ok"
        end)
        if not txOk then
            if listing.auditLocked == true and YeseMarketServer.SaveListingRecord then
                YeseMarketServer.SaveListingRecord(listing, trades)
            end
            tradeReply(player, action, txReason or "TradeCancelFailed", nil, { trades = true })
            return
        end
    else
        local okSt, WH_Storage = pcall(require, "Core/WH_Storage")
        if not okSt or type(WH_Storage) ~= "table" or type(WH_Storage.isAccountRecoveryLocked) ~= "function"
                or WH_Storage.isAccountRecoveryLocked(YeseMarketServer.AccountNameFromKey(sellerKey)) then
            tradeReply(player, action, "TradeCancelFailed")
            return
        end
        local candidateId, candidateNum, idErr = resolveNextTradeListingId(trades, WH_Storage)
        if not candidateId then
            print(string.format("[YeseMarket] ListItem aborted: unable to allocate listing id (%s)", tostring(idErr)))
            tradeReply(player, action, "TradeCancelFailed")
            return
        end
        local sellerAccKey = YeseMarketServer.AccountNameFromKey(sellerKey)
        local failReason = nil
        local txOk = WH_Storage.runBusinessTx(sellerAccKey, "trade_list_" .. tostring(candidateId), function()
            if fee > 0 then
                local paid, _, payStatus = YeseMarketServer.Pay(player, fee, "trade_list_fee")
                if not paid then
                    failReason = "NoMoney"
                    return payStatus == "review" and "review" or "failed"
                end
            end
            local removedSnapshots = {}
            for i = 1, amount do
                local removeItem = validItems[i]
                if not YeseMarketServer.RemoveInventoryItem(player, removeItem) then
                    local rollbackFailed = false
                    for _, snapshot in ipairs(removedSnapshots) do
                        if not addInventoryItemFromSnapshot(player, snapshot, fullType) then
                            rollbackFailed = true
                        end
                    end
                    if fee > 0 then
                        local _, okRef = YeseMarketServer.AddCoins(player, fee, "trade_list_rollback")
                        if not okRef then rollbackFailed = true end
                    end
                    failReason = "NotEnoughHeld"
                    return rollbackFailed and "review" or "failed"
                end
                table.insert(removedSnapshots, itemSnapshots[i])
            end
            trades.nextId = candidateNum + 1
            listing = {
                id = candidateId,
                seller = YeseMarketServer.PlayerName(player),
                sellerKey = sellerKey,
                item = fullType,
                recordedMediaIndex = expectedMediaIndex,
                usedDelta = expectedUsedDelta,
                amount = amount,
                price = price,
                fee = fee,
                day = day,
                sold = false,
                itemSnapshots = itemSnapshots,
            }
            resetListingExpiry(listing)
            table.insert(trades.list, listing)
            local okShard, _, shardMeta = true, nil, nil
            if YeseMarketServer.SaveListingRecord then
                okShard, _, shardMeta = YeseMarketServer.SaveListingRecord(listing, trades)
            end
            if not okShard then
                failReason = "TradeCancelFailed"
                if type(shardMeta) == "table" and (shardMeta.uncertain == true or shardMeta.status == "review") then
                    listing.auditLocked = true
                    return "review"
                end
                table.remove(trades.list)
                local rollbackFailed = false
                for _, snapshot in ipairs(removedSnapshots) do
                    if not addInventoryItemFromSnapshot(player, snapshot, fullType) then
                        rollbackFailed = true
                    end
                end
                if fee > 0 then
                    local _, okRef = YeseMarketServer.AddCoins(player, fee, "trade_list_persist_rollback")
                    if not okRef then rollbackFailed = true end
                end
                return rollbackFailed and "review" or "failed"
            end
            local okSettle = WH_Storage.recordBusinessSettlement("trade_listing", tostring(listing.id), {
                listingId = listing.id, seller = sellerAccKey,
                remaining = listing.amount, version = 0, sold = false, state = "active",
                lastAction = "create", updatedAt = listing.updatedAt, expiresAt = listing.expiresAt,
            })
            if not okSettle then
                listing.auditLocked = true
                failReason = "TradeCancelFailed"
                return "review"
            end
            return "ok"
        end)
        if not txOk then
            tradeReply(player, action, failReason or "TradeCancelFailed", nil, { trades = true })
            return
        end
        if YeseMarketServer.ActivityBridge then YeseMarketServer.ActivityBridge.order(player, listing, true) end
    end
    YeseMarketServer.Transmit(C.TRADE_KEY)
    tradeReply(player, action, restocked and "TradeRestockedWithFee" or "ListedWithFee", { fee }, { player = true, trades = true })
    YeseMarketServer.BroadcastTradeState(player)
    local noticeParams = { YeseMarketServer.PlayerName(player), fullType, price }
    YeseMarketServer.SendNotice(player, "TradeListedBroadcast", noticeParams, YeseMarketServer.NOTICE_COLOR_RADIO)
    YeseMarketServer.BroadcastNotice("TradeListedBroadcast", player, noticeParams, YeseMarketServer.NOTICE_COLOR_GOLD)
end

function YeseMarketServer.BuyTrade(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local action = tradeAction("BuyTrade", args)
    YeseMarketServer.ExpireTradeListings()
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    trades.list = trades.list or {}
    local listing, listingIndex = findTradeListing(trades, args)
    if not listing then tradeReply(player, action, "TradeSold"); return end
    if listing.sellerKey == YeseMarketServer.PlayerKey(player) then tradeReply(player, action, "CannotBuySelf"); return end

    local WH_Currency = require "Core/WH_Currency"
    local WH_Storage = require "Core/WH_Storage"
    local buyerAccKey = YeseMarketServer.PlayerName(player)
    local sellerAccKey = YeseMarketServer.AccountNameFromKey(listing.sellerKey)
    if WH_Currency.isRecoveryLocked(buyerAccKey) or WH_Currency.isRecoveryLocked(sellerAccKey) then
        tradeReply(player, action, "NoMoney"); return
    end
    -- P0-01: Reconcile listing against durable settlement BEFORE computing stock, amount, snapshots, or total.
    local listingStateId = tostring(listing.id or "l")
    local okAuth, authReason = ensureListingAuthoritative(listing, trades, listingIndex)
    if not okAuth then
        tradeReply(player, action, authReason == "already_terminal" and "TradeSoldOut" or "NoMoney", nil, { trades = true })
        return
    end

    local expiresAt = math.floor(tonumber(listing.expiresAt) or 0)
    if listing.sold or listing.cancelled or listing.expired
            or (expiresAt > 0 and expiresAt <= realTimeSeconds())
            or math.floor(tonumber(listing.amount) or 0) <= 0 then tradeReply(player, action, "TradeSold"); return end

    local stock = storedListingAmount(listing.amount)
    local amount = math.min(stock, YeseMarketServer.SafeInt(args.amount, 1, 1, maxTradeAmount()))
    local unitPrice = safeTradePrice(listing.price)
    local total = safeTotal(unitPrice, amount)
    if total <= 0 then tradeReply(player, action, "TradeSold"); return end
    local purchaseSnapshots = remainingListingSnapshots(listing, amount)
    if #purchaseSnapshots < amount then
        replyDeliveryFailed(player, "buy_trade.snapshot_missing", listing.item, "listingId=" .. tostring(listing.id or ""), action)
        return
    end
    if not YeseMarketServer.GetScriptItem(listing.item) then
        replyDeliveryFailed(player, "buy_trade.script_item_missing", listing.item, "listingId=" .. tostring(listing.id or ""), action)
        return
    end
    if YeseMarketServer.CoinRoomByKey(listing.sellerKey) < total then
        tradeReply(player, action, "TradeSellerBalanceFull")
        return
    end
    -- P1-01 (R5): NEVER pass reusable receiptId on rollbackable Pay/AddCoinsByKey!
    local txTag = "trade_buy_" .. listingStateId
    local failKind, failReason = "NoMoney", nil
    local txOk = WH_Storage.runBusinessTx({ buyerAccKey, sellerAccKey }, txTag, function()
        local okPay, _, payStatus = YeseMarketServer.Pay(player, total, "trade_buy")
        if not okPay then
            failKind = "NoMoney"
            return payStatus == "review" and "review" or "failed"
        end

        local added = {}
        local deliveredSnapshots = {}
        local hasStoredSnapshots = snapshotList(listing) ~= nil
        for _ = 1, amount do
            local snapshot = takeListingSnapshot(listing)
            if hasStoredSnapshots then
                table.insert(deliveredSnapshots, snapshot)
            end
            local addedItem, addFailure = addInventoryItemFromSnapshot(player, snapshot, listing.item)
            if not addedItem then
                local rollbackFailed = false
                for _, rollbackItem in ipairs(added) do
                    if not YeseMarketServer.RemoveInventoryItem(player, rollbackItem) then rollbackFailed = true end
                end
                if hasStoredSnapshots then restoreSnapshotsToFront(listing, deliveredSnapshots) end
                local _, okRefBuyer, _, refStatus = YeseMarketServer.AddCoins(player, total, "trade_buy_rollback")
                failKind = "delivery"
                failReason = addFailure
                if rollbackFailed or not okRefBuyer or refStatus == "review" then return "review" end
                return "failed"
            end
            table.insert(added, addedItem)
        end

        local _, okSellerPay, sellerErr, sellerStatus = YeseMarketServer.AddCoinsByKey(listing.sellerKey, total, "trade_sell")
        if not okSellerPay then
            failKind = "delivery"
            failReason = tostring(sellerErr or "payout_failed")
            if sellerStatus == "review" then return "review" end
            local rollbackFailed = false
            for _, rollbackItem in ipairs(added) do
                if not YeseMarketServer.RemoveInventoryItem(player, rollbackItem) then rollbackFailed = true end
            end
            if hasStoredSnapshots then restoreSnapshotsToFront(listing, deliveredSnapshots) end
            local _, okRefBuyer, _, refStatus = YeseMarketServer.AddCoins(player, total, "trade_buy_rollback")
            if rollbackFailed or not okRefBuyer or refStatus == "review" then return "review" end
            return "failed"
        end

        listing.amount = stock - amount
        if listing.amount <= 0 then
            listing.amount = 0
            listing.sold = true
            if listingIndex then
                table.remove(trades.list, listingIndex)
            else
                listing.cancelled = true
            end
        else
            resetListingExpiry(listing)
        end

        listing.stateVer = math.floor(tonumber(listing.stateVer) or 0) + 1
        local okSettle = WH_Storage.recordBusinessSettlement("trade_listing", listingStateId, {
            listingId = listing.id, seller = sellerAccKey, lastBuyer = buyerAccKey,
            remaining = listing.amount, version = listing.stateVer, sold = (listing.amount <= 0),
            state = listing.amount <= 0 and "sold" or "active", lastAction = "buy",
            updatedAt = listing.updatedAt, expiresAt = listing.expiresAt,
        })
        if not okSettle then return "review" end
        local okShard = true
        if listing.amount <= 0 or listing.sold == true or listing.cancelled == true then
            if YeseMarketServer.RemoveListingRecord then
                okShard = YeseMarketServer.RemoveListingRecord(listing.id, trades)
            end
        else
            if YeseMarketServer.SaveListingRecord then
                okShard = YeseMarketServer.SaveListingRecord(listing, trades)
            end
        end
        if not okShard then return "review" end
        return "ok"
    end)
    if not txOk then
        if failKind == "delivery" then
            replyDeliveryFailed(player, "buy_trade.settlement", listing.item, failReason, action)
        else
            tradeReply(player, action, failKind)
        end
        return
    end
    YeseMarketServer.RecordMarketEvent("trade", player, listing.item, amount, total)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "trade", listing.item, amount, total)
        YeseMarketServer.RecordPlayerFlowByKey(listing.sellerKey, "in", "trade", listing.item, amount, total)
    end
    YeseMarketServer.Transmit(C.TRADE_KEY)
    YeseMarketServer.Transmit(listing.sellerKey)
    YeseMarketServer.SendPlayerStateByPlayerKey(listing.sellerKey)
    tradeReply(player, action, "TradeBought", nil, { player = true, trades = true, stats = true })
    YeseMarketServer.BroadcastTradeState(player)
    YeseMarketServer.BroadcastStatsState(player)
end

function YeseMarketServer.CancelTrade(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local action = tradeAction("CancelTrade", args)
    YeseMarketServer.ExpireTradeListings()
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    trades.list = trades.list or {}
    local listing, listingIndex = findTradeListing(trades, args)

    if not listing or listing.sold or listing.cancelled then tradeReply(player, action, "TradeCancelFailed"); return end
    local playerKey = YeseMarketServer.PlayerKey(player)
    local isOwner = listing.sellerKey == playerKey
    if not isOwner then
        tradeReply(player, action, "TradeCancelFailed")
        return
    end
    local okAuth = ensureListingAuthoritative(listing, trades, listingIndex)
    if not okAuth then
        tradeReply(player, action, "TradeCancelFailed", nil, { trades = true })
        return
    end

    local amount = YeseMarketServer.SafeInt(listing.amount, 1, 1, 10000)
    local returnSnapshots = remainingListingSnapshots(listing, amount)
    if #returnSnapshots < amount then
        tradeReply(player, action, "TradeCancelFailed")
        return
    end
    local WH_Storage = require "Core/WH_Storage"
    local sellerAccKey = YeseMarketServer.AccountNameFromKey(listing.sellerKey)
    local listingId = tostring(listing.id or "l")
    local txOk = WH_Storage.runBusinessTx(sellerAccKey, "trade_cancel_" .. listingId, function()
        -- P0-02 (R10): Route ALL cancellations (online & offline) through durable QueueReturnedItems
        -- before deleting the listing shard, so item snapshots are NEVER lost if PZ vanilla inventory has not flushed.
        local qOk, _, qMeta = YeseMarketServer.QueueReturnedItems(listing.sellerKey, listing.item, amount, returnSnapshots, nil, "cancelled_listing")
        if not qOk then
            if type(qMeta) == "table" and (qMeta.uncertain == true or qMeta.status == "review") then
                listing.auditLocked = true
                return "review"
            end
            return "failed"
        end

        local okSettle = WH_Storage.recordBusinessSettlement("trade_listing", listingId, {
            listingId = listing.id, seller = sellerAccKey,
            remaining = 0, version = math.floor(tonumber(listing.stateVer) or 0) + 1, state = "cancelled", returnsDurable = true,
        })
        if not okSettle then
            -- Settlement proof failed after delivering/queueing items: preserve listing & lock for audit!
            listing.auditLocked = true
            return "review"
        end
        if listingIndex and trades.list[listingIndex] == listing then
            listing.cancelled = true
            table.remove(trades.list, listingIndex)
        else
            listing.cancelled = true
        end
        if YeseMarketServer.RemoveListingRecord then
            local okShard = YeseMarketServer.RemoveListingRecord(listing.id, trades)
            if not okShard then return "review" end
        end
        return "ok"
    end)
    if not txOk then
        if listing.auditLocked == true and YeseMarketServer.SaveListingRecord then
            YeseMarketServer.SaveListingRecord(listing, trades)
        end
        YeseMarketServer.Transmit(C.TRADE_KEY)
        tradeReply(player, action, "TradeCancelFailed", nil, { trades = true })
        return
    end
    YeseMarketServer.Transmit(C.TRADE_KEY)
    tradeReply(player, action, "TradeCancelled", nil, { player = true, trades = true })
    YeseMarketServer.BroadcastTradeState(player)
    local noticeParams = { YeseMarketServer.PlayerName(player), listing.item, listing.price or 1 }
    YeseMarketServer.SendNotice(player, "TradeCancelledBroadcast", noticeParams, YeseMarketServer.NOTICE_COLOR_RADIO)
    YeseMarketServer.BroadcastNotice("TradeCancelledBroadcast", player, noticeParams, YeseMarketServer.NOTICE_COLOR_GOLD)
end

function YeseMarketServer.AdminDelistTrade(player, args)
    if not YeseMarketServer.IsFullAdmin(player) then
        YeseMarketServer.Reply(player, "AdminOnly")
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    YeseMarketServer.ExpireTradeListings()
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    trades.list = trades.list or {}
    local listing, listingIndex = findTradeListing(trades, args)
    if not listing or not listingIndex or listing.sold or listing.cancelled then
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end
    if tostring(listing.sellerKey or "") == YeseMarketServer.PlayerKey(player) then
        YeseMarketServer.Reply(player, "AdminDelistOwnOrder", nil, { trades = true })
        return
    end
    if not YeseMarketServer.HasExistingPlayerAccount
            or not YeseMarketServer.HasExistingPlayerAccount(listing.sellerKey) then
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end

    local okAuth = ensureListingAuthoritative(listing, trades, listingIndex)
    if not okAuth then
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end
    local amount = YeseMarketServer.SafeInt(listing.amount, 0, 0, 10000)
    local returnSnapshots = remainingListingSnapshots(listing, amount)
    if amount <= 0 or #returnSnapshots < amount then
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end
    local WH_Storage = require "Core/WH_Storage"
    local sellerAccKey = YeseMarketServer.AccountNameFromKey(listing.sellerKey)
    local listingId = tostring(listing.id or "l")
    local txOk = WH_Storage.runBusinessTx(sellerAccKey, "admin_delist_trade_" .. listingId, function()
        local qOk, _, qMeta = YeseMarketServer.QueueReturnedItems(
                listing.sellerKey,
                listing.item,
                amount,
                returnSnapshots,
                nil,
                "admin_delisted_listing"
            )
        if not qOk then
            if type(qMeta) == "table" and (qMeta.uncertain == true or qMeta.status == "review") then
                listing.auditLocked = true
                return "review"
            end
            return "failed"
        end
        local okSettle = WH_Storage.recordBusinessSettlement("trade_listing", listingId, {
            listingId = listing.id, seller = sellerAccKey,
            remaining = 0, version = math.floor(tonumber(listing.stateVer) or 0) + 1,
            state = "delisted", adminDelisted = true, returnsDurable = true,
        })
        if not okSettle then
            listing.auditLocked = true
            return "review"
        end
        listing.cancelled = true
        if trades.list[listingIndex] == listing then
            table.remove(trades.list, listingIndex)
        end
        if YeseMarketServer.RemoveListingRecord then
            local okShard = YeseMarketServer.RemoveListingRecord(listing.id, trades)
            if not okShard then return "review" end
        end
        return "ok"
    end)
    if not txOk then
        if listing.auditLocked == true and YeseMarketServer.SaveListingRecord then
            YeseMarketServer.SaveListingRecord(listing, trades)
        end
        YeseMarketServer.Transmit(C.TRADE_KEY)
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end
    YeseMarketServer.Transmit(C.TRADE_KEY)
    YeseMarketServer.SendPlayerStateByPlayerKey(listing.sellerKey)
    local owner = YeseMarketServer.GetOnlinePlayerByKey(listing.sellerKey)
    if owner and YeseMarketServer.SendNotice then
        YeseMarketServer.SendNotice(owner, "AdminTradeDelistedOwner", { listing.item, amount }, YeseMarketServer.NOTICE_COLOR_RADIO)
    end
    YeseMarketServer.Reply(player, "AdminTradeDelisted", { listing.seller or "", listing.item, amount }, { trades = true })
    YeseMarketServer.BroadcastTradeState(player)
    print(string.format(
        "[YeseMarket] admin delisted trade admin=%s seller=%s id=%s item=%s amount=%d",
        tostring(YeseMarketServer.PlayerName(player)),
        tostring(listing.seller or listing.sellerKey or ""),
        tostring(listing.id or ""),
        tostring(listing.item or ""),
        amount
    ))
end

function YeseMarketServer.ProcessTradeExpiryIndex(now, maxSettlements)
    now = math.floor(tonumber(now) or realTimeSeconds())
    if now <= 0 then return false end
    if not tradeExpiryIndex.built then
        YeseMarketServer.RebuildTradeExpiryIndex()
    end
    maxSettlements = YeseMarketServer.SafeInt(maxSettlements, 20, 1, 100)
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    local orders = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    trades.list = trades.list or {}
    orders.list = orders.list or {}
    local changed = false
    local expired = false
    local touchedPlayers = {}
    local settled = 0
    while settled < maxSettlements do
        local node = tradeExpiryIndex.heap[1]
        if not node or expiryNodeDueAt(node) > now then break end
        expiryHeapPop()
        settled = settled + 1
        local record = node.record
        if node.kind == "listing" and activeTradeListing(record) and math.floor(tonumber(record.expiresAt) or 0) == node.expiresAt then
            local okListAuth = ensureListingAuthoritative(record, trades)
            local reconciledExp = math.floor(tonumber(record.expiresAt) or 0)
            if okListAuth and reconciledExp > now then
                expiryHeapPush({ kind = "listing", record = record, expiresAt = reconciledExp })
            else
            local amount = okListAuth and storedListingAmount(record.amount) or 0
            local snapshots = okListAuth and remainingListingSnapshots(record, amount) or {}
            if okListAuth and amount > 0 and #snapshots >= amount then
                for index, listing in ipairs(trades.list) do
                    if listing == record then
                        local WH_Storage = require "Core/WH_Storage"
                        local sellerAccKey = YeseMarketServer.AccountNameFromKey(record.sellerKey)
                        local listingId = tostring(record.id or "l")
                        local txOk, txErr, txMeta = WH_Storage.runBusinessTx(sellerAccKey, "trade_expire_" .. listingId, function()
                            local qOk, _, qMeta = YeseMarketServer.QueueReturnedItems(record.sellerKey, record.item, amount, snapshots, nil, "expired_listing")
                            if not qOk then
                                return (type(qMeta) == "table" and (qMeta.uncertain == true or qMeta.status == "review")) and "review" or "failed"
                            end
                            local okSettle = WH_Storage.recordBusinessSettlement("trade_listing", listingId, {
                                listingId = record.id, seller = sellerAccKey,
                                remaining = 0, version = math.floor(tonumber(record.stateVer) or 0) + 1, state = "expired", returnsDurable = true,
                            })
                            if not okSettle then
                                record.auditLocked = true
                                return "review"
                            end
                            record.expired = true
                            if trades.list[index] == record then
                                table.remove(trades.list, index)
                            end
                            if YeseMarketServer.RemoveListingRecord then
                                local okShard = YeseMarketServer.RemoveListingRecord(record.id, trades)
                                if not okShard then return "review" end
                            end
                            return "ok"
                        end)
                        if txOk then
                            touchedPlayers[tostring(record.sellerKey or "")] = true
                            changed = true
                            expired = true
                        elseif record.auditLocked == true then
                            -- Listing itself failed settlement / is abnormal: preserve for manual audit, never delete or re-queue.
                            if YeseMarketServer.SaveListingRecord then
                                YeseMarketServer.SaveListingRecord(record, trades)
                            end
                            changed = true
                        elseif txErr == "recovery_locked" then
                            -- P2-01 (R9): Temporary account recovery lock — re-schedule retry so unlocking resumes expiry without restart.
                            expiryHeapPush({ kind = "listing", record = record, expiresAt = node.expiresAt, retryAt = now + 300 })
                        elseif txMeta and txMeta.status == "review" then
                            changed = true
                        else
                            expiryHeapPush({ kind = "listing", record = record, expiresAt = node.expiresAt, retryAt = now + 60 })
                        end
                        break
                    end
                end
            end
            end
        elseif node.kind == "order" and (activeBuyOrder(record) or record.refundPending == true) and math.floor(tonumber(record.expiresAt) or 0) == node.expiresAt then
            local rawEsc = tonumber(record.escrow)
            if record.pruneHold == true or (record.escrow ~= nil and rawEsc == nil) then
                record.pruneHold = true
                if record.rawEscrow == nil then record.rawEscrow = record.escrow end
                record.expired = true
                record.expiredAt = now
                if YeseMarketServer.SaveBuyOrderRecord then
                    YeseMarketServer.SaveBuyOrderRecord(record, orders)
                end
                changed = true
                expired = true
            else
            local WH_Storage = require "Core/WH_Storage"
            local WH_Currency = require "Core/WH_Currency"
            local buyerAccKey = YeseMarketServer.AccountNameFromKey(record.buyerKey)
            local refundSettleId = tostring(record.id or "")
            local okOrderAuth, orderAuthReason, orderAuthRec = ensureBuyOrderAuthoritative(record)
            -- P1-03: If reconciliation extended expiresAt past now, reschedule instead of expiring early!
            local reconciledExp = math.floor(tonumber(record.expiresAt) or 0)
            if okOrderAuth and record.refundPending ~= true and reconciledExp > now then
                expiryHeapPush({ kind = "order", record = record, expiresAt = reconciledExp })
            else
            local remaining = YeseMarketServer.SafeInt(record.remaining, 0, 0, maxTradeAmount())
            local escrow = YeseMarketServer.SafeInt(record.escrow, 0, 0, MAX_COMMAND_NUMBER)
            local refund = math.min(escrow, safeTotal(safeTradePrice(record.price), remaining))
            local refunded = 0
            local refState, refRec
            if not okOrderAuth then
                if orderAuthReason == "already_terminal" then
                    refState, refRec = "settled", orderAuthRec
                else
                    refState, refRec = "review", nil
                end
            else
                refState, refRec = WH_Storage.lookupBusinessSettlement("buy_order_refund", refundSettleId)
            end
            if refState == "settled" then
                -- P1-04: Already refunded before crash; reconcile state without double-refunding!
                refunded = (type(refRec) == "table" and tonumber(refRec.refund)) or refund
                record.expired = true
                record.expiredAt = now
                record.refundPending = false
                record.escrow = 0
                record.refunded = refunded
                record.forfeited = math.max(0, escrow - refunded)
                if YeseMarketServer.SaveBuyOrderRecord then
                    YeseMarketServer.SaveBuyOrderRecord(record, orders)
                end
                changed = true
                expired = true
            elseif refState == "review" or WH_Currency.isRecoveryLocked(buyerAccKey) then
                record.expired = true
                record.expiredAt = now
                record.refundPending = true
                if YeseMarketServer.SaveBuyOrderRecord then
                    YeseMarketServer.SaveBuyOrderRecord(record, orders)
                end
                expiryHeapPush({ kind = "order", record = record, expiresAt = node.expiresAt, retryAt = now + 60 })
                changed = true
            else
                if refund > 0 and YeseMarketServer.CoinRoomByKey(record.buyerKey) >= refund then
                    local txOk = WH_Storage.runBusinessTx(buyerAccKey, "buy_order_expire_" .. refundSettleId, function()
                        local _, okRef, _, refStatus = YeseMarketServer.AddCoinsByKey(record.buyerKey, refund, "buy_order_expire_refund", { receiptId = "buy_order_refund:" .. refundSettleId })
                        if not okRef then
                            return refStatus == "review" and "review" or "failed"
                        end
                        record.expired = true
                        record.expiredAt = now
                        record.refundPending = false
                        record.escrow = 0
                        record.refunded = refund
                        record.forfeited = math.max(0, escrow - refund)
                        local okSettle = WH_Storage.recordBusinessSettlement("buy_order_refund", refundSettleId, {
                            kind = "expire", orderId = record.id, buyer = buyerAccKey, refund = refund,
                        })
                        if not okSettle then return "review" end
                        local okState = WH_Storage.recordBusinessSettlement("buy_order_state", refundSettleId, {
                            state = "expired", orderId = record.id, buyer = buyerAccKey, remaining = 0, escrow = 0, refund = refund,
                        })
                        if not okState then return "review" end
                        if YeseMarketServer.SaveBuyOrderRecord then
                            local okShard = YeseMarketServer.SaveBuyOrderRecord(record, orders)
                            if not okShard then return "review" end
                        end
                        return "ok"
                    end)
                    if txOk then
                        refunded = refund
                        touchedPlayers[tostring(record.buyerKey or "")] = true
                    else
                        record.expired = true
                        record.expiredAt = now
                        record.refundPending = true
                        if YeseMarketServer.SaveBuyOrderRecord then
                            YeseMarketServer.SaveBuyOrderRecord(record, orders)
                        end
                        expiryHeapPush({ kind = "order", record = record, expiresAt = node.expiresAt, retryAt = now + 60 })
                    end
                elseif refund <= 0 then
                    record.expired = true
                    record.expiredAt = now
                    record.refundPending = false
                    record.escrow = 0
                    record.refunded = 0
                    record.forfeited = math.max(0, escrow)
                    if YeseMarketServer.SaveBuyOrderRecord then
                        YeseMarketServer.SaveBuyOrderRecord(record, orders)
                    end
                else
                    record.expired = true
                    record.expiredAt = now
                    record.refundPending = true
                    if YeseMarketServer.SaveBuyOrderRecord then
                        YeseMarketServer.SaveBuyOrderRecord(record, orders)
                    end
                    expiryHeapPush({ kind = "order", record = record, expiresAt = node.expiresAt, retryAt = now + 60 })
                end
                changed = true
                expired = true
            end
            end
            end
        end
    end
    if changed then
        YeseMarketServer.Transmit(C.TRADE_KEY)
        YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
    end
    if expired then
        for playerKey, _ in pairs(touchedPlayers) do
            if playerKey ~= "" then
                YeseMarketServer.Transmit(playerKey)
                YeseMarketServer.SendPlayerStateByPlayerKey(playerKey)
            end
        end
        YeseMarketServer.BroadcastTradeState()
    end
    local nextNode = tradeExpiryIndex.heap[1]
    YeseMarketServer.TradeExpiryBacklog = nextNode ~= nil and expiryNodeDueAt(nextNode) <= now
    return changed
end

function YeseMarketServer.MaybeProcessTradeExpiryIndex(now)
    now = math.floor(tonumber(now) or realTimeSeconds())
    if now <= 0 then return false end
    local nextAt = math.floor(tonumber(YeseMarketServer.NextTradeExpiryCheckAt) or 0)
    if nextAt > now then return false end
    local changed = YeseMarketServer.ProcessTradeExpiryIndex(now, 20)
    if YeseMarketServer.TradeExpiryBacklog == true then
        YeseMarketServer.NextTradeExpiryCheckAt = now
    else
        YeseMarketServer.NextTradeExpiryCheckAt = now + YeseMarketServer.TradeExpiryCheckIntervalSeconds()
        local nextNode = tradeExpiryIndex.heap[1]
        if nextNode then
            YeseMarketServer.NextTradeExpiryCheckAt = math.min(YeseMarketServer.NextTradeExpiryCheckAt, expiryNodeDueAt(nextNode))
        end
    end
    return changed
end

local function settledTerminalBuyOrder(order)
    if type(order) ~= "table" then return false end
    if order.pruneHold == true or order.refundPending == true then return false end
    local escrow = tonumber(order.escrow)
    if order.escrow ~= nil and escrow == nil then return false end
    if order.expired == true then
        return escrow ~= nil and escrow <= 0
    end
    if order.completed == true then
        local rem = tonumber(order.remaining)
        return rem ~= nil and rem <= 0 and (escrow == nil or escrow <= 0)
    end
    if order.cancelled == true then
        if order.adminDelisted == true then return true end
        if escrow == nil then return false end
        if escrow <= 0 then return true end
        local ref = math.max(0, math.floor(tonumber(order.refunded) or 0))
        local forf = math.max(0, math.floor(tonumber(order.forfeited) or 0))
        return (ref + forf) >= escrow
    end
    return false
end

function YeseMarketServer.PruneSettledBuyOrders()
    local orders = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    local list = orders and orders.list
    if type(list) ~= "table" or #list == 0 then return 0, 0 end
    local kept = {}
    local removedIds = {}
    local removed = 0
    for i = 1, #list do
        local order = list[i]
        if settledTerminalBuyOrder(order) then
            removed = removed + 1
            if type(order) == "table" and order.id ~= nil then
                removedIds[#removedIds + 1] = order.id
            end
        else
            kept[#kept + 1] = order
        end
    end
    if removed > 0 then
        if YeseMarketServer.RemoveBuyOrderRecordsBatch then
            local okPrune = YeseMarketServer.RemoveBuyOrderRecordsBatch(removedIds, orders)
            if not okPrune then return 0, #list end
        end
        orders.list = kept
        YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
        print(string.format("[YeseMarket] pruned settled buy orders: removed=%d remaining=%d", removed, #kept))
    end
    return removed, #kept
end

function YeseMarketServer.ExpireTradeListings()
    local changed = YeseMarketServer.ProcessTradeExpiryIndex(realTimeSeconds(), 20)
    if changed then YeseMarketServer.PruneSettledBuyOrders() end
    return changed
end

local function reconstructActiveBuyOrder(orderId, rec)
    if type(rec) ~= "table" or rec.state ~= "active" or type(rec.order) ~= "table" then
        return nil
    end
    local orig = rec.order
    local latestRemaining = math.floor(tonumber(rec.remaining) or tonumber(orig.remaining) or 0)
    local latestEscrow = math.max(0, math.floor(tonumber(rec.escrow) or tonumber(orig.escrow) or 0))
    if latestRemaining <= 0 then
        return nil
    end
    local restored = {}
    for k, v in pairs(orig) do
        restored[k] = v
    end
    local latestExpiresAt = math.floor(tonumber(rec.expiresAt) or tonumber(orig.expiresAt) or 0)
    local latestUpdatedAt = math.floor(tonumber(rec.updatedAt) or tonumber(orig.updatedAt) or 0)
    restored.id = orderId
    restored.remaining = latestRemaining
    restored.escrow = latestEscrow
    if latestExpiresAt > 0 then
        restored.expiresAt = latestExpiresAt
    end
    if latestUpdatedAt > 0 then
        restored.updatedAt = latestUpdatedAt
    end
    restored.cancelled = false
    restored.completed = false
    restored.expired = false
    return restored
end

local function isMatchingBuyOrderRetry(rec, restored, buyerAccKey, fullType, amount, unitPrice)
    if type(rec) ~= "table" or type(restored) ~= "table" then
        return false
    end
    return tostring(rec.buyer or "") == tostring(buyerAccKey or "")
        and tostring(restored.item or "") == tostring(fullType or "")
        and math.floor(tonumber(restored.amount) or 0) == amount
        and math.floor(tonumber(restored.price) or 0) == unitPrice
end

-- Resolves next verified-absent buy order ID while preserving pre-save crash recovery:
--   * "recovered", orderId, restoredOrder -> buyer's crashed active order matched & restored (skip Pay)
--   * "new", orderId, nil -> verified-absent ID ready for new order (any other lost active orders restored en route)
--   * "review", nil, err -> settlement lookup failed / review / probe limit exceeded (abort before Pay)
local function resolveBuyOrderSlot(orders, storage, buyerAccKey, fullType, amount, unitPrice)
    orders.nextId = math.max(1, math.floor(tonumber(orders.nextId) or 1))
    local seen = {}
    for _, order in ipairs(orders.list or {}) do
        if order and order.id ~= nil then
            seen[tostring(order.id)] = true
        end
    end
    local candidate = orders.nextId
    local probes = 0
    local restoredAny = false
    while true do
        if candidate > MAX_COMMAND_NUMBER then
            return "review", nil, "id_exhausted", restoredAny
        end
        local key = tostring(candidate)
        local isQuarantined = YeseMarketServer.IsShardQuarantined and YeseMarketServer.IsShardQuarantined(C.BUY_ORDER_KEY, key)
        if seen[key] or isQuarantined then
            candidate = candidate + 1
            orders.nextId = candidate
        else
            probes = probes + 1
            if probes > MAX_SETTLEMENT_ID_PROBE then
                return "review", nil, "id_probe_limit", restoredAny
            end
            local st, rec, err = lookupDurableSettlement(storage, "buy_order_state", key)
            if st == "absent" then
                local hasDisk, diskErr = false, nil
                if YeseMarketServer.HasShardOnDisk then
                    hasDisk, diskErr = YeseMarketServer.HasShardOnDisk(C.BUY_ORDER_KEY, key)
                    if diskErr then return "review", nil, diskErr, restoredAny end
                end
                if hasDisk then
                    print(string.format("[YeseMarket][WARN] skipping orphan buy-order shard on disk: id=%s", key))
                    candidate = candidate + 1
                    orders.nextId = candidate
                else
                    orders.nextId = candidate
                    return "new", candidate, nil, restoredAny
                end
            elseif st == "settled" then
                local hasDisk, diskErr = false, nil
                if YeseMarketServer.HasShardOnDisk then
                    hasDisk, diskErr = YeseMarketServer.HasShardOnDisk(C.BUY_ORDER_KEY, key)
                    if diskErr then return "review", nil, diskErr, restoredAny end
                end
                if hasDisk then
                    -- Never overwrite an existing shard during recovery probe; advance to next ID.
                    print(string.format("[YeseMarket][WARN] buy-order slot %s already has shard on disk; skipping overwrite", key))
                    candidate = candidate + 1
                    orders.nextId = candidate
                else
                    local restored = reconstructActiveBuyOrder(candidate, rec)
                    if restored then
                        table.insert(orders.list, restored)
                        if not ensureBuyOrderExpiry(restored) and indexBuyOrder then
                            indexBuyOrder(restored)
                        end
                        local restoredExp = math.floor(tonumber(restored.expiresAt) or 0)
                        if restoredExp > 0 and (tonumber(YeseMarketServer.NextTradeExpiryCheckAt) or 0) > restoredExp then
                            YeseMarketServer.NextTradeExpiryCheckAt = restoredExp
                        end
                        seen[key] = true
                        restoredAny = true
                        orders.nextId = candidate + 1
                        if YeseMarketServer.SaveBuyOrderRecord then
                            local okS, sErr = YeseMarketServer.SaveBuyOrderRecord(restored, orders)
                            if not okS then
                                return "review", nil, sErr or "shard_save_failed", restoredAny
                            end
                        end
                        if isMatchingBuyOrderRetry(rec, restored, buyerAccKey, fullType, amount, unitPrice) then
                            return "recovered", candidate, restored, true
                        end
                        candidate = candidate + 1
                    else
                        candidate = candidate + 1
                        orders.nextId = candidate
                    end
                end
            else
                return "review", nil, err or "settlement_review", restoredAny
            end
        end
    end
end

local function findBuyOrder(orders, id)
    id = math.floor(tonumber(id) or 0)
    for index, order in ipairs(orders.list or {}) do
        if order and math.floor(tonumber(order.id) or 0) == id then
            return order, index
        end
    end
    return nil, nil
end

function YeseMarketServer.CreateBuyOrder(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local action = tradeAction("CreateBuyOrder", args)
    local fullType = YeseMarketServer.SafeTrimmedString(args.item, 128)
    local amount = YeseMarketServer.SafeInt(args.amount, 1, 1, maxTradeAmount())
    local unitPrice = safeTradePrice(args.price)
    if unitPrice <= 0 then tradeReply(player, action, "NeedTradePrice"); return end

    if fullType == "" or not YeseMarketServer.IsBuyOrderCandidateFullType or not YeseMarketServer.IsBuyOrderCandidateFullType(fullType) then
        tradeReply(player, action, "BuyOrderItemNotAllowed")
        return
    end

    local orders = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    orders.list = orders.list or {}
    local buyerKey = YeseMarketServer.PlayerKey(player)

    local prepay = safeTotal(unitPrice, amount)
    if prepay <= 0 then
        tradeReply(player, action, "NeedTradePrice")
        return
    end
    local okCur, WH_Currency = pcall(require, "Core/WH_Currency")
    local okSt, WH_Storage = pcall(require, "Core/WH_Storage")
    if not okCur or type(WH_Currency) ~= "table" or type(WH_Currency.isRecoveryLocked) ~= "function"
            or not okSt or type(WH_Storage) ~= "table" or type(WH_Storage.lookupBusinessSettlement) ~= "function" then
        tradeReply(player, action, "NoMoney")
        return
    end
    local buyerAccKey = YeseMarketServer.PlayerName(player)
    if WH_Currency.isRecoveryLocked(buyerAccKey) then
        tradeReply(player, action, "NoMoney")
        return
    end
    local slotMode, orderId, slotPayload, restoredAny = resolveBuyOrderSlot(
        orders, WH_Storage, buyerAccKey, fullType, amount, unitPrice
    )
    if restoredAny then
        YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
    end
    if slotMode == "review" then
        print(string.format("[YeseMarket] CreateBuyOrder aborted: unable to allocate order id (%s)", tostring(slotPayload)))
        tradeReply(player, action, "NoMoney")
        return
    elseif slotMode == "recovered" then
        local recoveredEscrow = (type(slotPayload) == "table" and slotPayload.escrow) or prepay
        tradeReply(player, action, "BuyOrderCreated", { recoveredEscrow }, { player = true, trades = true })
        YeseMarketServer.BroadcastTradeState(player)
        return
    end
    local order = {
        id = orderId,
        buyer = buyerAccKey,
        buyerKey = buyerKey,
        item = fullType,
        amount = amount,
        remaining = amount,
        price = unitPrice,
        escrow = prepay,
        day = math.floor(YeseMarketServer.CurrentDay()),
        cancelled = false,
        completed = false,
    }
    local orderStateId = tostring(orderId)
    local txOk = WH_Storage.runBusinessTx(buyerAccKey, "buy_order_create_" .. orderStateId, function()
        local okPay, _, payStatus = YeseMarketServer.Pay(player, prepay, "buy_order_create")
        if not okPay then
            return payStatus == "review" and "review" or "failed"
        end
        orders.nextId = math.max(orders.nextId, orderId + 1)
        resetBuyOrderExpiry(order)
        table.insert(orders.list, order)
        local okSettle = WH_Storage.recordBusinessSettlement("buy_order_state", orderStateId, {
            state = "active", orderId = orderId, buyer = buyerAccKey, remaining = amount, escrow = prepay,
            updatedAt = order.updatedAt, expiresAt = order.expiresAt, order = order,
        })
        if not okSettle then return "review" end
        if YeseMarketServer.SaveBuyOrderRecord then
            local okShard = YeseMarketServer.SaveBuyOrderRecord(order, orders)
            if not okShard then return "review" end
        end
        return "ok"
    end)
    if not txOk then
        tradeReply(player, action, "NoMoney")
        return
    end
    YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
    if YeseMarketServer.ActivityBridge then YeseMarketServer.ActivityBridge.order(player, order, false) end
    tradeReply(player, action, "BuyOrderCreated", { prepay }, { player = true, trades = true })
    YeseMarketServer.BroadcastTradeState(player)
    local noticeParams = { YeseMarketServer.PlayerName(player), fullType, amount, unitPrice }
    YeseMarketServer.SendNotice(player, "BuyOrderCreatedBroadcast", noticeParams, YeseMarketServer.NOTICE_COLOR_RADIO)
    YeseMarketServer.BroadcastNotice("BuyOrderCreatedBroadcast", player, noticeParams, YeseMarketServer.NOTICE_COLOR_GOLD)
end

function YeseMarketServer.CancelBuyOrder(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local action = tradeAction("CancelBuyOrder", args)
    YeseMarketServer.ExpireTradeListings()
    local orders = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    orders.list = orders.list or {}
    local order = findBuyOrder(orders, args.id)
    if not order or order.cancelled or order.completed or order.expired then
        tradeReply(player, action, "BuyOrderCancelFailed")
        return
    end

    local playerKey = YeseMarketServer.PlayerKey(player)
    local isOwner = tostring(order.buyerKey or "") == playerKey
    if not isOwner then
        tradeReply(player, action, "BuyOrderCancelFailed")
        return
    end

    local WH_Currency = require "Core/WH_Currency"
    local WH_Storage = require "Core/WH_Storage"
    local okOrderAuth, orderAuthReason, orderAuthRec = ensureBuyOrderAuthoritative(order)
    if not okOrderAuth then
        if orderAuthReason == "already_terminal" then
            tradeReply(player, action, "BuyOrderCancelled", { order.refunded or 0 }, { player = true, trades = true })
            YeseMarketServer.BroadcastTradeState(player)
            return
        end
        tradeReply(player, action, "BuyOrderCancelFailed", nil, { trades = true })
        return
    end
    local remaining = YeseMarketServer.SafeInt(order.remaining, 0, 0, maxTradeAmount())
    local unitPrice = safeTradePrice(order.price)
    local escrow = YeseMarketServer.SafeInt(order.escrow, 0, 0, MAX_COMMAND_NUMBER)
    local refund = math.min(escrow, safeTotal(unitPrice, remaining))
    local buyerAccKey = YeseMarketServer.AccountNameFromKey(order.buyerKey)
    local refundSettleId = tostring(order.id or "")
    local refState, refRec = WH_Storage.lookupBusinessSettlement("buy_order_refund", refundSettleId)
    if refState == "review" or WH_Currency.isRecoveryLocked(buyerAccKey) then
        tradeReply(player, action, "BuyOrderCancelFailed")
        return
    elseif refState == "settled" then
        -- P1-04: Already refunded before crash; reconcile state without double-refunding!
        order.cancelled = true
        order.escrow = 0
        order.refunded = (type(refRec) == "table" and tonumber(refRec.refund)) or refund
        if YeseMarketServer.SaveBuyOrderRecord then
            YeseMarketServer.SaveBuyOrderRecord(order, orders)
        end
        YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
        tradeReply(player, action, "BuyOrderCancelled", { order.refunded }, { player = true, trades = true })
        YeseMarketServer.BroadcastTradeState(player)
        return
    end
    if refund > 0 and YeseMarketServer.CoinRoomByKey(order.buyerKey) < refund then
        tradeReply(player, action, "BuyOrderRefundBalanceFull")
        return
    end
    local txOk = WH_Storage.runBusinessTx(buyerAccKey, "buy_order_cancel_" .. refundSettleId, function()
        if refund > 0 then
            local _, okRef, _, refStatus = YeseMarketServer.AddCoinsByKey(order.buyerKey, refund, "buy_order_cancel_refund", { receiptId = "buy_order_refund:" .. refundSettleId })
            if not okRef then
                return refStatus == "review" and "review" or "failed"
            end
        end
        order.cancelled = true
        order.escrow = 0
        order.refunded = refund
        local okSettle = WH_Storage.recordBusinessSettlement("buy_order_refund", refundSettleId, {
            kind = "cancel", orderId = order.id, buyer = buyerAccKey, refund = refund,
        })
        if not okSettle then return "review" end
        local okState = WH_Storage.recordBusinessSettlement("buy_order_state", refundSettleId, {
            state = "cancelled", orderId = order.id, buyer = buyerAccKey, remaining = 0, escrow = 0, refund = refund,
        })
        if not okState then return "review" end
        if YeseMarketServer.SaveBuyOrderRecord then
            local okShard = YeseMarketServer.SaveBuyOrderRecord(order, orders)
            if not okShard then return "review" end
        end
        return "ok"
    end)
    if not txOk then
        tradeReply(player, action, "BuyOrderRefundBalanceFull")
        return
    end
    YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
    YeseMarketServer.Transmit(order.buyerKey)
    YeseMarketServer.SendPlayerStateByPlayerKey(order.buyerKey)
    tradeReply(player, action, "BuyOrderCancelled", { refund }, { player = true, trades = true })
    YeseMarketServer.BroadcastTradeState(player)
end

function YeseMarketServer.AdminDelistBuyOrder(player, args)
    if not YeseMarketServer.IsFullAdmin(player) then
        YeseMarketServer.Reply(player, "AdminOnly")
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    YeseMarketServer.ExpireTradeListings()
    local orders = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    orders.list = orders.list or {}
    local order = findBuyOrder(orders, args.id)
    if not order or order.cancelled or order.completed or order.expired
            or YeseMarketServer.SafeInt(order.remaining, 0, 0, maxTradeAmount()) <= 0 then
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end
    if tostring(order.buyerKey or "") == YeseMarketServer.PlayerKey(player) then
        YeseMarketServer.Reply(player, "AdminDelistOwnOrder", nil, { trades = true })
        return
    end
    if not YeseMarketServer.HasExistingPlayerAccount
            or not YeseMarketServer.HasExistingPlayerAccount(order.buyerKey) then
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end

    local okOrderAuth = ensureBuyOrderAuthoritative(order)
    if not okOrderAuth then
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end
    local WH_Storage = require "Core/WH_Storage"
    local buyerAccKey = YeseMarketServer.AccountNameFromKey(order.buyerKey)
    local orderId = tostring(order.id or "bo")
    local escrow = YeseMarketServer.SafeInt(order.escrow, 0, 0, MAX_COMMAND_NUMBER)
    local forfeited = escrow
    local txOk = WH_Storage.runBusinessTx(buyerAccKey, "admin_delist_buy_order_" .. orderId, function()
        local okSettle = WH_Storage.recordBusinessSettlement("buy_order_state", orderId, {
            state = "delisted", orderId = order.id, buyer = buyerAccKey,
            remaining = 0, escrow = 0, refund = 0, forfeited = forfeited, adminDelisted = true,
        })
        if not okSettle then
            order.auditLocked = true
            return "review"
        end
        order.cancelled = true
        order.adminDelisted = true
        order.adminDelistedBy = YeseMarketServer.PlayerName(player)
        order.forfeited = forfeited
        order.escrow = 0
        order.remaining = 0
        if YeseMarketServer.SaveBuyOrderRecord then
            local okShard = YeseMarketServer.SaveBuyOrderRecord(order, orders)
            if not okShard then return "review" end
        end
        return "ok"
    end)
    if not txOk then
        if order.auditLocked == true and YeseMarketServer.SaveBuyOrderRecord then
            YeseMarketServer.SaveBuyOrderRecord(order, orders)
        end
        YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
        YeseMarketServer.Reply(player, "AdminDelistUnavailable", nil, { trades = true })
        return
    end
    YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
    YeseMarketServer.SendPlayerStateByPlayerKey(order.buyerKey)

    local owner = YeseMarketServer.GetOnlinePlayerByKey(order.buyerKey)
    if owner and YeseMarketServer.SendNotice then
        YeseMarketServer.SendNotice(owner, "AdminBuyOrderDelistedOwner", { order.item, forfeited }, YeseMarketServer.NOTICE_COLOR_RADIO)
    end
    YeseMarketServer.Reply(player, "AdminBuyOrderDelisted", { order.buyer or "", order.item, forfeited }, { trades = true })
    YeseMarketServer.BroadcastTradeState(player)
    print(string.format(
        "[YeseMarket] admin delisted buy order admin=%s buyer=%s id=%s item=%s forfeited=%d",
        tostring(YeseMarketServer.PlayerName(player)),
        tostring(order.buyer or order.buyerKey or ""),
        tostring(order.id or ""),
        tostring(order.item or ""),
        forfeited
    ))
end

function YeseMarketServer.FulfillBuyOrder(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local action = tradeAction("FulfillBuyOrder", args)
    YeseMarketServer.ExpireTradeListings()
    local orders = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    orders.list = orders.list or {}
    local order = findBuyOrder(orders, args.id)
    if not order then
        tradeReply(player, action, "BuyOrderUnavailable")
        return
    end

    local sellerKey = YeseMarketServer.PlayerKey(player)
    if tostring(order.buyerKey or "") == sellerKey then
        tradeReply(player, action, "CannotFulfillSelfBuyOrder")
        return
    end

    local WH_Currency = require "Core/WH_Currency"
    local WH_Storage = require "Core/WH_Storage"
    local sellerAccKey = YeseMarketServer.PlayerName(player)
    local buyerAccKey = YeseMarketServer.AccountNameFromKey(order.buyerKey)
    if WH_Currency.isRecoveryLocked(sellerAccKey) or WH_Currency.isRecoveryLocked(buyerAccKey) then
        tradeReply(player, action, "BuyOrderUnavailable", nil, { trades = true })
        return
    end
    -- P0-01: Reconcile buy order against durable settlement BEFORE computing remaining, escrow, amount, total, fee, or payout.
    local orderStateId = tostring(order.id or "o")
    local okOrderAuth, _, prevOrderRec = ensureBuyOrderAuthoritative(order)
    if not okOrderAuth then
        tradeReply(player, action, "BuyOrderUnavailable", nil, { trades = true })
        return
    end

    local expiresAt = math.floor(tonumber(order.expiresAt) or 0)
    if order.cancelled or order.completed or order.expired
            or (expiresAt > 0 and expiresAt <= realTimeSeconds())
            or math.floor(tonumber(order.remaining) or 0) <= 0 then
        tradeReply(player, action, "BuyOrderUnavailable")
        return
    end

    local unitPrice = safeTradePrice(order.price)
    local escrow = YeseMarketServer.SafeInt(order.escrow, 0, 0, MAX_COMMAND_NUMBER)
    local affordable = unitPrice > 0 and math.floor(escrow / unitPrice) or 0
    local amount = YeseMarketServer.SafeInt(args.amount, 1, 1, maxTradeAmount())
    amount = math.min(amount, YeseMarketServer.SafeInt(order.remaining, 0, 0, maxTradeAmount()), affordable)
    if amount <= 0 then
        tradeReply(player, action, "BuyOrderUnavailable")
        return
    end
    local fullType = tostring(order.item or "")
    if fullType == "" or not YeseMarketServer.GetScriptItem(fullType) then
        tradeReply(player, action, "BuyOrderUnavailable")
        return
    end

    local total = safeTotal(unitPrice, amount)
    if total <= 0 or total > escrow then
        tradeReply(player, action, "BuyOrderUnavailable")
        return
    end
    local sellerData = YeseMarketServer.PlayerData(player)
    local fee = math.min(total, math.max(1, math.floor((total * YeseMarketServer.TradeFeeRate(0)) + 0.999)))
    local payout = math.max(0, total - fee)
    if payout > 0 and YeseMarketServer.CoinRoom(player) < payout then
        tradeReply(player, action, "BalanceFull")
        return
    end

    local allItems = YeseMarketServer.FindTradeInventoryItems(player, fullType)
    local validItems = {}
    for _, inventoryItem in ipairs(allItems) do
        if not YeseMarketServer.IsEquippedItem(player, inventoryItem)
                and YeseMarketServer.IsFullCondition(inventoryItem)
                and not YeseMarketServer.IsRotten(inventoryItem)
                and not isNonEmptyItemContainer(inventoryItem) then
            table.insert(validItems, inventoryItem)
        end
    end
    if #allItems >= amount and #validItems < amount then tradeReply(player, action, "NotFullCondition"); return end
    if #validItems < amount then tradeReply(player, action, "NotEnoughHeld"); return end

    local snapshots = {}
    for i = 1, amount do
        local okSnapshot, snapshot, snapshotFailure = pcall(function()
            return captureListingItemData(validItems[i])
        end)
        if not okSnapshot or not snapshot then
            replyDeliveryFailed(player, "buy_order.capture_snapshot", fullType, okSnapshot and snapshotFailure or snapshot, action)
            return
        end
        snapshot.item = snapshotItemType(snapshot, fullType)
        table.insert(snapshots, snapshot)
    end
    -- P1-01 (R5): NEVER pass reusable receiptId on rollbackable AddCoins!
    local txTag = "buy_order_" .. orderStateId
    local failType, failDetail = "delivery", "orderId=" .. orderStateId
    local txOk = WH_Storage.runBusinessTx({ sellerAccKey, buyerAccKey }, txTag, function()
        local removedSnapshots = {}
        for i = 1, amount do
            if not YeseMarketServer.RemoveInventoryItem(player, validItems[i]) then
                local rollbackFailed = false
                for _, snapshot in ipairs(removedSnapshots) do
                    if not addInventoryItemFromSnapshot(player, snapshot, fullType) then rollbackFailed = true end
                end
                failType = "NotEnoughHeld"
                return rollbackFailed and "review" or "failed"
            end
            table.insert(removedSnapshots, snapshots[i])
        end

        local _, okPayout, payoutErr, payoutStatus = YeseMarketServer.AddCoins(player, payout, "buy_order_sell")
        if not okPayout then
            failDetail = tostring(payoutErr or "payout_failed")
            if payoutStatus == "review" then return "review" end
            local rollbackFailed = false
            for _, snapshot in ipairs(removedSnapshots) do
                if not addInventoryItemFromSnapshot(player, snapshot, fullType) then rollbackFailed = true end
            end
            return rollbackFailed and "review" or "failed"
        end

        local qOk, _, qMeta = YeseMarketServer.QueueReturnedItems(order.buyerKey, fullType, amount, snapshots, nil, "buy_order")
        if not qOk then
            if type(qMeta) == "table" and (qMeta.uncertain == true or qMeta.status == "review") then
                return "review"
            end
            local okRev, _, revStatus = YeseMarketServer.Pay(player, payout, "buy_order_payout_rollback")
            local rollbackFailed = not okRev
            for _, snapshot in ipairs(removedSnapshots) do
                if not addInventoryItemFromSnapshot(player, snapshot, fullType) then rollbackFailed = true end
            end
            if rollbackFailed or revStatus == "review" then return "review" end
            return "failed"
        end

        local curRemNow = YeseMarketServer.SafeInt(order.remaining, 0, 0, maxTradeAmount())
        local curEscNow = YeseMarketServer.SafeInt(order.escrow, 0, 0, MAX_COMMAND_NUMBER)
        if amount > curRemNow or total > curEscNow then
            return "review"
        end
        order.remaining = curRemNow - amount
        order.escrow = curEscNow - total
        if order.remaining <= 0 then
            order.remaining = 0
            order.completed = true
        else
            resetBuyOrderExpiry(order)
        end

        local okSettle = WH_Storage.recordBusinessSettlement("buy_order_state", orderStateId, {
            state = (order.remaining <= 0) and "completed" or "active", orderId = order.id, buyer = buyerAccKey,
            lastSeller = sellerAccKey, remaining = order.remaining, escrow = order.escrow,
            updatedAt = order.updatedAt, expiresAt = order.expiresAt,
            order = (type(prevOrderRec) == "table" and prevOrderRec.order) or order,
        })
        if not okSettle then return "review" end
        if YeseMarketServer.SaveBuyOrderRecord then
            local okShard = YeseMarketServer.SaveBuyOrderRecord(order, orders)
            if not okShard then return "review" end
        end
        return "ok"
    end)
    if not txOk then
        if failType == "NotEnoughHeld" then
            tradeReply(player, action, "NotEnoughHeld")
        else
            replyDeliveryFailed(player, "buy_order.settlement", fullType, failDetail, action)
        end
        return
    end

    YeseMarketServer.RecordMarketEvent("trade", player, fullType, amount, total)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "in", "buy_order", fullType, amount, payout)
        YeseMarketServer.RecordPlayerFlowByKey(order.buyerKey, "out", "buy_order", fullType, amount, total)
    end
    YeseMarketServer.Transmit(C.BUY_ORDER_KEY)
    YeseMarketServer.Transmit(sellerKey)
    YeseMarketServer.Transmit(order.buyerKey)
    YeseMarketServer.SendPlayerState(player)
    YeseMarketServer.SendPlayerStateByPlayerKey(order.buyerKey)
    tradeReply(player, action, "BuyOrderFulfilled", { payout, fee }, { player = true, trades = true, stats = true })
    YeseMarketServer.BroadcastTradeState(player)
    YeseMarketServer.BroadcastStatsState(player)
end
