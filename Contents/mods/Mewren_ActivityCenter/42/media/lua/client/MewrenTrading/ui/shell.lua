require "ISUI/ISPanel"
require "MewrenTrading/ui/theme"
require "MewrenTrading/ui/layout"
require "MewrenTrading/ui/primitives"
require "MewrenTrading/ui/page_registry"
require "MewrenTrading/ui/store"
require "MewrenTrading/ui/actions"
require "MewrenTrading/ui/modal_layer"
require "MewrenTrading/ui/dialogs/alert"

YeseMarket = YeseMarket or {}
if YeseMarket.UIShellLoaded then
    return YeseMarket.UIShell
end
YeseMarket.UIShellLoaded = true

local Theme = YeseMarket.UITheme
local Layout = YeseMarket.UILayout
local Primitives = YeseMarket.UIPrimitives
local Registry = YeseMarket.UIPageRegistry
local Store = YeseMarket.UIStore
local Actions = YeseMarket.UIActions
local ModalLayer = YeseMarket.UIModalLayer
local DialogAlert = YeseMarket.DialogAlert
local Colors = Theme.Colors
local Metrics = Theme.Metrics
local MARKET_PAGES = { goods=true, animals=true, furniture=true, vehicles=true, mew=true }

local NAVIGATION = {
    { id = "goods", key = "NavGoods", section = "shop", group = "markets", icon = "nav_goods.png" },
    { id = "animals", key = "NavAnimals", section = "shop", group = "markets", icon = "nav_animals.png" },
    { id = "furniture", key = "NavFurniture", section = "shop", group = "markets", icon = "nav_goods.png" },
    { id = "vehicles", key = "NavVehicles", section = "shop", group = "markets", icon = "nav_vehicles.png" },
    { id = "mew", key = "NavMewMarket", section = "shop", group = "mew", icon = "nav_mew_market.png" },
    { id = "traits", key = "NavTraits", section = "shop", group = "services", icon = "nav_traits.png" },
    { id = "skillRestore", key = "NavSkillRestore", section = "shop", group = "services", icon = "nav_skill_restore.png" },
    { id = "safehouse", key = "NavSafehouse", section = "shop", group = "services", icon = "nav_safehouse.png" },
    { id = "trade", key = "NavTrade", section = "trade", icon = "nav_trade.png" },
    { id = "auction", key = "NavAuction", section = "trade", icon = "nav_trade.png" },
    { id = "recycle", key = "NavRecycle", section = "recycle", icon = "nav_recycle.png" },
    { id = "pending", key = "Market_Pending", section = "mine", icon = "nav_goods.png" },
    { id = "redeem", key = "NavRedeemCode", section = "mine", icon = "nav_lottery.png" },
    { id = "myListings", key = "Market_MyListings", section = "mine", icon = "nav_trade.png" },
    { id = "myBuyOrders", key = "Market_MyBuyOrders", section = "mine", icon = "nav_trade.png" },
    { id = "history", key = "Market_History", section = "mine", icon = "nav_account_manage.png" },
    { id = "guide", key = "NavGuide", section = "support", icon = "nav_guide.png" },
    { id = "marketManage", key = "NavManagedCatalog", section = "admin", icon = "nav_market_manage.png", admin = true },
    { id = "animalManage", key = "NavAnimalManagement", section = "admin", icon = "nav_animals.png", admin = true },
    { id = "vehicleManage", key = "NavVehicleManagement", section = "admin", icon = "nav_vehicles.png", admin = true },
    { id = "furnitureManage", key = "NavFurnitureManagement", section = "admin", icon = "nav_vehicles.png", admin = true },
    { id = "accountManage", key = "NavAccountManagement", section = "admin", icon = "nav_account_manage.png", admin = true },
    { id = "redeemManage", key = "NavRedeemManagement", section = "admin", icon = "nav_account_manage.png", admin = true },
    { id = "mewManage", key = "NavMewManagement", section = "admin", icon = "nav_account_manage.png", admin = true },
}
local MAIN_SECTIONS = { "shop", "trade", "recycle", "mine" }
local SECTION_KEYS = { shop = "Market_Shop", trade = "NavTrade", recycle = "NavRecycle", mine = "Market_Mine" }

local textureCache = {}

local function shellTexture(name)
    if name == nil or not getTexture then
        return nil
    end
    if textureCache[name] ~= nil then
        return textureCache[name]
    end
    local ok, texture = pcall(function()
        return getTexture("media/textures/ui/" .. tostring(name))
    end)
    if ok and texture ~= nil then
        textureCache[name] = texture
        return texture
    end
    return nil
end

local function navigationMetadata(pageId)
    for _, metadata in ipairs(NAVIGATION) do
        if metadata.id == pageId then
            return metadata
        end
    end
    return nil
end

local function navigationEnabled(pageId)
    local constants = YeseMarket.Const or {}
    if pageId == "lottery" then
        return false -- permanently retired; stale saved navigation cannot reopen it
    end
    if pageId == "traits" then
        return constants.TRAIT_SHOP_ENABLED ~= false
    end
    if pageId == "animals" or pageId == "animalManage" then
        return constants.ANIMAL_SHOP_ENABLED ~= false
    end
    if pageId == "furniture" or pageId == "furnitureManage" then
        return constants.FURNITURE_SALE_ENABLED ~= false
    end
    if pageId == "mew" then
        return constants.MEW_MARKET_ENABLED ~= false
    end
    if pageId == "auction" then
        -- 拍卖行依赖服务器结算与实时同步：沙盒关闭或单机模式下隐藏入口
        if constants.AUCTION_ENABLED ~= true then
            return false
        end
        return isClient ~= nil and isClient() == true
    end
    return true
end

local function localized(key, ...)
    if YeseMarket.Text then
        return YeseMarket.Text(key, ...)
    end
    return "IGUI_YeseMarket_" .. tostring(key)
end

local function textWidth(font, value)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then
        return string.len(tostring(value or "")) * 8
    end
    return manager:MeasureStringX(font or UIFont.Small, tostring(value or ""))
end

local function trim(value)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

local function isMultiplayerClient()
    return isClient ~= nil and isClient() == true
end

local function initialiseChild(parent, child)
    child:initialise()
    child:instantiate()
    parent:addChild(child)
    return child
end

local function isFullAdminPlayer(player)
    -- This window's management entry is strictly the "admin" access level,
    -- including local tests; do not use the API's single-player bypass here.
    if not player or not player.getAccessLevel then return false end
    local ok, role = pcall(function() return player:getAccessLevel() end)
    return ok and string.lower(tostring(role or "")) == "admin"
end

local function clampPosition(x, y, width, height)
    local core = getCore and getCore() or nil
    if not core then
        return x, y
    end
    local screenWidth = tonumber(core:getScreenWidth()) or width
    local screenHeight = tonumber(core:getScreenHeight()) or height
    return math.max(0, math.min(screenWidth - width, x)), math.max(0, math.min(screenHeight - height, y))
end

local NavigationViewport = ISPanel:derive("YeseMarketNavigationViewport")

function NavigationViewport:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    o.background = false
    o.border = false
    return o
end

function NavigationViewport:onMouseWheel(del)
    local overflow = math.max(0, self:getScrollHeight() - self:getHeight())
    if overflow == 0 then return false end
    self:setYScroll(math.max(-overflow, math.min(0, self:getYScroll() - del * 40)))
    return true
end

function NavigationViewport:prerender()
    self:setStencilRect(0, 0, self:getWidth(), self:getHeight())
    ISPanel.prerender(self)
    local shell = self.ownerShell
    if shell == nil then return end
    local scale = shell.ymLayout.scale
    local dash = math.max(3, math.floor(4 * scale + .5))
    local width = math.max(0, self.width - 28)
    local x = math.floor((self.width - 13 - width) / 2)
    for _, position in ipairs(shell.navigationSeparators or {}) do
        local y = math.floor(position + self:getYScroll() + .5)
        if y >= 0 and y < self.height then
            self:drawRect(x,y,width,1,.42,Colors.BorderSoft.r,Colors.BorderSoft.g,Colors.BorderSoft.b)
        end
    end
end

function NavigationViewport:render()
    self:clearStencilRect()
end

local function transfersEnabled()
    local constants = YeseMarket.Const or {}
    return constants.ALLOW_TRANSFERS == true
end

YeseMarket.UIShell = ISPanel:derive("YeseMarketUIShell")

function YeseMarket.UIShell:new(x, y, width, height, player)
    Theme.RefreshMetrics()
    local o = ISPanel.new(self, x, y, width, height)
    o.player = player
    o.background = false
    o.border = false
    o.activePageId = nil
    o.activePage = nil
    o.pageRoots = {}
    o.navButtons = {}
    o.activeSection = "shop"
    o.sectionPages = {}
    o.draggingTitle = false
    o.dragX = 0
    o.dragY = 0
    o.initialStateReady = false
    o.headerState = { coins = 0, extraLifeCharges = 0, extraLifeMax = 5 }
    o.headerRightBoundary = width - 38
    o.headerItems = {}
    o.transferButton = nil
    o.transferModal = nil
    o.pageError = nil
    o.pageErrorDialog = nil
    o.ymLayout = Layout.ComputeShell(width, height)
    return o
end

function YeseMarket.UIShell:initialise()
    ISPanel.initialise(self)
    self:setCapture(false)
    self:buildWindowControls()
    self:buildNavigation()
    self:buildMainNavigation()
    self:refreshHeaderState()
    self:relayout()
end

function YeseMarket.UIShell:buildWindowControls()
    local function closeWindow(target)
        if target then target:close() end
    end
    self.closeButton = Primitives.CreateButton(0, 0, 24, 24, "", self, closeWindow, "muted")
    self.closeButton.ymCloseHotspot = true
    self.closeButton.ymIconOnly = true
    self.closeButton:initialise()
    self:addChild(self.closeButton)
    local function openTransfer(target)
        if target ~= nil then target:openTransferModal() end
    end
    self.transferButton = Primitives.CreateButton(0, 0, 1, 1, localized("Transfer"), self, openTransfer, "muted")
    self.transferButton:initialise()
    self:addChild(self.transferButton)
    self:refreshTransferVisibility()
end

function YeseMarket.UIShell:pageContext()
    return {
        player = self.player,
        shell = self,
        store = Store,
        actions = Actions,
        theme = Theme,
        primitives = Primitives,
        modalLayer = ModalLayer,
        text = localized,
    }
end

function YeseMarket.UIShell:closeTransferModal()
    if self.transferModal ~= nil then
        ModalLayer.Close(self.transferModal)
        self.transferModal = nil
    end
end

function YeseMarket.UIShell:refreshTransferVisibility()
    local button = self.transferButton
    if button == nil then
        return
    end

    local enabled = isMultiplayerClient() == true and transfersEnabled()
    button:setVisible(true)
    button:setEnable(enabled)
    if enabled then button:setTooltip(nil)
    else button:setTooltip(localized("TransferDisabled")) end
    if enabled ~= true then
        self:closeTransferModal()
    end
end

function YeseMarket.UIShell:openTransferModal()
    if isMultiplayerClient() ~= true or transfersEnabled() ~= true or self.transferButton == nil then return false end
    if self.transferModal ~= nil then return true end
    local core = getCore and getCore() or nil
    local screenW = core and tonumber(core:getScreenWidth()) or 1100
    local screenH = core and tonumber(core:getScreenHeight()) or 720
    local metrics = Theme.RefreshMetrics()
    local widthTarget = math.floor(420 * math.min(1.5, tonumber(metrics.Density) or 1) + 0.5)
    local width = math.min(math.max(1, screenW - 40), math.max(320, widthTarget))
    local pad = 24
    local labelHeight = metrics.SmallFontHeight
    local formH = metrics.FormControlHeight
    local buttonH = metrics.ControlHeight
    local recipientLabelY = metrics.ModalHeaderHeight + 8
    local recipientEntryY = recipientLabelY + labelHeight + 4
    local amountLabelY = recipientEntryY + formH + 12
    local amountEntryY = amountLabelY + labelHeight + 4
    -- 费率大于 0 时在金额框下方展示一行手续费提示，按钮区整体下移
    local feeRate = tonumber(YeseMarket.Const and YeseMarket.Const.TRANSFER_FEE_RATE) or 0
    local feeHintY = amountEntryY + formH + 6
    local buttonY = amountEntryY + formH + 18
    if feeRate > 0 then
        buttonY = feeHintY + labelHeight + 10
    end
    local desiredHeight = buttonY + buttonH + pad
    local height = math.min(math.max(1, screenH - 40), desiredHeight)
    local modal = Primitives.CreateModal(
        math.floor((screenW - width) / 2),
        math.floor((screenH - height) / 2),
        width,
        height,
        { title = localized("Transfer") }
    )
    modal.context = self:pageContext()
    modal.ownerShell = self
    modal.submitting = false

    function modal:close()
        self.ownerShell:closeTransferModal()
    end

    function modal:submit()
        if self.submitting == true
                or self.ownerShell.transferModal ~= self
                or isMultiplayerClient() ~= true then
            return false
        end
        self.recipientEntry:setError(false)
        self.amountEntry:setError(false)
        local recipient = trim(self.recipientEntry:getText())
        local amount = tonumber(self.amountEntry:getText())
        local recipientValid = recipient ~= ""
        local amountValid = amount ~= nil
            and amount == amount
            and amount ~= math.huge
            and amount ~= -math.huge
            and amount == math.floor(amount)
            and amount >= 1
            and amount <= 2147483647
        if recipientValid ~= true then self.recipientEntry:setError(true) end
        if amountValid ~= true then self.amountEntry:setError(true) end
        if recipientValid ~= true or amountValid ~= true then return false end
        self.submitting = true
        local sent = Actions.Send("TransferCoins", { target = recipient, amount = amount })
        if sent == true then
            self:close()
            return true
        end
        self.submitting = false
        return false
    end

    modal:initialise()
    modal:instantiate()
    local fieldW = math.max(1, width - pad * 2)
    local function clearRecipientError(target)
        target.recipientEntry:setError(false)
    end
    local function clearAmountError(target)
        target.amountEntry:setError(false)
    end
    local function confirm(target) target:submit() end
    local function cancel(target) target:close() end
    modal.recipientEntry = initialiseChild(modal, Primitives.CreateTextEntry(pad, recipientEntryY, fieldW, "", {}))
    modal.recipientEntry.target = modal
    modal.recipientEntry.onTextChangeFunction = clearRecipientError
    modal.amountEntry = initialiseChild(modal, Primitives.CreateTextEntry(pad, amountEntryY, fieldW, "", {}))
    modal.amountEntry:setOnlyNumbers(true)
    modal.amountEntry.target = modal
    modal.amountEntry.onTextChangeFunction = clearAmountError
    local buttonGap = 12
    local buttonWidth = math.max(1, math.floor((fieldW - buttonGap) / 2))
    local cancelText = Primitives.FitText(localized("Action_Cancel"), UIFont.Small, math.max(0, buttonWidth - 12))
    local confirmText = Primitives.FitText(localized("TransferConfirm"), UIFont.Small, math.max(0, buttonWidth - 12))
    modal.cancelButton = initialiseChild(modal, Primitives.CreateButton(pad, buttonY, buttonWidth, buttonH, cancelText, modal, cancel, "muted"))
    modal.confirmButton = initialiseChild(modal, Primitives.CreateButton(pad + buttonWidth + buttonGap, buttonY, buttonWidth, buttonH, confirmText, modal, confirm, "action"))
    modal.recipientLabelY = recipientLabelY
    modal.amountLabelY = amountLabelY
    modal.labelHeight = labelHeight
    modal.feeRate = feeRate
    modal.feeHintY = feeHintY
    local originalRender = modal.render
    modal.render = function(target)
        originalRender(target)
        local colors = target.context.theme.Colors
        local recipientLabel = target.context.primitives.FitText(localized("TransferRecipient"), UIFont.Small, target.width - 48)
        local amountLabel = target.context.primitives.FitText(localized("TransferAmount"), UIFont.Small, target.width - 48)
        target:drawText(recipientLabel, pad, target.recipientLabelY,
            colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        target:drawText(amountLabel, pad, target.amountLabelY,
            colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        if (tonumber(target.feeRate) or 0) > 0 and target.amountEntry ~= nil then
            -- 预估手续费与服务端口径一致：按金额比例向下取整、至少 1
            local amountValue = tonumber(target.amountEntry:getText())
            local feeText = "-"
            if amountValue ~= nil
                    and amountValue == amountValue
                    and amountValue == math.floor(amountValue)
                    and amountValue >= 1 then
                feeText = tostring(math.max(1, math.floor(amountValue * target.feeRate)))
            end
            local rateText = tostring(math.floor(target.feeRate * 10000 + 0.5) / 100)
            local feeHint = target.context.primitives.FitText(
                string.format(localized("TransferFeeHint"), rateText, feeText),
                UIFont.Small, target.width - 48)
            target:drawText(feeHint, pad, target.feeHintY,
                colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
    end
    self.transferModal = modal
    ModalLayer.Open(modal, self)
    return true
end

function YeseMarket.UIShell:setSection(section)
    if section == "admin" and not isFullAdminPlayer(self.player) then
        self:showPageError(localized("PermissionDenied"))
        return false
    end
    local id = self.sectionPages[section]
    local metadata = id and navigationMetadata(id) or nil
    if metadata == nil or metadata.section ~= section or not navigationEnabled(id) then
        id = nil
        for _, candidate in ipairs(NAVIGATION) do
            if candidate.section == section and navigationEnabled(candidate.id) then
                id = candidate.id
                break
            end
        end
    end
    if id ~= nil then return self:setPage(id) end
    return false
end

function YeseMarket.UIShell:buildMainNavigation()
    local function selectSection(target, button) target:setSection(button.sectionId) end
    self.mainButtons = {}
    for _, section in ipairs(MAIN_SECTIONS) do
        local button = Primitives.CreateButton(0, 0, 1, 1, localized(SECTION_KEYS[section]), self, selectSection, "muted")
        button.sectionId = section
        button.tooltip = localized(SECTION_KEYS[section])
        button.ymMainTab = true
        button.ymNavId = "section_" .. section
        button:initialise(); button:instantiate(); self:addChild(button)
        self.mainButtons[section] = button
    end
    self.helpButton = Primitives.CreateButton(0, 0, 1, 1, localized("Market_Help"), self,
        function(target) target:setPage("guide") end, "muted")
    self.helpButton.ymCloseHotspot = true
    self.helpButton:setTitle("?")
    self.helpButton.tooltip = localized("Market_Help")
    self.helpButton:initialise(); self.helpButton:instantiate(); self:addChild(self.helpButton)
    self.adminButton = Primitives.CreateButton(0, 0, 1, 1, localized("Market_Management"), self,
        function(target)
            if isFullAdminPlayer(target.player) then target:setSection("admin") end
        end, "muted")
    self.adminButton:initialise(); self.adminButton:instantiate(); self:addChild(self.adminButton)
    self.adminButton:setVisible(isFullAdminPlayer(self.player))
    self.adminButton:setEnable(isFullAdminPlayer(self.player))
end

function YeseMarket.UIShell:layoutMainNavigation()
    if self.mainButtons == nil then return end
    local rect, scale = self.ymLayout.mainNav, self.ymLayout.headerScale
    local gap = math.max(4, math.floor(10*scale))
    local height = rect.h
    local reserved = (self.adminButton:getIsVisible() and 232 or 122)*scale
    local width = math.min(math.floor(204*scale), math.floor((rect.w-gap*3)/4))
    for index, section in ipairs(MAIN_SECTIONS) do
        local button = self.mainButtons[section]
        button:setX(rect.x+(index-1)*(width+gap)); button:setY(rect.y)
        button:setWidth(width); button:setHeight(height)
        button:setTitle(localized(SECTION_KEYS[section]))
        button.font = scale>=1 and UIFont.Medium or UIFont.Small
        button.ymFontSize = math.floor(19*scale+.5)
        button.ymNavActive = section == self.activeSection
    end
    local close = self.closeButton
    local utilityGap = math.floor(8*scale+.5)
    self.helpButton:setWidth(close.width); self.helpButton:setHeight(close.height)
    self.helpButton:setX(close.x-utilityGap-close.width); self.helpButton:setY(close.y)
    local utilityWidth = math.max(30,math.floor(110*scale))
    local utilityHeight = height-6*scale
    -- Management moves with the utility group so the balance row is clear.
    self.adminButton:setX(self.helpButton.x-utilityGap-utilityWidth)
    self.adminButton:setY(close.y+(close.height-utilityHeight)/2)
    self.adminButton:setWidth(utilityWidth); self.adminButton:setHeight(utilityHeight)
    self.adminButton.ymFontSize=16*scale
end

function YeseMarket.UIShell:buildNavigation()
    local viewport = NavigationViewport:new(0, 0, 1, 1)
    viewport.ownerShell = self
    viewport:initialise()
    viewport:instantiate()
    viewport:setScrollChildren(true)
    viewport:setVisible(self:hasNavigationChoices())
    self:addChild(viewport)
    self.navigationViewport = viewport
    self.navigationScrollBar = Primitives.AttachVerticalScroll(viewport, {})
    self:syncNavigationItems()
end

function YeseMarket.UIShell:navigationEntries()
    local entries = {}
    local isAdmin = isFullAdminPlayer(self.player)
    for _, metadata in ipairs(NAVIGATION) do
        if metadata.section == self.activeSection
                and (metadata.admin ~= true or isAdmin)
                and navigationEnabled(metadata.id) then
            entries[#entries + 1] = metadata
        end
    end
    return entries
end

function YeseMarket.UIShell:syncNavigationItems()
    local viewport = self.navigationViewport
    local entries = self:navigationEntries()
    -- Single-page sections open directly and need no sidebar controls.
    if #entries <= 1 then entries = {} end
    local wanted = {}
    for _, metadata in ipairs(entries) do wanted[metadata.id] = true end
    local changed = false
    for id, button in pairs(self.navButtons) do
        if not wanted[id] then
            button:setCapture(false)
            button:setVisible(false)
            viewport:removeChild(button)
            self.navButtons[id] = nil
            changed = true
        end
    end
    local function onNavigate(target, button)
        if target and button and button.pageId then
            target:setPage(button.pageId)
        end
    end
    for _, metadata in ipairs(entries) do
        if self.navButtons[metadata.id] == nil then
            local button = Primitives.CreateButton(0, 0, 1, 1, localized(metadata.key), self, onNavigate, "muted")
            button.pageId = metadata.id
            button.tooltip = localized(metadata.key)
            button.ymNavId = metadata.id
            button.ymNavAccent = metadata.accent or "action"
            button.ymNavActive = metadata.id == self.activePageId
            button.ymSidebar=true
            button.iconTexture=Theme.NavigationTexture(metadata.id) or shellTexture(metadata.icon)
            button:initialise()
            viewport:addChild(button)
            self.navButtons[metadata.id] = button
            changed = true
        end
    end
    if changed then
        self:releaseNavigationScroll()
        viewport:setYScroll(0)
    end
end

function YeseMarket.UIShell:layoutNavigationItems()
    local viewport = self.navigationViewport
    local y, previousGroup = 0, nil
    self.navigationSeparators = {}
    local groupGap = math.max(14, math.floor(20 * self.ymLayout.scale + .5))
    for _, metadata in ipairs(NAVIGATION) do
        local button = self.navButtons[metadata.id]
        if button ~= nil then
            if self.activeSection == "shop" and previousGroup ~= nil and metadata.group ~= previousGroup then
                self.navigationSeparators[#self.navigationSeparators + 1] = y + (groupGap - self.navigationGap) / 2
                y = y + groupGap
            end
            button:setX(4)
            button:setY(y)
            button:setWidth(math.max(1, viewport.width - 17))
            button:setHeight(self.navigationButtonHeight)
            y = y + self.navigationButtonHeight + self.navigationGap
            previousGroup = metadata.group
        end
    end
    self.navigationContentHeight = math.max(viewport.height, y)
    viewport:setScrollHeight(self.navigationContentHeight)
    viewport:setYScroll(math.max(-(self.navigationContentHeight - viewport.height), math.min(0, viewport:getYScroll())))
    self.navigationScrollBar:refresh()
end

function YeseMarket.UIShell:releaseNavigationScroll()
    if self.navigationScrollBar ~= nil then
        self.navigationScrollBar.scrolling = false
        self.navigationScrollBar:setCapture(false)
    end
end

function YeseMarket.UIShell:updateNavigationSelection(pageId)
    for _, metadata in ipairs(NAVIGATION) do
        local button = self.navButtons[metadata.id]
        if button ~= nil then
            button.ymNavActive = metadata.id == pageId
        end
    end
end

function YeseMarket.UIShell:dismissPageError()
    local dialog = self.pageErrorDialog
    self.pageErrorDialog = nil
    self.pageError = nil
    if dialog ~= nil then
        ModalLayer.Close(dialog)
    end
end

function YeseMarket.UIShell:showPageError(message)
    self:dismissPageError()
    self.pageError = tostring(message or localized("State_PageUnavailable"))
    local dialog = DialogAlert.Open(self:pageContext(), self, self.pageError, function(closedDialog)
        if self.pageErrorDialog == closedDialog then
            self.pageErrorDialog = nil
            self.pageError = nil
        end
    end)
    self.pageErrorDialog = dialog
end

function YeseMarket.UIShell:activateSamePage(params)
    local samePage = self.activePage
    if samePage == nil then
        return false
    end
    if samePage.activate then
        local ok = pcall(function() samePage:activate(params or {}) end)
        if not ok then
            self:showPageError(localized("State_PageUnavailable"))
            self:recoverActivePage(samePage, self.activePageId, true)
            return false
        end
    else
        samePage:setVisible(true)
    end
    if samePage.refresh then
        samePage:refresh({ full = true })
    end
    self:updateNavigationSelection(self.activePageId)
    self:dismissPageError()
    return true
end

function YeseMarket.UIShell:recoverActivePage(previousPage, previousPageId, wasDeactivated)
    self.activePage = previousPage
    self.activePageId = previousPageId
    if previousPage ~= nil and wasDeactivated == true then
        local restored = false
        if previousPage.activate then
            restored = pcall(function() previousPage:activate({ restore = true }) end)
        end
        if not restored then
            previousPage:setVisible(true)
        end
    end
    self:updateNavigationSelection(previousPageId)
end

function YeseMarket.UIShell:discardFailedPage(id, page)
    self.pageRoots[id] = nil
    if page ~= nil then
        if page.destroy then
            pcall(function() page:destroy() end)
        end
        if page.clearChildren then
            page:clearChildren()
        end
        if self.removeChild then
            pcall(function() self:removeChild(page) end)
        end
    end
end

function YeseMarket.UIShell:setPage(pageId, params)
    local id = tostring(pageId or "")
    if not navigationEnabled(id) then
        local disabledKey = "LotteryDisabled"
        if id == "traits" then
            disabledKey = "TraitShopDisabled"
        elseif id == "animals" or id == "animalManage" then
            disabledKey = "AnimalShopDisabled"
        elseif id == "furniture" or id == "furnitureManage" then
            disabledKey = "FurnitureSaleDisabled"
        elseif id == "auction" then
            disabledKey = "AuctionDisabled"
        end
        self:showPageError(localized(disabledKey))
        return false
    end
    local metadata = navigationMetadata(id)
    if metadata ~= nil and metadata.admin == true and not isFullAdminPlayer(self.player) then
        self:showPageError(localized("PermissionDenied"))
        return false
    end
    if id == "" then
        return false
    end
    if id == self.activePageId then
        return self:activateSamePage(params)
    end

    local previousPage = self.activePage
    local previousPageId = self.activePageId
    local nextPage = self.pageRoots[id]
    local createdPage = false
    if not nextPage then
        local errorMessage = nil
        local createOk, pageOrError, registryError = pcall(function()
            return Registry.Create(id, self:pageContext())
        end)
        if createOk then
            nextPage = pageOrError
            errorMessage = registryError
        else
            nextPage = nil
            errorMessage = pageOrError
        end
        if not nextPage then
            self:showPageError(localized("State_PageUnavailable"))
            self:recoverActivePage(previousPage, previousPageId, false)
            print("[YeseMarket][UI] page create failed id=" .. id .. " error=" .. tostring(errorMessage))
            return false
        end
        createdPage = true
        nextPage:setVisible(false)
        self:addChild(nextPage)
        self.pageRoots[id] = nextPage
    end

    if nextPage.relayout then
        local prepared, prepareError = pcall(function()
            nextPage:relayout(self.ymLayout.content)
        end)
        if not prepared then
            if createdPage then self:discardFailedPage(id, nextPage) end
            self:showPageError(localized("State_PageUnavailable"))
            self:recoverActivePage(previousPage, previousPageId, false)
            print("[YeseMarket][UI] page prepare failed id=" .. id .. " error=" .. tostring(prepareError))
            return false
        end
    end

    if previousPage then
        ModalLayer.CloseOwner(previousPage)
        if previousPage.deactivate then
            previousPage:deactivate()
        else
            previousPage:setVisible(false)
        end
    end

    local activated, activationError = pcall(function()
        if nextPage.activate then
            nextPage:activate(params or {})
        else
            nextPage:setVisible(true)
        end
    end)
    if not activated then
        nextPage:setVisible(false)
        if createdPage then self:discardFailedPage(id, nextPage) end
        self:showPageError(localized("State_PageUnavailable"))
        self:recoverActivePage(previousPage, previousPageId, true)
        print("[YeseMarket][UI] page activate failed id=" .. id .. " error=" .. tostring(activationError))
        return false
    end

    self.activePageId = id
    self.activePage = nextPage
    if metadata ~= nil then
        self.activeSection = metadata.section
        self.sectionPages[metadata.section] = id
    end
    self:refreshNavigationVisibility()
    self:dismissPageError()
    self:updateNavigationSelection(id)
    return true
end

function YeseMarket.UIShell:refresh(domains)
    if not domains or domains.full or domains.shared then self.marketFooterNextUpdateAt=0 end
    self:refreshHeaderState()
    if self.activePage and self.activePage.refresh then
        self.activePage:refresh(domains or { full = true })
    end
end

function YeseMarket.UIShell:refreshHeaderState()
    local status = Store.Status(self.player)
    local playerState = nil
    if YeseMarket.PlayerData then
        local ok, value = pcall(function() return YeseMarket.PlayerData(self.player) end)
        if ok and type(value) == "table" then
            playerState = value
        end
    end
    playerState = playerState or {}
    local constants = YeseMarket.Const or {}
    status.extraLifeCharges = math.max(0, math.floor(tonumber(playerState.extraLifeCharges) or 0))
    status.extraLifeMax = math.max(1, math.floor(tonumber(playerState.extraLifeMax) or tonumber(constants.EXTRA_LIFE_MAX) or 5))
    self.headerState = {
        coins = status.coins,
        mewCoins = status.mewCoins,
        extraLifeCharges = status.extraLifeCharges,
        extraLifeMax = status.extraLifeMax,
    }
    self:refreshTransferVisibility()
    self:layoutHeaderItems()
end

function YeseMarket.UIShell:invalidateState(mode)
    local domains = {}
    local key = tostring(mode or "full")
    domains[key] = true
    if key == "full" then
        domains = { full = true }
    end
    self:refresh(domains)
end

function YeseMarket.UIShell:refreshNavigationVisibility()
    local isAdmin = isFullAdminPlayer(self.player)
    self:syncNavigationItems()
    if self.adminButton then self.adminButton:setVisible(isAdmin); self.adminButton:setEnable(isAdmin) end
    if self.helpButton then self.helpButton:setVisible(true); self.helpButton:setEnable(true) end
    self:relayout()
end

function YeseMarket.UIShell:layoutHeaderItems()
    local scale = self.ymLayout.headerScale
    local function px(v) return math.floor(v*scale+.5) end
    local status = self.headerState or {}
    local rowHeight = px(24)
    local y = px(47)
    local right, gap = self.width-px(19),px(14)
    local transferW = self.transferButton and self.transferButton:getIsVisible() and px(96) or 0
    if transferW>0 then
        self.transferButton:setX(right-transferW);self.transferButton:setY(y)
        self.transferButton:setWidth(transferW);self.transferButton:setHeight(rowHeight)
        self.transferButton.ymFontSize=18*scale
        right=right-transferW-gap
    end
    local specs={
        {key="balance",caption=localized("StatusBalance"),value=tostring(status.coins or 0)},
        {key="mew",caption=localized("MewName"),value=tostring(status.mewCoins or 0)},
        {key="life",caption="",value=tostring(status.extraLifeCharges or 0).."/"..tostring(status.extraLifeMax or 5)},
    }
    local leftLimit = px(390)
    local available=math.max(1,right-leftLimit)
    local size=18*scale
    local function measure(compact)
        local total=gap*2
        local zoom=Theme.TextZoom(UIFont.Small,size)
        for _,spec in ipairs(specs) do
            spec.text=(not compact and spec.caption~="" and spec.caption.."  " or "")..spec.value
            spec.width=math.ceil(textWidth(UIFont.Small,spec.text)*zoom+size+px(6)+2)
            total=total+spec.width
        end
        return total
    end
    local total=measure(false)
    if total>available then size=math.max(12*scale,size*available/total);total=measure(false) end
    -- Exceptionally long balances still retain the full numeric amount.
    if total>available then
        total=measure(true)
        if total>available then
            -- Keep even unusually long numeric balances inside the row.
            local fixed = gap*2+(px(6)+2)*#specs
            size=size*math.max(1,available-fixed)/math.max(1,total-fixed)
            total=measure(true)
        end
    end
    local x=math.max(leftLimit,right-total)
    local items={}
    for _,spec in ipairs(specs) do
        items[spec.key]={x=x,y=y,width=spec.width,height=rowHeight,text=spec.text,fontSize=size}
        x=x+spec.width+gap
    end
    self.headerItems=items
end

function YeseMarket.UIShell:hasNavigationChoices()
    return #self:navigationEntries() > 1
end

function YeseMarket.UIShell:syncAdminAccess()
    if not self.adminButton then return end
    local allowed=isFullAdminPlayer(self.player)
    local metadata=navigationMetadata(self.activePageId)
    if not allowed and metadata and metadata.admin then
        self.adminButton:setVisible(false);self.adminButton:setEnable(false)
        self:setSection("shop")
        return
    end
    if self.adminButton:getIsVisible()~=allowed or self.adminButton.enable~=allowed then
        self.adminButton:setVisible(allowed);self.adminButton:setEnable(allowed)
        self:refreshNavigationVisibility()
    end
end

function YeseMarket.UIShell:relayout()
    self.ymLayout = Layout.ComputeShell(self.width, self.height, self:hasNavigationChoices())
    Theme.RefreshMetrics()
    local scale = self.ymLayout.scale
    local headerScale = self.ymLayout.headerScale
    local closeSize = math.floor(35*headerScale+.5)
    local closeMargin = math.floor(10*headerScale+.5)
    self.closeButton:setWidth(closeSize); self.closeButton:setHeight(closeSize)
    self.closeButton:setX(self.width-closeMargin-closeSize)
    self.closeButton:setY(closeMargin)
    self.headerRightBoundary = self.closeButton.x-8
    self:layoutMainNavigation()
    self:layoutHeaderItems()
    local navigation = self.ymLayout.navigation
    self.navigationViewport:setVisible(self.ymLayout.sidebarVisible)
    self.navigationViewport:setX(navigation.x + 5)
    self.navigationViewport:setY(navigation.y + 8)
    self.navigationViewport:setWidth(math.max(1, navigation.w - 10))
    self.navigationViewport:setHeight(math.max(1, navigation.h - 16))
    local gap = self.ymLayout.compact and 2 or 3
    self.navigationGap = gap
    self.navigationButtonHeight=math.max(27,math.floor(44*scale+.5))
    for _,button in pairs(self.navButtons)do
        button.ymFontSize=18*scale
        button.ymIconSize=22*scale;button.ymIconInset=11*scale;button.ymIconGap=11*scale
    end
    self:layoutNavigationItems()
    if self.activePage and self.activePage.relayout then
        self.activePage:relayout(self.ymLayout.content)
    end
end

function YeseMarket.UIShell:onResize()
    self:relayout()
end

function YeseMarket.UIShell:completeInitialOpen()
    self.initialStateReady = true
    self:refreshNavigationVisibility()
    if self.activePageId == nil or not navigationEnabled(self.activePageId) then
        self:setPage("goods")
    else
        self:refresh({ full = true })
    end
end

function YeseMarket.UIShell:finishDeferredOpen()
end

function YeseMarket.UIShell:clampToScreen()
    -- Refit after a resolution change, while ignoring legacy user-resized sizes.
    local core = getCore and getCore() or nil
    if core then
        local width, height = Layout.WindowSize(core:getScreenWidth(), core:getScreenHeight())
        if width ~= self.width or height ~= self.height then
            self:setWidth(width)
            self:setHeight(height)
            self:relayout()
        end
    end
    local x, y = clampPosition(self.x, self.y, self.width, self.height)
    self:setX(x)
    self:setY(y)
end

function YeseMarket.UIShell:close()
    self:closeTransferModal()
    ModalLayer.CloseAll()
    self.pageErrorDialog = nil
    self.pageError = nil
    self:releaseNavigationScroll()
    if self.navigationViewport ~= nil then
        self.navigationViewport:setVisible(false)
        self.navigationViewport:setYScroll(0)
    end
    if self.activePage and self.activePage.deactivate then
        self.activePage:deactivate()
    end
    for _, page in pairs(self.pageRoots) do
        if page and page.destroy then
            page:destroy()
        end
        if page and page.clearChildren then
            page:clearChildren()
        end
    end
    self.pageRoots = {}
    self.activePage = nil
    self.activePageId = nil
    self.transferButton = nil
    self.headerItems = {}
    self:clearChildren()
    self:setCapture(false)
    self:setVisible(false)
    self:removeFromUIManager()
    YeseMarket.WindowX = self.x
    YeseMarket.WindowY = self.y
    YeseMarket.WindowWidth = self.width
    YeseMarket.WindowHeight = self.height
    if YeseMarket.Window == self then
        YeseMarket.Window = nil
    end
end

function YeseMarket.UIShell:onMouseDown(x, y)
    if y <= (self.ymLayout and self.ymLayout.topBar.h or 52) then
        local button = self.transferButton
        if button ~= nil and button:getIsVisible()
                and x >= button.x and x <= button.x + button.width
                and y >= button.y and y <= button.y + button.height then
            return false
        end
        self.draggingTitle = true
        self.dragX = x
        self.dragY = y
        self:setCapture(true)
        self:bringToTop()
        return true
    end
    return false
end

function YeseMarket.UIShell:onMouseMove(dx, dy)
    if self.draggingTitle then
        self:setX(self.x + dx)
        self:setY(self.y + dy)
        return true
    end
    return false
end

function YeseMarket.UIShell:onMouseMoveOutside(dx, dy)
    return self:onMouseMove(dx, dy)
end

function YeseMarket.UIShell:finishDrag()
    self.draggingTitle = false
    self:setCapture(false)
    self:clampToScreen()
end

function YeseMarket.UIShell:onMouseUp(x, y)
    self:finishDrag()
    return true
end

function YeseMarket.UIShell:onMouseUpOutside(x, y)
    self:finishDrag()
    return true
end

function YeseMarket.UIShell:prerender()
    self:syncAdminAccess()
    local layout=self.ymLayout
    local scale=layout.headerScale
    local function px(v)return math.floor(v*scale+.5)end
    Theme.DrawSurface(self,"Surface_Frame",0,0,self.width,self.height)
    Theme.DrawShellHeader(self,px(4),px(4),self.width-px(8),px(118),px(118))
    self:drawRect(px(3),px(122),self.width-px(6),1,.65,.43,.40,.33)
    local nav=layout.navigation
    if layout.sidebarVisible then self:drawRect(nav.x,nav.y,nav.w,nav.h,1,.105,.101,.095) end
    local body=layout.body
    Theme.DrawBody(self,body.x,body.y,body.w,body.h)
    local style=Theme.JournalStyle
    for _,button in ipairs({self.closeButton,self.helpButton})do
        local hover=button.mouseOver==true and button:isMouseOver()
        style.quietButton(self,button.x,button.y,button.width,button.height,hover,button.pressed)
        local g=px(20)
        if button==self.closeButton then
            Theme.DrawTexture(self,"UI_Close",button.x+(button.width-g)/2,button.y+(button.height-g)/2,
                g,g,hover and 1 or .8,hover and Colors.Action or Colors.TextMuted)
        else Theme.Write(self,"?",button.x+button.width/2,button.y+(button.height-g)/2,
            UIFont.Small,hover and Colors.Action or Colors.TextMuted,g,"center") end
    end
    style.frame(self,0,0,self.width,self.height,scale)
end

function YeseMarket.UIShell:drawHeaderPill(x,y,width,height,icon,value,color,fontSize)
    local scale=self.ymLayout.headerScale
    local size=fontSize or 18*scale
    local textX=x
    if icon then
        self:drawTextureScaled(icon,x,y+(height-size)/2,size,size,1,color.r,color.g,color.b)
        textX=x+size+6*scale
    end
    local zoom=Theme.TextZoom(UIFont.Small,size)
    local text=Primitives.FitText(value,UIFont.Small,math.max(0,width-(textX-x))/zoom)
    Theme.Write(self,text,textX,y+(height-size)/2,UIFont.Small,color,size)
end

function YeseMarket.UIShell:updateMarketRefreshFooter()
    local now = getTimestampMs and getTimestampMs() or 0
    if self.marketFooterMessage and now<(self.marketFooterNextUpdateAt or 0) then return end
    self.marketFooterNextUpdateAt=now+30000
    local econ=YeseMarket.DataBucket(YeseMarket.Const.ECONOMY_KEY)
    local nextHour=tonumber(econ.nextRefreshWorldHours)
    local gameTime=getGameTime and getGameTime()
    self.marketFooterMessage=localized("Market_RefreshLoading")
    if not nextHour or not gameTime then return end
    local remaining=math.max(0,nextHour-gameTime:getWorldAgeHours())
    -- Ten game-minute buckets, rounded up: never advertise a premature refresh.
    local minutes=math.ceil(remaining*6)*10
    self.marketFooterMessage=minutes>0 and localized("Market_RefreshTime",string.format("%02d:%02d",math.floor(minutes/60),minutes%60))
        or localized("Market_Refreshing")
    -- Normal countdown updates make no requests. Prefer the server's daily
    -- broadcast; only a still-expired deadline triggers a bounded fallback.
    if remaining<=0 and (not self.marketRefreshRequestedAt or now-self.marketRefreshRequestedAt>=60000) then
        self.marketRefreshRequestedAt=now
        Actions.Send("RequestState",{})
    end
end

function YeseMarket.UIShell:render()
    local scale=self.ymLayout.headerScale
    local function px(v) return math.floor(v*scale+.5) end
    local style=Theme.JournalStyle
    style.text(self,localized("BrandName"),px(112),px(11),UIFont.Large,Colors.Action,30*scale,true)
    style.text(self,getText("IGUI_MewrenJournal_Byline"),px(112),px(49),UIFont.Small,Colors.Text,18*scale,true)
    local items=self.headerItems or {}
    for _,spec in ipairs({{"balance",Colors.Currency,Theme.Texture("UI_Coin")},
            {"mew",Colors.MewCurrency,Theme.Texture("UI_Coin")},
            {"life",Colors.TextMuted,shellTexture("status_extra_life.png")}}) do
        local item=items[spec[1]]
        if item then self:drawHeaderPill(item.x,item.y,item.width,item.height,spec[3],item.text,spec[2],item.fontSize) end
    end
    if MARKET_PAGES[self.activePageId] then
        self:updateMarketRefreshFooter()
        local message=self.marketFooterMessage or localized("Market_RefreshLoading")
        local c = Colors.TextMuted
        local size=math.max(11,14*scale)
        Theme.Write(self,message,self.width-px(27),self.height-size-8,UIFont.Small,c,size,"right")
    end
end

return YeseMarket.UIShell
