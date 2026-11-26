"""Production Lua regression: resume paid guild donations without double credit."""
from pathlib import Path
import ctypes
import ctypes.util

ROOT = Path(__file__).resolve().parents[3]
BACKEND = (ROOT / "src/modules/guild/server/MewrenGuild_Backend.lua").read_text(encoding="utf-8")
SHARED = (ROOT / "src/modules/guild/shared/MewrenGuild_Shared.lua").read_text(encoding="utf-8")
CONTRIB = (ROOT / "src/modules/guild/server/MewrenGuild_Contributions.lua").read_text(encoding="utf-8")
WINDOW = (ROOT / "src/modules/guild/client/MewrenGuild_Window.lua").read_text(encoding="utf-8")


def extract(body, start, end):
    assert body.count(start) == 1, start
    start_at = body.index(start)
    assert end in body[start_at:], end
    return body[start_at:body.index(end, start_at)]


def run_lua(source):
    soname = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    assert soname, "Lua runtime unavailable"
    lua = ctypes.CDLL(soname)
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
        code = lua.luaL_loadstring(state, source.encode("utf-8"))
        if code == 0:
            code = lua.lua_pcallk(state, 0, -1, 0, 0, None)
        if code:
            ptr = lua.lua_tolstring(state, -1, None)
            raise AssertionError(ptr.decode("utf-8", errors="replace") if ptr else code)
    finally:
        lua.lua_close(state)


assert "donationPendingPaid=" in BACKEND
assert "donationNeedsReview=" in BACKEND
assert "resumePaidDonation(player);reply(player,true,'')" in BACKEND
assert "m.donationPendingPaid or (not m.dayDonated and enough)" in WINDOW

reputation = extract(BACKEND, "-- Pre-token-schema guild ledgers", "function S.addReputation(")
level = extract(SHARED, "G.LEVEL_REPUTATION=", "G.LEVEL_BONUS=") + extract(SHARED, "function G.level(", "function G.bonus(")
credit = extract(CONTRIB, "function M.creditDonation(", "function M.preview(")
settle = extract(BACKEND, "function S.finishDonation(", "-- Retry only proved-paid receipts")
resume = extract(BACKEND, "local donationResumeAttempts={}", "local ContributionRecovery=")

harness = r"""
S={}
M={}
Contributions=M
local now=1794839813
local currentWeek=2967
local registry={guilds={},dailyAccounts={}}
local rows={}
local receipts={}
Store={data={},writes={}}
function Store.load(key,default) return Store.data[key] or default end
function Store.save(key,row) table.insert(Store.writes,key) end
W={week=function()return currentWeek end}
local weeklyReputation=0
local weeklyTokens={}
function W.reputation(guildId,amount,info,token)
 if not weeklyTokens[token] then weeklyTokens[token]=true;weeklyReputation=weeklyReputation+amount end
 return weeklyReputation
end
G={
 weekKey=function()return currentWeek end,
 now=function()return now end,
 username=function(p)return p.user end,
 playerFaction=function(p)return {name='test'} end,
}
function isServer() return false end
local function db()return registry end
local function meta(f)return registry.guilds['test'] end
local function touch()end
function getTimestamp()return now end
function M.open(m,user,id)return assert(rows[user],user) end
function M.save(m,user,id)end
function M.donationKey(user)return 'donation_role_'..user end
function M.legacyKey(user)return 'legacy_'..user end
function S.donationState(player)return receipts[player.user],nil,player.user end
"""

scenario = r"""
local g={progressId='guild_7',donations={},contributions={},reputation=3140}
registry.guilds['test']=g
Store.data.guild_7={reputation=3140,tokens={}}
local function paid(user,day,week)
 receipts[user]={username=user,characterSchema=2,day=20760,
   pending={username=user,paid=true,day=day,week=week,guild='guild_7',
     reputationToken='donation-role:'..user..':'..day,info={guildName='test'}}}
 rows[user]={total=10,available=10,weekly=0,week=currentWeek,donationDay=day}
 return {user=user}
end
-- Nov 7: personal contribution already applied, but reputation/receipt stalled.
local p6=paid('6号',20764,2965)
local p8=paid('8号',20764,2965)
resumePaidDonation(p6)
assert(receipts['6号'].pending==nil,'paid receipt not cleared')
assert(rows['6号'].total==10 and rows['6号'].available==10,'personal donation duplicated')
assert(Store.data.guild_7.reputation==3240,'permanent reputation missing')
assert(weeklyReputation==0,'old-week credit must not count this week')
assert(receipts['6号'].day==20764,'old receipt day changed')
resumePaidDonation(p6)
assert(Store.data.guild_7.reputation==3240,'duplicate on retry')
resumePaidDonation(p8)
assert(Store.data.guild_7.reputation==3340,'second role not recovered')
assert(rows['8号'].total==10,'second role was double credited')
assert(weeklyReputation==0,'historical week leaked into current activity')

-- Current-week receipt receives exactly one contribution and one week credit.
local p9=paid('9号',20773,2967)
rows['9号']={total=0,available=0,weekly=0,week=currentWeek}
resumePaidDonation(p9)
assert(rows['9号'].total==10 and rows['9号'].weekly==10,'missing current-week character credit')
assert(weeklyReputation==100,'missing current-week guild activity')
assert(receipts['9号'].pending==nil,'current-week pending not cleared')

-- Failure between permanent reputation and week credit is safe to retry.
local p10=paid('10号',20773,2967)
rows['10号']={total=0,available=0,weekly=0,week=currentWeek}
local oldWeekly=W.reputation
W.reputation=function()error('temporary weekly failure')end
resumePaidDonation(p10)
assert(receipts['10号'].pending~=nil,'failed receipt silently discarded')
assert(rows['10号'].total==10,'first stage did not persist')
local afterFailure=Store.data.guild_7.reputation
W.reputation=oldWeekly
local ok,why=S.finishDonation('10号',receipts['10号'])
assert(ok and receipts['10号'].pending==nil,'manual retry failed: '..tostring(why))
assert(Store.data.guild_7.reputation==afterFailure,'permanent reputation duplicated after failure')
assert(rows['10号'].total==10,'character duplicated after failure')
assert(weeklyReputation==200,'weekly reputation did not recover exactly once')

-- A payment with no paid=true proof is not auto-completed or erased.
receipts['11号']={username='11号',characterSchema=2,pending={
 username='11号',day=20773,week=currentWeek,guild='guild_7',paid=false}}
local before=Store.data.guild_7.reputation
resumePaidDonation({user='11号'})
assert(receipts['11号'].pending~=nil,'uncertain payment discarded')
assert(Store.data.guild_7.reputation==before,'uncertain payment credited')
print('PASS: old-week replay, two roles, no extra charge, retry after failure, unpaid fail-closed')
"""

run_lua("\n".join((harness, level, credit, reputation, settle, resume, scenario)))
print("Guild paid donation recovery contract: OK")
