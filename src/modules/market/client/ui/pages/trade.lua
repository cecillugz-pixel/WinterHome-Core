require "ISUI/ISPanel"
require "MewrenTrading/catalog"
require "MewrenTrading/client_api"
require "MewrenTrading/ui/page_registry"
local YeseMarketUIScrollBar = require "MewrenTrading/ui/components/scroll_bar"

YeseMarket = YeseMarket or {}

local Page = {}
local unpackArgs = unpack or table.unpack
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

local function tradeUsedDeltaKey(value)
    value = optionalStateNumber(value)
    return value and math.floor(math.max(0, math.min(1, value))*10000+.5) or nil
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
local MARKET_CATEGORIES = YeseMarket.TRADE_CATEGORIES or {
    { "all", "TradeCategoryAll" }, { "firearm", "TradeCategoryFirearm" },
    { "ammo", "TradeCategoryAmmo" }, { "melee", "TradeCategoryMelee" },
    { "vehicle", "TradeCategoryVehicle" }, { "equipment", "TradeCategoryEquipment" },
    { "medical", "TradeCategoryMedical" }, { "food", "TradeCategoryFood" },
    { "material", "TradeCategoryMaterial" }, { "tool", "TradeCategoryTool" },
    { "farming", "TradeCategoryFarming" }, { "electronics", "TradeCategoryElectronics" },
    { "book", "TradeCategoryBook" }, { "growth", "TradeCategoryGrowth" },
    { "other", "TradeCategoryOther" },
}

-- Local player-market skin; do not change the shared shop or activity theme.
local function marketColor(r,g,b)
    return {r=r/255,g=g/255,b=b/255,a=1}
end
local MARKET_SKIN = {
    background=marketColor(18,18,17), panel=marketColor(23,24,23),
    header=marketColor(38,38,35), line=marketColor(65,64,57),
    row=marketColor(24,25,24), stripe=marketColor(29,30,28),
    sell={edge=marketColor(219,171,76),text=marketColor(255,225,152),
        fill=marketColor(56,43,23),bright=marketColor(97,70,27),tint=marketColor(255,220,164)},
    buy={edge=marketColor(113,188,119),text=marketColor(191,244,182),
        fill=marketColor(24,47,30),bright=marketColor(40,78,45),tint=marketColor(176,255,180)},
}
local SORT_HEADERS = {
    {key="item",label="TradeFieldItem",align="left"},
    {key="amount",label="TradeFieldAmount",sort=true},
    {key="price",label="TradeFieldPrice",sort=true},
    {key="trader",label="TradeFieldTrader"},
    {key="expiry",label="TradeFieldExpires",sort=true},
}

local function fillRect(ui,x,y,w,h,c,alpha)
    if w>0 and h>0 then ui:drawRect(x,y,w,h,alpha or 1,c.r,c.g,c.b) end
end
local function borderRect(ui,x,y,w,h,c,alpha)
    if w>1 and h>1 then ui:drawRectBorder(x,y,w,h,alpha or 1,c.r,c.g,c.b) end
end
local function marketAccent(kind)
    if kind=="buyOrder" or kind=="buy" then return MARKET_SKIN.buy end
    return MARKET_SKIN.sell
end
local function skinMarketButton(button,context,role,paletteFor,selectedFor)
    button.marketSkinRole=role
    function button:prerender()
        local w,h=self.width,self.height
        if w<=2 or h<=2 then return end
        local enabled=self.enable~=false
        local hover=enabled and self.mouseOver==true and self:isMouseOver()
        local selected=selectedFor and selectedFor(self)==true
        local palette=paletteFor(self)
        local primary=role=="market" or role=="publish" or role=="confirm"
        if primary then
            local strong=selected or role=="confirm" or hover
            local alpha=enabled and 1 or .46
            fillRect(self,0,0,w,h,palette.fill,alpha)
            fillRect(self,2,2,w-4,math.floor((h-4)*.48),palette.bright,(strong and .84 or .35)*alpha)
            context.theme.JournalStyle.skin(self,"JournalQuiet",0,0,w,h,math.min(7,h/5),.34*alpha,palette.tint)
            borderRect(self,0,0,w,h,palette.edge,(strong and 1 or .78)*alpha)
            borderRect(self,2,2,w-4,h-4,palette.edge,(strong and .32 or .16)*alpha)
            if selected then
                fillRect(self,5,h-3,w-10,2,palette.edge,alpha)
            end
        elseif role=="category" then
            if selected then
                fillRect(self,0,0,w,h,palette.fill,.95)
                context.theme.JournalStyle.skin(self,"JournalSelect",0,0,w,h,5,.34,palette.tint)
                borderRect(self,0,0,w,h,palette.edge,.75)
                fillRect(self,0,0,3,h,palette.edge,1)
            elseif hover then
                fillRect(self,0,0,w,h,palette.fill,.45)
            else
                fillRect(self,8,h-1,w-16,1,MARKET_SKIN.line,.36)
            end
        else
            fillRect(self,0,0,w,h,selected and palette.fill or MARKET_SKIN.panel,1)
            borderRect(self,0,0,w,h,selected and palette.edge or MARKET_SKIN.line,hover and 1 or .75)
            if selected then fillRect(self,2,h-3,w-4,1,palette.edge,.9) end
        end
        if enabled and self.pressed then fillRect(self,1,1,w-2,h-2,MARKET_SKIN.background,.28) end
        if self.updateTooltip then self:updateTooltip() end
    end
    function button:render()
        local enabled=self.enable~=false
        local selected=selectedFor and selectedFor(self)==true
        local palette=paletteFor(self)
        local primary=role=="market" or role=="publish" or role=="confirm"
        local color=enabled and ((primary or selected) and palette.text or context.theme.Colors.Text)
            or context.theme.Colors.TextWeak
        local font=UIFont.Small
        local preferred = role=="category" and 20 or (primary and (role=="market" and 21 or 19) or 17)
        local size=math.min(preferred,math.max(8,self.height-8))
        local inset=role=="category" and 15 or 8
        local title=context.primitives.FitText(self.title or "",font,math.max(0,self.width-inset*2)/context.theme.TextZoom(font,size))
        local x=role=="category" and inset or self.width/2
        local align=nil
        if role~="category" then align="center" end
        context.theme.Write(self,title,x,(self.height-size)/2,font,color,size,align)
    end
end

local function drawSortArrow(host,x,y,up,color,alpha)
    for i=0,2 do
        local lineY=up and y+i or y+2-i
        fillRect(host,x-i,lineY,1+i*2,1,color,alpha)
    end
end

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
                    selectionKey = key,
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
    table.sort(rows, function(a, b)
        local left, right = lower(a.name), lower(b.name)
        if left == right then return a.selectionKey < b.selectionKey end
        return left < right
    end)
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
                selectionKey = fullType,
                name = name,
                count = nil,
                searchKeys = searchKeys(name, fullType, scriptName),
            })
        end
    end
    table.sort(rows, function(a, b)
        local left, right = lower(a.name), lower(b.name)
        if left == right then return a.selectionKey < b.selectionKey end
        return left < right
    end)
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

local tradeRequestId = 0
local tradeSuccessMessages = {
    ListItem = { ListedWithFee = true, TradeRestockedWithFee = true },
    CreateBuyOrder = { BuyOrderCreated = true },
    CancelTrade = { TradeCancelled = true },
    CancelBuyOrder = { BuyOrderCancelled = true },
    BuyTrade = { TradeBought = true },
    FulfillBuyOrder = { BuyOrderFulfilled = true },
}

function Page.Create(context)
    local root = ISPanel:new(0, 0, 1, 1)
    root.context = context
    root.background = false
    root.border = false
    root.active = false
    root.mode = "sell"
    root.marketFilter = "listing"
    root.marketCategory = "all"
    root.mineOnly = false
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
    root.composerPanel = nil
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
            target.marketList.selected = 0
            target:updateDetailState(true)
            target:updatePager()
        end
        self.marketSearch = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "", {}))
        self.marketSearch:setClearButton(true)
        self.marketSearch:setTooltip(text("TradeMarketSearchHint"))
        local searchRender = self.marketSearch.render
        local function drawSearchHint(entry, hintKey)
            if entry:getText() == "" and not entry:isFocused() then
                local size = math.min(18,math.max(8,entry.height-8))
                local font = UIFont.Small
                local hint = context.primitives.FitText(text(hintKey),font,
                    math.max(0,entry.width-40)/context.theme.TextZoom(font,size))
                context.theme.Write(entry,hint,8,(entry.height-size)/2,font,context.theme.Colors.TextMuted,size)
            end
        end
        function self.marketSearch:render()
            if searchRender then searchRender(self) end
            drawSearchHint(self, "TradeMarketSearchHint")
        end
        self.drawSearchHint = drawSearchHint
        self.marketSearch.target = self
        self.marketSearch.onTextChangeFunction = marketSearchChanged

        local function button(title, callback, variant)
            return initialiseChild(self, context.primitives.CreateButton(0,0,1,1,title,self,callback,variant or "muted"))
        end
        local function currentPalette() return marketAccent(self.composerPanel and self.mode or self.marketFilter) end
        local function selectedMarket(b) return not self.composerPanel and self.marketFilter==b.marketKind end
        self.marketButtons = {}
        local markets = { {"listing", "TradeMarketListings", "tradeSell"}, {"buyOrder", "TradeMarketBuyOrders", "tradeBuy"} }
        for _, spec in ipairs(markets) do
            local b = button(text(spec[2]), function(target, clicked)
                if target.composerPanel or target.marketFilter ~= clicked.marketKind then
                    target:closeComposer()
                    target.marketFilter = clicked.marketKind
                    target.marketPage = 1
                    target:requestTradePage()
                end
            end, spec[3])
            b.marketKind = spec[1]
            skinMarketButton(b,context,"market",function(clicked) return marketAccent(clicked.marketKind) end,selectedMarket)
            self.marketButtons[#self.marketButtons+1] = b
        end
        local owner = self
        local rail = ISPanel:new(0, 0, 1, 1)
        rail.background = false
        rail.border = false
        rail.clip = true
        rail.scrollOffset = 0
        rail.contentHeight = 0
        rail.itemStep = 38
        self.categoryRail = initialiseChild(self, rail)
        function rail:setScrollOffset(value)
            local overflow = math.max(0, (self.contentHeight or 0) - math.max(1, self.height or 1))
            local clamped = math.max(0, math.min(overflow, tonumber(value) or 0))
            if clamped ~= self.scrollOffset then
                self.scrollOffset = clamped
                owner:layoutCategoryRail()
            end
        end
        function rail:onMouseWheel(del)
            local overflow = math.max(0, (self.contentHeight or 0) - math.max(1, self.height or 1))
            if overflow <= 0 then return false end
            self:setScrollOffset((self.scrollOffset or 0) + (tonumber(del) or 0) * (self.itemStep or 38))
            if self.vscroll and self.vscroll.refresh then self.vscroll:refresh() end
            return true
        end
        function rail:prerender()
            self:setStencilRect(0, 0, self.width, self.height)
        end
        function rail:render()
            self:clearStencilRect()
        end

        local function railButton(title, callback, variant)
            local b = initialiseChild(rail, context.primitives.CreateButton(0,0,1,1,title,self,callback,variant or "muted"))
            b.onMouseWheel = function(_, del) return rail:onMouseWheel(del) end
            return b
        end

        self.mineToggle = button(text("TradeMineOnly"), function(target)
            target.mineOnly = not target.mineOnly
            target.marketPage = 1
            target:requestTradePage()
        end)
        self.mineToggle:setTooltip(text("TradeMineOnly"))
        function self.mineToggle:prerender()
            if self.updateTooltip then self:updateTooltip() end
        end
        function self.mineToggle:render()
            local palette = currentPalette()
            local checked = owner.mineOnly
            local x, size = 4, 18
            local y = math.floor((self.height - size) / 2)
            fillRect(self, x, y, size, size, checked and palette.fill or MARKET_SKIN.background)
            borderRect(self, x, y, size, size, checked and palette.edge or context.theme.Colors.TextWeak)
            if checked then
                for step = 0, 3 do
                    fillRect(self, x + 4 + step, y + 8 + step, 2, 2, palette.text)
                end
                for step = 0, 6 do
                    fillRect(self, x + 7 + step, y + 11 - step, 2, 2, palette.text)
                end
            end
            local labelX = x + size + 8
            local title = context.primitives.FitText(self.title, UIFont.Small, self.width - labelX)
            local color = context.theme.Colors.Text
            local labelY = math.floor((self.height - context.theme.Metrics.SmallFontHeight) / 2)
            self:drawText(title, labelX, labelY, color.r, color.g, color.b, 1, UIFont.Small)
        end

        self.categoryButtons = {}
        for _, spec in ipairs(MARKET_CATEGORIES) do
            local b = railButton(text(spec[2]), function(target, clicked)
                if target.marketCategory ~= clicked.category then
                    target.marketCategory = clicked.category
                    if target.composerPanel then
                        target.candidatePage = 1
                        target:rebuildCandidateList(true)
                        target:updateMarketControls()
                    else
                        target.marketPage = 1
                        target:requestTradePage()
                    end
                end
            end)
            b.category = spec[1]
            skinMarketButton(b,context,"category",currentPalette,function(clicked) return self.marketCategory==clicked.category end)
            self.categoryButtons[#self.categoryButtons+1] = b
        end
        local railBar = YeseMarketUIScrollBar:new(rail, {
            getContentHeight = function(panel) return panel.contentHeight or 0 end,
            getViewportHeight = function(panel) return math.max(1, panel.height or 1) end,
            getOffset = function(panel) return panel.scrollOffset or 0 end,
            setOffset = function(panel, offset) panel:setScrollOffset(offset) end,
        })
        rail.vscroll = initialiseChild(rail, railBar)
        -- One transparent header panel with native hit-testing, not three button widgets.
        local owner=self
        local header=ISPanel:new(0,0,1,1)
        header.background=false
        header.border=false
        self.marketHeader=initialiseChild(self,header)
        function header:sortFieldAt(x,y)
            local columns=owner.marketColumns
            if not columns or not columns.valid or x<0 or y<0 or x>=self.width or y>=self.height then return nil end
            for _,spec in ipairs(SORT_HEADERS) do
                local col=columns.byKey[spec.key]
                if spec.sort and col and x>=col.left and x<col.right then return spec.key end
            end
            return nil
        end
        function header:onMouseDown(x,y)
            self.pressedField=self:sortFieldAt(x,y)
            return self.pressedField~=nil
        end
        function header:onMouseUp(x,y)
            local field=self:sortFieldAt(x,y)
            local pressed=self.pressedField
            self.pressedField=nil
            if not field or field~=pressed then return false end
            owner.marketSort=owner.marketSort==field.."Asc" and field.."Desc" or field.."Asc"
            owner.marketPage=1
            owner:requestTradePage()
            return true
        end
        function header:onMouseUpOutside() self.pressedField=nil end
        function header:prerender()
            fillRect(self,0,0,self.width,self.height,MARKET_SKIN.header,1)
            borderRect(self,0,0,self.width,self.height,MARKET_SKIN.line,.72)
        end
        function header:render()
            owner:renderMarketHeader(self)
        end
        self.pageRetryButton = button(text("TradePageRetry"), function(target) target:requestTradePage() end)
        self.pageRetryButton:setVisible(false)
        self.marketList = initialiseChild(self, context.primitives.CreateList(0,0,1,1))
        if self.marketList.vscroll ~= nil then self.marketList.vscroll:detachFromParent(); self.marketList.vscroll = nil end
        self.marketList.onMouseWheel = function() return false end
        self.marketList.target = self
        self.marketList.onmousedown = function(target,row) target:onMarketRowClicked(row) end
        self.marketList.doDrawItem = function(list,y,entry,alt) return self:drawMarketRow(list,y,entry,alt) end
        self.previousPage = button("<", function(target) target:goToPage(target:displayedPage()-1) end)
        self.nextPage = button(">", function(target) target:goToPage(target:displayedPage()+1) end)
        self.pageButtons = {}
        for i=1,7 do
            self.pageButtons[i] = button("", function(target,clicked) target:goToPage(clicked.pageNumber) end)
        end

        skinMarketButton(self.previousPage,context,"page",currentPalette)
        skinMarketButton(self.nextPage,context,"page",currentPalette)
        for _,b in ipairs(self.pageButtons) do
            skinMarketButton(b,context,"page",currentPalette,function(clicked) return clicked.pageNumber==self:displayedPage() end)
        end
        self.publishSell = button(text("TradeCreateListing"), function(target) target:openComposer("sell") end, "tradeSell")
        self.publishBuy = button(text("TradeBuyOrderDialogTitle"), function(target) target:openComposer("buy") end, "tradeBuy")
        skinMarketButton(self.publishSell,context,"publish",function() return MARKET_SKIN.sell end,
            function() return self.composerPanel ~= nil and self.mode == "sell" end)
        skinMarketButton(self.publishBuy,context,"publish",function() return MARKET_SKIN.buy end,
            function() return self.composerPanel ~= nil and self.mode == "buy" end)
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
        self.detailSellOwn = button(text("TradeActionSell"), function(target)
            local row = target.selectedMarketRow
            if row and row.kind == "listing" and row.isMine and not target:isRowExpired(row) then
                target:openComposer("sell", row)
            end
        end, "tradeSell")
        skinMarketButton(self.detailSellOwn,context,"confirm",function() return MARKET_SKIN.sell end)
        self.detailSellOwn.tooltip = text("TradeSellExistingHint")
        self.detailConfirm = button(text("TradeConfirmBuy"), function(target) target:confirmDetail() end, "tradeSell")
        skinMarketButton(self.detailConfirm,context,"confirm",function()
            return marketAccent(self.selectedMarketRow and self.selectedMarketRow.kind or self.marketFilter)
        end)
        self:updateMarketControls()
        self:updateDetailState(true)
    end

    function root:updateMarketControls()
        for _, b in ipairs(self.marketButtons) do
            b.ymTradeActive = self.marketFilter == b.marketKind
        end
        for _, b in ipairs(self.categoryButtons) do
            b.variant = self.marketCategory == b.category and "action" or "muted"
            b.ymTradeActive=self.marketCategory==b.category
        end
        local browsing = self.composerPanel == nil
        self.marketHeader:setVisible(browsing)
        self.marketList:setVisible(browsing)
        self.marketSearch:setVisible(browsing)
        self.mineToggle:setVisible(browsing)
        self:updatePager()
    end

    function root:displayedPage()
        if self.composerPanel then
            return self.candidatePage, self.candidatePages, self.candidateTotal
        end
        return self.marketPage, self.marketTotalPages, self.marketTotal
    end

    function root:updatePager()
        local page, pages = self:displayedPage()
        local ready = self.composerPanel ~= nil or (self.pagePending == nil and not self.marketSearchDirty and not self.pageError)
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
        self.pageRetryButton:setVisible(not self.composerPanel and self.pageError==true)
    end

    function root:goToPage(page)
        if self.composerPanel then
            local target = math.max(1, math.min(self.candidatePages, integer(page, self.candidatePage)))
            if target ~= self.candidatePage then
                self.candidatePage = target
                self:rebuildCandidateList(true)
            end
            return
        end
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
        local amountMode = self.composerPanel==nil and row~=nil and not row.isMine
        local amount=self:detailReadAmount()
        local pending = self.pendingTrade ~= nil
        self.detailAmount:setVisible(amountMode)
        self.detailMinus:setVisible(amountMode)
        self.detailPlus:setVisible(amountMode)
        self.detailMaximum:setVisible(amountMode)
        self.detailAmount:setEditable(valid and not pending)
        self.detailMinus:setEnable(valid and not pending and amount~=nil and amount>1)
        self.detailPlus:setEnable(valid and not pending and (amount==nil or amount<row.amount))
        self.detailMaximum:setEnable(valid and not pending)
        self.detailConfirm:setVisible(self.composerPanel==nil and row~=nil)
        self.detailSellOwn:setVisible(self.composerPanel==nil and row~=nil and row.kind=="listing" and row.isMine)
        self.detailSellOwn:setEnable(valid and not pending)
        self.detailConfirm:setEnable(valid and not pending and (not amountMode or amount~=nil))
        if row then
            self.detailConfirm.variant=row.kind=="buyOrder" and "tradeBuy" or "tradeSell"
            local key=row.kind=="listing" and "TradeConfirmBuy" or "TradeConfirmSell"
            self.detailConfirm:setTitle((row.isMine or not valid) and self:rowActionLabel(row) or text(key))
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
        if self.composerPanel or row==nil or self.marketSearchDirty or self.pagePending or self.pageError then return end
        local amount=self:detailReadAmount()
        if not row.isMine and amount==nil then return end
        self:performMarketAction(row,amount)
        self:updateDetailState(false)
    end

    function root:closeComposer()
        local panel = self.composerPanel
        if not panel then return end
        self.composerPanel = nil
        panel:setVisible(false)
        self:removeChild(panel)
        self:removeChild(self.composerListPanel)
        self:removeChild(self.composerSearch)
        self.composerListPanel = nil
        self.restockListing = nil
        self.selectedCandidate=nil
        self.composerStatus=nil
        self.refreshComposerAfterPublish=nil
        self.saleInventoryStamp=nil
        self.saleInventoryItems=nil
        self.saleCandidates={}
        self.composerSearch=nil
        self.candidateList=nil
        self.composerAmount=nil
        self.composerPrice=nil
        self.composerAmountEditable=nil
        self.composerPriceEditable=nil
        self.submitButton=nil
        self:updateMarketControls()
        self:updateDetailState(false)
    end

    function root:openComposer(mode, listing)
        if self.pendingTrade then return end
        if self.composerPanel and self.mode == mode and self.restockListing == listing then return end
        self:closeComposer()
        self.mode=mode=="buy" and "buy" or "sell"
        self.restockListing = listing
        self.candidatePage, self.candidatePages, self.candidateTotal = 1, 1, 0
        local function embeddedPanel()
            local panel = ISPanel:new(0, 0, 1, 1)
            panel.background = false
            panel.border = false
            return initialiseChild(self, panel)
        end
        local panel = embeddedPanel()
        self.composerPanel = panel
        local center = embeddedPanel()
        self.composerListPanel = center
        local owner = self
        local m = context.theme.Metrics
        self.composerSearch = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "", {}))
        self.composerSearch:setClearButton(true)
        local composerSearchRender = self.composerSearch.render
        function self.composerSearch:render()
            if composerSearchRender then composerSearchRender(self) end
            owner.drawSearchHint(self, "TradeCandidateSearchHint")
        end
        self.composerSearch.target=self
        self.composerSearch.onTextChangeFunction=function(target)
            target.candidatePage = 1
            target:rebuildCandidateList(true)
        end
        self.candidateList = initialiseChild(center, context.primitives.CreateList(0, 0, 1, 1))
        if self.candidateList.vscroll then
            self.candidateList.vscroll:detachFromParent()
            self.candidateList.vscroll = nil
        end
        self.candidateList.onMouseWheel = function() return false end
        self.candidateList.itemheight = m.RowHeight
        self.candidateList.target = self
        self.candidateList.onmousedown = function(target, row) target:onCandidateSelected(row) end
        self.candidateList.doDrawItem = function(list, y, entry, alt) return owner:drawCandidateRow(list, y, entry, alt) end
        self.composerAmount = initialiseChild(panel, context.primitives.CreateTextEntry(0, 0, 1, "1", {}))
        self.composerAmount:setOnlyNumbers(true)
        self.composerPrice = initialiseChild(panel, context.primitives.CreateTextEntry(0, 0, 1, listing and tostring(listing.price) or "", {}))
        local function quantityButton(title, delta)
            return initialiseChild(panel, context.primitives.CreateButton(0, 0, 1, 1, title, self, function(target)
                local maximum = target:composerMaximum()
                if maximum <= 0 then return end
                local value = delta and (positiveInteger(target.composerAmount:getText(), 1, maximum) + delta) or maximum
                target.composerAmount:setText(tostring(math.max(1, math.min(maximum, value))))
                target:updateComposerState()
            end, "muted"))
        end
        self.composerMinus = quantityButton("−", -1)
        self.composerPlus = quantityButton("+", 1)
        self.composerMax = quantityButton(text("TradeMaximum"))
        self.composerPrice:setOnlyNumbers(true)
        local function updateSubmission(target) target:updateComposerState() end
        self.composerPrice.target = self
        self.composerAmount.target = self
        self.composerPrice.onTextChangeFunction = updateSubmission
        self.composerAmount.onTextChangeFunction = updateSubmission
        self.submitButton = initialiseChild(panel, context.primitives.CreateButton(0, 0, 1, 1,
            text(self.mode=="sell" and "TradeConfirmSell" or "TradeBuyOrderSubmit"), self,
            function(target) target:submitComposer() end, self.mode=="sell" and "tradeSell" or "tradeBuy"))
        skinMarketButton(self.submitButton,context,"confirm",function() return marketAccent(self.mode) end)
        self.composerCancel = initialiseChild(panel, context.primitives.CreateButton(0, 0, 1, 1,
            text("Action_Cancel"), self, function(target)
                target:closeComposer()
                target.marketPage = 1
                target:requestTradePage()
            end, "muted"))
        self.composerSearch:setTooltip(text(self.mode=="sell" and "TradeInventoryTitle" or "TradeBuyOrderSearchHint"))
        function panel:render() owner:renderComposer(self) end
        function center:prerender()
            fillRect(self,0,0,self.width,m.TableHeaderHeight,MARKET_SKIN.header,.8)
            fillRect(self,0,m.TableHeaderHeight-1,self.width,1,MARKET_SKIN.line,.8)
        end
        function center:render()
            local colors = context.theme.Colors
            self:drawText(text(owner.mode == "sell" and "TradeInventoryTitle" or "TradeSelectBuyItem"),
                10, math.max(0, (m.TableHeaderHeight-m.SmallFontHeight)/2),
                colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
            if owner.candidateTotal == 0 then
                self:drawText(text(owner.mode == "sell" and "TradeSelectSaleItem" or "TradeSelectBuyItem"),
                    10, m.TableHeaderHeight+12, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
        self:layoutComposer()
        self:rebuildCandidateList(true)
        self:updateMarketControls()
        self:updateDetailState(false)
    end

    function root:layoutComposer()
        local panel, rect = self.composerPanel, self.detailRect
        if not panel or not rect then return end
        local function place(control, x, y, width, height)
            control:setX(x)
            control:setY(y)
            control:setWidth(math.max(1, width))
            control:setHeight(math.max(1, height))
        end
        place(panel, rect.x, rect.y, rect.w, rect.h)
        local m = context.theme.Metrics
        local center = self.composerListRect
        place(self.composerListPanel, center.x, center.y, center.w, center.h)
        place(self.composerSearch, self.marketSearch.x, self.marketSearch.y, self.marketSearch.width, self.marketSearch.height)
        self.candidateList.itemheight = self.marketList.itemheight
        place(self.candidateList, 0, m.TableHeaderHeight+2, center.w, math.min(center.h-m.TableHeaderHeight-2,
            self.candidateList.itemheight*self.marketPageSize))
        self.candidateColumns = context.primitives.ResolveTableColumns(center.w, CANDIDATE_COLUMN_SPECS,
            {leftInset=8, rightInset=8, cellPadding=4})
        local x, gap, ch, line = 12, 7, m.ControlHeight, m.SmallFontHeight + 6
        local w = rect.w-2*x
        local left = math.floor((w-gap)/2)
        local buttonsY = rect.h-x-ch
        self.composerStatusY = buttonsY-line
        local priceY = self.composerStatusY-2*line-ch-4
        local quantityY = priceY-line-ch-6
        local small = math.min(ch, math.floor(w/6))
        local maxW = math.max(45, math.floor(w*.22))
        place(self.composerMinus, x, quantityY, small, ch)
        place(self.composerAmount, x+small+4, quantityY, w-small*2-maxW-12, ch)
        place(self.composerPlus, self.composerAmount.x+self.composerAmount.width+4, quantityY, small, ch)
        place(self.composerMax, x+w-maxW, quantityY, maxW, ch)
        place(self.composerPrice, x, priceY, w, ch)
        place(self.submitButton, x, buttonsY, left, ch)
        place(self.composerCancel, x+left+gap, buttonsY, w-left-gap, ch)
        self.composerLabelsY = quantityY-m.SmallFontHeight-4
    end

    function root:renderComposer(host)
        if not self.composerLabelsY then return end
        local c = context.theme.Colors
        local rx, rw = 12, host.width-24
        local function label(value, px, py, color, font)
            local colorValue = color or c.TextMuted
            host:drawText(context.primitives.FitText(value, font or UIFont.Small, math.max(1, host.width-px-12)),
                px, py, colorValue.r, colorValue.g, colorValue.b, 1, font or UIFont.Small)
        end
        local m = context.theme.Metrics
        local title = text(self.mode == "sell" and "TradeCreateListing" or "TradeBuyOrderDialogTitle")
        label(title, rx, 12, marketAccent(self.mode).text, UIFont.Medium)
        local candidate = self.selectedCandidate
        local nameY = 20+m.MediumFontHeight
        label(candidate and candidate.name or text(self.mode == "sell" and "TradeSelectSaleItem" or "TradeSelectBuyItem"),
            rx, nameY, c.Text, UIFont.Medium)
        local iconY = nameY+m.MediumFontHeight+8
        local iconSize = math.min(96, self.composerLabelsY-iconY-6)
        if candidate and iconSize >= 24 then
            drawItemIcon(host, candidate.fullType, rx+math.floor((rw-iconSize)/2), iconY, iconSize)
        end
        label(text("TradeFieldAmount"), rx, self.composerLabelsY)
        label(text("TradeFieldPrice"), rx, self.composerPrice:getY()-m.SmallFontHeight-4)
        if self.composerStatus then label(self.composerStatus, rx, self.composerStatusY, c.Text) end
        if not candidate then return end
        local price=tradePrice(self.composerPrice:getText())
        local maxAmount=self:composerMaximum()
        local amount=positiveInteger(self.composerAmount:getText(),1,maxAmount)
        local py=self.composerPrice:getBottom()+4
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

    function root:rebuildCandidateList(selectFirst)
        if not self.composerPanel then return end
        local previous = not selectFirst and self.selectedCandidate or nil
        local query = trim(self.composerSearch:getText())
        local source
        if self.mode == "sell" then
            self:loadSaleCandidates(false)
            source = self.saleCandidates
        else
            self:loadBuyCandidates()
            source = self.buyCandidates
        end
        local candidates = {}
        local category = self.marketCategory
        local listing = self.restockListing
        local retainedIndex
        for _, row in ipairs(source or {}) do
            local matchesListing = not listing or (row.fullType == listing.fullType
                and signedInteger(row.recordedMediaIndex, -1) == signedInteger(listing.ref.recordedMediaIndex, -1)
                and tradeUsedDeltaKey(row.usedDelta) == tradeUsedDeltaKey(listing.ref.restockUsedDelta))
            if matchesListing and (listing or category == "all" or YeseMarket.TradeDisplayCategory(row.fullType) == category)
                    and matchesQuery(row, query) then
                candidates[#candidates+1] = row
                if previous and row.selectionKey == previous.selectionKey then retainedIndex = #candidates end
            end
        end
        self.candidateTotal = #candidates
        self.candidatePages = math.max(1, math.ceil(#candidates/self.marketPageSize))
        if retainedIndex then self.candidatePage = math.ceil(retainedIndex/self.marketPageSize) end
        self.candidatePage = math.min(self.candidatePage, self.candidatePages)
        local first = (self.candidatePage-1)*self.marketPageSize+1
        clearList(self.candidateList)
        for index = first, math.min(#candidates, first+self.marketPageSize-1) do
            local row = candidates[index]
            self.candidateList:addItem(row.name, row)
        end
        local selected = retainedIndex or (candidates[first] and first)
        self.selectedCandidate = selected and candidates[selected] or nil
        self.candidateList.selected = selected and selected-first+1 or 0
        self.candidateList:setScrollHeight(self.candidateList.height)
        if not retainedIndex then self.composerAmount:setText("1") end
        self:updateComposerState()
        self:updatePager()
    end

    function root:onCandidateSelected(row)
        self.selectedCandidate = row
        self.composerAmount:setText("1")
        self:updateComposerState()
    end

    function root:composerMaximum()
        local row = self.selectedCandidate
        if not row then return 0 end
        local limit = YeseMarket.Config and YeseMarket.Config.MAX_BUY_ORDER_AMOUNT or 100
        if self.mode == "sell" then return math.min(integer(row.count), limit) end
        return limit
    end

    function root:updateComposerState()
        if not self.composerPanel then return end
        local candidate = self.selectedCandidate
        local maximum = self:composerMaximum()
        local amount = tonumber(self.composerAmount:getText())
        local valid = maximum > 0 and (self.mode ~= "sell" or integer(candidate.itemId) > 0)
        local enabled = valid and not self.pendingTrade and not self.refreshComposerAfterPublish
        local priceEditable = enabled and not self.restockListing
        if self.composerAmountEditable ~= enabled then
            self.composerAmount:setEditable(enabled)
            self.composerAmountEditable = enabled
        end
        if self.composerPriceEditable ~= priceEditable then
            self.composerPrice:setEditable(priceEditable)
            self.composerPriceEditable = priceEditable
        end
        self.composerMinus:setEnable(enabled and amount ~= nil and amount > 1)
        self.composerPlus:setEnable(enabled and (amount == nil or amount < maximum))
        self.composerMax:setEnable(enabled)
        self.submitButton:setEnable(enabled and tradePrice(self.composerPrice:getText()) ~= nil
            and amount ~= nil and amount == math.floor(amount) and amount >= 1 and amount <= maximum)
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
            and (state.mineOnly == true) == (args.mineOnly == true)
            and tostring(state.sort or "oldest")==args.sort
            and lower(tostring(state.query or ""))==args.query
            and integer(state.pageSize)>=1 and integer(state.pageSize)<=args.pageSize
            and integer(state.page,1)==math.min(args.page,math.max(1,integer(state.totalPages,1)))
    end

    function root:pageArgs()
        return {page=self.marketPage,pageSize=self.marketPageSize,filter=self.marketFilter,
            category=self.marketCategory,sort=self.marketSort,query=self:marketQuery(),mineOnly=self.mineOnly}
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
        self.selectFirstMarketRow=true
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
        local old=not self.selectFirstMarketRow and self.selectedMarketRow or nil
        local previousScroll=self.marketList:getYScroll()
        self.selectFirstMarketRow=false
        local oldKey=old and tostring(old.kind)..":"..tostring(old.ref.id) or nil
        local amount=self:detailReadAmount()
        self.selectedMarketRow=nil
        self.marketRows={}
        clearList(self.marketList)
        for _,entry in ipairs(type(state.pageRows)=="table" and state.pageRows or {}) do
            local row=nil
            if entry.row then
                if entry.kind=="listing" then row=rowFromListing(self.context,entry.row)
                elseif entry.kind=="buyOrder" then row=rowFromBuyOrder(self.context,entry.row) end
            end
            if row and not self:isRowExpired(row) then
                self.marketRows[#self.marketRows+1]=row
                self.marketList:addItem(row.name,row)
                if oldKey==tostring(row.kind)..":"..tostring(row.ref.id) then
                    self.selectedMarketRow=row
                    self.marketList.selected=#self.marketRows
                    if amount and amount > row.amount then self.detailAmount:setText(tostring(row.amount)) end
                end
            end
        end
        local retained = self.selectedMarketRow ~= nil
        if not retained and self.marketRows[1] then
            self.selectedMarketRow = self.marketRows[1]
            self.marketList.selected = 1
        end
        self.marketList:setScrollHeight(self.marketList.height)
        self.marketList:setYScroll(retained and previousScroll or 0)
        self:updateDetailState(not retained)
        self:updateMarketControls()
    end

    function root:rowActionLabel(row)
        if row == nil then return "" end
        if self:isRowExpired(row) then return text("TradeTimeExpired") end
        if row.isMine == true then return text(row.kind == "listing" and "TradeUnlistOwn" or "TradeCancelOwnBuyOrder") end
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
        local palette=marketAccent(row.kind)
        if selected then
            fillRect(list,2,y+1,list.width-4,entry.height-2,palette.fill,1)
            fillRect(list,3,y+2,list.width-6,math.floor((entry.height-4)/2),palette.bright,.38)
            borderRect(list,2,y+1,list.width-4,entry.height-2,palette.edge,.94)
        else
            local stripe=(entry.index or 1)%2==0 and MARKET_SKIN.stripe or MARKET_SKIN.row
            fillRect(list,1,y,list.width-2,entry.height,stripe,1)
            fillRect(list,8,y+entry.height-1,list.width-16,1,MARKET_SKIN.line,.38)
        end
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
        local fullStateText=tostring(row.stateText or "")
        local itemText=primitives.FitText(row.name,UIFont.Small,itemTextAvailable)
        local stateText=primitives.FitText(fullStateText,UIFont.Small,itemTextAvailable)
        primitives.SetRowTooltip(entry,tostring(row.name or "").." "..fullStateText,itemText.." "..stateText)
        local itemX=itemColumn.contentLeft
        drawItemIcon(list,row.fullType,itemX,primitives.TableContentY(y,entry.height,iconSize),iconSize)
        local itemTextX=itemX+iconSize+iconGap
        local stateSize=math.min(15,fontHeight)
        local itemY=textY
        if stateText~="" and entry.height>=fontHeight+stateSize+5 then
            itemY=y+math.floor((entry.height-fontHeight-stateSize-2)/2)
        end
        list:drawText(itemText,itemTextX,itemY,colors.Text.r,colors.Text.g,colors.Text.b,1,UIFont.Small)
        if stateText~="" and itemY~=textY then
            self.context.theme.Write(list,stateText,itemTextX,itemY+fontHeight+2,UIFont.Small,palette.text,stateSize)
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

    function root:sendTrade(command, payload, composer)
        if self.pendingTrade then return end
        tradeRequestId = (tradeRequestId % 2147483646) + 1
        payload.tradeRequestId = tradeRequestId
        local request = { id = tradeRequestId, command = command, payload = payload,
            composer = composer and self.composerPanel or nil, sentAt = nowMs() }
        self.pendingTrade = request
        if composer then self.composerStatus = nil end
        local sent = self.context.actions.Send(command, payload)
        -- Single player may already have delivered the reply synchronously.
        if not sent and self.pendingTrade == request then
            self.pendingTrade = nil
            if composer then self.composerStatus = text("TradeRequestSendFailed") end
        end
        self:updateComposerState()
        self:updateDetailState(false)
    end

    function root:onTradeResult(result)
        local pending = self.pendingTrade
        if not pending or result.action ~= pending.command or tonumber(result.tradeRequestId) ~= pending.id then return end
        self.pendingTrade = nil
        local succeeded = tradeSuccessMessages[pending.command][result.key] == true
        if succeeded then
            self.selectFirstMarketRow = true
        end
        if pending.composer and pending.composer == self.composerPanel then
            self.composerStatus = text(result.key, unpackArgs(result.params or {}))
            if succeeded then
                self.refreshComposerAfterPublish = true
            end
        end
        self:updateComposerState()
        self:updateDetailState(false)
    end

    function root:performMarketAction(row, requestedAmount)
        if row == nil or row.ref == nil or self:isRowExpired(row) then return end
        if row.kind == "listing" and row.isMine ~= true and row.canBuy ~= true then return end
        if row.isMine == true then
            self:sendTrade(row.kind == "listing" and "CancelTrade" or "CancelBuyOrder", { id = row.ref.id })
        else
            local amount = positiveInteger(requestedAmount, 1, row.amount)
            self:sendTrade(row.kind == "listing" and "BuyTrade" or "FulfillBuyOrder", { id = row.ref.id, amount = amount })
        end
    end

    function root:submitComposer()
        if self.pendingTrade or self.refreshComposerAfterPublish then return end
        local candidate = self.selectedCandidate
        local price = tradePrice(self.composerPrice:getText())
        local amount = tonumber(self.composerAmount:getText())
        if candidate == nil or not price or not amount or amount ~= math.floor(amount)
                or amount < 1 or amount > self:composerMaximum() then return end
        if self.mode == "sell" then
            if integer(candidate.itemId) <= 0 then return end
            local listing = self.restockListing
            self:sendTrade("ListItem", { itemId = candidate.itemId, amount = amount, price = price,
                confirmRestock = true, existingListingId = listing and listing.ref.id or nil }, true)
        else
            local fullType = tostring(candidate.fullType or "")
            if fullType == "" then return end
            self:sendTrade("CreateBuyOrder", { item = fullType, amount = amount, price = price }, true)
        end
    end

    function root:refresh(domains)
        domains=domains or {full=true}
        if domains.full~=true and domains.trades~=true and domains.player~=true then return end
        self:buildControls()
        if domains.full or domains.trades then self:rebuildMarketList() end
        if domains.player and self.composerPanel and self.mode == "sell" and not self.refreshComposerAfterPublish then
            self.saleInventoryStamp = nil
            self:loadSaleCandidates(true)
            self:rebuildCandidateList(false)
        end
    end

    function root:activate(params)
        self.active = true
        YeseMarket.ActiveTradePage = self
        self:setVisible(true)
        self:buildControls()
        self.selectedMarketRow = nil
        self.selectedCandidate = nil
        self.marketPage = 1
        self:requestTradePage()
    end

    function root:deactivate()
        self.active = false
        if YeseMarket.ActiveTradePage == self then YeseMarket.ActiveTradePage = nil end
        self.pagePending = nil
        self.pageQueued = nil
        self.pageInFlight = nil
        self.pendingTrade = nil
        self:closeComposer()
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

    function root:layoutCategoryRail()
        local rail = self.categoryRail
        if rail == nil then return end
        local buttons = self.categoryButtons
        local catH = math.max(28, tonumber(rail.buttonHeight) or 34)
        local catGap = math.max(2, tonumber(rail.buttonGap) or 4)
        local topPad = math.max(2, tonumber(rail.topPad) or 4)
        local count = #buttons
        local contentH = topPad * 2 + (count > 0 and (count * catH + (count - 1) * catGap) or 0)
        local viewportH = math.max(1, rail.height or 1)
        local overflow = math.max(0, contentH - viewportH)
        rail.contentHeight = contentH
        rail.scrollOffset = math.max(0, math.min(overflow, tonumber(rail.scrollOffset) or 0))
        local barW = overflow > 0 and (context.theme.Metrics.ScrollBarWidth + 2) or 0
        local btnW = math.max(1, (rail.width or 1) - 6 - barW)
        for i, b in ipairs(buttons) do
            local y = topPad + (i - 1) * (catH + catGap) - rail.scrollOffset
            b:setX(3)
            b:setY(y)
            b:setWidth(btnW)
            b:setHeight(catH)
            b:setVisible(y + catH > 0 and y < viewportH)
        end
        if rail.vscroll and rail.vscroll.refresh then
            rail.vscroll:refresh()
        end
    end

    function root:relayout(rect)
        if rect==nil then return end
        self:setX(rect.x);self:setY(rect.y);self:setWidth(rect.w);self:setHeight(rect.h)
        self:buildControls()
        local m=context.theme.Metrics
        local pad,gap,ch=3,10,m.ControlHeight
        local topH=math.max(ch+8,40)
        local footerH=math.max(ch+8,40)
        local w=math.max(1,self.width-pad*2)
        local railW=math.min(230,math.max(158,math.floor(w*.16)))
        local rightW=math.max(220,math.floor(w*.285))
        local middleW=math.max(1,w-railW-rightW-gap*2)
        local mx=pad+railW+gap
        local rx=mx+middleW+gap
        local topY=pad
        local tableY=topY+topH+gap
        local footerY=self.height-pad-footerH
        local headerH=math.max(m.TableHeaderHeight,32)
        local listY=tableY+headerH+2
        local bottom=footerY-gap
        local rowH=math.max(m.RowHeight,m.SmallFontHeight+math.min(15,m.SmallFontHeight)+7)
        local listH=math.max(rowH,bottom-listY)
        local configuredMax=math.max(1,integer((YeseMarket.Config and YeseMarket.Config.TRADE_PAGE_SIZE_MAX)
            or (YeseMarket.Const and YeseMarket.Const.TRADE_PAGE_SIZE_MAX),50))
        local pageSize=math.max(1,math.min(20,configuredMax,math.floor(listH/rowH)))
        local function place(b,x,y,width,height)
            b:setX(x);b:setY(y);b:setWidth(math.max(1,width));b:setHeight(math.max(1,height))
        end
        local searchW=railW+math.min(80,math.floor(middleW*0.12))
        place(self.marketSearch,pad,topY,searchW,topH)
        local n=#self.marketButtons
        local tabsX=pad+searchW+gap
        local tabsW=mx+middleW-tabsX
        local bw=math.floor((tabsW-(n-1)*gap)/n)
        for i,b in ipairs(self.marketButtons) do place(b,tabsX+(i-1)*(bw+gap),topY,bw,topH) end
        place(self.mineToggle, pad+3, footerY+math.floor((footerH-ch)/2), railW-6, ch)
        self.railRect={x=pad,y=tableY,w=railW,h=math.max(1,bottom-tableY)}
        if self.categoryRail then
            place(self.categoryRail,pad+1,tableY+1,math.max(1,railW-2),math.max(1,bottom-tableY-2))
            self.categoryRail.buttonHeight=math.max(ch+10,42)
            self.categoryRail.buttonGap=5
            self.categoryRail.topPad=4
            self.categoryRail.itemStep=self.categoryRail.buttonHeight+self.categoryRail.buttonGap
            self:layoutCategoryRail()
        end
        self.marketHeaderX=mx;self.marketHeaderY=tableY;self.marketHeaderW=middleW;self.marketHeaderH=headerH
        self.marketColumns=context.primitives.ResolveTableColumns(middleW,MARKET_COLUMN_SPECS,{leftInset=8,rightInset=8,cellPadding=4})
        place(self.marketHeader,mx,tableY,middleW,headerH)
        self.marketHeader:setVisible(true)
        self.marketList.itemheight=rowH
        place(self.marketList,mx,listY,middleW,pageSize*rowH)
        self.marketList:setScrollHeight(self.marketList.height)
        self.composerListRect = {x=mx,y=tableY,w=middleW,h=bottom-tableY}
        place(self.pageRetryButton,mx+math.max(0,math.floor((middleW-180)/2)),listY+rowH,math.min(180,middleW),ch)
        local step=math.max(20,math.min(ch,math.floor((middleW-100)/9)-2))
        local start=mx+math.max(0,middleW-(step+2)*9)
        local pagerY=footerY+math.floor((footerH-ch)/2)
        place(self.previousPage,start,pagerY,step,ch)
        for i,b in ipairs(self.pageButtons) do place(b,start+i*(step+2),pagerY,step,ch) end
        place(self.nextPage,start+8*(step+2),pagerY,step,ch)
        self.pageCountX=mx;self.pageCountY=footerY+math.floor((footerH-m.SmallFontHeight)/2)
        self.pageCountW=math.max(1,start-mx-4)
        self.detailRect={x=rx,y=topY,w=rightW,h=math.max(1,bottom-topY)}
        local innerX=rx+12
        local innerW=rightW-24
        local confirmH=math.max(ch+6,38)
        local confirmY=bottom-confirmH-12
        local amountY=confirmY-ch-12
        local small=math.min(ch,math.floor(innerW/6))
        local maxW=math.max(40,math.floor(innerW*0.24))
        place(self.detailMinus,innerX,amountY,small,ch)
        place(self.detailAmount,innerX+small+4,amountY,math.max(1,innerW-small*2-maxW-12),ch)
        place(self.detailPlus,self.detailAmount:getRight()+4,amountY,small,ch)
        place(self.detailMaximum,self.detailPlus:getRight()+4,amountY,maxW,ch)
        place(self.detailConfirm,innerX,confirmY,innerW,confirmH)
        place(self.detailSellOwn,innerX,amountY,innerW,ch)
        local pubW=math.floor((rightW-gap)/2)
        place(self.publishSell,rx,footerY,pubW,footerH)
        place(self.publishBuy,rx+pubW+gap,footerY,rightW-pubW-gap,footerH)
        self.detailAmountY=amountY
        local sizeChanged = self.marketPageSize ~= pageSize
        self.marketPageSize = pageSize
        self:layoutComposer()
        self:updateMarketControls()
        self:updateDetailState(false)
        if sizeChanged and self.active then
            self.marketPage = 1
            if self.composerPanel then self:rebuildCandidateList(false) end
            self:requestTradePage()
        end
    end

    function root:prerender()
        local rail, detail = self.railRect, self.detailRect
        if rail and detail then
            fillRect(self,rail.x+rail.w+4,rail.y,1,rail.h,MARKET_SKIN.line,.65)
            fillRect(self,detail.x-5,detail.y,1,detail.h,MARKET_SKIN.line,.65)
        end
    end

    function root:renderMarketHeader(header)
        if not self.marketColumns or not self.marketColumns.valid then return end
        local c=context.theme.Colors
        local p=context.primitives
        local font=UIFont.Small
        local h=context.theme.Metrics.SmallFontHeight
        local y=p.TableContentY(0,header.height,h)
        local hover=header:isMouseOver() and header:sortFieldAt(header:getMouseX(),header:getMouseY()) or nil
        local accent=marketAccent(self.marketFilter)
        for _,spec in ipairs(SORT_HEADERS) do
            local col=self.marketColumns.byKey[spec.key]
            local asc=spec.sort and self.marketSort==spec.key.."Asc"
            local desc=spec.sort and self.marketSort==spec.key.."Desc"
            local color=(asc or desc or hover==spec.key) and accent.text or c.TextMuted
            local width=math.max(0,col.contentRight-col.contentLeft)
            local reserve=spec.sort and 10 or 0
            local title=p.FitText(text(spec.label),font,math.max(0,width-reserve))
            local titleW=measureText(font,title)
            local x=p.TableContentX(col,titleW+reserve,spec.align or "center")
            header:drawText(title,x,y,color.r,color.g,color.b,1,font)
            if spec.sort and width>=10 then
                local ax=x+titleW+6
                local ay=math.floor(header.height/2)
                drawSortArrow(header,ax,ay-4,true,asc and accent.text or c.TextMuted,asc and 1 or .48)
                drawSortArrow(header,ax,ay+1,false,desc and accent.text or c.TextMuted,desc and 1 or .48)
            end
            if spec.key~="expiry" then
                fillRect(header,col.right,7,1,header.height-14,MARKET_SKIN.line,.55)
            end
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
        local iconH=math.min(96,math.max(24,math.floor(r.h*0.17)))
        fillRect(self,x,y+iconH+9,w,1,MARKET_SKIN.line,.55)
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
        y=y+iconH+20
        if row.stateText and row.stateText~="" then
            label(row.stateText,y,c.Action)
            y=y+m.SmallFontHeight+5
            local ref=row.ref
            local current=optionalStateNumber(ref.itemStateCurrent)
            local maximum=optionalStateNumber(ref.itemStateMaximum)
            if ref.itemStateKind=="durability" and current and maximum and maximum>0 then
                fillRect(self,x,y,w,6,MARKET_SKIN.background,1)
                fillRect(self,x,y,w*math.max(0,math.min(1,current/maximum)),6,MARKET_SKIN.buy.edge,1)
                borderRect(self,x,y,w,6,MARKET_SKIN.line,.8)
                y=y+13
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
            fillRect(self,x,y+lh-2,w,1,MARKET_SKIN.line,.46)
            y=y+lh
        end
        field(row.kind=="buyOrder" and "TradeBuyer" or "TradeSeller",row.trader)
        field("TradeFieldAmount",row.amount)
        field("TradeFieldPrice",row.price,true)
        if not row.isMine then field("TradeTotal",row.price*(self:detailReadAmount() or 0),true) end
        field("TradeFieldExpires",formatRemaining(row.expiresAt-self:serverNow(),text))
    end

    function root:render()
        local c=context.theme.Colors
        local p=context.primitives
        if not self.composerPanel and self.marketList and #self.marketList.items==0 then
            local msg=self.pagePending and text("TradePageLoading") or (not self.pageError and text("TradeMarketEmptyTitle") or "")
            self:drawText(p.FitText(msg,UIFont.Small,math.max(0,self.marketList.width-20)),
                self.marketList.x+10,self.marketList.y+10,c.TextMuted.r,c.TextMuted.g,c.TextMuted.b,1,UIFont.Small)
        end
        if self.pageCountX then
            local _, _, total = self:displayedPage()
            local v=p.FitText(text("TradePageCount",total),UIFont.Small,self.pageCountW)
            self:drawText(v,self.pageCountX,self.pageCountY,c.TextMuted.r,c.TextMuted.g,c.TextMuted.b,1,UIFont.Small)
        end
        if not self.composerPanel then self:renderDetail() end
    end

    function root:update()
        if not self.active then return end
        local pending = self.pendingTrade
        if pending and nowMs() - pending.sentAt >= MARKET_REQUEST_TIMEOUT_MS then
            self.pendingTrade = nil
            if pending.composer and pending.composer == self.composerPanel then
                self.composerStatus = text("TradeRequestTimedOut")
            elseif YeseMarket.Say then
                YeseMarket.Say(self.context.player, "TradeRequestTimedOut")
            end
            self:requestTradePage()
            self:updateComposerState()
        end
        if self.refreshComposerAfterPublish and self.composerPanel then
            self.refreshComposerAfterPublish = nil
            if self.mode == "sell" then self:loadSaleCandidates(true) end
            self.composerAmount:setText("1")
            self.composerPrice:setText(self.restockListing and tostring(self.restockListing.price) or "")
            self.candidatePage = 1
            self:rebuildCandidateList(true)
        end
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
        if self.composerPanel and self.mode=="sell" and self:loadSaleCandidates(false) then self:rebuildCandidateList() end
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
