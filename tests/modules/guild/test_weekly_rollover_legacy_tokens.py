"""Regression for B42 midnight rollover: pre-receipt guild ledgers.

Uses exact Lua function bodies extracted from production sources.  The B42
Kahlua error "Expected a table" at MewrenGuild_Backend.lua:197 was caused
by pairs(ledger.tokens) when a pre-schema ledger lacked that field.

This verifies restoring UI-accessible week rotation and preserving receipts,
weekly totals and player/guild reward history without any reset or award.
"""
from pathlib import Path
import ctypes
import ctypes.util

ROOT = Path(__file__).resolve().parents[3]
GUILD = ROOT / "src/modules/guild/server/MewrenGuild_Backend.lua"
WEEK = ROOT / "src/modules/progression/server/WH_Progress.lua"


def extract(text: str, begin: str, end: str) -> str:
    assert text.count(begin) == 1, f"source changed: {begin}"
    start = text.index(begin)
    assert end in text[start:], f"source boundary changed: {end}"
    return text[start:text.index(end, start)]


def run(source: str) -> None:
    soname = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    assert soname, "Lua runtime unavailable"
    lua = ctypes.CDLL(soname)
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lua.luaL_loadstring.restype = ctypes.c_int
    lua.lua_pcallk.argtypes = [
        ctypes.c_void_p, ctypes.c_int, ctypes.c_int,
        ctypes.c_int, ctypes.c_longlong, ctypes.c_void_p
    ]
    lua.lua_pcallk.restype = ctypes.c_int
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_close.argtypes = [ctypes.c_void_p]
    state = lua.luaL_newstate()
    try:
        lua.luaL_openlibs(state)
        code = lua.luaL_loadstring(state, source.encode("utf-8"))
        if code == 0:
            code = lua.lua_pcallk(state, 0, -1, 0, 0, None)
        if code:
            ptr = lua.lua_tolstring(state, -1, None)
            raise AssertionError(ptr.decode("utf-8", errors="replace") if ptr else code)
    finally:
        lua.lua_close(state)


guild = GUILD.read_text(encoding="utf-8")
week = WEEK.read_text(encoding="utf-8")

# All snippets are extracted verbatim from the real production module.
normalize = extract(guild, "-- Pre-token-schema guild ledgers", "function S.addReputation")
recover = extract(guild, "function S.recoverReputation()", "W.beforeRotate=S.recoverReputation")
reputation = extract(week, "function W.reputation(guildId,amount,info,token)", "local function equal(")
rotate = extract(week, "function W.rotate()", "function W.kill(")

assert "local tokens=reputationTokens(ledger,id)" in recover
assert "if row.tokens==nil then row.tokens={} end" in reputation
assert "Store.save('weeks',d)" in rotate

harness = r"""
S={}
W={
 week=function()return 2 end,
 ends=function(w)return w*100 end,
 rank=function(records,field) return {} end,
}
local sessions={}
local function now()return 222 end
local function award()error('no awards when ranks empty')end
local function offlineAward()error('no offline awards when ranks empty')end
Store={data={},writes={}}
function Store.load(key,default)
 return Store.data[key] or default
end
function Store.save(key,row)
 table.insert(Store.writes,key)
end
local function db()return Store.load('weeks',{})end
"""

scenario = r"""
-- Scenario A: legacy guild reputation has no token map and weekly
-- snapshot is from the previous week. Both records must be kept.
Store.data={
 guild_ids={next=1,names={AAA='guild_1'}},
 guild_1={reputation=110,memberCount=4},
 weeks={week=1,players={},guilds={guild_1={reputation=14}},playerSchema=2},
}
W.rotate()
assert(Store.data.weeks.week==2,'midnight rollover must complete')
assert(Store.data.guild_1.reputation==110,'permanent guild reputation lost')
assert(type(Store.data.guild_1.tokens)=='table','legacy token field not initialized')
assert(Store.data.guild_1.memberCount==4,'other guild metadata corrupted')
assert(Store.data.weeks.frozen==nil,'week must not remain locked after success')
assert(#Store.writes==2,'empty weekly rollover must save exactly freeze and new week')

-- Scenario B: a guild already has a pending pre-midnight credit; the current
-- weekly row lacks tokens. Exactly one credit must be replayed and committed.
Store.writes={}
Store.data={
 guild_ids={next=1,names={AAA='guild_1', FormerName='guild_1'}},
 guild_1={reputation=110,tokens={
  abc={week=1,amount=7,info={guildName='AAA',level=2},weekCommitted=false}
 }},
 weeks={week=1,players={},guilds={guild_1={reputation=14}},playerSchema=2},
}
W.rotate()
assert(Store.data.weeks.week==2,'pending credit must not block rollover')
assert(Store.data.guild_1.reputation==110,'must not add replay twice permanently')
assert(Store.data.weeks.guilds.guild_1==nil,
 'new week must clear old weekly guilds after freezing')
assert(Store.data.guild_1.tokens.abc.weekCommitted==true,
 'pending guild credit must be marked committed')
local savedWeeklyBefore=0
for _,key in ipairs(Store.writes)do if key=='weeks' then savedWeeklyBefore=savedWeeklyBefore+1 end end
W.rotate()
local savedWeeklyAfter=0
for _,key in ipairs(Store.writes)do if key=='weeks' then savedWeeklyAfter=savedWeeklyAfter+1 end end
assert(savedWeeklyAfter==savedWeeklyBefore,'retry cannot run settlement twice')

-- Scenario C: keep unknown content rather than silently erasing receipts.
Store.data.guild_1.tokens='unexpected-old-format'
local old=Store.data.guild_1.tokens
local ok,err=pcall(function() S.recoverReputation() end)
assert(not ok and tostring(err):find('original data preserved'),
 'malformed ledger must fail closed with clear diagnostic')
assert(Store.data.guild_1.tokens==old,'unknown receipt data was overwritten')
print('PASS: legacy missing tokens, pending-credit replay, idempotent weekly rollover, fail-closed corruption')
"""

run("\n".join((harness,normalize,reputation,recover,"W.beforeRotate=S.recoverReputation",rotate,scenario)))
print("Weekly rollover legacy guild compatibility: OK")
