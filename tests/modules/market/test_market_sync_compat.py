"""Market-only regression: bounded initial sync and current-protocol paging."""
import ctypes
import ctypes.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TRADE = (ROOT / "src/modules/market/client/ui/pages/trade.lua").read_text(encoding="utf-8")
EVENTS = (ROOT / "src/modules/market/client/event_handlers.lua").read_text(encoding="utf-8")

def run_lua(source):
    name = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    assert name, "Lua runtime unavailable"
    lib = ctypes.CDLL(name)
    lib.luaL_newstate.restype = ctypes.c_void_p
    lib.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lib.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lib.luaL_loadstring.restype = ctypes.c_int
    lib.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_longlong, ctypes.c_void_p]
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

def chunk(source, start, end):
    i = source.index(start)
    return source[i:source.index(end, i)]

run_lua("""
local root={}
local function integer(v,f) return math.max(0,math.floor(tonumber(v) or tonumber(f) or 0)) end
local function lower(v) return string.lower(tostring(v)) end
""" + chunk(TRADE, "    function root:pageMatches", "    function root:pageArgs()") + """
local args={filter='listing',category='firearm',sort='amountDesc',query='',page=1,pageSize=12}
local state={pageReady=true,filter='listing',category='firearm',sort='amountDesc',query='',page=1,pageSize=10,totalPages=2}
assert(root:pageMatches(state,args))
state.pageSize=13;assert(not root:pageMatches(state,args))
state.pageSize=0;assert(not root:pageMatches(state,args))
state.pageSize=12;assert(root:pageMatches(state,args))
state.category='all';assert(not root:pageMatches(state,args))
state.category='firearm';state.sort='oldest';assert(not root:pageMatches(state,args))
state.sort='amountDesc';state.filter='buyOrder';assert(not root:pageMatches(state,args))
state.filter='listing';state.query='other';assert(not root:pageMatches(state,args))
""")

run_lua("""
local clock=1000
local calls=0
local C2S={RequestState='RequestState'}
local YeseMarket={SharedStateRevision=9}
function getTimestampMs() return clock end
function YeseMarket.SendMarketCommand(cmd) assert(cmd=='RequestState');calls=calls+1 end
local window={initialStateReady=false,getIsVisible=function() return true end}
YeseMarket.Window=window
""" + chunk(EVENTS, "local pendingInitialStateRequest = nil", "local function localizeTraitRows") + """
scheduleInitialStateRequest(window,{})
clock=1060;processInitialStateRequest();processInitialStateRequest();assert(calls==1)
clock=3600;processInitialStateRequest();assert(calls==2)
clock=6200;processInitialStateRequest();assert(calls==3)
clock=8800;processInitialStateRequest();assert(calls==4)
clock=15000;processInitialStateRequest();assert(calls==4)
scheduleInitialStateRequest(window,{})
clock=15060;processInitialStateRequest();processInitialStateRequest();assert(calls==5)
YeseMarket.SharedStateRevision=10
clock=18000;processInitialStateRequest();assert(calls==5)
scheduleInitialStateRequest(window,{})
YeseMarket.Window=nil;clock=21000;processInitialStateRequest();assert(calls==5)
""")
assert EVENTS.index("if command == S2C.SharedState then") < EVENTS.index("player = player or (getSpecificPlayer")
assert 'window.initialStateReady ~= true and window.completeInitialOpen' in EVENTS
assert 'marketLegacyServer' not in TRADE
print("Market sync retry and current protocol paging contracts: OK")
