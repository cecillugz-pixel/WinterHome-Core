"""Test the actual B42 Lua wake-up functions without changing transaction logic.

Lua 5.3/5.4 shared library is required; CI must not silently skip it.
"""
import ctypes
import ctypes.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TRADE = ROOT / "src/modules/market/server/trade_service.lua"
ROUTER = ROOT / "src/modules/market/server/command_router.lua"


def extract(text):
    start = text.index("local nextLowPriceRecycleCheckAt = 0")
    middle = text.index("\nlocal function storedListingAmount", start)
    later = text.index("function YeseMarketServer.MaybeProcessLowPriceListingRecycles")
    end = text.index("\nfunction YeseMarketServer.ProcessTradeExpiryIndex", later)
    return text[start:middle] + "\n" + text[later:end]


def run_lua(text):
    libname = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    if not libname:
        raise AssertionError("Lua shared library required for market scheduler tests")
    lua = ctypes.CDLL(libname)
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lua.luaL_loadstring.restype = ctypes.c_int
    lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                               ctypes.c_longlong, ctypes.c_void_p]
    lua.lua_pcallk.restype = ctypes.c_int
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_close.argtypes = [ctypes.c_void_p]
    state = lua.luaL_newstate()
    try:
        lua.luaL_openlibs(state)
        result = lua.luaL_loadstring(state, text.encode("utf-8"))
        if result == 0:
            result = lua.lua_pcallk(state, 0, -1, 0, 0, None)
        if result:
            ptr = lua.lua_tolstring(state, -1, None)
            raise AssertionError(f"Lua error {result}: {ptr.decode(errors='replace') if ptr else '<unknown>'}")
    finally:
        lua.lua_close(state)


HARNESS = """
local now, calls, settlements = 100, 0, 0
local trades = {list={}, lowPriceRecycleQueue={}}
YeseMarketServer = {
    Const = {TRADE_KEY="trade"},
    DataBucket = function(key)
        assert(key=="trade")
        calls=calls+1
        return trades
    end
}
local C=YeseMarketServer.Const
realTimeSeconds = function() return now end
lowPriceRecycleDelaySeconds = function() return 60 end
YeseMarketServer.ProcessLowPriceListingRecycles = function(t,maxSettlements)
    settlements=settlements+1
    local removed=0
    while trades.lowPriceRecycleQueue[1]
          and trades.lowPriceRecycleQueue[1].dueAt <= t
          and removed < (maxSettlements or 20) do
        table.remove(trades.lowPriceRecycleQueue,1)
        removed=removed+1
    end
    return removed>0
end
"""


class LowPriceRecycleContracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.real_lua = extract(TRADE.read_text(encoding="utf-8"))

    def lua(self, statements):
        run_lua(HARNESS + self.real_lua + "\n" + statements)

    def test_idle_300_ticks_one_store_read(self):
        self.lua("""
            for i=1,300 do
                assert(YeseMarketServer.MaybeProcessLowPriceListingRecycles()==false)
            end
            assert(calls==1 and settlements==0)
            now=101
            YeseMarketServer.MaybeProcessLowPriceListingRecycles()
            assert(calls==2)
        """)

    def test_future_due_wakes_at_exact_second(self):
        self.lua("""
            YeseMarketServer.ScheduleLowPriceListingRecycle(trades,{id=1})
            now=101
            for i=1,100 do YeseMarketServer.MaybeProcessLowPriceListingRecycles() end
            assert(settlements==0)
            now=160
            assert(YeseMarketServer.MaybeProcessLowPriceListingRecycles())
            assert(settlements==1 and #trades.lowPriceRecycleQueue==0)
        """)

    def test_earlier_new_item_interrupts_sleep(self):
        self.lua("""
            YeseMarketServer.ScheduleLowPriceListingRecycle(trades,{id=1})
            YeseMarketServer.MaybeProcessLowPriceListingRecycles()
            now=101
            assert(YeseMarketServer.ScheduleLowPriceListingRecycle(trades,{id=2},3)==104)
            now=104
            assert(YeseMarketServer.MaybeProcessLowPriceListingRecycles())
            assert(trades.lowPriceRecycleQueue[1].dueAt==160)
            now=160
            assert(YeseMarketServer.MaybeProcessLowPriceListingRecycles())
            assert(settlements==2)
        """)

    def test_due_backlog_keeps_next_tick_budget(self):
        self.lua("""
            for i=1,50 do table.insert(trades.lowPriceRecycleQueue,{id=i,dueAt=99}) end
            assert(YeseMarketServer.MaybeProcessLowPriceListingRecycles())
            assert(#trades.lowPriceRecycleQueue==30)
            assert(YeseMarketServer.MaybeProcessLowPriceListingRecycles())
            assert(#trades.lowPriceRecycleQueue==10)
            assert(YeseMarketServer.MaybeProcessLowPriceListingRecycles())
            assert(settlements==3 and #trades.lowPriceRecycleQueue==0)
        """)

    def test_new_work_wakes_idle_queue(self):
        self.lua("""
            assert(not YeseMarketServer.MaybeProcessLowPriceListingRecycles())
            assert(YeseMarketServer.ScheduleLowPriceListingRecycle(trades,{id=8},1)==101)
            now=101
            assert(YeseMarketServer.MaybeProcessLowPriceListingRecycles())
        """)

    def test_router_retains_error_protection_and_expiry(self):
        code = ROUTER.read_text(encoding="utf-8")
        fragment = code[code.index("local function onTradeExpiryTick()"):
                        code.index("\nlocal function settleAuctions()")]
        self.assertIn("YeseMarketServer.MaybeProcessLowPriceListingRecycles()", fragment)
        self.assertNotIn("YeseMarketServer.ProcessLowPriceListingRecycles()", fragment)
        self.assertIn("pcall", fragment)
        self.assertIn("expireTradeListings()", fragment)


if __name__ == "__main__":
    unittest.main()
