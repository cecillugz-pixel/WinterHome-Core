-- Shared authoritative room storage and participation/ready/escrow operations.
-- Game buckets contain the actual rule objects, not copies of the live game.
if isClient() then return end
local E=require "MewrenCasino/Accounts"
local R={games={}}
MewrenCasino.Rooms=R
-- A house dealer is not a computer opponent. Decorative house-table seats
-- never turn real house wagers into practice games.
R.houseGames={bj=true,tc=true,rl=true,cr=true,sl=true,pw=true}
function R.modeFor(game,hasComputer)
    return not R.houseGames[game] and hasComputer and "fun" or "cash"
end
local function now() return getTimestampMs() end
local function clear(t) for k in pairs(t) do t[k]=nil end end
function R.bucket(game)
    if not R.games[game] then R.games[game]={rooms={},members={}} end
    return R.games[game].rooms
end
function R.index(game) R.bucket(game);return R.games[game].members end
function R.reset(game) clear(R.bucket(game));clear(R.index(game)) end
function R.meta(m)
    if not m.mcRoom then m.mcRoom={epoch=E.uid("room"),round=0,revision=1,action=0,ready={}} end
    return m.mcRoom
end
function R.seats(m)
    if m.t then return m.t.seats or {} end
    if m.players then
        local out={}
        for _,name in ipairs(m.order or {}) do
            local s=m.players[name];if s then s.mcUser=name;out[#out+1]=s end
        end
        return out
    end
    return m.seats or {}
end
function R.user(s) return s.user or s.username or s.owner or s.mcUser end
function R.people(m)
    local out={}
    for _,s in ipairs(R.seats(m)) do local n=R.user(s);if n then out[n]=s end end
    for n,member in pairs(m.members or {}) do if not out[n] then member.mcUser=n;member.queued=true;out[n]=member end end
    for n,rider in pairs(m.riding or {}) do if not out[n] then rider.mcUser=n;rider.queued=true;out[n]=rider end end
    for n,s in pairs(out) do s.mcAccountId=s.accountId or s.mcAccountId or E.db().aliases[n] end
    return out
end
function R.owner(name)
    for _,g in pairs(R.games) do for _,m in pairs(g.rooms) do
        local s=R.people(m)[name];if s and s.mcAccountId then return s.mcAccountId end
    end end
end
function R.identity(name) return E.db().aliases[name] end
function R.find(player)
    local id=E.id(player);if not id then return end
    for game,g in pairs(R.games) do for _,m in pairs(g.rooms) do
        for name,s in pairs(R.people(m)) do
            if s.mcAccountId==id then return m,game,s,name end
        end
    end end
end
function R.tableId(x,y,z)
    x,y,z=tonumber(x),tonumber(y),tonumber(z)
    if not E.integer(x,0,100000) or not E.integer(y,0,100000) or not E.integer(z,-32,32) then return end
    local KG=KnoxGamble;local sq=getCell():getGridSquare(x,y,z)
    if KG.Craps and KG.Craps.tableAt then
        local t=KG.Craps.tableAt(sq);if t then x,y,z=t.x,t.y,t.z
        elseif KG.pokerTileOn(sq) then local q=KG.pokerTableAt(sq);if q then x,y,z=q.x,q.y,q.z end
        elseif KG.RouletteServer and KG.RouletteServer.tileOn(sq) then
            x,y=KG.Roulette.halves(x,y,KG.RouletteServer.tileOn(sq))
        end
    elseif KG.pokerTileOn(sq) then local q=KG.pokerTableAt(sq);if q then x,y,z=q.x,q.y,q.z end end
    return tostring(x)..","..tostring(y)..","..tostring(z)
end
function R.at(x,y,z)
    local id=R.tableId(x,y,z);if not id then return end
    for game,g in pairs(R.games) do for _,m in pairs(g.rooms) do
        if R.tableId(m.x,m.y,m.z)==id then return m,game end
    end end
end
function R.invalidate(m)
    local meta=R.meta(m);meta.revision=meta.revision+1;clear(meta.ready)
    for _,s in ipairs(R.seats(m)) do s.ready=nil end
end
function R.ready(m,seat,value)
    seat.ready=value==true or nil
    local n=R.user(seat);if n then R.meta(m).ready[n]=value==true or nil end
end
function R.allReady(m,minHumans)
    local count=0
    for n,s in pairs(R.people(m)) do if not s.queued then
        count=count+1
        if not s.ready then return false end
    end end
    return count>=(minHumans or 1)
end
function R.allDecided(m,predicate)
    local count=0
    for _,s in pairs(R.people(m)) do if not s.queued then
        count=count+1;if not predicate(s) then return false end
    end end
    return count>0
end
function R.begin(m,keepReady)
    local meta=R.meta(m);meta.round=meta.round+1;meta.revision=meta.revision+1
    meta.action=0
    clear(meta.ready)
    if not keepReady then for _,s in ipairs(R.seats(m)) do s.ready=nil end end
end
function R.bump(m) local meta=R.meta(m);meta.action=meta.action+1 end
function R.valid(m,args,config)
    local t=R.meta(m)
    return args.roomEpoch==t.epoch and args.roomRound==t.round
        and (not config or args.roomRevision==t.revision)
end
-- Holds are all-or-nothing. Retain account references for offline rollback.
function R.reserve(m,game,entries,unique)
    local taken={}
    local function rollback()
        for _,v in ipairs(taken) do E.refund(v.account,v.key);if v.player then pcall(E.push,v.player) end end
    end
    for _,v in ipairs(entries) do
        local p=E.player(v.name);local a=p and E.account(p)
        local key=unique and (R.meta(m).epoch..":"..R.meta(m).round..":"..v.name) or "main"
        local full=game..":"..key
        if not a or a.holds[full] or not E.integer(v.amount,1,MewrenCasino.Config.maxTransaction) or E.total(a)<v.amount then rollback();return false end
        local entry={account=a,player=p,key=full};taken[#taken+1]=entry
        local ok,result=pcall(E.hold,p,v.amount,game,key)
        if not ok or not result then rollback();return false end
        v.receipt=entry
    end
    return true,taken
end
function R.refund(entries)
    for _,v in ipairs(entries or {}) do E.refund(v.account,v.key);if v.player then pcall(E.push,v.player) end end
end
function R.stakeGroup(m,game)
    if not R.allReady(m,m.opponent=="player" and 2 or 1) then return false end
    -- NPC/computer games use virtual scores, never hold transferable chips.
    if m.mode=="fun" then
        for _,seat in pairs(R.people(m)) do seat.staked=0 end
        R.begin(m)
        return true
    end
    local list={};for n,s in pairs(R.people(m)) do if not s.queued then list[#list+1]={name=n,amount=m.stake,seat=s} end end
    local ok=R.reserve(m,game,list,false)
    if not ok then R.invalidate(m);return false end
    for _,v in ipairs(list) do
        v.seat.staked=v.amount
        KnoxGamble.Server.store().escrow[v.name]=v.amount
    end
    R.begin(m);return true
end
function R.startGroup(m,game,initialise)
    if not R.stakeGroup(m,game) then return false end
    local ok,err=pcall(initialise)
    if ok then return true end
    print("[MewrenCasino] room initialisation failed: "..tostring(err))
    for n,s in pairs(R.people(m)) do
        local a=E.byName(n);if a then E.refund(a,game..":main") end
        s.staked=0;KnoxGamble.Server.store().escrow[n]=nil
        local p=E.player(n);if p then pcall(E.push,p) end
    end
    m.phase="lobby";m.deadline=nil;m.think=nil;m.arm=nil
    for i=#m.seats,1,-1 do if not R.user(m.seats[i]) then table.remove(m.seats,i) end end
    R.invalidate(m);return false
end
-- Stack games change financial mode only between hands. Virtual scores are
-- discarded; real stacks are returned by source before switching to practice.
function R.syncStackMode(m,game,hasComputer)
    local mode=R.modeFor(game=="poker" and "pk" or "mj",hasComputer)
    if m.mode==mode then return false end
    local previous=m.mode
    for _,s in ipairs(R.seats(m)) do
        local name=R.user(s)
        if name then
            if previous=="cash" then E.cashOut(name,game) end
            s.stack=m.buyIn;s.mcPractice=mode=="fun" or nil
            s.sittingOut=nil;s.needsRebuy=nil
            local legacy=KnoxGamble.Server.store()[game]
            if legacy then legacy[name]=nil end
        end
    end
    m.mode=mode;m.t.mcPractice=mode=="fun"
    m.mcNeedsBuyIn=mode=="cash" or nil
    R.invalidate(m)
    return true
end
function R.fundStacks(m,game)
    if not m.mcNeedsBuyIn then return true end
    if m.mode~="cash" or not R.allReady(m,1) then return false end
    local entries={}
    for _,s in ipairs(R.seats(m)) do
        local name=R.user(s)
        if name and not s.queued then
            -- Existing real stacks must never be replaced with virtual points.
            local st=E.stack(name,game)
            if st then R.invalidate(m);return false end
            entries[#entries+1]={name=name,amount=m.buyIn,seat=s}
        end
    end
    local ok=R.reserve(m,game.."_buyin",entries,true)
    if not ok then R.invalidate(m);return false end
    for _,v in ipairs(entries) do
        local receipt=v.receipt;local a=receipt.account;local h=a.holds[receipt.key]
        a.stacks[game]={r=h.r,b=h.b,eligible=0};a.holds[receipt.key]=nil
        v.seat.stack=m.buyIn;v.seat.mcPractice=nil
    end
    m.mcNeedsBuyIn=nil
    return true
end
local names={bj="blackjack",tc="three card poker",pk="Texas Hold'em",mj="mahjong",bg="checkers",dt="darts",rl="roulette",cr="craps"}
R.names=names
function R.guard(player,command,args)
    local game=string.sub(command,1,2);if not names[game] then return true end
    local op=string.sub(command,4)
    local owner=R.owner(player:getUsername())
    if owner and owner~=E.id(player) then KnoxGamble.Server.reply(player,game.."Closed",{message=KnoxGamble.M("IGUI_WinterHome0844_8243381df7f2")});return false end
    local m,g,s,name=R.find(player)
    local S=KnoxGamble.Server
    if op=="open" or op=="host" or op=="join" then
        local at,ag=R.at(args.x,args.y,args.z)
        if at and ag~=game then S.reply(player,game.."Closed",{message=KnoxGamble.M("IGUI_WinterHome0844_076721e46be4")});return false end
        if m then
            if name~=player:getUsername() then S.reply(player,game.."Closed",{message=KnoxGamble.M("IGUI_WinterHome0844_d561d08493d3")});return false end
            if g~=game or (at and at~=m) or R.tableId(args.x,args.y,args.z)~=R.tableId(m.x,m.y,m.z) then
                S.reply(player,game.."Closed",{message=KnoxGamble.M("IGUI_WinterHome0844_29afe29a5c41")});return false
            end
            -- Reopen is a view, never a second buy-in or a new session.
            -- Mahjong owns the explicit return-from-autoplay transition.
            -- Let its idempotent sitBackDown path restore the existing seat.
            if game=="mj" then return true end
            if m.members and m.members[name] then m.members[name].player=player end
            if m.mcBroadcast then m.mcBroadcast(m) end
            if game=="pk" then KnoxGamble.PokerServer.broadcast(m) end
            if game=="mj" then KnoxGamble.MahjongServer.broadcast(m) end
            if game=="bj" or game=="tc" or game=="pk" or game=="mj" then return false end
        end
    elseif op~="tables" then
        if m and (g~=game or name~=player:getUsername()) then S.reply(player,game.."Closed",{message=KnoxGamble.M("IGUI_WinterHome0844_d561d08493d3")});return false end
        local action=(game=="bj" and (op=="hit" or op=="stand" or op=="double")) or (game=="pk" and op=="act") or (game=="mj" and (op=="discard" or op=="win" or op=="kong" or op=="claim"))
        -- Exit and presence changes address membership, independent of the
        -- current hand. Still reject commands from a previous room session.
        local membership=op=="leave" or op=="pause" or op=="resume"
        local valid=not m or (membership and args.roomEpoch==R.meta(m).epoch) or (not membership and R.valid(m,args,op=="ready" or op=="unready" or op=="deal" or op=="setup" or op=="start" or op=="bots"))
        if m and (not valid or (action and args.roomAction~=R.meta(m).action)) then
            if m.mcBroadcast then m.mcBroadcast(m) end
            if game=="pk" then KnoxGamble.PokerServer.broadcast(m) end
            if game=="mj" then KnoxGamble.MahjongServer.broadcast(m) end
            S.reply(player,"gameError",{key="IGUI_MewrenCasino_RoomStale"});return false
        end
    end
    return true
end
function R.describe(player,game)
    local m,g,s,name=R.find(player);if not m or g~=game then return end
    local meta=R.meta(m);local roster={};local humans=0
    for n,seat in pairs(R.people(m)) do
        roster[#roster+1]={name=seat.name or n,ready=seat.ready==true,queued=seat.queued or nil,me=n==name}
        if not seat.queued then humans=humans+1 end
    end
    table.sort(roster,function(a,b)return a.name<b.name end)
    local phase=m.t and (m.t.street or m.t.phase) or m.phase
    local mode=m.mode or R.modeFor(game,false)
    return {epoch=meta.epoch,round=meta.round,revision=meta.revision,action=meta.action,phase=phase,players=roster,
        mode=mode,solo=humans==1 and (mode=="fun" or R.houseGames[game]) or false,
        buyInRequired=m.mcNeedsBuyIn and m.buyIn or nil,
        ready=s.ready==true,canReady=(game=="pk" and (phase=="done" or phase=="waiting")) or (game=="mj" and phase~="turn" and phase~="claim" and phase~="rob"),queued=s.queued or nil}
end
function R.decorate(player,command,args)
    if string.sub(command,-5)=="State" then args.room=R.describe(player,string.sub(command,1,2)) end
end
function R.consent(m)
    return R.allReady(m,1)
end
function R.handleReady(player,command,args)
    local game=string.sub(command,1,2);if (game~="pk" and game~="mj") or string.sub(command,4)~="ready" then return false end
    local m,g,s,n=R.find(player);if not m or g~=game then return true end
    local d=R.describe(player,game)
    if not d.canReady or s.queued then return true end
    if not d.ready and m.mcNeedsBuyIn then
        local account=E.account(player)
        if not account or E.total(account)<m.buyIn then
            KnoxGamble.Server.reply(player,"gameError",{key="IGUI_WinterHome0844_8c9d9773bed9"})
            if game=="pk" then KnoxGamble.PokerServer.broadcast(m) else KnoxGamble.MahjongServer.broadcast(m) end
            return true
        end
    end
    R.ready(m,s,not d.ready)
    if game=="pk" then KnoxGamble.PokerServer.broadcast(m) else KnoxGamble.MahjongServer.broadcast(m) end
    return true
end
return R
