"""Run the isolated item-quality contract as part of tools/check.py."""
import ctypes
import ctypes.util
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
library = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
if not library:
    raise SystemExit("Lua 5.3/5.4 required for itemquality contracts")
lib = ctypes.CDLL(library)
lib.luaL_newstate.restype = ctypes.c_void_p
for name in ("luaL_openlibs", "lua_close"):
    getattr(lib, name).argtypes = [ctypes.c_void_p]
lib.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
lib.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_ssize_t, ctypes.c_void_p]
lib.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
lib.lua_tolstring.restype = ctypes.c_char_p
os.chdir(ROOT)
state = lib.luaL_newstate()
try:
    lib.luaL_openlibs(state)
    status = lib.luaL_loadstring(state, b'unpack=table.unpack; dofile("tests/modules/itemquality/contracts.lua")')
    if not status:
        status = lib.lua_pcallk(state, 0, 0, 0, 0, None)
    if status:
        raise AssertionError(lib.lua_tolstring(state, -1, None).decode("utf-8"))
finally:
    lib.lua_close(state)
