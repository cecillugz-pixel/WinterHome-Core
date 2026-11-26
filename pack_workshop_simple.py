#!/usr/bin/env python3
"""Simple local Workshop folder builder: copies files per config/build/path-map.json."""
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
MAP_FILE = ROOT / "config" / "build" / "path-map.json"
VERSION_FILE = ROOT / "VERSION"
OUT_DIR = ROOT / "dist" / "01_Workshop_Upload_Mewren_ActivityCenter"


def main():
    if not MAP_FILE.is_file():
        print("[错误] 未找到 config/build/path-map.json，请把脚本放在 WinterHome-Core 根目录。")
        return 1

    data = json.loads(MAP_FILE.read_text(encoding="utf-8"))
    entries = data.get("entries", [])
    version = VERSION_FILE.read_text(encoding="utf-8").strip() if VERSION_FILE.is_file() else data.get("version", "dev")

    if OUT_DIR.exists():
        shutil.rmtree(OUT_DIR)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    missing = []
    copied = 0
    for row in entries:
        src = ROOT / row["source"]
        dst = OUT_DIR / row["output"]
        if not src.is_file():
            missing.append(row["source"])
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        copied += 1

    if missing:
        print(f"[警告] 有 {len(missing)} 个源文件缺失：")
        for m in missing[:10]:
            print("  -", m)
        return 1

    # Write lightweight build identity Lua file so in-game logs show version
    id_file = OUT_DIR / "Contents" / "mods" / "Mewren_ActivityCenter" / "42" / "media" / "lua" / "shared" / "WinterHome" / "00_WH_BuildIdentity.lua"
    id_file.parent.mkdir(parents=True, exist_ok=True)
    id_file.write_text(
        f'WinterHomeBuildInfo = {{version={json.dumps(version)},sourceCommit="local",development=false}}\n'
        'print("[WinterHome-Core] version="..WinterHomeBuildInfo.version.." side="..((isServer and isServer()) and "server" or "client/SP"))\n',
        encoding="utf-8",
    )

    print(f"[成功] 已按 path-map.json 复制完成，共 {copied} 个文件。")
    print(f"[输出目录] {OUT_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
