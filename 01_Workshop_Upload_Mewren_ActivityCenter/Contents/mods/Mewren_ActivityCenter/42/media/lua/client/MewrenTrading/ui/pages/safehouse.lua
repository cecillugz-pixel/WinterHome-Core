require "ISUI/ISPanel"
require "MewrenTrading/settings"
require "MewrenTrading/safehouse_client"
require "MewrenTrading/ui/page_registry"
local SafehouseDialog = require "MewrenTrading/ui/dialogs/safehouse"

YeseMarket = YeseMarket or {}

local Page = {}

local function number(value, fallback)
    local result = tonumber(value)
    if result == nil then return fallback or 0 end
    return math.floor(result)
end

local function translated(context, key)
    if context ~= nil and context.text ~= nil then
        local ok, value = pcall(context.text, key)
        value = ok and tostring(value or "") or ""
        local fullKey = "IGUI_YeseMarket_" .. tostring(key or "")
        if value ~= "" and value ~= tostring(key or "") and value ~= fullKey then
            return value
        end
        if key ~= "State_ContentUnavailable" then
            local fallbackOk, fallback = pcall(context.text, "State_ContentUnavailable")
            fallback = fallbackOk and tostring(fallback or "") or ""
            if fallback ~= "" and fallback ~= "State_ContentUnavailable" and fallback ~= "IGUI_YeseMarket_State_ContentUnavailable" then
                return fallback
            end
        end
    end
    return ""
end

local function measureText(value, font)
    local stringValue = tostring(value or "")
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return #stringValue * 7 end
    return manager:MeasureStringX(font or UIFont.Small, stringValue)
end

local function fontHeight(font, fallback)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return fallback end
    return manager:getFontHeight(font)
end

local function utf8Characters(value)
    local characters = {}
    local index = 1
    while index <= #value do
        local firstByte = string.byte(value, index)
        local characterLength = 1
        if firstByte ~= nil and firstByte >= 240 then
            characterLength = 4
        elseif firstByte ~= nil and firstByte >= 224 then
            characterLength = 3
        elseif firstByte ~= nil and firstByte >= 192 then
            characterLength = 2
        end
        table.insert(characters, string.sub(value, index, index + characterLength - 1))
        index = index + characterLength
    end
    return characters
end

local function appendWideToken(lines, token, maxWidth, font)
    local current = ""
    for _, character in ipairs(utf8Characters(token)) do
        local candidate = current .. character
        if current ~= "" and measureText(candidate, font) > maxWidth then
            table.insert(lines, current)
            current = character
        else
            current = candidate
        end
    end
    return current
end

local function wrapText(value, maxWidth, font)
    local lines = {}
    local current = ""
    local width = math.max(1, tonumber(maxWidth) or 1)
    for word in string.gmatch(tostring(value or ""), "%S+") do
        local candidate = current == "" and word or current .. " " .. word
        if measureText(candidate, font) <= width then
            current = candidate
        else
            if current ~= "" then table.insert(lines, current) end
            current = measureText(word, font) <= width and word or appendWideToken(lines, word, width, font)
        end
    end
    if current ~= "" then table.insert(lines, current) end
    if #lines == 0 then table.insert(lines, "") end
    return lines
end

local function setEnabled(button, enabled)
    if button == nil then return end
    button.enable = enabled == true
    if button.setEnable ~= nil then button:setEnable(enabled == true) end
end

function Page.Create(context)
    local root = ISPanel:new(0, 0, 1, 1)
    root.context = context
    root.controls = {}
    root.active = false
    root.currentBounds = nil
    root.background = false

    local function addCard(name)
        local card = context.primitives.CreateCard(0, 0, 1, 1, {})
        card:initialise()
        root:addChild(card)
        root.controls[name] = card
        return card
    end

    addCard("currentCard")
    addCard("authorityCard")

    root.controls.selectArea = context.primitives.CreateButton(0, 0, 160, 34,
        translated(context, "Safehouse_BuyBuilding"), root, function(target) target:openSelector() end, "action")
    root.controls.selectArea:initialise()
    root:addChild(root.controls.selectArea)

    function root:openSelector()
        if self.available ~= true then return end
        if self.currentBounds ~= nil and self.currentOwner ~= true then return end
        local selectedMode = self.currentBounds ~= nil and "expand" or "buy"
        SafehouseDialog.Open(self.context, self, selectedMode, self.currentBounds, self.tilePrice)
    end

    function root:activate(params)
        self.active = true
        self:setVisible(true)
        self:refresh({ full = true, safehouse = true })
    end

    function root:deactivate()
        self.active = false
        if self.context.modalLayer ~= nil then self.context.modalLayer.CloseOwner(self) end
        self:setVisible(false)
    end

    function root:updateSelectAreaTitle()
        local button = self.controls.selectArea
        if button == nil then return end
        local buttonWidth = math.max(1, button.getWidth ~= nil and button:getWidth() or 160)
        button.title = self.context.primitives.FitText(
            translated(self.context, self.currentBounds == nil and "Safehouse_BuyBuilding" or "Safehouse_Expand"),
            UIFont.Small, math.max(0, buttonWidth - 20))
    end

    function root:refresh(domains)
        domains = domains or {}
        if domains.full ~= true and domains.safehouse ~= true and domains.player ~= true then return end
        local config = YeseMarket.Const or {}
        self.tilePrice = math.max(1, number(config.SAFEHOUSE_TILE_PRICE, 1))
        local singlePlayer = isClient ~= nil and isClient() ~= true
        self.available = config.SAFEHOUSE_PURCHASE_ENABLED == true and not singlePlayer
        local current = YeseMarket.PlayerSafehouse ~= nil and YeseMarket.PlayerSafehouse(self.context.player) or nil
        self.currentBounds = current ~= nil and YeseMarket.SafehouseBounds ~= nil and YeseMarket.SafehouseBounds(current) or nil
        self.currentOwner = current ~= nil and YeseMarket.SafehouseIsOwner ~= nil
            and YeseMarket.SafehouseIsOwner(self.context.player, current) == true
        setEnabled(self.controls.selectArea,
            self.available and (self.currentBounds == nil or self.currentOwner == true))
        self:updateSelectAreaTitle()
    end

    function root:relayout(rect)
        if rect == nil then return end
        self:setX(rect.x or 0)
        self:setY(rect.y or 0)
        self:setWidth(math.max(1, rect.w or rect.width or 1))
        self:setHeight(math.max(1, rect.h or rect.height or 1))
        local compact = self.width < 760
        local Metrics = self.context.theme.Metrics
        local margin = 12
        local gap = compact and 8 or 12
        local innerWidth = math.max(1, self.width - margin * 2)
        local currentWidth = compact and innerWidth or math.floor((innerWidth - gap) * 0.56)
        local authorityX = compact and margin or margin + currentWidth + gap
        local authorityWidth = compact and innerWidth or innerWidth - currentWidth - gap
        local currentY = 8
        local currentHeight = math.max(126,
            Metrics.MediumFontHeight + Metrics.SmallFontHeight + Metrics.ControlHeight + 52)
        local authorityY = compact and currentY + currentHeight + gap or currentY
        local authorityHeight = math.max(92, Metrics.SmallFontHeight * 3 + 28)
        self.controls.currentCard:setX(margin)
        self.controls.currentCard:setY(currentY)
        self.controls.currentCard:setWidth(currentWidth)
        self.controls.currentCard:setHeight(currentHeight)
        self.controls.authorityCard:setX(authorityX)
        self.controls.authorityCard:setY(authorityY)
        self.controls.authorityCard:setWidth(authorityWidth)
        self.controls.authorityCard:setHeight(authorityHeight)
        local buttonWidth = math.min(240, math.max(1, currentWidth - 28))
        self.controls.selectArea:setX(margin + 14)
        self.controls.selectArea:setY(currentY + currentHeight - Metrics.ControlHeight - 14)
        self.controls.selectArea:setWidth(buttonWidth)
        self.controls.selectArea:setHeight(Metrics.ControlHeight)
        self:updateSelectAreaTitle()
        self.layout = {
            currentX = margin,
            currentY = currentY,
            currentWidth = currentWidth,
            authorityX = authorityX,
            authorityY = authorityY,
            authorityWidth = authorityWidth,
        }
    end

    function root:prerender()
        local colors = self.context.theme.Colors
        self:drawRect(0, 0, self.width, self.height, colors.Shell.a, colors.Shell.r, colors.Shell.g, colors.Shell.b)
    end

    function root:render()
        local colors = self.context.theme.Colors
        local layout = self.layout or {}
        local currentTextX = (layout.currentX or 12) + 14
        local currentWidth = layout.currentWidth or math.max(1, self.width - 24)
        local currentTitle = self.context.primitives.FitText(translated(self.context, "Safehouse_Current"),
            UIFont.Medium, math.max(0, currentWidth - 28))
        self:drawText(currentTitle, currentTextX, (layout.currentY or 52) + 12,
            colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
        local currentText = translated(self.context, "State_Empty")
        if self.currentBounds ~= nil then
            currentText = tostring(self.currentBounds.x) .. ", " .. tostring(self.currentBounds.y) .. "  " ..
                tostring(self.currentBounds.w) .. " x " .. tostring(self.currentBounds.h)
        end
        currentText = self.context.primitives.FitText(currentText, UIFont.Small, math.max(0, currentWidth - 28))
        self:drawText(currentText, currentTextX,
            (layout.currentY or self.context.theme.Metrics.PageTitleHeight) + 18 + self.context.theme.Metrics.MediumFontHeight + 6,
            colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        local authorityTextX = (layout.authorityX or 12) + 14
        local authorityWidth = layout.authorityWidth or math.max(1, self.width - 24)
        local authorityText = translated(self.context,
            self.available and "Safehouse_ServerAuthority" or "Safehouse_UnavailableSP")
        local authorityLineY = (layout.authorityY or 186) + 14
        local authorityLineHeight = fontHeight(UIFont.Small, 14)
        for _, line in ipairs(wrapText(authorityText, math.max(1, authorityWidth - 28), UIFont.Small)) do
            self:drawText(line, authorityTextX, authorityLineY,
                colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            authorityLineY = authorityLineY + authorityLineHeight
        end
    end

    function root:destroy()
        self:deactivate()
        self:clearChildren()
        self.controls = {}
    end

    root:setVisible(false)
    return root
end

YeseMarket.UIPageRegistry.Register("safehouse", Page.Create)
return Page
