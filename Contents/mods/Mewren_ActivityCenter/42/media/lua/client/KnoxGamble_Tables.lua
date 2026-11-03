-- Knox Gamble: Three Card Poker and Texas Hold'em windows (client side).
-- Both need you seated at the table with the deck, pause on danger like
-- blackjack, and scale with the screen.

require "KnoxGamble/KG_Core"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "KnoxGamble_Client"

local KG = KnoxGamble
local C = KG.Client
C.pokerTables = C.pokerTables or {}

local GREEN, RED, BLUE = { 0.4, 0.85, 0.45 }, { 0.9, 0.35, 0.3 }, { 0.5, 0.65, 0.95 }
local function gold() return C.GOLD end

---------------------------------------------------------------------------
-- A scaled window base: px(), fonts, buttons, number boxes, held chips
---------------------------------------------------------------------------

local Base = ISPanel:derive("KnoxGambleTableBase")

function Base:kgInit(square, scale, baseW, baseH)
    self.moveWithMouse = true
    self.backgroundColor = { r = C.FELT[1], g = C.FELT[2], b = C.FELT[3], a = 0.97 }
    self.borderColor = { r = gold()[1], g = gold()[2], b = gold()[3], a = 1 }
    self.scale = scale
    self.fontS, self.fontM, self.fontL = C.fontsFor(scale)
    local tm = getTextManager()
    self.hS, self.hM, self.hL = tm:getFontHeight(self.fontS), tm:getFontHeight(self.fontM), tm:getFontHeight(self.fontL)
    self.tableX, self.tableY, self.tableZ = square:getX(), square:getY(), square:getZ()
    self.pad = self:px(10)
    self.header = math.max(self.hM, self.hS + self:px(10)) + self:px(16)
    self.btnH = self.hS + self:px(10)
    self.nextCheck = 0
end

function Base:px(n) return math.floor(n * self.scale + 0.5) end

function Base:addBtn(text, onClick, color, x, y, w)
    local button = ISButton:new(self:px(x), y, self:px(w or 80), self.btnH, KG.text(text), self, onClick)
    button:initialise()
    button.font = self.fontS
    C.styleButton(button, color or gold())
    self:addChild(button)
    return button
end

function Base:addBox(value, x, y, w)
    local box = ISTextEntryBox:new(tostring(value), self:px(x), y, self:px(w), self.btnH)
    box.font = self.fontS
    box:initialise()
    box:instantiate()
    box:setOnlyNumbers(true)
    self:addChild(box)
    return box
end

function Base:boxValue(box, fallback)
    local v = box and tonumber(box:getText())
    return v and math.floor(v) or fallback
end

-- Chip buttons: b.internal = step, b.box = the box it changes. Hold to repeat (faster the longer).
function Base:addChip(step, box, color, x, y, w)
    local b = self:addBtn((step > 0 and "+" or "-") .. math.abs(step), Base.onChip, color, x, y, w or 58)
    b.internal, b.box = step, box
    self.chips = self.chips or {}
    table.insert(self.chips, b)
    return b
end

function Base:onChip(button)
    if button.repeated then button.repeated = false return end
    self:bump(button)
end

function Base:bump(button, times)
    C.chipClick()
    local v = self:boxValue(button.box, 0) + button.internal * (times or 1)
    button.box:setText(tostring(math.max(button.box.minValue or 0, math.min(KG.maxBet, v))))
end

function Base:repeatChips(now)
    for _, b in ipairs(self.chips or {}) do
        if b.pressed and b.enable and b:getIsVisible() then
            if not b.holdStart then
                b.holdStart, b.nextRepeat = now, now + 400
            elseif now >= b.nextRepeat then
                b.nextRepeat, b.repeated = now + 70, true
                local held = now - b.holdStart
                self:bump(b, held > 3000 and 100 or (held > 1500 and 10 or 1))
            end
        else
            b.holdStart = nil
        end
    end
end

-- Cards in a row; with `prefix`, card i is left out while an animation keyed prefix..i places it.
function Base:drawCards(cards, x, y, w, h, gap, prefix)
    for i, card in ipairs(cards or {}) do
        local tex = C.cardTexture(card)
        if tex and not (prefix and C.hidden(self, prefix .. i)) then
            self:drawTextureScaled(tex, x + (i - 1) * (w + gap), y, w, h, 1, 1, 1, 1)
        end
    end
end

function Base:drawHeader(title)
    self:drawRect(0, 0, self.width, self.header, 0.86, 0.04, 0.045, 0.04)
    self:drawRect(0, self.header-self:px(2), self.width, math.max(1,self:px(2)), 0.96, gold()[1], gold()[2], gold()[3])
    self:drawText(title, self:px(12), math.floor((self.header - self.hM) / 2), gold()[1], gold()[2], gold()[3], 1, self.fontM)
end

function Base:drawPause(text)
    self:drawRect(0, self.header, self.width, self.height - self.header, 0.75, 0, 0, 0)
    local danger = self.pauseReason == "danger"
    self:drawTextCentre(text or (danger and KG.T("IGUI_KnoxGamble_Blackjack_DangerTheGameIs") or KG.T("IGUI_KnoxGamble_Blackjack_YouStoodUpSit")),
        self.width / 2, self.height / 2 - self.hL, danger and 1 or 1, danger and 0.35 or 1, danger and 0.3 or 1, 1,
        danger and self.fontL or self.fontM)
end

function Base:closeWindow(field)
    if self.confirmBox then self.confirmBox:close() end
    self:setVisible(false)
    self:removeFromUIManager()
    if C[field] == self then C[field] = nil end
end

-- Shared with the roulette window (KnoxGamble_Roulette.lua).
KG.TableBase = Base

local function center(win)
    local core = getCore()
    win:setX(math.floor((core:getScreenWidth() - win.width) / 2))
    win:setY(math.floor((core:getScreenHeight() - win.height) / 2))
end

---------------------------------------------------------------------------
-- Three Card Poker
---------------------------------------------------------------------------

KG.ThreeCardWindow = Base:derive("KnoxGambleThreeCard")
local TW = KG.ThreeCardWindow
local TBASE_W, CARD_W, CARD_H = 700, 80, 112
-- The half-moon table (see make_table.py), at scale 1.
local HOUSE_W, HOUSE_H, DEALER_CARDS_Y, PLAYER_CARDS_Y, CARDS_X = 680, 440, 56, 252, 40
local TC_TABLE = "media/textures/KnoxGamble/KnoxGamble_ThreeCardTable.png"
local TC_PAIRPLUS, TC_ANTE, TC_PLAY = { 430, 308 }, { 514, 308 }, { 598, 308 }

function TW:new(square, scale)
    local o = ISPanel:new(0, 0, math.floor(TBASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.backgroundColor = { r = 0.05, g = 0.06, b = 0.05, a = 0.97 }
    o.cardW, o.cardH = o:px(CARD_W), o:px(CARD_H)
    o.feltX, o.feltY = o:px((TBASE_W - HOUSE_W) / 2), o.header + o.pad
    o.feltW, o.feltH = o:px(HOUSE_W), o:px(HOUSE_H)
    o.dealerY = o.feltY + o:px(DEALER_CARDS_Y)          -- where the cards sit; labels go just above
    o.playerY = o.feltY + o:px(PLAYER_CARDS_Y)
    o.messageY = o.feltY + o.feltH + o.pad
    o.walletY = o.messageY + o.hM + o.pad
    o.row1 = o.walletY + o.hS + o.pad
    o.row2 = o.row1 + o.btnH + o:px(6)
    o.row3 = o.row2 + o.btnH + o:px(6)
    o:setHeight(o.row3 + o.btnH + o:px(12))
    o.game = { phase = "betting", mode = "cash", player = {}, dealer = {} }
    o.leaveArmedUntil = 0
    return o
end

function TW:createChildren()
    ISPanel.createChildren(self)
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), TW.onLeave, RED, TBASE_W - 90, self:px(8), 80)
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), function() if C.openHelp then C.openHelp("threecard") end end, gold(), TBASE_W - 240, self:px(8), 140)

    self.anteBox = self:addBox(10, 110, self.row1, 120)
    self.anteBox.minValue = KG.minBet
    self.ppBox = self:addBox(0, 110, self.row3, 120)
    for i, step in ipairs({ 1, 5, 25, 100 }) do
        self:addChip(step, self.anteBox, GREEN, 250 + (i - 1) * 62, self.row1)
        self:addChip(-step, self.anteBox, RED, 250 + (i - 1) * 62, self.row2)
    end
    for i, step in ipairs({ 5, 25 }) do
        self:addChip(step, self.ppBox, GREEN, 250 + (i - 1) * 62, self.row3)
        self:addChip(-step, self.ppBox, RED, 374 + (i - 1) * 62, self.row3)
    end
    self.dealBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Blackjack_Deal"), TW.onDeal, GREEN, TBASE_W - 100, self.row1, 90)

    self.playBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Play"), TW.onPlay, GREEN, 250, self.row1, 160)
    self.foldBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Fold"), TW.onFold, RED, 420, self.row1, 100)
    self:kgRefresh()
end

function TW:kgRefresh()
    if not self.dealBtn then return end

    local g = self.game
    local deciding = g.phase == "decide"
    local paused = self.pauseReason ~= nil or g.paused

    for _, b in ipairs({ self.anteBox, self.ppBox, self.dealBtn }) do b:setVisible(not deciding) end
    for _, b in ipairs(self.chips) do b:setVisible(not deciding) end

    self.playBtn:setVisible(deciding)
    self.foldBtn:setVisible(deciding)
    if deciding then self.playBtn:setTitle(KG.T("IGUI_KnoxGamble_Poker_Play2", KG.money(g.ante))) end
    for _, b in ipairs({ self.dealBtn, self.playBtn, self.foldBtn }) do b:setEnable(not paused) end
    for _, b in ipairs(self.chips) do b:setEnable(not paused) end
end


function TW:onDeal()
    C.send("tc_deal", { ante = self:boxValue(self.anteBox, 10), pairPlus = self:boxValue(self.ppBox, 0) })
end
function TW:onPlay() C.send("tc_play") end
function TW:onFold() C.send("tc_fold") end
function TW:onCashIn() C.send("tc_cashin") end
function TW:onLeave()
    local text = KG.T("IGUI_KnoxGamble_Poker_LeaveTheThreeCard")
    if self.game.phase == "decide" and true then text = KG.T("IGUI_KnoxGamble_Poker_YouLoseYourAnte", text) end
    C.confirm(self, text, function() C.send("tc_leave") end)
end

-- Sounds: the shuffle when you sit down, the deal, Play/Fold, the payout.
function TW:handSounds(before, state)
    if not self.heardShuffle then
        self.heardShuffle = true
        C.sound("KnoxGambleShuffle")
    end
    if state.phase == "decide" and before.phase ~= "decide" then
        C.sound("KnoxGambleChipBet")
        C.dealSounds(6, 250)
    elseif state.phase == "done" and before.phase == "decide" and state.result then
        local r = state.result
        if r.outcome == "fold" then
            C.sound("KnoxGambleCardFold")
            return
        end
        C.sound("KnoxGambleChipBet")
        for i = 1, 3 do C.sound("KnoxGambleCardFlip", 300 + (i - 1) * 180) end
        local net = r.net or 0
        if net > 0 then
            C.sound((r.inPlaques or 0) > 0 and "KnoxGamblePlaque" or "KnoxGamblePayout", 1100)
            if (r.anteBonus or 0) > 0 or (r.pairPlus or 0) > 0 then C.sound("KnoxGambleBonus", 1350) end
        elseif net < 0 then
            C.sound("KnoxGambleCardFold", 1100)
        end
    end
end

-- Three Card animations: chips into the circles, the deal, Play, the reveal, the payout.
function TW:circle(spot) return { self.feltX + self:px(spot[1]), self.feltY + self:px(spot[2] + 14) } end
function TW:cardPos(i, y) return { self.feltX + self:px(CARDS_X) + (i - 1) * (self.cardW + self:px(8)), y } end

function TW:handAnims(before, state)
    local dealer, bank, shoe = C.housePoints(self)
    if state.phase == "decide" and before.phase ~= "decide" then
        C.clearAnims(self)
        C.moveChips(self, "ante", state.ante, bank, self:circle(TC_ANTE), 0, 250)
        C.moveChips(self, "pp", state.pairPlus, bank, self:circle(TC_PAIRPLUS), 0, 250)
        for k = 0, 5 do
            local i, mine = math.floor(k / 2) + 1, k % 2 == 0
            local card = mine and (state.player or {})[i] or (state.dealer or {})[i]
            if card then
                C.anim(self, { kind = "card", key = (mine and "p" or "d") .. i, card = card, from = shoe,
                    to = self:cardPos(i, mine and self.playerY or self.dealerY), w = self.cardW, h = self.cardH,
                    delay = 250 + k * 180, dur = 220 })
            end
        end
    elseif state.phase == "done" and before.phase == "decide" and state.result then
        local r = state.result
        local ante, pp = state.ante or 0, state.pairPlus or 0
        if r.outcome == "fold" then
            C.settleCircle(self, "ante", self:circle(TC_ANTE), ante, 0, dealer, bank, 0)
            C.settleCircle(self, "pp", self:circle(TC_PAIRPLUS), pp, 0, dealer, bank, 0)
            return
        end
        C.moveChips(self, "play", ante, bank, self:circle(TC_PLAY), 0, 250)
        for i = 1, 3 do
            local card = (state.dealer or {})[i]
            if card then
                C.anim(self, { kind = "flip", key = "d" .. i, card = card, to = self:cardPos(i, self.dealerY),
                    w = self.cardW, h = self.cardH, delay = 300 + (i - 1) * 180, dur = 300, showBefore = true })
            end
        end
        -- what each circle gives back
        local anteBack, playBack = 0, 0
        if r.outcome == "win" then anteBack, playBack = 2 * ante, 2 * ante
        elseif r.outcome == "noqualify" then anteBack, playBack = 2 * ante, ante
        elseif r.outcome == "push" then anteBack, playBack = ante, ante end
        anteBack = anteBack + (r.anteBonus or 0)
        C.settleCircle(self, "ante", self:circle(TC_ANTE), ante, anteBack, dealer, bank, 1100)
        C.settleCircle(self, "play", self:circle(TC_PLAY), ante, playBack, dealer, bank, 1100, 250)
        C.settleCircle(self, "pp", self:circle(TC_PAIRPLUS), pp, r.pairPlus or 0, dealer, bank, 1100)
    end
end

local TC_TEXT = {
    win = KG.M("IGUI_KnoxGamble_Checkers_ResultYouWin"), lose = KG.M("IGUI_KnoxGamble_Blackjack_DealerWins"), push = KG.M("IGUI_KnoxGamble_Poker_PushYourBetsAre"),
    noqualify = KG.M("IGUI_KnoxGamble_Poker_DealerDoesnTQualify"), fold = KG.M("IGUI_KnoxGamble_Poker_YouFolded"),
}

function TW:kgApply(state)
    local before = self.game
    self.game = state
    self.notice = state.message
    self:handSounds(before, state)
    self:handAnims(before, state)
    if state.phase == "done" and before.phase == "decide" and state.result then
        C.moodFromResult(self, state.result.net or 0, (state.result.anteBonus or 0) > 0)
    end
    self:kgRefresh()
end

function TW:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    self:repeatChips(now)
    if now >= self.nextCheck then
        self.nextCheck = now + 500
        C.watchSeat(self, "tc_")
        self:kgRefresh()
    end
    self:drawHeader(KG.T("IGUI_KnoxGamble_Poker_KnoxGambleThreeCard"))
    C.drawFelt(self, TC_TABLE)
end

function TW:render()
    ISPanel.render(self)
    local g = self.game
    local left = self.feltX + self:px(CARDS_X)
    local r = g.result
    local dealerLabel = KG.T("IGUI_KnoxGamble_Poker_Dealer", (g.phase == "done" and r) and ("   " .. r.dealerHand .. (r.qualifies and "" or KG.T("IGUI_KnoxGamble_Poker_DoesntQualify")))
        or KG.T("IGUI_KnoxGamble_Poker_NeedsQueenHigh"))
    self:drawText(dealerLabel, left, self.dealerY - self.hM - self:px(2), gold()[1], gold()[2], gold()[3], 1, self.fontM)
    self:drawCards(g.dealer, left, self.dealerY, self.cardW, self.cardH, self:px(8), "d")
    local message = self.notice or ""
    if g.phase == "done" and r then
        local parts = {}
        if r.anteBonus and r.anteBonus > 0 then table.insert(parts, KG.T("IGUI_KnoxGamble_Poker_AnteBonus", KG.money(r.anteBonus))) end
        if r.pairPlus and r.pairPlus > 0 then table.insert(parts, KG.T("IGUI_KnoxGamble_Poker_PairPlus", KG.money(r.pairPlus))) end
        local net = r.net or 0
        message = (KG.text(TC_TEXT[r.outcome]) or "") .. (net > 0 and ("  +" .. KG.money(net)) or (net < 0 and ("  -" .. KG.money(-net)) or ""))
            .. (#parts > 0 and ("  (" .. table.concat(parts, ", ") .. ")") or "")
        if r.inPlaques and r.inPlaques > 0 then message = KG.T("IGUI_KnoxGamble_Poker_InPlaques", message, KG.money(r.inPlaques)) end
    end
    self:drawTextCentre(message, self.width / 2, self.messageY, 1, 1, 1, 1, self.fontM)
    self:drawText(KG.T("IGUI_KnoxGamble_Poker_You2", (g.hand and ("   " .. g.hand) or "")), left, self.playerY - self.hM - self:px(2), gold()[1], gold()[2], gold()[3], 1, self.fontM)
    self:drawCards(g.player, left, self.playerY, self.cardW, self.cardH, self:px(8), "p")
    -- the bets in their circles: the hand's bets while you decide, otherwise your next bets
    -- (the hand's chips move off the circles in the settle animation)
    local deciding = g.phase == "decide"
    local ante = deciding and g.ante or self:boxValue(self.anteBox, 0)
    local pairPlus = deciding and g.pairPlus or self:boxValue(self.ppBox, 0)
    if not C.hidden(self, "ante") then C.drawCircleBet(self, TC_ANTE, ante) end
    if not C.hidden(self, "pp") then C.drawCircleBet(self, TC_PAIRPLUS, pairPlus) end
    C.drawBankroll(self, ((g.cash or 0) or (g.chips or 0)) + (g.plaques or 0))
    local wallet = (KG.T("IGUI_KnoxGamble_Blackjack_CashOnYou", KG.money(g.cash))) or (KG.T("IGUI_KnoxGamble_Blackjack_ChipsForFun", tostring(g.chips or 0)))
    if (g.plaques or 0) > 0 then wallet = KG.T("IGUI_KnoxGamble_Blackjack_InPlaques", wallet, KG.money(g.plaques)) end
    self:drawTextRight(wallet, self.width - self:px(12), self.walletY, gold()[1], gold()[2], gold()[3], 1, self.fontS)
    if g.phase ~= "decide" then
        local ty = math.floor((self.btnH - self.hS) / 2)
        self:drawTextRight(KG.T("IGUI_KnoxGamble_Poker_AnteAmount"), self:px(106), self.row1 + ty, 1, 1, 1, 1, self.fontS)
        self:drawTextRight(KG.T("IGUI_KnoxGamble_Poker_PairPlusAmount"), self:px(106), self.row3 + ty, 1, 1, 1, 1, self.fontS)
    else
        self:drawText(KG.T("IGUI_KnoxGamble_Poker_Ante", KG.money(g.ante), (g.pairPlus or 0) > 0 and KG.T("IGUI_KnoxGamble_Poker_PairPlusBet", KG.money(g.pairPlus)) or ""),
            self:px(20), self.row1 + math.floor((self.btnH - self.hS) / 2), 1, 1, 1, 1, self.fontS)
    end
    C.drawAnims(self)
    if self.pauseReason then self:drawPause() end
end

function C.openThreeCard(player, square)
    C.pendingSquare = square
    C.send("tc_open", { x = square:getX(), y = square:getY(), z = square:getZ() })
end

---------------------------------------------------------------------------
-- Texas Hold'em: the setup panel
---------------------------------------------------------------------------

KG.PokerSetup = Base:derive("KnoxGamblePokerSetup")
local SW = KG.PokerSetup
local BLIND_TEXT = { "$1 / $2", "$5 / $10", "$25 / $50" }
local BUYIN_BB = { 50, 100, 200 }

function SW:new(square, scale)
    local o = ISPanel:new(0, 0, math.floor(460 * scale), 300)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.square = square
    o.choice = { mode = "cash", blinds = 1, buyIn = 2, ais = 3 }
    o.rowH = o.btnH + o:px(8)
    o:setHeight(o.header + o.pad + o.rowH * 5 + o.btnH + o:px(16))
    return o
end

function SW:createChildren()
    ISPanel.createChildren(self)
    local y = self.header + self.pad

    self.blindBtn = self:addBtn("", SW.onBlinds, gold(), 230, y + self.rowH, 200)
    self.buyBtn = self:addBtn("", SW.onBuyIn, gold(), 230, y + self.rowH * 2, 200)
    self.aiBtn = self:addBtn("", SW.onAIs, gold(), 230, y + self.rowH * 3, 200)
    local by = y + self.rowH * 5
    self:addBtn(KG.T("IGUI_KnoxGamble_Poker_OpenTable"), SW.onOpen, GREEN, 20, by, 200)
    self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Cancel"), SW.onCancel, RED, 240, by, 200)
    self:kgRefresh()
end

function SW:buyInAmount()
    local big = ({ 2, 10, 50 })[self.choice.blinds]
    return big * BUYIN_BB[self.choice.buyIn]
end

function SW:kgRefresh()
    local c = self.choice

    self.blindBtn:setTitle(BLIND_TEXT[c.blinds])
    self.buyBtn:setTitle(KG.T("IGUI_KnoxGamble_Poker_BigBlinds", KG.money(self:buyInAmount()), BUYIN_BB[c.buyIn]))
    self.aiBtn:setTitle(c.ais == 0 and KG.T("IGUI_KnoxGamble_Poker_NoneFriendsOnly") or tostring(c.ais))
end


function SW:onBlinds() self.choice.blinds = self.choice.blinds % #BLIND_TEXT + 1 self:kgRefresh() end
function SW:onBuyIn() self.choice.buyIn = self.choice.buyIn % #BUYIN_BB + 1 self:kgRefresh() end
function SW:onAIs() self.choice.ais = (self.choice.ais + 1) % 6 self:kgRefresh() end
function SW:onCancel() self:closeWindow("setupWindow") end
function SW:onOpen()
    local c = self.choice
    C.pendingSquare = self.square
    C.send("pk_host", { x = self.tableX, y = self.tableY, z = self.tableZ, mode = c.mode, blinds = c.blinds,
        buyInBB = BUYIN_BB[c.buyIn], ais = c.ais })
    self:closeWindow("setupWindow")
end

function SW:prerender()
    ISPanel.prerender(self)
    self:drawHeader(KG.T("IGUI_KnoxGamble_Poker_KnoxGambleTexasHold"))
end

function SW:render()
    ISPanel.render(self)
    local y = self.header + self.pad + math.floor((self.btnH - self.hS) / 2)
    for i, label in ipairs({ KG.T("IGUI_KnoxGamble_Poker_Stakes"), KG.T("IGUI_KnoxGamble_Poker_Blinds"), KG.T("IGUI_KnoxGamble_Poker_BuyIn"), KG.T("IGUI_KnoxGamble_Poker_ComputerPlayers") }) do
        self:drawText(label, self:px(20), y + (i - 1) * self.rowH, 1, 1, 1, 1, self.fontS)
    end
    local note = self.choice.ais>0 and getText("IGUI_WinterHome0844_afd6c66cb6d6") or KG.T("IGUI_KnoxGamble_Poker_YouLlBuyIn", KG.money(self:buyInAmount()))
        or KG.T("IGUI_KnoxGamble_Poker_ChipsAreJustFor")
    self:drawText(note, self:px(20), y + 4 * self.rowH, gold()[1], gold()[2], gold()[3], 1, self.fontS)
end

function C.openPokerSetup(player, square)
    if C.setupWindow then return end
    local win = SW:new(square, C.uiScale())
    win:initialise()
    win:addToUIManager()
    center(win)
    C.setupWindow = win
end

function C.joinPoker(player, square)
    C.pendingSquare = square
    C.send("pk_join", { x = square:getX(), y = square:getY(), z = square:getZ() })
end

---------------------------------------------------------------------------
-- Texas Hold'em: the table
---------------------------------------------------------------------------

KG.PokerWindow = Base:derive("KnoxGamblePoker")
local PW = KG.PokerWindow
local PBASE_W, FELT_W, FELT_H = 1100, 1060, 520
local SEAT_W, SEAT_H, SEAT_CARD_W, SEAT_CARD_H = 270, 104, 56, 78
local BOARD_Y, BOARD_CARD_W, BOARD_CARD_H, BOARD_GAP = 205, 80, 112, 10
-- Seat spots (centers at scale 1, inside the felt), kept so every box stays on the table; "you" are always slot 1.
local SPOTS = { { 530, 446 }, { 160, 372 }, { 160, 135 }, { 530, 84 }, { 900, 135 }, { 900, 372 } }
-- The top seats show their hand above the box, the bottom ones below it.
local TOP_SLOT = { [3] = true, [4] = true, [5] = true }
-- Where each seat's bet sits on the felt (bottom-centre of the chips), by slot, and the pot.
local BET_SPOTS = { { 715, 440 }, { 345, 405 }, { 105, 228 }, { 345, 120 }, { 715, 175 }, { 955, 310 } }
local POT_SPOT, POT_TEXT_X = { 480, 192 }, 555
local CHIP_SPREAD = 1.08          -- Hold'em stacks stand apart with a small gap
local TABLE_TEX, SLOT_TEX = "media/textures/KnoxGamble/KnoxGamble_PokerTable.png", "media/textures/KnoxGamble/KnoxGamble_CardSlot.png"
local LAYOUT = { [1] = { 1 }, [2] = { 1, 4 }, [3] = { 1, 3, 5 }, [4] = { 1, 2, 4, 6 }, [5] = { 1, 2, 3, 5, 6 }, [6] = { 1, 2, 3, 4, 5, 6 } }

function PW:new(square, scale)
    local o = ISPanel:new(0, 0, math.floor(PBASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.backgroundColor = { r = 0.05, g = 0.06, b = 0.05, a = 0.97 }
    o.feltX, o.feltY = o:px((PBASE_W - FELT_W) / 2), o.header + o.pad
    o.feltW, o.feltH = o:px(FELT_W), o:px(FELT_H)
    o.logY = o.feltY + o.feltH + o.pad
    o.statusY = o.logY + o.hS * 3 + o.pad
    o.row1 = o.statusY + o.hM + o.pad
    o:setHeight(o.row1 + o.btnH + o:px(14))
    o.st = { seats = {}, board = {}, log = {} }
    o.leaveArmedUntil = 0
    return o
end

function PW:createChildren()
    ISPanel.createChildren(self)
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), PW.onLeave, RED, PBASE_W - 90, self:px(8), 80)
    self.historyBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_History"), PW.onHistory, gold(), PBASE_W - 200, self:px(8), 100)
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), function() if C.openHelp then C.openHelp("holdem") end end, gold(), PBASE_W - 350, self:px(8), 140)
    local y = self.row1
    self.foldBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Fold"), PW.onFold, RED, 20, y, 90)
    self.callBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Check"), PW.onCall, GREEN, 120, y, 150)
    self.raiseBox = self:addBox(0, 290, y, 120)
    self.halfBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_12Pot"), PW.onHalf, gold(), 420, y, 80)
    self.potBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Pot"), PW.onPot, gold(), 508, y, 70)
    self.allInBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Blackjack_AllIn"), PW.onAllIn, { 0.95, 0.6, 0.2 }, 586, y, 80)
    self.raiseBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Raise"), PW.onRaise, BLUE, 676, y, 140)
    self.rebuyBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Rebuy"), PW.onRebuy, GREEN, 830, y, 110)
    self:kgRefresh()
end

function PW:kgRefresh()
    if not self.foldBtn then return end
    local st = self.st
    local legal = st.legal
    local mine = legal ~= nil and not st.paused and not self.pauseReason
    for _, b in ipairs({ self.foldBtn, self.callBtn, self.raiseBox, self.halfBtn, self.potBtn, self.allInBtn, self.raiseBtn }) do
        b:setVisible(legal ~= nil)
    end
    for _, b in ipairs({ self.foldBtn, self.callBtn, self.halfBtn, self.potBtn, self.allInBtn, self.raiseBtn }) do b:setEnable(mine) end
    if legal then
        self.callBtn:setTitle(legal.check and KG.T("IGUI_KnoxGamble_Poker_Check") or (KG.T("IGUI_KnoxGamble_Poker_Call", KG.money(legal.call))))
        local canRaise = legal.maxTo ~= nil
        for _, b in ipairs({ self.raiseBox, self.halfBtn, self.potBtn, self.allInBtn, self.raiseBtn }) do b:setVisible(canRaise) end
        if canRaise then
            self.raiseBtn:setTitle(KG.T((legal.toCall or 0) <= 0 and "IGUI_KnoxGamble_Poker_BetButton" or "IGUI_KnoxGamble_Poker_RaiseToButton", KG.money(self:raiseTarget())))
        end
    end
    self.rebuyBtn:setVisible(st.canRebuy == true)
end

-- The raise amount from the box, kept legal.
function PW:raiseTarget()
    local legal = self.st.legal
    if not legal or not legal.maxTo then return 0 end
    local v = self:boxValue(self.raiseBox, legal.minTo)
    return math.max(legal.minTo, math.min(legal.maxTo, v))
end

function PW:setRaise(to)
    local legal = self.st.legal
    if not legal or not legal.maxTo then return end
    self.raiseBox:setText(tostring(math.max(legal.minTo, math.min(legal.maxTo, math.floor(to)))))
    self:kgRefresh()
end

function PW:myBet()
    local st = self.st
    return st.you and st.seats[st.you] and st.seats[st.you].bet or 0
end

function PW:onFold() C.send("pk_act", { kind = "fold" }) end
function PW:onCall()
    local legal = self.st.legal
    C.send("pk_act", { kind = legal and legal.check and "check" or "call" })
end
function PW:onRaise() C.send("pk_act", { kind = "raise", to = self:raiseTarget() }) end
function PW:onAllIn() self:setRaise(self.st.legal and self.st.legal.maxTo or 0) end
function PW:onHalf()
    local legal = self.st.legal
    local current = self:myBet() + (legal.toCall or 0)
    self:setRaise(current + math.floor((self.st.pot + (legal.toCall or 0)) / 2))
end
function PW:onPot()
    local legal = self.st.legal
    local current = self:myBet() + (legal.toCall or 0)
    self:setRaise(current + self.st.pot + (legal.toCall or 0))
end
function PW:onRebuy() C.send("pk_rebuy") end
function PW:onHistory()
    self.showHistory = not self.showHistory
    self.historyBtn:setTitle(KG.T(self.showHistory and "IGUI_KnoxGamble_Poker_BackToTable" or "IGUI_KnoxGamble_Poker_History"))
end

-- The History view: the last few hands over the felt, newest first.
function PW:drawHistory()
    local x0, y0, w, h = self.feltX, self.feltY, self.feltW, self.feltH
    self:drawRect(x0, y0, w, h, 0.95, 0.03, 0.05, 0.04)
    self:drawRectBorder(x0, y0, w, h, 1, gold()[1], gold()[2], gold()[3])
    local list = self.st.history or {}
    local x, y = x0 + self:px(16), y0 + self:px(12)
    if #list == 0 then
        self:drawText(KG.T("IGUI_KnoxGamble_Poker_HistoryEmpty"), x, y, 1, 1, 1, 1, self.fontM)
        return
    end
    local cw, ch, gap = self:px(32), self:px(45), self:px(4)
    for k = #list, 1, -1 do
        local hand = list[k]
        local rows = #(hand.shown or {}) > 0 and 2 or 1
        if y + rows * (ch + gap) > y0 + h - self:px(6) then break end
        self:drawText(KG.T("IGUI_KnoxGamble_Poker_HistoryHand", hand.handNo), x, y + (ch - self.hS) / 2, gold()[1], gold()[2], gold()[3], 1, self.fontS)
        local cx = x + self:px(90)
        for _, card in ipairs(hand.board or {}) do
            self:drawTextureScaled(C.cardTexture(card), cx, y, cw, ch, 1, 1, 1, 1)
            cx = cx + cw + gap
        end
        local lines = {}
        for _, wn in ipairs(hand.winners or {}) do
            table.insert(lines, wn.hand and KG.T("IGUI_KnoxGamble_Poker_WinsWith", wn.name, KG.money(wn.amount), wn.hand)
                or KG.T("IGUI_KnoxGamble_Poker_Wins", wn.name, KG.money(wn.amount)))
        end
        self:drawText(table.concat(lines, ";  "), x + self:px(90) + 5 * (cw + gap) + self:px(12), y + (ch - self.hS) / 2, 1, 0.9, 0.5, 1, self.fontS)
        y = y + ch + gap
        if #(hand.shown or {}) > 0 then
            local sx = x + self:px(90)
            for _, sh in ipairs(hand.shown) do
                if sx > x0 + w - self:px(200) then break end
                self:drawText(sh.name, sx, y + (ch - self.hS) / 2, 0.85, 0.9, 0.85, 1, self.fontS)
                sx = sx + getTextManager():MeasureStringX(self.fontS, sh.name) + self:px(6)
                for _, card in ipairs(sh.cards or {}) do
                    self:drawTextureScaled(C.cardTexture(card), sx, y, cw, ch, 1, 1, 1, 1)
                    sx = sx + cw + gap
                end
                local label = tostring(sh.hand or "")
                self:drawText(label, sx + self:px(4), y + (ch - self.hS) / 2, 0.75, 0.8, 0.75, 1, self.fontS)
                sx = sx + self:px(4) + getTextManager():MeasureStringX(self.fontS, label) + self:px(18)
            end
            y = y + ch + gap
        end
        y = y + self:px(8)
    end
end
function PW:onLeave()
    local st = self.st
    local me = st.you and st.seats[st.you]
    local text = KG.T("IGUI_KnoxGamble_Poker_LeaveTheTexasHold")
    if me and not me.folded and me.cards[1] and st.street ~= "done" and st.street ~= "waiting" then
        text = KG.T("IGUI_KnoxGamble_Poker_ThisFoldsYourHand", text)
    end
    if me and (me.stack or 0) > 0 then text = KG.T("IGUI_KnoxGamble_Poker_YourInChipsIs", text, KG.money(me.stack)) end
    C.confirm(self, text, function() C.send("pk_leave") end)
end

-- Seconds left on your turn, counted down here (the server only says how long when your turn starts).
function PW:secondsLeft()
    if not self.turnEndsAt then return nil end
    return math.max(0, math.ceil((self.turnEndsAt - getTimestampMs()) / 1000))
end

-- What each Hold'em action sounds like.
-- What each seat last did, as shown under it (the rules keep these as plain ids).
local ACTION_TEXT = {
    fold = "IGUI_KnoxGamble_Poker_ActionFold", check = "IGUI_KnoxGamble_Poker_ActionCheck", call = "IGUI_KnoxGamble_Poker_ActionCall",
    bet = "IGUI_KnoxGamble_Poker_ActionBet", raise = "IGUI_KnoxGamble_Poker_ActionRaise", ["all in"] = "IGUI_KnoxGamble_Poker_ActionAllIn",
    ["small blind"] = "IGUI_KnoxGamble_Poker_ActionSmallBlind", ["big blind"] = "IGUI_KnoxGamble_Poker_ActionBigBlind",
}
local ACTION_SOUNDS = {
    fold = "KnoxGambleCardFold", check = "KnoxGambleCheck", call = "KnoxGambleChipBet",
    bet = "KnoxGambleChipBet", raise = "KnoxGambleChipBet", ["all in"] = "KnoxGambleAllIn",
}

local function betsOnTable(st)
    local total = 0
    for _, seat in ipairs(st.seats or {}) do total = total + (seat.bet or 0) end
    return total
end

-- Sounds from what changed since the last update: the deal, each player's action,
-- bets going into the pot, the board turning over, the showdown and payout, your turn.
function PW:handSounds(before, state)
    if state.street == "waiting" or not state.handNo then return end
    if state.handNo ~= before.handNo then
        local delay = 0
        if not self.heardShuffle then
            self.heardShuffle = true
            C.sound("KnoxGambleShuffle")
            delay = 900
        end
        C.sound("KnoxGambleChipBet", delay)          -- the blinds
        C.dealSounds(2, delay + 250)
        return
    end
    -- the player whose turn it was has acted
    local actor = before.toAct
    if actor and (state.toAct ~= actor or state.street ~= before.street) and state.seats[actor] then
        local name = ACTION_SOUNDS[state.seats[actor].lastAction or ""]
        if name then C.sound(name) end
    end
    if state.street ~= before.street and betsOnTable(before) > 0 and betsOnTable(state) == 0 and (state.pot or 0) > 0 then
        C.sound("KnoxGambleChipsToPot", 250)
    end
    local had = #(before.board or {})
    for k = had + 1, #(state.board or {}) do C.sound("KnoxGambleCardFlip", 500 + (k - had - 1) * 200) end
    if state.street == "done" and before.street ~= "done" and state.result then
        local shown = false
        for _, seat in ipairs(state.seats) do if seat.shown then shown = true end end
        if shown then C.sound("KnoxGambleCardFlip", 300) end
        local me = state.you and state.seats[state.you]
        local won = 0
        for _, w in ipairs(state.result) do if me and w.name == me.name then won = won + (w.amount or 0) end end
        if won >= 20 * (state.big or 1) then
            C.sound("KnoxGambleBigPayout", 700)
            C.sound("KnoxGambleWin", 900)
        else
            C.sound("KnoxGamblePayout", 700)
        end
    end
    if state.legal and not before.legal then C.sound("KnoxGambleYourTurn", 150) end
end

-- Where things are, by seat index (slots go round the table with you at the bottom).
function PW:slotOf(i)
    local st = self.st
    local n = #(st.seats or {})
    if n == 0 then return 1 end
    local rel = (i - (st.you or 1)) % n + 1
    return LAYOUT[math.min(6, n)][rel] or rel
end

function PW:seatBox(i)
    local spot = SPOTS[self:slotOf(i)]
    local bw, bh = self:px(SEAT_W), self:px(SEAT_H)
    return self.feltX + self:px(spot[1]) - bw / 2, self.feltY + self:px(spot[2]) - bh / 2, bw, bh
end

function PW:seatCard(i, j)
    local x, y, bw, bh = self:seatBox(i)
    local cw, ch = self:px(SEAT_CARD_W), self:px(SEAT_CARD_H)
    return { x + bw - 2 * cw - self:px(14) + (j - 1) * (cw + self:px(6)), y + (bh - ch) / 2 }, cw, ch
end

function PW:seatChips(i)
    local x, y, _, bh = self:seatBox(i)
    return { x + self:px(73), y + bh - self:px(6) }
end

function PW:betSpot(i)
    local spot = BET_SPOTS[self:slotOf(i)]
    return { self.feltX + self:px(spot[1]), self.feltY + self:px(spot[2]) }
end

function PW:potSpot() return { self.feltX + self:px(POT_SPOT[1]), self.feltY + self:px(POT_SPOT[2]) } end

function PW:boardCard(k)
    local cw, gap = self:px(BOARD_CARD_W), self:px(BOARD_GAP)
    local total = 5 * cw + 4 * gap
    return { self.feltX + self.feltW / 2 - total / 2 + (k - 1) * (cw + gap), self.feltY + self:px(BOARD_Y) }
end

-- The dealer's deck, in the middle of the table (top-left corner of a card leaving it).
function PW:deckPoint(w, h)
    return { self.feltX + self.feltW / 2 - w / 2, self.feltY + self:px(140) - h / 2 }
end

-- Animations for what changed: the deal round the table, bets going out, folds,
-- bets swept into the pot, the board, the showdown and the pot going to the winner.
function PW:handAnims(before, state)
    if state.street == "waiting" or not state.handNo then return end
    local betStyle = { w = self:px(30), stacks = 3, per = 6, mixed = false, spread = CHIP_SPREAD }
    local potStyle = { w = self:px(28), stacks = 4, per = 8, mixed = false, spread = CHIP_SPREAD }
    if state.handNo ~= before.handNo then
        C.clearAnims(self)
        local delay = self.dealtOnce and 250 or 1150
        self.dealtOnce = true
        local dealt = {}
        for i, seat in ipairs(state.seats) do
            if not seat.empty and not seat.sittingOut and seat.cards and seat.cards[1] then table.insert(dealt, i) end
        end
        for round = 1, 2 do
            for k, i in ipairs(dealt) do
                local to, cw, ch = self:seatCard(i, round)
                C.anim(self, { kind = "card", key = "s" .. i .. ":" .. round, card = state.seats[i].cards[round] or "Back",
                    from = self:deckPoint(cw, ch), to = to, w = cw, h = ch,
                    delay = delay + ((round - 1) * #dealt + k - 1) * 110, dur = 200 })
            end
        end
        for i, seat in ipairs(state.seats) do      -- the blinds go out
            if (seat.bet or 0) > 0 then
                C.anim(self, { kind = "chips", key = "bet" .. i, amount = seat.bet, from = self:seatChips(i), to = self:betSpot(i),
                    dur = 300, style = betStyle })
            end
        end
        return
    end
    -- the player whose turn it was: a bet going out, or cards thrown in
    local actor = before.toAct
    local done = state.street == "done"
    if actor and (state.toAct ~= actor or state.street ~= before.street) and state.seats[actor] and before.seats[actor] then
        local now, was = state.seats[actor], before.seats[actor]
        if (now.bet or 0) > (was.bet or 0) and not done and state.street == before.street then
            C.anim(self, { kind = "chips", key = "bet" .. actor, amount = now.bet, from = self:seatChips(actor),
                to = self:betSpot(actor), dur = 300, style = betStyle })
        end
        if now.lastAction == "fold" and not was.folded then
            for j = 1, 2 do
                local from, cw, ch = self:seatCard(actor, j)
                C.anim(self, { kind = "card", card = "Back", from = from, to = self:deckPoint(cw, ch), w = cw, h = ch,
                    delay = (j - 1) * 60, dur = 280 })
            end
        end
    end
    -- a betting round ended: everyone's bets slide into the pot
    local beforeBets = 0
    for _, seat in ipairs(before.seats or {}) do beforeBets = beforeBets + (seat.bet or 0) end
    if state.street ~= before.street and beforeBets > 0 then
        local gathered = (before.pot or 0) - beforeBets
        if not done then C.holdChips(self, "pot", gathered, self:potSpot(), 600, potStyle) end
        for i, seat in ipairs(before.seats) do
            if (seat.bet or 0) > 0 then
                C.anim(self, { kind = "chips", amount = seat.bet, from = self:betSpot(i), to = self:potSpot(),
                    delay = 250, dur = 300, style = betStyle })
            end
        end
    end
    -- new board cards: slide out face down, then turn over
    local had = #(before.board or {})
    for k = had + 1, #(state.board or {}) do
        local j = k - had - 1
        local to = self:boardCard(k)
        local cw, ch = self:px(BOARD_CARD_W), self:px(BOARD_CARD_H)
        C.anim(self, { kind = "card", key = "b" .. k, card = "Back", from = self:deckPoint(cw, ch), to = to, w = cw, h = ch,
            delay = 280 + j * 200, dur = 220 })
        C.anim(self, { kind = "flip", key = "b" .. k, card = state.board[k], to = to, w = cw, h = ch,
            delay = 500 + j * 200, dur = 260 })
    end
    -- the end of the hand: hands turn over, the pot goes to the winner(s)
    if done and before.street ~= "done" and state.result then
        for i, seat in ipairs(state.seats) do
            local was = before.seats[i]
            for j = 1, 2 do
                local card = seat.cards and seat.cards[j]
                if card and card ~= "Back" and was and was.cards and was.cards[j] == "Back" then
                    local to, cw, ch = self:seatCard(i, j)
                    C.anim(self, { kind = "flip", key = "s" .. i .. ":" .. j, card = card, to = to, w = cw, h = ch,
                        delay = 300 + (j - 1) * 80, dur = 300, showBefore = true })
                end
            end
        end
        local total = before.pot or 0
        C.holdChips(self, "pot", total - beforeBets, self:potSpot(), 700, potStyle)
        for _, w in ipairs(state.result) do
            for i, seat in ipairs(state.seats) do
                if seat.name == w.name then
                    C.anim(self, { kind = "chips", amount = w.amount, from = self:potSpot(), to = self:seatChips(i),
                        delay = 700, dur = 500, style = potStyle })
                    break
                end
            end
        end
    end
end

function PW:kgApply(state)
    local before = self.st
    self.st = state
    self:handSounds(before, state)
    self:handAnims(before, state)
    -- your turn's clock: set when it starts, kept in step with each update
    if state.legal and state.timeLeft then
        self.turnEndsAt = getTimestampMs() + state.timeLeft * 1000
    elseif not state.legal then
        self.turnEndsAt, self.lastSecond = nil, nil
    end
    if state.message then self.notice = state.message end
    -- a new turn for you: start the raise box at the minimum
    if state.legal and not before.legal and state.legal.minTo then self.raiseBox:setText(tostring(state.legal.minTo)) end
    -- mood: how this hand went for you
    local me = state.you and state.seats[state.you]
    if me then
        if state.handNo ~= before.handNo then self.handStartStack = me.stack + (me.bet or 0) end
        if state.street == "done" and before.street ~= "done" and self.handStartStack then
            C.moodFromResult(self, me.stack - self.handStartStack, false)
        end
    end
    self:kgRefresh()
end

function PW:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    if now >= self.nextCheck then
        self.nextCheck = now + 500
        C.watchSeat(self, "pk_")
        self:kgRefresh()
    end
    -- tick through the last 10 seconds of your turn
    local left = self:secondsLeft()
    if left and left ~= self.lastSecond then
        if self.lastSecond and left <= 10 and left > 0 then C.sound("KnoxGambleTick") end
        self.lastSecond = left
    end
    local st = self.st
    local title = KG.T("IGUI_KnoxGamble_Poker_KnoxGambleTexasHold2")
    if st.mode=="fun" then title=title..getText("IGUI_WinterHome0844_6772969a421e")
    elseif st.small then
        title = title .. "   " .. KG.T("IGUI_KnoxGamble_Poker_TitleStakesCash", KG.money(st.small), KG.money(st.big))
    end
    self:drawHeader(title)
    -- the table: oval felt, rail and logo
    self.tableTex = self.tableTex or getTexture(TABLE_TEX)
    if self.tableTex then
        self:drawTextureScaled(self.tableTex, self.feltX, self.feltY, self.feltW, self.feltH, 1, 1, 1, 1)
    else
        self:drawRect(self.feltX, self.feltY, self.feltW, self.feltH, 1, 0.05, 0.36, 0.2)
    end
end

function PW:drawSeat(seat, index, slot)
    local st = self.st
    local spot = SPOTS[slot]
    local bw, bh = self:px(SEAT_W), self:px(SEAT_H)
    local cx, cy = self.feltX + self:px(spot[1]), self.feltY + self:px(spot[2])
    local x, y = cx - bw / 2, cy - bh / 2
    local turn = st.toAct == index and st.street ~= "done" and st.street ~= "waiting"
    local dim = (seat.folded or seat.empty or seat.sittingOut) and 0.45 or 1
    self:drawRect(x, y, bw, bh, 0.88 * dim, 0.03, 0.06, 0.04)
    local edge = math.max(1, self:px(2))
    for k = 0, edge - 1 do
        if turn then
            self:drawRectBorder(x + k, y + k, bw - 2 * k, bh - 2 * k, 1, 1, 0.85, 0.3)
        else
            self:drawRectBorder(x + k, y + k, bw - 2 * k, bh - 2 * k, 0.8 * dim, gold()[1], gold()[2], gold()[3])
        end
    end
    local tx = x + self:px(8)
    local mine = index == st.you
    local nameColor = mine and { 0.6, 1, 0.6 } or { gold()[1], gold()[2], gold()[3] }
    -- computer players' play style only in debug mode: normally players have to read it from how they play
    local tag = seat.ai and ((isDebugEnabled() and seat.style) or KG.T("IGUI_KnoxGamble_Poker_ComputerTag"))
    local name = seat.name .. (tag and ("  (" .. KG.text(tag) .. ")") or "")
    self:drawText(name, tx, y + self:px(4), nameColor[1], nameColor[2], nameColor[3], dim, self.fontS)
    if not seat.empty then
        C.outlineText(self, KG.money(seat.stack), tx, y + self:px(4) + self.hS, C.MONEY_GREEN, self.fontS)
        local line = ACTION_TEXT[seat.lastAction or ""] and KG.T(ACTION_TEXT[seat.lastAction]) or ""
        if (seat.bet or 0) > 0 then line = line .. "  " .. KG.money(seat.bet) end
        -- their hand, outside the box: under it for the bottom seats, over it for the top ones
        local hand = mine and st.yourHand and (KG.T("IGUI_KnoxGamble_Poker_YouHave", st.yourHand)) or seat.shown
        if hand then
            local hy = TOP_SLOT[slot] and (y - self.hS - self:px(3)) or (y + bh + self:px(3))
            C.outlineText(self, hand, cx, hy, gold(), self.fontS, true)
        end
        if seat.sittingOut then line = KG.T("IGUI_KnoxGamble_Poker_SittingOut") end
        self:drawText(line, tx, y + self:px(4) + self.hS * 2, 0.85, 0.85, 0.85, dim, self.fontS)
        -- their chips, in the box under the text
        C.drawChips(self, seat.stack, x + self:px(73), y + bh - self:px(6), self:px(20), 6, 5, false, CHIP_SPREAD)
        -- this street's bet, out in front of them
        if (seat.bet or 0) > 0 and st.street ~= "done" and not C.hidden(self, "bet" .. index) then
            local spot = BET_SPOTS[slot]
            C.drawChips(self, seat.bet, self.feltX + self:px(spot[1]), self.feltY + self:px(spot[2]), self:px(30), 3, 6, false, CHIP_SPREAD)
        end
        local cw, ch = self:px(SEAT_CARD_W), self:px(SEAT_CARD_H)
        self:drawCards(seat.cards, x + bw - 2 * cw - self:px(14), y + (bh - ch) / 2, cw, ch, self:px(6), "s" .. index .. ":")
    end
    if seat.button then
        local r = self:px(11)
        self:drawRect(x + bw - r, y - r, r * 2, r * 2, 1, 0.95, 0.95, 0.9)
        self:drawTextCentre("D", x + bw, y - r + math.floor((r * 2 - self.hS) / 2), 0.1, 0.1, 0.1, 1, self.fontS)
    end
end

function PW:render()
    ISPanel.render(self)
    local st = self.st
    local n = #st.seats
    if n > 0 then
        local layout = LAYOUT[math.min(6, n)]
        local you = st.you or 1
        for i, seat in ipairs(st.seats) do
            local rel = (i - you) % n + 1
            self:drawSeat(seat, i, layout[rel] or rel)
        end
    end
    -- the middle: pot or result above the board, then the five board slots
    local mx = self.feltX + self.feltW / 2
    local boardY = self.feltY + self:px(BOARD_Y)
    local aboveY = boardY - self.hM - self:px(10)
    if st.street == "done" and st.result then
        local lines = {}
        for _, w in ipairs(st.result) do
            table.insert(lines, w.hand and KG.T("IGUI_KnoxGamble_Poker_WinsWith", w.name, KG.money(w.amount), w.hand)
                or KG.T("IGUI_KnoxGamble_Poker_Wins", w.name, KG.money(w.amount)))
        end
        self:drawTextCentre(table.concat(lines, ";  "), mx, aboveY, 1, 0.9, 0.5, 1, self.fontM)
    elseif st.street == "waiting" then
        self:drawTextCentre(self.notice or KG.T("IGUI_KnoxGamble_Poker_WaitingForPlayers"), mx, aboveY, 1, 1, 1, 1, self.fontM)
    elseif (st.pot or 0) > 0 then
        -- chips already gathered into the pot (this street's bets are still in front of the players)
        local gathered = st.pot
        for _, seat in ipairs(st.seats) do gathered = gathered - (seat.bet or 0) end
        local px, py = self.feltX + self:px(POT_SPOT[1]), self.feltY + self:px(POT_SPOT[2])
        if not C.hidden(self, "pot") then C.drawChips(self, gathered, px, py, self:px(28), 4, 8, false, CHIP_SPREAD) end
        C.outlineText(self, KG.T("IGUI_KnoxGamble_Poker_Pot2", KG.money(st.pot)), self.feltX + self:px(POT_TEXT_X), py - self:px(24) - self.hM, C.MONEY_GREEN, self.fontM)
    end
    local cw, ch, gap = self:px(BOARD_CARD_W), self:px(BOARD_CARD_H), self:px(BOARD_GAP)
    local total = 5 * cw + 4 * gap
    self.slotTex = self.slotTex or getTexture(SLOT_TEX)
    for k = 1, 5 do
        local x = mx - total / 2 + (k - 1) * (cw + gap)
        local card = st.board and st.board[k]
        if card and C.hidden(self, "b" .. k) then
            if self.slotTex then self:drawTextureScaled(self.slotTex, x, boardY, cw, ch, 1, 1, 1, 1) end
        elseif card then
            self:drawTextureScaled(C.cardTexture(card), x, boardY, cw, ch, 1, 1, 1, 1)
        elseif self.slotTex then
            self:drawTextureScaled(self.slotTex, x, boardY, cw, ch, 1, 1, 1, 1)
        else
            self:drawRectBorder(x, boardY, cw, ch, 0.9, gold()[1], gold()[2], gold()[3])
        end
    end
    if self.showHistory then self:drawHistory() end
    -- the status line: your hand, the turn, the timer
    local status
    local left = self:secondsLeft()
    if st.legal then
        status = KG.T("IGUI_KnoxGamble_Poker_YourTurn", (left and ("  (" .. left .. "s)") or ""))
    elseif st.toAct and st.seats[st.toAct] and st.street ~= "done" and st.street ~= "waiting" then
        status = KG.T("IGUI_KnoxGamble_Poker_WaitingFor", st.seats[st.toAct].name)
    else
        status = self.notice or ""
    end
    if st.canRebuy then status = KG.T("IGUI_KnoxGamble_Poker_YouReOutOf", KG.money(st.buyIn)) end
    self:drawText(status, self:px(20), self.statusY, 1, 1, 1, 1, self.fontM)
    -- your turn's clock, in the table's top-right corner
    if st.legal and left then
        local bw, bh = self:px(118), self.hS + self.hL + self:px(14)
        local bx, by = self.feltX + self.feltW - bw - self:px(4), self.feltY + self:px(4)
        local urgent = left <= 10
        self:drawRect(bx, by, bw, bh, 0.92, 0.03, 0.06, 0.04)
        for k = 0, math.max(1, self:px(2)) - 1 do
            if urgent then
                self:drawRectBorder(bx + k, by + k, bw - 2 * k, bh - 2 * k, 1, 0.95, 0.3, 0.25)
            else
                self:drawRectBorder(bx + k, by + k, bw - 2 * k, bh - 2 * k, 1, gold()[1], gold()[2], gold()[3])
            end
        end
        self:drawTextCentre(KG.T("IGUI_KnoxGamble_Poker_YOURTURN"), bx + bw / 2, by + self:px(5), gold()[1], gold()[2], gold()[3], 1, self.fontS)
        local c = urgent and { 1, 0.35, 0.3 } or { 1, 1, 1 }
        self:drawTextCentre(string.format("0:%02d", left), bx + bw / 2, by + self:px(7) + self.hS, c[1], c[2], c[3], 1, self.fontL)
    end
    -- the last few things that happened, under the table
    local log = st.log or {}
    local first = math.max(1, #log - 2)
    for k = first, #log do
        self:drawText(log[k], self:px(20), self.logY + (k - first) * self.hS, 0.8, 0.85, 0.8, 0.9, self.fontS)
    end
    C.drawAnims(self)
    if self.pauseReason then
        self:drawPause()
    elseif st.paused then
        self:drawPause(KG.T("IGUI_KnoxGamble_Poker_PausedIsAwayFrom", st.paused))
    end
end

---------------------------------------------------------------------------
-- Messages from the server
---------------------------------------------------------------------------

local function openWindow(field, class)
    if C[field] then return C[field] end
    local square = C.pendingSquare
    if not square then return nil end
    local win = class:new(square, C.uiScale())
    win:initialise()
    win:addToUIManager()
    center(win)
    C[field] = win
    return win
end

C.center = center

function C.onTableCommand(command, args)
    local player = getPlayer()
    if command == "tcState" then
        local win = openWindow("tcWindow", TW)
        if win then win:kgApply(args) end
    elseif command == "tcClosed" then
        if C.tcWindow then C.tcWindow:closeWindow("tcWindow") end
        if args.message and player then player:setHaloNote(args.message) end
    elseif command == "pkState" then
        local win = openWindow("pkWindow", PW)
        if win then win:kgApply(args) end
    elseif command == "pkClosed" then
        if C.pkWindow then C.pkWindow:closeWindow("pkWindow") end
        if args.message and player then player:setHaloNote(args.message) end
    elseif command == "pkTables" then
        C.pokerTables = args.tables or {}
    elseif C.onRouletteCommand then
        C.onRouletteCommand(command, args)
    end
end

-- Learn where poker tables are when the game starts.
Events.OnGameStart.Add(function() C.send("pk_tables") end)
