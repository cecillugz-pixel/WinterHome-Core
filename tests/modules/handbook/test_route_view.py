from pathlib import Path
import json,ctypes,ctypes.util
p=Path(__file__).resolve().parents[3]
base=p/'config/defaults/42/MewrenActivityCenter/tasks/mainline'
chapters=[json.loads(n.read_text(encoding='utf-8')) for n in (base/'chapters').glob('*.chapter.json')]
tasks={}
for n in (base/'definitions').glob('hb_*.main.json'):
 v=json.loads(n.read_text(encoding='utf-8'));tasks[v['id']]=v
chapters.sort(key=lambda x:x['order'])
for ch in chapters:
 ch['status']='active' if ch['order']==1 else ('locked' if ch['available'] else 'unopened')
 ch['tasks']=[dict(tasks[t],status=('claimed' if t=='hb_01_01' else 'active' if t=='hb_01_02' else 'locked' if ch['available'] else 'unopened'),progress=0,target=tasks[t]['objective'].get('target',1),claimable=False) for t in ch['tasks']]
fixture={'chapters':chapters,'currentChapterIdx':1,'pendingLegacy':[{'legacyId':'old1','title':'old reward','status':'review','rewards':[{'item':'Base.HuntingKnife','amount':1,'label':'Knife'}]}]}
def lua(v):
 if isinstance(v,dict):return '{'+','.join('['+lua(k)+']='+lua(x) for k,x in v.items())+'}'
 if isinstance(v,list):return '{'+','.join(map(lua,v))+'}'
 if isinstance(v,str):return json.dumps(v,ensure_ascii=False)
 if isinstance(v,bool):return str(v).lower()
 if v is None:return 'nil'
 return str(v)
source='CLIENT_PATH='+lua(str(p/'src/modules/mainline/client/MML_Client.lua'))+'\nWINDOW_PATH='+lua(str(p/'src/modules/activity/client/MAC_TasksUI.lua'))+'\nFIXTURE='+lua(fixture)+'\n'+Path(__file__).with_name('route_view_contract.lua').read_text(encoding='utf-8')
library=ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3')
if not library: print('SKIP: Lua 5.3/5.4 shared library not available');raise SystemExit(0)
lib=ctypes.CDLL(library);lib.luaL_newstate.restype=ctypes.c_void_p
lib.luaL_openlibs.argtypes=[ctypes.c_void_p];lib.luaL_loadstring.argtypes=[ctypes.c_void_p,ctypes.c_char_p];lib.lua_pcallk.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_longlong,ctypes.c_void_p];lib.lua_tolstring.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p];lib.lua_tolstring.restype=ctypes.c_char_p;lib.lua_close.argtypes=[ctypes.c_void_p]
s=lib.luaL_newstate();lib.luaL_openlibs(s)
rc=lib.luaL_loadstring(s,source.encode()) or lib.lua_pcallk(s,0,0,0,0,None)
if rc: print(lib.lua_tolstring(s,-1,None).decode());raise SystemExit(1)
lib.lua_close(s)
