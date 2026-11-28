"""Regression for the actual leaderboard value formatter and B42 translation calls."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/modules/titles"))
from test_title_align import run_lua

source = (ROOT / "src/modules/leaderboard/client/MewrenLeaderboard_Window.lua").read_text(encoding="utf-8")
start = source.index("local function formatValue(")
end = source.index("local function selfUsername()", start)
formatter = source[start:end]
harness = r"""
local count = 0
local function getText(key)
    assert(key == "IGUI_WinterHome0844_275404a140b6",
        "numeric format/pattern sent to Translator: " .. tostring(key))
    count = count + 1
    return " 厘米"
end
local function text(key, fallback) return getText(key) or fallback end
"""
checks = r"""
for i=1,100 do
    assert(formatValue("centimeters",29) == "29 厘米")
    assert(formatValue("centimeters",29.25) == "29.25 厘米")
    assert(formatValue("centimeters",130) == "130 厘米")
    assert(formatValue("centimeters",0) == "0 厘米")
end
assert(count == 400)
assert(formatValue("kilograms",2500) == "2.50 kg")
"""
run_lua(harness + formatter + checks)
print("PASS: 400 centimeter values, no format/pattern translation calls")
