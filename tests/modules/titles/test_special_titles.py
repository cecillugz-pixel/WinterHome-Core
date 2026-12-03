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
# Special titles use the same server-side JSON-name source as weekly titles.
# The live external Titles/titles.json may predate this group; the bundled defaults
# supply it without overwriting the operator's existing settings.
bundled = json.loads((root / "config/defaults/42/Titles/titles.json").read_text(encoding="utf-8"))
for rank, name in enumerate(names, 1):
    row = bundled["titles"]["special"][rank - 1]
    assert row["name"] == name and row["enabled"] is True and row["bonus"] == 0
config_code = (root / "src/modules/progression/server/WH_Config.lua").read_text(encoding="utf-8")
server_code = (root / "src/modules/titles/server/WH_ChatTitlesServer.lua").read_text(encoding="utf-8")
assert "cfg.titles.special=bundled.titles.special" in config_code
assert "separate-weekly-activity-v2" in config_code
assert "#rows>=6 and #rows<=SPECIAL_LIMIT" in config_code
assert "rank=#rows+1" in config_code
assert "args.revision~=revision" in config_code
assert "doc.titles.special[rank]" in config_code
assert "rank>64" in progress
assert "specialTitleSave" in honor
assert "Events.OnFillWorldObjectContextMenu" in honor
assert "(definitions and definitions.special) or D.special" in defs
assert "if board=='special' then entry.color=d.color end" in server_code
assert "if not result.special then" in server_code
# Reproduce getText() returning its untranslated key and verify the name used by
# the shared definition lookup still comes from the configured JSON records.
from test_title_align import run_lua
special_source = (root / "src/modules/titles/shared/WH_TitleDefinitions.lua").read_text(encoding="utf-8")
configured_rows = ",".join("{name=" + repr(name) + ",enabled=true,bonus=0,color={r=1,g=1,b=1}}" for name in names)
run_lua(
    "getText=function(key)return key end\n"
    "local D=(function()\n" + special_source + "\nend)()\n"
    "local config={special={" + configured_rows + "}}\n"
    + "\n".join(
        "assert(D.get(config,'special'," + str(rank) + ").name==" + repr(name) + ")"
        for rank, name in enumerate(names, 1)
    )
    + "\nassert(D.get(config,'special',1).bonus==0)\n"
)
print("Six permanent administrator-granted title contracts passed")
