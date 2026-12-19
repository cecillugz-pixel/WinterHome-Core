"""Cross-mod currency artwork has one Core owner; preserve its reviewed bytes and format."""
import hashlib
import json
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[3]
mapping = json.loads((ROOT / "config/build/path-map.json").read_text(encoding="utf-8"))
manifest = json.loads((ROOT / "docs/release-0.9.51-current-manifest.json").read_text(encoding="utf-8"))
paths = {r["output"]: r["source"] for r in mapping["entries"]}
hashes = {r["path"]: r["sha256"] for r in manifest["files"]}
for name in ("Journal_Coin.png", "pages.png", "research.png"):
    output = "Contents/mods/Mewren_ActivityCenter/42/media/textures/WinterHomeCore/Currency/" + name
    data = (ROOT / paths[output]).read_bytes()
    assert hashlib.sha256(data).hexdigest() == hashes["01_Workshop_Upload_Mewren_ActivityCenter/" + output]
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    assert struct.unpack(">II", data[16:24]) == (128, 128)
    assert data[25] == 3
    assert b"tRNS" in data
print("PASS canonical Core currency artwork, dimensions, transparency and manifest hashes")
