"""Exercise the actual leaderboard server in the isolated Lua runner."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/modules/titles"))
from test_title_align import run_lua

fixture = Path(__file__).with_name("fishing_contracts.lua")
run_lua("ROOT = " + repr(str(ROOT)) + "\n" + fixture.read_text(encoding="utf-8"))
