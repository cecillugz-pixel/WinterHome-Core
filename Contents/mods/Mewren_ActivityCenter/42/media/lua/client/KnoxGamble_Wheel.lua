-- Knox Gamble: the Knox Prize Wheel window (client side).
-- Right-click the wheel and spin. The server picks the prize at once and pays it; this window turns
-- the wheel for 8 seconds (as long as the spin sound), easing to a stop on a segment showing that
-- prize, then lights it up. A marquee of bulbs runs round the rim (faster on a jackpot).

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_PrizeWheel"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Roulette"

local KG = KnoxGamble
local C = KG.Client
local PW = KG.PrizeWheel
local Base = KG.TableBase

KG.WheelWindow = Base:derive("KnoxGambleWheel")
local WW = KG.WheelWindow

local PANEL_W = 400
local BULBS = 28
local RED = { 0.85, 0.12, 0.12 }
local GREEN_LED, AMBER = { 0.45, 1, 0.45 }, { 1, 0.78, 0.3 }
-- the prize list, best first, and each line's icon (cash lines use the mod's chip textures)
local ROWS = { "jackpot", "cash2500", "plaque", "cash500", "goldrush", "tickets", "cash250", "cash100", "cash50" }
local ICONS = {
    jackpot = "media/textures/Item_KnoxGambleJackpotTrophy.png",
    plaque = "media/textures/Item_KnoxGamblePlaque1000.png",
    goldrush = "media/textures/Item_KnoxGambleTicketGold.png",
    tickets = "media/textures/Item_KnoxGambleTicketLucky.png",
}

local CHIP_ICONS = {
    c25 = "media/textures/KnoxGamble/Chips/KnoxGamble_Chip_25.png",
    c100 = "media/textures/KnoxGamble/Chips/KnoxGamble_Chip_100.png",
    c500 = "media/textures/KnoxGamble/Chips/KnoxGamble_Chip_500.png",
    c1000 = "media/textures/KnoxGamble/Chips/KnoxGamble_Chip_1000.png",
}

local textures = {}
local function texture(path)
    if textures[path] == nil then textures[path] = getTexture(path) or false end
    return textures[path] or nil
end

local function chipStack(kind)
    if kind == "cash2500" then return { CHIP_ICONS.c1000, CHIP_ICONS.c1000, CHIP_ICONS.c500 } end
    if kind == "cash250" then return { CHIP_ICONS.c100, CHIP_ICONS.c100, CHIP_ICONS.c25 } end
    if kind == "cash100" then return { CHIP_ICONS.c100 } end
    if kind == "cash50" then return { CHIP_ICONS.c25, CHIP_ICONS.c25 } end
    if kind == "cash500" then return { CHIP_ICONS.c500 } end
    return nil
end

function WW:drawPrizeIcon(kind, x, y, boxW, rowH, icon)
    local tex = ICONS[kind] and texture(ICONS[kind])
    if tex then
        local dx = x + math.floor((boxW - icon) / 2)
        local dy = y + math.floor((rowH - icon) / 2)
        self:drawTextureScaled(tex, dx, dy, icon, icon, 1, 1, 1, 1)
        return
    end

    local chips = chipStack(kind)
    if chips and #chips > 0 then
        local count = #chips
        local overlap = count > 1 and math.floor(icon * 0.36) or 0
        local totalW = icon + overlap * (count - 1)
        local startX = x + math.floor((boxW - totalW) / 2)
        local baseY = y + math.floor((rowH - icon) / 2)
        for i, path in ipairs(chips) do
            local chip = texture(path)
            if chip then
                local dx = startX + (i - 1) * overlap
                local dy = baseY
                if count > 1 then
                    dy = baseY + math.floor(math.abs((count + 1) / 2 - i) * self:px(1))
                end
                self:drawTextureScaled(chip, dx, dy, icon, icon, 1, 1, 1, 1)
            end
        end
        return
    end

    local fallback = texture(CHIP_ICONS.c100)
    if fallback then
        local dx = x + math.floor((boxW - icon) / 2)
        local dy = y + math.floor((rowH - icon) / 2)
        self:drawTextureScaled(fallback, dx, dy, icon, icon, 1, 1, 1, 1)
    else
        local dx = x + math.floor((boxW - icon) / 2)
        local dy = y + math.floor((rowH - icon) / 2)
        self:drawRect(dx + icon * 0.1, dy + icon * 0.1, icon * 0.8, icon * 0.8, 1, 0.1, 0.42, 0.2)
        self:drawRectBorder(dx + icon * 0.1, dy + icon * 0.1, icon * 0.8, icon * 0.8, 1, 0.55, 0.85, 0.55)
        self:drawTextCentre(getText("IGUI_WinterHome0844_773f22cadb46"), dx + icon / 2, dy + (icon - self.hS) / 2, 0.85, 1, 0.85, 1, self.fontS)
    end
end

function WW:new(square, scale)
    local o = ISPanel:new(0, 0, 600, 400)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.backgroundColor = { r = 0.05, g = 0.04, b = 0.04, a = 0.98 }
    -- the face is drawn at its own size: the one nearest the UI scale
    local requestedFace = (scale < 1.2 and 480 or (scale < 1.7 and 720 or 960))*math.min(1,scale)
    -- DrawTextureAngle uses the PNG's native size. Choose an actual generated atlas.
    local sizes={240,288,336,384,432,480,720,960}
    o.faceSize=sizes[1]
    for _,size in ipairs(sizes) do if size<=requestedFace then o.faceSize=size end end
    o.wheelD = o.faceSize
    o.ringR = o.wheelD / 2 * 1.07
    o.areaX, o.areaY = o:px(16), o.header + o:px(14)
    o.areaW = math.floor(o.ringR * 2 + o:px(72))
    o.cx = o.areaX + o.areaW / 2
    o.cy = o.areaY + math.floor(o.wheelD * 0.09) + o:px(24) + o.ringR
    o.bannerY = math.floor(o.cy + o.ringR + o:px(16))
    o.bannerH = o.hM + o:px(16)
    o.spinY = o.bannerY + o.bannerH + o:px(12)
    o.spinH = o.hM + o:px(18)
    o.areaH = o.spinY + o.spinH + o:px(16) - o.areaY
    o.panelX = o.areaX + o.areaW + o:px(14)
    o.panelW = o:px(PANEL_W)
    o:setWidth(o.panelX + o.panelW + o:px(16))
    o:setHeight(o.areaY + o.areaH + o:px(16))
    o.angle = 0
    o.st = { left = 0, free = 0 }
    return o
end

function WW:createChildren()
    ISPanel.createChildren(self)
    local unit = 1 / self.scale
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), WW.onLeave, { 0.9, 0.35, 0.3 }, self.width * unit - 96, self:px(8), 84)
    local w = self.areaW - self:px(80)
    self.spinBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Wheel_Spin"), WW.onSpin, { 0.95, 0.25, 0.2 }, (self.cx - w / 2) * unit, self.spinY, w * unit)
    self.spinBtn.font = self.fontM
    self.spinBtn:setHeight(self.spinH)
    self:refresh()
end
function WW:busy() return self.spin ~= nil or self.awaiting end

function WW:refresh()
    if not self.spinBtn then return end
    local st = self.st
    self.spinBtn:setEnable(not self:busy() and (st.left or 0) > 0 and st.enabled ~= false)
    self.spinBtn:setTitle(KG.T("IGUI_KnoxGamble_Wheel_Spin"))
end

function WW:onLeave()
    -- closed mid-spin: the prize is already yours, so say what it was
    if self.spin and getPlayer() then getPlayer():setHaloNote(self.wonText(self.spin.result)) end
    self:closeWindow("pwWindow")
end

function WW:onSpin()
    if self:busy() then return end
    self.awaiting = getTimestampMs()
    self.shown = nil
    self.notice = KG.T("IGUI_KnoxGamble_Wheel_Spinning")
    C.send("pw_spin", { x = self.tableX, y = self.tableY, z = self.tableZ })
    self:refresh()
end

function WW:apply(state)
    local result = state.result
    self.st = state
    if result and self.awaiting then
        -- turn clockwise at least 5 times, to the prize segment (a little off its centre)
        local step = 360 / #PW.SEGMENTS
        local target = PW.angleFor(result.segment) + (ZombRandFloat and ZombRandFloat(-0.35, 0.35) or 0) * step
        local turns = math.ceil((self.angle + 360 * 5 - target) / 360)
        self.spin = { start = getTimestampMs(), from = self.angle, to = target + 360 * turns, result = result }
        C.sound("KnoxGambleWheelSpin")
    elseif result then
        -- a prize nobody was waiting for (a reply that came late): say it anyway
        if getPlayer() then getPlayer():setHaloNote(self.wonText(result)) end
    elseif state.message then
        self.notice = KG.text(state.message)
    end
    self.awaiting = nil
    self:refresh()
end

-- What a prize says when the wheel stops.
local function wonText(r)
    local text
    if r.failed then return KG.T("IGUI_KnoxGamble_Wheel_Error") end
    local gotTickets = (r.tickets or 0) > 0
    if (r.pendingTickets or 0) > 0 and not gotTickets then
        return KG.T("IGUI_KnoxGamble_Wheel_PendingTickets", r.pendingTickets)
    end
    if r.kind == "jackpot" then
        text = KG.T("IGUI_KnoxGamble_Wheel_WonJackpot", KG.money(r.cash))
    elseif gotTickets and r.kind == "goldrush" then
        text = KG.T("IGUI_KnoxGamble_Wheel_WonGoldRush")
    elseif gotTickets then
        text = KG.T("IGUI_KnoxGamble_Wheel_WonTickets", tostring(r.tickets))
    elseif r.kind == "plaque" then
        text = KG.T("IGUI_KnoxGamble_Wheel_WonPlaque", KG.money(r.cash))
    else
        text = KG.T("IGUI_KnoxGamble_Wheel_WonCash", KG.money(r.cash))
        if r.kind == "tickets" or r.kind == "goldrush" then text = text .. " " .. KG.T("IGUI_KnoxGamble_Wheel_TicketsAsCash") end
    end
    if (r.inPlaques or 0) > 0 and r.kind ~= "plaque" and r.kind ~= "jackpot" then text = KG.T("IGUI_KnoxGamble_Poker_InPlaques", text, KG.money(r.inPlaques)) end
    if (r.pendingTickets or 0) > 0 then text = text .. " " .. KG.T("IGUI_KnoxGamble_Wheel_PendingTickets", r.pendingTickets) end
    return text
end

WW.wonText = wonText

function WW:finish()
    local r = self.spin.result
    self.angle = self.spin.to - math.floor(self.spin.to / 360) * 360
    self.spin = nil
    self.shown = r
    self.shownAt = getTimestampMs()
    self.notice = wonText(r)
    C.sound(r.kind == "jackpot" and "KnoxGambleWheelJackpot" or "KnoxGambleWheelWin")
    if C.moodFromResult then C.moodFromResult(self, r.cash or 50, r.kind == "jackpot" or (r.cash or 0) >= 1000) end
    self:refresh()
end

-- Walked away from the wheel (and it isn't spinning): close.
function WW:watch()
    local player = getPlayer()
    if not player or self.spin then return end
    local square = getCell():getGridSquare(self.tableX, self.tableY, self.tableZ)
    local object, ax, ay, face = PW.wheelOn(square)
    if not object or math.floor(player:getZ()) ~= self.tableZ
        or PW.distance(face, ax, ay, player:getX(), player:getY()) > PW.REACH + 1.5 then
        self:closeWindow("pwWindow")
        player:setHaloNote(KG.T("IGUI_KnoxGamble_Wheel_StandAt"))
    end
end

local function easeOut(t) return 1 - (1 - t) * (1 - t) * (1 - t) * (1 - t) end

function WW:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    if now >= self.nextCheck then
        self.nextCheck = now + 500
        self:watch()
        self:refresh()
    end
    if self.awaiting and now - self.awaiting > 10000 then       -- no answer from the server: let them try again
        self.awaiting = nil
        self:refresh()
    end
    local spin = self.spin
    if spin then
        local t = math.min(1, (now - spin.start) / PW.SPIN_MS)
        self.angle = spin.from + (spin.to - spin.from) * easeOut(t)
        if t >= 1 then self:finish() end
    end
    self:drawHeader(KG.T("IGUI_KnoxGamble_Wheel_Title"))
    -- backgrounds here, under the Spin button (render() draws after the buttons, over them)
    self:fade(self.areaX, self.areaY, self.areaW, self.areaH, { 0.07, 0.3, 0.17 }, { 0.02, 0.1, 0.06 })
    self:frame(self.areaX, self.areaY, self.areaW, self.areaH, self:px(3))
    self:fade(self.panelX, self.areaY, self.panelW, self.areaH, { 0.05, 0.2, 0.12 }, { 0.02, 0.09, 0.05 })
    self:frame(self.panelX, self.areaY, self.panelW, self.areaH, self:px(3))
end

-- A vertical fade from colour a (top) to b (bottom).
function WW:fade(x, y, w, h, a, b)
    local steps = math.max(1, math.floor(h / self:px(4)))
    local sh = h / steps
    for i = 0, steps - 1 do
        local t = i / math.max(1, steps - 1)
        self:drawRect(x, y + i * sh, w, sh + 1, 1, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t)
    end
end

-- A gold frame, `thick` pixels, darker toward the inside.
function WW:frame(x, y, w, h, thick)
    for k = 0, thick - 1 do
        local c = 1 - k / (thick * 1.8)
        self:drawRectBorder(x + k, y + k, w - 2 * k, h - 2 * k, 1, C.GOLD[1] * c, C.GOLD[2] * c, C.GOLD[3] * c)
    end
end

-- A meter: a label over a dark display with the value in LED colour.
function WW:meter(label, value, x, y, w, colour)
    self:drawTextCentre(label, x + w / 2, y, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontS)
    local by = y + self.hS + self:px(4)
    local h = self.hL + self:px(10)
    self:drawRect(x, by, w, h, 1, 0.02, 0.02, 0.02)
    self:drawRectBorder(x, by, w, h, 1, 0.42, 0.42, 0.45)
    self:drawTextCentre(value, x + w / 2, by + self:px(5), colour[1], colour[2], colour[3], 1, self.fontL)
    return by + h
end

-- A round bulb (a plus of two rectangles reads as round at this size).
function WW:bulb(x, y, r, on, jackpot)
    local g, b = on and 0.93 or 0.42, on and (jackpot and 0.35 or 0.62) or 0.12
    self:drawRect(x - r, y - r * 0.6, r * 2, r * 1.2, 1, 1, g, b)
    self:drawRect(x - r * 0.6, y - r, r * 1.2, r * 2, 1, 1, g, b)
end

function WW:prizeName(kind)
    local st, info = self.st, PW.KINDS[kind]
    if kind == "jackpot" then return KG.T("IGUI_KnoxGamble_Wheel_PJackpot", KG.money(st.jackpot or PW.jackpot)) end
    if kind == "tickets" then
        return st.ticketsOn == false and KG.money(PW.TICKETS_OFF_CASH.tickets) or KG.T("IGUI_KnoxGamble_Wheel_PTickets", tostring(st.tickets or PW.tickets))
    end
    if kind == "goldrush" then
        return st.ticketsOn == false and KG.T("IGUI_KnoxGamble_Wheel_PCashFree", KG.money(PW.TICKETS_OFF_CASH.goldrush)) or KG.T("IGUI_KnoxGamble_Wheel_PGoldRush")
    end
    if kind == "plaque" then return KG.T("IGUI_KnoxGamble_Wheel_PPlaque", KG.money(info.plaque)) end
    return KG.money(info.cash)
end

function WW:render()
    ISPanel.render(self)
    local now = getTimestampMs()
    local st = self.st
    local jackpot = self.shown and self.shown.kind == "jackpot" and now - (self.shownAt or 0) < 15000
    local cx, cy, R = self.cx, self.cy, self.wheelD / 2
    -- the rim, then the face turned to its angle
    local rim = texture("media/textures/KnoxGamble/PrizeWheel/Rim.png")
    if rim then self:drawTextureScaled(rim, cx - self.ringR, cy - self.ringR, self.ringR * 2, self.ringR * 2, 1, 1, 1, 1) end
    local face = texture("media/textures/KnoxGamble/PrizeWheel/Face_" .. self.faceSize .. ".png")
    if face then self:DrawTextureAngle(face, cx, cy, self.angle) end
    -- bulbs chasing round the rim (faster while it turns, all flashing on a jackpot)
    local phase = math.floor(now / (jackpot and 70 or (self.spin and 100 or 240)))
    local br = math.max(3, math.floor(self.wheelD * 0.011))
    for i = 0, BULBS - 1 do
        local a = math.rad(i * 360 / BULBS - 90)
        local on = (i + phase) % 3 == 0 or (jackpot and (i + phase) % 2 == 0)
        self:bulb(cx + R * 1.047 * math.cos(a), cy + R * 1.047 * math.sin(a), br, on, jackpot)
    end
    -- the pointer: a red flapper on a gold post, pointing down into the winning segment
    local len, half = math.floor(self.wheelD * 0.08), math.floor(self.wheelD * 0.036)
    local top = cy - self.ringR - math.floor(len * 0.55)
    self:drawRect(cx - half * 0.35, top - half * 0.9, half * 0.7, half * 1.2, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    for k = 0, len do
        local hw = half * (1 - k / len)
        self:drawRect(cx - hw, top + k, hw * 2, 1, 1, RED[1] * (k < 3 and 0.7 or 1), RED[2], RED[3])
    end
    -- the banner under the wheel: what happened
    local bx, bw = self.areaX + self:px(40), self.areaW - self:px(80)
    self:drawRect(bx, self.bannerY, bw, self.bannerH, 0.85, 0.02, 0.02, 0.02)
    self:frame(bx, self.bannerY, bw, self.bannerH, self:px(1))
    local resetDays = tonumber(st.days) or tonumber(PW.daysPerWeek) or 1
    local greeting = resetDays == 1 and KG.T("IGUI_KnoxGamble_Wheel_HelloDaily")
        or KG.T("IGUI_KnoxGamble_Wheel_Hello", tostring(resetDays))
    local msg = self.notice or greeting
    local mc = (jackpot or (self.shown and not self.spin)) and { 1, 0.85, 0.3 } or { 1, 1, 1 }
    local bannerFont=self.fontM
    if getTextManager():MeasureStringX(bannerFont,msg)>bw-self:px(24) then bannerFont=self.fontS end
    local textY=self.bannerY+(self.bannerH-getTextManager():getFontHeight(bannerFont))/2
    self:drawTextCentre(msg,cx,textY,mc[1],mc[2],mc[3],1,bannerFont)
    -- the panel: this week, then the prizes and their odds
    local x, y, w, h = self.panelX, self.areaY, self.panelW, self.areaH
    local pad = self:px(14)
    local mw = math.floor((w - pad * 3) / 2)
    local hours = math.max(0, math.floor(st.nextHours or 0))
    local days = math.floor(hours / 24)
    local next = days > 0 and KG.T("IGUI_KnoxGamble_Wheel_DaysHours", tostring(days), tostring(hours - days * 24))
        or KG.T("IGUI_KnoxGamble_Wheel_Hours", tostring(math.max(1, hours)))
    local my = y + pad
    local bottom = self:meter(KG.T("IGUI_KnoxGamble_Wheel_MeterSpins"), tostring(st.left or 0), x + pad, my, mw, (st.left or 0) > 0 and GREEN_LED or { 0.45, 0.45, 0.45 })
    self:meter(KG.T("IGUI_KnoxGamble_Wheel_MeterNext"), next, x + pad * 2 + mw, my, mw, AMBER)
    y = bottom + self:px(8)
    y = y + self:px(10)
    self:drawRect(x + pad, y, w - pad * 2, self:px(2), 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    y = y + self:px(10)
    self:drawText(KG.T("IGUI_KnoxGamble_Wheel_Prizes"), x + pad, y, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontS)
    self:drawTextRight(KG.T("IGUI_KnoxGamble_Wheel_Odds"), x + w - pad, y, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontS)
    y = y + self.hS + self:px(6)
    -- the rows share what's left of the panel, so the list always fits inside it
    local rowH = math.floor(math.max(self.hS + self:px(6), math.min(self.hM + self:px(26), (self.areaY + h - pad - y) / #ROWS)))
    local big = rowH >= self.hM + self:px(8)
    local font, fh = big and self.fontM or self.fontS, big and self.hM or self.hS
    local icon = math.max(8, math.min(rowH - self:px(10), self:px(40)))
    local chances = PW.chances()
    local lit = not self.spin and self.shown and self.shown.kind
    for i, kind in ipairs(ROWS) do
        local ry = y + (i - 1) * rowH
        if lit == kind then
            self:drawRect(x + self:px(6), ry, w - self:px(12), rowH, 0.9, 0.62, 0.47, 0.12)
        elseif i % 2 == 0 then
            self:drawRect(x + self:px(6), ry, w - self:px(12), rowH, 0.25, 0, 0, 0)
        end
        local iconBoxW = math.max(icon, math.floor(icon * 1.95))
        local ix = x + pad
        self:drawPrizeIcon(kind, ix, ry, iconBoxW, rowH, icon)
        local ty = ry + (rowH - fh) / 2
        local colour = kind == "jackpot" and { 1, 0.85, 0.3 } or { 0.95, 0.95, 0.92 }
        self:drawText(self:prizeName(kind), ix + iconBoxW + self:px(10), ty, colour[1], colour[2], colour[3], 1, font)
        local odds = kind == "jackpot" and (st.odds or PW.jackpotOdds) or math.max(1, math.floor(1 / chances[kind] + 0.5))
        self:drawTextRight(KG.T("IGUI_KnoxGamble_Wheel_OneIn", (string.gsub(KG.money(odds), "%$", ""))), x + w - pad, ty, 0.78, 0.78, 0.72, 1, font)
    end

end
---------------------------------------------------------------------------
-- Opening it: right-click the wheel
---------------------------------------------------------------------------

function C.openWheel(player, square)
    if C.pwWindow then C.pwWindow:closeWindow("pwWindow") end
    C.pendingWheelSquare = square
    C.send("pw_open", { x = square:getX(), y = square:getY(), z = square:getZ() })
end

function C.onWheelCommand(command, args)
    local player = getPlayer()
    if command == "pwState" then
        local win = C.pwWindow
        if not win and C.pendingWheelSquare then
            win = WW:new(C.pendingWheelSquare, C.uiScale())
            win:initialise()
            win:addToUIManager()
            C.center(win)
            C.pwWindow = win
            C.pendingWheelSquare = nil
        end
        if win then win:apply(args) end
    elseif command == "pwClosed" then
        C.pendingWheelSquare = nil
        if C.pwWindow then C.pwWindow:closeWindow("pwWindow") end
        if args.message and player then player:setHaloNote(KG.text(args.message)) end
    end
end

local previous = C.onRouletteCommand
function C.onRouletteCommand(command, args)
    if command == "pwState" or command == "pwClosed" then return C.onWheelCommand(command, args) end
    if previous then return previous(command, args) end
end

local function onWorldMenu(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    for _, object in ipairs(worldobjects) do
        local square = object.getSquare and object:getSquare()
        local wheel, ax, ay, face = PW.wheelOn(square)
        if wheel then
            KG.applySandbox()
            -- the right-clicked object rides along so Viewpoint (first person) offers it too
            local option = context:addOption(KG.T("IGUI_KnoxGamble_Wheel_Menu"), player, C.openWheel, square, object)
            if not PW.enabled then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Wheel_Off"))
            elseif not PW.powered(square) then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Wheel_NoPower"))
            elseif PW.distance(face, ax, ay, player:getX(), player:getY()) > PW.REACH or math.floor(player:getZ()) ~= square:getZ() then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Wheel_StandAt"))
            else
                C.addTip(option, KG.T("IGUI_KnoxGamble_Wheel_MenuTip", KG.money(PW.jackpot)))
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
    if not ok then print("[KnoxGamble] Prize wheel menu error: " .. tostring(err)) end
end)
