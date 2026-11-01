require "MewrenTrading/settings"
require "MewrenTrading/catalog"

YeseMarket = YeseMarket or {}
if YeseMarket.FurnitureCatalogLoaded then
    return
end
YeseMarket.FurnitureCatalogLoaded = true

YeseMarket.FurnitureCatalog = YeseMarket.FurnitureCatalog or {}
local M = YeseMarket.FurnitureCatalog

local safeCall = YeseMarket.SafeValue

-- 家具物品判定（已核实 B42 原版脚本 media/scripts/generated/items/moveable.txt）：
-- 具体家具是 ItemType = base:moveable 且带 WorldObjectSprite 的物品（如 Base.Mov_*），
-- 通用占位 Base.Moveable 没有 WorldObjectSprite，售出后无法放置成具体家具，必须排除。
-- fullType 前缀与 TypeString 在 B42 都不可靠，判定用 instanceItem + instanceof "Moveable"。

local moveableInstanceCache = {}

local function isMoveableInstance(fullType)
    local cached = moveableInstanceCache[fullType]
    if cached ~= nil then
        return cached
    end
    local result = false
    if instanceItem then
        local ok, item = pcall(function()
            return instanceItem(fullType)
        end)
        if ok and item then
            result = instanceof(item, "Moveable")
        end
    end
    moveableInstanceCache[fullType] = result
    return result
end

local function fullTypeFor(scriptItem)
    local fullType = safeCall(scriptItem, "getFullName", "")
    if fullType and fullType ~= "" then
        return fullType
    end
    local moduleName = safeCall(scriptItem, "getModuleName", "")
    local name = safeCall(scriptItem, "getName", "")
    if moduleName ~= "" and name ~= "" then
        return tostring(moduleName) .. "." .. tostring(name)
    end
    return ""
end

function M.IsFurnitureScriptItem(scriptItem)
    if not scriptItem then
        return false
    end
    if safeCall(scriptItem, "getObsolete", false) then
        return false
    end
    if safeCall(scriptItem, "isHidden", false) then
        return false
    end
    local worldSprite = safeCall(scriptItem, "getWorldObjectSprite", nil)
    if type(worldSprite) ~= "string" or worldSprite == "" then
        return false
    end
    local fullType = fullTypeFor(scriptItem)
    if fullType == "" then
        return false
    end
    return isMoveableInstance(fullType)
end

function M.IsFurnitureFullType(fullType)
    if type(fullType) ~= "string" or fullType == "" then
        return false
    end
    if not YeseMarket.GetScriptItem then
        return false
    end
    local scriptItem = YeseMarket.GetScriptItem(fullType)
    if not scriptItem then
        return false
    end
    return M.IsFurnitureScriptItem(scriptItem)
end

local function positiveInteger(value, maximum)
    local number = tonumber(value)
    if number == nil or number ~= number then return nil end
    if number < 1 or number > maximum then return nil end
    if math.floor(number) ~= number then return nil end
    return number
end

local function priceMaximum()
    local constants = YeseMarket.Const or {}
    return tonumber(constants.MAX_ADMIN_MARKET_PRICE) or 999999
end

-- ===== sprite 类家具（纯 tile 可搬，无脚本物品；模组地图家具大多是这种） =====
-- 目录 id 统一用 "Moveables.<spriteName>"：InventoryItemFactory 对该前缀特判，
-- 生成通用 Moveable 并 ReadFromWorldSprite（42.20 反编译 InventoryItemFactory.java:85-131），
-- 与原版搬运拾取得到的物品完全一致。显示名来自 tile 的 GroupName/CustomName 属性
-- 经 Translator.getMoveableDisplayName 查 Moveables.json。

M.SPRITE_PREFIX = "Moveables."

function M.IsSpriteCatalogId(id)
    if type(id) ~= "string" then
        return false
    end
    if string.sub(id, 1, string.len(M.SPRITE_PREFIX)) ~= M.SPRITE_PREFIX then
        return false
    end
    -- 通用占位本身不是具体家具
    return id ~= M.SPRITE_PREFIX .. "Moveable"
end

function M.SpriteNameFromCatalogId(id)
    if not M.IsSpriteCatalogId(id) then
        return nil
    end
    return string.sub(id, string.len(M.SPRITE_PREFIX) + 1)
end

-- 注意：不能用 IsoSpriteManager.instance:getSprite(name) 探测存在性——
-- 它对未知名字会 AddSprite 现场造一个垃圾 sprite。先查 namedMap。
local cachedNamedMap = nil

local function namedMapRef()
    -- IsoSpriteManager.instance 是 final static 单例，Dispose 只清空内容不换对象，
    -- 引用可安全缓存（扫描期每 tile 省 2-3 次反射调用）
    if cachedNamedMap ~= nil then
        return cachedNamedMap
    end
    if not IsoSpriteManager or not IsoSpriteManager.instance then
        return nil
    end
    local ok, namedMap = pcall(function()
        local manager = IsoSpriteManager.instance
        -- 优先方法获取（方法暴露最稳），public 字段兜底
        if manager.getNamedMap ~= nil then
            local viaMethod = manager:getNamedMap()
            if viaMethod ~= nil then
                return viaMethod
            end
        end
        return manager.namedMap
    end)
    if ok and namedMap ~= nil then
        cachedNamedMap = namedMap
        return namedMap
    end
    return nil
end

local function movableSpriteProps(spriteName)
    if type(spriteName) ~= "string" or spriteName == "" then
        return nil
    end
    local ok, props = pcall(function()
        local namedMap = namedMapRef()
        if namedMap == nil or not namedMap:containsKey(spriteName) then
            return nil
        end
        local sprite = namedMap:get(spriteName)
        if sprite == nil then
            return nil
        end
        return sprite:getProperties()
    end)
    if ok then
        return props
    end
    return nil
end

-- 多格家具（spriteGrid）：返回 锚点sprite名, 成员sprite名数组。
-- 单格家具或读取失败返回 原名, nil。与原版搬运拾取的粒度一致：
-- 一件 2×2 的床拾取得到 4 个物品，商城也整组卖、整组发。
function M.GridInfo(spriteName)
    if type(spriteName) ~= "string" or spriteName == "" then
        return spriteName, nil
    end
    local ok, anchorName, members = pcall(function()
        local namedMap = namedMapRef()
        local sprite = namedMap ~= nil and namedMap:get(spriteName) or nil
        if sprite == nil or sprite.getSpriteGrid == nil then
            return nil, nil
        end
        local grid = sprite:getSpriteGrid()
        if grid == nil then
            return nil, nil
        end
        local anchor = grid:getAnchorSprite()
        local anchorSpriteName = spriteName
        if anchor ~= nil and anchor.getName ~= nil then
            anchorSpriteName = anchor:getName()
        end
        local list = {}
        local count = tonumber(grid:getSpriteCount()) or 0
        for index = 0, count - 1 do
            local member = grid:getSpriteFromIndex(index)
            if member ~= nil and member.getName ~= nil then
                local memberName = member:getName()
                if type(memberName) == "string" and memberName ~= "" then
                    table.insert(list, memberName)
                end
            end
        end
        if #list <= 1 then
            return nil, nil
        end
        return anchorSpriteName, list
    end)
    if ok and anchorName ~= nil and members ~= nil then
        return anchorName, members
    end
    return spriteName, nil
end

-- 目录 id 的整组发货成员（目录 id 数组）；单格家具返回只含自身的数组
function M.DeliverySpriteNames(catalogId)
    local spriteName = M.SpriteNameFromCatalogId(catalogId)
    if spriteName == nil then
        return nil
    end
    local _, members = M.GridInfo(spriteName)
    if members == nil then
        return { spriteName }
    end
    return members
end

-- 目录 id 的整组发货件数（单格家具为 1），供 UI 显示 "×N" 后缀
function M.DeliveryPieceCount(catalogId)
    local names = M.DeliverySpriteNames(catalogId)
    if names == nil then
        return 1
    end
    return #names
end

-- 多格家具归一到锚点 id（一件家具一个目录条目，点任意格子上架都归一）
function M.CanonicalCatalogId(catalogId)
    local spriteName = M.SpriteNameFromCatalogId(catalogId)
    if spriteName == nil then
        return catalogId
    end
    local anchorName = M.GridInfo(spriteName)
    return M.SPRITE_PREFIX .. tostring(anchorName)
end


-- tile 原始贴图（比 instanceItem 便宜，且就是原版物品图标的来源：
-- Moveable.getCustomIcon 也是 Texture.getSharedTexture(spriteName) + splitIcon）
function M.TileTexture(spriteName)
    if type(spriteName) ~= "string" or spriteName == "" then
        return nil
    end
    if Texture == nil or Texture.getSharedTexture == nil then
        return nil
    end
    local ok, tex = pcall(function()
        local texture = Texture.getSharedTexture(spriteName)
        if texture ~= nil and texture.splitIcon ~= nil then
            local split = texture:splitIcon()
            if split ~= nil then
                return split
            end
        end
        return texture
    end)
    if ok then
        return tex
    end
    return nil
end

function M.IsMovableSpriteName(spriteName)
    local props = movableSpriteProps(spriteName)
    if props == nil then
        return false
    end
    local ok, result = pcall(function()
        return props:has("IsMoveAble") and props:has("CustomName")
    end)
    return ok and result == true
end

-- 目录 id 合法性：sprite 类走 movable tile 判定，其余走脚本物品判定
function M.IsFurnitureId(id)
    if M.IsSpriteCatalogId(id) then
        return M.IsMovableSpriteName(M.SpriteNameFromCatalogId(id))
    end
    return M.IsFurnitureFullType(id)
end

-- 目录条目的显示名：sprite 类按原版 Moveable.getName 同款规则
-- （GroupName + " " + CustomName 查 Moveables 翻译），脚本物品走物品翻译。
function M.DisplayNameForId(id)
    local spriteName = M.SpriteNameFromCatalogId(id)
    if spriteName ~= nil then
        local props = movableSpriteProps(spriteName)
        if props ~= nil then
            local ok, name = pcall(function()
                local groupName = props:has("GroupName") and props:get("GroupName") or nil
                local customName = props:has("CustomName") and props:get("CustomName") or nil
                if customName == nil or customName == "" then
                    return nil
                end
                local raw = (groupName ~= nil and groupName ~= "" and (groupName .. " ") or "") .. customName
                if Translator ~= nil and Translator.getMoveableDisplayName ~= nil then
                    return Translator.getMoveableDisplayName(raw)
                end
                return raw
            end)
            if ok and type(name) == "string" and name ~= "" then
                return name
            end
        end
        return spriteName
    end
    local value = tostring(id or "")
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

-- 目录条目：{ fullType, price, enabled }。enabled=false 表示已配置但下架。
-- fullType 也接受 "Moveables.<spriteName>" 形式的 sprite 类 id。
function M.NormalizeRecord(fullType, raw)
    if type(fullType) ~= "string" or fullType == "" then
        return nil, "FurnitureCatalogInvalidItem"
    end
    if not M.IsFurnitureId(fullType) then
        return nil, "FurnitureCatalogInvalidItem"
    end

    raw = type(raw) == "table" and raw or {}
    local price = positiveInteger(raw.price, priceMaximum())
    if price == nil then
        return nil, "FurnitureCatalogInvalidPrice"
    end

    return {
        fullType = fullType,
        price = price,
        enabled = raw.enabled == true,
    }, nil
end
