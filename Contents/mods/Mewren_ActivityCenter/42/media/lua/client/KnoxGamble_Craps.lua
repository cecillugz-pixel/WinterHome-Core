-- Knox Gamble: the craps window (client side). See docs/plan-craps.md.
-- Stand at a craps table and right-click it. Pick a chip, click the layout to bet (right-click a bet to
-- take it down), add odds behind your bets with a number, and roll when the dice are yours (or press
-- Ready while someone else shoots). The server decides each roll at once; this window throws the dice
-- across the felt, then shows what happened. Until the dice land it keeps showing the table as it was.

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Craps"
require "KnoxGamble/KG_CrapsLayout"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Roulette"
require "KnoxGamble_Help"

local KG = KnoxGamble
local C = KG.Client
local CR = KG.Craps
local L = KG.CrapsLayout
local Base = KG.TableBase

KG.CrapsWindow = Base:derive("KnoxGambleCraps")
local CW = KG.CrapsWindow

local LAYOUT_W = 860               -- the layout picture on screen (scale 1)
local PANEL_W = 270
local CHIPS = { 1, 5, 25, 100, 500 }
local CHIP_COLOURS = { [1] = { 0.85, 0.85, 0.82 }, [5] = { 0.85, 0.2, 0.22 }, [25] = { 0.2, 0.62, 0.35 },
    [100] = { 0.35, 0.35, 0.38 }, [500] = { 0.6, 0.35, 0.8 } }
local COLOURS = { { 0.95, 0.85, 0.25 }, { 0.3, 0.75, 1.0 }, { 1.0, 0.45, 0.75 }, { 0.45, 0.95, 0.5 }, { 1.0, 0.55, 0.2 },
    { 0.75, 0.55, 1.0 }, { 0.8, 0.8, 0.8 }, { 0.6, 0.85, 0.85 }, { 0.9, 0.7, 0.55 }, { 0.7, 0.9, 0.6 } }
local THROW_MS = 1500
local ODDS_ROWS = 4
-- bet names (translated) for the odds rows and messages
local NAMES = { pass = "IGUI_KnoxGamble_Craps_BetPass", dontpass = "IGUI_KnoxGamble_Craps_BetDontPass", come = "IGUI_KnoxGamble_Craps_BetCome",
    dontcome = "IGUI_KnoxGamble_Craps_BetDontCome" }

local textures = {}
local function tex(path)
    if textures[path] == nil then textures[path] = getTexture(path) or false end
    return textures[path] or nil
end
local function die(n, size) return tex("media/textures/KnoxGamble/Craps/Die_" .. n .. "_" .. size .. ".png") end

-- The bet a layout spot stands for (kind, n), or nil for spots you can't bet on directly.
local function betForSpot(key)
    if not key then return nil end
    local n = tonumber(string.match(key, "%d+$"))
    if string.find(key, "^place") then return "place", n end
    if string.find(key, "^hard") then return "hard", n end
    if string.find(key, "^num") or string.find(key, "^dc%d") then return nil end
    return key, nil
end

function CW:new(square, scale)
    local o = ISPanel:new(0, 0, 600, 400)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.backgroundColor = { r = 0.04, g = 0.06, b = 0.05, a = 0.98 }
    o.topY = o.header + o:px(8)
    o.barH = o.hM + o:px(14)
    o.layoutX, o.layoutY = o:px(16), o.topY + o.barH + o:px(6)
    o.layoutW = o:px(LAYOUT_W)
    o.layoutH = math.floor(o.layoutW * L.H / L.W)
    o.panelX = o.layoutX + o.layoutW + o:px(14)
    o.messageY = o.layoutY + o.layoutH + o:px(10)
    o.row1 = o.messageY + o.hM + o:px(8)
    o:setWidth(o.panelX + o:px(PANEL_W) + o:px(16))
    o:setHeight(o.row1 + o.btnH + o:px(14))
    o.dieSize = scale < 1.15 and 48 or (scale < 1.6 and 72 or 96)
    o.chip = 5
    o.st = { bets = {}, players = {}, history = {}, roll = 0 }
    o.view = o.st
    return o
end

function CW:createChildren()
    ISPanel.createChildren(self)
    local unit = 1 / self.scale
    local px = self.panelX * unit
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), CW.onLeave, { 0.9, 0.35, 0.3 }, self.width * unit - 96, self:px(8), 84)
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), function() if C.openHelp then C.openHelp("craps") end end, C.GOLD, self.width * unit - 246, self:px(8), 140)
    -- chips, the shooter's button, the odds rows
    self.chipBtns = {}
    local y = self.layoutY + self.hS * 2 + self:px(64)
    for i, v in ipairs(CHIPS) do
        local b = self:addBtn("$" .. v, CW.onPickChip, CHIP_COLOURS[v], px + 6 + (i - 1) * 52, y, 48)
        b.internal = v
        table.insert(self.chipBtns, b)
    end
    self.chipsY = y
    self.rollBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Craps_Roll"), CW.onRoll, { 0.95, 0.25, 0.2 }, px + 6, y + self.btnH + self:px(14), PANEL_W - 12)
    self.rollBtn.font = self.fontM
    self.rollBtn:setHeight(self.hM + self:px(16))
    self.oddsY = y + self.btnH + self:px(14) + self.hM + self:px(24) + self.hS + self:px(12)
    self.oddsRows = {}
    for i = 1, ODDS_ROWS do
        local ry = self.oddsY + self.hS + self:px(6) + (i - 1) * (self.hS + self.btnH + self:px(8)) + self.hS
        local row = {}
        row.minus = self:addBtn("-", CW.onOdds, C.GOLD, px + 6, ry, 40)
        row.plus = self:addBtn("+", CW.onOdds, C.GOLD, px + 50, ry, 40)
        row.max = self:addBtn(KG.T("IGUI_KnoxGamble_Craps_Max"), CW.onOdds, C.GOLD, px + 94, ry, 70)
        row.off = self:addBtn(KG.T("IGUI_KnoxGamble_Craps_Off"), CW.onOdds, { 0.7, 0.7, 0.7 }, px + 168, ry, 70)
        for _, b in ipairs({ row.minus, row.plus, row.max, row.off }) do b.row = i end
        row.minus.how, row.plus.how, row.max.how, row.off.how = "minus", "plus", "max", "off"
        row.y = ry
        self.oddsRows[i] = row
    end
    self.modeBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_ForFun"), CW.onMode, C.GOLD, 16, self.row1, 150)
    self.cashInBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_CashInPlaques"), CW.onCashIn, C.GOLD, 176, self.row1, 170)
    self:refresh()
end

function CW:throwing() return self.throw ~= nil end

-- Your bets with a number (they can take odds), in the order the odds rows show them.
function CW:oddsBets()
    local out = {}
    for _, b in ipairs(self.view.bets or {}) do
        local n = CR.numberOf(b, self.view.point)
        if n and NAMES[b.kind] then table.insert(out, { bet = b, n = n }) end
    end
    return out
end

function CW:refresh()
    if not self.rollBtn then return end
    local st = self.view
    local busy = self:throwing() or self.awaiting
    local betting = (st.phase or "betting") == "betting" and not busy
    self.rollBtn:setTitle(KG.T(st.youShoot and "IGUI_KnoxGamble_Craps_Roll" or (st.ready and "IGUI_KnoxGamble_Craps_NotReady" or "IGUI_KnoxGamble_Craps_Ready")))
    self.rollBtn:setEnable(betting)
    for _, b in ipairs(self.chipBtns) do b:setEnable(true) end         -- picking a chip is always fine
    self.modeBtn:setTitle(st.mode == "cash" and KG.T("IGUI_KnoxGamble_Common_PlayingForCash") or KG.T("IGUI_KnoxGamble_Common_PlayingForFun"))
    self.modeBtn:setEnable(#(st.bets or {}) == 0 and not busy)
    self.cashInBtn:setVisible((st.plaques or 0) > 0)
    local list = self:oddsBets()
    for i, row in ipairs(self.oddsRows) do
        local show = list[i] ~= nil
        for _, b in ipairs({ row.minus, row.plus, row.max, row.off }) do
            b:setVisible(show)
            b:setEnable(betting)
        end
    end
end

function CW:onPickChip(button) self.chip = button.internal C.chipClick() end
function CW:onLeave() C.send("cr_leave") end
function CW:onCashIn() C.send("cr_cashin") end
function CW:onMode()
    local mode = self.view.mode == "cash" and "fun" or "cash"
    if not C.cashBlocked(self, mode) then C.send("cr_mode", { mode = mode }) end
end

function CW:onRoll()
    if self:throwing() or self.awaiting then return end
    if self.view.youShoot then
        self.awaiting = getTimestampMs()
        C.sound("KnoxGambleDiceShake")
        C.send("cr_roll", { roll = self.view.roll })
    else
        C.send("cr_ready", { roll = self.view.roll })
    end
    self:refresh()
end

-- The odds behind row i's bet: a chip more or less (in the bet's exact multiple), the most, or none.
function CW:onOdds(button)
    local entry = self:oddsBets()[button.row]
    if not entry then return end
    local b, n = entry.bet, entry.n
    local unit = CR.oddsUnit(b.kind, n) or 1
    local limit = CR.oddsLimit(b.kind, n, b.amount)
    local step = math.max(unit, math.floor(self.chip / unit) * unit)
    local now = b.odds or 0
    local want = now
    if button.how == "plus" then want = math.min(limit, now + step)
    elseif button.how == "minus" then want = math.max(0, now - step)
    elseif button.how == "max" then want = limit
    else want = 0 end
    want = math.floor(want / unit) * unit
    if want == now then return end
    C.chipClick()
    C.send("cr_odds", { roll = self.view.roll, kind = b.kind, n = b.n, amount = want })
end

function CW:layoutPoint(x, y)
    local lx, ly = x - self.layoutX, y - self.layoutY
    if lx < 0 or ly < 0 or lx >= self.layoutW or ly >= self.layoutH then return nil end
    return lx * L.W / self.layoutW, ly * L.H / self.layoutH
end

function CW:spotAt(x, y)
    local px, py = self:layoutPoint(x, y)
    if not px then return nil end
    -- the smallest spot under the point (a number's strips sit inside the number box)
    local best, area
    for key, r in pairs(L.spots) do
        if px >= r[1] and px < r[3] and py >= r[2] and py < r[4] then
            local a = (r[3] - r[1]) * (r[4] - r[2])
            if not area or a < area then best, area = key, a end
        end
    end
    return best
end

function CW:onMouseDown(x, y)
    local kind, n = betForSpot(self:spotAt(x, y))
    if kind and (self.view.phase or "betting") == "betting" and not self:throwing() then
        C.chipClick()
        local px, py = self:layoutPoint(x, y)
        C.send("cr_bet", { roll = self.view.roll, bet = { kind = kind, n = n, amount = self.chip }, ax = px, ay = py })
        return true
    end
    return ISPanel.onMouseDown(self, x, y)
end

function CW:onRightMouseDown(x, y)
    local key = self:spotAt(x, y)
    if not key or self:throwing() then return end
    local kind, n = betForSpot(key)
    if not kind then
        -- a Don't Come bet behind a number
        local dn = tonumber(string.match(key, "^dc(%d+)$"))
        if dn then kind, n = "dontcome", dn end
    end
    if kind then C.send("cr_takedown", { roll = self.view.roll, kind = kind, n = n }) end
    return true
end

-- A new state from the server. A new roll throws the dice first; the table changes when they land.
function CW:kgApply(state)
    self.awaiting = nil
    if state.message then self.notice = KG.text(state.message) end
    if not self.opened then
        -- the first look at the table: no throw for a roll that happened before you came
        self.opened, self.st, self.view, self.prevPoint = true, state, state, state.point
        self:refresh()
        return
    end
    if (state.roll or 0) > (self.st.roll or 0) and state.dice then
        self.throw = { start = getTimestampMs(), dice = state.dice, seed = state.roll, hit = false }
        self.notice = nil
        C.sound("KnoxGambleDiceThrow")
        self.st = state
        self:refresh()
        return
    end
    self.st = state
    if not self.throw then self.view = state end
    self:refresh()
end

-- The dice have landed: show the new table and what you won or lost.
function CW:land()
    local st = self.st
    self.throw = nil
    self.view = st
    self.landed = { dice = st.dice, at = getTimestampMs() }
    local d = st.dice or { 0, 0 }
    local total = d[1] + d[2]
    local r = st.result
    local text = KG.T("IGUI_KnoxGamble_Craps_Rolled", tostring(total))
    if st.sevenOut then text = KG.T("IGUI_KnoxGamble_Craps_SevenOut")
    elseif st.point and not self.prevPoint then text = KG.T("IGUI_KnoxGamble_Craps_PointIs", tostring(st.point))
    elseif self.prevPoint and st.point == nil and total == self.prevPoint then text = KG.T("IGUI_KnoxGamble_Craps_PointHit", tostring(total)) end
    if r and r.net and r.net ~= 0 then
        text = text .. "  " .. KG.T(r.net > 0 and "IGUI_KnoxGamble_Craps_YouWon" or "IGUI_KnoxGamble_Craps_YouLost", KG.money(math.abs(r.net)))
        if r.net > 0 then C.sound("KnoxGamblePayout") end
    end
    self.notice = text
    self.prevPoint = st.point
    self:refresh()
end

function CW:watch()
    local player = getPlayer()
    if not player then return end
    local t = { x = self.tableX, y = self.tableY }
    local square = getCell():getGridSquare(self.tableX, self.tableY, self.tableZ)
    local found = CR.tableAt(square)
    if found then t = found end
    local away = not found or CR.distance(t, player:getX(), player:getY()) > 2.0 or math.floor(player:getZ()) ~= self.tableZ
    -- danger (hurt, or something hostile coming) pauses the table for everyone, as at roulette
    local health = player:getBodyDamage():getOverallBodyHealth()
    local hurt = self.lastHealth ~= nil and health < self.lastHealth - 0.01
    self.lastHealth = health
    local danger = hurt or (C.hostileComing and C.hostileComing(player))
    if danger then self.dangerUntil = getTimestampMs() + 3000 end
    danger = danger or (self.dangerUntil and getTimestampMs() < self.dangerUntil)
    if danger and not self.pauseSent then self.pauseSent = true C.send("cr_pause") end
    if not danger and self.pauseSent then self.pauseSent = nil C.send("cr_resume") end
    self.pauseReason = danger and "danger" or (away and "stood" or nil)
end

function CW:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    if now >= self.nextCheck then
        self.nextCheck = now + 500
        self:watch()
        self:refresh()
    end
    if self.awaiting and now - self.awaiting > 8000 then self.awaiting = nil self:refresh() end
    -- the dice landed a while ago but the table hasn't opened for bets: ask the server how things stand
    if not self.throw and (self.view.phase or "betting") ~= "betting" and self.landed and now - self.landed.at > 4000
        and (not self.askedAt or now - self.askedAt > 3000) then
        self.askedAt = now
        C.send("cr_view")
    end
    local th = self.throw
    if th then
        local t = (now - th.start) / THROW_MS
        if t >= 0.55 and not th.hit then th.hit = true C.sound("KnoxGambleDiceHit") end
        if t >= 1 then self:land() end
    end
    self:drawHeader(KG.T("IGUI_KnoxGamble_Craps_Title"))
    -- the right panel's background here, under the buttons (render() draws after them, over them)
    local px, pw = self.panelX, self.width - self.panelX - self:px(16)
    self:drawRect(px, self.layoutY, pw, self.layoutH, 0.9, 0.02, 0.1, 0.06)
    self:drawRectBorder(px, self.layoutY, pw, self.layoutH, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
end

-- Where a bet's chips sit: where they were put down, or (moved bets, computer players) inside the spot,
-- each player a little apart so stacks don't hide each other.
function CW:chipPoint(key, colour, odds, bet)
    local r = L.spots[key]
    if not r then return nil end
    if bet and bet.ax and bet.ay then
        local cx = self.layoutX + bet.ax * self.layoutW / L.W
        local cy = self.layoutY + bet.ay * self.layoutH / L.H
        if odds then cx, cy = cx + self:px(20), cy - self:px(6) end
        return cx, cy
    end
    local sx = self.layoutW / L.W
    local cx = self.layoutX + (r[1] + r[3]) / 2 * sx
    local cy = self.layoutY + (r[2] + r[4]) / 2 * self.layoutH / L.H
    -- in a number's box the chips sit under the number, not on it
    if string.find(key, "^num") then cy = self.layoutY + (r[2] + (r[4] - r[2]) * 0.82) * self.layoutH / L.H end
    local spread = math.min((r[3] - r[1]) * sx * 0.26, self:px(110))
    local k = ((colour or 1) - 1) % 6
    cx = cx + (k - 2.5) / 2.5 * spread
    if odds then cx, cy = cx + self:px(20), cy - self:px(6) end
    return cx, cy
end

function CW:drawDice(x, y, faces, angle, size)
    for i = 1, 2 do
        local t = die(faces[i], self.dieSize)
        if t then
            local dx = (i == 1 and -0.55 or 0.55) * self.dieSize
            if angle then self:DrawTextureAngle(t, x + dx, y, angle * (i == 1 and 1 or -1.3))
            else self:drawTextureScaled(t, x + dx - size / 2, y - size / 2, size, size, 1, 1, 1, 1) end
        end
    end
end

function CW:render()
    ISPanel.render(self)
    local st = self.view
    local now = getTimestampMs()
    -- the bar over the layout: the point, the shooter, the last rolls
    local bx, by = self.layoutX, self.topY
    self:drawRect(bx, by, self.layoutW, self.barH, 0.9, 0.02, 0.1, 0.06)
    self:drawRectBorder(bx, by, self.layoutW, self.barH, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    local puck = tex("media/textures/KnoxGamble/Craps/Puck_" .. (st.point and "On" or "Off") .. ".png")
    local ph = self.barH - self:px(6)
    if puck then self:drawTextureScaled(puck, bx + self:px(6), by + self:px(3), ph, ph, 1, 1, 1, 1) end
    local line = st.point and KG.T("IGUI_KnoxGamble_Craps_ThePoint", tostring(st.point)) or KG.T("IGUI_KnoxGamble_Craps_ComeOut")
    self:drawText(line, bx + ph + self:px(14), by + (self.barH - self.hM) / 2, 1, 0.92, 0.6, 1, self.fontM)
    local shooter = st.youShoot and KG.T("IGUI_KnoxGamble_Craps_YourDice") or KG.T("IGUI_KnoxGamble_Craps_Shooter", tostring(st.shooter or "-"))
    self:drawText(shooter, bx + self:px(330), by + (self.barH - self.hS) / 2, 0.85, 0.85, 0.8, 1, self.fontS)
    local hs = self.barH - self:px(14)
    local hx = bx + self.layoutW - self:px(8)
    for i = 1, math.min(8, #(st.history or {})) do
        local h = st.history[i]
        local total = h[1] + h[2]
        local w = hs * 2 + self:px(10)
        hx = hx - w
        self:drawRect(hx, by + self:px(5), w - self:px(4), self.barH - self:px(10), i == 1 and 0.9 or 0.5, total == 7 and 0.5 or 0.08, 0.08, 0.08)
        self:drawTextCentre(tostring(total), hx + (w - self:px(4)) / 2, by + (self.barH - self.hS) / 2, total == 7 and 1 or 0.9, total == 7 and 0.6 or 0.9, 0.85, 1, self.fontS)
    end
    -- the layout
    local felt = tex("media/textures/KnoxGamble/Craps/Layout.png")
    if felt then self:drawTextureScaled(felt, self.layoutX, self.layoutY, self.layoutW, self.layoutH, 1, 1, 1, 1) end
    self:drawRectBorder(self.layoutX, self.layoutY, self.layoutW, self.layoutH, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    -- the puck on the point's box
    if st.point and puck then
        local r = L.spots["num" .. st.point]
        local cx = self.layoutX + (r[1] + r[3]) / 2 * self.layoutW / L.W
        local cy = self.layoutY + r[2] * self.layoutH / L.H + self:px(4)
        local s = self:px(30)
        self:drawTextureScaled(puck, cx + self:px(26), cy, s, s, 1, 1, 1, 1)
    end
    -- the spot under the mouse
    local hover = self:spotAt(self:getMouseX(), self:getMouseY())
    if hover and betForSpot(hover) and not self:throwing() then
        local r = L.spots[hover]
        local sx, sy = self.layoutW / L.W, self.layoutH / L.H
        self:drawRect(self.layoutX + r[1] * sx, self.layoutY + r[2] * sy, (r[3] - r[1]) * sx, (r[4] - r[2]) * sy, 0.12, 1, 1, 0.8)
    end
    -- everyone's chips, a marker in each player's colour; odds stacked beside
    local chipW = self:px(30)
    for _, p in ipairs(st.players or {}) do
        local colour = COLOURS[p.colour] or C.GOLD
        for _, b in ipairs(p.bets or {}) do
            local key = CR.spotOf(b)
            local cx, cy = self:chipPoint(key, p.colour, nil, b)
            if cx then
                C.drawChips(self, b.amount, cx, cy + self:px(10), chipW, 1, 8, true)
                self:drawRect(cx - self:px(8), cy + self:px(12), self:px(16), self:px(4), 1, colour[1], colour[2], colour[3])
                if (b.odds or 0) > 0 then
                    local ox, oy = self:chipPoint(key, p.colour, true, b)
                    C.drawChips(self, b.odds, ox, oy + self:px(10), chipW * 0.85, 1, 8, true)
                end
            end
        end
    end
    -- the dice: tumbling across the felt to the back wall and back, then lying where they stopped
    local th = self.throw
    if th then
        local t = math.min(1, (now - th.start) / THROW_MS)
        local sx, sy = self.layoutX + self.layoutW * 0.85, self.layoutY + self.layoutH * 0.92
        local wx, wy = self.layoutX + self.layoutW * (0.42 + (th.seed % 5) * 0.03), self.layoutY + self.layoutH * 0.05
        local fx, fy = self.layoutX + self.layoutW * (0.48 + (th.seed % 3) * 0.04), self.layoutY + self.layoutH * 0.3
        local x, y
        if t < 0.55 then
            local u = t / 0.55
            x, y = sx + (wx - sx) * u, sy + (wy - sy) * u
        else
            local u = (t - 0.55) / 0.45
            local e = 1 - (1 - u) * (1 - u)
            x, y = wx + (fx - wx) * e, wy + (fy - wy) * e - math.sin(u * math.pi) * self:px(20)
        end
        local spin = (1 - t) * (1 - t) * 1440
        local faces = t < 0.85 and { (math.floor(now / 70) + th.seed) % 6 + 1, (math.floor(now / 90) + th.seed * 3) % 6 + 1 } or th.dice
        self:drawDice(x, y, faces, spin)
    elseif self.landed and self.landed.dice then
        local seed = st.roll or 0
        local fx, fy = self.layoutX + self.layoutW * (0.48 + (seed % 3) * 0.04), self.layoutY + self.layoutH * 0.3
        self:drawDice(fx, fy, self.landed.dice, nil, self.dieSize)
    end
    -- the panel: money, chips, the shooter's button, odds
    local x, w = self.panelX, self.width - self.panelX - self:px(16)
    local y = self.layoutY
    local onTable = 0
    for _, b in ipairs(st.bets or {}) do onTable = onTable + b.amount + (b.odds or 0) end
    local bank = st.mode == "cash" and (st.cash or 0) or (st.chips or 0)
    self:drawText(KG.T(st.mode == "cash" and "IGUI_KnoxGamble_Common_CashOnYou" or "IGUI_KnoxGamble_Roulette_ChipsTotal", KG.money(bank)), x + self:px(10), y + self:px(8), C.MONEY_GREEN[1], C.MONEY_GREEN[2], C.MONEY_GREEN[3], 1, self.fontS)
    self:drawText(KG.T("IGUI_KnoxGamble_Craps_OnTable", KG.money(onTable), KG.money(st.limit or KG.maxBet)), x + self:px(10), y + self:px(8) + self.hS, 0.85, 0.85, 0.8, 1, self.fontS)
    self:drawText(KG.T("IGUI_KnoxGamble_Craps_Chip"), x + self:px(10), self.chipsY - self.hS - self:px(4), C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontS)
    for _, b in ipairs(self.chipBtns or {}) do
        if b.internal == self.chip then
            for k = 0, self:px(3) - 1 do
                self:drawRectBorder(b.x - self:px(3) + k, b.y - self:px(3) + k, b.width + self:px(6) - 2 * k, b.height + self:px(6) - 2 * k, 1, 1, 0.9, 0.3)
            end
        end
    end
    -- under the shooter's button: who's waiting, or the clock
    local wait = st.timeLeft and KG.T("IGUI_KnoxGamble_Craps_RollsIn", tostring(st.timeLeft)) or (st.youShoot and KG.T("IGUI_KnoxGamble_Craps_TakeYourTime") or KG.T("IGUI_KnoxGamble_Craps_PressReady"))
    if (st.humans or 1)>1 and not st.allReady then wait=getText("IGUI_WinterHome0844_25c6fcebfd81") end
    if st.paused then wait = KG.T("IGUI_KnoxGamble_Roulette_Paused", st.paused) end
    self:drawTextCentre(wait, x + w / 2, self.oddsY - self.hS - self:px(6), 0.8, 0.8, 0.75, 1, self.fontS)
    self:drawText(KG.T("IGUI_KnoxGamble_Craps_Odds"), x + self:px(10), self.oddsY, C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontS)
    local list = self:oddsBets()
    if #list == 0 then
        local lines = C.wrapText and C.wrapText(KG.T("IGUI_KnoxGamble_Craps_OddsHint"), self.fontS, w - self:px(20)) or {}
        for i, l in ipairs(lines) do self:drawText(l, x + self:px(10), self.oddsY + self.hS + self:px(4) + (i - 1) * self.hS, 0.75, 0.75, 0.7, 1, self.fontS) end
    end
    for i, row in ipairs(self.oddsRows or {}) do
        local e = list[i]
        if e then
            local label = KG.T("IGUI_KnoxGamble_Craps_OddsRow", KG.T(NAMES[e.bet.kind]), tostring(e.n), KG.money(e.bet.odds or 0), KG.money(CR.oddsLimit(e.bet.kind, e.n, e.bet.amount)))
            self:drawText(label, x + self:px(10), row.y - self.hS - self:px(2), 1, 1, 1, 1, self.fontS)
        end
    end
    -- the message, and the people at the table
    self:drawTextCentre(self.notice or KG.T("IGUI_KnoxGamble_Craps_Hint"), self.layoutX + self.layoutW / 2, self.messageY, 1, 1, 1, 1, self.fontM)
    local px0 = self:px(370)
    for _, p in ipairs(st.players or {}) do
        local colour = COLOURS[p.colour] or C.GOLD
        local name = p.me and KG.T("IGUI_KnoxGamble_Poker_You") or p.name
        if p.rider then name = KG.T("IGUI_KnoxGamble_Craps_Riding", name) end
        self:drawRect(px0, self.row1 + self:px(4), self.hS - self:px(6), self.hS - self:px(6), 1, colour[1], colour[2], colour[3])
        self:drawText(name, px0 + self.hS, self.row1 + self:px(2), 0.9, 0.9, 0.85, 1, self.fontS)
        px0 = px0 + self.hS + getTextManager():MeasureStringX(self.fontS, name) + self:px(16)
    end
    if self.pauseReason then self:drawPause(self.pauseReason == "danger" and nil or KG.T("IGUI_KnoxGamble_Craps_StandAt")) end
end

---------------------------------------------------------------------------
-- Opening it, and messages
---------------------------------------------------------------------------

function C.openCraps(player, square)
    if C.crWindow then C.crWindow:closeWindow("crWindow") end
    C.pendingCrapsSquare = square
    C.send("cr_open", { x = square:getX(), y = square:getY(), z = square:getZ() })
end

function C.onCrapsCommand(command, args)
    local player = getPlayer()
    if command == "crState" then
        local win = C.crWindow
        if not win and C.pendingCrapsSquare then
            win = CW:new(C.pendingCrapsSquare, C.uiScale())
            win:initialise()
            win:addToUIManager()
            C.center(win)
            C.crWindow = win
            C.pendingCrapsSquare = nil
        end
        if win then win:kgApply(args) end
    elseif command == "crClosed" then
        C.pendingCrapsSquare = nil
        if C.crWindow then C.crWindow:closeWindow("crWindow") end
        if args.message and player then player:setHaloNote(KG.text(args.message)) end
    end
end

local previous = C.onRouletteCommand
function C.onRouletteCommand(command, args)
    if command == "crState" or command == "crClosed" then return C.onCrapsCommand(command, args) end
    if previous then return previous(command, args) end
end

local function onWorldMenu(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    for _, object in ipairs(worldobjects) do
        local square = object.getSquare and object:getSquare()
        local t = square and CR.tableAt(square)
        if t then
            local option = context:addOption(KG.T("IGUI_KnoxGamble_Craps_Menu"), player, C.openCraps, square, object)
            if C.activeWindow() or C.crWindow then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Common_AlreadyPlaying"))
            elseif CR.distance(t, player:getX(), player:getY()) > 2.0 then
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Craps_StandAt"))
            else
                C.addTip(option, KG.T("IGUI_KnoxGamble_Craps_MenuTip"))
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
    if not ok then print("[KnoxGamble] Craps menu error: " .. tostring(err)) end
end)

-- How to play: the game on the first page, every bet with example dice on the second.
if C.HELP then
    C.HELP.craps = { title = "IGUI_KnoxGamble_Help_CrapsTitle", rankings = true, rankingsLabel = "IGUI_KnoxGamble_Help_CrBets", picAspect = 1, picsLeft = true,
        tex = function(id) return die(tonumber(id), 96) end, sections = {
            { "IGUI_KnoxGamble_Help_GoalTitle", "IGUI_KnoxGamble_Help_CrGoal" },
            { "IGUI_KnoxGamble_Help_CrComeOutTitle", "IGUI_KnoxGamble_Help_CrComeOut" },
            { "IGUI_KnoxGamble_Help_CrPointTitle", "IGUI_KnoxGamble_Help_CrPoint" },
            { "IGUI_KnoxGamble_Help_CrBeginnerTitle", "IGUI_KnoxGamble_Help_CrBeginner" },
            { "IGUI_KnoxGamble_Help_CrHowTitle", "IGUI_KnoxGamble_Help_CrHow" },
            { "IGUI_KnoxGamble_Common_PlayingForCash", "IGUI_KnoxGamble_Help_CrCash" },
        }, rows = {
            { "IGUI_KnoxGamble_Craps_BetPass", { "3", "4" }, "IGUI_KnoxGamble_Help_CrRowPass" },
            { "IGUI_KnoxGamble_Craps_BetDontPass", { "1", "2" }, "IGUI_KnoxGamble_Help_CrRowDontPass" },
            { "IGUI_KnoxGamble_Craps_BetOdds", { "2", "2" }, "IGUI_KnoxGamble_Help_CrRowOdds" },
            { "IGUI_KnoxGamble_Craps_BetCome", { "5", "6" }, "IGUI_KnoxGamble_Help_CrRowCome" },
            { "IGUI_KnoxGamble_Craps_BetDontCome", { "6", "6" }, "IGUI_KnoxGamble_Help_CrRowDontCome" },
            { "IGUI_KnoxGamble_Craps_BetField", { "1", "1" }, "IGUI_KnoxGamble_Help_CrRowField" },
            { "IGUI_KnoxGamble_Craps_BetPlace", { "2", "4" }, "IGUI_KnoxGamble_Help_CrRowPlace" },
            { "IGUI_KnoxGamble_Craps_BetHard", { "4", "4" }, "IGUI_KnoxGamble_Help_CrRowHard" },
            { "IGUI_KnoxGamble_Craps_BetAny7", { "1", "6" }, "IGUI_KnoxGamble_Help_CrRowAny7" },
            { "IGUI_KnoxGamble_Craps_BetAnyCraps", { "6", "6" }, "IGUI_KnoxGamble_Help_CrRowAnyCraps" },
        } }
end
