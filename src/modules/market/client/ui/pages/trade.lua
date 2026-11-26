require "ISUI/ISPanel"
require "MewrenTrading/catalog"
require "MewrenTrading/client_api"
require "MewrenTrading/ui/page_registry"

YeseMarket = YeseMarket or {}

local Page = {}
local hasPinyin, toPinyin = pcall(require, "pinyin")
local TRADE_INVENTORY_SCAN_INTERVAL_MS = 500

local function integer(value, fallback)
    return math.max(0, math.floor(tonumber(value) or tonumber(fallback) or 0))
end

local function signedInteger(value, fallback)
    return math.floor(tonumber(value) or tonumber(fallback) or 0)
end

local function optionalStateNumber(value)
    local number = tonumber(value)
    if number == nil or number ~= number or number == math.huge or number == -math.huge then
        return nil
    end
    return math.max(0, number)
end

local function optionalStateKind(value)
    value = tostring(value or "")
    if value == "remaining" or value == "durability" then return value end
    return nil
end

local function formatStateNumber(value, precision)
    value = optionalStateNumber(value)
    if value == nil then return "" end
    precision = math.max(0, math.min(2, math.floor(tonumber(precision) or 0)))
    if precision == 2 then return string.format("%.2f", value) end
    return tostring(math.floor(value + 0.5))
end

local function positiveInteger(value, fallback, maximum)
    local number = math.max(1, math.floor(tonumber(value) or tonumber(fallback) or 1))
    if maximum ~= nil then
        number = math.min(number, math.max(1, math.floor(tonumber(maximum) or 1)))
    end
    return number
end

local function tradePrice(value)
    local number = tonumber(value)
    if number == nil then return nil end
    number = math.floor(number)
    local maximum = YeseMarket.Config and tonumber(YeseMarket.Config.MAX_TRADE_PRICE) or 9999
    if number < 1 or number > maximum then return nil end
    return number
end

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function trim(value)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

local function nowTimestamp()
    if getTimestamp ~= nil then
        local ok, value = pcall(function() return getTimestamp() end)
        value = tonumber(ok and value or nil)
        if value ~= nil and value > 0 then return math.floor(value) end
    end
    if os ~= nil and os.time ~= nil then
        local ok, value = pcall(function() return os.time() end)
        value = tonumber(ok and value or nil)
        if value ~= nil and value > 0 then return math.floor(value) end
    end
    return 0
end

local MARKET_SEARCH_DEBOUNCE_MS = 300
local MARKET_PAGE_SIZE_DEFAULT = 10
local MARKET_REQUEST_TIMEOUT_MS = 10000

local function nowMs()
    if getTimestampMs ~= nil then
        local ok, value = pcall(function() return getTimestampMs() end)
        value = tonumber(ok and value or nil)
        if value ~= nil and value > 0 then return math.floor(value) end
    end
    return nowTimestamp() * 1000
end

local function scriptItem(fullType)
    if YeseMarket.GetScriptItem ~= nil then
        return YeseMarket.GetScriptItem(tostring(fullType or ""))
    end
    local manager = getScriptManager and getScriptManager() or nil
    if manager == nil then return nil end
    local ok, item = pcall(function() return manager:getItem(tostring(fullType or "")) end)
    return ok and item or nil
end

local function displayName(fullType, fallback)
    if YeseMarket.ItemDisplayName ~= nil then
        return tostring(YeseMarket.ItemDisplayName(fullType, fallback or fullType) or fallback or fullType or "")
    end
    local definition = scriptItem(fullType)
    if definition ~= nil and definition.getDisplayName ~= nil then
        local ok, name = pcall(function() return definition:getDisplayName() end)
        if ok and name ~= nil and tostring(name) ~= "" then return tostring(name) end
    end
    return tostring(fallback or fullType or "")
end

local function inventoryItemName(item)
    if item ~= nil and item.getDisplayName ~= nil then
        local ok, name = pcall(function() return item:getDisplayName() end)
        if ok and name ~= nil and tostring(name) ~= "" then return tostring(name) end
    end
    local fullType = item ~= nil and item.getFullType ~= nil and item:getFullType() or ""
    return displayName(fullType, fullType)
end

local function recordedMediaIndex(item)
    if item == nil then return -1 end
    if item.getRecordedMediaIndexInteger ~= nil then
        local ok, value = pcall(function() return item:getRecordedMediaIndexInteger() end)
        if ok and value ~= nil then return math.floor(tonumber(value) or -1) end
    end
    if item.getRecordedMediaIndex ~= nil then
        local ok, value = pcall(function() return item:getRecordedMediaIndex() end)
        if ok and value ~= nil then return math.floor(tonumber(value) or -1) end
    end
    return -1
end

local function recordedMediaDisplayName(fullType, mediaIndex)
    mediaIndex = signedInteger(mediaIndex, -1)
    if mediaIndex < 0 or getZomboidRadio == nil or RecordedMedia == nil then return nil end
    local definition = scriptItem(fullType)
    if definition == nil or definition.getRecordedMediaCat == nil then return nil end
    local categoryOk, category = pcall(function() return definition:getRecordedMediaCat() end)
    if categoryOk ~= true or category == nil then return nil end
    local listOk, mediaList = pcall(function()
        return getZomboidRadio():getRecordedMedia():getAllMediaForCategory(category)
    end)
    if listOk ~= true or mediaList == nil then return nil end
    for index = 0, mediaList:size() - 1 do
        local mediaData = mediaList:get(index)
        local idOk, mediaId = pcall(function() return mediaData:getIndexForLua() end)
        if idOk == true and signedInteger(mediaId, -2) == mediaIndex then
            local title = nil
            pcall(function()
                if mediaData:hasTitle() then
                    title = mediaData:getTranslatedTitle()
                    if mediaData:hasSubTitle() and mediaData:getSubtitleEN() ~= "Home VHS" then
                        title = tostring(title or "") .. " " .. tostring(mediaData:getTranslatedSubTitle() or "")
                    end
                elseif mediaData:hasSubTitle() then
                    title = mediaData:getTranslatedSubTitle()
                else
                    title = mediaData:getTranslatedItemDisplayName()
                end
            end)
            if title ~= nil and trim(title) ~= "" then return trim(title) end
            return nil
        end
    end
    return nil
end

local function itemUsedDelta(item)
    if item == nil or item.getUsedDelta == nil then return nil end
    local ok, value = pcall(function() return item:getUsedDelta() end)
    value = tonumber(ok and value or nil)
    if value == nil then return nil end
    return math.max(0, math.min(1, value))
end

local function searchKeys(name, fullType, extra)
    local result = {}
    local function addSearchKey(value)
        if value == nil then return end
        value = tostring(value)
        if value == "" then return end
        table.insert(result, value)
    end
    addSearchKey(lower(name))
    addSearchKey(lower(fullType))
    addSearchKey(lower(extra))
    if hasPinyin == true and toPinyin ~= nil and toPinyin ~= false then
        local ok, pinyin = pcall(function() return toPinyin(tostring(name or ""), " ") end)
        if ok and pinyin ~= nil and pinyin ~= false and tostring(pinyin) ~= "" then
            pinyin = lower(pinyin)
            addSearchKey(pinyin)
            local compactPinyin = string.gsub(pinyin, "%s+", "")
            addSearchKey(compactPinyin)
            local initials = ""
            for token in string.gmatch(pinyin, "[^%s]+") do
                initials = initials .. string.sub(token, 1, 1)
            end
            addSearchKey(initials)
        end
    end
    return result
end

local function matchesQuery(row, query)
    query = lower(trim(query))
    if query == "" then return true end
    for _, key in ipairs(row and row.searchKeys or {}) do
        if string.find(tostring(key or ""), query, 1, true) ~= nil then return true end
    end
    return false
end

local function measureText(font, value)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return 0 end
    return manager:MeasureStringX(font, tostring(value or ""))
end

local MARKET_COLUMN_SPECS = {
    { key = "item", weight = 43, minWidth = 105 },
    { key = "amount", weight = 11, minWidth = 42 },
    { key = "price", weight = 15, minWidth = 56 },
    { key = "trader", weight = 15, minWidth = 55 },
    { key = "expiry", weight = 16, minWidth = 58 },
}
local MARKET_CATEGORIES = {
    { "all", "TradeCategoryAll" }, { "firearm", "TradeCategoryFirearm" },
    { "ammo", "TradeCategoryAmmo" }, { "melee", "TradeCategoryMelee" },
    { "equipment", "TradeCategoryEquipment" }, { "growth", "TradeCategoryGrowth" },
    { "material", "TradeCategoryMaterial" }, { "medical", "TradeCategoryMedical" },
    { "food", "TradeCategoryFood" }, { "other", "TradeCategoryOther" },
}

local CANDIDATE_COLUMN_SPECS = {
    { key = "item", weight = 76, minWidth = 152 },
    { key = "amount", weight = 24, minWidth = 48 },
}

local function clearList(list)
    if list == nil then return end
    list:clear()
    list.selected = 0
    list.smoothScrollTargetY = nil
    list.smoothScrollY = nil
    list:setYScroll(0)
end

local function initialiseChild(root, child)
    child:initialise()
    child:instantiate()
    root:addChild(child)
    return child
end

local function drawItemIcon(list, fullType, x, y, size)
    local definition = scriptItem(fullType)
    if definition == nil then return end
    pcall(function() list:drawScriptItemIcon(definition, x, y, 1, size, size) end)
end

local function formatRemaining(seconds, text)
    seconds = tonumber(seconds) or 0
    if seconds <= 0 then return text("TradeTimeExpired") end
    if seconds < 60 then
        return string.format(text("TradeTimeSeconds"), seconds)
    end
    if seconds >= 3600 then
        local hours = math.floor(seconds / 3600)
        return string.format(text("TradeTimeHours"), hours)
    end
    local minutes = math.max(1, math.ceil(seconds / 60))
    return string.format(text("TradeTimeMinutes"), minutes)
end

local function tradeState()
    return type(YeseMarket.ClientTrades) == "table" and YeseMarket.ClientTrades or {}
end

local function clientServerNow()
    local state = tradeState()
    local offset = tonumber(state.serverTimeOffset)
    if offset ~= nil then return nowTimestamp() + offset end
    return integer(state.serverNow, nowTimestamp())
end

local function inventoryStamp(items)
    items = type(items) == "table" and items or {}
    local size = #items
    if size <= 0 then return "0" end
    local first = items[1]
    local last = items[size]
    local firstId = first ~= nil and first.getID ~= nil and tostring(first:getID() or "") or ""
    local lastId = last ~= nil and last.getID ~= nil and tostring(last:getID() or "") or ""
    local scanWorn = YeseMarket.Config and YeseMarket.Config.TRADE_SCAN_WORN_CONTAINERS == true
    return tostring(scanWorn) .. ":" .. tostring(size) .. ":" .. firstId .. ":" .. lastId
end

local function canListInventoryItem(player, item)
    if item == nil or item.getFullType == nil then return false end
    local constants = YeseMarket.Config or {}
    local fullType = tostring(item:getFullType() or "")
    if fullType == "" or fullType == tostring(constants.MONEY_TYPE or "") or fullType == tostring(constants.TICKET_TYPE or "") then
        return false
    end
    if YeseMarket.IsEquippedItem ~= nil and YeseMarket.IsEquippedItem(player, item) == true then return false end
    if YeseMarket.IsRotten ~= nil and YeseMarket.IsRotten(item) == true then return false end
    if YeseMarket.IsNonEmptyItemContainer ~= nil and YeseMarket.IsNonEmptyItemContainer(item) == true then return false end
    return true
end

local function buildSaleCandidates(player, items)
    local grouped = {}
    for _, item in ipairs(items or {}) do
        if canListInventoryItem(player, item) then
            local fullType = tostring(item:getFullType() or "")
            local name = inventoryItemName(item)
            local mediaIndex = recordedMediaIndex(item)
            local usedDelta = itemUsedDelta(item)
            local key = fullType .. "|" .. name .. "|" .. tostring(mediaIndex) .. "|" .. tostring(usedDelta or "")
            local row = grouped[key]
            if row == nil then
                row = {
                    item = item,
                    itemId = integer(item:getID()),
                    fullType = fullType,
                    name = name,
                    count = 0,
                    recordedMediaIndex = mediaIndex,
                    usedDelta = usedDelta,
                    searchKeys = searchKeys(name, fullType),
                }
                grouped[key] = row
            end
            row.count = row.count + 1
        end
    end
    local rows = {}
    for _, row in pairs(grouped) do table.insert(rows, row) end
    table.sort(rows, function(a, b) return lower(a.name) < lower(b.name) end)
    return rows
end

local function buildBuyCandidates()
    local rows = {}
    local source = YeseMarket.BuildBuyOrderCandidateRows and YeseMarket.BuildBuyOrderCandidateRows() or {}
    for _, candidate in ipairs(source) do
        local fullType = tostring(candidate.item or candidate.id or "")
        if fullType ~= "" then
            local definition = candidate.scriptItem or scriptItem(fullType)
            local scriptName = ""
            if definition ~= nil and definition.getDisplayName ~= nil then
                local ok, name = pcall(function() return definition:getDisplayName() end)
                if ok and name ~= nil then scriptName = tostring(name) end
            end
            local name = displayName(fullType, scriptName ~= "" and scriptName or fullType)
            table.insert(rows, {
                fullType = fullType,
                name = name,
                count = nil,
                searchKeys = searchKeys(name, fullType, scriptName),
            })
        end
    end
    table.sort(rows, function(a, b) return lower(a.name) < lower(b.name) end)
    return rows
end

local function tradeRowName(context, fullType, mediaIndex)
    local resolvedName = recordedMediaDisplayName(fullType, mediaIndex) or displayName(fullType, fullType)
    if scriptItem(fullType) == nil then
        return context.text("TradeItemUnavailable")
    end
    return resolvedName
end

local function listingStateText(context, ref)
    local stateKind = optionalStateKind(ref and ref.itemStateKind)
    local stateCurrent = optionalStateNumber(ref and ref.itemStateCurrent)
    local stateMaximum = optionalStateNumber(ref and ref.itemStateMaximum)
    local statePrecision = math.max(0, math.min(2, integer(ref and ref.itemStatePrecision)))
    if stateKind == "remaining" and stateCurrent ~= nil and stateMaximum ~= nil then
        return context.text(
            "TradeStateRemaining",
            formatStateNumber(stateCurrent, statePrecision),
            formatStateNumber(stateMaximum, statePrecision)
        )
    end
    if stateKind == "durability" and stateCurrent ~= nil and stateMaximum ~= nil and stateMaximum > 0 then
        local durability = math.max(0, math.min(100, math.floor((stateCurrent * 100 / stateMaximum) + 0.5)))
        return context.text("TradeStateDurability", durability)
    end
    return ""
end

local function rowFromListing(context, ref)
    local fullType = tostring(ref and ref.item or "")
    local name = tradeRowName(context, fullType, ref and ref.recordedMediaIndex)
    return {
        kind = "listing",
        ref = ref,
        fullType = fullType,
        name = name,
        amount = integer(ref and ref.amount),
        price = integer(ref and ref.price),
        stateText = listingStateText(context, ref),
        trader = tostring(ref and ref.seller or ""),
        expiresAt = integer(ref and ref.expiresAt),
        isMine = ref and ref.isMine == true,
        canBuy = ref and ref.canBuy ~= false,
    }
end

local function rowFromBuyOrder(context, ref)
    local fullType = tostring(ref and ref.item or "")
    local name = tradeRowName(context, fullType, nil)
    return {
        kind = "buyOrder",
        ref = ref,
        fullType = fullType,
        name = name,
        amount = integer(ref and (ref.remaining or ref.amount)),
        price = integer(ref and ref.price),
        trader = tostring(ref and ref.buyer or ""),
        expiresAt = integer(ref and ref.expiresAt),
        isMine = ref and ref.isMine == true,
    }
end

local function rowFromDelayed(context, ref)
    local fullType = tostring(ref and ref.item or "")
    local name = tradeRowName(context, fullType, nil)
    local amount = integer(ref and ref.amount)
    local paid = integer(ref and ref.paid)
    local unitPrice = amount > 0 and math.floor(paid / amount) or paid
    local buyer = tostring(ref and ref.buyer or "")
    local seller = tostring(ref and ref.seller or "")
    local trader = buyer
    if seller ~= "" then
        if trader ~= "" then
            trader = trader .. " / " .. seller
        else
            trader = seller
        end
    end
    local availableAt = integer(ref and ref.availableAt)
    return {
        kind = "delayed",
        ref = ref,
        fullType = fullType,
        name = name,
        amount = amount,
        price = unitPrice,
        trader = trader,
        expiresAt = availableAt,
        isMine = false,
    }
end

function Page.Create(context)
    local root = ISPanel:new(0, 0, 1, 1)
    root.context = context
    root.background = false
    root.border = false
    root.active = false
    root.mode = "sell"
    root.marketFilter = "listing"
    root.marketCategory = "all"
    root.marketSort = "newest"
    root.marketPage = 1
    root.marketPageSize = MARKET_PAGE_SIZE_DEFAULT
    root.marketTotal = 0
    root.marketTotalPages = 1
    root.marketSearchDirty = false
    root.marketSearchDirtyAt = 0
    root.marketRows = {}
    root.pagePending = nil
    root.pageError = false
    root.selectedMarketRow = nil
    root.selectedCandidate = nil
    root.saleCandidates = {}
    root.buyCandidates = nil
    root.saleInventoryStamp = nil
    root.saleInventoryItems = nil
    root.saleInventoryNextScanAt = 0
    root.lastSecond = -1
    root.pendingActionKey = nil
    root.pendingActionAt = 0
    root.composerModal = nil
    root.restockConfirmModal = nil
    root.interceptConfirmModal = nil
    local function text(key, ...)
        return context.text(key, ...)
    end

    function root:buildControls()
        if self.controlsBuilt == true then return end
        self.controlsBuilt = true

        local function marketSearchChanged(target)
            target.marketSearchDirty = true
            target.marketSearchDirtyAt = nowMs()
            target.selectedMarketRow = nil
            target:updateDetailState(true)
            target:updatePager()
        end
        self.marketSearch = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "", {}))
        self.marketSearch:setClearButton(true)
        self.marketSearch:setTooltip(text("TradeMarketSearchHint"))
        local searchRender = self.marketSearch.render
        function self.marketSearch:render()
            if searchRender then searchRender(self) end
            if self:getText() == "" and not self:isFocused() then
                local size = math.min(18,math.max(8,self.height-8))
                local font = UIFont.Small
                local hint = context.primitives.FitText(text("TradeMarketSearchHint"),font,
                    math.max(0,self.width-40)/context.theme.TextZoom(font,size))
                context.theme.Write(self,hint,8,(self.height-size)/2,font,context.theme.Colors.TextMuted,size)
            end
        end
        self.marketSearch.target = self
        self.marketSearch.onTextChangeFunction = marketSearchChanged

        local function button(title, callback, variant)
            return initialiseChild(self, context.primitives.CreateButton(0,0,1,1,title,self,callback,variant or "muted"))
        end
        self.marketButtons = {}
        local markets = { {"listing", "TradeMarketListings", "tradeSell"}, {"buyOrder", "TradeMarketBuyOrders", "tradeBuy"} }
        if YeseMarket.IsFullAdmin and YeseMarket.IsFullAdmin(context.player) == true then
            self.delayedMarketButton = button(text("TradeFilterDelayed"),function(target)
                if target.marketFilter~="delayed" then
                    target.marketFilter="delayed"
                    target.marketPage=1
                    target:requestTradePage()
                end
            end)
        end
        for _, spec in ipairs(markets) do
            local b = button(text(spec[2]), function(target, clicked)
                if target.marketFilter ~= clicked.marketKind then
                    target.marketFilter = clicked.marketKind
                    target.marketPage = 1
                    target:requestTradePage()
                end
            end, spec[3])
            b.marketKind = spec[1]
            self.marketButtons[#self.marketButtons+1] = b
        end
        self.categoryButtons = {}
        for _, spec in ipairs(MARKET_CATEGORIES) do
            local b = button(text(spec[2]), function(target, clicked)
                if target.marketCategory ~= clicked.category then
                    target.marketCategory = clicked.category
                    target.marketPage = 1
                    target:requestTradePage()
                end
            end)
            b.category = spec[1]
            self.categoryButtons[#self.categoryButtons+1] = b
        end
        self.sortButtons = {}
        for _, spec in ipairs({ {"amount", "TradeFieldAmount"}, {"price", "TradeFieldPrice"}, {"expiry", "TradeFieldExpires"} }) do
            local b = button(text(spec[2]), function(target, clicked)
                local field = clicked.sortField
                target.marketSort = target.marketSort == field.."Asc" and field.."Desc" or field.."Asc"
                target.marketPage = 1
                target:requestTradePage()
            end)
            b.sortField = spec[1]; b.labelKey = spec[2]
            self.sortButtons[#self.sortButtons+1] = b
        end
        self.pageRetryButton = button(text("TradePageRetry"), function(target) target:requestTradePage() end)
        self.pageRetryButton:setVisible(false)
        self.marketList = initialiseChild(self, context.primitives.CreateList(0,0,1,1))
        if self.marketList.vscroll ~= nil then self.marketList.vscroll:detachFromParent(); self.marketList.vscroll = nil end
        self.marketList.onMouseWheel = function() return false end
        self.marketList.target = self
        self.marketList.onmousedown = function(target,row) target:onMarketRowClicked(row) end
        self.marketList.doDrawItem = function(list,y,entry,alt) return self:drawMarketRow(list,y,entry,alt) end
        self.previousPage = button("<", function(target) target:goToPage(target.marketPage-1) end)
        self.nextPage = button(">", function(target) target:goToPage(target.marketPage+1) end)
        self.pageButtons = {}
        for i=1,7 do
            self.pageButtons[i] = button("", function(target,clicked) target:goToPage(clicked.pageNumber) end)
        end

        self.publishSell = button(text("TradeCreateListing"), function(target) target:openComposer("sell") end, "tradeSell")
        self.publishBuy = button(text("TradeBuyOrderDialogTitle"), function(target) target:openComposer("buy") end, "tradeBuy")
        self.detailAmount = initialiseChild(self, context.primitives.CreateTextEntry(0,0,1,"1",{}))
        self.detailAmount:setOnlyNumbers(true)
        self.detailAmount.target = self
        self.detailAmount.onTextChangeFunction = function(target) target:updateDetailState(false) end
        self.detailMinus = button("-", function(target) target:adjustDetailAmount(-1) end)
        self.detailPlus = button("+", function(target) target:adjustDetailAmount(1) end)
        self.detailMaximum = button(text("TradeMaximum"), function(target)
            if target.selectedMarketRow then
                target.detailAmount:setText(tostring(target.selectedMarketRow.amount))
                target:updateDetailState(false)
            end
        end)
        self.detailConfirm = button(text("TradeConfirmBuy"), function(target) target:confirmDetail() end, "tradeSell")
        self:updateMarketControls()
        self:updateDetailState(true)
    end

    function root:updateMarketControls()
        for _, b in ipairs(self.marketButtons) do
            b.ymTradeActive = self.marketFilter == b.marketKind
        end
        if self.delayedMarketButton then
            self.delayedMarketButton.variant=self.marketFilter=="delayed" and "action" or "muted"
            self.delayedMarketButton.ymTradeActive=self.marketFilter=="delayed"
        end
        for _, b in ipairs(self.categoryButtons) do
            b.variant = self.marketCategory == b.category and "action" or "muted"
            b.ymTradeActive=self.marketCategory==b.category
        end
        for _, b in ipairs(self.sortButtons) do
            local suffix = self.marketSort == b.sortField.."Asc" and " ↑" or
                (self.marketSort == b.sortField.."Desc" and " ↓" or "")
            b:setTitle(text(b.labelKey)..suffix)
            b.variant = suffix ~= "" and "action" or "muted"
        end
        self:updatePager()
    end

    function root:updatePager()
        local page, pages = self.marketPage, self.marketTotalPages
        local ready = self.pagePending == nil and not self.marketSearchDirty and not self.pageError
        self.previousPage:setEnable(ready and page>1)
        self.nextPage:setEnable(ready and page<pages)
        local values = {}
        if pages<=7 then
            for i=1,pages do values[#values+1]=i end
        elseif page<=4 then
            values={1,2,3,4,5,"...",pages}
        elseif page>=pages-3 then
            values={1,"...",pages-4,pages-3,pages-2,pages-1,pages}
        else
            values={1,"...",page-1,page,page+1,"...",pages}
        end
        for i,b in ipairs(self.pageButtons) do
            local v=values[i]
            b.pageNumber=type(v)=="number" and v or nil
            b:setVisible(v~=nil)
            if v~=nil then
                b:setTitle(tostring(v))
                b.variant=v==page and "action" or "muted"
                b.ymTradeActive=v==page
                b:setEnable(ready and b.pageNumber~=nil)
            end
        end
        self.pageRetryButton:setVisible(self.pageError==true)
    end

    function root:goToPage(page)
        if page==nil or self.pagePending or self.marketSearchDirty or self.pageError then return end
        page=math.max(1,math.min(self.marketTotalPages,integer(page,1)))
        if page==self.marketPage then return end
        self.marketPage=page
        self:requestTradePage()
    end

    function root:detailReadAmount()
        local row=self.selectedMarketRow
        local v=tonumber(self.detailAmount:getText())
        if row==nil or v==nil or v~=math.floor(v) or v<1 or v>row.amount then return nil end
        return v
    end

    function root:updateDetailState(reset)
        local row=self.selectedMarketRow
        if reset then self.detailAmount:setText("1") end
        local valid = row~=nil and not self.marketSearchDirty and not self.pagePending
            and not self.pageError and not self:isRowExpired(row)
            and (row.kind~="listing" or row.isMine or row.canBuy)
        local amountMode = row~=nil and row.kind~="delayed" and not row.isMine
        local amount=self:detailReadAmount()
        local pending = row~=nil and self.pendingActionKey==tostring(row.kind)..":"..tostring(row.ref.id)
            and nowTimestamp()-integer(self.pendingActionAt)<2
        self.detailAmount:setVisible(amountMode)
        self.detailMinus:setVisible(amountMode)
        self.detailPlus:setVisible(amountMode)
        self.detailMaximum:setVisible(amountMode)
        self.detailAmount:setEditable(valid and not pending)
        self.detailMinus:setEnable(valid and not pending and amount~=nil and amount>1)
        self.detailPlus:setEnable(valid and not pending and (amount==nil or amount<row.amount))
        self.detailMaximum:setEnable(valid and not pending)
        self.detailConfirm:setVisible(row~=nil)
        self.detailConfirm:setEnable(valid and not pending and (not amountMode or amount~=nil))
        if row then
            self.detailConfirm.variant=row.kind=="buyOrder" and "tradeBuy" or "tradeSell"
            local key=row.kind=="listing" and "TradeConfirmBuy" or "TradeConfirmSell"
            self.detailConfirm:setTitle((row.isMine or row.kind=="delayed" or not valid) and self:rowActionLabel(row) or text(key))
        end
    end

    function root:adjustDetailAmount(delta)
        local row=self.selectedMarketRow
        if row==nil then return end
        self.detailAmount:setText(tostring(math.max(1,math.min(row.amount,(self:detailReadAmount() or 1)+delta))))
        self:updateDetailState(false)
    end

    function root:confirmDetail()
        local row=self.selectedMarketRow
        if row==nil or self.marketSearchDirty or self.pagePending or self.pageError then return end
        if row.kind=="delayed" then self:openInterceptConfirm(row); return end
        local amount=self:detailReadAmount()
        if not row.isMine and amount==nil then return end
        self:performMarketAction(row,amount)
        self:updateDetailState(false)
    end

    function root:closeComposer()
        local modal=self.composerModal
        if modal then
            self:closeRestockConfirm()
            self.composerModal=nil
            self.context.modalLayer.Close(modal)
        end
        self.selectedCandidate=nil
        self.saleInventoryStamp=nil
        self.saleInventoryItems=nil
        self.saleCandidates={}
        self.composerSearch=nil
        self.candidateList=nil
        self.composerAmount=nil
        self.composerPrice=nil
        self.submitButton=nil
    end

    function root:openComposer(mode)
        if self.submitPending then return end
        self:closeComposer()
        self.mode=mode=="buy" and "buy" or "sell"
        local core=getCore and getCore() or nil
        local sw=core and tonumber(core:getScreenWidth()) or 1100
        local sh=core and tonumber(core:getScreenHeight()) or 720
        local w=math.max(300,math.min(760,sw-40))
        local h=math.max(340,math.min(560,sh-40))
        local m=context.theme.Metrics
        local modal=context.primitives.CreateModal(math.floor((sw-w)/2),math.floor((sh-h)/2),w,h,
            {title=text(self.mode=="sell" and "TradeCreateListing" or "TradeBuyOrderDialogTitle")})
        modal:initialise();modal:instantiate()
        self.composerModal=modal
        local owner=self
        function modal:close() owner:closeComposer() end
        local x,y=16,m.ModalHeaderHeight+12
        local rightX=math.floor(w*0.57)
        local leftW=rightX-x-12
        local rightW=w-rightX-16
        local controlH=m.ControlHeight
        self.composerSearch=initialiseChild(modal,context.primitives.CreateTextEntry(x,y+m.SmallFontHeight+6,leftW,"",{}))
        self.composerSearch:setClearButton(true)
        self.composerSearch.target=self
        self.composerSearch.onTextChangeFunction=function(target) target:rebuildCandidateList() end
        local listY=y+m.SmallFontHeight+controlH+14
        self.candidateList=initialiseChild(modal,context.primitives.CreateList(x,listY,leftW,h-listY-18))
        self.candidateList.itemheight=m.RowHeight
        self.candidateList.target=self
        self.candidateList.onmousedown=function(target,row) target:onCandidateSelected(row) end
        self.candidateList.doDrawItem=function(list,ry,entry,alt) return owner:drawCandidateRow(list,ry,entry,alt) end
        self.candidateColumns=context.primitives.ResolveTableColumns(leftW,CANDIDATE_COLUMN_SPECS,{
            leftInset=8,rightInset=(m.ScrollBarWidth or 0)+8,cellPadding=4})
        self.composerAmount=initialiseChild(modal,context.primitives.CreateTextEntry(rightX,y+76,rightW,"1",{}))
        self.composerAmount:setHeight(controlH);self.composerAmount:setOnlyNumbers(true)
        self.composerPrice=initialiseChild(modal,context.primitives.CreateTextEntry(rightX,y+76+controlH+m.SmallFontHeight+12,rightW,"",{}))
        self.composerPrice:setHeight(controlH);self.composerPrice:setOnlyNumbers(true)
        self.submitButton=initialiseChild(modal,context.primitives.CreateButton(rightX,h-controlH*2-26,rightW,controlH,
            text(self.mode=="sell" and "TradeCreateListing" or "TradeBuyOrderSubmit"),self,
            function(target) target:submitComposer() end,self.mode=="sell" and "tradeSell" or "tradeBuy"))
        initialiseChild(modal,context.primitives.CreateButton(rightX,h-controlH-16,rightW,controlH,text("Action_Cancel"),self,
            function(target) target:closeComposer() end,"muted"))
        self.composerSearch:setHeight(controlH)
        self.composerSearch:setTooltip(text(self.mode=="sell" and "TradeInventoryTitle" or "TradeBuyOrderSearchHint"))
        local originalRender=modal.render
        function modal:render()
            if originalRender then originalRender(self) end
            if owner.composerModal==self then owner:renderComposer(self,x,y,rightX,rightW) end
        end
        self:rebuildCandidateList()
        self.context.modalLayer.Open(modal,self)
    end

    function root:renderComposer(host,x,y,rx,rw)
        local c=context.theme.Colors
        local function label(value,px,py,color,font)
            local colorValue=color or c.TextMuted
            host:drawText(context.primitives.FitText(value,font or UIFont.Small,math.max(1,host.width-px-16)),
                px,py,colorValue.r,colorValue.g,colorValue.b,1,font or UIFont.Small)
        end
        label(text(self.mode=="sell" and "TradeInventoryTitle" or "TradeBuyOrderSearchHint"),x,y)
        local candidate=self.selectedCandidate
        label(candidate and candidate.name or text(self.mode=="sell" and "TradeSelectSaleItem" or "TradeSelectBuyItem"),rx,y,c.Text,UIFont.Medium)
        if candidate and candidate.count then label("x"..tostring(candidate.count),rx,y+32) end
        label(text("TradeFieldAmount"),rx,self.composerAmount:getY()-context.theme.Metrics.SmallFontHeight-4)
        label(text("TradeFieldPrice"),rx,self.composerPrice:getY()-context.theme.Metrics.SmallFontHeight-4)
        if not candidate then return end
        local price=tradePrice(self.composerPrice:getText())
        local maxAmount=self.mode=="sell" and candidate.count or (YeseMarket.Config and YeseMarket.Config.MAX_BUY_ORDER_AMOUNT or 100)
        local amount=positiveInteger(self.composerAmount:getText(),1,maxAmount)
        local py=self.composerPrice:getBottom()+10
        if price then
            label(text("TradeTotal"),rx,py)
            context.primitives.DrawCurrencyValue(host,price*amount,rx+rw,py,{align="right",color=c.Currency,font=UIFont.Small,iconSize=16})
            py=py+context.theme.Metrics.SmallFontHeight+6
            local feeLabel,feeValue=text("ListFeePending"),nil
            if self.mode=="sell" then
                local playerData=YeseMarket.PlayerData and YeseMarket.PlayerData(context.player) or {}
                local rate=tonumber(playerData and playerData.tradeFeeRate)
                if rate~=nil then
                    feeLabel=string.format(text("ListFeeDetail"),"")
                    feeValue=math.max(1,math.floor(price*amount*rate+0.999))
                end
            else
                feeLabel=string.format(text("TradeBuyOrderPrepayDetail"),"")
                feeValue=price*amount
            end
            label(feeLabel,rx,py,c.Currency)
            if feeValue~=nil then context.primitives.DrawCurrencyValue(host,feeValue,rx+rw,py,
                {align="right",color=c.Currency,font=UIFont.Small,iconSize=16}) end
        end
    end

    function root:serverNow()
        return clientServerNow()
    end

    function root:refreshSaleInventorySnapshot(force)
        local now = nowMs()
        if force ~= true and self.saleInventoryItems ~= nil and now < self.saleInventoryNextScanAt then
            return false
        end
        self.saleInventoryNextScanAt = now + TRADE_INVENTORY_SCAN_INTERVAL_MS
        local items = YeseMarket.FindTradeInventoryItems and YeseMarket.FindTradeInventoryItems(self.context.player) or {}
        local stamp = inventoryStamp(items)
        if force == true or self.saleInventoryStamp ~= stamp then
            self.saleInventoryStamp = stamp
            self.saleInventoryItems = items
            self.saleCandidates = buildSaleCandidates(self.context.player, items)
            return true
        end
        self.saleInventoryItems = items
        return false
    end

    function root:loadSaleCandidates(force)
        return self:refreshSaleInventorySnapshot(force)
    end

    function root:loadBuyCandidates()
        if self.buyCandidates == nil then self.buyCandidates = buildBuyCandidates() end
    end

    function root:rebuildCandidateList()
        if self.composerModal==nil or self.candidateList==nil or self.submitButton==nil then return end
        self.selectedCandidate = nil
        clearList(self.candidateList)
        local query = trim(self.composerSearch and self.composerSearch:getText() or "")
        local source = nil
        if self.mode == "sell" then
            self:loadSaleCandidates(false)
            source = self.saleCandidates
        else
            if query == "" then
                self:updateComposerState()
                return
            end
            self:loadBuyCandidates()
            source = self.buyCandidates
        end
        for _, row in ipairs(source or {}) do
            if matchesQuery(row, query) then self.candidateList:addItem(row.name, row) end
        end
        self.candidateList.selected = 0
        self:updateComposerState()
    end

    function root:onCandidateSelected(row)
        self.selectedCandidate = row
        self:updateComposerState()
    end

    function root:updateComposerState()
        if self.composerModal==nil then return end
        local candidate = self.selectedCandidate
        local valid = candidate ~= nil
        if valid and self.mode == "sell" then valid = integer(candidate.itemId) > 0 and integer(candidate.count) > 0 end
        if valid and self.mode == "buy" then valid = tostring(candidate.fullType or "") ~= "" end
        self.composerAmount:setEditable(valid)
        self.composerPrice:setEditable(valid)
        self.submitButton:setEnable(valid)
    end

    function root:drawCandidateRow(list, y, entry, alt)
        local colors = self.context.theme.Colors
        local row = entry.item
        if list.selected == entry.index then
            self.context.theme.DrawRoundedSurface(list, 2, y + 2, math.max(0, list.width - 4), entry.height - 4, {
                fill = colors.Selection, border = colors.Action, radius = 6,
            })
        else
            list:drawRect(8, y + entry.height - 1, math.max(0, list.width - 16), 1, 0.28, colors.BorderSoft.r, colors.BorderSoft.g, colors.BorderSoft.b)
        end
        local columns = self.candidateColumns
        local itemColumn = columns and columns.byKey and columns.byKey.item or nil
        local amountColumn = columns and columns.byKey and columns.byKey.amount or nil
        if itemColumn == nil or amountColumn == nil then return y + entry.height end
        local primitives = self.context.primitives
        local fontHeight = getTextManager():getFontHeight(UIFont.Small)
        local textY = primitives.TableContentY(y, entry.height, fontHeight)
        local iconSize = 30
        local iconGap = 8
        local itemAvailable = math.max(0, itemColumn.contentRight - itemColumn.contentLeft)
        local itemText = primitives.FitText(row.name, UIFont.Small, math.max(0, itemAvailable - iconSize - iconGap))
        primitives.SetRowTooltip(entry, row.name, itemText)
        local itemWidth = iconSize + iconGap + measureText(UIFont.Small, itemText)
        local itemX = primitives.TableContentX(itemColumn, itemWidth, "left")
        drawItemIcon(list, row.fullType, itemX, primitives.TableContentY(y, entry.height, iconSize), iconSize)
        list:drawText(itemText, itemX + iconSize + iconGap, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
        local countText = row.count ~= nil and ("x" .. tostring(integer(row.count))) or ""
        if countText ~= "" then
            countText = primitives.FitText(countText, UIFont.Small, math.max(0, amountColumn.contentRight - amountColumn.contentLeft))
            local countX = primitives.TableContentX(amountColumn, measureText(UIFont.Small, countText), "center")
            list:drawText(countText, countX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
        return y + entry.height
    end

    function root:marketQuery()
        return string.sub(lower(trim(self.marketSearch and self.marketSearch:getText() or "")),1,64)
    end

    function root:pageMatches(state,args)
        return state.pageReady==true and tostring(state.filter or "all")==args.filter
            and tostring(state.category or "all")==args.category
            and tostring(state.sort or "oldest")==args.sort
            and lower(tostring(state.query or ""))==args.query
            and integer(state.pageSize)==args.pageSize
            and integer(state.page,1)==math.min(args.page,math.max(1,integer(state.totalPages,1)))
    end

    function root:pageArgs()
        return {page=self.marketPage,pageSize=self.marketPageSize,filter=self.marketFilter,
            category=self.marketCategory,sort=self.marketSort,query=self:marketQuery()}
    end

    function root:sendPage(args)
        self.pageLastSentAt=nowMs()
        self.pageInFlight={args=args,at=nowMs()}
        local sent=self.context.actions.Send("RequestTradePage",args)
        if not sent then
            self.pageInFlight=nil; self.pagePending=nil; self.pageError=true; self:updatePager()
        end
        return sent
    end

    function root:requestTradePage()
        self.marketSearchDirty=false
        self.pageError=false
        self.pagePending=self.marketPage
        self.pageLastState=tradeState()
        self.marketRows={}
        self.selectedMarketRow=nil
        clearList(self.marketList)
        self:updateDetailState(true)
        self:updateMarketControls()
        local args=self:pageArgs()
        local last=math.max(tonumber(self.pageLastSentAt) or 0,tonumber(YeseMarket.UITradeLastRequestAt) or 0)
        if self.pageInFlight or nowMs()-last<225 then
            self.pageQueued={args=args,readyAt=last+225}
            return true
        end
        self.pageQueued=nil
        return self:sendPage(args)
    end

    function root:rebuildMarketList()
        local state=tradeState()
        if state==self.pageLastState or state.pageReady~=true then return end
        self.pageLastState=state
        if self.pageInFlight and self:pageMatches(state,self.pageInFlight.args) then self.pageInFlight=nil end
        if self.pageQueued or self.marketSearchDirty then return end
        if not self:pageMatches(state,self:pageArgs()) then return end
        self.marketPage=math.max(1,integer(state.page,1))
        self.marketTotal=integer(state.total)
        self.marketTotalPages=math.max(1,integer(state.totalPages,1))
        self.pagePending=nil
        self.pageError=false
        local old=self.selectedMarketRow
        local oldKey=old and tostring(old.kind)..":"..tostring(old.ref.id) or nil
        local amount=self:detailReadAmount()
        self.selectedMarketRow=nil
        self.marketRows={}
        clearList(self.marketList)
        for _,entry in ipairs(type(state.pageRows)=="table" and state.pageRows or {}) do
            local row=nil
            if entry.row then
                if entry.kind=="listing" then row=rowFromListing(self.context,entry.row)
                elseif entry.kind=="buyOrder" then row=rowFromBuyOrder(self.context,entry.row)
                elseif entry.kind=="delayed" then row=rowFromDelayed(self.context,entry.row) end
            end
            if row and not self:isRowExpired(row) then
                self.marketRows[#self.marketRows+1]=row
                self.marketList:addItem(row.name,row)
                if oldKey==tostring(row.kind)..":"..tostring(row.ref.id) then
                    self.selectedMarketRow=row
                    self.marketList.selected=#self.marketRows
                    if amount then self.detailAmount:setText(tostring(math.min(amount,row.amount))) end
                end
            end
        end
        self.marketList:setScrollHeight(self.marketList.height)
        self.marketList:setYScroll(0)
        self:updateDetailState(self.selectedMarketRow==nil)
        self:updateMarketControls()
    end

    function root:rowActionLabel(row)
        if row == nil then return "" end
        if self:isRowExpired(row) then return text("TradeTimeExpired") end
        if row.kind == "delayed" then return text("TradeActionIntercept") end
        if row.isMine == true then return text("TradeDirectCancel") end
        if row.kind == "listing" and row.canBuy ~= true then return text("TradeItemUnavailable") end
        if row.kind == "listing" then return text("TradeActionBuy") end
        return text("TradeActionSell")
    end

    function root:isRowExpired(row)
        if row == nil then return false end
        return integer(row.expiresAt) - self:serverNow() <= 0
    end

    function root:drawMarketRow(list, y, entry, alt)
        local colors = self.context.theme.Colors
        local row = entry.item
        local selected = list.selected == entry.index
        local kindColor = row.kind=="buyOrder" and colors.TradeBuy or colors.TradeSell
        if selected then
            self.context.theme.DrawRoundedSurface(list, 2, y + 2, math.max(0, list.width - 4), entry.height - 4, {
                fill = colors.Selection, border = colors.Action, radius = 6,
            })
        else
            local stripe = (entry.index or 1)%2==0 and colors.RowLight or colors.RowDark
            list:drawRect(4,y+2,math.max(0,list.width-8),entry.height-4,1,stripe.r,stripe.g,stripe.b)
            list:drawRect(10, y + entry.height - 1, math.max(0, list.width - 20), 1, 0.25, colors.BorderSoft.r, colors.BorderSoft.g, colors.BorderSoft.b)
        end
        list:drawRect(4,y+2,3,math.max(0,entry.height-4),.9,kindColor.r,kindColor.g,kindColor.b)
        local columns = self.marketColumns
        if columns == nil or columns.valid ~= true then return y + entry.height end
        local primitives = self.context.primitives
        local itemColumn = columns.byKey.item
        local amountColumn = columns.byKey.amount
        local priceColumn = columns.byKey.price
        local traderColumn = columns.byKey.trader
        local expiryColumn = columns.byKey.expiry
        local fontHeight = getTextManager():getFontHeight(UIFont.Small)
        local textY = primitives.TableContentY(y, entry.height, fontHeight)
        local iconSize = 32
        local iconGap = 8
        local itemAvailable = math.max(0, itemColumn.contentRight - itemColumn.contentLeft)
        local itemTextAvailable = math.max(0, itemAvailable - iconSize - iconGap)
        local fullStateText = tostring(row.stateText or "")
        local stateText = ""
        local stateGap = 0
        if fullStateText ~= "" then
            stateText = primitives.FitText(fullStateText, UIFont.Small, math.floor(itemTextAvailable * 0.48))
            if stateText ~= "" then stateGap = 8 end
        end
        local stateWidth = measureText(UIFont.Small, stateText)
        local itemText = primitives.FitText(row.name, UIFont.Small, math.max(0, itemTextAvailable - stateGap - stateWidth))
        local fullItemText = tostring(row.name or "") .. (fullStateText ~= "" and ("  " .. fullStateText) or "")
        local fittedItemText = itemText .. (stateText ~= "" and ("  " .. stateText) or "")
        primitives.SetRowTooltip(entry, fullItemText, fittedItemText)
        local itemWidth = iconSize + iconGap + measureText(UIFont.Small, itemText) + stateGap + stateWidth
        local itemX = primitives.TableContentX(itemColumn, itemWidth, "left")
        drawItemIcon(list, row.fullType, itemX, primitives.TableContentY(y, entry.height, iconSize), iconSize)
        local itemTextX = itemX + iconSize + iconGap
        list:drawText(itemText, itemTextX, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
        if stateText ~= "" then
            list:drawText(stateText, itemTextX + measureText(UIFont.Small, itemText) + stateGap, textY,
                colors.Action.r, colors.Action.g, colors.Action.b, 1, UIFont.Small)
        end

        local amountText = primitives.FitText(tostring(row.amount), UIFont.Small, math.max(0, amountColumn.contentRight - amountColumn.contentLeft))
        local amountX = primitives.TableContentX(amountColumn, measureText(UIFont.Small, amountText), "center")
        list:drawText(amountText, amountX, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)

        local priceAvailable = math.max(0, priceColumn.contentRight - priceColumn.contentLeft)
        local priceText = primitives.FitText(tostring(row.price), UIFont.Small, math.max(0, priceAvailable - 20))
        local priceWidth = 20 + measureText(UIFont.Small, priceText)
        local priceX = primitives.TableContentX(priceColumn, priceWidth, "center")
        primitives.DrawCurrencyValue(list, priceText, priceX, textY, {
            align = "left",
            color = colors.Currency,
            font = UIFont.Small,
            iconSize = 16,
        })

        local traderText = primitives.FitText(row.trader, UIFont.Small, math.max(0, traderColumn.contentRight - traderColumn.contentLeft))
        local traderX = primitives.TableContentX(traderColumn, measureText(UIFont.Small, traderText), "center")
        list:drawText(traderText, traderX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)

        local remainingText = primitives.FitText(formatRemaining(row.expiresAt - self:serverNow(), text), UIFont.Small, math.max(0, expiryColumn.contentRight - expiryColumn.contentLeft))
        local remainingX = primitives.TableContentX(expiryColumn, measureText(UIFont.Small, remainingText), "center")
        list:drawText(remainingText, remainingX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)

        return y + entry.height
    end

    function root:onMarketRowClicked(row)
        if row == nil or self.pagePending or self.marketSearchDirty then return end
        self.selectedMarketRow = row
        self:updateDetailState(true)
    end

    function root:closeInterceptConfirm()
        if self.interceptConfirmModal ~= nil then
            self.context.modalLayer.Close(self.interceptConfirmModal)
            self.interceptConfirmModal = nil
        end
    end

    function root:openInterceptConfirm(row)
        if row == nil or row.kind ~= "delayed" or row.ref == nil or self:isRowExpired(row) then return end
        self:closeInterceptConfirm()
        local core = getCore and getCore() or nil
        local screenW = core and tonumber(core:getScreenWidth()) or 1100
        local screenH = core and tonumber(core:getScreenHeight()) or 720
        local width = math.min(460, math.max(320, screenW - 40))
        local metrics = self.context.theme.Metrics
        local height = math.min(screenH - 40, metrics.ModalHeaderHeight + metrics.SmallFontHeight * 4 + metrics.ControlHeight + 56)
        local modal = self.context.primitives.CreateModal(
            math.floor((screenW - width) / 2),
            math.floor((screenH - height) / 2),
            width,
            height,
            { title = text("TradeInterceptConfirmTitle") }
        )
        modal.context = self.context
        modal.ownerPage = self
        modal.row = row
        modal.message = text(
            "TradeInterceptConfirmBody",
            row.name,
            integer(row.amount),
            integer(row.ref and row.ref.paid),
            tostring(row.ref and row.ref.buyer or ""),
            tostring(row.ref and row.ref.seller or "")
        )
        modal:initialise()
        modal:instantiate()
        local buttonWidth = math.max(1, math.floor((width - 72) / 2))
        local buttonY = height - metrics.ControlHeight - 18
        local function confirm(target)
            target:closeInterceptConfirm()
            target:performMarketAction(row, nil)
        end
        local function cancel(target) target:closeInterceptConfirm() end
        modal.confirmButton = initialiseChild(modal, self.context.primitives.CreateButton(24, buttonY, buttonWidth, metrics.ControlHeight, text("TradeActionIntercept"), self, confirm, "danger"))
        modal.cancelButton = initialiseChild(modal, self.context.primitives.CreateButton(48 + buttonWidth, buttonY, buttonWidth, metrics.ControlHeight, text("Action_Cancel"), self, cancel, "muted"))
        local originalRender = modal.render
        modal.render = function(target)
            originalRender(target)
            local colors = target.context.theme.Colors
            local lineY = metrics.ModalHeaderHeight + 8
            local lineHeight = getTextManager():getFontHeight(UIFont.Small) + 4
            for line in string.gmatch(tostring(target.message or ""), "[^\r\n]+") do
                target:drawText(target.context.primitives.FitText(line, UIFont.Small, target.width - 48), 24, lineY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
                lineY = lineY + lineHeight
            end
        end
        self.interceptConfirmModal = modal
        self.context.modalLayer.Open(modal, self)
    end

    function root:performMarketAction(row, requestedAmount)
        if row == nil or row.ref == nil then return end
        if self:isRowExpired(row) then return end
        if row.kind == "listing" and row.isMine ~= true and row.canBuy ~= true then return end
        local actionKey = tostring(row.kind or "") .. ":" .. tostring(row.ref.id or "")
        local actionNow = nowTimestamp()
        if self.pendingActionKey == actionKey and actionNow - integer(self.pendingActionAt) < 2 then return end
        self.pendingActionKey = actionKey
        self.pendingActionAt = actionNow
        if row.kind == "delayed" then
            return self.context.actions.Send("AdminInterceptDelayedTrade", { id = row.ref.id })
        end
        if row.isMine == true then
            if row.kind == "listing" then
                return self.context.actions.Send("CancelTrade", { id = row.ref.id })
            else
                return self.context.actions.Send("CancelBuyOrder", { id = row.ref.id })
            end
        end
        local amount = positiveInteger(requestedAmount, 1, row.amount)
        if row.kind == "listing" then
            return self.context.actions.Send("BuyTrade", { id = row.ref.id, amount = amount })
        else
            return self.context.actions.Send("FulfillBuyOrder", { id = row.ref.id, amount = amount })
        end
    end

    function root:findExistingListing(candidate)
        if candidate == nil then return nil end
        local state = tradeState()
        local listings = type(state.mineListings) == "table" and state.mineListings or nil
        if listings == nil or #listings == 0 then
            listings = type(state.list) == "table" and state.list or {}
        end
        for _, listing in ipairs(listings) do
            if listing ~= nil and listing.isMine == true
                    and tostring(listing.item or "") == tostring(candidate.fullType or "")
                    and signedInteger(listing.recordedMediaIndex, -1) == signedInteger(candidate.recordedMediaIndex, -1)
                    and integer(listing.amount) > 0 then
                return listing
            end
        end
        return nil
    end

    function root:sendSale(confirmRestock)
        if self.submitPending == true then return end
        local candidate = self.selectedCandidate
        if candidate == nil or integer(candidate.itemId) <= 0 then return end
        local amount = positiveInteger(self.composerAmount:getText(), 1, candidate.count)
        local price = tradePrice(self.composerPrice:getText())
        if price == nil then return end
        local payload = { itemId = candidate.itemId, amount = amount, price = price }
        if confirmRestock == true then payload.confirmRestock = true end
        local sent = self.context.actions.Send("ListItem", payload)
        self.submitPending = sent == true
        self.submitPendingAt = nowMs()
        if sent then self:closeComposer() end
    end

    function root:closeRestockConfirm()
        if self.restockConfirmModal ~= nil then
            self.context.modalLayer.Close(self.restockConfirmModal)
            self.restockConfirmModal = nil
        end
    end

    function root:confirmRestock(existing)
        local candidate = self.selectedCandidate
        local price = tradePrice(self.composerPrice:getText())
        if price == nil or integer(existing and existing.price) ~= price then
            if YeseMarket.Say ~= nil then YeseMarket.Say(self.context.player, "TradePriceChangeRequiresRelist") end
            return
        end
        local message = string.format(text("TradeRestockConfirmBody"), candidate.name, integer(existing.price), price)
        self:closeRestockConfirm()
        local core = getCore and getCore() or nil
        local screenW = core and tonumber(core:getScreenWidth()) or 1100
        local screenH = core and tonumber(core:getScreenHeight()) or 720
        local width = math.min(430, math.max(320, screenW - 40))
        local metrics = self.context.theme.Metrics
        local height = math.min(screenH - 40, metrics.ModalHeaderHeight + metrics.SmallFontHeight * 3 + metrics.ControlHeight + 48)
        local modal = self.context.primitives.CreateModal(
            math.floor((screenW - width) / 2),
            math.floor((screenH - height) / 2),
            width,
            height,
            { title = text("TradeRestockConfirmYes") }
        )
        modal.context = self.context
        modal.ownerPage = self
        modal.message = message
        modal:initialise()
        modal:instantiate()
        local buttonWidth = math.max(1, math.floor((width - 72) / 2))
        local buttonY = height - metrics.ControlHeight - 18
        local function confirm(target)
            target:closeRestockConfirm()
            target:sendSale(true)
        end
        local function cancel(target) target:closeRestockConfirm() end
        modal.confirmButton = initialiseChild(modal, self.context.primitives.CreateButton(24, buttonY, buttonWidth, metrics.ControlHeight, text("TradeRestockConfirmYes"), self, confirm, "action"))
        modal.cancelButton = initialiseChild(modal, self.context.primitives.CreateButton(48 + buttonWidth, buttonY, buttonWidth, metrics.ControlHeight, text("TradeRestockConfirmCancel"), self, cancel, "muted"))
        local originalRender = modal.render
        modal.render = function(target)
            originalRender(target)
            local colors = target.context.theme.Colors
            local lineY = metrics.ModalHeaderHeight + 8
            local lineHeight = getTextManager():getFontHeight(UIFont.Small) + 4
            for line in string.gmatch(tostring(target.message or ""), "[^\r\n]+") do
                target:drawText(target.context.primitives.FitText(line, UIFont.Small, target.width - 48), 24, lineY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
                lineY = lineY + lineHeight
            end
        end
        self.restockConfirmModal = modal
        self.context.modalLayer.Open(modal, self)
    end

    function root:submitComposer()
        if self.submitPending == true then return end
        local candidate = self.selectedCandidate
        if candidate == nil then return end
        local price = tradePrice(self.composerPrice:getText())
        if price == nil then return end
        if self.mode == "sell" then
            local existing = self:findExistingListing(candidate)
            if existing ~= nil then
                self:confirmRestock(existing)
            else
                self:sendSale(false)
            end
            return
        end
        local fullType = tostring(candidate.fullType or "")
        if fullType == "" then return end
        local maximum = YeseMarket.Config and YeseMarket.Config.MAX_BUY_ORDER_AMOUNT or 100
        local amount = positiveInteger(self.composerAmount:getText(), 1, maximum)
        local sent = self.context.actions.Send("CreateBuyOrder", { item = fullType, amount = amount, price = price })
        self.submitPending = sent == true
        self.submitPendingAt = nowMs()
        if sent then self:closeComposer() end
    end

    function root:refresh(domains)
        domains=domains or {full=true}
        if domains.full~=true and domains.trades~=true and domains.player~=true then return end
        self:buildControls()
        if domains.full then
            self.pendingActionKey=nil;self.pendingActionAt=0
            self.submitPending=false
            self:requestTradePage()
        elseif domains.trades then
            self.pendingActionKey=nil;self.pendingActionAt=0
            self.submitPending=false
            self:rebuildMarketList()
        end
        if domains.player then
            self.submitPending=false
            if self.composerModal and self.mode=="sell" then
                self.saleInventoryStamp=nil
                self:loadSaleCandidates(true)
                self:rebuildCandidateList()
            end
        end
    end

    function root:activate(params)
        self.active = true
        self:setVisible(true)
        self:buildControls()
        self.selectedMarketRow = nil
        self.selectedCandidate = nil
        self.marketPage = 1
        self:refresh({ full = true })
    end

    function root:deactivate()
        self.active = false
        self.pagePending = nil
        self.pageQueued = nil
        self.pageInFlight = nil
        self.submitPending = false
        self:closeComposer()
        self:closeRestockConfirm()
        self:closeInterceptConfirm()
        self.selectedMarketRow = nil
        self.selectedCandidate = nil
        self:setVisible(false)
    end

    function root:destroy()
        self:deactivate()
        for index = #self.children, 1, -1 do
            local child = self.children[index]
            if child ~= nil then self:removeChild(child) end
        end
        self.marketRows = {}
        self.saleCandidates = {}
        self.buyCandidates = nil
    end

    function root:relayout(rect)
        if rect==nil then return end
        self:setX(rect.x);self:setY(rect.y);self:setWidth(rect.w);self:setHeight(rect.h)
        self:buildControls()
        local m=context.theme.Metrics
        local pad,gap,ch=8,10,m.ControlHeight
        local w=math.max(1,self.width-pad*2)
        local railW=math.max(100,math.floor(w*0.16))
        local rightW=math.max(190,math.floor(w*0.28))
        local middleW=math.max(1,w-railW-rightW-gap*2)
        local mx=pad+railW+gap
        local rx=mx+middleW+gap
        local topY=pad
        local tableY=topY+ch+gap
        local footerY=self.height-pad-ch
        local listY=tableY+m.TableHeaderHeight+4
        local bottom=footerY-gap
        local rowH=math.max(m.RowHeight,math.floor(m.RowHeight*1.10+0.5))
        local listH=math.max(rowH,bottom-listY)
        local configuredMax=math.max(1,integer((YeseMarket.Config and YeseMarket.Config.TRADE_PAGE_SIZE_MAX)
            or (YeseMarket.Const and YeseMarket.Const.TRADE_PAGE_SIZE_MAX),50))
        local pageSize=math.max(1,math.min(20,configuredMax,math.floor(listH/rowH)))
        local function place(b,x,y,width,height)
            b:setX(x);b:setY(y);b:setWidth(math.max(1,width));b:setHeight(math.max(1,height))
        end
        local searchW=railW+math.min(80,math.floor(middleW*0.12))
        place(self.marketSearch,pad,topY,searchW,ch)
        local n=#self.marketButtons
        local tabsX=pad+searchW+gap
        local tabsW=mx+middleW-tabsX
        local bw=math.floor((tabsW-(n-1)*gap)/n)
        for i,b in ipairs(self.marketButtons) do place(b,tabsX+(i-1)*(bw+gap),topY,bw,ch) end
        local count=#self.categoryButtons+(self.delayedMarketButton and 1 or 0)
        local catH=math.max(1,math.min(ch+8,math.floor((bottom-tableY-8)/count)-2))
        for i,b in ipairs(self.categoryButtons) do place(b,pad+4,tableY+4+(i-1)*(catH+2),railW-8,catH) end
        if self.delayedMarketButton then
            place(self.delayedMarketButton,pad+4,tableY+4+#self.categoryButtons*(catH+2),railW-8,catH)
        end
        self.railRect={x=pad,y=tableY,w=railW,h=math.max(1,bottom-tableY)}
        self.marketHeaderX=mx;self.marketHeaderY=tableY;self.marketHeaderW=middleW;self.marketHeaderH=m.TableHeaderHeight
        self.marketColumns=context.primitives.ResolveTableColumns(middleW,MARKET_COLUMN_SPECS,{leftInset=8,rightInset=8,cellPadding=4})
        if self.marketColumns.valid then
            for _,b in ipairs(self.sortButtons) do
                local col=self.marketColumns.byKey[b.sortField]
                place(b,mx+col.left,tableY,col.right-col.left,m.TableHeaderHeight)
                b:setVisible(true)
            end
        else
            for _,b in ipairs(self.sortButtons) do b:setVisible(false) end
        end
        self.marketList.itemheight=rowH
        place(self.marketList,mx,listY,middleW,pageSize*rowH)
        self.marketList:setScrollHeight(self.marketList.height)
        place(self.pageRetryButton,mx+math.max(0,math.floor((middleW-180)/2)),listY+rowH,math.min(180,middleW),ch)
        local step=math.max(20,math.min(ch,math.floor((middleW-100)/9)-2))
        local start=mx+math.max(0,middleW-(step+2)*9)
        place(self.previousPage,start,footerY,step,ch)
        for i,b in ipairs(self.pageButtons) do place(b,start+i*(step+2),footerY,step,ch) end
        place(self.nextPage,start+8*(step+2),footerY,step,ch)
        self.pageCountX=mx;self.pageCountY=footerY+math.floor((ch-m.SmallFontHeight)/2)
        self.pageCountW=math.max(1,start-mx-4)
        self.detailRect={x=rx,y=topY,w=rightW,h=math.max(1,bottom-topY)}
        local innerX=rx+12
        local innerW=rightW-24
        local confirmY=bottom-ch-12
        local amountY=confirmY-ch-12
        local small=math.min(ch,math.floor(innerW/6))
        local maxW=math.max(40,math.floor(innerW*0.24))
        place(self.detailMinus,innerX,amountY,small,ch)
        place(self.detailAmount,innerX+small+4,amountY,math.max(1,innerW-small*2-maxW-12),ch)
        place(self.detailPlus,self.detailAmount:getRight()+4,amountY,small,ch)
        place(self.detailMaximum,self.detailPlus:getRight()+4,amountY,maxW,ch)
        place(self.detailConfirm,innerX,confirmY,innerW,ch)
        local pubW=math.floor((rightW-gap)/2)
        place(self.publishSell,rx,footerY,pubW,ch)
        place(self.publishBuy,rx+pubW+gap,footerY,rightW-pubW-gap,ch)
        self.detailAmountY=amountY
        self:updateMarketControls()
        self:updateDetailState(false)
        if self.marketPageSize~=pageSize then
            self.marketPageSize=pageSize
            if self.active then self.marketPage=1;self:requestTradePage() end
        end
    end

    function root:prerender()
        local c=context.theme.Colors
        self:drawRect(0,0,self.width,self.height,c.Shell.a,c.Shell.r,c.Shell.g,c.Shell.b)
        for _,r in ipairs({self.railRect,self.detailRect}) do
            if r then context.theme.DrawRoundedSurface(self,r.x,r.y,r.w,r.h,{fill=c.Panel,border=c.BorderSoft,radius=context.theme.Metrics.Radius}) end
        end
        if self.marketHeaderY then
            context.theme.DrawRoundedSurface(self,self.marketHeaderX,self.marketHeaderY,self.marketHeaderW,self.marketHeaderH,
                {fill=c.PanelRaised,border=c.BorderSoft,radius=0})
        end
    end

    function root:renderDetail()
        local r=self.detailRect
        if not r then return end
        local c=context.theme.Colors
        local p=context.primitives
        local m=context.theme.Metrics
        local x=r.x+12
        local w=r.w-24
        local row=self.selectedMarketRow
        local function label(s,py,color,font)
            color=color or c.TextMuted;font=font or UIFont.Small
            self:drawText(p.FitText(s,font,w),x,py,color.r,color.g,color.b,1,font)
        end
        if not row then
            label(text("TradeDetailEmpty"),r.y+16)
            return
        end
        local y=r.y+12
        label(row.name,y,c.Text,UIFont.Medium)
        y=y+m.MediumFontHeight+8
        local iconH=math.min(72,math.max(24,math.floor(r.h*0.16)))
        context.theme.DrawRoundedSurface(self,x,y,w,iconH+8,{fill=c.Black,border=c.BorderSoft,radius=0})
        local definition=scriptItem(row.fullType)
        if definition then
            local ok,texture=pcall(function() return definition:getNormalTexture() end)
            if ok and texture then
                local tw,th=texture:getWidth(),texture:getHeight()
                if tw>0 and th>0 then
                    local scale=math.min(iconH/tw,iconH/th)
                    local iw,ih=math.floor(tw*scale),math.floor(th*scale)
                    self:drawTextureScaled(texture,x+math.floor((w-iw)/2),y+4+math.floor((iconH-ih)/2),iw,ih,1,1,1,1)
                end
            end
        end
        y=y+iconH+16
        if row.stateText and row.stateText~="" then
            label(row.stateText,y,c.Action)
            y=y+m.SmallFontHeight+5
            local ref=row.ref
            local current=optionalStateNumber(ref.itemStateCurrent)
            local maximum=optionalStateNumber(ref.itemStateMaximum)
            if ref.itemStateKind=="durability" and current and maximum and maximum>0 then
                self:drawRect(x,y,w,4,1,c.Black.r,c.Black.g,c.Black.b)
                self:drawRect(x,y,w*math.max(0,math.min(1,current/maximum)),4,1,c.Success.r,c.Success.g,c.Success.b)
                y=y+10
            end
        end
        local lh=m.SmallFontHeight+6
        local function field(k,v,currency)
            if y+lh>self.detailAmountY-4 then return end
            label(text(k),y)
            if currency then p.DrawCurrencyValue(self,v,x+w,y,{align="right",color=c.Currency,font=UIFont.Small,iconSize=16})
            else
                local value=p.FitText(tostring(v),UIFont.Small,math.floor(w*0.52))
                self:drawText(value,x+w-measureText(UIFont.Small,value),y,c.Text.r,c.Text.g,c.Text.b,1,UIFont.Small)
            end
            y=y+lh
        end
        field(row.kind=="buyOrder" and "TradeBuyer" or "TradeSeller",row.trader)
        field("TradeFieldAmount",row.amount)
        field("TradeFieldPrice",row.price,true)
        if not row.isMine and row.kind~="delayed" then field("TradeTotal",row.price*(self:detailReadAmount() or 0),true) end
        field("TradeFieldExpires",formatRemaining(row.expiresAt-self:serverNow(),text))
    end

    function root:render()
        local c=context.theme.Colors
        local p=context.primitives
        if self.marketColumns and self.marketColumns.valid then
            local y=p.TableContentY(self.marketHeaderY,self.marketHeaderH,context.theme.Metrics.SmallFontHeight)
            for _,spec in ipairs({{"item","TradeFieldItem","left"},{"trader","TradeFieldTrader","center"}}) do
                local col=self.marketColumns.byKey[spec[1]]
                local v=p.FitText(text(spec[2]),UIFont.Small,math.max(0,col.contentRight-col.contentLeft))
                local x=self.marketHeaderX+p.TableContentX(col,measureText(UIFont.Small,v),spec[3])
                self:drawText(v,x,y,c.TextMuted.r,c.TextMuted.g,c.TextMuted.b,1,UIFont.Small)
            end
        end
        if self.marketList and #self.marketList.items==0 then
            local msg=self.pagePending and text("TradePageLoading") or (not self.pageError and text("TradeMarketEmptyTitle") or "")
            self:drawText(p.FitText(msg,UIFont.Small,math.max(0,self.marketList.width-20)),
                self.marketList.x+10,self.marketList.y+10,c.TextMuted.r,c.TextMuted.g,c.TextMuted.b,1,UIFont.Small)
        end
        if self.pageCountX then
            local v=p.FitText(text("TradePageCount",self.marketTotal),UIFont.Small,self.pageCountW)
            self:drawText(v,self.pageCountX,self.pageCountY,c.TextMuted.r,c.TextMuted.g,c.TextMuted.b,1,UIFont.Small)
        end
        self:renderDetail()
    end

    function root:update()
        if not self.active then return end
        if self.submitPending and nowMs()-integer(self.submitPendingAt)>=5000 then self.submitPending=false end
        if self.marketSearchDirty and nowMs()-integer(self.marketSearchDirtyAt)>=MARKET_SEARCH_DEBOUNCE_MS then
            self.marketPage=1;self:requestTradePage()
        end
        if self.pageInFlight and nowMs()-self.pageInFlight.at>=MARKET_REQUEST_TIMEOUT_MS then
            self.pageInFlight=nil
            if not self.pageQueued then self.pagePending=nil;self.pageError=true;self:updatePager() end
        end
        if self.pageQueued and not self.pageInFlight and nowMs()>=self.pageQueued.readyAt then
            local queued=self.pageQueued
            self.pageQueued=nil
            self:sendPage(queued.args)
        end
        if self.composerModal and self.mode=="sell" and self:loadSaleCandidates(false) then self:rebuildCandidateList() end
        local second=nowTimestamp()
        if self.lastSecond~=second then
            self.lastSecond=second
            self:updateDetailState(false)
        end
    end

    root:buildControls()
    root:setVisible(false)
    return root
end

YeseMarket.UIPageRegistry.Register("trade", Page.Create)
return Page
