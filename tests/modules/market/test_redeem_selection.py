"""Regression: restore redeem-code selection before vanilla assigns render indices."""
import ctypes
import ctypes.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
source = (ROOT / 'src/modules/market/client/ui/pages/redeem_code.lua').read_text(encoding='utf-8')
rebuild = source[source.index('function Admin:rebuild()'):source.index('function Admin:refresh()')]

harness = r'''
local Admin = {}
local function tr(key) return key end
local function clock(value) return tostring(value or 0) end
local function getText(key) return key end
local modeKeys = {}
local function button() return {setVisible=function() end} end
local list = {items={},selected=1}
function list:clear() self.items={};self.selected=1 end
-- Match vanilla addItem: itemindex exists immediately; index is assigned only in prerender.
function list:addItem(name,item)
    local entry={text=name,item=item,itemindex=#self.items+1,height=55}
    table.insert(self.items,entry)
    return entry
end
local function prerender()
    if list.selected ~= -1 and list.selected > #list.items then list.selected=#list.items end
    for i,entry in ipairs(list.items) do entry.index=i end
end
local function code(id) return {id=id,code='code-'..tostring(id),mode='shared'} end
local a=setmetatable({list=list,tab='codes',snapshot={codes={code('a'),code('b')}},
    pause=button(),revoke=button(),clone=button(),previous=button(),next=button()}, {__index=Admin})
'''
scenario = r'''
a.selected=a.snapshot.codes[2]
a:rebuild()
prerender() -- old implementation assigns nil, then throws at this comparison
assert(list.selected==2 and a.selected.id=='b')
a.snapshot.codes={code('b'),code('a')}
a:rebuild();prerender()
assert(list.selected==1 and a.selected.id=='b')
a.snapshot.codes={code('a')}
a:rebuild();prerender()
assert(list.selected==-1 and a.selected==nil)
a.snapshot.codes={code('a'),code('b')}
a:rebuild();prerender()
assert(list.selected==-1 and a.selected==nil)
a.snapshot.codes={}
a:rebuild();prerender()
assert(list.selected==-1 and a.selected==nil)
a.tab='templates';a.snapshot.templates={{name='template'}}
a:rebuild();prerender()
assert(list.selected==-1 and a.selected==nil)
'''
lib = ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3')
assert lib, 'Lua runtime unavailable'
lua = ctypes.CDLL(lib)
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
    result = lua.luaL_loadstring(state, (harness + rebuild + scenario).encode('utf-8'))
    if not result:
        result = lua.lua_pcallk(state, 0, -1, 0, 0, None)
    if result:
        raise AssertionError(lua.lua_tolstring(state, -1, None).decode('utf-8'))
finally:
    lua.lua_close(state)
print('Redeem selection regression: OK')
