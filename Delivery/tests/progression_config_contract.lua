local root=assert(arg[1]);local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'shared/?.lua;'..base..'server/?.lua;'..package.path
function getTimestamp()return 1793650000 end
local files={};local J=require 'MewrenActivity/Tasks/MAT_JSON'
package.loaded['MewrenActivity/Tasks/MAT_Config']={read=function(p)return files[p]end,write=function(p,s)files[p]=s end}
local cfg={schemaVersion=1,weeklyRewards={kills={['1']=false,['4']=40},survival={},guild={['3']=3}},packs={{threshold=1000,items={}},{threshold=2000,items={{type='Base.Plank',count=2}}},{threshold=3000,items={}}}}
local PACK_FILE='MewrenGuild/WeeklyActivity/config.json'
local packDocument={schemaVersion=1,packs=cfg.packs};cfg.packs=nil
files[PACK_FILE]=J.encode(packDocument)
files['WinterHome/config.json']=J.encode(cfg)
local F=require 'WinterHome/WH_Config';local good=F.reload(true);assert(good.packs[2].items[1].count==2 and good.weeklyRewards.kills['4']==40)
files['WinterHome/config.json']='corrupt json';assert(F.reload(true)==good and F.error)
packDocument.packs[2].threshold=900;files['WinterHome/config.json']=J.encode(cfg);files[PACK_FILE]=J.encode(packDocument);assert(F.reload(true)==good)
packDocument.packs[2].threshold=2200;files[PACK_FILE]=J.encode(packDocument);cfg.weeklyRewards.guild['4']=4;files['WinterHome/config.json']=J.encode(cfg);assert(F.reload(true)==good)
cfg.weeklyRewards.guild['4']=nil;files['WinterHome/config.json']=J.encode(cfg);assert(F.reload(true).packs[2].threshold==2200)
files['WinterHome/config.json']='corrupt json';package.loaded['WinterHome/WH_Config']=nil
F=require 'WinterHome/WH_Config';assert(F.reload(true).packs[2].threshold==2200)
print('PASS progression config: explicit missing currency fields, ranks 4-10, hot-updated pack thresholds/items, corrupt JSON/invalid ranks/thresholds retain last valid config across reload and reboot')
local defs=require 'WinterHome/WH_TitleDefinitions'
local titles=J.decode(J.encode(defs.defaults))
files['WinterHome/config.json']=J.encode(cfg)
files['Titles/titles.json']=J.encode({schemaVersion=1,titles=titles})
local updated=F.reload(true);assert(updated.titles.kills[1].name=='杀戮之王')
titles.kills[1].name='新名称';titles.kills[1].bonus=.2
files['Titles/titles.json']=J.encode({schemaVersion=1,titles=titles})
assert(F.reload(true).titles.kills[1].name=='新名称','titles file alone must invalidate reload signature')
assert(F.current.titles.kills[1].bonus==.2)
print('PASS separate titles.json hot reload detects name/property changes without requiring weekly reward config edits')

-- Absence/deletion must disable the feature even when a legacy config/cache has tiers.
files[PACK_FILE]=nil
cfg.packs={{threshold=1,items={{type='Base.LegacyGun',count=1}}}}
files['WinterHome/config.json']=J.encode(cfg)
local noPacks=F.reload(true)
assert(#noPacks.packs==0 and noPacks.weeklyRewards.kills['4']==40)
assert(files[PACK_FILE]==nil)
files[PACK_FILE]=J.encode(packDocument)
assert(F.reload(true).packs[2].threshold==2200,'installing the separate file must hot-enable packs')
files[PACK_FILE]=nil
package.loaded['WinterHome/WH_Config']=nil;F=require 'WinterHome/WH_Config'
assert(#F.reload(true).packs==0,'restart must not restore deleted/manual-only pack config from cache')
print('PASS separate MewrenGuild/WeeklyActivity config: no generation, legacy embedded packs ignored, missing/deleted file disables rewards, manual install and hot update work without touching weekly cash/titles')
