#!/usr/bin/env python3
"""Build Workshop and complete source ZIP from the organized repository."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import zipfile
from validate import ROOT, load_mapping
from check import checks

def put_zip(archive, files):
    records = []
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as out:
        for internal, file in files:
            data = file if isinstance(file, bytes) else file.read_bytes()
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
    ap.add_argument("--development", action="store_true", help="Allow a local dirty preview; never label it a release")
    args = ap.parse_args()
    output = args.output.resolve()
    if output.is_relative_to(ROOT) and not output.is_relative_to(ROOT / 'dist'):
        raise SystemExit("Build output cannot overwrite the repository sources")
    output.mkdir(parents=True, exist_ok=True)
    version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    try:
        commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        dirty = bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True).strip())
        branch = subprocess.check_output(['git','branch','--show-current'],cwd=ROOT,text=True).strip()
        tree = subprocess.check_output(['git','rev-parse','HEAD^{tree}'],cwd=ROOT,text=True).strip()
    except (OSError, subprocess.CalledProcessError):
        raise SystemExit('A verified Git checkout is required for build identity')
    if not args.development and (dirty or branch != 'main'):
        raise SystemExit('Release builds require clean main; use --development only for a local preview')
    if not args.development:
        try:
            remote = subprocess.check_output(['git','ls-remote','--exit-code','origin','refs/heads/main'],
                                            cwd=ROOT,text=True,timeout=60).split()[0]
        except (OSError,subprocess.SubprocessError,IndexError):
            raise SystemExit('Cannot verify remote main; no release built. Fetch/authenticate origin or use a local --development preview.')
        if remote != commit:
            raise SystemExit('Local main is stale relative to origin/main; update before building')
    checks(output / 'validation')
    identity = {'version':version,'source_commit':commit,'source_tree':tree,
                'source_has_uncommitted_changes':dirty,'development':args.development}
    # Auto-loaded on both client and server. Generated only from this exact build,
    # and included with its hash in the output manifest. No self-referential SHA.
    lua = ('WinterHomeBuildInfo = {version='+json.dumps(version)+',sourceCommit='+json.dumps(commit)+
           ',sourceTree='+json.dumps(tree)+',development='+str(args.development).lower()+'}\n'+
           'print("[WinterHome-Core] version="..WinterHomeBuildInfo.version.." commit="..WinterHomeBuildInfo.sourceCommit.." development="..tostring(WinterHomeBuildInfo.development).." side="..((isServer and isServer()) and "server" or "client/SP"))\n').encode()
    generated = 'Contents/mods/Mewren_ActivityCenter/42/media/lua/shared/WinterHome/00_WH_BuildIdentity.lua'
    workshop = sorted((dest, ROOT / source) for source, dest in load_mapping())
    assert generated not in {dest for dest,_ in workshop}
    workshop.append((generated,lua))
    tracked = subprocess.check_output(['git','ls-files','-z'],cwd=ROOT).decode().split('\0')
    all_repo = sorted(ROOT/p for p in tracked if p)
    content = hashlib.sha256(b''.join(p.read_bytes() for p in all_repo)).hexdigest()[:12]
    suffix = ('DEV_' if args.development else '') + commit[:12]+('_'+content if args.development else '')
    workshop_name = 'WinterHome_Workshop_v'+version+'_'+suffix
    source_name = 'WinterHome_Integrated_v'+version+'_'+suffix
    definitions = [
        (workshop_name,
         [(workshop_name + "/" + dest, src) for dest, src in sorted(workshop)]),
        (source_name,
         [(source_name + "/" + p.relative_to(ROOT).as_posix(), p)
          for p in all_repo]),
    ]
    checksums = []
    for name, listing in definitions:
        archive = output / (name + ".zip")
        records = put_zip(archive, listing)
        sha = hashlib.sha256(archive.read_bytes()).hexdigest()
        manifest = {**identity, "version": version, "source_commit": commit,
                    "source_has_uncommitted_changes": dirty, "archive": archive.name,
                    "sha256": sha, "archive_bytes": archive.stat().st_size, "files": records,
                    "native_game_tested": False, "steam_published": False,
                    "offline_checks_passed":True,'generated_identity_path':generated}
        (output / (name + ".manifest.json")).write_text(
            json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        checksums.append(sha + "  " + archive.name)
        print(archive, "files=", len(records), "sha256=", sha)
    (output / "SHA256SUMS.txt").write_text("\n".join(checksums) + "\n", encoding="utf-8")

if __name__ == "__main__":
    main()
