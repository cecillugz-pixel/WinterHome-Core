require "MewrenTrading/settings"
require "MewrenTrading/protocol"

if YeseMarket.CoreLoaded then
    return
end
YeseMarket.CoreLoaded = true

local C = YeseMarket.Const
local P = YeseMarket.Protocol or { Module = "YeseMarket", C2S = {} }
local C2SLookup = nil

local function commandLookup()
    if C2SLookup then
        return C2SLookup
    end
    C2SLookup = {}
    for _, cmd in pairs(P.C2S or {}) do
        if type(cmd) == "string" and cmd ~= "" then
            C2SLookup[cmd] = true
        end
    end
    return C2SLookup
end

function YeseMarket.Text(key, ...)
    local fullKey = tostring(key or "")
    if string.sub(fullKey, 1, 16) ~= "IGUI_YeseMarket_" then
        fullKey = "IGUI_YeseMarket_" .. fullKey
    end

    local value = fullKey
    if getText then
        local ok, translated = pcall(getText, fullKey, ...)
        if ok and translated and translated ~= "" then
            value = translated
        end
    end
    return value
end

function YeseMarket.PlayerName(player)
    if not player then
        return "LocalPlayer"
    end
    local ok, username = pcall(function() return player:getUsername() end)
    if ok and username and username ~= "" then
        return username
    end
    ok, username = pcall(function() return player:getDisplayName() end)
    if ok and username and username ~= "" then
        return username
    end
    return "LocalPlayer"
end

function YeseMarket.DataBucket(key)
    if key == C.TRADE_KEY then
        YeseMarket.ClientTrades = YeseMarket.ClientTrades or { list = {}, buyOrders = {}, tradeGroups = {}, buyOrderGroups = {}, tradeActiveListings = 0, pageRows = {}, mineListings = {}, paged = true, pageReady = false, page = 1, pageSize = 20, total = 0, totalPages = 1 }
        YeseMarket.ClientTrades.list = YeseMarket.ClientTrades.list or {}
        YeseMarket.ClientTrades.buyOrders = YeseMarket.ClientTrades.buyOrders or {}
        YeseMarket.ClientTrades.tradeGroups = YeseMarket.ClientTrades.tradeGroups or {}
        YeseMarket.ClientTrades.buyOrderGroups = YeseMarket.ClientTrades.buyOrderGroups or {}
        YeseMarket.ClientTrades.pageRows = YeseMarket.ClientTrades.pageRows or {}
        YeseMarket.ClientTrades.mineListings = YeseMarket.ClientTrades.mineListings or {}
        YeseMarket.ClientTrades.tradeActiveListings = math.max(0, math.floor(tonumber(YeseMarket.ClientTrades.tradeActiveListings) or 0))
        YeseMarket.ClientTrades.page = math.max(1, math.floor(tonumber(YeseMarket.ClientTrades.page) or 1))
        YeseMarket.ClientTrades.pageSize = math.max(1, math.floor(tonumber(YeseMarket.ClientTrades.pageSize) or 20))
        YeseMarket.ClientTrades.total = math.max(0, math.floor(tonumber(YeseMarket.ClientTrades.total) or 0))
        YeseMarket.ClientTrades.totalPages = math.max(1, math.floor(tonumber(YeseMarket.ClientTrades.totalPages) or 1))
        YeseMarket.ClientTrades.paged = YeseMarket.ClientTrades.paged ~= false
        YeseMarket.ClientTrades.pageReady = YeseMarket.ClientTrades.pageReady == true
        return YeseMarket.ClientTrades
    end
    if key == C.ECONOMY_KEY then
        YeseMarket.ClientEconomy = YeseMarket.ClientEconomy or { day = -1, prices = {}, trends = {}, fuelPrice = C.GAS_PUMP_BASE_PRICE or 0.8, fuelPriceFactor = 1, fuelPriceTrend = "flat" }
        return YeseMarket.ClientEconomy
    end
    if key == C.STATS_KEY then
        YeseMarket.ClientStats = YeseMarket.ClientStats or { day = -1, todayVolume = 0, yesterdayVolume = 0, soldItems = {}, recentEvents = {} }
        return YeseMarket.ClientStats
    end
    if key == C.LOTTERY_KEY then
        YeseMarket.ClientLottery = YeseMarket.ClientLottery or { issue = 1, pool = 0, rollover = 0, sales = 0, drawAtWorldAgeHours = false, history = {} }
        YeseMarket.ClientLottery.history = type(YeseMarket.ClientLottery.history) == "table" and YeseMarket.ClientLottery.history or {}
        return YeseMarket.ClientLottery
    end
    if key == C.AUCTION_KEY then
        YeseMarket.ClientAuctions = YeseMarket.ClientAuctions or { list = {} }
        YeseMarket.ClientAuctions.list = type(YeseMarket.ClientAuctions.list) == "table" and YeseMarket.ClientAuctions.list or {}
        return YeseMarket.ClientAuctions
    end
    return {}
end

function YeseMarket.PlayerData(player)
    YeseMarket.ClientPlayerData = YeseMarket.ClientPlayerData or {
        coins = 0,
        flowDay = -1,
        flowIncome = 0,
        flowExpense = 0,
        recentAccountFlows = {},
        extraLifeCharges = 0,
        extraLifeMax = C.EXTRA_LIFE_MAX or 5,
        traitShopAddedCount = 0,
        traitShopAddedTraits = {},
        traitShopOwnedTraits = {},
        traitShopOwnedTraitsReady = false,
        tradeMineListings = 0,
        tradeActiveListings = 0,
        pendingDeliveries = {},
        serverNow = 0,
        lottery = { tickets = {}, prizes = {}, ticketCount = 0 },
        skillRestore = { skills = {}, totalSkillXp = 0, remainingSkillXp = 0, totalRecipes = 0, remainingRecipes = 0, autoRecipes = 0 },
        recycleQuota = nil,
    }
    YeseMarket.ClientPlayerData.flowDay = math.floor(tonumber(YeseMarket.ClientPlayerData.flowDay) or -1)
    YeseMarket.ClientPlayerData.flowIncome = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.flowIncome) or 0))
    YeseMarket.ClientPlayerData.flowExpense = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.flowExpense) or 0))
    YeseMarket.ClientPlayerData.recentAccountFlows = type(YeseMarket.ClientPlayerData.recentAccountFlows) == "table" and YeseMarket.ClientPlayerData.recentAccountFlows or {}
    YeseMarket.ClientPlayerData.pendingDeliveries = type(YeseMarket.ClientPlayerData.pendingDeliveries) == "table" and YeseMarket.ClientPlayerData.pendingDeliveries or {}
    YeseMarket.ClientPlayerData.serverNow = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.serverNow) or 0))
    YeseMarket.ClientPlayerData.receivedAt = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.receivedAt) or 0))
    if YeseMarket.ClientPlayerData.serverNow > 0 and YeseMarket.ClientPlayerData.receivedAt > 0 then
        YeseMarket.ClientPlayerData.serverTimeOffset = tonumber(YeseMarket.ClientPlayerData.serverTimeOffset)
    else
        YeseMarket.ClientPlayerData.serverTimeOffset = nil
    end
    YeseMarket.ClientPlayerData.lottery = type(YeseMarket.ClientPlayerData.lottery) == "table" and YeseMarket.ClientPlayerData.lottery or { tickets = {}, prizes = {}, ticketCount = 0 }
    YeseMarket.ClientPlayerData.lottery.tickets = type(YeseMarket.ClientPlayerData.lottery.tickets) == "table" and YeseMarket.ClientPlayerData.lottery.tickets or {}
    YeseMarket.ClientPlayerData.lottery.prizes = type(YeseMarket.ClientPlayerData.lottery.prizes) == "table" and YeseMarket.ClientPlayerData.lottery.prizes or {}
    YeseMarket.ClientPlayerData.lottery.ticketCount = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.lottery.ticketCount) or #YeseMarket.ClientPlayerData.lottery.tickets or 0))
    YeseMarket.ClientPlayerData.skillRestore = type(YeseMarket.ClientPlayerData.skillRestore) == "table" and YeseMarket.ClientPlayerData.skillRestore or { skills = {}, totalSkillXp = 0, remainingSkillXp = 0, totalRecipes = 0, remainingRecipes = 0, autoRecipes = 0 }
    YeseMarket.ClientPlayerData.skillRestore.skills = type(YeseMarket.ClientPlayerData.skillRestore.skills) == "table" and YeseMarket.ClientPlayerData.skillRestore.skills or {}
    YeseMarket.ClientPlayerData.skillRestore.totalSkillXp = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.skillRestore.totalSkillXp) or 0))
    YeseMarket.ClientPlayerData.skillRestore.remainingSkillXp = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.skillRestore.remainingSkillXp) or 0))
    YeseMarket.ClientPlayerData.skillRestore.totalRecipes = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.skillRestore.totalRecipes) or 0))
    YeseMarket.ClientPlayerData.skillRestore.remainingRecipes = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.skillRestore.remainingRecipes) or 0))
    YeseMarket.ClientPlayerData.skillRestore.autoRecipes = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.skillRestore.autoRecipes) or 0))
    if type(YeseMarket.ClientPlayerData.recycleQuota) ~= "table" then
        YeseMarket.ClientPlayerData.recycleQuota = nil
    end
    YeseMarket.ClientPlayerData.extraLifeCharges = math.max(0, math.min(C.EXTRA_LIFE_MAX or 5, math.floor(tonumber(YeseMarket.ClientPlayerData.extraLifeCharges) or 0)))
    YeseMarket.ClientPlayerData.extraLifeMax = math.max(1, math.floor(tonumber(YeseMarket.ClientPlayerData.extraLifeMax) or tonumber(C.EXTRA_LIFE_MAX) or 5))
    YeseMarket.ClientPlayerData.traitShopAddedCount = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.traitShopAddedCount) or 0))
    YeseMarket.ClientPlayerData.traitShopAddedTraits = type(YeseMarket.ClientPlayerData.traitShopAddedTraits) == "table" and YeseMarket.ClientPlayerData.traitShopAddedTraits or {}
    YeseMarket.ClientPlayerData.traitShopOwnedTraits = type(YeseMarket.ClientPlayerData.traitShopOwnedTraits) == "table" and YeseMarket.ClientPlayerData.traitShopOwnedTraits or {}
    YeseMarket.ClientPlayerData.traitShopOwnedTraitsReady = YeseMarket.ClientPlayerData.traitShopOwnedTraitsReady == true
    YeseMarket.ClientPlayerData.tradeMineListings = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.tradeMineListings) or 0))
    YeseMarket.ClientPlayerData.tradeActiveListings = math.max(0, math.floor(tonumber(YeseMarket.ClientPlayerData.tradeActiveListings) or 0))
    YeseMarket.ClientPlayerData.tradeFeeRate = tonumber(YeseMarket.ClientPlayerData.tradeFeeRate)
    return YeseMarket.ClientPlayerData
end

function YeseMarket.SendMarketCommand(command, args)
    if type(command) ~= "string" or command == "" then
        return false
    end
    if not commandLookup()[command] then
        return false
    end
    if YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() then
        if YeseMarket.DispatchSinglePlayerCommand then
            return YeseMarket.DispatchSinglePlayerCommand(command, args or {})
        end
        return false
    end
    if sendClientCommand then
        sendClientCommand(P.Module or "YeseMarket", command, args or {})
        return true
    end
    return false
end

local function sanitizeItemDisplayName(value, fallback)
    local raw = tostring(value or "")
    raw = raw:match("^%s*(.-)%s*$") or ""
    local hadLeadingQuote = raw:sub(1, 1) == "\"" or raw:sub(1, 1) == "'"
    raw = raw:gsub("^[\"']+", "")
    raw = raw:gsub("[\"']+$", "")
    raw = raw:match("^%s*(.-)%s*$") or ""
    local firstNonAscii = string.find(raw, "[\128-\255]")
    if hadLeadingQuote and firstNonAscii and firstNonAscii > 1 then
        raw = raw:sub(firstNonAscii)
    else
        local separator = string.find(raw, "%-%-")
        if separator and firstNonAscii and firstNonAscii > separator + 1 then
            raw = raw:sub(separator + 2)
        end
    end
    if raw == "" then
        return tostring(fallback or "")
    end
    return raw
end

function YeseMarket.ItemDisplayName(fullType, fallback)
    fullType = tostring(fullType or "")

    -- FullType is only the lookup id; Translator returns the localized label.
    if fullType ~= "" and string.find(fullType, ".", 1, true) then
        local ok, translated = pcall(function()
            if Translator and Translator.getItemNameFromFullType then
                return Translator.getItemNameFromFullType(fullType)
            end
            if getItemNameFromFullType then
                return getItemNameFromFullType(fullType)
            end
            return nil
        end)
        if ok and translated and translated ~= "" and translated ~= fullType then
            return sanitizeItemDisplayName(translated, fallback)
        end
    end

    local scriptItem = YeseMarket.GetScriptItem(fullType)
    local scriptName = nil
    if scriptItem and scriptItem.getDisplayName then
        local ok, name = pcall(function()
            return scriptItem:getDisplayName()
        end)
        if ok and name and name ~= "" then
            scriptName = name
        end
    end

    if scriptName and scriptName ~= "" then
        return sanitizeItemDisplayName(scriptName, fallback)
    end
    return sanitizeItemDisplayName(fallback or fullType or "", fallback)
end

local function collectInventoryItems(container, fullType, found, limit)
    if not container then
        return
    end

    local ok, items = pcall(function() return container:getItems() end)
    if not ok or not items then
        return
    end

    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            if item.getFullType and (fullType == nil or item:getFullType() == fullType) then
                table.insert(found, item)
                if limit and #found >= limit then
                    return
                end
            end
        end
    end
end

local function collectContainerItemsRecursive(container, fullType, found, limit, visited)
    if not container or (limit and #found >= limit) then
        return
    end
    visited = visited or {}
    if visited[container] then
        return
    end
    visited[container] = true

    local ok, items = pcall(function() return container:getItems() end)
    if not ok or not items then
        return
    end

    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            if item.getFullType and (fullType == nil or item:getFullType() == fullType) then
                table.insert(found, item)
                if limit and #found >= limit then
                    return
                end
            end
            if item.getInventory then
                local inventoryOk, itemInventory = pcall(function() return item:getInventory() end)
                if inventoryOk and itemInventory then
                    collectContainerItemsRecursive(itemInventory, fullType, found, limit, visited)
                    if limit and #found >= limit then
                        return
                    end
                end
            end
        end
    end
end

function YeseMarket.FindInventoryItems(player, fullType, limit)
    local found = {}
    if not player or not player.getInventory then
        return found
    end
    collectInventoryItems(player:getInventory(), fullType, found, limit)
    return found
end

local function collectWornContainerItems(player, fullType, found, limit)
    if not player or not player.getWornItems or (limit and #found >= limit) then
        return
    end
    local ok, wornItems = pcall(function() return player:getWornItems() end)
    if not ok or not wornItems or not wornItems.size or not wornItems.get then
        return
    end
    for index = 0, wornItems:size() - 1 do
        local wornItem = wornItems:get(index)
        local item = wornItem and wornItem.getItem and wornItem:getItem() or nil
        if item and item.getInventory then
            local inventoryOk, inventory = pcall(function() return item:getInventory() end)
            if inventoryOk and inventory then
                collectContainerItemsRecursive(inventory, fullType, found, limit)
                if limit and #found >= limit then
                    return
                end
            end
        end
    end
end

function YeseMarket.FindTradeInventoryItems(player, fullType, limit)
    local found = YeseMarket.FindInventoryItems(player, fullType, limit)
    if C.TRADE_SCAN_WORN_CONTAINERS == true and (not limit or #found < limit) then
        collectWornContainerItems(player, fullType, found, limit)
    end
    return found
end

function YeseMarket.IsTradeInventoryItem(player, item)
    if player == nil or item == nil then
        return false
    end
    for _, candidate in ipairs(YeseMarket.FindTradeInventoryItems(player)) do
        if candidate == item then
            return true
        end
    end
    return false
end

function YeseMarket.FindRecycleInventoryItems(player, fullType, limit)
    if C.RECYCLE_SCAN_ALL_CONTAINERS ~= true then
        return YeseMarket.FindInventoryItems(player, fullType, limit)
    end

    local found = {}
    if not player or not player.getInventory then
        return found
    end
    collectContainerItemsRecursive(player:getInventory(), fullType, found, limit)
    return found
end

function YeseMarket.IsVehicleTicketInInventory(player, item)
    if not player or not item or not player.getInventory then return false end
    local tickets={}
    collectContainerItemsRecursive(player:getInventory(), C.TICKET_TYPE, tickets)
    collectWornContainerItems(player, C.TICKET_TYPE, tickets)
    for _,candidate in ipairs(tickets) do if candidate==item then return true end end
    return false
end

function YeseMarket.IsInMainInventory(player, item)
    if not player or not item or not player.getInventory or not item.getContainer then
        return false
    end
    local ok, container = pcall(function()
        return item:getContainer()
    end)
    return ok and container == player:getInventory()
end

function YeseMarket.IsEquippedItem(player, item)
    if not player or not item then
        return false
    end
    if player.getPrimaryHandItem then
        local ok, handItem = pcall(function() return player:getPrimaryHandItem() end)
        if ok and handItem == item then
            return true
        end
    end
    if player.getSecondaryHandItem then
        local ok, handItem = pcall(function() return player:getSecondaryHandItem() end)
        if ok and handItem == item then
            return true
        end
    end
    if player.isEquipped then
        local ok, equipped = pcall(function() return player:isEquipped(item) end)
        if ok and equipped then
            return true
        end
    end
    if item.isEquipped then
        local ok, equipped = pcall(function() return item:isEquipped() end)
        if ok and equipped then
            return true
        end
    end
    if item.isAttached then
        local ok, attached = pcall(function() return item:isAttached() end)
        if ok and attached then
            return true
        end
    end
    if item.getAttachedSlot then
        local ok, slot = pcall(function() return item:getAttachedSlot() end)
        if ok and slot ~= nil and tonumber(slot) ~= -1 then
            return true
        end
    end
    return false
end

function YeseMarket.IsRotten(item)
    if not item then return false end
    if item.isRotten then
        local ok, rotten = pcall(function() return item:isRotten() end)
        if ok and rotten then return true end
    end
    if item.IsRotten then
        local ok, rotten = pcall(function() return item:IsRotten() end)
        if ok and rotten then return true end
    end
    return false
end

function YeseMarket.IsNonEmptyItemContainer(item)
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

local function isFullFluidContainer(item)
    if not item or not item.getFluidContainer then
        return true
    end
    local ok, container = pcall(function() return item:getFluidContainer() end)
    if not ok or not container then
        return true
    end
    local okAmount, amount, capacity = pcall(function()
        return container:getAmount(), container:getCapacity()
    end)
    amount = tonumber(okAmount and amount or nil)
    capacity = tonumber(okAmount and capacity or nil)
    if not amount or not capacity or capacity <= 0 then
        return false
    end
    return amount >= capacity - 0.0001
end

local function isFullDrainableItem(item)
    if not item or not item.IsDrainable then return true end
    local okType, drainable = pcall(function() return item:IsDrainable() end)
    if not okType or drainable ~= true then return true end
    if not item.getCurrentUsesFloat then return false end
    local okUses, remaining = pcall(function() return item:getCurrentUsesFloat() end)
    remaining = tonumber(okUses and remaining or nil)
    if remaining == nil or remaining ~= remaining or remaining == math.huge or remaining == -math.huge then
        return false
    end
    return remaining >= 0.999
end

function YeseMarket.IsFullCondition(item)
    if not isFullDrainableItem(item) then return false end
    if not item or not item.getCondition or not item.getConditionMax then
        if item and item.getUsedDelta then
            local ok, usedDelta = pcall(function() return item:getUsedDelta() end)
            usedDelta = tonumber(ok and usedDelta or nil)
            if usedDelta ~= nil and usedDelta < 0.999 then
                return false
            end
        end
        return isFullFluidContainer(item)
    end
    local ok, condition, maxCondition = pcall(function()
        return item:getCondition(), item:getConditionMax()
    end)
    if not ok or not condition or not maxCondition then
        if item.getUsedDelta then
            local okDelta, usedDelta = pcall(function() return item:getUsedDelta() end)
            usedDelta = tonumber(okDelta and usedDelta or nil)
            if usedDelta ~= nil and usedDelta < 0.999 then
                return false
            end
        end
        return isFullFluidContainer(item)
    end
    if condition < maxCondition then
        return false
    end
    return isFullFluidContainer(item)
end

function YeseMarket.IsAdmin(player)
    if YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() then
        return true
    end
    if not player or not player.getAccessLevel then
        return false
    end
    local ok, accessLevel = pcall(function() return player:getAccessLevel() end)
    if not ok or not accessLevel then
        return false
    end
    accessLevel = string.lower(tostring(accessLevel))
    return accessLevel == "admin" or accessLevel == "moderator" or accessLevel == "overseer"
end

function YeseMarket.CanEditAdminPrices(player)
    if YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() then
        return true
    end
    if not player or not player.getAccessLevel then
        return false
    end
    local ok, accessLevel = pcall(function() return player:getAccessLevel() end)
    if not ok or not accessLevel then
        return false
    end
    return string.lower(tostring(accessLevel)) == "admin"
end

function YeseMarket.IsFullAdmin(player)
    return YeseMarket.CanEditAdminPrices(player) == true
end

local RADIO_NOTICE_COLOR = "<RGB:0.7,0.7,0.7>"
local NOTICE_COLOR_ALIASES = {
    radio = RADIO_NOTICE_COLOR,
    default = RADIO_NOTICE_COLOR,
    gold = "<RGB:1,0.82,0.25>",
}

local function normalizeRadioNoticeColor(color)
    if type(color) == "string" then
        local lower = string.lower(color)
        if NOTICE_COLOR_ALIASES[lower] then
            return NOTICE_COLOR_ALIASES[lower]
        end
        if color:match("^<RGB:[0-9%.]+,[0-9%.]+,[0-9%.]+>$") then
            return color
        end
    end
    return RADIO_NOTICE_COLOR
end

local function radioNoticeChatTabID()
    local chat = ISChat and ISChat.instance or nil
    if not chat then
        return nil
    end
    if type(chat.tabs) == "table" then
        for _, tab in ipairs(chat.tabs) do
            if tab and tab.tabID == 0 then
                return tab.tabID
            end
        end
    end
    if chat.defaultTab and chat.defaultTab.tabID then
        return chat.defaultTab.tabID
    end
    if chat.chatText and chat.chatText.tabID then
        return chat.chatText.tabID
    end
    if type(chat.tabs) == "table" then
        for _, tab in ipairs(chat.tabs) do
            if tab and tab.tabID then
                return tab.tabID
            end
        end
    end
    return nil
end

local function addPrivateRadioLineToISChat(message, color)
    if not ISChat or not ISChat.instance or not ISChat.addLineInChat then
        return false
    end

    local tabID = radioNoticeChatTabID()
    if not tabID then
        return false
    end

    local line = normalizeRadioNoticeColor(color) .. tostring(message or "")
    local msg = {
        getText = function(_)
            return line
        end,
        getTextWithPrefix = function(_)
            return line
        end,
        setText = function(_, value)
            line = tostring(value or "")
        end,
        isServerAlert = function(_)
            return false
        end,
        isShowAuthor = function(_)
            return false
        end,
        getAuthor = function(_)
            return nil
        end,
        setShouldAttractZombies = function(_)
            return false
        end,
        setOverHeadSpeech = function(_)
            return false
        end,
    }
    local ok = pcall(function()
        ISChat.addLineInChat(msg, tabID)
    end)
    return ok == true
end

local function addPrivateRadioLineToConnectionMessage(message, color)
    if not PlayerConnectionMessage or not PlayerConnectionMessage.addLineToChat then
        return false
    end
    local ok = pcall(function()
        PlayerConnectionMessage.addLineToChat(tostring(message or ""), normalizeRadioNoticeColor(color))
    end)
    return ok == true
end

function YeseMarket.ShowRadioNotice(player, message, color)
    if not message or message == "" then
        return false
    end
    if addPrivateRadioLineToISChat(message, color) then
        return true
    end
    return addPrivateRadioLineToConnectionMessage(message, color)
end

function YeseMarket.Say(player, messageKey)
    YeseMarket.ShowRadioNotice(player, YeseMarket.Text(messageKey))
end

YeseMarket.EmoteEntitlements = YeseMarket.EmoteEntitlements or {
    unlocked = {},
    count = 0,
    synced = false,
    version = 0,
}
YeseMarket.MewPendingPurchase = nil

local function clientNowMs()
    if type(getTimestampMs) == "function" then
        local ok, ms = pcall(getTimestampMs)
        if ok and type(ms) == "number" then return math.floor(ms) end
    end
    if type(getTimestamp) == "function" then
        local ok, ts = pcall(getTimestamp)
        if ok and type(ts) == "number" then return math.floor(ts * 1000) end
    end
    return 0
end

function YeseMarket.ResetEmoteEntitlements()
    local state = YeseMarket.EmoteEntitlements
    local hadUnlocked = (tonumber(state.count) or 0) > 0
    state.unlocked = {}
    state.count = 0
    state.synced = false
    YeseMarket.MewPendingPurchase = nil
    if hadUnlocked then
        state.version = (tonumber(state.version) or 0) + 1
    end
    if TooManyEmotes ~= nil and type(TooManyEmotes.ResetEntitlements) == "function" then
        pcall(TooManyEmotes.ResetEntitlements)
    end
end

-- Accepts either a packet table { ok, unlocked, err } or (list, okFlag).
-- Never overwrites confirmed session entitlements when ok == false (P1-02).
-- Returns true only when entitlements or synced state actually changed (P2-01).
function YeseMarket.ApplyEmoteEntitlements(payloadOrList, okFlag)
    local ok = okFlag
    local list = payloadOrList
    if type(payloadOrList) == "table" and (payloadOrList.ok ~= nil or payloadOrList.unlocked ~= nil or payloadOrList.err ~= nil) then
        ok = payloadOrList.ok
        list = payloadOrList.unlocked
    end
    if ok == false then
        return false
    end
    local state = YeseMarket.EmoteEntitlements
    local prevMap = type(state.unlocked) == "table" and state.unlocked or {}
    local prevCount = tonumber(state.count) or 0
    local wasSynced = state.synced == true
    local nextMap = {}
    local cleanList = {}
    if type(list) == "table" then
        for i = 1, #list do
            local id = list[i]
            if type(id) == "string" and id ~= "" and not nextMap[id] then
                nextMap[id] = true
                cleanList[#cleanList + 1] = id
            end
        end
    end
    local nextCount = #cleanList
    local changed = (nextCount ~= prevCount)
    if not changed then
        for i = 1, nextCount do
            if prevMap[cleanList[i]] ~= true then
                changed = true
                break
            end
        end
    end
    state.synced = true
    if changed then
        state.unlocked = nextMap
        state.count = nextCount
        state.version = (tonumber(state.version) or 0) + 1
    end
    if TooManyEmotes ~= nil and type(TooManyEmotes.SetUnlockedEmotes) == "function" then
        pcall(TooManyEmotes.SetUnlockedEmotes, cleanList, true)
    end
    return changed or (not wasSynced)
end

function YeseMarket.ApplyEmoteUnlocked(emoteId)
    if type(emoteId) ~= "string" or emoteId == "" then
        return false
    end
    local state = YeseMarket.EmoteEntitlements
    state.unlocked = type(state.unlocked) == "table" and state.unlocked or {}
    local added = state.unlocked[emoteId] ~= true
    if added then
        state.unlocked[emoteId] = true
        state.count = (tonumber(state.count) or 0) + 1
        state.version = (tonumber(state.version) or 0) + 1
    end
    if TooManyEmotes ~= nil and type(TooManyEmotes.AddUnlockedEmote) == "function" then
        pcall(TooManyEmotes.AddUnlockedEmote, emoteId)
    end
    return added
end

function YeseMarket.StartMewPendingPurchase(pending)
    if type(pending) ~= "table" then
        YeseMarket.MewPendingPurchase = nil
        return
    end
    pending.sentAtMs = tonumber(pending.sentAtMs) or clientNowMs()
    YeseMarket.MewPendingPurchase = pending
end

function YeseMarket.ClearMewPendingPurchase()
    YeseMarket.MewPendingPurchase = nil
end

-- Settled strictly by authoritative result, unlocked entitlement, rotated nonce, or timeout (never by current UI tab/filter).
function YeseMarket.GetMewPendingPurchase(currentNonce)
    local pending = YeseMarket.MewPendingPurchase
    if type(pending) ~= "table" then
        return nil
    end
    local now = clientNowMs()
    if now > 0 and tonumber(pending.sentAtMs) and pending.sentAtMs > 0 and (now - pending.sentAtMs) > 15000 then
        YeseMarket.MewPendingPurchase = nil
        return nil
    end
    if pending.isEmote == true and YeseMarket.IsEmoteUnlocked(pending.id) then
        YeseMarket.MewPendingPurchase = nil
        return nil
    end
    if type(currentNonce) == "string" and currentNonce ~= ""
        and type(pending.token) == "string" and pending.token ~= ""
        and currentNonce ~= pending.token then
        YeseMarket.MewPendingPurchase = nil
        return nil
    end
    return pending
end

-- Client-level MewMarketResult settlement (P1-04): runs even when mew_market.lua is closed.
function YeseMarket.SettleMewMarketResult(player, args)
    args = type(args) == "table" and args or {}
    local pdata = YeseMarket.PlayerData and YeseMarket.PlayerData(player) or nil
    if pdata and type(args.nonce) == "string" and args.nonce ~= "" then
        pdata.mewCheckoutNonce = args.nonce
    end
    local pending = YeseMarket.MewPendingPurchase
    if type(pending) == "table" then
        if not pending.token or not args.token or pending.token == args.token then
            YeseMarket.MewPendingPurchase = nil
        end
    end
    local healed = false
    if type(args.emoteId) == "string" and args.emoteId ~= ""
        and (args.ok == true or args.key == "MewShopEmoteUnlocked" or args.key == "MewShopEmoteAlreadyOwned") then
        healed = YeseMarket.ApplyEmoteUnlocked(args.emoteId) == true
    end
    return healed
end

function YeseMarket.IsEmoteUnlocked(emoteId)
    if type(emoteId) ~= "string" or emoteId == "" then
        return false
    end
    if TooManyEmotes ~= nil and type(TooManyEmotes.IsEmoteUnlocked) == "function" then
        return TooManyEmotes.IsEmoteUnlocked(emoteId) == true
    end
    local state = YeseMarket.EmoteEntitlements
    return type(state) == "table" and type(state.unlocked) == "table" and state.unlocked[emoteId] == true
end
