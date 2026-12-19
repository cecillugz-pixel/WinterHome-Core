-- Knox Gamble: Texas Hold'em tables (server side).
-- One table per deck of cards on a table. The host picks stakes, blinds,
-- buy-in and how many computer players join; friends seated at the same
-- table can join (taking a computer player's seat between hands). The server
-- runs the hands: computer players "think" over a few ticks, human players
-- get a turn timer, and the table pauses while anyone at it is in danger.

if isClient() then return end

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Poker"
require "KnoxGamble_Server"

local E = require "MewrenCasino/Accounts"
local Rooms = require "MewrenCasino/Rooms"
local KG = KnoxGamble
local S = KG.Server
local P = KG.Poker
KG.PokerServer = KG.PokerServer or {}
local PS = KG.PokerServer

PS.TURN_SECONDS = 40          -- a human's turn timer (then check, or fold)
PS.THINK_SCALE = 1            -- computer players' thinking time (see PS.thinkTime); lower = faster
PS.THINK_PER_TICK = 12        -- simulations per tick while thinking
PS.NEXT_HAND_MS = 8000        -- results stay up this long (time to read who won)
PS.CASHOUT_CHANCE = 25        -- % a computer player at 2.5x the buy-in calls it a night, per hand
PS.WANDER_PER_MILLE = 15      -- per 1000 hands, the chance any computer player just heads home
PS.HISTORY = 5                -- hands kept for the History view
PS.SHOW_CHANCE = { bluffer = 45, maniac = 30 }   -- % chance to show after winning uncontested (others 10)
PS.PAUSE_KICK_SECONDS = 120   -- someone paused this long leaves the table

local tables = Rooms.bucket("pk")             -- [key "x,y,z"] = table
local seatIndex = Rooms.index("pk")          -- [username] = table key

function PS.forget() Rooms.reset("pk") end
function PS.tables() return tables end

local function now() return getTimestampMs() end
local function keyAt(x, y, z) return x .. "," .. y .. "," .. z end

function PS.seatOf(username)
    local key = seatIndex[username]
    local tbl = key and tables[key]
    if not tbl then seatIndex[username] = nil return nil end
    for i, s in ipairs(tbl.t.seats) do if s.id == username then return tbl, i end end
    -- A queued member has no rule seat until the current hand ends.
    if tbl.members[username] then return tbl, nil end
    seatIndex[username] = nil
    return nil
end

-- Saved stacks for cash games, so a crash never eats a buy-in.
local function saved() local d = S.store(); d.poker = d.poker or {}; return d.poker end

local function saveStack(tbl, seat)
    if seat.ai or not seat.id then return end
    if seat.mcPractice or tbl.mcNeedsBuyIn then return end
    saved()[seat.id] = seat.stack + seat.total   -- live real-money tables only
end

local function playerFor(tbl,username) return E.player(username) end

---------------------------------------------------------------------------
-- What each player sees
---------------------------------------------------------------------------

local function viewFor(tbl, username, message)
    local t = tbl.t
    local you = nil
    local seats = {}
    local showdown = t.street == "done" and t.result and t.result.shown
    for i, s in ipairs(t.seats) do
        if s.id == username then you = i end
        local cards = {}
        if s.dealt and s.cards[1] then
            if s.id == username or (showdown and showdown[i]) then
                cards = { s.cards[1], s.cards[2] }
            elseif not s.folded then
                cards = { "Back", "Back" }
            end
        end
        seats[i] = {
            name = s.name, ai = s.ai or nil, stack = s.stack, bet = s.bet, folded = s.folded or nil,
            allIn = s.allIn or nil, lastAction = s.lastAction, cards = cards, empty = (not s.id) or nil,
            sittingOut = s.sittingOut or nil, button = (i == t.button) or nil,
            shown = showdown and showdown[i] or nil, style = s.ai and P.PERSONALITIES[s.personality or "tight"].label or nil,
        }
    end
    local state = {
        key = tbl.key, mode = tbl.mode, small = t.small, big = t.big, buyIn = tbl.buyIn, host = tbl.host,
        street = t.street, handNo = t.handNo, board = { unpack(t.board) }, pot = P.pot(t), toAct = t.toAct, you = you,
        seats = seats, log = {}, paused = tbl.pausedBy, message = message, history = tbl.history,
    }
    for k = math.max(1, #t.log - 5), #t.log do table.insert(state.log, t.log[k]) end
    if t.result then
        state.result = {}
        for _, w in ipairs(t.result.winners) do
            table.insert(state.result, { name = t.seats[w.seat] and t.seats[w.seat].name or "?", amount = w.amount, hand = w.hand })
        end
    end
    if you and t.street ~= "done" and t.street ~= "waiting" then
        local s = t.seats[you]
        if s.cards[1] then
            local seven = { s.cards[1], s.cards[2] }
            for _, c in ipairs(t.board) do table.insert(seven, c) end
            if #seven >= 5 then state.yourHand = P.handName(P.evaluate(seven)) end
        end
        if t.toAct == you then
            state.legal = P.legal(t, you)
            -- the clock starts on the server's next tick; until then the whole turn is left
            state.timeLeft = tbl.turnStart and math.max(0, math.ceil((tbl.turnStart + PS.TURN_SECONDS * 1000 - now()) / 1000)) or PS.TURN_SECONDS
        end
    end
    if you then state.canRebuy = t.seats[you].stack == 0 and (t.street == "done" or t.street == "waiting" or t.seats[you].folded) end
    do
local player = playerFor(tbl, username)
        if player then state.cash = S.cashOf(player) end
end
    return state
end

function PS.broadcast(tbl, message, only)
    for username in pairs(tbl.members) do
        if not only or only == username then
            local player = playerFor(tbl, username)
            if player then S.reply(player, "pkState", viewFor(tbl, username, message)) end
        end
    end
end

-- Everyone's clients learn where tables are (for the "Join" menu option).
local function announceTables()
    local list = {}
    for key, tbl in pairs(tables) do
        local humans = 0
        for _ in pairs(tbl.members) do humans = humans + 1 end
        list[key] = { host = tbl.host, mode = tbl.mode, small = tbl.t.small, big = tbl.t.big, buyIn = tbl.buyIn, players = humans }
    end
    if isServer() then
        sendServerCommand(KG.MODULE, "pkTables", { tables = list })
    elseif KG.Client and KG.Client.onCommand then
        KG.Client.onCommand("pkTables", { tables = list })
    end
end

---------------------------------------------------------------------------
-- Seats
---------------------------------------------------------------------------

local function newAISeat(tbl)
    local taken = {}
    for _, s in ipairs(tbl.t.seats) do if s.name then taken[s.name] = true end end
    local name = P.pickNames(1, S.random, taken)[1]
    tbl.aiCounter = (tbl.aiCounter or 0) + 1
    return { id = "ai:" .. tbl.aiCounter, name = name, ai = true, personality = P.STYLES[S.random(#P.STYLES)],
        stack = tbl.buyIn, cards = {}, folded = true, allIn = false, bet = 0, total = 0, acted = false }
end

local function emptySeat()
    return { name = "(empty)", stack = 0, sittingOut = true, cards = {}, folded = true, allIn = false, bet = 0, total = 0, acted = false }
end

local function humanSeat(username, name, stack, practice)
    return { id = username, username=username, name = name, stack = stack, mcPractice=practice or nil, cards = {}, folded = true, allIn = false, bet = 0, total = 0, acted = false }
end

local function displayName(player)
    local ok, name = pcall(function()
        local desc = player:getDescriptor()
        return desc:getForename() .. " " .. desc:getSurname()
    end)
    if ok and name and name ~= " " then return name end
    return tostring(player:getUsername())
end

local function handRunning(t) return t.street ~= "done" and t.street ~= "waiting" end

-- Takes a buy-in (cash games) or gives fun chips. Returns the stack or nil, why.
local function buyIn(tbl,player)
    if tbl.mode=="fun" or tbl.mcNeedsBuyIn then return tbl.buyIn end
    local n=E.buyIn(player,tbl.buyIn,"poker")
    if not n then return nil,getText("IGUI_MewrenCasino_Local_0038") end
    return n
end

-- Folds someone out of the current hand (leaving, timing out, kicked).
local function foldOut(tbl, i)
    local t = tbl.t
    local s = t.seats[i]
    if not handRunning(t) or s.folded or not s.cards[1] then return end
    if t.toAct == i then
        P.act(t, i, "fold")
    else
        s.folded, s.acted, s.lastAction = true, true, "fold"
        P.advanceIfStuck(t)
    end
end

-- A human leaves: their stack goes back to them (cash games), the seat empties.
local function leaveTable(tbl, username, why)
    if not handRunning(tbl.t) then Rooms.invalidate(tbl) end
    local _, i = PS.seatOf(username)
    local player = playerFor(tbl, username)
    if i then
        foldOut(tbl, i)
        local s = tbl.t.seats[i]
        local stack = s.stack
        if stack > 0 then
            local inPlaques = E.cashOut(username,"poker")
            if inPlaques > 0 then
                local plaques = KG.M("IGUI_KnoxGamble_Poker_PaidInCasinoPlaques", KG.money(inPlaques))
                why = why and KG.M("IGUI_KnoxGamble_TwoSentences", why, plaques) or plaques
            end
        end
        saved()[username] = nil
        if handRunning(tbl.t) and s.total>0 then
            s.mcDeparted=true;s.stack=0;s.sittingOut=true;s.folded=true
            tbl.t.seats[i]=s
        else tbl.t.seats[i] = emptySeat() end
        table.insert(tbl.t.log, KG.M("IGUI_KnoxGamble_Poker_LeavesTheTableWith", s.name, KG.money(stack))
            or KG.M("IGUI_KnoxGamble_Poker_LeavesTheTable", s.name))
    else
        -- still waiting for a seat: cancel it and give the buy-in back
        for _, s in ipairs(tbl.t.seats) do
            if s.replaceWith and s.replaceWith.username == username then
                E.cashOut(username,"poker")
                s.replaceWith = nil
            end
        end
        saved()[username] = nil
    end
    tbl.members[username] = nil
    seatIndex[username] = nil
    PS.updatePause(tbl)
    if player then S.reply(player, "pkClosed", { message = why }) end
    local anyone = false
    for _ in pairs(tbl.members) do anyone = true end
    if not anyone then
        E.pokerAbandon(tbl.t)
        tables[tbl.key] = nil
    else
        if tbl.host == username then for name in pairs(tbl.members) do tbl.host = name break end end
        PS.broadcast(tbl)
    end
    announceTables()
end

-- Between hands: busted computer players leave and new ones sit down,
-- queued human joins take a computer player's seat. Now and then a computer
-- player who's well up calls it a night, or one just heads home; the seat
-- stays empty for a hand or two, then someone new pulls up a chair.
function PS.syncMode(tbl)
    local computers=false
    for _,s in ipairs(tbl.t.seats) do if s.ai or s.arriving then computers=true end end
    return Rooms.syncStackMode(tbl,"poker",computers)
end
local function betweenHands(tbl)
    local t = tbl.t
    for i, s in ipairs(t.seats) do
        if s.mcDeparted then t.seats[i]=emptySeat();s=t.seats[i] end
        if s.ai and s.stack > 0 and not s.replaceWith then
            local up = s.stack >= tbl.buyIn * 2.5 and S.random(100) <= PS.CASHOUT_CHANCE
            if up or S.random(1000) <= PS.WANDER_PER_MILLE then
                table.insert(t.log, KG.M(up and "IGUI_KnoxGamble_Poker_CallsItANight" or "IGUI_KnoxGamble_Poker_HeadsHome", s.name))
                t.seats[i] = emptySeat()
                t.seats[i].arriving = 1 + S.random(2)
            end
        elseif not s.id and s.arriving and not s.replaceWith then
            s.arriving = s.arriving - 1
            if s.arriving <= 0 then
                if tbl.mode=="fun" then
                    t.seats[i] = newAISeat(tbl)
                    table.insert(t.log, KG.M("IGUI_KnoxGamble_Poker_SitsDown", t.seats[i].name))
                else t.seats[i]=emptySeat() end
            end
        end
    end
    for i, s in ipairs(t.seats) do
        if s.replaceWith and not tbl.members[s.replaceWith.username] then s.replaceWith = nil end
        if (s.ai and s.stack == 0) or s.replaceWith then
            local who = s.replaceWith
            if who and not tbl.members[who.username] then who, s.replaceWith = nil, nil end
            if who then
                t.seats[i] = humanSeat(who.username, who.name, who.stack, tbl.mode=="fun")
                tbl.members[who.username].seat = i
                table.insert(t.log, KG.M("IGUI_KnoxGamble_Poker_GivesUpTheSeat", s.name, who.name))
            else
                t.seats[i] = newAISeat(tbl)
                table.insert(t.log, KG.M("IGUI_KnoxGamble_Poker_ComputerIsOutOf", s.name, t.seats[i].name))
            end
        elseif s.id and not s.ai and s.stack == 0 then
            if not s.sittingOut then table.insert(t.log, KG.M("IGUI_KnoxGamble_Poker_IsOutOfChips", s.name)) end
            s.sittingOut = true
        end
    end
    PS.syncMode(tbl)
    for _, s in ipairs(t.seats) do saveStack(tbl, s) end
end
PS.betweenHands = betweenHands

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

local ACTIONS = {}

function ACTIONS.host(player, args)
    local ok, why, x, y, z = S.tableHere(args.x, args.y, args.z, player)      -- a poker table: its anchor
    if not ok then return S.reply(player, "pkClosed", { message = why }) end
    local key = keyAt(x, y, z)
    if tables[key] then return ACTIONS.join(player, { x = x, y = y, z = z }) end
    local blinds = P.BLINDS[math.max(1, math.min(#P.BLINDS, math.floor(tonumber(args.blinds) or 1)))]
    local bbs = math.max(20, math.min(500, math.floor(tonumber(args.buyInBB) or P.BUYIN_BB)))
    local ais = math.max(0, math.min(P.MAX_SEATS - 1, math.floor(tonumber(args.ais) or 3)))
    local tbl = { key = key, x = x, y = y, z = z, host = S.keyOf(player), mode = Rooms.modeFor("pk",ais>0),
        buyIn = math.max(blinds[2], math.min(blinds[2] * bbs, KG.maxBet)), members = {}, nextHandAt = 0 }
    local stack, why2 = buyIn(tbl, player)
    if not stack then return S.reply(player, "pkClosed", { message = why2 }) end
    local seats = { humanSeat(S.keyOf(player), displayName(player), stack, tbl.mode=="fun") }
    tbl.t = P.newTable({ seats = {}, small = blinds[1], big = blinds[2] })
    tbl.t.seats = seats
    tbl.t.mcPractice=tbl.mode=="fun"
    seats[1].mcPractice=tbl.t.mcPractice
    for _ = 1, ais do table.insert(tbl.t.seats, newAISeat(tbl)) end
    tbl.members[S.keyOf(player)] = { player = player, seat = 1 }
    seatIndex[S.keyOf(player)] = key
    tables[key] = tbl
    saveStack(tbl, seats[1])
    table.insert(tbl.t.log, KG.M("IGUI_KnoxGamble_Poker_OpensTheTable", displayName(player)))
    tbl.nextHandAt = now() + 1500
    PS.broadcast(tbl, ais == 0 and KG.M("IGUI_KnoxGamble_Poker_WaitingForAnotherPlayer") or KG.M("IGUI_KnoxGamble_Poker_ShufflingUp"))
    announceTables()
end

function ACTIONS.join(player, args)
    local ok, why, x, y, z = S.tableHere(args.x, args.y, args.z, player)      -- a poker table: its anchor
    if not ok then return S.reply(player, "pkClosed", { message = why }) end
    local tbl = tables[keyAt(x, y, z)]
    if not tbl then return S.reply(player, "pkClosed", { message = KG.M("IGUI_KnoxGamble_Poker_ThatTableHasClosed") }) end
    local username = S.keyOf(player)
    local stack, why2 = buyIn(tbl, player)
    if not stack then return S.reply(player, "pkClosed", { message = why2 }) end
    local t = tbl.t
    local name = displayName(player)
    local seat = nil
    for i, s in ipairs(t.seats) do if not s.id then seat = i break end end
    if not seat and #t.seats < P.MAX_SEATS then
        table.insert(t.seats, emptySeat())
        seat = #t.seats
    end
    Rooms.invalidate(tbl)
    tbl.members[username] = { player = player }
    seatIndex[username] = tbl.key
    if seat and not handRunning(t) then
        t.seats[seat] = humanSeat(username, name, stack, tbl.mode=="fun")
        tbl.members[username].seat = seat
        saveStack(tbl, t.seats[seat])
        table.insert(t.log, KG.M("IGUI_KnoxGamble_Poker_SitsDown", name))
        PS.syncMode(tbl)
        PS.broadcast(tbl)
    else
        -- full: take a computer player's seat when this hand ends
        local aiSeat = nil
        for i, s in ipairs(t.seats) do if (s.ai or not s.id) and not s.replaceWith then aiSeat = i break end end
        if not aiSeat then
            tbl.members[username], seatIndex[username] = nil, nil
            do
E.cashOut(username,"poker")
end
            return S.reply(player, "pkClosed", { message = KG.M("IGUI_KnoxGamble_Poker_ThatTableIsFull") })
        end
        t.seats[aiSeat].replaceWith = { username = username, name = name, stack = stack }
        if not handRunning(t) then betweenHands(tbl) end
        do
if tbl.mode=="cash" and not tbl.mcNeedsBuyIn then saved()[username] = stack end
end
        PS.broadcast(tbl, KG.M("IGUI_KnoxGamble_Poker_WillSitDownNext", name))
    end
    announceTables()
end

function ACTIONS.act(player, args, tbl, i)
    local t = tbl.t
    if tbl.pausedBy then return PS.broadcast(tbl, KG.M("IGUI_KnoxGamble_Blackjack_DangerTheGameIs"), S.keyOf(player)) end
    local ok, why = P.act(t, i, args.kind, tonumber(args.to))
    if not ok then return PS.broadcast(tbl, why, S.keyOf(player)) end
    tbl.turnStart = nil
    PS.afterAction(tbl)
end

function ACTIONS.rebuy(player, args, tbl, i)
    local s = tbl.t.seats[i]
    if s.stack > 0 then return PS.broadcast(tbl, KG.M("IGUI_KnoxGamble_Poker_YouStillHaveChips"), S.keyOf(player)) end
    local stack, why = buyIn(tbl, player)
    if not stack then return PS.broadcast(tbl, why, S.keyOf(player)) end
    s.stack, s.sittingOut = stack, nil
    saveStack(tbl, s)
    table.insert(tbl.t.log, KG.M("IGUI_KnoxGamble_Poker_BuysBackInFor", s.name, KG.money(stack)))
    PS.broadcast(tbl)
end



function ACTIONS.pause(player, args, tbl)
    local username = S.keyOf(player)
    tbl.members[username].pausedSince = tbl.members[username].pausedSince or now()
    PS.updatePause(tbl)
    PS.broadcast(tbl)
end

function ACTIONS.resume(player, args, tbl)
    tbl.members[S.keyOf(player)].pausedSince = nil
    PS.updatePause(tbl)
    PS.broadcast(tbl)
end

function ACTIONS.leave(player, args, tbl)
    leaveTable(tbl, S.keyOf(player), nil)
end

function ACTIONS.tables(player)
    announceTables()
end

-- The table pauses while anyone at it is in danger or has stood up.
function PS.updatePause(tbl)
    local names = {}
    for username, member in pairs(tbl.members) do
        if member.pausedSince then
            local _, i = PS.seatOf(username)
            table.insert(names, i and tbl.t.seats[i].name or username)
        end
    end
    tbl.pausedBy = #names > 0 and table.concat(names, ", ") or nil
    if tbl.pausedBy then tbl.turnStart = nil end
end

---------------------------------------------------------------------------
-- Running the table
---------------------------------------------------------------------------

-- A computer player who won without a showdown sometimes shows its cards anyway.
function PS.maybeShow(tbl)
    local t = tbl.t
    local w = t.result and t.result.uncontested and t.result.winners[1]
    local s = w and t.seats[w.seat]
    if not (s and s.ai and s.cards[1]) then return end
    if S.random(100) > (PS.SHOW_CHANCE[s.personality] or 10) then return end
    local hand = KG.M("IGUI_KnoxGamble_Poker_Shown")
    if #t.board >= 3 then
        local cards = { s.cards[1], s.cards[2] }
        for _, c in ipairs(t.board) do table.insert(cards, c) end
        hand = P.handName(P.evaluate(cards))
    end
    t.result.shown = { [w.seat] = hand }
    table.insert(t.log, KG.M("IGUI_KnoxGamble_Poker_ShowsCards", s.name))
end

-- The last few hands, for the History view: board, winners, and any cards shown.
function PS.recordHand(tbl)
    local t = tbl.t
    if not t.result or tbl.recordedHand == t.handNo then return end
    tbl.recordedHand = t.handNo
    local h = { handNo = t.handNo, board = { unpack(t.board) }, winners = {}, shown = {} }
    for _, w in ipairs(t.result.winners or {}) do
        table.insert(h.winners, { name = t.seats[w.seat] and t.seats[w.seat].name or "?", amount = w.amount, hand = w.hand })
    end
    for i, hand in pairs(t.result.shown or {}) do
        local s = t.seats[i]
        if s and s.cards[1] then table.insert(h.shown, { name = s.name, cards = { s.cards[1], s.cards[2] }, hand = hand }) end
    end
    tbl.history = tbl.history or {}
    table.insert(tbl.history, h)
    while #tbl.history > PS.HISTORY do table.remove(tbl.history, 1) end
end

function PS.afterAction(tbl)
    Rooms.bump(tbl)
    local t = tbl.t
    if t.street == "done" then
        if tbl.recordedHand ~= t.handNo then PS.maybeShow(tbl) end
        PS.recordHand(tbl)
        tbl.nextHandAt = now() + PS.NEXT_HAND_MS
        for _, s in ipairs(t.seats) do saveStack(tbl, s) end
    end
    PS.broadcast(tbl)
end

local function humansPlaying(tbl)
    for _, s in ipairs(tbl.t.seats) do
        if s.id and not s.ai and s.stack > 0 and not s.sittingOut then return true end
    end
    return false
end

function PS.tickTable(tbl)
    local t = tbl.t
    -- Presence is checked only on live tables, using the existing game tick.
    if now() >= (tbl.nextPresenceCheck or 0) then
        tbl.nextPresenceCheck=now()+1000
        for username in pairs(tbl.members) do
            local p=E.player(username)
            if not p or p:isDead() then leaveTable(tbl,username);return end
        end
    end
    if tbl.pausedBy then
        for username, member in pairs(tbl.members) do
            if member.pausedSince and now() - member.pausedSince > PS.PAUSE_KICK_SECONDS * 1000 then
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
            PS.broadcast(tbl)
        end
        if humansPlaying(tbl) and Rooms.consent(tbl) and not Rooms.fundStacks(tbl,"poker") then
            tbl.nextHandAt=now()+3000
            return PS.broadcast(tbl,KnoxGamble.M("IGUI_WinterHome0844_8c9d9773bed9"))
        end
        if humansPlaying(tbl) and Rooms.consent(tbl) and P.startHand(t, S.random) then
            Rooms.begin(tbl)
            tbl.think, tbl.turnStart = nil, nil
            PS.afterAction(tbl)
        else
            tbl.nextHandAt = now() + 3000
        end
        return
    end
    local i = t.toAct
    local s = i and t.seats[i]
    if not s then return end
    if s.ai then
        local stamp = t.handNo .. ":" .. t.street .. ":" .. i .. ":" .. t.currentBet
        if not tbl.think or tbl.think.stamp ~= stamp then
            tbl.think = P.newThinker(t, i)
            tbl.think.stamp, tbl.think.started = stamp, now()
        end
        if tbl.think.sims < P.SIMULATIONS then
            P.think(tbl.think, S.random, PS.THINK_PER_TICK)
            return
        end
        -- decide once, then wait as long as a person would before acting
        if not tbl.think.kind then
            local equity = P.thinkerEquity(tbl.think)
            tbl.think.kind, tbl.think.to = P.aiDecide(t, i, S.random, equity)
            tbl.think.actAt = tbl.think.started + PS.thinkTime(t, i, tbl.think.kind, tbl.think.to, S.random, equity)
            local tell = P.tell(t, i, tbl.think.kind, equity, S.random)
            if tell then
                table.insert(t.log, tell)
                PS.broadcast(tbl)
            end
        end
        if now() < tbl.think.actAt then return end
        local kind, to = tbl.think.kind, tbl.think.to
        tbl.think = nil
        if not P.act(t, i, kind, to) then P.act(t, i, P.legal(t, i).check and "check" or "fold") end
        PS.afterAction(tbl)
    else
        if not tbl.turnStart then
            tbl.turnStart = now()
            PS.broadcast(tbl)
        elseif now() - tbl.turnStart > PS.TURN_SECONDS * 1000 then
            local legal = P.legal(t, i)
            P.act(t, i, legal.check and "check" or "fold")
            table.insert(t.log, KG.M("IGUI_KnoxGamble_Poker_RanOutOfTime", s.name))
            tbl.turnStart = nil
            PS.afterAction(tbl)
        end
    end
end

-- How long a computer player takes to act, in ms: like a person, quick with easy
-- folds and checks, slower when facing a bet, slower still on a big decision, and
-- now and then a long think. Aggressive players are snappier, cautious ones slower.
-- Timing tells: a big hand often brings a long pause, a weak one a quick check.
function PS.thinkTime(t, i, kind, to, random, equity)
    local s = t.seats[i]
    local legal = P.legal(t, i)
    local toCall = legal.toCall or 0
    local ms = 900 + random(1300)
    if toCall > 0 then ms = ms + 300 + random(900) end
    if kind == "raise" or kind == "bet" then ms = ms + 400 + random(1200) end
    if kind == "fold" and t.street == "preflop" and toCall <= t.big then ms = 500 + random(900) end
    if toCall >= s.stack * 0.3 or (to and to >= (s.bet + s.stack) * 0.5) then ms = ms + 1500 + random(2500) end
    if t.street == "river" then ms = ms + random(800) end
    if random(100) <= 8 then ms = ms + 2000 + random(3000) end
    if equity and equity >= 0.7 and kind ~= "fold" and kind ~= "check" and random(100) <= 60 then ms = ms + 800 + random(1500) end
    if equity and equity < 0.35 and kind == "check" then ms = ms * 0.6 end
    local style = s.personality
    if style == "aggressive" then ms = ms * 0.8 elseif style == "cautious" then ms = ms * 1.2
    elseif style == "maniac" or style == "station" or style == "shover" then ms = ms * 0.65
    elseif style == "rock" or style == "shark" then ms = ms * 1.3 end
    return math.floor(math.min(ms, 9000) * PS.THINK_SCALE)
end

function PS.tick()
    for _, tbl in pairs(tables) do
        local ok, err = pcall(PS.tickTable, tbl)
        if not ok then print("[KnoxGamble] Poker table error: " .. tostring(err)) end
    end
end

-- Stacks from a cash game that closed (crash, quit) go back to their owner.
function PS.refund(player) end -- startup source-aware recovery owns this -- startup source-aware recovery owns this

local function _whHasAny(t)
    if type(t) ~= "table" then return false end
    for _ in pairs(t) do return true end
    return false
end
local _whTickFn
local function _whWakeTick()
    local okRt, rt = pcall(require, "Core/WH_Runtime")
    if okRt and type(rt) == "table" and type(rt.wakeTask) == "function" then
        rt.wakeTask("kg_poker", 0, _whTickFn)
    end
end
function PS.handle(player, command, args)
    _whWakeTick()
    local name = string.sub(command, 4)
    args = args or {}
    if name == "host" or name == "join" or name == "tables" then
        if name ~= "tables" then
            local other = S.inAnyGame(player)
            if other then return S.reply(player, "pkClosed", { message = S.alreadyPlaying(other) }) end
            PS.refund(player)
        end
        return ACTIONS[name](player, args)
    end
    local tbl, i = PS.seatOf(S.keyOf(player))
    if not tbl then
        -- waiting for a seat (queued join) still counts as at the table
        local key = seatIndex[S.keyOf(player)]
        tbl = key and tables[key]
        if not tbl then return S.reply(player, "pkClosed", {}) end
        if name ~= "leave" and name ~= "pause" and name ~= "resume" then return PS.broadcast(tbl, nil, S.keyOf(player)) end
    end
    local action = ACTIONS[name]
    if not action then return end
    if not i and name~="leave" and name~="pause" and name~="resume" then return PS.broadcast(tbl,nil,S.keyOf(player)) end
    return action(player, args, tbl, i)
end

_whTickFn = function()
    local ok, err = pcall(PS.tick)
    if not ok then print("[KnoxGamble] Poker error: " .. tostring(err)) end
    if not _whHasAny(tables) then return false end
end
