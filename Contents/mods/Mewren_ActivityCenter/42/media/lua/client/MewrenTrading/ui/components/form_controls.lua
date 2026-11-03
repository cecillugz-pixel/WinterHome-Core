require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"
require "ISUI/ISButton"
require "ISUI/ISToolTip"
require "MewrenTrading/ui/theme"
local YeseMarketUIScrollBar = require "MewrenTrading/ui/components/scroll_bar"

YeseMarket = YeseMarket or {}

local FormControls = {}
YeseMarket.UIFormControls = FormControls

local Theme = YeseMarket.UITheme
local Colors = Theme.Colors
local Metrics = Theme.Metrics
local TRANSPARENT = { r = 0, g = 0, b = 0, a = 0 }

local function isMouseHovered(control)
    if control == nil or control.mouseOver ~= true or control.isMouseOver == nil then
        return false
    end
    return control:isMouseOver() == true
end

local function controlState(control, enabled, focused)
    if enabled ~= true then
        return "disabled"
    end
    if control.ymError == true then
        return "error"
    end
    if focused == true then
        return "focused"
    end
    if isMouseHovered(control) then
        return "hovered"
    end
    return "default"
end

local function drawControlSurface(control, state)
    local fill = Colors.ControlFill
    local border = Colors.BorderSoft
    local borderAlpha = tonumber(border.a) or 1
    if state == "disabled" then
        fill = Colors.ControlFillDisabled
        borderAlpha = 0.36
    elseif state == "error" then
        border = Colors.ControlBorderError
    elseif state == "focused" then
        fill = Colors.ControlFillHover
        border = Colors.ControlBorderFocus
    elseif state == "hovered" then
        fill = Colors.ControlFillHover
        border = Colors.Border
    end
    Theme.JournalStyle.quietButton(control,0,0,control.width,control.height,
        state=="hovered" or state=="focused",false)
    if state=="focused" or state=="error" then
        Theme.DrawRoundedBorder(control,1,1,control.width-2,control.height-2,0,border,borderAlpha)
    end
end

local ThemedTextEntry = ISTextEntryBox:derive("YeseMarketThemedTextEntry")

function ThemedTextEntry:new(x, y, width, text, options)
    options = options or {}
    local height = tonumber(options.height)
    if height == nil or height < 1 then
        height = Metrics.FormControlHeight
    end
    local o = ISTextEntryBox.new(self, text or "", x, y, width, height)
    o.ymOptions = options
    o.ymError = false
    o.ymEnabled = true
    o.ymMultipleLine = options.multipleLine == true
    o.ymMaxLines = tonumber(options.maxLines)
    o.ymMaxTextLength = tonumber(options.maxTextLength)
    o.backgroundColor = Theme.CopyColor(Colors.ControlFill)
    o.borderColor = Theme.CopyColor(Colors.BorderSoft)
    o.ymLastNotifiedText = tostring(text or "")
    return o
end

function ThemedTextEntry:onTextChange()
    -- Java 的 putCharacter 先改 internalText 再回调本方法，而 getText() 读的 text
    -- 字段要到下一帧 update/render 才同步，这里先强制同步，否则回调里读到旧文本，
    -- 最后输入的字符（尤其输入法一次提交的中文）不会参与搜索
    if self.javaObject ~= nil then
        self.javaObject:updateText()
    end
    self.ymLastNotifiedText = tostring(self:getText() or "")
    ISTextEntryBox.onTextChange(self)
end

-- UITextBox2.update() 不会调用 super.update()，Lua 的 update 钩子不会触发，
-- 文本变化轮询放在每帧都会走的 prerender 里，兜底 onTextChange 漏掉的情况
function ThemedTextEntry:pollTextChange()
    if self.javaObject == nil then
        return
    end
    local actualText = tostring(self:getText() or "")
    if actualText == self.ymLastNotifiedText then
        return
    end
    self.ymLastNotifiedText = actualText
    if self.onTextChangeFunction ~= nil then
        self.onTextChangeFunction(self.target, self)
    end
end

function ThemedTextEntry:instantiate()
    ISTextEntryBox.instantiate(self)
    self:setHasFrame(false)
    if self.ymMultipleLine == true then
        self:setMultipleLine(true)
        if self.ymMaxLines ~= nil and self.ymMaxLines > 0 then
            self:setMaxLines(math.floor(self.ymMaxLines))
        end
    end
    if self.ymMaxTextLength ~= nil and self.ymMaxTextLength > 0 then
        pcall(function()
            self:setMaxTextLength(math.floor(self.ymMaxTextLength))
        end)
    end
    self:setEditable(self.ymEnabled == true)
end

function ThemedTextEntry:setEditable(enabled)
    self.ymEnabled = enabled == true
    if self.javaObject ~= nil then
        ISTextEntryBox.setEditable(self, self.ymEnabled)
        local color = self.ymEnabled and Colors.Text or Colors.ControlTextDisabled
        self:setTextRGBA(color.r, color.g, color.b, color.a or 1)
    end
end

function ThemedTextEntry:setThemeEnabled(enabled)
    self:setEditable(enabled)
end

function ThemedTextEntry:setError(hasError)
    self.ymError = hasError == true
end

function ThemedTextEntry:prerender()
    self:pollTextChange()
    local enabled = self.ymEnabled == true
    if self.javaObject ~= nil then
        enabled = self:isEditable() == true
    end
    local focused = self.javaObject ~= nil and self:isFocused() == true
    drawControlSurface(self, controlState(self, enabled, focused))

    local backgroundColor = self.backgroundColor
    local borderColor = self.borderColor
    self.backgroundColor = TRANSPARENT
    self.borderColor = TRANSPARENT
    ISTextEntryBox.prerender(self)
    self.backgroundColor = backgroundColor
    self.borderColor = borderColor
end

local ThemedComboBoxPopup = ISComboBoxPopup:derive("YeseMarketThemedComboBoxPopup")

function ThemedComboBoxPopup:new(x, y, width, height)
    local o = ISComboBoxPopup.new(self, x, y, width, height)
    o.itemheight = Metrics.RowHeight
    o.backgroundColor = Theme.CopyColor(Colors.Panel, 0)
    o.borderColor = Theme.CopyColor(Colors.Border, 0)
    o.drawBorder = false
    return o
end

function ThemedComboBoxPopup:addScrollBars()
    if self.vscroll ~= nil then
        self.vscroll:detachFromParent()
    end
    local bar = YeseMarketUIScrollBar:new(self, {})
    bar:initialise()
    self:addChild(bar)
    self.vscroll = bar
end

function ThemedComboBoxPopup:setComboBox(comboBox)
    ISComboBoxPopup.setComboBox(self, comboBox)
    self.backgroundColor = Theme.CopyColor(Colors.Panel, 0)
    self.borderColor = Theme.CopyColor(Colors.Border, 0)
    self.drawBorder = false
end

function ThemedComboBoxPopup:prerender()
    if self.parentCombo == nil or not self.parentCombo:isReallyVisible() then
        -- Match the vanilla disconnect/visibility guard while the popup is managed
        -- separately from its combo box in the UI manager.
        self:removeFromUIManager()
        return
    end
    local numVisible = self:size()
    if self.parentCombo:hasFilterText() then
        local filterText = self.parentCombo:getFilterText():lower()
        for i = 1, self:size() do
            local text = self.items[i].text:lower()
            if not text:contains(filterText) then
                numVisible = numVisible - 1
            end
        end
    end
    self:setScrollHeight(numVisible * self.itemheight)
    self:setHeight(math.min(numVisible, 9) * self.itemheight)
    self.vscroll:setHeight(self.height)
    self.vscroll:refresh()

    local surfaceY = -self:getYScroll()
    Theme.DrawRoundedSurface(self, 0, surfaceY, self.width, self.height, {
        fill = Colors.Panel,
        border = Colors.Border,
        radius = Metrics.FormControlRadius,
    })
    ISScrollingListBox.prerender(self)
end

function ThemedComboBoxPopup:render()
    ISScrollingListBox.render(self)

    local highlight = (self:isMouseOver() and not self:isMouseOverScrollBar()) and self.mouseoverselected or self.selected
    if self.parentCombo.joypadFocused then
        highlight = self.selected
    end
    if highlight ~= nil and highlight >= 1 and highlight <= self:size() then
        self.parentCombo:pointOnItem(highlight)
    end

end

function ThemedComboBoxPopup:doDrawItem(y, item, alt)
    if self.parentCombo:hasFilterText() then
        if not item.text:lower():contains(self.parentCombo:getFilterText():lower()) then
            return y
        end
    end
    if item.height == 0 then
        item.height = self.itemheight
    end
    if y + self:getYScroll() + item.height < 0 or y + self:getYScroll() >= self.height then
        return y + item.height
    end

    local highlight = (self:isMouseOver() and not self:isMouseOverScrollBar()) and self.mouseoverselected or self.selected
    if self.parentCombo.joypadFocused then
        highlight = self.selected
    end
    if highlight == item.index then
        local selectionWidth = self:getWidth()
        if self:isVScrollBarVisible() then
            selectionWidth = selectionWidth - Metrics.ScrollBarWidth
        end
        Theme.DrawRoundedSurface(self, 2, y + 1, math.max(1, selectionWidth - 4), item.height - 3, {
            fill = Colors.Selection,
            borderVisible = false,
            radius = math.max(2, Metrics.FormControlRadius - 2),
        })
    end

    local itemPadY = self.itemPadY or (item.height - self.fontHgt) / 2
    local textX = 10
    local textRight = self:getWidth() - 8
    if self:isVScrollBarVisible() then
        textRight = textRight - Metrics.ScrollBarWidth
    end
    local fittedText = YeseMarket.UIPrimitives.FitText(item.text, self.font, math.max(0, textRight - textX))
    self:drawText(fittedText, textX, y + itemPadY, Colors.Text.r, Colors.Text.g, Colors.Text.b, Colors.Text.a, self.font)
    return y + item.height
end

local ThemedComboBox = ISComboBox:derive("YeseMarketThemedComboBox")
local sharedThemedComboBoxPopup = nil

function ThemedComboBox:createChildren()
    if sharedThemedComboBoxPopup ~= nil then
        self.popup = sharedThemedComboBoxPopup
        return
    end

    self.popup = ThemedComboBoxPopup:new(0, 0, 100, 50)
    self.popup:initialise()
    self.popup:instantiate()
    self.popup:setFont(self.font, 4)
    self.popup:setAlwaysOnTop(true)
    self.popup:setCapture(true)
    sharedThemedComboBoxPopup = self.popup
end

function ThemedComboBox:new(x, y, width, target, onChange, options)
    options = options or {}
    local o = ISComboBox.new(self, x, y, width, Metrics.FormControlHeight, target, onChange, options.arg1, options.arg2)
    o.ymOptions = options
    o.ymError = false
    o.backgroundColor = Theme.CopyColor(Colors.ControlFill)
    o.backgroundColorMouseOver = Theme.CopyColor(Colors.Selection)
    o.borderColor = Theme.CopyColor(Colors.BorderSoft)
    o.textColor = Theme.CopyColor(Colors.Text)
    return o
end

function ThemedComboBox:setThemeEnabled(enabled)
    self:setEnabled(enabled == true)
end

function ThemedComboBox:setError(hasError)
    self.ymError = hasError == true
end

function ThemedComboBox:prerender()
    local enabled = self.disabled ~= true
    local focused = self.expanded == true or self.joypadFocused == true
    drawControlSurface(self, controlState(self, enabled, focused))

    local backgroundColor = self.backgroundColor
    local borderColor = self.borderColor
    self.backgroundColor = TRANSPARENT
    self.borderColor = TRANSPARENT
    ISComboBox.prerender(self)
    self.backgroundColor = backgroundColor
    self.borderColor = borderColor
    self:updateTooltip()
end

-- B42 的 ISComboBox 没有 setTooltip（与 ISButton/ISTextEntryBox 不同），
-- 这里按 ISButton 的 ISToolTip 模式补齐，悬停显示说明文字。
function ThemedComboBox:setTooltip(text)
    self.tooltip = text
end

function ThemedComboBox:updateTooltip()
    -- setVisible 会立即触发布局，description 必须先赋值，否则布局读到 nil 会崩
    if self:isMouseOver() and type(self.tooltip) == "string" and self.tooltip ~= "" then
        if self.tooltipUI == nil then
            self.tooltipUI = ISToolTip:new()
            self.tooltipUI:setOwner(self)
            self.tooltipUI:setVisible(false)
            self.tooltipUI:setAlwaysOnTop(true)
        end
        self.tooltipUI.description = self.tooltip
        if not self.tooltipUI:getIsVisible() then
            self.tooltipUI.maxLineWidth = 300
            self.tooltipUI:addToUIManager()
            self.tooltipUI:setVisible(true)
        end
        self.tooltipUI:setDesiredPosition(getMouseX(), self:getAbsoluteY() + self:getHeight() + 8)
    elseif self.tooltipUI ~= nil and self.tooltipUI:getIsVisible() then
        self.tooltipUI:setVisible(false)
        self.tooltipUI:removeFromUIManager()
    end
end

local function onToggleClicked(target, button)
    if button == nil or button.enable ~= true then
        return
    end
    button:setValue(not button:getValue(), true)
end

local ThemedToggle = ISButton:derive("YeseMarketThemedToggle")

function ThemedToggle:new(x, y, width, target, onChange, options)
    local o = ISButton.new(self, x, y, width or 56, Metrics.FormControlHeight, "", target, onToggleClicked)
    o.ymOptions = options or {}
    o.ymOnChange = onChange
    o.ymError = false
    o.ymValue = o.ymOptions.value == true
    o.displayBackground = false
    o.isBaseBackgroundVisible = false
    o.isHighlightedBackgroundVisible = false
    o.isBorderVisible = false
    return o
end

function ThemedToggle:setThemeEnabled(enabled)
    self:setEnable(enabled == true)
end

function ThemedToggle:setError(hasError)
    self.ymError = hasError == true
end

function ThemedToggle:setValue(value, notify)
    self.ymValue = value == true
    if notify == true and self.ymOnChange ~= nil then
        self.ymOnChange(self.target, self, self.ymValue)
    end
end

function ThemedToggle:getValue()
    return self.ymValue == true
end

function ThemedToggle:prerender()
    local state = controlState(self, self.enable == true, self.joypadFocused == true)
    local track = self.ymValue and Colors.Action or Colors.ToggleTrackOff
    local thumb = self.ymValue and Colors.Text or Colors.ToggleThumbOff
    local trackAlpha = tonumber(track.a) or 1
    local thumbAlpha = tonumber(thumb.a) or 1
    if state == "disabled" then
        track = Colors.ToggleTrackOff
        thumb = Colors.ControlTextDisabled
        trackAlpha = 0.35
        thumbAlpha = 0.55
    elseif state == "hovered" or state == "focused" then
        track = self.ymValue and Colors.ScrollThumbHover or Colors.Border
    end

    local trackWidth = math.min(Metrics.ToggleTrackWidth, self.width)
    local trackHeight = math.min(Metrics.ToggleTrackHeight, self.height)
    local trackX = math.floor((self.width - trackWidth) / 2)
    local trackY = math.floor((self.height - trackHeight) / 2)
    Theme.DrawRoundedSurface(self, trackX, trackY, trackWidth, trackHeight, {
        fill = track,
        alpha = trackAlpha,
        borderVisible = false,
        radius = math.min(8, Metrics.FormControlRadius + 2),
    })

    local thumbSize = math.min(Metrics.ToggleThumbSize, trackHeight - 4)
    local thumbX = trackX + 2
    if self.ymValue then
        thumbX = trackX + trackWidth - thumbSize - 2
    end
    local thumbY = trackY + math.floor((trackHeight - thumbSize) / 2)
    Theme.DrawRoundedSurface(self, thumbX, thumbY, thumbSize, thumbSize, {
        fill = thumb,
        alpha = thumbAlpha,
        borderVisible = false,
        radius = math.floor(thumbSize / 2),
    })

    if state == "focused" or state == "error" then
        local border = state == "error" and Colors.ControlBorderError or Colors.ControlBorderFocus
        Theme.DrawRoundedBorder(self, 0, 0, self.width, self.height, Metrics.FormControlRadius, border, border.a)
    end
    self:updateTooltip()
end

function FormControls.CreateTextEntry(x, y, width, text, options)
    return ThemedTextEntry:new(x, y, width, text, options)
end

function FormControls.CreateComboBox(x, y, width, target, onChange, options)
    return ThemedComboBox:new(x, y, width, target, onChange, options)
end

function FormControls.CreateToggle(x, y, width, target, onChange, options)
    return ThemedToggle:new(x, y, width, target, onChange, options)
end

return FormControls
