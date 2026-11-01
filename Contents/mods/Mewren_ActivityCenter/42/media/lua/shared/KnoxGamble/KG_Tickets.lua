-- Knox Gamble: scratch tickets (shared rules, no game objects, so it can be tested offline).
-- Four ticket types, each with its own odds. A ticket is 9 boxes of amounts; three of the same
-- amount wins that amount. The server picks the result first (prize or nothing), then fills the
-- boxes to match. See docs/plan-scratch-tickets.md.

KnoxGamble = KnoxGamble or {}
local KG = KnoxGamble
KG.Tickets = KG.Tickets or {}
local TK = KG.Tickets

TK.TYPES = { "lucky", "sevens", "gold", "jackpot" }
-- prizes: { amount, chance in 100,000 }, smallest first (the last one is the top prize)
TK.INFO = {
    lucky = { item = "KnoxGamble.TicketLucky", scratched = "KnoxGamble.TicketLuckyScratched", share = 50,
        name = "IGUI_KnoxGamble_Ticket_Lucky",
        prizes = { { 1, 10000 }, { 2, 7000 }, { 5, 5000 }, { 10, 3000 }, { 20, 1800 }, { 50, 800 }, { 100, 300 }, { 500, 100 } } },
    sevens = { item = "KnoxGamble.TicketSevens", scratched = "KnoxGamble.TicketSevensScratched", share = 30,
        name = "IGUI_KnoxGamble_Ticket_Sevens",
        prizes = { { 2, 10000 }, { 5, 7000 }, { 10, 4000 }, { 20, 2500 }, { 50, 1000 }, { 100, 400 }, { 200, 150 }, { 1000, 50 } } },
    gold = { item = "KnoxGamble.TicketGold", scratched = "KnoxGamble.TicketGoldScratched", share = 15,
        name = "IGUI_KnoxGamble_Ticket_Gold",
        prizes = { { 5, 10000 }, { 10, 6000 }, { 20, 3000 }, { 50, 1500 }, { 100, 600 }, { 500, 100 }, { 1000, 30 }, { 5000, 5 } } },
    jackpot = { item = "KnoxGamble.TicketJackpot", scratched = "KnoxGamble.TicketJackpotScratched", share = 5,
        name = "IGUI_KnoxGamble_Ticket_Jackpot",
        prizes = { { 10, 10000 }, { 20, 6000 }, { 50, 3000 }, { 100, 1200 }, { 500, 200 }, { 1000, 50 }, { 10000, 5 } } },
}
TK.ODDS_OUT_OF = 100000
TK.VANILLA = "Base.ScratchTicket"
TK.VANILLA_WINNER = "Base.ScratchTicket_Winner"
TK.RECEIPT = "KnoxGamble.PrizeClaim"
TK.VANILLA_WINNER_MAX = 20             -- an old (vanilla) winning ticket pays $1-$20
TK.GAS_ROOMS = { gasstore = true, fossoil = true, gas2go = true }
TK.REACH = 2.5                          -- tiles from the register

-- Sandbox (KG.applySandbox sets these)
TK.enabled = true
TK.prizeScale = 1
TK.secondChance = 10                    -- losing tickets traded for a free Lucky Scratch (0 = off)

-- How many losing tickets this player trades for one free ticket (a Knox Rewards tier may lower it:
-- the server knows the player's tier, the client its last copy of it).
function TK.losersNeeded(player)
    local RW = KG.Rewards
    if RW and RW.needFor then return RW.needFor(player) end
    return TK.secondChance
end

-- The second chance code printed on a losing ticket (from its ticket id).
function TK.code(id) return "KX-" .. tostring(id or "") end

-- What an item is: { type = "lucky"..., scratched = bool } for ours, { vanilla = "ticket" | "winner" },
-- { receipt = true }, or nil.
local BY_ITEM = {}
for _, t in ipairs(TK.TYPES) do
    BY_ITEM[TK.INFO[t].item] = { type = t, scratched = false }
    BY_ITEM[TK.INFO[t].scratched] = { type = t, scratched = true }
end
BY_ITEM[TK.VANILLA] = { vanilla = "ticket" }
BY_ITEM[TK.VANILLA_WINNER] = { vanilla = "winner" }
-- Retired receipt item ID is kept only in item scripts for old-save compatibility.
function TK.kindOf(fullType) return BY_ITEM[fullType] end

-- A type for a vanilla ticket, by the spawn mix. random(n) -> 1..n
function TK.pickType(random)
    local r = random(100)
    for _, t in ipairs(TK.TYPES) do
        r = r - TK.INFO[t].share
        if r <= 0 then return t end
    end
    return TK.TYPES[1]
end

-- The prize tier (index into prizes) this ticket wins, or nil.
function TK.roll(typeName, random)
    local r = random(TK.ODDS_OUT_OF)
    for i, p in ipairs(TK.INFO[typeName].prizes) do
        r = r - p[2]
        if r <= 0 then return i end
    end
    return nil
end

-- The amounts shown on a ticket of this type, by tier, with the prize scale: at least $1 and
-- always increasing (two tiers never show the same amount).
function TK.amounts(typeName, scale)
    scale = tonumber(scale) or 1
    local out = {}
    for i, p in ipairs(TK.INFO[typeName].prizes) do
        local a = math.max(1, math.floor(p[1] * scale + 0.5))
        if i > 1 and a <= out[i - 1] then a = out[i - 1] + 1 end
        out[i] = a
    end
    return out
end

local function shuffle(list, random)
    for i = #list, 2, -1 do
        local j = random(i)
        list[i], list[j] = list[j], list[i]
    end
    return list
end

-- The 9 boxes as tier indices. Winner (tier w): w three times, the other 6 from the other tiers
-- with no triple and at most one pair. Loser: no tier three times, one or two pairs (a ticket with
-- few tiers needs more pairs to fill 9 boxes).
function TK.grid(typeName, tier, random)
    local n = #TK.INFO[typeName].prizes
    local boxes = {}
    if tier then
        boxes = { tier, tier, tier }
        local others = {}
        for i = 1, n do if i ~= tier then table.insert(others, i) end end
        shuffle(others, random)
        local pair = random(2) == 1
        local distinct = pair and 5 or 6
        for k = 1, distinct do table.insert(boxes, others[k]) end
        if pair then table.insert(boxes, others[1]) end
    else
        local pmin = math.max(1, 9 - n)
        local paired = pmin + random(2) - 1
        local all = {}
        for i = 1, n do table.insert(all, i) end
        shuffle(all, random)
        for k = 1, 9 - paired do table.insert(boxes, all[k]) end
        for k = 1, paired do table.insert(boxes, all[k]) end
    end
    return shuffle(boxes, random)
end

-- The tier showing three or more times (nil if none), and how many tiers do.
function TK.winnerOf(boxes)
    local counts, found, triples = {}, nil, 0
    for _, b in ipairs(boxes) do counts[b] = (counts[b] or 0) + 1 end
    for b, c in pairs(counts) do
        if c >= 3 then found, triples = b, triples + 1 end
    end
    return found, triples
end

-- One whole ticket: { type, grid = 9 amounts, prize (0 = no win) }.
function TK.newTicket(typeName, random)
    local tier = TK.roll(typeName, random)
    local amounts = TK.amounts(typeName, TK.prizeScale)
    local tiers = TK.grid(typeName, tier, random)
    local grid = {}
    for i, t in ipairs(tiers) do grid[i] = amounts[t] end
    return { type = typeName, grid = grid, prize = tier and amounts[tier] or 0, tiers = tiers }
end

function TK.topPrize(typeName)
    local amounts = TK.amounts(typeName, TK.prizeScale)
    return amounts[#amounts]
end

-- A big win: claimed at the register and paid later.


-- Gas station registers --------------------------------------------------------------------

local function roomName(square)
    local ok, name = pcall(function()
        local room = square:getRoom()
        if room then return room:getName() end
        local def = square:getRoomDef()
        return def and def:getName()
    end)
    return ok and name or nil
end

-- The cash register on this square, if the square is inside a gas station; else nil.
function TK.registerOn(square)
    if not square then return nil end
    local name = roomName(square)
    if not name or not TK.GAS_ROOMS[string.lower(tostring(name))] then return nil end
    local ok, found = pcall(function()
        local objects = square:getObjects()
        for i = 0, objects:size() - 1 do
            local object = objects:get(i)
            if object.getContainerByType and object:getContainerByType("cashregister") then return object end
        end
        return nil
    end)
    return ok and found or nil
end

-- Loot: every unscratched vanilla ScratchTicket entry (weight w) becomes our four tickets with
-- w x their share (same total). Item lists are flat { name, weight, ... } under `items`;
-- tables are shared between lists, so each is visited once. Returns how many entries changed.


-- Hide the game's own "Scratch" right-click option (it would waste a ticket): its recipe test is
-- looked up by this Lua name, so it must say no before the game first asks.
function TK.hideVanillaScratch()
    pcall(function()
        if type(RecipeCodeOnTest) == "table" then RecipeCodeOnTest.scratchTicket = function() return false end end
    end)
end
TK.hideVanillaScratch()
if Events then
    for _, event in ipairs({ "OnGameBoot", "OnGameStart", "OnServerStarted" }) do
        if Events[event] then Events[event].Add(TK.hideVanillaScratch) end
    end
end





function TK.isClaim() return false end
