-- Knox Gamble: chess rules and the computer player. Shared, no game objects.
-- Plan: docs/plan-board-games.md. Board: 64 squares, index = row * 8 + col + 1, row 0 = rank 8 (the
-- top, black's back rank), col 0 = file a. Pieces: "PNBRQK" white, "pnbrqk" black, false = empty.
-- A position: { board, turn = "w"/"b", castle = { K, Q, k, q }, ep = square or nil, half = moves since a
-- capture or pawn move, history = { position keys } }.
-- A move: { from, to, promo = "Q"/"R"/"B"/"N" (white letters) or nil, castle = true, ep = true }.

require "KnoxGamble/KG_Core"

local KG = KnoxGamble
KG.Chess = KG.Chess or {}
local CH = KG.Chess

CH.LEVELS = {
    easy = { name = KG.M("IGUI_KnoxGamble_Checkers_Easy"), depth = 1, maxNodes = 800, careless = 0.25, maxStake = 50 },
    medium = { name = KG.M("IGUI_KnoxGamble_Checkers_Medium"), depth = 3, maxNodes = 4000, careless = 0.05, maxStake = 250 },
    hard = { name = KG.M("IGUI_KnoxGamble_Checkers_Hard"), depth = 6, maxNodes = 10000, careless = 0, maxStake = 1000 },
}
CH.LEVEL_ORDER = { "easy", "medium", "hard" }
CH.NODES_PER_SLICE = 120

local function sq(r, c) return r * 8 + c + 1 end
local function rowOf(i) return math.floor((i - 1) / 8) end
local function colOf(i) return (i - 1) % 8 end
CH.sq, CH.rowOf, CH.colOf = sq, rowOf, colOf

local function sideOf(p)
    if not p then return nil end
    return (p == string.upper(p)) and "w" or "b"
end
CH.sideOf = sideOf
function CH.other(s) return s == "w" and "b" or "w" end
local function kind(p) return p and string.upper(p) end

function CH.name(i) return string.char(97 + colOf(i)) .. tostring(8 - rowOf(i)) end

-- A position from FEN (the standard chess notation), for tests and the start.
function CH.fromFen(fen)
    local parts = {}
    for w in string.gmatch(fen, "%S+") do table.insert(parts, w) end
    local board, r, c = {}, 0, 0
    for i = 1, 64 do board[i] = false end
    for ch in string.gmatch(parts[1], ".") do
        if ch == "/" then r, c = r + 1, 0
        elseif tonumber(ch) then c = c + tonumber(ch)
        else board[sq(r, c)] = ch; c = c + 1 end
    end
    local castle = { K = false, Q = false, k = false, q = false }
    for ch in string.gmatch(parts[3] or "-", ".") do if castle[ch] ~= nil then castle[ch] = true end end
    local ep
    if parts[4] and parts[4] ~= "-" then
        ep = sq(8 - tonumber(string.sub(parts[4], 2, 2)), string.byte(parts[4], 1) - 97)
    end
    local pos = { board = board, turn = parts[2] or "w", castle = castle, ep = ep, half = tonumber(parts[5]) or 0, history = {} }
    pos.history[1] = CH.key(pos)
    return pos
end

CH.START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
function CH.newPosition() return CH.fromFen(CH.START) end

-- A key for repetition: the pieces, whose move, castling rights and the en-passant square.
function CH.key(pos)
    local t = {}
    for i = 1, 64 do t[i] = pos.board[i] or "." end
    local c = pos.castle
    return table.concat(t) .. pos.turn .. (c.K and "K" or "") .. (c.Q and "Q" or "") .. (c.k and "k" or "") .. (c.q and "q" or "") .. tostring(pos.ep or "")
end

local KNIGHT = { { -2, -1 }, { -2, 1 }, { -1, -2 }, { -1, 2 }, { 1, -2 }, { 1, 2 }, { 2, -1 }, { 2, 1 } }
local KING = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
local DIAG = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
local function on(r, c) return r >= 0 and r <= 7 and c >= 0 and c <= 7 end

-- Is square i attacked by `by`?
function CH.attacked(board, i, by)
    local r, c = rowOf(i), colOf(i)
    local pawnRow = by == "w" and r + 1 or r - 1          -- white pawns attack upward (toward row 0)
    for _, dc in ipairs({ -1, 1 }) do
        if on(pawnRow, c + dc) then
            local p = board[sq(pawnRow, c + dc)]
            if p and kind(p) == "P" and sideOf(p) == by then return true end
        end
    end
    for _, d in ipairs(KNIGHT) do
        local rr, cc = r + d[1], c + d[2]
        if on(rr, cc) then
            local p = board[sq(rr, cc)]
            if p and kind(p) == "N" and sideOf(p) == by then return true end
        end
    end
    for _, d in ipairs(KING) do
        local rr, cc = r + d[1], c + d[2]
        if on(rr, cc) then
            local p = board[sq(rr, cc)]
            if p and kind(p) == "K" and sideOf(p) == by then return true end
        end
    end
    for _, set in ipairs({ { DIAG, "B" }, { ORTH, "R" } }) do
        for _, d in ipairs(set[1]) do
            local rr, cc = r + d[1], c + d[2]
            while on(rr, cc) do
                local p = board[sq(rr, cc)]
                if p then
                    if sideOf(p) == by and (kind(p) == set[2] or kind(p) == "Q") then return true end
                    break
                end
                rr, cc = rr + d[1], cc + d[2]
            end
        end
    end
    return false
end

local function kingOf(board, side)
    local k = side == "w" and "K" or "k"
    for i = 1, 64 do if board[i] == k then return i end end
end

function CH.inCheck(pos, side)
    side = side or pos.turn
    local k = kingOf(pos.board, side)
    return k and CH.attacked(pos.board, k, CH.other(side)) or false
end

-- Moves before checking the king is safe.
local function pseudo(pos, capturesOnly)
    local board, side, out = pos.board, pos.turn, {}
    local enemy = CH.other(side)
    local function add(from, to, extra)
        local m = { from = from, to = to }
        if extra then for k, v in pairs(extra) do m[k] = v end end
        table.insert(out, m)
    end
    for i = 1, 64 do
        local p = board[i]
        if p and sideOf(p) == side then
            local r, c, k = rowOf(i), colOf(i), kind(p)
            if k == "P" then
                local dir = side == "w" and -1 or 1
                local startRow, lastRow = side == "w" and 6 or 1, side == "w" and 0 or 7
                local function pawnTo(to, extra)
                    if rowOf(to) == lastRow then
                        for _, promo in ipairs({ "Q", "R", "B", "N" }) do
                            local e = { promo = promo }
                            if extra then for kk, v in pairs(extra) do e[kk] = v end end
                            add(i, to, e)
                        end
                    else
                        add(i, to, extra)
                    end
                end
                if on(r + dir, c) and not board[sq(r + dir, c)] and (not capturesOnly or r + dir == lastRow) then
                    pawnTo(sq(r + dir, c))
                    if r == startRow and not board[sq(r + 2 * dir, c)] and not capturesOnly then add(i, sq(r + 2 * dir, c)) end
                end
                for _, dc in ipairs({ -1, 1 }) do
                    if on(r + dir, c + dc) then
                        local to = sq(r + dir, c + dc)
                        if board[to] and sideOf(board[to]) == enemy then pawnTo(to)
                        elseif pos.ep == to then add(i, to, { ep = true }) end
                    end
                end
            elseif k == "N" or k == "K" then
                for _, d in ipairs(k == "N" and KNIGHT or KING) do
                    local rr, cc = r + d[1], c + d[2]
                    if on(rr, cc) then
                        local to = sq(rr, cc)
                        if not board[to] then
                            if not capturesOnly then add(i, to) end
                        elseif sideOf(board[to]) == enemy then add(i, to) end
                    end
                end
                if k == "K" and not capturesOnly then
                    -- castling: rights, empty squares between, and not out of, through or into check
                    local home = side == "w" and 7 or 0
                    if r == home and c == 4 then
                        local rights = side == "w" and { "K", "Q" } or { "k", "q" }
                        if pos.castle[rights[1]] and not board[sq(home, 5)] and not board[sq(home, 6)]
                            and board[sq(home, 7)] == (side == "w" and "R" or "r")
                            and not CH.attacked(board, i, enemy) and not CH.attacked(board, sq(home, 5), enemy)
                            and not CH.attacked(board, sq(home, 6), enemy) then
                            add(i, sq(home, 6), { castle = true })
                        end
                        if pos.castle[rights[2]] and not board[sq(home, 3)] and not board[sq(home, 2)] and not board[sq(home, 1)]
                            and board[sq(home, 0)] == (side == "w" and "R" or "r")
                            and not CH.attacked(board, i, enemy) and not CH.attacked(board, sq(home, 3), enemy)
                            and not CH.attacked(board, sq(home, 2), enemy) then
                            add(i, sq(home, 2), { castle = true })
                        end
                    end
                end
            else
                local dirs = k == "B" and DIAG or (k == "R" and ORTH or nil)
                local list = dirs and { dirs } or { DIAG, ORTH }
                for _, set in ipairs(list) do
                    for _, d in ipairs(set) do
                        local rr, cc = r + d[1], c + d[2]
                        while on(rr, cc) do
                            local to = sq(rr, cc)
                            if board[to] then
                                if sideOf(board[to]) == enemy then add(i, to) end
                                break
                            end
                            if not capturesOnly then add(i, to) end
                            rr, cc = rr + d[1], cc + d[2]
                        end
                    end
                end
            end
        end
    end
    return out
end

-- Plays a move on the position itself; returns what's needed to take it back.
function CH.make(pos, m)
    local board = pos.board
    local piece = board[m.from]
    local undo = { piece = piece, captured = board[m.to], castle = { K = pos.castle.K, Q = pos.castle.Q, k = pos.castle.k, q = pos.castle.q },
        ep = pos.ep, half = pos.half }
    board[m.to] = m.promo and (sideOf(piece) == "w" and m.promo or string.lower(m.promo)) or piece
    board[m.from] = false
    if m.ep then
        local capSq = sq(rowOf(m.from), colOf(m.to))
        undo.epSq, undo.epPiece = capSq, board[capSq]
        board[capSq] = false
    end
    if m.castle then
        local home = rowOf(m.from)
        if colOf(m.to) == 6 then board[sq(home, 5)], board[sq(home, 7)] = board[sq(home, 7)], false
        else board[sq(home, 3)], board[sq(home, 0)] = board[sq(home, 0)], false end
    end
    -- castling rights: a king or rook moving, or a rook taken on its square
    local c = pos.castle
    if piece == "K" then c.K, c.Q = false, false elseif piece == "k" then c.k, c.q = false, false end
    for _, s in ipairs({ m.from, m.to }) do
        if s == sq(7, 7) then c.K = false elseif s == sq(7, 0) then c.Q = false
        elseif s == sq(0, 7) then c.k = false elseif s == sq(0, 0) then c.q = false end
    end
    pos.ep = nil
    if kind(piece) == "P" and math.abs(rowOf(m.to) - rowOf(m.from)) == 2 then pos.ep = sq((rowOf(m.to) + rowOf(m.from)) / 2, colOf(m.from)) end
    pos.half = (kind(piece) == "P" or undo.captured or m.ep) and 0 or pos.half + 1
    pos.turn = CH.other(pos.turn)
    return undo
end

function CH.unmake(pos, m, u)
    local board = pos.board
    board[m.from] = u.piece
    board[m.to] = u.captured
    if m.ep then board[u.epSq] = u.epPiece end
    if m.castle then
        local home = rowOf(m.from)
        if colOf(m.to) == 6 then board[sq(home, 7)], board[sq(home, 5)] = board[sq(home, 5)], false
        else board[sq(home, 0)], board[sq(home, 3)] = board[sq(home, 3)], false end
    end
    pos.castle, pos.ep, pos.half = u.castle, u.ep, u.half
    pos.turn = CH.other(pos.turn)
end

-- All legal moves for the side to move.
function CH.moves(pos, capturesOnly)
    local legal = {}
    local side = pos.turn
    for _, m in ipairs(pseudo(pos, capturesOnly)) do
        local u = CH.make(pos, m)
        if not CH.inCheck(pos, side) then table.insert(legal, m) end
        CH.unmake(pos, m, u)
    end
    return legal
end

function CH.copy(pos)
    local b = {}
    for i = 1, 64 do b[i] = pos.board[i] end
    local h = {}
    for i, k in ipairs(pos.history or {}) do h[i] = k end
    return { board = b, turn = pos.turn, castle = { K = pos.castle.K, Q = pos.castle.Q, k = pos.castle.k, q = pos.castle.q },
        ep = pos.ep, half = pos.half, history = h }
end

-- Plays a legal move for real (keeps the history for repetitions).
function CH.play(pos, m)
    CH.make(pos, m)
    pos.history = pos.history or {}
    table.insert(pos.history, CH.key(pos))
end

-- The legal move matching what a client sent, or nil.
function CH.find(pos, from, to, promo)
    from, to = tonumber(from), tonumber(to)
    for _, m in ipairs(CH.moves(pos)) do
        if m.from == from and m.to == to and (m.promo or false) == (promo and string.upper(promo) or false) then return m end
    end
    return nil
end

local function insufficient(board)
    local minors, other = {}, false
    for i = 1, 64 do
        local p = board[i]
        if p and kind(p) ~= "K" then
            if kind(p) == "B" or kind(p) == "N" then table.insert(minors, { p = p, colour = (rowOf(i) + colOf(i)) % 2 })
            else other = true end
        end
    end
    if other then return false end
    if #minors <= 1 then return true end
    -- only bishops, all on the same colour of square
    local colour
    for _, m in ipairs(minors) do
        if kind(m.p) ~= "B" then return false end
        if colour == nil then colour = m.colour elseif colour ~= m.colour then return false end
    end
    return true
end

-- Is the game over? Returns "checkmate", "stalemate", "repetition", "fifty", "material" or nil.
function CH.status(pos)
    if #CH.moves(pos) == 0 then return CH.inCheck(pos) and "checkmate" or "stalemate" end
    if pos.half >= 100 then return "fifty" end
    if insufficient(pos.board) then return "material" end
    local key, n = CH.key(pos), 0
    for _, k in ipairs(pos.history or {}) do if k == key then n = n + 1 end end
    if n >= 3 then return "repetition" end
    return nil
end

-- Counts move sequences to a depth (perft): the standard check that move generation is right.
function CH.perft(pos, depth)
    if depth == 0 then return 1 end
    local n = 0
    for _, m in ipairs(CH.moves(pos)) do
        local u = CH.make(pos, m)
        n = n + CH.perft(pos, depth - 1)
        CH.unmake(pos, m, u)
    end
    return n
end

---------------------------------------------------------------------------
-- The computer player: alpha-beta with captures searched to the end, iterative deepening,
-- a position limit per level, yielding every CH.NODES_PER_SLICE positions (inside a coroutine).
---------------------------------------------------------------------------

local VALUE = { P = 100, N = 320, B = 330, R = 500, Q = 900, K = 0 }
local WIN = 1000000
-- small bonuses for good squares (from white's side; row 0 = rank 8)
local CENTER = {}
for i = 1, 64 do
    local r, c = rowOf(i), colOf(i)
    CENTER[i] = 14 - 4 * (math.abs(3.5 - r) + math.abs(3.5 - c))
end

function CH.evaluate(pos)
    local score = 0
    local board = pos.board
    for i = 1, 64 do
        local p = board[i]
        if p then
            local k, s = kind(p), sideOf(p)
            local v = VALUE[k]
            if k == "N" or k == "B" then v = v + CENTER[i] end
            if k == "P" then v = v + (s == "w" and (6 - rowOf(i)) or (rowOf(i) - 1)) * 6 + (CENTER[i] > 0 and 6 or 0) end
            if k == "K" then v = v - CENTER[i] end                    -- (keep the king out of the middle)
            score = score + (s == pos.turn and v or -v)
        end
    end
    return score
end

local function order(moves, board)
    -- captures first, the most valuable victim by the least valuable attacker
    for _, m in ipairs(moves) do
        local victim = board[m.to]
        m.score = (victim and VALUE[kind(victim)] * 10 - VALUE[kind(board[m.from])] / 10 or 0) + (m.promo and 8000 or 0)
    end
    table.sort(moves, function(a, b) return a.score > b.score end)
end

local function tick(budget)
    budget.nodes = budget.nodes + 1
    if budget.nodes >= budget.max then budget.out = true end
    if budget.yield and budget.nodes % CH.NODES_PER_SLICE == 0 then coroutine.yield() end
end

local function quiesce(pos, alpha, beta, budget, ply)
    tick(budget)
    if budget.out then return 0 end
    local stand = CH.evaluate(pos)
    if stand >= beta or ply > 8 then return stand end
    if stand > alpha then alpha = stand end
    local moves = CH.moves(pos, true)
    order(moves, pos.board)
    for _, m in ipairs(moves) do
        local u = CH.make(pos, m)
        local v = -quiesce(pos, -beta, -alpha, budget, ply + 1)
        CH.unmake(pos, m, u)
        if budget.out then return 0 end
        if v >= beta then return v end
        if v > alpha then alpha = v end
    end
    return alpha
end

local function search(pos, depth, alpha, beta, budget, ply)
    tick(budget)
    if budget.out then return 0 end
    if depth <= 0 then return quiesce(pos, alpha, beta, budget, ply) end
    local moves = CH.moves(pos)
    if #moves == 0 then return CH.inCheck(pos) and (-WIN + ply) or 0 end
    if pos.half >= 100 then return 0 end
    order(moves, pos.board)
    local best = -WIN * 2
    for _, m in ipairs(moves) do
        local u = CH.make(pos, m)
        local v = -search(pos, depth - 1, -beta, -alpha, budget, ply + 1)
        CH.unmake(pos, m, u)
        if budget.out then return 0 end
        if v > best then best = v end
        if v > alpha then alpha = v end
        if alpha >= beta then break end
    end
    return best
end

-- The computer's move (and how many positions it looked at). `random(n)` -> 1..n.
function CH.choose(pos, level, random, yield)
    local cfg = CH.LEVELS[level] or CH.LEVELS.medium
    local work = CH.copy(pos)
    local moves = CH.moves(work)
    if #moves == 0 then return nil, 0 end
    if #moves == 1 then return moves[1], 0 end
    if cfg.careless > 0 and random(1000) <= cfg.careless * 1000 then return moves[random(#moves)], 0 end
    order(moves, work.board)
    local budget = { nodes = 0, max = cfg.maxNodes, yield = yield }
    local choice = moves[1]
    for depth = 1, cfg.depth do
        local best, bestV, alpha = {}, -WIN * 3, -WIN * 3
        for _, m in ipairs(moves) do
            local u = CH.make(work, m)
            local v = -search(work, depth - 1, -WIN * 3, -alpha + 1, budget, 1)
            CH.unmake(work, m, u)
            if budget.out then break end
            if v > bestV then best, bestV = { m }, v elseif v == bestV then table.insert(best, m) end
            if bestV - 1 > alpha then alpha = bestV - 1 end
        end
        if budget.out then break end
        choice = best[random(#best)]
        for k, m in ipairs(moves) do if m == choice then table.remove(moves, k) table.insert(moves, 1, m) break end end
        if bestV >= WIN - 100 then break end
    end
    return choice, budget.nodes
end
