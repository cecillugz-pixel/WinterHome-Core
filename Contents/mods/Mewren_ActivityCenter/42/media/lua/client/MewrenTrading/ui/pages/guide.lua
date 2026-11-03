require "ISUI/ISPanel"
require "MewrenTrading/ui/page_registry"

YeseMarket = YeseMarket or {}

local Page = {}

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

local function wrapParagraph(value, maxWidth, font)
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

local function wrapText(value, maxWidth, font)
    local result = {}
    local source = tostring(value or "")
    if source == "" then return { "" } end
    source = string.gsub(source, "\r\n", "\n")
    local start = 1
    while true do
        local newline = string.find(source, "\n", start, true)
        local paragraph = newline and string.sub(source, start, newline - 1) or string.sub(source, start)
        for _, line in ipairs(wrapParagraph(paragraph, maxWidth, font)) do table.insert(result, line) end
        if not newline then break end
        table.insert(result, "")
        start = newline + 1
    end
    return result
end

local function safeText(context, key, ...)
    if context ~= nil and type(context.text) == "function" then
        local value = context.text(key, ...)
        if value ~= nil and value ~= key then return tostring(value) end
    end
    return key
end

local function numberText(value)
    local numberValue = tonumber(value)
    if numberValue == nil then return "0" end
    if numberValue == math.floor(numberValue) then return tostring(math.floor(numberValue)) end
    local formatted = string.format("%.4f", numberValue)
    formatted = string.gsub(formatted, "0+$", "")
    formatted = string.gsub(formatted, "%.$", "")
    return formatted
end

local function percentageFromWhole(value)
    return numberText(tonumber(value) or 0) .. "%"
end

local function percentageFromRate(value)
    return numberText((tonumber(value) or 0) * 100) .. "%"
end

local function sandboxValuesReady()
    if isClient ~= nil and isClient() then
        return YeseMarket.ServerSandboxConfigReceived == true
    end
    return true
end

local function paragraph(owner, key, ...)
    return { text = owner.translate(key, ...), color = owner.colors.TextMuted }
end

local function buildManual(owner)
    local constants = YeseMarket.Const or {}
    local ready = sandboxValuesReady()
    local enabled = owner.translate("Guide_ValueEnabled")
    local disabled = owner.translate("Guide_ValueDisabled")
    local function featureState(value)
        return value == true and enabled or disabled
    end
    local recyclePayoutKey = "Guide_Recycle_PayoutByWeight"
    if constants.RECYCLE_BY_ITEM_WEIGHT == false then
        recyclePayoutKey = "Guide_Recycle_PayoutFlat"
    end
    local blocks = {
        {
            key = "Intro",
            paragraphs = {
                paragraph(owner, "Guide_Intro_Body"),
                paragraph(owner, "Guide_Intro_ResultTip"),
            },
        },
        {
            key = "Market",
            paragraphs = {
                paragraph(owner, "Guide_Market_Body"),
                paragraph(owner, "Guide_Transactions_Body"),
            },
        },
    }
    blocks[#blocks + 1] = {
        key = "Economy",
        paragraphs = {
            paragraph(owner, "Guide_Economy_Body"),
            paragraph(owner, "Guide_Economy_Transfer"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Goods",
        paragraphs = {
            paragraph(owner, "Guide_Goods_Body"),
            paragraph(owner, "Guide_Goods_Result"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Trade",
        paragraphs = {
            paragraph(owner, "Guide_Trade_Body"),
            paragraph(owner, "Guide_Trade_Items"),
            paragraph(owner, "Guide_Trade_Result"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Auction",
        paragraphs = {
            paragraph(owner, "Guide_Auction_Body"),
            paragraph(owner, "Guide_Auction_Rules"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Recycle",
        paragraphs = {
            paragraph(owner, "Guide_Recycle_Body"),
            paragraph(owner, "Guide_Recycle_Eligibility"),
            paragraph(owner, recyclePayoutKey),
        },
    }
    blocks[#blocks + 1] = {
        key = "Vehicles",
        paragraphs = {
            paragraph(owner, "Guide_Vehicles_Body"),
            paragraph(owner, "Guide_Vehicles_Result"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Furniture",
        paragraphs = {
            paragraph(owner, "Guide_Furniture_Body"),
            paragraph(owner, "Guide_Furniture_Result"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Animals",
        paragraphs = {
            paragraph(owner, "Guide_Animals_Body"),
            paragraph(owner, "Guide_Animals_Result"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Traits",
        paragraphs = {
            paragraph(owner, "Guide_Traits_Body"),
        },
    }
    blocks[#blocks + 1] = {
        key = "SkillRestore",
        paragraphs = {
            paragraph(owner, "Guide_SkillRestore_Body"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Safehouse",
        paragraphs = {
            paragraph(owner, "Guide_Safehouse_Body"),
            paragraph(owner, "Guide_Safehouse_Result"),
        },
    }
    blocks[#blocks + 1] = {
        key = "MewMarket",
        paragraphs = {
            paragraph(owner, "Guide_MewMarket_Body"),
            paragraph(owner, "Guide_ExtraLife_Body"),
        },
    }
    blocks[#blocks + 1] = {
        key = "Scratch",
        paragraphs = {
            paragraph(owner, "Guide_Scratch_Body"),
        },
    }
    local adminParagraphs = {
        paragraph(owner, "Guide_Admin_Catalog"),
        paragraph(owner, "Guide_Admin_LowPriceRecycle"),
        paragraph(owner, "Guide_Admin_Animals"),
        paragraph(owner, "Guide_Admin_Vehicles"),
        paragraph(owner, "Guide_Admin_Furniture"),
        paragraph(owner, "Guide_Admin_Accounts"),
        paragraph(owner, "Guide_Admin_DelayedIntercept"),
    }
    adminParagraphs[#adminParagraphs + 1] = paragraph(owner, "Guide_Admin_TransferFiles")
    blocks[#blocks + 1] = {
        key = "Admin",
        admin = true,
        paragraphs = adminParagraphs,
    }

    local blockByKey = {}
    for _, block in ipairs(blocks) do
        blockByKey[block.key] = block
    end

    if ready then
        table.insert(blockByKey.Economy.paragraphs, 2, paragraph(owner, "Guide_Economy_CashValues",
            numberText(constants.MONEY_PER_COIN), numberText(constants.MONEY_DEPOSIT_LIMIT)))
        table.insert(blockByKey.Economy.paragraphs, 3, paragraph(owner, "Guide_Economy_KillRewardValues",
            percentageFromWhole(constants.ZOMBIE_KILL_MONEY_CHANCE),
            numberText(constants.ZOMBIE_KILL_MONEY_MIN), numberText(constants.ZOMBIE_KILL_MONEY_MAX)))
        table.insert(blockByKey.Economy.paragraphs, paragraph(owner, "Guide_Economy_FuelValues",
            featureState(constants.FUEL_CHARGING_ENABLED), numberText(constants.GAS_PUMP_BASE_PRICE), numberText(constants.GAS_PUMP_PRICE_PERIOD_DAYS),
            percentageFromRate(constants.GAS_PUMP_PRICE_MIN_FACTOR),
            percentageFromRate(constants.GAS_PUMP_PRICE_MAX_FACTOR),
            percentageFromWhole(constants.GAS_PUMP_PRICE_UP_CHANCE)))
        table.insert(blockByKey.Trade.paragraphs, 2, paragraph(owner, "Guide_Trade_Values",
            numberText(constants.MAX_TRADE_PRICE), numberText(constants.MAX_BUY_ORDER_AMOUNT),
            percentageFromRate(constants.LISTING_FEE_RATE)))
        table.insert(blockByKey.Trade.paragraphs, 3, paragraph(owner, "Guide_Trade_ItemDelay",
            numberText(constants.LISTING_ITEM_DELAY_SECONDS),
            numberText(constants.BUY_ORDER_ITEM_DELAY_SECONDS)))
        table.insert(blockByKey.Auction.paragraphs, paragraph(owner, "Guide_Auction_Values",
            featureState(constants.AUCTION_ENABLED), numberText(constants.AUCTION_MAX_CONCURRENT),
            numberText(constants.AUCTION_MAX_START_PRICE), percentageFromRate(constants.AUCTION_BID_STEP_RATE),
            numberText(constants.AUCTION_MIN_BID_STEP), featureState(constants.AUCTION_ANTISNIPE_ENABLED),
            numberText(constants.AUCTION_ANTISNIPE_WINDOW_MIN), numberText(constants.AUCTION_ANTISNIPE_EXTEND_MIN)))
        table.insert(blockByKey.Recycle.paragraphs, paragraph(owner, "Guide_Recycle_Value",
            numberText(constants.DAILY_RECYCLE_ITEM_COUNT),
            numberText(constants.MAX_RECYCLE_AMOUNT)))
        table.insert(blockByKey.Furniture.paragraphs, paragraph(owner, "Guide_Furniture_Values",
            featureState(constants.FURNITURE_SALE_ENABLED)))
        table.insert(blockByKey.Animals.paragraphs, paragraph(owner, "Guide_Animals_Values",
            featureState(constants.ANIMAL_SHOP_ENABLED)))
        table.insert(blockByKey.Traits.paragraphs, paragraph(owner, "Guide_Traits_Values",
            featureState(constants.TRAIT_SHOP_ENABLED),
            numberText(constants.TRAIT_ROLL_PRICE_TIER_1), numberText(constants.TRAIT_ROLL_PRICE_TIER_2),
            numberText(constants.TRAIT_ROLL_PRICE_TIER_3), numberText(constants.TRAIT_ROLL_PRICE_TIER_4),
            numberText(constants.TRAIT_REMOVE_PRICE)))
        table.insert(blockByKey.SkillRestore.paragraphs, paragraph(owner, "Guide_SkillRestore_Value",
            numberText(constants.SKILL_RESTORE_COST)))
        table.insert(blockByKey.Safehouse.paragraphs, 2, paragraph(owner, "Guide_Safehouse_Values",
            featureState(constants.SAFEHOUSE_PURCHASE_ENABLED), numberText(constants.SAFEHOUSE_TILE_PRICE),
            numberText(constants.SAFEHOUSE_MAX_WIDTH), numberText(constants.SAFEHOUSE_MAX_HEIGHT)))
        table.insert(blockByKey.MewMarket.paragraphs, paragraph(owner, "Guide_MewMarket_Values",
            featureState(constants.MEW_MARKET_ENABLED)))
        table.insert(blockByKey.Scratch.paragraphs, paragraph(owner, "Guide_Scratch_Values",
            numberText(constants.SCRATCH_WINNER_REDEEM_VALUE),
            numberText(constants.SCRATCH_LOSER_RECYCLE_COUNT),
            numberText(constants.SCRATCH_LOSER_RECYCLE_VALUE)))
        local lowPriceRate = tonumber(constants.LOW_PRICE_LISTING_RECYCLE_RATE) or 0
        table.insert(blockByKey.Admin.paragraphs, 3, paragraph(owner, "Guide_Admin_LowPriceRecycleValues",
            featureState(lowPriceRate > 0), percentageFromRate(lowPriceRate),
            numberText(constants.LOW_PRICE_LISTING_RECYCLE_DELAY_SECONDS)))
    else
        table.insert(blockByKey.Intro.paragraphs, paragraph(owner, "Guide_ConfigSyncing"))
    end

    return blocks
end

local GuideContentViewport = ISPanel:derive("YeseMarketGuideContentViewport")

function GuideContentViewport:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    o.background = false
    o.border = false
    return o
end

function GuideContentViewport:prerender()
    self:setStencilRect(0, 0, self.width, self.height)
    ISPanel.prerender(self)
end

function GuideContentViewport:onMouseWheel(del)
    local overflow = math.max(0, self:getScrollHeight() - self:getHeight())
    if overflow <= 0 then
        return false
    end
    self:setYScroll(math.max(-overflow, math.min(0, self:getYScroll() - (del * 40))))
    return true
end

function GuideContentViewport:render()
    ISPanel.render(self)
    self:clearStencilRect()
end

local GuideContentBody = ISPanel:derive("YeseMarketGuideContentBody")

function GuideContentBody:new(x, y, width, height, owner)
    local o = ISPanel.new(self, x, y, width, height)
    o.owner = owner
    o.lines = {}
    o.background = false
    o.border = false
    return o
end

function GuideContentBody:rebuild(width)
    self.lines = {}
    self:setWidth(math.max(1, width))
    local owner = self.owner
    local colors = owner.colors
    local contentWidth = math.max(1, self.width - 24)
    local y = 12
    local function append(value, font, color, indent, after)
        local x = 12 + (indent or 0)
        local lineHeight = fontHeight(font, font == UIFont.Medium and 22 or 16) + 4
        for _, line in ipairs(wrapText(value, math.max(1, contentWidth - (indent or 0)), font)) do
            table.insert(self.lines, { text = line, x = x, y = y, height = lineHeight, font = font, color = color })
            y = y + lineHeight
        end
        y = y + (after or 0)
    end
    for _, block in ipairs(buildManual(owner)) do
        if block.admin ~= true or owner.isFullAdmin == true then
            append(owner.translate("Guide_" .. block.key .. "_Title"), UIFont.Medium, colors.Action, 0, 8)
            for _, item in ipairs(block.paragraphs) do
                append(item.text, UIFont.Small, item.color or colors.TextMuted, 0, 10)
            end
            y = y + 8
        end
    end
    self:setHeight(math.max(1, y))
end

function GuideContentBody:render()
    if self.parent == nil then return end
    local visibleTop = -tonumber(self.parent:getYScroll())
    local visibleBottom = visibleTop + self.parent:getHeight()
    for _, line in ipairs(self.lines) do
        local lineBottom = line.y + line.height
        if lineBottom >= visibleTop and line.y <= visibleBottom then
            local color = line.color
            self:drawText(line.text, line.x, line.y, color.r, color.g, color.b, color.a or 1, line.font)
        end
    end
end

local function initialiseChild(parent, child)
    child:initialise()
    child:instantiate()
    parent:addChild(child)
    return child
end

function Page.Create(context)
    local root = ISPanel:new(0, 0, 1, 1)
    root.context = context or {}
    root.controls = {}
    root.active = false
    root.colors = root.context.theme.Colors
    root.translate = function(key, ...) return safeText(root.context, key, ...) end
    root.isFullAdmin = false
    root.background = false
    root.border = false

    root.contentCard = root.context.primitives.CreateCard(0, 0, 1, 1, {})
    initialiseChild(root, root.contentCard)
    root.controls.contentCard = root.contentCard
    root.contentScroller = initialiseChild(root.contentCard, GuideContentViewport:new(12, 12, 1, 1))
    root.contentScroller:setScrollChildren(true)
    root.contentScrollBar = root.context.primitives.AttachVerticalScroll(root.contentScroller, {})
    root.contentBody = initialiseChild(root.contentScroller, GuideContentBody:new(0, 0, 1, 1, root))
    root.controls.contentScroller = root.contentScroller
    root.controls.contentScrollBar = root.contentScrollBar
    root.controls.contentBody = root.contentBody

    function root:render()
        local padding = self.context.theme.Metrics.Padding
        self.context.theme.DrawPageHeading(self,self.translate("Guide_Title"))
    end

    function root:rebuildContent()
        self.isFullAdmin = YeseMarket.IsFullAdmin ~= nil and YeseMarket.IsFullAdmin(self.context.player) == true
        local previousScroll = tonumber(self.contentScroller:getYScroll()) or 0
        local bodyWidth = math.max(1, self.contentScroller:getWidth() - 12)
        self.contentBody:rebuild(bodyWidth)
        self.contentScroller:setScrollHeight(self.contentBody:getHeight())
        local overflow = math.max(0, self.contentBody:getHeight() - self.contentScroller:getHeight())
        self.contentScroller:setYScroll(math.max(-overflow, math.min(0, previousScroll)))
        self.contentScroller.smoothScrollTargetY = nil
        self.contentScroller.smoothScrollY = nil
    end

    function root:activate(params)
        self.active = true
        self:setVisible(true)
        self:refresh({ full = true })
    end

    function root:deactivate()
        self.active = false
        self:setVisible(false)
    end

    function root:refresh(domains)
        if domains == nil or domains.full == true or domains.shared == true then
            self:rebuildContent()
            if self.contentScrollBar ~= nil then self.contentScrollBar:refresh() end
        end
    end

    function root:relayout(rect)
        rect = rect or self.lastRect or { x = 0, y = 0, w = self.width, h = self.height }
        self.lastRect = { x = rect.x or 0, y = rect.y or 0, w = rect.w or self.width, h = rect.h or self.height }
        self:setX(self.lastRect.x)
        self:setY(self.lastRect.y)
        self:setWidth(math.max(1, self.lastRect.w))
        self:setHeight(math.max(1, self.lastRect.h))
        local padding = self.context.theme.Metrics.Padding
        local usableW = math.max(1, self.width - padding * 2)
        local cardY = padding + fontHeight(UIFont.Medium, 22) + 10
        local cardH = math.max(1, self.height - cardY - padding)
        self.contentCard:setX(padding)
        self.contentCard:setY(cardY)
        self.contentCard:setWidth(usableW)
        self.contentCard:setHeight(cardH)
        self.contentScroller:setX(12)
        self.contentScroller:setY(12)
        self.contentScroller:setWidth(math.max(1, usableW - 24))
        self.contentScroller:setHeight(math.max(1, cardH - 24))
        self:rebuildContent()
        if self.contentScrollBar ~= nil then self.contentScrollBar:refresh() end
    end

    function root:destroy()
        self:deactivate()
        if self.contentScrollBar ~= nil then
            self.contentScrollBar.scrolling = false
            self.contentScrollBar:setCapture(false)
        end
        self:clearChildren()
        self.controls = {}
        self.context = nil
    end

    root:setVisible(false)
    return root
end

YeseMarket.UIPageRegistry.Register("guide", Page.Create)
return Page
