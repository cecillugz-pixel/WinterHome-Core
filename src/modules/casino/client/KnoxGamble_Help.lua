-- Knox Gamble: "How to play" for the casino games (blackjack, Three Card, Hold'em, roulette, slots),
-- like the Checkers and Chess help. Its own window on top of the game (never a child: the game's
-- render would cover it). Hold'em also has a Hand rankings page with real cards.

require "KnoxGamble/KG_Core"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"

local KG = KnoxGamble
local C = KG.Client

local BASE_W, BASE_H = 900, 640
-- each game: the title and its sections { title key, text key }
C.HELP = {
    blackjack = { title = "IGUI_KnoxGamble_Help_BlackjackTitle", sections = {
        { "IGUI_KnoxGamble_Help_GoalTitle", "IGUI_KnoxGamble_Help_BjGoal" },
        { "IGUI_KnoxGamble_Help_YourTurnTitle", "IGUI_KnoxGamble_Help_BjTurn" },
        { "IGUI_KnoxGamble_Help_DealerTitle", "IGUI_KnoxGamble_Help_BjDealer" },
        { "IGUI_KnoxGamble_Help_PaysTitle", "IGUI_KnoxGamble_Help_BjPays" },
        { "IGUI_KnoxGamble_Help_TipTitle", "IGUI_KnoxGamble_Help_BjTip" },
        { "IGUI_KnoxGamble_Common_PlayingForCash", "IGUI_KnoxGamble_Help_Cash" },
    } },
    threecard = { title = "IGUI_KnoxGamble_Help_ThreeCardTitle", sections = {
        { "IGUI_KnoxGamble_Help_GoalTitle", "IGUI_KnoxGamble_Help_TcGoal" },
        { "IGUI_KnoxGamble_Help_PlayOrFoldTitle", "IGUI_KnoxGamble_Help_TcPlay" },
        { "IGUI_KnoxGamble_Help_DealerTitle", "IGUI_KnoxGamble_Help_TcDealer" },
        { "IGUI_KnoxGamble_Help_RanksTitle", "IGUI_KnoxGamble_Help_TcRanks" },
        { "IGUI_KnoxGamble_Help_BonusTitle", "IGUI_KnoxGamble_Help_TcBonus" },
        { "IGUI_KnoxGamble_Help_PairPlusTitle", "IGUI_KnoxGamble_Help_TcPairPlus" },
    } },
    holdem = { title = "IGUI_KnoxGamble_Help_HoldemTitle", rankings = true, sections = {
        { "IGUI_KnoxGamble_Help_GoalTitle", "IGUI_KnoxGamble_Help_HeGoal" },
        { "IGUI_KnoxGamble_Help_RoundsTitle", "IGUI_KnoxGamble_Help_HeRounds" },
        { "IGUI_KnoxGamble_Help_ActionsTitle", "IGUI_KnoxGamble_Help_HeActions" },
        { "IGUI_KnoxGamble_Help_BlindsTitle", "IGUI_KnoxGamble_Help_HeBlinds" },
        { "IGUI_KnoxGamble_Help_ShowdownTitle", "IGUI_KnoxGamble_Help_HeShowdown" },
        { "IGUI_KnoxGamble_Help_TipTitle", "IGUI_KnoxGamble_Help_HeTip" },
    } },
    roulette = { title = "IGUI_KnoxGamble_Help_RouletteTitle", sections = {
        { "IGUI_KnoxGamble_Help_GoalTitle", "IGUI_KnoxGamble_Help_RlGoal" },
        { "IGUI_KnoxGamble_Help_InsideTitle", "IGUI_KnoxGamble_Help_RlInside" },
        { "IGUI_KnoxGamble_Help_OutsideTitle", "IGUI_KnoxGamble_Help_RlOutside" },
        { "IGUI_KnoxGamble_Help_ZeroTitle", "IGUI_KnoxGamble_Help_RlZero" },
        { "IGUI_KnoxGamble_Help_SharedTitle", "IGUI_KnoxGamble_Help_RlShared" },
        { "IGUI_KnoxGamble_Common_PlayingForCash", "IGUI_KnoxGamble_Help_Cash" },
    } },
    slots = { title = "IGUI_KnoxGamble_Help_SlotsTitle", sections = {
        { "IGUI_KnoxGamble_Help_GoalTitle", "IGUI_KnoxGamble_Help_SlGoal" },
        { "IGUI_KnoxGamble_Help_PaysTitle", "IGUI_KnoxGamble_Help_SlPays" },
        { "IGUI_KnoxGamble_Help_SlBlankTitle", "IGUI_KnoxGamble_Help_SlBlank" },
        { "IGUI_KnoxGamble_Help_JackpotTitle", "IGUI_KnoxGamble_Help_SlJackpot" },
        { "IGUI_KnoxGamble_Common_PlayingForCash", "IGUI_KnoxGamble_Help_Cash" },
    } },
}
-- Hold'em hand rankings, strongest first: name key, example cards, what it is
C.HAND_RANKINGS = {
    { "IGUI_KnoxGamble_Poker_RoyalFlush", { "AS", "KS", "QS", "JS", "10S" }, "IGUI_KnoxGamble_Help_RankRoyal" },
    { "IGUI_KnoxGamble_Poker_StraightFlush", { "9H", "8H", "7H", "6H", "5H" }, "IGUI_KnoxGamble_Help_RankStraightFlush" },
    { "IGUI_KnoxGamble_Poker_FourOfKind", { "QC", "QD", "QH", "QS", "7D" }, "IGUI_KnoxGamble_Help_RankFour" },
    { "IGUI_KnoxGamble_Poker_FullHouse", { "8S", "8D", "8H", "4C", "4S" }, "IGUI_KnoxGamble_Help_RankFullHouse" },
    { "IGUI_KnoxGamble_Poker_Flush", { "AD", "JD", "8D", "6D", "2D" }, "IGUI_KnoxGamble_Help_RankFlush" },
    { "IGUI_KnoxGamble_Poker_Straight", { "10C", "9D", "8S", "7H", "6C" }, "IGUI_KnoxGamble_Help_RankStraight" },
    { "IGUI_KnoxGamble_Poker_ThreeOfKind", { "7S", "7H", "7D", "KC", "2S" }, "IGUI_KnoxGamble_Help_RankThree" },
    { "IGUI_KnoxGamble_Poker_TwoPair", { "JH", "JC", "4D", "4S", "AC" }, "IGUI_KnoxGamble_Help_RankTwoPair" },
    { "IGUI_KnoxGamble_Poker_Pair", { "10S", "10H", "KD", "6C", "3H" }, "IGUI_KnoxGamble_Help_RankPair" },
    { "IGUI_KnoxGamble_Poker_HighCard", { "AH", "QC", "9S", "6D", "3C" }, "IGUI_KnoxGamble_Help_RankHigh" },
}

-- Characters of a string (Kahlua counts a Chinese character as one; Lua 5.1 as UTF-8 bytes).
local function characters(s)
    local out = {}
    if #getText("IGUI_MewrenCasino_Local_0001") == 1 then
        for i = 1, #s do out[#out + 1] = string.sub(s, i, i) end
    else
        for ch in string.gmatch(s, "[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = ch end
    end
    return out
end

-- Lines of `text` that fit `width`: by word, and by character for long runs without spaces (Chinese).
function C.wrapText(text, font, width)
    local tm = getTextManager()
    local function fits(s) return tm:MeasureStringX(font, s) <= width end
    local lines, line = {}, ""
    for word in string.gmatch(text, "%S+") do
        local tryLine = line == "" and word or (line .. " " .. word)
        if fits(tryLine) then
            line = tryLine
        else
            if line ~= "" then table.insert(lines, line) line = "" end
            if fits(word) then
                line = word
            else
                for _, ch in ipairs(characters(word)) do
                    if fits(line .. ch) then line = line .. ch else table.insert(lines, line) line = ch end
                end
            end
        end
    end
    if line ~= "" then table.insert(lines, line) end
    return lines
end

KG.HelpWindow = ISPanel:derive("KnoxGambleHelp")
local HW = KG.HelpWindow

function HW:new(game, scale)
    local o = ISPanel:new(0, 0, math.floor(BASE_W * scale), math.floor(BASE_H * scale))
    setmetatable(o, self)
    self.__index = self
    o.game, o.info, o.scale = game, C.HELP[game], scale
    o.moveWithMouse = true
    o.fontS, o.fontM, o.fontL = C.fontsFor(scale)
    local tm = getTextManager()
    o.hS, o.hM, o.hL = tm:getFontHeight(o.fontS), tm:getFontHeight(o.fontM), tm:getFontHeight(o.fontL)
    o.backgroundColor = { r = 0.05, g = 0.09, b = 0.07, a = 0.98 }
    o.borderColor = { r = C.GOLD[1], g = C.GOLD[2], b = C.GOLD[3], a = 1 }
    o.header = math.max(o.hM, o.hS + o:px(10)) + o:px(16)
    o.btnH = o.hS + o:px(10)
    o.page = "rules"
    return o
end

function HW:px(n) return math.floor(n * self.scale + 0.5) end

function HW:createChildren()
    ISPanel.createChildren(self)
    local function btn(text, fn, x, w, colour)
        local b = ISButton:new(x, self:px(8), w, self.btnH, text, self, fn)
        b:initialise()
        b.font = self.fontS
        C.styleButton(b, colour or C.GOLD)
        self:addChild(b)
        return b
    end
    btn(KG.T("IGUI_KnoxGamble_Ticket_Close"), HW.onClose, self.width - self:px(100), self:px(90), { 0.9, 0.35, 0.3 })
    if self.info.rankings then
        self.rulesBtn = btn(KG.T("IGUI_KnoxGamble_Help_Rules"), HW.onRules, self.width - self:px(360), self:px(110))
        self.rankBtn = btn(KG.T(self.info.rankingsLabel or "IGUI_KnoxGamble_Help_HandRankings"), HW.onRankings, self.width - self:px(240), self:px(130))
    end
end

function HW:onRules() self.page = "rules" end
function HW:onRankings() self.page = "rankings" end
function HW:onClose()
    self:setVisible(false)
    self:removeFromUIManager()
    if C.helpWindow == self then C.helpWindow = nil end
end

function HW:prerender()
    ISPanel.prerender(self)
    self:drawRect(0, 0, self.width, self.header, 0.6, 0.03, 0.15, 0.09)
    self:drawText(KG.T(self.info.title), self:px(14), math.floor((self.header - self.hM) / 2), C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontM)
    if self.page == "rankings" then return self:drawRankings() end
    -- two columns of sections
    local top = self.header + self:px(16)
    local colW = (self.width - self:px(60)) / 2
    local cols = { self:px(20), self:px(40) + colW }
    local half = math.ceil(#self.info.sections / 2)
    local col, y = 1, top
    for i, section in ipairs(self.info.sections) do
        if i == half + 1 then col, y = 2, top end
        self:drawText(KG.T(section[1]), cols[col], y, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontM)
        y = y + self.hM + self:px(2)
        for _, line in ipairs(C.wrapText(KG.T(section[2]), self.fontS, colW)) do
            self:drawText(line, cols[col], y, 0.92, 0.92, 0.88, 1, self.fontS)
            y = y + self.hS
        end
        y = y + self:px(14)
    end
end

-- Strongest to weakest: rank, name, five big example cards, what it is. Taller than the window, so
-- it scrolls (mouse wheel, or drag the gold bar on the right).
function HW:rankingsLayout()
    local top = self.header + self:px(10)
    local viewH = self.height - top - self:px(10)
    local rowH = self:px(104)
    return top, viewH, rowH, #(self.info.rows or C.HAND_RANKINGS) * rowH
end

function HW:clampScroll()
    local _, viewH, _, contentH = self:rankingsLayout()
    self.scrollY = math.max(0, math.min(self.scrollY or 0, math.max(0, contentH - viewH)))
end

function HW:onMouseWheel(del)
    if self.page ~= "rankings" then return false end
    self.scrollY = (self.scrollY or 0) + del * self:px(60)
    self:clampScroll()
    return true
end

-- The scroll bar: track x, y, w, h and the thumb's y and height.
function HW:barRect()
    local top, viewH, _, contentH = self:rankingsLayout()
    local thumbH = math.max(self:px(30), viewH * viewH / contentH)
    local frac = (contentH > viewH) and (self.scrollY or 0) / (contentH - viewH) or 0
    return self.width - self:px(16), top, self:px(8), viewH, top + frac * (viewH - thumbH), thumbH
end

function HW:onMouseDown(x, y)
    if self.page == "rankings" then
        local trackX, top, trackW, viewH, _, thumbH = self:barRect()
        if x >= trackX - self:px(6) and x <= trackX + trackW + self:px(6) and y >= top and y <= top + viewH then
            self.dragging = { y = y, scroll = self.scrollY or 0, thumbH = thumbH }
            return true
        end
    end
    return ISPanel.onMouseDown(self, x, y)
end

function HW:dragTo(y)
    local d = self.dragging
    local _, viewH, _, contentH = self:rankingsLayout()
    if viewH - d.thumbH <= 0 then return end
    self.scrollY = d.scroll + (y - d.y) * (contentH - viewH) / (viewH - d.thumbH)
    self:clampScroll()
end

function HW:onMouseMove(dx, dy)
    if self.dragging then self:dragTo(self:getMouseY()) return true end
    return ISPanel.onMouseMove(self, dx, dy)
end

function HW:onMouseMoveOutside(dx, dy)
    if self.dragging then self:dragTo(self:getMouseY()) return true end
    return ISPanel.onMouseMoveOutside(self, dx, dy)
end

function HW:onMouseUp(x, y) self.dragging = nil return ISPanel.onMouseUp(self, x, y) end
function HW:onMouseUpOutside(x, y) self.dragging = nil return ISPanel.onMouseUpOutside(self, x, y) end

function HW:drawRankings()
    self:clampScroll()
    local top, viewH, rowH = self:rankingsLayout()
    local rows, texOf = self.info.rows or C.HAND_RANKINGS, self.info.tex or C.cardTexture
    local x0 = self:px(18)
    local nameX = x0 + self:px(40)
    if self.info.rows then
        -- tiles (mahjong): name and what it is on the left, up to 14 tiles on the right
        local tileH = self:px(52)
        local tileW = math.floor(tileH * (self.info.picAspect or 96 / 128))
        local picsX = nameX + self:px(250)
        if self.setStencilRect then self:setStencilRect(0, top, self.width, viewH) end
        for i, row in ipairs(rows) do
            local y = top + (i - 1) * rowH - (self.scrollY or 0)
            if y + rowH > top and y < top + viewH and self.info.picsLeft then
                -- pictures on the left (dice), the name and a wide description beside them
                if i % 2 == 1 then self:drawRect(self:px(8), y, self.width - self:px(30), rowH, 0.35, 0, 0, 0) end
                for k, id in ipairs(row[2]) do
                    local tex = texOf(id)
                    if tex then self:drawTextureScaled(tex, x0 + (k - 1) * (tileW + self:px(4)), y + (rowH - tileH) / 2, tileW, tileH, 1, 1, 1, 1) end
                end
                local tx = x0 + #row[2] * (tileW + self:px(4)) + self:px(16)
                self:drawText(KG.T(row[1]), tx, y + self:px(8), 1, 0.93, 0.75, 1, self.fontM)
                local ly = y + self:px(10) + self.hM
                for _, line in ipairs(C.wrapText(KG.T(row[3]), self.fontS, self.width - tx - self:px(40))) do
                    self:drawText(line, tx, ly, 0.9, 0.9, 0.86, 1, self.fontS)
                    ly = ly + self.hS
                end
            elseif y + rowH > top and y < top + viewH then
                if i % 2 == 1 then self:drawRect(self:px(8), y, self.width - self:px(30), rowH, 0.35, 0, 0, 0) end
                self:drawText(KG.T(row[1]), nameX, y + self:px(8), 1, 0.93, 0.75, 1, self.fontM)
                local ly = y + self:px(10) + self.hM
                for _, line in ipairs(C.wrapText(KG.T(row[3]), self.fontS, self:px(240))) do
                    self:drawText(line, nameX, ly, 0.9, 0.9, 0.86, 1, self.fontS)
                    ly = ly + self.hS
                end
                for k, id in ipairs(row[2]) do
                    local tex = texOf(id)
                    if tex then self:drawTextureScaled(tex, picsX + (k - 1) * (tileW + self:px(2)), y + (rowH - tileH) / 2, tileW, tileH, 1, 1, 1, 1) end
                end
            end
        end
        if self.clearStencilRect then self:clearStencilRect() end
        local trackX, trackY, trackW, trackH, thumbY, thumbH = self:barRect()
        self:drawRect(trackX, trackY, trackW, trackH, 0.6, 0.12, 0.12, 0.12)
        self:drawRect(trackX, thumbY, trackW, thumbH, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
        return
    end
    local cardH = self:px(88)
    local cardW = math.floor(cardH * 80 / 112)
    local cardsX = nameX + self:px(200)
    local textX = cardsX + 5 * (cardW + self:px(4)) + self:px(18)
    local textW = self.width - textX - self:px(30)
    if self.setStencilRect then self:setStencilRect(0, top, self.width, viewH) end
    for i, row in ipairs(rows) do
        local y = top + (i - 1) * rowH - (self.scrollY or 0)
        if y + rowH > top and y < top + viewH then              -- only the rows in view
            if i % 2 == 1 then self:drawRect(self:px(8), y, self.width - self:px(30), rowH, 0.35, 0, 0, 0) end
            local mid = y + rowH / 2
            self:drawText(tostring(i), x0, mid - self.hL / 2, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontL)
            self:drawText(KG.T(row[1]), nameX, mid - self.hM / 2, 1, 0.93, 0.75, 1, self.fontM)
            for k, card in ipairs(row[2]) do
                local tex = texOf(card)
                if tex then self:drawTextureScaled(tex, cardsX + (k - 1) * (cardW + self:px(4)), mid - cardH / 2, cardW, cardH, 1, 1, 1, 1) end
            end
            local lines = C.wrapText(KG.T(row[3]), self.fontS, textW)
            local ly = mid - (#lines * self.hS) / 2
            for _, line in ipairs(lines) do
                self:drawText(line, textX, ly, 0.9, 0.9, 0.86, 1, self.fontS)
                ly = ly + self.hS
            end
        end
    end
    if self.clearStencilRect then self:clearStencilRect() end
    local trackX, trackY, trackW, trackH, thumbY, thumbH = self:barRect()
    self:drawRect(trackX, trackY, trackW, trackH, 0.6, 0.12, 0.12, 0.12)
    self:drawRect(trackX, thumbY, trackW, thumbH, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
end

-- Opens the help for `game` (one help window at a time, on top of everything).
function C.openHelp(game)
    if not C.HELP[game] then return end
    if C.helpWindow then C.helpWindow:onClose() end
    local win = HW:new(game, C.uiScale())
    win:initialise()
    win:addToUIManager()
    if win.bringToTop then win:bringToTop() end
    C.center(win)
    C.helpWindow = win
end
