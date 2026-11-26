require "MewrenTrading/settings"

YeseMarket = YeseMarket or {}
if YeseMarket.CatalogLoaded then
    return
end
YeseMarket.CatalogLoaded = true

local function normalizeMarketFullType(value)
    if type(value) ~= "string" then
        return ""
    end
    return string.gsub(value, "^%s*(.-)%s*$", "%1")
end

function YeseMarket.NormalizeMarketFullType(value)
    return normalizeMarketFullType(value)
end

function YeseMarket.FindById(list, id)
    for _, row in ipairs(list or {}) do
        if row.id == id then
            return row
        end
    end
    return nil
end

function YeseMarket.GetScriptItem(fullType)
    fullType = tostring(fullType or "")
    -- Service identifiers are not qualified script types. Native getSpecificItem
    -- logs a Java exception even when the Lua caller wraps it in pcall.
    local separator = string.find(fullType, ".", 1, true)
    if not separator or separator == 1 or separator == #fullType
        or not ScriptManager or not ScriptManager.instance then
        return nil
    end

    YeseMarket.ScriptItemCache = YeseMarket.ScriptItemCache or {}
    local cached = YeseMarket.ScriptItemCache[fullType]
    if cached ~= nil then
        if cached == false then
            return nil
        end
        return cached
    end

    local ok, item = pcall(function()
        return ScriptManager.instance:getItem(fullType)
    end)
    if ok and item then
        YeseMarket.ScriptItemCache[fullType] = item
        return item
    end

    ok, item = pcall(function()
        return ScriptManager.instance:getSpecificItem(fullType)
    end)
    if ok and item then
        YeseMarket.ScriptItemCache[fullType] = item
        return item
    end

    YeseMarket.ScriptItemCache[fullType] = false
    return nil
end

function YeseMarket.ResolveItemType(row)
    if not row then
        return nil
    end

    if YeseMarket.GetScriptItem(row.item) then
        return row.item
    end

    for _, fullType in ipairs(row.candidates or {}) do
        if YeseMarket.GetScriptItem(fullType) then
            row.item = fullType
            return fullType
        end
    end

    return nil
end

local safeCall = YeseMarket.SafeValue

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function stableScore(seed, text)
    local score = seed * 131
    text = tostring(text or "")
    for index = 1, string.len(text) do
        score = (score * 33 + string.byte(text, index)) % 1000003
    end
    return score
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

local function canSpawnAsLoot(scriptItem)
    return safeCall(scriptItem, "canSpawnAsLoot", false) == true
end

local function canSpawnInWorld(scriptItem)
    return canSpawnAsLoot(scriptItem) or safeCall(scriptItem, "canBeForaged", false) == true
end

local function isBasicScriptItem(scriptItem)
    if not scriptItem then
        return false
    end
    if safeCall(scriptItem, "getObsolete", false) then
        return false
    end
    if safeCall(scriptItem, "isHidden", false) then
        return false
    end
    local fullType = fullTypeFor(scriptItem)
    return fullType ~= "" and YeseMarket.GetScriptItem(fullType) ~= nil
end

local function addCraftOutputFullType(set, fullType)
    fullType = tostring(fullType or "")
    if fullType ~= "" and YeseMarket.GetScriptItem(fullType) then
        set[fullType] = true
    end
end

local function addCraftOutputScript(set, outputScript)
    if not outputScript then
        return
    end

    local okItems, possibleItems = pcall(function()
        if outputScript.getPossibleResultItems then
            return outputScript:getPossibleResultItems()
        end
        return nil
    end)
    if okItems and possibleItems then
        local size = possibleItems.size and possibleItems:size() or 0
        local added = false
        for index = 0, size - 1 do
            local scriptItem = possibleItems:get(index)
            local fullType = fullTypeFor(scriptItem)
            if fullType ~= "" then
                addCraftOutputFullType(set, fullType)
                added = true
            end
        end
        if added then
            return
        end
    end

    local ok, value = pcall(function()
        if outputScript.getFullType then
            return outputScript:getFullType()
        end
        return nil
    end)
    if ok and value then
        addCraftOutputFullType(set, value)
        return
    end

    ok, value = pcall(function()
        if outputScript.getCreateToItemScript then
            local createScript = outputScript:getCreateToItemScript()
            if createScript then
                if createScript.getFullType then
                    return createScript:getFullType()
                end
                if createScript.getScriptObjectFullType then
                    return createScript:getScriptObjectFullType()
                end
            end
        end
        return nil
    end)
    if ok and value then
        addCraftOutputFullType(set, value)
    end
end

local function collectCraftOutputTypes()
    if YeseMarket.BuyOrderCraftOutputCache then
        return YeseMarket.BuyOrderCraftOutputCache
    end
    local result = {}
    if not ScriptManager or not ScriptManager.instance then
        YeseMarket.BuyOrderCraftOutputCache = result
        return result
    end

    local okRecipes, recipes = pcall(function()
        if ScriptManager.instance.getAllCraftRecipes then
            return ScriptManager.instance:getAllCraftRecipes()
        end
        return nil
    end)
    if okRecipes and recipes then
        local size = recipes.size and recipes:size() or 0
        for index = 0, size - 1 do
            local recipe = recipes:get(index)
            local okOutputs, outputs = pcall(function()
                if recipe and recipe.getOutputs then
                    return recipe:getOutputs()
                end
                return nil
            end)
            if okOutputs and outputs then
                local outputSize = outputs.size and outputs:size() or 0
                for outputIndex = 0, outputSize - 1 do
                    addCraftOutputScript(result, outputs:get(outputIndex))
                end
            end
        end
    end

    local okOldRecipes, oldRecipes = pcall(function()
        if ScriptManager.instance.getAllRecipes then
            return ScriptManager.instance:getAllRecipes()
        end
        return nil
    end)
    if okOldRecipes and oldRecipes then
        local size = oldRecipes.size and oldRecipes:size() or 0
        for index = 0, size - 1 do
            local recipe = oldRecipes:get(index)
            local okResult, recipeResult = pcall(function()
                if recipe and recipe.getResult then
                    return recipe:getResult()
                end
                return nil
            end)
            if okResult and recipeResult then
                addCraftOutputScript(result, recipeResult)
            end
        end
    end

    YeseMarket.BuyOrderCraftOutputCache = result
    return result
end

local function isEmptySeedPacket(fullType)
    local lowered = lower(fullType)
    return string.find(lowered, "seed", 1, true) ~= nil
            and (string.find(lowered, "_empty", 1, true) ~= nil
            or string.find(lowered, "emptyseed", 1, true) ~= nil
            or string.find(lowered, "seedpacketempty", 1, true) ~= nil)
end

local function isBlockedMarketItem(fullType, displayCategory)
    local lowered = lower(fullType)
    local category = lower(displayCategory)

    if lowered == "base.sledgehammer"
            or lowered == "ltw.legendarytacticalsledgehammer"
            or lowered == "base.sledgehammer2"
            or lowered == "base.sledgehammerforged"
            or string.sub(lowered, 1, 10) == "mypotions."
            or string.sub(lowered, 1, 13) == "rpgskilltree."
            or string.sub(lowered, 1, 9) == "labltems."
            or string.sub(lowered, 1, 9) == "labitems."
            or string.sub(lowered, 1, 10) == "bagexpand." then
        return true
    end

    if string.find(lowered, "dirty", 1, true)
            or string.find(lowered, "filthy", 1, true)
            or string.find(lowered, "soiled", 1, true)
            or string.find(lowered, "blood", 1, true) then
        return true
    end

    if string.find(lowered, "pillow", 1, true)
            or string.find(lowered, "cushion", 1, true)
            or string.find(lowered, "bolster", 1, true)
            or string.find(category, "bedding", 1, true) then
        return true
    end

    return false
end

local function isGoodsAmmoLike(fullType, displayCategory, typeString)
    local lowered = lower(fullType)
    local category = lower(displayCategory)
    local kind = lower(typeString)

    if string.find(kind, "ammo", 1, true) or string.find(category, "ammo", 1, true) then
        return true
    end
    if string.find(kind, "weaponpart", 1, true) or string.find(category, "weapon", 1, true) then
        return true
    end
    if string.find(lowered, "ammo", 1, true)
            or string.find(lowered, "bullet", 1, true)
            or string.find(lowered, "cartridge", 1, true)
            or string.find(lowered, "casing", 1, true)
            or string.find(lowered, "shell", 1, true)
            or string.find(lowered, "powder", 1, true)
            or string.find(lowered, "gunpowder", 1, true)
            or string.find(lowered, "shotgun", 1, true)
            or string.find(lowered, "round", 1, true)
            or string.find(lowered, " mag", 1, true)
            or string.find(lowered, "mag_", 1, true)
            or string.find(lowered, "clip", 1, true)
            or string.find(lowered, "drum", 1, true)
            or string.find(lowered, "9mm", 1, true)
            or string.find(lowered, "10mm", 1, true)
            or string.find(lowered, "45acp", 1, true)
            or string.find(lowered, "5.56", 1, true)
            or string.find(lowered, "7.62", 1, true)
            or string.find(lowered, "12g", 1, true)
            or string.find(lowered, "gauge", 1, true) then
        return true
    end
    return false
end

local function isContainerLikeScriptItem(fullType, displayCategory, typeString, itemType)
    local lowered = lower(fullType)
    local category = lower(displayCategory)
    local kind = lower(typeString)
    local scriptType = lower(itemType)

    if kind == "container"
            or scriptType == "container"
            or scriptType == "base:container" then
        return true
    end
    if category == "container"
            or category == "bag"
            or category == "backpack"
            or category == "storage"
            or category == "luggage" then
        return true
    end
    return string.find(lowered, "backpack", 1, true) ~= nil
            or string.find(lowered, "duffelbag", 1, true) ~= nil
            or string.find(lowered, "satchel", 1, true) ~= nil
            or string.find(lowered, "fannypack", 1, true) ~= nil
            or string.find(lowered, "holster", 1, true) ~= nil
end

local function categoryFor(scriptItem)
    local displayCategory = lower(safeCall(scriptItem, "getDisplayCategory", ""))
    local typeString = lower(safeCall(scriptItem, "getTypeString", ""))
    local itemType = lower(safeCall(scriptItem, "getItemType", ""))
    local fullType = lower(fullTypeFor(scriptItem))

    if isBlockedMarketItem(fullType, displayCategory) then
        return nil
    end
    if isGoodsAmmoLike(fullType, displayCategory, typeString) then
        return nil
    end

    if string.find(displayCategory, "food") or string.find(typeString, "food") then
        return "food"
    end
    if isContainerLikeScriptItem(fullType, displayCategory, typeString, itemType) then
        return "clothing"
    end
    if string.find(displayCategory, "medical") or string.find(fullType, "bandage") or string.find(fullType, "pill") then
        return "medical"
    end
    if string.find(displayCategory, "clothing")
            or string.find(displayCategory, "accessory")
            or string.find(typeString, "clothing") then
        return "clothing"
    end
    if isEmptySeedPacket(fullType) then
        return nil
    end
    if string.find(fullType, "seed") then
        return "seed"
    end
    if string.find(displayCategory, "literature") or string.find(fullType, "book") or string.find(fullType, "magazine") then
        return "literature"
    end
    if string.find(fullType, "farming") or string.find(displayCategory, "farming") or string.find(displayCategory, "gardening") then
        return "farming"
    end
    if string.find(displayCategory, "material") then
        return "material"
    end
    if string.find(displayCategory, "electronics") then
        return "electronics"
    end
    if string.find(displayCategory, "camping") then
        return nil
    end
    if string.find(displayCategory, "tool") then
        return "tool"
    end
    return nil
end

-- Player-market categories are independent of official-shop eligibility.
-- Maps B42.22.2 vanilla ItemDisplayCategory values directly to the 14 trade categories.
YeseMarket.TRADE_CATEGORIES = {
    { "all", "TradeCategoryAll" },
    { "firearm", "TradeCategoryFirearm" },
    { "ammo", "TradeCategoryAmmo" },
    { "melee", "TradeCategoryMelee" },
    { "vehicle", "TradeCategoryVehicle" },
    { "equipment", "TradeCategoryEquipment" },
    { "medical", "TradeCategoryMedical" },
    { "food", "TradeCategoryFood" },
    { "material", "TradeCategoryMaterial" },
    { "tool", "TradeCategoryTool" },
    { "farming", "TradeCategoryFarming" },
    { "electronics", "TradeCategoryElectronics" },
    { "book", "TradeCategoryBook" },
    { "growth", "TradeCategoryGrowth" },
    { "other", "TradeCategoryOther" },
}

YeseMarket.TRADE_CATEGORY_SET = {}
for _, spec in ipairs(YeseMarket.TRADE_CATEGORIES) do
    YeseMarket.TRADE_CATEGORY_SET[spec[1]] = true
end

-- Complete B42.22.2 vanilla ItemDisplayCategory mapping (81 static + "weapon" split by isRanged = 82 total).
-- Keys are normalized to lowercase for case-insensitive lookup.
YeseMarket.TRADE_DISPLAY_CATEGORY_MAP = {
    -- Ammo, weapon parts & explosives
    ammo = "ammo",
    weaponpart = "ammo",
    explosives = "ammo",

    -- Melee weapons (vanilla "weapon" with isRanged == false also resolves here)
    weaponcrafted = "melee",
    weaponimprovised = "melee",
    brokenweapon = "melee",
    sportsweapon = "melee",

    -- Vehicles & mechanics
    vehiclemaintenance = "vehicle",
    vehiclemaintenanceweapon = "vehicle",

    -- Equipment & clothing
    clothing = "equipment",
    protectivegear = "equipment",
    bag = "equipment",
    accessory = "equipment",
    appearance = "equipment",
    ears = "equipment",
    tail = "equipment",

    -- Medical
    firstaid = "medical",
    firstaidweapon = "medical",
    bandage = "medical",

    -- Food & water
    food = "food",
    water = "food",
    watercontainer = "food",

    -- Building & crafting materials
    material = "material",
    materialweapon = "material",
    reciperesource = "material",
    paint = "material",

    -- Tools & survival
    tool = "tool",
    toolweapon = "tool",
    camping = "tool",
    lightsource = "tool",
    firesource = "tool",
    security = "tool",

    -- Farming, ranching & foraging
    gardening = "farming",
    gardeningweapon = "farming",
    animal = "farming",
    animalpart = "farming",
    animalpartweapon = "farming",
    fishing = "farming",
    fishingweapon = "farming",
    trapping = "farming",
    bug = "farming",

    -- Electronics & communications
    electronics = "electronics",
    communications = "electronics",

    -- Books, maps & recipes
    literature = "book",
    skillbook = "book",
    cartography = "book",

    -- WinterHome custom growth & research display categories
    growth = "growth",
    research = "growth",
    blueprint = "growth",

    -- Other (household, furniture, cooking, entertainment, collectibles, plushies, junk & internal layers)
    furniture = "other",
    container = "other",
    household = "other",
    householdweapon = "other",
    cooking = "other",
    cookingweapon = "other",
    entertainment = "other",
    instrument = "other",
    instrumentweapon = "other",
    sports = "other",
    memento = "other",
    badger = "other",
    bear = "other",
    beaver = "other",
    bunny = "other",
    dog = "other",
    duck = "other",
    eye = "other",
    fox = "other",
    frog = "other",
    goblin = "other",
    hedgehog = "other",
    mole = "other",
    raccoon = "other",
    spider = "other",
    squirrel = "other",
    ["teddy bear"] = "other",
    generic = "other",
    junk = "other",
    junkweapon = "other",
    hidden = "other",
    corpse = "other",
    malebody = "other",
    wound = "other",
    zeddmg = "other",
}

-- Fallback mapping strictly for items whose DisplayCategory is empty/missing.
local TRADE_ITEM_TYPE_FALLBACK = {
    weaponpart = "ammo",
    clothing = "equipment",
    alarmclockclothing = "equipment",
    food = "food",
    literature = "book",
    map = "book",
    radio = "electronics",
    alarmclock = "electronics",
    animal = "farming",
    key = "tool",
    keyring = "tool",
    ["key ring"] = "tool",
    container = "other",
    moveable = "other",
    normal = "other",
    drainable = "other",
    item = "other",
}

-- Explicit WinterHome vehicle management items whose script DisplayCategory is generic Tool.
local WINTERHOME_TRADE_ITEM_OVERRIDES = {
    ["yesemarket.vehicleticket"] = "vehicle",
    ["yesemarket.vehiclerepairtool"] = "vehicle",
    ["yesemarket.vehicleskintool"] = "vehicle",
}

local function normalizeTradeToken(value)
    value = lower(value)
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

local function normalizeItemTypeToken(value)
    value = normalizeTradeToken(value)
    local colon = string.find(value, ":", 1, true)
    if colon ~= nil then
        value = string.sub(value, colon + 1)
    end
    return value
end

local function isRangedTradeWeapon(scriptItem)
    if safeCall(scriptItem, "isRanged", false) == true then
        return true
    end
    if normalizeTradeToken(safeCall(scriptItem, "getSubCategory", "")) == "firearm" then
        return true
    end
    return false
end

local tradeCategoryCache = {}

function YeseMarket.ResetTradeDisplayCategoryCache()
    tradeCategoryCache = {}
end

function YeseMarket.TradeDisplayCategory(fullType)
    fullType = tostring(fullType or "")
    if tradeCategoryCache[fullType] ~= nil then return tradeCategoryCache[fullType] end

    local id = lower(fullType)
    local result = "other"

    if string.sub(id, 1, 17) == "winterhomegrowth." then
        result = "growth"
    elseif WINTERHOME_TRADE_ITEM_OVERRIDES[id] ~= nil then
        result = WINTERHOME_TRADE_ITEM_OVERRIDES[id]
    else
        local item = YeseMarket.GetScriptItem(fullType)
        if item ~= nil then
            local displayCategory = normalizeTradeToken(safeCall(item, "getDisplayCategory", ""))
            if displayCategory == "weapon" then
                result = isRangedTradeWeapon(item) and "firearm" or "melee"
            elseif displayCategory ~= "" then
                result = YeseMarket.TRADE_DISPLAY_CATEGORY_MAP[displayCategory] or "other"
            else
                -- DisplayCategory is missing: fall back to vanilla ItemType / TypeString only.
                local itemType = normalizeItemTypeToken(safeCall(item, "getItemType", ""))
                if itemType == "" then
                    itemType = normalizeItemTypeToken(safeCall(item, "getTypeString", ""))
                end
                if itemType == "weapon" then
                    result = isRangedTradeWeapon(item) and "firearm" or "melee"
                else
                    result = TRADE_ITEM_TYPE_FALLBACK[itemType] or "other"
                end
            end
        end
    end

    tradeCategoryCache[fullType] = result
    return result
end

local function buildFixedPriceMap(schema)
    local result = {}
    for token in string.gmatch(schema, "%S+") do
        local item, price = string.match(token, "^([^:]+):(%d+)$")
        result["base." .. item] = tonumber(price)
    end
    return result
end

local FIXED_BASE_PRICES = buildFixedPriceMap([[
bandaid:5 bandage:12 alcoholbandage:18 bandagebox:110 adhesivebandagebox:95
]])

local FIXED_RECYCLE_PRICES = buildFixedPriceMap([[
seaweed:1 bandaid:1 bandage:2 alcoholbandage:3 cottonballs:1 alcoholedcottonballs:2 tonguedepressor:1 rippedsheets:2
rippedsheetsdirty:1 denimstrips:2 denimstripsdirty:1 leatherstrips:2 leatherstripsdirty:1 burlappiece:1 thread:1 thread_aramid:2
thread_sinew:2 twine:2 rope:3 sheetrope:2 electronicsscrap:2 scrapmetal:2 unusablemetal:1 aluminumscrap:2 copperscrap:2
electricwire:2 wire:2 barbedwire:3 nails:1 screws:1 paperclip:1 capguncap:1 fishinghook:2 fishinghook_forged:3
fishinghook_bone:1 hinge:2 doorknob:2 plank:3 metalpipe:4 metalpipe_broken:2 metalbar:4 sheetmetal:4 smallsheetmetal:2
engineparts:2 ironpiece:2 steelpiece:2 ironbarquarter:2 steelbarquarter:2
]])

local function fixedBasePriceFor(fullType, category)
    local lowered = lower(fullType)
    if FIXED_BASE_PRICES[lowered] then return FIXED_BASE_PRICES[lowered] end
    if category == "medical" then
        if string.find(lowered, "box", 1, true) or string.find(lowered, "pack", 1, true) then return nil end
        if string.find(lowered, "bandage", 1, true) then return 12 end
    end
    return nil
end

local function fixedRecyclePriceFor(fullType)
    return FIXED_RECYCLE_PRICES[lower(fullType)]
end

local function categoryUnitBase(category, fullType)
    local score = stableScore(431, fullType)
    if category == "food" then
        return 12 + (score % 17) -- 12-28
    end
    if category == "tool" then
        return 25 + (score % 36) -- 25-60
    end
    if category == "electronics" then
        return 30 + (score % 51) -- 30-80
    end
    if category == "medical" then
        return 18 + (score % 28) -- 18-45
    end
    if category == "clothing" then
        return 14 + (score % 32) -- 14-45
    end
    if category == "farming" then
        return 10 + (score % 21) -- 10-30
    end
    if category == "seed" then
        return 8 + (score % 16) -- 8-23
    end
    if category == "literature" then
        return 12 + (score % 24) -- 12-35
    end
    if category == "material" then
        return 15 + (score % 26) -- 15-40
    end
    return 12 + (score % 20)
end

local PACKAGE_CONTENTS = {}
local PACKAGE_SCHEMA = [[
adhesivebandagebox:Bandaid:24 adhesivetapebox:Scotchtape:12 antibioticsbox:Antibiotics:12 bandagebox:Bandage:12 batterybox:Battery:12 cannedbolognese_box:CannedBolognese:6
cannedcarrots_box:CannedCarrots2:6 cannedchili_box:CannedChili:6 cannedcorn_box:CannedCorn:6 cannedcornedbeef_box:CannedCornedBeef:6 cannedfruitbeverage_box:CannedFruitBeverage:6 cannedfruitcocktail_box:CannedFruitCocktail:6
cannedmilk_box:CannedMilk:6 cannedmushroomsoup_box:CannedMushroomSoup:6 cannedpeaches_box:CannedPeaches:6 cannedpeas_box:CannedPeas:6 cannedpineapple_box:CannedPineapple:6 cannedpotato_box:CannedPotato2:6
cannedsardines_box:CannedSardines:6 cannedtomato_box:CannedTomato2:6 candlebox:Candle:6 capguncapbox:CapGunCap:100 coldpackbox:Coldpack:6 cottonballsbox:CottonBalls:12
308box:308Bullets:20 308carton:308Box:12 556box:556Bullets:20 556carton:556Box:12 3030box:3030Bullets:20 3030carton:3030Box:12
bullets357box:Bullets357:50 bullets357carton:Bullets357Box:12 bullets38box:Bullets38:50 bullets38carton:Bullets38Box:12 bullets44box:Bullets44:20 bullets44carton:Bullets44Box:12
bullets45box:Bullets45:50 bullets45carton:Bullets45Box:12 bullets9mmbox:Bullets9mm:50 bullets9mmcarton:Bullets9mmBox:12 dentedcan_box:DentedCan:6 dogfood_box:Dogfood:6
ducttapebox:DuctTape:12 fishinghookbox:FishingHook:10 lightbulbbox:LightBulb:6 macandcheese_box:Macandcheese:6 mysterycan_box:MysteryCan:6 nailsbox:Nails:100
nailscarton:Nails:1200 paperclipbox:Paperclip:40 screwsbox:Screws:100 screwscarton:Screws:1200 shotgunshellsbox:ShotgunShells:25 shotgunshellscarton:ShotgunShellsBox:12
sutureneedlebox:SutureNeedle:12 tinnedbeans_box:TinnedBeans:6 tinnedsoup_box:TinnedSoup:6 tonguedepressorbox:TongueDepressor:20 tunatin_box:TunaTin:6 waterrationcan_box:WaterRationCan:6
winered_boxed:Wine2:6 winewhite_boxed:Wine:6
]]
for token in string.gmatch(PACKAGE_SCHEMA, "%S+") do
    local key, item, units = string.match(token, "^([^:]+):([^:]+):(%d+)$")
    PACKAGE_CONTENTS["base." .. key] = { item = "Base." .. item, units = tonumber(units) }
end

local SKILL_BOOK_SET_PREFIXES = {}
local SKILL_BOOK_SCHEMA = [[
aiming:Aiming blacksmith:Blacksmith butchering:Butchering carpentry:Carpentry carving:Carving cooking:Cooking electrician:Electrician farming:Farming
firstaid:FirstAid fishing:Fishing flintknapping:FlintKnapping foraging:Foraging glassmaking:Glassmaking husbandry:Husbandry longblade:LongBlade maintenance:Maintenance
masonry:Masonry mechanics:Mechanic metalwelding:MetalWelding pottery:Pottery reloading:Reloading tailoring:Tailoring tracking:Tracking trapping:Trapping
]]
for token in string.gmatch(SKILL_BOOK_SCHEMA, "%S+") do
    local key, item = string.match(token, "^([^:]+):([^:]+)$")
    SKILL_BOOK_SET_PREFIXES["base.book" .. key .. "set"] = "Base.Book" .. item
end

local function skillBookSetContentsFor(lowered)
    local prefix = SKILL_BOOK_SET_PREFIXES[lowered]
    if not prefix then
        return nil
    end
    return {
        items = {
            prefix .. "1",
            prefix .. "2",
            prefix .. "3",
            prefix .. "4",
            prefix .. "5",
        },
        units = 5,
    }
end

local function packageContentsFor(lowered)
    return PACKAGE_CONTENTS[lowered] or skillBookSetContentsFor(lowered)
end

local function packageBaseItemCount(baseFullType)
    local fallbackCounts = {
        ["base.nails"] = 5,
        ["base.screws"] = 5,
    }
    local fallback = fallbackCounts[lower(baseFullType)] or 1
    local scriptItem = YeseMarket.GetScriptItem(baseFullType)
    local count = math.floor(tonumber(safeCall(scriptItem, "getCount", fallback)) or fallback)
    return math.max(1, count)
end

local function packageSingleUnitPrice(category, lowered, fallbackUnitBase)
    local contents = packageContentsFor(lowered)
    if not contents or not contents.item then
        if not contents or type(contents.items) ~= "table" or not contents.units or contents.units <= 0 then
            return fallbackUnitBase
        end

        local total = 0
        for _, fullType in ipairs(contents.items) do
            local contentScriptItem = YeseMarket.GetScriptItem(fullType)
            local contentCategory = category
            if contentScriptItem then
                contentCategory = categoryFor(contentScriptItem) or contentCategory
            end
            total = total + (fixedBasePriceFor(fullType, contentCategory) or categoryUnitBase(contentCategory, fullType))
        end
        if total <= 0 then
            return fallbackUnitBase
        end
        return total / contents.units
    end

    local baseFullType = contents.item
    local baseScriptItem = YeseMarket.GetScriptItem(baseFullType)
    local baseCategory = category
    if baseScriptItem then
        baseCategory = categoryFor(baseScriptItem) or baseCategory
    end

    local baseInventoryItemPrice = fixedBasePriceFor(baseFullType, baseCategory) or categoryUnitBase(baseCategory, baseFullType)
    local contentUnitPrice = baseInventoryItemPrice / packageBaseItemCount(baseFullType)
    return math.min(fallbackUnitBase, contentUnitPrice)
end

local function packageUnitsHint(lowered)
    local contents = packageContentsFor(lowered)
    if contents and contents.units then
        return contents.units
    end
    if string.find(lowered, "nailscarton", 1, true) or string.find(lowered, "screwscarton", 1, true) then
        return 1200
    end
    if string.find(lowered, "nailsbox", 1, true)
            or string.find(lowered, "screwsbox", 1, true)
            or string.find(lowered, "capguncapbox", 1, true) then
        return 100
    end
    if string.find(lowered, "paperclipbox", 1, true) then
        return 40
    end
    if string.find(lowered, "adhesivebandagebox", 1, true) then
        return 24
    end
    if string.find(lowered, "tonguedepressorbox", 1, true) then
        return 20
    end
    if string.find(lowered, "fishinghookbox", 1, true) then
        return 10
    end
    if string.find(lowered, "adhesivetapebox", 1, true)
            or string.find(lowered, "antibioticsbox", 1, true)
            or string.find(lowered, "bandagebox", 1, true)
            or string.find(lowered, "batterybox", 1, true)
            or string.find(lowered, "cottonballsbox", 1, true)
            or string.find(lowered, "ducttapebox", 1, true)
            or string.find(lowered, "sutureneedlebox", 1, true) then
        return 12
    end
    if string.find(lowered, "candlebox", 1, true)
            or string.find(lowered, "coldpackbox", 1, true)
            or string.find(lowered, "lightbulbbox", 1, true) then
        return 6
    end
    if string.find(lowered, "garbagebag", 1, true) and string.find(lowered, "box", 1, true) then
        return 1
    end
    if string.find(lowered, "box", 1, true) then
        return 10
    end
    if string.find(lowered, "carton", 1, true) or string.find(lowered, "case", 1, true) then
        return 12
    end
    if string.find(lowered, "pack", 1, true) then
        return 6
    end
    if string.find(lowered, "bag", 1, true) then
        return 5
    end
    return 1
end

local function packageDiscount(lowered)
    if string.find(lowered, "box", 1, true) then
        return 0.88
    end
    if string.find(lowered, "pack", 1, true) then
        return 0.90
    end
    if string.find(lowered, "carton", 1, true) or string.find(lowered, "case", 1, true) then
        return 0.86
    end
    if string.find(lowered, "bag", 1, true) then
        return 0.92
    end
    return 1.0
end

local function normalizePackagePrice(singlePrice, packPrice, units)
    if units <= 1 then
        return packPrice
    end
    local singlesTotal = singlePrice * units
    local floorPrice = math.floor(singlesTotal * 0.70 + 0.5)
    local capPrice = math.floor(singlesTotal * 0.95 + 0.5)
    if packPrice < floorPrice then
        return floorPrice
    end
    if packPrice > capPrice then
        return capPrice
    end
    return packPrice
end

local function itemTagFor(tag)
    if not ItemTag or not ResourceLocation or not ItemTag.get or not ResourceLocation.of then
        return nil
    end

    local ok, value = pcall(function()
        return ItemTag.get(ResourceLocation.of(tag))
    end)
    if ok and value then
        return value
    end
    return nil
end

local function scriptItemHasTag(scriptItem, tag)
    tag = lower(tag)
    if tag == "" then
        return false
    end

    local shortTag = string.match(tag, "^[^:]+:(.+)$") or tag
    if scriptItem and scriptItem.hasTag then
        local scriptTag = itemTagFor(tag)
        if scriptTag then
            local ok, value = pcall(function()
                return scriptItem:hasTag(scriptTag)
            end)
            if ok and value == true then
                return true
            end
        end

        if shortTag ~= tag then
            scriptTag = itemTagFor(shortTag)
            if scriptTag then
                local ok, value = pcall(function()
                    return scriptItem:hasTag(scriptTag)
                end)
                if ok and value == true then
                    return true
                end
            end
        end
    end

    local ok, tags = pcall(function()
        if scriptItem and scriptItem.getTags then
            return scriptItem:getTags()
        end
        return nil
    end)
    if not ok or not tags then
        return false
    end

    if tags.size and tags.get then
        local size = tags:size() or 0
        for index = 0, size - 1 do
            local value = lower(tags:get(index))
            if value == tag or value == shortTag then
                return true
            end
        end
    elseif type(tags) == "table" then
        for _, value in pairs(tags) do
            value = lower(value)
            if value == tag or value == shortTag then
                return true
            end
        end
    end
    return false
end

local function positiveNumber(value, fallback)
    value = tonumber(value)
    if value and value > 0 then
        return value
    end
    return fallback
end

local function foodHungerValue(object)
    local hunger = tonumber(safeCall(object, "getBaseHunger", nil))
    if hunger == nil then
        hunger = tonumber(safeCall(object, "getHungChange", nil))
    end
    if hunger == nil then
        hunger = tonumber(safeCall(object, "getHungerChange", nil))
    end
    return math.abs(tonumber(hunger) or 0)
end

local function foodValueScore(object)
    local hunger = foodHungerValue(object)
    local calories = math.max(0, tonumber(safeCall(object, "getCalories", 0)) or 0)
    local proteins = math.max(0, tonumber(safeCall(object, "getProteins", 0)) or 0)
    local lipids = math.max(0, tonumber(safeCall(object, "getLipids", 0)) or 0)
    local carbohydrates = math.max(0, tonumber(safeCall(object, "getCarbohydrates", 0)) or 0)
    local energy = calories / 180
    if hunger * 0.25 > energy then
        energy = hunger * 0.25
    end
    return energy + proteins / 20 + lipids / 30 + carbohydrates / 150
end

local function buildFishingConfigCache()
    local cache = {}
    if Fishing and type(Fishing.fishes) == "table" then
        for _, config in ipairs(Fishing.fishes) do
            local itemType = config and config.itemType
            if itemType then
                cache[lower(itemType)] = config
            end
        end
    end
    YeseMarket.FishingConfigCache = cache
    return cache
end

local function fishingConfigFor(fullType)
    local cache = YeseMarket.FishingConfigCache or buildFishingConfigCache()
    local config = cache[lower(fullType)]
    if not config and Fishing and type(Fishing.fishes) == "table" then
        cache = buildFishingConfigCache()
        config = cache[lower(fullType)]
    end
    return config
end

local function isFishingCatchScriptItem(scriptItem, fullType)
    fullType = lower(fullType or fullTypeFor(scriptItem))
    if fishingConfigFor(fullType) then
        return true
    end
    return scriptItemHasTag(scriptItem, "base:uncutfish")
            or fullType == "base.salmon"
            or fullType == "base.baitfish"
end

local function fishSpeciesBonus(fullType)
    local config = fishingConfigFor(fullType)
    if not config then
        return 0
    end
    local maxWeight = positiveNumber(config.maxWeight, 1)
    if maxWeight >= 27 then
        return 8
    end
    if maxWeight >= 9 then
        return 5
    end
    if maxWeight >= 4.5 then
        return 3
    end
    if maxWeight >= 2.3 then
        return 2
    end
    return 1
end

local function fishReferenceLength(fullType)
    local config = fishingConfigFor(fullType)
    if config then
        local maxLength = positiveNumber(config.maxLength, 30)
        return math.max(8, math.floor(maxLength * 0.45 + 0.5))
    end
    return 28
end

local function fishRecycleBaseFromLength(fullType, length)
    length = positiveNumber(length, fishReferenceLength(fullType))
    local lowered = lower(fullType)
    if lowered == "base.baitfish" then
        return math.max(1, math.min(3, math.floor(1 + length * 0.12 + 0.5)))
    end
    return math.max(2, math.min(80, math.floor(2 + length * 0.25 + fishSpeciesBonus(fullType) + 0.5)))
end

local function fishReferenceRecyclePrice(scriptItem, fullType)
    return fishRecycleBaseFromLength(fullType, fishReferenceLength(fullType))
end

local function fishReferenceMarketPrice(scriptItem, fullType)
    local recycle = fishReferenceRecyclePrice(scriptItem, fullType)
    return math.max(10, math.floor(recycle * 2.4 + 6 + 0.5))
end

local function foodRecyclePrice(scriptItem, fullType)
    local lowered = lower(fullType)
    local fixed = fixedRecyclePriceFor(lowered)
    if fixed then
        return fixed
    end
    if isFishingCatchScriptItem(scriptItem, fullType) then
        return fishReferenceRecyclePrice(scriptItem, fullType)
    end
    local score = foodValueScore(scriptItem)
    if score <= 0 then
        return nil
    end
    return math.max(1, math.min(24, math.floor(1 + score * 0.45 + 0.5)))
end

local function foodMarketPrice(scriptItem, fullType)
    local lowered = lower(fullType)
    if lowered == "base.seaweed" then
        return 4
    end
    if isFishingCatchScriptItem(scriptItem, fullType) then
        return fishReferenceMarketPrice(scriptItem, fullType)
    end
    local score = foodValueScore(scriptItem)
    if score <= 0 then
        return nil
    end
    return math.max(4, math.min(90, math.floor(6 + score * 1.45 + (stableScore(937, fullType) % 4) + 0.5)))
end

local function categoryRecycleBasePrice(scriptItem, category, fullType)
    if category == "food" then
        local foodPrice = foodRecyclePrice(scriptItem, fullType)
        if foodPrice then
            return foodPrice
        end
    end
    local score = stableScore(1223, fullType)
    if category == "electronics" then
        return 4 + (score % 4)
    end
    if category == "tool" then
        return 5 + (score % 5)
    end
    if category == "medical" then
        return 4 + (score % 6)
    end
    if category == "clothing" then
        return 2 + (score % 4)
    end
    if category == "material" then
        return 2 + (score % 5)
    end
    if category == "seed" then
        return 1 + (score % 4)
    end
    if category == "farming" then
        return 2 + (score % 5)
    end
    if category == "literature" then
        return 2 + (score % 5)
    end
    return 2 + (score % 5)
end

local function rippedMaterialFor(scriptItem)
    local fabricType = lower(safeCall(scriptItem, "getFabricType", ""))
    if fabricType == "leather" or scriptItemHasTag(scriptItem, "base:ripclothingleather") then
        return "Base.LeatherStrips"
    end
    if fabricType == "denim" or scriptItemHasTag(scriptItem, "base:ripclothingdenim") then
        return "Base.DenimStrips"
    end
    if fabricType == "cotton" or scriptItemHasTag(scriptItem, "base:ripclothingcotton") then
        return "Base.RippedSheets"
    end
    return nil
end

local function rippedMaterialUnitsHint(scriptItem)
    local lowered = lower(fullTypeFor(scriptItem))
    if string.find(lowered, "jacket", 1, true)
            or string.find(lowered, "coat", 1, true)
            or string.find(lowered, "coverall", 1, true)
            or string.find(lowered, "boilersuit", 1, true)
            or string.find(lowered, "overalls", 1, true) then
        return 5
    end
    if string.find(lowered, "pants", 1, true)
            or string.find(lowered, "trousers", 1, true)
            or string.find(lowered, "jeans", 1, true)
            or string.find(lowered, "shirt", 1, true)
            or string.find(lowered, "tshirt", 1, true)
            or string.find(lowered, "sweater", 1, true)
            or string.find(lowered, "hoodie", 1, true)
            or string.find(lowered, "vest", 1, true)
            or string.find(lowered, "skirt", 1, true) then
        return 3
    end
    if string.find(lowered, "hat", 1, true)
            or string.find(lowered, "glove", 1, true)
            or string.find(lowered, "sock", 1, true)
            or string.find(lowered, "belt", 1, true)
            or string.find(lowered, "scarf", 1, true) then
        return 1
    end
    return 2
end

local function recyclableClothingPriceFloor(scriptItem, category)
    if category ~= "clothing" then
        return nil
    end
    local material = rippedMaterialFor(scriptItem)
    if not material then
        return nil
    end

    local materialPrice = fixedRecyclePriceFor(material) or 1
    local materialValue = rippedMaterialUnitsHint(scriptItem) * materialPrice
    return math.max(12, math.floor(materialValue * 2 + 0.5))
end

local function basePriceFor(scriptItem, category, recycle)
    local fullType = fullTypeFor(scriptItem)
    if recycle then
        local fixedRecyclePrice = fixedRecyclePriceFor(fullType)
        if fixedRecyclePrice then
            return fixedRecyclePrice
        end
        return categoryRecycleBasePrice(scriptItem, category, fullType)
    end
    local fixedPrice = fixedBasePriceFor(fullType, category)
    if fixedPrice then
        return fixedPrice
    end
    local lowered = lower(fullType)
    local unitBase = nil
    if category == "food" then
        unitBase = foodMarketPrice(scriptItem, fullType)
    end
    unitBase = unitBase or categoryUnitBase(category, fullType)
    local clothingFloor = recyclableClothingPriceFloor(scriptItem, category)
    if clothingFloor and unitBase < clothingFloor then
        unitBase = clothingFloor
    end
    local units = packageUnitsHint(lowered)
    if units <= 1 then
        return math.max(1, unitBase)
    end
    local singleUnitPrice = packageSingleUnitPrice(category, lowered, unitBase)
    local rawPack = math.floor(singleUnitPrice * units * packageDiscount(lowered) + 0.5)
    local normalized = normalizePackagePrice(singleUnitPrice, rawPack, units)
    return math.max(1, normalized)
end

local function inventoryItemFullType(inventoryItem)
    if inventoryItem and inventoryItem.getFullType then
        local ok, value = pcall(function()
            return inventoryItem:getFullType()
        end)
        if ok and value then
            return tostring(value)
        end
    end
    return ""
end

local function rowFullType(row, inventoryItem)
    local itemType = inventoryItemFullType(inventoryItem)
    if itemType ~= "" then
        return itemType
    end
    return tostring(row and (row.item or row.name or row.id) or "")
end

local function inventoryModNumber(inventoryItem, key)
    if not inventoryItem or not inventoryItem.getModData then
        return nil
    end
    local ok, modData = pcall(function()
        return inventoryItem:getModData()
    end)
    if ok and modData then
        return tonumber(modData[key])
    end
    return nil
end

local function inventoryFishLength(fullType, inventoryItem)
    local length = inventoryModNumber(inventoryItem, "fishing_FishSize")
    if length and length > 0 then
        return length
    end

    local config = fishingConfigFor(fullType)
    if not config then
        return nil
    end
    local hunger = foodHungerValue(inventoryItem)
    if hunger <= 0 then
        return nil
    end

    local weightFactor = positiveNumber(config.weightFactor, 2)
    local maxWeight = positiveNumber(config.maxWeight, 1)
    local maxLength = positiveNumber(config.maxLength, fishReferenceLength(fullType))
    local biologicalWeight = hunger * weightFactor
    if biologicalWeight <= 0 then
        return nil
    end

    local ratio = biologicalWeight / maxWeight
    if ratio <= 0 then
        return nil
    end
    if ratio > 1 then
        ratio = 1
    end
    return math.max(5, math.floor(maxLength * math.sqrt(ratio) + 0.5))
end

local function inventoryFoodRecyclePrice(scriptItem, fullType, inventoryItem)
    local fixed = fixedRecyclePriceFor(fullType)
    if fixed then
        return fixed
    end

    if isFishingCatchScriptItem(scriptItem, fullType) then
        local length = inventoryFishLength(fullType, inventoryItem)
        if length then
            return fishRecycleBaseFromLength(fullType, length)
        end
    end

    local score = foodValueScore(inventoryItem)
    if score <= 0 then
        return nil
    end
    return math.max(1, math.min(50, math.floor(1 + score * 0.45 + 0.5)))
end

function YeseMarket.RecycleBasePriceForInventoryItem(row, inventoryItem, overrideBase)
    local base = math.max(1, math.floor(tonumber(row and row.price) or 1))
    overrideBase = math.floor(tonumber(overrideBase) or 0)
    if overrideBase > 0 then
        base = overrideBase
    end
    if not inventoryItem then
        return base
    end

    local fullType = rowFullType(row, inventoryItem)
    if fullType == "" then
        return base
    end

    local fixed = fixedRecyclePriceFor(fullType)
    if fixed then
        if overrideBase > 0 then
            return base
        end
        return fixed
    end

    local scriptItem = YeseMarket.GetScriptItem(fullType)
    if not scriptItem then
        return base
    end

    local category = tostring(row and row.category or categoryFor(scriptItem) or "")
    if category == "food" or isFishingCatchScriptItem(scriptItem, fullType) then
        local foodPrice = inventoryFoodRecyclePrice(scriptItem, fullType, inventoryItem)
        if foodPrice then
            if overrideBase > 0 and isFishingCatchScriptItem(scriptItem, fullType) then
                local reference = foodRecyclePrice(scriptItem, fullType) or tonumber(row and row.price) or foodPrice
                reference = math.max(1, tonumber(reference) or 1)
                return math.max(1, math.floor(base * (foodPrice / reference) + 0.5))
            end
            if overrideBase > 0 then
                return base
            end
            return foodPrice
        end
    end

    return base
end

function YeseMarket.RecyclePriceCap(row, inventoryItem)
    local fullType = rowFullType(row, inventoryItem)
    local scriptItem = fullType ~= "" and YeseMarket.GetScriptItem(fullType) or nil
    if scriptItem and isFishingCatchScriptItem(scriptItem, fullType) then
        return 80
    end
    if row and row.category == "food" then
        return 50
    end
    return 20
end

local function isUsableScriptItem(scriptItem)
    if not scriptItem then
        return false
    end
    if safeCall(scriptItem, "getObsolete", false) then
        return false
    end
    if safeCall(scriptItem, "isHidden", false) then
        return false
    end
    local fullType = fullTypeFor(scriptItem)
    if fullType == "" or fullType == YeseMarket.Const.TICKET_TYPE then
        return false
    end
    local lowered = lower(fullType)
    local displayCategory = lower(safeCall(scriptItem, "getDisplayCategory", ""))
    if isEmptySeedPacket(lowered) then
        return false
    end
    if isBlockedMarketItem(lowered, displayCategory) then
        return false
    end
    if string.find(lowered, "bandage_", 1, true) then
        return false
    end
    if string.find(lowered, "mov_") or string.find(lowered, "moveable", 1, true) or string.find(lowered, "movable", 1, true)
            or string.find(lowered, "furniture", 1, true) or string.find(displayCategory, "furniture")
            or string.find(displayCategory, "moveable") or string.find(displayCategory, "movable")
            or string.find(displayCategory, "decoration") or string.find(displayCategory, "appliance")
            or string.find(displayCategory, "vehicle") then
        return false
    end
    return YeseMarket.GetScriptItem(fullType) ~= nil
end

function YeseMarket.ClearCatalogCache()
    YeseMarket.ScriptItemCache = nil
    YeseMarket.BuyOrderCandidateCache = nil
    YeseMarket.BuyOrderCraftOutputCache = nil
    YeseMarket.DynamicRecycleGoods = nil
    YeseMarket.DynamicRecycleDay = nil
end

function YeseMarket.IsBuyOrderCandidateScriptItem(scriptItem, craftOutputs)
    if not isBasicScriptItem(scriptItem) then
        return false
    end
    local fullType = fullTypeFor(scriptItem)
    if canSpawnInWorld(scriptItem) then
        return true
    end
    return craftOutputs and craftOutputs[fullType] == true
end

function YeseMarket.BuildBuyOrderCandidateRows()
    if YeseMarket.BuyOrderCandidateCache then
        return YeseMarket.BuyOrderCandidateCache
    end

    local rows = {}
    if not ScriptManager or not ScriptManager.instance then
        YeseMarket.BuyOrderCandidateCache = rows
        return rows
    end

    local craftOutputs = collectCraftOutputTypes()
    local ok, allItems = pcall(function()
        return ScriptManager.instance:getAllItems()
    end)
    if not ok or not allItems then
        YeseMarket.BuyOrderCandidateCache = rows
        return rows
    end

    local seen = {}
    local size = allItems.size and allItems:size() or 0
    for index = 0, size - 1 do
        local scriptItem = allItems:get(index)
        if YeseMarket.IsBuyOrderCandidateScriptItem(scriptItem, craftOutputs) then
            local fullType = fullTypeFor(scriptItem)
            if fullType ~= "" and not seen[fullType] then
                seen[fullType] = true
                table.insert(rows, {
                    id = fullType,
                    item = fullType,
                    name = fullType,
                    scriptItem = scriptItem,
                    source = craftOutputs[fullType] and (canSpawnInWorld(scriptItem) and "loot_craft" or "craft") or "loot",
                })
            end
        end
    end

    table.sort(rows, function(a, b)
        return tostring(a.item or "") < tostring(b.item or "")
    end)
    YeseMarket.BuyOrderCandidateCache = rows
    return rows
end

function YeseMarket.IsBuyOrderCandidateFullType(fullType)
    fullType = tostring(fullType or "")
    if fullType == "" then
        return false
    end
    local scriptItem = YeseMarket.GetScriptItem(fullType)
    if not scriptItem then
        return false
    end
    return YeseMarket.IsBuyOrderCandidateScriptItem(scriptItem, collectCraftOutputTypes())
end

function YeseMarket.BuildRecycleRow(scriptItem)
    if not scriptItem or not isUsableScriptItem(scriptItem) then
        return nil
    end
    local fullType = fullTypeFor(scriptItem)
    local category = categoryFor(scriptItem) or "material"
    return {
        id = fullType,
        name = fullType,
        item = fullType,
        category = category,
        base = basePriceFor(scriptItem, category, false),
        price = basePriceFor(scriptItem, category, true),
        desc = nil,
    }
end

function YeseMarket.SetDynamicMarket(goods, recycleGoods, day, mewGoods)
    YeseMarket.DynamicGoods = goods or {}
    YeseMarket.DynamicRecycleGoods = recycleGoods or {}
    YeseMarket.DynamicMewGoods = mewGoods or {}
    YeseMarket.DynamicDay = day
    YeseMarket.DynamicRecycleDay = day
end

function YeseMarket.GetMarketGoods(day)
    return YeseMarket.DynamicGoods or {}
end

function YeseMarket.GetMewMarketGoods(day)
    return YeseMarket.DynamicMewGoods or {}
end

function YeseMarket.GetRecycleGoods(day)
    if YeseMarket.DynamicRecycleGoods and (not day or YeseMarket.DynamicRecycleDay == day or YeseMarket.DynamicRecycleDay == nil) then
        return YeseMarket.DynamicRecycleGoods
    end
    -- 读操作不得清空服务端同步来的缓存：day 不匹配时返回空表，
    -- 等待下一次同步刷新，避免同步间隙 UI 展示空回收列表。
    return {}
end
