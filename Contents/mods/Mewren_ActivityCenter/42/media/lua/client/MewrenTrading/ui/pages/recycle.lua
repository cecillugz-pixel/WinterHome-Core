require "ISUI/ISPanel"
require "MewrenTrading/managed_catalog"
require "MewrenTrading/ui/primitives"
require "MewrenTrading/ui/page_registry"

YeseMarket = YeseMarket or {}
YeseMarket.UIPageRecycle = YeseMarket.UIPageRecycle or {}

local Page = YeseMarket.UIPageRecycle

local function texture(name)
    if getTexture == nil then return nil end
    local ok, value = pcall(function()
        return getTexture("media/textures/ui/" .. tostring(name or ""))
    end)
    if ok then return value end
    return nil
end

local TREND_ICON_SIZE = 32
local TREND_ICON_GAP = 4
local CURRENCY_ICON_SIZE = 18
local CURRENCY_ICON_GAP = 4
local VISIBLE_RECYCLE_ROWS = 10
local TREND_TEXTURES = {
    up = texture("trend_up.png"),
    down = texture("trend_down.png"),
}

local RECYCLE_COLUMN_SPECS = {
    { key = "item", minWidth = 136, weight = 68, leftPadding = 10, rightPadding = 8 },
    { key = "price", minWidth = 112, weight = 32, leftPadding = 8, rightPadding = 12 },
}

local function localize(context, key, ...)
    if context ~= nil and context.text ~= nil then
        return context.text(key, ...)
    end
    return "IGUI_YeseMarket_" .. tostring(key)
end

local function nowTimestamp()
    if getTimestamp == nil then return 0 end
    local ok, value = pcall(function() return getTimestamp() end)
    return ok and math.max(0, math.floor(tonumber(value) or 0)) or 0
end

local function quotaCountdown(quota, playerState)
    if type(quota) ~= "table" or quota.enabled ~= true then return nil end
    local resetAt = math.max(0, math.floor(tonumber(quota.resetAt) or 0))
    local offset = tonumber(playerState and playerState.serverTimeOffset)
    local now = offset ~= nil and nowTimestamp() + offset or math.floor(tonumber(playerState and playerState.serverNow) or 0)
    local seconds = math.max(0, resetAt - now)
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local remainingSeconds = seconds % 60
    return math.max(0, math.floor(tonumber(quota.remaining) or 0)), string.format("%02d:%02d:%02d", hours, minutes, remainingSeconds)
end

local function initialiseChild(parent, child)
    child:initialise()
    child:instantiate()
    parent:addChild(child)
    return child
end

local function safeFullType(item)
    if item == nil or item.getFullType == nil then
        return ""
    end
    local ok, value = pcall(function()
        return item:getFullType()
    end)
    if ok and value ~= nil then
        return tostring(value)
    end
    return ""
end

local function recycleItemValue(unitPrice, item)
    local weight = 1
    if item ~= nil and item.getActualWeight ~= nil then
        local ok, value = pcall(function()
            return item:getActualWeight()
        end)
        if ok then
            weight = value
        end
    end
    return YeseMarket.ManagedCatalog.RecycleItemValue(unitPrice, weight)
end

local function rowFullType(row)
    return tostring(row and (row.item or row.fullType or row.id) or "")
end

local function rowPrice(row)
    local price = math.floor(tonumber(row and (row.price or row.recyclePrice)) or 0)
    if price < 0 then
        return 0
    end
    return price
end

local function rowTrend(row)
    local trend = tostring(row and row.recycleTrend or "")
    if trend == "up" or trend == "down" or trend == "flat" then
        return trend
    end
    return nil
end

local function resolveScriptItem(fullType)
    local manager = getScriptManager and getScriptManager() or nil
    if manager == nil or fullType == "" then
        return nil
    end
    local ok, definition = pcall(function()
        return manager:getItem(fullType)
    end)
    if ok then
        return definition
    end
    return nil
end

local function resolveDisplayName(definition)
    if definition ~= nil and definition.getDisplayName ~= nil then
        local ok, value = pcall(function()
            return definition:getDisplayName()
        end)
        if ok and value ~= nil and tostring(value) ~= "" then
            return tostring(value)
        end
    end
    return nil
end

local function resolveTexture(definition)
    if definition == nil or definition.getNormalTexture == nil then
        return nil
    end
    local ok, texture = pcall(function()
        return definition:getNormalTexture()
    end)
    if ok then
        return texture
    end
    return nil
end

local function configuredRecycleRows(snapshot)
    local configured = snapshot and snapshot.recycleGoods or nil
    local rows = {}
    if type(configured) ~= "table" then
        return rows
    end

    for i = 1, #configured do
        local source = configured[i]
        local fullType = rowFullType(source)
        local price = rowPrice(source)
        if fullType ~= "" and price > 0 then
            local definition = resolveScriptItem(fullType)
            local name = resolveDisplayName(definition)
            local texture = resolveTexture(definition)
            if name ~= nil and texture ~= nil then
                rows[#rows + 1] = {
                    fullType = fullType,
                    name = name,
                    price = price,
                    recycleTrend = rowTrend(source),
                    texture = texture,
                }
            end
        end
    end
    return rows
end

local function callBoolean(target, methodName)
    if target == nil or target[methodName] == nil then
        return false
    end
    local ok, value = pcall(function()
        return target[methodName](target)
    end)
    return ok and value == true
end

local function isEquippedOrAttached(player, item)
    if player == nil or item == nil then
        return true
    end
    if player.getPrimaryHandItem ~= nil then
        local ok, value = pcall(function()
            return player:getPrimaryHandItem()
        end)
        if ok and value == item then
            return true
        end
    end
    if player.getSecondaryHandItem ~= nil then
        local ok, value = pcall(function()
            return player:getSecondaryHandItem()
        end)
        if ok and value == item then
            return true
        end
    end
    if player.isEquipped ~= nil then
        local ok, value = pcall(function()
            return player:isEquipped(item)
        end)
        if ok and value == true then
            return true
        end
    end
    if callBoolean(item, "isEquipped") or callBoolean(item, "isAttached") then
        return true
    end
    if item.getAttachedSlot ~= nil then
        local ok, slot = pcall(function()
            return item:getAttachedSlot()
        end)
        if ok and slot ~= nil and tonumber(slot) ~= -1 then
            return true
        end
    end
    return false
end

local function isRotten(item)
    return callBoolean(item, "isRotten") or callBoolean(item, "IsRotten")
end

local function isNonEmptyContainer(item)
    if item == nil or item.getInventory == nil then
        return false
    end
    local ok, inventory = pcall(function()
        return item:getInventory()
    end)
    if not ok or inventory == nil then
        return false
    end
    if inventory.isEmpty ~= nil then
        local emptyOk, empty = pcall(function()
            return inventory:isEmpty()
        end)
        if emptyOk then
            return empty ~= true
        end
    end
    if inventory.getItems ~= nil then
        local itemsOk, items = pcall(function()
            return inventory:getItems()
        end)
        if itemsOk and items ~= nil and items.size ~= nil then
            local sizeOk, size = pcall(function()
                return items:size()
            end)
            if sizeOk then
                return (tonumber(size) or 0) > 0
            end
        end
    end
    return false
end

local function maxRecycleAmount()
    local constants = YeseMarket.Const or {}
    local amount = math.floor(tonumber(constants.MAX_RECYCLE_AMOUNT) or 100)
    if amount < 1 then
        return 1
    end
    return amount
end

local function estimateRecycleTotal(player, rows)
    if player == nil or player.getInventory == nil then
        return 0
    end

    local total = 0
    local recycled = 0
    local maximum = maxRecycleAmount()
    local processed = {}
    for i = 1, #rows do
        local row = rows[i]
        local fullType = row.fullType
        if fullType ~= "" and processed[fullType] ~= true then
            processed[fullType] = true
            local items = YeseMarket.FindRecycleInventoryItems and YeseMarket.FindRecycleInventoryItems(player, fullType, maximum) or {}
            for _, item in ipairs(items) do
                if recycled >= maximum then
                    return total
                end
                if item ~= nil and safeFullType(item) == fullType
                    and not isEquippedOrAttached(player, item)
                    and not isRotten(item)
                    and not isNonEmptyContainer(item) then
                    total = total + recycleItemValue(row.price, item)
                    recycled = recycled + 1
                end
            end
        end
    end
    return total
end

local function drawRecycleCell(list, y, item, primitives, columns)
    local nextY = y + list.itemheight
    local viewportY = y + (list:getYScroll() or 0)
    if viewportY + list.itemheight < 0 or viewportY >= list.height then
        return nextY
    end

    local row = item and item.item or nil
    if row == nil then
        return nextY
    end

    local theme = YeseMarket.UITheme
    local colors = YeseMarket.UITheme.Colors
    local itemCell = columns and columns.byKey and columns.byKey.item or nil
    local priceCell = columns and columns.byKey and columns.byKey.price or nil
    if columns == nil or columns.valid ~= true or itemCell == nil or priceCell == nil then
        return nextY
    end
    local compact = list.itemheight <= 50
    local rowGap = compact and 4 or 6
    local cardX = columns.left
    local cardY = y + math.floor(rowGap / 2)
    local cardWidth = math.max(0, columns.right - columns.left)
    local cardHeight = math.max(0, list.itemheight - rowGap)
    theme.DrawRoundedSurface(list, cardX, cardY, cardWidth, cardHeight, {
        fill = colors.PanelRaised,
        alpha = 0.72,
        border = colors.BorderSoft,
        borderAlpha = 0.78,
        radius = theme.Metrics.Radius,
    })

    local iconSize = math.min(compact and 32 or 40,math.max(0,cardHeight-4))
    local itemWidth = math.max(0, itemCell.contentRight - itemCell.contentLeft)
    local drawItemIcon = row.texture ~= nil and itemWidth >= iconSize
    local nameGap = drawItemIcon and 12 or 0
    local nameWidth = math.max(0, itemWidth - (drawItemIcon and iconSize or 0) - nameGap)
    local fittedName = primitives.FitText(row.name, UIFont.Small, nameWidth)
    primitives.SetRowTooltip(item, row.name, fittedName)
    local itemX = primitives.TableContentX(itemCell, itemWidth, "left")
    local iconX = itemX
    local iconY = primitives.TableContentY(cardY, cardHeight, iconSize)
    if drawItemIcon then
        list:drawTextureScaledAspect(row.texture, iconX, iconY, iconSize, iconSize, 1, 1, 1, 1)
    end

    local textManager = getTextManager and getTextManager() or nil
    local textHeight = textManager ~= nil and textManager:getFontHeight(UIFont.Small) or 16
    local textY = primitives.TableContentY(cardY, cardHeight, textHeight)
    if nameWidth > 0 then
        local nameX = itemX + (drawItemIcon and iconSize + nameGap or 0)
        list:drawText(fittedName, nameX, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
    end

    local priceWidth = math.max(0, priceCell.contentRight - priceCell.contentLeft)
    local trendTexture = TREND_TEXTURES[row.recycleTrend]
    local trendIconSize=math.min(TREND_ICON_SIZE,math.max(0,cardHeight-2))
    local drawTrend = trendTexture ~= nil
        and priceWidth >= CURRENCY_ICON_SIZE + CURRENCY_ICON_GAP + TREND_ICON_GAP + trendIconSize + 1
    local trendWidth = drawTrend and (TREND_ICON_GAP + trendIconSize) or 0
    local priceValueWidth = math.max(0, priceWidth - CURRENCY_ICON_SIZE - CURRENCY_ICON_GAP - trendWidth)
    if priceWidth >= CURRENCY_ICON_SIZE + CURRENCY_ICON_GAP then
        local fittedPrice = primitives.FitText(row.price, UIFont.Small, priceValueWidth)
        local valueWidth = textManager ~= nil and textManager:MeasureStringX(UIFont.Small, fittedPrice) or 0
        local currencyWidth = CURRENCY_ICON_SIZE + CURRENCY_ICON_GAP + valueWidth
        local groupWidth = currencyWidth + trendWidth
        local groupX = primitives.TableContentX(priceCell, groupWidth, "center")
        local groupHeight = drawTrend and math.max(textHeight, trendIconSize) or textHeight
        local groupY = primitives.TableContentY(cardY, cardHeight, groupHeight)
        local priceTextY = groupY + math.floor((groupHeight - textHeight) / 2)
        local drawnCurrencyWidth = primitives.DrawCurrencyValue(list, fittedPrice, groupX, priceTextY, {
            align = "left",
            font = UIFont.Small,
            color = colors.Currency,
            iconSize = CURRENCY_ICON_SIZE,
            gap = CURRENCY_ICON_GAP,
        })
        if drawTrend then
            local trendX = groupX + drawnCurrencyWidth + TREND_ICON_GAP
            local trendY = groupY + math.floor((groupHeight - trendIconSize) / 2)
            list:drawTextureScaled(trendTexture, trendX, trendY,
                trendIconSize, trendIconSize, 1, 1, 1, 1)
        end
    end
    return nextY
end

local function createRoot(context)
    local primitives = YeseMarket.UIPrimitives
    local colors = YeseMarket.UITheme.Colors
    local root = ISPanel:new(0, 0, 10, 10)
    root.background = false
    root.border = false
    root.context = context
    root.active = false
    root.rows = {}
    root.estimatedTotal = 0
    root.recycleQuota = nil
    root.recycleQuotaPlayerState = nil
    root.compact = false
    root:initialise()
    root:instantiate()

    root.listCard = initialiseChild(root, primitives.CreateCard(0, 0, 10, 10, {}))
    root.list=initialiseChild(root,primitives.CreateList(0,0,10,10))
    root.list.itemheight=60
    root.list.backgroundColor.a=0;root.list.borderColor.a=0
    root.list:setOnMouseDownFunction(root.list,function(target) target.selected=0 end)
    root.list.doDrawItem=function(list,y,entry)
        local nextY=y+list.itemheight
        local visibleY=y+(list:getYScroll() or 0)
        if visibleY+list.itemheight<=0 or visibleY>=list.height then return nextY end
        local mouseX=list.getMouseX and list:getMouseX() or -1
        entry.tooltip=nil
        for index,cell in ipairs(entry.item.cells) do
            local columns=list.recycleColumns[index]
            drawRecycleCell(list,y,cell,context.primitives,columns)
            if columns and mouseX>=columns.left and mouseX<columns.right then entry.tooltip=cell.tooltip end
        end
        return nextY
    end
    -- One native list row contains both item/price pairs, so every scroll input
    -- has exactly one offset and both sides always move together.
    primitives.AttachVerticalScroll(root.list,{
        getContentHeight=function(list) return #list.items*list.itemheight end,
        getViewportHeight=function(list) return list.height end,
    })

    root.recycleAllButton = initialiseChild(root, primitives.CreateButton(0, 0, 10, 38,
        localize(root.context, "RecycleAllToday"), root, function(target)
            if target.estimatedTotal <= 0 then
                return
            end
            if target.context and target.context.actions and target.context.actions.Send then
                target.context.actions.Send("RecycleAllToday", {})
            end
        end, "primary"))

    function root:prerender()
        ISPanel.prerender(self)
    end

    function root:render()
        ISPanel.render(self)
        -- One compact row identifies the list and displays its full value.
        local card = self.listCard
        if card.height > self.summaryRowHeight and card.width > 0 then
            local right = card.x+card.width-12
            local valueSize, iconSize, iconGap = 19.8,19.8,4
            local theme = self.context.theme
            local manager = getTextManager()
            local valueText = tostring(self.estimatedTotal or 0)
            local zoom = theme.TextZoom(UIFont.Small,valueSize)
            local amountWidth = manager:MeasureStringX(UIFont.Small,valueText)*zoom+iconSize+iconGap
            local captionZoom = theme.TextZoom(UIFont.Small,18)
            local third = math.max(0,(card.width-24)/3)
            if amountWidth > third then
                valueSize = math.max(8,valueSize*math.max(0,third-8)/math.max(1,amountWidth))
                iconSize = valueSize
                zoom = theme.TextZoom(UIFont.Small,valueSize)
                amountWidth = manager:MeasureStringX(UIFont.Small,valueText)*zoom+iconSize+iconGap
            end
            local caption = primitives.FitText(localize(self.context,"Recycle_CurrentTotal"),UIFont.Small,
                math.max(0,third-amountWidth-8)/captionZoom)
            local captionWidth = manager:MeasureStringX(UIFont.Small,caption)*captionZoom
            local amountY = card.y+math.floor((self.summaryRowHeight-valueSize)/2)
            theme.DrawPageHeading(self,localize(self.context,"Recycle_TodayGoods"),
                {x=card.x+12,y=card.y+math.floor((self.summaryRowHeight-22)/2),width=third-12})
            local quota = self.recycleQuota
            local quotaText
            if type(quota)=="table" and quota.enabled==true then
                if quota.available==false then quotaText=localize(self.context,"State_Loading")
                else quotaText=string.format(localize(self.context,"Recycle_QuotaRemaining"),math.max(0,math.floor(tonumber(quota.remaining) or 0))) end
            elseif type(quota)~="table" and tonumber((YeseMarket.Const or {}).RECYCLE_REAL_DAY_LIMIT or 0)>0 then
                quotaText=localize(self.context,"State_Loading")
            else quotaText=localize(self.context,"Recycle_QuotaUnlimited") end
            quotaText=primitives.FitText(quotaText,UIFont.Small,math.max(0,third-12)/captionZoom)
            theme.Write(self,quotaText,card.x+card.width/2,card.y+(self.summaryRowHeight-18)/2,
                UIFont.Small,colors.TextMuted,18,"center")
            theme.Write(self,caption,right-amountWidth-8-captionWidth,card.y+(self.summaryRowHeight-18)/2,
                UIFont.Small,colors.Currency,18)
            primitives.DrawCurrencyValue(self,valueText,right,amountY,{align="right",font=UIFont.Small,
                fontSize=valueSize,iconSize=iconSize,gap=iconGap,color=colors.Currency})
        end
        -- A configured quota still has its original meaning, but no longer
        -- occupies another header. Its details are available on hover.
        local quotaVisible = type(self.recycleQuota)=="table" and self.recycleQuota.enabled==true
            and self.recycleQuota.available~=false
        local tooltip = nil
        if quotaVisible then
            local remaining,countdown = quotaCountdown(self.recycleQuota,self.recycleQuotaPlayerState)
            if remaining~=nil then tooltip = localize(self.context,"Recycle_QuotaRemaining",remaining)
                .."\n"..localize(self.context,"Recycle_QuotaRefresh",countdown) end
        end
        if self.recycleAllButton.tooltip~=tooltip then self.recycleAllButton:setTooltip(tooltip) end

        local list=self.list
        for _,columns in ipairs(self.recycleColumns or {}) do
            if self.listCard.height > 58 and list.width > 0 then
                local headerY = list.y - 25
                local itemCell = columns and columns.byKey and columns.byKey.item or nil
                local priceCell = columns and columns.byKey and columns.byKey.price or nil
                local textManager = getTextManager and getTextManager() or nil
                local headerHeight = textManager ~= nil and textManager:getFontHeight(UIFont.Small) or 16
                local headerTextY = primitives.TableContentY(headerY, 20, headerHeight)
                if columns ~= nil and columns.valid == true and itemCell ~= nil and priceCell ~= nil then
                    local itemWidth = math.max(0, itemCell.contentRight - itemCell.contentLeft)
                    local itemText = primitives.FitText(localize(self.context, "Recycle_ListItem"),
                        UIFont.Small, itemWidth)
                    local itemTextWidth = textManager ~= nil
                        and textManager:MeasureStringX(UIFont.Small, itemText) or 0
                    local itemHeaderX = list.x
                        + primitives.TableContentX(itemCell, itemTextWidth, "left")
                    self:drawText(itemText, itemHeaderX, headerTextY,
                        colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)

                    local priceWidth = math.max(0, priceCell.contentRight - priceCell.contentLeft)
                    local priceText = primitives.FitText(localize(self.context, "Recycle_ListPrice"),
                        UIFont.Small, priceWidth)
                    local priceTextWidth = textManager ~= nil
                        and textManager:MeasureStringX(UIFont.Small, priceText) or 0
                    local priceHeaderX = list.x
                        + primitives.TableContentX(priceCell, priceTextWidth, "center")
                    self:drawText(priceText, priceHeaderX, headerTextY,
                        colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
                end
            end
        end
    end

    function root:updateRecycleColumns()
        local list=self.list
        local metrics=self.context.theme.Metrics
        for _,entry in ipairs(list.items) do entry.height=list.itemheight end
        list:setScrollHeight(#list.items*list.itemheight)
        local overflow=#list.items>VISIBLE_RECYCLE_ROWS
        local gap=self.compact and 8 or 12
        local reserved=overflow and (metrics.ScrollBarWidth or 0) or 0
        local groupWidth=math.max(0,math.floor((list.width-reserved-gap)/2))
        local groups={}
        for index=1,2 do
            local offset=(index-1)*(groupWidth+gap)
            local group=self.context.primitives.ResolveTableColumns(groupWidth,RECYCLE_COLUMN_SPECS,{
                leftInset=4,rightInset=4,gap=0,
            })
            group.left=group.left+offset;group.right=group.right+offset
            for _,cell in ipairs(group.columns) do
                for _,key in ipairs({"left","right","center","contentLeft","contentRight"}) do cell[key]=cell[key]+offset end
            end
            groups[index]=group
        end
        list.recycleColumns=groups;self.recycleColumns=groups
        if list.vscroll then list.vscroll:refresh() end
    end

    function root:activate(params)
        self.active = true
        self:setVisible(true)
        self:refresh({ full = true })
    end

    function root:deactivate()
        self.active = false
        self.list.selected=0
        self:setVisible(false)
    end

    function root:refresh(domains)
        domains = domains or { full = true }
        if domains.full ~= true and domains.shared ~= true and domains.player ~= true
                and domains.inventory ~= true then
            return
        end
        local snapshot = nil
        if self.context ~= nil and self.context.store ~= nil and self.context.store.Snapshot ~= nil then
            snapshot = self.context.store.Snapshot(self.context.player)
        end
        self.rows = configuredRecycleRows(snapshot)
        self.estimatedTotal = estimateRecycleTotal(self.context and self.context.player or nil, self.rows)
        self.recycleQuotaPlayerState = snapshot and snapshot.player or nil
        self.recycleQuota = self.recycleQuotaPlayerState and self.recycleQuotaPlayerState.recycleQuota or nil

        local list=self.list
        list:clear()
        for i=1,#self.rows,2 do
            local cells={{item=self.rows[i]}}
            if self.rows[i+1] then cells[2]={item=self.rows[i+1]} end
            list:addItem(self.rows[i].name,{cells=cells})
        end
        list.selected=0;list.smoothScrollTargetY=nil;list.smoothScrollY=nil
        list:setYScroll(0)
        self:updateRecycleColumns()
        self.recycleAllButton:setEnable(self.estimatedTotal > 0)
    end

    function root:relayout(rect)
        if type(rect) ~= "table" then
            return
        end
        self:setX(tonumber(rect.x) or 0)
        self:setY(tonumber(rect.y) or 0)
        self:setWidth(math.max(0, tonumber(rect.w) or 0))
        self:setHeight(math.max(0, tonumber(rect.h) or 0))

        local compact = self.width < 780 or self.height < 560
        local metrics = self.context.theme.Metrics
        local gap = compact and 8 or 12
        self.compact = compact
        self.summaryRowHeight = 40
        local buttonHeight = math.min(metrics.ControlHeight or 32,self.height)
        local buttonY = math.max(0,self.height-buttonHeight)
        local contentTop = 0
        local cardHeight = math.max(0,buttonY-gap)

        self.listCard:setX(0)
        self.listCard:setY(contentTop)
        self.listCard:setWidth(self.width)
        self.listCard:setHeight(cardHeight)
        self.listCard:setVisible(cardHeight > 0 and self.width > 0)

        local listX = math.min(12, self.width)
        local listHeaderSpace = self.summaryRowHeight + math.max(28,metrics.SmallFontHeight+8)
        local listY = math.min(buttonY, contentTop + listHeaderSpace)
        local innerWidth=math.max(0,self.width-listX*2)
        local availableHeight=math.max(0,contentTop+cardHeight-listY-10)
        local rowHeight=math.max(1,math.floor(availableHeight/VISIBLE_RECYCLE_ROWS))
        local listHeight=math.min(availableHeight,rowHeight*VISIBLE_RECYCLE_ROWS)
        local list=self.list
        list:setX(listX);list:setY(listY)
        list:setWidth(innerWidth);list:setHeight(listHeight)
        list.itemheight=rowHeight
        list:setVisible(listHeight>0 and innerWidth>0)
        list:setYScroll(0)
        self:updateRecycleColumns()

        self.recycleAllButton:setX(0)
        self.recycleAllButton:setY(buttonY)
        self.recycleAllButton:setWidth(self.width)
        self.recycleAllButton:setHeight(buttonHeight)
    end

    function root:destroy()
        self:deactivate()
        while self.children ~= nil and #self.children > 0 do
            local child = self.children[#self.children]
            if child ~= nil then
                self:removeChild(child)
            end
        end
        self.rows = {}
        self.estimatedTotal = 0
        self.recycleQuota = nil
        self.recycleQuotaPlayerState = nil
        self.listCard = nil
        self.recycleColumns = nil
        self.list = nil
        self.recycleAllButton = nil
        self.context = nil
    end

    root:setVisible(false)
    return root
end

function Page.Create(context)
    return createRoot(context)
end

YeseMarket.UIPageRegistry.Register("recycle", Page.Create)

return Page
