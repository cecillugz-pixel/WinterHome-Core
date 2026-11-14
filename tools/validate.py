#!/usr/bin/env python3
"""Validate organized source against the frozen, byte-exact B42 Workshop release."""
import argparse
import ctypes
import ctypes.util
import hashlib
import json
from pathlib import Path
import re
import tempfile
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[1]
WORKSHOP = "01_Workshop_Upload_Mewren_ActivityCenter"
MOD = "Contents/mods/Mewren_ActivityCenter"
MAP_FILE = ROOT / "config/build/path-map.json"
OWNED_ROOTS = ("src", "assets", "third_party")
CONFIG_OWNED = ("game", "workshop", "defaults", "content", "translations")

def load_mapping():
    mapping = json.loads(MAP_FILE.read_text(encoding="utf-8"))
    if mapping.get("schema") not in (1, 2) or not isinstance(mapping.get("entries"), list):
        raise ValueError("Unsupported path-map schema")
    if mapping.get("version") != (ROOT / "VERSION").read_text(encoding="utf-8").strip():
        raise ValueError("Release version does not match path-map version")
    rows, sources, outputs = [], set(), set()
    for row in mapping["entries"]:
        source, output = row["source"], row["output"]
        for path in (source, output):
            parts = Path(path).parts
            if not parts or Path(path).is_absolute() or ".." in parts or "." in parts or "\\" in path:
                raise ValueError("Unsafe path: " + path)
        if output in outputs:
            raise ValueError("Duplicate workshop output: " + output)
        if not source.startswith(("src/", "assets/", "config/", "third_party/")):
            raise ValueError("Source outside managed directories: " + source)
        if not output.startswith(MOD + "/") and output not in ("workshop.txt", "preview.png"):
            raise ValueError("Output outside Workshop: " + output)
        sources.add(source)
        outputs.add(output)
        rows.append((source, output))
    return rows

def source_files():
    found = set()
    for folder in OWNED_ROOTS:
        directory = ROOT / folder
        if directory.is_dir():
            found.update(p.relative_to(ROOT).as_posix() for p in directory.rglob("*") if p.is_file())
    config = ROOT / "config"
    for folder in CONFIG_OWNED:
        directory = config / folder
        if directory.is_dir():
            found.update(p.relative_to(ROOT).as_posix() for p in directory.rglob("*") if p.is_file())
    return found

def validate(output):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True)
    failures = []
    syntax = {"state": "skipped", "reason": "Lua 5.3/5.4 shared library unavailable"}
    version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    try:
        rows = load_mapping()
    except (ValueError, KeyError, OSError) as exc:
        failures.append("Invalid path-map: " + str(exc))
        rows = []
    manifest_file = ROOT / "docs" / ("release-" + version + "-current-manifest.json")
    if not manifest_file.exists():
        manifest_file = ROOT / "docs" / ("release-" + version + "-manifest.json")
    try:
        release = json.loads(manifest_file.read_text(encoding="utf-8"))
        expected = {row["path"]: row["sha256"] for row in release["files"]}
        expected_size = {row["path"]: row["bytes"] for row in release["files"]}
        if len(expected) != len(release["files"]):
            failures.append("Duplicate manifest path")
    except (OSError, ValueError, KeyError) as exc:
        expected, expected_size = {}, {}
        failures.append("Invalid release manifest: " + str(exc))

    sources = {s for s, _ in rows}
    leftovers = source_files() - sources
    for p in sorted(leftovers):
        failures.append("Unmapped managed source: " + p)
    actual, lua_files = {}, []
    for src, dest in rows:
        path = ROOT / src
        if not path.is_file() or path.is_symlink():
            failures.append("Missing or linked source: " + src)
            continue
        raw = path.read_bytes()
        target = WORKSHOP + "/" + dest
        actual[target] = hashlib.sha256(raw).hexdigest()
        if target in expected_size and len(raw) != expected_size[target]:
            failures.append("Size mismatch: " + target)
        if dest.endswith(".lua"): lua_files.append(path)
        if dest.endswith(".json"):
            try: json.loads(raw.decode("utf-8-sig"))
            except (ValueError, UnicodeError) as exc: failures.append("JSON " + dest + ": " + str(exc))
        if dest.endswith(".xml"):
            try: ET.fromstring(raw)
            except ET.ParseError as exc: failures.append("XML " + dest + ": " + str(exc))
        if dest.endswith(".jar"):
            try:
                with zipfile.ZipFile(path) as jar:
                    if jar.testzip() is not None: failures.append("JAR CRC: " + dest)
            except (zipfile.BadZipFile, OSError) as exc: failures.append("JAR " + dest + ": " + str(exc))
    for p in sorted(expected.keys() | actual.keys()):
        if expected.get(p) != actual.get(p):
            failures.append("Release snapshot mismatch: " + p)

    by_dest = {dest: ROOT / src for src, dest in rows}
    info = by_dest.get(MOD + "/42/mod.info")
    workshop = by_dest.get("workshop.txt")
    if info is None or workshop is None:
        failures.append("mod.info or workshop.txt absent from output map")
    else:
        info_text = info.read_text(encoding="utf-8-sig")
        shop_text = workshop.read_text(encoding="utf-8-sig")
        for pattern, body, label in (
            (r"^id=Mewren_ActivityCenter$", info_text, "Mod ID"),
            (r"^modversion=" + re.escape(version) + r"$", info_text, "modversion"),
            (r"^id=3817841960$", shop_text, "Workshop ID"),
        ):
            if not re.search(pattern, body, re.M): failures.append(label + " mismatch")

    library = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    if library:
        lib = ctypes.CDLL(library)
        lib.luaL_newstate.restype = ctypes.c_void_p
        lib.luaL_loadfilex.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
        lib.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
        lib.lua_tolstring.restype = ctypes.c_char_p
        lib.lua_settop.argtypes = [ctypes.c_void_p, ctypes.c_int]
        lib.lua_close.argtypes = [ctypes.c_void_p]
        state = lib.luaL_newstate()
        syntax_failures = 0
        try:
            for path in lua_files:
                if lib.luaL_loadfilex(state, str(path).encode(), None):
                    syntax_failures += 1
                    failures.append("Lua syntax: " + str(path.relative_to(ROOT)) + " " +
                                    lib.lua_tolstring(state, -1, None).decode("utf-8", errors="replace"))
                lib.lua_settop(state, 0)
        finally:
            lib.lua_close(state)
        syntax = {"state": "passed" if not syntax_failures else "failed", "files": len(lua_files)}
    report = {"version": version, "workshop_files": len(rows), "lua_files": len(lua_files),
              "lua_syntax": syntax, "snapshot_matches": actual == expected,
              "unmapped_sources": len(leftovers), "failures": failures,
              "passed": not failures, "native_game_tested": False, "steam_published": False}
    (output / "validation-summary.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False))
    return report["passed"]

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--output", type=Path, default=None)
    args = ap.parse_args()
    raise SystemExit(0 if validate(args.output or Path(tempfile.mkdtemp(prefix="winterhome-checks-"))) else 1)
