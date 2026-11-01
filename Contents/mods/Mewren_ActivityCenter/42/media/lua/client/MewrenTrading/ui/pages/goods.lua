require "MewrenTrading/ui/page_registry"
local Grid = require "MewrenTrading/ui/components/catalogue_grid"
YeseMarket = YeseMarket or {}
local function trendTexture(row)
    local trend = row and row.marketTrend
    if (trend == "up" or trend == "down") and getTexture then
        return getTexture("media/textures/ui/trend_" .. trend .. ".png")
    end
    return nil
end
local function integer(v) return math.max(0, math.floor(tonumber(v) or 0)) end
local function itemId(item)
    return tostring(item and (item.id or item.item) or "")
end

local function scriptItem(item)
    local id = itemId(item)
    local manager = getScriptManager and getScriptManager() or nil
    if manager == nil or id == "" then return nil end
    local ok, value = pcall(function() return manager:getItem(id) end)
    if ok then return value end
    return nil
end

local function safeDisplayName(value, item)
    local name = tostring(value or "")
    name = string.gsub(name, "^%s+", "")
    name = string.gsub(name, "%s+$", "")
    if name == "" then return nil end
    if name == tostring(item and item.id or "") or name == tostring(item and item.item or "") then
        return nil
    end
    if string.sub(name, 1, 5) == "IGUI_" or string.sub(name, 1, 3) == "UI_" then
        return nil
    end
    if string.match(name, "^[%w_%-]+%.[%w_%-%.]+$") ~= nil then
        return nil
    end
    return name
end

local function resolvedItemName(item)
    local definition = scriptItem(item)
    if definition ~= nil and definition.getDisplayName ~= nil then
        local nameOk, name = pcall(function() return definition:getDisplayName() end)
        if nameOk then
            local safeName = safeDisplayName(name, item)
            if safeName ~= nil then return safeName end
        end
    end
    local explicitName = safeDisplayName(item and item.displayName, item)
    if explicitName ~= nil then return explicitName end
    return safeDisplayName(item and item.name, item)
end

local function itemName(context, item)
    return resolvedItemName(item) or context.text("ItemUnavailable")
end

local function itemSortName(item)
    return resolvedItemName(item) or itemId(item)
end

local function itemTexture(item)
    local definition = scriptItem(item)
    if definition == nil then return nil end
    local ok, texture = pcall(function() return definition:getNormalTexture() end)
    if ok then return texture end
    return nil
end

local function normalizedCategory(rawCategory)
    local value = tostring(rawCategory or "other")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    if value == "" then value = "other" end
    return string.lower(value)
end

local function categoryLabel(context, rawCategory)
    local raw = tostring(rawCategory or "other")
    if raw == "" then raw = "other" end
    local normalized = normalizedCategory(raw)
    local marketKey = "Category_" .. normalized
    local marketFullKey = "IGUI_YeseMarket_" .. marketKey
    local marketLabel = context.text(marketKey)
    if marketLabel ~= nil and marketLabel ~= "" and marketLabel ~= marketKey and marketLabel ~= marketFullKey then
        return marketLabel
    end
    if getTextOrNull ~= nil then
        local officialCandidates = { raw }
        local titleCase = string.upper(string.sub(normalized, 1, 1)) .. string.sub(normalized, 2)
        if titleCase ~= raw then table.insert(officialCandidates, titleCase) end
        for _, candidate in ipairs(officialCandidates) do
            local ok, officialLabel = pcall(function()
                return getTextOrNull("IGUI_ItemCat_" .. candidate)
            end)
            if ok and officialLabel ~= nil and tostring(officialLabel) ~= "" then
                return tostring(officialLabel)
            end
        end
    end
    return context.text("Category_other")
end

local function optionalCategoryLabel(context, rawCategory)
    if rawCategory == nil then return nil end
    local raw = tostring(rawCategory)
    raw = string.gsub(raw, "^%s+", "")
    raw = string.gsub(raw, "%s+$", "")
    if raw == "" then return nil end
    return categoryLabel(context, raw)
end


local MysteryBoxRollDialog = require "MewrenTrading/ui/dialogs/mystery_box_roll"
local function create(context)
    local root = Grid.Create(context, {
        title = "Goods_Title", quantity = true,
        rows = function(snapshot, ctx)
            local result = {}
            for _, row in ipairs(snapshot.goods or {}) do
                if type(row) == "table" and row.marketVisible ~= false and row.marketPrice ~= nil and row.marketStock ~= nil and itemId(row) ~= "" then
                    local cat = normalizedCategory(row.detailCategory)
                    result[#result + 1] = { id = itemId(row), raw = row, name = itemName(ctx, row), texture = itemTexture(row),
                        trendTexture = trendTexture(row), price = integer(row.marketPrice), stock = integer(row.marketStock), valid = scriptItem(row) ~= nil,
                        category = cat, categoryName = categoryLabel(ctx, row.detailCategory),
                        description = tostring(row.description or optionalCategoryLabel(ctx, row.detailCategory) or ""),
                        badge = ctx.text(row.alwaysAvailable == true and "Market_Permanent" or "Market_Rotation") }
                end
            end
            return result
        end,
        command = function(row, amount) return "BuyGoods", { id = itemId(row), amount = amount } end,
        activated = function(root) YeseMarket.ActiveGoodsPage = root end,
        deactivated = function(root)
            if YeseMarket.ActiveGoodsPage == root then YeseMarket.ActiveGoodsPage = nil end
            root.activeMysteryBoxRollModal = nil
        end,
    })
    function root:onOpenMysteryBox()
        if self.mysteryBoxPending == true then return end
        local sent = self.context.actions.Send("OpenMysteryBox", {})
        self.mysteryBoxPending = sent == true
        self:rebuild()
    end

    -- 盲盒轮盘揭示：关旧开新（动画中再次开盒由这里兜住），payload 非法时 Create 返回 nil 不弹窗
    function root:openMysteryBoxRoll(payload)
        if not self.active then return end
        local dialogModule = MysteryBoxRollDialog or YeseMarket.DialogMysteryBoxRoll
        if dialogModule == nil or dialogModule.Create == nil then return end
        if self.activeMysteryBoxRollModal ~= nil and self.context ~= nil and self.context.modalLayer ~= nil then
            self.context.modalLayer.Close(self.activeMysteryBoxRollModal)
            self.activeMysteryBoxRollModal = nil
        end
        local modal = dialogModule.Create(self.context, self, payload or {})
        if modal ~= nil and self.context ~= nil and self.context.modalLayer ~= nil then
            self.activeMysteryBoxRollModal = modal
            if self.context.modalLayer.Open(modal, self) ~= true then
                self.activeMysteryBoxRollModal = nil
            end
        end
    end

    -- 轮盘 modal 关闭回调：复位防连点标志
    function root:onMysteryBoxRollClosed()
        self.mysteryBoxPending = false
        self:rebuild()
    end


    local refresh = root.refresh
    function root:refresh(domains)
        refresh(self, domains)
        if domains == nil or domains.full or domains.player or domains.shared then self.mysteryBoxPending = false end
        if self.extraButton then
            local wasVisible = self.extraButton:getIsVisible()
            self.extraButton:setVisible(YeseMarket.Const.MYSTERY_BOX_ENABLED == true)
            self.extraButton:setEnable(self.mysteryBoxPending ~= true)
            self.extraButton:setTitle(context.text("MysteryBoxOpen", YeseMarket.Const.MYSTERY_BOX_PRICE or 100))
            if wasVisible~=self.extraButton:getIsVisible() then
                self:relayout({x=self.x,y=self.y,w=self.width,h=self.height})
            end
        end
    end
    root.extraButton = context.primitives.CreateButton(0, 0, 1, 1, context.text("MysteryBoxOpen", YeseMarket.Const.MYSTERY_BOX_PRICE or 100), root,
        function(target) target:onOpenMysteryBox() end, "purchase")
    root.extraButton:initialise(); root.extraButton:instantiate(); root:addChild(root.extraButton)
    root.extraButton:setVisible(YeseMarket.Const.MYSTERY_BOX_ENABLED == true)
    return root
end
YeseMarket.UIPageRegistry.Register("goods", create)
return { Create = create, ProductView = function(ctx, row)
    local cat=normalizedCategory(row.detailCategory)
    return {id=itemId(row),raw=row,name=itemName(ctx,row),texture=itemTexture(row),
        trendTexture=trendTexture(row),price=integer(row.marketPrice),stock=integer(row.marketStock),valid=scriptItem(row)~=nil,
        category=cat,categoryName=categoryLabel(ctx,row.detailCategory),
        description=tostring(row.description or optionalCategoryLabel(ctx,row.detailCategory) or ""),
        badge=ctx.text(row.alwaysAvailable==true and "Market_Permanent" or "Market_Rotation")}
end }
