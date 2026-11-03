require "MewrenTrading/ui/primitives"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "MewrenTrading/furniture_catalog"

YeseMarket = YeseMarket or {}
if YeseMarket.FurnitureContextLoaded then
    return
end
YeseMarket.FurnitureContextLoaded = true

-- 管理员世界右键「上架到家具城」：模组地图家具大多没有脚本物品（纯 tile 可搬），
-- 管理页只列已配置条目，上架入口在这里。点击后弹价格输入窗，确认即按
-- "Moveables.<spriteName>" 目录 id 上架（enabled=true），之后可进家具管理页改价/下架/删除。

local function text(key, ...)
    if YeseMarket.Text then
        return YeseMarket.Text(key, ...)
    end
    return key
end

local Prompt = ISPanel:derive("YeseMarketFurnitureListPrompt")

function Prompt:centerOnScreen(width, height)
    local core = getCore and getCore() or nil
    local screenW = core and tonumber(core:getScreenWidth()) or 1100
    local screenH = core and tonumber(core:getScreenHeight()) or 720
    self:setX(math.max(0, math.floor((screenW - width) / 2)))
    self:setY(math.max(0, math.floor((screenH - height) / 2)))
    self:setWidth(width)
    self:setHeight(height)
end

function Prompt:new(catalogId, displayName)
    local o = ISPanel.new(self, 0, 0, 340, 170)
    o:centerOnScreen(340, 170)
    o.catalogId = catalogId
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

    self.confirmButton = YeseMarket.UIPrimitives.CreateButton(20, 122, 140, 30, text("FurnitureListConfirm"), self, function(target)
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

function Prompt:prerender()
    local t=YeseMarket.UITheme
    t.DrawRoundedSurface(self,0,0,self.width,self.height,{surface="Surface_Frame"})
    t.DrawTexture(self,"Surface_Header",5,5,self.width-10,48)
end

function Prompt:render()
    ISPanel.render(self)
    self:drawTextCentre(text("FurnitureListTitle"), self.width / 2, 12, 1, 1, 1, 1, UIFont.Medium)
    self:drawTextCentre(tostring(self.displayName or ""), self.width / 2, 38, 0.85, 0.85, 0.85, 1, UIFont.Small)
    self:drawText(text("FurnitureListPriceLabel"), 20, 60, 0.8, 0.8, 0.8, 1, UIFont.Small)

    local price = tonumber(self.priceEntry and self.priceEntry:getText() or "")
    local maximum = (YeseMarket.Const and YeseMarket.Const.MAX_ADMIN_MARKET_PRICE) or 999999
    local valid = price ~= nil and price == math.floor(price) and price >= 1 and price <= maximum
    self.confirmButton.enable = valid == true
end

function Prompt:close()
    self:removeFromUIManager()
end

function Prompt:onConfirm()
    local price = tonumber(self.priceEntry and self.priceEntry:getText() or "")
    local maximum = (YeseMarket.Const and YeseMarket.Const.MAX_ADMIN_MARKET_PRICE) or 999999
    if price == nil or price ~= math.floor(price) or price < 1 or price > maximum then
        return
    end
    if YeseMarket.SendMarketCommand then
        YeseMarket.SendMarketCommand("SaveFurnitureCatalogEntry", {
            fullType = self.catalogId,
            price = math.floor(price),
            enabled = true,
        })
    end
    self:close()
end

local function movableSpriteName(object)
    if object == nil or not object.getSprite then
        return nil
    end
    local ok, name = pcall(function()
        local sprite = object:getSprite()
        if sprite == nil then
            return nil
        end
        local props = sprite:getProperties()
        if props == nil or not props:has("IsMoveAble") or not props:has("CustomName") then
            return nil
        end
        local spriteName = sprite:getName()
        if type(spriteName) ~= "string" or spriteName == "" then
            return nil
        end
        return spriteName
    end)
    if ok then
        return name
    end
    return nil
end

local function isFullAdminPlayer(player)
    if player == nil or not YeseMarket.IsFullAdmin then
        return false
    end
    local ok, result = pcall(YeseMarket.IsFullAdmin, player)
    return ok and result == true
end

local function addFurnitureListOption(playerNum, context, worldObjects, test)
    if test then
        return
    end
    if YeseMarket.Const and YeseMarket.Const.FURNITURE_SALE_ENABLED == false then
        return
    end
    if context == nil or context.addOption == nil then
        return
    end
    local player = getSpecificPlayer and getSpecificPlayer(tonumber(playerNum) or 0) or nil
    if not isFullAdminPlayer(player) then
        return
    end
    local F = YeseMarket.FurnitureCatalog
    if F == nil then
        return
    end
    for _, object in ipairs(worldObjects or {}) do
        local spriteName = movableSpriteName(object)
        if spriteName ~= nil then
            local catalogId = F.SPRITE_PREFIX .. spriteName
            local displayName = F.DisplayNameForId(catalogId)
            local label = text("FurnitureListContext", tostring(displayName))
            if string.find(label, "%s", 1, true) ~= nil then
                local formattedOk, formatted = pcall(string.format, label, tostring(displayName))
                if formattedOk and formatted ~= nil then
                    label = formatted
                end
            end
            context:addOption(label, nil, function()
                local prompt = Prompt:new(catalogId, displayName)
                prompt:initialise()
                prompt:addToUIManager()
                if prompt.bringToTop then
                    prompt:bringToTop()
                end
            end)
            return
        end
    end
end

Events.OnFillWorldObjectContextMenu.Add(addFurnitureListOption)
