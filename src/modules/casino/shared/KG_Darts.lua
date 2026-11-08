-- Knox Gamble: darts rules (shared, no game objects needed except in the board/line helpers).
-- A regulation board (sizes in mm, x right, y up from the bull), the aim (a circle that
-- shrinks to a point and grows back while wobbling; the server owns its timing), scoring,
-- Around the Clock and 501, the computer players and the Aiming XP per dart.
-- Plan: docs/plan-darts.md.

require "KnoxGamble/KG_Core"

local KG = KnoxGamble
KG.Darts = KG.Darts or {}
local D = KG.Darts

-- The board: tiles 12-15 (row 1 of the 8-wide sheet), hung on a wall.
D.SPRITE = "knoxgamble_casino_01_"
D.TILES = { [12] = "S", [13] = "E", [14] = "N", [15] = "W" }
D.DART_ITEM = "Base.Dart"
D.DARTS_NEEDED = 3
-- The line: this far in front of the board (tiles), and no further to the side.
D.LINE_MIN, D.LINE_MAX, D.LINE_SIDE = 1.3, 3.2, 1.0
-- Opening the game works from right up at the board too (the window then says to step back):
-- Viewpoint (first person) only offers what's within about 2.4 tiles of you.
D.OPEN_MIN = 0.2

-- Regulation radii (mm, to the outside of each wire) and the numbers clockwise from the top.
D.R_BULL, D.R_OUTER_BULL = 6.35, 15.9
D.R_TREBLE_IN, D.R_TREBLE_OUT = 99.0, 107.0
D.R_DOUBLE_IN, D.R_DOUBLE_OUT = 162.0, 170.0
D.R_BOARD = 225.5
D.ORDER = { 20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5 }

-- Timing (ms). The server enforces these; the window only animates them.
D.FLIGHT_MS = 450            -- a dart in the air (the window's animation)
D.MIN_GAP_MS = 3000          -- the next dart is readied this long after a throw
D.COLLECT_MS = 4500          -- after 3 darts: pulled out of the board and back in hand
D.CPU_DART_MS = 2600         -- between a computer player's darts (about a player's pace)
D.CPU_DART_SPREAD = 700      -- give or take up to this, so it doesn't throw like a machine
D.LAG_MS = 400               -- how much earlier than the server's clock a click may say it was
D.TURN_TIMEOUT_MS = 90000    -- a human's turn with no throw (not paused): the match ends, stakes back
D.PAUSE_BUDGET_MS = 120000   -- paused (danger, or away) this long in one match: it ends, stakes back
D.MAX_ROUNDS = { clock = 40, x01 = 40 }   -- nobody finished by then: a draw, stakes back
D.START_SCORE = 501
D.ENDURANCE_PER_THROW = 0.005

-- The aim at Aiming 0 and 10 (in between: straight line). Pulse = one shrink and grow.
-- `jitter`: a small scatter the server rolls and never shows (mm, standard deviation), so even a
-- perfect click isn't a sure bull and a modified client can't cancel the wobble out exactly.
-- Tuned by test_darts.lua's simulation: a good player reaches Aiming 1 in about 30 minutes of
-- play, Aiming 5 in about 11 hours.
D.AIM = { period0 = 600, period10 = 2000, wobble0 = 64, wobble10 = 18, rMax = 80, rMin = 2.5, jitter0 = 18, jitter10 = 6 }
D.PAIN_FROM = 20             -- pain (0-100) above this makes the aim shakier

-- Computer players: aim spread (mm, standard deviation) and the biggest cash stake against them.
-- Skilled players beat the Pub and Club players, so those stakes stay small; the Pro wins most
-- matches even against a perfect-timing Aiming 10 player (test_darts.lua's simulation).
D.CPU = {
    pub = { name = KG.M("IGUI_KnoxGamble_Darts_PubPlayer"), sigma = 30, maxStake = 50 },
    club = { name = KG.M("IGUI_KnoxGamble_Darts_ClubPlayer"), sigma = 18, maxStake = 250 },
    pro = { name = KG.M("IGUI_KnoxGamble_Darts_Pro"), sigma = 8, maxStake = 5000 },
}
D.CPU_ORDER = { "pub", "club", "pro" }
D.GAMES = { clock = KG.M("IGUI_KnoxGamble_Darts_AroundTheClock"), x01 = "501" }
D.GAME_ORDER = { "clock", "x01" }

local TWO_PI = 2 * math.pi

local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end

-- atan2 without relying on math.atan2 being there.
local function atan2(y, x)
    if math.atan2 then return math.atan2(y, x) end
    if x > 0 then return math.atan(y / x) end
    if x < 0 then return math.atan(y / x) + (y >= 0 and math.pi or -math.pi) end
    if y > 0 then return math.pi / 2 elseif y < 0 then return -math.pi / 2 end
    return 0
end

---------------------------------------------------------------------------
-- Scoring
---------------------------------------------------------------------------

-- Where a dart at (x, y) mm lands: { ring, n, mult, points }.
-- ring: "bull" (50), "outer" (25), "treble", "double", "single" or "miss".
function D.score(x, y)
    local d = math.sqrt(x * x + y * y)
    if d <= D.R_BULL then return { ring = "bull", n = 25, mult = 2, points = 50 } end
    if d <= D.R_OUTER_BULL then return { ring = "outer", n = 25, mult = 1, points = 25 } end
    if d > D.R_DOUBLE_OUT then return { ring = "miss", n = 0, mult = 0, points = 0 } end
    local degrees = atan2(x, y) * 180 / math.pi          -- 0 at the top, clockwise
    local idx = math.fmod(math.floor((degrees + 9) / 18), 20)
    if idx < 0 then idx = idx + 20 end
    local n = D.ORDER[idx + 1]
    local ring, mult = "single", 1
    if d >= D.R_TREBLE_IN and d <= D.R_TREBLE_OUT then ring, mult = "treble", 3
    elseif d >= D.R_DOUBLE_IN then ring, mult = "double", 2 end
    return { ring = ring, n = n, mult = mult, points = n * mult }
end

-- The middle of a segment (mm): n 1-20 or 25; ring "treble", "double", "single" (the big outer
-- single), "inner" (the inner single) or "bull"/"outer".
function D.spot(n, ring)
    if n == 25 or ring == "bull" or ring == "outer" then
        if ring == "outer" then return 0, (D.R_BULL + D.R_OUTER_BULL) / 2 end
        return 0, 0
    end
    local idx = 0
    for i, v in ipairs(D.ORDER) do if v == n then idx = i - 1 end end
    local r = ({ treble = (D.R_TREBLE_IN + D.R_TREBLE_OUT) / 2, double = (D.R_DOUBLE_IN + D.R_DOUBLE_OUT) / 2,
        inner = (D.R_OUTER_BULL + D.R_TREBLE_IN) / 2 })[ring] or (D.R_TREBLE_OUT + D.R_DOUBLE_IN) / 2
    local a = math.rad(idx * 18)
    return math.sin(a) * r, math.cos(a) * r
end

-- "T20", "D16", "Bull", "25", "Miss"
function D.label(hit)
    if not hit then return "" end
    if hit.ring == "bull" then return "Bull" end
    if hit.ring == "outer" then return "25" end
    if hit.ring == "miss" then return "Miss" end
    if hit.ring == "treble" then return "T" .. hit.n end
    if hit.ring == "double" then return "D" .. hit.n end
    return tostring(hit.n)
end

---------------------------------------------------------------------------
-- The aim
---------------------------------------------------------------------------

-- How shaky the player is: 0 = steady. Panic, drunkenness, pain above D.PAIN_FROM, tiredness,
-- low endurance and hurt arms or hands. Each part is read on its own, so one missing stat
-- doesn't stop the rest.
function D.shakeOf(player)
    if not player then return 0 end
    local shake = 0
    local function stat(name)
        if not CharacterStat or not CharacterStat[name] then return nil end
        local ok, v = pcall(function() return player:getStats():get(CharacterStat[name]) end)
        return ok and tonumber(v) or nil
    end
    local panic, drunk, pain = stat("PANIC"), stat("INTOXICATION"), stat("PAIN")
    local fatigue, endurance = stat("FATIGUE"), stat("ENDURANCE")
    if panic then shake = shake + clamp(panic / 100, 0, 1) * 0.8 end
    if drunk then shake = shake + clamp(drunk / 100, 0, 1) * 1.0 end
    if pain and pain > D.PAIN_FROM then shake = shake + clamp((pain - D.PAIN_FROM) / (100 - D.PAIN_FROM), 0, 1) * 0.8 end
    if fatigue and fatigue > 0.5 then shake = shake + clamp((fatigue - 0.5) * 2, 0, 1) * 0.5 end
    if endurance and endurance < 0.5 then shake = shake + clamp((0.5 - endurance) * 2, 0, 1) * 0.5 end
    if BodyPartType then
        local parts = { { "Hand_R", 0.25 }, { "ForeArm_R", 0.2 }, { "UpperArm_R", 0.15 }, { "Hand_L", 0.1 }, { "ForeArm_L", 0.05 } }
        for _, part in ipairs(parts) do
            local ok, hurt = pcall(function()
                local p = player:getBodyDamage():getBodyPart(BodyPartType[part[1]])
                return p and (p:HasInjury() or (p.getFractureTime and p:getFractureTime() > 0))
            end)
            if ok and hurt then shake = shake + part[2] end
        end
    end
    return clamp(shake, 0, 2)
end

function D.aimingLevel(player)
    local ok, level = pcall(function() return player:getPerkLevel(Perks.Aiming) end)
    return ok and tonumber(level) or 0
end

-- The aim for an Aiming level (0-10) and shake (0-2).
function D.params(level, shake)
    local t = clamp(tonumber(level) or 0, 0, 10) / 10
    shake = clamp(tonumber(shake) or 0, 0, 2)
    local A = D.AIM
    return {
        period = math.floor((A.period0 + (A.period10 - A.period0) * t) / (1 + 0.6 * shake)),
        wobble = (A.wobble0 + (A.wobble10 - A.wobble0) * t) * (1 + 1.2 * shake),
        rMax = A.rMax,
        rMin = A.rMin * (1 + 2 * shake),
        jitter = (A.jitter0 + (A.jitter10 - A.jitter0) * t) * (1 + shake),
    }
end

-- The circle `ms` after the dart was readied: its radius and how far the wobble has moved it
-- (mm). It starts at its biggest. `seed` (1-100000) sets the wobble's pattern.
function D.circle(p, seed, ms)
    ms = math.max(0, ms or 0)
    local r = p.rMin + (p.rMax - p.rMin) * (0.5 + 0.5 * math.cos(TWO_PI * ms / p.period))
    local s = seed or 1
    local a1, a2 = math.fmod(s * 0.6180339, 1) * TWO_PI, math.fmod(s * 0.4142135, 1) * TWO_PI
    local a3, a4 = math.fmod(s * 0.7320508, 1) * TWO_PI, math.fmod(s * 0.2360679, 1) * TWO_PI
    local wx = p.wobble * (0.6 * math.sin(TWO_PI * ms / 1900 + a1) + 0.4 * math.sin(TWO_PI * ms / 770 + a2))
    local wy = p.wobble * (0.6 * math.sin(TWO_PI * ms / 2300 + a3) + 0.4 * math.sin(TWO_PI * ms / 910 + a4))
    return r, wx, wy
end

-- Where the dart lands: from the aim point plus the wobble, somewhere inside the circle, plus
-- the hidden scatter. u1-u4: random numbers 0-1 (the server's).
function D.land(p, seed, ms, aimX, aimY, u1, u2, u3, u4)
    local r, wx, wy = D.circle(p, seed, ms)
    local rho, a = r * math.sqrt(u1), TWO_PI * u2
    local jr = (p.jitter or 0) * math.sqrt(-2 * math.log(math.max(1e-9, u3 or 0.5)))
    local ja = TWO_PI * (u4 or 0)
    return aimX + wx + rho * math.cos(a) + jr * math.cos(ja), aimY + wy + rho * math.sin(a) + jr * math.sin(ja)
end

-- Keeps an aim point on (or just off) the board.
function D.clampAim(x, y)
    x, y = tonumber(x) or 0, tonumber(y) or 0
    local d = math.sqrt(x * x + y * y)
    local limit = D.R_BOARD * 1.2
    if d > limit then x, y = x * limit / d, y * limit / d end
    return x, y
end

-- A computer player's dart at (x, y): normal spread (`g1`, `g2`: two random numbers 0-1).
function D.cpuLand(level, x, y, g1, g2)
    local sigma = D.CPU[level] and D.CPU[level].sigma or 30
    local radius = sigma * math.sqrt(-2 * math.log(math.max(1e-9, g1)))
    return x + radius * math.cos(TWO_PI * g2), y + radius * math.sin(TWO_PI * g2)
end

---------------------------------------------------------------------------
-- Aiming XP: as much as a gun hit for a bull (2.7 below Aiming 5, 1 from 5 up, like the
-- game's own XpUpdate.lua), less for near it or for the number you were aiming at.
---------------------------------------------------------------------------

function D.xpUnit(level) return (tonumber(level) or 0) < 5 and 2.7 or 1 end

-- `target`: the number the game asks for (Around the Clock), or nil.
function D.xpFor(hit, target, level)
    local unit = D.xpUnit(level)
    if hit.ring == "bull" then return unit * D.bullMultiplier() end
    if hit.ring == "outer" then return unit * 0.5 end
    if target and target >= 1 and target <= 20 and hit.n == target then
        return unit * ((hit.ring == "double" or hit.ring == "treble") and 0.5 or 0.2)
    end
    return 0
end

-- The sandbox's bullseye bonus: a bull's XP times this (default 15; 0 = a bull gives nothing).
function D.bullMultiplier()
    local vars = SandboxVars and SandboxVars.KnoxGamble
    local m = vars and tonumber(vars.DartsBullseyeXP)
    if m == nil then return 15 end
    return math.max(0, m)
end

-- The sandbox multiplier (0 turns darts XP off).
function D.xpMultiplier()
    local vars = SandboxVars and SandboxVars.KnoxGamble
    local m = vars and tonumber(vars.DartsXP)
    if m == nil then return 1 end
    return math.max(0, m)
end

---------------------------------------------------------------------------
-- The games
---------------------------------------------------------------------------

-- 501 (double out). Returns the new score and "ok", "bust" (back to the turn's start, turn
-- over) or "win".
function D.x01(score, hit, turnStart)
    local left = score - hit.points
    if left < 0 or left == 1 or (left == 0 and hit.mult ~= 2) then return turnStart, "bust" end
    if left == 0 then return 0, "win" end
    return left, "ok"
end

-- Around the Clock: 1 to 20 in order (any part of the number), then the bull (either ring).
-- target 21 = the bull. Returns the new target and "ok" or "win".
function D.clock(target, hit)
    if target <= 20 then
        if hit.n == target and hit.ring ~= "bull" and hit.ring ~= "outer" then return target + 1, "ok" end
        return target, "ok"
    end
    if hit.ring == "bull" or hit.ring == "outer" then return 22, "win" end
    return target, "ok"
end

function D.clockLabel(target)
    if target >= 22 then return KG.M("IGUI_KnoxGamble_Darts_Done") end
    if target == 21 then return KG.M("IGUI_KnoxGamble_Darts_Bull") end
    return tostring(target)
end

-- Where a computer player aims (mm), from its game state.
function D.cpuAim(game, seat)
    if game == "clock" then
        if seat.target >= 21 then return D.spot(25, "bull") end
        return D.spot(seat.target, "single")
    end
    local score = seat.score
    if score == 50 then return D.spot(25, "bull") end
    if score <= 40 and score % 2 == 0 then return D.spot(score / 2, "double") end
    if score <= 60 then
        -- leave an even number (40 if it can)
        local single = score > 40 and score - 40 or 1
        if single > 20 then single = score - 32 end
        if single < 1 or single > 20 then single = 1 end
        return D.spot(single, "single")
    end
    if score <= 100 and score > 60 then
        local t = math.floor((score - 40) / 3)
        if t >= 1 and t <= 20 then return D.spot(t, "treble") end
    end
    return D.spot(20, "treble")
end

---------------------------------------------------------------------------
-- The board in the world
---------------------------------------------------------------------------

function D.facingOf(spriteName)
    if not spriteName or string.sub(spriteName, 1, #D.SPRITE) ~= D.SPRITE then return nil end
    return D.TILES[tonumber(string.sub(spriteName, #D.SPRITE + 1))]
end

-- The dartboard on a square: the object and its facing, or nil.
function D.boardOn(square)
    if not square or not square.getObjects then return nil end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        local sprite = object.getSprite and object:getSprite()
        local facing = sprite and D.facingOf(sprite:getName())
        if facing then return object, facing end
    end
    return nil
end

-- Facing -> where the board hangs on its square (fractions of the tile) and which way it faces.
local HANG = { S = { 0.5, 0.05, 0, 1 }, E = { 0.05, 0.5, 1, 0 }, N = { 0.5, 0.95, 0, -1 }, W = { 0.95, 0.5, -1, 0 } }

-- Is (px, py, pz) at the line for the board on x, y, z facing `facing`? Returns ok, reason.
function D.atLine(px, py, pz, x, y, z, facing)
    local h = HANG[facing]
    if not h then return false, "far" end
    if math.floor(pz) ~= z then return false, "far" end
    local bx, by = x + h[1], y + h[2]
    local dx, dy = px - bx, py - by
    local ahead = dx * h[3] + dy * h[4]
    local side = math.abs(dx * h[4] - dy * h[3])
    if ahead < D.LINE_MIN then return false, "close" end
    if ahead > D.LINE_MAX or side > D.LINE_SIDE then return false, "far" end
    return true
end

-- Close enough to open the game: in front of the board, from right up at it back to the line.
function D.canOpen(px, py, pz, x, y, z, facing)
    local ok, why = D.atLine(px, py, pz, x, y, z, facing)
    if ok or why ~= "close" then return ok, why end
    local h = HANG[facing]
    local dx, dy = px - (x + h[1]), py - (y + h[2])
    local ahead = dx * h[3] + dy * h[4]
    local side = math.abs(dx * h[4] - dy * h[3])
    if ahead >= D.OPEN_MIN and side <= D.LINE_SIDE then return true, "close" end
    return false, "far"
end

D.LINE_TEXT = {
    close = KG.M("IGUI_KnoxGamble_Darts_StepBackToThe"),
    far = KG.M("IGUI_KnoxGamble_Darts_StandAtTheLine"),
}

-- How many darts the player carries (bags included).
function D.dartsCarried(player) return D.DARTS_NEEDED end
