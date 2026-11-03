-- Knox Gamble: the darts window (client side).
-- Stand at the line in front of a Knox Gamble dartboard and right-click it. On the left, the
-- board on its walnut cabinet (as on the wall); on the right, a chalkboard: the game setup
-- before a match, the scores during it. The aim is a circle that shrinks to a point and grows
-- back while swaying round the mouse. Click to throw. The server readied the dart and decides
-- where it lands; this window draws the circle from the same timing and seed, then flies the
-- dart in. "How to play" explains the aim, the board and each game.

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Darts"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Roulette"
require "KnoxGamble_Slots"

local KG = KnoxGamble
local C = KG.Client
local D = KG.Darts
local Base = KG.TableBase

KG.DartWindow = Base:derive("KnoxGambleDarts")
local DW = KG.DartWindow

-- Layout at scale 1. The cabinet keeps the model's backing proportions (0.62 x 0.68 m) and puts
-- the board where it hangs on it (0.451 m across, 0.03 m below the backing's middle).
local BASE_W = 1000
local CAB_X, CAB_W = 20, 580
local CAB_H = math.floor(CAB_W * 0.68 / 0.62)
local CHALK_X, CHALK_W = 620, 360
local INSET = 24                     -- inside the chalkboard's wooden frame
local GREEN, RED = { 0.4, 0.85, 0.45 }, { 0.9, 0.35, 0.3 }
local CHALK, CHALK_DIM, CHALK_YELLOW = { 0.94, 0.94, 0.9 }, { 0.72, 0.76, 0.72 }, { 0.98, 0.86, 0.46 }
local GAME_LABELS = { practice = KG.M("IGUI_KnoxGamble_Darts_Practice"), clock = KG.M("IGUI_KnoxGamble_Darts_Clock"), x01 = "501" }
local OPPONENTS = { { "solo", KG.M("IGUI_KnoxGamble_Darts_Solo") }, { "pub", KG.M("IGUI_KnoxGamble_Darts_Pub") }, { "club", KG.M("IGUI_KnoxGamble_Darts_Club") }, { "pro", KG.M("IGUI_KnoxGamble_Darts_Pro") }, { "player", KG.M("IGUI_KnoxGamble_Checkers_Player") } }
local TEX = "media/textures/KnoxGamble/Darts/"

-- What each choice means, for players new to darts.
local GAME_TEXT = {
    practice = KG.M("IGUI_KnoxGamble_Darts_ThrowAtTheBull2"),
    clock = KG.M("IGUI_KnoxGamble_Darts_Hit1Then2"),
    x01 = KG.M("IGUI_KnoxGamble_Darts_StartOn501And"),
}
local OPP_TEXT = {
    solo = KG.M("IGUI_KnoxGamble_Darts_OnYourOwnBeat"),
    pub = KG.M("IGUI_KnoxGamble_Darts_PubPlayerThrowsFor", KG.money(D.CPU.pub.maxStake)),
    club = KG.M("IGUI_KnoxGamble_Darts_ClubPlayerSolidLeague", KG.money(D.CPU.club.maxStake)),
    pro = KG.M("IGUI_KnoxGamble_Darts_ProRarelyMissesTreble", KG.money(D.CPU.pro.maxStake)),
    player = KG.M("IGUI_KnoxGamble_Darts_AnotherSurvivorAtThis"),
}
local HELP = {
    { KG.M("IGUI_KnoxGamble_Darts_TheAim"), KG.M("IGUI_KnoxGamble_Darts_TheWhiteCircleShrinks") },
    { KG.M("IGUI_KnoxGamble_Darts_TheBoard"), KG.M("IGUI_KnoxGamble_Darts_EachWedgeScoresIts") },
    { KG.M("IGUI_KnoxGamble_Darts_Practice"), KG.M("IGUI_KnoxGamble_Darts_ThrowAtTheBull3") },
    { KG.M("IGUI_KnoxGamble_Darts_AroundTheClock"), KG.M("IGUI_KnoxGamble_Darts_HitTheNumbersIn") },
    { "501", KG.M("IGUI_KnoxGamble_Darts_EveryoneStartsOn501") },
    { KG.M("IGUI_KnoxGamble_Common_PlayingForCash"), KG.M("IGUI_KnoxGamble_Darts_AgainstTheComputerOr") },
}

local textures = {}
local function tex(name)
    if textures[name] == nil then textures[name] = getTexture(TEX .. name .. ".png") or false end
    return textures[name] or nil
end

function DW:new(square, scale)
    local o = ISPanel:new(0, 0, math.floor(BASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.backgroundColor = { r = 0.07, g = 0.045, b = 0.03, a = 0.98 }
    o.hand = (scale >= 1.5 and UIFont.Handwritten) or o.fontM
    o.hH = getTextManager():getFontHeight(o.hand)
    o.cabX, o.cabY, o.cabW, o.cabH = o:px(CAB_X), o.header + o.pad, o:px(CAB_W), o:px(CAB_H)
    local perM = o.cabW / 0.62
    o.boardR = 0.2255 * perM
    o.bcx, o.bcy = o.cabX + o.cabW / 2, o.cabY + o.cabH / 2 + 0.03 * perM
    o.mmPx = o.boardR / D.R_BOARD
    o.chX, o.chY, o.chW, o.chH = o:px(CHALK_X), o.cabY, o:px(CHALK_W), o.cabH
    o.inX, o.inW = o.chX + o:px(INSET), o.chW - 2 * o:px(INSET)
    o.ribbonY = o.cabY + o.cabH + o.pad
    o.ribbonH = o.hM + o:px(14)
    o:setHeight(o.ribbonY + o.ribbonH + o:px(12))
    o.st = { phase = "lobby", seats = {}, game = "practice", opponent = "solo", mode = "fun", stake = 0 }
    o.flying, o.stuck = {}, {}
    o.aimX, o.aimY = 0, 0
    o.view = "setup"
    return o
end

-- x at scale 1 inside the chalkboard -> the scale-1 x addBtn wants
local function cx(o, x) return CHALK_X + INSET + x end

function DW:createChildren()
    ISPanel.createChildren(self)
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), DW.onLeave, RED, BASE_W - 90, self:px(8), 80)
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), DW.onHelp, C.GOLD, BASE_W - 240, self:px(8), 140)
    local innerW = CHALK_W - 2 * INSET
    -- setup: games, opponents, cash or fun, stake, start
    local y = self.chY + self:px(20) + self.hL + self:px(8)
    self.gameBtns = {}
    local gw = math.floor((innerW - 12) / 3)
    for i, key in ipairs(D.GAME_ORDER) do
        local b = self:addBtn(GAME_LABELS[key], DW.onGame, C.GOLD, cx(self, (i - 1) * (gw + 6)), y, gw)
        b.internal = key
        table.insert(self.gameBtns, b)
    end
    self.gameDescY = y + self.btnH + self:px(10)
    y = self.gameDescY + self.hH + self.hS * 3 + self:px(14)
    self.oppHeadY = y
    y = y + self.hH + self:px(4)
    self.oppBtns = {}
    local ow = math.floor((innerW - 20) / 5)
    for i, entry in ipairs(OPPONENTS) do
        local b = self:addBtn(entry[2], DW.onOpponent, C.GOLD, cx(self, (i - 1) * (ow + 5)), y, ow)
        b.internal = entry[1]
        table.insert(self.oppBtns, b)
    end
    self.oppDescY = y + self.btnH + self:px(8)
    y = self.oppDescY + self.hS * 2 + self:px(14)
    self.modeBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_ForFun"), DW.onMode, C.GOLD, cx(self, 0), y, 140)
    self.stakeBox = self:addBox(10, cx(self, 146), y, 100)
    self.stakeBox.minValue = KG.minBet
    self.setStakeBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Set"), DW.onSetStake, C.GOLD, cx(self, 252), y, innerW - 252)
    y = y + self.btnH + self:px(6)
    local chipW = math.floor((innerW - 18) / 4)
    for i, step in ipairs({ -100, -10, 10, 100 }) do
        self:addChip(step, self.stakeBox, step > 0 and GREEN or RED, cx(self, (i - 1) * (chipW + 6)), y, chipW)
    end
    -- bottom of the chalkboard: start (or play again), change game, cash in
    local bottom = self.chY + self.chH - self:px(INSET) - self.btnH
    self.startBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Start"), DW.onStart, GREEN, cx(self, 0), bottom, innerW)
    self.changeBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_ChangeGame"), DW.onChange, C.GOLD, cx(self, 0), bottom - self.btnH - self:px(6), innerW)
    self.cashInBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_CashInPlaques"), DW.onCashIn, C.GOLD, cx(self, 0), bottom - 2 * (self.btnH + self:px(6)), innerW)
    self:kgRefresh()
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

function DW:setup(changes)
    local st = self.st
    local args = { game = st.game, opponent = st.opponent, mode = st.mode, stake = st.stake }
    for k, v in pairs(changes) do args[k] = v end
    if args.mode == "cash" and (tonumber(args.stake) or 0) < KG.minBet then args.stake = self:boxValue(self.stakeBox, 10) end
    C.send("dt_setup", args)
end

function DW:onGame(button) self:setup({ game = button.internal }) end
function DW:onOpponent(button) self:setup({ opponent = button.internal }) end
function DW:onMode()
    local mode = self.st.mode == "cash" and "fun" or "cash"
    if not C.cashBlocked(self, mode) then self:setup({ mode = mode }) end
end
function DW:onSetStake() self:setup({ stake = self:boxValue(self.stakeBox, 10) }) end
function DW:onCashIn() C.send("dt_cashin") end
function DW:onLeave() C.send("dt_leave") end
function DW:onStart() self.view = "scores"; C.send("dt_start", { stake = self.st.stake }) end
function DW:onChange() self.view = "setup"; self:kgRefresh() end
function DW:onHelp() self.showHelp = not self.showHelp; self:kgRefresh() end

function DW:kgRefresh()
    if not self.startBtn then return end
    local st = self.st
    if st.phase == "lobby" then self.view = "setup" elseif st.phase == "playing" then self.view = "scores" end
    local setup = self.view == "setup" and not self.showHelp
    local host = st.host == true
    local cashable = st.game ~= "practice" and st.opponent ~= "solo"
    for _, b in ipairs(self.gameBtns) do
        b:setVisible(setup)
        b:setEnable(host)
    end
    for _, b in ipairs(self.oppBtns) do
        b:setVisible(setup and st.game ~= "practice")
        b:setEnable(host)
    end
    self.modeBtn:setVisible(false)
    self.modeBtn:setEnable(host)
    self.modeBtn:setTitle(st.mode == "cash" and KG.T("IGUI_KnoxGamble_Checkers_ForCash") or KG.T("IGUI_KnoxGamble_Checkers_ForFun"))
    local stakeShown = setup and cashable and st.mode == "cash" and host
    self.stakeBox:setVisible(stakeShown)
    self.setStakeBtn:setVisible(stakeShown)
    for _, b in ipairs(self.chips or {}) do b:setVisible(stakeShown) end
    local over = st.phase == "over"
    self.startBtn:setVisible(not self.showHelp and (setup or over))
    self.changeBtn:setVisible(not self.showHelp and over and self.view == "scores" and host)
    local me = st.me and st.seats[st.me]
    local title
    if over and self.view == "scores" then
        title = KG.T("IGUI_KnoxGamble_Darts_PlayAgain")
    elseif host then
        title = st.mode=="fun" and getText("IGUI_WinterHome0844_099402dfd537") or KG.T("IGUI_KnoxGamble_Darts_StartStake", KG.money(st.stake))
    else
        title = st.mode=="fun" and getText("IGUI_WinterHome0844_21b0c667d61f") or KG.T("IGUI_KnoxGamble_Darts_AcceptStake", KG.money(st.stake))
    end
    if me and me.ready and st.phase == "lobby" then title = KG.T("IGUI_KnoxGamble_Checkers_WaitingForTheOther") end
    self.startBtn:setTitle(title)
    self.startBtn:setEnable(not (me and me.ready and st.phase == "lobby") and not self.pauseReason)
    self.cashInBtn:setVisible(not self.showHelp and st.phase ~= "playing" and (st.plaques or 0) > 0)
    self.helpBtn:setTitle(self.showHelp and KG.T("IGUI_KnoxGamble_Checkers_BackToTheGame") or KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"))
end

---------------------------------------------------------------------------
-- Messages from the server
---------------------------------------------------------------------------

function DW:kgApply(state)
    local now = getTimestampMs()
    local old = self.st
    self.st = state
    if state.message then self.notice = state.message end
    if state.phase == "lobby" and old.phase ~= "lobby" then self.stuck, self.flying = {}, {} end
    -- the stake box follows the stake that was set
    if self.stakeBox and state.stake and state.stake > 0 and state.stake ~= old.stake then
        self.stakeBox:setText(tostring(state.stake))
    end
    -- the next dart to throw (keep the clock of one already readied)
    if state.arm then
        if not self.arm or self.arm.id ~= state.arm.id then
            local a = state.arm
            self.arm = { id = a.id, at = now + (a.inMs or 0), seed = a.seed,
                p = { period = a.period, wobble = a.wobble, rMax = a.rMax, rMin = a.rMin } }
            if old.turn ~= state.turn or old.phase ~= "playing" then C.sound("KnoxGambleYourTurn", a.inMs or 0) end
        end
    else
        self.arm = nil
    end
    self.awaiting = false
    -- throws to fly in, in order
    for _, t in ipairs(state.throws or {}) do
        table.insert(self.flying, { x = t.x, y = t.y, ring = t.ring, label = t.label, points = t.points, seat = t.seat,
            result = t.result, xp = t.xp, before = t.before, at = now + (t.delay or 0) })
    end
    if state.result and not old.result then self.resultPending = state.result end
    self:kgRefresh()
end

-- A dart reached the board: stick it in, play its sound, say what it scored.
function DW:land(f)
    if #self.stuck >= 3 or (self.stuck[1] and self.stuck[1].seat ~= f.seat) then self.stuck = {} end
    table.insert(self.stuck, f)
    if f.ring == "miss" then
        C.sound("KnoxGambleDartBounce")
    else
        C.sound("KnoxGambleDartHit")
        if f.ring == "bull" then C.sound("KnoxGambleDartBull", 120) end
    end
    local seat = self.st.seats and self.st.seats[f.seat]
    local who = seat and not seat.me and (seat.name .. ": ") or ""
    local text = who .. (f.label == "Miss" and KG.T("IGUI_KnoxGamble_Darts_MissedTheBoard") or (f.label .. ((f.points or 0) > 0 and ("  (" .. f.points .. ")") or "")))
    if f.result == "bust" then text = KG.T("IGUI_KnoxGamble_Darts_BUST", text) end
    if f.xp then text = text .. KG.T("IGUI_KnoxGamble_Darts_AimingXP", string.format("%.1f", f.xp)) end
    self.notice = text
end

function DW:showResult(r)
    local st = self.st
    local mine = r.winner and st.me == r.winner
    if r.draw then
        self.resultText = KG.T("IGUI_KnoxGamble_Darts_NoWinner")
        self.notice = KG.T("IGUI_KnoxGamble_Darts_NoWinnerResult", r.why and KG.T("IGUI_KnoxGamble_Common_WhyColon", r.why) or "")
            .. (st.mode == "cash" and KG.T("IGUI_KnoxGamble_Common_StakesReturned") or "")
    elseif mine then
        self.resultText = KG.T("IGUI_KnoxGamble_Checkers_ResultYouWin")
        self.notice = KG.T("IGUI_KnoxGamble_Common_YouWinResult", "") .. ((r.pot or 0) > 0 and KG.T("IGUI_KnoxGamble_Common_PotIsYours", KG.money(r.pot)) or "")
        if (r.inPlaques or 0) > 0 then self.notice = KG.T("IGUI_KnoxGamble_Poker_InPlaques", self.notice, KG.money(r.inPlaques)) end
        C.sound("KnoxGambleWin")
    else
        local seat = st.seats[r.winner or 0]
        local name = seat and seat.name or KG.T("IGUI_KnoxGamble_Common_They")
        self.resultText = KG.T("IGUI_KnoxGamble_Darts_Wins", name)
        self.notice = KG.T("IGUI_KnoxGamble_Common_WinsResult", name, "") ..
            ((r.pot or 0) > 0 and st.mode == "cash" and KG.T("IGUI_KnoxGamble_Darts_YouLost", KG.money(st.stake)) or "")
    end
    if C.moodFromResult and st.mode == "cash" and not r.draw then
        C.moodFromResult(self, mine and st.stake or -st.stake, false)
    end
end

---------------------------------------------------------------------------
-- Throwing
---------------------------------------------------------------------------

-- Screen point -> board mm (x right, y up from the bull), or nil when off the cabinet.
function DW:boardPoint(x, y)
    if x < self.cabX or x > self.cabX + self.cabW or y < self.cabY or y > self.cabY + self.cabH then return nil end
    return (x - self.bcx) / self.mmPx, (self.bcy - y) / self.mmPx
end

function DW:canThrow()
    local st = self.st
    return st.phase == "playing" and self.arm and not self.awaiting and not self.pauseReason and not st.paused
        and not self.showHelp and getTimestampMs() >= self.arm.at
end

function DW:onMouseDown(x, y)
    local mx, my = self:boardPoint(x, y)
    if mx then
        if self:canThrow() then
            local ms = getTimestampMs() - self.arm.at
            self.awaiting = true
            self.arm = nil
            C.send("dt_throw", { x = mx, y = my, ms = ms })
            local player = getPlayer()
            if player and CharacterStat then
                pcall(function() player:getStats():remove(CharacterStat.ENDURANCE, D.ENDURANCE_PER_THROW) end)
            end
        end
        return true
    end
    return ISPanel.onMouseDown(self, x, y)
end

-- At the line, and safe: pause on danger, or if you step off the line.
function DW:watch()
    local player = getPlayer()
    if not player then return end
    local health = player:getBodyDamage():getOverallBodyHealth()
    local hurt = self.lastHealth ~= nil and health < self.lastHealth - 0.01
    self.lastHealth = health
    local danger = hurt or C.hostileComing(player)
    local b = self.st.board
    local atLine, why = true, nil
    if b then atLine, why = D.atLine(player:getX(), player:getY(), player:getZ(), b.x, b.y, b.z, b.facing) end
    if danger then self.dangerUntil = getTimestampMs() + 3000 end
    local reason = danger and "danger" or (not atLine and (why or "far") or nil)
    if not reason and self.dangerUntil and getTimestampMs() < self.dangerUntil then reason = "danger" end
    if reason and not self.pauseReason then
        self.pauseReason = reason
        if self.st.phase == "playing" then C.send("dt_pause") end
    elseif reason then
        self.pauseReason = reason
    elseif self.pauseReason then
        self.pauseReason = nil
        if self.st.phase == "playing" then C.send("dt_resume") end
    end
end

function DW:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    if now >= self.nextCheck then
        self.nextCheck = now + 400
        self:watch()
        self:kgRefresh()
    end
    self:repeatChips(now)
    -- darts in the air reach the board
    for i = #self.flying, 1, -1 do
        local f = self.flying[i]
        if now >= f.at + D.FLIGHT_MS then
            table.remove(self.flying, i)
            self:land(f)
        end
    end
    if self.resultPending and #self.flying == 0 then
        self:showResult(self.resultPending)
        self.resultPending = nil
    end
    -- the aim follows the mouse while it's over the board
    local mx, my = self:boardPoint(self:getMouseX(), self:getMouseY())
    if mx then self.aimX, self.aimY = mx, my end
    self:drawHeader(KG.T("IGUI_KnoxGamble_Darts_KnoxGambleDarts"))
    self:drawBackdrop()
end

-- The cabinet, the board and the chalkboard. Drawn in prerender: the game draws a window's
-- buttons after prerender and before render, so anything drawn in render covers them.
function DW:drawBackdrop()
    -- the cabinet, with the board where it hangs on it
    local backing = tex("Backing")
    if backing then
        self:drawTextureScaled(backing, self.cabX, self.cabY, self.cabW, self.cabH, 1, 1, 1, 1)
    else
        self:drawRect(self.cabX, self.cabY, self.cabW, self.cabH, 1, 0.24, 0.14, 0.08)
    end
    local board = tex("Board")
    local r = self.boardR
    if board then
        self:drawTextureScaled(board, self.bcx - r, self.bcy - r, 2 * r, 2 * r, 1, 1, 1, 1)
    end
    -- the chalkboard
    local chalkboard = tex("Chalkboard")
    if chalkboard then
        self:drawTextureScaled(chalkboard, self.chX, self.chY, self.chW, self.chH, 1, 1, 1, 1)
    else
        self:drawRect(self.chX, self.chY, self.chW, self.chH, 1, 0.15, 0.2, 0.17)
    end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

function DW:toScreen(x, y) return self.bcx + x * self.mmPx, self.bcy - y * self.mmPx end

function DW:drawDart(x, y, size, alpha)
    local t = tex("Dart")
    if not t then return end
    local sx, sy = self:toScreen(x, y)
    self:drawTextureScaled(t, sx - size / 2, sy - size / 2, size, size, alpha, 1, 1, 1)
end

-- The characters of a string. The game's Lua (Kahlua) counts each character as one, whatever the
-- script; standard Lua (the offline tests) sees UTF-8 bytes, so they're grouped back into characters.
local function characters(s)
    local out = {}
    if #getText("IGUI_MewrenCasino_Local_0001") == 1 then
        for i = 1, #s do out[#out + 1] = string.sub(s, i, i) end
    else
        for ch in string.gmatch(s, "[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = ch end
    end
    return out
end

-- Text wrapped to `width`: a list of lines.
function DW:wrap(text, font, width)
    text = KG.text(text) or ""
    local tm = getTextManager()
    local lines, line = {}, ""
    for word in string.gmatch(text, "%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if line ~= "" and tm:MeasureStringX(font, try) > width then
            table.insert(lines, line)
            line = word
        else
            line = try
        end
        -- a "word" wider than the line (Chinese and Japanese have no spaces): break between characters
        while tm:MeasureStringX(font, line) > width do
            local head, cut = "", nil
            for _, ch in ipairs(characters(line)) do
                if head ~= "" and tm:MeasureStringX(font, head .. ch) > width then cut = #head break end
                head = head .. ch
            end
            if not cut then break end
            table.insert(lines, string.sub(line, 1, cut))
            line = string.sub(line, cut + 1)
        end
    end
    if line ~= "" then table.insert(lines, line) end
    return lines
end

function DW:chalk(text, x, y, colour, font, align)
    text = KG.text(text)
    colour = colour or CHALK
    if align == "centre" then
        self:drawTextCentre(text, x, y, colour[1], colour[2], colour[3], 1, font)
    elseif align == "right" then
        self:drawTextRight(text, x, y, colour[1], colour[2], colour[3], 1, font)
    else
        self:drawText(text, x, y, colour[1], colour[2], colour[3], 1, font)
    end
end

-- A chalk line (a slightly uneven stroke).
function DW:chalkLine(x, y, w)
    self:drawRect(x, y, w, math.max(1, self:px(2)), 0.55, CHALK[1], CHALK[2], CHALK[3])
end

function DW:render()
    ISPanel.render(self)
    local st = self.st
    local now = getTimestampMs()
    -- darts in the board, and any still flying in (big, then settling)
    local dartPx = self:px(24)
    for _, f in ipairs(self.stuck) do
        if f.ring ~= "miss" then self:drawDart(f.x, f.y, dartPx, 1) end
    end
    for _, f in ipairs(self.flying) do
        local t = (now - f.at) / D.FLIGHT_MS
        if t >= 0 then self:drawDart(f.x, f.y, dartPx * (1 + 2.5 * (1 - t)), 0.35 + 0.65 * t) end
    end
    -- the aim: a circle round the mouse, pulsing and swaying (drawn from the server's timing)
    if st.phase == "playing" and self.arm and not self.pauseReason and not st.paused and not self.showHelp then
        local ms = now - self.arm.at
        if ms >= 0 then
            local rr, wx, wy = D.circle(self.arm.p, self.arm.seed, ms)
            local sx, sy = self:toScreen(self.aimX + wx, self.aimY + wy)
            local rp = math.max(self:px(3), rr * self.mmPx)
            local ring = tex("Aim")
            if ring then self:drawTextureScaled(ring, sx - rp, sy - rp, 2 * rp, 2 * rp, 0.95, 1, 1, 1) end
            self:drawRect(sx - 1, sy - 1, 3, 3, 1, 1, 0.2, 0.2)
        end
    end
    if self.showHelp then
        self:drawHelp()
    elseif self.view == "setup" then
        self:drawSetup()
    else
        self:drawScores()
    end
    -- the message ribbon
    self:drawRect(self.cabX, self.ribbonY, self.width - 2 * self.cabX, self.ribbonH, 1, 0.03, 0.02, 0.015)
    self:drawRectBorder(self.cabX, self.ribbonY, self.width - 2 * self.cabX, self.ribbonH, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    local idle = st.phase == "playing" and self.arm and now < self.arm.at and KG.T("IGUI_KnoxGamble_Darts_GetReady") or ""
    -- before a match, being off the line is only a reminder (you can set up from right at the board)
    local reminder = st.phase ~= "playing" and self.pauseReason and self.pauseReason ~= "danger"
    local text = reminder and KG.text(D.LINE_TEXT[self.pauseReason] or D.LINE_TEXT.far) or (self.notice or idle)
    local colour = reminder and CHALK_YELLOW or { 1, 1, 1 }
    self:drawTextCentre(text, self.width / 2, self.ribbonY + (self.ribbonH - self.hM) / 2, colour[1], colour[2], colour[3], 1, self.fontM)
    if self.pauseReason and not reminder then
        self:drawPause(self.pauseReason == "danger" and nil or KG.text(D.LINE_TEXT[self.pauseReason] or D.LINE_TEXT.far))
    elseif st.paused then
        self:drawPause(KG.T("IGUI_KnoxGamble_Roulette_PausedWaitingFor", tostring(st.paused)))
    end
end

-- Setup: the game, who against, cash or fun.
function DW:drawSetup()
    local st = self.st
    local midX = self.inX + self.inW / 2
    self:chalk(KG.T("IGUI_KnoxGamble_Darts_ChooseAGame"), midX, self.chY + self:px(20), CHALK_YELLOW, self.fontL, "centre")
    -- the chosen game: its name and what it is
    local y = self.gameDescY
    self:chalk(KG.text(D.GAMES[st.game]) or "", self.inX, y, CHALK_YELLOW, self.hand)
    y = y + self.hH
    for i, line in ipairs(self:wrap(GAME_TEXT[st.game] or "", self.fontS, self.inW)) do
        if i > 3 then break end
        self:chalk(line, self.inX, y, CHALK, self.fontS)
        y = y + self.hS
    end
    if st.game ~= "practice" then
        self:chalk(KG.T("IGUI_KnoxGamble_Checkers_PlayAgainst"), self.inX, self.oppHeadY, CHALK_YELLOW, self.hand)
        y = self.oppDescY
        for i, line in ipairs(self:wrap(OPP_TEXT[st.opponent] or "", self.fontS, self.inW)) do
            if i > 2 then break end
            self:chalk(line, self.inX, y, CHALK_DIM, self.fontS)
            y = y + self.hS
        end
    end
    -- the chosen buttons get a chalk ring
    for _, list in ipairs({ { self.gameBtns, st.game }, { self.oppBtns, st.opponent } }) do
        for _, b in ipairs(list[1]) do
            if b.internal == list[2] and b:getIsVisible() then
                self:drawRectBorder(b.x - self:px(3), b.y - self:px(3), b.width + self:px(6), b.height + self:px(6), 1, CHALK[1], CHALK[2], CHALK[3])
            end
        end
    end
    -- who's here (a second player joining shows up here)
    local foot = self.cashInBtn.y - self:px(8) - (self.hS + self:px(2)) * 3
    if st.opponent == "player" then
        local names = {}
        for _, seat in ipairs(st.seats or {}) do
            table.insert(names, seat.name .. (seat.ready and KG.T("IGUI_KnoxGamble_Darts_Ready2") or ""))
        end
        self:chalk(KG.T("IGUI_KnoxGamble_Darts_AtTheBoard", table.concat(names, ", ")), self.inX, foot - self.hS - self:px(4), CHALK, self.fontS)
    end
    self:drawWallet(foot)
end

-- Darts and cash on you, at the foot of the chalkboard.
function DW:drawWallet(y)
    local st = self.st
    local darts = 3
    local short = false
    self:chalk(KG.T("IGUI_MewrenCasino_NoSupplies"),self.inX,y,CHALK_DIM,self.fontS)
    self:chalk(st.mode=="fun" and getText("IGUI_WinterHome0844_0ec21be721f2") or KG.T("IGUI_KnoxGamble_Common_CashOnYou", KG.money(st.cash or 0)), self.inX, y + self.hS + self:px(2), CHALK_DIM, self.fontS)
    if (st.plaques or 0) > 0 then
        self:chalk(KG.T("IGUI_KnoxGamble_Slots_InPlaques", KG.money(st.plaques)), self.inX, y + 2 * (self.hS + self:px(2)), CHALK_DIM, self.fontS)
    end
end

-- What finishes a 501 score, for the chalkboard (simple outs only).
local function checkout(score)
    if score == 50 then return KG.T("IGUI_KnoxGamble_Darts_Bull") end
    if score <= 40 and score % 2 == 0 and score > 0 then return "D" .. (score / 2) end
    return nil
end

-- The first dart still in the air (or not yet thrown) for a seat, or for anyone.
function DW:pendingFor(seatIndex)
    local first
    for _, f in ipairs(self.flying) do
        if (not seatIndex or f.seat == seatIndex) and (not first or f.at < first.at) then first = f end
    end
    return first
end

-- What the chalkboard shows for a seat: the server already knows the computer's darts, so while
-- they're still being thrown the score stays as it was before the next one lands.
function DW:shownSeat(i, seat)
    local pending = self:pendingFor(i)
    if not pending then return seat.score, seat.target, seat.darts end
    local landed = {}
    for _, f in ipairs(self.stuck) do
        if f.seat == i then table.insert(landed, { label = f.label }) end
    end
    local before = pending.before or {}
    return before.score or seat.score, before.target or seat.target, landed
end

-- The match: each player's score and this turn's darts, in chalk.
function DW:drawScores()
    local st = self.st
    local throwing = self:pendingFor(nil)          -- whose darts are flying in right now
    local midX = self.inX + self.inW / 2
    local y = self.chY + self:px(20)
    self:chalk(string.upper(KG.text(D.GAMES[st.game]) or KG.T("IGUI_KnoxGamble_Darts_Darts")), midX, y, CHALK_YELLOW, self.fontL, "centre")
    y = y + self.hL + self:px(2)
    local sub
    if st.game == "practice" then sub = KG.T("IGUI_KnoxGamble_Darts_AimForTheBull")
    else sub = KG.T("IGUI_KnoxGamble_Darts_RoundOf", tostring(st.round or 1), tostring(D.MAX_ROUNDS[st.game] or "")) end
    if st.mode == "cash" then sub = KG.T("IGUI_KnoxGamble_Darts_EachWinnerTakes", sub, KG.money(st.stake), KG.money(st.stake * 2))
    else sub=getText("IGUI_WinterHome0844_b60d26e6f6c9") end
    self:chalk(sub, midX, y, CHALK_DIM, self.fontS, "centre")
    y = y + self.hS + self:px(10)
    self:chalkLine(self.inX, y, self.inW)
    y = y + self:px(12)
    for i, seat in ipairs(st.seats or {}) do
        local turn = st.phase == "playing" and ((throwing and throwing.seat == i) or (not throwing and st.turn == i))
        local score, target, darts = self:shownSeat(i, seat)
        local top = y
        if turn then self:chalk(">", self.inX - self:px(4), y, CHALK_YELLOW, self.hand) end
        self:chalk(seat.name .. (seat.me and KG.T("IGUI_KnoxGamble_Common_YouTag") or ""), self.inX + self:px(18), y, turn and CHALK or CHALK_DIM, self.hand)
        local big
        if st.game == "x01" then big = tostring(score)
        elseif st.game == "clock" then big = KG.text(D.clockLabel(target or 1))
        else big = tostring(seat.bulls or 0) end
        self:chalk(big, self.inX + self.inW, y, CHALK_YELLOW, self.fontL, "right")
        y = y + math.max(self.hH, self.hL) + self:px(2)
        local labels = {}
        for _, d in ipairs(darts or {}) do table.insert(labels, d.label) end
        local line
        if st.game == "clock" then line = KG.T("IGUI_KnoxGamble_Darts_NextNumber", KG.text(D.clockLabel(target or 1)))
        elseif st.game == "practice" then line = KG.T("IGUI_KnoxGamble_Darts_BullsDDartsD", seat.thrown or 0, seat.points or 0)
        else
            local out = checkout(score or 0)
            line = out and (KG.T("IGUI_KnoxGamble_Darts_FinishOn", out)) or " "
        end
        self:chalk(line, self.inX + self:px(18), y, CHALK_DIM, self.fontS)
        y = y + self.hS + self:px(2)
        self:chalk(#labels > 0 and table.concat(labels, "    ") or " ", self.inX + self:px(18), y, CHALK, self.hand)
        y = y + self.hH + self:px(8)
        if i < #(st.seats or {}) then self:chalkLine(self.inX + self:px(18), y, self.inW - self:px(36)) end
        y = y + self:px(12)
        if turn then self:drawRectBorder(self.inX - self:px(8), top - self:px(4), self.inW + self:px(16), y - top - self:px(8), 0.5, CHALK_YELLOW[1], CHALK_YELLOW[2], CHALK_YELLOW[3]) end
    end
    if st.phase == "over" and self.resultText then
        self:chalk(self.resultText, midX, self.changeBtn.y - self.hL - self:px(16), CHALK_YELLOW, self.fontL, "centre")
    elseif st.phase == "playing" then
        self:drawWallet(self.chY + self.chH - self:px(INSET) - (self.hS + self:px(2)) * 3)
    end
end

-- How to play: the aim, the board and every game, over the whole window.
function DW:drawHelp()
    local x, w = self.cabX, self.width - 2 * self.cabX
    local top = self.cabY
    self:drawRect(x, top, w, self.cabH, 0.96, 0.13, 0.17, 0.15)
    self:drawRectBorder(x, top, w, self.cabH, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    local y = top + self:px(14)
    self:chalk(KG.T("IGUI_KnoxGamble_Darts_HowToPlayDarts"), self.width / 2, y, CHALK_YELLOW, self.fontL, "centre")
    y = y + self.hL + self:px(10)
    -- two columns
    local colW = (w - self:px(60)) / 2
    local cols = { x + self:px(20), x + self:px(40) + colW }
    local col, yy = 1, y
    for i, section in ipairs(HELP) do
        if i == 4 then col, yy = 2, y end
        self:chalk(section[1], cols[col], yy, CHALK_YELLOW, self.hand)
        yy = yy + self.hH + self:px(2)
        for _, line in ipairs(self:wrap(section[2], self.fontS, colW)) do
            self:chalk(line, cols[col], yy, CHALK, self.fontS)
            yy = yy + self.hS
        end
        yy = yy + self:px(12)
    end
end

---------------------------------------------------------------------------
-- Opening it: right-click a dartboard
---------------------------------------------------------------------------

function C.openDarts(player, square)
    C.pendingDartSquare = square
    C.send("dt_open", { x = square:getX(), y = square:getY(), z = square:getZ() })
end

function C.onDartCommand(command, args)
    local player = getPlayer()
    if command == "dtState" then
        local win = C.dtWindow
        if not win and C.pendingDartSquare then
            win = DW:new(C.pendingDartSquare, C.uiScale())
            win:initialise()
            win:addToUIManager()
            C.center(win)
            C.dtWindow = win
        end
        if win then win:kgApply(args) end
    elseif command == "dtClosed" then
        if C.dtWindow then C.dtWindow:closeWindow("dtWindow") end
        if args.message and player then player:setHaloNote(args.message) end
    end
end

-- Dart messages come through the same route as roulette's and the slot machine's.
local previous = C.onRouletteCommand
function C.onRouletteCommand(command, args)
    if command == "dtState" or command == "dtClosed" then return C.onDartCommand(command, args) end
    if previous then return previous(command, args) end
end

local function onWorldMenu(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    for _, object in ipairs(worldobjects) do
        local square = object.getSquare and object:getSquare()
        local board, facing = D.boardOn(square)
        if board then
            -- the right-clicked object rides along so Viewpoint (first person) offers it too
            local option = context:addOption(KG.T("IGUI_KnoxGamble_Darts_KnoxGamblePlayDarts"), player, C.openDarts, square, object)
            local ok, why = D.canOpen(player:getX(), player:getY(), player:getZ(), square:getX(), square:getY(), square:getZ(), facing)
            if C.activeWindow() then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Common_AlreadyPlaying"))

            elseif not ok then
                option.notAvailable = true
                C.addTip(option, KG.text(D.LINE_TEXT[why]))
            else
                C.addTip(option, KG.T("IGUI_KnoxGamble_Darts_PractiseForAimingXp"))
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
    if not ok then print("[KnoxGamble] Darts menu error: " .. tostring(err)) end
end)
