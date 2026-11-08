require "MewrenTrading/ui/primitives"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "MewrenTrading/catalog"
require "MewrenTrading/managed_catalog"
require "MewrenTrading/client_api"

YeseMarket = YeseMarket or {}
if YeseMarket.RecycleContextLoaded then
    return
end
YeseMarket.RecycleContextLoaded = true

-- 管理员物品右键「加入回收 / 取消回收」：按物品 fullType 写入/删除托管目录的
-- 回收配置（复用 SaveManagedCatalogItem / RemoveManagedCatalogItem，服务端照旧
-- 校验管理员权限与记录合法性）。已上架售卖的商品与已可回收的物品不显示
-- 「加入回收」；已可回收的物品显示「取消回收」。菜单只对管理员可见，
-- 目录状态（configuredByFullType）来自 ManagedCatalogState 回包，未加载时
-- 先请求一次目录，本次不显示菜单。

local function text(key, ...)
    if YeseMarket.Text then
        return YeseMarket.Text(key, ...)
    end
    return key
end

local Prompt = ISPanel:derive("YeseMarketRecycleAddPrompt")

function Prompt:centerOnScreen(width, height)
    local core = getCore and getCore() or nil
    local screenW = core and tonumber(core:getScreenWidth()) or 1100
    local screenH = core and tonumber(core:getScreenHeight()) or 720
    self:setX(math.max(0, math.floor((screenW - width) / 2)))
    self:setY(math.max(0, math.floor((screenH - height) / 2)))
    self:setWidth(width)
    self:setHeight(height)
end

function Prompt:new(fullType, displayName)
    local o = ISPanel.new(self, 0, 0, 340, 170)
    o:centerOnScreen(340, 170)
    o.fullType = fullType
    o.displayName = displayName
    o.background = false
    o.border = false
    o.backgroundColor = { r = 0.08, g = 0.08, b = 0.09, a = 0.95 }
    o.borderColor = { r = 0.6, g = 0.6, b = 0.6, a = 1 }
    o.moveWithMouse = true
    return o
end

function Prompt:initialise()
    ISPanel.initialise(self)
    self:instantiate()

    self.priceEntry = YeseMarket.UIPrimitives.CreateTextEntry(20, 78, 140, "", {height=28})
    self.priceEntry:initialise()
    self.priceEntry:instantiate()
    self.priceEntry:setOnlyNumbers(true)
    self:addChild(self.priceEntry)

    self.confirmButton = YeseMarket.UIPrimitives.CreateButton(20, 122, 140, 30, text("RecycleAddConfirm"), self, function(target)
        target:onConfirm()
    end)
    self.confirmButton:initialise()
    self.confirmButton:instantiate()
    self.confirmButton.enable = false
    self:addChild(self.confirmButton)

    self.cancelButton = YeseMarket.UIPrimitives.CreateButton(180, 122, 140, 30, text("Cancel"), self, function(target)
        target:close()
    end)
    self.cancelButton:initialise()
    self.cancelButton:instantiate()
    self:addChild(self.cancelButton)
end

local function validPrice(text_)
    local price = tonumber(text_ or "")
    local maximum = (YeseMarket.Const and YeseMarket.Const.MAX_ADMIN_MARKET_PRICE) or 999999
    if price == nil or price ~= math.floor(price) or price < 1 or price > maximum then
        return nil
    end
    return math.floor(price)
end

function Prompt:prerender()
    local t=YeseMarket.UITheme
    t.DrawRoundedSurface(self,0,0,self.width,self.height,{surface="Surface_Frame"})
    t.DrawTexture(self,"Surface_Header",5,5,self.width-10,48)
end

function Prompt:render()
    ISPanel.render(self)
    self:drawTextCentre(text("RecycleAddTitle"), self.width / 2, 12, 1, 1, 1, 1, UIFont.Medium)
    self:drawTextCentre(tostring(self.displayName or ""), self.width / 2, 38, 0.85, 0.85, 0.85, 1, UIFont.Small)
    local priceLabel = "RecycleAddPriceLabel"
    local catalog = YeseMarket.ManagedCatalog
    if catalog ~= nil and catalog.RecycleByItemWeight ~= nil and catalog.RecycleByItemWeight() == true then
        priceLabel = "RecycleAddPriceLabelByWeight"
    end
    self:drawText(text(priceLabel), 20, 60, 0.8, 0.8, 0.8, 1, UIFont.Small)

    self.confirmButton.enable = validPrice(self.priceEntry and self.priceEntry:getText()) ~= nil
end

function Prompt:close()
    self:removeFromUIManager()
end

function Prompt:onConfirm()
    local price = validPrice(self.priceEntry and self.priceEntry:getText())
    if price == nil then
        return
    end
    if YeseMarket.SendMarketCommand then
        YeseMarket.SendMarketCommand("SaveManagedCatalogItem", {
            fullType = self.fullType,
            recycleEnabled = true,
            recyclePrice = price,
        })
    end
    self:close()
end

local function isFullAdminPlayer(player)
    if player == nil or not YeseMarket.IsFullAdmin then
        return false
    end
    local ok, result = pcall(YeseMarket.IsFullAdmin, player)
    return ok and result == true
end

local catalogRequested = false

local function catalogRecord(fullType)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil then
        return nil, false
    end
    local configured = client.configuredByFullType
    if type(configured) ~= "table" then
        return nil, false
    end
    return configured[fullType], true
end

-- 目录未加载时请求一次（单机走桥接同步回包，请求后可立即读到记录）。
local function resolveRecord(fullType)
    local record, loaded = catalogRecord(fullType)
    if not loaded and not catalogRequested then
        if YeseMarket.SendMarketCommand and YeseMarket.SendMarketCommand("RequestManagedCatalog", {}) == true then
            catalogRequested = true
        end
        record, loaded = catalogRecord(fullType)
    end
    return record, loaded
end

local function scriptItemFor(fullType)
    if YeseMarket.GetScriptItem == nil then
        return nil
    end
    local ok, scriptItem = pcall(YeseMarket.GetScriptItem, fullType)
    if ok then
        return scriptItem
    end
    return nil
end

local function displayNameOf(scriptItem, fullType)
    if scriptItem ~= nil and scriptItem.getDisplayName ~= nil then
        local ok, name = pcall(function()
            return scriptItem:getDisplayName()
        end)
        if ok and name ~= nil and tostring(name) ~= "" then
            return tostring(name)
        end
    end
    return fullType
end

-- 与服务端 resolveManagedItem 同一套资格过滤：不合格物品（隐藏/废弃/无图标）
-- 即使显示菜单也只会被服务端拒绝，直接不显示。
local function eligibleForCatalog(fullType)
    local M = YeseMarket.ManagedCatalog
    local scriptItem = scriptItemFor(fullType)
    if scriptItem == nil or M == nil or M.IsEligibleScriptItem == nil then
        return false
    end
    local ok, result = pcall(M.IsEligibleScriptItem, scriptItem)
    return ok and result == true
end

local function addRecycleContext(playerNum, context, items, test)
    if test then
        return
    end
    if context == nil or context.addOption == nil then
        return
    end
    local player = getSpecificPlayer and getSpecificPlayer(tonumber(playerNum) or 0) or nil
    if not isFullAdminPlayer(player) then
        return
    end
    local clicked = items and items[1]
    if clicked and not instanceof(clicked, "InventoryItem") then
        clicked = clicked.items and clicked.items[1] or nil
    end
    if clicked == nil or clicked.getFullType == nil then
        return
    end
    local ok, fullType = pcall(function()
        return clicked:getFullType()
    end)
    if not ok or type(fullType) ~= "string" or fullType == "" then
        return
    end

    local record, loaded = resolveRecord(fullType)
    if not loaded then
        return
    end

    if type(record) == "table" and record.recycleEnabled == true then
        context:addOption(text("RecycleRemoveContext"), clicked, function()
            if YeseMarket.SendMarketCommand then
                YeseMarket.SendMarketCommand("RemoveManagedCatalogItem", { fullType = fullType })
            end
        end)
        return
    end
    -- 售卖商品不显示回收菜单（回收与售卖互斥，见 NormalizeRecord 冲突规则）
    if type(record) == "table" and record.marketChannel ~= nil then
        return
    end
    if not eligibleForCatalog(fullType) then
        return
    end

    local displayName = displayNameOf(scriptItemFor(fullType), fullType)
    context:addOption(text("RecycleAddContext"), clicked, function()
        local prompt = Prompt:new(fullType, displayName)
        prompt:initialise()
        prompt:addToUIManager()
        if prompt.bringToTop then
            prompt:bringToTop()
        end
    end)
end

Events.OnFillInventoryObjectContextMenu.Add(addRecycleContext)
