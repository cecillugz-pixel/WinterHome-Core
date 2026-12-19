-- Knox Gamble: darts (server side). One match per dartboard.
--
-- Throws: the server readies each dart (a start time and a wobble seed) and owns the circle's
-- timing. The client sends only where it aimed and how long after the dart was readied it
-- clicked; the server keeps that within its own clock (D.LAG_MS of slack), works out the circle
-- itself and rolls where the dart lands. Aiming XP is given here, from that landing spot.
--
-- Money (501 and Around the Clock, against the computer or another player): each player's
-- stake is added to ModData KnoxGamble.escrow[username] when it's taken. A finished match is
-- marked settled first, then each player's escrow is cleared and the winner paid (each in its
-- own pcall: a failure can lose a payout, never pay twice). Leaving early, walking away too
-- long, an idle turn, dying, disconnecting or the board going: the match ends and everyone's
-- stake comes back (a dead or disconnected player gets theirs on their next open, from the
-- escrow). Nobody forfeits. Plan: docs/plan-darts.md.

if isClient() then return end

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Darts"
require "KnoxGamble_Server"

local E = require "MewrenCasino/Accounts"
local Rooms = require "MewrenCasino/Rooms"
local KG = KnoxGamble
local S = KG.Server
local D = KG.Darts
KG.DartServer = KG.DartServer or {}
local DS = KG.DartServer

local matches = Rooms.bucket("dt")   -- [board key] = match
local members = Rooms.index("dt")   -- [username] = board key

local function now() return getTimestampMs() end
local function unit() return (ZombRand(1000000) + 0.5) / 1000000 end

function DS.has(key) return members[key] ~= nil end
function DS.forget() Rooms.reset("dt") end
function DS.matchOf(username) return members[username] and matches[members[username]] end

local function online(username) return E.player(username) end

local function boardHere(m)
    local square = getCell():getGridSquare(m.x, m.y, m.z)
    return square and D.boardOn(square) ~= nil
end

local function lineCheck(m, player)
    if not player or player:isDead() then return false, "far" end
    return D.atLine(player:getX(), player:getY(), player:getZ(), m.x, m.y, m.z, m.facing)
end

local function addEscrow(username, amount)
    local escrow = S.store().escrow
    escrow[username] = (escrow[username] or 0) + amount
end

local function takeEscrow(username, amount)
    local escrow = S.store().escrow
    escrow[username] = math.max(0, (escrow[username] or 0) - amount)
    if escrow[username] == 0 then escrow[username] = nil end
end

local function humans(m)
    local list = {}
    for i, seat in ipairs(m.seats) do if seat.user then table.insert(list, i) end end
    return list
end

---------------------------------------------------------------------------
-- What each player sees (fresh tables each time: single player gets them as they are)
---------------------------------------------------------------------------

local function seatView(m, seat)
    local darts = {}
    for i, h in ipairs(seat.darts) do darts[i] = { label = D.label(h), points = h.points } end
    return { name = seat.name, cpu = seat.cpu, score = seat.score, target = seat.target, darts = darts,
        staked = seat.staked or 0, ready = seat.ready or nil, bulls = seat.bulls, points = seat.points, thrown = seat.thrown }
end

local function viewFor(m, username, message)
    local player = online(username)
    local seats = {}
    local mySeat
    for i, seat in ipairs(m.seats) do
        seats[i] = seatView(m, seat)
        if seat.user == username then mySeat, seats[i].me = i, true end
    end
    local state = {
        phase = m.phase, game = m.game, opponent = m.opponent, mode = m.mode, stake = m.stake,
        seats = seats, me = mySeat, turn = m.turn, round = m.round, dartInTurn = m.dartInTurn,
        host = m.seats[1] and m.seats[1].user == username or nil,
        cash = player and S.cashOf(player) or 0, plaques = player and S.plaquesOf(player) or 0,
        darts = 3, paused = m.pausedBy, message = message,
        result = m.result and { winner = m.result.winner, draw = m.result.draw, pot = m.result.pot,
            inPlaques = m.result.inPlaques and m.result.inPlaques[username] or nil, why = m.result.why } or nil,
        board = { x = m.x, y = m.y, z = m.z, facing = m.facing },
    }
    -- the dart this player is to throw: when it's ready (ms from now), its seed and its aim
    if m.arm and m.arm.user == username then
        state.arm = { id = m.arm.id, inMs = math.max(0, m.arm.at - now()), seed = m.arm.seed,
            period = m.arm.p.period, wobble = m.arm.p.wobble, rMax = m.arm.p.rMax, rMin = m.arm.p.rMin }
    end
    -- throws since this player's last update, to animate in order
    local throws = {}
    local seen = m.seen[username] or 0
    for _, t in ipairs(m.throws) do
        if t.id > seen then
            table.insert(throws, { id = t.id, seat = t.seat, x = t.x, y = t.y, label = D.label(t.hit), points = t.hit.points,
                ring = t.hit.ring, delay = math.max(0, t.at - now()), result = t.result, xp = t.xp and t.user == username and t.xp or nil,
                before = t.before and { score = t.before.score, target = t.before.target } or nil })
        end
    end
    if #m.throws > 0 then m.seen[username] = m.throws[#m.throws].id end
    state.throws = throws
    return state
end

local function broadcast(m, message, messages)
    m.mcBroadcast=broadcast
    for _, i in ipairs(humans(m)) do
        local username = m.seats[i].user
        local player = online(username)
        if player then
            S.reply(player, "dtState", viewFor(m, username, (messages and messages[username]) or message))
        end
    end
end

---------------------------------------------------------------------------
-- Readying darts, turns
---------------------------------------------------------------------------

local function arm(m, at)
    local seat = m.seats[m.turn]
    if not seat or not seat.user then m.arm = nil return end
    local player = online(seat.user)
    local p = D.params(player and D.aimingLevel(player) or 0, player and D.shakeOf(player) or 0)
    m.armId = (m.armId or 0) + 1
    m.arm = { id = m.armId, user = seat.user, at = at, seed = ZombRand(100000) + 1, p = p }
    m.turnSince = at
end

local function newSeat(user, name, cpu)
    return { user = user, name = name, cpu = cpu, score = D.START_SCORE, target = 1, darts = {}, staked = 0,
        bulls = 0, points = 0, thrown = 0, pauseUsed = 0 }
end

local function resetScores(m)
    for _, seat in ipairs(m.seats) do
        seat.score, seat.target, seat.darts, seat.turnStart = D.START_SCORE, 1, {}, D.START_SCORE
        seat.bulls, seat.points, seat.thrown = 0, 0, 0
    end
    m.turn, m.round, m.dartInTurn, m.throws, m.result = 1, 1, 0, {}, nil
end

-- `before`: the seat's score and target before this dart, so the window can hold them until the
-- dart is seen landing.
local function record(m, seatIndex, x, y, hit, at, result, xp, before)
    m.throwId = (m.throwId or 0) + 1
    table.insert(m.throws, { id = m.throwId, seat = seatIndex, x = x, y = y, hit = hit, at = at, result = result,
        xp = xp, user = m.seats[seatIndex].user, before = before })
    while #m.throws > 12 do table.remove(m.throws, 1) end
end

-- Applies a dart to the seat's game. Returns "ok", "bust" or "win".
local function apply(m, seat, hit)
    seat.thrown = seat.thrown + 1
    seat.points = seat.points + hit.points
    if hit.ring == "bull" or hit.ring == "outer" then seat.bulls = seat.bulls + 1 end
    table.insert(seat.darts, hit)
    if m.game == "x01" then
        local score, result = D.x01(seat.score, hit, seat.turnStart)
        seat.score = score
        return result
    elseif m.game == "clock" then
        local target, result = D.clock(seat.target, hit)
        seat.target = target
        return result
    end
    return "ok"
end

local settle, endMatch

-- The next seat's turn (after the pause to pull the darts out). Computer turns are played at
-- once and shown in order; then it's the next human's turn.
local function nextTurn(m, at)
    while true do
        m.turn = m.turn % #m.seats + 1
        if m.turn == 1 then m.round = m.round + 1 end
        local limit = D.MAX_ROUNDS[m.game]
        if limit and m.round > limit then return endMatch(m, "draw") end
        local seat = m.seats[m.turn]
        seat.darts, seat.turnStart, m.dartInTurn = {}, seat.score, 0
        if not seat.cpu then
            arm(m, at)
            return
        end
        -- the computer's three darts
        for k = 1, 3 do
            at = at + D.CPU_DART_MS + ZombRand(2 * D.CPU_DART_SPREAD + 1) - D.CPU_DART_SPREAD
            local ax, ay = D.cpuAim(m.game, seat)
            local x, y = D.cpuLand(seat.cpu, ax, ay, unit(), unit())
            local hit = D.score(x, y)
            local before = { score = seat.score, target = seat.target }
            local result = apply(m, seat, hit)
            record(m, m.turn, x, y, hit, at, result, nil, before)
            if result == "win" then return settle(m, m.turn, at) end
            if result == "bust" or k == 3 then break end
        end
        at = at + D.COLLECT_MS
    end
end

---------------------------------------------------------------------------
-- Money
---------------------------------------------------------------------------

-- Gives a seat its stake back: in hand if they're here, else it stays in escrow for their
-- next open (S.refundLeftover).
local function refundSeat(seat)
    if not seat.user then return end
    local a=E.byName(seat.user)
    if a then E.refund(a,"darts:main");local p=E.player(seat.user);if p then E.push(p) end end
    seat.staked=0
end

-- A winner: settled first, then each player's escrow cleared and the pot paid.
function settle(m,winner,at)
    if m.settled then return end
    E.groupFinish(m,winner,"darts",false)
    m.settled,m.phase=true,"over"
    m.result={winner=winner,pot=m.mode=="cash" and m.stake*2 or 0,inPlaques={},at=at}
end

-- Ends a match without a winner: every stake comes back.
function endMatch(m, why)
    if m.settled then return end
    m.settled, m.phase, m.arm = true, "over", nil
    for _, seat in ipairs(m.seats) do refundSeat(seat) end
    m.result = { draw = true, pot = 0, why = why }
end

-- Back to the setup, keeping who's here.
local function toLobby(m)
    m.mcSettled=nil
    m.phase, m.settled, m.arm, m.pausedBy = "lobby", nil, nil, nil
    for i = #m.seats, 1, -1 do
        if m.seats[i].cpu then table.remove(m.seats, i) end
    end
    for _, seat in ipairs(m.seats) do seat.ready, seat.pauseUsed, seat.pausedSince, seat.away = nil, 0, nil, nil end
    resetScores(m)
    m.result = nil
end

---------------------------------------------------------------------------
-- Leaving
---------------------------------------------------------------------------

local function drop(m, username, why)
    local idx
    for i, seat in ipairs(m.seats) do if seat.user == username then idx = i end end
    if not idx then return end
    if m.phase == "playing" then
        local name = m.seats[idx].name
        endMatch(m, KG.M("IGUI_KnoxGamble_Darts_Left", name))
        broadcast(m, KG.M("IGUI_KnoxGamble_Darts_LeftTheMatchStakes", name))
    end
    table.remove(m.seats, idx)
    members[username] = nil
    local player = online(username)
    if player then S.reply(player, "dtClosed", { message = why }) end
    if #humans(m) == 0 then
        matches[m.key] = nil
        return
    end
    toLobby(m)
    broadcast(m, nil)
end

local function closeBoard(m, why)
    if m.phase == "playing" then endMatch(m, why) end
    for _, i in ipairs(humans(m)) do
        local username = m.seats[i].user
        members[username] = nil
        local player = online(username)
        if player then S.reply(player, "dtClosed", { message = why }) end
    end
    matches[m.key] = nil
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

local ACTIONS = {}

function ACTIONS.open(player, args)
    local x, y, z = tonumber(args.x), tonumber(args.y), tonumber(args.z)
    local square = x and getCell():getGridSquare(x, y, z)
    local board, facing = D.boardOn(square)
    if not board then return S.reply(player, "dtClosed", { message = KG.M("IGUI_KnoxGamble_Darts_TheDartboardIsnT") }) end
    local ok, why = D.canOpen(player:getX(), player:getY(), player:getZ(), x, y, z, facing)
    if not ok then return S.reply(player, "dtClosed", { message = D.LINE_TEXT[why] }) end
    local key = x .. "," .. y .. "," .. z
    local username = S.keyOf(player)
    local name = (player.getDisplayName and player:getDisplayName()) or username
    local m = matches[key]
    if m and m.seats[1] and m.seats[1].user == username then
        members[username] = key
        return broadcast(m, nil)
    end
    if m then
        local h = humans(m)
        if m.phase ~= "lobby" or #h >= 2 then
            return S.reply(player, "dtClosed", { message = KG.M("IGUI_KnoxGamble_Checkers_SomeoneIsAlreadyPlaying") })
        end
        for i=#m.seats,2,-1 do if not m.seats[i].user then table.remove(m.seats,i) end end
        m.opponent,m.mode,m.stake="player",Rooms.modeFor("dt",false),math.max(10,KG.minBet)
        table.insert(m.seats, newSeat(username, name))
        Rooms.invalidate(m)
        members[username] = key
        return broadcast(m, nil, { [username] = KG.M("IGUI_KnoxGamble_Darts_YouJoinedTheMatch") })
    end
    m = { key = key, x = x, y = y, z = z, facing = facing, phase = "lobby", game = "x01", opponent = "pub",
        mode = Rooms.modeFor("dt",true), stake = 0, seats = { newSeat(username, name) }, throws = {}, seen = {}, round = 1, turn = 1, dartInTurn = 0 }
    matches[key], members[username] = m, key
    broadcast(m, nil, { [username] = KG.M("IGUI_KnoxGamble_Darts_PickAGamePractice") })
end

-- The host picks the game, the opponent, cash or fun, and the stake.
function ACTIONS.setup(player, args, m, seat, idx)
    local username = S.keyOf(player)
    local function refuse(text) S.reply(player, "dtState", viewFor(m, username, text)) end
    if m.phase == "over" then toLobby(m) end
    if m.phase ~= "lobby" then return refuse(KG.M("IGUI_KnoxGamble_Darts_FinishThisMatchFirst")) end
    if idx ~= 1 then return refuse(KG.M("IGUI_KnoxGamble_Darts_ThePlayerWhoOpened")) end
    local game = (args.game=="x01" or args.game=="clock") and args.game or m.game
    local opponent = (args.opponent == "player" or D.CPU[args.opponent]) and args.opponent or m.opponent

    local mode = Rooms.modeFor("dt",opponent~="player")
    local stake = 0
    if mode=="cash" then
        stake = math.max(KG.minBet,math.min(math.floor(tonumber(args.stake) or 10),KG.maxBet))
    end
    -- a second player only fits a match against another player
    if opponent ~= "player" and #m.seats > 1 then
        for i = #m.seats, 2, -1 do
            local other = m.seats[i]
            if other.user then
                members[other.user] = nil
                local p = online(other.user)
                if p then S.reply(p, "dtClosed", { message = KG.M("IGUI_KnoxGamble_Darts_TheMatchChangedTo") }) end
            end
            table.remove(m.seats, i)
        end
    end
    m.game, m.opponent, m.mode, m.stake = game, opponent, mode, stake
    Rooms.invalidate(m)
    broadcast(m, nil)
end

-- Ready (host: Start; the second player: Accept). Starts when every player is ready.
function ACTIONS.start(player, args, m, seat, idx)
    local username = S.keyOf(player)
    local function refuse(text) S.reply(player, "dtState", viewFor(m, username, text)) end
    if m.phase == "over" then toLobby(m) end
    if m.phase ~= "lobby" then return refuse(KG.M("IGUI_KnoxGamble_Darts_TheMatchHasAlready")) end
    local ok, why = lineCheck(m, player)
    if not ok then return refuse(D.LINE_TEXT[why]) end
    -- the second player accepts exactly the stake they were shown
    if idx > 1 and tonumber(args.stake) ~= m.stake then return refuse(KG.M("IGUI_KnoxGamble_Checkers_TheStakeChangedCheck")) end
    if m.mode=="cash" and S.cashOf(player) < m.stake then return refuse(KG.M("IGUI_KnoxGamble_Darts_YouDonHaveOn", KG.money(m.stake))) end
    Rooms.ready(m,seat,true)
    if m.opponent == "player" then
        if #humans(m) < 2 then return broadcast(m, nil, { [username] = KG.M("IGUI_KnoxGamble_Darts_WaitingForAnotherPlayer") }) end
        if not Rooms.allReady(m,2) then return broadcast(m,KnoxGamble.M("IGUI_WinterHome0844_57dc6679a751")) end
    end
    if not Rooms.startGroup(m,"darts",function()
    if D.CPU[m.opponent] then table.insert(m.seats, newSeat(nil, D.CPU[m.opponent].name, m.opponent)) end
    resetScores(m)
    m.mcSettled=nil
    m.phase, m.settled, m.startedAt = "playing", nil, now()
    m.seats[1].turnStart = m.seats[1].score
    for _, s in ipairs(m.seats) do s.pauseUsed = 0 end
    arm(m, now() + 600)
    end) then
        return broadcast(m,KnoxGamble.M("IGUI_WinterHome0844_edbc3c171780"))
    end
    broadcast(m, m.game == "practice" and KG.M("IGUI_KnoxGamble_Darts_ThrowAtTheBull") or (KG.M("IGUI_KnoxGamble_Darts_GameOnToThrow", m.seats[1].name)))
end

function ACTIONS.throw(player, args, m, seat, idx)
    local username = S.keyOf(player)
    local function refuse(text) S.reply(player, "dtState", viewFor(m, username, text)) end
    if m.phase ~= "playing" or m.turn ~= idx or not m.arm or m.arm.user ~= username then return refuse(nil) end
    if m.pausedBy then return refuse(KG.M("IGUI_KnoxGamble_Roulette_PausedWaitingFor", m.pausedBy)) end
    local t = now()
    if t < m.arm.at then return refuse(nil) end
    if seat.lastThrow and t - seat.lastThrow < D.MIN_GAP_MS then return refuse(nil) end
    local ok, why = lineCheck(m, player)
    if not ok then return refuse(D.LINE_TEXT[why]) end
    -- the click's moment: the client's count, kept within the server's own clock
    local serverMs = t - m.arm.at
    local ms = tonumber(args.ms) or serverMs
    ms = math.max(serverMs - D.LAG_MS, math.min(serverMs, ms))
    local ax, ay = D.clampAim(args.x, args.y)
    local x, y = D.land(m.arm.p, m.arm.seed, ms, ax, ay, unit(), unit(), unit(), unit())
    local hit = D.score(x, y)
    seat.lastThrow = t
    m.arm = nil
    -- Aiming XP for this dart (the number asked for in Around the Clock)
    local level = D.aimingLevel(player)
    local xp = D.xpFor(hit, m.game == "clock" and seat.target or nil, level) * D.xpMultiplier()
    if xp > 0 then
        local given = pcall(function()
            if addXp then addXp(player, Perks.Aiming, xp) else player:getXp():AddXP(Perks.Aiming, xp) end
        end)
        if not given then xp = 0 end
    end
    local before = { score = seat.score, target = seat.target }
    local result = apply(m, seat, hit)
    m.dartInTurn = m.dartInTurn + 1
    record(m, idx, x, y, hit, t, result, xp > 0 and xp or nil, before)
    if result == "win" then
        settle(m, idx, t)
    elseif result == "bust" or m.dartInTurn >= 3 then
        if #m.seats == 1 then
            seat.darts, seat.turnStart, m.dartInTurn = {}, seat.score, 0
            if m.game ~= "practice" then
                m.round = m.round + 1
                local limit = D.MAX_ROUNDS[m.game]
                if limit and m.round > limit then endMatch(m, KG.M("IGUI_KnoxGamble_Darts_OutOfRounds")) end
            end
            if m.phase == "playing" then arm(m, t + D.MIN_GAP_MS + D.COLLECT_MS) end
        else
            nextTurn(m, t + D.FLIGHT_MS + D.COLLECT_MS)
        end
    else
        arm(m, t + D.MIN_GAP_MS)
    end
    broadcast(m, nil)
end



function ACTIONS.pause(player, args, m, seat)
    seat.pausedSince = seat.pausedSince or now()
    DS.updatePause(m)
    broadcast(m, nil)
end

function ACTIONS.resume(player, args, m, seat)
    local wasPaused = seat.pausedSince ~= nil
    if wasPaused then seat.pauseUsed = (seat.pauseUsed or 0) + (now() - seat.pausedSince) end
    seat.pausedSince = nil
    DS.updatePause(m)
    -- a dart readied before the pause is readied again (a fresh circle)
    if wasPaused and not m.pausedBy and m.phase == "playing" and m.arm then arm(m, math.max(m.arm.at, now() + 500)) end
    broadcast(m, nil)
end

function ACTIONS.leave(player, args, m)
    drop(m, S.keyOf(player))
end

function DS.updatePause(m)
    local names = {}
    for _, seat in ipairs(m.seats) do
        if seat.user and (seat.pausedSince or seat.away) and m.phase == "playing" then table.insert(names, seat.name) end
    end
    m.pausedBy = #names > 0 and table.concat(names, ", ") or nil
end

---------------------------------------------------------------------------
-- Every few ticks: the board, who's here, pauses, idle turns
---------------------------------------------------------------------------

function DS.tickMatch(m, t, dt)
    if not boardHere(m) then return closeBoard(m, KG.M("IGUI_KnoxGamble_Darts_TheDartboardIsGone")) end
    for _, i in ipairs(humans(m)) do
        local seat = m.seats[i]
        local player = online(seat.user)
        if not player or player:isDead() then
            return drop(m, seat.user)
        end
        seat.away = not lineCheck(m, player)
        seat.nearBoard = D.canOpen(player:getX(), player:getY(), player:getZ(), m.x, m.y, m.z, m.facing)
    end
    if not matches[m.key] then return end
    if m.phase == "lobby" then
        -- someone who wandered off from the setup for long is let go
        for _, i in ipairs(humans(m)) do
            local seat = m.seats[i]
            if not seat.nearBoard then
                seat.awaySince = seat.awaySince or t
                if t - seat.awaySince > 30000 then return drop(m, seat.user, KG.M("IGUI_KnoxGamble_Darts_YouLeftTheDartboard")) end
            else
                seat.awaySince = nil
            end
        end
        return
    end
    if m.phase ~= "playing" then return end
    local wasPaused = m.pausedBy
    DS.updatePause(m)
    for _, i in ipairs(humans(m)) do
        local seat = m.seats[i]
        if seat.pausedSince or seat.away then
            seat.pauseUsed = (seat.pauseUsed or 0) + dt
            if seat.pauseUsed > D.PAUSE_BUDGET_MS then
                endMatch(m, KG.M("IGUI_KnoxGamble_Darts_WasAwayTooLong", seat.name))
                return broadcast(m, KG.M("IGUI_KnoxGamble_Darts_WasAwayTooLong2", seat.name))
            end
        end
    end
    if m.pausedBy then
        if m.arm then m.arm.at = m.arm.at + dt end           -- the dart waits
        if m.turnSince then m.turnSince = m.turnSince + dt end
        if not wasPaused then broadcast(m, nil) end
        return
    end
    if wasPaused then broadcast(m, nil) end
    if m.arm and m.turnSince and t - m.turnSince > D.TURN_TIMEOUT_MS then
        endMatch(m, KG.M("IGUI_KnoxGamble_Darts_NobodyThrew"))
        broadcast(m, KG.M("IGUI_KnoxGamble_Darts_NobodyThrewForToo"))
    end
end

local lastTick
function DS.tick()
    local t = now()
    local dt = lastTick and math.min(5000, t - lastTick) or 0
    if lastTick and dt < 250 then return end
    lastTick = t
    for _, m in pairs(matches) do
        local ok, err = pcall(DS.tickMatch, m, t, dt)
        if not ok then print("[KnoxGamble] Darts error: " .. tostring(err)) end
    end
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
        rt.wakeTask("kg_darts", 250, _whTickFn)
    end
end
function DS.handle(player, command, args)
    _whWakeTick()
    local name = string.sub(command, 4)
    args = args or {}
    local username = S.keyOf(player)
    if name == "open" then
        local other = S.inAnyGame(player)
        if other and other ~= "darts" then return S.reply(player, "dtClosed", { message = S.alreadyPlaying(other) }) end
        if not members[username] then S.refundLeftover(player) end
        return ACTIONS.open(player, args)
    end
    local m = DS.matchOf(username)
    if not m then return S.reply(player, "dtClosed", {}) end
    local action = ACTIONS[name]
    if not action then return end
    local seat, idx
    for i, s in ipairs(m.seats) do if s.user == username then seat, idx = s, i end end
    if not seat then members[username] = nil return S.reply(player, "dtClosed", {}) end
    return action(player, args, m, seat, idx)
end

_whTickFn = function()
    local ok, err = pcall(DS.tick)
    if not ok then print("[KnoxGamble] Darts error: " .. tostring(err)) end
    if not _whHasAny(matches) then lastTick = nil; return false end
end
