#!/usr/bin/env python3
"""Materialize the audited runtime subset from two source checkouts and run its Lua tests."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
CORE = HERE.parents[1]
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--weapons", type=Path, required=True)
    parser.add_argument("--lua", default="lua")
    args = parser.parse_args()
    roots = {"WinterHome-Core": CORE, "WinterHome-Weapons": args.weapons.resolve()}
    with tempfile.TemporaryDirectory(prefix="winterhome-stage5-") as tmp:
        target = Path(tmp)
        for entry in json.loads((HERE / "source-map.json").read_text(encoding="utf-8")):
            src = roots[entry["repository"]] / entry["source"]
            dst = target / entry["output"]
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)
        shutil.copyfile(CORE / "docs/audits/stage5-r4/DEPLOY_AND_SMOKE_CHECKLIST.md", target / "DEPLOY_AND_SMOKE_CHECKLIST.md")
        (target / "tests").mkdir()
        for test in sorted(HERE.glob("test_*.lua")):
            shutil.copyfile(test, target / "tests" / test.name)
            subprocess.run([args.lua, str(target / "tests" / test.name)], cwd=target, check=True)
if __name__ == "__main__":
    main()
