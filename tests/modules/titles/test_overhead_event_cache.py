"""World plaque uses the shared event cache; no timed refresh or packet TTL."""
from pathlib import Path
from test_title_align import HARNESS, run_lua

ROOT=Path(__file__).resolve().parents[3]

def test():
    harness=HARNESS.replace('BOARD',repr('survival')).replace('RANK','2')
    run_lua(harness+'\n'+(ROOT/'src/modules/titles/client/WH_Overhead.lua').read_text()+r'''
sendClientCommand=function()error('rendering must not send a request')end
local ms,clock=5000,100
getTimestampMs=function()return ms end
H.serverNow=function()return clock end
local own=getSpecificPlayer(0)
local x,dead,hidden,canSee=1000,false,false,true
local remote={getUsername=function()return 'Bob' end,
 getX=function()return x end,getY=function()return 10 end,getZ=function()return 0 end,
 getOffsetX=function()return 0 end,getOffsetY=function()return 0 end,
 isDead=function()return dead end,isInvisible=function()return hidden end,
 getCurrentSquare=function()return {getCanSee=function()return canSee end}end}
getOnlinePlayers=function()return {size=function()return 2 end,get=function(_,i)return i==0 and own or remote end}end
H.chatTitles.Bob={board='kills',rank=1,expiresAt=200}
H.chatDefinitions={kills={{name='Remote',enabled=true}}}
H.titleRevision=2
local function frame(expected)
 calls={rect={},poly={},text={}};renderFrame();assert(#calls.text==expected,'unexpected plaque count '..#calls.text)
end
frame(4)
x=12;frame(8) -- entering range reads existing cache, no server message
ms=65000;frame(8) -- no 7.5-second packet freshness timeout
hidden=true;frame(4);hidden=false
dead=true;frame(4);dead=false
canSee=false;frame(4);canSee=true
frame(8)
H.chatDefinitions.kills[1]={name='Renamed',enabled=true};H.titleRevision=3
frame(8);assert(calls.text[8].label=='Renamed','config events rebuild overhead name')
H.chatDefinitions.kills[1].enabled=false;H.titleRevision=4;frame(4)
H.chatDefinitions.kills[1].enabled=true;H.titleRevision=5;frame(8)
H.chatTitles.Bob=nil;H.titleRevision=6;frame(4) -- revoked/left
H.chatTitles.Bob={board='kills',rank=1,expiresAt=200};H.titleRevision=7;frame(8)
clock=201;frame(0) -- expiry is local even without another packet
clock=100;H.chatTitles={};H.titleRevision=8;frame(0)
print('overhead event cache: quiet minute, range entry, hide/death/LOS, rename/disable/revoke/reset/expiry passed')
''')

if __name__=='__main__':
    test()
    source=(ROOT/'src/modules/progression/client/WH_HonorClient.lua').read_text()
    assert 'lastDisplay' not in source and "H.send('displays')" not in source
    assert not (ROOT/'src/modules/titles/server/WH_Display.lua').exists()
