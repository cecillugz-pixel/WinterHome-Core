#!/usr/bin/env python3
"""Read-only offline audit tool for WinterHome-Core flat ModStorage directories.

Never modifies, deletes, or writes any files inside the target ModStorage directory.
Exit code: 0 if healthy (no blocking errors), 1 if any blocking finding is detected, 2 on usage error.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any, Dict, List, Set, Tuple

CANONICAL_DIRS = {
    "currency",
    "market",
    "market_listings",
    "market_buyorders",
    "guild",
    "casino",
    "handbook",
    "activity",
    "safehouse",
    "progression",
    "leaderboard",
    "character",
    "settlements",
    "notices",
    "tx",
    "logs",
    "backup",
}

MAX_SHARD_BYTES = 262144  # 256 KB target ceiling for sharded cold backups


def read_text_safe(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8")
    except OSError:
        return None


def read_bytes_safe(path: Path) -> bytes | None:
    try:
        return path.read_bytes()
    except OSError:
        return None


def parse_json_safe(path: Path) -> Tuple[Any | None, str | None]:
    raw = read_text_safe(path)
    if raw is None:
        return None, "read_error"
    if raw.strip() == "":
        return None, "empty_file"
    try:
        obj = json.loads(raw)
        if not isinstance(obj, dict) or "__WH_split_v1" not in obj:
            return obj, None
        meta = obj["__WH_split_v1"]
        if not isinstance(meta, dict) or meta.get("bank") not in ("a", "b"):
            return None, "invalid_split_descriptor"
        count = meta.get("count")
        if type(count) is not int or not 1 <= count <= 512 or meta.get("path") != "/".join(path.parts[-2:]):
            return None, "invalid_split_identity"
        pieces = []
        for i in range(1, count + 1):
            part = path.with_name(f"{path.name}.wh{meta['bank']}_{i}.txt")
            piece = read_bytes_safe(part)
            if not piece or len(piece) >= 1048576:
                return None, f"invalid_split_part:{i}"
            pieces.append(piece)
        size = meta.get("size")
        if type(size) is not int or size < 1 or size > 1048576 * count:
            return None, "invalid_split_size"
        joined = b"".join(pieces)
        if "sum" in meta and meta["sum"] is not None:
            if not isinstance(meta["sum"], str) or meta["sum"] == "":
                return None, "invalid_split_checksum"
            if wh_fingerprint_bytes(joined) != f"{meta['sum']}_{size}":
                return None, "split_checksum_mismatch"
        elif len(joined) != size:
            return None, "split_size_mismatch"
        return json.loads(joined.decode("utf-8")), None
    except UnicodeDecodeError:
        return None, "invalid_split_utf8"
    except json.JSONDecodeError as exc:
        return None, f"json_decode_error:{exc.msg}"


def _lua_quote(s: str) -> str:
    """Match Lua 5.1 string.format('%q', s) for ASCII/UTF-8 bytes."""
    out = ['"']
    for ch in s:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\\n")
        elif ch == "\r":
            out.append("\\r")
        else:
            out.append(ch)
    out.append('"')
    return "".join(out)


def _canonical_serialize(val: Any, buf: List[str]) -> None:
    """Exact match for WH_StorageMigration.lua canonicalSerialize()."""
    if val is None:
        buf.append("null")
    elif isinstance(val, bool):
        buf.append("true" if val else "false")
    elif isinstance(val, (int, float)):
        if isinstance(val, float) and val.is_integer() and abs(val) < 9007199254740991:
            buf.append(f"{int(val)}")
        elif isinstance(val, int) and abs(val) < 9007199254740991:
            buf.append(f"{val}")
        else:
            buf.append(str(val))
    elif isinstance(val, str):
        buf.append(_lua_quote(val))
    elif isinstance(val, list):
        # Lua array tables have integer keys 1..N sorted lexicographically by tostring(k)
        buf.append("{")
        items = [(str(i + 1), val[i]) for i in range(len(val))]
        items.sort(key=lambda pair: pair[0])
        for idx, (k, v) in enumerate(items):
            if idx > 0:
                buf.append(",")
            buf.append(_lua_quote(k))
            buf.append(":")
            _canonical_serialize(v, buf)
        buf.append("}")
    elif isinstance(val, dict):
        buf.append("{")
        ks = sorted((str(k) for k in val.keys()))
        # lookup original key by str(k)
        by_str = {str(k): k for k in val.keys()}
        for idx, kstr in enumerate(ks):
            if idx > 0:
                buf.append(",")
            buf.append(_lua_quote(kstr))
            buf.append(":")
            _canonical_serialize(val[by_str[kstr]], buf)
        buf.append("}")
    else:
        buf.append(f'"<{type(val).__name__}>"')


def wh_fingerprint_bytes(raw: bytes) -> str:
    """Exact match for WH_StorageMigration.lua fingerprintString()."""
    h1 = 5381
    h2 = 216613626
    mod1 = 2147483647
    mod2 = 2147483629
    for idx, b in enumerate(raw, 1):
        h1 = (h1 * 131 + b + 1) % mod1
        h2 = (h2 * 65599 + b + idx) % mod2
    return f"{h1:08x}{h2:08x}_{len(raw)}"


def wh_fingerprint_value(val: Any) -> str:
    """Exact match for WH_StorageMigration.lua fingerprintValue()."""
    buf: List[str] = []
    _canonical_serialize(val, buf)
    return wh_fingerprint_bytes("".join(buf).encode("utf-8"))


def _is_handbook_or_quest_group(parent_rel: str, stem: str) -> str | None:
    """Return 'handbook', 'quest', or None for non-standard .migrated dual-slot stores."""
    if parent_rel == "handbook" and stem.startswith("state_"):
        return "handbook"
    if parent_rel == "casino" and stem.startswith("quest_"):
        return "quest"
    return None


def audit_modstorage(root: Path) -> Dict[str, Any]:
    findings: List[Dict[str, Any]] = []
    warnings: List[Dict[str, Any]] = []

    def add_finding(code: str, path: str, detail: str) -> None:
        findings.append({"code": code, "path": path, "detail": detail})

    def add_warning(code: str, path: str, detail: str) -> None:
        warnings.append({"code": code, "path": path, "detail": detail})

    if not root.exists() or not root.is_dir():
        add_finding("root_missing", str(root), "Target ModStorage directory does not exist")
        return {
            "root": str(root),
            "status": "failed",
            "blocking_count": len(findings),
            "warning_count": len(warnings),
            "findings": findings,
            "warnings": warnings,
        }

    top_dirs = sorted(p.name for p in root.iterdir() if p.is_dir())
    unexpected_dirs = [d for d in top_dirs if d not in CANONICAL_DIRS]
    legacy_worlds = [d for d in top_dirs if d == "worlds"]
    for d in legacy_worlds:
        add_finding("legacy_worlds_dir", d, "Legacy nested worlds/ directory present under flat ModStorage")
    for d in unexpected_dirs:
        if d != "worlds":
            add_warning("non_canonical_dir", d, "Directory outside 15 canonical flat module folders")

    backup_dir = root / "backup"

    # 1. Maintenance lock check
    maint_path = backup_dir / "migration_maintenance.lock"
    maint_status: Dict[str, Any] = {"exists": maint_path.exists(), "locked": False, "raw": None}
    if maint_path.exists():
        raw = read_text_safe(maint_path)
        maint_status["raw"] = raw
        if raw is None or raw.strip() == "":
            maint_status["locked"] = True
            add_finding("maintenance_lock_corrupt", "backup/migration_maintenance.lock", "Empty or unreadable maintenance lock")
        elif raw.startswith("LOCKED:"):
            maint_status["locked"] = True
            add_finding("maintenance_locked", "backup/migration_maintenance.lock", raw.strip())
        elif not raw.startswith("UNLOCKED:"):
            maint_status["locked"] = True
            add_finding("maintenance_lock_corrupt", "backup/migration_maintenance.lock", f"Unrecognized marker: {raw.strip()[:80]}")

    # 2. Command lock & command file check
    cmd_lock_path = backup_dir / "migration_command_lock.txt"
    cmd_file_path = backup_dir / "migration_command.txt"
    cmd_status: Dict[str, Any] = {
        "in_progress": False,
        "failed": False,
        "lock_raw": None,
        "command_raw": None,
    }
    if cmd_lock_path.exists():
        raw = read_text_safe(cmd_lock_path)
        cmd_status["lock_raw"] = raw
        if raw is None:
            cmd_status["failed"] = True
            add_finding("command_lock_unreadable", "backup/migration_command_lock.txt", "Cannot read command lock")
        elif raw.startswith("IN_PROGRESS:"):
            cmd_status["in_progress"] = True
            add_finding("command_in_progress", "backup/migration_command_lock.txt", raw.strip())
        elif raw.startswith("FAILED:") or (raw.startswith("DONE:") and ":ERR:" in raw):
            cmd_status["failed"] = True
            add_finding("command_failed", "backup/migration_command_lock.txt", raw.strip())
    if cmd_file_path.exists():
        raw = read_text_safe(cmd_file_path)
        cmd_status["command_raw"] = raw
        if raw is None:
            cmd_status["failed"] = True
            add_finding("command_file_unreadable", "backup/migration_command.txt", "Cannot read migration_command.txt")
        else:
            stripped = raw.strip()
            if stripped.startswith("FAILED:") or (stripped.startswith("DONE:") and ":ERR:" in stripped):
                cmd_status["failed"] = True
                add_finding("command_file_failed", "backup/migration_command.txt", stripped[:160])
            elif stripped.startswith("IN_PROGRESS:"):
                cmd_status["in_progress"] = True
                add_finding("command_in_progress", "backup/migration_command.txt", stripped[:160])
            elif stripped != "" and not stripped.startswith("#") and not stripped.startswith("DONE:"):
                add_warning("command_pending_execution", "backup/migration_command.txt", stripped[:120])

    # 3. Scan all files for VCM redline, .tx/.migrated markers, .biztx locks, and dual-slot A/B files
    tx_locks = 0
    biztx_locks = 0
    dual_slot_checked = 0
    dual_slot_groups_checked = 0
    dual_slot_errors = 0
    vcm_violations = 0

    # Map (parent_rel, stem) -> {"tx": Path|None, "migrated": Path|None, "slots": {0: Path, 1: Path}}
    dual_groups: Dict[Tuple[str, str], Dict[str, Any]] = {}

    def get_group(parent_rel: str, stem: str) -> Dict[str, Any]:
        key = (parent_rel, stem)
        if key not in dual_groups:
            dual_groups[key] = {"tx": None, "migrated": None, "slots": {}}
        return dual_groups[key]

    for fpath in sorted(root.rglob("*")):
        if not fpath.is_file():
            continue
        rel = fpath.relative_to(root).as_posix()
        parent_rel = fpath.parent.relative_to(root).as_posix()
        name = fpath.name

        if "VCM" in name.upper() or any(part.upper().startswith("VCM") for part in fpath.relative_to(root).parts):
            vcm_violations += 1
            add_finding("vcm_redline_violation", rel, "VCM vehicle archive file must NEVER be inside WinterHome ModStorage")

        if name.endswith(".tx"):
            get_group(parent_rel, name[:-3])["tx"] = fpath
        elif name.endswith(".migrated"):
            get_group(parent_rel, name[:-9])["migrated"] = fpath
        elif name.endswith(".biztx"):
            raw = read_text_safe(fpath)
            if raw is None or raw.strip() == "":
                biztx_locks += 1
                add_finding("biztx_corrupt", rel, "Empty or unreadable .biztx file")
            elif raw.startswith("CLOSED:"):
                pass
            else:
                biztx_locks += 1
                add_finding("biztx_open", rel, raw.strip()[:120])
        elif name.endswith("_0.json") or name.endswith("_1.json"):
            slot = 0 if name.endswith("_0.json") else 1
            get_group(parent_rel, name[:-7])["slots"][slot] = fpath

        elif name.endswith(".json") and parent_rel in ("character", "guild", "activity", "progression", "market", "casino"):
            try:
                with fpath.open("rb") as stream:
                    split = stream.read(32).startswith(b'{"__WH_split_v1":')
            except OSError:
                add_finding("record_read_error", rel, "Unreadable JSON file")
                continue
            if split:
                _, err = parse_json_safe(fpath)
                if err:
                    add_finding("split_record_corrupt", rel, err)

    # Validate every dual-slot group using the rules matching its real storage engine
    for (parent_rel, stem), grp in sorted(dual_groups.items()):
        tx_path: Path | None = grp["tx"]
        mig_path: Path | None = grp["migrated"]
        slots: Dict[int, Path] = grp["slots"]
        prefix = f"{parent_rel}/{stem}" if parent_rel != "." else stem
        special_kind = _is_handbook_or_quest_group(parent_rel, stem)

        # Case A: Survivor Handbook (state_<account>_{0,1}.json) or Casino QuestBridge (quest_<key>_{0,1}.json)
        # Uses `seq` (not `_seq`) + `.migrated` marker (no `.tx`).
        if special_kind is not None:
            expected_account = stem[len("state_"):] if special_kind == "handbook" else None
            slot_seqs: Dict[int, int] = {}
            for slot in sorted(slots.keys()):
                fpath = slots[slot]
                rel = fpath.relative_to(root).as_posix()
                dual_slot_checked += 1
                obj, jerr = parse_json_safe(fpath)
                if jerr is not None or not isinstance(obj, dict):
                    dual_slot_errors += 1
                    add_finding("dual_slot_corrupt", rel, jerr or "not_json_object")
                    continue
                seq = obj.get("seq")
                if not isinstance(seq, int) or isinstance(seq, bool) or seq < 0 or (seq % 2) != slot:
                    dual_slot_errors += 1
                    add_finding("dual_slot_seq_mismatch", rel, f"slot={slot}, seq={seq!r}")
                else:
                    slot_seqs[slot] = seq
                if special_kind == "handbook":
                    acc = obj.get("account")
                    if not isinstance(acc, str) or acc != expected_account:
                        dual_slot_errors += 1
                        add_finding("handbook_account_mismatch", rel, f"expected account={expected_account!r}, got={acc!r}")

            if slots:
                dual_slot_groups_checked += 1
            if mig_path is not None and len(slots) < 2:
                missing_slot = 1 if 0 in slots else 0
                dual_slot_errors += 1
                add_finding(
                    "dual_slot_missing_partner",
                    f"{prefix}_{missing_slot}.json",
                    f"{special_kind} group has .migrated marker but slot _{missing_slot}.json is missing",
                )
            elif mig_path is None and slots and max(slot_seqs.values(), default=0) >= 2 and len(slots) < 2:
                missing_slot = 1 if 0 in slots else 0
                dual_slot_errors += 1
                add_finding(
                    "dual_slot_missing_partner",
                    f"{prefix}_{missing_slot}.json",
                    f"{special_kind} group has seq>=2 but partner slot _{missing_slot}.json is missing",
                )
            continue

        # Case B: Generic WH_Storage dual-slot (_seq + .tx + optional .migrated)
        # P1-05: Check RETIRED: tombstone state BEFORE slot _seq validation so legitimate deleted shards pass cleanly.
        if tx_path is not None:
            raw_tx_pre = read_text_safe(tx_path)
            if raw_tx_pre is not None and raw_tx_pre.strip().startswith("RETIRED:"):
                all_tomb_or_absent = True
                for slot in sorted(slots.keys()):
                    obj_pre, jerr_pre = parse_json_safe(slots[slot])
                    if jerr_pre is not None or not isinstance(obj_pre, dict) or obj_pre.get("_deleted") is not True:
                        all_tomb_or_absent = False
                        break
                if all_tomb_or_absent:
                    if slots:
                        dual_slot_groups_checked += 1
                    continue

        slot_seqs = {}
        for slot in sorted(slots.keys()):
            fpath = slots[slot]
            rel = fpath.relative_to(root).as_posix()
            dual_slot_checked += 1
            obj, jerr = parse_json_safe(fpath)
            if jerr is not None or not isinstance(obj, dict):
                dual_slot_errors += 1
                add_finding("dual_slot_corrupt", rel, jerr or "not_json_object")
            else:
                seq = obj.get("_seq")
                if not isinstance(seq, int) or isinstance(seq, bool) or seq < 0 or (seq % 2) != slot:
                    dual_slot_errors += 1
                    add_finding("dual_slot_seq_mismatch", rel, f"slot={slot}, _seq={seq!r}")
                else:
                    slot_seqs[slot] = seq

        if slots:
            dual_slot_groups_checked += 1

        if tx_path is None:
            if slots:
                dual_slot_errors += 1
                add_finding("dual_slot_missing_tx", f"{prefix}.tx", "Dual-slot JSON present without companion .tx commit file")
            continue

        tx_rel = tx_path.relative_to(root).as_posix()
        raw_tx = read_text_safe(tx_path)
        if raw_tx is None or raw_tx.strip() == "":
            tx_locks += 1
            add_finding("tx_corrupt", tx_rel, "Empty or unreadable .tx file")
            continue

        tx_str = raw_tx.strip()
        if tx_str.startswith("RETIRED:"):
            continue
        if tx_str.startswith("OK:"):
            seq_part = tx_str[3:]
            if not seq_part.isdigit():
                tx_locks += 1
                add_finding("tx_corrupt", tx_rel, f"Invalid committed seq in .tx: {tx_str[:80]}")
                continue
            committed_seq = int(seq_part)
            committed_slot = committed_seq % 2
            if committed_seq > 0:
                if committed_slot not in slots:
                    dual_slot_errors += 1
                    add_finding(
                        "dual_slot_tx_mismatch",
                        tx_rel,
                        f".tx commits OK:{committed_seq} but slot _{committed_slot}.json is missing",
                    )
                elif committed_slot in slot_seqs and slot_seqs[committed_slot] != committed_seq:
                    dual_slot_errors += 1
                    add_finding(
                        "dual_slot_tx_mismatch",
                        tx_rel,
                        f".tx commits OK:{committed_seq} but slot _{committed_slot}.json has _seq={slot_seqs[committed_slot]}",
                    )
            # Once dual-slot is established (.migrated exists or committed_seq >= 2), BOTH slots must exist!
            if (mig_path is not None or committed_seq >= 2) and len(slots) < 2:
                missing_slot = 1 if 0 in slots else 0
                dual_slot_errors += 1
                add_finding(
                    "dual_slot_missing_partner",
                    f"{prefix}_{missing_slot}.json",
                    f"Established dual-slot (OK:{committed_seq}) is missing partner slot _{missing_slot}.json",
                )
            for s_idx, s_seq in slot_seqs.items():
                if s_seq > committed_seq:
                    dual_slot_errors += 1
                    add_finding(
                        "dual_slot_uncommitted_seq",
                        f"{prefix}_{s_idx}.json",
                        f"Slot _{s_idx}.json has _seq={s_seq} higher than .tx committed OK:{committed_seq}",
                    )
        else:
            tx_locks += 1
            add_finding("tx_locked", tx_rel, tx_str[:120])

    # 4. Cold backup index completeness, indexFingerprint & orphan shard check
    backups_checked = 0
    backup_shards_checked = 0
    referenced_shards: Set[str] = set()
    if backup_dir.is_dir():
        index_files = sorted(backup_dir.glob("*_index.json"))
        for legacy_idx in sorted(backup_dir.glob("*/backup_index.json")):
            if legacy_idx not in index_files:
                index_files.append(legacy_idx)

        for idx_file in index_files:
            backups_checked += 1
            rel_idx = idx_file.relative_to(root).as_posix()
            idx_obj, jerr = parse_json_safe(idx_file)
            if jerr is not None or not isinstance(idx_obj, dict):
                add_finding("backup_index_corrupt", rel_idx, jerr or "not_json_object")
                continue

            shards = idx_obj.get("shards")
            if isinstance(shards, list):
                expected_count = idx_obj.get("shardCount")
                if not isinstance(idx_obj.get("backupId"), str) or not idx_obj.get("backupId"):
                    add_finding("backup_index_invalid_schema", rel_idx, "Missing or invalid backupId")
                if not isinstance(idx_obj.get("overallSourceFingerprint"), str):
                    add_finding("backup_index_invalid_schema", rel_idx, "Missing overallSourceFingerprint")
                if isinstance(expected_count, int) and len(shards) != expected_count:
                    add_finding(
                        "backup_shard_count_mismatch",
                        rel_idx,
                        f"shardCount={expected_count} but shards list has {len(shards)} entries",
                    )

                # Verify WH_StorageMigration indexFingerprint (detects index tampering)
                idx_fp = idx_obj.get("indexFingerprint")
                if not isinstance(idx_fp, str) or not idx_fp:
                    add_finding("backup_index_tampered", rel_idx, "Missing indexFingerprint in cold backup index")
                else:
                    calc_fp = wh_fingerprint_value({
                        "backupId": idx_obj.get("backupId"),
                        "shardCount": idx_obj.get("shardCount"),
                        "shards": idx_obj.get("shards"),
                        "keyFingerprints": idx_obj.get("keyFingerprints"),
                        "overallSourceFingerprint": idx_obj.get("overallSourceFingerprint"),
                    })
                    if calc_fp != idx_fp:
                        add_finding(
                            "backup_index_tampered",
                            rel_idx,
                            f"indexFingerprint mismatch: actual={calc_fp}, recorded={idx_fp}",
                        )

                for i, sh in enumerate(shards):
                    if not isinstance(sh, dict) or not isinstance(sh.get("path"), str):
                        add_finding("backup_index_invalid_schema", rel_idx, f"Malformed shard entry at index {i}")
                        continue
                    sp = sh["path"]
                    referenced_shards.add(sp)
                    candidate = root / sp
                    if not candidate.exists():
                        add_finding("backup_shard_missing", sp, f"Missing cold backup shard referenced by {rel_idx}")
                        continue
                    backup_shards_checked += 1
                    raw_bytes = read_bytes_safe(candidate)
                    if raw_bytes is None:
                        add_finding("backup_shard_unreadable", sp, "Cannot read cold backup shard")
                        continue
                    exp_bytes = sh.get("bytes")
                    exp_fp = sh.get("fingerprint")
                    if isinstance(exp_bytes, int) and len(raw_bytes) != exp_bytes:
                        add_finding("backup_shard_corrupt", sp, f"Byte size mismatch: actual={len(raw_bytes)}, expected={exp_bytes}")
                    elif isinstance(exp_fp, str) and wh_fingerprint_bytes(raw_bytes) != exp_fp:
                        add_finding(
                            "backup_shard_corrupt",
                            sp,
                            f"Fingerprint mismatch: actual={wh_fingerprint_bytes(raw_bytes)}, expected={exp_fp}",
                        )
                    else:
                        sh_obj, sh_err = parse_json_safe(candidate)
                        if sh_err is not None or not isinstance(sh_obj, dict):
                            add_finding("backup_shard_json_corrupt", sp, sh_err or "not_json_object")
                    if len(raw_bytes) > MAX_SHARD_BYTES:
                        add_warning("backup_shard_oversized", sp, f"Shard size {len(raw_bytes)} > {MAX_SHARD_BYTES} bytes")
            else:
                keys_meta = idx_obj.get("keys")
                if not isinstance(keys_meta, dict):
                    add_finding("backup_index_invalid_schema", rel_idx, "Missing shards list in cold backup index")
                    continue
                for gkey, meta in keys_meta.items():
                    if not isinstance(meta, dict):
                        continue
                    shard_paths = meta.get("shards") or meta.get("files") or []
                    if isinstance(meta.get("file"), str):
                        shard_paths = [meta["file"]]
                    for sp in shard_paths:
                        if not isinstance(sp, str):
                            continue
                        referenced_shards.add(sp)
                        candidate = root / sp if (root / sp).exists() else idx_file.parent / sp
                        if not candidate.exists():
                            add_finding("backup_shard_missing", sp, f"Missing cold backup shard for key {gkey}")
                        else:
                            backup_shards_checked += 1
                            if candidate.stat().st_size > MAX_SHARD_BYTES:
                                add_warning("backup_shard_oversized", sp, f"Shard size {candidate.stat().st_size} > {MAX_SHARD_BYTES} bytes")

        # Detect orphan cold backup shards left behind after index file deletion
        for shard_file in sorted(backup_dir.glob("*_part_*.json")):
            rel_sh = shard_file.relative_to(root).as_posix()
            if rel_sh not in referenced_shards:
                add_finding("backup_index_missing", rel_sh, "Orphan cold backup shard present without matching *_index.json")

    # 5. Migration report overall & currency reconciliation check
    report_summary: Dict[str, Any] = {}
    rep_path = backup_dir / "migration_report.json"
    if rep_path.exists():
        rep_obj, jerr = parse_json_safe(rep_path)
        if jerr or not isinstance(rep_obj, dict):
            add_finding("migration_report_corrupt", "backup/migration_report.json", jerr or "not_json_object")
        else:
            overall = rep_obj.get("status")
            rec = rep_obj.get("currencyReconciliation") or {}
            rec_status = rec.get("status")
            summary = rep_obj.get("summary") or {}
            rec_warnings = rec.get("warningCount") or 0
            report_summary = {
                "mode": rep_obj.get("mode"),
                "overallStatus": overall,
                "currencyReconciliationStatus": rec_status,
                "currencyWarnings": rec_warnings,
                "unmigratedKeys": summary.get("unmigratedKeys"),
                "errorKeys": summary.get("errorKeys"),
            }
            if overall != "verified":
                add_finding("migration_report_not_verified", "backup/migration_report.json", f"status={overall!r}")
            if isinstance(summary.get("errorKeys"), int) and summary["errorKeys"] > 0:
                add_finding("migration_keys_incomplete", "backup/migration_report.json", f"errorKeys={summary['errorKeys']}")
            if isinstance(summary.get("unmigratedKeys"), int) and summary["unmigratedKeys"] > 0:
                add_finding("migration_keys_incomplete", "backup/migration_report.json", f"unmigratedKeys={summary['unmigratedKeys']}")
            if rec_status != "verified":
                add_finding("reconciliation_not_verified", "backup/migration_report.json", f"currencyReconciliation.status={rec_status!r}")
            rec_currencies = rec.get("currencies")
            if isinstance(rec_currencies, dict):
                for cid, bucket in sorted(rec_currencies.items()):
                    if isinstance(bucket, dict) and isinstance(bucket.get("warnings"), list):
                        for w in bucket["warnings"]:
                            add_warning("historical_ledger_discrepancy", "backup/migration_report.json", f"{cid}: {w}")


    # 6. Read-only sharded market collections audit (market_listings / market_buyorders)
    sharded_summary: Dict[str, Any] = {}
    for domain, prefix, legacy_key in (
        ("market_listings", "L-", "YeseMarketTrades"),
        ("market_buyorders", "B-", "YeseMarketBuyOrders"),
    ):
        dom_dir = root / domain
        legacy_a = root / "market" / f"{legacy_key}_0.json"
        legacy_b = root / "market" / f"{legacy_key}_1.json"
        has_legacy = legacy_a.exists() or legacy_b.exists()
        if not dom_dir.exists():
            sharded_summary[domain] = {"present": False, "legacyMonolithicPresent": has_legacy}
            continue
        meta_obj = None
        best_seq = -1
        for slot in (0, 1):
            mp = dom_dir / f"meta_{slot}.json"
            if mp.exists():
                obj, jerr = parse_json_safe(mp)
                if jerr or not isinstance(obj, dict):
                    add_finding("sharded_meta_corrupt", f"{domain}/meta.{slot}.json", jerr or "not_json_object")
                else:
                    seq = obj.get("_seq", 0)
                    if isinstance(seq, int) and seq >= best_seq:
                        best_seq = seq
                        meta_obj = obj
        if meta_obj is None:
            add_finding("sharded_meta_missing", f"{domain}/meta", "No valid meta_0.json or meta_1.json found")
            sharded_summary[domain] = {"present": True, "metaValid": False, "legacyMonolithicPresent": has_legacy}
            continue
        ids_map = meta_obj.get("ids") if isinstance(meta_obj.get("ids"), dict) else {}
        active_ids = {str(k) for k, v in ids_map.items() if v is True}
        next_id = meta_obj.get("nextId", 1)
        max_num_id = 0
        ok_records = 0
        corrupt_records = 0
        missing_records = 0
        audit_locked_records = 0
        for id_str in sorted(active_ids):
            if id_str.isdigit():
                max_num_id = max(max_num_id, int(id_str))
            rec_obj = None
            rec_best_seq = -1
            rec_corrupt = False
            for slot in (0, 1):
                sp = dom_dir / f"{prefix}{id_str}_{slot}.json"
                if sp.exists():
                    obj, jerr = parse_json_safe(sp)
                    if jerr or not isinstance(obj, dict):
                        rec_corrupt = True
                    else:
                        seq = obj.get("_seq", 0)
                        if isinstance(seq, int) and seq >= rec_best_seq:
                            rec_best_seq = seq
                            rec_obj = obj
            if rec_obj is None:
                single_p = dom_dir / f"{prefix}{id_str}.json"
                if single_p.exists():
                    obj, jerr = parse_json_safe(single_p)
                    if jerr or not isinstance(obj, dict):
                        rec_corrupt = True
                    else:
                        rec_obj = obj
            if rec_obj is None:
                if rec_corrupt:
                    corrupt_records += 1
                    add_finding("sharded_record_corrupt", f"{domain}/{prefix}{id_str}", "Active meta ID points to corrupt shard")
                else:
                    missing_records += 1
                    add_finding("sharded_record_missing", f"{domain}/{prefix}{id_str}", "Active meta ID has no shard file on disk")
            elif rec_obj.get("_deleted") is True:
                corrupt_records += 1
                add_finding("sharded_record_tombstoned", f"{domain}/{prefix}{id_str}", "Active meta ID points to deleted tombstone")
            else:
                ok_records += 1
                if rec_obj.get("auditLocked") is True:
                    audit_locked_records += 1
                    add_warning("sharded_record_audit_locked", f"{domain}/{prefix}{id_str}", "Record has auditLocked=true")
        if isinstance(next_id, int) and max_num_id >= next_id:
            add_finding("sharded_next_id_invalid", f"{domain}/meta", f"nextId={next_id} <= maxActiveId={max_num_id}")
        # Detect orphan shards on disk not registered in meta.ids
        disk_ids: Set[str] = set()
        for fpath in dom_dir.iterdir():
            if not fpath.is_file():
                continue
            fname = fpath.name
            if not fname.startswith(prefix):
                continue
            rest = fname[len(prefix):]
            for suf in ("_0.json", "_1.json", ".json"):
                if rest.endswith(suf):
                    cand = rest[:-len(suf)]
                    if cand:
                        disk_ids.add(cand)
                    break
        orphan_ids = sorted(disk_ids - active_ids)
        for oid in orphan_ids:
            # Check if tombstone-only
            tomb_only = True
            for suf in ("_0.json", "_1.json", ".json"):
                fp = dom_dir / f"{prefix}{oid}{suf}"
                if fp.exists():
                    obj, jerr = parse_json_safe(fp)
                    if jerr or not isinstance(obj, dict) or obj.get("_deleted") is not True:
                        tomb_only = False
                        break
            if not tomb_only:
                add_warning("sharded_orphan_record", f"{domain}/{prefix}{oid}", "Non-tombstone shard on disk absent from meta.ids")
        sharded_summary[domain] = {
            "present": True,
            "metaValid": True,
            "activeMetaIds": len(active_ids),
            "okRecords": ok_records,
            "corruptRecords": corrupt_records,
            "missingRecords": missing_records,
            "auditLockedRecords": audit_locked_records,
            "orphanRecords": len(orphan_ids),
            "nextId": next_id,
            "legacyMonolithicPresent": has_legacy,
        }

    status = "ok" if not findings else "failed"
    return {
        "root": str(root),
        "status": status,
        "blocking_count": len(findings),
        "warning_count": len(warnings),
        "summary": {
            "top_dirs": top_dirs,
            "legacy_worlds_dirs": len(legacy_worlds),
            "maintenance_lock": maint_status,
            "command_lock": cmd_status,
            "active_tx_locks": tx_locks,
            "active_biztx_locks": biztx_locks,
            "dual_slot_checked": dual_slot_checked,
            "dual_slot_groups_checked": dual_slot_groups_checked,
            "dual_slot_errors": dual_slot_errors,
            "cold_backups_checked": backups_checked,
            "cold_backup_shards_checked": backup_shards_checked,
            "vcm_redline_violations": vcm_violations,
            "migration_report": report_summary,
            "sharded_market": sharded_summary,
        },
        "findings": findings,
        "warnings": warnings,
    }


def main(argv: List[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Read-only offline audit for WinterHome-Core ModStorage.")
    parser.add_argument("modstorage_dir", help="Path to the ModStorage directory to inspect (read-only).")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit full JSON report to stdout.")
    args = parser.parse_args(argv)

    result = audit_modstorage(Path(args.modstorage_dir))
    if args.as_json:
        print(json.dumps(result, ensure_ascii=False, indent=2))
    else:
        print(f"WinterHome-Core ModStorage Audit: {result['status'].upper()} (blocking={result['blocking_count']}, warnings={result['warning_count']})")
        for f in result["findings"]:
            print(f"  [BLOCK] {f['code']} ({f['path']}): {f['detail']}")
        for w in result["warnings"]:
            print(f"  [WARN]  {w['code']} ({w['path']}): {w['detail']}")
    return 0 if result["status"] == "ok" else 1


if __name__ == "__main__":
    sys.exit(main())
