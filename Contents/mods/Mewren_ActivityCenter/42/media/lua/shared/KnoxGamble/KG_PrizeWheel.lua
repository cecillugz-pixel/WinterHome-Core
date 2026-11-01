-- Knox Gamble: the Knox Prize Wheel (shared rules, no game objects, so it can be tested offline).
-- A big upright wheel you spin yourself: free spins each in-game week (a Platinum Knox Rewards card
-- adds more). The server picks the prize by weight (the jackpot is rare whatever the face looks
-- like), then the window turns the wheel to a segment showing that prize. See docs/plan-prize-wheel.md.

KnoxGamble = KnoxGamble or {}
local KG = KnoxGamble
KG.PrizeWheel = KG.PrizeWheel or {}
local PW = KG.PrizeWheel

-- The face, clockwise from the top (must match make_prize_wheel_art.py's SEGMENTS).
PW.SEGMENTS = {
    "jackpot", "cash50", "tickets", "cash100", "cash250", "plaque", "cash50", "tickets", "cash500", "cash100",
    "cash50", "goldrush", "cash250", "cash100", "tickets", "cash2500", "cash50", "plaque", "cash100", "tickets",
}
-- What each kind pays (cash amounts are painted on the face, so they're fixed) and its weight out of
-- the current weight total; jackpot is rolled first at 1 in PW.jackpotOdds.
PW.KINDS = {
    cash50 = { cash = 50, weight = 3200 },
    cash100 = { cash = 100, weight = 2800 },
    cash250 = { cash = 250, weight = 1800 },
    tickets = { weight = 2000 },
    cash500 = { cash = 500, weight = 700 },
    plaque = { plaque = 1000, weight = 100 },
    cash2500 = { cash = 2500, weight = 50 },
    goldrush = { weight = 100 },          -- balanced with plaque rarity in the 2026-10-26 wheel fix
}
PW.KIND_ORDER = { "cash50", "cash100", "cash250", "tickets", "cash500", "plaque", "cash2500", "goldrush" }
-- With scratch tickets turned off on the server, ticket prizes are paid in cash instead.
PW.TICKETS_OFF_CASH = { tickets = 12, goldrush = 4 } -- ticket EV equivalents with the default 5 tickets / Gold Rush

PW.SPRITE = "knoxgamble_casino_01_"
PW.FIRST_TILE = 40
-- tile index -> facing, grid x, grid y (S/N run east-west, 2 x 1; E/W north-south, 1 x 2)
PW.TILES = {
    [40] = { "S", 0, 0 }, [41] = { "S", 1, 0 }, [42] = { "E", 0, 0 }, [43] = { "E", 0, 1 },
    [44] = { "N", 0, 0 }, [45] = { "N", 1, 0 }, [46] = { "W", 0, 0 }, [47] = { "W", 0, 1 },
}
PW.REACH = 2.5                       -- from the wheel's nearest tile
PW.SPIN_MS = 8000                    -- the spin sound's length; the wheel stops with it
PW.TROPHY = "KnoxGamble.JackpotTrophy"

-- Sandbox (KG.applySandbox sets these)
PW.enabled = true



PW.jackpot = 25000
PW.jackpotOdds = 1500
PW.tickets = 5                       -- Lucky Scratch tickets on a TICKETS segment

function PW.apply(v, clampNum)
    PW.enabled = v.PrizeWheel ~= false



    PW.jackpot = math.floor(clampNum(v.WheelJackpot, 1000, 1000000, 25000))
    PW.jackpotOdds = math.floor(clampNum(v.WheelJackpotOdds, 500, 100000, 1500))
    PW.tickets = math.floor(clampNum(v.WheelTickets, 1, 20, 5))
end

-- The week number at this many world hours.


-- Hours until the next week starts.


-- How many spins a week this player gets.


-- A player's spin record brought up to now: { resetAt (world hours), used, free }. Spins come back at
-- resetAt, set when the week starts, so changing the days-per-week setting mid-week or time going
-- backwards never hands out fresh spins. Free spins (from GOLD RUSH) don't run out with the week.




-- Uses a spin: this week's first (they run out), then a saved free one. False if none are left.

-- The prize kind for a spin. `random(n)` returns 1..n.
function PW.pickKind(random)
    if random(PW.jackpotOdds) == 1 then return "jackpot" end
    local total = 0
    for _, k in ipairs(PW.KIND_ORDER) do total = total + PW.KINDS[k].weight end
    local r = random(total)
    for _, k in ipairs(PW.KIND_ORDER) do
        r = r - PW.KINDS[k].weight
        if r <= 0 then return k end
    end
    return PW.KIND_ORDER[1]
end

-- A segment of the face showing this kind (one of them at random).
function PW.segmentFor(kind, random)
    local found = {}
    for i, k in ipairs(PW.SEGMENTS) do if k == kind then table.insert(found, i) end end
    if #found == 0 then return 1 end
    return found[random(#found)]
end

-- The chance of each kind (for the window and the tests): kind -> 0..1.
function PW.chances()
    local out, total = {}, 0
    for _, k in ipairs(PW.KIND_ORDER) do total = total + PW.KINDS[k].weight end
    local jp = 1 / PW.jackpotOdds
    out.jackpot = jp
    for _, k in ipairs(PW.KIND_ORDER) do out[k] = (1 - jp) * PW.KINDS[k].weight / total end
    return out
end

-- The window's angle (degrees, clockwise) that puts segment i under the pointer at the top.
function PW.angleFor(i) return -(i - 1) * 360 / #PW.SEGMENTS end

-- Is this sprite name a wheel tile? Returns facing, grid x, grid y (or nil).
function PW.tileOf(spriteName)
    if not spriteName or string.sub(spriteName, 1, #PW.SPRITE) ~= PW.SPRITE then return nil end
    local t = PW.TILES[tonumber(string.sub(spriteName, #PW.SPRITE + 1))]
    if not t then return nil end
    return t[1], t[2], t[3]
end

-- The wheel on a square: the object and its anchor square's x, y (the 0,0 tile), or nil.
function PW.wheelOn(square)
    if not square or not square.getObjects then return nil end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        local sprite = object.getSprite and object:getSprite()
        local face, gx, gy = PW.tileOf(sprite and sprite:getName())
        if face then return object, square:getX() - gx, square:getY() - gy, face end
    end
    return nil
end

-- Power: same rule (and sandbox switch) as the slot machines.
function PW.powered(square)
    local SL = KG.Slots
    if SL and SL.powered then return SL.powered(square) end
    return true
end

-- The distance from (px, py) to the nearest point of the wheel's two tiles (anchor ax, ay).
function PW.distance(face, ax, ay, px, py)
    local w, h = 2, 1
    if face == "E" or face == "W" then w, h = 1, 2 end
    local dx = math.max(ax - px, 0, px - (ax + w))
    local dy = math.max(ay - py, 0, py - (ay + h))
    return math.sqrt(dx * dx + dy * dy)
end
