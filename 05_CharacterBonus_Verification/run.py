import ctypes,sys
l=ctypes.CDLL('liblua5.4.so.0');l.luaL_newstate.restype=ctypes.c_void_p;l.luaL_openlibs.argtypes=[ctypes.c_void_p];l.luaL_loadfilex.argtypes=[ctypes.c_void_p,ctypes.c_char_p,ctypes.c_char_p];l.lua_pcallk.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_longlong,ctypes.c_void_p];l.lua_tolstring.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p];l.lua_tolstring.restype=ctypes.c_char_p
s=l.luaL_newstate();l.luaL_openlibs(s)
if l.luaL_loadfilex(s,sys.argv[1].encode(),None)or l.lua_pcallk(s,0,-1,0,0,None):raise RuntimeError(l.lua_tolstring(s,-1,None).decode())
