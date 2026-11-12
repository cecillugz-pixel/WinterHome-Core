#!/usr/bin/env python3
"""Create a standalone B42 Workshop-style preview ZIP without touching Core."""
from pathlib import Path
import zipfile
import json
import hashlib
ROOT=Path(__file__).resolve().parent
MOD=ROOT/'Contents'/'mods'/'Mewren_WorldEvents'/'42'
OUT=ROOT/'dist'/'WinterHome_WorldEvents_Preview_v0.1.0.zip'
files=sorted((ROOT/'Contents').rglob('*'))
required=['media/lua/shared/WHWE_Config.lua','media/lua/server/WHWE_Server.lua','media/lua/client/WHWE_Client.lua','mod.info']
for path in required:
    if not (MOD/path).is_file():raise SystemExit('Missing: '+path)
OUT.parent.mkdir(parents=True,exist_ok=True)
with zipfile.ZipFile(OUT,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
    for file in files:
        if file.is_file():z.write(file,Path('WinterHome_WorldEvents_Preview_v0.1.0')/file.relative_to(ROOT))
with zipfile.ZipFile(OUT) as z:
    assert z.testzip() is None
print(json.dumps({'file':str(OUT),'bytes':OUT.stat().st_size,'sha256':hashlib.sha256(OUT.read_bytes()).hexdigest()},indent=2))
