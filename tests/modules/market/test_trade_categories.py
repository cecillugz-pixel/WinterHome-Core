"""Regression tests for B42.22.2 player-market DisplayCategory classification."""
import ctypes
import ctypes.util
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
CATALOG = (ROOT / "src/modules/market/shared/catalog.lua").read_text(encoding="utf-8")
TRADE = (ROOT / "src/modules/market/client/ui/pages/trade.lua").read_text(encoding="utf-8")
STATE_SYNC = (ROOT / "src/modules/market/server/state_sync.lua").read_text(encoding="utf-8")

# Complete 82 vanilla ItemDisplayCategory IDs extracted from B42.22.2 projectzomboid.jar
VANILLA_82_DISPLAY_CATEGORIES = [
    "Accessory", "Ammo", "Animal", "AnimalPart", "AnimalPartWeapon", "Appearance",
    "Badger", "Bag", "Bandage", "Bear", "Beaver", "BrokenWeapon", "Bug", "Bunny",
    "Camping", "Cartography", "Clothing", "Communications", "Container", "Cooking",
    "CookingWeapon", "Corpse", "Dog", "Duck", "Ears", "Electronics", "Entertainment",
    "Explosives", "Eye", "FireSource", "FirstAid", "FirstAidWeapon", "Fishing",
    "FishingWeapon", "Food", "Fox", "Frog", "Furniture", "Gardening", "GardeningWeapon",
    "Generic", "Goblin", "Hedgehog", "Hidden", "Household", "HouseholdWeapon",
    "Instrument", "InstrumentWeapon", "Junk", "JunkWeapon", "LightSource", "Literature",
    "MaleBody", "Material", "MaterialWeapon", "Memento", "Mole", "Paint",
    "ProtectiveGear", "Raccoon", "RecipeResource", "Security", "SkillBook", "Spider",
    "Sports", "SportsWeapon", "Squirrel", "Tail", "Teddy Bear", "Tool", "ToolWeapon",
    "Trapping", "VehicleMaintenance", "VehicleMaintenanceWeapon", "Water",
    "WaterContainer", "Weapon", "WeaponCrafted", "WeaponImprovised", "WeaponPart",
    "Wound", "ZedDmg",
]

EXPECTED_CATEGORY_ORDER = [
    "all", "firearm", "ammo", "melee", "vehicle", "equipment", "medical",
    "food", "material", "tool", "farming", "electronics", "book", "growth", "other",
]


def run_lua(source):
    name = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    assert name, "Lua runtime unavailable"
    lib = ctypes.CDLL(name)
    lib.luaL_newstate.restype = ctypes.c_void_p
    lib.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lib.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lib.luaL_loadstring.restype = ctypes.c_int
    lib.lua_pcallk.argtypes = [
        ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int,
        ctypes.c_longlong, ctypes.c_void_p,
    ]
    lib.lua_pcallk.restype = ctypes.c_int
    lib.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lib.lua_tolstring.restype = ctypes.c_char_p
    lib.lua_close.argtypes = [ctypes.c_void_p]
    state = lib.luaL_newstate()
    try:
        lib.luaL_openlibs(state)
        code = lib.luaL_loadstring(state, source.encode("utf-8"))
        if not code:
            code = lib.lua_pcallk(state, 0, 0, 0, 0, None)
        if code:
            raise AssertionError(lib.lua_tolstring(state, -1, None).decode("utf-8"))
    finally:
        lib.lua_close(state)


def extract_catalog_trade_chunk():
    start = CATALOG.index("YeseMarket.TRADE_CATEGORIES = {")
    end = CATALOG.index("local function buildFixedPriceMap(schema)", start)
    return CATALOG[start:end]


def lua_harness_prefix():
    return """
YeseMarket = {}
local function lower(value) return string.lower(tostring(value or "")) end
local function safeCall(target, methodName, fallback)
    if target == nil then return fallback end
    local fn = target[methodName]
    if type(fn) ~= "function" then return fallback end
    local ok, value = pcall(fn, target)
    if ok and value ~= nil then return value end
    return fallback
end
local mockItems = {}
function YeseMarket.GetScriptItem(fullType)
    return mockItems[tostring(fullType or "")]
end
local function registerItem(fullType, opts)
    mockItems[fullType] = {
        getDisplayCategory = function() return opts.displayCategory end,
        getItemType = function() return opts.itemType end,
        getTypeString = function() return opts.typeString end,
        isRanged = function() return opts.ranged == true end,
        getSubCategory = function() return opts.subCategory end,
    }
end
""" + extract_catalog_trade_chunk()


class TradeCategoryTests(unittest.TestCase):
    def test_all_82_vanilla_display_categories_mapped(self):
        self.assertEqual(len(VANILLA_82_DISPLAY_CATEGORIES), 82)
        lua_checks = []
        for idx, tag in enumerate(VANILLA_82_DISPLAY_CATEGORIES):
            escaped = tag.replace("\\", "\\\\").replace('"', '\\"')
            if tag == "Weapon":
                lua_checks.append(
                    f'registerItem("Base.TestGun_{idx}", {{ displayCategory = "Weapon", ranged = true }})\n'
                    f'assert(YeseMarket.TradeDisplayCategory("Base.TestGun_{idx}") == "firearm")\n'
                    f'registerItem("Base.TestMelee_{idx}", {{ displayCategory = "Weapon", ranged = false }})\n'
                    f'assert(YeseMarket.TradeDisplayCategory("Base.TestMelee_{idx}") == "melee")'
                )
            else:
                lua_checks.append(
                    f'local key_{idx} = string.lower("{escaped}")\n'
                    f'assert(YeseMarket.TRADE_DISPLAY_CATEGORY_MAP[key_{idx}] ~= nil, "Missing mapping for {escaped}")\n'
                    f'registerItem("Base.Test_{idx}", {{ displayCategory = "{escaped}" }})\n'
                    f'local resolved_{idx} = YeseMarket.TradeDisplayCategory("Base.Test_{idx}")\n'
                    f'assert(YeseMarket.TRADE_CATEGORY_SET[resolved_{idx}] == true and resolved_{idx} ~= "all", "Invalid target for {escaped}")'
                )
        run_lua(lua_harness_prefix() + "\n" + "\n".join(lua_checks))

    def test_domain_classification_scenarios(self):
        script = lua_harness_prefix() + """
-- 1. Firearms vs Melee
registerItem("Base.Pistol", { displayCategory = "Weapon", ranged = true })
registerItem("Base.AssaultRifle", { displayCategory = "Weapon", ranged = true, subCategory = "Firearm" })
registerItem("Base.Katana", { displayCategory = "Weapon", ranged = false })
registerItem("Base.WoodenLance", { displayCategory = "WeaponCrafted", ranged = false })
registerItem("Base.PlankWeapon", { displayCategory = "WeaponImprovised", ranged = false })
registerItem("Base.BaseballBat", { displayCategory = "SportsWeapon", ranged = false })
assert(YeseMarket.TradeDisplayCategory("Base.Pistol") == "firearm")
assert(YeseMarket.TradeDisplayCategory("Base.AssaultRifle") == "firearm")
assert(YeseMarket.TradeDisplayCategory("Base.Katana") == "melee")
assert(YeseMarket.TradeDisplayCategory("Base.WoodenLance") == "melee")
assert(YeseMarket.TradeDisplayCategory("Base.PlankWeapon") == "melee")
assert(YeseMarket.TradeDisplayCategory("Base.BaseballBat") == "melee")

-- 2. Ammo, WeaponPart, and Explosives
registerItem("Base.Bullets9mm", { displayCategory = "Ammo" })
registerItem("Base.9mmClip", { displayCategory = "Ammo" })
registerItem("Base.x4Scope", { displayCategory = "WeaponPart" })
registerItem("Base.PipeBomb", { displayCategory = "Explosives" })
assert(YeseMarket.TradeDisplayCategory("Base.Bullets9mm") == "ammo")
assert(YeseMarket.TradeDisplayCategory("Base.9mmClip") == "ammo")
assert(YeseMarket.TradeDisplayCategory("Base.x4Scope") == "ammo")
assert(YeseMarket.TradeDisplayCategory("Base.PipeBomb") == "ammo")

-- 3. Vehicles & Mechanics (parts + vehicle tools + WinterHome vehicle management items)
registerItem("Base.NormalTire2", { displayCategory = "VehicleMaintenance" })
registerItem("Base.FrontCarDoor2", { displayCategory = "VehicleMaintenance" })
registerItem("Base.Windshield2", { displayCategory = "VehicleMaintenance" })
registerItem("Base.OldCarMuffler2", { displayCategory = "VehicleMaintenance" })
registerItem("Base.EngineParts", { displayCategory = "VehicleMaintenance" })
registerItem("Base.LugWrench", { displayCategory = "VehicleMaintenanceWeapon" })
registerItem("YeseMarket.VehicleTicket", { displayCategory = "Tool", itemType = "base:normal" })
registerItem("YeseMarket.VehicleRepairTool", { displayCategory = "Tool", itemType = "base:drainable" })
registerItem("YeseMarket.VehicleSkinTool", { displayCategory = "Tool", itemType = "base:normal" })
assert(YeseMarket.TradeDisplayCategory("Base.NormalTire2") == "vehicle")
assert(YeseMarket.TradeDisplayCategory("Base.FrontCarDoor2") == "vehicle")
assert(YeseMarket.TradeDisplayCategory("Base.Windshield2") == "vehicle")
assert(YeseMarket.TradeDisplayCategory("Base.OldCarMuffler2") == "vehicle")
assert(YeseMarket.TradeDisplayCategory("Base.EngineParts") == "vehicle")
assert(YeseMarket.TradeDisplayCategory("Base.LugWrench") == "vehicle")
assert(YeseMarket.TradeDisplayCategory("YeseMarket.VehicleTicket") == "vehicle")
assert(YeseMarket.TradeDisplayCategory("YeseMarket.VehicleRepairTool") == "vehicle")
assert(YeseMarket.TradeDisplayCategory("YeseMarket.VehicleSkinTool") == "vehicle")

-- 4. Materials must stay in material, NOT vehicle or growth
registerItem("Base.Plank", { displayCategory = "Material" })
registerItem("Base.MetalBar", { displayCategory = "Material" })
registerItem("Base.GardenForkHead", { displayCategory = "MaterialWeapon" })
registerItem("Base.PaintWhite", { displayCategory = "Paint" })
assert(YeseMarket.TradeDisplayCategory("Base.Plank") == "material")
assert(YeseMarket.TradeDisplayCategory("Base.MetalBar") == "material")
assert(YeseMarket.TradeDisplayCategory("Base.GardenForkHead") == "material")
assert(YeseMarket.TradeDisplayCategory("Base.PaintWhite") == "material")

-- 5. Farming, Medical, Food, Electronics, Books, Tools, Equipment
registerItem("Base.CarrotBagSeed", { displayCategory = "Gardening" })
registerItem("Base.CowHead", { displayCategory = "AnimalPart" })
registerItem("Base.FishingRod", { displayCategory = "Fishing" })
registerItem("Base.Bandage", { displayCategory = "Bandage" })
registerItem("Base.Antibiotics", { displayCategory = "FirstAid" })
registerItem("Base.TinnedBeans", { displayCategory = "Food" })
registerItem("Base.WaterBottle", { displayCategory = "WaterContainer" })
registerItem("Base.RadioRed", { displayCategory = "Communications" })
registerItem("Base.ElectronicsScrap", { displayCategory = "Electronics" })
registerItem("Base.BookCarpentry1", { displayCategory = "SkillBook" })
registerItem("Base.LouisvilleMap1", { displayCategory = "Cartography" })
registerItem("Base.Crowbar", { displayCategory = "ToolWeapon" })
registerItem("Base.Bag_ALICEpack", { displayCategory = "Bag" })
registerItem("Base.Vambrace_LeatherSpike_Right", { displayCategory = "ProtectiveGear" })
assert(YeseMarket.TradeDisplayCategory("Base.CarrotBagSeed") == "farming")
assert(YeseMarket.TradeDisplayCategory("Base.CowHead") == "farming")
assert(YeseMarket.TradeDisplayCategory("Base.FishingRod") == "farming")
assert(YeseMarket.TradeDisplayCategory("Base.Bandage") == "medical")
assert(YeseMarket.TradeDisplayCategory("Base.Antibiotics") == "medical")
assert(YeseMarket.TradeDisplayCategory("Base.TinnedBeans") == "food")
assert(YeseMarket.TradeDisplayCategory("Base.WaterBottle") == "food")
assert(YeseMarket.TradeDisplayCategory("Base.RadioRed") == "electronics")
assert(YeseMarket.TradeDisplayCategory("Base.ElectronicsScrap") == "electronics")
assert(YeseMarket.TradeDisplayCategory("Base.BookCarpentry1") == "book")
assert(YeseMarket.TradeDisplayCategory("Base.LouisvilleMap1") == "book")
assert(YeseMarket.TradeDisplayCategory("Base.Crowbar") == "tool")
assert(YeseMarket.TradeDisplayCategory("Base.Bag_ALICEpack") == "equipment")
assert(YeseMarket.TradeDisplayCategory("Base.Vambrace_LeatherSpike_Right") == "equipment")

-- 6. WinterHome Growth items (module prefix & custom DisplayCategory)
registerItem("WinterHomeGrowth.GunCoreTier1", { displayCategory = "Material" })
registerItem("WinterHomeGrowth.RecipeScrap", { displayCategory = "" })
registerItem("CustomMod.ResearchNotes", { displayCategory = "Research" })
assert(YeseMarket.TradeDisplayCategory("WinterHomeGrowth.GunCoreTier1") == "growth")
assert(YeseMarket.TradeDisplayCategory("WinterHomeGrowth.RecipeScrap") == "growth")
assert(YeseMarket.TradeDisplayCategory("CustomMod.ResearchNotes") == "growth")

-- 7. Other: household, collectibles (including "Teddy Bear" with space), internal & unknown items
registerItem("Base.ToyBear", { displayCategory = "Teddy Bear" })
registerItem("Base.GuitarAcoustic", { displayCategory = "InstrumentWeapon" })
registerItem("Base.Pan", { displayCategory = "CookingWeapon" })
registerItem("Base.ZedDmg_Head", { displayCategory = "ZedDmg" })
registerItem("Mod.UnknownCategoryItem", { displayCategory = "SomeThirdPartyTag" })
assert(YeseMarket.TradeDisplayCategory("Base.ToyBear") == "other")
assert(YeseMarket.TradeDisplayCategory("Base.GuitarAcoustic") == "other")
assert(YeseMarket.TradeDisplayCategory("Base.Pan") == "other")
assert(YeseMarket.TradeDisplayCategory("Base.ZedDmg_Head") == "other")
assert(YeseMarket.TradeDisplayCategory("Mod.UnknownCategoryItem") == "other")
assert(YeseMarket.TradeDisplayCategory("Mod.CompletelyMissingItem") == "other")

-- 8. Missing DisplayCategory falls back cleanly to ItemType
registerItem("Mod.NoCatGun", { displayCategory = "", itemType = "base:weapon", ranged = true })
registerItem("Mod.NoCatSword", { displayCategory = "", itemType = "base:weapon", ranged = false })
registerItem("Mod.NoCatFood", { displayCategory = "", itemType = "base:food" })
registerItem("Mod.NoCatBook", { displayCategory = "", itemType = "base:literature" })
registerItem("Mod.NoCatMap", { displayCategory = "", itemType = "base:map" })
registerItem("Mod.NoCatRadio", { displayCategory = "", itemType = "base:radio" })
registerItem("Mod.NoCatNormal", { displayCategory = "", itemType = "base:normal" })
assert(YeseMarket.TradeDisplayCategory("Mod.NoCatGun") == "firearm")
assert(YeseMarket.TradeDisplayCategory("Mod.NoCatSword") == "melee")
assert(YeseMarket.TradeDisplayCategory("Mod.NoCatFood") == "food")
assert(YeseMarket.TradeDisplayCategory("Mod.NoCatBook") == "book")
assert(YeseMarket.TradeDisplayCategory("Mod.NoCatMap") == "book")
assert(YeseMarket.TradeDisplayCategory("Mod.NoCatRadio") == "electronics")
assert(YeseMarket.TradeDisplayCategory("Mod.NoCatNormal") == "other")
"""
        run_lua(script)

    def test_client_and_server_categories_match_exactly(self):
        # Verify catalog.lua, trade.lua, and state_sync.lua expose identical 15 IDs (all + 14 categories)
        script = lua_harness_prefix() + """
local expected = {
    "all", "firearm", "ammo", "melee", "vehicle", "equipment", "medical",
    "food", "material", "tool", "farming", "electronics", "book", "growth", "other"
}
assert(#YeseMarket.TRADE_CATEGORIES == #expected)
for i, id in ipairs(expected) do
    assert(YeseMarket.TRADE_CATEGORIES[i][1] == id, "Order mismatch at " .. i)
    assert(YeseMarket.TRADE_CATEGORY_SET[id] == true, "Missing from set: " .. id)
end
"""
        run_lua(script)
        self.assertIn("YeseMarket.TRADE_CATEGORIES", TRADE)
        self.assertIn("YeseMarket.TRADE_CATEGORY_SET", STATE_SYNC)
        for cat in EXPECTED_CATEGORY_ORDER:
            self.assertIn(f'"{cat}"', TRADE)
            self.assertIn(f"{cat}=true", STATE_SYNC)

    def test_server_paging_whitelist_and_legacy_records(self):
        # Extract server normalizeTradePageArgs and verify all 15 categories pass and unknown falls back to all
        start = STATE_SYNC.index("local function normalizeTradePageArgs")
        end = STATE_SYNC.index("local function playerTradePageKey", start)
        norm_fn = STATE_SYNC[start:end]
        script = lua_harness_prefix() + """
local TRADE_PAGE_QUERY_MAX = 64
local function tradePageSizeMax() return 50 end
local function tradePageSizeDefault() return 10 end
local function lowerTradeText(s) return string.lower(tostring(s or "")) end
local function trimTradeText(s) return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1")) end
YeseMarketServer = {
    SafeInt = function(v, fb, lo, hi)
        local n = tonumber(v) or fb
        return math.max(lo, math.min(hi, math.floor(n)))
    end,
}
""" + norm_fn + """
for _, spec in ipairs(YeseMarket.TRADE_CATEGORIES) do
    local parsed = normalizeTradePageArgs({ category = spec[1], filter = "all", page = 1, pageSize = 10 })
    assert(parsed.category == spec[1], "Server rejected valid category: " .. spec[1])
end
local invalid = normalizeTradePageArgs({ category = "nonexistent_cat" })
assert(invalid.category == "all")
assert(normalizeTradePageArgs({filter = "delayed"}).filter == "all")
"""
        run_lua(script)

    def test_translations_preserve_original_names_and_four_char_rule(self):
        expected_cn = {
            "IGUI_YeseMarket_TradeCategoryAll": "全部商品",
            "IGUI_YeseMarket_TradeCategoryFirearm": "枪械武器",
            "IGUI_YeseMarket_TradeCategoryAmmo": "弹药配件",
            "IGUI_YeseMarket_TradeCategoryMelee": "近战武器",
            "IGUI_YeseMarket_TradeCategoryVehicle": "载具机械",
            "IGUI_YeseMarket_TradeCategoryEquipment": "装备服饰",
            "IGUI_YeseMarket_TradeCategoryMedical": "医疗物资",
            "IGUI_YeseMarket_TradeCategoryFood": "食品饮料",
            "IGUI_YeseMarket_TradeCategoryMaterial": "建筑材料",
            "IGUI_YeseMarket_TradeCategoryTool": "工具生存",
            "IGUI_YeseMarket_TradeCategoryFarming": "农牧采集",
            "IGUI_YeseMarket_TradeCategoryElectronics": "电子通讯",
            "IGUI_YeseMarket_TradeCategoryBook": "书籍地图",
            "IGUI_YeseMarket_TradeCategoryGrowth": "成长材料",
            "IGUI_YeseMarket_TradeCategoryOther": "其他物品",
        }
        cn = json.loads((ROOT / "config/translations/42/shared/CN/IG_UI.json").read_text(encoding="utf-8"))
        en = json.loads((ROOT / "config/translations/42/shared/EN/IG_UI.json").read_text(encoding="utf-8"))
        for key, val in expected_cn.items():
            self.assertEqual(cn.get(key), val)
            self.assertEqual(len(cn[key]), 4, f"CN label must be 4 chars: {key}={cn[key]}")
            self.assertTrue(bool(en.get(key)), f"Missing EN key: {key}")



    def test_category_rail_keeps_fixed_button_height_and_scrolls(self):
        start = TRADE.index("    function root:layoutCategoryRail()")
        end = TRADE.index("    function root:relayout(rect)", start)
        fn_src = TRADE[start:end]
        script = """
local context = { theme = { Metrics = { ScrollBarWidth = 9 } } }
local root = {}
local function makeBtn()
    local b = { x = 0, y = 0, w = 0, h = 0, visible = true }
    function b:setX(v) self.x = v end
    function b:setY(v) self.y = v end
    function b:setWidth(v) self.w = v end
    function b:setHeight(v) self.h = v end
    function b:setVisible(v) self.visible = v end
    return b
end
root.categoryButtons = {}
for i = 1, 15 do root.categoryButtons[i] = makeBtn() end
local refreshed = 0
root.categoryRail = {
    width = 160,
    height = 320,
    buttonHeight = 36,
    buttonGap = 4,
    topPad = 4,
    scrollOffset = 0,
    vscroll = { refresh = function() refreshed = refreshed + 1 end },
}
""" + fn_src + """
root:layoutCategoryRail()
-- Fixed height preserved (no compression); 15 * 36 + 14 * 4 + 8 = 604 > 320
assert(root.categoryRail.contentHeight == 604, "Expected 604, got " .. tostring(root.categoryRail.contentHeight))
assert(root.categoryButtons[1].h == 36)
assert(root.categoryButtons[15].h == 36)
assert(root.categoryButtons[1].w == 160 - 6 - 11) -- scrollbar space reserved
assert(root.categoryButtons[1].visible == true)
assert(root.categoryButtons[15].visible == false)
assert(refreshed == 1)

-- Scroll to bottom and verify clamping + visibility flip
root.categoryRail.scrollOffset = 9999
root:layoutCategoryRail()
assert(root.categoryRail.scrollOffset == 604 - 320)
assert(root.categoryButtons[1].visible == false)
assert(root.categoryButtons[15].visible == true)
"""
        run_lua(script)


if __name__ == "__main__":
    unittest.main()
