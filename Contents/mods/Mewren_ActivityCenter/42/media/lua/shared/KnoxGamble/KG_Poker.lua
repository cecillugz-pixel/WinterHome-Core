-- Knox Gamble: No-Limit Texas Hold'em rules, hand ranking and computer players.
-- Pure rules (no game objects), so it runs on the server and in offline tests.
-- Randomness comes in as random(n) -> 1..n.

require "KnoxGamble/KG_Core"

local KG = KnoxGamble
KG.Poker = KG.Poker or {}
local P = KG.Poker

P.MAX_SEATS = 6
P.BLINDS = { { 1, 2 }, { 5, 10 }, { 25, 50 } }
P.BUYIN_BB = 100                     -- default buy-in: 100 big blinds
P.SIMULATIONS = 120                  -- computer players' look-ahead per decision

---------------------------------------------------------------------------
-- Hand ranking
---------------------------------------------------------------------------

local VALUE = { A = 14, K = 13, Q = 12, J = 11 }
local function valueOf(card)
    local rank = KG.rankOf(card)
    return VALUE[rank] or tonumber(rank)
end

local CATEGORY = { KG.M("IGUI_KnoxGamble_Poker_HighCard"), KG.M("IGUI_KnoxGamble_Poker_Pair"), KG.M("IGUI_KnoxGamble_Poker_TwoPair"), KG.M("IGUI_KnoxGamble_Poker_ThreeOfKind"), KG.M("IGUI_KnoxGamble_Poker_Straight"), KG.M("IGUI_KnoxGamble_Poker_Flush"), KG.M("IGUI_KnoxGamble_Poker_FullHouse"),
    KG.M("IGUI_KnoxGamble_Poker_FourOfKind"), KG.M("IGUI_KnoxGamble_Poker_StraightFlush") }
local RANK_NAME = { [14] = KG.M("IGUI_KnoxGamble_Poker_Aces"), [13] = KG.M("IGUI_KnoxGamble_Poker_Kings"), [12] = KG.M("IGUI_KnoxGamble_Poker_Queens"), [11] = KG.M("IGUI_KnoxGamble_Poker_Jacks"), [10] = KG.M("IGUI_KnoxGamble_Poker_Tens"), [9] = KG.M("IGUI_KnoxGamble_Poker_Nines"),
    [8] = KG.M("IGUI_KnoxGamble_Poker_Eights"), [7] = KG.M("IGUI_KnoxGamble_Poker_Sevens"), [6] = KG.M("IGUI_KnoxGamble_Poker_Sixes"), [5] = KG.M("IGUI_KnoxGamble_Poker_Fives"), [4] = KG.M("IGUI_KnoxGamble_Poker_Fours"), [3] = KG.M("IGUI_KnoxGamble_Poker_Threes"), [2] = KG.M("IGUI_KnoxGamble_Poker_Twos") }
local HIGH_NAME = { [14] = KG.M("IGUI_KnoxGamble_Poker_Ace"), [13] = KG.M("IGUI_KnoxGamble_Poker_King"), [12] = KG.M("IGUI_KnoxGamble_Poker_Queen"), [11] = KG.M("IGUI_KnoxGamble_Poker_Jack"), [10] = KG.M("IGUI_KnoxGamble_Poker_Ten"), [9] = KG.M("IGUI_KnoxGamble_Poker_Nine"),
    [8] = KG.M("IGUI_KnoxGamble_Poker_Eight"), [7] = KG.M("IGUI_KnoxGamble_Poker_Seven"), [6] = KG.M("IGUI_KnoxGamble_Poker_Six"), [5] = KG.M("IGUI_KnoxGamble_Poker_Five"), [4] = KG.M("IGUI_KnoxGamble_Poker_Four"), [3] = KG.M("IGUI_KnoxGamble_Poker_Three"), [2] = KG.M("IGUI_KnoxGamble_Poker_Two") }

-- The high card of a straight in a set of ranks ({ [rank] = true }), or nil.
local function straightHigh(present)
    for high = 14, 5, -1 do
        local ok = true
        for r = high - 4, high do
            local rank = r == 1 and 14 or r
            if not present[rank] then ok = false break end
        end
        if ok then return high end
    end
    return nil
end

local function sortDown(list) table.sort(list, function(a, b) return a > b end) return list end

-- Best five-card hand from 5-7 cards: a score list { category, tiebreaks... }
-- (compare with P.compare; bigger is better).
function P.evaluate(cards)
    local counts, bySuit, present = {}, {}, {}
    for _, card in ipairs(cards) do
        local v, s = valueOf(card), KG.suitOf(card)
        counts[v] = (counts[v] or 0) + 1
        present[v] = true
        bySuit[s] = bySuit[s] or {}
        table.insert(bySuit[s], v)
    end
    -- flush / straight flush
    for _, list in pairs(bySuit) do
        if #list >= 5 then
            local suited = {}
            for _, v in ipairs(list) do suited[v] = true end
            local high = straightHigh(suited)
            if high then return { 9, high } end
            sortDown(list)
            return { 6, list[1], list[2], list[3], list[4], list[5] }, "flush"
        end
    end
    -- groups: rank by count, then by rank
    local groups = {}
    for v, n in pairs(counts) do table.insert(groups, { v = v, n = n }) end
    table.sort(groups, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.v > b.v end)
    local function kickers(skip, howMany)
        local out = {}
        for v = 14, 2, -1 do
            if counts[v] and not skip[v] then
                for _ = 1, counts[v] do
                    if #out < howMany then table.insert(out, v) end
                end
            end
        end
        return out
    end
    local top = groups[1]
    if top.n == 4 then
        local k = kickers({ [top.v] = true }, 1)
        return { 8, top.v, k[1] }
    end
    if top.n == 3 then
        -- full house: the best other group of 2+
        for i = 2, #groups do
            if groups[i].n >= 2 then return { 7, top.v, groups[i].v } end
        end
    end
    local high = straightHigh(present)
    if high then return { 5, high } end
    if top.n == 3 then
        local k = kickers({ [top.v] = true }, 2)
        return { 4, top.v, k[1], k[2] }
    end
    if top.n == 2 and groups[2] and groups[2].n == 2 then
        local k = kickers({ [top.v] = true, [groups[2].v] = true }, 1)
        return { 3, top.v, groups[2].v, k[1] }
    end
    if top.n == 2 then
        local k = kickers({ [top.v] = true }, 3)
        return { 2, top.v, k[1], k[2], k[3] }
    end
    local k = kickers({}, 5)
    return { 1, k[1], k[2], k[3], k[4], k[5] }
end

-- 1 if a beats b, -1 if b wins, 0 for a tie.
function P.compare(a, b)
    for i = 1, math.max(#a, #b) do
        local x, y = a[i] or 0, b[i] or 0
        if x ~= y then return x > y and 1 or -1 end
    end
    return 0
end

-- "Two Pair, Kings and Sevens", "Straight, Ten high", ...
function P.handName(score)
    local c = score[1]
    if c == 9 then return score[2] == 14 and KG.M("IGUI_KnoxGamble_Poker_RoyalFlush") or (KG.M("IGUI_KnoxGamble_Poker_StraightFlushHigh", HIGH_NAME[score[2]])) end
    if c == 8 then return KG.M("IGUI_KnoxGamble_Poker_Four2", RANK_NAME[score[2]]) end
    if c == 7 then return KG.M("IGUI_KnoxGamble_Poker_FullHouseFullOf", RANK_NAME[score[2]], RANK_NAME[score[3]]) end
    if c == 6 then return KG.M("IGUI_KnoxGamble_Poker_FlushHigh", HIGH_NAME[score[2]]) end
    if c == 5 then return KG.M("IGUI_KnoxGamble_Poker_StraightHigh", HIGH_NAME[score[2]]) end
    if c == 4 then return KG.M("IGUI_KnoxGamble_Poker_Three2", RANK_NAME[score[2]]) end
    if c == 3 then return KG.M("IGUI_KnoxGamble_Poker_TwoPairAnd", RANK_NAME[score[2]], RANK_NAME[score[3]]) end
    if c == 2 then return KG.M("IGUI_KnoxGamble_Poker_PairOf", RANK_NAME[score[2]]) end
    return KG.M("IGUI_KnoxGamble_Poker_High", HIGH_NAME[score[2]])
end

P.CATEGORY = CATEGORY

---------------------------------------------------------------------------
-- The table
---------------------------------------------------------------------------

-- seats: { { id, name, ai = true/false, personality, stack }, ... } in seat order.
function P.newTable(opts)
    local t = {
        seats = {}, button = 0, small = opts.small or 1, big = opts.big or 2,
        street = "waiting", board = {}, deck = {}, handNo = 0, log = {},
    }
    for i, s in ipairs(opts.seats or {}) do
        t.seats[i] = { id = s.id, name = s.name, ai = s.ai or false, personality = s.personality,
            stack = s.stack or 0, cards = {}, folded = true, allIn = false, bet = 0, total = 0, acted = false }
    end
    return t
end

local function say(t, text)
    table.insert(t.log, text)
    while #t.log > 30 do table.remove(t.log, 1) end
end

local function inHand(s) return s.cards[1] ~= nil and not s.folded end
local function canAct(s) return inHand(s) and not s.allIn end

local function nextSeat(t, from, test)
    local n = #t.seats
    for step = 1, n do
        local i = (from - 1 + step) % n + 1
        if test(t.seats[i]) then return i end
    end
    return nil
end

function P.pot(t)
    local total = 0
    for _, s in ipairs(t.seats) do total = total + s.total end
    return total
end

local function pay(s, amount)
    amount = math.min(amount, s.stack)
    if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.pokerPay(s,amount) end
    s.stack = s.stack - amount
    s.bet = s.bet + amount
    s.total = s.total + amount
    if s.stack == 0 then s.allIn = true end
    return amount
end

local function draw(t) return table.remove(t.deck) end

function P.countIn(t, test)
    local n = 0
    for _, s in ipairs(t.seats) do if test(s) then n = n + 1 end end
    return n
end

-- Starts the next hand. False if fewer than two players have chips.
function P.startHand(t, random)
    local eligible = function(s) return s.stack > 0 and not s.sittingOut and not s.leaving end
    if P.countIn(t, eligible) < 2 then t.street = "waiting" return false end
    t.handNo = t.handNo + 1
    for _, s in ipairs(t.seats) do
        if s.ai and eligible(s) then P.updateMood(t, s, random) end
        s.handStart = s.stack
    end
    t.deck = KG.shuffle(KG.newDeck(), random)
    t.board, t.result = {}, nil
    for _, s in ipairs(t.seats) do
        s.cards, s.bet, s.total, s.acted, s.allIn, s.lastAction = {}, 0, 0, false, false, nil
        s.folded = not eligible(s)
        s.dealt = not s.folded
    end
    local dealt = function(s) return s.dealt end
    t.button = nextSeat(t, t.button > 0 and t.button or #t.seats, dealt)
    local sb, bb
    if P.countIn(t, dealt) == 2 then
        sb = t.button                      -- heads-up: the button posts the small blind
        bb = nextSeat(t, sb, dealt)
    else
        sb = nextSeat(t, t.button, dealt)
        bb = nextSeat(t, sb, dealt)
    end
    t.sbSeat, t.bbSeat = sb, bb
    pay(t.seats[sb], t.small)
    pay(t.seats[bb], t.big)
    t.seats[sb].lastAction, t.seats[bb].lastAction = "small blind", "big blind"
    t.currentBet = math.max(t.seats[sb].bet, t.seats[bb].bet, t.big)
    t.minRaise = t.big
    -- two cards each, starting left of the button
    for _ = 1, 2 do
        local i = t.button
        for _ = 1, #t.seats do
            i = i % #t.seats + 1
            if t.seats[i].dealt then table.insert(t.seats[i].cards, draw(t)) end
        end
    end
    t.street = "preflop"
    say(t, KG.M("IGUI_KnoxGamble_Poker_HandBlinds", t.handNo, KG.money(t.small), KG.money(t.big)))
    t.toAct = nextSeat(t, bb, canAct)
    P.advanceIfStuck(t)
    return true
end

-- What the seat to act may do: { fold = true, check = true, call = n, minTo, maxTo }
function P.legal(t, i)
    local s = t.seats[i]
    local toCall = t.currentBet - s.bet
    local options = { fold = true, toCall = toCall }
    if toCall <= 0 then options.check = true else options.call = math.min(toCall, s.stack) end
    if s.stack > toCall then
        options.maxTo = s.bet + s.stack
        options.minTo = math.min(options.maxTo, t.currentBet + t.minRaise)
    end
    return options
end

local function roundComplete(t)
    for _, s in ipairs(t.seats) do
        if canAct(s) and (not s.acted or s.bet < t.currentBet) then return false end
    end
    return true
end

-- The pot has been paid out: clear what's in front of everyone.
local function clearBets(t)
    if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.pokerDone(t) end
    for _, s in ipairs(t.seats) do s.bet, s.total = 0, 0 end
end

local function awardUncontested(t)
    local winner
    for i,s in ipairs(t.seats) do if inHand(s) then winner=i end end
    local levels,seen,winnings={},{},{}
    for _,seat in ipairs(t.seats) do if seat.total>0 and not seen[seat.total] then levels[#levels+1]=seat.total;seen[seat.total]=true end end
    table.sort(levels);local previous=0
    for _,level in ipairs(levels) do
        local contributors,pot={},0
        for i,seat in ipairs(t.seats) do
            local n=math.max(0,math.min(seat.total,level)-math.min(seat.total,previous))
            if n>0 then contributors[#contributors+1]=i;pot=pot+n end
        end
        local target=#contributors==1 and contributors[1] or winner
        winnings[target]=(winnings[target] or 0)+pot
        if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.pokerLayer(t,previous,level,{target}) end
        previous=level
    end
    t.result={winners={},uncontested=true}
    for i,amount in pairs(winnings) do t.seats[i].stack=t.seats[i].stack+amount;t.result.winners[#t.result.winners+1]={seat=i,amount=amount} end
    say(t,KG.M("IGUI_KnoxGamble_Poker_Wins",t.seats[winner].name,KG.money(winnings[winner] or 0)))
    if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.pokerDone(t) end
    clearBets(t);t.street="done"
end

-- Splits the pot into main and side pots and pays the best hands.
function P.showdown(t)
    local levels, seen = {}, {}
    for _, s in ipairs(t.seats) do
        if s.total > 0 and not seen[s.total] then seen[s.total] = true table.insert(levels, s.total) end
    end
    table.sort(levels)
    local scores = {}
    for i, s in ipairs(t.seats) do
        if inHand(s) then
            local seven = { s.cards[1], s.cards[2] }
            for _, c in ipairs(t.board) do table.insert(seven, c) end
            scores[i] = P.evaluate(seven)
        end
    end
    local winnings, previous, carry = {}, 0, 0
    for _, level in ipairs(levels) do
        local amount, contenders = carry, {}
        for i, s in ipairs(t.seats) do
            amount = amount + math.max(0, math.min(s.total, level) - math.min(s.total, previous))
            if inHand(s) and s.total >= level then table.insert(contenders, i) end
        end
        local contributors={}
        for i,seat in ipairs(t.seats) do if seat.total>=level then contributors[#contributors+1]=i end end
        if #contributors==1 then
            local sole=contributors[1]
            winnings[sole]=(winnings[sole] or 0)+amount
            if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.pokerLayer(t,previous,level,{sole}) end
            amount=0;contenders={}
        end
        local mcPrevious = previous
        previous = level
        if #contenders == 0 then
            carry = amount                     -- only folded players put this much in: rolls into the next pot
        else
            carry = 0
            local best, winners = nil, {}
            for _, i in ipairs(contenders) do
                local c = best and P.compare(scores[i], best) or 1
                if c > 0 then best, winners = scores[i], { i } elseif c == 0 then table.insert(winners, i) end
            end
            local share = math.floor(amount / #winners)
            local odd = amount - share * #winners
            -- odd chips go to the first winner left of the button
            table.sort(winners, function(a, b)
                return (a - t.button - 1) % #t.seats < (b - t.button - 1) % #t.seats
            end)
            if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.pokerLayer(t,mcPrevious,level,winners) end
            for n, i in ipairs(winners) do
                winnings[i] = (winnings[i] or 0) + share + (n == 1 and odd or 0)
            end
        end
    end
    if carry > 0 then                           -- nobody left at that level: back to the best hand overall
        local best, bi = nil, nil
        for i, sc in pairs(scores) do if not best or P.compare(sc, best) > 0 then best, bi = sc, i end end
        winnings[bi] = (winnings[bi] or 0) + carry
    end
    t.result = { winners = {}, shown = {} }
    for i, sc in pairs(scores) do t.result.shown[i] = P.handName(sc) end
    for i, amount in pairs(winnings) do
        t.seats[i].stack = t.seats[i].stack + amount
        table.insert(t.result.winners, { seat = i, amount = amount, hand = scores[i] and P.handName(scores[i]) or getText("IGUI_MewrenCasino_Local_0110") })
        say(t, KG.M("IGUI_KnoxGamble_Poker_WinsWith", t.seats[i].name, KG.money(amount), scores[i] and P.handName(scores[i]) or getText("IGUI_MewrenCasino_Local_0110")))
    end
    if isClient and not isClient() and MewrenCasino and MewrenCasino.Accounts then MewrenCasino.Accounts.pokerDone(t) end
    clearBets(t)
    t.street = "done"
end

local STREETS = { preflop = "flop", flop = "turn", turn = "river", river = "showdown" }

local function nextStreet(t)
    for _, s in ipairs(t.seats) do s.bet, s.acted = 0, false end
    t.currentBet, t.minRaise = 0, t.big
    t.street = STREETS[t.street]
    if t.street == "flop" then
        for _ = 1, 3 do table.insert(t.board, draw(t)) end
    elseif t.street == "turn" or t.street == "river" then
        table.insert(t.board, draw(t))
    end
    if t.street == "showdown" then
        while #t.board < 5 do table.insert(t.board, draw(t)) end
        P.showdown(t)
        return
    end
    t.toAct = nextSeat(t, t.button, canAct)
end

-- Moves the hand along until someone has to act (or the hand is over):
-- deals the next street when the betting is done, and runs the board out
-- when nobody is left to bet against.
function P.advanceIfStuck(t)
    while t.street ~= "done" and t.street ~= "waiting" do
        if P.countIn(t, inHand) <= 1 then awardUncontested(t) return end
        local actors = P.countIn(t, canAct)
        local only = actors == 1 and nextSeat(t, t.button, canAct) or nil
        if actors == 0 or (only and t.seats[only].bet >= t.currentBet) or roundComplete(t) then
            nextStreet(t)
        else
            local needs = function(seat) return canAct(seat) and (not seat.acted or seat.bet < t.currentBet) end
            if not (t.toAct and needs(t.seats[t.toAct])) then
                t.toAct = nextSeat(t, t.toAct or t.button, needs)
            end
            return
        end
    end
end

-- Applies an action by seat i. kind: "fold", "check", "call", "raise" (to = total bet this street).
-- Returns true, or false and why.
function P.act(t, i, kind, to)
    if t.street == "done" or t.street == "waiting" then return false, KG.M("IGUI_KnoxGamble_Poker_NoHandInProgress") end
    if t.toAct ~= i then return false, KG.M("IGUI_KnoxGamble_Checkers_ItNotYourTurn") end
    local s = t.seats[i]
    local options = P.legal(t, i)
    if kind == "fold" then
        s.folded = true
        s.lastAction = "fold"
        say(t, KG.M("IGUI_KnoxGamble_Poker_Folds", s.name))
    elseif kind == "check" then
        if not options.check then return false, KG.M("IGUI_KnoxGamble_Poker_YouCanTCheck") end
        s.lastAction = "check"
        say(t, KG.M("IGUI_KnoxGamble_Poker_Checks", s.name))
    elseif kind == "call" then
        if not options.call then return false, KG.M("IGUI_KnoxGamble_Poker_NothingToCall") end
        pay(s, options.call)
        s.lastAction = s.allIn and "all in" or "call"
        say(t, KG.M(s.allIn and "IGUI_KnoxGamble_Poker_CallsAllIn" or "IGUI_KnoxGamble_Poker_Calls", s.name, KG.money(options.call)))
    elseif kind == "raise" then
        if not options.maxTo then return false, KG.M("IGUI_KnoxGamble_Poker_YouCanRaise") end
        to = math.floor(tonumber(to) or options.minTo)
        to = math.max(options.minTo, math.min(options.maxTo, to))
        local before = t.currentBet
        pay(s, to - s.bet)
        if to - before >= t.minRaise then t.minRaise = to - before end
        t.currentBet = math.max(t.currentBet, s.bet)
        for j, other in ipairs(t.seats) do
            if j ~= i and canAct(other) then other.acted = false end
        end
        s.lastAction = s.allIn and "all in" or (before == 0 and "bet" or "raise")
        local key = before == 0 and "IGUI_KnoxGamble_Poker_Bets" or "IGUI_KnoxGamble_Poker_RaisesTo"
        say(t, KG.M(key .. (s.allIn and "AllIn" or ""), s.name, KG.money(s.bet)))
    else
        return false, KG.M("IGUI_KnoxGamble_Poker_UnknownAction")
    end
    s.acted = true
    s.reads = s.reads or { n = 0, raise = 0, fold = 0 }
    s.reads.n = s.reads.n + 1
    if kind == "raise" then s.reads.raise = s.reads.raise + 1 elseif kind == "fold" then s.reads.fold = s.reads.fold + 1 end
    t.toAct = nextSeat(t, i, function(seat) return canAct(seat) and (not seat.acted or seat.bet < t.currentBet) end)
    P.advanceIfStuck(t)
    return true
end

---------------------------------------------------------------------------
-- Computer players
---------------------------------------------------------------------------

P.PERSONALITIES = {
    tight = { label = KG.M("IGUI_KnoxGamble_Poker_Tight"), raiseAt = 0.68, margin = 0.06, bluff = 0.03, sizing = 0.6 },
    loose = { label = KG.M("IGUI_KnoxGamble_Poker_Loose"), raiseAt = 0.62, margin = -0.04, bluff = 0.08, sizing = 0.6 },
    aggressive = { label = KG.M("IGUI_KnoxGamble_Poker_Aggressive"), raiseAt = 0.55, margin = 0.0, bluff = 0.14, sizing = 0.9 },
    cautious = { label = KG.M("IGUI_KnoxGamble_Poker_Cautious"), raiseAt = 0.78, margin = 0.04, bluff = 0.01, sizing = 0.5 },
    -- premium hands only: folds nearly everything else, bets big when it plays
    rock = { label = KG.M("IGUI_KnoxGamble_Poker_Rock"), raiseAt = 0.75, margin = 0.15, bluff = 0.0, sizing = 0.8 },
    -- hates folding (stubborn: chance to call anyway when it should fold), almost never raises
    station = { label = KG.M("IGUI_KnoxGamble_Poker_Station"), raiseAt = 0.9, margin = -0.12, bluff = 0.0, sizing = 0.5, stubborn = 0.6 },
    -- raises constantly with big bets
    maniac = { label = KG.M("IGUI_KnoxGamble_Poker_Maniac"), raiseAt = 0.36, margin = -0.1, bluff = 0.5, sizing = 1.2 },
    -- solid hands most of the time, but bets and raises with nothing far too often
    bluffer = { label = KG.M("IGUI_KnoxGamble_Poker_Bluffer"), raiseAt = 0.66, margin = 0.04, bluff = 0.3, sizing = 0.8 },
    -- slow-plays big hands (trap: chance to just check/call before the river), then springs it
    trapper = { label = KG.M("IGUI_KnoxGamble_Poker_Trapper"), raiseAt = 0.65, margin = 0.03, bluff = 0.02, sizing = 0.9, trap = 0.75 },
    -- plays tight until its stack is short (shove: big blinds), then it's all in or fold
    shover = { label = KG.M("IGUI_KnoxGamble_Poker_Shover"), raiseAt = 0.66, margin = 0.05, bluff = 0.04, sizing = 0.7, shove = 15 },
    -- watches how the others play and adjusts (see adapt)
    shark = { label = KG.M("IGUI_KnoxGamble_Poker_Shark"), raiseAt = 0.62, margin = 0.02, bluff = 0.08, sizing = 0.75, adapts = true },
}
P.STYLES = { "tight", "loose", "aggressive", "cautious", "rock", "station", "maniac", "bluffer", "trapper", "shover", "shark" }
P.AI_NAMES = { "Doc", "Marla", "Hank", "Sully", "Rosa", "Big Earl", "Tess", "Lucky Ray", "Vern", "June",
    "Dutch", "Polly", "Moses", "Kit" }

-- Temporary names for a table's computer players (no repeats at one table).
function P.pickNames(count, random, taken)
    local pool, out = {}, {}
    for _, name in ipairs(P.AI_NAMES) do
        if not (taken and taken[name]) then table.insert(pool, name) end
    end
    for _ = 1, count do
        if #pool == 0 then table.insert(out, "Stranger " .. (#out + 1)) else
            table.insert(out, table.remove(pool, random(#pool)))
        end
    end
    return out
end

-- A computer player's "thinking": simulates the rest of the hand many times
-- to estimate its chance of winning. Done in small chunks (P.think) so a
-- slow machine never stalls on one decision.
function P.newThinker(t, i)
    local s = t.seats[i]
    local th = { seat = i, sims = 0, wins = 0, opponents = 0, pool = {}, board = {} }
    for j, other in ipairs(t.seats) do if j ~= i and inHand(other) then th.opponents = th.opponents + 1 end end
    local known = {}
    for _, c in ipairs(s.cards) do known[c] = true end
    for _, c in ipairs(t.board) do known[c] = true; table.insert(th.board, c) end
    for _, c in ipairs(KG.newDeck()) do if not known[c] then table.insert(th.pool, c) end end
    th.cards = { s.cards[1], s.cards[2] }
    return th
end

function P.think(th, random, count)
    if th.opponents == 0 then th.sims, th.wins = 1, 1 return end
    local pool = th.pool
    for _ = 1, count do
        local n = #pool
        local function take()
            local k = random(n)
            pool[k], pool[n] = pool[n], pool[k]
            n = n - 1
            return pool[n + 1]
        end
        local board = {}
        for _, c in ipairs(th.board) do table.insert(board, c) end
        while #board < 5 do table.insert(board, take()) end
        local myScore = P.evaluate({ th.cards[1], th.cards[2], board[1], board[2], board[3], board[4], board[5] })
        local result = 1
        for _ = 1, th.opponents do
            local c = P.compare(myScore, P.evaluate({ take(), take(), board[1], board[2], board[3], board[4], board[5] }))
            if c < 0 then result = 0 break elseif c == 0 then result = math.min(result, 0.5) end
        end
        th.wins = th.wins + result
        th.sims = th.sims + 1
    end
end

function P.thinkerEquity(th) return th.sims > 0 and th.wins / th.sims or 0.5 end

-- Chance this hand wins against the other players still in (all at once).
function P.equity(t, i, random, sims)
    local th = P.newThinker(t, i)
    P.think(th, random, sims or P.SIMULATIONS)
    return P.thinkerEquity(th)
end

-- Moods: how the last few hands changed a computer player's game.
--   tilt: just lost a big pot; looser, bluffs more, bets bigger, for a few hands
--   scared: short on chips; tightens up and stops bluffing until it has some back
--   dead: no pot won in a long while; gets impatient and bluffs more until it wins one
P.MOODS = {
    tilt = { margin = -0.07, bluff = 0.12, sizing = 0.3, says = "IGUI_KnoxGamble_Poker_MoodTilt" },
    scared = { margin = 0.07, bluffScale = 0.3, sizing = -0.15, says = "IGUI_KnoxGamble_Poker_MoodScared" },
    dead = { margin = -0.03, bluff = 0.08, says = "IGUI_KnoxGamble_Poker_MoodDead" },
}

function P.updateMood(t, s, random)
    local before = s.mood
    local delta = s.handStart and (s.stack - s.handStart) or 0
    s.dry = delta > 0 and 0 or (s.dry or 0) + 1
    if s.moodLeft then
        s.moodLeft = s.moodLeft - 1
        if s.moodLeft <= 0 then s.mood, s.moodLeft = nil, nil end
    end
    if s.mood == "scared" and s.stack >= 30 * t.big then s.mood = nil end
    if s.mood == "dead" and delta > 0 then s.mood = nil end
    if delta < 0 and -delta >= s.handStart * 0.3 and s.handStart >= 10 * t.big then
        s.mood, s.moodLeft = "tilt", 3 + random(3)
    elseif not s.mood and s.stack < 20 * t.big and s.personality ~= "shover" then
        s.mood = "scared"
    elseif not s.mood and s.dry >= 8 then
        s.mood = "dead"
    end
    if s.mood ~= before then
        if s.mood then say(t, KG.M(P.MOODS[s.mood].says, s.name))
        elseif before == "tilt" then say(t, KG.M("IGUI_KnoxGamble_Poker_MoodCalm", s.name)) end
    end
    -- a grudge: a person who just took a big pot off it gets played back at for a few hands
    if s.grudgeLeft then
        s.grudgeLeft = s.grudgeLeft - 1
        if s.grudgeLeft <= 0 then s.grudge, s.grudgeLeft = nil, nil end
    end
    if delta < 0 and -delta >= s.handStart * 0.25 and t.result then
        for _, w in ipairs(t.result.winners or {}) do
            local o = t.seats[w.seat]
            if o and o.id and not o.ai then
                s.grudge, s.grudgeLeft = o.id, 5
                say(t, KG.M("IGUI_KnoxGamble_Poker_Grudge", s.name, o.name))
                break
            end
        end
    end
end

-- A copy of a style with some numbers nudged.
local function nudged(style, margin, bluff)
    local st = {}
    for k, v in pairs(style) do st[k] = v end
    st.margin, st.bluff = st.margin + margin, math.max(0, st.bluff + bluff)
    return st
end

-- A style with the player's mood applied (a copy; the style table is shared).
function P.withMood(style, mood)
    local m = mood and P.MOODS[mood]
    if not m then return style end
    local st = {}
    for k, v in pairs(style) do st[k] = v end
    st.margin = st.margin + (m.margin or 0)
    st.bluff = math.max(0, st.bluff * (m.bluffScale or 1) + (m.bluff or 0))
    st.sizing = math.max(0.3, st.sizing + (m.sizing or 0))
    return st
end

-- Tells: now and then a computer player gives something away while it thinks.
-- Mostly honest, so reading them pays; bluffers fake them half the time.
P.TELLS_STRONG = { "IGUI_KnoxGamble_Poker_TellStill", "IGUI_KnoxGamble_Poker_TellStraighter", "IGUI_KnoxGamble_Poker_TellStacks" }
P.TELLS_WEAK = { "IGUI_KnoxGamble_Poker_TellSigh", "IGUI_KnoxGamble_Poker_TellLooksAway", "IGUI_KnoxGamble_Poker_TellDrums" }
function P.tell(t, i, kind, equity, random)
    if kind == "fold" or random(100) > 30 then return nil end
    local s = t.seats[i]
    local strong
    if equity >= 0.65 then strong = true elseif equity < 0.35 then strong = false else return nil end
    local honest = (s.personality == "bluffer" or s.personality == "trapper") and 50 or 85
    if random(100) > honest then strong = not strong end
    local list = strong and P.TELLS_STRONG or P.TELLS_WEAK
    return KG.M(list[random(#list)], s.name)
end

-- The Shark's read on the players still in the hand: a copy of its style, adjusted.
function P.adapt(t, i, style)
    if not style.adapts then return style end
    local n, raises, folds = 0, 0, 0
    for j, o in ipairs(t.seats) do
        if j ~= i and o.reads and inHand(o) then n, raises, folds = n + o.reads.n, raises + o.reads.raise, folds + o.reads.fold end
    end
    if n < 12 then return style end
    local st = {}
    for k, v in pairs(style) do st[k] = v end
    if raises / n > 0.25 then st.margin, st.bluff = st.margin - 0.08, st.bluff * 0.5 end   -- they bluff a lot: call them down
    if raises / n < 0.08 then st.margin = st.margin + 0.06 end                             -- they only raise with the goods
    if folds / n > 0.45 then st.bluff = st.bluff + 0.2 end                                  -- they give up easily: steal
    return st
end

P.SIZE_TELLS = { "none", "honest", "reverse" }

-- What a computer player does: kind, to.
function P.aiDecide(t, i, random, equity)
    local s = t.seats[i]
    local style = P.withMood(P.adapt(t, i, P.PERSONALITIES[s.personality or "tight"] or P.PERSONALITIES.tight), s.mood)
    if s.grudge then
        for _, o in ipairs(t.seats) do
            if o.id == s.grudge and inHand(o) then style = nudged(style, -0.08, 0.06) break end
        end
    end
    local options = P.legal(t, i)
    equity = equity or P.equity(t, i, random)
    local pot = P.pot(t)
    local roll = random(1000) / 1000
    if style.shove and s.stack + s.bet <= style.shove * t.big then
        local opponents = 0
        for j, o in ipairs(t.seats) do if j ~= i and inHand(o) then opponents = opponents + 1 end end
        local need = (options.check and 1 / (opponents + 1) or options.toCall / (pot + options.toCall)) + 0.08
        if equity < need then return options.check and "check" or "fold" end
        if options.maxTo then return "raise", options.maxTo end
        return options.check and "check" or "call"
    end
    local slowPlay = style.trap and t.street ~= "river" and random(1000) / 1000 < style.trap
    -- bet-size tell, the same for a player all session: "honest" bets big with good hands
    -- and small when bluffing, "reverse" the other way round, "none" gives nothing away
    if not s.sizeTell then s.sizeTell = P.SIZE_TELLS[random(#P.SIZE_TELLS)] end
    local strongHand = equity >= style.raiseAt
    local sizeBy = (s.sizeTell == "honest" and (strongHand and 1.4 or 0.7))
        or (s.sizeTell == "reverse" and (strongHand and 0.7 or 1.4)) or 1
    local function raiseTo(fraction)
        if not options.maxTo then return nil end
        local to = t.currentBet + math.max(t.minRaise, math.floor(pot * fraction * sizeBy))
        return math.max(options.minTo, math.min(options.maxTo, to))
    end
    if options.check then
        if slowPlay and equity >= style.raiseAt then return "check" end
        if equity >= style.raiseAt or roll < style.bluff then
            local to = raiseTo(style.sizing * (0.6 + random(80) / 100))
            if to then return "raise", to end
        end
        return "check"
    end
    local potOdds = options.toCall / (pot + options.toCall)
    if equity < potOdds + style.margin and roll >= style.bluff * 0.5 + (style.stubborn or 0) then
        return "fold"
    end
    if slowPlay and equity >= style.raiseAt then return "call" end
    if equity >= style.raiseAt + 0.08 or (roll < style.bluff and equity > potOdds) then
        local to = raiseTo(style.sizing * (0.8 + random(60) / 100))
        if to and to > t.currentBet then return "raise", to end
    end
    return "call"
end
