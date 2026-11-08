"""Ensure market test release changes only the declared runtime files."""
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
PREVIOUS = ROOT / "docs/release-0.9.12-manifest.json"
CURRENT = ROOT / "docs/release-0.9.13-manifest.json"
PREFIX = "01_Workshop_Upload_Mewren_ActivityCenter/"
ALLOWED = {
    PREFIX + "Contents/mods/Mewren_ActivityCenter/42/mod.info",
    PREFIX + "Contents/mods/Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/trade_service.lua",
    PREFIX + "Contents/mods/Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/command_router.lua",
}


class MarketReleaseAllowlist(unittest.TestCase):
    def test_exactly_three_runtime_files_changed(self):
        old = json.loads(PREVIOUS.read_text(encoding="utf-8"))
        new = json.loads(CURRENT.read_text(encoding="utf-8"))
        self.assertEqual(old["version"], "0.9.12")
        self.assertEqual(new["version"], "0.9.13")
        old_by_path = {x["path"]: (x["bytes"], x["sha256"]) for x in old["files"]}
        new_by_path = {x["path"]: (x["bytes"], x["sha256"]) for x in new["files"]}
        self.assertEqual(len(old_by_path), 1448)
        self.assertEqual(set(old_by_path), set(new_by_path))
        changes = {p for p in old_by_path if old_by_path[p] != new_by_path[p]}
        self.assertEqual(changes, ALLOWED)

    def test_release_path_mapping_remains_identical(self):
        data = json.loads((ROOT / "config/build/path-map.json").read_text(encoding="utf-8"))
        self.assertEqual(data["version"], "0.9.13")
        self.assertEqual(len(data["entries"]), 1448)
        targets = [PREFIX + x["output"] for x in data["entries"]]
        self.assertEqual(len(targets), len(set(targets)))
        self.assertEqual(set(targets), {x["path"] for x in json.loads(CURRENT.read_text())["files"]})


if __name__ == "__main__":
    unittest.main()
