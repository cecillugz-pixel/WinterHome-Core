#!/usr/bin/env python3
"""Build complete integrated and Steam Workshop ZIPs from this repository."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import zipfile
from validate import ROOT, WORKSHOP, validate

EXCLUDED = {".git", "dist", "work", "__pycache__", ".winterhome-patch-backups"}

def files_under(path):
    return sorted(p for p in path.rglob("*") if p.is_file()
                  and not any(part in EXCLUDED for part in p.relative_to(ROOT).parts)
                  and p.suffix not in {".pyc", ".pyo"})

def write_zip(archive, sources, source_root, folder):
    records = []
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as out:
        for p in sources:
            relative = p.relative_to(source_root).as_posix()
            data = p.read_bytes()
            entry = zipfile.ZipInfo(folder + "/" + relative, date_time=(2026, 11, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            entry.compress_type = zipfile.ZIP_DEFLATED
            out.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
            records.append({"path": relative, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
    with zipfile.ZipFile(archive) as check:
        if check.testzip() is not None:
            raise RuntimeError("ZIP CRC verification failed: " + str(archive))
        if len(check.infolist()) != len(records):
            raise RuntimeError("ZIP entry count mismatch")
    return records

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    output = args.output.resolve()
    if output == ROOT or output.is_relative_to(ROOT / WORKSHOP):
        raise SystemExit("Build output must be outside Workshop source")
    output.mkdir(parents=True, exist_ok=True)
    if not validate(output / "validation"):
        raise SystemExit("Validation failed; no release ZIP was created")
    version = (ROOT / "VERSION").read_text().strip()
    try:
        commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True, stderr=subprocess.DEVNULL).strip()
        dirty = bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True).strip())
    except (OSError, subprocess.CalledProcessError):
        commit, dirty = None, True  # A downloaded ZIP has no Git metadata.
    definitions = [
        ("WinterHome_Workshop_v" + version, ROOT / WORKSHOP),
        ("WinterHome_Integrated_v" + version, ROOT),
    ]
    checksums = []
    for name, source in definitions:
        archive = output / (name + ".zip")
        sources = [p for p in files_under(source) if not p.is_relative_to(output)]
        records = write_zip(archive, sources, source, name)
        sha = hashlib.sha256(archive.read_bytes()).hexdigest()
        metadata = {"version": version, "source_commit": commit, "source_has_uncommitted_changes": dirty,
                    "archive": archive.name, "sha256": sha, "archive_bytes": archive.stat().st_size,
                    "files": records, "native_game_tested": False, "steam_published": False}
        (output / (name + ".manifest.json")).write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        checksums.append(sha + "  " + archive.name)
        print(archive, "files=", len(records), "bytes=", archive.stat().st_size, "sha256=", sha)
    (output / "SHA256SUMS.txt").write_text("\n".join(checksums) + "\n", encoding="utf-8")

if __name__ == "__main__":
    main()

