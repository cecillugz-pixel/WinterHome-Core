-- Knox Gamble: craps rules (shared, no game objects, so it can be tested offline). See docs/plan-craps.md.
-- A bet: { kind, n, amount, odds }. kind: pass, dontpass, come, dontcome (n = its number once it has
-- moved there), field, place (n), hard (n), any7, anycraps. odds: the odds behind a pass/come bet (laid
-- behind a don't bet) once it has a number. Payouts are in whole dollars, rounded down.

KnoxGamble = KnoxGamble or {}
local KG = KnoxGamble
KG.Craps = KG.Craps or {}
local CR = KG.Craps

CR.POINTS = { [4] = true, [5] = true, [6] = true, [8] = true, [9] = true, [10] = true }
CR.KINDS = { pass = true, dontpass = true, come = true, dontcome = true, field = true, place = true, hard = true, any7 = true, anycraps = true }
-- wins: { pays, for } (pays `pays` for every `for`)
CR.TRUE_ODDS = { [4] = { 2, 1 }, [10] = { 2, 1 }, [5] = { 3, 2 }, [9] = { 3, 2 }, [6] = { 6, 5 }, [8] = { 6, 5 } }
CR.LAY_ODDS = { [4] = { 1, 2 }, [10] = { 1, 2 }, [5] = { 2, 3 }, [9] = { 2, 3 }, [6] = { 5, 6 }, [8] = { 5, 6 } }
CR.PLACE = { [4] = { 9, 5 }, [10] = { 9, 5 }, [5] = { 7, 5 }, [9] = { 7, 5 }, [6] = { 7, 6 }, [8] = { 7, 6 } }
CR.HARD = { [4] = { 7, 1 }, [10] = { 7, 1 }, [6] = { 9, 1 }, [8] = { 9, 1 } }
CR.ANY7, CR.ANYCRAPS = { 4, 1 }, { 7, 1 }
CR.FIELD_TWO, CR.FIELD_TWELVE = { 2, 1 }, { 3, 1 }

-- Sandbox (KG.applySandbox sets these)
CR.maxOdds = 345                        -- 1, 2, 345 (3x on 4/10, 4x on 5/9, 5x on 6/8), 5, 10
CR.rollSeconds = 20                     -- betting time before the dice are thrown for a person (2+ people)
CR.computers = 2

function CR.apply(v, clampNum)
    local o = math.floor(clampNum(v.CrapsMaxOdds, 1, 5, 3))
    CR.maxOdds = ({ 1, 2, 345, 5, 10 })[o]
    CR.rollSeconds = math.floor(clampNum(v.CrapsRollSeconds, 10, 60, 20))
    CR.computers = math.floor(clampNum(v.CrapsComputerPlayers, 0, 4, 2))
end

local function pay(amount, ratio) return math.floor(amount * ratio[1] / ratio[2]) end

-- The most odds a bet of `amount` on number n can take (or lay, for a don't bet).
function CR.oddsLimit(kind, n, amount)
    if not CR.POINTS[n] then return 0 end
    local mult = CR.maxOdds
    if mult == 345 then mult = (n == 4 or n == 10) and 3 or ((n == 5 or n == 9) and 4 or 5) end
    if kind == "dontpass" or kind == "dontcome" then
        -- laid odds: as much as would win what the same take odds would win
        local r = CR.LAY_ODDS[n]
        return math.floor(amount * mult * r[2] / r[1])
    end
    return amount * mult
end

-- The odds must be a multiple of this so the true-odds payout is exact (take 5/9 in 2s, 6/8 in 5s; lay
-- 4/10 in 2s, 5/9 in 3s, 6/8 in 6s).
function CR.oddsUnit(kind, n)
    local lay = kind == "dontpass" or kind == "dontcome"
    local r = (lay and CR.LAY_ODDS or CR.TRUE_ODDS)[n]
    if not r then return nil end
    return r[2]
end

-- Can a new bet of this kind go down now? (point = the table's point or nil)
function CR.canBet(kind, n, point)
    if not CR.KINDS[kind] then return false end
    if kind == "pass" or kind == "dontpass" then return point == nil end
    if kind == "come" or kind == "dontcome" then return point ~= nil end
    if kind == "place" then return CR.POINTS[n] == true end
    if kind == "hard" then return CR.HARD[n] ~= nil end
    return true
end

-- Can this bet be taken down? Pass and Come bets that have a number are contract bets: they stay.
function CR.canTakeDown(bet, point)
    if bet.kind == "pass" then return point == nil end
    if bet.kind == "come" then return bet.n == nil end
    return true
end

-- Does this bet have a number for odds? (pass/dontpass use the table's point)
function CR.numberOf(bet, point)
    if bet.kind == "pass" or bet.kind == "dontpass" then return point end
    if bet.kind == "come" or bet.kind == "dontcome" then return bet.n end
    return nil
end

-- Settles one roll. Returns the bets still up, and one entry per bet that was decided or moved:
-- { bet, outcome = "win" | "lose" | "push" | "move", back = what the player gets back (stake + win, or
-- the stake on a push, or 0), win = the winnings, stays = true when the bet stays up after winning (Place and
-- Hardways: only the win is paid, the stake stays on the table) }.
-- `point` is the point before the roll; the new point is CR.nextPoint(point, total).
function CR.settle(bets, d1, d2, point)
    local t, hard = d1 + d2, d1 == d2
    local comeOut = point == nil
    local up, results = {}, {}
    local function decide(bet, outcome, win, back, stays)
        table.insert(results, { bet = bet, outcome = outcome, win = win or 0, back = back or 0, stays = stays })
    end
    for _, bet in ipairs(bets) do
        local a, odds = bet.amount, bet.odds or 0
        local k = bet.kind
        local keep = false
        if k == "pass" or (k == "come" and bet.n) then
            local n = k == "pass" and point or bet.n
            if k == "pass" and comeOut then
                if t == 7 or t == 11 then decide(bet, "win", a, a + a)
                elseif t == 2 or t == 3 or t == 12 then decide(bet, "lose")
                else keep = true end
            elseif t == n then
                -- a come bet's odds are off on the come-out: the bet wins, its odds come back
                if k == "come" and comeOut then
                    decide(bet, "win", a, a + a + odds)
                else
                    local w = a + pay(odds, CR.TRUE_ODDS[n])
                    decide(bet, "win", w, a + odds + w)
                end
            elseif t == 7 then
                if k == "come" and comeOut and odds > 0 then decide(bet, "lose", 0, odds)
                else decide(bet, "lose") end
            else keep = true end
        elseif k == "come" then
            if t == 7 or t == 11 then decide(bet, "win", a, a + a)
            elseif t == 2 or t == 3 or t == 12 then decide(bet, "lose")
            else
                bet.n = t
                decide(bet, "move")
                keep = true
            end
        elseif k == "dontpass" or (k == "dontcome" and bet.n) then
            local n = k == "dontpass" and point or bet.n
            if k == "dontpass" and comeOut then
                if t == 2 or t == 3 then decide(bet, "win", a, a + a)
                elseif t == 12 then keep = true                       -- barred: a tie, it stays
                elseif t == 7 or t == 11 then decide(bet, "lose")
                else keep = true end
            elseif t == 7 then
                local w = a + pay(odds, CR.LAY_ODDS[n])
                decide(bet, "win", w, a + odds + w)
            elseif t == n then decide(bet, "lose")
            else keep = true end
        elseif k == "dontcome" then
            if t == 2 or t == 3 then decide(bet, "win", a, a + a)
            elseif t == 12 then decide(bet, "push", 0, a)             -- barred: a tie, the bet comes back
            elseif t == 7 or t == 11 then decide(bet, "lose")
            else
                bet.n = t
                decide(bet, "move")
                keep = true
            end
        elseif k == "field" then
            if t == 2 then decide(bet, "win", pay(a, CR.FIELD_TWO), a + pay(a, CR.FIELD_TWO))
            elseif t == 12 then decide(bet, "win", pay(a, CR.FIELD_TWELVE), a + pay(a, CR.FIELD_TWELVE))
            elseif t == 3 or t == 4 or t == 9 or t == 10 or t == 11 then decide(bet, "win", a, a + a)
            else decide(bet, "lose") end
        elseif k == "place" then
            if comeOut then keep = true                               -- off on the come-out
            elseif t == bet.n then
                local w = pay(a, CR.PLACE[bet.n])
                decide(bet, "win", w, w, true)                        -- the bet stays up; only the win is paid
                keep = true
            elseif t == 7 then decide(bet, "lose")
            else keep = true end
        elseif k == "hard" then
            if comeOut then keep = true
            elseif t == bet.n and hard then
                local w = pay(a, CR.HARD[bet.n])
                decide(bet, "win", w, w, true)
                keep = true
            elseif t == bet.n or t == 7 then decide(bet, "lose")
            else keep = true end
        elseif k == "any7" then
            if t == 7 then decide(bet, "win", pay(a, CR.ANY7), a + pay(a, CR.ANY7)) else decide(bet, "lose") end
        elseif k == "anycraps" then
            if t == 2 or t == 3 or t == 12 then decide(bet, "win", pay(a, CR.ANYCRAPS), a + pay(a, CR.ANYCRAPS)) else decide(bet, "lose") end
        end
        if keep then table.insert(up, bet) end
    end
    return up, results
end

-- The point after a roll (nil = the next roll is a come-out), and whether the shooter sevened out.
function CR.nextPoint(point, total)
    if point == nil then
        if CR.POINTS[total] then return total, false end
        return nil, false
    end
    if total == point then return nil, false end
    if total == 7 then return nil, true end
    return point, false
end

-- Plays a bet with a number to its end (its number or a 7), for a table that's gone or a game that
-- closed: the bet's own point, so its odds work. Returns the settle entries (one decided bet, or none when
-- it had no number yet: then it simply comes back at its stake).
function CR.finish(bet, point, random)
    local n = CR.numberOf(bet, point)
    if not n then return nil end
    local copy = { kind = bet.kind, n = bet.n, amount = bet.amount, odds = bet.odds }
    for _ = 1, 10000 do
        local d1, d2 = random(6), random(6)
        local up, results = CR.settle({ copy }, d1, d2, n)
        if #up == 0 then return results end
    end
    return nil
end

-- A bet from a client, checked and cleaned (nil if it's not a real bet).
function CR.clean(raw)
    if type(raw) ~= "table" then return nil end
    local kind = raw.kind
    if not CR.KINDS[kind] then return nil end
    local amount = math.floor(tonumber(raw.amount) or 0)
    if amount < 1 or amount ~= amount then return nil end
    local bet = { kind = kind, amount = amount }
    if kind == "place" or kind == "hard" then
        bet.n = math.floor(tonumber(raw.n) or 0)
        if (kind == "place" and not CR.POINTS[bet.n]) or (kind == "hard" and not CR.HARD[bet.n]) then return nil end
    end
    return bet
end

-- Where a bet sits on the layout (KG_CrapsLayout spot key).
function CR.spotOf(bet)
    local k = bet.kind
    if k == "come" and bet.n then return "num" .. bet.n end
    if k == "dontcome" and bet.n then return "dc" .. bet.n end
    if k == "place" or k == "hard" then return k .. bet.n end
    return k
end

-- The 3 x 2 craps table (tiles knoxgamble_casino_01_48..71, laid out like the poker table's 16..39:
-- 6 per facing in S, E, N, W order, each facing row by row from the north-west tile).
CR.SHEET = "knoxgamble_casino_01_"
CR.FIRST_TILE = 48
CR.TILES = {}
do
    local index = CR.FIRST_TILE
    for _, f in ipairs({ { "S", 3, 2 }, { "E", 2, 3 }, { "N", 3, 2 }, { "W", 2, 3 } }) do
        for gy = 0, f[3] - 1 do
            for gx = 0, f[2] - 1 do
                CR.TILES[index] = { face = f[1], gx = gx, gy = gy, nx = f[2], ny = f[3] }
                index = index + 1
            end
        end
    end
end

function CR.tileOn(square)
    if not square or not square.getObjects then return nil end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        local sprite = object.getSprite and object:getSprite()
        local name = sprite and sprite:getName()
        if name and string.sub(name, 1, #CR.SHEET) == CR.SHEET then
            local tile = CR.TILES[tonumber(string.sub(name, #CR.SHEET + 1))]
            if tile then return tile end
        end
    end
    return nil
end

-- The whole table a square belongs to: { x, y, z (anchor), nx, ny, face }, or nil.
function CR.tableAt(square)
    local tile = CR.tileOn(square)
    if not tile then return nil end
    return { x = square:getX() - tile.gx, y = square:getY() - tile.gy, z = square:getZ(), nx = tile.nx, ny = tile.ny, face = tile.face }
end

-- How far (px, py) is from the table's footprint, in tiles (0 inside it).
function CR.distance(t, px, py)
    local dx = math.max(t.x - px, 0, px - (t.x + t.nx))
    local dy = math.max(t.y - py, 0, py - (t.y + t.ny))
    return math.sqrt(dx * dx + dy * dy)
end

-- The house edge of each bet (for the How to play page), percent x 100.
CR.EDGE = { pass = 141, dontpass = 136, come = 141, dontcome = 136, odds = 0, field = 278, place68 = 152, place59 = 400,
    place410 = 667, hard68 = 909, hard410 = 1111, any7 = 1667, anycraps = 1111 }
