if isClient() then return end
require "KnoxGamble_Server"
require "KnoxGamble/KG_PrizeWheel"
local V=require "MewrenCasino/Services"
local C=MewrenCasino;local E=C.Accounts;local KG=KnoxGamble;local PW=KG.PrizeWheel
KG.WheelServer={};local WS=KG.WheelServer
local function record(p)
    local a=E.account(p);local day=C.day(os.time());local tier=C.tier(a.growth/C.Config.pointScale)
    local rec=a.wheel
    if not rec or day>=rec.untilDay then
        local period=math.floor(day/tier.days);rec={startDay=period*tier.days,untilDay=(period+1)*tier.days,allowance=tier.spins,used=0};a.wheel=rec
    end
    return rec
end
local function state(p,msg)
    local r=record(p);local tier=C.tier(E.account(p).growth/C.Config.pointScale)
    return {enabled=PW.enabled~=false,left=math.max(0,r.allowance-r.used),free=0,allowance=r.allowance,platinum=false,platinumSpins=0,
        nextHours=math.max(0,(r.untilDay*86400-28800-os.time())/3600),days=tier.days,jackpot=PW.jackpot,
        odds=PW.jackpotOdds,tickets=PW.tickets,ticketsOn=(KG.Tickets and KG.Tickets.enabled~=false),message=msg}
end
local function near(p,args)
    local x,y,z=tonumber(args.x),tonumber(args.y),tonumber(args.z)
    if not E.integer(x,0,100000) or not E.integer(y,0,100000) or not E.integer(z,-32,32) then return false end
    local sq=getCell():getGridSquare(x,y,z);local obj,ax,ay,face=PW.wheelOn(sq)
    return obj and not p:isDead() and math.floor(p:getZ())==z and PW.distance(face,ax,ay,p:getX(),p:getY())<=PW.REACH and PW.powered(sq)
end
function WS.handle(p,cmd,args)
    args=args or {}
    if cmd~="pw_open" and cmd~="pw_spin" then return end
    if PW.enabled==false then return KG.Server.reply(p,"pwClosed",{message=KnoxGamble.M("IGUI_WinterHome0844_b363bf0fbbd8")}) end
    if not E.card(p) then return KG.Server.reply(p,"pwClosed",{message=getText("IGUI_MewrenCasino_Local_0045")}) end
    if not near(p,args) then return KG.Server.reply(p,"pwClosed",{message=getText("IGUI_MewrenCasino_Local_0046")}) end
    local st=state(p)
    if cmd=="pw_spin" then
        local a=E.account(p);local now=getTimestampMs()
        if a.wheelBusy and now-a.wheelBusy<PW.SPIN_MS then return KG.Server.reply(p,"pwState",state(p,getText("IGUI_MewrenCasino_Local_0047"))) end
        local r=record(p);if r.used>=r.allowance then return KG.Server.reply(p,"pwState",state(p,getText(st.days == 1 and "IGUI_KnoxGamble_Wheel_NoSpinsLeft" or "IGUI_KnoxGamble_Wheel_NoSpinsLeftPeriod"))) end
        r.used=r.used+1;a.wheelBusy=now
        local kind=PW.pickKind(KG.Server.random);local info=PW.KINDS[kind]
        local result={kind=kind,segment=PW.segmentFor(kind,KG.Server.random)}
        if kind=="tickets" or kind=="goldrush" then
            if KG.Tickets and KG.Tickets.enabled==false then
                -- A disabled scratch-ticket feature must never mint unusable tickets.
                -- The cash substitute follows the same redeemable-prize rule.
                result.cash=PW.TICKETS_OFF_CASH[kind];a.r=a.r+result.cash
            else
                local count=kind=="tickets" and PW.tickets or 1;result.tickets=0
                for i=1,count do
                    if V.issue(p,kind=="tickets" and "lucky" or "gold") then result.tickets=result.tickets+1
                    else
                        -- Failed item delivery becomes an owed reward, never a silent loss or a second spin.
                        a.pendingTickets=a.pendingTickets or {};a.pendingTickets[#a.pendingTickets+1]=kind=="tickets" and "lucky" or "gold"
                        result.pendingTickets=(result.pendingTickets or 0)+1
                    end
                end
            end
        else result.cash=kind=="jackpot" and PW.jackpot or (info and (info.cash or info.plaque) or 0);a.r=a.r+result.cash end
        a.lastWheel=result;E.log(a,"wheel",result.cash or 0,0,E.uid("wheel"))
        -- Only an accepted, committed real spin reaches the activity observer.
        local actions=require "MewrenActivity/MAC_ActionCore"
        actions.recordBehavior(p,"PRIZE_WHEEL_SPIN","daily_wheel",1)
        pcall(function()
            local q = require "MewrenCasino/QuestBridge"
            if q and type(q.record) == "function" then
                q.record(p, "CASINO_ROUND_SETTLED", { game = "wheel", kind = kind }, 1, E.uid("wheel_hb"))
            end
        end)
        st=state(p);st.result=result;E.push(p)
    end
    KG.Server.reply(p,"pwState",st)
end
