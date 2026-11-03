-- Knox Gamble: the slot machine window (client side).
-- Right-click a powered slot machine, pick a bet, pull. The server decides the reels at
-- once; this window spins them, stops them left to right, then pays out.
-- Laid out like the machine's own front: a jackpot marquee (with what your bet would win of
-- it), the reels behind a chrome frame, the pay table beside them (the row you win lights up),
-- and CREDITS / BET / WIN meters.

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Slots"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Roulette"

local KG = KnoxGamble
local C = KG.Client
local SL = KG.Slots
local Base = KG.TableBase

KG.SlotWindow = Base:derive("KnoxGambleSlots")
local SW = KG.SlotWindow

local BASE_W = 860
local SYM = 92                       -- one symbol's size on screen (scale 1)
local REEL_W, GAP = 130, 14
local REELS_X = 34                   -- the reel frame's left edge
local PAY_W = 330                    -- the pay table panel on the right
local STOP_MS = { 1100, 1550, 2000 } -- each reel stops here after the pull
local SPEED = 16                     -- symbols per second while a reel spins
local BET_COLOURS = { [1] = { 0.85, 0.85, 0.82 }, [5] = { 0.85, 0.2, 0.22 }, [25] = { 0.2, 0.62, 0.35 },
    [100] = { 0.35, 0.35, 0.38 }, [1000] = { 0.95, 0.58, 0.15 } }
local RED_LED, GREEN_LED, AMBER = { 1, 0.28, 0.22 }, { 0.45, 1, 0.45 }, { 1, 0.78, 0.3 }
-- the pay table: { symbols, what it pays, the row key from SL.payRow }
local PAYS = {
    { "knox knox knox", "JACKPOT", "knox" }, { "seven seven seven", "300", "seven" }, { "bar3 bar3 bar3", "150", "bar3" },
    { "bar2 bar2 bar2", "100", "bar2" }, { "bar bar bar", "50", "bar" }, { "bell bell bell", "30", "bell" },
    { "orange orange orange", "25", "orange" }, { "lemon lemon lemon", "20", "lemon" }, { "cherry cherry cherry", "20", "cherry" },
    { "bar bar2 bar3", "6", "anybars" }, { "cherry cherry", "8", "cherry2" }, { "cherry", "3", "cherry1" },
}

local textures = {}
local function symbolTexture(name)
    -- All reel stops, including intentionally empty/blank stops, now use the
    -- approved original hi-res symbol sheet. Payout logic remains unchanged.
    if not name then return nil end
    if textures[name] == nil then textures[name] = getTexture("media/textures/KnoxGamble/Slots/Slot_" .. name .. ".png") or false end
    return textures[name] or nil
end

function SW:new(square, scale)
    local o = ISPanel:new(0, 0, math.floor(BASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.backgroundColor = { r = 0.16, g = 0.02, b = 0.03, a = 0.98 }
    o.marqueeY = o.header + o.pad
    o.marqueeH = o.hL + o.hS * 2 + o:px(30)
    o.reelsY = o.marqueeY + o.marqueeH + o:px(18)
    o.reelsH = o:px(SYM * 3)
    o.metersY = o.reelsY + o.reelsH + o:px(18)
    o.metersH = o.hS + o.hM + o:px(12)
    o.messageY = o.metersY + o.metersH + o:px(10)
    o.row1 = o.messageY + o.hM + o.pad
    o.row2 = o.row1 + o.btnH + o:px(8)
    o:setHeight(o.row2 + o.btnH + o:px(14))
    o.st = { mode = "fun", chips = 0, jackpot = SL.JACKPOT_SEED }
    KG.applySandbox()
    o.bet = math.min(5, SL.MAX_BET)        -- the server's slot limit may be lower
    o.pos = { 1, 1, 1 }              -- each reel's position on its strip (symbol on the line)
    o.lastFrame = getTimestampMs()
    return o
end

function SW:createChildren()
    ISPanel.createChildren(self)
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), SW.onLeave, { 0.9, 0.35, 0.3 }, BASE_W - 90, self:px(8), 80)
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), function() if C.openHelp then C.openHelp("slots") end end, C.GOLD, BASE_W - 240, self:px(8), 140)
    self.betBtns = {}
    local col = 0
    for _, v in ipairs(SL.BETS) do
        if v <= SL.MAX_BET then             -- only the bets this server allows
            local b = self:addBtn(v >= 1000 and "$1K" or ("$" .. v), SW.onPickBet, BET_COLOURS[v], REELS_X + col * 76, self.row1, 70)
            b.internal = v
            table.insert(self.betBtns, b)
            col = col + 1
        end
    end
    if #self.betBtns == 0 or SL.MAX_BET < self.bet then self.bet = SL.MAX_BET end
    self.spinBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Slots_Pull"), SW.onSpin, { 0.95, 0.25, 0.2 }, BASE_W - PAY_W - 20, self.row1, PAY_W)
    self.modeBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_ForFun"), SW.onMode, C.GOLD, REELS_X, self.row2, 120)
    self.cashInBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_CashInPlaques"), SW.onCashIn, C.GOLD, REELS_X + 130, self.row2, 170)
    self:kgRefresh()
end

function SW:busy() return self.spin ~= nil or self.awaiting or self.pauseReason ~= nil end

function SW:kgRefresh()
    if not self.spinBtn then return end
    local busy = self:busy()
    for _, b in ipairs({ self.spinBtn, self.modeBtn, self.cashInBtn }) do b:setEnable(not busy) end
    for _, b in ipairs(self.betBtns) do b:setEnable(not busy) end
    self.modeBtn:setTitle(self.st.mode == "cash" and KG.T("IGUI_KnoxGamble_Common_PlayingForCash") or KG.T("IGUI_KnoxGamble_Common_PlayingForFun"))
    self.cashInBtn:setVisible((self.st.plaques or 0) > 0)
    self.spinBtn:setTitle(KG.T("IGUI_KnoxGamble_Slots_PULLTHELEVER", KG.money(self.bet)))
end

function SW:bankroll() return self.st.mode == "cash" and (self.st.cash or 0) or (self.st.chips or 0) end

function SW:onPickBet(button) self.bet = button.internal; C.chipClick(); self:kgRefresh() end
function SW:onMode()
    local mode = self.st.mode == "cash" and "fun" or "cash"
    if not C.cashBlocked(self, mode) then C.send("sl_mode", { mode = mode }) end
end
function SW:onCashIn() C.send("sl_cashin") end
function SW:onLeave() C.send("sl_leave") end

function SW:onSpin()
    if self:busy() then return end
    if self.bet > self:bankroll() and not (self.st.mode == "fun" and self:bankroll() <= 0) then
        self.notice = KG.T(self.st.mode == "cash" and "IGUI_KnoxGamble_Common_NotThatMuchCash" or "IGUI_KnoxGamble_Common_NotThatManyChips")
        return
    end
    self.awaiting = true
    self.bankBefore = self:bankroll()
    self.notice = nil
    self.shown = nil
    C.sound("KnoxGambleSlotLever")
    C.send("sl_spin", { bet = self.bet })
    self:kgRefresh()
end

function SW:kgApply(state)
    self.st = state
    if state.message then self.notice = state.message end
    if state.result and self.awaiting then
        self.spin = { start = getTimestampMs(), result = state.result, from = { self.pos[1], self.pos[2], self.pos[3] }, stopped = 0 }
        C.sound("KnoxGambleSlotSpin", 150)
    end
    self.awaiting = false
    self:kgRefresh()
end

-- The reels have all stopped: show the win.
function SW:finish()
    local r = self.spin.result
    self.spin = nil
    self.shown = r
    self.shownRow = r.won > 0 and SL.payRow(r.symbols[1], r.symbols[2], r.symbols[3]) or nil
    if r.jackpot then
        C.sound("KnoxGambleSlotJackpot")
        self.notice = KG.T("IGUI_KnoxGamble_Slots_JACKPOTYouWin", KG.money(r.won))
    elseif r.won > 0 then
        C.sound("KnoxGambleSlotPayout")
        self.notice = KG.T("IGUI_KnoxGamble_Slots_YouWin", KG.money(r.won))
    else
        self.notice = KG.T("IGUI_KnoxGamble_Slots_NoWinPullAgain")
    end
    if (r.inPlaques or 0) > 0 then self.notice = KG.T("IGUI_KnoxGamble_Poker_InPlaques", self.notice, KG.money(r.inPlaques)) end
    if C.moodFromResult then C.moodFromResult(self, r.won - r.bet, r.jackpot or r.won >= 50 * r.bet) end
    self:kgRefresh()
end

-- Standing at the machine: pause on danger, or if you walk off.
function SW:watch()
    local player = getPlayer()
    if not player then return end
    local health = player:getBodyDamage():getOverallBodyHealth()
    local hurt = self.lastHealth ~= nil and health < self.lastHealth - 0.01
    self.lastHealth = health
    local danger = hurt or C.hostileComing(player)
    local dx, dy = player:getX() - (self.tableX + 0.5), player:getY() - (self.tableY + 0.5)
    local away = math.sqrt(dx * dx + dy * dy) > SL.REACH or math.floor(player:getZ()) ~= self.tableZ
    if danger then self.dangerUntil = getTimestampMs() + 3000 end
    local reason = danger and "danger" or (away and "stood" or nil)
    if not reason and self.dangerUntil and getTimestampMs() < self.dangerUntil then reason = "danger" end
    self.pauseReason = reason
end

function SW:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    if now >= self.nextCheck then
        self.nextCheck = now + 500
        self:watch()
        self:kgRefresh()
    end
    -- the reels: spinning at full speed, each settling onto its stop in turn
    local spin = self.spin
    if spin then
        local t = now - spin.start
        for i = 1, 3 do
            local target = spin.result.stops[i]
            if t >= STOP_MS[i] then
                if self.pos[i] ~= target then
                    self.pos[i] = target
                    C.sound("KnoxGambleSlotStop")
                end
            else
                self.pos[i] = target - (STOP_MS[i] - t) / 1000 * SPEED
            end
        end
        if t >= STOP_MS[3] + 250 then self:finish() end
    end
    self:drawHeader(KG.T("IGUI_KnoxGamble_Slots_KnoxGambleSlotMachine"))
end

local wrap = SL.wrap

-- A vertical fade (rows of thin rectangles): from colour a at the top to b at the bottom.
function SW:fade(x, y, w, h, a, b, alphaA, alphaB)
    local steps = math.max(1, math.floor(h / self:px(3)))
    local sh = h / steps
    for i = 0, steps - 1 do
        local t = i / math.max(1, steps - 1)
        self:drawRect(x, y + i * sh, w, sh + 1, alphaA + (alphaB - alphaA) * t,
            a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t)
    end
end

function SW:frame(x, y, w, h, thick, colour)
    for k = 0, thick - 1 do
        local c = 1 - k / (thick * 1.6)
        self:drawRectBorder(x - k, y - k, w + 2 * k, h + 2 * k, 1, colour[1] * c, colour[2] * c, colour[3] * c)
    end
end

-- A meter: label above a dark display with the amount in LED colour.
function SW:meter(label, value, x, y, w, colour)
    self:drawTextCentre(label, x + w / 2, y, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontS)
    local by = y + self.hS + self:px(2)
    self:drawRect(x, by, w, self.hM + self:px(8), 1, 0.03, 0.03, 0.03)
    self:drawRectBorder(x, by, w, self.hM + self:px(8), 1, 0.45, 0.45, 0.48)
    self:drawTextCentre(value, x + w / 2, by + self:px(4), colour[1], colour[2], colour[3], 1, self.fontM)
end

function SW:render()
    ISPanel.render(self)
    local st = self.st
    local now = getTimestampMs()
    -- the marquee: bulbs chasing round, the jackpot, and what your bet would win of it
    local mx, mw = self:px(20), self.width - self:px(40)
    local my, mh = self.marqueeY, self.marqueeH
    self:fade(mx, my, mw, mh, { 0.45, 0.04, 0.06 }, { 0.22, 0.01, 0.03 }, 1, 1)
    self:frame(mx, my, mw, mh, self:px(3), C.GOLD)
    local step, r = self:px(22), self:px(3)
    local phase = math.floor(now / 160) % 2
    local n = 0
    for bx = mx + step / 2, mx + mw - step / 2, step do
        for _, by in ipairs({ my + self:px(7), my + mh - self:px(7) }) do
            n = n + 1
            local on = (n + phase) % 2 == 0
            self:drawRect(bx - r, by - r, 2 * r, 2 * r, 1, 1, on and 0.92 or 0.6, on and 0.55 or 0.15)
        end
    end
    local jackpot = st.jackpot or SL.JACKPOT_SEED
    self:drawTextCentre(KG.T("IGUI_KnoxGamble_Slots_ProgressiveJackpot"), self.width / 2, my + self:px(14), AMBER[1], AMBER[2], AMBER[3], 1, self.fontS)
    self:drawTextCentre(KG.money(jackpot), self.width / 2, my + self:px(14) + self.hS, RED_LED[1], RED_LED[2], RED_LED[3], 1, self.fontL)
    local share = SL.jackpotShare(jackpot, self.bet)
    local how = self.bet >= SL.FULL_JACKPOT_BET and KG.T("IGUI_KnoxGamble_Slots_JackpotWinsAll", KG.money(self.bet), KG.money(share))
        or KG.T("IGUI_KnoxGamble_Slots_JackpotWinsShare", KG.money(self.bet), KG.money(share), KG.money(SL.FULL_JACKPOT_BET))
    self:drawTextCentre(how, self.width / 2, my + self:px(14) + self.hS + self.hL + self:px(2), 1, 1, 1, 1, self.fontS)
    -- the reels behind a chrome frame
    local rw, gap, sym = self:px(REEL_W), self:px(GAP), self:px(SYM)
    local left = self:px(REELS_X)
    local width = 3 * rw + 2 * gap
    self:drawRect(left - self:px(10), self.reelsY - self:px(10), width + self:px(20), self.reelsH + self:px(20), 1, 0.06, 0.06, 0.07)
    self:frame(left - self:px(10), self.reelsY - self:px(10), width + self:px(20), self.reelsH + self:px(20), self:px(4), { 0.82, 0.83, 0.86 })
    for i = 1, 3 do
        local x = left + (i - 1) * (rw + gap)
        self:drawRect(x, self.reelsY, rw, self.reelsH, 1, 0.98, 0.97, 0.93)
        local pos = self.pos[i]
        local frac = pos - math.floor(pos)
        if self.setStencilRect then self:setStencilRect(x, self.reelsY, rw, self.reelsH) end
        for k = -2, 2 do
            local name = SL.REELS[i][wrap(math.floor(pos) + k)]
            local cy = self.reelsY + self.reelsH / 2 + (k - frac) * sym
            local tex = symbolTexture(name)
            if tex and cy > self.reelsY - sym and cy < self.reelsY + self.reelsH + sym then
                self:drawTextureScaled(tex, x + (rw - sym * 0.86) / 2, cy - sym * 0.43, sym * 0.86, sym * 0.86, 1, 1, 1, 1)
            end
        end
        if self.clearStencilRect then self:clearStencilRect() end
        -- the curve of the drum: darker toward the top and bottom
        self:fade(x, self.reelsY, rw, sym * 0.9, { 0, 0, 0 }, { 0, 0, 0 }, 0.55, 0)
        self:fade(x, self.reelsY + self.reelsH - sym * 0.9, rw, sym * 0.9, { 0, 0, 0 }, { 0, 0, 0 }, 0, 0.55)
        self:drawRectBorder(x, self.reelsY, rw, self.reelsH, 1, 0.55, 0.55, 0.58)
    end
    -- the line, with arrows at both ends; lit gold on a win
    local lineY = self.reelsY + self.reelsH / 2
    local lit = self.shown and self.shown.won > 0 and not self.spin
    local lc = lit and { 1, 0.85, 0.2 } or { 0.9, 0.12, 0.12 }
    self:drawRect(left - self:px(4), lineY - self:px(2), width + self:px(8), self:px(4), 1, lc[1], lc[2], lc[3])
    for _, side in ipairs({ -1, 1 }) do
        local ax = side < 0 and left - self:px(10) or left + width + self:px(10)
        for k = 0, self:px(8) do
            local hgt = self:px(8) - k
            self:drawRect(ax - side * k, lineY - hgt, 1, hgt * 2, 1, lc[1], lc[2], lc[3])
        end
    end
    -- the pay table beside the reels
    self:drawPayPanel(left + width + self:px(30), self.reelsY - self:px(10), self.width - (left + width + self:px(30)) - self:px(20), self.reelsH + self:px(20))
    -- meters: credits, bet, win
    local bank = self.spin and self.bankBefore - self.spin.result.bet or self:bankroll()
    local mw3 = math.floor((width + self:px(20) - self:px(20)) / 3)
    local mx0 = left - self:px(10)
    self:meter(st.mode == "cash" and KG.T("IGUI_KnoxGamble_Slots_CASHONYOU") or KG.T("IGUI_KnoxGamble_Slots_CHIPSFORFUN"), KG.money(math.max(0, bank)), mx0, self.metersY, mw3, GREEN_LED)
    self:meter(KG.T("IGUI_KnoxGamble_Slots_MeterBet"), KG.money(self.bet), mx0 + mw3 + self:px(10), self.metersY, mw3, AMBER)
    local win = (self.shown and not self.spin) and self.shown.won or 0
    self:meter(KG.T("IGUI_KnoxGamble_Slots_MeterWin"), KG.money(win), mx0 + 2 * (mw3 + self:px(10)), self.metersY, mw3, win > 0 and GREEN_LED or { 0.45, 0.45, 0.45 })
    if (st.plaques or 0) > 0 then
        self:drawText(KG.T("IGUI_KnoxGamble_Slots_InPlaques", KG.money(st.plaques)), left + width + self:px(30), self.metersY + self.hS + self:px(6), C.MONEY_GREEN[1], C.MONEY_GREEN[2], C.MONEY_GREEN[3], 1, self.fontS)
    end
    self:drawTextCentre(self.notice or KG.T("IGUI_KnoxGamble_Slots_PickABetAnd"), self.width / 2, self.messageY, 1, 1, 1, 1, self.fontM)
    -- the chosen bet
    for _, b in ipairs(self.betBtns or {}) do
        if b.internal == self.bet then
            for k = 0, self:px(3) - 1 do
                self:drawRectBorder(b.x - self:px(3) + k, b.y - self:px(3) + k, b.width + self:px(6) - 2 * k, b.height + self:px(6) - 2 * k, 1, 1, 0.9, 0.3)
            end
        end
    end
    if self.pauseReason then
        self:drawPause(self.pauseReason == "danger" and nil or KG.T("IGUI_KnoxGamble_Slots_YouWalkedAwayGo"))
    end
end

-- The pay table: what each line pays for your bet (the row you just won lights up).
function SW:drawPayPanel(x, y, w, h)
    self:fade(x, y, w, h, { 0.05, 0.24, 0.13 }, { 0.02, 0.13, 0.07 }, 1, 1)
    self:frame(x, y, w, h, self:px(2), C.GOLD)
    self:drawTextCentre(KG.T("IGUI_KnoxGamble_Slots_PaysXYourBet"), x + w / 2, y + self:px(6), AMBER[1], AMBER[2], AMBER[3], 1, self.fontS)
    local top = y + self.hS + self:px(12)
    local rowH = (h - (top - y) - self:px(8)) / #PAYS
    local icon = math.min(rowH - self:px(3), self:px(24))
    for i, row in ipairs(PAYS) do
        local ry = top + (i - 1) * rowH
        if self.shownRow == row[3] and not self.spin then
            self:drawRect(x + self:px(4), ry - self:px(1), w - self:px(8), rowH, 0.85, 0.55, 0.42, 0.1)
        end
        local ix = x + self:px(12)
        for name in string.gmatch(row[1], "%S+") do
            local tex = symbolTexture(name)
            if tex then self:drawTextureScaled(tex, ix, ry + (rowH - icon) / 2, icon, icon, 1, 1, 1, 1) end
            ix = ix + icon + self:px(3)
        end
        if row[3] == "anybars" then
            self:drawText(KG.T("IGUI_KnoxGamble_Slots_Any3Bars"), ix + self:px(4), ry + (rowH - self.hS) / 2, 0.85, 0.85, 0.85, 1, self.fontS)
        end
        local pay = row[2]
        local colour = pay == "JACKPOT" and RED_LED or C.GOLD
        self:drawTextRight(pay == "JACKPOT" and KG.T("IGUI_KnoxGamble_Slots_JackpotRow") or (pay .. " x"), x + w - self:px(12), ry + (rowH - self.hS) / 2, colour[1], colour[2], colour[3], 1, self.fontS)
    end
end

---------------------------------------------------------------------------
-- Opening it: right-click a slot machine
---------------------------------------------------------------------------

function C.openSlots(player, square)
    C.pendingSlotSquare = square
    C.send("sl_open", { x = square:getX(), y = square:getY(), z = square:getZ() })
end

function C.onSlotCommand(command, args)
    local player = getPlayer()
    if command == "slState" then
        local win = C.slWindow
        if not win and C.pendingSlotSquare then
            win = SW:new(C.pendingSlotSquare, C.uiScale())
            win:initialise()
            win:addToUIManager()
            C.center(win)
            C.slWindow = win
        end
        if win then win:kgApply(args) end
    elseif command == "slClosed" then
        if C.slWindow then C.slWindow:closeWindow("slWindow") end
        if args.message and player then player:setHaloNote(args.message) end
    end
end

-- Slot messages come through the same route as roulette's (KnoxGamble_Tables).
local roulette = C.onRouletteCommand
function C.onRouletteCommand(command, args)
    if command == "slState" or command == "slClosed" then return C.onSlotCommand(command, args) end
    if roulette then return roulette(command, args) end
end

local function onWorldMenu(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    for _, object in ipairs(worldobjects) do
        local square = object.getSquare and object:getSquare()
        if square and SL.machineOn(square) then
            -- the right-clicked object rides along so Viewpoint (first person) offers it too
            local option = context:addOption(KG.T("IGUI_KnoxGamble_Slots_KnoxGamblePlayThe"), player, C.openSlots, square, object)
            local dx, dy = player:getX() - (square:getX() + 0.5), player:getY() - (square:getY() + 0.5)
            if C.activeWindow() then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Common_AlreadyPlaying"))
            elseif not SL.powered(square) then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Slots_NoPowerSlotMachines"))
            elseif math.sqrt(dx * dx + dy * dy) > SL.REACH then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Slots_StandAtTheSlot"))
            else
                C.addTip(option, KG.T("IGUI_KnoxGamble_Slots_ThreeReelsOneLine"))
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
    if not ok then print("[KnoxGamble] Slot machine menu error: " .. tostring(err)) end
end)
