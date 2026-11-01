-- Knox Gamble: checkers (American / English draughts) rules and the computer player. Shared, no
-- game objects. Plan: docs/plan-board-games.md.
--
-- The board is 64 squares, index = row * 8 + col + 1 (row 0 at the top). Pieces only stand on
-- dark squares ((row + col) odd). "r"/"R" = red man/king (starts on rows 0-2, moves down),
-- "b"/"B" = black man/king (starts on rows 5-7, moves up). Black moves first.
-- A move: { from = square, path = { squares landed on, in order }, caps = { squares jumped } }.

require "KnoxGamble/KG_Core"

local KG = KnoxGamble
KG.Checkers = KG.Checkers or {}
local CK = KG.Checkers

CK.DRAW_PLIES = 80          -- 40 moves each with no capture and no crowning: a draw
-- depth: how many moves ahead at most; maxNodes: positions it may look at per move (the game's
-- Lua is slow, so Hard is held to a few seconds of thinking); careless: chance of any legal move.
CK.LEVELS = {
    easy = { name = KG.M("IGUI_KnoxGamble_Checkers_Easy"), depth = 2, maxNodes = 600, careless = 0.3, maxStake = 50 },
    medium = { name = KG.M("IGUI_KnoxGamble_Checkers_Medium"), depth = 4, maxNodes = 3000, careless = 0.05, maxStake = 250 },
    hard = { name = KG.M("IGUI_KnoxGamble_Checkers_Hard"), depth = 10, maxNodes = 15000, careless = 0, maxStake = 1000 },
}
CK.LEVEL_ORDER = { "easy", "medium", "hard" }
CK.NODES_PER_SLICE = 150    -- the computer player's search yields after this many positions

local function sq(r, c) return r * 8 + c + 1 end
local function rowOf(i) return math.floor((i - 1) / 8) end
local function colOf(i) return (i - 1) % 8 end
CK.sq, CK.rowOf, CK.colOf = sq, rowOf, colOf

function CK.sideOf(piece)
    if piece == "b" or piece == "B" then return "b" end
    if piece == "r" or piece == "R" then return "r" end
    return nil
end
function CK.other(side) return side == "b" and "r" or "b" end
local function isKing(piece) return piece == "B" or piece == "R" end

function CK.newBoard()
    local board = {}
    for i = 1, 64 do board[i] = false end
    for r = 0, 7 do
        for c = 0, 7 do
            if (r + c) % 2 == 1 then
                if r <= 2 then board[sq(r, c)] = "r" elseif r >= 5 then board[sq(r, c)] = "b" end
            end
        end
    end
    return board
end

function CK.copy(board)
    local out = {}
    for i = 1, 64 do out[i] = board[i] end
    return out
end

-- The directions a piece moves in: { dr, dc }.
local DOWN = { { 1, -1 }, { 1, 1 } }
local UP = { { -1, -1 }, { -1, 1 } }
local ALL = { { 1, -1 }, { 1, 1 }, { -1, -1 }, { -1, 1 } }
local function dirs(piece)
    if isKing(piece) then return ALL end
    return CK.sideOf(piece) == "r" and DOWN or UP
end

local function onBoard(r, c) return r >= 0 and r <= 7 and c >= 0 and c <= 7 end

-- Does a man become a king on this square?
local function crowns(piece, i)
    if isKing(piece) then return false end
    local r = rowOf(i)
    return (piece == "b" and r == 0) or (piece == "r" and r == 7)
end

-- Every jump sequence from `from` (as complete moves). Captured pieces stay on the board until
-- the move is over (they can't be jumped twice); crowning ends the move.
local function jumps(board, from, piece, at, path, caps, taken, out)
    local found = false
    local r, c = rowOf(at), colOf(at)
    local side = CK.sideOf(piece)
    for _, d in ipairs(dirs(piece)) do
        local mr, mc, lr, lc = r + d[1], c + d[2], r + 2 * d[1], c + 2 * d[2]
        if onBoard(lr, lc) then
            local mid, land = sq(mr, mc), sq(lr, lc)
            local victim = board[mid]
            if victim and CK.sideOf(victim) ~= side and not taken[mid] and (not board[land] or land == from) then
                found = true
                local p2 = { unpack(path) }; table.insert(p2, land)
                local c2 = { unpack(caps) }; table.insert(c2, mid)
                taken[mid] = true
                if crowns(piece, land) then
                    table.insert(out, { from = from, path = p2, caps = c2 })
                else
                    jumps(board, from, piece, land, p2, c2, taken, out)
                end
                taken[mid] = nil
            end
        end
    end
    if not found and #path > 0 then table.insert(out, { from = from, path = path, caps = caps }) end
end

-- All legal moves for `side`. Captures are compulsory: if any piece can jump, only jumps count.
function CK.moves(board, side)
    local captures, plain = {}, {}
    for i = 1, 64 do
        local piece = board[i]
        if piece and CK.sideOf(piece) == side then
            jumps(board, i, piece, i, {}, {}, {}, captures)
            if #captures == 0 then
                local r, c = rowOf(i), colOf(i)
                for _, d in ipairs(dirs(piece)) do
                    local nr, nc = r + d[1], c + d[2]
                    if onBoard(nr, nc) and not board[sq(nr, nc)] then
                        table.insert(plain, { from = i, path = { sq(nr, nc) }, caps = {} })
                    end
                end
            end
        end
    end
    return #captures > 0 and captures or plain
end

-- Plays a move on a copy of the board. Returns the new board and whether it crowned a man.
function CK.apply(board, move)
    local out = CK.copy(board)
    local piece = out[move.from]
    out[move.from] = false
    for _, i in ipairs(move.caps) do out[i] = false end
    local to = move.path[#move.path]
    local crowned = crowns(piece, to)
    if crowned then piece = piece == "b" and "B" or "R" end
    out[to] = piece
    return out, crowned
end

function CK.sameMove(a, b)
    if not a or not b or a.from ~= b.from or #a.path ~= #b.path then return false end
    for k = 1, #a.path do if a.path[k] ~= b.path[k] then return false end end
    return true
end

-- The legal move matching a move a client sent (from + path), or nil.
function CK.find(board, side, from, path)
    if type(path) ~= "table" then return nil end
    local want = { from = tonumber(from), path = {} }
    for k, v in ipairs(path) do want.path[k] = tonumber(v) end
    for _, m in ipairs(CK.moves(board, side)) do
        if CK.sameMove(m, want) then return m end
    end
    return nil
end

function CK.count(board)
    local n = { b = 0, r = 0, B = 0, R = 0 }
    for i = 1, 64 do if board[i] then n[board[i]] = n[board[i]] + 1 end end
    return n
end

---------------------------------------------------------------------------
-- The computer player: alpha-beta (negamax) with iterative deepening, a little at a time.
-- Moves are made and taken back on one board (no copying per position). With `yield`, the search
-- yields every CK.NODES_PER_SLICE positions; whoever runs it resumes it as time allows. It stops
-- deepening at the level's depth or position budget and plays the best move of the last full depth.
---------------------------------------------------------------------------

local WIN = 100000

-- Plays a move on the board itself; returns what's needed to take it back.
local function make(board, move)
    local piece = board[move.from]
    local undo = { piece = piece, taken = {} }
    board[move.from] = false
    for k, i in ipairs(move.caps) do undo.taken[k] = board[i]; board[i] = false end
    local to = move.path[#move.path]
    if crowns(piece, to) then piece = piece == "b" and "B" or "R" end
    board[to] = piece
    return undo
end

local function unmake(board, move, undo)
    board[move.path[#move.path]] = false
    for k, i in ipairs(move.caps) do board[i] = undo.taken[k] end
    board[move.from] = undo.piece
end

-- Score for `side`: material, men pushed forward, kings in the middle, the back row kept.
function CK.evaluate(board, side)
    local score = 0
    for i = 1, 64 do
        local piece = board[i]
        if piece then
            local s = CK.sideOf(piece)
            local r, c = rowOf(i), colOf(i)
            local v
            if isKing(piece) then
                v = 175 - 3 * (math.abs(3.5 - r) + math.abs(3.5 - c))
            else
                local advance = s == "b" and (7 - r) or r
                v = 100 + advance * 4
                if (s == "b" and r == 7) or (s == "r" and r == 0) then v = v + 8 end      -- back row guard
                if c == 0 or c == 7 then v = v + 3 end                                    -- edges are safe
            end
            score = score + (s == side and v or -v)
        end
    end
    return score
end

local function negamax(board, side, depth, alpha, beta, budget, ply)
    budget.nodes = budget.nodes + 1
    if budget.nodes >= budget.max then budget.out = true return 0 end
    if budget.yield and budget.nodes % CK.NODES_PER_SLICE == 0 then coroutine.yield() end
    local moves = CK.moves(board, side)
    if #moves == 0 then return -WIN + ply end
    local capturing = #moves[1].caps > 0
    if (depth <= 0 and not capturing) or depth <= -6 then return CK.evaluate(board, side) end
    local best = -WIN * 2
    for _, m in ipairs(moves) do
        local undo = make(board, m)
        local v = -negamax(board, CK.other(side), depth - 1, -beta, -alpha, budget, ply + 1)
        unmake(board, m, undo)
        if budget.out then return 0 end
        if v > best then best = v end
        if v > alpha then alpha = v end
        if alpha >= beta then break end
    end
    return best
end

-- The computer's move. `random(n)` -> 1..n. With `yield`, call it inside a coroutine.
-- Returns the move and how many positions it looked at.
function CK.choose(board, side, level, random, yield)
    local cfg = CK.LEVELS[level] or CK.LEVELS.medium
    local moves = CK.moves(board, side)
    if #moves == 0 then return nil, 0 end
    if #moves == 1 then return moves[1], 0 end
    if cfg.careless > 0 and random(1000) <= cfg.careless * 1000 then return moves[random(#moves)], 0 end
    local work = CK.copy(board)
    local budget = { nodes = 0, max = cfg.maxNodes or 1e9, yield = yield }
    local choice = moves[random(#moves)]
    for depth = 1, cfg.depth do
        local best, bestV, alpha = {}, -WIN * 3, -WIN * 3
        for _, m in ipairs(moves) do
            local undo = make(work, m)
            local v = -negamax(work, CK.other(side), depth - 1, -WIN * 3, -alpha + 1, budget, 1)
            unmake(work, m, undo)
            if budget.out then break end
            if v > bestV then best, bestV = { m }, v elseif v == bestV then table.insert(best, m) end
            if bestV - 1 > alpha then alpha = bestV - 1 end
        end
        if budget.out then break end                     -- this depth didn't finish: keep the last one
        choice = best[random(#best)]
        -- search the best move first next time (more cut-offs)
        for k, m in ipairs(moves) do if m == choice then table.remove(moves, k) table.insert(moves, 1, m) break end end
        if bestV >= WIN - 100 then break end             -- a forced win found
    end
    return choice, budget.nodes
end
