-- Knox Gamble: mahjong rules (shared, no game objects, so it can be tested offline).
-- Basic "push-down" rules: 4 sets + a pair wins (also seven pairs and thirteen orphans), with a few
-- well-known bonus hands for fan. See docs/plan-mahjong.md.
--
-- Tile ids: dots "o1".."o9", bamboo "b1".."b9", characters "c1".."c9", winds "we" "ws" "ww" "wn",
-- dragons "zr" "zg" "zw" (red, green, white), flowers "f1".."f4", seasons "s1".."s4".

KnoxGamble = KnoxGamble or {}
local KG = KnoxGamble
KG.Mahjong = KG.Mahjong or {}
local MJ = KG.Mahjong

MJ.SUITS = { "o", "b", "c" }
MJ.WINDS = { "we", "ws", "ww", "wn" }            -- East, South, West, North (seat order)
MJ.DRAGONS = { "zr", "zg", "zw" }
MJ.BONUS = { "f1", "f2", "f3", "f4", "s1", "s2", "s3", "s4" }
MJ.MAX_FAN = 10                                  -- limit hands (sandbox MahjongMaxFan)
MJ.MAX_NORMAL = 8                                -- normal hands stop here, so a limit hand is always worth more

-- The 34 kinds of playing tile, in display order (suits by number, then winds, then dragons).
MJ.KINDS = {}
for _, s in ipairs(MJ.SUITS) do for n = 1, 9 do table.insert(MJ.KINDS, s .. n) end end
for _, w in ipairs(MJ.WINDS) do table.insert(MJ.KINDS, w) end
for _, z in ipairs(MJ.DRAGONS) do table.insert(MJ.KINDS, z) end
MJ.ORDER = {}
for i, k in ipairs(MJ.KINDS) do MJ.ORDER[k] = i end
for i, b in ipairs(MJ.BONUS) do MJ.ORDER[b] = 100 + i end

function MJ.isBonus(t) local c = string.sub(t, 1, 1) return c == "f" or c == "s" end
function MJ.isSuit(t) local c = string.sub(t, 1, 1) return c == "o" or c == "b" or c == "c" end
function MJ.isHonour(t) local c = string.sub(t, 1, 1) return c == "w" or c == "z" end
function MJ.suitOf(t) return MJ.isSuit(t) and string.sub(t, 1, 1) or nil end
function MJ.numberOf(t) return MJ.isSuit(t) and tonumber(string.sub(t, 2)) or nil end
function MJ.isTerminal(t) local n = MJ.numberOf(t) return n == 1 or n == 9 end
-- the tile n steps along a suit (nil past 9 or for honours)
function MJ.step(t, n)
    local num = MJ.numberOf(t)
    if not num or num + n < 1 or num + n > 9 then return nil end
    return MJ.suitOf(t) .. (num + n)
end

function MJ.sort(tiles)
    table.sort(tiles, function(a, b) return (MJ.ORDER[a] or 999) < (MJ.ORDER[b] or 999) end)
    return tiles
end

-- A shuffled wall of 144 tiles. random(n) -> 1..n
function MJ.newWall(random)
    local wall = {}
    for _, k in ipairs(MJ.KINDS) do for _ = 1, 4 do table.insert(wall, k) end end
    for _, b in ipairs(MJ.BONUS) do table.insert(wall, b) end
    for i = #wall, 2, -1 do
        local j = random(i)
        wall[i], wall[j] = wall[j], wall[i]
    end
    return wall
end

function MJ.counts(tiles)
    local c = {}
    for _, t in ipairs(tiles) do c[t] = (c[t] or 0) + 1 end
    return c
end

---------------------------------------------------------------------------
-- Hand shapes: every way to split concealed tiles into sets (pungs/chows) and one pair
---------------------------------------------------------------------------

local function firstTile(c)
    for _, k in ipairs(MJ.KINDS) do if (c[k] or 0) > 0 then return k end end
    return nil
end

-- All ways to make `need` sets from counts `c` (which must hold exactly need*3 tiles). Calls found(sets).
local function splitSets(c, need, sets, found)
    if need == 0 then found(sets) return end
    local t = firstTile(c)
    if not t then return end
    if c[t] >= 3 then
        c[t] = c[t] - 3
        table.insert(sets, { kind = "pung", tile = t })
        splitSets(c, need - 1, sets, found)
        table.remove(sets)
        c[t] = c[t] + 3
    end
    local t2, t3 = MJ.step(t, 1), MJ.step(t, 2)
    if t2 and t3 and (c[t2] or 0) > 0 and (c[t3] or 0) > 0 then
        c[t], c[t2], c[t3] = c[t] - 1, c[t2] - 1, c[t3] - 1
        table.insert(sets, { kind = "chow", tile = t })
        splitSets(c, need - 1, sets, found)
        table.remove(sets)
        c[t], c[t2], c[t3] = c[t] + 1, c[t2] + 1, c[t3] + 1
    end
end

-- Every standard winning split of `concealed` (a list) given `exposed` sets already made:
-- returns a list of { sets = {...} (concealed sets only), pair = tile }.
function MJ.splits(concealed, exposedCount)
    local need = 4 - (exposedCount or 0)
    if #concealed ~= need * 3 + 2 then return {} end
    local c = MJ.counts(concealed)
    local out = {}
    for _, p in ipairs(MJ.KINDS) do
        if (c[p] or 0) >= 2 then
            c[p] = c[p] - 2
            splitSets(c, need, {}, function(sets)
                local copy = {}
                for i, s in ipairs(sets) do copy[i] = { kind = s.kind, tile = s.tile } end
                table.insert(out, { sets = copy, pair = p })
            end)
            c[p] = c[p] + 2
        end
    end
    return out
end

function MJ.isSevenPairs(concealed, exposedCount)
    if (exposedCount or 0) > 0 or #concealed ~= 14 then return false end
    local pairs_ = 0
    for _, n in pairs(MJ.counts(concealed)) do
        if n ~= 2 then return false end            -- seven different pairs (four of a kind isn't two pairs)
        pairs_ = pairs_ + 1
    end
    return pairs_ == 7
end

MJ.ORPHANS = { "o1", "o9", "b1", "b9", "c1", "c9", "we", "ws", "ww", "wn", "zr", "zg", "zw" }
function MJ.isThirteenOrphans(concealed, exposedCount)
    if (exposedCount or 0) > 0 or #concealed ~= 14 then return false end
    local c = MJ.counts(concealed)
    local total = 0
    for _, t in ipairs(MJ.ORPHANS) do
        if (c[t] or 0) < 1 then return false end
        total = total + c[t]
    end
    return total == 14
end

function MJ.isWin(concealed, exposedCount)
    return #MJ.splits(concealed, exposedCount) > 0 or MJ.isSevenPairs(concealed, exposedCount)
        or MJ.isThirteenOrphans(concealed, exposedCount)
end

-- The tiles that would complete this 13-tile (less exposed) hand. `seen` (optional): counts of tiles
-- already visible, so a wait on a tile with all four out isn't offered.
function MJ.waits(concealed, exposedCount, seen)
    local out = {}
    local mine = MJ.counts(concealed)
    for _, k in ipairs(MJ.KINDS) do
        if (mine[k] or 0) + ((seen and seen[k]) or 0) < 4 then
            local test = { unpack(concealed) }
            table.insert(test, k)
            if MJ.isWin(test, exposedCount) then table.insert(out, k) end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Scoring (fan)
---------------------------------------------------------------------------

-- info: { concealed = 14 tiles (or fewer with exposed sets), exposed = { {kind, tile, concealed} },
--   selfDrawn, seat (1-4: E S W N), round (1-4), flowers = { "f2", "s3" ... } }
-- Returns fan (capped at MJ.MAX_FAN) and the reasons { {key, fan} } of the best split.
local function addReason(reasons, key, fan) table.insert(reasons, { key = key, fan = fan }) end

local function scoreSplit(info, sets, pair)
    local reasons = {}
    local fan = 1
    addReason(reasons, "Win", 1)
    if info.selfDrawn then fan = fan + 1 addReason(reasons, "SelfDrawn", 1) end
    if info.kongWin then fan = fan + 1 addReason(reasons, "KongWin", 1) end
    local all = {}
    for _, s in ipairs(sets) do table.insert(all, s) end
    for _, s in ipairs(info.exposed or {}) do table.insert(all, s) end
    local pungs, chows = 0, 0
    local suits, honours = {}, false
    local dragonPungs = 0
    for _, s in ipairs(all) do
        if s.kind == "chow" then chows = chows + 1 else pungs = pungs + 1 end
        if MJ.isHonour(s.tile) then honours = true else suits[MJ.suitOf(s.tile)] = true end
        if s.kind ~= "chow" then
            if string.sub(s.tile, 1, 1) == "z" then dragonPungs = dragonPungs + 1 fan = fan + 1 addReason(reasons, "DragonPung", 1) end
            if s.tile == MJ.WINDS[info.seat or 1] then fan = fan + 1 addReason(reasons, "SeatWind", 1) end
            if s.tile == MJ.WINDS[info.round or 1] then fan = fan + 1 addReason(reasons, "RoundWind", 1) end
        end
    end
    if MJ.isHonour(pair) then honours = true else suits[MJ.suitOf(pair)] = true end
    local suitCount = 0
    for _ in pairs(suits) do suitCount = suitCount + 1 end
    if chows == 4 and not MJ.isHonour(pair) and info.chows ~= false then fan = fan + 1 addReason(reasons, "AllChows", 1) end
    if pungs == 4 then fan = fan + 3 addReason(reasons, "AllPungs", 3) end
    if suitCount == 1 and not honours then fan = fan + 6 addReason(reasons, "PureSuit", 6)
    elseif suitCount == 1 and honours then fan = fan + 3 addReason(reasons, "MixedSuit", 3) end
    local limit = (suitCount == 0) or (dragonPungs == 3)
    return fan, reasons, limit
end

function MJ.score(info)
    local exposedCount = #(info.exposed or {})
    local best, bestReasons, limit = 0, {}, false
    if MJ.isThirteenOrphans(info.concealed, exposedCount) then
        best, bestReasons, limit = MJ.MAX_FAN, { { key = "ThirteenOrphans", fan = MJ.MAX_FAN } }, true
    else
        for _, sp in ipairs(MJ.splits(info.concealed, exposedCount)) do
            local fan, reasons, lim = scoreSplit(info, sp.sets, sp.pair)
            if lim then fan = MJ.MAX_FAN end
            if fan > best then best, bestReasons, limit = fan, reasons, lim end
        end
        if MJ.isSevenPairs(info.concealed, exposedCount) then
            local fan = 1 + 4 + (info.selfDrawn and 1 or 0) + (info.kongWin and 1 or 0)
            local reasons = { { key = "Win", fan = 1 }, { key = "SevenPairs", fan = 4 } }
            if info.selfDrawn then table.insert(reasons, { key = "SelfDrawn", fan = 1 }) end
            if info.kongWin then table.insert(reasons, { key = "KongWin", fan = 1 }) end
            -- one suit counts for seven pairs too
            local suits, honours, n = {}, false, 0
            for _, t in ipairs(info.concealed) do
                if MJ.isHonour(t) then honours = true else suits[MJ.suitOf(t)] = true end
            end
            for _ in pairs(suits) do n = n + 1 end
            if n == 1 and not honours then fan = fan + 6 table.insert(reasons, { key = "PureSuit", fan = 6 })
            elseif n == 1 then fan = fan + 3 table.insert(reasons, { key = "MixedSuit", fan = 3 }) end
            if fan > best then best, bestReasons = fan, reasons end
        end
    end
    if best == 0 then return 0, {} end
    if limit then return MJ.MAX_FAN, bestReasons, true end
    -- own flowers and seasons (flower/season number = seat number)
    for _, f in ipairs(info.flowers or {}) do
        if tonumber(string.sub(f, 2)) == (info.seat or 1) then
            best = best + 1
            table.insert(bestReasons, { key = "OwnFlower", fan = 1 })
        end
    end
    return math.min(MJ.MAX_NORMAL, best), bestReasons, false
end

---------------------------------------------------------------------------
-- How far a hand is from winning (for computer players): "shanten", -1 = complete
---------------------------------------------------------------------------

-- Standard hands: 8 - 2 x sets - partials - pair (sets + partials at most 4), best over all splits.
-- Worked out one group at a time (each suit, then the honours) and remembered by the group's tile
-- counts, so it's quick even for crowded one-suit hands (computer players call it a lot).
-- A group's result: best[pair][sets] = the most partials possible (pair 0/1, sets 0-4), -1 = impossible.
local groupMemo, memoSize = {}, 0

local function emptyBest()
    local b = { [0] = {}, [1] = {} }
    for p = 0, 1 do for m = 0, 4 do b[p][m] = -1 end end
    return b
end

local function groupBest(cnt, runs)
    local key = (runs and "s" or "h") .. table.concat(cnt, "")
    local hit = groupMemo[key]
    if hit then return hit end
    local best = emptyBest()
    local n = #cnt
    local function rec(i, sets, partials, pair)
        while i <= n and cnt[i] == 0 do i = i + 1 end
        if i > n then
            if sets <= 4 and partials > best[pair][sets] then best[pair][sets] = partials end
            return
        end
        if sets < 4 and cnt[i] >= 3 then
            cnt[i] = cnt[i] - 3 rec(i, sets + 1, partials, pair) cnt[i] = cnt[i] + 3
        end
        if runs and sets < 4 and i <= n - 2 and cnt[i + 1] > 0 and cnt[i + 2] > 0 then
            cnt[i], cnt[i + 1], cnt[i + 2] = cnt[i] - 1, cnt[i + 1] - 1, cnt[i + 2] - 1
            rec(i, sets + 1, partials, pair)
            cnt[i], cnt[i + 1], cnt[i + 2] = cnt[i] + 1, cnt[i + 1] + 1, cnt[i + 2] + 1
        end
        if cnt[i] >= 2 then
            if pair == 0 then cnt[i] = cnt[i] - 2 rec(i, sets, partials, 1) cnt[i] = cnt[i] + 2 end
            cnt[i] = cnt[i] - 2 rec(i, sets, partials + 1, pair) cnt[i] = cnt[i] + 2
        end
        if runs and i <= n - 1 and cnt[i + 1] > 0 then
            cnt[i], cnt[i + 1] = cnt[i] - 1, cnt[i + 1] - 1 rec(i, sets, partials + 1, pair) cnt[i], cnt[i + 1] = cnt[i] + 1, cnt[i + 1] + 1
        end
        if runs and i <= n - 2 and cnt[i + 2] > 0 then
            cnt[i], cnt[i + 2] = cnt[i] - 1, cnt[i + 2] - 1 rec(i, sets, partials + 1, pair) cnt[i], cnt[i + 2] = cnt[i] + 1, cnt[i + 2] + 1
        end
        cnt[i] = cnt[i] - 1 rec(i, sets, partials, pair) cnt[i] = cnt[i] + 1
    end
    rec(1, 0, 0, 0)
    if memoSize > 20000 then groupMemo, memoSize = {}, 0 end
    groupMemo[key], memoSize = best, memoSize + 1
    return best
end

local function standardShanten(c, exposedCount)
    local groups = {}
    for _, s in ipairs(MJ.SUITS) do
        local cnt = {}
        for n = 1, 9 do cnt[n] = c[s .. n] or 0 end
        table.insert(groups, groupBest(cnt, true))
    end
    local hon = {}
    for _, k in ipairs(MJ.WINDS) do table.insert(hon, c[k] or 0) end
    for _, k in ipairs(MJ.DRAGONS) do table.insert(hon, c[k] or 0) end
    table.insert(groups, groupBest(hon, false))
    -- combine the groups: total[pair][sets] = most partials
    local total = emptyBest()
    total[0][0] = 0
    for _, g in ipairs(groups) do
        local nextT = emptyBest()
        for p1 = 0, 1 do for m1 = 0, 4 do
            local base = total[p1][m1]
            if base >= 0 then
                for p2 = 0, 1 - p1 do for m2 = 0, 4 - m1 do
                    local add = g[p2][m2]
                    if add >= 0 and base + add > nextT[p1 + p2][m1 + m2] then nextT[p1 + p2][m1 + m2] = base + add end
                end end
            end
        end end
        total = nextT
    end
    local best = 8
    for p = 0, 1 do for m = 0, 4 - exposedCount do
        local partials = total[p][m]
        if partials >= 0 then
            local s = 8 - 2 * (m + exposedCount) - math.min(partials, 4 - m - exposedCount) - p
            if s < best then best = s end
        end
    end end
    return best
end

function MJ.shanten(concealed, exposedCount)
    exposedCount = exposedCount or 0
    local c = MJ.counts(concealed)
    local s = standardShanten(c, exposedCount)
    if exposedCount == 0 then
        local pairs_, kinds = 0, 0
        for _, n in pairs(c) do kinds = kinds + 1 if n >= 2 then pairs_ = pairs_ + 1 end end
        local seven = 6 - pairs_ + math.max(0, 7 - kinds)
        if seven < s then s = seven end
    end
    return s
end

-- The discard a computer player makes from 14 tiles: the one leaving the hand closest to winning,
-- then the one leaving the most useful draws, then isolated honours and terminals, then a safe tile
-- (`safe`: counts of tiles already discarded, worth more late in the hand).
function MJ.chooseDiscard(concealed, exposedCount, safe, random)
    local best, bestScore
    local tried = {}
    for i, t in ipairs(concealed) do
        if not tried[t] then
            tried[t] = true
            local rest = {}
            for j, u in ipairs(concealed) do if j ~= i then table.insert(rest, u) end end
            local sh = MJ.shanten(rest, exposedCount)
            local useful = 0
            if sh == 0 then useful = #MJ.waits(rest, exposedCount) end
            local c = MJ.counts(concealed)
            local isolated = (c[t] == 1) and not (MJ.step(t, -1) and c[MJ.step(t, -1)]) and not (MJ.step(t, 1) and c[MJ.step(t, 1)])
            local score = -sh * 100 + useful * 3 + (isolated and 2 or 0) + ((MJ.isHonour(t) or MJ.isTerminal(t)) and 1 or 0)
                + ((safe and safe[t]) or 0) * 2 + (random and random(10) / 100 or 0)
            if not bestScore or score > bestScore then best, bestScore = t, score end
        end
    end
    return best
end

-- Should a computer player claim `tile` for a set of `kind` ("pung", "kong" or a chow starting at `start`)?
-- Yes if the hand gets closer to winning (computer players always claim a win).
function MJ.wantsClaim(concealed, exposedCount, tile, kind, start)
    local before = MJ.shanten(concealed, exposedCount)
    local rest = { unpack(concealed) }
    local function take(t)
        for i, u in ipairs(rest) do if u == t then table.remove(rest, i) return true end end
        return false
    end
    if kind == "pung" then
        if not (take(tile) and take(tile)) then return false end
    elseif kind == "kong" then
        if not (take(tile) and take(tile) and take(tile)) then return false end
        return true
    else
        for k = 0, 2 do
            local t = MJ.step(start, k)
            if t ~= tile and not take(t) then return false end
        end
    end
    -- after claiming you discard one: the best you can do then
    local bestAfter = 99
    for i = 1, #rest do
        local r = {}
        for j, u in ipairs(rest) do if j ~= i then table.insert(r, u) end end
        local s = MJ.shanten(r, exposedCount + 1)
        if s < bestAfter then bestAfter = s end
    end
    return bestAfter < before
end

---------------------------------------------------------------------------
-- A table: four seats playing hands. Everything a hand does happens here (the server only times it,
-- talks to players and moves real money). Seats 1-4; seat winds follow the dealer.
--   t.phase: "waiting" (between hands), "turn" (t.turn holds 14 tiles and must discard, win or kong),
--   "claim" (a discard is waiting for claims), "rob" (an added kong waits for a robbing win), "done".
---------------------------------------------------------------------------

MJ.STAKE_POINTS = 1                       -- chips per fan point (the table's stake)

function MJ.newTable(opts)
    opts = opts or {}
    return { seats = {}, dealer = 1, round = 1, dealsThisRound = 0, handNo = 0, phase = "waiting", discardId = 0,
        stake = opts.stake or 1, chows = opts.chows ~= false, flowers = opts.flowers ~= false, log = {} }
end

-- a % n that is never negative: Kahlua's % keeps the sign of a ((-1) % 4 is -1 there, 3 in Lua 5.1)
function MJ.mod(a, n) return a - math.floor(a / n) * n end

local function nextSeat(i) return i % 4 + 1 end
MJ.nextSeat = nextSeat

-- Seat i's wind: 1 = East for the dealer, then South, West, North round the table.
function MJ.seatWind(t, i) return MJ.mod(i - t.dealer, 4) + 1 end

local function removeTile(list, tile)
    for i, u in ipairs(list) do if u == tile then table.remove(list, i) return true end end
    return false
end
MJ.removeTile = removeTile

local function countIn(list, tile)
    local n = 0
    for _, u in ipairs(list) do if u == tile then n = n + 1 end end
    return n
end

local function log(t, key, ...) table.insert(t.log, { key = key, args = { ... } }) end

-- Draws for `seat` from the front of the wall (or the back after a kong), setting bonus tiles aside
-- and replacing them from the back. Returns the tile, or nil if the wall is empty.
local function draw(t, seat, fromBack)
    local s = t.seats[seat]
    while #t.wall > 0 do
        local tile = fromBack and table.remove(t.wall, 1) or table.remove(t.wall)
        if MJ.isBonus(tile) then
            table.insert(s.flowers, tile)
            fromBack = true
        else
            table.insert(s.hand, tile)
            return tile
        end
    end
    return nil
end

-- A new hand: shuffle, deal 13 each (14 to the dealer), bonus tiles replaced. random(n) -> 1..n
function MJ.startHand(t, random)
    if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.mahjongStart(t) end
    t.handNo = t.handNo + 1
    t.wall = MJ.newWall(random)
    if not t.flowers then
        for i = #t.wall, 1, -1 do if MJ.isBonus(t.wall[i]) then table.remove(t.wall, i) end end
    end
    for _, s in ipairs(t.seats) do s.hand, s.exposed, s.flowers, s.discards = {}, {}, {}, {} end
    for round = 1, 13 do
        for k = 0, 3 do draw(t, (t.dealer - 1 + k) % 4 + 1) end
    end
    t.drawn = draw(t, t.dealer)
    for _, s in ipairs(t.seats) do MJ.sort(s.hand) end
    t.turn, t.phase, t.result, t.lastDiscard, t.afterKong, t.claimed = t.dealer, "turn", nil, nil, false, false
    t.claims = nil
    log(t, "MjHandStarts", t.handNo)
    return true
end

-- What the player whose turn it is may do besides discarding.
function MJ.turnOptions(t, seat)
    if t.phase ~= "turn" or t.turn ~= seat then return {} end
    if t.claimed then return { win = false, kongs = {} } end   -- just claimed a pung or chow: discard only
    local s = t.seats[seat]
    local opts = { win = MJ.isWin(s.hand, #s.exposed), kongs = {} }
    local c = MJ.counts(s.hand)
    for tile, n in pairs(c) do
        if n == 4 then table.insert(opts.kongs, { tile = tile, kind = "concealed" }) end
    end
    for _, set in ipairs(s.exposed) do
        if set.kind == "pung" and (c[set.tile] or 0) >= 1 then table.insert(opts.kongs, { tile = set.tile, kind = "added" }) end
    end
    return opts
end

-- Tiles everyone can see (discards, exposed sets): what a careful player counts as gone.
function MJ.visible(t)
    local seen = {}
    for _, s in ipairs(t.seats) do
        for _, d in ipairs(s.discards or {}) do seen[d] = (seen[d] or 0) + 1 end
        for _, set in ipairs(s.exposed or {}) do
            if set.kind == "chow" then
                for k = 0, 2 do local u = MJ.step(set.tile, k) seen[u] = (seen[u] or 0) + 1 end
            else
                seen[set.tile] = (seen[set.tile] or 0) + (set.kind == "kong" and 4 or 3)
            end
        end
    end
    return seen
end

-- What each other seat could claim on the discard: { [seat] = { win, pung, kong, chows = { starts } } }
function MJ.claimOptions(t)
    local d = t.lastDiscard
    local out = {}
    for seat, s in ipairs(t.seats) do
        if seat ~= d.seat then
            local o = { chows = {} }
            local test = { unpack(s.hand) }
            table.insert(test, d.tile)
            o.win = MJ.isWin(test, #s.exposed)
            local n = countIn(s.hand, d.tile)
            o.pung = n >= 2
            o.kong = n >= 3 and #t.wall > 0
            if t.chows and seat == nextSeat(d.seat) and MJ.isSuit(d.tile) then
                for start = -2, 0 do
                    local first = MJ.step(d.tile, start)
                    if first and MJ.step(first, 2) then
                        local ok = true
                        for k = 0, 2 do
                            local u = MJ.step(first, k)
                            if u ~= d.tile and countIn(s.hand, u) < 1 then ok = false end
                        end
                        if ok then table.insert(o.chows, first) end
                    end
                end
            end
            if o.win or o.pung or o.kong or #o.chows > 0 then out[seat] = o end
        end
    end
    return out
end

-- The player whose turn it is throws a tile; others may claim it.
function MJ.discard(t, seat, tile)
    if t.phase ~= "turn" or t.turn ~= seat then return false, "IGUI_KnoxGamble_Mj_NotYourTurn" end
    local s = t.seats[seat]
    if not removeTile(s.hand, tile) then return false, "IGUI_KnoxGamble_Mj_NoSuchTile" end
    MJ.sort(s.hand)
    table.insert(s.discards, tile)
    t.discardId = t.discardId + 1
    t.lastDiscard = { tile = tile, seat = seat, id = t.discardId }
    t.drawn, t.afterKong = nil, false
    t.phase = "claim"
    t.options = MJ.claimOptions(t)
    log(t, "MjDiscards", s.name, tile)
    return true
end

local function settle(t, winner, from, selfDrawn, kongWin, robbed)
    local s = t.seats[winner]
    local fan, reasons, limit = MJ.score({ concealed = s.hand, exposed = s.exposed, selfDrawn = selfDrawn, kongWin = kongWin,
        seat = MJ.seatWind(t, winner), round = t.round, flowers = s.flowers, chows = t.chows })
    local points = t.stake * fan
    local payments, total = {}, 0
    local function pay(seat, amount)
        local p = t.seats[seat]
        local paid = math.max(0, math.min(p.stack, amount))      -- can't cover: pays what they have
        p.stack = p.stack - paid
        total = total + paid
        payments[seat] = paid
    end
    if from then
        pay(from, 3 * points)
    else
        for seat = 1, 4 do if seat ~= winner then pay(seat, points) end end
    end
    if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.mahjongPayments(t,winner,payments) end
    s.stack = s.stack + total
    t.result = { winner = winner, from = from, selfDrawn = selfDrawn or nil, robbed = robbed or nil, fan = fan, limit = limit or nil,
        reasons = reasons, payments = payments, total = total, hand = { unpack(s.hand) } }
    t.phase = "done"
    log(t, from and "MjWinsOff" or "MjWinsSelf", s.name, tostring(fan), from and t.seats[from].name or "")
    -- the deal: stays with a winning dealer, otherwise moves on; the round wind turns after a full circle
    if winner ~= t.dealer then
        t.dealer = nextSeat(t.dealer)
        t.dealsThisRound = t.dealsThisRound + 1
        if t.dealsThisRound >= 4 then t.dealsThisRound, t.round = 0, t.round % 4 + 1 end
    end
    return t.result
end

local function exhausted(t)
    t.result = { draw = true, payments = {}, total = 0 }
    t.phase = "done"
    log(t, "MjWallEmpty")
    return t.result
end

-- The player whose turn it is wins on the tile they drew (a kong replacement counts extra).
function MJ.selfWin(t, seat)
    local s = t.seats[seat]
    if t.phase ~= "turn" or t.turn ~= seat or t.claimed or not MJ.isWin(s.hand, #s.exposed) then return false end
    settle(t, seat, nil, true, t.afterKong)
    return true
end

-- Next player draws (the discard wasn't claimed). The wall running dry ends the hand as a draw.
local function nextTurn(t, seat)
    t.turn = seat
    local tile = draw(t, seat)
    if not tile then return exhausted(t) end
    t.drawn, t.claimed = tile, false
    t.phase = "turn"
end

-- A kong (claimed, concealed or added): exposed set, then a replacement tile from the back.
local function finishKong(t, seat)
    local tile = draw(t, seat, true)
    if not tile then return exhausted(t) end
    t.drawn, t.afterKong, t.turn, t.phase, t.claimed = tile, true, seat, "turn", false
end

function MJ.declareKong(t, seat, tile)
    if t.phase ~= "turn" or t.turn ~= seat or t.claimed then return false end
    local s = t.seats[seat]
    if countIn(s.hand, tile) == 4 then
        for _ = 1, 4 do removeTile(s.hand, tile) end
        table.insert(s.exposed, { kind = "kong", tile = tile, concealed = true })
        log(t, "MjKong", s.name, tile)
        finishKong(t, seat)
        return true
    end
    for _, set in ipairs(s.exposed) do
        if set.kind == "pung" and set.tile == tile and countIn(s.hand, tile) >= 1 then
            -- an added kong: anyone who wins on that tile may rob it first
            removeTile(s.hand, tile)
            t.pendingKong = { seat = seat, tile = tile, set = set }
            t.discardId = t.discardId + 1
            t.lastDiscard = { tile = tile, seat = seat, id = t.discardId, robbing = true }
            t.options = {}
            for other, o in pairs(MJ.claimOptions(t)) do
                if o.win then t.options[other] = { win = true, chows = {} } end
            end
            t.phase = "rob"
            return true
        end
    end
    return false
end

-- After the claim window: claims[seat] = { kind = "win" | "pung" | "kong" | "chow", start = tile }.
-- One winner (the nearest after the discarder); then pung/kong; then the next player's chow.
function MJ.resolveClaims(t, claims)
    local d = t.lastDiscard
    if t.phase ~= "claim" and t.phase ~= "rob" then return end
    local order = {}
    for k = 1, 3 do table.insert(order, (d.seat - 1 + k) % 4 + 1) end
    local function legal(seat, kind)
        local o = t.options and t.options[seat]
        return o and (kind == "chow" and #o.chows > 0 or o[kind])
    end
    for _, seat in ipairs(order) do
        local c = claims[seat]
        if c and c.kind == "win" and legal(seat, "win") then
            local s = t.seats[seat]
            table.insert(s.hand, d.tile)
            MJ.sort(s.hand)
            if t.phase == "rob" then
                t.pendingKong = nil                     -- the robbed kong stays a pung
                return settle(t, seat, d.seat, false, false, true)
            end
            removeTile(t.seats[d.seat].discards, d.tile)
            return settle(t, seat, d.seat, false, false)
        end
    end
    if t.phase == "rob" then
        -- nobody robbed it: the kong stands
        local pk = t.pendingKong
        t.pendingKong = nil
        pk.set.kind = "kong"
        log(t, "MjKong", t.seats[pk.seat].name, pk.tile)
        return finishKong(t, pk.seat)
    end
    for _, seat in ipairs(order) do
        local c = claims[seat]
        if c and (c.kind == "pung" or c.kind == "kong") and legal(seat, c.kind) then
            local s = t.seats[seat]
            local take = c.kind == "kong" and 3 or 2
            for _ = 1, take do removeTile(s.hand, d.tile) end
            removeTile(t.seats[d.seat].discards, d.tile)
            table.insert(s.exposed, { kind = c.kind, tile = d.tile, from = d.seat })
            log(t, c.kind == "kong" and "MjKong" or "MjPung", s.name, d.tile)
            if c.kind == "kong" then return finishKong(t, seat) end
            t.turn, t.phase, t.drawn, t.claimed = seat, "turn", nil, true
            return
        end
    end
    local nx = nextSeat(d.seat)
    local c = claims[nx]
    if c and c.kind == "chow" and legal(nx, "chow") then
        local valid = false
        for _, st in ipairs(t.options[nx].chows) do if st == c.start then valid = true end end
        if valid then
            local s = t.seats[nx]
            for k = 0, 2 do
                local u = MJ.step(c.start, k)
                if u ~= d.tile then removeTile(s.hand, u) end
            end
            removeTile(t.seats[d.seat].discards, d.tile)
            table.insert(s.exposed, { kind = "chow", tile = c.start, from = d.seat })
            log(t, "MjChow", s.name, c.start)
            t.turn, t.phase, t.drawn, t.claimed = nx, "turn", nil, true
            return
        end
    end
    return nextTurn(t, nx)
end

-- A computer player's move on its turn: win, a kong that doesn't hurt, else the best discard.
function MJ.aiTurn(t, seat, random)
    local s = t.seats[seat]
    local opts = MJ.turnOptions(t, seat)
    if opts.win then return { kind = "win" } end
    for _, k in ipairs(opts.kongs) do
        local rest = { unpack(s.hand) }
        for _ = 1, (k.kind == "concealed" and 4 or 1) do removeTile(rest, k.tile) end
        if MJ.shanten(rest, #s.exposed + 1) <= MJ.shanten(s.hand, #s.exposed) and #t.wall > 0 then return { kind = "kong", tile = k.tile } end
    end
    local seen = MJ.visible(t)
    -- careful late in the hand, or when someone shows three sets: prefer tiles already out
    local danger = #t.wall < 40
    for i, other in ipairs(t.seats) do if i ~= seat and #other.exposed >= 3 then danger = true end end
    return { kind = "discard", tile = MJ.chooseDiscard(s.hand, #s.exposed, danger and seen or nil, random) }
end

-- A computer player's claim on the current discard (nil = pass).
function MJ.aiClaim(t, seat)
    local o = t.options and t.options[seat]
    if not o then return nil end
    if o.win then return { kind = "win" } end
    if t.phase == "rob" then return nil end
    local s = t.seats[seat]
    local tile = t.lastDiscard.tile
    if o.kong and MJ.wantsClaim(s.hand, #s.exposed, tile, "pung") then return { kind = "kong" } end
    if o.pung and MJ.wantsClaim(s.hand, #s.exposed, tile, "pung") then return { kind = "pung" } end
    for _, start in ipairs(o.chows or {}) do
        if MJ.wantsClaim(s.hand, #s.exposed, tile, "chow", start) then return { kind = "chow", start = start } end
    end
    return nil
end

-- Loot: a Mahjong Set wherever the game spawns a Checker Board (homes, toy and game shelves...), a bit
-- rarer. Item lists are flat { name, weight, ... } under `items`; each list is changed once.
MJ.SET_ITEM = "KnoxGamble.MahjongSet"
MJ.LOOT_SHARE = 0.6
local lootDone = {}
function MJ.addLoot(roots)
    local added, seen = 0, {}
    local function fix(items)
        if lootDone[items] then return end
        local found
        for i = 1, #items - 1 do
            if (items[i] == "CheckerBoard" or items[i] == "Base.CheckerBoard") and type(items[i + 1]) == "number" then found = items[i + 1] end
        end
        if found then
            lootDone[items] = true
            table.insert(items, MJ.SET_ITEM)
            table.insert(items, found * MJ.LOOT_SHARE)
            added = added + 1
        end
    end
    local function walk(t, depth)
        if type(t) ~= "table" or seen[t] or depth > 16 then return end
        seen[t] = true
        if type(t.items) == "table" then fix(t.items) end
        for _, v in pairs(t) do if type(v) == "table" then walk(v, depth + 1) end end
    end
    for _, r in ipairs(roots) do walk(r, 0) end
    return added
end
