-- Knox Gamble: roulette against the house (server side), shared per table.
--
-- Everyone at a table bets on the same spin (up to R.MAX_PLAYERS). Each player lays chips in
-- their own window, then confirms them with Place bets: the cash (or fun chips) is taken and
-- held, and everyone at the table sees the confirmed chips. The spin starts as soon as every
-- player has confirmed bets or sat out; otherwise R.BET_SECONDS after the first confirmed bet.
-- The number is decided and everyone is paid in the same moment; the wheel animation that
-- follows is only for show. Playing alone: Place bets spins at once.
--
-- Money: confirmed cash is added to ModData KnoxGamble.escrow[username] as it's taken, so a
-- crash or disconnect returns it on the next open (S.refundLeftover). Settling a round marks it
-- settled first, then for each player clears their escrow and pays (a failure can lose one
-- payout but never pay twice). See docs/plan-shared-roulette.md.

if isClient() then return end

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Roulette"
require "KnoxGamble_Server"

local E = require "MewrenCasino/Accounts"
local Rooms = require "MewrenCasino/Rooms"
local KG = KnoxGamble
local S = KG.Server
local R = KG.Roulette
KG.RouletteServer = KG.RouletteServer or {}
local RS = KG.RouletteServer

RS.SPRITE = R.SPRITE
RS.REACH = 2.6                       -- how far from the table (nearer half) you can play
RS.HISTORY = 15

local tables = Rooms.bucket("rl")    -- [anchor key] = table
local members = Rooms.index("rl")   -- [username] = anchor key

local function now() return getTimestampMs() end

-- Is the player at a roulette table (with or without bets)? Used by S.inAnyGame, so
-- a returning player's held bet isn't refunded while it's still in a round.
function RS.has(key) return members[key] ~= nil end
function RS.forget() Rooms.reset("rl") end
function RS.tableOf(key) return members[key] and tables[members[key]] end

-- The roulette table on this square: its tile index, or nil.
function RS.tileOn(square)
    if not square then return nil end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local sprite = objects:get(i):getSprite()
        local index = R.tileIndex(sprite and sprite:getName())
        if index then return index end
    end
    return nil
end
function RS.isTable(square) return RS.tileOn(square) ~= nil end

local function online(username) return E.player(username) end

local function inReach(tbl, player)
    if not player or player:isDead() or math.floor(player:getZ()) ~= tbl.z then return false end
    return R.distance(player:getX(), player:getY(), tbl.x, tbl.y, tbl.x2, tbl.y2) <= RS.REACH
end

---------------------------------------------------------------------------
-- Money held for confirmed bets
---------------------------------------------------------------------------

local function addEscrow(username, amount)
    local escrow = S.store().escrow
    escrow[username] = (escrow[username] or 0) + amount
end

-- Gives a player's confirmed bets back (cash in hand if they're here, else it stays held
-- for their next open).
local function refundBets(tbl, username, p)
    if p.staked <= 0 then return end
    local account=E.byName(username)
    if account then E.refund(account,"roulette:main") end
    local escrow=S.store().escrow
    escrow[username]=nil
    local player=online(username)
    if player and account and E.id(player)==account.sid then E.push(player) end
    p.bets, p.staked, p.ready = {}, 0, false
end

---------------------------------------------------------------------------
-- What each player sees (a fresh copy for each: in single player the client gets these
-- tables as they are)
---------------------------------------------------------------------------

local function copyBets(bets)
    local out = {}
    for i, bet in ipairs(bets or {}) do out[i] = { kind = bet.kind, n = bet.n, amount = bet.amount } end
    return out
end

---------------------------------------------------------------------------
-- Shared table participants: real players only. Each is settled with house.
---------------------------------------------------------------------------

local function waitingFor(tbl)
    local names = {}
    for _, username in ipairs(tbl.order) do
        local p = tbl.players[username]
        if not p.ready and not p.sitout then table.insert(names, p.name) end
    end
    return names
end

local function viewFor(tbl, username, message, withResult)
    local p = tbl.players[username]
    local player = online(username)
    local players = {}
    for _, name in ipairs(tbl.order) do
        local q = tbl.players[name]
        table.insert(players, { name = q.name, colour = q.colour, staked = q.staked, ready = q.ready, sitout = q.sitout,
            mode = q.mode, me = name == username or nil, bets = copyBets(q.bets) })
    end
    local state = {
        mode = p.mode, chips = p.chips, staked = p.staked, ready = p.ready, sitout = p.sitout,
        cash = player and S.cashOf(player) or 0, plaques = player and S.plaquesOf(player) or 0,
        history = { unpack(tbl.history) }, phase = tbl.phase, round = tbl.round,
        timeLeft = tbl.deadline and math.max(0, math.ceil((tbl.deadline - now()) / 1000)) or nil,
        waiting = waitingFor(tbl), players = players, paused = tbl.pausedBy, message = message,
        table = { x = tbl.x, y = tbl.y, x2 = tbl.x2, y2 = tbl.y2, z = tbl.z },
    }
    local r = withResult and tbl.lastResult
    if r then
        local result = { number = r.number, colour = r.colour, round = r.round, players = {} }
        for _, entry in ipairs(r.players) do
            local e = { name = entry.name, colour = entry.colour, staked = entry.staked, returned = entry.returned,
                net = entry.net, bets = copyBets(entry.bets), me = entry.username and entry.username == username or nil }
            table.insert(result.players, e)
            if entry.username == username then
                result.staked, result.returned, result.net, result.inPlaques, result.mine = entry.staked, entry.returned, entry.net, entry.inPlaques, true
            end
        end
        state.result = result
    end
    return state
end

-- Tells everyone at the table. `messages` = { [username] = text } for one player only.
local function broadcast(tbl, message, withResult, messages)
    tbl.mcBroadcast=function(m) broadcast(m) end
    for _, username in ipairs(tbl.order) do
        local player = online(username)
        if player then
            S.reply(player, "rlState", viewFor(tbl, username, (messages and messages[username]) or message, withResult))
        end
    end
end

---------------------------------------------------------------------------
-- The round
---------------------------------------------------------------------------

local function anyStaked(tbl)
    for _, p in pairs(tbl.players) do if p.staked > 0 then return true end end
    return false
end

local function everyoneDecided(tbl)
    return Rooms.allDecided(tbl,function(p)return p.ready or p.sitout end)
end

-- Decides the number and pays everyone, once.
local function spin(tbl)
    if tbl.phase ~= "betting" then return end
    Rooms.begin(tbl,true)
    local n = R.WHEEL[S.random(#R.WHEEL)]
    -- Settled before anything is paid: a failure below can't make it spin or pay again.
    tbl.phase, tbl.round = "results", tbl.round + 1
    tbl.resultsUntil, tbl.deadline = now() + R.RESULTS_MS, nil
    table.insert(tbl.history, 1, n)
    if #tbl.history > RS.HISTORY then table.remove(tbl.history) end
    local result = { number = n, colour = R.colour(n), round = tbl.round, players = {} }
    tbl.lastResult = result
    for _, username in ipairs(tbl.order) do
        local p = tbl.players[username]
        if p.staked > 0 then
            local bets, staked, mode = p.bets, p.staked, p.mode
            p.bets, p.staked, p.ready = {}, 0, false
            local returned = R.settle(bets, n)
            local entry = { username = username, name = p.name, colour = p.colour, staked = staked, returned = returned,
                net = returned - staked, bets = bets }
            table.insert(result.players, entry)
            local ok, err = pcall(function()
                do
local escrow = S.store().escrow
                    escrow[username] = math.max(0, (escrow[username] or 0) - staked)
                    if escrow[username] == 0 then escrow[username] = nil end
                    if returned > 0 then
                        local player = online(username)
                        if player and not player:isDead() then
                            entry.inPlaques = 0
                        else
                            addEscrow(username, returned)   -- gone since the bets were checked: paid on their next open
                        end
                    end
                    local player = online(username)        -- counts only for a player who's here
                    local account=E.byName(username)
                    if account then E.houseAccount(account,"roulette:main",returned) end
                    if player then E.push(player) end
end
            end)
            if not ok then print("[KnoxGamble] Roulette payout error for " .. username .. ": " .. tostring(err)) end
        end
        p.sitout = false
    end
    broadcast(tbl, nil, true)
end

local function closeTable(tbl, why)
    for _, username in ipairs(tbl.order) do
        local p = tbl.players[username]
        refundBets(tbl, username, p)
        members[username] = nil
        local player = online(username)
        if player then S.reply(player, "rlClosed", { message = why }) end
    end
    tables[tbl.key] = nil
end

-- Takes a player off the table. Their bets come back (in hand if they're here; held for
-- their next open if they disconnected or died).
local function drop(tbl, username, why)
    local p = tbl.players[username]
    if not p then return end
    if tbl.phase == "betting" then
        local player = online(username)
        if player and not player:isDead() then
            refundBets(tbl, username, p)
        end
        if not player or player:isDead() then
            local account=E.byName(username);if account then E.refund(account,"roulette:main") end
            S.store().escrow[username]=nil
        end
    end
    tbl.players[username] = nil
    members[username] = nil
    for i, name in ipairs(tbl.order) do if name == username then table.remove(tbl.order, i) break end end
    local player = online(username)
    if player then S.reply(player, "rlClosed", { message = why }) end
    if #tbl.order == 0 then
        tables[tbl.key] = nil
    else
        if not anyStaked(tbl) then tbl.deadline = nil end
        broadcast(tbl, nil)
        if tbl.phase == "betting" and anyStaked(tbl) and everyoneDecided(tbl) and not tbl.pausedBy then spin(tbl) end
    end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

local ACTIONS = {}

function ACTIONS.open(player, args)
    local x, y, z = tonumber(args.x), tonumber(args.y), tonumber(args.z)
    local square = x and getCell():getGridSquare(x, y, z)
    local index = RS.tileOn(square)
    if not index then return S.reply(player, "rlClosed", { message = KG.M("IGUI_KnoxGamble_Roulette_TheRouletteTableIsn") }) end
    local ax, ay, bx, by = R.halves(x, y, index)
    local key = ax .. "," .. ay .. "," .. z
    local username = S.keyOf(player)
    local tbl = tables[key]
    if members[username] and members[username] ~= key then
        local old = tables[members[username]]
        if old then drop(old, username) else members[username] = nil end
    end
    if not tbl then
        tbl = { key = key, x = ax, y = ay, x2 = bx, y2 = by, z = z, phase = "betting", round = 0, history = {}, players = {}, order = {} }
    end
    if not inReach(tbl, player) then return S.reply(player, "rlClosed", { message = KG.M("IGUI_KnoxGamble_Roulette_StandAtTheRoulette") }) end
    if not tbl.players[username] then
        if #tbl.order >= R.MAX_PLAYERS then
            return S.reply(player, "rlClosed", { message = KG.M("IGUI_KnoxGamble_Roulette_TheTableIsFull", R.MAX_PLAYERS) })
        end
        local used = {}
        for _, p in pairs(tbl.players) do used[p.colour] = true end
        local colour = 1
        while used[colour] do colour = colour + 1 end
        tbl.players[username] = { name = (player.getDisplayName and player:getDisplayName()) or username, colour = colour, mode = "cash", chips = KG.funStack,
            bets = {}, staked = 0, ready = false, sitout = false, pauseUsed = 0 }
        table.insert(tbl.order, username)
    end
    tables[key], members[username] = tbl, key
    broadcast(tbl, nil, false, { [username] = #tbl.order > 1 and KG.M("IGUI_KnoxGamble_Roulette_JoinedTheTablePlace") or KG.M("IGUI_KnoxGamble_Roulette_PlaceYourBets") })
end




-- Confirms (or adds to) the player's bets.
function ACTIONS.bet(player, args, tbl, p)
    local username = S.keyOf(player)
    local function refuse(text) S.reply(player, "rlState", viewFor(tbl, username, text)) end
    if tbl.phase ~= "betting" then return refuse(KG.M("IGUI_KnoxGamble_Roulette_WaitForTheNext")) end
    if not inReach(tbl, player) then return refuse(KG.M("IGUI_KnoxGamble_Roulette_StandAtTheRoulette")) end
    local bets, total = {}, 0
    for _, raw in ipairs(type(args.bets) == "table" and args.bets or {}) do
        local bet = R.clean(raw)
        if bet then
            table.insert(bets, bet)
            total = total + bet.amount
        end
    end
    if #bets == 0 then return refuse(KG.M("IGUI_KnoxGamble_Roulette_PutSomeChipsOn")) end
    if #p.bets + #bets > R.MAX_BETS then return refuse(KG.M("IGUI_KnoxGamble_Roulette_ThatSTooMany")) end
    if p.staked + total > KG.maxBet then return refuse(KG.M("IGUI_KnoxGamble_Roulette_TheTableLimitIs", KG.money(KG.maxBet))) end
    do
if not E.hold(player,total,"roulette") then return refuse(S.noCash(KG.M("IGUI_KnoxGamble_Roulette_YouDonTHave2"))) end
        addEscrow(username, total)
end
    for _, bet in ipairs(bets) do table.insert(p.bets, bet) end
    p.staked, p.ready, p.sitout = p.staked + total, true, false
    if not tbl.deadline then tbl.deadline = now() + R.BET_SECONDS * 1000 end
    if everyoneDecided(tbl) and not tbl.pausedBy then return spin(tbl) end
    broadcast(tbl, nil)
end
ACTIONS.spin = ACTIONS.bet   -- (older clients)

function ACTIONS.takeback(player, args, tbl, p)
    if tbl.phase ~= "betting" then return S.reply(player, "rlState", viewFor(tbl, S.keyOf(player), KG.M("IGUI_KnoxGamble_Roulette_TooLateTheWheel"))) end
    refundBets(tbl, S.keyOf(player), p)
    if not anyStaked(tbl) then tbl.deadline = nil end
    broadcast(tbl, nil, false, { [S.keyOf(player)] = KG.M("IGUI_KnoxGamble_Roulette_YourBetsAreBack") })
end

function ACTIONS.sitout(player, args, tbl, p)
    if tbl.phase ~= "betting" or p.staked > 0 then return end
    p.sitout = not p.sitout
    broadcast(tbl, nil)
    if p.sitout and anyStaked(tbl) and everyoneDecided(tbl) and not tbl.pausedBy then spin(tbl) end
end



function ACTIONS.pause(player, args, tbl, p)
    p.pausedSince = p.pausedSince or now()
    RS.updatePause(tbl)
    broadcast(tbl, nil)
end

function ACTIONS.resume(player, args, tbl, p)
    if p.pausedSince then p.pauseUsed = p.pauseUsed + (now() - p.pausedSince) end
    p.pausedSince = nil
    RS.updatePause(tbl)
    broadcast(tbl, nil)
end

function ACTIONS.leave(player, args, tbl)
    drop(tbl, S.keyOf(player))
end

-- The timer stops while anyone with bets down is paused (danger, or stepped away).
function RS.updatePause(tbl)
    local names = {}
    for _, username in ipairs(tbl.order) do
        local p = tbl.players[username]
        if (p.pausedSince or p.away) and p.staked > 0 then table.insert(names, p.name) end
    end
    tbl.pausedBy = #names > 0 and table.concat(names, ", ") or nil
end

---------------------------------------------------------------------------
-- Every few ticks: presence, pauses, the timer, the next round
---------------------------------------------------------------------------

function RS.tickTable(tbl, t, dt)
    -- The table itself is gone (picked up or destroyed): everyone gets their bets back.
    local square = getCell():getGridSquare(tbl.x, tbl.y, tbl.z)
    if square and not RS.isTable(square) then return closeTable(tbl, KG.M("IGUI_KnoxGamble_Roulette_TheRouletteTableIs")) end
    -- Who's still here.
    for i = #tbl.order, 1, -1 do
        local username = tbl.order[i]
        local p = tbl.players[username]
        local player = online(username)
        if not player or player:isDead() then
            drop(tbl, username)
        elseif p then
            p.away = not inReach(tbl, player)
        end
    end
    if not tables[tbl.key] then return end
    -- Pauses use up a budget per round; past it, that player is refunded and dropped.
    for _, username in ipairs({ unpack(tbl.order) }) do
        local p = tbl.players[username]
        if p and (p.pausedSince or p.away) and p.staked > 0 and tbl.phase == "betting" then
            p.pauseUsed = p.pauseUsed + dt
            if p.pauseUsed > R.PAUSE_BUDGET_MS then
                drop(tbl, username, KG.M("IGUI_KnoxGamble_Roulette_YouWereAwayFrom"))
            end
        end
    end
    if not tables[tbl.key] then return end
    local wasPaused = tbl.pausedBy
    RS.updatePause(tbl)
    if tbl.phase == "results" then
        if t >= tbl.resultsUntil then
            tbl.phase, tbl.resultsUntil = "betting", nil
            for _, p in pairs(tbl.players) do p.pauseUsed=0;p.ready=false;p.sitout=false end
            broadcast(tbl, KG.M("IGUI_KnoxGamble_Roulette_PlaceYourBets"))
        end
        return
    end
    if tbl.pausedBy then
        if tbl.deadline then tbl.deadline = tbl.deadline + dt end   -- the clock stops
        if not wasPaused then broadcast(tbl, nil) end
        return
    end
    if wasPaused then broadcast(tbl, nil) end
    if anyStaked(tbl) and (everyoneDecided(tbl) or (tbl.deadline and t>=tbl.deadline)) then spin(tbl) end
end

local lastTick = nil
function RS.tick()
    local t = now()
    local dt = lastTick and math.min(5000, t - lastTick) or 0
    if lastTick and dt < 250 then return end
    lastTick = t
    for _, tbl in pairs(tables) do
        local ok, err = pcall(RS.tickTable, tbl, t, dt)
        if not ok then print("[KnoxGamble] Roulette table error: " .. tostring(err)) end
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
        rt.wakeTask("kg_roulette", 250, _whTickFn)
    end
end
function RS.handle(player, command, args)
    _whWakeTick()
    local name = string.sub(command, 4)
    args = args or {}
    local username = S.keyOf(player)
    if name == "open" then
        local other = S.inAnyGame(player)
        if other and other ~= "roulette" then return S.reply(player, "rlClosed", { message = S.alreadyPlaying(other) }) end
        if not members[username] then S.refundLeftover(player) end
        return ACTIONS.open(player, args)
    end
    local tbl = RS.tableOf(username)
    if not tbl then return S.reply(player, "rlClosed", {}) end
    local action = ACTIONS[name]
    if not action then return end
    local p = tbl.players[username]
    if tbl.pausedBy and (name == "bet" or name == "spin") then
        return S.reply(player, "rlState", viewFor(tbl, username, KG.M("IGUI_KnoxGamble_Roulette_PausedWaitingFor", tbl.pausedBy)))
    end
    return action(player, args, tbl, p)
end

_whTickFn = function()
    local ok, err = pcall(RS.tick)
    if not ok then print("[KnoxGamble] Roulette error: " .. tostring(err)) end
    if not _whHasAny(tables) then lastTick = nil; return false end
end
