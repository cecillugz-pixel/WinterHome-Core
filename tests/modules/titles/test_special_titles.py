#!/usr/bin/env python3
"""Offline source contract for six permanent administrator-granted Core titles."""
import json
from pathlib import Path

root = Path(__file__).resolve().parents[3]
names = ["雷霆骚男", "拉完了", "不死老乔", "核子可乐", "疑似人类", "回档仙人"]
defs = (root / "src/modules/titles/shared/WH_TitleDefinitions.lua").read_text(encoding="utf-8")
overhead = (root / "src/modules/titles/client/WH_Overhead.lua").read_text(encoding="utf-8")
progress = (root / "src/modules/progression/server/WH_Progress.lua").read_text(encoding="utf-8")
honor = (root / "src/modules/progression/client/WH_HonorClient.lua").read_text(encoding="utf-8")
for language in ("CN", "CH", "EN"):
    values = json.loads((root / f"config/translations/42/shared/{language}/IG_UI.json").read_text(encoding="utf-8"))
    for rank, name in enumerate(names, 1):
        assert values[f"IGUI_WH_title_special{rank}"] == name
        assert defs.count(f"getText('IGUI_WH_title_special{rank}')") == 1
assert "local marks = rec.special and 0 or (4 - rec.rank)" in overhead
assert "expires=special and 253402300799 or W.ends(W.week())" in progress
assert "t.board=='special' or t.rank<=3" in honor
special_rows = defs.split("D.special={", 1)[1].split("\n}", 1)[0]
assert special_rows.count("bonus=0,") == 6
print("Six permanent administrator-granted title contracts passed")
