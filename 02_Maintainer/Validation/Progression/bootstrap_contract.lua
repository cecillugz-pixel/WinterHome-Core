local root=arg[1]
local media=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/'
package.path=media..'media/lua/shared/?.lua;'..media..'media/lua/server/?.lua;'..package.path
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local files={};local writes=0
function isClient()return false end
package.loaded['MewrenActivity/Tasks/MAT_Config']={read=function(path,bundled)
 if not bundled then return files[path] end
 local f=io.open(media..path);if not f then return nil end;local text=f:read('*a');f:close();return text
end,write=function(path,text)files[path]=text;writes=writes+1 end}
function listFilesInZomboidLuaDirectory(path)
 local rows={};for name in pairs(files)do if name:sub(1,#path+1)==path..'/' then rows[#rows+1]=name end end
 return {size=function()return #rows end,get=function(_,i)return rows[i+1]end}
end
local B=require '00_WinterHome_ConfigDefaults'
local cfg='MewrenActivityCenter/tasks/daily/config.json'
assert(J.decode(files[cfg]).daily.taskCount==7)
local first=writes;B.install();assert(writes==first)
files[cfg]=J.encode({schemaVersion=1,enabled=true,daily={taskCount=5,maxRewardClaims=2,reward={amount=50}}})
local task='MewrenActivityCenter/tasks/daily/definitions/daily_kill_050.task.json'
local d=J.decode(files[task]);d.rewards=nil;files[task]=J.encode(d)
files['MewrenActivityCenter/tasks/daily/state/untouched.json']='sentinel'
B.install()
assert(J.decode(files[cfg]).daily.taskCount==7 and J.decode(files[cfg]).daily.maxRewardClaims==3)
assert(J.decode(files[task]).rewards.guildReputation==20)
assert(files['WinterHome/migration-backups/daily-config.json'])
assert(files['MewrenActivityCenter/tasks/daily/state/untouched.json']=='sentinel')
print('PASS Workshop bundled defaults: fresh install, repeat boot idempotence, old config backup and 7/3 migration, configured reputation, player state untouched')

local customized=files['Titles/titles.json']:gsub('杀戮之王','保留自定义名称')
files['Titles/titles.json']=nil;files['WinterHome/titles.json']=customized
B.install();assert(files['Titles/titles.json']==customized and files['WinterHome/titles.json']==customized)
files['Titles/titles.json']='existing target sentinel';B.install();assert(files['Titles/titles.json']=='existing target sentinel')
print('PASS title folder migration: legacy customization copied before defaults, original retained, existing Titles configuration never overwritten')

local path='WinterHome/config.json'
local progression=J.decode(files[path])
assert(progression.packs[1].threshold==1000 and progression.packs[2].threshold==2500 and progression.packs[3].threshold==5000)
progression.packs[2].threshold=2000;progression.packs[3].threshold=3000
progression.packs[2].items={{type='Base.Plank',count=2}}
files[path]=J.encode(progression);files['WinterHome/guild-pack-thresholds-v2.json']=nil
files['WinterHome/packs_player_0.json']='existing weekly claim receipt'
B.install();local migrated=J.decode(files[path])
assert(migrated.packs[2].threshold==2500 and migrated.packs[3].threshold==5000 and migrated.packs[2].items[1].count==2)
assert(files['WinterHome/packs_player_0.json']=='existing weekly claim receipt')
local snapshot=files[path];B.install();assert(files[path]==snapshot)
migrated.packs[2].threshold=2800;files[path]=J.encode(migrated);files['WinterHome/guild-pack-thresholds-v2.json']=nil
B.install();assert(J.decode(files[path]).packs[2].threshold==2800)
print('PASS resource thresholds: new defaults 1000/2500/5000, old defaults migrate once, contents and claims preserved, customized values retained')

local legacy=J.decode(files[path]);legacy.packs[1].items={};legacy.packs[3].items={}
files[path]=J.encode(legacy);files['WinterHome/guild-pack-firearms-v1.json']=nil
B.install();local armed=J.decode(files[path])
assert(armed.packs[1].items[1].type=='Base.M9A4_cat' and armed.packs[1].items[3].count==2)
assert(armed.packs[2].items[1].type=='Base.Plank' and armed.packs[2].threshold==2800)
assert(armed.packs[3].items[1].type=='Base.HK416_cat' and armed.packs[3].items[3].type=='Base.556Box')
assert(files['WinterHome/packs_player_0.json']=='existing weekly claim receipt')
local before=files[path];B.install();assert(files[path]==before)
print('PASS firearm pack migration: fill empty tiers only, preserve customized rewards/thresholds and claims, repeat startup is idempotent')
