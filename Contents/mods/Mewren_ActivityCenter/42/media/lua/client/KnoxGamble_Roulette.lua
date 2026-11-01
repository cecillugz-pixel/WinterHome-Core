-- Knox Gamble: the roulette window (client side).
-- Stand at a roulette table and right-click it. Pick a chip, click the layout to lay
-- chips, then Place bets. Everyone at the table bets on the same spin and sees each
-- other's confirmed chips (each player in their own colour). The wheel spins when everyone
-- has bet or sat out, or when the timer runs out. The server decides the number and pays
-- at once; this window then spins the wheel, runs the ball into that pocket, sweeps the
-- losing chips and pays the winners.

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Roulette"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"

local KG = KnoxGamble
local C = KG.Client
local R = KG.Roulette
local Base = KG.TableBase

KG.RouletteWindow = Base:derive("KnoxGambleRoulette")
local RW = KG.RouletteWindow

local BASE_W = 1120
local WHEEL_D = 330                  -- the wheel's size on screen (scale 1)
local LAYOUT_X, LAYOUT_W = 390, 710  -- the layout picture (scale 1)
local CROP_W, CROP_H = 1490, 760     -- layout picture coordinates (make_roulette_art.py UI_CROP)
local SPIN_MS = 5400                 -- matches the spin sound
local SETTLE_MS = 2600               -- winners stay lit this long after the ball drops
local REACH = 2.6
local CHIPS = { 1, 5, 25, 100, 500, 1000 }
local CHIP_COLOURS = { [1] = { 0.85, 0.85, 0.82 }, [5] = { 0.85, 0.2, 0.22 }, [25] = { 0.2, 0.62, 0.35 },
    [100] = { 0.35, 0.35, 0.38 }, [500] = { 0.55, 0.3, 0.75 }, [1000] = { 0.95, 0.58, 0.15 } }
local OUTSIDE = { "low", "even", "red", "black", "odd", "high" }

local textures = {}
local function tex(name)
    if textures[name] == nil then textures[name] = getTexture("media/textures/KnoxGamble/" .. name .. ".png") or false end
    return textures[name] or nil
end

local function ease(t) return 1 - (1 - t) * (1 - t) * (1 - t) end

---------------------------------------------------------------------------
-- The layout: which bet a point is on, and where a bet's chips sit
-- (both in layout picture coordinates, 1490 x 810)
---------------------------------------------------------------------------

function R.spotAt(x, y)
    if x >= 30 and x < 150 and y >= 30 and y < 480 then return { kind = "straight", n = 0 } end
    if x >= 150 and x < 1350 and y >= 30 and y < 480 then
        local col, row = math.floor((x - 150) / 100), math.floor((y - 30) / 150)
        return { kind = "straight", n = col * 3 + (3 - row) }
    end
    if x >= 1350 and x < 1480 and y >= 30 and y < 480 then return { kind = "column", n = 3 - math.floor((y - 30) / 150) } end
    if x >= 150 and x < 1350 and y >= 480 and y < 610 then return { kind = "dozen", n = math.floor((x - 150) / 400) + 1 } end
    if x >= 150 and x < 1350 and y >= 610 and y < 740 then return { kind = OUTSIDE[math.floor((x - 150) / 200) + 1] } end
    return nil
end

function R.spotCentre(bet)
    local k, n = bet.kind, bet.n
    if k == "straight" and n == 0 then return 90, 255 end
    if k == "straight" then
        local col, row = math.floor((n - 1) / 3), 3 - ((n - 1) % 3 + 1)
        return 150 + col * 100 + 50, 30 + row * 150 + 75
    end
    if k == "column" then return 1415, 30 + (3 - n) * 150 + 75 end
    if k == "dozen" then return 150 + (n - 1) * 400 + 200, 545 end
    for i, name in ipairs(OUTSIDE) do if name == k then return 150 + (i - 1) * 200 + 100, 675 end end
    return 0, 0
end

local function keyOf(bet) return bet.kind .. ":" .. tostring(bet.n or "") end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

function RW:new(square, scale)
    local o = ISPanel:new(0, 0, math.floor(BASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.backgroundColor = { r = 0.05, g = 0.06, b = 0.05, a = 0.97 }
    o.topY = o.header + o.pad
    o.layoutW = o:px(LAYOUT_W)
    o.layoutH = math.floor(o.layoutW * CROP_H / CROP_W)
    o.areaH = math.max(o:px(WHEEL_D + 20), o.layoutH)
    o.infoY = o.topY + o.areaH + o.pad
    o.playersY = o.infoY + o.hM + o:px(4)
    o.messageY = o.playersY + o.hS + o:px(8)
    o.row1 = o.messageY + o.hM + o.pad
    o.row2 = o.row1 + o.btnH + o:px(8)
    o:setHeight(o.row2 + o.btnH + o:px(14))
    o.st = { mode = "fun", chips = 0, history = {}, players = {}, staked = 0, phase = "betting" }
    o.spots, o.order, o.lastBets = {}, {}, nil
    o.chip = 5
    o.wheelAngle, o.ballAngle = 0, 0
    o.lastFrame = getTimestampMs()
    return o
end

function RW:createChildren()
    ISPanel.createChildren(self)
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), RW.onLeave, { 0.9, 0.35, 0.3 }, BASE_W - 90, self:px(8), 80)
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), function() if C.openHelp then C.openHelp("roulette") end end, C.GOLD, BASE_W - 240, self:px(8), 140)
    self.chipBtns = {}
    for i, v in ipairs(CHIPS) do
        local b = self:addBtn(v >= 1000 and "$1K" or ("$" .. v), RW.onPickChip, CHIP_COLOURS[v], 20 + (i - 1) * 76, self.row1, 70)
        b.internal = v
        table.insert(self.chipBtns, b)
    end
    self.undoBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Roulette_Undo"), RW.onUndo, C.GOLD, 500, self.row1, 90)
    self.clearBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Roulette_Clear"), RW.onClear, { 0.9, 0.35, 0.3 }, 598, self.row1, 90)
    self.rebetBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Roulette_Rebet"), RW.onRebet, C.GOLD, 696, self.row1, 90)
    self.spinBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Roulette_PlaceBets"), RW.onSpin, { 0.4, 0.85, 0.45 }, BASE_W - 240, self.row1, 220)
    self.modeBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_ForFun"), RW.onMode, C.GOLD, 20, self.row2, 120)
    self.cashInBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_CashInPlaques"), RW.onCashIn, C.GOLD, 150, self.row2, 170)
    self.takeBackBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Roulette_TakeBackMyBets"), RW.onTakeBack, { 0.9, 0.35, 0.3 }, BASE_W - 240, self.row2, 220)
    self.sitOutBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Roulette_SitThisOneOut"), RW.onSitOut, C.GOLD, BASE_W - 470, self.row2, 220)
    self:kgRefresh()
end

function RW:spinning() return self.spin ~= nil or self.awaiting or (self.st.phase or "betting") ~= "betting" end

function RW:totalBet()
    local total = 0
    for _, bet in pairs(self.spots) do total = total + bet.amount end
    return total
end

function RW:bankroll()
    local st = self.st
    return st.mode == "cash" and (st.cash or 0) or (st.chips or 0)
end

function RW:kgRefresh()
    if not self.spinBtn then return end
    local st = self.st
    local busy = self:spinning() or self.pauseReason ~= nil or st.paused ~= nil
    for _, b in ipairs({ self.spinBtn, self.undoBtn, self.clearBtn, self.rebetBtn, self.modeBtn, self.cashInBtn }) do b:setEnable(not busy) end
    for _, b in ipairs(self.chipBtns) do b:setEnable(not busy) end
    self.modeBtn:setEnable(not busy and (st.staked or 0) == 0)       -- (can't switch with bets down)
    self.modeBtn:setTitle(st.mode == "cash" and KG.T("IGUI_KnoxGamble_Blackjack_Cash") or KG.T("IGUI_KnoxGamble_Checkers_ForFun"))
    self.cashInBtn:setVisible((st.plaques or 0) > 0)
    self.rebetBtn:setVisible(self.lastBets ~= nil)
    local total = self:totalBet()
    self.spinBtn:setTitle(total > 0 and (KG.T("IGUI_KnoxGamble_Roulette_PlaceBets2", KG.money(total))) or KG.T("IGUI_KnoxGamble_Roulette_PlaceBets"))
    self.takeBackBtn:setVisible((st.staked or 0) > 0 and (st.phase or "betting") == "betting")
    local people = 0
    for _, p in ipairs(st.players or {}) do people = people + 1 end
    self.sitOutBtn:setVisible((st.staked or 0) == 0 and people > 1 and (st.phase or "betting") == "betting")
    self.sitOutBtn:setTitle(st.sitout and KG.T("IGUI_KnoxGamble_Roulette_JoinThisRound") or KG.T("IGUI_KnoxGamble_Roulette_SitThisOneOut"))
end

-- Your confirmed bets (held by the server).
function RW:mine()
    for _, p in ipairs(self.st.players or {}) do if p.me then return p end end
    return nil
end

-- Chips on the layout ------------------------------------------------------

function RW:addBet(bet, amount)
    local total = self:totalBet()
    if total + (self.st.staked or 0) + amount > KG.maxBet then self.notice = KG.T("IGUI_KnoxGamble_Roulette_TheTableLimitIs", KG.money(KG.maxBet)) return false end
    if total + amount > self:bankroll() and not (self.st.mode == "fun" and self:bankroll() <= 0) then
        self.notice = KG.T(self.st.mode == "cash" and "IGUI_KnoxGamble_Common_NotThatMuchCash" or "IGUI_KnoxGamble_Common_NotThatManyChips")
        return false
    end
    local key = keyOf(bet)
    local spot = self.spots[key]
    if not spot then
        spot = { kind = bet.kind, n = bet.n, amount = 0 }
        self.spots[key] = spot
    end
    spot.amount = spot.amount + amount
    table.insert(self.order, { key = key, amount = amount })
    return true
end

function RW:onPickChip(button) self.chip = button.internal end

function RW:onUndo()
    local last = table.remove(self.order)
    if not last then return end
    local spot = self.spots[last.key]
    if spot then
        spot.amount = spot.amount - last.amount
        if spot.amount <= 0 then self.spots[last.key] = nil end
    end
    self:kgRefresh()
end

function RW:onClear()
    self.spots, self.order = {}, {}
    self:kgRefresh()
end

function RW:onRebet()
    if not self.lastBets then return end
    self:onClear()
    for _, bet in ipairs(self.lastBets) do self:addBet(bet, bet.amount) end
    C.sound("KnoxGambleChipBet")
    self:kgRefresh()
end

-- Mouse: left-click places the chosen chip, right-click takes that bet back.
function RW:layoutPoint(x, y)
    local lx, ly = x - self:px(LAYOUT_X), y - self.topY
    if lx < 0 or ly < 0 or lx >= self.layoutW or ly >= self.layoutH then return nil end
    return lx * CROP_W / self.layoutW, ly * CROP_H / self.layoutH
end

function RW:onMouseDown(x, y)
    local cx, cy = self:layoutPoint(x, y)
    if cx then
        local bet = (not self:spinning() and not self.pauseReason and not self.st.paused) and R.spotAt(cx, cy)
        if bet and self:addBet(bet, self.chip) then
            C.chipClick()
            self.notice = nil
            self:kgRefresh()
        end
        return true
    end
    return ISPanel.onMouseDown(self, x, y)
end

function RW:onRightMouseDown(x, y)
    local cx, cy = self:layoutPoint(x, y)
    if cx and not self:spinning() then
        local bet = R.spotAt(cx, cy)
        if bet and self.spots[keyOf(bet)] then
            self.spots[keyOf(bet)] = nil
            C.chipClick()
            self:kgRefresh()
        end
        return true
    end
    return false
end

-- Buttons ------------------------------------------------------------------

-- Place bets: the chips on the layout are confirmed (the server takes and holds them).
function RW:onSpin()
    if self:spinning() then return end
    local bets = {}
    for _, spot in pairs(self.spots) do table.insert(bets, { kind = spot.kind, n = spot.n, amount = spot.amount }) end
    if #bets == 0 then self.notice = KG.T("IGUI_KnoxGamble_Roulette_ClickTheLayoutTo") return end
    self.awaiting = true
    self.sentStaked = self.st.staked or 0
    C.send("rl_bet", { bets = bets })
    self:kgRefresh()
end
RW.onPlaceBets = RW.onSpin

function RW:onTakeBack() C.send("rl_takeback") end
function RW:onSitOut() C.send("rl_sitout") end
function RW:onMode()
    local mode = self.st.mode == "cash" and "fun" or "cash"
    if not C.cashBlocked(self, mode) then C.send("rl_mode", { mode = mode }) end
end
function RW:onCashIn() C.send("rl_cashin") end
-- The wheel's colours as shown (the result comes as an id).
local COLOUR_TEXT = { red = "IGUI_KnoxGamble_Roulette_Red", black = "IGUI_KnoxGamble_Roulette_Black", green = "IGUI_KnoxGamble_Roulette_Green" }

function RW:onLeave()
    local held = (self.st.staked or 0) > 0 or self:totalBet() > 0
    C.confirm(self, KG.T("IGUI_KnoxGamble_Roulette_LeaveTheRouletteTable", held and KG.T("IGUI_KnoxGamble_Roulette_ChipsGoBack") or ""),
        function() C.send("rl_leave") end)
end

-- Server updates -----------------------------------------------------------

function RW:kgApply(state)
    local before = self.st
    self.st = state
    if state.message then self.notice = state.message end
    self.deadlineAt = state.timeLeft and (getTimestampMs() + state.timeLeft * 1000) or nil
    if self.awaiting then
        -- Confirmed (or spun at once): the chips are the server's now. Refused: they stay.
        if state.result or (state.staked or 0) > (self.sentStaked or 0) then self.spots, self.order = {}, {} end
        self.awaiting = false
    end
    local r = state.result
    if r and r.round ~= self.seenRound then
        self.seenRound = r.round
        local paid = r.mine and (r.returned or 0) or 0
        self.bankBefore = self:bankroll() - (state.mode == "cash" and paid or 0)
        if r.mine then
            self.lastBets = nil
            for _, p in ipairs(r.players or {}) do if p.me then self.lastBets = p.bets end end
        end
        self.spin = { start = getTimestampMs(), result = r, w0 = self.wheelAngle, players = r.players or {} }
        self.notice = KG.T("IGUI_KnoxGamble_Roulette_NoMoreBets")
        C.sound("KnoxGambleRouletteSpin")
    end
    if before and before.phase == "results" and state.phase == "betting" and not self.spin then
        self.notice = state.message or KG.T("IGUI_KnoxGamble_Roulette_PlaceYourBets")
    end
    self:kgRefresh()
end

-- The pocket's angle on the wheel picture (degrees clockwise from 3 o'clock; 0 is at 12 o'clock).
local function pocketAngle(n) return (R.POCKET[n] - 1) * 360 / #R.WHEEL - 90 end

function RW:wheelCentre()
    return self:px(20 + 10) + self:px(WHEEL_D) / 2, self.topY + self:px(10) + self:px(WHEEL_D) / 2
end

-- The ball has dropped: sweep the losers, pay the winners.
function RW:land()
    local spin = self.spin
    self.spin = nil
    local r = spin.result
    self.shown = r
    self.settleUntil = getTimestampMs() + SETTLE_MS
    local dealer = { self:px(LAYOUT_X) + self.layoutW / 2, self.topY - self:px(2) }
    local bank = { self:px(190), self.infoY + self.hM }
    local style = { w = self:px(32), stacks = 1, per = 8, mixed = true }
    local anyWin = false
    for _, p in ipairs(spin.players) do
        for _, spot in ipairs(p.bets or {}) do
            local px, py = self:chipPoint(spot, p.colour)
            local at = { px, py + self:px(12) }
            if R.wins(spot, r.number) then
                local paid = spot.amount * R.PAYS[spot.kind]
                C.anim(self, { kind = "chips", key = "won", amount = spot.amount, from = at, to = at, dur = 900, style = style })
                C.moveChips(self, "won", paid, dealer, { at[1] + self:px(14), at[2] }, 200, 450, style)
                -- your winnings come to you; another player's go off the table toward them
                C.moveChips(self, nil, spot.amount + paid, at, p.me and bank or { at[1], self.topY + self.layoutH + self:px(30) }, 1100, 500, style)
                if p.me then anyWin = true end
            else
                C.moveChips(self, nil, spot.amount, at, dealer, 150, 450, style)
            end
        end
    end
    local where = KG.T("IGUI_KnoxGamble_Roulette_NumberColour", r.number, KG.T(COLOUR_TEXT[r.colour] or COLOUR_TEXT.green))
    local others = {}
    for _, p in ipairs(spin.players) do
        if not p.me and p.net ~= 0 then table.insert(others, p.name .. (p.net > 0 and " +" or " -") .. KG.money(math.abs(p.net))) end
    end
    if r.mine then
        if anyWin then
            C.sound((r.inPlaques or 0) > 0 and "KnoxGamblePlaque" or "KnoxGamblePayout", 300)
            if r.net >= 10 * math.max(1, r.staked) then C.sound("KnoxGambleWin", 600) end
        else
            C.sound("KnoxGambleChipsToPot", 150)
        end
        if C.moodFromResult then C.moodFromResult(self, r.net or 0, (r.net or 0) >= 10 * math.max(1, r.staked)) end
        self.notice = KG.T(r.net > 0 and "IGUI_KnoxGamble_Roulette_ResultWin" or (r.net == 0 and "IGUI_KnoxGamble_Roulette_ResultEven" or "IGUI_KnoxGamble_Roulette_ResultLose"),
            where, KG.money(math.abs(r.net)))
        if (r.inPlaques or 0) > 0 then self.notice = KG.T("IGUI_KnoxGamble_Poker_InPlaques", self.notice, KG.money(r.inPlaques)) end
    else
        C.sound("KnoxGambleChipsToPot", 150)
        self.notice = where .. "."
    end
    if #others > 0 then self.notice = self.notice .. "   " .. table.concat(others, ", ") end
    self:kgRefresh()
end

-- Where a bet's chips sit for a player: a little to the side for each extra player on a spot.
function RW:chipPoint(bet, colour)
    local sx, sy = R.spotCentre(bet)
    local shift = colour and (colour - 1) % 3 * self:px(7) - self:px(7) or 0
    local lift = colour and math.floor((colour - 1) / 3) * self:px(5) or 0
    return self:px(LAYOUT_X) + sx * self.layoutW / CROP_W + shift, self.topY + sy * self.layoutH / CROP_H - lift
end

-- Standing at the table: pause on danger, or if you walk off.
function RW:watch()
    local player = getPlayer()
    if not player then return end
    local health = player:getBodyDamage():getOverallBodyHealth()
    local hurt = self.lastHealth ~= nil and health < self.lastHealth - 0.01
    self.lastHealth = health
    local danger = hurt or C.hostileComing(player)
    -- measured to the nearer half of the table (the server does the same)
    local t = self.st.table or { x = self.tableX, y = self.tableY, z = self.tableZ }
    local away = R.distance(player:getX(), player:getY(), t.x, t.y, t.x2, t.y2) > REACH or math.floor(player:getZ()) ~= t.z
    if danger then self.dangerUntil = getTimestampMs() + 3000 end
    local reason = danger and "danger" or (away and "stood" or nil)
    if not reason and self.dangerUntil and getTimestampMs() < self.dangerUntil then reason = "danger" end
    if reason and not self.pauseReason then
        self.pauseReason = reason
        C.send("rl_pause")
    elseif reason then
        self.pauseReason = reason
    elseif self.pauseReason then
        self.pauseReason = nil
        C.send("rl_resume")
        self.notice = KG.T("IGUI_KnoxGamble_Blackjack_BackAtTheTable")
    end
end

-- Drawing ------------------------------------------------------------------

function RW:drawRotated(texture, cx, cy, size, degrees)
    local a = math.rad(degrees)
    local cs, sn = math.cos(a), math.sin(a)
    local h = size / 2
    local ax, ay = self:getAbsoluteX() + cx, self:getAbsoluteY() + cy
    local function corner(x, y) return ax + x * cs - y * sn, ay + x * sn + y * cs end
    local x1, y1 = corner(-h, -h)
    local x2, y2 = corner(h, -h)
    local x3, y3 = corner(h, h)
    local x4, y4 = corner(-h, h)
    self:drawTextureAllPoint(texture, x1, y1, x2, y2, x3, y3, x4, y4, 1, 1, 1, 1)
end

function RW:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    local dt = math.min(100, now - self.lastFrame)
    self.lastFrame = now
    if now >= self.nextCheck then
        self.nextCheck = now + 500
        self:watch()
        self:kgRefresh()
    end
    -- the wheel turns slowly between spins, fast when spun
    local spin = self.spin
    if spin then
        local t = math.min(1, (now - spin.start) / SPIN_MS)
        self.wheelAngle = spin.w0 + 600 * ease(t)
        -- the ball circles the other way, then drops into the winning pocket and rides it
        self.ballAngle = self.wheelAngle + pocketAngle(spin.result.number) + 1440 * (1 - ease(math.min(1, t * 1.1)))
        spin.t = t
        if t >= 1 then self:land() end
    else
        self.wheelAngle = self.wheelAngle + dt * 0.012
        if self.shown then self.ballAngle = self.wheelAngle + pocketAngle(self.shown.number) end
    end
    if self.settleUntil and now > self.settleUntil then self.settleUntil = nil end
    local st = self.st
    self:drawHeader(KG.T("IGUI_KnoxGamble_Roulette_KnoxGambleRoulette", KG.T(st.mode == "cash" and "IGUI_KnoxGamble_Common_ModeCash" or "IGUI_KnoxGamble_Common_ModeFun")))
    -- the wheel's well
    local x0, y0, d = self:px(20), self.topY, self:px(WHEEL_D + 20)
    self:drawRect(x0, y0, d, d, 1, 0.12, 0.06, 0.03)
    for k = 0, math.max(1, self:px(2)) - 1 do
        self:drawRectBorder(x0 + k, y0 + k, d - 2 * k, d - 2 * k, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    end
    -- the layout
    local lay = tex("Roulette_Layout")
    if lay then
        self:drawTextureScaled(lay, self:px(LAYOUT_X), self.topY, self.layoutW, self.layoutH, 1, 1, 1, 1)
    else
        self:drawRect(self:px(LAYOUT_X), self.topY, self.layoutW, self.layoutH, 1, 0.08, 0.4, 0.23)
    end
end

function RW:render()
    ISPanel.render(self)
    local st = self.st
    local cx, cy = self:wheelCentre()
    local wheel = tex("Roulette_Wheel")
    if wheel then self:drawRotated(wheel, cx, cy, self:px(WHEEL_D), self.wheelAngle) end
    -- the ball
    local spin = self.spin
    local ball = tex("Roulette_Ball")
    if ball and (spin or self.shown) then
        local R0 = self:px(WHEEL_D) / 2
        local t = spin and spin.t or 1
        local r = R0 * 0.84                                       -- the ball track
        if t > 0.72 then                                          -- spiral in, bounce, settle in the pocket
            local u = math.min(1, (t - 0.72) / 0.2)
            r = R0 * (0.84 - 0.37 * u) + R0 * 0.05 * math.sin(u * 9.4) * (1 - u)
        end
        local a = math.rad(self.ballAngle)
        local b = self:px(13)
        self:drawTextureScaled(ball, cx + r * math.cos(a) - b / 2, cy + r * math.sin(a) - b / 2, b, b, 1, 1, 1, 1)
    end
    -- chips on the layout; winning bets glow while they're paid
    local hover = nil
    local mx, my = self:layoutPoint(self:getMouseX(), self:getMouseY())
    if mx and not self:spinning() then hover = R.spotAt(mx, my) end
    -- confirmed bets (everyone's, each with a marker in the player's colour), then your
    -- chips not yet placed (outlined)
    local confirmed = spin and spin.players or (not self.settleUntil and st.players) or {}
    if not spin and self.settleUntil then confirmed = {} end
    for _, p in ipairs(confirmed) do
        local colour = R.PLAYER_COLOURS[p.colour] or C.GOLD
        for _, spot in ipairs(p.bets or {}) do
            local px, py = self:chipPoint(spot, p.colour)
            C.drawChips(self, spot.amount, px, py + self:px(12), self:px(32), 1, 8, true)
            self:drawRect(px - self:px(9), py + self:px(14), self:px(18), self:px(4), 1, colour[1], colour[2], colour[3])
        end
    end
    if not spin then
        for _, spot in pairs(self.spots) do
            local px, py = self:chipPoint(spot, nil)
            C.drawChips(self, spot.amount, px, py + self:px(12), self:px(32), 1, 8, true)
            self:drawRectBorder(px - self:px(18), py - self:px(14), self:px(36), self:px(32), 0.8, 1, 1, 1)
        end
    end
    if self.shown and self.settleUntil then
        local sx, sy = R.spotCentre({ kind = "straight", n = self.shown.number })
        local px, py = self:px(LAYOUT_X) + sx * self.layoutW / CROP_W, self.topY + sy * self.layoutH / CROP_H
        local bw, bh = 100 * self.layoutW / CROP_W, 150 * self.layoutH / CROP_H
        if self.shown.number == 0 then bw, bh = 120 * self.layoutW / CROP_W, 450 * self.layoutH / CROP_H end
        for k = 0, self:px(3) - 1 do
            self:drawRectBorder(px - bw / 2 + k, py - bh / 2 + k, bw - 2 * k, bh - 2 * k, 1, 1, 0.9, 0.3)
        end
    end
    C.drawAnims(self)
    -- under the wheel and layout: the last numbers, the bet, the bankroll
    local hx = self:px(20)
    self:drawText(KG.T("IGUI_KnoxGamble_Roulette_Last"), hx, self.infoY, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontS)
    local box = self.hS + self:px(4)
    local x = hx + getTextManager():MeasureStringX(self.fontS, KG.T("IGUI_KnoxGamble_Roulette_Last")) + self:px(8)
    local history = st.history or {}
    if self.spin then history = { unpack(history, 2) } end   -- don't give away the number mid-spin
    for i = 1, math.min(12, #history) do
        local n = history[i]
        local c = R.colour(n) == "red" and { 0.75, 0.13, 0.15 } or (n == 0 and { 0.1, 0.5, 0.25 } or { 0.12, 0.12, 0.13 })
        self:drawRect(x, self.infoY - self:px(2), box * 1.3, box, 1, c[1], c[2], c[3])
        self:drawTextCentre(tostring(n), x + box * 0.65, self.infoY, 1, 1, 1, 1, self.fontS)
        x = x + box * 1.3 + self:px(4)
    end
    local bank = self.spin and self.bankBefore or self:bankroll()
    local right = KG.T("IGUI_KnoxGamble_Roulette_BetTotal", KG.money(self:totalBet() + (st.staked or 0))) .. "     " ..
        KG.T(st.mode == "cash" and "IGUI_KnoxGamble_Common_CashOnYou" or "IGUI_KnoxGamble_Roulette_ChipsTotal", KG.money(math.max(0, bank)))
    if (st.plaques or 0) > 0 then right = KG.T("IGUI_KnoxGamble_Roulette_InPlaques", right, KG.money(st.plaques)) end
    C.outlineText(self, right, self.width - self:px(20) - getTextManager():MeasureStringX(self.fontS, right), self.infoY, C.MONEY_GREEN, self.fontS)
    -- who's at the table, and the clock
    local px0 = self:px(20)
    for _, p in ipairs(st.players or {}) do
        local colour = R.PLAYER_COLOURS[p.colour] or C.GOLD
        self:drawRect(px0, self.playersY + self:px(2), self.hS - self:px(4), self.hS - self:px(4), 1, colour[1], colour[2], colour[3])
        local text = (p.me and KG.T("IGUI_KnoxGamble_Poker_You") or p.name) .. " " .. (p.staked > 0 and (KG.money(p.staked) .. (p.mode == "fun" and KG.T("IGUI_KnoxGamble_Roulette_Fun") or "")) or (p.sitout and KG.T("IGUI_KnoxGamble_Poker_SittingOut") or KG.T("IGUI_KnoxGamble_Roulette_Betting")))
        self:drawText(text, px0 + self.hS, self.playersY, 1, 1, 1, 1, self.fontS)
        px0 = px0 + self.hS + getTextManager():MeasureStringX(self.fontS, text) + self:px(18)
    end
    if not spin and (st.phase or "betting") == "betting" then
        local clock
        if st.paused then
            clock = KG.T("IGUI_KnoxGamble_Roulette_Paused", st.paused)
        elseif #(st.waiting or {})>0 then
            clock = KG.T("IGUI_KnoxGamble_Roulette_WaitingFor",table.concat(st.waiting,", "))
        elseif self.deadlineAt and (st.staked or 0) + #(st.waiting or {}) > 0 then
            local left = math.max(0, math.ceil((self.deadlineAt - getTimestampMs()) / 1000))
            clock = KG.T("IGUI_KnoxGamble_Roulette_SpinsIn", left, #(st.waiting or {}) > 0 and KG.T("IGUI_KnoxGamble_Roulette_WaitingFor", table.concat(st.waiting, ", ")) or "")
        end
        if clock then
            self:drawTextRight(clock, self.width - self:px(20), self.playersY, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontS)
        end
    end
    local line = self.notice or KG.T("IGUI_KnoxGamble_Roulette_PickAChipClick")
    if hover then
        local amount = self.spots[keyOf(hover)] and self.spots[keyOf(hover)].amount or 0
        for _, bet in ipairs((self:mine() or {}).bets or {}) do
            if keyOf(bet) == keyOf(hover) then amount = amount + bet.amount end
        end
        line = KG.T("IGUI_KnoxGamble_Roulette_PaysTo1", KG.text(R.label(hover)), R.PAYS[hover.kind], amount > 0 and KG.T("IGUI_KnoxGamble_Roulette_YourBet", KG.money(amount)) or "")
    end
    self:drawTextCentre(line, self.width / 2, self.messageY, 1, 1, 1, 1, self.fontM)
    -- the chosen chip
    for _, b in ipairs(self.chipBtns or {}) do
        if b.internal == self.chip then
            for k = 0, self:px(3) - 1 do
                self:drawRectBorder(b.x - self:px(3) + k, b.y - self:px(3) + k, b.width + self:px(6) - 2 * k, b.height + self:px(6) - 2 * k, 1, 1, 0.9, 0.3)
            end
        end
    end
    if self.pauseReason then
        self:drawPause(self.pauseReason == "danger" and nil or KG.T("IGUI_KnoxGamble_Roulette_YouWalkedAwayGo"))
    end
end

---------------------------------------------------------------------------
-- Opening it: right-click a roulette table
---------------------------------------------------------------------------

function C.openRoulette(player, square)
    C.pendingSquare = square
    C.send("rl_open", { x = square:getX(), y = square:getY(), z = square:getZ() })
end

function C.onRouletteCommand(command, args)
    local player = getPlayer()
    if command == "rlState" then
        local win = C.rlWindow
        if not win and C.pendingSquare then
            win = RW:new(C.pendingSquare, C.uiScale())
            win:initialise()
            win:addToUIManager()
            C.center(win)
            C.rlWindow = win
        end
        if win then win:kgApply(args) end
    elseif command == "rlClosed" then
        if C.rlWindow then C.rlWindow:closeWindow("rlWindow") end
        if args.message and player then player:setHaloNote(args.message) end
    end
end

C.onRouletteState=C.onRouletteCommand

local function isRoulette(object)
    local ok, sprite = pcall(function() return object:getSprite() end)
    local name = ok and sprite and sprite:getName()
    return R.tileIndex(name) ~= nil
end

local function onWorldMenu(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    for _, object in ipairs(worldobjects) do
        local square = object.getSquare and object:getSquare()
        local found = isRoulette(object) and square or nil
        if not found and square then
            local objects = square:getObjects()
            for i = 0, objects:size() - 1 do
                if isRoulette(objects:get(i)) then found = square end
            end
        end
        if found then
            -- the right-clicked object rides along (the game ignores it) so first-person mods like
            -- Viewpoint, which only keep options carrying the object you're looking at, offer it too
            local option = context:addOption(KG.T("IGUI_KnoxGamble_Roulette_KnoxGamblePlayRoulette"), player, C.openRoulette, found, object)
            local index
            local list=found:getObjects()
            for i=0,list:size()-1 do
                local sprite=list:get(i):getSprite();index=index or R.tileIndex(sprite and sprite:getName())
            end
            local ax,ay,bx,by=R.halves(found:getX(),found:getY(),index)
            local distance=R.distance(player:getX(),player:getY(),ax,ay,bx,by)
            if C.activeWindow() then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Common_AlreadyPlaying"))
            elseif math.floor(player:getZ())~=found:getZ() or distance>REACH then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Roulette_StandAtTheRoulette"))
            else
                C.addTip(option, KG.T("IGUI_KnoxGamble_Roulette_EuropeanRouletteSingleZero"))
            end
            return
        end
    end
end
-- Reuse this exact detector, seat/power/distance checks and opener for the HUD.
C.interactionBuilders=C.interactionBuilders or {};C.interactionBuilders[#C.interactionBuilders+1]=onWorldMenu
Events.OnFillWorldObjectContextMenu.Add(function(...)
    if C.proximityInteraction then return end
    local ok, err = pcall(onWorldMenu, ...)
    if not ok then print("[KnoxGamble] Roulette menu error: " .. tostring(err)) end
end)

---------------------------------------------------------------------------
-- First person (Viewpoint and the like) builds furniture's 3D shape from the base
-- game's tile geometry only, so the roulette table, whose shape comes in this mod's
-- tileGeometry.txt, would draw as nothing. Copy our shapes in alongside the game's.
---------------------------------------------------------------------------

local function shareTableShapes()
    local ok, err = pcall(function()
        local shapes = TileGeometryManager.getInstance()
        -- roulette: tiles 0-7 (row 0); slot machine: tiles 8-11 (row 1, columns 0-3)
        for _, cell in ipairs({ { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 4, 0 }, { 5, 0 }, { 6, 0 }, { 7, 0 },
                                { 0, 1 }, { 1, 1 }, { 2, 1 }, { 3, 1 } }) do
            local mine = shapes:getGeometry("Mewren_ActivityCenter", R.SPRITE, cell[1], cell[2])
            if mine and not mine:isEmpty() then shapes:copyGeometry("game", R.SPRITE, cell[1], cell[2], mine) end
        end
    end)
    if not ok then print("[KnoxGamble] Couldn't share the roulette table's shape: " .. tostring(err)) end
end
Events.OnGameStart.Add(shareTableShapes)
