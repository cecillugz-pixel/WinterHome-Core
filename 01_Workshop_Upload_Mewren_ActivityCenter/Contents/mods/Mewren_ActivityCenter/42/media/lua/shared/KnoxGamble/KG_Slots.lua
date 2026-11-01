-- Knox Gamble: slot machine rules (shared). A 1993-style 3-reel, 1-line machine.
-- The reel strips and pay table give back 91.8% of bets and win about 1 pull in 8 (worked
-- out exactly over all 22 x 22 x 22 stops: KnoxGamble-tools/slot_math.py, checked by
-- test_slots.lua); the progressive jackpot (2% of every bet) brings it to about 94%.

require "KnoxGamble/KG_Core"

local KG = KnoxGamble
KG.Slots = KG.Slots or {}
local SL = KG.Slots

SL.SPRITE = "knoxgamble_casino_01_"
SL.TILES = { [8] = "S", [9] = "E", [10] = "N", [11] = "W" }
SL.REACH = 1.8
SL.BETS = { 1, 5, 25, 100, 1000 }
SL.MAX_BET = 1000
SL.JACKPOT_SEED = 500           -- a machine's jackpot starts here and resets here when won
SL.JACKPOT_SHARE = 0.02         -- of every bet, into the machine's jackpot
SL.FULL_JACKPOT_BET = 100       -- bet this much or more to win all of it (less wins a share)
SL.NEEDS_POWER = true           -- the grid or a generator

-- Stops of each symbol per reel (22 per reel). Order on the strip is spread out below.
local COUNTS = {
    { cherry = 2, lemon = 3, orange = 3, bell = 3, bar = 3, bar2 = 2, bar3 = 1, seven = 1, knox = 1, blank = 3 },
    { cherry = 3, lemon = 3, orange = 3, bell = 3, bar = 3, bar2 = 2, bar3 = 1, seven = 1, knox = 1, blank = 2 },
    { cherry = 2, lemon = 3, orange = 3, bell = 3, bar = 3, bar2 = 2, bar3 = 2, seven = 1, knox = 1, blank = 2 },
}
local ORDER = { "seven", "cherry", "bar", "lemon", "bell", "blank", "orange", "bar2", "knox", "cherry", "bar3", "lemon",
    "bell", "orange", "bar", "blank", "cherry", "bar2", "lemon", "orange", "bell", "bar", "bar3" }

SL.THREE = { seven = 300, bar3 = 150, bar2 = 100, bar = 50, bell = 30, orange = 25, lemon = 20, cherry = 20 }
SL.ANY_BARS = 6
SL.CHERRY_TWO, SL.CHERRY_ONE = 8, 3
local BARS = { bar = true, bar2 = true, bar3 = true }

-- Each reel's strip: the symbols in a fixed, spread-out order (the same on every computer).
local function buildStrip(counts)
    local left, strip = {}, {}
    for k, v in pairs(counts) do left[k] = v end
    while #strip < 22 do
        for _, name in ipairs(ORDER) do
            if (left[name] or 0) > 0 and #strip < 22 then
                table.insert(strip, name)
                left[name] = left[name] - 1
            end
        end
    end
    return strip
end
SL.REELS = { buildStrip(COUNTS[1]), buildStrip(COUNTS[2]), buildStrip(COUNTS[3]) }

-- A position on a strip (any number, even negative) -> its stop, 1-22. Uses fmod and fixes
-- the sign itself: the game's Lua can give a negative remainder for a negative number.
function SL.wrap(i)
    local n = math.fmod(math.floor(i) - 1, 22)
    if n < 0 then n = n + 22 end
    return n + 1
end

-- What three symbols on the line pay, as a multiple of the bet; "jackpot" for three Knox.
function SL.pays(a, b, c)
    if a == b and b == c then
        if a == "knox" then return "jackpot" end
        return SL.THREE[a] or 0
    end
    if BARS[a] and BARS[b] and BARS[c] then return SL.ANY_BARS end
    if a == "cherry" and b == "cherry" then return SL.CHERRY_TWO end
    if a == "cherry" then return SL.CHERRY_ONE end
    return 0
end

-- What a bet wins of the jackpot: all of it from SL.FULL_JACKPOT_BET up, a share below.
function SL.jackpotShare(jackpot, bet)
    return math.floor((jackpot or SL.JACKPOT_SEED) * math.min(1, (bet or 0) / SL.FULL_JACKPOT_BET))
end

-- Which pay-table row three symbols hit (for lighting it up), or nil.
function SL.payRow(a, b, c)
    if a == b and b == c and (a == "knox" or SL.THREE[a]) then return a end
    if BARS[a] and BARS[b] and BARS[c] then return "anybars" end
    if a == "cherry" and b == "cherry" then return "cherry2" end
    if a == "cherry" then return "cherry1" end
    return nil
end

-- Settles a spin: stops (1-22 per reel), the bet and the machine's jackpot.
-- Returns the symbols, what's paid (dollars), whether it hit the jackpot, and the jackpot after.
function SL.settle(stops, bet, jackpot)
    local symbols = { SL.REELS[1][stops[1]], SL.REELS[2][stops[2]], SL.REELS[3][stops[3]] }
    jackpot = (jackpot or SL.JACKPOT_SEED) + bet * SL.JACKPOT_SHARE
    local pay = SL.pays(symbols[1], symbols[2], symbols[3])
    local won, hit = 0, false
    if pay == "jackpot" then
        hit = true
        won = SL.jackpotShare(jackpot, bet)
        jackpot = jackpot - won
        if jackpot < SL.JACKPOT_SEED then jackpot = SL.JACKPOT_SEED end
    else
        won = bet * pay
    end
    return symbols, won, hit, jackpot
end

-- Is the slot machine tile (index 8-11) this sprite name? Returns the facing or nil.
function SL.facingOf(spriteName)
    if spriteName and spriteName:match("^dsl_machines_01_%d+$") then local i=tonumber(spriteName:match("_(%d+)$"));if i and i>=0 and i<=11 then return ({"S","E","N","W"})[i%4+1] end end
    if not spriteName or string.sub(spriteName, 1, #SL.SPRITE) ~= SL.SPRITE then return nil end
    return SL.TILES[tonumber(string.sub(spriteName, #SL.SPRITE + 1))]
end

-- The slot machine object on a square, or nil.
function SL.machineOn(square)
    if not square or not square.getObjects then return nil end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        local sprite = object.getSprite and object:getSprite()
        if sprite and SL.facingOf(sprite:getName()) then return object end
    end
    return nil
end

-- Power: the grid while it's on, or a generator covering the square.
function SL.powered(square)
    if not SL.NEEDS_POWER then return true end
    if not square then return false end
    if square.haveElectricity and square:haveElectricity() then return true end
    local world = getWorld and getWorld()
    if world and world.isHydroPowerOn and world:isHydroPowerOn() then return true end
    return false
end
