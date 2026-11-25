"""Offline identity and deletion of the old renderer; not native API acceptance."""
from pathlib import Path
import sys, json
ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/modules/titles"))
from test_title_align import run_lua
npc = ROOT / "src/modules/npc"
mapping = json.loads((ROOT / "config/build/path-map.json").read_text(encoding="utf-8"))
assert not (npc / "client/StationaryRenderer.lua").exists()
assert not any("StationaryRenderer.lua" in row["source"] for row in mapping["entries"])
assert "getLocalTemporaryObjects" not in (npc / "server/WorldCarrier.lua").read_text()
server = (npc / "server/StationaryServer.lua").read_text()
assert 'not object and d.worldCarrierVersion==Anchor.VERSION' in server
run_lua("ROOT = " + repr(str(ROOT)) + "\n" + Path(__file__).with_name("world_carrier.lua").read_text(encoding="utf-8"))
