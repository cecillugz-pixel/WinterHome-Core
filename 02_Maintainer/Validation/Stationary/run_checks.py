#!/usr/bin/env python3
"""Offline validation only. Requires Python3 and Lua 5.3+ or LuaTeX; no game install."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("root", type=Path, help="code package root or complete project root")
parser.add_argument("--output", type=Path, help="directory for current-run results")
parser.add_argument("--lua", help="Lua/LuaTeX executable (auto-detected by default)")
args = parser.parse_args()
root = args.root.resolve()
here = Path(__file__).resolve().parent
media = root / "mod_source"
if not media.is_dir():
    media = root / "01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter"
if not media.is_dir():
    raise SystemExit("Cannot find mod_source or original full-project mod path")
lua = args.lua or shutil.which("luatex") or shutil.which("lua5.3") or shutil.which("lua5.4") or shutil.which("lua")
if not lua:
    raise SystemExit("Lua 5.3+ or LuaTeX is required for these offline checks")
lua_command = [lua, "--luaonly"] if "tex" in Path(lua).name else [lua]
out = args.output.resolve() if args.output else Path(tempfile.mkdtemp(prefix="winterhome-stationary-checks-"))
out.mkdir(parents=True, exist_ok=True)
files = sorted(media.rglob("*.lua"))
syntax = out / "syntax_current_run.lua"
syntax.write_text("local files=" + "{" + ",".join(json.dumps(str(p), ensure_ascii=False) for p in files)
                  + "}\nfor _,file in ipairs(files) do assert(loadfile(file)) end\n"
                  + 'print("PASS syntax files="..#files)\n', encoding="utf-8")
cases = [("server", [str(here / "stationary_contract.lua"), str(root), "server"]),
         ("client", [str(here / "stationary_contract.lua"), str(root), "client"]),
         ("appearance", [str(here / "stationary_appearance_contract.lua"), str(root)]),
         ("special_kills", [str(here / "special_kill_contract.lua"), str(root)]),
         ("syntax", [str(syntax)])]
results = []
failure_probe = out / "intentional_failure.lua"
failure_probe.write_text('error("intentional runner failure probe")\n', encoding="utf-8")
failure_result = subprocess.run([*lua_command, str(here / "run_lua_check.lua"), str(failure_probe)],
                                cwd=root, capture_output=True, text=True)
failure_ok = failure_result.returncode != 0
results.append({"name": "runner_rejects_failure", "exit_code": failure_result.returncode, "passed": failure_ok,
                "expected_failure_probe": True})
print(("PASS " if failure_ok else "FAIL ") + "runner_rejects_failure")
for name, argv in cases:
    result = subprocess.run([*lua_command, str(here / "run_lua_check.lua"), *argv],
                            cwd=root, capture_output=True, text=True)
    log = result.stdout + result.stderr
    (out / (name + ".log")).write_text(log, encoding="utf-8")
    marker = "PASS syntax files=" if name == "syntax" else "PASS total="
    passed = result.returncode == 0 and marker in result.stdout
    results.append({"name": name, "exit_code": result.returncode, "passed": passed})
    print(("PASS " if passed else "FAIL ") + name)
    if not passed:
        print(log)
summary = {"root": str(root), "lua_files_parsed": len(files), "checks": results,
           "native_rendering_tested": False, "real_multiplayer_tested": False}
(out / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print("Results:", out)
raise SystemExit(0 if all(r["passed"] for r in results) else 1)
