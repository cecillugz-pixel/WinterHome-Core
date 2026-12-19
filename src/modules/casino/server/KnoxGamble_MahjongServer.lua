-- Knox Gamble: mahjong tables (server side). See docs/plan-mahjong.md.
-- A Mahjong Set on a table is a table for four. The host picks the stake and the table options;
-- computer players fill empty seats, friends take their seats between hands. The server runs every
-- hand (KG_Mahjong): turns with a timer, claim windows after each discard, computer players who
-- think like people. Cash works like Hold'em: everyone buys in a stack (saved, so a crash refunds it),
-- computer players are staked by the house, you cash your stack out when you leave.

if isClient() then return end

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tables"
require "KnoxGamble/KG_Mahjong"
require "KnoxGamble_Server"

local E = require "MewrenCasino/Accounts"
local Rooms = require "MewrenCasino/Rooms"
local KG = KnoxGamble
local S = KG.Server
local MJ = KG.Mahjong
KG.MahjongServer = KG.MahjongServer or {}
local MS = KG.MahjongServer

MS.SET_ITEM = "KnoxGamble.MahjongSet"
MS.REACH = 2.5                -- tiles from the set to play
MS.TURN_SECONDS = 20          -- then the drawn tile is thrown for you (sandbox MahjongTurnSeconds)
MS.CLAIM_MS = 5000            -- the window for people to claim a discard
MS.NEXT_HAND_MS = 9000        -- results stay up this long
MS.REBUY_SECONDS = 45         -- a busted player's time to rebuy before leaving the table
MS.PAUSE_KICK_SECONDS = 120
MS.THINK_SCALE = 1            -- computer players' thinking time (tests make it 0)
MS.BUYIN_POINTS = 100         -- a buy-in is this many points of the stake
MS.MAX_STAKE = 50             -- stake per point (sandbox MahjongMaxStake), never above maxBet / buy-in points
MS.HINTS = true               -- show "waiting on" (sandbox MahjongHints)

local tables = Rooms.bucket("mj")             -- [key "x,y,z"] = table
local seatIndex = Rooms.index("mj")          -- [username] = table key

function MS.forget() Rooms.reset("mj") end
function MS.tables() return tables end

local function now() return getTimestampMs() end
local function keyAt(x, y, z) return x .. "," .. y .. "," .. z end

local function saved() local d = S.store(); d.mahjong = d.mahjong or {}; return d.mahjong end

local function online(username) return E.player(username) end

function MS.seatOf(username)
    local key = seatIndex[username]
    local tbl = key and tables[key]
    if not tbl then seatIndex[username] = nil return nil end
    for i, s in ipairs(tbl.t.seats) do if s.id == username then return tbl, i end end
    return tbl, nil
end
function MS.has(username) return MS.seatOf(username) ~= nil end

-- What a person would get back if the table closed now (cash games).
local function saveStack(tbl, s)
    if not s.owner then return end
    if tbl.mode=="fun" or tbl.mcNeedsBuyIn then return end
    saved()[s.owner] = s.stack
end

-- The Mahjong Set on this square (world object, item), or nil.
function MS.setOn(square)
    return KG.virtualBoard(square)
end

local function near(tbl, player)
    if not player or player:isDead() or math.floor(player:getZ()) ~= tbl.z then return false end
    local square=getCell():getGridSquare(tbl.x,tbl.y,tbl.z)
    local table=KG.pokerTableAt(square)
    if table then local dx,dy=KG.pokerTableDistance(table,player:getX(),player:getY());return dx<=2 and dy<=2 end
    return math.abs(player:getX() - (tbl.x + 0.5)) <= MS.REACH and math.abs(player:getY() - (tbl.y + 0.5)) <= MS.REACH
end

local function displayName(player)
    local ok, name = pcall(function() local d = player:getDescriptor() return d:getForename() .. " " .. d:getSurname() end)
    if ok and name and name ~= " " then return name end
    return tostring(player:getUsername())
end

---------------------------------------------------------------------------
-- Seats
---------------------------------------------------------------------------

local NAMES = { "Auntie Mei", "Big Earl", "Doc", "Marla", "Hank", "Rosa", "Lucky Ray", "Tess", "Mr. Wong", "June", "Vern", "Sully" }

local function newAISeat(tbl)
    local taken = {}
    for _, s in ipairs(tbl.t.seats) do if s.name then taken[s.name] = true end end
    local pool = {}
    for _, n in ipairs(NAMES) do if not taken[n] then table.insert(pool, n) end end
    tbl.aiCounter = (tbl.aiCounter or 0) + 1
    return { id = "ai:" .. tbl.aiCounter, name = pool[S.random(#pool)] or "Player", ai = true, stack = tbl.buyIn,
        hand = {}, exposed = {}, flowers = {}, discards = {} }
end

local function humanSeat(username, name, stack)
    return { id = username, owner = username, name = name, stack = stack, hand = {}, exposed = {}, flowers = {}, discards = {} }
end

-- Is this seat played by the computer right now (a computer player, or a person who left mid-hand
-- or timed out twice: the computer finishes the hand for them, with their own stack)?
local function computerPlays(tbl, s) return s.ai or s.autoplay or s.afk end

local function handRunning(t) return t.phase == "turn" or t.phase == "claim" or t.phase == "rob" end

-- Timers only matter when someone else is waiting: alone with computer players you take your time.
function MS.timed(tbl)
    if tbl.forceTimers then return true end
    local people = 0
    -- Queued humans are waiting for this hand too. AFK/automatic seats must
    -- not turn another person's remaining turns into an unlimited solo game.
    for _ in pairs(tbl.members) do people = people + 1 end
    return people >= 2
end

local function buyIn(tbl,player)
    if tbl.mode=="fun" or tbl.mcNeedsBuyIn then return tbl.buyIn end
    local n=E.buyIn(player,tbl.buyIn,"mahjong")
    if not n then return nil,getText("IGUI_MewrenCasino_Local_0038") end
    return n
end

-- Pays a person's stack out (cash) or keeps it for them if they're not here (paid on their next visit).
local function cashOut(tbl,owner,stack)
    return E.cashOut(owner,"mahjong")
end

---------------------------------------------------------------------------
-- What each player sees (copies: in single player the client gets these very tables)
---------------------------------------------------------------------------

local function copySets(list)
    local out = {}
    for i, s in ipairs(list or {}) do out[i] = { kind = s.kind, tile = s.tile, concealed = s.concealed or nil } end
    return out
end

local function copy(list) local out = {} for i, v in ipairs(list or {}) do out[i] = v end return out end

local function viewFor(tbl, username, message)
    local t = tbl.t
    local you
    local seats = {}
    for i, s in ipairs(t.seats) do
        if s.id == username then you = i end
        seats[i] = { name = s.name, ai = s.ai or nil, auto = s.autoplay or nil, stack = s.stack, wind = MJ.seatWind(t, i),
            exposed = copySets(s.exposed), discards = copy(s.discards), flowers = copy(s.flowers), handCount = #(s.hand or {}),
            dealer = (i == t.dealer) or nil, rebuy = s.needsRebuy or nil }
    end
    local st = { key = tbl.key, mode = tbl.mode, stake = tbl.stake, buyIn = tbl.buyIn, host = tbl.host, phase = t.phase,
        handNo = t.handNo, round = t.round, turn = t.turn, wall = t.wall and #t.wall or 0, seats = seats, you = you,
        paused = tbl.pausedBy, message = message, chows = t.chows, flowers = t.flowers, log = {} }
    for k = math.max(1, #t.log - 7), #t.log do
        local e = t.log[k]
        if e then table.insert(st.log, { key = e.key, args = copy(e.args) }) end
    end
    if t.lastDiscard then st.lastDiscard = { tile = t.lastDiscard.tile, seat = t.lastDiscard.seat, id = t.lastDiscard.id, robbing = t.lastDiscard.robbing } end
    if t.result then
        local r = t.result
        st.result = { draw = r.draw, winner = r.winner, from = r.from, selfDrawn = r.selfDrawn, robbed = r.robbed, fan = r.fan,
            limit = r.limit, total = r.total, hand = copy(r.hand), payments = {} }
        for seat, amount in pairs(r.payments or {}) do st.result.payments[seat] = amount end
        st.result.reasons = {}
        for i, rs in ipairs(r.reasons or {}) do st.result.reasons[i] = { key = rs.key, fan = rs.fan } end
        if r.winner then st.result.exposed = copySets(t.seats[r.winner].exposed) end
    end
    if you then
        local s = t.seats[you]
        st.hand = copy(s.hand)
        if t.phase == "turn" and t.turn == you then
            st.drawn = t.drawn
            local o = MJ.turnOptions(t, you)
            st.canWin = o.win or nil
            st.kongs = {}
            for i, k in ipairs(o.kongs or {}) do st.kongs[i] = { tile = k.tile, kind = k.kind } end
            if MS.timed(tbl) then
                st.timeLeft = tbl.turnStart and math.max(0, math.ceil((tbl.turnStart + MS.TURN_SECONDS * 1000 - now()) / 1000)) or MS.TURN_SECONDS
            end
        end
        local claim = tbl.claim
        if claim and claim.eligible[you] and not claim.answers[you] and t.options and t.options[you] then
            local o = t.options[you]
            st.claim = { id = claim.id, win = o.win or nil, pung = o.pung or nil, kong = o.kong or nil, chows = copy(o.chows),
                timeLeft = MS.timed(tbl) and math.max(0, math.ceil((claim.deadline - now()) / 1000)) or nil }
        end
        if MS.HINTS and handRunning(t) and #s.hand % 3 == 1 then
            local seen = MJ.visible(t)
            local waits = MJ.waits(s.hand, #s.exposed, seen)
            if #waits > 0 then
                st.waits = {}
                local mine = MJ.counts(s.hand)
                for i, w in ipairs(waits) do st.waits[i] = { tile = w, left = 4 - (seen[w] or 0) - (mine[w] or 0) } end
            end
        end
        st.canRebuy = s.stack == 0 and not handRunning(t) or nil
        do
local p = online(username)
            if p then st.cash = S.cashOf(p) end
end
    end
    return st
end

function MS.broadcast(tbl, message, only)
    for username in pairs(tbl.members) do
        if not only or only == username then
            local p = online(username) or tbl.members[username].player
            if p then S.reply(p, "mjState", viewFor(tbl, username, message)) end
        end
    end
end

-- The table goes away: anyone still owed (a leaver whose hand the computer finished, a queued joiner)
-- is paid out (or their stack kept for their next visit), and nobody stays pointed at it.
local function close(tbl)
    for _, s in ipairs(tbl.t.seats) do
        if s.owner and (s.autoplay or not tbl.members[s.owner]) then cashOut(tbl, s.owner, s.stack) end
        if s.replaceWith then cashOut(tbl, s.replaceWith.username, s.replaceWith.stack) s.replaceWith = nil end
    end
    for username, key in pairs(seatIndex) do if key == tbl.key then seatIndex[username] = nil end end
    tables[tbl.key] = nil
end

-- A person leaves. Mid-hand the computer finishes their hand with their stack (no escaping a loss),
-- and the stack is cashed out when the hand ends; between hands it's cashed out now.
local function leaveTable(tbl, username, why)
    if not handRunning(tbl.t) then Rooms.invalidate(tbl) end
    local _, i = MS.seatOf(username)
    local p = online(username)
    tbl.members[username] = nil
    MS.updatePause(tbl)
    if i then
        local s = tbl.t.seats[i]
        if handRunning(tbl.t) then
            -- still at the table as far as money goes (no refund, no second table) until the hand is paid
            s.autoplay, s.leftAt = true, now()
            table.insert(tbl.t.log, { key = "MjLeavesMidHand", args = { s.name } })
            why = why or KG.M("IGUI_KnoxGamble_Mj_FinishesForYou")
            local claim = tbl.claim
            if claim and claim.eligible[i] and not claim.answers[i] then
                claim.eligible[i] = nil
                claim.ai[i] = MJ.aiClaim(tbl.t, i)
            end
        else
            seatIndex[username] = nil
            local inPlaques = cashOut(tbl, username, s.stack)
            table.insert(tbl.t.log, { key = "MjLeaves", args = { s.name } })
            tbl.t.seats[i] = newAISeat(tbl)
            MS.syncMode(tbl)
            if inPlaques > 0 then why = KG.M("IGUI_KnoxGamble_Poker_PaidInCasinoPlaques", KG.money(inPlaques)) end
        end
    else
        seatIndex[username] = nil
        -- still waiting for a seat: the buy-in goes back
        for _, s in ipairs(tbl.t.seats) do
            if s.replaceWith and s.replaceWith.username == username then
                cashOut(tbl, username, s.replaceWith.stack)
                s.replaceWith = nil
            end
        end
    end
    if p then S.reply(p, "mjClosed", { message = why }) end
    local anyone = false
    for _ in pairs(tbl.members) do anyone = true end
    if not anyone and not handRunning(tbl.t) then return close(tbl) end
    if tbl.host == username then for name in pairs(tbl.members) do tbl.host = name break end end
    MS.broadcast(tbl)
end
MS.leaveTable = leaveTable

-- Between hands: people who left mid-hand are paid out and a computer takes the seat; busted
-- computer players are replaced; queued people sit down; busted people get time to rebuy.
function MS.syncMode(tbl)
    local computers=false
    for _,s in ipairs(tbl.t.seats) do if s.ai then computers=true end end
    return Rooms.syncStackMode(tbl,"mahjong",computers)
end
local function betweenHands(tbl)
    local t = tbl.t
    for i, s in ipairs(t.seats) do
        if s.autoplay then
            cashOut(tbl, s.owner, s.stack)
            if seatIndex[s.owner] == tbl.key then seatIndex[s.owner] = nil end
            t.seats[i] = newAISeat(tbl)
        elseif s.ai and (s.stack <= 0 or s.replaceWith) then
            local who = s.replaceWith
            if who and tbl.members[who.username] then
                t.seats[i] = humanSeat(who.username, who.name, who.stack)
                tbl.members[who.username].seat = i
                table.insert(t.log, { key = "MjTakesSeat", args = { who.name, s.name } })
            else
                t.seats[i] = newAISeat(tbl)
                table.insert(t.log, { key = "MjSitsDown", args = { t.seats[i].name } })
            end
        elseif s.owner and s.stack <= 0 then
            s.needsRebuy = s.needsRebuy or now()
        end
        t.seats[i].timeouts, t.seats[i].afk = 0, nil       -- away last hand: your seat is yours again
    end
    MS.syncMode(tbl)
    for _,s in ipairs(t.seats) do saveStack(tbl,s) end
    local anyone = false
    for _ in pairs(tbl.members) do anyone = true end
    if not anyone then close(tbl) end
end
MS.betweenHands = betweenHands

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

local ACTIONS = {}

-- The table at the Mahjong Set the player stands by (x, y, z of the set's square).
local function tableHere(player, args)
    local x, y, z = tonumber(args.x), tonumber(args.y), tonumber(args.z)
    if not (x and y and z) then return nil end
    local square = getCell():getGridSquare(x, y, z)
    square=KG.gameTableSquare(square) or square
    if square then x,y,z=square:getX(),square:getY(),square:getZ() end
    if not MS.setOn(square) then return nil, KG.M("IGUI_KnoxGamble_Mj_NoSet") end
    local probe = { x = x, y = y, z = z }
    if not near(probe, player) then return nil, KG.M("IGUI_KnoxGamble_Mj_StandAtTheTable") end
    return keyAt(x, y, z), nil, x, y, z
end

function ACTIONS.host(player, args)
    local key, why, x, y, z = tableHere(player, args)
    if not key then return S.reply(player, "mjClosed", { message = why }) end
    if tables[key] then return ACTIONS.join(player, args) end
    local mode = Rooms.modeFor("mj",true)
    local maxStake = math.max(1, math.min(MS.MAX_STAKE, math.floor(KG.maxBet / MS.BUYIN_POINTS)))
    local stake = math.max(1, math.min(maxStake, math.floor(tonumber(args.stake) or 1)))
    local tbl = { key = key, x = x, y = y, z = z, host = S.keyOf(player), mode = mode, stake = stake,
        buyIn = stake * MS.BUYIN_POINTS, members = {}, nextHandAt = now() + 2500 }
    local stack, why2 = buyIn(tbl, player)
    if not stack then return S.reply(player, "mjClosed", { message = why2 }) end
    tbl.t = MJ.newTable({ stake = stake, chows = args.chows ~= false, flowers = args.flowers ~= false })
    tbl.t.mcPractice = mode=="fun"
    tbl.t.seats[1] = humanSeat(S.keyOf(player), displayName(player), stack)
    for i = 2, 4 do tbl.t.seats[i] = newAISeat(tbl) end
    tbl.members[S.keyOf(player)] = { player = player, seat = 1 }
    seatIndex[S.keyOf(player)] = key
    tables[key] = tbl
    saveStack(tbl, tbl.t.seats[1])
    table.insert(tbl.t.log, { key = "MjOpens", args = { displayName(player) } })
    MS.broadcast(tbl, KG.M("IGUI_KnoxGamble_Mj_Shuffling"))
end

function ACTIONS.join(player, args)
    local key, why = tableHere(player, args)
    if not key then return S.reply(player, "mjClosed", { message = why }) end
    local tbl = tables[key]
    if not tbl then return S.reply(player, "mjClosed", { message = KG.M("IGUI_KnoxGamble_Poker_ThatTableHasClosed") }) end
    local username = S.keyOf(player)
    local aiSeat
    for i, s in ipairs(tbl.t.seats) do if s.ai and not s.replaceWith then aiSeat = i break end end
    if not aiSeat then return S.reply(player, "mjClosed", { message = KG.M("IGUI_KnoxGamble_Poker_ThatTableIsFull") }) end
    local stack, why2 = buyIn(tbl, player)
    if not stack then return S.reply(player, "mjClosed", { message = why2 }) end
    Rooms.invalidate(tbl)
    tbl.members[username] = { player = player }
    seatIndex[username] = key
    tbl.t.seats[aiSeat].replaceWith = { username = username, name = displayName(player), stack = stack }
    do
if tbl.mode=="cash" and not tbl.mcNeedsBuyIn then saved()[username] = stack end
end
    if not handRunning(tbl.t) then betweenHands(tbl) end
    MS.broadcast(tbl, KG.M("IGUI_KnoxGamble_Poker_WillSitDownNext", displayName(player)))
end

local function afterMove(tbl)
    Rooms.bump(tbl)
    local t = tbl.t
    tbl.turnStart, tbl.think = nil, nil
    if t.phase == "done" then
        tbl.nextHandAt = now() + MS.NEXT_HAND_MS
        for _, s in ipairs(t.seats) do
            saveStack(tbl, s)
            if s.owner and not s.ai then
                local pl = online(s.owner)
                if pl then
                    pcall(function()
                        local q = require "MewrenCasino/QuestBridge"
                        if q and type(q.record) == "function" then
                            q.record(pl, "CASINO_ROUND_SETTLED", { game = "mahjong" }, 1, "mj:" .. tostring(tbl.key) .. ":" .. tostring(tbl.nextHandAt) .. ":" .. tostring(s.owner))
                        end
                    end)
                end
            end
        end
    end
    MS.broadcast(tbl)
end

function ACTIONS.discard(player, args, tbl, i)
    local t = tbl.t
    if tbl.pausedBy then return MS.broadcast(tbl, KG.M("IGUI_KnoxGamble_Blackjack_DangerTheGameIs"), S.keyOf(player)) end
    if t.turn ~= i or t.phase ~= "turn" then return MS.broadcast(tbl, nil, S.keyOf(player)) end
    local ok, why = MJ.discard(t, i, tostring(args.tile))
    if not ok then return MS.broadcast(tbl, KG.M(why), S.keyOf(player)) end
    t.seats[i].timeouts = 0
    afterMove(tbl)
end

function ACTIONS.win(player, args, tbl, i)
    if tbl.pausedBy or not MJ.selfWin(tbl.t, i) then return MS.broadcast(tbl, nil, S.keyOf(player)) end
    afterMove(tbl)
end

function ACTIONS.kong(player, args, tbl, i)
    if tbl.pausedBy or not MJ.declareKong(tbl.t, i, tostring(args.tile)) then return MS.broadcast(tbl, nil, S.keyOf(player)) end
    afterMove(tbl)
end

-- A claim (or a pass) on the discard with id args.id; stale ones are ignored.
function ACTIONS.claim(player, args, tbl, i)
    local claim = tbl.claim
    if not claim or claim.id ~= tonumber(args.id) or not claim.eligible[i] or claim.answers[i] then return end
    local kind = args.kind
    if kind == "win" or kind == "pung" or kind == "kong" or kind == "chow" then
        claim.answers[i] = { kind = kind, start = args.start and tostring(args.start) or nil }
    else
        claim.answers[i] = "pass"
    end
    MS.broadcast(tbl, nil, S.keyOf(player))
end

function ACTIONS.rebuy(player, args, tbl, i)
    local s = tbl.t.seats[i]
    if s.stack > 0 or handRunning(tbl.t) then return MS.broadcast(tbl, KG.M("IGUI_KnoxGamble_Poker_YouStillHaveChips"), S.keyOf(player)) end
    local stack, why = buyIn(tbl, player)
    if not stack then return MS.broadcast(tbl, why, S.keyOf(player)) end
    s.stack, s.needsRebuy = stack, nil
    saveStack(tbl, s)
    MS.broadcast(tbl)
end



function ACTIONS.pause(player, args, tbl, i)
    if not i or tbl.t.seats[i].autoplay then return end     -- waiting for a seat: you can't stop the table
    local m = tbl.members[S.keyOf(player)]
    if m then m.pausedSince = m.pausedSince or now() end
    MS.updatePause(tbl)
    MS.broadcast(tbl)
end

function ACTIONS.resume(player, args, tbl)
    local m = tbl.members[S.keyOf(player)]
    if m then m.pausedSince = nil end
    MS.updatePause(tbl)
    MS.broadcast(tbl)
end

function ACTIONS.leave(player, args, tbl) leaveTable(tbl, S.keyOf(player), nil) end

function MS.updatePause(tbl)
    local names = {}
    for username, m in pairs(tbl.members) do
        if m.pausedSince then
            local _, i = MS.seatOf(username)
            table.insert(names, i and tbl.t.seats[i].name or username)
        end
    end
    local was = tbl.pausedBy
    tbl.pausedBy = #names > 0 and table.concat(names, ", ") or nil
    if tbl.pausedBy and not was then tbl.pausedAt = now() end
    if not tbl.pausedBy and was and tbl.pausedAt then
        -- the clocks didn't run while paused
        local gap = now() - tbl.pausedAt
        if tbl.turnStart then tbl.turnStart = tbl.turnStart + gap end
        if tbl.claim then tbl.claim.deadline = tbl.claim.deadline + gap end
        if tbl.think then tbl.think.actAt = tbl.think.actAt + gap end
        tbl.pausedAt = nil
    end
end

---------------------------------------------------------------------------
-- Running the table
---------------------------------------------------------------------------

-- How long a computer player takes, like a person (ms).
function MS.thinkTime(kind)
    local ms = 700 + S.random(1100)
    if kind == "win" then ms = ms + 600 end
    if kind == "claim" then ms = 400 + S.random(700) end
    if S.random(100) <= 8 then ms = ms + 1200 + S.random(1500) end
    return math.floor(ms * MS.THINK_SCALE)
end

-- A claim window opens for a new discard: people who can claim get ~5 s; computer players decide now,
-- but their claims wait for the window to close (so their timing gives nothing away).
local function openClaim(tbl)
    local t = tbl.t
    local claim = { id = t.lastDiscard.id, eligible = {}, answers = {}, ai = {} }
    local people = false
    for seat in pairs(t.options or {}) do
        local s = t.seats[seat]
        local member = s.owner and tbl.members[s.owner]
        if computerPlays(tbl, s) or not member or member.pausedSince then
            claim.ai[seat] = (computerPlays(tbl, s) or not member) and MJ.aiClaim(t, seat) or nil
        else
            claim.eligible[seat] = true
            people = true
        end
    end
    claim.deadline = now() + (people and (MS.timed(tbl) and MS.CLAIM_MS or 1e12) or MS.thinkTime("claim"))
    tbl.claim = claim
    if people then MS.broadcast(tbl) end
end

local function closeClaim(tbl)
    local claim = tbl.claim
    local claims = {}
    for seat, c in pairs(claim.ai) do claims[seat] = c end
    for seat, a in pairs(claim.answers) do if a ~= "pass" then claims[seat] = a end end
    tbl.claim = nil
    MJ.resolveClaims(tbl.t, claims)
    afterMove(tbl)
end

local function claimReady(tbl)
    local claim = tbl.claim
    -- A claim opened in a solo game may outlive a human joining the queue.
    -- Bound that same window when multiplayer timing becomes applicable.
    if MS.timed(tbl) and claim.deadline > now() + MS.CLAIM_MS then
        claim.deadline = now() + MS.CLAIM_MS
        MS.broadcast(tbl)
    end
    if now() >= claim.deadline then return true end
    for seat in pairs(claim.eligible) do if not claim.answers[seat] then return false end end
    return true
end

local function computerTurn(tbl, i)
    local t = tbl.t
    local stamp = t.handNo .. ":" .. t.discardId .. ":" .. i .. ":" .. #t.seats[i].hand .. ":" .. #t.wall
    if not tbl.think or tbl.think.stamp ~= stamp then
        local move = MJ.aiTurn(t, i, S.random)
        tbl.think = { stamp = stamp, move = move, actAt = now() + MS.thinkTime(move.kind) }
    end
    if now() < tbl.think.actAt then return end
    local move = tbl.think.move
    tbl.think = nil
    if move.kind == "win" then MJ.selfWin(t, i)
    elseif move.kind == "kong" then MJ.declareKong(t, i, move.tile)
    else MJ.discard(t, i, move.tile) end
    afterMove(tbl)
end

-- The Mahjong Set picked up or the table gone: the hand ends with no payments and everyone is cashed out.
local function checkSet(tbl)
    local square = getCell():getGridSquare(tbl.x, tbl.y, tbl.z)
    if not square then return true end
    if MS.setOn(square) then return true end
    for _, s in ipairs(tbl.t.seats) do
        if s.owner then cashOut(tbl, s.owner, s.stack) s.stack = 0 end
    end
    for username in pairs(tbl.members) do
        local p = online(username)
        if p then S.reply(p, "mjClosed", { message = KG.M("IGUI_KnoxGamble_Mj_SetGone") }) end
    end
    close(tbl)                                   -- queued joiners' buy-ins go back there
    return false
end

function MS.tickTable(tbl)
    local t = tbl.t
    if now() >= (tbl.nextSetCheck or 0) then
        tbl.nextSetCheck = now() + 1000
        if not checkSet(tbl) then return end
        -- people who went offline: the computer finishes their hand, then they're cashed out
        for username in pairs(tbl.members) do
            local p=online(username)
            if not p or p:isDead() then leaveTable(tbl, username, nil) return end
        end
    end
    if tbl.pausedBy then
        for username, m in pairs(tbl.members) do
            if m.pausedSince and now() - m.pausedSince > MS.PAUSE_KICK_SECONDS * 1000 then
                leaveTable(tbl, username, KG.M("IGUI_KnoxGamble_Poker_YouWereAwayFrom"))
                return
            end
        end
        return
    end
    if not handRunning(t) then
        if now() < (tbl.nextHandAt or 0) then return end
        if tbl.mcPreparedHand ~= (t.handNo or 0) then
            betweenHands(tbl)
            tbl.mcPreparedHand=t.handNo or 0
            MS.broadcast(tbl)
        end
        if not tables[tbl.key] then return end
        -- busted people: rebuy or leave
        for i, s in ipairs(t.seats) do
            if s.needsRebuy then
                if now() - s.needsRebuy > MS.REBUY_SECONDS * 1000 then
                    leaveTable(tbl, s.owner, KG.M("IGUI_KnoxGamble_Poker_IsOutOfChips", s.name))
                    return
                end
                tbl.nextHandAt = now() + 1000
                return
            end
        end
        if not Rooms.consent(tbl) then return end
        if not Rooms.fundStacks(tbl,"mahjong") then
            return MS.broadcast(tbl,KnoxGamble.M("IGUI_WinterHome0844_8c9d9773bed9"))
        end
        Rooms.begin(tbl)
        MJ.startHand(t, S.random)
        do
for _, s in ipairs(t.seats) do saveStack(tbl, s) end
end
        tbl.dealtAt = now()
        afterMove(tbl)
        return
    end
    if t.phase == "claim" or t.phase == "rob" then
        if not tbl.claim or tbl.claim.id ~= t.lastDiscard.id then openClaim(tbl) end
        if claimReady(tbl) then closeClaim(tbl) end
        return
    end
    -- someone's turn
    local i = t.turn
    local s = t.seats[i]
    if computerPlays(tbl, s) then return computerTurn(tbl, i) end
    if not tbl.turnStart then
        tbl.turnStart = now()
        MS.broadcast(tbl)
    elseif MS.timed(tbl) and now() - tbl.turnStart > MS.TURN_SECONDS * 1000 then
        -- out of time: the drawn tile (or the last in hand) is thrown; twice and the computer takes over
        s.timeouts = (s.timeouts or 0) + 1
        table.insert(t.log, { key = "MjOutOfTime", args = { s.name } })
        if s.timeouts >= 2 then s.afk = true end            -- the computer plays your seat for the rest of this hand
        MJ.discard(t, i, t.drawn or s.hand[#s.hand])
        afterMove(tbl)
    end
end

function MS.tick()
    for _, tbl in pairs(tables) do
        local ok, err = pcall(MS.tickTable, tbl)
        if not ok then print("[KnoxGamble] Mahjong table error: " .. tostring(err)) end
    end
end

-- A stack from a mahjong table that closed (crash, quit, the set taken while away) goes back to its owner.
function MS.refund(player) end

-- You left mid-hand and sit back down at the same table: the seat is yours again, with the stack the
-- computer has been playing (no money moves; you cash out as usual when you leave between hands).
local function rejoin(tbl, i, player)
    local username = S.keyOf(player)
    local s = tbl.t.seats[i]
    s.autoplay, s.leftAt, s.afk, s.timeouts = nil, nil, nil, 0
    tbl.members[username] = { player = player, seat = i }
    MS.updatePause(tbl)
    if not tbl.members[tbl.host] then tbl.host = username end
    if handRunning(tbl.t) then
        -- Rejoining must not reset somebody else's turn deadline.
        if tbl.t.turn == i then tbl.turnStart, tbl.think = nil, nil end
    end
    table.insert(tbl.t.log, { key = "MjBack", args = { s.name } })
    MS.broadcast(tbl)
end

-- Start Table at a table where you already have a seat: back to it (or just the table again).
-- Returns true when handled.
local function sitBackDown(player, args)
    local username = S.keyOf(player)
    local tbl, i = MS.seatOf(username)
    if not tbl then return false end
    local finishing = i and tbl.t.seats[i].autoplay
    local key, why = tableHere(player, args)
    if key == tbl.key then
        if tbl.members[username] then
            -- a second click: you're already here
            tbl.members[username].player = player
            MS.broadcast(tbl, nil, username)
            return true
        end
        if finishing then
            local other = S.inAnyGame(player)
            if other and other ~= "mahjong" then S.reply(player, "mjClosed", { message = S.alreadyPlaying(other) }) return true end
            rejoin(tbl, i, player)
            return true
        end
    end
    if finishing then
        S.reply(player, "mjClosed", { message = (not key and why) or KG.M("IGUI_KnoxGamble_Mj_StillFinishing") })
        return true
    end
    return false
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
        rt.wakeTask("kg_mahjong", 0, _whTickFn)
    end
end
function MS.handle(player, command, args)
    _whWakeTick()
    local name = string.sub(command, 4)
    args = args or {}
    if name == "host" or name == "join" then
        if sitBackDown(player, args) then return end
        local other = S.inAnyGame(player)
        if other then return S.reply(player, "mjClosed", { message = S.alreadyPlaying(other) }) end
        MS.refund(player)
        return ACTIONS[name](player, args)
    end
    local tbl, i = MS.seatOf(S.keyOf(player))
    if not tbl then return S.reply(player, "mjClosed", {}) end
    if i and tbl.t.seats[i].autoplay then
        -- you left mid-hand: the computer is finishing it; your chips come when it ends
        return S.reply(player, "mjClosed", { message = KG.M("IGUI_KnoxGamble_Mj_FinishesForYou") })
    end
    if not tbl.members[S.keyOf(player)] then return S.reply(player, "mjClosed", {}) end
    tbl.members[S.keyOf(player)].player = player
    if not i and name ~= "leave" and name ~= "pause" and name ~= "resume" then return MS.broadcast(tbl, nil, S.keyOf(player)) end
    local action = ACTIONS[name]
    if not action then return end
    return action(player, args, tbl, i)
end

_whTickFn = function()
    local ok, err = pcall(MS.tick)
    if not ok then print("[KnoxGamble] Mahjong error: " .. tostring(err)) end
    if not _whHasAny(tables) then return false end
end
