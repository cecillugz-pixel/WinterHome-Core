#!/usr/bin/env python3
"""Strict static checks; does not claim to implement the actual PZ runtime."""
import json,re,zipfile
from pathlib import Path
root=Path(__file__).resolve().parents[1]
base=root/'Contents/mods/Mewren_WorldEvents/42'
lua=list((base/'media/lua').rglob('*.lua'))
assert len(lua)==8, lua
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
assert 'if kind == "airdrop" and not manual then state.nextAt[kind]' in s
assert 'setIgnoreRemoveSandbox(true)' in next(p.read_text(encoding='utf-8') for p in lua if p.name=='WHWE_Airdrop.lua')
assert 'InventoryItemFactory.CreateItem' not in '\n'.join(p.read_text(encoding='utf-8') for p in lua if p.name in ('WHWE_Server.lua','WHWE_Airdrop.lua')), 'B42 Lua global regression'
assert 'OnObjectAboutToBeRemoved.Add(S.onObjectAboutToBeRemoved)' in s
assert 'Airdrop.find(square,e.id)' in s
assert 'Airdrop.contentsSignature' in s and 'Airdrop.matchesLoot' in s
assert 'checkAirdropClaimed()' in s
assert 'SaveBossSettings' in s and 'AddBossPoint' in s and 'RemoveBossPoint' in s
assert 'state.settings.boss.points' in s and 'state.settings.airdrop' in s
assert 'parseBossStartTime' in s and 'startMinute = b.startMinute' in s
assert 'BOSS_START_MINUTE' not in s and 'BOSS_NOTICE_MINUTE' not in s
assert 'bossStartTime=formatBossStartTime(state.settings.boss.startMinute)' in s
assert 'local warnedSlot = noticeMinute > startMinute and (slot + DAY_MS) or slot' in s
assert 'startTime=self.bossTime:getText()' in (base/'media/lua/client/WHWE_AdminUI.lua').read_text(encoding='utf-8')
assert 'hudRadius = 200' in (base/'media/lua/shared/WHWE_Config.lua').read_text(encoding='utf-8')
assert 'pointPool(kind)' in s and 'state.settings.boss.enabled' in s
ui=(base/'media/lua/client/WHWE_AdminUI.lua').read_text(encoding='utf-8')
assert 'self.pages={sites={},loot={},test={},bossSites={},bossTest={},bossPrivate={}}' in ui
assert 'StartBossRewardTrial' in ui and 'StopBossRewardTrial' in ui
assert 'PreviewPrivateBossSettlement' not in ui and 'PayoutPrivateBossTest' not in ui
assert 'function U:onBossForceHere()' in ui and 'function U:onBossStop()' in ui
assert 'self.kindBoss=' not in ui, 'Boss controls must not be hidden under Airdrop test tabs'
assert 'snapshot.hudRadius' in (base/'media/lua/client/WHWE_BossHUD.lua').read_text(encoding='utf-8')
assert 'e.phase == "pending" or e.phase == "spawned"' in s
assert 'pushBossHud(now)' in s, 'pending trial HUD is sent to everyone'
assert 'for _,kind in ipairs(KINDS) do' in s[s.index('function S.onChunkLoaded(chunk)'):], 'Boss must react to target chunk loading'
assert ('if kind~="airdrop" and placed==false' in s[s.index('function S.onChunkLoaded(chunk)'):]), (
    'Both public and private Boss must respond to chunk-loaded spawn failures')
assert 'if event and event.rewardTrial then return true end' in s, (
    'Private Boss must never call global megaphone')
assert 'broadcast("Started", {event=serialize(e)})' in s
assert 'broadcast("Ended", {event=serialize(e)' in s
assert 'broadcast("Started", {event=serialize(e)})' in s
assert 'broadcast("Ended", {event=serialize(e)' in s
assert 'boss.RegisterWorldBossDamageHandler,S.recordBossDamage' in s
assert 'Events.OnTick.Add(tickBossScores)' in s and 'BOSS_HUD_UPDATE_MS = 5000' in s
assert 'e.scores={totals={},top={},byPlayer={}}' in s and 'state.bossHistory' in s
assert 'rewardTrial=e.rewardTrial == true' in s
assert 'BOSS_REWARD_MIN_DAMAGE = 20' in s and 'WinterHomeGrowth.ClassifiedBlueprintDossier' not in s
assert 'math.max(400, 1500-rank*100)' in s
assert 'rank<=5 and (10-rank)' in s and 'rank<=10 and 4' in s
assert 'rank<=5 and (10-rank) or (rank<=10 and 4 or 3)' in s
assert 'rank<=20' not in s, 'Rank 11+ stays at 3 pages'
assert 'state.bossRewardDays[key]=day' in s and 'payPendingBossPrizes(player)' in s
assert 'pcall(market.AddCoins,player,claim.coins)' in s
assert 'pcall(growth.grantRecipePages,player,claim.pages,receipt)' in s
assert 'WHWE:boss:' in s and 'rewardReceipts[receipt]' in s
assert 'AckBossReward' in s and 'popupConfirmed=true' in s
assert 'sendAddItemToContainer' not in s and 'inventory:AddItem' not in s
popup=(base/'media/lua/client/WHWE_RewardPopup.lua').read_text(encoding='utf-8')
assert 'Journal_Coin.png' in popup and 'Symbols/pages.png' in popup
assert 'AckBossReward' in popup and 'ISButton:new' in popup
assert 'getTexture(entry.icon)' in popup and 'RewardPopup.show' in popup
assert '(kind=="boss" or kind=="bossRewardTrial") and reason=="defeated"' in s
assert 'local scores=e.scores' in s and 'and testBossScores or' not in s
assert 'BossHUD_MinRewardDamage' in (base/'media/lua/client/WHWE_BossHUD.lua').read_text(encoding='utf-8')

assert 'rewardTrialRoster' not in s and 'outsiderNearby' not in s
assert 'isParticipant' not in s and 'REWARD_TRIAL_SAFETY_RADIUS' not in s
assert 'sendTestSettlement' not in s, 'Old dry-run settlement should be removed'
assert 'PayoutPrivateBossTest' not in s, 'Old manual one-coin payout should be removed'
assert 'command == "StartBossRewardTrial"' in s
assert 'StartBossRewardTrial' in s and 'StopBossRewardTrial' in s
assert 'TEMP_REWARD_TRIAL' in s and 'bossRewardTrial' in s
assert 'claim.trial=true' in s and 'state.bossRewardDays[key]=day' in s
assert 'AddMewCoins' not in s and 'PayoutPrivateBossTest' not in s
assert 'if event and event.rewardTrial then return true end' in s, 'Public megaphone bypass'
client=(base/'media/lua/client/WHWE_Client.lua').read_text(encoding='utf-8')
assert 'command=="Started" or command=="Updated"' in client
assert 'active[args.event.kind]=args.event' in client
hud=(base/'media/lua/client/WHWE_BossHUD.lua').read_text(encoding='utf-8')
assert 'BossHUD_Pending' in hud and 'BossHUD_AwaitingArrival' in hud
assert 'instanceItem(bagId)' in next(p.read_text(encoding='utf-8') for p in lua if p.name=='WHWE_Airdrop.lua')
assert 'not item:match("^[^%.%s]+%.[^%.%s]+$")' in s, 'hyphenated modded IDs must pass format check'
assert (base/'media/lua/client/WHWE_ItemPicker.lua').exists(), 'item selector missing'
assert 'getAllItems()' in (base/'media/lua/client/WHWE_ItemPicker.lua').read_text(encoding='utf-8')
assert 'pcall(instanceItem,item)' in s, 'bag validation must use the same native constructor'
print(f'PASS: {len(lua)} Lua files with no Chinese source-code text; {len(zh)} matching translation keys; native placement; manual schedule contract')
