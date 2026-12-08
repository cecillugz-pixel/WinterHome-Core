"""NPC permission contract: role capability, not role name or active cheat state."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'tests/modules/titles'))
from test_title_align import run_lua
run_lua('ROOT = '+repr(str(ROOT))+'\n'+r'''
local client,server=true,false
function isClient()return client end
function isServer()return server end
Capability={ToggleGodModHimself='self',ToggleGodModEveryone='others'}
function require(name)assert(name=='MewrenBandit/StationaryMode');return {}end
local N=dofile(ROOT..'/src/modules/npc/shared/API.lua')
local function player(name,allowed,enabled)
    local role={hasCapability=function(_,cap)assert(cap==Capability.ToggleGodModHimself);return allowed end}
    return {getRole=function()return role end,getAccessLevel=function()error('must not inspect role name '..name)end,
        isGodMod=function()error('must not inspect active mode '..tostring(enabled))end}
end
for _,side in ipairs({'client','server'}) do
    client=side=='client';server=side=='server'
    assert(N.Admin(player('admin',true,false)))
    assert(N.Admin(player('管理员',true,false)))
    assert(N.Admin(player('custom',true,true)))
    assert(not N.Admin(player('admin',false,true)))
    assert(not N.Admin(player('user',false,false)))
    assert(not N.Admin({getRole=function()return nil end}))
    assert(not N.Admin(nil))
end
client=false;server=false
assert(N.Admin({}));assert(not N.Admin(nil))
print('NPC admin capability: client/server/custom role, active-mode independence, SP and missing role passed')
''')
