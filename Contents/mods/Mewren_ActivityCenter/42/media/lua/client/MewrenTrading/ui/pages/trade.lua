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
local MARKET_PAGE_SIZE_DEFAULT = 20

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
    { key = "item", weight = 34, minWidth = 180 },
    { key = "amount", weight = 8, minWidth = 40 },
    { key = "price", weight = 12, minWidth = 60 },
    { key = "trader", weight = 13, minWidth = 70 },
    { key = "type", weight = 11, minWidth = 55 },
    { key = "expiry", weight = 11, minWidth = 60 },
    { key = "action", weight = 11, minWidth = 60 },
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
        return context.text("TradeItemUnavailable"), resolvedName
    end
    return resolvedName, resolvedName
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
    local name, resolvedName = tradeRowName(context, fullType, ref and ref.recordedMediaIndex)
    return {
        kind = "listing",
        ref = ref,
        fullType = fullType,
        name = name,
        sortName = resolvedName,
        amount = integer(ref and ref.amount),
        price = integer(ref and ref.price),
        stateText = listingStateText(context, ref),
        trader = tostring(ref and ref.seller or ""),
        listedAt = integer(ref and ref.listedAt),
        expiresAt = integer(ref and ref.expiresAt),
        isMine = ref and ref.isMine == true,
        canBuy = ref and ref.canBuy ~= false,
        searchKeys = searchKeys(resolvedName, fullType, ref and ref.seller),
    }
end

local function rowFromBuyOrder(context, ref)
    local fullType = tostring(ref and ref.item or "")
    local name, resolvedName = tradeRowName(context, fullType, nil)
    return {
        kind = "buyOrder",
        ref = ref,
        fullType = fullType,
        name = name,
        sortName = resolvedName,
        amount = integer(ref and (ref.remaining or ref.amount)),
        price = integer(ref and ref.price),
        trader = tostring(ref and ref.buyer or ""),
        listedAt = integer(ref and ref.listedAt),
        expiresAt = integer(ref and ref.expiresAt),
        isMine = ref and ref.isMine == true,
        searchKeys = searchKeys(resolvedName, fullType, ref and ref.buyer),
    }
end

local function rowFromDelayed(context, ref)
    local fullType = tostring(ref and ref.item or "")
    local name, resolvedName = tradeRowName(context, fullType, nil)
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
        sortName = resolvedName,
        amount = amount,
        price = unitPrice,
        trader = trader,
        listedAt = availableAt,
        expiresAt = availableAt,
        isMine = false,
        searchKeys = searchKeys(resolvedName, fullType, trader),
    }
end

function Page.Create(context)
    local root = ISPanel:new(0, 0, 1, 1)
    root.context = context
    root.background = false
    root.border = false
    root.active = false
    root.mode = "sell"
    root.marketFilter = "all"
    root.marketSort = "oldest"
    root.marketPage = 1
    root.marketPageSize = MARKET_PAGE_SIZE_DEFAULT
    root.marketTotal = 0
    root.marketTotalPages = 1
    root.marketSearchDirty = false
    root.marketSearchDirtyAt = 0
    root.marketRows = {}
    root.flowPages = {}
    root.flowLoaded = 0
    root.flowPending = nil
    root.flowError = false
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
    root.marketActionModal = nil
    root.restockConfirmModal = nil
    root.interceptConfirmModal = nil
    local function text(key, ...)
        return context.text(key, ...)
    end

    function root:buildControls()
        if self.controlsBuilt == true then return end
        self.controlsBuilt = true

        local function marketFilterChanged(target)
            target.marketFilter = tostring(target.marketFilterCombo:getOptionData(target.marketFilterCombo.selected) or "all")
            target.marketPage = 1
            target:requestTradePage()
        end
        local function marketSearchChanged(target)
            target.marketSearchDirty = true
            target.marketSearchDirtyAt = nowMs()
        end
        local function marketSortChanged(target)
            target.marketSort = tostring(target.marketSortCombo:getOptionData(target.marketSortCombo.selected) or "oldest")
            target.marketPage = 1
            target:requestTradePage()
        end
        local function composerSearchChanged(target) target:rebuildCandidateList() end
        local function setSell(target) target:setComposerMode("sell") end
        local function setBuy(target) target:setComposerMode("buy") end
        local function submit(target) target:submitComposer() end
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

        self.marketFilterCombo = initialiseChild(self, context.primitives.CreateComboBox(0, 0, 1, self, marketFilterChanged, {}))
        self.marketFilterCombo:addOptionWithData(text("TradeFilterAll"), "all")
        self.marketFilterCombo:addOptionWithData(text("TradeFilterListings"), "listing")
        self.marketFilterCombo:addOptionWithData(text("TradeFilterBuyOrders"), "buyOrder")
        if YeseMarket.IsFullAdmin ~= nil and YeseMarket.IsFullAdmin(self.context.player) == true then
            self.marketFilterCombo:addOptionWithData(text("TradeFilterDelayed"), "delayed")
        end

        self.marketSortCombo = initialiseChild(self, context.primitives.CreateComboBox(0, 0, 1, self, marketSortChanged, {}))
        self.marketSortCombo:addOptionWithData(text("TradeSortOldest"), "oldest")
        self.marketSortCombo:addOptionWithData(text("TradeSortNewest"), "newest")
        self.marketSortCombo:addOptionWithData(text("TradeSortPriceAsc"), "priceAsc")
        self.marketSortCombo:addOptionWithData(text("TradeSortPriceDesc"), "priceDesc")

        self.flowRetryButton = initialiseChild(self, context.primitives.CreateButton(0,0,1,1,text("Trade_FlowRetry"),self,
            function(target) target:requestTradePage(target.flowLoaded>0) end,"muted"))
        self.flowRetryButton:setVisible(false)

        self.marketList = initialiseChild(self, context.primitives.CreateList(0, 0, 1, 1))
        if self.marketList.vscroll==nil then context.primitives.AttachVerticalScroll(self.marketList,{}) end
        self.marketList.itemheight = math.floor(context.theme.Metrics.RowHeight*1.1+.5)
        self.marketList.target = self
        self.marketList.onmousedown = function(target, row) target:onMarketRowClicked(row) end
        self.marketList.doDrawItem = function(list, y, entry, alt) return self:drawMarketRow(list, y, entry, alt) end
        local inheritedMarketMouseDown = self.marketList.onMouseDown
        self.marketList.onMouseDown = function(list, x, y)
            local actionColumn = self.marketColumns and self.marketColumns.byKey and self.marketColumns.byKey.action or nil
            list.ymActionClick = actionColumn ~= nil and x >= actionColumn.left and x <= actionColumn.right
            inheritedMarketMouseDown(list, x, y)
            list.ymActionClick = false
        end

        self.sellModeButton = initialiseChild(self, context.primitives.CreateButton(0, 0, 1, 1, text("TradeCreateListing"), self, setSell, "action"))
        self.buyModeButton = initialiseChild(self, context.primitives.CreateButton(0, 0, 1, 1, text("TradeBuyOrderDialogTitle"), self, setBuy, "muted"))

        self.composerSearch = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "", {}))
        self.composerSearch:setClearButton(true)
        self.composerSearch.target = self
        self.composerSearch.onTextChangeFunction = composerSearchChanged

        self.candidateList = initialiseChild(self, context.primitives.CreateList(0, 0, 1, 1))
        self.candidateList.itemheight = context.theme.Metrics.RowHeight
        self.candidateList.target = self
        self.candidateList.onmousedown = function(target, row) target:onCandidateSelected(row) end
        self.candidateList.doDrawItem = function(list, y, entry, alt) return self:drawCandidateRow(list, y, entry, alt) end

        self.composerAmount = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "1", {}))
        self.composerAmount:setOnlyNumbers(true)
        self.composerPrice = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "", {}))
        self.composerPrice:setOnlyNumbers(true)
        self.submitButton = initialiseChild(self, context.primitives.CreateButton(0, 0, 1, 1, text("TradeCreateListing"), self, submit, "action"))
        self.submitButton:setEnable(false)
    end

    function root:serverNow()
        return clientServerNow()
    end

    function root:setComposerMode(mode)
        if mode ~= "buy" then mode = "sell" end
        self.mode = mode
        self.selectedCandidate = nil
        self.candidateList.selected = 0
        self.composerSearch:setText("")
        self.composerAmount:setText("1")
        self.composerPrice:setText("")
        self.sellModeButton.variant = "tradeSell"
        self.buyModeButton.variant = "tradeBuy"
        self.sellModeButton.ymTradeActive = mode == "sell"
        self.buyModeButton.ymTradeActive = mode == "buy"
        self.submitButton.variant = mode == "sell" and "tradeSell" or "tradeBuy"
        self.submitButton:setTitle(text(mode == "sell" and "TradeCreateListing" or "TradeBuyOrderSubmit"))
        self.composerSearch:setTooltip(text(mode == "sell" and "TradeInventoryTitle" or "TradeBuyOrderSearchHint"))
        self:rebuildCandidateList()
        self:updateComposerState()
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
        self.selectedCandidate = nil
        clearList(self.candidateList)
        local query = trim(self.composerSearch and self.composerSearch:getText() or "")
        local source = nil
        if self.mode == "sell" then
            self:loadSaleCandidates(false)
            source = self.saleCandidates
        else
            self:loadBuyCandidates()
            if query == "" then
                self:updateComposerState()
                return
            end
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

    function root:flowQuery()
        return string.sub(lower(trim(self.marketSearch and self.marketSearch:getText() or "")),1,64)
    end

    function root:acceptFlowState()
        local state = tradeState()
        if state.pageReady~=true or state==self.flowLastState then return end
        self.flowLastState = state
        local flight=self.flowInFlight
        if flight then
            local args=flight.args
            local page=math.max(1,integer(state.page,1))
            if tostring(state.filter or "all")==args.filter and tostring(state.sort or "oldest")==args.sort
                    and lower(tostring(state.query or ""))==args.query
                    and (page==args.page or integer(state.totalPages,1)<args.page) then
                self.flowInFlight=nil
            end
        end
        if self.flowQueued then return end
        if tostring(state.filter or "all")~=self.marketFilter
                or tostring(state.sort or "oldest")~=self.marketSort
                or lower(tostring(state.query or ""))~=self:flowQuery() then return end
        local page = math.max(1,integer(state.page,1))
        if not self.flowPending then
            -- An unsolicited live update can change offsets in all loaded batches.
            self.flowReload = true
            return
        end
        if self.flowPending>1 and (integer(state.total)~=self.marketTotal
                or integer(state.totalPages,1)<self.flowPending) then
            self.flowPending=nil;self.flowReload=true;return
        end
        if page~=self.flowPending then return end
        self.marketTotal = integer(state.total)
        self.marketTotalPages = math.max(1,integer(state.totalPages,1))
        self.marketPageSize = math.max(1,integer(state.pageSize,MARKET_PAGE_SIZE_DEFAULT))
        self.flowPages[page] = type(state.pageRows)=="table" and state.pageRows or {}
        self.flowLoaded = page
        self.marketPage = page
        self.flowPending = nil
        self.flowError = false
    end

    function root:marketSourceRows()
        self:acceptFlowState()
        local state = tradeState()
        local rows,seen = {},{}
        if state.paged==true or state.pageReady==true then
            for page=1,self.flowLoaded do
                for _,entry in ipairs(self.flowPages[page] or {}) do
                    local kind,ref = tostring(entry.kind or ""),entry.row
                    local key = kind..":"..tostring(ref and ref.id or "")
                    if ref and not seen[key] then
                        local row
                        if kind=="listing" then row=rowFromListing(self.context,ref)
                        elseif kind=="buyOrder" then row=rowFromBuyOrder(self.context,ref)
                        elseif kind=="delayed" then row=rowFromDelayed(self.context,ref) end
                        if row then rows[#rows+1]=row;seen[key]=true end
                    end
                end
            end
            return rows,true
        end
        for _,ref in ipairs(type(state.list)=="table" and state.list or {}) do rows[#rows+1]=rowFromListing(self.context,ref) end
        for _,ref in ipairs(type(state.buyOrders)=="table" and state.buyOrders or {}) do rows[#rows+1]=rowFromBuyOrder(self.context,ref) end
        for _,ref in ipairs(type(state.delayedTrades)=="table" and state.delayedTrades or {}) do rows[#rows+1]=rowFromDelayed(self.context,ref) end
        return rows,false
    end

    function root:publicationTime(row)
        local listedAt = integer(row and row.listedAt)
        if listedAt > 0 then return listedAt end
        return integer(row and row.expiresAt)
    end

    function root:sortMarketRows(rows)
        local mode = tostring(self.marketSort or "oldest")
        if YeseMarket.SortRowsByTextKey == nil then
            return rows
        end
        YeseMarket.SortRowsByTextKey(rows, function(row)
            local timeValue = self:publicationTime(row)
            local priceValue = integer(row and row.price)
            local nameKey = lower(row and (row.sortName or row.name))
            local kindKey = tostring(row and row.kind or "")
            local idKey = tostring(row and row.ref and row.ref.id or "")
            local timeKey = string.format("%012d", timeValue)
            if mode == "newest" then
                timeKey = string.format("%012d", math.max(0, 2147483647 - timeValue))
            end
            local priceKey = string.format("%012d", priceValue)
            if mode == "priceDesc" then
                priceKey = string.format("%012d", math.max(0, 999999 - priceValue))
            end
            if mode == "priceAsc" or mode == "priceDesc" then
                return priceKey .. "\t" .. timeKey .. "\t" .. nameKey .. "\t" .. kindKey .. "\t" .. idKey
            end
            return timeKey .. "\t" .. nameKey .. "\t" .. kindKey .. "\t" .. idKey
        end)
    end

    function root:requestTradePage(append)
        self.marketSearchDirty = false
        self.flowError = false
        self.flowReload = false
        if append~=true then
            self.flowPages={};self.flowLoaded=0;self.marketTotal=0;self.marketTotalPages=1
            self.flowLastState=tradeState()
            self.marketList:setYScroll(0)
            self.marketList:clear()
        elseif self.flowPending then return false end
        local pageSize = integer((YeseMarket.Config and YeseMarket.Config.TRADE_PAGE_SIZE)
            or (YeseMarket.Const and YeseMarket.Const.TRADE_PAGE_SIZE),MARKET_PAGE_SIZE_DEFAULT)
        if pageSize<10 then pageSize=MARKET_PAGE_SIZE_DEFAULT end
        self.marketPageSize=pageSize
        self.marketPage=append==true and self.flowLoaded+1 or 1
        self.flowPending=self.marketPage
        self.flowRequestedAt=nowMs()
        local args = {
            page=self.marketPage,pageSize=pageSize,filter=tostring(self.marketFilter or "all"),
            sort=tostring(self.marketSort or "oldest"),query=self:flowQuery(),
        }
        local last=math.max(tonumber(self.flowLastSentAt) or 0,tonumber(YeseMarket.UITradeLastRequestAt) or 0)
        -- Server command_router.lua drops trade queries less than 200ms apart.
        if self.flowInFlight or nowMs()-last<225 then
            self.flowQueued={args=args,readyAt=last+225}
            return true
        end
        self.flowQueued=nil
        self.flowLastSentAt=nowMs()
        self.flowInFlight={args=args,at=nowMs()}
        local sent = self.context.actions.Send("RequestTradePage",args)
        if not sent then self.flowInFlight=nil;self.flowPending=nil;self.flowError=true end
        return sent
    end

    function root:loadMoreTrades()
        if not self.active or self.flowPending or self.flowError or self.flowLoaded>=self.marketTotalPages then return false end
        return self:requestTradePage(true)
    end

    function root:rebuildMarketList()
        self.selectedMarketRow = nil
        local scroll = self.marketList:getYScroll()
        clearList(self.marketList)
        local query = self.marketSearch and self.marketSearch:getText() or ""
        local sourceRows, paged = self:marketSourceRows()
        self.marketRows = sourceRows
        local visibleRows = {}
        if paged == true then
            for _, row in ipairs(sourceRows) do
                if not self:isRowExpired(row) then table.insert(visibleRows, row) end
            end
        else
            for _, row in ipairs(sourceRows) do
                local filterMatches = self.marketFilter == "all" or self.marketFilter == row.kind
                if not self:isRowExpired(row) and filterMatches and matchesQuery(row, query) then
                    table.insert(visibleRows, row)
                end
            end
            self:sortMarketRows(visibleRows)
        end
        for _, row in ipairs(visibleRows) do self.marketList:addItem(row.name, row) end
        self.marketList.selected = 0
        self.marketList:setScrollHeight(#visibleRows*self.marketList.itemheight)
        local overflow = math.max(0,self.marketList:getScrollHeight()-self.marketList.height)
        self.marketList:setYScroll(math.max(-overflow,math.min(0,scroll)))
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

    function root:rowActionTitle(row)
        if row == nil then return "" end
        if self:isRowExpired(row) then return text("TradeTimeExpired") end
        if row.kind == "delayed" then return text("TradeInterceptConfirmTitle") end
        if row.isMine == true then return text("TradeDirectCancel") end
        if row.kind == "listing" and row.canBuy ~= true then return text("TradeItemUnavailable") end
        if row.kind == "listing" then return text("TradeBuyListing") end
        return text("TradeFulfillBuyOrder")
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
        local typeColumn = columns.byKey.type
        local expiryColumn = columns.byKey.expiry
        local actionColumn = columns.byKey.action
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

        local typeColor = colors.TradeBuy
        local typeKey = "TradeTypeBuyOrder"
        if row.kind == "listing" then
            typeColor = colors.TradeSell
            typeKey = "TradeTypeListing"
        elseif row.kind == "delayed" then
            typeColor = colors.Danger
            if row.ref and tostring(row.ref.kind or "") == "buy_order" then
                typeKey = "TradeTypeDelayedBuyOrder"
            else
                typeKey = "TradeTypeDelayedListing"
            end
        end
        local typeText = primitives.FitText(text(typeKey), UIFont.Small, math.max(0, typeColumn.contentRight - typeColumn.contentLeft))
        local typeX = primitives.TableContentX(typeColumn, measureText(UIFont.Small, typeText), "center")
        list:drawText(typeText, typeX, textY, typeColor.r, typeColor.g, typeColor.b, 1, UIFont.Small)

        local remainingText = primitives.FitText(formatRemaining(row.expiresAt - self:serverNow(), text), UIFont.Small, math.max(0, expiryColumn.contentRight - expiryColumn.contentLeft))
        local remainingX = primitives.TableContentX(expiryColumn, measureText(UIFont.Small, remainingText), "center")
        list:drawText(remainingText, remainingX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)

        local actionX = actionColumn.contentLeft
        local actionWidth = math.max(0, actionColumn.contentRight - actionColumn.contentLeft)
        local actionHeight = math.min(34, math.max(0, entry.height - 4))
        local actionY = primitives.TableContentY(y, entry.height, actionHeight)
        local actionUnavailable = row.kind == "listing" and row.isMine ~= true and row.canBuy ~= true
        local actionColor = row.kind=="buyOrder" and colors.TradeBuy or colors.TradeSell
        local actionFill = row.kind=="buyOrder" and colors.TradeBuyFill or colors.TradeSellFill
        if self:isRowExpired(row) or actionUnavailable then
            actionColor = colors.TextMuted
        elseif row.kind == "delayed" or row.isMine == true then
            actionColor = colors.Danger
        end
        self.context.theme.DrawRoundedSurface(list, actionX, actionY, actionWidth, actionHeight, {
            fill = actionFill, alpha = 1, border = actionColor, borderAlpha = 0.52, radius = 6,
        })
        local actionText = primitives.FitText(self:rowActionLabel(row), UIFont.Small, actionWidth)
        local actionTextX = primitives.TableContentX(actionColumn, measureText(UIFont.Small, actionText), "center")
        list:drawText(actionText, actionTextX, textY, actionColor.r, actionColor.g, actionColor.b, 1, UIFont.Small)
        return y + entry.height
    end

    function root:onMarketRowClicked(row)
        if row == nil then return end
        if self.marketList.ymActionClick == true then
            if self:isRowExpired(row) then return end
            if row.kind == "delayed" then
                self:openInterceptConfirm(row)
            elseif row.isMine == true then
                self:performMarketAction(row, nil)
            else
                self:openMarketActionModal(row)
            end
            self.marketList.selected = 0
            self.selectedMarketRow = nil
            return
        end
        self.selectedMarketRow = row
    end

    function root:closeMarketActionModal()
        if self.marketActionModal ~= nil then
            self.context.modalLayer.Close(self.marketActionModal)
            self.marketActionModal = nil
        end
    end

    function root:openMarketActionModal(row)
        if row == nil or row.kind == "delayed" or row.isMine == true or self:isRowExpired(row) then return end
        if row.kind == "listing" and row.canBuy ~= true then return end
        self:closeMarketActionModal()
        local core = getCore and getCore() or nil
        local screenW = core and tonumber(core:getScreenWidth()) or 1100
        local screenH = core and tonumber(core:getScreenHeight()) or 720
        local width = math.min(420, math.max(320, screenW - 40))
        local metrics = self.context.theme.Metrics
        local nameY = metrics.ModalHeaderHeight + 8
        local amountLabelY = nameY + metrics.MediumFontHeight + 8
        local formH = metrics.FormControlHeight
        local amountY = amountLabelY + metrics.SmallFontHeight + 6
        local actionY = amountY + formH + 24
        local height = math.min(screenH - 40, math.max(250, actionY + metrics.ControlHeight + 20))
        local modal = self.context.primitives.CreateModal(
            math.floor((screenW - width) / 2),
            math.floor((screenH - height) / 2),
            width,
            height,
            { title = self:rowActionTitle(row) }
        )
        modal.context = self.context
        modal.ownerPage = self
        modal.row = row
        modal.maximum = math.max(1, integer(row.amount))
        modal.currentAmount = 1
        modal.amountWriteActive = false
        modal.submitting = false
        modal.nameY = nameY
        modal.amountLabelY = amountLabelY
        modal.amountY = amountY
        modal.priceY = self.context.theme.CenterTextY(amountY, formH, UIFont.Small)

        function modal:readAmount()
            local amount = tonumber(self.amountEntry and self.amountEntry:getText() or nil)
            if amount == nil or amount ~= amount or amount ~= math.floor(amount) then return nil end
            if amount < 1 or amount > self.maximum then return nil end
            return math.floor(amount)
        end

        function modal:writeAmount(value)
            local amount = math.max(0, math.min(self.maximum, integer(value)))
            self.currentAmount = amount
            if self.amountEntry ~= nil then
                local currentText = tostring(self.amountEntry:getText() or "")
                local amountText = tostring(amount)
                if currentText ~= amountText then
                    self.amountWriteActive = true
                    self.amountEntry:setText(amountText)
                    self.amountWriteActive = false
                end
            end
            return amount
        end

        function modal:updateAmountState()
            local valid = self.currentAmount >= 1 and self.currentAmount <= self.maximum
            local unlocked = self.submitting ~= true
            if self.amountEntry ~= nil then self.amountEntry:setEditable(unlocked) end
            if self.minusButton ~= nil then self.minusButton:setEnable(unlocked and valid and self.currentAmount > 1) end
            if self.plusButton ~= nil then self.plusButton:setEnable(unlocked and self.currentAmount < self.maximum) end
            if self.confirmButton ~= nil then self.confirmButton:setEnable(unlocked and valid) end
        end

        function modal:onAmountChanged()
            if self.amountWriteActive == true then return end
            local raw = tostring(self.amountEntry and self.amountEntry:getText() or "")
            if raw == "" then
                self.currentAmount = 0
            else
                local amount = integer(raw)
                if amount > self.maximum then
                    self:writeAmount(self.maximum)
                else
                    self.currentAmount = math.max(0, amount)
                end
            end
            self:updateAmountState()
        end

        function modal:onAdjust(delta)
            local current = self:readAmount() or 0
            local amount = current + math.floor(tonumber(delta) or 0)
            if amount < 1 then amount = 1 end
            self:writeAmount(amount)
            self:updateAmountState()
        end

        function modal:close()
            self.context.modalLayer.Close(self)
            if self.ownerPage.marketActionModal == self then self.ownerPage.marketActionModal = nil end
        end

        function modal:onConfirm()
            if self.submitting == true then return end
            local amount = self:readAmount()
            if amount == nil then
                self:updateAmountState()
                return
            end
            self.submitting = true
            self:updateAmountState()
            local sent = self.ownerPage:performMarketAction(self.row, amount)
            if sent == true then
                self:close()
            else
                self.submitting = false
                self:updateAmountState()
            end
        end

        modal:initialise()
        modal:instantiate()
        local function adjust(target, button) target:onAdjust(button.delta or 0) end
        local function amountChanged(target) target:onAmountChanged() end
        local function confirm(target) target:onConfirm() end
        local function cancel(target) target:close() end
        modal.minusButton = initialiseChild(modal, self.context.primitives.CreateButton(24, amountY, 36, formH, text("QuantityMinus"), modal, adjust, "muted"))
        modal.minusButton.delta = -1
        modal.amountEntry = initialiseChild(modal, self.context.primitives.CreateTextEntry(68, amountY, 70, "1", {}))
        modal.amountEntry:setOnlyNumbers(true)
        modal.amountEntry.target = modal
        modal.amountEntry.onTextChangeFunction = amountChanged
        modal.plusButton = initialiseChild(modal, self.context.primitives.CreateButton(146, amountY, 36, formH, text("QuantityPlus"), modal, adjust, "muted"))
        modal.plusButton.delta = 1
        modal.cancelButton = initialiseChild(modal, self.context.primitives.CreateButton(24, actionY, 174, self.context.theme.Metrics.ControlHeight, text("Action_Cancel"), modal, cancel, "muted"))
        modal.confirmButton = initialiseChild(modal, self.context.primitives.CreateButton(210, actionY, width - 234, self.context.theme.Metrics.ControlHeight, self:rowActionLabel(row), modal, confirm, "action"))
        modal:updateAmountState()
        local originalRender = modal.render
        modal.render = function(target)
            originalRender(target)
            local colors = target.context.theme.Colors
            target:drawText(target.context.primitives.FitText(target.row.name, UIFont.Medium, target.width - 48), 24, target.nameY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
            target:drawText(text("TradeFieldAmount"), 24, target.amountLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            target:drawText(text("TradeFieldPrice"), 210, target.priceY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            target.context.primitives.DrawCurrencyValue(target, target.row.price, target.width - 24, target.priceY, {
                align = "right", color = colors.Currency, font = UIFont.Small, iconSize = 16,
            })
        end
        self.marketActionModal = modal
        self.context.modalLayer.Open(modal, self)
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
        self:resetComposerAfterSubmit()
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
        self:resetComposerAfterSubmit()
    end

    function root:resetComposerAfterSubmit()
        self.selectedCandidate = nil
        self.composerAmount:setText("1")
        self.composerPrice:setText("")
        self.composerSearch:setText("")
        self.saleInventoryStamp = nil
        self:rebuildCandidateList()
        self:updateComposerState()
    end

    function root:refresh(domains)
        domains = domains or { full = true }
        if domains.full ~= true and domains.trades ~= true and domains.player ~= true then return end
        self.submitPending = false
        self:buildControls()
        if domains.full == true then
            self.pendingActionKey = nil
            self.pendingActionAt = 0
            self.saleInventoryStamp = nil
            self:loadSaleCandidates(true)
            self:requestTradePage()
            self:rebuildMarketList()
            self:rebuildCandidateList()
            return
        end
        if domains.trades == true then
            self.pendingActionKey = nil
            self.pendingActionAt = 0
            self:rebuildMarketList()
        end
        if domains.player == true then
            self.saleInventoryStamp = nil
            self:loadSaleCandidates(true)
            self:rebuildCandidateList()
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
        self.flowPending = nil
        self.flowQueued = nil
        self.flowInFlight = nil
        self.flowReload = false
        self.submitPending = false
        self:closeMarketActionModal()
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
        if rect == nil then return end
        self:setX(rect.x)
        self:setY(rect.y)
        self:setWidth(rect.w)
        self:setHeight(rect.h)
        self:buildControls()
        local pad = self.context.theme.Metrics.Padding or 12
        local gap = self.context.theme.Metrics.Gap or 12
        local controlH = self.context.theme.Metrics.ControlHeight or 32
        local metrics = self.context.theme.Metrics
        local available = math.max(0, self.width - pad * 2)
        local composerW = math.min(math.max(280, math.floor(available * 0.31)), math.max(0, available - gap))
        local marketW = math.max(0, available - composerW - gap)
        local marketX = pad
        local composerX = marketX + marketW + gap
        -- The main tab already names this page. Start the actual controls
        -- at the top; the search hint lives inside the empty search field.
        local filterY = 8
        local toolbarGap = math.min(gap, math.floor(marketW / 6))
        local minimumSearchW = math.min(100, marketW)
        local comboSpace = math.max(0, marketW - minimumSearchW - toolbarGap * 2)
        local filterComboW = math.min(150, math.floor(comboSpace / 2))
        local sortComboW = math.min(170, math.max(0, comboSpace - filterComboW))
        local marketSearchW = math.max(0, marketW - filterComboW - sortComboW - toolbarGap * 2)
        self.marketSearch:setX(marketX); self.marketSearch:setY(filterY); self.marketSearch:setWidth(marketSearchW); self.marketSearch:setHeight(controlH)
        self.marketFilterCombo:setX(self.marketSearch:getRight() + toolbarGap); self.marketFilterCombo:setY(filterY); self.marketFilterCombo:setWidth(filterComboW); self.marketFilterCombo:setHeight(controlH)
        self.marketSortCombo:setX(self.marketFilterCombo:getRight() + toolbarGap); self.marketSortCombo:setY(filterY); self.marketSortCombo:setWidth(sortComboW); self.marketSortCombo:setHeight(controlH)
        self.marketHeaderX = marketX
        self.marketHeaderY = filterY + controlH + gap
        self.marketHeaderW = marketW
        self.marketHeaderH = metrics.TableHeaderHeight
        local listY = self.marketHeaderY + self.marketHeaderH + 4
        self.marketList:setX(marketX);self.marketList:setY(listY);self.marketList:setWidth(marketW)
        self.marketList:setHeight(math.max(0,self.height-pad-listY))
        self.marketList.itemheight=math.floor(metrics.RowHeight*1.1+.5)
        self.flowRetryButton:setX(marketX+math.max(0,(marketW-240)/2))
        self.flowRetryButton:setY(math.max(listY,self.height-pad-controlH))
        self.flowRetryButton:setWidth(math.min(240,marketW));self.flowRetryButton:setHeight(controlH)
        self.marketColumns = self.context.primitives.ResolveTableColumns(marketW, MARKET_COLUMN_SPECS, {
            leftInset = 8, rightInset = (self.context.theme.Metrics.ScrollBarWidth or 0) + 8, cellPadding = 4,
        })

        self.composerX = composerX
        self.composerY = filterY
        self.composerW = composerW
        self.composerH = math.max(0, self.height - pad - filterY)
        local innerX = composerX + 12
        local innerW = math.max(0, composerW - 24)
        local half = math.max(0, math.floor((innerW - gap) / 2))
        self.sellModeButton:setX(innerX); self.sellModeButton:setY(filterY + 12); self.sellModeButton:setWidth(half); self.sellModeButton:setHeight(controlH)
        self.buyModeButton:setX(innerX + half + gap); self.buyModeButton:setY(filterY + 12); self.buyModeButton:setWidth(half); self.buyModeButton:setHeight(controlH)
        local composerSearchY = filterY + 12 + controlH + metrics.SmallFontHeight + 16
        self.composerSearch:setX(innerX); self.composerSearch:setY(composerSearchY); self.composerSearch:setWidth(innerW); self.composerSearch:setHeight(controlH)
        local fieldAreaH = metrics.SmallFontHeight * 3 + controlH + 22
        local submitY = math.max(composerSearchY + controlH + gap + metrics.SmallFontHeight * 3 + 24, filterY + self.composerH - 12 - controlH)
        local fieldY = submitY - gap - fieldAreaH
        local candidateY = composerSearchY + controlH + gap
        self.candidateList:setX(innerX); self.candidateList:setY(candidateY); self.candidateList:setWidth(innerW); self.candidateList:setHeight(math.max(0, fieldY - gap - candidateY))
        self.candidateColumns = self.context.primitives.ResolveTableColumns(innerW, CANDIDATE_COLUMN_SPECS, {
            leftInset = 8, rightInset = (self.context.theme.Metrics.ScrollBarWidth or 0) + 8, cellPadding = 4,
        })
        local fieldW = math.max(0, math.floor((innerW - gap) / 2))
        local fieldControlY = fieldY + metrics.SmallFontHeight + 10
        self.composerAmount:setX(innerX); self.composerAmount:setY(fieldControlY); self.composerAmount:setWidth(fieldW); self.composerAmount:setHeight(controlH)
        self.composerPrice:setX(innerX + fieldW + gap); self.composerPrice:setY(fieldControlY); self.composerPrice:setWidth(fieldW); self.composerPrice:setHeight(controlH)
        self.submitButton:setX(innerX); self.submitButton:setY(submitY); self.submitButton:setWidth(innerW); self.submitButton:setHeight(controlH)
        self.composerFieldY = fieldY
        self.composerFieldLabelY = fieldY + 4
        self.composerSummaryY = fieldControlY + controlH + 8
        self.composerPreviewY = self.composerSummaryY + metrics.SmallFontHeight + 6
        self.composerSearchLabelY = composerSearchY - metrics.SmallFontHeight - 2
    end

    function root:prerender()
        local colors = self.context.theme.Colors
        self:drawRect(0, 0, self.width, self.height, colors.Shell.a, colors.Shell.r, colors.Shell.g, colors.Shell.b)
        if self.marketHeaderY ~= nil then
            self.context.theme.DrawRoundedSurface(self, self.marketHeaderX, self.marketHeaderY, self.marketHeaderW, self.marketHeaderH, {
                fill = colors.PanelRaised, border = colors.BorderSoft, radius = 6,
            })
        end
        if self.composerX ~= nil then
            self.context.theme.DrawRoundedSurface(self, self.composerX, self.composerY, self.composerW, self.composerH, {
                fill = colors.Panel, border = colors.BorderSoft, radius = self.context.theme.Metrics.Radius,
            })
        end
    end

    function root:render()
        local colors = self.context.theme.Colors
        if self.composerSearchLabelY ~= nil then
            local key = self.mode == "sell" and "TradeInventoryTitle" or "TradeBuyOrderSearchHint"
            self:drawText(text(key), self.composerSearch:getX(), self.composerSearchLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
        if self.marketHeaderY ~= nil and self.marketColumns ~= nil and self.marketColumns.valid == true then
            local columns = self.marketColumns
            local primitives = self.context.primitives
            local y = primitives.TableContentY(self.marketHeaderY, self.marketHeaderH, getTextManager():getFontHeight(UIFont.Small))
            local headers = {
                { key = "item", value = text("TradeFieldItem"), align = "left" },
                { key = "amount", value = text("TradeFieldAmount"), align = "center" },
                { key = "price", value = text("TradeFieldPrice"), align = "center" },
                { key = "trader", value = text("TradeFieldTrader"), align = "center" },
                { key = "type", value = text("TradeFieldType"), align = "center" },
                { key = "expiry", value = text("TradeFieldExpires"), align = "center" },
                { key = "action", value = text("TradeFieldAction"), align = "center" },
            }
            for _, header in ipairs(headers) do
                local column = columns.byKey[header.key]
                local headerText = primitives.FitText(header.value, UIFont.Small, math.max(0, column.contentRight - column.contentLeft))
                local headerX = self.marketHeaderX + primitives.TableContentX(column, measureText(UIFont.Small, headerText), header.align)
                self:drawText(headerText, headerX, y, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
        if self.marketList ~= nil and #self.marketList.items == 0 and not self.flowPending then
            local emptyX = self.marketList:getX() + 16
            local emptyY = self.marketList:getY() + 18
            self:drawText(text("TradeMarketEmptyTitle"), emptyX, emptyY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
            self:drawText(text("TradeMarketEmptyHint"), emptyX,
                emptyY + self.context.theme.Metrics.MediumFontHeight + 4,
                colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
        self.flowRetryButton:setVisible(self.flowError==true)
        if self.flowPending then
            local hint=text("Trade_FlowLoading")
            self:drawText(self.context.primitives.FitText(hint,UIFont.Small,self.marketList.width-20),
                self.marketList.x+10,#self.marketList.items==0 and self.marketList.y+18
                    or self.marketList:getBottom()-self.context.theme.Metrics.SmallFontHeight-8,
                colors.TextMuted.r,colors.TextMuted.g,colors.TextMuted.b,1,UIFont.Small)
        end
        if self.composerFieldY ~= nil then
            local fieldLabelY = self.composerFieldLabelY or self.composerFieldY
            self:drawText(text("TradeFieldAmount"), self.composerAmount:getX(), fieldLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            self:drawText(text("TradeFieldPrice"), self.composerPrice:getX(), fieldLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            if self.selectedCandidate ~= nil then
                local summary = self.mode == "sell" and string.format(text("TradeInventoryCount"), self.selectedCandidate.name, integer(self.selectedCandidate.count)) or self.selectedCandidate.name
                self:drawText(self.context.primitives.FitText(summary, UIFont.Small, math.max(0, self.composerW - 24)), self.composerX + 12, self.composerSummaryY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
                local price = tradePrice(self.composerPrice:getText())
                local amountMaximum = self.mode == "sell" and self.selectedCandidate.count or (YeseMarket.Config and YeseMarket.Config.MAX_BUY_ORDER_AMOUNT or 100)
                local amount = positiveInteger(self.composerAmount:getText(), 1, amountMaximum)
                local preview = text("ListFeePending")
                local previewValue = nil
                if price ~= nil then
                    if self.mode == "sell" then
                        local playerData = YeseMarket.PlayerData and YeseMarket.PlayerData(self.context.player) or {}
                        local feeRate = tonumber(playerData and playerData.tradeFeeRate)
                        if feeRate ~= nil then
                            local fee = math.max(1, math.floor((price * amount * feeRate) + 0.999))
                            preview = string.format(text("ListFeeDetail"), "")
                            previewValue = fee
                        end
                    else
                        preview = string.format(text("TradeBuyOrderPrepayDetail"), "")
                        previewValue = price * amount
                    end
                end
                local previewX = self.composerX + 12
                local previewY = self.composerPreviewY
                local previewWidth = math.max(0, self.composerW - 24)
                self:drawText(self.context.primitives.FitText(preview, UIFont.Small, previewWidth), previewX, previewY, colors.Currency.r, colors.Currency.g, colors.Currency.b, 1, UIFont.Small)
                if previewValue ~= nil then
                    self.context.primitives.DrawCurrencyValue(self, previewValue, previewX + measureText(UIFont.Small, preview), previewY, {
                        color = colors.Currency,
                        font = UIFont.Small,
                        iconSize = 16,
                    })
                end
            else
                self:drawText(text(self.mode == "sell" and "TradeSelectSaleItem" or "TradeSelectBuyItem"), self.composerX + 12, self.composerFieldY + 70, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
    end

    function root:update()
        if self.active ~= true then return end
        if self.marketSearchDirty == true and nowMs() - integer(self.marketSearchDirtyAt) >= MARKET_SEARCH_DEBOUNCE_MS then
            self.marketPage = 1
            self:requestTradePage()
        end
        if self.flowInFlight and nowMs()-self.flowInFlight.at>=10000 then
            self.flowInFlight=nil
        end
        if self.flowQueued and not self.flowInFlight and nowMs()>=self.flowQueued.readyAt then
            local queued=self.flowQueued
            self.flowQueued=nil
            self.flowLastSentAt=nowMs();self.flowRequestedAt=nowMs()
            self.flowInFlight={args=queued.args,at=nowMs()}
            if not self.context.actions.Send("RequestTradePage",queued.args) then
                self.flowInFlight=nil;self.flowPending=nil;self.flowError=true
            end
        end
        if self.flowPending and nowMs()-integer(self.flowRequestedAt)>=10000 then
            self.flowPending=nil;self.flowError=true
        end
        if self.flowReload and not self.flowPending then
            self:requestTradePage()
        elseif not self.marketSearchDirty and not self.flowPending and not self.flowError then
            local list=self.marketList
            local content=list:getScrollHeight()
            if -list:getYScroll()+list.height>=content-list.itemheight*2 then self:loadMoreTrades() end
        end
        if self.mode == "sell" and self:loadSaleCandidates(false) then
            self:rebuildCandidateList()
        end
    end

    root:buildControls()
    root:setComposerMode("sell")
    root:setVisible(false)
    return root
end

YeseMarket.UIPageRegistry.Register("trade", Page.Create)
return Page
