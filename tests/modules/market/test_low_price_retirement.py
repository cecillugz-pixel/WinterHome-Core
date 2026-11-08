"""Retired low-price listing auto-recycle: strict scope, old-save safety and release checks."""
import ctypes
import ctypes.util
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TRADE = ROOT / "src/modules/market/server/trade_service.lua"
ROUTER = ROOT / "src/modules/market/server/command_router.lua"
SETTINGS = ROOT / "src/modules/market/shared/settings.lua"
PREFIX = "01_Workshop_Upload_Mewren_ActivityCenter/"
MOD = "Contents/mods/Mewren_ActivityCenter/42/"
RETIRED = (
    "LOW_PRICE_LISTING_RECYCLE",
    "LowPriceListingRecycle",
    "ScheduleLowPriceListingRecycle",
    "ProcessLowPriceListingRecycles",
    "lowPriceRecycle",
    "Guide_Admin_LowPriceRecycle",
)
ALLOWED_CHANGED = {
    PREFIX + MOD + "media/lua/server/MewrenTrading/trade_service.lua",
    PREFIX + MOD + "media/lua/server/MewrenTrading/command_router.lua",
    PREFIX + MOD + "media/lua/shared/MewrenTrading/settings.lua",
    PREFIX + MOD + "media/sandbox-options.txt",
    PREFIX + MOD + "media/lua/shared/Translate/CN/Sandbox.json",
    PREFIX + MOD + "media/lua/shared/Translate/EN/Sandbox.json",
    PREFIX + MOD + "media/lua/client/MewrenTrading/ui/pages/guide.lua",
    PREFIX + MOD + "media/lua/shared/Translate/CN/IG_UI.json",
    PREFIX + MOD + "media/lua/shared/Translate/EN/IG_UI.json",
    PREFIX + MOD + "media/lua/shared/Translate/CH/IG_UI.json",
    PREFIX + MOD + "mod.info",
}


def run_lua(text):
    name = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    if not name:
        raise AssertionError("Lua shared library is required; cannot silently skip migration test")
    lua = ctypes.CDLL(name)
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lua.luaL_loadstring.restype = ctypes.c_int
    lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_longlong, ctypes.c_void_p]
    lua.lua_pcallk.restype = ctypes.c_int
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_close.argtypes = [ctypes.c_void_p]
    state = lua.luaL_newstate()
    try:
        lua.luaL_openlibs(state)
        status = lua.luaL_loadstring(state, text.encode("utf-8"))
        if status == 0:
            status = lua.lua_pcallk(state, 0, -1, 0, 0, None)
        if status:
            ptr = lua.lua_tolstring(state, -1, None)
            raise AssertionError("Lua failed: " + (ptr.decode("utf-8", errors="replace") if ptr else str(status)))
    finally:
        lua.lua_close(state)


def migration_function():
    text = ROUTER.read_text(encoding="utf-8")
    start = text.index("local function clearRetiredListingAutomationState()")
    end = text.index("\nlocal function onServerStart()", start)
    return text[start:end]


class RetirementTests(unittest.TestCase):
    def test_trade_services_remain_intact(self):
        code = TRADE.read_text(encoding="utf-8")
        for key in ("Recycle", "RecycleAllToday", "ListItem", "BuyTrade", "CancelTrade",
                    "ProcessTradeExpiryIndex", "MaybeProcessTradeExpiryIndex"):
            self.assertIn("function YeseMarketServer." + key + "(", code)
        for removed in RETIRED:
            self.assertNotIn(removed, code)

    def test_old_tick_calls_only_existing_expiry(self):
        code = ROUTER.read_text(encoding="utf-8")
        chunk = code.split("local function onTradeExpiryTick()", 1)[1].split("\nlocal function settleAuctions()", 1)[0]
        self.assertIn("expireTradeListings()", chunk)
        self.assertNotIn("Recycle", chunk)
        self.assertIn("Events.OnTick.Add(onTradeExpiryTick)", code)

    def test_legacy_cleanup_runs_after_authoritative_normalization(self):
        code = ROUTER.read_text(encoding="utf-8")
        start = code.index("local function onServerStart()")
        end = code.index("\nlocal function onInitGlobalModData(", start)
        startup = code[start:end]
        self.assertLess(startup.index("NormalizeServerData()"), startup.index("clearRetiredListingAutomationState()"))
        self.assertLess(startup.index("clearRetiredListingAutomationState()"), startup.index("persistAuthoritativeBuckets()"))

    def test_old_save_queue_retired_without_touching_listings(self):
        snippet = """
        C = {TRADE_KEY="trade"}
        local transmissions = 0
        local listing = {id=7,sellerKey="seller",item="Base.Hammer",amount=2,price=80,
                         itemSnapshots={{stamp=123}},lowPriceRecycleVersion=3,
                         lowPriceRecycleDueAt=123456}
        local other = {id=8,sellerKey="buyer",item="Base.Nails",amount=5,price=10}
        local trades={list={listing,other},lowPriceRecycleQueue={{id=7,dueAt=123456}}}
        YeseMarketServer = {
            DataBucket=function(key) assert(key=="trade");return trades end,
            Transmit=function(key) assert(key=="trade");transmissions=transmissions+1 end
        }
        """ + migration_function() + """
        clearRetiredListingAutomationState()
        assert(trades.lowPriceRecycleQueue==nil)
        assert(listing.lowPriceRecycleVersion==nil and listing.lowPriceRecycleDueAt==nil)
        assert(#trades.list==2 and trades.list[1]==listing and trades.list[2]==other)
        assert(listing.item=="Base.Hammer" and listing.amount==2 and listing.price==80)
        assert(listing.itemSnapshots[1].stamp==123 and listing.sellerKey=="seller")
        assert(transmissions==1)
        clearRetiredListingAutomationState()
        assert(transmissions==1)
        """
        run_lua(snippet)

    def test_clean_legacy_data_does_not_transmit(self):
        run_lua("""
        C={TRADE_KEY="trade"}
        local transmissions=0
        local trades={list={{id=3,price=7}}}
        YeseMarketServer={DataBucket=function()return trades end,
                          Transmit=function()transmissions=transmissions+1 end}
        """ + migration_function() + """
        clearRetiredListingAutomationState()
        assert(transmissions==0 and trades.list[1].id==3)
        """)

    def test_old_queue_cleanup_handles_missing_list(self):
        run_lua("""
        C={TRADE_KEY="trade"}
        local count=0
        local trades={lowPriceRecycleQueue={}}
        YeseMarketServer={DataBucket=function()return trades end,
                          Transmit=function()count=count+1 end}
        """ + migration_function() + """
        clearRetiredListingAutomationState()
        assert(count==1 and trades.list==nil and trades.lowPriceRecycleQueue==nil)
        """)

    def test_sandbox_options_and_translations_gone(self):
        runtime = [SETTINGS, ROOT / "config/game/42/sandbox-options.txt"]
        runtime += list((ROOT / "config/translations").rglob("*.json"))
        for path in runtime:
            data = path.read_text(encoding="utf-8")
            self.assertNotIn("LowPriceListingRecycle", data, str(path))
            self.assertNotIn("Guide_Admin_LowPriceRecycle", data, str(path))
            self.assertNotIn("LOW_PRICE_LISTING_RECYCLE", data, str(path))
            if path.suffix == ".json":
                json.loads(data)

    def test_all_first_party_runtime_references_retired(self):
        # Only the one-time cleanup of persisted old field names is permitted.
        for path in (ROOT / "src").rglob("*.lua"):
            body = path.read_text(encoding="utf-8", errors="replace")
            for name in RETIRED:
                if path == ROUTER and name == "lowPriceRecycle":
                    continue
                self.assertNotIn(name, body, str(path))

    def test_release_diff_exactly_allowlisted(self):
        old = json.loads((ROOT / "docs/release-0.9.12-manifest.json").read_text(encoding="utf-8"))
        current = json.loads((ROOT / "docs/release-0.9.13-manifest.json").read_text(encoding="utf-8"))
        self.assertEqual((old["version"],current["version"]),("0.9.12","0.9.13"))
        before = {x["path"]: (x["bytes"],x["sha256"]) for x in old["files"]}
        after = {x["path"]: (x["bytes"],x["sha256"]) for x in current["files"]}
        self.assertEqual(len(before),1448)
        self.assertEqual(set(before),set(after))
        self.assertEqual({p for p in before if before[p]!=after[p]},ALLOWED_CHANGED)
        mapping = json.loads((ROOT / "config/build/path-map.json").read_text(encoding="utf-8"))
        self.assertEqual(mapping["version"],"0.9.13")
        self.assertEqual({PREFIX+x["output"] for x in mapping["entries"]},set(after))


if __name__ == "__main__":
    unittest.main()
