"""Exercise actual currency shop ledger, limits and ownership."""
from pathlib import Path
import ctypes
import ctypes.util

ROOT = Path(__file__).resolve().parents[3]
BACKEND = (ROOT / "src/modules/guild/server/MewrenGuild_Backend.lua").read_text(encoding="utf-8")
CONTRIB = (ROOT / "src/modules/guild/server/MewrenGuild_Contributions.lua").read_text(encoding="utf-8")
SHARED = (ROOT / "src/modules/guild/shared/MewrenGuild_Shared.lua").read_text(encoding="utf-8")
WINDOW = (ROOT / "src/modules/guild/client/MewrenGuild_Window.lua").read_text(encoding="utf-8")
def extract(body, start, end):
    assert body.count(start) == 1, start
    i = body.index(start)
    return body[i:body.index(end, i)]
registry = extract(SHARED, "G.SHOP_CURRENCIES={", "function G.config(")
journal = extract(BACKEND, "local function currencyShopReady()", "local function readShopLines(")
debit = extract(CONTRIB, "function M.debitShopCurrency(", "function M.creditDonation(")
purchase = extract(BACKEND, "local function purchaseCurrency(", "local function purchase(player")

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

run_lua(r'''
G={tr=function(k)return k end,dayKey=function()return 200 end}
S={};M={};Contributions=M
local rows={}
Store={load=function(key,initial)
 if not rows[key] then rows[key]=initial;initial.seq=0 end
 return rows[key]
end, save=function(key,row)row.seq=row.seq+1 end,
characterKey=function(user)return user end}
local function route(m,user)return m.key end
local function rowFor(saved,user)return saved.characters[user] end
function M.open(m,user)
 return Store.load(m.key,{characters={[user]={username=user,value={available=100}}}}).characters[user].value
end
function M.characterLedgerKey(m,user)return route(m,user)end
local function account(m,user)return M.open(m,user)end
local registry={shopAccounts={}}
local function db()return registry end
''' + registry + debit + journal + purchase + r'''
local guildA={key='guild_A'}
local guildB={key='guild_B'}
local user='Tester'
local state={recipePages=0,researchData=0,guildShopGranted={}}
local provider={reconcileGuildShop=function()
 local totals=S.currencyShopTotals(user)
 for _,spec in pairs(G.SHOP_CURRENCIES) do
  local key=spec.field
  state[key]=state[key]+totals[key]-(state.guildShopGranted[key] or 0)
  state.guildShopGranted[key]=totals[key]
 end
 return state
end,syncClient=function()end}
package.preload['Core/WH_Currency']=function() return provider end
local pages={type='currency.recipePages',id='recipe_pages',count=1,price=10,limit=1}
local research={type='currency.researchData',id='research_data',count=1,price=2,limit=5}
assert(purchaseCurrency({},guildA,user,pages))
assert(state.recipePages==1 and account(guildA,user).available==90)
assert(not purchaseCurrency({},guildB,user,pages))
assert(account(guildB,user).available==100)
for i=1,5 do assert(purchaseCurrency({},guildB,user,research)) end
assert(state.researchData==5 and account(guildB,user).available==90)
assert(not purchaseCurrency({},guildA,user,research))
local row,key=currencyJournal(user)
local token=row.seq+1
row.pending={token=token,day=201,id='recipe_pages',itemType=pages.type,currency='recipePages',count=1,ledgerKey=guildA.key}
Store.save(key,row)
assert(Contributions.debitShopCurrency(guildA,user,10,token))
assert(S.currencyShopTotals(user).recipePages==2)
assert(S.currencyShopTotals(user).recipePages==2 and account(guildA,user).available==80)
row,key=currencyJournal(user)
row.pending={token=row.seq+1,day=201,id='research_data',itemType=research.type,currency='researchData',count=1,ledgerKey=guildA.key}
Store.save(key,row)
assert(S.currencyShopTotals(user).researchData==5 and row.pending==nil)
assert(account(guildA,user).available==80)
package.loaded['Core/WH_Currency']=nil
package.preload['Core/WH_Currency']=nil
assert(not purchaseCurrency({},guildA,user,pages))
assert(account(guildA,user).available==80)
print("PASS currency shop debit, daily limits across guilds, pending proof, unavailable provider")
''')
assert "getTexture(currency.texture)" in WINDOW and "G.tr(currency.name)" in WINDOW
assert "WinterHomeCore/Currency/pages.png" in SHARED and "WinterHomeCore/Currency/research.png" in SHARED
