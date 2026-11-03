local root=assert(arg[1]);local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'shared/?.lua;'..base..'server/?.lua;'..package.path
function getTimestamp()return 1793650000 end
local files={};local J=require 'MewrenActivity/Tasks/MAT_JSON'
package.loaded['MewrenActivity/Tasks/MAT_Config']={read=function(p)return files[p]end,write=function(p,s)files[p]=s end}
local cfg={schemaVersion=1,weeklyRewards={kills={['1']=false,['4']=40},survival={},guild={['3']=3}},packs={{threshold=1000,items={}},{threshold=2000,items={{type='Base.Plank',count=2}}},{threshold=3000,items={}}}}
files['WinterHome/config.json']=J.encode(cfg)
local F=require 'WinterHome/WH_Config';local good=F.reload(true);assert(good.packs[2].items[1].count==2 and good.weeklyRewards.kills['4']==40)
files['WinterHome/config.json']='corrupt json';assert(F.reload(true)==good and F.error)
cfg.packs[2].threshold=900;files['WinterHome/config.json']=J.encode(cfg);assert(F.reload(true)==good)
cfg.packs[2].threshold=2200;cfg.weeklyRewards.guild['4']=4;files['WinterHome/config.json']=J.encode(cfg);assert(F.reload(true)==good)
cfg.weeklyRewards.guild['4']=nil;files['WinterHome/config.json']=J.encode(cfg);assert(F.reload(true).packs[2].threshold==2200)
files['WinterHome/config.json']='corrupt json';package.loaded['WinterHome/WH_Config']=nil
F=require 'WinterHome/WH_Config';assert(F.reload(true).packs[2].threshold==2200)
print('PASS progression config: explicit missing currency fields, ranks 4-10, hot-updated pack thresholds/items, corrupt JSON/invalid ranks/thresholds retain last valid config across reload and reboot')
local defs=require 'WinterHome/WH_TitleDefinitions'
local titles=J.decode(J.encode(defs.defaults))
files['WinterHome/config.json']=J.encode(cfg)
files['WinterHome/titles.json']=J.encode({schemaVersion=1,titles=titles})
local updated=F.reload(true);assert(updated.titles.kills[1].name=='杀戮之王')
titles.kills[1].name='新名称';titles.kills[1].bonus=.2
files['WinterHome/titles.json']=J.encode({schemaVersion=1,titles=titles})
assert(F.reload(true).titles.kills[1].name=='新名称','titles file alone must invalidate reload signature')
assert(F.current.titles.kills[1].bonus==.2)
print('PASS separate titles.json hot reload detects name/property changes without requiring weekly reward config edits')
