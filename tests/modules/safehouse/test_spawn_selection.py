"""Structural regression for B42 respawn ownership (no game runtime required)."""
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[3] / "src/modules/safehouse/client/Spawn.lua"
code = SOURCE.read_text(encoding="utf-8")

# One death-point provider: the vanilla CoopMapSpawnSelect "WithPlayer" entry.
assert "WHSH:death" not in code
assert "whGetDeath" not in code
assert "whSetDeath" not in code
assert "Events.OnPlayerDeath" not in code
assert "function CoopMapSpawnSelect:" not in code

# No duplicate region bridge for vanilla respawn options, including WithPlayer1.
assert "selected.key:sub(1,10)=='WHSH:area:'" in code
assert "SafehouseAllowRespawn" in code
assert "whCanRespawn" in code
print("safehouse spawn ownership regression passed")
