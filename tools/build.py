#!/usr/bin/env python3
"""Build Workshop and complete source ZIP from the organized repository."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import zipfile
from validate import ROOT, load_mapping, validate

IGNORED = {".git", "dist", "work", "__pycache__", ".winterhome-patch-backups"}

def put_zip(archive, files):
    records = []
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as out:
        for internal, file in files:
            data = file.read_bytes()
            obj = zipfile.ZipInfo(internal, date_time=(2026, 11, 1, 0, 0, 0))
            obj.create_system = 3
            obj.external_attr = 0o100644 << 16
            obj.compress_type = zipfile.ZIP_DEFLATED
            out.writestr(obj, data)
            records.append({"path": internal, "bytes": len(data),
                            "sha256": hashlib.sha256(data).hexdigest()})
    with zipfile.ZipFile(archive) as check:
        if check.testzip() is not None or len(check.infolist()) != len(records):
            raise RuntimeError("ZIP verification failed: " + str(archive))
    return records

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--output", type=Path, default=ROOT / "dist")
    args = ap.parse_args()
    output = args.output.resolve()
    if output == ROOT or output.is_relative_to(ROOT / "src") or output.is_relative_to(ROOT / "assets"):
        raise SystemExit("Build output cannot overwrite the repository sources")
    output.mkdir(parents=True, exist_ok=True)
    if not validate(output / "validation"):
        raise SystemExit("Validation failed; release not created")
    version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    try:
        commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        dirty = bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True).strip())
    except (OSError, subprocess.CalledProcessError):
        commit, dirty = None, True
    workshop = sorted((dest, ROOT / source) for source, dest in load_mapping())
    all_repo = sorted(p for p in ROOT.rglob("*") if p.is_file()
                      and not any(part in IGNORED for part in p.relative_to(ROOT).parts)
                      and not p.is_relative_to(output) and p.suffix not in (".pyc", ".pyo"))
    definitions = [
        ("WinterHome_Workshop_v" + version,
         [(("WinterHome_Workshop_v" + version) + "/" + dest, src) for dest, src in workshop]),
        ("WinterHome_Integrated_v" + version,
         [(("WinterHome_Integrated_v" + version) + "/" + p.relative_to(ROOT).as_posix(), p)
          for p in all_repo]),
    ]
    checksums = []
    for name, listing in definitions:
        archive = output / (name + ".zip")
        records = put_zip(archive, listing)
        sha = hashlib.sha256(archive.read_bytes()).hexdigest()
        manifest = {"version": version, "source_commit": commit,
                    "source_has_uncommitted_changes": dirty, "archive": archive.name,
                    "sha256": sha, "archive_bytes": archive.stat().st_size, "files": records,
                    "native_game_tested": False, "steam_published": False}
        (output / (name + ".manifest.json")).write_text(
            json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        checksums.append(sha + "  " + archive.name)
        print(archive, "files=", len(records), "sha256=", sha)
    (output / "SHA256SUMS.txt").write_text("\n".join(checksums) + "\n", encoding="utf-8")

if __name__ == "__main__":
    main()
