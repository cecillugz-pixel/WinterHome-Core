require "MewrenTrading/ui/page_registry"
local Grid = require "MewrenTrading/ui/components/catalogue_grid"
YeseMarket = YeseMarket or {}
local function integer(v) return math.max(0, math.floor(tonumber(v) or 0)) end
local function furnitureDisplayName(fullType)
    local value = tostring(fullType or "")
    if value == "" then
        return ""
    end
    local F = YeseMarket.FurnitureCatalog
    if F ~= nil and F.DisplayNameForId ~= nil then
        local ok, name = pcall(F.DisplayNameForId, value)
        if ok and name ~= nil and tostring(name) ~= "" then
            return tostring(name)
        end
    end
    if Translator ~= nil and Translator.getItemNameFromFullType ~= nil then
        local ok, name = pcall(function()
            return Translator.getItemNameFromFullType(value)
        end)
        if ok and name ~= nil and tostring(name) ~= "" then
            return tostring(name)
        end
    end
    return value
end

local function itemTexture(fullType)
    local value = tostring(fullType or "")
    local F = YeseMarket.FurnitureCatalog
    if F ~= nil and F.IsSpriteCatalogId ~= nil and F.IsSpriteCatalogId(value) then
        -- sprite 类家具无脚本物品：优先直接取 tile 贴图（原版物品图标同一来源），
        -- instanceItem 兜底
        if F.TileTexture ~= nil then
            local direct = F.TileTexture(F.SpriteNameFromCatalogId(value))
            if direct ~= nil then
                return direct
            end
        end
        local ok, texture = pcall(function()
            local item = instanceItem(value)
            if item == nil then return nil end
            if item.getTexture ~= nil then
                local tex = item:getTexture()
                if tex ~= nil then return tex end
            end
            if item.getNormalTexture ~= nil then
                return item:getNormalTexture()
            end
            return nil
        end)
        if ok then return texture end
        return nil
    end
    local manager = getScriptManager and getScriptManager() or nil
    if manager == nil or manager.getItem == nil then return nil end
    local ok, item = pcall(function() return manager:getItem(value) end)
    if not ok or item == nil or item.getNormalTexture == nil then return nil end
    ok, item = pcall(function() return item:getNormalTexture() end)
    if ok then return item end
    return nil
end

local function furniturePieceSuffix(fullType)
    local F = YeseMarket.FurnitureCatalog
    if F == nil or F.DeliveryPieceCount == nil then
        return ""
    end
    local ok, count = pcall(F.DeliveryPieceCount, fullType)
    if ok and tonumber(count) ~= nil and count > 1 then
        return getText("IGUI_WinterHome0844_4d4655d116f7") .. tostring(count)
    end
    return ""
end


local function create(context)
    return Grid.Create(context, {
        title = "Furniture_Title",
        rows = function(snapshot, ctx)
            local result = {}
            for _, row in ipairs(snapshot.furnitureCatalog or {}) do
                if type(row) == "table" and row.enabled == true and row.marketVisible == true and tostring(row.fullType or "") ~= "" then
                    result[#result + 1] = { id = row.fullType, raw = row, name = furnitureDisplayName(row.fullType) .. furniturePieceSuffix(row.fullType),
                        largePreview = true, texture = itemTexture(row.fullType), price = integer(row.price), description = tostring(row.description or ""),
                        badge = ctx.text("Market_Rotation") }
                end
            end
            return result
        end,
        command = function(row) return "BuyFurniture", { fullType = row.fullType, count = 1 } end,
    })
end
YeseMarket.UIPageRegistry.Register("furniture", create)
return { Create = create }
