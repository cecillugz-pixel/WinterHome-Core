#!/usr/bin/env python3
"""Validate the synchronized release snapshot without game-runtime claims."""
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
WORKSHOP = '01_Workshop_Upload_Mewren_ActivityCenter'
MOD = WORKSHOP + '/Contents/mods/Mewren_ActivityCenter'

def validate(output):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True)
    version = (ROOT / 'VERSION').read_text(encoding='utf-8').strip()
    manifest = json.loads((ROOT / ('docs/release-' + version + '-manifest.json')).read_text(encoding='utf-8'))
    expected = {r['path']: r['sha256'] for r in manifest['files']}
    current = {p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
               for p in (ROOT / WORKSHOP).rglob('*') if p.is_file()}
    failures = []
    for p in sorted(expected.keys() | current.keys()):
        if expected.get(p) != current.get(p): failures.append('Release snapshot mismatch: ' + p)
    info = (ROOT / MOD / '42/mod.info').read_text(encoding='utf-8-sig')
    workshop = (ROOT / WORKSHOP / 'workshop.txt').read_text(encoding='utf-8-sig')
    for pattern, body, label in [
        (r'^id=Mewren_ActivityCenter$', info, 'Mod ID'),
        (r'^modversion=' + re.escape(version) + '$', info, 'version'),
        (r'^id=3817841960$', workshop, 'Workshop ID')]:
        if not re.search(pattern, body, re.M): failures.append(label + ' mismatch')
    mod = ROOT / MOD
    for p in mod.rglob('*.json'):
        try: json.loads(p.read_text(encoding='utf-8-sig'))
        except (ValueError, UnicodeError) as e: failures.append(str(p.relative_to(ROOT)) + ': ' + str(e))
    for p in mod.rglob('*.xml'):
        try: ET.parse(p)
        except ET.ParseError as e: failures.append(str(p.relative_to(ROOT)) + ': ' + str(e))
    for p in mod.rglob('*.jar'):
        with zipfile.ZipFile(p) as z:
            if z.testzip(): failures.append('JAR CRC: ' + str(p.relative_to(ROOT)))
    lua_files = sorted(mod.rglob('*.lua'))
    syntax = {'state': 'skipped', 'reason': 'Lua 5.3/5.4 shared library unavailable'}
    library = ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3')
    if library:
        lib = ctypes.CDLL(library)
        lib.luaL_newstate.restype = ctypes.c_void_p
        lib.luaL_loadfilex.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
        lib.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
        lib.lua_tolstring.restype = ctypes.c_char_p
        lib.lua_settop.argtypes = [ctypes.c_void_p, ctypes.c_int]
        lib.lua_close.argtypes = [ctypes.c_void_p]
        state = lib.luaL_newstate()
        lua_failures = 0
        try:
            for p in lua_files:
                if lib.luaL_loadfilex(state, str(p).encode(), None):
                    lua_failures += 1
                    failures.append(lib.lua_tolstring(state, -1, None).decode('utf-8', errors='replace'))
                lib.lua_settop(state, 0)
        finally: lib.lua_close(state)
        syntax = {'state': 'passed' if not lua_failures else 'failed', 'files': len(lua_files)}
    result = {'version': version, 'workshop_files': len(current), 'lua_files': len(lua_files),
              'lua_syntax': syntax, 'snapshot_matches': current == expected, 'failures': failures,
              'passed': not failures, 'native_game_tested': False, 'steam_published': False}
    (output / 'validation-summary.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return result['passed']

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=None)
    args = parser.parse_args()
    raise SystemExit(0 if validate(args.output or Path(tempfile.mkdtemp(prefix='winterhome-checks-'))) else 1)
