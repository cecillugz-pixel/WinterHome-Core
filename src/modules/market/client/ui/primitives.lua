require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "MewrenTrading/ui/theme"
local YeseMarketUIScrollBar = require "MewrenTrading/ui/components/scroll_bar"
local YeseMarketUIFormControls = require "MewrenTrading/ui/components/form_controls"

YeseMarket = YeseMarket or {}

local Primitives = {}
YeseMarket.UIPrimitives = Primitives

local Theme = YeseMarket.UITheme
local Colors = Theme.Colors
local Metrics = Theme.Metrics
local currencyIconTexture = nil

local function currencyIcon()
    if currencyIconTexture == nil and getTexture ~= nil then
        currencyIconTexture = Theme.Texture("UI_Coin")
    end
    return currencyIconTexture
end

local function fontHeight(font)
    return Theme.FontHeight(font or UIFont.Small, 16)
end

function Primitives.GetCurrencyIcon()
    return currencyIcon()
end

function Primitives.DrawCurrencyValue(host, value, x, y, options)
    if host == nil then return 0 end
    options = options or {}
    local font = options.font or UIFont.Small
    local currencyColor = options.currency == "mew" and Colors.MewCurrency or Colors.Currency
    local color = options.color or currencyColor
    local alpha = tonumber(options.alpha) or 1
    local size = tonumber(options.fontSize)
    local zoom = size and Theme.TextZoom(font, size) or 1
    local iconSize = math.max(10, math.floor(tonumber(options.iconSize) or 18))
    local gap = math.max(2, math.floor(tonumber(options.gap) or 4))
    local valueText = tostring(value or 0)
    local manager = getTextManager and getTextManager() or nil
    local valueWidth = manager ~= nil and manager:MeasureStringX(font, valueText)*zoom or 0
    local icon = currencyIcon()
    local textY = math.floor(tonumber(y) or 0)
    local iconY = textY + math.floor(((size or fontHeight(font)) - iconSize) / 2)
    local align = tostring(options.align or "left")
    local left = math.floor(tonumber(x) or 0)
    local textX = left+iconSize+gap
    if align == "right" then
        textX = left-valueWidth
        left = textX-gap-iconSize
    end
    if icon ~= nil then
        host:drawTextureScaled(icon, left, iconY, iconSize, iconSize, alpha,
            currencyColor.r, currencyColor.g, currencyColor.b)
    end
    if size then
        Theme.Write(host,valueText,textX,textY,font,Theme.CopyColor(color,alpha),size)
    else
        host:drawText(valueText,textX,textY,color.r,color.g,color.b,alpha,font)
    end
    return valueWidth+gap+iconSize
end

-- Records the untruncated text on the list row wrapper so the vanilla
-- ISScrollingListBox:updateTooltip can show it as a hover tooltip when the
-- drawn text had to be shortened.
local function escapeTooltipText(value)
    local escaped = tostring(value or "")
    -- ISToolTip uses ISRichTextPanel, where angle brackets introduce commands.
    -- Item translations such as "沙皇改装工作室<德伦巴面包车>" are plain labels.
    escaped = escaped:gsub("<", "&lt;")
    escaped = escaped:gsub(">", "&gt;")
    return escaped
end

function Primitives.SetRowTooltip(entry, fullText, fittedText)
    if type(entry) ~= "table" then return end
    local full = tostring(fullText or "")
    if full ~= "" and tostring(fittedText or "") ~= full then
        entry.tooltip = escapeTooltipText(full)
    else
        entry.tooltip = nil
    end
end

function Primitives.FitText(value, font, width)
    local text = tostring(value or "")
    local maximumWidth = math.max(0, tonumber(width) or 0)
    local textManager = getTextManager and getTextManager() or nil
    font = font or UIFont.Small
    if textManager == nil or textManager:MeasureStringX(font, text) <= maximumWidth then
        return text
    end

    local ellipsis = "..."
    if textManager:MeasureStringX(font, ellipsis) > maximumWidth then
        return ""
    end

    local characters = {}
    for character in string.gmatch(text, ".[\128-\191]*") do
        characters[#characters + 1] = character
    end
    local low = 0
    local high = #characters
    local best = ellipsis
    while low <= high do
        local middle = math.floor((low + high) / 2)
        local candidate = table.concat(characters, "", 1, middle) .. ellipsis
        if textManager:MeasureStringX(font, candidate) <= maximumWidth then
            best = candidate
            low = middle + 1
        else
            high = middle - 1
        end
    end
    return best
end

local function geometryInteger(value, fallback)
    local number = tonumber(value)
    if number == nil then
        number = tonumber(fallback) or 0
    end
    return math.floor(number)
end

function Primitives.ResolveTableColumns(totalWidth, specs, options)
    options = type(options) == "table" and options or {}
    specs = type(specs) == "table" and specs or {}
    local width = math.max(0, geometryInteger(totalWidth, 0))
    local leftInset = math.max(0, geometryInteger(options.leftInset, 0))
    local rightInset = math.max(0, geometryInteger(options.rightInset, 0))
    local requestedGap = math.max(0, geometryInteger(options.gap, 0))
    local cellPadding = math.max(0, geometryInteger(options.cellPadding, 0))
    local count = #specs
    local layout = {
        columns = {},
        byKey = {},
        left = leftInset,
        right = math.max(leftInset, width - rightInset),
        width = width,
        gap = requestedGap,
        valid = false,
    }
    if count == 0 then
        layout.valid = true
        return layout
    end

    local innerWidth = width - leftInset - rightInset
    if innerWidth < count then
        return layout
    end
    local gap = requestedGap
    if count > 1 then
        gap = math.min(gap, math.max(0, math.floor((innerWidth - count) / (count - 1))))
    else
        gap = 0
    end
    local available = innerWidth - gap * (count - 1)
    local bases = {}
    local weights = {}
    local widths = {}
    local baseTotal = 0
    local totalWeight = 0
    for index = 1, count do
        local spec = type(specs[index]) == "table" and specs[index] or {}
        local fixedWidth = tonumber(spec.fixedWidth)
        local base
        local weight = math.max(0, tonumber(spec.weight) or 0)
        if fixedWidth ~= nil then
            base = math.max(1, math.floor(fixedWidth))
            weight = 0
        else
            base = math.max(1, geometryInteger(spec.minWidth, 1))
        end
        bases[index] = base
        weights[index] = weight
        baseTotal = baseTotal + base
        totalWeight = totalWeight + weight
    end

    if available < baseTotal then
        local remaining = available - count
        local shrinkTotal = baseTotal - count
        local assigned = 0
        for index = 1, count do
            local extra = 0
            if index == count then
                extra = remaining - assigned
            elseif shrinkTotal > 0 and remaining > 0 then
                extra = math.floor(remaining * (bases[index] - 1) / shrinkTotal)
                assigned = assigned + extra
            end
            widths[index] = 1 + math.max(0, extra)
        end
    else
        local extraAvailable = available - baseTotal
        local assignedExtra = 0
        local lastWeighted = 0
        for index = 1, count do
            if weights[index] > 0 then
                lastWeighted = index
            end
        end
        for index = 1, count do
            local extra = 0
            if totalWeight > 0 and weights[index] > 0 then
                if index == lastWeighted then
                    extra = extraAvailable - assignedExtra
                else
                    extra = math.floor(extraAvailable * weights[index] / totalWeight)
                    assignedExtra = assignedExtra + extra
                end
            end
            widths[index] = bases[index] + extra
        end
        if totalWeight <= 0 then
            widths[count] = widths[count] + extraAvailable
        end
    end

    local cursor = leftInset
    local rightLimit = width - rightInset
    for index = 1, count do
        local spec = type(specs[index]) == "table" and specs[index] or {}
        local cellRight = cursor + widths[index]
        if index == count then
            cellRight = rightLimit
        end
        local leftPadding = math.max(0, geometryInteger(spec.leftPadding, cellPadding))
        local rightPadding = math.max(0, geometryInteger(spec.rightPadding, cellPadding))
        local contentLeft = math.min(cellRight, cursor + leftPadding)
        local contentRight = math.max(contentLeft, cellRight - rightPadding)
        local key = spec.key
        if key == nil then
            key = tostring(index)
        end
        local cell = {
            key = key,
            left = cursor,
            right = cellRight,
            width = math.max(1, cellRight - cursor),
            center = cursor + math.floor((cellRight - cursor) / 2),
            contentLeft = contentLeft,
            contentRight = contentRight,
        }
        layout.columns[index] = cell
        layout.byKey[key] = cell
        cursor = cellRight + gap
    end
    layout.gap = gap
    layout.valid = true
    return layout
end

function Primitives.TableContentX(cell, contentWidth, align)
    if type(cell) ~= "table" then return 0 end
    local left = geometryInteger(cell.contentLeft, cell.left or 0)
    local right = geometryInteger(cell.contentRight, cell.right or left)
    if right < left then right = left end
    local available = right - left
    local content = math.max(0, geometryInteger(contentWidth, 0))
    if content >= available then return left end
    local maximumX = right - content
    local mode = tostring(align or "left")
    local x = left
    if mode == "right" then
        x = maximumX
    elseif mode == "center" then
        x = left + math.floor((available - content) / 2)
    end
    return math.max(left, math.min(maximumX, x))
end

function Primitives.TableContentY(rowY, rowHeight, contentHeight)
    local top = geometryInteger(rowY, 0)
    local height = math.max(0, geometryInteger(rowHeight, 0))
    local content = math.max(0, geometryInteger(contentHeight, 0))
    if content >= height then return top end
    return top + math.floor((height - content) / 2)
end

local function buttonPalette(button)
    local variant = tostring(button.variant or "muted")
    local text = Colors.White
    if button.ymNavId then text = button.ymNavActive and Colors.Currency or Colors.TextMuted
    elseif variant == "purchase" or variant == "currency" then text = Colors.Currency
    elseif variant == "danger" then text = Colors.Danger
    elseif variant == "success" or variant == "positive" then text = Colors.Success end
    if variant == "tradeSell" then text = Colors.TradeSell
    elseif variant == "tradeBuy" then text = Colors.TradeBuy end
    local quiet=variant=="muted" or variant=="neutral" or variant=="danger"
        or ((variant=="tradeSell" or variant=="tradeBuy") and button.ymTradeActive==false)
    if not button.ymNavId and not quiet and button.ymTradeActive~=true then
        text=Theme.JournalStyle.colors.Black
    end
    if button.ymCataloguePurchase then
        local hovered=button.enable~=false and button.mouseOver==true and button:isMouseOver()
        text=hovered and Theme.JournalStyle.colors.Black or Colors.Text
    end
    if button.enable==false then text=Colors.TextWeak end
    return { text = text }
end

local FoundationCard = ISPanel:derive("YeseMarketFoundationCard")

function FoundationCard:new(x, y, width, height, options)
    local o = ISPanel.new(self, x, y, width, height)
    o.options = options or {}
    o.background = false
    o.border = false
    return o
end

function FoundationCard:prerender()
    local fill = self.options.raised == true and Colors.PanelRaised or Colors.Panel
    Theme.DrawRoundedSurface(self, 0, 0, self.width, self.height, {
        fill = fill,
        border = Colors.BorderSoft,
        borderAlpha = 0.68,
        radius = Theme.Metrics.Radius,
    })
end

function FoundationCard:render()
    local title = self.options.title
    if title ~= nil and title ~= "" then
        local color = self.options.titleColor or Colors.Text
        self:drawText(tostring(title), 12, Theme.CenterTextY(0, Metrics.TableHeaderHeight, UIFont.Small),
            color.r, color.g, color.b, color.a or 1, UIFont.Small)
    end
end

local FoundationButton = ISButton:derive("YeseMarketFoundationButton")

function FoundationButton:new(x, y, width, height, title, target, onclick, variant)
    local o = ISButton.new(self, x, y, width, height, title or "", target, onclick)
    o.variant = variant or "muted"
    o.background = false
    o.displayBackground = false
    o.border = false
    o.isBorderVisible = false
    o.ymNavActive = false
    o.iconTexture = nil
    return o
end

function FoundationButton:prerender()
    if not self.ymCloseHotspot then Theme.DrawButton(self, self.variant) end
    if self.updateTooltip then self:updateTooltip() end
end

function FoundationButton:render()
    if self.ymCloseHotspot then return end
    local palette = buttonPalette(self)
    local font = self.font or UIFont.Small
    local size = math.min(tonumber(self.ymFontSize) or 18, math.max(8, self.height-8))
    local zoom = Theme.TextZoom(font, size)
    local alpha = self.enable ~= false and 1 or .42
    local color = Theme.CopyColor(palette.text, alpha)
    local textX = self.width/2
    local align = "center"
    local available = self.width-16
    if self.iconTexture then
        local iconSize=self.ymSidebar and math.min(self.height-12,tonumber(self.ymIconSize) or 23)
            or math.min(22,math.max(10,self.height-8))
        local iconX=(self.ymIconOnly or tostring(self.title or "")=="") and (self.width-iconSize)/2
            or (self.ymSidebar and (tonumber(self.ymIconInset) or 12) or 8)
        self:drawTextureScaled(self.iconTexture, iconX, (self.height-iconSize)/2, iconSize, iconSize,
            alpha, color.r, color.g, color.b)
        if not self.ymIconOnly then textX = iconX+iconSize+(self.ymSidebar and (self.ymIconGap or 12) or 7); available = self.width-textX-6; align = nil end
    end
    local title = Primitives.FitText(self.title or "", font, math.max(0, available)/zoom)
    if title ~= "" then
        self:setStencilRect(2, 0, math.max(0, self.width-4), self.height)
        Theme.Write(self, title, textX, (self.height-size)/2, font, color, size, align)
        self:clearStencilRect()
    end
end

local FoundationList = ISScrollingListBox:derive("YeseMarketFoundationList")

function Primitives.AttachVerticalScroll(host, options)
    if host.vscroll ~= nil then
        host.vscroll:detachFromParent()
    end
    local bar = YeseMarketUIScrollBar:new(host, options or {})
    bar:initialise()
    host:addChild(bar)
    host.vscroll = bar
    return bar
end

function FoundationList:new(x, y, width, height)
    local o = ISScrollingListBox.new(self, x, y, width, height)
    o.backgroundColor = Theme.CopyColor(Colors.Panel, 0)
    o.borderColor = Theme.CopyColor(Colors.Border, 0)
    o.itemheight = Metrics.RowHeight
    return o
end

function FoundationList:addScrollBars()
    Primitives.AttachVerticalScroll(self, {})
end

-- Pages replace doDrawItem with custom row painters, which drops the vanilla
-- offscreen culling in ISScrollingListBox:doDrawItem. Re-apply it here so a
-- long list only pays for the rows that are actually visible each frame.
local function culledDrawItem(original)
    return function(list, y, entry, alt)
        local height = entry and tonumber(entry.height) or nil
        if height == nil or height <= 0 then height = list.itemheight end
        local scrolledY = y + list:getYScroll()
        if (scrolledY + height < 0) or (scrolledY >= list.height) then
            return y + height
        end
        return original(list, y, entry, alt)
    end
end

function FoundationList:prerender()
    if self.vscroll ~= nil then
        self.vscroll:refresh()
    end
    local drawItem = self.doDrawItem
    if drawItem ~= nil
            and drawItem ~= ISScrollingListBox.doDrawItem
            and drawItem ~= self.ymCulledDrawItem then
        self.ymCulledDrawItem = culledDrawItem(drawItem)
        self.doDrawItem = self.ymCulledDrawItem
    end
    local compensatedY = -self:getYScroll()
    Theme.DrawRoundedSurface(self, 0, compensatedY, self.width, self.height, {
        fill = Colors.Black,
        alpha = 0.72,
        border = Colors.BorderSoft,
        borderAlpha = 0.62,
        radius = Theme.Metrics.Radius,
    })
    ISScrollingListBox.prerender(self)
end

function FoundationList:render()
    ISScrollingListBox.render(self)
end

local FoundationModal = ISPanel:derive("YeseMarketFoundationModal")

function FoundationModal:new(x, y, width, height, options)
    local o = ISPanel.new(self, x, y, width, height)
    o.options = options or {}
    o.background = false
    o.border = false
    o.ymDragging = false
    return o
end

function FoundationModal:prerender()
    Theme.DrawRoundedSurface(self, 0, 0, self.width, self.height, { surface = "Surface_Frame" })
    Theme.DrawTexture(self, "Surface_Header", 5, 5, math.max(1, self.width-10), Metrics.ModalHeaderHeight)
    local title = self.options.title
    if title ~= nil and title ~= "" then
        Theme.Write(self, Primitives.FitText(title,UIFont.Medium,(self.width-36)/Theme.TextZoom(UIFont.Medium,22)),
            18,(Metrics.ModalHeaderHeight-22)/2,UIFont.Medium,Colors.Action,22)
    end
end

function FoundationModal:render()
end

function FoundationModal:dragRoot()
    return self._yeseModalManagedRoot or self
end

function FoundationModal:clampDragRoot()
    local root = self:dragRoot()
    local core = getCore and getCore() or nil
    if root == nil or core == nil then
        return
    end
    local screenWidth = math.max(1, math.floor(tonumber(core:getScreenWidth()) or 1))
    local screenHeight = math.max(1, math.floor(tonumber(core:getScreenHeight()) or 1))
    local rootWidth = math.max(0, math.floor(tonumber(root.width) or 0))
    local rootHeight = math.max(0, math.floor(tonumber(root.height) or 0))
    local maximumX = math.max(0, screenWidth - rootWidth)
    local maximumY = math.max(0, screenHeight - rootHeight)
    root:setX(math.max(0, math.min(tonumber(root.x) or 0, maximumX)))
    root:setY(math.max(0, math.min(tonumber(root.y) or 0, maximumY)))
end

function FoundationModal:finishDrag()
    self.ymDragging = false
    local root = self:dragRoot()
    if root ~= nil and root.setCapture ~= nil and root._yeseModalCaptureActive ~= false then
        root:setCapture(true)
    end
end

function FoundationModal:onMouseDown(x, y)
    if y < 0 or y > Metrics.ModalHeaderHeight then
        return false
    end
    if self.isMouseOverChild ~= nil and self:isMouseOverChild() then
        return false
    end
    self.ymDragging = true
    local root = self:dragRoot()
    if root ~= nil and root.bringToTop ~= nil then
        root:bringToTop()
    end
    return true
end

function FoundationModal:onMouseMove(dx, dy)
    if self.ymDragging ~= true then
        return false
    end
    local root = self:dragRoot()
    if root ~= nil then
        root:setX((tonumber(root.x) or 0) + (tonumber(dx) or 0))
        root:setY((tonumber(root.y) or 0) + (tonumber(dy) or 0))
        self:clampDragRoot()
        if root.bringToTop ~= nil then
            root:bringToTop()
        end
    end
    return true
end

function FoundationModal:onMouseMoveOutside(dx, dy)
    return self:onMouseMove(dx, dy)
end

function FoundationModal:onMouseUp(x, y)
    if self.ymDragging ~= true then
        return false
    end
    self:finishDrag()
    return true
end

function FoundationModal:onMouseUpOutside(x, y)
    return self:onMouseUp(x, y)
end

function Primitives.CreateCard(x, y, width, height, options)
    return FoundationCard:new(x, y, width, height, options)
end

function Primitives.CreateButton(x, y, width, height, title, target, onclick, variant)
    return FoundationButton:new(x, y, width, height, title, target, onclick, variant)
end

function Primitives.CreateList(x, y, width, height)
    return FoundationList:new(x, y, width, height)
end

function Primitives.CreateModal(x, y, width, height, options)
    return FoundationModal:new(x, y, width, height, options)
end

function Primitives.CreateTextEntry(x, y, width, text, options)
    return YeseMarketUIFormControls.CreateTextEntry(x, y, width, text, options)
end

function Primitives.CreateComboBox(x, y, width, target, onChange, options)
    return YeseMarketUIFormControls.CreateComboBox(x, y, width, target, onChange, options)
end

function Primitives.CreateToggle(x, y, width, target, onChange, options)
    return YeseMarketUIFormControls.CreateToggle(x, y, width, target, onChange, options)
end

return Primitives
