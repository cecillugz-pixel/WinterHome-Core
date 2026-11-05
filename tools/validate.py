#!/usr/bin/env python3
"""Validate complete Workshop layout, internal imports, resources and NPC contracts."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from audit_integration import ROOT, WORKSHOP, MOD, audit

def validate(output):
    root = ROOT
    mod = root / MOD
    version = (root / "VERSION").read_text().strip()
    failures = []
    def check(value, message):
        if not value:
            failures.append(message)
    info = (mod / "42/mod.info").read_text(encoding="utf-8-sig")
    workshop = (root / WORKSHOP / "workshop.txt").read_text(encoding="utf-8-sig")
    check(re.search(r"^id=Mewren_ActivityCenter$", info, re.M), "Mod ID changed")
    check(re.search(r"^modversion=" + re.escape(version) + "$", info, re.M), "mod.info version mismatch")
    check(re.search(r"^id=3817841960$", workshop, re.M), "Workshop ID changed")
    check(len(list(mod.rglob("mod.info"))) == 1, "Multiple mod registrations")
    for rel in ["42/icon.png", "common/java/Mewren_ActivityCenter_SteamBridge.jar",
                "42/media/MewrenNPC/Stories/index.json", "42/media/MewrenNPC/Stories/wh4_gustav.json",
                "42/media/MewrenNPC/Stories/wh4_mia.json", "common/media/clothing/clothing.xml"]:
        check((mod / rel).is_file(), "Missing preserved resource: " + rel)
    check((root / WORKSHOP / "preview.png").is_file(), "Missing Workshop preview")
    for i in range(1, 35):
        check((mod / ("common/media/textures/MewrenNPC/Portraits/portrait%02d.png" % i)).is_file(), "NPC portrait missing")
    retired = ["common/media/AnimSets/zombie", "common/media/AnimSets/player", "common/media/anims_X/Zombie", "common/media/fileGuidTable.xml",
               "42/media/lua/client/MewrenBandit/Vendor", "42/media/lua/server/MewrenBandit/Vendor",
               "42/media/lua/shared/MewrenBandit/Vendor", "42/media/lua/shared/000_WinterHome_NPC_HitGuard.lua",
               "42/media/lua/shared/MewrenIntegrated/NPC/HitGuard.lua",
               "42/media/lua/shared/MewrenBandit/FixedPost.lua", "42/media/lua/shared/MewrenBandit/NativeShared.lua"]
    for rel in retired:
        check(not (mod / rel).exists(), "Old NPC implementation still present: " + rel)
    modules = {}
    lua_files = sorted(mod.rglob("*.lua"))
    for p in lua_files:
        parts = p.relative_to(mod).parts
        if "lua" in parts:
            index = parts.index("lua")
            module = Path(*parts[index + 2:]).with_suffix("").as_posix()
            modules.setdefault(module, []).append(p)
    for name, paths in modules.items():
        check(not (name.startswith("MewrenBandit/") and len(paths) > 1), "Duplicate NPC module: " + name)
    for p in lua_files:
        text = p.read_text(encoding="utf-8-sig")
        for name in re.findall(r"\brequire\s*\(?\s*[\"']([^\"']+)[\"']", text):
            if name.startswith(("Mewren", "KnoxGamble", "WinterHome/")):
                check(name in modules, str(p.relative_to(mod)) + " requires missing " + name)
        if "MewrenBandit" in p.parts:
            for pattern in [r"Hook\s*\.\s*WeaponHitCharacter", r"Events\.OnWeaponHitCharacter\.Add",
                            r"setHealth\s*\(", r"setInvulnerable\s*\(", r"setNoDamage\s*\(",
                            r"setAvoidDamage\s*\(", r"getZombieList\s*\(", "MCBandit", "MCZombie",
                            "WinterHomeNPCNative", "VirtualZombieManager", "addZombiesInOutfit"]:
                check(not re.search(pattern, text), "Retired NPC behavior in " + str(p.relative_to(mod)) + ": " + pattern)
    renderer = (mod / "42/media/lua/client/MewrenBandit/StationaryRenderer.lua").read_text(encoding="utf-8-sig")
    check("ISUI3DModel:new" in renderer and "Events.OnPreUIDraw.Add" in renderer,
          "Stationary renderer must use the accepted UI overlay model")
    for forbidden in ["IsoPlayer.new", "IsoMannequin.new", "getStaticMovingObjects",
                      "getLocalTemporaryObjects", "hasActiveModel", "addToWorld()"]:
        check(forbidden not in renderer, "Stationary renderer still uses rejected character lifecycle: " + forbidden)
    for p in mod.rglob("*.json"):
        try:
            json.loads(p.read_text(encoding="utf-8-sig"))
        except (ValueError, UnicodeError) as error:
            failures.append(str(p.relative_to(mod)) + ": " + str(error))
    for p in mod.rglob("*.xml"):
        try:
            ET.parse(p)
        except ET.ParseError as error:
            failures.append(str(p.relative_to(mod)) + ": " + str(error))
    bridge = mod / "common/java/Mewren_ActivityCenter_SteamBridge.jar"
    with zipfile.ZipFile(bridge) as z:
        check(z.testzip() is None, "SteamBridge CRC mismatch")
    integrity = audit(root)
    check(integrity["passed"], "Non-NPC baseline files changed: " + str(integrity["unexpected_changes"]))
    output.mkdir(parents=True, exist_ok=True)
    (output / "integration-audit.json").write_text(json.dumps(integrity, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    check('N.VERSION="' + version + '-stationary"' in (mod / "42/media/lua/shared/MewrenBandit/API.lua").read_text(), "NPC runtime version mismatch")
    result = {"version": version, "lua_files": len(lua_files), "json_files": len(list(mod.rglob("*.json"))),
              "xml_files": len(list(mod.rglob("*.xml"))), "bridge_sha256": hashlib.sha256(bridge.read_bytes()).hexdigest(),
              "static_failures": failures, "native_game_tested": False}
    if not failures:
        suite = root / "02_Maintainer/Validation/Stationary/run_checks.py"
        proc = subprocess.run([sys.executable, str(suite), str(root), "--output", str(output / "contracts")])
        result["contract_exit_code"] = proc.returncode
        if proc.returncode:
            failures.append("NPC contract or Lua syntax checks failed")
    if not failures:
        progression = subprocess.run([shutil.which("texlua") or shutil.which("lua") or "texlua", str(root / "02_Maintainer/Validation/Progression/contracts.lua"), str(root)], capture_output=True, text=True)
        (output / "progression-contracts.log").write_text(progression.stdout + progression.stderr, encoding="utf-8")
        result["progression_contract_exit_code"] = progression.returncode
        check(progression.returncode == 0, "Progression contracts failed; see progression-contracts.log")
    if not failures:
        actual_config = subprocess.run([shutil.which("texlua") or shutil.which("lua") or "texlua", str(root / "02_Maintainer/Validation/Progression/config_contract.lua"), str(root)], capture_output=True, text=True)
        (output / "supplied-config-contract.log").write_text(actual_config.stdout+actual_config.stderr,encoding="utf-8")
        result["supplied_config_exit_code"]=actual_config.returncode
        check(actual_config.returncode==0,"Supplied task configuration validation failed")
    if not failures:
        bootstrap = subprocess.run([shutil.which("texlua") or shutil.which("lua") or "texlua", str(root / "02_Maintainer/Validation/Progression/bootstrap_contract.lua"), str(root)], capture_output=True, text=True)
        (output / "bootstrap-contract.log").write_text(bootstrap.stdout+bootstrap.stderr,encoding="utf-8")
        result["bootstrap_exit_code"]=bootstrap.returncode
        check(bootstrap.returncode==0,"Workshop automatic configuration bootstrap failed")
    if not failures:
        for name in ("guild_contract", "ui_contract", "progression_config_contract", "native_profile_contract", "loading_contract", "admin_titles_contract", "performance_contract", "contribution_recovery_contract", "contribution_login_contract", "character_donation_contract", "cross_ledger_recovery_contract"):
            contract = subprocess.run([shutil.which("texlua") or shutil.which("lua") or "texlua", str(root / ("02_Maintainer/Validation/Progression/" + name + ".lua")), str(root)], capture_output=True, text=True)
            (output / (name + ".log")).write_text(contract.stdout + contract.stderr, encoding="utf-8")
            result[name + "_exit_code"] = contract.returncode
            check(contract.returncode == 0, name + " failed; see its log")
    if not failures:
        node = shutil.which("node")
        check(node is not None, "Node.js is required for offline recovery validation")
        if node:
            generated = output / "automatic-character-plan.json"
            for name, extra in (("character-recovery.test.cjs", []), ("automatic-recovery.test.cjs", [str(generated)])):
                proc = subprocess.run([node, str(root / "02_Maintainer/Recovery" / name), *extra], capture_output=True, text=True)
                (output / (name + ".log")).write_text(proc.stdout + proc.stderr, encoding="utf-8")
                check(proc.returncode == 0, name + " failed")
            if not failures:
                for suffix in ("", ".independent.json"):
                    proc = subprocess.run([shutil.which("texlua") or shutil.which("lua") or "texlua", str(root / "02_Maintainer/Validation/Progression/cross_ledger_recovery_contract.lua"), str(root), str(generated) + suffix], capture_output=True, text=True)
                    (output / ("automatic-import" + ("-independent" if suffix else "") + ".log")).write_text(proc.stdout + proc.stderr, encoding="utf-8")
                    check(proc.returncode == 0, "Generated automatic character import failed: " + suffix)
    result["passed"] = not failures
    (output / "validation-summary.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return result["passed"]

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=None)
    args = parser.parse_args()
    directory = args.output.resolve() if args.output else Path(tempfile.mkdtemp(prefix="winterhome-checks-"))
    raise SystemExit(0 if validate(directory) else 1)
