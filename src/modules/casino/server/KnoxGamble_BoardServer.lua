-- Knox Gamble: board games at a table (server side). Checkers now; chess later on the same match.
-- One match per Checker Board item (keyed by its item id). Plan: docs/plan-board-games.md.
--
-- The server holds the board and checks every move (from, path, move number, turn, deadline).
-- The computer player thinks in a coroutine, a few milliseconds per tick shared by all games.
--
-- Money: both stakes are added to ModData KnoxGamble.escrow when the game starts; a finished game
-- is marked settled first, then each escrow is cleared and the winner paid (each in its own pcall).
-- Under the decided rules a game is LOST by: resigning, leaving, walking away from the table past
-- the warning, running out of time (3 minutes a move against a player; a disconnected player's
-- clock keeps running), dying, or taking the board away yourself. It's REFUNDED (both stakes back)
-- only for things outside the players' control: the board taken by someone else, danger (the
-- server's own check) lasting past the budget, a draw, or a server restart. In single player the
-- live game is saved in ModData and resumes on load, so quitting doesn't get a stake back.

if isClient() then return end

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tables"
require "KnoxGamble/KG_Checkers"
require "KnoxGamble/KG_Chess"
require "KnoxGamble_Server"

local E = require "MewrenCasino/Accounts"
local Rooms = require "MewrenCasino/Rooms"
local KG = KnoxGamble
local S = KG.Server
local CK = KG.Checkers
local CH = KG.Chess
KG.BoardServer = KG.BoardServer or {}
local BS = KG.BoardServer

BS.BOARD_ITEM = "Base.CheckerBoard"
BS.PIECES = { checkers = { "Base.GamePieceRed", "Base.GamePieceBlack" }, chess = { "Base.ChessWhite", "Base.ChessBlack" } }
BS.REACH = 2.5                 -- how far from the board a player may be (tiles)
BS.MOVE_MS = 180000            -- a move against another player
BS.AWAY_GRACE_MS = 20000       -- walked away from the table: this long to come back
BS.OFFLINE_GRACE_MS = 180000   -- disconnected against the computer: this long to come back
BS.DANGER_BUDGET_MS = 180000   -- server-seen danger pauses the clock this long in a game, then it's off
BS.THINK_MIN_MS = 1200         -- the computer takes at least this long (plus up to THINK_MS_EXTRA)
BS.THINK_MS_EXTRA = 1500
BS.TICK_BUDGET_MS = 3          -- computer thinking per tick, all games together
BS.DANGER_RANGE = 12

local matches = Rooms.bucket("bg")   -- [key] = match
local members = Rooms.index("bg")   -- [username] = key

local function now() return getTimestampMs() end
local function random(n) return ZombRand(n) + 1 end

function BS.has(key) return members[key] ~= nil end
function BS.gameOf(key) return members[key] and matches[members[key]] and matches[members[key]].game or nil end
function BS.forget() Rooms.reset("bg") end
function BS.matchOf(username) return members[username] and matches[members[username]] end
function BS.matches() return matches end

local function online(username) return E.player(username) end

local function addEscrow(username, amount)
    local escrow = S.store().escrow
    escrow[username] = (escrow[username] or 0) + amount
end

local function takeEscrow(username, amount)
    local escrow = S.store().escrow
    escrow[username] = math.max(0, (escrow[username] or 0) - amount)
    if escrow[username] == 0 then escrow[username] = nil end
end

---------------------------------------------------------------------------
-- The board in the world
---------------------------------------------------------------------------

-- The Checker Board lying on this square: the world object and its item, or nil.
function BS.boardOn(square)
    return KG.virtualBoard(square)
end

local function itemId(item)
    local ok, id = pcall(function() return item:getID() end)
    return ok and id or nil
end

-- Does this container (bags included) hold the item with this id?
local function holds(player, id)
    local found = false
    local function search(container)
        local items = container:getItems()
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if itemId(item) == id then found = true return end
            if instanceof(item, "InventoryContainer") then search(item:getInventory()) end
            if found then return end
        end
    end
    pcall(search, player:getInventory())
    return found
end

local function countIn(container, fullType)
    local ok, n = pcall(function()
        if container.getCountTypeRecurse then return container:getCountTypeRecurse(fullType) end
        return container:getCountType(fullType)
    end)
    return ok and tonumber(n) or 0
end

-- The pieces a game needs: on the board's square, or on a player at the table.
function BS.hasPieces(game,square,players) return BS.PIECES[game]~=nil and BS.boardOn(square)~=nil end

local function near(m, player)
    if not player or player:isDead() or math.floor(player:getZ()) ~= m.z then return false end
    local square=getCell():getGridSquare(m.x,m.y,m.z)
    local table=KG.pokerTableAt(square)
    if table then local dx,dy=KG.pokerTableDistance(table,player:getX(),player:getY());return dx<=2 and dy<=2 end
    return math.abs(player:getX() - (m.x + 0.5)) <= BS.REACH and math.abs(player:getY() - (m.y + 0.5)) <= BS.REACH
end

-- Danger as the server sees it: hurt since the last look, or a zombie after the player nearby.
local lastHealth = {}
function BS.inDanger(player)
    local key = S.keyOf(player)
    local ok, health = pcall(function() return player:getBodyDamage():getOverallBodyHealth() end)
    local hurt = ok and lastHealth[key] and health < lastHealth[key] - 0.01
    if ok then lastHealth[key] = health end
    if hurt then return true end
    local found = false
    pcall(function()
        local zombies = getCell():getZombieList()
        local px, py = player:getX(), player:getY()
        for i = 0, zombies:size() - 1 do
            local z = zombies:get(i)
            if z and not z:getModData().MewrenNPC and not z:isDead() and math.abs(z:getX() - px) < BS.DANGER_RANGE and math.abs(z:getY() - py) < BS.DANGER_RANGE
                and z:getTarget() == player then
                found = true
                return
            end
        end
    end)
    return found
end

---------------------------------------------------------------------------
-- Saving a live game (single player resumes it on load)
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- The games: each adapter knows its rules; the match code (money, clocks, seats, saving) is shared.
-- A position always has .board (64 squares) and .turn (the side to move).
---------------------------------------------------------------------------

local function boardList(board)
    local out = {}
    for i = 1, 64 do out[i] = board[i] or "" end
    return out
end
local function boardFrom(list)
    local out = {}
    for i = 1, 64 do out[i] = (list and list[i] and list[i] ~= "") and list[i] or false end
    return out
end

local RULES = {}
RULES.checkers = {
    first = "b", second = "r", levels = CK.LEVELS,
    new = function() return { board = CK.newBoard(), turn = "b", quiet = 0 } end,
    copy = function(p) return { board = CK.copy(p.board), turn = p.turn, quiet = p.quiet } end,
    find = function(p, args) return CK.find(p.board, p.turn, args.from, args.path) end,
    refind = function(p, move) return CK.find(p.board, p.turn, move.from, move.path) end,
    anyMove = function(p) local l = CK.moves(p.board, p.turn) return l[random(#l)] end,
    choose = function(p, level, yield) return CK.choose(p.board, p.turn, level, random, yield) end,
    -- plays a legal move; returns nil, or { win = side, why } or { draw = why }
    play = function(p, move)
        local crowned
        p.board, crowned = CK.apply(p.board, move)
        p.quiet = (#move.caps > 0 or crowned) and 0 or p.quiet + 1
        p.turn = CK.other(p.turn)
        if #CK.moves(p.board, p.turn) == 0 then return { win = CK.other(p.turn), why = KG.M("IGUI_KnoxGamble_Checkers_NoMovesLeft") } end
        if p.quiet >= CK.DRAW_PLIES then return { draw = KG.M("IGUI_KnoxGamble_Checkers_40MovesEachWithout") } end
    end,
    lastView = function(move) return { from = move.from, path = { unpack(move.path) }, caps = { unpack(move.caps) } } end,
    evaluate = function(p, side) return CK.evaluate(p.board, side) end,
    extra = function(p, state)
        local n = CK.count(p.board)
        state.count = { b = n.b + n.B, r = n.r + n.R, B = n.B, R = n.R }
    end,
    save = function(p) return { board = boardList(p.board), turn = p.turn, quiet = p.quiet } end,
    load = function(d) return { board = boardFrom(d.board), turn = d.turn, quiet = d.quiet or 0 } end,
    firstMessage = "IGUI_KnoxGamble_Checkers_BlackMovesFirst",
}
local CHESS_DRAWS = { stalemate = "IGUI_KnoxGamble_Chess_Stalemate", repetition = "IGUI_KnoxGamble_Chess_Repetition",
    fifty = "IGUI_KnoxGamble_Chess_FiftyMoves", material = "IGUI_KnoxGamble_Chess_NotEnoughMaterial" }
RULES.chess = {
    first = "w", second = "b", levels = CH.LEVELS,
    new = function() return CH.newPosition() end,
    copy = function(p) return CH.copy(p) end,
    find = function(p, args) return CH.find(p, args.from, args.to, args.promo) end,
    refind = function(p, move) return CH.find(p, move.from, move.to, move.promo) end,
    anyMove = function(p) local l = CH.moves(p) return l[random(#l)] end,
    choose = function(p, level, yield) return CH.choose(p, level, random, yield) end,
    play = function(p, move)
        CH.play(p, move)
        local status = CH.status(p)
        if status == "checkmate" then return { win = CH.other(p.turn), why = KG.M("IGUI_KnoxGamble_Chess_Checkmate") } end
        if status then return { draw = KG.M(CHESS_DRAWS[status]) } end
    end,
    lastView = function(move) return { from = move.from, path = { move.to }, caps = {}, promo = move.promo } end,
    evaluate = function(p, side) local v = CH.evaluate(p) return p.turn == side and v or -v end,
    extra = function(p, state)
        local c = p.castle
        state.chess = { castle = { K = c.K, Q = c.Q, k = c.k, q = c.q }, ep = p.ep, half = p.half, check = CH.inCheck(p) or nil }
    end,
    save = function(p)
        local h = {}
        for i, k in ipairs(p.history or {}) do h[i] = k end
        local c = p.castle
        return { board = boardList(p.board), turn = p.turn, castle = { K = c.K, Q = c.Q, k = c.k, q = c.q }, ep = p.ep, half = p.half, history = h }
    end,
    load = function(d)
        local h = {}
        for i, k in ipairs(d.history or {}) do h[i] = k end
        local c = d.castle or {}
        return { board = boardFrom(d.board), turn = d.turn, castle = { K = c.K == true, Q = c.Q == true, k = c.k == true, q = c.q == true },
            ep = d.ep, half = d.half or 0, history = h }
    end,
    firstMessage = "IGUI_KnoxGamble_Chess_WhiteMovesFirst",
}
BS.RULES = RULES
local function rules(m) return RULES[m.game] or RULES.checkers end

local function saved() local data = S.store(); data.boardGames = data.boardGames or {}; return data.boardGames end

local function save(m)
    if m.phase ~= "playing" then saved()[m.key] = nil return end
    local seats = {}
    for i, seat in ipairs(m.seats) do
        seats[i] = { user = seat.user, name = seat.name, cpu = seat.cpu, side = seat.side, staked = seat.staked }
    end
    saved()[m.key] = { id = m.id, x = m.x, y = m.y, z = m.z, game = m.game, opponent = m.opponent, mode = m.mode,
        stake = m.stake, seats = seats, pos = rules(m).save(m.pos), moveNo = m.moveNo,
        timeLeft = m.deadline and math.max(0, m.deadline - now()) or nil }
end

---------------------------------------------------------------------------
-- What each player sees (fresh tables: single player gets them as they are)
---------------------------------------------------------------------------

local function seatIndexOf(m, username)
    for i, seat in ipairs(m.seats) do if seat.user == username then return i end end
    return nil
end

local function viewFor(m, username, message)
    local player = online(username)
    local seats = {}
    local me = seatIndexOf(m, username)
    for i, seat in ipairs(m.seats) do
        seats[i] = { name = seat.name, cpu = seat.cpu, side = seat.side, ready = seat.ready or nil,
            me = seat.user == username or nil, away = seat.awaySince and true or nil }
    end
    local board = m.pos and boardList(m.pos.board) or {}
    local state = {
        game = m.game, phase = m.phase, opponent = m.opponent, mode = m.mode, stake = m.stake,
        host = m.seats[1] and m.seats[1].user == username or nil, seats = seats, me = me,
        board = board, turn = m.turn, moveNo = m.moveNo,
        last = m.last and { from = m.last.from, path = { unpack(m.last.path) }, caps = { unpack(m.last.caps) }, promo = m.last.promo } or nil,
        timeLeft = m.deadline and math.max(0, m.deadline - now()) or nil, thinking = m.think and true or nil,
        drawOffer = m.drawOffer and m.seats[m.drawOffer] and m.seats[m.drawOffer].name or nil,
        drawOfferMine = m.drawOffer == me or nil,
        dangerPaused = m.dangerSince and true or nil,
        cash = player and S.cashOf(player) or 0, plaques = player and S.plaquesOf(player) or 0,
        result = m.result and { winner = m.result.winner, draw = m.result.draw, why = m.result.why, pot = m.result.pot,
            inPlaques = m.result.inPlaques and m.result.inPlaques[username] or nil } or nil,
        table = { x = m.x, y = m.y, z = m.z },
        message = message,
    }
    if m.pos and m.phase ~= "lobby" then rules(m).extra(m.pos, state) end
    return state
end

local function broadcast(m, message, messages)
    m.mcBroadcast=broadcast
    for _, seat in ipairs(m.seats) do
        local player = online(seat.user)
        if player then S.reply(player, "bgState", viewFor(m, seat.user, (messages and messages[seat.user]) or message)) end
    end
end

---------------------------------------------------------------------------
-- Ending a game
---------------------------------------------------------------------------

local function seatOfSide(m, side)
    for i, seat in ipairs(m.seats) do if seat.side == side then return i end end
end

-- A winner (seat index). Settled first, then escrows cleared, then the pot paid.
local function settle(m,winner,why)
    if m.settled then return end
    local pot=m.mode=="cash" and m.stake*2 or 0
    E.groupFinish(m,winner,"board",false)
    m.settled,m.phase,m.think,m.deadline=true,"over",nil,nil
    m.result={winner=winner,why=why,pot=pot,inPlaques={}}
    saved()[m.key]=nil
end

local function loser(m, seatIndex, why)
    local other = seatIndex == 1 and 2 or 1
    settle(m, other, why)
end

-- No winner: every stake comes back (in hand if they're here, else on their next open).
local function refundAll(m,why)
    if m.settled then return end
    E.groupFinish(m,nil,"board",true)
    m.settled,m.phase,m.think,m.deadline=true,"over",nil,nil
    m.result={draw=true,why=why,pot=0};saved()[m.key]=nil
end

---------------------------------------------------------------------------
-- Turns
---------------------------------------------------------------------------

local function sideToMove(m) return m.turn end

local function startTurn(m)
    m.drawOffer = nil
    local idx = seatOfSide(m, m.turn)
    local seat = m.seats[idx]
    m.turnSince = now()
    m.deadline = (m.opponent == "player" and seat.user) and (now() + BS.MOVE_MS) or nil
    if seat.cpu then
        m.thinkId = (m.thinkId or 0) + 1
        local R = rules(m)
        local snapshot, level, id = R.copy(m.pos), seat.cpu, m.thinkId
        m.think = { id = id, moveNo = m.moveNo, readyAt = now() + BS.THINK_MIN_MS + ZombRand(BS.THINK_MS_EXTRA) }
        if coroutine and coroutine.create then
            m.think.co = coroutine.create(function() return R.choose(snapshot, level, true) end)
        else
            -- no coroutines in this Lua: think in one go (each level's position limit keeps it short)
            m.think.move = R.choose(snapshot, level, false)
        end
    else
        m.think = nil
    end
    save(m)
end

-- Plays a (legal) move and moves the game on. Returns false if the game ended.
local function play(m, move)
    local R = rules(m)
    local ended = R.play(m.pos, move)
    m.last = R.lastView(move)
    m.moveNo = m.moveNo + 1
    m.turn = m.pos.turn
    if ended and ended.win then
        settle(m, seatOfSide(m, ended.win), ended.why)
        return false
    end
    if ended and ended.draw then
        refundAll(m, ended.draw)
        return false
    end
    startTurn(m)
    return true
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

local ACTIONS = {}

local function newSeat(user, name, side, cpu)
    return { user = user, name = name, side = side, cpu = cpu, staked = 0 }
end

function ACTIONS.open(player, args)
    local x, y, z = tonumber(args.x), tonumber(args.y), tonumber(args.z)
    local square = x and getCell():getGridSquare(x, y, z)
    square=KG.gameTableSquare(square) or square
    if square then x,y,z=square:getX(),square:getY(),square:getZ() end
    local _, item = BS.boardOn(square)
    if not item then return S.reply(player, "bgClosed", { message = KG.M("IGUI_KnoxGamble_Checkers_TheCheckerboardIsnT") }) end
    local username = S.keyOf(player)
    local name = (player.getDisplayName and player:getDisplayName()) or username
    local id = itemId(item)
    local key = "ck" .. tostring(id)
    local m = matches[key]
    if m and seatIndexOf(m, username) then                 -- back to your own game (after a reload, too)
        members[username] = key
        -- opened from the other game's option while setting up: switch to it
        if m.phase == "lobby" and RULES[args.game] and args.game ~= m.game and seatIndexOf(m, username) == 1 then
            m.game = args.game
            for k, s2 in ipairs(m.seats) do s2.side = k == 1 and RULES[m.game].first or RULES[m.game].second end
        end
        return broadcast(m, nil, { [username] = m.phase == "playing" and KG.M("IGUI_KnoxGamble_Checkers_BackAtTheTable") or nil })
    end
    if not near({ x = x, y = y, z = z }, player) then return S.reply(player, "bgClosed", { message = KG.M("IGUI_KnoxGamble_Checkers_SitAtTheTable") }) end
    if m then
        local humans = 0
        for _, seat in ipairs(m.seats) do if seat.user then humans = humans + 1 end end
        if m.phase ~= "lobby" or humans >= 2 then
            return S.reply(player, "bgClosed", { message = KG.M("IGUI_KnoxGamble_Checkers_SomeoneIsAlreadyPlaying") })
        end
        for i=#m.seats,2,-1 do if not m.seats[i].user then table.remove(m.seats,i) end end
        m.opponent,m.mode,m.stake="player",Rooms.modeFor("bg",false),math.max(10,KG.minBet)
        table.insert(m.seats, newSeat(username, name, rules(m).second))
        Rooms.invalidate(m)
        members[username] = key
        return broadcast(m, nil, { [username] = KG.M("IGUI_KnoxGamble_Checkers_YouJoinedTheGame") })
    end
    local game = RULES[args.game] and args.game or "checkers"
    m = { key = key, id = id, x = x, y = y, z = z, game = game, phase = "lobby", opponent = "medium", mode = Rooms.modeFor("bg",true),
        stake = 0, seats = { newSeat(username, name, RULES[game].first) }, moveNo = 0, turn = RULES[game].first }
    matches[key], members[username] = m, key
    broadcast(m, nil, { [username] = KG.M("IGUI_KnoxGamble_Checkers_PickWhoToPlay") })
end

function ACTIONS.setup(player, args, m, seat, idx)
    local function refuse(text) S.reply(player, "bgState", viewFor(m, S.keyOf(player), text)) end
    if m.phase == "over" then m.phase, m.result, m.settled = "lobby", nil, nil end
    if m.phase ~= "lobby" then return refuse(KG.M("IGUI_KnoxGamble_Checkers_FinishThisGameFirst")) end
    if idx ~= 1 then return refuse(KG.M("IGUI_KnoxGamble_Checkers_ThePlayerWhoOpened")) end
    if RULES[args.game] and args.game ~= m.game then
        m.game = args.game
        for k, s2 in ipairs(m.seats) do s2.side = k == 1 and RULES[m.game].first or RULES[m.game].second end
    end
    local levels = rules(m).levels
    local opponent = (args.opponent == "player" or levels[args.opponent]) and args.opponent or m.opponent
    local mode = Rooms.modeFor("bg",opponent~="player")
    local stake = 0
    if mode=="cash" then
        stake = math.max(KG.minBet, math.min(math.floor(tonumber(args.stake) or 10), KG.maxBet))
    end
    if opponent ~= "player" then
        for i = #m.seats, 2, -1 do
            local other = m.seats[i]
            if other.user then
                members[other.user] = nil
                local p = online(other.user)
                if p then S.reply(p, "bgClosed", { message = KG.M("IGUI_KnoxGamble_Checkers_TheGameChangedTo") }) end
            end
            table.remove(m.seats, i)
        end
    end
    m.opponent, m.mode, m.stake = opponent, mode, stake
    Rooms.invalidate(m)
    broadcast(m, nil)
end

function ACTIONS.start(player, args, m, seat, idx)
    local username = S.keyOf(player)
    local function refuse(text) S.reply(player, "bgState", viewFor(m, username, text)) end
    if m.phase == "over" then m.phase, m.result, m.settled = "lobby", nil, nil end
    if m.phase ~= "lobby" then return refuse(KG.M("IGUI_KnoxGamble_Checkers_TheGameHasAlready")) end
    if not near(m, player) then return refuse(KG.M("IGUI_KnoxGamble_Checkers_SitAtTheTable")) end
    if idx > 1 and tonumber(args.stake) ~= m.stake then return refuse(KG.M("IGUI_KnoxGamble_Checkers_TheStakeChangedCheck")) end
    if m.mode=="cash" and S.cashOf(player) < m.stake then return refuse(KG.M("IGUI_KnoxGamble_Darts_YouDonHaveOn", KG.money(m.stake))) end
    Rooms.ready(m,seat,true)
    local humans = {}
    for _, s in ipairs(m.seats) do if s.user then table.insert(humans, s) end end
    if m.opponent == "player" then
        if #humans < 2 then return broadcast(m, nil, { [username] = KG.M("IGUI_KnoxGamble_Checkers_WaitingForAnotherPlayer") }) end
        if not Rooms.allReady(m,2) then return broadcast(m,KnoxGamble.M("IGUI_WinterHome0844_57dc6679a751")) end
    end
    -- the pieces and the board must be here
    local square = getCell():getGridSquare(m.x, m.y, m.z)
    local players = {}
    for _, s in ipairs(humans) do local p = online(s.user) if p then table.insert(players, p) end end

    local R = rules(m)
    if not Rooms.startGroup(m,"board",function()
    if R.levels[m.opponent] then
        for i = #m.seats, 2, -1 do table.remove(m.seats, i) end
        table.insert(m.seats, newSeat(nil, KG.M("IGUI_KnoxGamble_Checkers_Computer", R.levels[m.opponent].name), R.second, m.opponent))
    end
    m.seats[1].side = R.first
    m.pos = R.new()
    m.turn, m.moveNo, m.last, m.result, m.settled = m.pos.turn, 0, nil, nil, nil
    m.dangerUsed, m.dangerSince = 0, nil
    for _, s in ipairs(m.seats) do s.awaySince = nil end
    m.mcSettled=nil
    m.phase = "playing"
    startTurn(m)
    end) then
        return broadcast(m,KnoxGamble.M("IGUI_WinterHome0844_edbc3c171780"))
    end
    broadcast(m, KG.M(R.firstMessage))
end

function ACTIONS.move(player, args, m, seat, idx)
    local username = S.keyOf(player)
    local function refuse(text) S.reply(player, "bgState", viewFor(m, username, text)) end
    if m.phase ~= "playing" then return refuse(nil) end
    if seat.side ~= m.turn then return refuse(KG.M("IGUI_KnoxGamble_Checkers_ItNotYourTurn")) end
    if tonumber(args.moveNo) ~= m.moveNo then return refuse(nil) end
    if m.deadline and now() > m.deadline and not m.dangerSince then
        loser(m, idx, KG.M("IGUI_KnoxGamble_Checkers_RanOutOfTime", seat.name))
        return broadcast(m, nil)
    end
    if not near(m, player) then return refuse(KG.M("IGUI_KnoxGamble_Checkers_SitBackDownAt")) end
    local move = rules(m).find(m.pos, args)
    if not move then return refuse(KG.M("IGUI_KnoxGamble_Checkers_ThatMoveIsnT")) end
    play(m, move)
    broadcast(m, nil)
end

function ACTIONS.resign(player, args, m, seat, idx)
    if m.phase ~= "playing" then return end
    loser(m, idx, KG.M("IGUI_KnoxGamble_Checkers_Resigned", seat.name))
    broadcast(m, nil)
end

function ACTIONS.draw(player, args, m, seat, idx)
    if m.phase ~= "playing" then return end
    local other = idx == 1 and 2 or 1
    if m.seats[other].cpu then
        -- the computer takes a draw only when it's losing
        local v = rules(m).evaluate(m.pos, m.seats[other].side)
        if v < -150 then
            refundAll(m, KG.M("IGUI_KnoxGamble_Checkers_AgreedDraw"))
            return broadcast(m, nil)
        end
        return S.reply(player, "bgState", viewFor(m, S.keyOf(player), KG.M("IGUI_KnoxGamble_Checkers_TheComputerPlaysOn")))
    end
    if m.drawOffer == other then
        refundAll(m, KG.M("IGUI_KnoxGamble_Checkers_AgreedDraw"))
        return broadcast(m, nil)
    end
    m.drawOffer = idx
    broadcast(m, KG.M("IGUI_KnoxGamble_Checkers_OffersDraw", seat.name))
end



function ACTIONS.leave(player, args, m, seat, idx)
    local username = S.keyOf(player)
    if m.phase == "playing" then loser(m, idx, KG.M("IGUI_KnoxGamble_Checkers_LeftTheTable", seat.name)) end
    broadcast(m, nil)
    table.remove(m.seats, idx)
    members[username] = nil
    S.reply(player, "bgClosed", {})
    local anyone = false
    for _, s in ipairs(m.seats) do if s.user then anyone = true end end
    if not anyone then matches[m.key] = nil return end
    -- the one still here goes back to the setup, as the host
    m.phase, m.result, m.settled, m.pos = "lobby", nil, nil, nil
    for i = #m.seats, 1, -1 do if m.seats[i].cpu then table.remove(m.seats, i) end end
    m.seats[1].side = rules(m).first
    m.opponent = "player"
    broadcast(m, nil)
end

-- (pause/resume from the window only freeze the window; the server decides danger itself)
function ACTIONS.pause() end
function ACTIONS.resume() end

---------------------------------------------------------------------------
-- Every tick: the computer thinks; every half second: presence, danger, clocks, the board
---------------------------------------------------------------------------

local function checkBoard(m)
    local square = getCell():getGridSquare(m.x, m.y, m.z)
    if not square then return true end                   -- (not loaded right now: nothing to check)
    local _, item = BS.boardOn(square)
    if item and itemId(item) == m.id then return true end
    if m.phase ~= "playing" then return false end
    -- gone: if a player in this game has it, or it's a game against the computer, that player loses
    local humans = {}
    for i, seat in ipairs(m.seats) do
        if seat.user then
            table.insert(humans, i)
            local p = online(seat.user)
            if p and holds(p, m.id) then
                loser(m, i, KG.M("IGUI_KnoxGamble_Checkers_TookTheBoard", seat.name))
                return false
            end
        end
    end
    if #humans == 1 then
        loser(m, humans[1], KG.M("IGUI_KnoxGamble_Checkers_MovedTheBoard", m.seats[humans[1]].name))
    else
        refundAll(m, KG.M("IGUI_KnoxGamble_Checkers_TheBoardWasTaken"))
    end
    return false
end

function BS.tickMatch(m, t, dt)
    if not checkBoard(m) then
        broadcast(m, m.phase == "over" and nil or KG.M("IGUI_KnoxGamble_Checkers_TheCheckerboardIsGone"))
        if m.phase ~= "playing" then
            for _, seat in ipairs(m.seats) do
                if seat.user then
                    members[seat.user] = nil
                    local p = online(seat.user)
                    if p then S.reply(p, "bgClosed", { message = KG.M("IGUI_KnoxGamble_Checkers_TheCheckerboardIsGone") }) end
                end
            end
            matches[m.key] = nil
        end
        return
    end
    if m.phase ~= "playing" then
        -- someone who left the setup: let them go after a while
        for i = #m.seats, 1, -1 do
            local seat = m.seats[i]
            if seat.user then
                local p = online(seat.user)
                if not p or p:isDead() or not near(m, p) then
                    seat.awaySince = seat.awaySince or t
                    if t - seat.awaySince > 60000 then
                        members[seat.user] = nil
                        table.remove(m.seats, i)
                        if p then S.reply(p, "bgClosed", { message = KG.M("IGUI_KnoxGamble_Checkers_YouLeftTheCheckerboard") }) end
                    end
                else
                    seat.awaySince = nil
                end
            end
        end
        local anyone = false
        for _, s in ipairs(m.seats) do if s.user then anyone = true end end
        if not anyone then matches[m.key] = nil end
        return
    end
    -- danger the server sees pauses the clock (with a budget); being dead, gone or away doesn't
    local danger = false
    for i, seat in ipairs(m.seats) do
        if seat.user then
            local p = online(seat.user)
            if p and p:isDead() then
                loser(m, i, KG.M("IGUI_KnoxGamble_Checkers_Died", seat.name))
                return broadcast(m, nil)
            end
            if p and BS.inDanger(p) then danger = true end
        end
    end
    if danger then
        if not m.dangerSince then
            m.dangerSince = t
            broadcast(m, KG.M("IGUI_KnoxGamble_Checkers_DangerTheGameAnd"))
        end
        m.dangerUsed = (m.dangerUsed or 0) + dt
        if m.deadline then m.deadline = m.deadline + dt end
        if m.dangerUsed > BS.DANGER_BUDGET_MS then
            refundAll(m, KG.M("IGUI_KnoxGamble_Checkers_DangerKeptInterrupting"))
            return broadcast(m, KG.M("IGUI_KnoxGamble_Checkers_DangerKeptInterruptingThe"))
        end
        return
    elseif m.dangerSince then
        m.dangerSince = nil
        broadcast(m, nil)
    end
    for i, seat in ipairs(m.seats) do
        if seat.user then
            local p = online(seat.user)
            local away = not p or not near(m, p)
            if away then
                local was = seat.awaySince
                seat.awaySince = seat.awaySince or t
                local grace = p and BS.AWAY_GRACE_MS or (m.opponent == "player" and nil or BS.OFFLINE_GRACE_MS)
                if grace and t - seat.awaySince > grace then
                    loser(m, i, p and KG.M("IGUI_KnoxGamble_Checkers_WalkedAwayFromThe", seat.name)
                        or KG.M("IGUI_KnoxGamble_Checkers_DidnTComeBack", seat.name))
                    return broadcast(m, nil)
                end
                if not was and p then
                    S.reply(p, "bgState", viewFor(m, seat.user, KG.M("IGUI_KnoxGamble_Checkers_ComeBackToThe", math.floor(BS.AWAY_GRACE_MS / 1000))))
                end
            elseif seat.awaySince then
                seat.awaySince = nil
                broadcast(m, nil)
            end
        end
    end
    -- the clock (a disconnected player's keeps running)
    if m.deadline and t > m.deadline then
        local idx = seatOfSide(m, m.turn)
        loser(m, idx, KG.M("IGUI_KnoxGamble_Checkers_RanOutOfTime", m.seats[idx].name))
        return broadcast(m, nil)
    end
end

local function think(budgetEnd)
    for _, m in pairs(matches) do
        local job = m.think
        if job and m.phase == "playing" then
            while job.co and coroutine.status(job.co) ~= "dead" and getTimestampMs() < budgetEnd do
                local t0 = getTimestampMs()
                local ok, move, nodes = coroutine.resume(job.co)
                job.busyMs = (job.busyMs or 0) + (getTimestampMs() - t0)
                if not ok then
                    print("[KnoxGamble] Checkers computer error: " .. tostring(move))
                    job.co, job.failed = nil, true
                elseif coroutine.status(job.co) == "dead" then
                    job.move = move
                    -- how fast the game's Lua searches (for tuning each level's position limit)
                    if isDebugEnabled and isDebugEnabled() then
                        print(string.format("[KnoxGamble] %s computer: %d positions in %d ms of work", m.game, nodes or 0, job.busyMs))
                    end
                end
            end
            -- done thinking, and it's had time to look like it: play it (if the game hasn't moved on)
            if (job.move or job.failed) and getTimestampMs() >= job.readyAt and m.think == job and m.moveNo == job.moveNo then
                local R = rules(m)
                local move = job.move and R.refind(m.pos, job.move)
                if not move then move = R.anyMove(m.pos) end
                m.think = nil
                if move then play(m, move) end
                broadcast(m, nil)
            end
            if getTimestampMs() >= budgetEnd then return end
        end
    end
end

local lastTick
function BS.tick()
    local t = now()
    think(t + BS.TICK_BUDGET_MS)
    local dt = lastTick and math.min(5000, t - lastTick) or 0
    if lastTick and dt < 500 then return end
    lastTick = t
    for _, m in pairs(matches) do
        local ok, err = pcall(BS.tickMatch, m, t, dt)
        if not ok then print("[KnoxGamble] Board game error: " .. tostring(err)) end
    end
end

---------------------------------------------------------------------------
-- Loading: single player resumes saved games; a multiplayer server refunds them
---------------------------------------------------------------------------

function BS.restore()
    local games = saved()
    for key, g in pairs(games) do
        if isServer() then
            -- a server restart: the escrow still holds each stake, and S.refundLeftover returns it on
            -- the player's next open (they're no longer in a game)
            games[key] = nil
        elseif not matches[key] then
            local R = RULES[g.game] or RULES.checkers
            -- (a game saved before chess came in kept its board and turn at the top level)
            local pos = R.load(g.pos or { board = g.board, turn = g.turn, quiet = g.quiet })
            local m = { key = key, id = g.id, x = g.x, y = g.y, z = g.z, game = g.game or "checkers", phase = "playing",
                opponent = g.opponent, mode = g.mode, stake = g.stake, seats = {}, pos = pos, turn = pos.turn,
                moveNo = g.moveNo, dangerUsed = 0 }
            for i, s in ipairs(g.seats) do
                m.seats[i] = { user = s.user, name = s.name, cpu = s.cpu, side = s.side, staked = s.staked }
                if s.user then members[s.user] = key end
            end
            matches[key] = m
            startTurn(m)
            if g.timeLeft and m.deadline then m.deadline = now() + g.timeLeft end
        end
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
        rt.wakeTask("kg_board", 0, _whTickFn)
    end
end
function BS.handle(player, command, args)
    _whWakeTick()
    local name = string.sub(command, 4)
    args = args or {}
    local username = S.keyOf(player)
    if name == "open" then
        local other = S.inAnyGame(player)
        if other and other ~= "checkers" and other ~= "chess" then return S.reply(player, "bgClosed", { message = S.alreadyPlaying(other) }) end
        if not members[username] then S.refundLeftover(player) end
        return ACTIONS.open(player, args)
    end
    local m = BS.matchOf(username)
    if not m then return S.reply(player, "bgClosed", {}) end
    local action = ACTIONS[name]
    if not action then return end
    local idx = seatIndexOf(m, username)
    if not idx then members[username] = nil return S.reply(player, "bgClosed", {}) end
    return action(player, args, m, m.seats[idx], idx)
end

_whTickFn = function()
    local ok, err = pcall(BS.tick)
    if not ok then print("[KnoxGamble] Board game error: " .. tostring(err)) end
    if not _whHasAny(matches) then lastTick = nil; return false end
end
if Events.OnInitGlobalModData then
    Events.OnInitGlobalModData.Add(function()
        local ok, err = pcall(BS.restore)
        if not ok then print("[KnoxGamble] Board game restore error: " .. tostring(err)) end
        if _whHasAny(matches) then _whWakeTick() end
    end)
end
