#!/usr/bin/env python3
"""Strict static checks; does not claim to implement the actual PZ runtime."""
import json,re,zipfile
from pathlib import Path
root=Path(__file__).resolve().parents[1]
base=root/'Contents/mods/Mewren_WorldEvents/42'
lua=list((base/'media/lua').rglob('*.lua'))
assert len(lua)==6, lua
for f in lua:
    content=f.read_text(encoding='utf-8')
    assert not re.search(r'[\u3400-\u9fff]',content),f
    assert not re.search(r'AddWorldInventoryItem\s*\([^\n]*[\u3400-\u9fff]',content),f
zh=json.loads((base/'media/lua/shared/Translate/CN/IG_UI.json').read_text(encoding='utf-8'))
en=json.loads((base/'media/lua/shared/Translate/EN/IG_UI.json').read_text(encoding='utf-8'))
assert zh.keys()==en.keys(), 'Language key mismatch '+str(zh.keys()^en.keys())
assert all(k.startswith('IGUI_WHWE_') and isinstance(v,str) and v for k,v in zh.items())
keys=set(re.findall(r'tr\(\s*[\"\']([A-Za-z0-9_]+)[\"\']\s*\)', ''.join(p.read_text(encoding='utf-8') for p in lua)))
missing={f'IGUI_WHWE_{k}' for k in keys}-zh.keys()
assert not missing,missing
s=next(p.read_text(encoding='utf-8') for p in lua if p.name=='WHWE_Server.lua')
assert s.count('forcedPresetId,true)')==2
assert 'forcedPresetId,true,square' in s
assert 'if not manual then state.nextAt[kind]' in s
assert 'setIgnoreRemoveSandbox(true)' in next(p.read_text(encoding='utf-8') for p in lua if p.name=='WHWE_Airdrop.lua')
assert 'InventoryItemFactory.CreateItem' not in '\n'.join(p.read_text(encoding='utf-8') for p in lua if p.name in ('WHWE_Server.lua','WHWE_Airdrop.lua')), 'B42 Lua global regression'
assert 'OnObjectAboutToBeRemoved.Add(S.onObjectAboutToBeRemoved)' in s
assert 'Airdrop.find(square,e.id)' in s
assert 'Airdrop.contentsSignature' in s and 'Airdrop.matchesLoot' in s
assert 'checkAirdropClaimed()' in s
assert 'instanceItem(bagId)' in next(p.read_text(encoding='utf-8') for p in lua if p.name=='WHWE_Airdrop.lua')
assert 'not item:match("^[^%.%s]+%.[^%.%s]+$")' in s, 'hyphenated modded IDs must pass format check'
assert (base/'media/lua/client/WHWE_ItemPicker.lua').exists(), 'item selector missing'
picker=(base/'media/lua/client/WHWE_ItemPicker.lua').read_text(encoding='utf-8')
assert 'ISUI/AdminPanel/ISItemsListViewer' in picker, 'must use vanilla viewer'
assert 'ISUI/AdminPanel/ISItemsListTable' in picker, 'native list required'
assert 'getAllItems()' not in picker, 'duplicate registry forbidden'
assert 'refreshResults' not in picker, 'duplicate search forbidden'
assert 'tab.datas:setOnMouseDoubleClick(tab,P.onDoublePick)' in picker
assert 'tab.addItem=function' in picker
assert 'tab[key]:setVisible(false)' in picker
assert 'pcall(instanceItem,item)' in s, 'bag validation must use the same native constructor'
print(f'PASS: {len(lua)} Lua files with no Chinese source-code text; {len(zh)} matching translation keys; native placement; manual schedule contract')
