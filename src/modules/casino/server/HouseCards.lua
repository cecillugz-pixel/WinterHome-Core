-- Blackjack and Three Card Poker adapters on the same room/seat lifecycle.
if isClient() then return end
require "KnoxGamble_Server"
require "KnoxGamble/KG_ThreeCard"
local E=require "MewrenCasino/Accounts"
local R=require "MewrenCasino/Rooms"
local KG=KnoxGamble
local S=KG.Server
local H={TURN_MS=45000,PAUSE_MS=60000,MAX_SEATS=3}
local function now() return getTimestampMs() end
local function copy(t) local q={} for i,v in ipairs(t or {}) do q[i]=v end return q end
local function clone(t)
    if type(t)~="table" then return t end
    local q={};for k,v in pairs(t) do q[k]=clone(v) end;return q
end
local function alive(p) return p and not p:isDead() end
local function find(m,name) for _,s in ipairs(m.seats) do if s.user==name then return s end end end
local function active(m) return m.phase=="player" or m.phase=="decide" end
local function account(s) return E.db().accounts[s.accountId] end
local function gameName(g) return g=="bj" and "blackjack" or "threecard" end
local function fresh(m) m.deck=KG.shuffle(KG.newDeck(),S.random);m.shuffled=true end
local function draw(m) if #m.deck==0 then fresh(m) end return table.remove(m.deck) end
local function cardsOf(s) return s.cards or {} end
local function publish(m,message)
    for _,s in ipairs(m.seats) do
        local p=E.player(s.user)
        if p and not s.leaving then
            local inRound=s.round==R.meta(m).round and active(m)
            local done=m.phase=="done" and s.round==R.meta(m).round
            local dealer={};for i,c in ipairs(m.dealer) do dealer[i]=active(m) and ((m.game=="tc" or i==2) and "Back" or c) or c end
            local st={phase=m.phase,mode=R.modeFor(m.game,false),cash=S.cashOf(p),chips=0,plaques=0,
                player=copy(cardsOf(s)),dealer=dealer,bet=s.bet or 0,ante=s.ante or 0,pairPlus=s.pairPlus or 0,
                ready=s.ready==true,waitingNext=s.queued==true,playerCount=#m.seats,
                yourTurn=inRound and not s.finished and (m.game=="tc" or m.turn==s.id),
                canDouble=m.game=="bj" and inRound and m.turn==s.id and not s.finished and #cardsOf(s)==2 or false,
                paused=m.paused==true,outcome=done and s.outcome or nil,payout=done and s.payout or nil,net=done and s.net or nil,
                result=done and s.result or nil,hand=m.game=="tc" and #cardsOf(s)==3 and KG.ThreeCard.handName(KG.ThreeCard.evaluate(s.cards)) or nil,
                playerTotal=#cardsOf(s)>0 and m.game=="bj" and KG.handValue(s.cards) or 0,
                dealerTotal=m.game=="bj" and #m.dealer>0 and KG.handValue(active(m) and {m.dealer[1]} or m.dealer) or 0,
                deckLeft=#m.deck,seats={},message=message,
                turnSeconds=m.deadline and math.max(0,math.ceil((m.deadline-now())/1000)) or nil}
            local side=1
            for _,other in ipairs(m.seats) do if other~=s then
                local cards={}
                for i,c in ipairs(cardsOf(other)) do cards[i]=(m.game=="tc" and active(m)) and "Back" or c end
                local v={name=other.name,seat=side==1 and "left" or "right",cards=cards,ready=other.ready==true,queued=other.queued or nil,
                    total=m.game=="bj" and #cards>0 and KG.handValue(cards) or 0,bet=other.bet or other.ante or 0,
                    outcome=m.phase=="done" and other.outcome or nil,returned=m.phase=="done" and other.payout or nil,turn=m.turn==other.id}
                st.seats[#st.seats+1]=v;side=side+1
            end end
            if not message then
                if s.queued then st.message=KnoxGamble.M("IGUI_WinterHome0844_3c98b93260b9")
                elseif active(m) then st.message=st.yourTurn and KnoxGamble.M("IGUI_WinterHome0844_270c2c1719aa") or KnoxGamble.M("IGUI_WinterHome0844_a55a4d6c8882")
                elseif s.ready then st.message=KnoxGamble.M("IGUI_WinterHome0844_e4214c82a11e")
                else st.message=KnoxGamble.M("IGUI_WinterHome0844_886354efd563") end
            end
            S.reply(p,m.game.."State",st)
        end
    end
end
local function removeDeparted(m)
    local removed=false
    for i=#m.seats,1,-1 do local s=m.seats[i]
        if s.leaving then R.index(m.game)[s.user]=nil;table.remove(m.seats,i);removed=true end
    end
    if removed then R.invalidate(m) end
    if #m.seats==0 then R.bucket(m.game)[m.key]=nil end
end
local function pay(m,s,returned)
    if s.settled then return end
    local a=account(s);local receipt=s.receipt
    assert(a and receipt and a.holds[receipt.key],"missing room wager")
    -- No network call occurs inside houseAccount. Roll back a Lua-side error
    -- so that a later tick can retry this seat without crediting it twice.
    local saved={r=a.r,b=a.b,growth=a.growth,points=a.points,remainder=a.remainder,stats=clone(a.stats)}
    local hold=a.holds[receipt.key];local audit=E.db().audit;local logs=#audit
    local ok,err=pcall(E.houseAccount,a,receipt.key,returned)
    if not ok then
        for k,v in pairs(saved) do a[k]=v end
        a.holds[receipt.key]=hold
        while #audit>logs do table.remove(audit) end
        m.retryAt=now()+1000
        error(err)
    end
    s.settled=true
    local p=E.player(s.user);if p then pcall(E.push,p) end
end
local function settle(m)
    if not active(m) then return end
    m.settling=true
    if not m.calculated then
    if m.game=="bj" then
        local live=false
        for _,s in ipairs(m.seats) do if s.round==R.meta(m).round and KG.handValue(s.cards)<=21 and not KG.isBlackjack(s.cards) then live=true end end
        if live and not KG.isBlackjack(m.dealer) then while KG.dealerShouldHit(m.dealer) do m.dealer[#m.dealer+1]=draw(m) end end
    end
    -- Compute all results before crediting any seat.
    for _,s in ipairs(m.seats) do if s.round==R.meta(m).round then
        if m.game=="bj" then s.outcome,s.payout=KG.settle(s.cards,m.dealer,s.bet);s.net=s.payout-s.bet
        else
            s.result=KG.ThreeCard.settle(s.cards,m.dealer,s.ante,s.played==true,s.pairPlus)
            s.result.staked=s.ante+s.pairPlus+(s.played and s.ante or 0)
            s.result.net=s.result.returned-s.result.staked
            s.payout=s.result.returned;s.net=s.result.net;s.outcome=s.result.outcome
        end
    end end
    m.calculated=true
    end
    for _,s in ipairs(m.seats) do if s.round==R.meta(m).round then pay(m,s,s.payout) end end
    m.phase="done";m.turn=nil;m.deadline=nil;m.paused=nil;m.settling=nil;m.retryAt=nil
    for _,s in ipairs(m.seats) do s.ready=nil;s.queued=nil;s.pauseUsed=0 end
    R.meta(m).revision=R.meta(m).revision+1
    removeDeparted(m);publish(m)
end
local function advance(m)
    if m.game=="tc" then
        for _,s in ipairs(m.seats) do if s.round==R.meta(m).round and not s.finished then return end end
        return settle(m)
    end
    for _,s in ipairs(m.seats) do if s.round==R.meta(m).round and not s.finished then
        m.turn=s.id;m.deadline=now()+H.TURN_MS;return
    end end
    settle(m)
end
local function abortStart(m,receipts)
    R.refund(receipts);m.phase="betting";m.turn=nil;m.dealer={}
    for _,s in ipairs(m.seats) do s.cards={};s.receipt=nil;s.round=nil end
    R.invalidate(m);publish(m,KnoxGamble.M("IGUI_WinterHome0844_e7c8f990aee9"))
end
local function start(m)
    if not R.allReady(m,1) then return end
    local entries={}
    for _,s in ipairs(m.seats) do entries[#entries+1]={name=s.user,amount=m.game=="bj" and s.bet or s.ante+s.pairPlus,seat=s} end
    R.begin(m)
    local ok,receipts=R.reserve(m,gameName(m.game),entries,true)
    if not ok then R.invalidate(m);return publish(m,KnoxGamble.M("IGUI_WinterHome0844_f786ce8de032")) end
    local success,err=pcall(function()
        if m.game=="tc" or #m.deck<KG.reshuffleBelow+8*#m.seats then fresh(m) end
        m.dealer={};m.paused=nil;m.calculated=nil;m.settling=nil;m.phase=m.game=="bj" and "player" or "decide"
        for _,v in ipairs(entries) do
            local s=v.seat;s.receipt=v.receipt;s.cards={};s.round=R.meta(m).round;s.finished=false;s.settled=nil
            s.result=nil;s.outcome=nil;s.payout=nil;s.net=nil;s.played=nil;s.pauseUsed=0;s.pauseSince=nil
        end
        for pass=1,(m.game=="bj" and 2 or 3) do
            for _,s in ipairs(m.seats) do s.cards[#s.cards+1]=draw(m) end
            m.dealer[#m.dealer+1]=draw(m)
        end
        if m.game=="bj" then
            for _,s in ipairs(m.seats) do if KG.isBlackjack(s.cards) or KG.isBlackjack(m.dealer) then s.finished=true end end
        else m.deadline=now()+H.TURN_MS end
    end)
    if not success then print("[MewrenCasino] room deal error: "..tostring(err));return abortStart(m,receipts) end
    advance(m);publish(m)
end
local function open(game,p,args)
    local ok,why,x,y,z=S.tableHere(args.x,args.y,args.z,p)
    if not ok then return S.reply(p,game.."Closed",{message=why}) end
    local other=S.inAnyGame(p)
    if other then return S.reply(p,game.."Closed",{message=S.alreadyPlaying(other)}) end
    local used,g=R.at(x,y,z)
    if used and g~=game then return S.reply(p,game.."Closed",{message=KnoxGamble.M("IGUI_WinterHome0844_7e91827dbd54")}) end
    local key=x..","..y..","..z;local rooms=R.bucket(game);local m=rooms[key]
    if not m then m={key=key,x=x,y=y,z=z,game=game,phase="betting",seats={},deck={},dealer={},nextSeat=0};rooms[key]=m;m.mcBroadcast=publish end
    if #m.seats>=H.MAX_SEATS then return S.reply(p,game.."Closed",{message=KnoxGamble.M("IGUI_WinterHome0844_f6e39d2b1dc8")}) end
    local a=E.account(p);m.nextSeat=m.nextSeat+1
    local s={id=m.nextSeat,user=p:getUsername(),accountId=a.sid,name=(p.getDisplayName and p:getDisplayName()) or p:getUsername(),cards={},bet=0,ante=0,pairPlus=0,lastSeen=now(),queued=active(m) or nil}
    m.seats[#m.seats+1]=s;R.index(game)[s.user]=key
    if not active(m) then R.invalidate(m) end
    publish(m)
end
local function _whHasAny(t)
    if type(t) ~= "table" then return false end
    for _ in pairs(t) do return true end
    return false
end
local _whTickFn
local function _whWakeTick()
    local okRt, rt = pcall(require, "Core/WH_Runtime")
    if okRt and type(rt) == "table" and type(rt.wakeTask) == "function" then
        rt.wakeTask("mc_housecards", 250, _whTickFn)
    end
end
function H.handle(game,p,command,args)
    _whWakeTick()
    args=args or {};local op=string.sub(command,4)
    if op=="open" then return open(game,p,args) end
    local m=R.bucket(game)[R.index(game)[p:getUsername()]]
    if not m then return S.reply(p,game.."Closed",{}) end
    local s=find(m,p:getUsername());if not s or s.accountId~=E.id(p) then return end
    s.lastSeen=now()
    if op=="leave" then
        s.leaving=true;s.ready=nil;s.pauseSince=nil
        S.reply(p,game.."Closed",{})
        if active(m) and s.round==R.meta(m).round then s.finished=true;advance(m) else removeDeparted(m) end
        publish(m);return
    end
    if op=="pause" then if active(m) and (s.pauseUsed or 0)<H.PAUSE_MS then s.pauseSince=s.pauseSince or now() end;return publish(m) end
    if op=="resume" then
        if s.pauseSince then s.pauseUsed=(s.pauseUsed or 0)+now()-s.pauseSince end
        s.pauseSince=nil;return publish(m)
    end
    if op=="unready" or op=="ready" or op=="deal" then
        if active(m) then return publish(m) end
        if op=="unready" then R.ready(m,s,false);return publish(m) end
        local bet=tonumber(game=="bj" and args.bet or args.ante);local pp=game=="tc" and tonumber(args.pairPlus or 0) or 0
        if not E.integer(bet,KG.minBet,KG.maxBet) or not E.integer(pp,0,KG.maxBet) then return publish(m,KnoxGamble.M("IGUI_WinterHome0844_f55a113c2c05")) end
        if E.total(account(s))<bet+pp then return publish(m,KnoxGamble.M("IGUI_WinterHome0844_9ea5274a26ea")) end
        s.bet=bet;s.ante=bet;s.pairPlus=pp;R.ready(m,s,true)
        start(m);return publish(m)
    end
    if m.settling or not active(m) or s.round~=R.meta(m).round or s.finished or s.queued or m.paused then return publish(m) end
    if s.pauseSince then return publish(m) end
    if game=="bj" then
        if m.turn~=s.id then return publish(m) end
        if op=="stand" then s.finished=true
        elseif op=="hit" then s.cards[#s.cards+1]=draw(m);s.finished=KG.handValue(s.cards)>=21
        elseif op=="double" and #s.cards==2 then
            if not E.hold(p,s.bet,"blackjack",string.sub(s.receipt.key,#("blackjack:")+1)) then return publish(m,KnoxGamble.M("IGUI_KnoxGamble_Blackjack_NotEnoughCashTo")) end
            s.bet=s.bet*2;s.cards[#s.cards+1]=draw(m);s.finished=true
        else return publish(m) end
    else
        if op=="play" then
            if not E.hold(p,s.ante,"threecard",string.sub(s.receipt.key,#("threecard:")+1)) then return publish(m,KnoxGamble.M("IGUI_WinterHome0844_1a0bad029830")) end
            s.played=true;s.finished=true
        elseif op=="fold" then s.played=false;s.finished=true else return publish(m) end
    end
    R.bump(m)
    if game=="bj" and not s.finished then m.deadline=now()+H.TURN_MS else advance(m) end
    publish(m)
end
local last=0
function H.tick()
    local t=now();if last>0 and t-last<250 then return end;local dt=(last>0) and math.min(1000,t-last) or 0;last=t
    for _,game in ipairs({"bj","tc"}) do for _,m in pairs(R.bucket(game)) do
        if m.settling and t>=(m.retryAt or 0) then settle(m) end
        local dirty=false;local paused=false
        for _,s in ipairs(m.seats) do
            local p=E.player(s.user);local ok=alive(p) and E.id(p)==s.accountId
            if ok then local valid=S.tableHere(m.x,m.y,m.z,p);ok=valid==true end
            if active(m) and s.round==R.meta(m).round then
                if not ok then
                    if not s.finished then s.finished=true;s.played=s.played or false;dirty=true end
                    s.leaving=true;s.pauseSince=nil
                elseif s.pauseSince then
                    if (s.pauseUsed or 0)+t-s.pauseSince<H.PAUSE_MS then paused=true
                    else s.pauseUsed=H.PAUSE_MS;s.pauseSince=nil;dirty=true end
                end
            elseif not ok then s.leaving=true;dirty=true end
        end
        if active(m) then
            if paused and m.deadline then m.deadline=m.deadline+dt end
            m.paused=paused
            if not paused and m.deadline and t>=m.deadline then
                for _,s in ipairs(m.seats) do if s.round==R.meta(m).round and not s.finished and (game=="tc" or m.turn==s.id) then s.finished=true;s.played=false;dirty=true end end
            end
            if dirty then R.bump(m);advance(m) end
        else removeDeparted(m) end
        if dirty then publish(m) end
    end end
end
local function adapter(game)
    return {handle=function(p,c,a) return H.handle(game,p,c,a) end,
        has=function(n) return R.index(game)[n]~=nil end,tables=function()return R.bucket(game)end,
        forget=function()R.reset(game)end}
end
KG.BlackjackServer=adapter("bj");KG.ThreeCardServer=adapter("tc")
_whTickFn = function()
    local ok, err = pcall(H.tick)
    if not ok then print("[MewrenCasino] house room error: " .. tostring(err)) end
    if not _whHasAny(R.bucket("bj")) and not _whHasAny(R.bucket("tc")) then last = 0; return false end
end
return H
