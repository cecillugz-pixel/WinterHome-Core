-- Knox Gamble: roulette rules (single zero, European wheel).
-- Bets: { kind = "straight", n = 0..36 } pays 35 to 1; red / black / odd / even /
-- low (1-18) / high (19-36) pay 1 to 1; { kind = "dozen", n = 1..3 } and
-- { kind = "column", n = 1..3 } pay 2 to 1. Zero loses every bet but a straight bet on 0.
-- Column 1 is 1, 4, 7 ... 34 (the row nearest the players), column 3 is 3, 6 ... 36.

require "KnoxGamble/KG_Core"

local KG = KnoxGamble
KG.Roulette = KG.Roulette or {}
local R = KG.Roulette

R.WHEEL = { 0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14,
    31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26 }
R.REDS = {}
for _, n in ipairs({ 1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36 }) do R.REDS[n] = true end
R.PAYS = { straight = 35, red = 1, black = 1, odd = 1, even = 1, low = 1, high = 1, dozen = 2, column = 2 }
R.MAX_BETS = 60               -- separate bets on one spin
R.SPRITE = "knoxgamble_casino_01" -- the roulette table's tileset (both tiles, every facing)

-- Where a number sits on the wheel (1-based, in R.WHEEL order).
R.POCKET = {}
for i, n in ipairs(R.WHEEL) do R.POCKET[n] = i end

function R.colour(n)
    if n == 0 then return "green" end
    return R.REDS[n] and "red" or "black"
end

-- Does this bet win when the ball lands on n?
function R.wins(bet, n)
    local k = bet.kind
    if k == "straight" then return bet.n == n end
    if n == 0 then return false end
    if k == "red" then return R.REDS[n] == true end
    if k == "black" then return not R.REDS[n] end
    if k == "odd" then return n % 2 == 1 end
    if k == "even" then return n % 2 == 0 end
    if k == "low" then return n <= 18 end
    if k == "high" then return n >= 19 end
    if k == "dozen" then return math.ceil(n / 12) == bet.n end
    if k == "column" then return ((n - 1) % 3) + 1 == bet.n end
    return false
end

-- Checks a bet; returns it cleaned up, or nil.
function R.clean(bet)
    if type(bet) ~= "table" then return nil end
    local kind, amount = bet.kind, math.floor(tonumber(bet.amount) or 0)
    if not R.PAYS[kind] or amount < KG.minBet then return nil end
    local n = tonumber(bet.n)
    if kind == "straight" then
        if not n or n < 0 or n > 36 or n % 1 ~= 0 then return nil end
    elseif kind == "dozen" or kind == "column" then
        if not n or n < 1 or n > 3 or n % 1 ~= 0 then return nil end
    else
        n = nil
    end
    return { kind = kind, n = n, amount = amount }
end

-- Settles bets on number n: what comes back (stakes of winning bets included) and which bets won.
function R.settle(bets, n)
    local returned, won = 0, {}
    for i, bet in ipairs(bets) do
        if R.wins(bet, n) then
            returned = returned + bet.amount * (R.PAYS[bet.kind] + 1)
            won[i] = true
        end
    end
    return returned, won
end

-- A short name for a bet ("17", "Red", "2nd 12", "Column 3").
function R.label(bet)
    local k = bet.kind
    if k == "straight" then return tostring(bet.n) end
    if k == "dozen" then return ({ KG.M("IGUI_KnoxGamble_Roulette_1st12"), KG.M("IGUI_KnoxGamble_Roulette_2nd12"), KG.M("IGUI_KnoxGamble_Roulette_3rd12") })[bet.n] end
    if k == "column" then return KG.M("IGUI_KnoxGamble_Roulette_Column", bet.n) end
    return ({ red = KG.M("IGUI_KnoxGamble_Roulette_Red"), black = KG.M("IGUI_KnoxGamble_Roulette_Black"), odd = KG.M("IGUI_KnoxGamble_Roulette_Odd"), even = KG.M("IGUI_KnoxGamble_Roulette_Even"), low = "1-18", high = "19-36" })[k]
end

-- The table is 2 tiles. Each tile index (knoxgamble_casino_01_<i>) has a grid position
-- within its facing: the anchor half is at 0,0; the other half is 1,0 (facing S / N)
-- or 0,1 (facing E / W). Both halves must count as the same table.
R.GRID = { [0] = { 0, 0 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { 0, 0 },
           [4] = { 0, 0 }, [5] = { 1, 0 }, [6] = { 0, 1 }, [7] = { 0, 0 } }
R.OTHER = { [0] = { 1, 0 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { 0, 1 },
            [4] = { 1, 0 }, [5] = { 1, 0 }, [6] = { 0, 1 }, [7] = { 0, 1 } }

-- The tile index from a sprite name, or nil if it isn't a roulette table (tiles 0-7; the
-- same tile sheet's 8-11 are the slot machine).
function R.tileIndex(spriteName)
    if not spriteName or string.sub(spriteName, 1, #R.SPRITE) ~= R.SPRITE then return nil end
    local index = tonumber(string.match(spriteName, "_(%d+)$"))
    if index and index >= 0 and index <= 7 then return index end
    return nil
end

-- From one half (its x, y and tile index): the anchor square, and the other half.
function R.halves(x, y, index)
    local grid, other = R.GRID[index] or { 0, 0 }, R.OTHER[index] or { 1, 0 }
    local ax, ay = x - grid[1], y - grid[2]
    return ax, ay, ax + other[1], ay + other[2]
end

-- Distance from a point to the nearer of the table's two squares (centres).
function R.distance(px, py, ax, ay, bx, by)
    local function d(x, y) local dx, dy = px - (x + 0.5), py - (y + 0.5) return math.sqrt(dx * dx + dy * dy) end
    return math.min(d(ax, ay), d(bx or ax, by or ay))
end

-- Shared tables: players, their colours (in join order) and the betting timer.
R.MAX_PLAYERS = 6
R.BET_SECONDS = 25           -- once someone has bet; skipped as soon as everyone has bet or sat out
R.RESULTS_MS = 8000          -- the wheel animation and payout before the next round opens
R.PAUSE_BUDGET_MS = 60000    -- a player can pause (danger, walked off) this long per round
R.PLAYER_COLOURS = { { 0.95, 0.85, 0.25 }, { 0.3, 0.75, 1.0 }, { 1.0, 0.45, 0.75 },
                     { 0.45, 0.95, 0.5 }, { 1.0, 0.55, 0.2 }, { 0.75, 0.55, 1.0 } }
