import ctypes, sys
from pathlib import Path
lib=ctypes.CDLL('liblua5.4.so.0')
lib.luaL_newstate.restype=ctypes.c_void_p
lib.luaL_openlibs.argtypes=[ctypes.c_void_p]
lib.luaL_loadfilex.argtypes=[ctypes.c_void_p,ctypes.c_char_p,ctypes.c_char_p]
lib.lua_pcallk.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_longlong,ctypes.c_void_p]
lib.lua_tolstring.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p];lib.lua_tolstring.restype=ctypes.c_char_p
lib.lua_settop.argtypes=[ctypes.c_void_p,ctypes.c_int]
L=lib.luaL_newstate();lib.luaL_openlibs(L)
files=[p for p in Path('work').rglob('*.lua') if 'Contents' in p.parts]
for p in files:
    code=lib.luaL_loadfilex(L,str(p).encode(),None)
    if code: raise RuntimeError(lib.lua_tolstring(L,-1,None).decode())
    lib.lua_settop(L,0)
print(f'Lua 5.4 syntax: {len(files)} files passed')
if len(sys.argv)>1:
    e=lib.luaL_loadfilex(L,sys.argv[1].encode(),None) or lib.lua_pcallk(L,0,-1,0,0,None)
    if e: raise RuntimeError(lib.lua_tolstring(L,-1,None).decode())
