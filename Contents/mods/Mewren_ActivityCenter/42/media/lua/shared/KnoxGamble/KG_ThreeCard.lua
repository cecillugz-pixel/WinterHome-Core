-- Knox Gamble: Three Card Poker against the dealer (casino rules).
--   Ante, then Play (equal to the Ante) or Fold. The dealer needs Queen-high
--   or better to qualify. Ante Bonus pays on a straight or better whatever
--   the dealer has. Pair Plus is an optional side bet on your own hand.
-- Three-card ranks: straight flush > three of a kind > straight > flush > pair > high card.

require "KnoxGamble/KG_Core"

local KG = KnoxGamble
KG.ThreeCard = KG.ThreeCard or {}
local T = KG.ThreeCard

T.ANTE_BONUS = { [6] = 5, [5] = 4, [4] = 1 }                 -- straight flush 5:1, trips 4:1, straight 1:1
T.PAIR_PLUS = { [6] = 40, [5] = 30, [4] = 6, [3] = 3, [2] = 1 } -- SF 40, trips 30, straight 6, flush 3, pair 1
T.QUALIFY = { 1, 12 }                                          -- dealer qualifies with Queen-high or better

local VALUE = { A = 14, K = 13, Q = 12, J = 11 }
local function valueOf(card)
    local rank = KG.rankOf(card)
    return VALUE[rank] or tonumber(rank)
end

-- { category, tiebreaks... } for three cards (bigger is better).
function T.evaluate(cards)
    local v = { valueOf(cards[1]), valueOf(cards[2]), valueOf(cards[3]) }
    table.sort(v, function(a, b) return a > b end)
    local flush = KG.suitOf(cards[1]) == KG.suitOf(cards[2]) and KG.suitOf(cards[2]) == KG.suitOf(cards[3])
    local straightHigh = nil
    if v[1] == v[2] + 1 and v[2] == v[3] + 1 then straightHigh = v[1] end
    if v[1] == 14 and v[2] == 3 and v[3] == 2 then straightHigh = 3 end   -- A-2-3 is the lowest straight
    if straightHigh and flush then return { 6, straightHigh } end
    if v[1] == v[3] then return { 5, v[1] } end
    if straightHigh then return { 4, straightHigh } end
    if flush then return { 3, v[1], v[2], v[3] } end
    if v[1] == v[2] then return { 2, v[1], v[3] } end
    if v[2] == v[3] then return { 2, v[2], v[1] } end
    return { 1, v[1], v[2], v[3] }
end

local NAMES = { KG.M("IGUI_KnoxGamble_Poker_HighCard"), KG.M("IGUI_KnoxGamble_Poker_Pair"), KG.M("IGUI_KnoxGamble_Poker_Flush"), KG.M("IGUI_KnoxGamble_Poker_Straight"), KG.M("IGUI_KnoxGamble_Poker_ThreeOfKind"), KG.M("IGUI_KnoxGamble_Poker_StraightFlush") }
local HIGH = { [14] = KG.M("IGUI_KnoxGamble_Poker_Ace"), [13] = KG.M("IGUI_KnoxGamble_Poker_King"), [12] = KG.M("IGUI_KnoxGamble_Poker_Queen"), [11] = KG.M("IGUI_KnoxGamble_Poker_Jack"), [10] = KG.M("IGUI_KnoxGamble_Poker_Ten"), [9] = KG.M("IGUI_KnoxGamble_Poker_Nine"),
    [8] = KG.M("IGUI_KnoxGamble_Poker_Eight"), [7] = KG.M("IGUI_KnoxGamble_Poker_Seven"), [6] = KG.M("IGUI_KnoxGamble_Poker_Six"), [5] = KG.M("IGUI_KnoxGamble_Poker_Five"), [4] = KG.M("IGUI_KnoxGamble_Poker_Four"), [3] = KG.M("IGUI_KnoxGamble_Poker_Three"), [2] = KG.M("IGUI_KnoxGamble_Poker_Two") }

local PLURAL = { [14] = KG.M("IGUI_KnoxGamble_Poker_Aces"), [13] = KG.M("IGUI_KnoxGamble_Poker_Kings"), [12] = KG.M("IGUI_KnoxGamble_Poker_Queens"), [11] = KG.M("IGUI_KnoxGamble_Poker_Jacks"), [10] = KG.M("IGUI_KnoxGamble_Poker_Tens"), [9] = KG.M("IGUI_KnoxGamble_Poker_Nines"),
    [8] = KG.M("IGUI_KnoxGamble_Poker_Eights"), [7] = KG.M("IGUI_KnoxGamble_Poker_Sevens"), [6] = KG.M("IGUI_KnoxGamble_Poker_Sixes"), [5] = KG.M("IGUI_KnoxGamble_Poker_Fives"), [4] = KG.M("IGUI_KnoxGamble_Poker_Fours"), [3] = KG.M("IGUI_KnoxGamble_Poker_Threes"), [2] = KG.M("IGUI_KnoxGamble_Poker_Twos") }

function T.handName(score)
    local c = score[1]
    if c == 6 then return score[2] == 14 and KG.M("IGUI_KnoxGamble_ThreeCard_MiniRoyal") or KG.M("IGUI_KnoxGamble_Poker_StraightFlush") end
    if c == 2 then return KG.M("IGUI_KnoxGamble_Poker_PairOf", PLURAL[score[2]]) end
    if c == 1 then return KG.M("IGUI_KnoxGamble_Poker_High", HIGH[score[2]]) end
    return NAMES[c]
end

function T.compare(a, b)
    for i = 1, math.max(#a, #b) do
        local x, y = a[i] or 0, b[i] or 0
        if x ~= y then return x > y and 1 or -1 end
    end
    return 0
end

function T.dealerQualifies(score)
    return score[1] > 1 or score[2] >= T.QUALIFY[2]
end

-- Settles a hand. played = false if the player folded.
-- Returns a breakdown: { returned = total paid back (stakes included), parts... }
function T.settle(playerCards, dealerCards, ante, played, pairPlus)
    local mine, theirs = T.evaluate(playerCards), T.evaluate(dealerCards)
    local r = { hand = T.handName(mine), dealerHand = T.handName(theirs), returned = 0,
        qualifies = T.dealerQualifies(theirs) }
    pairPlus = pairPlus or 0
    if not played then
        r.outcome = "fold"                       -- folding forfeits the Ante and Pair Plus
        return r
    end
    local play = ante
    if not r.qualifies then
        r.outcome = "noqualify"                  -- Ante pays 1:1, Play is returned
        r.returned = ante * 2 + play
    else
        local c = T.compare(mine, theirs)
        if c > 0 then
            r.outcome, r.returned = "win", (ante + play) * 2
        elseif c == 0 then
            r.outcome, r.returned = "push", ante + play
        else
            r.outcome, r.returned = "lose", 0
        end
    end
    local bonus = T.ANTE_BONUS[mine[1]]
    if bonus then
        r.anteBonus = ante * bonus
        r.returned = r.returned + r.anteBonus
    end
    if pairPlus > 0 then
        local pays = T.PAIR_PLUS[mine[1]]
        r.pairPlus = pays and pairPlus * (pays + 1) or 0
        r.returned = r.returned + r.pairPlus
    end
    return r
end
