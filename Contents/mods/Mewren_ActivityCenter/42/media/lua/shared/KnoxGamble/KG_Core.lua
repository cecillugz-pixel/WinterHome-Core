-- Knox Gamble: shared rules and settings (no game objects here, so it can be tested offline).

KnoxGamble = KnoxGamble or {}
local KG = KnoxGamble

KG.MODULE = "KnoxGamble"          -- network command module name
KG.VERSION = "Mewren 0.8.57-integration"

-- Text ----------------------------------------------------------------------
-- Every player-facing string is a key in media/lua/shared/Translate/<language>/IG_UI.json
-- (IGUI_KnoxGamble_*), with %1, %2... for values, so the mod can be translated with one folder.
-- KG.T(key, ...): the text now, in this game's language (for windows and menus).
-- KG.M(key, ...): a message to send to a player: their game turns it into their own language
--   (the server never sends finished English). Arguments can be messages too.
-- KG.text(v): a message (or plain text) as text. KG.resolve(t): every message inside t, as text.

function KG.text(v)
    if type(v) == "table" and v._t then
        local args = {}
        local n = v._n or 0
        for i = 1, n do args[i] = KG.text(v._a and v._a[i]) end
        return KG.T(v._t, unpack(args, 1, n))
    end
    return v
end

function KG.T(key, ...)
    local n = select("#", ...)
    local args = { ... }
    for i = 1, n do
        local a = KG.text(args[i])
        args[i] = a == nil and "" or tostring(a)
    end
    if not getText then return key end
    return getText(key, unpack(args, 1, n))
end

function KG.M(key, ...)
    return { _t = key, _a = { ... }, _n = select("#", ...) }
end

function KG.resolve(t)
    if type(t) ~= "table" then return t end
    for k, v in pairs(t) do
        if type(v) == "table" then
            if v._t then t[k] = KG.text(v) else KG.resolve(v) end
        end
    end
    return t
end

-- Settings ------------------------------------------------------------------
KG.minBet = 1
KG.maxBet = 100000                -- cash is heavy ($100 bundle = 0.5), so big bets need vehicles or carry perks
KG.betSteps = { 1, 5, 25, 100 }
KG.blackjackPays = 1.5            -- 3:2, rounded down to whole dollars
KG.dealerStandsSoft17 = true      -- dealer stands on every 17
KG.uiScale = 1                    -- extra size for the table window (on top of screen-size scaling)
KG.reshuffleBelow = 15            -- reshuffle the deck when fewer cards are left
KG.seatReach = 2                  -- chair must be within this many tiles of the deck (long tables)
KG.seatDrift = 0.6                -- moving further than this from your seat counts as standing up
KG.cash = { ["Base.MoneyBundle"] = 100, ["Base.Money"] = 1,
    ["KnoxGamble.Plaque10000"] = 10000, ["KnoxGamble.Plaque1000"] = 1000 }
KG.cashWeight = { ["Base.MoneyBundle"] = 0.5, ["Base.Money"] = 0.01,
    ["KnoxGamble.Plaque10000"] = 0.01, ["KnoxGamble.Plaque1000"] = 0.01 }
-- Casino plaques, biggest first: how winnings too heavy to carry as cash are paid.
KG.plaques = { { "KnoxGamble.Plaque10000", 10000 }, { "KnoxGamble.Plaque1000", 1000 } }
KG.funStack = 1000                -- chips you start with when playing for fun
KG.sounds = true                  -- card and chip sounds (UI volume, only you hear them)
KG.animations = true              -- cards slide and flip, chips move to the pot and the winner
KG.deckItem = "Base.CardDeck"
-- Mood while playing (per in-game minute) and on results.
KG.boredomPerMinute = 1.5         -- 0-100 scale
KG.unhappyPerMinute = 0.3         -- 0-100 scale
KG.winCheer = 3                   -- unhappiness removed on a win (blackjack: double)
KG.bigLoss = 50                   -- losing at least this much adds stress
KG.bigLossStress = 0.05           -- 0-1 scale

-- Cards ---------------------------------------------------------------------
KG.RANKS = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
KG.SUITS = { "S", "H", "D", "C" }

function KG.newDeck()
    local deck = {}
    for _, suit in ipairs(KG.SUITS) do
        for _, rank in ipairs(KG.RANKS) do table.insert(deck, rank .. suit) end
    end
    return deck
end

-- Fisher-Yates with the given random function (random(n) -> 1..n).
function KG.shuffle(deck, random)
    for i = #deck, 2, -1 do
        local j = random(i)
        deck[i], deck[j] = deck[j], deck[i]
    end
    return deck
end

function KG.rankOf(card) return string.sub(card, 1, -2) end
function KG.suitOf(card) return string.sub(card, -1) end

-- Blackjack value: total, and whether it's soft (an ace counted as 11).
function KG.handValue(cards)
    local total, aces = 0, 0
    for _, card in ipairs(cards) do
        local rank = KG.rankOf(card)
        if rank == "A" then
            total, aces = total + 11, aces + 1
        elseif rank == "J" or rank == "Q" or rank == "K" then
            total = total + 10
        else
            total = total + tonumber(rank)
        end
    end
    while total > 21 and aces > 0 do
        total, aces = total - 10, aces - 1
    end
    return total, aces > 0
end

function KG.isBlackjack(cards)
    return #cards == 2 and KG.handValue(cards) == 21
end

-- Should the dealer draw another card?
function KG.dealerShouldHit(cards)
    local total, soft = KG.handValue(cards)
    if total < 17 then return true end
    if total == 17 and soft and not KG.dealerStandsSoft17 then return true end
    return false
end

-- Settles a finished hand. Returns outcome ("blackjack", "win", "push",
-- "lose", "bust") and the amount returned to the player (stake included).
function KG.settle(playerCards, dealerCards, bet)
    local p = KG.handValue(playerCards)
    local d = KG.handValue(dealerCards)
    local pBJ, dBJ = KG.isBlackjack(playerCards), KG.isBlackjack(dealerCards)
    if p > 21 then return "bust", 0 end
    if pBJ and dBJ then return "push", bet end
    if pBJ then return "blackjack", bet + math.floor(bet * KG.blackjackPays) end
    if dBJ then return "lose", 0 end
    if d > 21 or p > d then return "win", bet * 2 end
    if p == d then return "push", bet end
    return "lose", 0
end

-- Cash: how to pay `amount` dollars in bills (bundles first).
function KG.billsFor(amount)
    local bundles = math.floor(amount / 100)
    return { ["Base.MoneyBundle"] = bundles, ["Base.Money"] = amount - bundles * 100 }
end

-- Numeric grouping; each UI labels its own currency or chip balance.
function KG.money(n)
    local text = tostring(math.floor(n or 0))
    local sign = ""
    if string.sub(text, 1, 1) == "-" then sign, text = "-", string.sub(text, 2) end
    while true do
        local grouped, count = string.gsub(text, "^(%d+)(%d%d%d)", "%1,%2")
        text = grouped
        if count == 0 then break end
    end
    return sign .. text
end

-- The 3 x 2 poker table (furniture, tiles knoxgamble_casino_01_16..39; see build_roulette_tiles.py):
-- 6 tiles per facing in S, E, N, W order, each facing row by row from the north-west tile.
-- S/N run 3 east-west x 2; E/W 2 x 3. Every tile resolves to the table's north-west tile, the
-- anchor: one table, one key, whichever tile you click. ---------------------------------------
KG.POKER_SHEET = "knoxgamble_casino_01_"
KG.POKER_FIRST = 16
KG.POKER_TILES = {}
do
    local index = KG.POKER_FIRST
    for _, f in ipairs({ { "S", 3, 2 }, { "E", 2, 3 }, { "N", 3, 2 }, { "W", 2, 3 } }) do
        for gy = 0, f[3] - 1 do
            for gx = 0, f[2] - 1 do
                KG.POKER_TILES[index] = { face = f[1], gx = gx, gy = gy, nx = f[2], ny = f[3] }
                index = index + 1
            end
        end
    end
end

-- The poker-table tile on a square (the first one, if a debug brush stacked two), or nil.
function KG.pokerTileOn(square)
    if not square then return nil end
    local ok, found = pcall(function()
        local objects = square:getObjects()
        for i = 0, objects:size() - 1 do
            local sprite = objects:get(i):getSprite()
            local name = sprite and sprite:getName()
            if name and string.sub(name, 1, #KG.POKER_SHEET) == KG.POKER_SHEET then
                local tile = KG.POKER_TILES[tonumber(string.sub(name, #KG.POKER_SHEET + 1))]
                if tile then return tile end
            end
        end
        return nil
    end)
    return ok and found or nil
end

-- The whole table a square belongs to: { x, y, z (anchor), nx, ny, face }, or nil. Only a whole
-- table counts: all its tiles in place with the same facing.
function KG.pokerTableAt(square)
    local tile = KG.pokerTileOn(square)
    if not tile then return nil end
    local t = { x = square:getX() - tile.gx, y = square:getY() - tile.gy, z = square:getZ(), nx = tile.nx, ny = tile.ny, face = tile.face }
    local cell = getCell()
    for gy = 0, t.ny - 1 do
        for gx = 0, t.nx - 1 do
            local other = KG.pokerTileOn(cell:getGridSquare(t.x + gx, t.y + gy, t.z))
            if not other or other.face ~= t.face or other.gx ~= gx or other.gy ~= gy then return nil end
        end
    end
    return t
end

-- Each square of a table, for looking for a deck on it.
function KG.pokerTableSquares(t)
    local out, cell = {}, getCell()
    for gy = 0, t.ny - 1 do
        for gx = 0, t.nx - 1 do table.insert(out, cell:getGridSquare(t.x + gx, t.y + gy, t.z)) end
    end
    return out
end

-- How far a point is from the table's footprint (0 inside it), in tiles, each way.
function KG.pokerTableDistance(t, px, py)
    local dx = math.max(t.x - px, 0, px - (t.x + t.nx))
    local dy = math.max(t.y - py, 0, py - (t.y + t.ny))
    return dx, dy
end

-- A deck of cards anywhere on the player (bags included).
function KG.carriesDeck(player)
    local ok, has = pcall(function() return player:getInventory():containsTypeRecurse(KG.deckItem) end)
    return ok and has == true
end

-- Server settings (sandbox options). Read fresh: an admin can change them on a running server and
-- the game sends no event, so KG.applySandbox() runs before every command (both sides).
local function sandbox() return (SandboxVars and SandboxVars.KnoxGamble) or {} end
local function clampNum(v, lo, hi, default)
    v = tonumber(v)
    if v == nil then return default end
    return math.max(lo, math.min(hi, v))
end

-- Cash games allowed on this server? (Refunds and payouts never check this.)
function KG.cashAllowed() return true end

function KG.applySandbox()
    local v = sandbox()
    KG.maxBet = math.floor(clampNum(v.MaxBet, 1, 100000, 100000))
    KG.blackjackPays = tonumber(v.BlackjackPays) == 2 and 1.2 or 1.5          -- 1 = 3:2, 2 = 6:5
    local mood = clampNum(v.MoodEffects, 0, 3, 1)
    KG.boredomPerMinute, KG.unhappyPerMinute = 1.5 * mood, 0.3 * mood
    KG.winCheer, KG.bigLossStress = 3 * mood, 0.05 * mood
    local SL = KG.Slots
    if SL and SL.BETS then
        SL.NEEDS_POWER = v.SlotsNeedPower ~= false
        SL.MAX_BET = math.floor(math.min(clampNum(v.SlotMaxBet, 1, 100000, 1000), KG.maxBet))
        SL.FULL_JACKPOT_BET = math.min(100, SL.MAX_BET)
        -- the starting jackpot is house money, won about once in 10,648 pulls: capped so the
        -- machine still keeps a little of what goes in (at most ~2.8% back on top of ~93%)
        SL.JACKPOT_SEED = math.floor(math.min(clampNum(v.SlotJackpotStart, 0, 100000, 500), 300 * SL.FULL_JACKPOT_BET))
    end
    local PS = KG.PokerServer
    if PS then PS.TURN_SECONDS = math.floor(clampNum(v.HoldemTurnSeconds, 15, 300, 40)) end
    local TK = KG.Tickets
    if TK then
        TK.enabled = v.ScratchTickets ~= false
        TK.prizeScale = clampNum(v.ScratchPrizeScale, 0.1, 10, 1)


        -- 1 or 2 would re-roll losers almost for free (a loser worth ~$8 at 1): at least 3, or 0 = off
        local need = math.floor(clampNum(v.SecondChanceTickets, 0, 100, 10))
        TK.secondChance = need > 0 and math.max(3, need) or 0
    end
    if KG.Rewards then KG.Rewards.apply(v, clampNum) end
    if KG.PrizeWheel then KG.PrizeWheel.apply(v, clampNum) end
    if KG.Craps and KG.Craps.apply then KG.Craps.apply(v, clampNum) end
    if KG.Mahjong then KG.Mahjong.MAX_FAN = math.floor(clampNum(v.MahjongMaxFan, 8, 30, 10)) end
    local MS = KG.MahjongServer
    if MS then
        MS.MAX_STAKE = math.floor(clampNum(v.MahjongMaxStake, 1, 1000, 50))
        MS.TURN_SECONDS = math.floor(clampNum(v.MahjongTurnSeconds, 10, 120, 20))
        MS.HINTS = v.MahjongHints ~= false
    end
end
for _, event in ipairs({ "OnGameStart", "OnServerStarted" }) do
    if Events and Events[event] then Events[event].Add(KG.applySandbox) end
end
