#!/usr/bin/env python3
"""Run the real configuration editor against an in-memory filesystem."""
from pathlib import Path
from test_title_align import run_lua

root = Path(__file__).resolve().parents[3]
json_source = (root / 'src/modules/activity/shared/MAC_JSON.lua').read_text(encoding='utf-8')
config_source = (root / 'src/modules/progression/server/WH_Config.lua').read_text(encoding='utf-8')
defaults = (root / 'config/defaults/42/Titles/titles.json').read_text(encoding='utf-8')
harness = r'''
local J=(function()
''' + json_source + r'''
end)()
local path='Titles/titles.json'
local backupPath='Titles/titles-backup.json'
local original=[==[
''' + defaults + r'''
]==]
local files={[path]=original,['media/WinterHomeDefaults/Titles/titles.json']=original,
 ['WinterHome/config.json']='{"schemaVersion":1,"weeklyRewards":{"kills":{},"survival":{},"guild":{}}}'}
local writes,broadcasts=0,0
local failWrite,failBackup=false,false
local F={read=function(p)return files[p] end,write=function(p,v)
 -- Reproduce the B42 writer restriction observed in the dedicated-server log.
 assert(p:match('%.json$'),'writer unavailable: '..p)
 if failBackup and p==backupPath then failBackup=false;error('simulated backup failure') end
 if failWrite and p==path then failWrite=false;error('simulated write failure') end
 files[p]=v;writes=writes+1
end}
local backup={}
package.preload['MewrenActivity/Tasks/MAT_Config']=function()return F end
package.preload['MewrenActivity/Tasks/MAT_JSON']=function()return J end
package.preload['WinterHome/WH_Store']=function()return {load=function()return backup end,save=function()end} end
package.preload['WinterHome/WH_TitleDefinitions']=function()return {defaults={}} end
getTimestamp=function()return 100 end
WinterHomeChatTitlesServer={configChanged=function()broadcasts=broadcasts+1 end}
local function loadConfig()
 return (function()
''' + config_source + r'''
 end)()
end
local C=loadConfig()
local rows,rev,limit=C.specialSnapshot()
assert(#rows==6 and limit==64 and rev==1)
local function request(rank,name,color,enabled,r)
 return C.saveSpecial({rank=rank,name=name,color=color,enabled=enabled,revision=r})
end
local rgb={r=31/255,g=177/255,b=219/255}
local ok,code,rank=request(0,'New title',rgb,true,rev)
assert(ok and code=='saved' and rank==7)
assert(broadcasts==2 and files[backupPath]==original)
local doc=J.decode(files[path]);assert(#doc.titles.special==7)
local before=J.decode(original)
for _,board in ipairs({'kills','survival','guild'}) do
 assert(J.encode(doc.titles[board])==J.encode(before.titles[board]))
end
for i=1,6 do assert(J.encode(doc.titles.special[i])==J.encode(before.titles.special[i])) end
assert(doc.titles.special[7].bonus==0)
local n=writes
assert(not request(7,'Stale edit',rgb,true,rev) and writes==n)
rows,rev=C.specialSnapshot()
assert(not request(0,'New title',rgb,true,rev) and writes==n)
assert(not request(7,'Bad <name>',rgb,true,rev) and writes==n)
assert(not request(7,'Bad color',{r=2,g=0,b=0},true,rev) and writes==n)
assert(not request(7,'NaN',{r=0/0,g=0,b=0},true,rev) and writes==n)
assert(not request(8,'Gap',rgb,true,rev) and writes==n)
assert(request(7,'Renamed',rgb,false,rev))
rows,rev=C.specialSnapshot()
assert(#rows==7 and rows[7].name=='Renamed' and rows[7].enabled==false)
local stable=files[path]
local priorWrites,priorBroadcasts=writes,broadcasts
failBackup=true
local failed,reason=request(7,'Backup failed',rgb,true,rev)
assert(not failed and reason=='storage_error')
assert(files[path]==stable and writes==priorWrites and broadcasts==priorBroadcasts)
assert(C.specialSnapshot()[7].name=='Renamed')
failWrite=true
assert(not request(7,'Failed',rgb,true,rev))
assert(files[path]==stable and C.specialSnapshot()[7].name=='Renamed')
C=loadConfig()
rows,rev=C.specialSnapshot()
assert(#rows==7 and rows[7].enabled==false)
assert(request(0,'Another',rgb,true,rev))
rows,rev=C.specialSnapshot();assert(#rows==8 and rows[7].name=='Renamed')
-- External truncation is rejected; ownership ranks cannot be silently reused.
local truncated=J.decode(files[path]);table.remove(truncated.titles.special)
files[path]=J.encode(truncated)
assert(C.reload(true).titles.special[8].name=='Another')
assert(C.error and C.specialSnapshot()==nil)
'''
run_lua(harness)
print('Special title editor persistence, validation, append-only and rollback contracts passed')
