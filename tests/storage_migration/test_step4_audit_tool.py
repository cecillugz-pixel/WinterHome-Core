#!/usr/bin/env python3
"""Integration tests for tools/storage_migration_audit.py using REAL Lua-generated ModStorage files."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
TOOL = REPO / "tools" / "storage_migration_audit.py"


def generate_real_lua_modstorage(target_dir: Path) -> None:
    """Invoke real lua5.1 + WH_Storage + WH_StorageMigration to produce real backup, dual-slot & report files."""
    lua_script = r"""
local targetDir = assert(os.getenv("WH_AUDIT_TEST_DIR"))
package.path = "src/core/storage/server/?.lua;src/core/currency/server/?.lua;src/modules/progression/shared/?.lua;" .. package.path

local function mkdir_p(path)
    local dir = path:match("^(.*)/[^/]+$")
    if dir and dir ~= "" then
        os.execute('mkdir -p "' .. dir .. '"')
    end
end

local storageObj = {}
function storageObj:exists(rel) return self:fileExists(rel) end
function storageObj:reader(rel) return self:getFileReader(rel) end
function storageObj:writer(rel, createIfNull, append) return self:getFileWriter(rel, createIfNull, append) end
function storageObj:fileExists(rel)
    local f = io.open(targetDir .. "/" .. rel, "rb")
    if f then f:close(); return true end
    return false
end
function storageObj:getFileReader(rel)
    local f = io.open(targetDir .. "/" .. rel, "rb")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    local lines = {}
    local idx = 1
    for line in (content .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = line
    end
    -- strip trailing empty line from final newline if content didn't end with \n
    if content == "" then
        lines = {}
    elseif content:sub(-1) ~= "\n" then
        -- gmatch already matched exact lines
    else
        lines[#lines] = nil
    end
    local pos = 0
    return {
        readLine = function()
            pos = pos + 1
            return lines[pos]
        end,
        close = function() end,
    }
end
function storageObj:getFileWriter(rel, createIfNull, append)
    local full = targetDir .. "/" .. rel
    mkdir_p(full)
    local mode = append and "ab" or "wb"
    local f = io.open(full, mode)
    if not f then return nil end
    return {
        write = function(_, s) f:write(tostring(s)) end,
        writeln = function(_, s) f:write(tostring(s) .. "\n") end,
        close = function() f:close() end,
    }
end
function storageObj:listFiles(dir)
    return {}
end

_G.getModStorage = function() return storageObj end
_G.isClient = function() return false end
_G.getWorld = function() return { getWorld = function() return "WinterHomeTest" end } end

local gmd = {
    WinterHome_Currency = {
        ["76561198000000001"] = { coins = 500, mew_coins = 20, guild_contrib = 0, casino_chips = 0, recipe_pages = 0, research_data = 0 },
    },
    MewrenCasino_V2 = {
        accounts = { ["76561198000000001"] = { chips = 100 } },
    },
}
_G.ModData = {
    exists = function(k) return gmd[k] ~= nil end,
    get = function(k) return gmd[k] end,
    getTableNames = function()
        local arr = {}
        for k in pairs(gmd) do arr[#arr + 1] = k end
        return {
            size = function() return #arr end,
            get = function(_, i) return arr[i + 1] end,
        }
    end,
}

package.preload["Core/WH_Json"] = function() return assert(loadfile("src/core/storage/shared/WH_Json.lua"))() end
package.preload["Core/WH_StoragePaths"] = function() return assert(loadfile("src/core/storage/server/WH_StoragePaths.lua"))() end
package.preload["Core/WH_Storage"] = function() return assert(loadfile("src/core/storage/server/WH_Storage.lua"))() end
local WH_Storage = require "Core/WH_Storage"
local WH_Mig = assert(loadfile("src/core/storage/server/WH_StorageMigration.lua"))()

-- 1. Create real sharded cold backup via Lua
local idxDoc, bErr = WH_Mig.createColdBackup({ backupId = "real_lua_bak_01" })
assert(idxDoc and not bErr, "createColdBackup failed: " .. tostring(bErr))

-- 2. Write real dual-slot A/B + .tx via WH_Storage
local okS, sErr = WH_Storage.saveDualSlot("currency", "player_alice", { coins = 500, mew_coins = 20 }, { initBoth = true })
assert(okS and not sErr, "saveDualSlot failed: " .. tostring(sErr))

-- 3. Write clean maintenance unlock, command done marker, closed biztx, and verified migration report
assert(WH_Storage.writeText("backup/migration_maintenance.lock", "UNLOCKED:verified:100"))
assert(WH_Storage.writeText("backup/migration_command_lock.txt", "DONE:MIGRATE real_lua_bak_01:fp1:OK:100"))
assert(WH_Storage.writeText("backup/migration_command.txt", "DONE:MIGRATE real_lua_bak_01:fp1:OK:100"))
assert(WH_Storage.writeText("tx/craps_round.biztx", "CLOSED:100"))
assert(WH_Storage.writeText("notices/welcome.txt", "hello"))
-- 4. Write real Survivor Handbook dual-slot (account + seq + .migrated, NO .tx)
assert(WH_Storage.writeText("handbook/state_76561198000000001_1.json", '{"account":"76561198000000001","seq":1,"schemaVersion":2}'))
assert(WH_Storage.writeText("handbook/state_76561198000000001_0.json", '{"account":"76561198000000001","seq":2,"schemaVersion":2}'))
assert(WH_Storage.writeText("handbook/state_76561198000000001.migrated", "1"))
assert(WH_Storage.writeText("backup/migration_report.json", '{"schema":4,"mode":"offline_migration","status":"verified","summary":{"totalWhitelistedKeys":2,"verifiedKeys":2,"unmigratedKeys":0,"errorKeys":0},"currencyReconciliation":{"status":"verified","mismatchCount":0}}'))
"""
    proc = subprocess.run(
        ["lua5.1", "-e", lua_script],
        env={**os.environ, "WH_AUDIT_TEST_DIR": str(target_dir)},
        cwd=str(REPO),
        capture_output=True,
        text=True,
    )
    assert proc.returncode == 0, f"Lua fixture generation failed:\nSTDOUT: {proc.stdout}\nSTDERR: {proc.stderr}"


def run_audit(target: Path) -> tuple[int, dict]:
    proc = subprocess.run(
        [sys.executable, str(TOOL), str(target), "--json"],
        capture_output=True,
        text=True,
    )
    assert proc.stdout.strip(), f"Empty stdout; stderr={proc.stderr}"
    return proc.returncode, json.loads(proc.stdout)


def main() -> None:
    passed = 0
    with tempfile.TemporaryDirectory(prefix="wh_step4_audit_") as tmp:
        base_ok = Path(tmp) / "healthy_real_lua"
        base_ok.mkdir()
        generate_real_lua_modstorage(base_ok)

        def clone_case(name: str) -> Path:
            dst = Path(tmp) / name
            shutil.copytree(base_ok, dst)
            return dst

        # 1. Healthy real Lua-generated ModStorage passes (exit 0) and actually inspects real cold backup + dual-slot
        code, rep = run_audit(base_ok)
        assert code == 0 and rep["status"] == "ok", f"Case 1 failed: {rep}"
        assert rep["summary"]["cold_backups_checked"] == 1, f"Expected 1 real cold backup checked: {rep}"
        assert rep["summary"]["cold_backup_shards_checked"] >= 1, f"Expected >=1 real cold backup shard checked: {rep}"
        assert rep["summary"]["dual_slot_groups_checked"] >= 1, f"Expected >=1 dual-slot group checked: {rep}"
        assert rep["warning_count"] == 0, f"Unexpected warnings (notices/ should be canonical): {rep['warnings']}"
        passed += 1
        print("[PASS] 1. Healthy real Lua-generated ModStorage (cold backup + dual-slot + notices/) -> exit 0")

        # 2. Missing real cold backup shard -> BLOCK
        c2 = clone_case("missing_shard")
        part_files = sorted((c2 / "backup").glob("real_lua_bak_01_part_*.json"))
        assert part_files, "No real cold backup shard generated by Lua"
        part_files[0].unlink()
        code, rep = run_audit(c2)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "backup_shard_missing" in codes, f"Case 2 failed: {rep}"
        passed += 1
        print("[PASS] 2. Missing real Lua cold backup shard -> exit 1 (backup_shard_missing)")

        # 3. Corrupted/tampered real cold backup shard -> BLOCK
        c3 = clone_case("corrupt_shard")
        part_files = sorted((c3 / "backup").glob("real_lua_bak_01_part_*.json"))
        part_files[0].write_text(part_files[0].read_text(encoding="utf-8") + " ", encoding="utf-8")
        code, rep = run_audit(c3)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "backup_shard_corrupt" in codes, f"Case 3 failed: {rep}"
        passed += 1
        print("[PASS] 3. Tampered real Lua cold backup shard -> exit 1 (backup_shard_corrupt)")

        # 4. Dual-slot .tx OK:<seq> mismatch vs slot _seq -> BLOCK
        c4 = clone_case("tx_seq_mismatch")
        tx_files = sorted((c4 / "currency").glob("*.tx"))
        assert tx_files, "No currency .tx generated"
        tx_files[0].write_text("OK:99", encoding="utf-8")
        code, rep = run_audit(c4)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "dual_slot_tx_mismatch" in codes, f"Case 4 failed: {rep}"
        passed += 1
        print("[PASS] 4. Dual-slot .tx OK:<seq> mismatch with slot _seq -> exit 1 (dual_slot_tx_mismatch)")

        # 5. backup/migration_command.txt FAILED: marker -> BLOCK
        c5 = clone_case("cmd_file_failed")
        (c5 / "backup" / "migration_command.txt").write_text("FAILED:MIGRATE real_lua_bak_01:fp1:ERR:io_fail:200", encoding="utf-8")
        code, rep = run_audit(c5)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "command_file_failed" in codes, f"Case 5 failed: {rep}"
        passed += 1
        print("[PASS] 5. backup/migration_command.txt FAILED: marker -> exit 1 (command_file_failed)")

        # 6. backup/migration_report.json status=pending -> BLOCK
        c6 = clone_case("report_pending")
        rep_file = c6 / "backup" / "migration_report.json"
        obj = json.loads(rep_file.read_text(encoding="utf-8"))
        obj["status"] = "pending"
        obj["summary"]["unmigratedKeys"] = 1
        rep_file.write_text(json.dumps(obj), encoding="utf-8")
        code, rep = run_audit(c6)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "migration_report_not_verified" in codes and "migration_keys_incomplete" in codes, f"Case 6 failed: {rep}"
        passed += 1
        print("[PASS] 6. migration_report.json status=pending -> exit 1 (migration_report_not_verified)")

        # 7. Active maintenance lock + VCM redline + active .tx/.biztx + legacy worlds/ -> BLOCK
        c7 = clone_case("multi_fault")
        (c7 / "backup" / "migration_maintenance.lock").write_text("LOCKED:startup_migration_failed:300", encoding="utf-8")
        (c7 / "VCMVehicleStorage").mkdir()
        (c7 / "VCMVehicleStorage" / "veh_1.json").write_text("{}", encoding="utf-8")
        (c7 / "worlds").mkdir()
        (c7 / "tx" / "craps_round.biztx").write_text("OPEN:craps:300", encoding="utf-8")
        (c7 / "casino").mkdir(exist_ok=True)
        (c7 / "casino" / "craps.tx").write_text("LOCKED:craps_partial_commit:alice", encoding="utf-8")
        code, rep = run_audit(c7)
        codes = {f["code"] for f in rep["findings"]}
        for expected in ("maintenance_locked", "vcm_redline_violation", "legacy_worlds_dir", "biztx_open", "tx_locked"):
            assert expected in codes, f"Missing {expected} in {codes}"
        assert code == 1
        passed += 1
        print("[PASS] 7. Multi-fault (maintenance lock + VCM redline + worlds/ + .biztx + .tx) -> exit 1")

        # 8. Dual-slot JSON without companion .tx -> BLOCK
        c8 = clone_case("missing_tx")
        for f in (c8 / "currency").glob("*.tx"):
            f.unlink()
        code, rep = run_audit(c8)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "dual_slot_missing_tx" in codes, f"Case 8 failed: {rep}"
        passed += 1
        print("[PASS] 8. Dual-slot JSON missing companion .tx -> exit 1 (dual_slot_missing_tx)")

        # 9. Healthy handbook dual-slot (account + seq + .migrated, no .tx) already in base_ok
        code, rep = run_audit(base_ok)
        assert code == 0 and rep["summary"]["dual_slot_groups_checked"] >= 2, f"Case 9 failed: {rep}"
        passed += 1
        print("[PASS] 9. Healthy Survivor Handbook dual-slot (account+seq+.migrated, no .tx) -> exit 0")

        # 10. Established generic dual-slot missing non-latest partner slot (_1.json deleted while OK:2 and _0.json exist)
        c10 = clone_case("missing_partner_slot")
        partner_files = sorted((c10 / "currency").glob("*_1.json"))
        assert partner_files, "No _1.json partner slot found"
        partner_files[0].unlink()
        code, rep = run_audit(c10)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "dual_slot_missing_partner" in codes, f"Case 10 failed: {rep}"
        passed += 1
        print("[PASS] 10. Established dual-slot missing non-latest partner slot -> exit 1 (dual_slot_missing_partner)")

        # 11. Cold backup indexFingerprint tampered -> BLOCK
        c11 = clone_case("tampered_index_fp")
        idx_file = c11 / "backup" / "real_lua_bak_01_index.json"
        idx_obj = json.loads(idx_file.read_text(encoding="utf-8"))
        idx_obj["indexFingerprint"] = "0000000000000000_0"
        idx_file.write_text(json.dumps(idx_obj), encoding="utf-8")
        code, rep = run_audit(c11)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "backup_index_tampered" in codes, f"Case 11 failed: {rep}"
        passed += 1
        print("[PASS] 11. Cold backup indexFingerprint tampered -> exit 1 (backup_index_tampered)")

        # 12. Cold backup index missing, only orphan shard remains -> BLOCK
        c12 = clone_case("orphan_shard")
        (c12 / "backup" / "real_lua_bak_01_index.json").unlink()
        code, rep = run_audit(c12)
        codes = {f["code"] for f in rep["findings"]}
        assert code == 1 and "backup_index_missing" in codes, f"Case 12 failed: {rep}"
        passed += 1
        print("[PASS] 12. Cold backup index missing with orphan shard -> exit 1 (backup_index_missing)")

        # 13. Verified report with historical guild ledger warnings -> OK (exit 0) with non-blocking WARN
        c13 = clone_case("historical_ledger_warning")
        rep_path = c13 / "backup" / "migration_report.json"
        rep_obj = json.loads(rep_path.read_text(encoding="utf-8"))
        rec = rep_obj.setdefault("currencyReconciliation", {"status": "verified"})
        rec["warningCount"] = 2
        cur_map = rec.setdefault("currencies", {})
        cur_map.setdefault("recipe_pages", {})["warnings"] = [
            "JLent:guild_totals_regressed(shop=0,canonical_mark=1)"
        ]
        cur_map.setdefault("research_data", {})["warnings"] = [
            "ling:guild_totals_regressed(shop=0,canonical_mark=5)"
        ]
        rep_path.write_text(json.dumps(rep_obj), encoding="utf-8")
        code, rep = run_audit(c13)
        warn_codes = {w["code"] for w in rep["warnings"]}
        assert code == 0 and rep["blocking_count"] == 0 and "historical_ledger_discrepancy" in warn_codes, f"Case 13 failed: {rep}"
        passed += 1
        print("[PASS] 13. Verified report with historical guild ledger warnings -> exit 0 (non-blocking WARN)")

    print(f"ALL {passed}/{passed} Step 4 real-Lua offline audit tool tests PASSED.")


if __name__ == "__main__":
    main()
