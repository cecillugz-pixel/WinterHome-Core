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

local path='MewrenGuild/WeeklyActivity/config.json'
assert(files[path]==nil,'mod must not auto-create guild weekly activity config')
assert(J.decode(files['WinterHome/config.json']).packs==nil,'weekly currency defaults must not bundle resource rewards')
files[path]='operator supplied config sentinel'
files['WinterHome/packs_player_0.json']='existing weekly claim receipt'
B.install()
assert(files[path]=='operator supplied config sentinel')
assert(files['WinterHome/packs_player_0.json']=='existing weekly claim receipt')
for path in pairs(files) do
 assert(not path:find('guild%-pack%-thresholds') and not path:find('guild%-pack%-firearms'),'removed pack migrations must not run')
end
print('PASS manual-only guild weekly configuration: no generated file, no embedded resource defaults, no legacy pack migration, operator config and claim receipts untouched')
