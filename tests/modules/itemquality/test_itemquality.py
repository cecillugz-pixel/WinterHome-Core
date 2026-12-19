"""Run the isolated item-quality contract as part of tools/check.py."""
import ctypes
import ctypes.util
import hashlib
import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]

# Require the two compatibility modules in actual Workshop output, not just in source.
mapping = json.loads((ROOT / "config/build/path-map.json").read_text(encoding="utf-8"))
by_output = {row["output"]: row["source"] for row in mapping["entries"]}
manifest = json.loads((ROOT / "docs" / ("release-" + mapping["version"] + "-current-manifest.json")).read_text(encoding="utf-8"))
by_manifest = {row["path"]: row for row in manifest["files"]}
for scope, old, new in (("shared", "ItemQuality", "WH_ItemMeta"),
                        ("client", "InventoryNameTint", "WH_ItemTint")):
    prefix = "Contents/mods/Mewren_ActivityCenter/42/media/lua/" + scope + "/"
    old_output = prefix + "WinterHomeItemQuality/" + old + ".lua"
    new_output = prefix + "Core/" + new + ".lua"
    raw = (ROOT / by_output[old_output]).read_bytes()
    assert new_output in by_output and ('return require "Core/' + new + '"').encode() in raw
    record = by_manifest["01_Workshop_Upload_Mewren_ActivityCenter/" + old_output]
    assert record["bytes"] == len(raw) and record["sha256"] == hashlib.sha256(raw).hexdigest()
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
