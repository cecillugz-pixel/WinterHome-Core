#!/usr/bin/env python3
"""Check this NPC replacement against the supplied complete Hotfix2 baseline."""
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKSHOP = "01_Workshop_Upload_Mewren_ActivityCenter"
MOD = WORKSHOP + "/Contents/mods/Mewren_ActivityCenter/"
BASELINE = ROOT / "02_Maintainer/history/v0.8.57/baseline_manifest.json"
NPC_SOUNDS = {"bandits_weapon_stuck.ogg", "male_breath.ogg", "female_breath.ogg",
              *("zs_hit%d.wav" % i for i in range(1, 4)),
              *("zs_miss%d.wav" % i for i in range(1, 9))}

def allowed(path):
    if not path.startswith(MOD):
        return False
    rel = path[len(MOD):]
    approved = json.loads((ROOT / '02_Maintainer/Validation/progression_changed_paths.json').read_text()) if (ROOT / '02_Maintainer/Validation/progression_changed_paths.json').exists() else []
    if path in approved:
        return True
    return any(rel.startswith("42/media/lua/" + role + "/MewrenBandit/") for role in ("client", "server", "shared")) or rel in {
        "42/mod.info", "42/media/lua/client/00_MewrenBanditClient.lua",
        "42/media/lua/server/00_MewrenBanditServer.lua", "42/media/lua/shared/00_MewrenBandit.lua",
        "42/media/lua/shared/000_WinterHome_NPC_HitGuard.lua",
        "42/media/lua/shared/MewrenIntegrated/NPC/HitGuard.lua",
        "42/media/lua/client/MewrenActivity/Journal/MAC_NPCDialogue.lua",
        "42/media/lua/shared/MewrenCasino_PackageFingerprint.lua",
        "common/media/lua/shared/MewrenCasino_PackageFingerprint.lua",
        "42/media/scripts/MewrenBandit_Effects.txt", "common/media/fileGuidTable.xml",
        "common/NPC_THIRD_PARTY_BANDITS.md",
    } or (rel.startswith("common/media/AnimSets/") and rel.endswith(".xml")) or rel.startswith("common/media/anims_X/Zombie/") or (
        rel.startswith("common/media/sound/") and Path(rel).name in NPC_SOUNDS)

def audit(root=ROOT):
    baseline = json.loads((root / BASELINE.relative_to(ROOT)).read_text(encoding="utf-8"))
    preserved, modified, removed, unexpected = [], [], [], []
    for row in baseline:
        path = row["path"]
        if not path.startswith(WORKSHOP + "/"):
            continue
        p = root / path
        sha = hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
        if sha == row["sha256"]:
            preserved.append(path)
        elif allowed(path):
            (modified if p.is_file() else removed).append(path)
        else:
            unexpected.append(path)
    original = {r["path"] for r in baseline}
    added = sorted(p.relative_to(root).as_posix() for p in (root / WORKSHOP).rglob("*")
                   if p.is_file() and p.relative_to(root).as_posix() not in original)
    return {"baseline": "v0.8.57 Hotfix2 supplied split ZIP", "preserved_count": len(preserved),
            "modified_count": len(modified), "removed_count": len(removed), "added_count": len(added),
            "unexpected_changes": unexpected, "modified": modified, "removed": removed, "added": added,
            "preserved": preserved, "passed": not unexpected}

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    report = audit()
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print({k: v for k, v in report.items() if not isinstance(v, list)})
    if report["unexpected_changes"]:
        print("Unexpected changes:", *report["unexpected_changes"], sep="\n")
    raise SystemExit(0 if report["passed"] else 1)
