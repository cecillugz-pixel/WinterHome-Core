-- Knox Gamble: the mahjong window (client side). Right-click a Mahjong Set on a table while seated
-- next to it. Your hand is along the bottom (click a tile to lift it, click it again or right-click it to discard),
-- the other three players sit round the felt, everyone's discards lie in front of them. Tiles slide
-- like the cards do. The server decides everything; this only shows it and sends your choices.

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tables"
require "KnoxGamble/KG_Mahjong"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Help"

local KG = KnoxGamble
local C = KG.Client
local MJ = KG.Mahjong

local BASE_W, FELT_H = 1200, 600
local GOLD = { 0.85, 0.7, 0.32 }
local SET_ITEM = "KnoxGamble.MahjongSet"

-- every tile's name (for the log, hints and results)
C.MJ_TILE_NAMES = {
    o1 = "IGUI_KnoxGamble_MjTile_o1", o2 = "IGUI_KnoxGamble_MjTile_o2", o3 = "IGUI_KnoxGamble_MjTile_o3", o4 = "IGUI_KnoxGamble_MjTile_o4",
    o5 = "IGUI_KnoxGamble_MjTile_o5", o6 = "IGUI_KnoxGamble_MjTile_o6", o7 = "IGUI_KnoxGamble_MjTile_o7", o8 = "IGUI_KnoxGamble_MjTile_o8",
    o9 = "IGUI_KnoxGamble_MjTile_o9", b1 = "IGUI_KnoxGamble_MjTile_b1", b2 = "IGUI_KnoxGamble_MjTile_b2", b3 = "IGUI_KnoxGamble_MjTile_b3",
    b4 = "IGUI_KnoxGamble_MjTile_b4", b5 = "IGUI_KnoxGamble_MjTile_b5", b6 = "IGUI_KnoxGamble_MjTile_b6", b7 = "IGUI_KnoxGamble_MjTile_b7",
    b8 = "IGUI_KnoxGamble_MjTile_b8", b9 = "IGUI_KnoxGamble_MjTile_b9", c1 = "IGUI_KnoxGamble_MjTile_c1", c2 = "IGUI_KnoxGamble_MjTile_c2",
    c3 = "IGUI_KnoxGamble_MjTile_c3", c4 = "IGUI_KnoxGamble_MjTile_c4", c5 = "IGUI_KnoxGamble_MjTile_c5", c6 = "IGUI_KnoxGamble_MjTile_c6",
    c7 = "IGUI_KnoxGamble_MjTile_c7", c8 = "IGUI_KnoxGamble_MjTile_c8", c9 = "IGUI_KnoxGamble_MjTile_c9",
    we = "IGUI_KnoxGamble_MjTile_we", ws = "IGUI_KnoxGamble_MjTile_ws", ww = "IGUI_KnoxGamble_MjTile_ww", wn = "IGUI_KnoxGamble_MjTile_wn",
    zr = "IGUI_KnoxGamble_MjTile_zr", zg = "IGUI_KnoxGamble_MjTile_zg", zw = "IGUI_KnoxGamble_MjTile_zw",
    f1 = "IGUI_KnoxGamble_MjTile_f1", f2 = "IGUI_KnoxGamble_MjTile_f2", f3 = "IGUI_KnoxGamble_MjTile_f3", f4 = "IGUI_KnoxGamble_MjTile_f4",
    s1 = "IGUI_KnoxGamble_MjTile_s1", s2 = "IGUI_KnoxGamble_MjTile_s2", s3 = "IGUI_KnoxGamble_MjTile_s3", s4 = "IGUI_KnoxGamble_MjTile_s4",
}
local WIND_KEYS = { "IGUI_KnoxGamble_Mj_WindEast", "IGUI_KnoxGamble_Mj_WindSouth", "IGUI_KnoxGamble_Mj_WindWest", "IGUI_KnoxGamble_Mj_WindNorth" }
local FAN_KEYS = {
    Win = "IGUI_KnoxGamble_MjFan_Win", SelfDrawn = "IGUI_KnoxGamble_MjFan_SelfDrawn", KongWin = "IGUI_KnoxGamble_MjFan_KongWin",
    DragonPung = "IGUI_KnoxGamble_MjFan_DragonPung", SeatWind = "IGUI_KnoxGamble_MjFan_SeatWind", RoundWind = "IGUI_KnoxGamble_MjFan_RoundWind",
    AllChows = "IGUI_KnoxGamble_MjFan_AllChows", AllPungs = "IGUI_KnoxGamble_MjFan_AllPungs", PureSuit = "IGUI_KnoxGamble_MjFan_PureSuit",
    MixedSuit = "IGUI_KnoxGamble_MjFan_MixedSuit", SevenPairs = "IGUI_KnoxGamble_MjFan_SevenPairs",
    ThirteenOrphans = "IGUI_KnoxGamble_MjFan_ThirteenOrphans", OwnFlower = "IGUI_KnoxGamble_MjFan_OwnFlower",
}
local LOG_KEYS = {
    MjHandStarts = "IGUI_KnoxGamble_MjLog_HandStarts", MjDiscards = "IGUI_KnoxGamble_MjLog_Discards",
    MjWinsOff = "IGUI_KnoxGamble_MjLog_WinsOff", MjWinsSelf = "IGUI_KnoxGamble_MjLog_WinsSelf", MjWallEmpty = "IGUI_KnoxGamble_MjLog_WallEmpty",
    MjKong = "IGUI_KnoxGamble_MjLog_Kong", MjPung = "IGUI_KnoxGamble_MjLog_Pung", MjChow = "IGUI_KnoxGamble_MjLog_Chow",
    MjLeavesMidHand = "IGUI_KnoxGamble_MjLog_LeavesMidHand", MjLeaves = "IGUI_KnoxGamble_MjLog_Leaves",
    MjTakesSeat = "IGUI_KnoxGamble_MjLog_TakesSeat", MjSitsDown = "IGUI_KnoxGamble_MjLog_SitsDown",
    MjOpens = "IGUI_KnoxGamble_MjLog_Opens", MjOutOfTime = "IGUI_KnoxGamble_MjLog_OutOfTime",
    MjBack = "IGUI_KnoxGamble_MjLog_Back",
}

local textures = {}
local textureRetry = {}
local function texture(path)
    if textures[path] then return textures[path] end
    local now=getTimestampMs()
    if now<(textureRetry[path] or 0) then return nil end
    local tex=getTexture(path)
    if tex then textures[path]=tex;textureRetry[path]=nil
    else textureRetry[path]=now+2000 end
    return tex
end
function C.mjTile(id)
    if not id then return nil end
    return texture("media/textures/KnoxGamble/Mahjong/Tile_" .. id .. ".png")
end
local function tileName(id) local k = C.MJ_TILE_NAMES[id] return k and KG.T(k) or tostring(id) end

-- a log line: tile ids in the arguments become their names
local function logLine(e)
    local key = LOG_KEYS[e.key]
    if not key then return "" end
    local args = {}
    for i, a in ipairs(e.args or {}) do args[i] = C.MJ_TILE_NAMES[a] and tileName(a) or a end
    return KG.T(key, args[1], args[2], args[3])
end

KG.MahjongWindow = ISPanel:derive("KnoxGambleMahjong")
local MW = KG.MahjongWindow

function MW:new(square, scale)
    local o = ISPanel:new(0, 0, math.floor(BASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o.scale = scale
    o.moveWithMouse = true
    o.fontS, o.fontM, o.fontL = C.fontsFor(scale)
    local tm = getTextManager()
    o.hS, o.hM, o.hL = tm:getFontHeight(o.fontS), tm:getFontHeight(o.fontM), tm:getFontHeight(o.fontL)
    o.backgroundColor = { r = 0.04, g = 0.06, b = 0.05, a = 0.97 }
    o.borderColor = { r = GOLD[1], g = GOLD[2], b = GOLD[3], a = 1 }
    o.tableX, o.tableY, o.tableZ = square:getX(), square:getY(), square:getZ()
    o.header = math.max(o.hM, o.hS + o:px(10)) + o:px(16)
    o.btnH = o.hS + o:px(10)
    o.feltX, o.feltY, o.feltW, o.feltH = o:px(10), o.header + o:px(8), o.width - o:px(20), o:px(FELT_H)
    o.tw, o.th = o:px(52), o:px(70)           -- your tiles
    o.sw, o.sh = o:px(26), o:px(34)           -- small tiles (discards, sets)
    o.bw, o.bh = o:px(18), o:px(24)           -- backs of others' hands
    o.barY = o.feltY + o.feltH + o:px(8)
    o.row2 = o.barY + o.hM + o:px(6)
    o:setHeight(o.row2 + o.btnH * 2 + o:px(22))
    o.st = nil
    o.setup = { mode = "cash", stake = 1, chows = true, flowers = true }
    o.nextCheck = 0
    return o
end

function MW:px(n) return math.floor(n * self.scale + 0.5) end

function MW:addBtn(text, fn, x, y, w, colour)
    local b = ISButton:new(x, y, w, self.btnH, text, self, fn)
    b:initialise()
    b.font = self.fontS
    C.styleButton(b, colour or GOLD)
    self:addChild(b)
    return b
end

function MW:createChildren()
    ISPanel.createChildren(self)
    local y = self:px(8)
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), MW.onLeave, self.width - self:px(90), y, self:px(80), { 0.9, 0.35, 0.3 })
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), function() if C.openHelp then C.openHelp("mahjong") end end,
        self.width - self:px(240), y, self:px(140))
    -- the action bar (built once, shown when they apply)
    local x, w = self:px(14), self:px(118)
    self.actionBtns = {}
    for k = 1, 8 do
        local b = self:addBtn("", MW.onAction, x + (k - 1) * (w + self:px(6)), self.row2, w)
        b:setVisible(false)
        table.insert(self.actionBtns, b)
    end
    self.rebuyBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Poker_Rebuy"), MW.onRebuy, self.width - self:px(300), self.row2, self:px(140))

    -- the setup controls (before a table is open)
    local sy = self.feltY + self:px(200)
    local cx = self.width / 2

    self.chowBtn = self:addBtn("", MW.onSetupChows, cx + self:px(10), sy, self:px(190))
    self.flowerBtn = self:addBtn("", MW.onSetupFlowers, cx - self:px(200), sy + self.btnH + self:px(10), self:px(190))
    self.stakeBox = ISTextEntryBox:new("1", cx + self:px(10), sy + self.btnH + self:px(10), self:px(190), self.btnH)
    self.stakeBox.font = self.fontS
    self.stakeBox:initialise()
    self.stakeBox:instantiate()
    self.stakeBox:setOnlyNumbers(true)
    self:addChild(self.stakeBox)
    self.startBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Mj_OpenTable"), MW.onStart, cx - self:px(100), sy + 2 * (self.btnH + self:px(10)) + self:px(10), self:px(200), { 0.4, 0.85, 0.45 })
    self:refresh()
end

-- Seat positions on screen, relative to you: you at the bottom, the next player right, then top, then left.
function MW:place(seat)
    local you = self.st and self.st.you or 1
    return ({ "bottom", "right", "top", "left" })[MJ.mod(seat - you, 4) + 1]
end

-- Where a seat's discards lie (top-left of the grid) and how many per row.
function MW:discardGrid(pos)
    local cx, cy = self.feltX + self.feltW / 2, self.feltY + self.feltH / 2
    local gw = 10 * (self.sw + self:px(2))
    if pos == "bottom" then return cx - gw / 2, self.feltY + self.feltH - self.th - self:px(36) - 3 * (self.sh + self:px(2)), 10 end
    if pos == "top" then return cx - gw / 2, self.feltY + self:px(152), 10 end   -- below their name, tiles and sets
    local sgw = 6 * (self.sw + self:px(2))
    if pos == "left" then return self.feltX + self:px(200), cy - self:px(110), 6 end
    return self.feltX + self.feltW - self:px(200) - sgw, cy - self:px(110), 6
end

function MW:discardPos(pos, n)
    local x0, y0, per = self:discardGrid(pos)
    local i = n - 1
    return x0 + (i % per) * (self.sw + self:px(2)), y0 + math.floor(i / per) * (self.sh + self:px(2))
end

-- Your hand: where tile k sits (the drawn tile a little apart).
function MW:handPos(k, count, drawnApart)
    local x0 = self.feltX + self:px(20)
    local x = x0 + (k - 1) * (self.tw + self:px(2))
    if drawnApart and k == count then x = x + self:px(14) end
    return x, self.feltY + self.feltH - self.th - self:px(12)
end

-- Where a seat's own corner is (name, backs), for tiles flying from it.
function MW:seatOrigin(pos)
    local cx, cy = self.feltX + self.feltW / 2, self.feltY + self.feltH / 2
    if pos == "bottom" then return cx, self.feltY + self.feltH - self.th end
    if pos == "top" then return cx, self.feltY + self:px(30) end
    if pos == "left" then return self.feltX + self:px(60), cy end
    return self.feltX + self.feltW - self:px(60), cy
end

function MW:center() return self.feltX + self.feltW / 2 - self.sw / 2, self.feltY + self.feltH / 2 - self.sh / 2 end

-- Your hand in display order, with the drawn tile last.
function MW:myTiles()
    local st = self.st
    local hand = {}
    for _, t in ipairs(st.hand or {}) do table.insert(hand, t) end
    if st.drawn then
        for i, t in ipairs(hand) do if t == st.drawn then table.remove(hand, i) break end end
        MJ.sort(hand)
        table.insert(hand, st.drawn)
        return hand, true
    end
    return MJ.sort(hand), false
end

---------------------------------------------------------------------------
-- New state from the server: animations and sounds for what changed
---------------------------------------------------------------------------

function MW:applyState(st)
    local old = self.st
    self.st = st
    self.notice = st.message and KG.text(st.message) or self.notice
    if st.message then self.noticeUntil = getTimestampMs() + 5000 end
    self.selected = nil
    if not old or old.handNo ~= st.handNo then
        if st.phase ~= "waiting" and st.handNo and st.handNo > 0 then self:dealAnimation() end
    else
        -- a new discard slides from the thrower to their row
        local d = st.lastDiscard
        if d and (not old.lastDiscard or old.lastDiscard.id ~= d.id) and not d.robbing then
            local pos = self:place(d.seat)
            local n = #(st.seats[d.seat].discards or {})
            local fx, fy = self:seatOrigin(pos)
            local tx, ty = self:discardPos(pos, n)
            C.anim(self, { kind = "tex", key = "disc:" .. d.seat .. ":" .. n, tex = C.mjTile(d.tile), from = { fx, fy }, to = { tx, ty },
                w = self.sw, h = self.sh, dur = 260 })
            C.sound("KnoxGambleMahjongTile")
        end
        -- a tile you just drew slides in from the wall
        if st.drawn and (old.drawn ~= st.drawn or (old.hand and #old.hand ~= #(st.hand or {}))) and st.turn == st.you then
            local tiles = self:myTiles()
            local x, y = self:handPos(#tiles, #tiles, true)
            local cx, cy = self:center()
            C.anim(self, { kind = "tex", key = "drawn", tex = C.mjTile(st.drawn), from = { cx, cy }, to = { x, y }, w = self.tw, h = self.th, dur = 280 })
            C.sound("KnoxGambleMahjongTile", 120)
        end
        -- a claimed set: the discard slides to the claimer
        for i, s in ipairs(st.seats) do
            local before = old.seats and old.seats[i] and #old.seats[i].exposed or 0
            if #s.exposed > before then
                local cx, cy = self:center()
                local tx, ty = self:seatOrigin(self:place(i))
                local set = s.exposed[#s.exposed]
                C.anim(self, { kind = "tex", tex = C.mjTile(set.tile), from = { cx, cy }, to = { tx, ty }, w = self.sw, h = self.sh, dur = 300 })
                C.sound("KnoxGambleMahjongTile")
                C.sound("KnoxGambleMahjongTile", 90)
            end
        end
    end
    if st.result and not (old and old.result) and st.phase == "done" then
        if st.result.draw then C.sound("KnoxGambleMahjongShuffle") else C.sound("KnoxGambleMahjongWin") end
        if st.result.winner == st.you and C.moodFromResult then pcall(C.moodFromResult, self, st.result.total or 0, (st.result.fan or 0) >= 6) end
    end
    self:refresh()
end

-- A new hand: the wash sound, then your tiles slide in a few at a time.
function MW:dealAnimation()
    C.sound("KnoxGambleMahjongShuffle")
    local tiles, apart = self:myTiles()
    local cx, cy = self:center()
    for k, t in ipairs(tiles) do
        local x, y = self:handPos(k, #tiles, apart)
        local delay = 700 + math.floor((k - 1) / 4) * 260 + ((k - 1) % 4) * 40
        C.anim(self, { kind = "tex", key = "h" .. k, tex = C.mjTile(t), from = { cx, cy }, to = { x, y }, w = self.tw, h = self.th,
            delay = delay, dur = 260 })
        if (k - 1) % 4 == 0 then C.sound("KnoxGambleMahjongTile", delay) end
    end
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

function MW:refresh()
    if not self.startBtn then return end
    local st = self.st
    local setup = st == nil
    for _, b in ipairs({ self.chowBtn, self.flowerBtn, self.startBtn }) do b:setVisible(setup) end
    self.stakeBox:setVisible(false) -- 试玩的虚拟计分倍率固定为1，不接受真实下注
    if setup then
        local s = self.setup

        self.chowBtn:setTitle(KG.T(s.chows and "IGUI_KnoxGamble_Mj_ChowsOn" or "IGUI_KnoxGamble_Mj_ChowsOff"))
        self.flowerBtn:setTitle(KG.T(s.flowers and "IGUI_KnoxGamble_Mj_FlowersOn" or "IGUI_KnoxGamble_Mj_FlowersOff"))
    end
    for _, b in ipairs(self.actionBtns) do b:setVisible(false) end
    self.rebuyBtn:setVisible(st ~= nil and st.canRebuy == true and st.mode ~= nil)

    if not st or self.pauseReason then return end
    local actions = {}
    if st.claim then
        local c = st.claim
        if c.win then table.insert(actions, { "IGUI_KnoxGamble_Mj_Win", { kind = "win" }, { 0.95, 0.75, 0.2 } }) end
        if c.kong then table.insert(actions, { "IGUI_KnoxGamble_Mj_Kong", { kind = "kong" } }) end
        if c.pung then table.insert(actions, { "IGUI_KnoxGamble_Mj_Pung", { kind = "pung" } }) end
        for _, start in ipairs(c.chows or {}) do
            table.insert(actions, { "IGUI_KnoxGamble_Mj_ChowRun", { kind = "chow", start = start }, nil, start })
        end
        table.insert(actions, { "IGUI_KnoxGamble_Mj_Pass", { kind = "pass" }, { 0.6, 0.6, 0.6 } })
    elseif st.phase == "turn" and st.turn == st.you then
        if st.canWin then table.insert(actions, { "IGUI_KnoxGamble_Mj_WinSelf", { kind = "selfwin" }, { 0.95, 0.75, 0.2 } }) end
        for _, k in ipairs(st.kongs or {}) do table.insert(actions, { "IGUI_KnoxGamble_Mj_KongTile", { kind = "declare", tile = k.tile }, nil, k.tile }) end
    end
    for k, a in ipairs(actions) do
        local b = self.actionBtns[k]
        if b then
            local title = a[4] and KG.T(a[1], tileName(a[4])) or KG.T(a[1])
            b:setTitle(title)
            b.internal = a[2]
            if a[3] then C.styleButton(b, a[3]) else C.styleButton(b, GOLD) end
            b:setVisible(true)
        end
    end
end

function MW:onAction(button)
    local a = button.internal
    if not a or not self.st then return end
    if a.kind == "selfwin" then C.send("mj_win")
    elseif a.kind == "declare" then C.send("mj_kong", { tile = a.tile })
    else C.send("mj_claim", { id = self.st.claim and self.st.claim.id, kind = a.kind, start = a.start }) end
    for _, b in ipairs(self.actionBtns) do b:setVisible(false) end
end

function MW:onSetupMode()
    local mode = "cash"
    if not C.cashBlocked(self, mode) then self.setup.mode = mode end
    self:refresh()
end
function MW:onSetupChows() self.setup.chows = not self.setup.chows self:refresh() end
function MW:onSetupFlowers() self.setup.flowers = not self.setup.flowers self:refresh() end
function MW:onStart()
    local stake = 1 -- 试玩采用固定的虚拟得分单位
    C.send("mj_host", { x = self.tableX, y = self.tableY, z = self.tableZ, mode = self.setup.mode, stake = stake,
        chows = self.setup.chows, flowers = self.setup.flowers })
end
function MW:onRebuy() C.send("mj_rebuy") end
function MW:onCashIn() C.send("mj_cashin") end
function MW:onLeave()
    if self.st then C.send("mj_leave") else self:closeWindow() end
end

function MW:closeWindow()
    self:setVisible(false)
    self:removeFromUIManager()
    if C.mjWindow == self then C.mjWindow = nil end
end

-- The tile in your hand under the mouse (its place and the tile), when it's your turn to throw.
function MW:handTileAt(x, y)
    local st = self.st
    if not (st and st.phase == "turn" and st.turn == st.you and not self.pauseReason) then return nil end
    local tiles, apart = self:myTiles()
    for k, t in ipairs(tiles) do
        local tx, ty = self:handPos(k, #tiles, apart)
        if x >= tx and x <= tx + self.tw and y >= ty - self:px(14) and y <= ty + self.th then return k, t end
    end
    return nil
end

-- Click a tile in your hand: once to lift it, again to throw it.
function MW:onMouseDown(x, y)
    local k, t = self:handTileAt(x, y)
    if k then
        if self.selected == k then
            C.send("mj_discard", { tile = t })
            self.selected = nil
        else
            self.selected = k
            C.sound("KnoxGambleChipClick")
        end
        return true
    end
    return ISPanel.onMouseDown(self, x, y)
end

-- Right-click a tile in your hand: throw it at once.
function MW:onRightMouseDown(x, y)
    local k, t = self:handTileAt(x, y)
    if k then
        C.send("mj_discard", { tile = t })
        self.selected = nil
        return true
    end
    return ISPanel.onRightMouseDown(self, x, y)
end

---------------------------------------------------------------------------
-- Danger and standing up pause the table, like the other seated games
---------------------------------------------------------------------------

function MW:watch()
    local player = getPlayer()
    if not player or not self.st then return end
    local health = player:getBodyDamage():getOverallBodyHealth()
    local hurt = self.lastHealth ~= nil and health < self.lastHealth - 0.01
    self.lastHealth = health
    local danger = hurt or (C.hostileComing and C.hostileComing(player))
    local seated = not C.seatedAt or C.seatedAt(player, self.tableX, self.tableY, self.tableZ)
    if danger then self.dangerUntil = getTimestampMs() + 3000 end
    local reason = danger and "danger" or ((not seated) and "stood" or nil)
    if not reason and self.dangerUntil and getTimestampMs() < self.dangerUntil then reason = "danger" end
    if reason ~= self.pauseReason then
        C.send(reason and "mj_pause" or "mj_resume")
        self.pauseReason = reason
        self:refresh()
    end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

-- A tile; face-up tiles are remembered so hovering shows their name.
function MW:tile(id, x, y, w, h, alpha)
    local tex = C.mjTile(id)
    if tex then self:drawTextureScaled(tex, x, y, w, h, alpha or 1, 1, 1, 1)
    else
        self:drawRect(x,y,w,h,alpha or 1,0.87,0.85,0.72)
        self:drawRectBorder(x,y,w,h,alpha or 1,0.2,0.3,0.2)
        if id~="back" and w>=self.tw then
            self:drawTextCentre(tileName(id),x+w/2,y+(h-self.hS)/2,0.12,0.2,0.12,alpha or 1,self.fontS)
        end
    end
    if id ~= "back" and self.hits then table.insert(self.hits, { x = x, y = y, w = w, h = h, id = id }) end
end

-- A dark panel with a gold edge (name plates, the compass, the log).
function MW:panel(x, y, w, h, alpha, bright)
    self:drawRect(x, y, w, h, alpha or 0.5, 0.02, 0.06, 0.04)
    local g = bright and 1 or 0.7
    self:drawRectBorder(x, y, w, h, bright and 1 or 0.8, GOLD[1] * g + (bright and 0.1 or 0), GOLD[2] * g + (bright and 0.1 or 0), GOLD[3] * g)
end

local feltTex
function MW:prerender()
    ISPanel.prerender(self)
    self.hits = {}
    local now = getTimestampMs()
    if now >= self.nextCheck then
        self.nextCheck = now + 500
        self:watch()
    end
    -- header: the title and a gold rule
    self:drawRect(0, 0, self.width, self.header, 1, 0.04, 0.09, 0.06)
    self:drawRect(self:px(10), self.header - self:px(2), self.width - self:px(20), math.max(1, self:px(1)), 0.9, GOLD[1], GOLD[2], GOLD[3])
    local st = self.st
    local title = KG.T("IGUI_KnoxGamble_Mj_Title")
    if st then
        title = st.mode=="fun" and getText("IGUI_WinterHome0844_be3f455fb829") or KG.T("IGUI_KnoxGamble_Mj_TitleTable", KG.money(st.stake or 1), KG.T("IGUI_KnoxGamble_Common_ModeCash"))
    end
    self:drawText(title, self:px(14), math.floor((self.header - self.hM) / 2), GOLD[1], GOLD[2], GOLD[3], 1, self.fontM)
    -- the felt
    feltTex = texture("media/textures/KnoxGamble/Mahjong/Felt.png")
    if feltTex then
        self:drawTextureScaled(feltTex, self.feltX, self.feltY, self.feltW, self.feltH, 1, 1, 1, 1)
    else
        self:drawRect(self.feltX, self.feltY, self.feltW, self.feltH, 1, 0.05, 0.27, 0.16)
        self:drawRectBorder(self.feltX, self.feltY, self.feltW, self.feltH, 1, GOLD[1], GOLD[2], GOLD[3])
    end
    if not st then return self:drawSetup() end
    for i, s in ipairs(st.seats) do self:drawMat(i) end
    self:drawCenter()
    for i, s in ipairs(st.seats) do self:drawSeat(i, s) end
    self:drawHand()
    self:drawBar()
    if st.phase == "done" and st.result then self:drawResult() end
    C.drawAnims(self)
    if self.pauseReason then
        self:drawRect(self.feltX, self.feltY, self.feltW, self.feltH, 0.6, 0, 0, 0)
        self:drawTextCentre(KG.T(self.pauseReason == "danger" and "IGUI_KnoxGamble_Blackjack_DangerTheGameIs" or "IGUI_KnoxGamble_Blackjack_YouStoodUpSit"),
            self.width / 2, self.feltY + self.feltH / 2, 1, 0.5, 0.4, 1, self.fontL)
    elseif st.paused then
        self:drawTextCentre(KG.T("IGUI_KnoxGamble_Poker_PausedIsAwayFrom", st.paused), self.width / 2, self.feltY + self.feltH / 2 + self.hL, 1, 0.8, 0.5, 1, self.fontM)
    end
    self:drawHover()
end

-- Hovering a tile: its name in a little label above it (new players learn the tiles as they go).
function MW:drawHover()
    if not self.hits or self.pauseReason then return end
    local mx, my = self:getMouseX(), self:getMouseY()
    for k = #self.hits, 1, -1 do
        local h = self.hits[k]
        if mx >= h.x and mx <= h.x + h.w and my >= h.y and my <= h.y + h.h then
            local text = tileName(h.id)
            local tw = getTextManager():MeasureStringX(self.fontS, text) + self:px(16)
            local x = math.max(self:px(4), math.min(self.width - tw - self:px(4), h.x + h.w / 2 - tw / 2))
            local y = math.max(self.header, h.y - self.hS - self:px(12))
            self:drawRect(x, y, tw, self.hS + self:px(6), 0.95, 0.03, 0.03, 0.03)
            self:drawRectBorder(x, y, tw, self.hS + self:px(6), 1, GOLD[1], GOLD[2], GOLD[3])
            self:drawTextCentre(text, x + tw / 2, y + self:px(3), 1, 0.93, 0.75, 1, self.fontS)
            return
        end
    end
end

function MW:drawSetup()
    local cx = self.width / 2
    self:panel(cx - self:px(260), self.feltY + self:px(40), self:px(520), self:px(330), 0.55)
    self:drawTextCentre(KG.T("IGUI_KnoxGamble_Mj_SetupTitle"), cx, self.feltY + self:px(60), GOLD[1], GOLD[2], GOLD[3], 1, self.fontL)
    self:drawTextCentre(KG.T("IGUI_KnoxGamble_Mj_SetupHelp"), cx, self.feltY + self:px(60) + self.hL + self:px(8), 0.9, 0.9, 0.85, 1, self.fontS)
    self:drawText(KG.T("IGUI_KnoxGamble_Mj_StakeLabel"), cx + self:px(10), self.feltY + self:px(200) + self.btnH - self.hS, 0.9, 0.9, 0.85, 1, self.fontS)
    -- the tiles as decoration
    local ids = { "zr", "zg", "zw", "we", "ws", "ww", "wn", "o1", "b1", "c1" }
    local w = #ids * (self.tw + self:px(4))
    for k, id in ipairs(ids) do
        self:tile(id, cx - w / 2 + (k - 1) * (self.tw + self:px(4)), self.feltY + self.feltH - self.th - self:px(40), self.tw, self.th)
    end
    if self.notice then self:drawTextCentre(self.notice, cx, self.barY, 1, 1, 1, 1, self.fontM) end
    self:drawHover()
end

-- A darker mat where each player's discards lie.
function MW:drawMat(i)
    local pos = self:place(i)
    local x, y, per = self:discardGrid(pos)
    local rows = per == 10 and 3 or 4
    local pad = self:px(6)
    self:drawRect(x - pad, y - pad, per * (self.sw + self:px(2)) + 2 * pad - self:px(2), rows * (self.sh + self:px(2)) + 2 * pad - self:px(2), 0.22, 0, 0, 0)
end

-- The compass in the middle: the four seats' winds on their sides, the one whose turn it is lit,
-- and the round, the wall and the hand number inside.
function MW:drawCenter()
    local st = self.st
    -- centred in the gap between the top and bottom players' discards
    local _, topY = self:discardGrid("top")
    local _, botY = self:discardGrid("bottom")
    local cx, cy = self.feltX + self.feltW / 2, (topY + 3 * (self.sh + self:px(2)) + botY) / 2
    local bw, bh = self:px(230), self:px(108)
    local x0, y0 = cx - bw / 2, cy - bh / 2
    self:panel(x0, y0, bw, bh, 0.62)
    local iw, ih = self:px(17), self:px(23)
    local spots = { bottom = { cx - iw / 2, y0 + bh - ih - self:px(5) }, top = { cx - iw / 2, y0 + self:px(5) },
        left = { x0 + self:px(8), cy - ih / 2 }, right = { x0 + bw - iw - self:px(8), cy - ih / 2 } }
    for i, s in ipairs(st.seats) do
        local p = spots[self:place(i)]
        local active = (st.phase == "turn" and st.turn == i) or (st.phase ~= "turn" and st.lastDiscard and st.lastDiscard.seat == i and st.phase == "claim")
        if active then
            self:drawRect(p[1] - self:px(4), p[2] - self:px(4), iw + self:px(8), ih + self:px(8), 0.45, 1, 0.82, 0.25)
        end
        local tex = C.mjTile(MJ.WINDS[s.wind or 1])
        if tex then self:drawTextureScaled(tex, p[1], p[2], iw, ih, active and 1 or 0.75, 1, 1, 1) end
    end
    local top = KG.T("IGUI_KnoxGamble_Mj_RoundWind", KG.T(WIND_KEYS[st.round or 1])) .. getText("IGUI_MewrenCasino_Local_0002") .. KG.T("IGUI_KnoxGamble_Mj_HandNo", tostring(st.handNo or 0))
    self:drawTextCentre(top, cx, cy - self.hS - self:px(2), GOLD[1], GOLD[2], GOLD[3], 1, self.fontS)
    self:drawTextCentre(KG.T("IGUI_KnoxGamble_Mj_WallLeft", tostring(st.wall or 0)), cx, cy, 1, 1, 1, 1, self.fontM)
    -- the log, top right
    local lines = {}
    for k = math.max(1, #(st.log or {}) - 4), #(st.log or {}) do
        local line = logLine(st.log[k])
        if line ~= "" then table.insert(lines, line) end
    end
    if #lines > 0 then
        local lw = self:px(330)
        local lx = self.feltX + self.feltW - lw - self:px(14)
        self:drawRect(lx, self.feltY + self:px(14), lw, #lines * self.hS + self:px(10), 0.35, 0, 0, 0)
        for k, line in ipairs(lines) do
            self:drawTextRight(line, lx + lw - self:px(8), self.feltY + self:px(19) + (k - 1) * self.hS, 0.85, 0.85, 0.8, k == #lines and 1 or 0.75, self.fontS)
        end
    end
end

-- A seat: its name plate, tiles (backs, or yours drawn separately), sets, flowers and discards.
function MW:drawSeat(i, s)
    local st = self.st
    local pos = self:place(i)
    -- discards (the newest one outlined; ones still sliding in are hidden)
    local last = st.lastDiscard
    for n, d in ipairs(s.discards or {}) do
        if not C.hidden(self, "disc:" .. i .. ":" .. n) then
            local x, y = self:discardPos(pos, n)
            self:tile(d, x, y, self.sw, self.sh)
            if last and last.seat == i and n == #s.discards and st.phase == "claim" then
                for t = 0, self:px(2) do self:drawRectBorder(x - t, y - t, self.sw + 2 * t, self.sh + 2 * t, 1, 1, 0.85, 0.3) end
            end
        end
    end
    if pos == "bottom" then return self:drawPlate(i, s, self.feltX + self:px(20), self.feltY + self.feltH - self.th - self:px(46) - self.hS * 2) end
    local cx, cy = self.feltX + self.feltW / 2, self.feltY + self.feltH / 2
    local x, y
    if pos == "top" then x, y = cx - self:px(140), self.feltY + self:px(10)
    elseif pos == "left" then x, y = self.feltX + self:px(16), cy - self:px(160)
    else x, y = self.feltX + self.feltW - self:px(180), cy - self:px(160) end
    self:drawPlate(i, s, x, y)
    -- face-down tiles
    local by = y + self.hS * 2 + self:px(14)
    local per = pos == "top" and 13 or 7
    for k = 1, s.handCount or 0 do
        local bx = x + ((k - 1) % per) * (self.bw + self:px(1))
        local byy = by + math.floor((k - 1) / per) * (self.bh + self:px(2))
        self:tile("back", bx, byy, self.bw, self.bh)
    end
    -- their sets and flowers
    local sy = by + (pos == "top" and 1 or 2) * (self.bh + self:px(2)) + self:px(6)
    self:drawSets(s, x, sy, pos == "top" and 4 or 2)
end

-- A name plate: wind tile, name, dealer chip, stack; glowing gold on that player's turn.
function MW:drawPlate(i, s, x, y)
    local st = self.st
    local turn = (st.phase == "turn" and st.turn == i)
    local w, h = self:px(168), self.hS * 2 + self:px(8)
    if turn then self:drawRect(x - self:px(5), y - self:px(5), w + self:px(10), h + self:px(10), 0.25, 1, 0.82, 0.25) end
    self:panel(x - self:px(2), y - self:px(2), w, h, 0.6, turn)
    local iw, ih = self:px(20), self:px(27)
    local tex = C.mjTile(MJ.WINDS[s.wind or 1])
    if tex then self:drawTextureScaled(tex, x + self:px(2), y + (h - ih) / 2 - self:px(2), iw, ih, 1, 1, 1, 1) end
    local tx = x + iw + self:px(8)
    local colour = turn and { 1, 0.86, 0.35 } or { 0.96, 0.94, 0.86 }
    self:drawText(s.name, tx, y, colour[1], colour[2], colour[3], 1, self.fontS)
    if s.dealer then
        local label = KG.T("IGUI_KnoxGamble_Mj_DealerChip")
        local cw = getTextManager():MeasureStringX(self.fontS, label) + self:px(8)
        local chx = x + w - cw - self:px(8)
        self:drawRect(chx, y + self:px(1), cw, self.hS, 1, 0.75, 0.6, 0.25)
        self:drawTextCentre(label, chx + cw / 2, y + self:px(1), 0.1, 0.07, 0.02, 1, self.fontS)
    end
    local info = KG.money(s.stack or 0) .. (s.auto and ("  " .. KG.T("IGUI_KnoxGamble_Mj_ComputerPlays")) or "")
    self:drawText(info, tx, y + self.hS, 0.65, 0.95, 0.65, 1, self.fontS)
end
function MW:drawSets(s, x, y, perRow)
    local col, row = 0, 0
    local setW = 3 * (self.sw * 0.8) + self:px(10)
    for _, set in ipairs(s.exposed or {}) do
        local tiles = {}
        if set.kind == "chow" then for k = 0, 2 do table.insert(tiles, MJ.step(set.tile, k)) end
        else for _ = 1, (set.kind == "kong" and 4 or 3) do table.insert(tiles, set.tile) end end
        local sx = x + col * (setW + self:px(12))
        local sy = y + row * (self.sh * 0.8 + self:px(4))
        for k, t in ipairs(tiles) do
            self:tile(set.concealed and k > 1 and k < 4 and "back" or t, sx + (k - 1) * (self.sw * 0.8), sy, self.sw * 0.8, self.sh * 0.8)
        end
        col = col + 1
        if col >= perRow then col, row = 0, row + 1 end
    end
    local fy = y + (row + (col > 0 and 1 or 0)) * (self.sh * 0.8 + self:px(4))
    for k, f in ipairs(s.flowers or {}) do self:tile(f, x + (k - 1) * (self.sw * 0.65 + self:px(2)), fy, self.sw * 0.65, self.sh * 0.65) end
end

function MW:drawHand()
    local st = self.st
    if not st.you then return end
    local tiles, apart = self:myTiles()
    -- the rack your tiles stand on
    local rx, ry = self:handPos(1, #tiles, apart)
    local rw = 14 * (self.tw + self:px(2)) + self:px(30)
    self:drawRect(rx - self:px(10), ry - self:px(8), rw, self.th + self:px(14), 0.28, 0, 0, 0)
    self:drawRect(rx - self:px(10), ry + self.th - self:px(2), rw, self:px(12), 1, 0.33, 0.2, 0.1)
    self:drawRect(rx - self:px(10), ry + self.th - self:px(2), rw, math.max(1, self:px(2)), 1, 0.55, 0.38, 0.2)
    for k, t in ipairs(tiles) do
        if not C.hidden(self, "h" .. k) and not (apart and k == #tiles and C.hidden(self, "drawn")) then
            local x, y = self:handPos(k, #tiles, apart)
            if self.selected == k then y = y - self:px(14) end
            self:tile(t, x, y, self.tw, self.th)
        end
    end
    local me = st.seats[st.you]
    local hx = self:handPos(#tiles + 1, #tiles + 1, false) + self:px(30)
    self:drawSets(me, hx, self.feltY + self.feltH - self.th * 0.85 - self:px(12), 4)
end

function MW:drawBar()
    local st = self.st
    local text
    if st.claim then
        text = st.claim.timeLeft and KG.T("IGUI_KnoxGamble_Mj_ClaimPrompt", tileName(st.lastDiscard and st.lastDiscard.tile), tostring(st.claim.timeLeft))
            or KG.T("IGUI_KnoxGamble_Mj_ClaimPromptUntimed", tileName(st.lastDiscard and st.lastDiscard.tile))
    elseif st.phase == "turn" and st.turn == st.you then
        text = st.timeLeft and KG.T("IGUI_KnoxGamble_Mj_YourTurn", tostring(st.timeLeft)) or KG.T("IGUI_KnoxGamble_Mj_YourTurnUntimed")
    elseif st.phase == "turn" and st.seats[st.turn] then
        text = KG.T("IGUI_KnoxGamble_Poker_WaitingFor", st.seats[st.turn].name)
    elseif st.phase == "claim" or st.phase == "rob" then
        text = KG.T("IGUI_KnoxGamble_Mj_Claiming")
    elseif st.canRebuy then
        text = KG.T("IGUI_KnoxGamble_Mj_Busted", KG.money(st.buyIn or 0))
    else
        text = KG.T("IGUI_KnoxGamble_Mj_NextHand")
    end
    if self.notice and self.noticeUntil and getTimestampMs() < self.noticeUntil then text = self.notice end
    self:drawText(text, self:px(14), self.barY, 1, 1, 1, 1, self.fontM)
    if st.waits and #st.waits > 0 then
        local parts = {}
        for _, w in ipairs(st.waits) do table.insert(parts, KG.T("IGUI_KnoxGamble_Mj_WaitTile", tileName(w.tile), tostring(math.max(0, w.left or 0)))) end
        self:drawTextRight(KG.T("IGUI_KnoxGamble_Mj_WaitingOn", table.concat(parts, ", ")), self.width - self:px(14), self.barY, 0.6, 1, 0.6, 1, self.fontS)
    end
end

function MW:drawResult()
    local st, r = self.st, self.st.result
    local w, h = self:px(720), self:px(290)
    local x, y = (self.width - w) / 2, self.feltY + (self.feltH - h) / 2
    self:drawRect(x, y, w, h, 0.92, 0.02, 0.05, 0.03)
    self:drawRectBorder(x, y, w, h, 1, GOLD[1], GOLD[2], GOLD[3])
    local cy = y + self:px(12)
    if r.draw then
        self:drawTextCentre(KG.T("IGUI_KnoxGamble_Mj_DrawnHand"), self.width / 2, cy + self:px(100), GOLD[1], GOLD[2], GOLD[3], 1, self.fontL)
        return
    end
    local winner = st.seats[r.winner] and st.seats[r.winner].name or "?"
    local headline = r.selfDrawn and KG.T("IGUI_KnoxGamble_Mj_ResultSelf", winner, tostring(r.fan or 0))
        or KG.T("IGUI_KnoxGamble_Mj_ResultOff", winner, st.seats[r.from] and st.seats[r.from].name or "?", tostring(r.fan or 0))
    self:drawTextCentre(headline, self.width / 2, cy, GOLD[1], GOLD[2], GOLD[3], 1, self.fontL)
    cy = cy + self.hL + self:px(10)
    -- the winning hand
    local tiles = {}
    for _, t in ipairs(r.hand or {}) do table.insert(tiles, t) end
    MJ.sort(tiles)
    local tw, th = self:px(36), self:px(48)
    local total = #tiles * (tw + self:px(2)) + #(r.exposed or {}) * (3 * tw * 0.8 + self:px(14))
    local tx = self.width / 2 - total / 2
    for k, t in ipairs(tiles) do self:tile(t, tx + (k - 1) * (tw + self:px(2)), cy, tw, th) end
    self:drawSets({ exposed = r.exposed }, tx + #tiles * (tw + self:px(2)) + self:px(14), cy + self:px(4), 4)
    cy = cy + th + self:px(12)
    -- the fan, line by line
    for _, rs in ipairs(r.reasons or {}) do
        local key = FAN_KEYS[rs.key]
        if key then
            self:drawText(KG.T(key), x + self:px(40), cy, 0.92, 0.92, 0.88, 1, self.fontS)
            self:drawTextRight("+" .. tostring(rs.fan), x + w / 2 - self:px(20), cy, 1, 0.85, 0.3, 1, self.fontS)
            cy = cy + self.hS
        end
    end
    if r.limit then self:drawText(KG.T("IGUI_KnoxGamble_MjFan_Limit"), x + self:px(40), cy, 1, 0.6, 0.3, 1, self.fontS) end
    -- who paid
    local py = y + self.hL + th + self:px(34)
    for seat, amount in pairs(r.payments or {}) do
        local name = st.seats[seat] and st.seats[seat].name or "?"
        self:drawText(KG.T("IGUI_KnoxGamble_Mj_Pays", name, KG.money(amount)), x + w / 2 + self:px(20), py, 1, 0.6, 0.55, 1, self.fontS)
        py = py + self.hS
    end
    self:drawText(KG.T("IGUI_KnoxGamble_Mj_Wins", winner, KG.money(r.total or 0)), x + w / 2 + self:px(20), py + self:px(4), 0.6, 1, 0.6, 1, self.fontS)
end

---------------------------------------------------------------------------
-- Opening it: right-click a Mahjong Set lying on a table, seated next to it
---------------------------------------------------------------------------

local function setOn(square)
    return KG.gameTableSquare(square)
end

function C.openMahjong(player, square)
    if C.mjWindow then C.mjWindow:closeWindow() end
    local win = MW:new(square, C.uiScale())
    win:initialise()
    win:addToUIManager()
    C.center(win)
    C.mjWindow = win
end

local function addOption(context, player, square, anchor)
    local option = context:addOption(KG.T("IGUI_KnoxGamble_Mj_MenuPlay"), player, C.openMahjong, square, anchor)
    if C.activeWindow() or C.mjWindow then
        option.notAvailable = true
        C.addTip(option, KG.T("IGUI_KnoxGamble_Common_AlreadyPlaying"))
    elseif C.seatedAt and not C.seatedAt(player, square:getX(), square:getY(), square:getZ()) then
        option.notAvailable = true
        C.addTip(option, KG.T("IGUI_KnoxGamble_Checkers_SitInAChair"))
    else
        C.addTip(option, KG.T("IGUI_KnoxGamble_Mj_MenuTip"))
    end
end

-- Table interactions are registered once by KnoxGamble_Client.

local function onInventoryMenu(playerNum, context, items)
    local ok, actual = pcall(ISInventoryPane.getActualItems, items)
    if not ok or not actual then return end
    local player = getSpecificPlayer(playerNum)
    for _, item in ipairs(actual) do
        if item:getFullType() == SET_ITEM then
            local wi = item:getWorldItem()
            local square = wi and wi:getSquare()
            if square then
                addOption(context, player, square)
            else
                local option = context:addOption(KG.T("IGUI_KnoxGamble_Mj_MenuPlay"))
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Mj_PutItOnATable"))
            end
            return
        end
    end
end
Events.OnFillInventoryObjectContextMenu.Add(function(...)
    if C.proximityInteraction then return end
    local ok, err = pcall(onInventoryMenu, ...)
    if not ok then print("[KnoxGamble] Mahjong menu error: " .. tostring(err)) end
end)

---------------------------------------------------------------------------
-- Messages from the server
---------------------------------------------------------------------------

function C.onMahjongCommand(command, args)
    if command == "mjState" then
        if C.mjWindow then C.mjWindow:applyState(args) end
    elseif command == "mjClosed" then
        if C.mjWindow then C.mjWindow:closeWindow() end
        if args.message and getPlayer() then getPlayer():setHaloNote(KG.text(args.message)) end
    end
end

local previous = C.onRouletteCommand
function C.onRouletteCommand(command, args)
    if string.sub(command, 1, 2) == "mj" then return C.onMahjongCommand(command, args) end
    if previous then return previous(command, args) end
end

-- Mahjong in the How to play window: the rules, and the scoring hands with example tiles.
if C.HELP then
    C.HELP.mahjong = { title = "IGUI_KnoxGamble_Help_MahjongTitle", rankings = true, rankingsLabel = "IGUI_KnoxGamble_Help_MjScoring",
        tex = C.mjTile, rows = {
            { "IGUI_KnoxGamble_MjFan_Win", { "c1", "c2", "c3", "o4", "o4", "o4", "b6", "b7", "b8", "we", "we", "we", "zr", "zr" }, "IGUI_KnoxGamble_Help_MjRowWin" },
            { "IGUI_KnoxGamble_MjFan_AllChows", { "c1", "c2", "c3", "o4", "o5", "o6", "b6", "b7", "b8", "c7", "c8", "c9", "o2", "o2" }, "IGUI_KnoxGamble_Help_MjRowAllChows" },
            { "IGUI_KnoxGamble_MjFan_AllPungs", { "o1", "o1", "o1", "o4", "o4", "o4", "b6", "b6", "b6", "c9", "c9", "c9", "we", "we" }, "IGUI_KnoxGamble_Help_MjRowAllPungs" },
            { "IGUI_KnoxGamble_MjFan_MixedSuit", { "c2", "c3", "c4", "c6", "c7", "c8", "zg", "zg", "zg", "ws", "ws", "ws", "c9", "c9" }, "IGUI_KnoxGamble_Help_MjRowMixed" },
            { "IGUI_KnoxGamble_MjFan_PureSuit", { "b1", "b2", "b3", "b4", "b5", "b6", "b7", "b8", "b9", "b2", "b3", "b4", "b5", "b5" }, "IGUI_KnoxGamble_Help_MjRowPure" },
            { "IGUI_KnoxGamble_MjFan_SevenPairs", { "o1", "o1", "b3", "b3", "c5", "c5", "we", "we", "zr", "zr", "o9", "o9", "b7", "b7" }, "IGUI_KnoxGamble_Help_MjRowSeven" },
            { "IGUI_KnoxGamble_MjFan_DragonPung", { "zr", "zr", "zr" }, "IGUI_KnoxGamble_Help_MjRowDragon" },
            { "IGUI_KnoxGamble_MjFan_ThirteenOrphans", { "o1", "o9", "b1", "b9", "c1", "c9", "we", "ws", "ww", "wn", "zr", "zg", "zw", "zw" }, "IGUI_KnoxGamble_Help_MjRowOrphans" },
        },
        sections = {
            { "IGUI_KnoxGamble_Help_GoalTitle", "IGUI_KnoxGamble_Help_MjGoal" },
            { "IGUI_KnoxGamble_Help_MjTilesTitle", "IGUI_KnoxGamble_Help_MjTiles" },
            { "IGUI_KnoxGamble_Help_YourTurnTitle", "IGUI_KnoxGamble_Help_MjTurn" },
            { "IGUI_KnoxGamble_Help_MjClaimsTitle", "IGUI_KnoxGamble_Help_MjClaims" },
            { "IGUI_KnoxGamble_Help_PaysTitle", "IGUI_KnoxGamble_Help_MjPays" },
            { "IGUI_KnoxGamble_Help_TipTitle", "IGUI_KnoxGamble_Help_MjTip" },
        } }
end
