"""Regression for weekly title award revocation and ordinary-player claimAll."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "titles"))
from test_title_align import run_lua

ROOT = Path(__file__).resolve().parents[3]
PROGRESS = ROOT / "src/modules/progression/server/WH_Progress.lua"
REWARDS = ROOT / "src/modules/progression/server/WH_Rewards.lua"
CLIENT = ROOT / "src/modules/progression/client/WH_HonorClient.lua"

STUBS = r"""
clock=1800000000
getTimestamp=function()return clock end
getTimestampMs=function()return clock*1000 end
isClient=function()return false end
local rows={}
local function cp(t)
 if type(t)~='table' then return t end
 local u={};for k,v in pairs(t) do u[k]=cp(v) end;return u
end
local Store={}
function Store.load(key,default)
 if not rows[key] then rows[key]=cp(default or {}) end
 return rows[key]
end
function Store.save(key,v) v.seq=(v.seq or 0)+1;rows[key]=v end
function Store.characterKey(s)
 return (s:gsub('.',function(c)return string.format('%02x',string.byte(c))end))
end
package.preload['WinterHome/WH_Store']=function()return Store end
package.preload['MewrenActivity/Tasks/MAT_Core']=function()
 return {copy=cp,identity=function(p)return p.id end}
end
package.preload['WinterHome/WH_TitleDefinitions']=function()
 return {get=function(_,board,rank)return {
  enabled=true,color={r=.8,g=.7,b=.3},bonus=.1,name=board..rank}end}
end
local config={weeklyRewards={kills={['1']=200},survival={},guild={}},
 weeklyCurrencies={kills='MewCoins',survival='MewCoins',guild='YeseMarket'}}
package.preload['WinterHome/WH_Config']=function()
 return {reload=function()return config end}
end
local payloads={}
package.preload['MewrenActivity/MAC_Transport']=function()
 return {registerServer=function()end,
 reply=function(player,mod,cmd,args)payloads[#payloads+1]={cmd=cmd,args=args}end}
end
Events={OnClientCommand={Add=function(fn)handle=fn end}}
local money={}
YeseMarketServer={MAX_ACCOUNT_BALANCE=2147483647}
function YeseMarketServer.GetMewCoins(p)return money[p.id] or 0 end
function YeseMarketServer.AddMewCoins(p,n)money[p.id]=(money[p.id] or 0)+n;return true end
function YeseMarketServer.SendPlayerState()end
local function player(name,id,admin)
 return {id=id,getUsername=function()return name end,
  getAccessLevel=function()return admin and 'admin' or 'none' end}
end
local alice=player('Alice','accA')
local bob=player('Bob','accB')
local admin=player('Admin','accAdmin',true)
package.preload['WinterHome/WH_Progress']=function()
 return assert(load([==[PROGRESS_SOURCE]==]))()
end
local W=require 'WinterHome/WH_Progress'
local R=assert(load([==[REWARDS_SOURCE]==]))()
for _,p in ipairs({alice,bob,admin}) do W.bind(p) end
local week=W.week()-1
local function awardFor(player,rank)
 local row=Store.load('honor_'..player.id,{
  badges={personalTop3=0,personalTop10=0,guildTop3=0},
  applied={},titles={},equipped={}
 })
 local key=tostring(week)..':kills'
 row.titles[key]={board='kills',rank=rank,expires=clock+600000,
  claimed=false,hasTitle=true,recipientRole=player:getUsername()}
 Store.save('honor_'..player.id,row)
 return key
end
local keyA=awardFor(alice,1)
local keyB=awardFor(bob,1)
local revokeOk=W.removeTitle(admin,'Bob',keyB)
assert(revokeOk,'admin must revoke a pending title')
local h=W.honor(bob)
assert(h.titles[keyB] and h.titles[keyB].revoked)
local paid,code=R.claimAll(bob)
assert(paid==false and code=='no_rewards', 'revoked reward must not be included in claimAll')
assert(money[bob.id]==nil, 'revoked title improperly paid')
local direct,why=W.claim(bob,keyB,200,'MewCoins')
assert(not direct and why=='title_unavailable', 'direct claim must enforce revocation')
local ok,reason,results=R.claimAll(alice)
assert(ok and reason=='claim_complete' and #results==1,'ordinary legitimate claim failed')
assert(money[alice.id]==200,'rank1 currency missing')
local again,why=R.claimAll(alice)
assert(not again and why=='no_rewards' and money[alice.id]==200,'repeat payout')
handle('WinterHomeProgress','claimAll',alice,{})
assert(payloads[#payloads].cmd=='honor' and
 payloads[#payloads].args.request=='claimAll','claimAll network response missing')
print('PASS: revoked server/direct/client guard, rank1 claimAll, double-claim and response')
"""
if __name__ == "__main__":
    client = CLIENT.read_text(encoding="utf-8")
    assert "if not t.revoked and t.expires>H.serverNow()" in client
    code = STUBS.replace("PROGRESS_SOURCE", PROGRESS.read_text(encoding="utf-8"))
    code = code.replace("REWARDS_SOURCE", REWARDS.read_text(encoding="utf-8"))
    run_lua(code)
