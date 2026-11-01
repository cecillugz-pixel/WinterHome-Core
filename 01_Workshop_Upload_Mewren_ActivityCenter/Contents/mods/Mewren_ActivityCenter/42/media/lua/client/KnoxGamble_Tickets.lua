-- Knox Gamble: scratch tickets (client side). Right-click a ticket in your inventory to scratch
-- it: the server decides it the first time, this window lets you scratch the coating off with
-- the mouse. Winning tickets are cashed in at a gas station register (right-click the register);
-- big wins become a claim collected there a day or two later.

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tickets"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Slots"

local KG = KnoxGamble
local C = KG.Client
local TK = KG.Tickets

KG.TicketWindow = ISPanel:derive("KnoxGambleTicket")
local TW = KG.TicketWindow

local ART_W, ART_H = 600, 900                -- the ticket art (make_ticket_art.py)
local GRID = { 60, 330, 540, 720 }           -- the 3x3 play area on the art
local TICKET_W, TICKET_H = 300, 450          -- shown size at scale 1
local BASE_W = 360
local CELL = 6                               -- coating cell size (scale 1)
local BRUSH = 10                             -- scratch radius (scale 1)
local REVEAL_AT = 0.6                        -- a box shows itself once this much is scratched
local TEXT_COLOUR = { lucky = { 1, 0.95, 0.8 }, sevens = { 1, 0.93, 0.78 }, gold = { 1, 0.9, 0.6 }, jackpot = { 1, 0.95, 0.82 } }

local textures = {}
local function tex(name)
    if textures[name] == nil then textures[name] = getTexture("media/textures/KnoxGamble/Tickets/" .. name .. ".png") or false end
    return textures[name] or nil
end

function TW:new(scale)
    local o = ISPanel:new(0, 0, math.floor(BASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o.scale = scale
    o.moveWithMouse = true
    o.fontS, o.fontM, o.fontL = C.fontsFor(scale)
    local tm = getTextManager()
    o.hS, o.hM, o.hL = tm:getFontHeight(o.fontS), tm:getFontHeight(o.fontM), tm:getFontHeight(o.fontL)
    o.backgroundColor = { r = 0.05, g = 0.08, b = 0.06, a = 0.97 }
    o.borderColor = { r = C.GOLD[1], g = C.GOLD[2], b = C.GOLD[3], a = 1 }
    o.header = math.max(o.hM, o.hS + o:px(10)) + o:px(14)
    o.ticketW, o.ticketH = o:px(TICKET_W), o:px(TICKET_H)
    o.ticketX = math.floor((o.width - o.ticketW) / 2)
    o.ticketY = o.header + o:px(10)
    o.messageY = o.ticketY + o.ticketH + o:px(10)
    o.btnH = o.hS + o:px(10)
    o.btnY = o.messageY + o.hM + o.hS * 2 + o:px(12)          -- the result, then two small lines
    o:setHeight(o.btnY + o.btnH + o:px(12))
    o.cleared, o.counts, o.revealed = {}, {}, {}
    return o
end

function TW:px(n) return math.floor(n * self.scale + 0.5) end

function TW:createChildren()
    ISPanel.createChildren(self)
    local function btn(text, fn, x, w, colour)
        local b = ISButton:new(x, self.btnY, w, self.btnH, text, self, fn)
        b:initialise()
        b.font = self.fontS
        C.styleButton(b, colour or C.GOLD)
        self:addChild(b)
        return b
    end
    local w = math.floor((self.width - self:px(36)) / 2)
    self.revealBtn = btn(KG.T("IGUI_KnoxGamble_Ticket_RevealAll"), TW.onRevealAll, self:px(12), w)
    self.closeBtn = btn(KG.T("IGUI_KnoxGamble_Ticket_Close"), TW.onClose, self.width - self:px(12) - w, w, { 0.9, 0.35, 0.3 })
end

-- The 9 boxes on screen: { x, y, w, h, cols, rows }.
function TW:boxes()
    if self.boxCache then return self.boxCache end
    local k = self.ticketW / ART_W
    local gx0, gy0 = self.ticketX + GRID[1] * k, self.ticketY + GRID[2] * k
    local cw, ch = (GRID[3] - GRID[1]) * k / 3, (GRID[4] - GRID[2]) * k / 3
    local inset, cell = 6 * k, self:px(CELL)
    local out = {}
    for i = 0, 8 do
        local x = math.floor(gx0 + cw * (i % 3) + inset)
        local y = math.floor(gy0 + ch * math.floor(i / 3) + inset)
        local w, h = math.floor(cw - 2 * inset), math.floor(ch - 2 * inset)
        out[i + 1] = { x = x, y = y, w = w, h = h, cols = math.ceil(w / cell), rows = math.ceil(h / cell) }
    end
    self.boxCache = out
    return out
end

function TW:applyState(st)
    local fresh = not self.st or self.st.itemId ~= st.itemId and not st.done
    self.st = st
    self.itemId = st.itemId
    self.waiting = false
    if st.done and not self.finished then
        -- a ticket already scratched: shown as it is
        for i = 1, 9 do self.revealed[i] = true end
        self.finished = true
        self.silent = true
    end
    if fresh and not st.done then self.cleared, self.counts, self.revealed = {}, {}, {} end
    self:refresh()
end

function TW:refresh()
    if not self.revealBtn then return end
    self.revealBtn:setEnable(self.st ~= nil and not self.finished)
end

-- Scratching ------------------------------------------------------------------------------

function TW:allRevealed()
    for i = 1, 9 do if not self.revealed[i] then return false end end
    return true
end

function TW:scratchAt(mx, my)
    if not self.st or self.finished then return end
    local r, cell = self:px(BRUSH), self:px(CELL)
    local any = false
    for i, b in ipairs(self:boxes()) do
        if not self.revealed[i] and mx + r >= b.x and mx - r <= b.x + b.w and my + r >= b.y and my - r <= b.y + b.h then
            self.cleared[i] = self.cleared[i] or {}
            local c0, c1 = math.max(0, math.floor((mx - r - b.x) / cell)), math.min(b.cols - 1, math.floor((mx + r - b.x) / cell))
            local r0, r1 = math.max(0, math.floor((my - r - b.y) / cell)), math.min(b.rows - 1, math.floor((my + r - b.y) / cell))
            for row = r0, r1 do
                for col = c0, c1 do
                    local cx, cy = b.x + (col + 0.5) * cell, b.y + (row + 0.5) * cell
                    local idx = row * b.cols + col
                    if (cx - mx) ^ 2 + (cy - my) ^ 2 <= r * r and not self.cleared[i][idx] then
                        self.cleared[i][idx] = true
                        self.counts[i] = (self.counts[i] or 0) + 1
                        any = true
                    end
                end
            end
            if (self.counts[i] or 0) >= b.cols * b.rows * REVEAL_AT then self.revealed[i] = true end
        end
    end
    if any then
        local now = getTimestampMs()
        if not self.lastScratch or now - self.lastScratch > 160 then
            self.lastScratch = now
            C.sound("KnoxGambleTicketScratch")
        end
    end
    if self:allRevealed() then self:finish() end
end

-- From the last point to this one, so a quick swipe leaves no gaps.
function TW:scratchTo(mx, my)
    local lx, ly = self.lastX or mx, self.lastY or my
    local dist = math.sqrt((mx - lx) ^ 2 + (my - ly) ^ 2)
    local steps = math.max(1, math.ceil(dist / math.max(1, self:px(BRUSH) / 2)))
    for s = 1, steps do self:scratchAt(lx + (mx - lx) * s / steps, ly + (my - ly) * s / steps) end
    self.lastX, self.lastY = mx, my
end

function TW:inTicket(x, y)
    return x >= self.ticketX and x <= self.ticketX + self.ticketW and y >= self.ticketY and y <= self.ticketY + self.ticketH
end

function TW:onMouseDown(x, y)
    if self.st and not self.finished and self:inTicket(x, y) then
        self.scratching = true
        self.lastX, self.lastY = x, y
        self:scratchAt(x, y)
        return true
    end
    return ISPanel.onMouseDown(self, x, y)
end

function TW:onMouseMove(dx, dy)
    if self.scratching then
        self:scratchTo(self:getMouseX(), self:getMouseY())
        return true
    end
    return ISPanel.onMouseMove(self, dx, dy)
end

function TW:onMouseMoveOutside(dx, dy)
    if self.scratching then
        self:scratchTo(self:getMouseX(), self:getMouseY())
        return true
    end
    return ISPanel.onMouseMoveOutside(self, dx, dy)
end

function TW:onMouseUp(x, y)
    self.scratching = false
    return ISPanel.onMouseUp(self, x, y)
end

function TW:onMouseUpOutside(x, y)
    self.scratching = false
    return ISPanel.onMouseUpOutside(self, x, y)
end

function TW:onRevealAll()
    if not self.st or self.finished then return end
    for i = 1, 9 do self.revealed[i] = true end
    C.sound("KnoxGambleTicketScratch")
    self:finish()
end

-- Every box showing: the result.
function TW:finish()
    if self.finished then return end
    self.finished = true
    local st = self.st
    if not st.done then C.send("sc_done", { itemId = self.itemId }) end
    if not self.silent then
        if st.prize > 0 then
            local big = st.prize >= 100
            C.sound(big and "KnoxGambleTicketBigWin" or "KnoxGambleTicketWin")
            if C.moodFromResult then pcall(C.moodFromResult, self, st.prize, big) end
        end
    end
    self:refresh()
end

function TW:onClose()
    self:setVisible(false)
    self:removeFromUIManager()
    if C.tkWindow == self then C.tkWindow = nil end
end

-- Drawing ---------------------------------------------------------------------------------

-- The amount showing three times on a finished ticket (to light up), or nil.
local function winningAmount(grid)
    local counts = {}
    for _, a in ipairs(grid or {}) do counts[a] = (counts[a] or 0) + 1 end
    for a, c in pairs(counts) do if c >= 3 then return a end end
    return nil
end

function TW:shadowText(text, x, y, colour, font, centred)
    local o = math.max(1, self:px(1))
    if centred then
        self:drawTextCentre(text, x + o, y + o, 0, 0, 0, 0.85, font)
        self:drawTextCentre(text, x, y, colour[1], colour[2], colour[3], 1, font)
    else
        self:drawText(text, x + o, y + o, 0, 0, 0, 0.85, font)
        self:drawText(text, x, y, colour[1], colour[2], colour[3], 1, font)
    end
end

function TW:prerender()
    ISPanel.prerender(self)
    local st = self.st
    self:drawRect(0, 0, self.width, self.header, 0.6, 0.03, 0.15, 0.09)
    local title = st and KG.T(TK.INFO[st.type] and TK.INFO[st.type].name or "IGUI_KnoxGamble_Ticket_Title") or KG.T("IGUI_KnoxGamble_Ticket_Title")
    self:drawText(KG.T("IGUI_KnoxGamble_Ticket_Header", title), self:px(12), math.floor((self.header - self.hM) / 2), C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontM)
    if not st then
        self:drawTextCentre(KG.T("IGUI_KnoxGamble_Ticket_Opening"), self.width / 2, self.ticketY + self.ticketH / 2, 1, 1, 1, 1, self.fontM)
        return
    end
    local art = tex(st.type)
    if art then
        self:drawTextureScaled(art, self.ticketX, self.ticketY, self.ticketW, self.ticketH, 1, 1, 1, 1)
    else
        self:drawRect(self.ticketX, self.ticketY, self.ticketW, self.ticketH, 1, 0.1, 0.3, 0.18)
    end
    local k = self.ticketW / ART_W
    local colour = TEXT_COLOUR[st.type] or { 1, 1, 1 }
    self:shadowText(KG.T("IGUI_KnoxGamble_Ticket_HowToWin"), self.width / 2, self.ticketY + 296 * k - self.hS / 2, colour, self.fontS, true)
    self:shadowText(KG.T("IGUI_KnoxGamble_Ticket_TopPrize", KG.money(st.top or 0)), self.width / 2, self.ticketY + 795 * k - self.hM / 2,
        { 0.97, 0.87, 0.55 }, self.fontM, true)
    -- the boxes: symbol and amount, then whatever coating is left
    local emblem = tex(st.type .. "_emblem")
    local win = self.finished and winningAmount(st.grid) or nil
    local cell = self:px(CELL)
    for i, b in ipairs(self:boxes()) do
        local amount = st.grid[i] or 0
        if win and amount == win then
            self:drawRect(b.x, b.y, b.w, b.h, 0.35, 1, 0.85, 0.3)
            for t = 0, self:px(2) do self:drawRectBorder(b.x - t, b.y - t, b.w + 2 * t, b.h + 2 * t, 1, 1, 0.85, 0.3) end
        end
        local size = math.floor(math.min(b.w, b.h) * 0.55)
        if emblem then self:drawTextureScaled(emblem, b.x + (b.w - size) / 2, b.y + self:px(3), size, size, 1, 1, 1, 1) end
        self:shadowText(KG.money(amount), b.x + b.w / 2, b.y + b.h - self.hS - self:px(3), colour, self.fontS, true)
        if not self.revealed[i] then
            local cleared = self.cleared[i] or {}
            for row = 0, b.rows - 1 do
                local y0 = b.y + row * cell
                local hgt = math.min(cell, b.y + b.h - y0)
                for col = 0, b.cols - 1 do
                    if not cleared[row * b.cols + col] then
                        local x0 = b.x + col * cell
                        local shade = 0.66 + ((row * 7 + col * 13 + i * 5) % 11) / 60
                        self:drawRect(x0, y0, math.min(cell, b.x + b.w - x0), hgt, 1, shade, shade, shade + 0.03)
                    end
                end
            end
        end
    end
    -- the message under the ticket
    local text
    if not self.finished then
        text = KG.T("IGUI_KnoxGamble_Ticket_Scratch")
    elseif st.prize > 0 then
        text = KG.T("IGUI_KnoxGamble_Ticket_YouWon", KG.money(st.prize))
    else
        text = KG.T("IGUI_KnoxGamble_Ticket_NoWin")
    end
    self:drawTextCentre(text, self.width / 2, self.messageY, 1, 1, 1, 1, self.fontM)
    if self.finished and st.prize > 0 then
        self:drawTextCentre(KG.T("IGUI_KnoxGamble_Ticket_CashHow"), self.width / 2,
            self.messageY + self.hM, 0.75, 0.9, 0.75, 1, self.fontS)
    elseif self.finished and st.code and (C.losersNeeded or TK.losersNeeded)(getPlayer()) > 0 then
        -- a loser: its second chance code, and what to do with it
        self:drawTextCentre(KG.T("IGUI_KnoxGamble_Ticket_SecondChanceCode", st.code), self.width / 2,
            self.messageY + self.hM, 0.97, 0.87, 0.55, 1, self.fontS)
        self:drawTextCentre(KG.T("IGUI_KnoxGamble_Ticket_TradeTip", tostring((C.losersNeeded or TK.losersNeeded)(getPlayer()))), self.width / 2,
            self.messageY + self.hM + self.hS, 0.75, 0.9, 0.75, 1, self.fontS)
    end
end

---------------------------------------------------------------------------
-- Opening tickets, and the register
---------------------------------------------------------------------------

function C.openTicket(player, item)
    if C.tkWindow then C.tkWindow:onClose() end
    local win = TW:new(C.uiScale())
    win:initialise()
    win:addToUIManager()
    C.center(win)
    C.tkWindow = win
    C.send("sc_open", { itemId = item:getID() })
end

-- Every item on the player (bags included).
local function eachItem(player, fn)
    local function search(container)
        local items = container:getItems()
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            fn(item)
            if instanceof(item, "InventoryContainer") then search(item:getInventory()) end
        end
    end
    search(player:getInventory())
end

-- What the player could cash in, collect or trade: winning tickets, receipts, losing tickets.
function C.ticketsCarried(player)
    local winners, receipts, losers = 0, 0, 0
    eachItem(player, function(item)
        local kind = TK.kindOf(item:getFullType())
        if kind then
            if kind.vanilla == "winner" then
                winners = winners + 1
            elseif kind.scratched and (tonumber(item:getModData().kgPrize) or 0) > 0 then
                winners = winners + 1
            elseif kind.scratched and item:getModData().kgTicket then
                losers = losers + 1
            elseif kind.receipt then
                receipts = receipts + 1
            end
        end
    end)
    return winners, receipts, losers
end

local function onYou(player, item)
    local ok, inside = pcall(function() return player:getInventory():containsRecursive(item) end)
    return not ok or inside == true
end

local function ticketName(md, kind)
    local t = md.kgType or kind.type
    return t and KG.T(TK.INFO[t].name) or KG.T("IGUI_KnoxGamble_Ticket_Title")
end

local function onInventoryMenu(playerNum, context, items)
    local ok, actual = pcall(ISInventoryPane.getActualItems, items)
    if not ok or not actual then return end
    local player = getSpecificPlayer(playerNum)
    for _, item in ipairs(actual) do
        local kind = TK.kindOf(item:getFullType())
        if kind then
            local md = item:getModData()
            local option
            if kind.vanilla == "winner" then
                option = context:addOption(KG.T("IGUI_KnoxGamble_Ticket_OldWinner"))
                option.notAvailable = true
                C.addTip(option, KG.T("IGUI_KnoxGamble_Ticket_OldWinnerTip", KG.money(TK.VANILLA_WINNER_MAX)))
            elseif kind.scratched or (kind.vanilla and md.kgTicket and md.scratched) then
                local prize = tonumber(md.kgPrize) or 0
                local label = prize > 0 and KG.T("IGUI_KnoxGamble_Ticket_LookWinner", ticketName(md, kind), KG.money(prize))
                    or KG.T("IGUI_KnoxGamble_Ticket_LookLoser", ticketName(md, kind))
                option = context:addOption(label, player, C.openTicket, item)
                local need = (C.losersNeeded or TK.losersNeeded)(player)
                C.addTip(option, prize > 0 and KG.T("IGUI_KnoxGamble_Ticket_CashHow")
                    or (need > 0 and KG.T("IGUI_KnoxGamble_Ticket_TradeTip", tostring(need)) or KG.T("IGUI_KnoxGamble_Ticket_NoWinTip")))
            elseif not md.scratched then
                local label = (kind.type or md.kgType) and KG.T("IGUI_KnoxGamble_Ticket_ScratchNamed", ticketName(md, kind))
                    or KG.T("IGUI_KnoxGamble_Ticket_ScratchOption")
                option = context:addOption(label, player, C.openTicket, item)
                if not onYou(player, item) then
                    option.notAvailable = true
                    C.addTip(option, KG.T("IGUI_KnoxGamble_Ticket_PickUpFirst"))
                else
                    C.addTip(option, KG.T("IGUI_KnoxGamble_Ticket_ScratchTip"))
                end
            end
            return
        end
    end
end
Events.OnFillInventoryObjectContextMenu.Add(function(...)
    local ok, err = pcall(onInventoryMenu, ...)
    if not ok then print("[KnoxGamble] Ticket menu error: " .. tostring(err)) end
end)






---------------------------------------------------------------------------
-- Messages from the server
---------------------------------------------------------------------------

local function halo(lines)
    local player = getPlayer()
    if not player or not lines or #lines == 0 then return end
    local texts = {}
    for i, l in ipairs(lines) do texts[i] = KG.text(l) end
    player:setHaloNote(table.concat(texts, " "))
end

function C.onTicketCommand(command, args)
    if command == "scState" then
        if C.tkWindow then C.tkWindow:applyState(args) end
    elseif command == "scClosed" then
        if C.tkWindow then C.tkWindow:onClose() end
        if args.message then halo({ args.message }) end
    elseif command == "scNotice" then
        halo(args.lines)
    elseif command == "scPaid" then
        C.sound("KnoxGambleTicketRegister")
        halo(args.lines)
    end
end

-- Ticket messages come through the same route as roulette's (KnoxGamble_Tables).
local previous = C.onRouletteCommand
function C.onRouletteCommand(command, args)
    if string.sub(command, 1, 2) == "sc" then return C.onTicketCommand(command, args) end
    if previous then return previous(command, args) end
end


