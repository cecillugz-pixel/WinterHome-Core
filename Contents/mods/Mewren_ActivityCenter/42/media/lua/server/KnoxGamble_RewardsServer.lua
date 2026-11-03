if isClient() then return end
require "KnoxGamble_Server"
local V=require "MewrenCasino/Services"
local E=MewrenCasino.Accounts;local C=MewrenCasino;local KG=KnoxGamble
KG.RewardsServer={};local RS=KG.RewardsServer
RS.cardOf=E.card
function RS.tierOf(p) local a=E.account(p);return C.tier(a.growth/C.Config.pointScale) end
function RS.record(p) return E.account(p) end
function RS.stateOf(p)
    local a=E.account(p);local t=RS.tierOf(p)
    local st=E.state(p);local stats=a.stats or {};local plays,best=0,{}
    for game,row in pairs(stats) do if type(row)=="table" then plays=plays+(row.plays or 0);best[game]=row.best or 0 end end
    return {ownerName=p:getUsername(),nextAt=st.nextTier and st.nextTier.at,nextTier=st.nextTier and st.nextTier.id,enabled=true,hasCard=E.card(p)~=nil,tier=t.id,bet=a.growth/C.Config.pointScale,
        points=a.points/C.Config.pointScale,plays=plays,best=best,jackpots=stats.jackpots or 0,ticketWins=stats.ticketWins or 0,ticketBest=stats.ticketBest or 0,
        need=t.second,pointsPer=C.Config.pointsPer,prices=C.Config.ticketPrices,cash=E.total(a),account=0,bonus=0}
end
function RS.handle(p,cmd,args)
    if cmd=="rw_state" then KG.Server.reply(p,"rwState",RS.stateOf(p)) end
end
function KG.Server.recordBet() end -- all point increments belong to source-aware settlement receipts
function KG.Server.recordWin() end
function KG.Server.recordTicket() end
