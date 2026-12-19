-- Knox Gamble: table games you play seated at a real table (blackjack for now).
-- Right-click a deck of cards on a table while sitting in a chair next to it.
-- The game pauses on danger (something hostile coming for you, or you get
-- hurt) and when you stand up; playing passes the time (less boredom).

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tables"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"

local KG = KnoxGamble
KG.Client = KG.Client or {}
local C = KG.Client

local BASE_W, BASE_H = 700, 440          -- window size at scale 1
-- The half-moon table (see make_table.py): felt size, card rows and the bet circle, at scale 1.
local HOUSE_W, HOUSE_H, DEALER_CARDS_Y, PLAYER_CARDS_Y, CARDS_X = 680, 440, 56, 244, 40
local PLAYER_CARDS_X = 200                -- your hand sits mid-table, other human seats either side
local BJ_TABLE = "media/textures/KnoxGamble/KnoxGamble_BlackjackTable.png"
local BJ_TABLE_65 = "media/textures/KnoxGamble/KnoxGamble_BlackjackTable65.png"   -- when the server pays 6:5
local BJ_CIRCLE = { 470, 330 }            -- keep in step with BJ_CIRCLES in KnoxGamble-tools/make_table.py
-- Other human seats: small cards above their own circle
local BJ_SEATS = { left = { x = 30, w = 130, circle = { 95, 318 } }, right = { x = 540, w = 125, circle = { 600, 318 } } }
local SEAT_CARD_W, SEAT_CARD_H, SEAT_CARDS_Y = 48, 67, 210
local BASE_CARD_W, BASE_CARD_H = 80, 112

-- Bigger screens get a bigger table: 1080p x1.25, 1440p x1.67, 4K x2.5
-- (times KG.uiScale, which players can change).
local function uiScale()
    local core=getCore()
    local h,w=core:getScreenHeight(),core:getScreenWidth()
    local preferred=math.max(0.65,math.min(4,h/1080*1.25))*(KG.uiScale or 1)
    -- Largest table is 1200 wide and some windows reach 824 high.
    -- Never force a 1x minimum on 720p; keep margins for close buttons/taskbar.
    return math.max(0.58,math.min(preferred,w/1300,h/910))
end

-- The biggest font: Massive is Latin-only in every language (Chinese, Japanese, Korean and Thai
-- titles come out as "?????"), so those languages use Large.
local NO_MASSIVE = { CN = true, CH = true, JP = true, KO = true, TH = true }
local function bigFont()
    local ok, lang = pcall(function() return Translator.getLanguage():name() end)
    if ok and NO_MASSIVE[tostring(lang)] then return UIFont.Large end
    return UIFont.Massive
end

-- Fonts that keep up with the scale: small, medium, big.
local function fontsFor(scale)
    if scale >= 2 then return UIFont.Large, UIFont.Large, bigFont() end
    if scale >= 1.5 then return UIFont.Medium, UIFont.Large, bigFont() end
    return UIFont.Small, UIFont.Medium, UIFont.Large
end
local GOLD = { 0.85, 0.7, 0.32 }
local FELT = { 0.07, 0.29, 0.17 }
local textures = {}

local function cardTexture(name)
    if not textures[name] then
        textures[name] = getTexture("media/textures/KnoxGamble/Cards/KnoxGamble_Card_" .. name .. ".png")
    end
    return textures[name]
end

-- Cash games off on this server: the switch says so instead (the server refuses anyway).
-- Already playing for cash, you can always switch back to fun.
function C.cashBlocked(win, mode)
    
    return false
end

local function send(command, args)
    KG.applySandbox()
    local player = getPlayer()
    if not player then return end
    args = args or {}
    if C.roomArgs then C.roomArgs(command,args) end
    if isClient() then
        MewrenCasinoClient=MewrenCasinoClient or {state={},gameSeq=0}
        local u=MewrenCasinoClient
        if command~="hello" then
            if not u.gameEpoch then
                u.pendingGames=u.pendingGames or {}
                if #u.pendingGames<16 then u.pendingGames[#u.pendingGames+1]={command=command,args=args} end
                if not u.helloPending then u.helloPending=true;u.helloAt=getTimestampMs();sendClientCommand(player,KG.MODULE,"hello",{}) end
                return
            end
            u.gameSeq=(u.gameSeq or 0)+1;args.mcEpoch=u.gameEpoch;args.mcSeq=u.gameSeq
            u.gameOutbox=u.gameOutbox or {};u.gameOutbox[u.gameSeq]={command=command,args=args,time=getTimestampMs()}
        end
        sendClientCommand(player, KG.MODULE, command, args)
    elseif KG.Server then
        KG.Server.handle(player, command, args)
    end
end

---------------------------------------------------------------------------
-- Tables, decks and seats
---------------------------------------------------------------------------

local function hasProp(object, name)
    local ok, result = pcall(function() return object:getProperties():has(name) end)
    return ok and result
end

local function isTableSquare(square)
    if not square then return false end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        if hasProp(object, "IsTable") or hasProp(object, "IsTableTop") or hasProp(object, "Surface") then return true end
    end
    return false
end

-- The chair the player is sitting or resting in, if any. Chairs without
-- sitting animations don't set the "sitting on furniture" flag, so a Rest
-- action in progress or a recorded seat counts too.
local function currentAction(player)
    local ok, action = pcall(function()
        local queue = ISTimedActionQueue.getTimedActionQueue(player)
        return queue and queue.queue and queue.queue[1]
    end)
    return ok and action or nil
end

local function flag(player, method)
    local ok, value = pcall(function() return player[method](player) end)
    return ok and value or false
end

local function seatOf(player)
    local chair = player:getSitOnFurnitureObject()
    if chair then
        local ok,bed=pcall(function()
            local props=chair:getProperties()
            return props and (props:has("BedType") or props:has("IsBed"))
        end)
        if not (ok and bed) then return chair end
    end
    return nil
end

-- Where the player is seated: their chair's square, or (if the game knows
-- they're sitting or resting but not on what) their own square.
local function seatSquare(player)
    local chair = seatOf(player)
    if chair and chair.getSquare then return chair:getSquare() end
    if flag(player, "isSittingOnFurniture") then return player:getCurrentSquare() end
    return nil
end

-- One line describing what the game reports about sitting (debug mode).
function C.seatReport(player, x, y, z)
    local chair = seatOf(player)
    local square = seatSquare(player)
    local action = currentAction(player)
    return string.format("sittingOnFurniture=%s resting=%s sitOnGround=%s seatObject=%s action=%s seat=%s you=%d,%d,%d deck=%d,%d,%d",
        tostring(flag(player, "isSittingOnFurniture")), tostring(flag(player, "isResting")), tostring(flag(player, "isSitOnGround")),
        chair and tostring(chair:getObjectName() or "object") or "none", action and tostring(action.Type) or "none",
        square and string.format("%d,%d,%d", square:getX(), square:getY(), square:getZ()) or "none",
        math.floor(player:getX()), math.floor(player:getY()), math.floor(player:getZ()), x, y, z)
end

-- A poker table's footprint by its anchor, remembered once seen (so a game keeps its seats
-- if the table is picked up mid-game).
C.footprints = C.footprints or {}
function C.footprint(x, y, z)
    local key = x .. "," .. y .. "," .. z
    local t = KG.pokerTableAt(getCell():getGridSquare(x, y, z))
    if t and t.x == x and t.y == y then C.footprints[key] = t end
    return C.footprints[key]
end

-- True if the player is sitting in a chair next to the table at x, y, z (a poker table: next to
-- any part of it).
function C.seatedAt(player, x, y, z)
    if not player then return false end
    local square = seatSquare(player)
    if not square or square:getZ() ~= z then return false end
    local t = C.footprint(x, y, z)
    if t then
        local dx, dy = KG.pokerTableDistance(t, square:getX() + 0.5, square:getY() + 0.5)
        return dx <= 1 and dy <= 1
    end
    return math.abs(square:getX() - x) <= KG.seatReach and math.abs(square:getY() - y) <= KG.seatReach
end

---------------------------------------------------------------------------
-- Right-click menus
---------------------------------------------------------------------------

local function addTip(option, text)
    if option.mcQuick then option.tip=text;return end
    local tip = ISWorldObjectContextMenu.addToolTip()
    tip:setVisible(false)
    tip.description = text
    option.toolTip = tip
end

local function openBlackjack(player, square)
    C.pendingSquare = square   -- the window needs the table's square
    send("bj_open", { x = square:getX(), y = square:getY(), z = square:getZ() })
end

-- The deck lying on this square (a world item), if any.
local function deckWorldItem(square)
    if not square then return nil end
    local objects = square:getWorldObjects()
    for i = 0, objects:size() - 1 do
        local worldItem = objects:get(i)
        local item = worldItem:getItem()
        if item and item:getFullType() == KG.deckItem then return worldItem end
    end
    return nil
end

-- On a table (or counter): the square has a table/surface, or the deck is
-- lying above the floor.
local function onTable(square, worldItem)
    if isTableSquare(square) then return true end
    local ok, height = pcall(function() return worldItem:getWorldPosZ() - square:getZ() end)
    return ok and height and height > 0.05
end

local function debugLog(text)
    if isDebugEnabled() then print("[KnoxGamble] " .. text) end
end

-- The game window that's open, if any (one game at a time).
function C.activeWindow() return C.window or C.tcWindow or C.pkWindow or C.setupWindow or C.rlWindow or C.slWindow or C.dtWindow or C.bgWindow or C.crWindow or C.mjWindow or C.pwWindow end

-- Adds Knox Gamble > (games) for the deck on `square`.
-- `anchor`: the object that was right-clicked. It rides along with each option (the game ignores
-- it) so first-person mods like Viewpoint, which only keep options carrying the object you're
-- looking at, offer the games too.
local function addGameMenu(context, player, square, anchor)
    local menu=context
    if not context.mcQuick then
        local parent=context:addOption(KG.T("IGUI_KnoxGamble_Blackjack_KnoxGamble"))
        menu=ISContextMenu:getNew(context);context:addSubMenu(parent,menu)
    end
    local seated = C.seatedAt(player, square:getX(), square:getY(), square:getZ())
    local seatTip = KG.T("IGUI_KnoxGamble_Checkers_SitInAChair")
    if not seated and isDebugEnabled() then
        local report = C.seatReport(player, square:getX(), square:getY(), square:getZ())
        debugLog("Seat check: " .. report)
        seatTip = seatTip .. " <LINE> <LINE> Debug: " .. report
    end
    local function add(label, fn, tip)
        local option = menu:addOption(label, player, fn, square, anchor)
        if not seated then
            option.notAvailable = true
            addTip(option, seatTip)
        elseif C.activeWindow() then
            option.notAvailable = true
            addTip(option, KG.T("IGUI_KnoxGamble_Common_AlreadyPlaying"))
        else
            addTip(option, tip)
        end
    end
    add(KG.T("IGUI_KnoxGamble_Blackjack_BlackjackVsTheHouse"), openBlackjack, KG.T("IGUI_KnoxGamble_Blackjack_PlayBlackjackAgainstThe"))
    if C.openThreeCard then
        add(KG.T("IGUI_KnoxGamble_Blackjack_ThreeCardPokerVs"), C.openThreeCard,
            KG.T("IGUI_KnoxGamble_Blackjack_AnteSeeYourThree"))
    end
    for _,g in ipairs({
        {C.openMahjong,"IGUI_KnoxGamble_Mj_MenuPlay"},
        {C.openChess,"IGUI_KnoxGamble_Chess_MenuPlayChess"},
        {C.openCheckers,"IGUI_KnoxGamble_Checkers_KnoxGamblePlayCheckers"},
    }) do if g[1] then add(KG.T(g[2]),g[1],seatTip) end end
    if C.openPokerSetup then
        local key = square:getX() .. "," .. square:getY() .. "," .. square:getZ()
        local existing = C.pokerTables and C.pokerTables[key]
        if existing then
            add(KG.T("IGUI_KnoxGamble_Poker_JoinTheTableCash", KG.money(existing.small), KG.money(existing.big), KG.money(existing.buyIn))
                    or KG.T("IGUI_KnoxGamble_Poker_JoinTheTableFun", KG.money(existing.small), KG.money(existing.big)), C.joinPoker,
                KG.T("IGUI_KnoxGamble_Blackjack_JoinTheGameAt"))
        else
            add(KG.T("IGUI_KnoxGamble_Blackjack_TexasHoldEmOpen"), C.openPokerSetup,
                KG.T("IGUI_KnoxGamble_Blackjack_NoLimitTexasHold"))
        end
    end
end

-- Right-clicking the table (or the deck on it) in the world.
local function onWorldMenu(playerNum, context, worldobjects, test)
    if test then return end
    local player = getSpecificPlayer(playerNum)
    local seen = {}
    local pokerTable = nil
    local function consider(square)
        if not square or seen[square] then return nil end
        seen[square] = true
        -- a Knox Gamble poker table first: any tile means the whole table (its anchor square)
        if KG.pokerTileOn(square) then
            local t = KG.pokerTableAt(square)
            if not t then return nil end
            pokerTable = t
            return getCell():getGridSquare(t.x, t.y, t.z)
        end
        local playable=KG.gameTableSquare(square)
        if playable then return playable end
        return nil
    end
    local found, anchor = nil, nil
    for _, object in ipairs(worldobjects) do
        local ok, square = pcall(function() return object:getSquare() end)
        local before = found
        found = found or (ok and consider(square))
        -- the clicked spot's neighbours too (decks sit on a table you may click beside)
        if not found and ok and square then
            for dx = -1, 1 do
                for dy = -1, 1 do
                    found = found or consider(getCell():getGridSquare(square:getX() + dx, square:getY() + dy, square:getZ()))
                end
            end
        end
        if found and not before then anchor = object end
    end
    if found then addGameMenu(context,player,found,anchor) end
end
-- Reuse this exact detector, seat/power/distance checks and opener for the HUD.
C.interactionBuilders=C.interactionBuilders or {};C.interactionBuilders[#C.interactionBuilders+1]=onWorldMenu
Events.OnFillWorldObjectContextMenu.Add(function(...)
    if C.proximityInteraction then return end
    local ok, err = pcall(onWorldMenu, ...)
    if not ok then print("[KnoxGamble] Menu error: " .. tostring(err)) end
end)

-- Right-clicking the deck in an inventory list: from the nearby (loot)
-- list while it lies on a table it's playable; in your bags it explains how.
local function onInventoryMenu(playerNum, context, items)
    local ok, actual = pcall(ISInventoryPane.getActualItems, items)
    if not ok or not actual then return end
    local player = getSpecificPlayer(playerNum)
    for _, item in ipairs(actual) do
        if KG.cash[item:getFullType()] and KG.cash[item:getFullType()] >= 1000 then
            local option = context:addOption(KG.T("IGUI_KnoxGamble_Blackjack_CasinoPlaque", KG.money(KG.cash[item:getFullType()])))
            option.notAvailable = true
            addTip(option, KG.T("IGUI_KnoxGamble_Blackjack_BetItOrCash"))
            return
        end
        if item:getFullType() == KG.deckItem then
            local worldItem = item:getWorldItem()
            local square = worldItem and worldItem:getSquare()
            if square then
                debugLog(string.format("Nearby list: deck at %d,%d,%d, on a table: %s", square:getX(), square:getY(), square:getZ(),
                    tostring(onTable(square, worldItem))))
            end
            local pokerTable = square and KG.pokerTableAt(square)
            if pokerTable then
                addGameMenu(context, player, getCell():getGridSquare(pokerTable.x, pokerTable.y, pokerTable.z))
            elseif square and onTable(square, worldItem) then
                addGameMenu(context, player, square)
            else
                local option = context:addOption(KG.T("IGUI_KnoxGamble_Blackjack_KnoxGambleBlackjack"))
                option.notAvailable = true
                addTip(option, KG.T("IGUI_KnoxGamble_Blackjack_PutTheDeckOn"))
            end
            return
        end
    end
end
Events.OnFillInventoryObjectContextMenu.Add(function(...)
    if C.proximityInteraction then return end
    local ok, err = pcall(onInventoryMenu, ...)
    if not ok then print("[KnoxGamble] Menu error: " .. tostring(err)) end
end)

---------------------------------------------------------------------------
-- The blackjack window
---------------------------------------------------------------------------

KG.BlackjackWindow = ISPanel:derive("KnoxGambleBlackjack")
local W = KG.BlackjackWindow

local function styleButton(button, color)
    button.backgroundColor = { r = color[1] * 0.35, g = color[2] * 0.35, b = color[3] * 0.35, a = 1 }
    button.backgroundColorMouseOver = { r = color[1] * 0.6, g = color[2] * 0.6, b = color[3] * 0.6, a = 1 }
    button.borderColor = { r = color[1], g = color[2], b = color[3], a = 1 }
    button.textColor = { r = 1, g = 1, b = 1, a = 1 }
end

function W:new(x, y, square, scale)
    scale = scale or 1
    local o = ISPanel:new(x, y, math.floor(BASE_W * scale), math.floor(BASE_H * scale))
    setmetatable(o, self)
    self.__index = self
    o.moveWithMouse = true
    o.scale = scale
    o.fontS, o.fontM, o.fontL = fontsFor(scale)
    local tm = getTextManager()
    o.hS, o.hM, o.hL = tm:getFontHeight(o.fontS), tm:getFontHeight(o.fontM), tm:getFontHeight(o.fontL)
    o.cardW, o.cardH = math.floor(BASE_CARD_W * scale), math.floor(BASE_CARD_H * scale)
    -- Lay the window out from its contents so nothing overlaps at any scale or font size.
    local px = function(n) return math.floor(n * scale + 0.5) end
    o.pad = px(10)
    o.header = math.max(o.hM, o.hS + px(10)) + px(16)
    o.btnH = o.hS + px(10)
    o.feltX, o.feltY = px((BASE_W - HOUSE_W) / 2), o.header + o.pad
    o.feltW, o.feltH = px(HOUSE_W), px(HOUSE_H)
    o.dealerY = o.feltY + px(DEALER_CARDS_Y)             -- where the cards sit; labels go just above
    o.playerY = o.feltY + px(PLAYER_CARDS_Y)
    o.messageY = o.feltY + o.feltH + o.pad
    o.walletY = o.messageY + o.hM + o.pad
    o.buttonsY = o.walletY + o.hS + o.pad
    o.minusY = o.buttonsY + o.btnH + px(6)        -- the red minus buttons sit under the green plus ones
    o:setHeight(o.minusY + o.btnH + px(12))
    o.backgroundColor = { r = 0.05, g = 0.06, b = 0.05, a = 0.97 }
    o.borderColor = { r = GOLD[1], g = GOLD[2], b = GOLD[3], a = 1 }
    o.tableX, o.tableY, o.tableZ = square:getX(), square:getY(), square:getZ()
    o.betAmount = 10
    o.game = { phase = "betting", mode = "cash", player = {}, dealer = {}, chips = 1000, cash = 0 }
    o.shownDealer = 0          -- dealer cards revealed so far (they flip one at a time)
    o.nextReveal = 0
    o.pauseReason = nil
    o.calmSince = nil
    o.lastHealth = nil
    o.nextCheck = 0
    o.leaveArmedUntil = 0
    return o
end

-- Positions and sizes are given at scale 1.
function W:px(n) return math.floor(n * self.scale + 0.5) end

-- The title bar fits the title and the Leave button.
function W:headerHeight() return self.header end

function W:addBtn(text, onClick, color, x, y, w)
    local button = ISButton:new(self:px(x), y, self:px(w or 80), self.hS + self:px(10), text, self, onClick)
    button.font = self.fontS
    button:initialise()
    styleButton(button, color or GOLD)
    self:addChild(button)
    return button
end

function W:createChildren()
    ISPanel.createChildren(self)
    local y = self.buttonsY
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), W.onLeave, { 0.8, 0.3, 0.3 }, BASE_W - 90, self:px(8), 80)
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), function() if C.openHelp then C.openHelp("blackjack") end end, GOLD, BASE_W - 240, self:px(8), 140)

    -- the bet: type it in, or use the chip buttons (hold one to repeat fast)
    local box = ISTextEntryBox:new(tostring(self.betAmount), self:px(110), y, self:px(120), self.btnH)
    box.font = self.fontS
    box:initialise()
    box:instantiate()
    box:setOnlyNumbers(true)
    self:addChild(box)
    self.betBox = box
    self.chipBtns = {}
    for i, step in ipairs(KG.betSteps) do
        local up = self:addBtn("+" .. step, W.onChip, { 0.4, 0.85, 0.45 }, 250 + (i - 1) * 62, y, 58)
        up.internal = step
        local down = self:addBtn("-" .. step, W.onChip, { 0.9, 0.35, 0.3 }, 250 + (i - 1) * 62, self.minusY, 58)
        down.internal = -step
        table.insert(self.chipBtns, up)
        table.insert(self.chipBtns, down)
    end
    self.allInBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Blackjack_AllIn"), W.onAllIn, { 0.95, 0.6, 0.2 }, 10, self.minusY, 90)

    self.dealBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Blackjack_Deal"), W.onDeal, { 0.4, 0.85, 0.45 }, BASE_W - 100, y, 90)
    self.hitBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Blackjack_Hit"), W.onHit, { 0.4, 0.85, 0.45 }, 250, y, 80)
    self.standBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Blackjack_Stand"), W.onStand, { 0.9, 0.75, 0.3 }, 340, y, 80)
    self.doubleBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Blackjack_Double"), W.onDouble, { 0.5, 0.65, 0.95 }, 430, y, 80)
    self:refreshButtons()
end

function W:refreshButtons()
    if not self.dealBtn then return end

    local g = self.game
    local inHand = g.phase == "player"
    local paused = self.pauseReason ~= nil or g.paused
    local revealing = self.shownDealer < #(g.dealer or {})

    for _, b in ipairs({ self.betBox, self.dealBtn, self.allInBtn }) do b:setVisible(not inHand) end

    for _, b in ipairs(self.chipBtns) do b:setVisible(not inHand) end
    self.hitBtn:setVisible(inHand)
    self.standBtn:setVisible(inHand)
    self.doubleBtn:setVisible(inHand and g.canDouble == true)
    local enabled = not paused and not revealing
    for _, b in ipairs({ self.dealBtn, self.allInBtn, self.hitBtn, self.standBtn, self.doubleBtn }) do
        b:setEnable(enabled)
    end
    for _, b in ipairs(self.chipBtns) do b:setEnable(enabled) end
end

-- Buttons ----------------------------------------------------------------


-- The bet in the box (what the player typed, kept within the limits).
function W:currentBet()
    local typed = self.betBox and tonumber(self.betBox:getText())
    if typed then self.betAmount = math.floor(typed) end
    self.betAmount = math.max(KG.minBet, math.min(KG.maxBet, self.betAmount))
    return self.betAmount
end

function W:setBet(amount)
    self.betAmount = math.max(KG.minBet, math.min(KG.maxBet, math.floor(amount)))
    if self.betBox then self.betBox:setText(tostring(self.betAmount)) end
end

-- Bet everything: all the cash you're carrying (or all your chips), up to the max.
function W:onAllIn()
    C.sound("KnoxGambleAllIn")
    local g = self.game
    local all = (g.cash or 0) or (g.chips or 0)
    self:setBet(math.max(KG.minBet, math.min(KG.maxBet, all)))
end

function W:onChip(button)
    if button.repeated then button.repeated = false return end   -- released after a fast repeat
    C.chipClick()
    self:setBet(self:currentBet() + button.internal)
end

-- Holding a chip button repeats it fast (after a short delay).
function W:repeatHeldChips(now)
    for _, b in ipairs(self.chipBtns or {}) do
        if b.pressed and b.enable and b:getIsVisible() then
            if not b.holdStart then
                b.holdStart, b.nextRepeat = now, now + 400
            elseif now >= b.nextRepeat then
                b.nextRepeat = now + 70
                b.repeated = true
                local held = now - b.holdStart
                local speed = held > 3000 and 100 or (held > 1500 and 10 or 1)
                C.chipClick()
                self:setBet(self:currentBet() + b.internal * speed)
            end
        else
            b.holdStart = nil
        end
    end
end

function W:onCashIn() send("bj_cashin") end

function W:onDeal()
    self.leaveArmedUntil = 0
    local bet = self:currentBet()
    self:setBet(bet)
    send("bj_deal", { bet = bet })
end
function W:onHit() send("bj_hit") end
function W:onStand() send("bj_stand") end
function W:onDouble() send("bj_double") end

function W:onLeave()
    local g = self.game
    local text = KG.T("IGUI_KnoxGamble_Blackjack_LeaveTheBlackjackTable")
    if g.phase == "player" and true then
        text = KG.T("IGUI_KnoxGamble_Blackjack_YouLoseYourBet", text, KG.money(g.bet))
    end
    C.confirm(self, text, function() send("bj_leave") end)
end

-- Server updates ---------------------------------------------------------

function W:applyState(state)
    local before = self.game
    self.game = state
    if state.message then self.notice = state.message end
    -- Deal animation: on a new deal show only the dealer's first two; when
    -- the dealer plays, flip the rest one at a time.
    if state.phase == "player" then
        self.shownDealer = #state.dealer
    elseif state.phase == "done" and before.phase == "player" then
        self.shownDealer = math.min(2, #state.dealer)
        self.nextReveal = getTimestampMs() + 600 + 400 * self:newSeatCards(before, state)
        C.sound("KnoxGambleCardFlip")                       -- the hole card turns over
    else
        self.shownDealer = #(state.dealer or {})
    end
    if state.inPlaques then
        self.dropNote = KG.T("IGUI_KnoxGamble_Blackjack_TooHeavyToCarry", KG.money(state.inPlaques))
    end
    if state.shuffled then self.notice = KG.T("IGUI_KnoxGamble_Blackjack_FreshDeckShuffled", (self.notice and (self.notice .. "  ") or "")) end
    if state.phase == "done" and before.phase == "player" then
        self.pendingResult = state
        self.holdBet = state.bet
        -- the hole card turns over where it lies
        if state.dealer and state.dealer[2] then
            C.anim(self, { kind = "flip", key = "d2", card = state.dealer[2], to = { self:cardX(2, #state.dealer), self.dealerY },
                w = self.cardW, h = self.cardH, dur = 320, showBefore = true })
        end
    end
    self:handSounds(before, state)
    self:handAnims(before, state)
    self:refreshButtons()
end

local function sameStart(a, b)
    return a and b and a[1] == b[1] and a[2] == b[2]
end

-- Sounds for what changed: a new deal, a hit, a double.
function W:handSounds(before, state)
    local player = state.player or {}
    if state.phase == "betting" or #player < 2 then return end
    if before.phase == "betting" or not sameStart(before.player, player) then
        local delay = 0
        if state.shuffled then C.sound("KnoxGambleShuffle") delay = 900 end
        C.sound("KnoxGambleChipBet", delay)
        C.dealSounds(4, delay + 250)
        if state.phase == "done" then self:resultSounds(state, delay + 1100) end   -- a natural ends it at once
    elseif #player > #(before.player or {}) then
        if (state.bet or 0) > (before.bet or 0) then C.sound("KnoxGambleChipBet") end
        C.dealSounds(1, 150)
    end
end

-- How a finished hand sounds: chips paid to you, or your cards swept away.
function W:resultSounds(state, delay)
    delay = delay or 0
    local outcome = state.outcome
    if outcome == "blackjack" or outcome == "win" then
        C.sound(state.inPlaques and "KnoxGamblePlaque" or "KnoxGamblePayout", delay)
        if outcome == "blackjack" then C.sound("KnoxGambleWin", delay + 250) end
    elseif outcome == "lose" or outcome == "bust" then
        C.sound("KnoxGambleCardFold", delay)
    end
end

local RESULT_TEXT = {
    blackjack = KG.M("IGUI_KnoxGamble_Blackjack_Blackjack"), win = KG.M("IGUI_KnoxGamble_Checkers_ResultYouWin"), push = KG.M("IGUI_KnoxGamble_Blackjack_PushYourBetIs"),
    lose = KG.M("IGUI_KnoxGamble_Blackjack_DealerWins"), bust = KG.M("IGUI_KnoxGamble_Blackjack_Bust"),
}

-- Mood from a finished hand (cheer on a win, stress after a big cash loss).
local function moodFromResult(state)
    local player = getPlayer()
    if not player then return end
    pcall(function()
        local stats = player:getStats()
        if state.outcome == "win" or state.outcome == "blackjack" then
            stats:remove(CharacterStat.UNHAPPINESS, KG.winCheer * (state.outcome == "blackjack" and 2 or 1))
        elseif (state.net or 0) <= -KG.bigLoss then
            stats:add(CharacterStat.STRESS, KG.bigLossStress)
        end
    end)
end

-- Danger and seating ----------------------------------------------------

local function hostileComing(player)
    local zombies = getCell():getZombieList()
    if not zombies then return false end
    local px, py = player:getX(), player:getY()
    for i = 0, zombies:size() - 1 do
        local z = zombies:get(i)
        local serviceNPC=z and ((MewrenNPC and MewrenNPC.Client and MewrenNPC.Client.FindEntry(z)) or z:getModData().MewrenNPC)
        if z and not serviceNPC and not z:isDead() and math.abs(z:getX() - px) < 30 and math.abs(z:getY() - py) < 30 then
            local ok, target = pcall(function() return z:getTarget() end)
            if ok and target == player then return true end
        end
    end
    return false
end

function W:checkTable()
    local player = getPlayer()
    if not player then return end
    local health = player:getBodyDamage():getOverallBodyHealth()
    local hurt = self.lastHealth ~= nil and health < self.lastHealth - 0.01
    self.lastHealth = health
    local danger = hurt or hostileComing(player)
    -- Seated: in a chair at this table, or still where you sat down (a Rest
    -- on a chair without animations ends once you're rested; that's fine).
    local seated = C.seatedAt(player, self.tableX, self.tableY, self.tableZ)
    if seated then
        self.seatX, self.seatY = player:getX(), player:getY()
    elseif self.seatX then
        local moved = math.abs(player:getX() - self.seatX) > KG.seatDrift or math.abs(player:getY() - self.seatY) > KG.seatDrift
        seated = not moved and math.floor(player:getZ()) == self.tableZ
    end
    local reason = danger and "danger" or (not seated and "stood" or nil)
    if danger then self.dangerUntil = getTimestampMs() + 3000 end
    if not reason and self.dangerUntil and getTimestampMs() < self.dangerUntil then reason = "danger" end
    if reason and not self.pauseReason then
        self.pauseReason = reason
        send("bj_pause")
    elseif reason then
        self.pauseReason = reason
    elseif self.pauseReason then
        self.pauseReason = nil
        send("bj_resume")
        self.notice = KG.T("IGUI_KnoxGamble_Blackjack_BackAtTheTable")
    end
    self:refreshButtons()
end

-- The table art behind a game, filling win.feltX/Y/W/H (a plain felt if the image is missing).
local feltTextures = {}
function C.drawFelt(win, path)
    if feltTextures[path] == nil then feltTextures[path] = getTexture(path) or false end
    if feltTextures[path] then
        win:drawTextureScaled(feltTextures[path], win.feltX, win.feltY, win.feltW, win.feltH, 1, 1, 1, 1)
    else
        win:drawRect(win.feltX, win.feltY, win.feltW, win.feltH, 1, 0.05, 0.36, 0.2)
    end
end

-- Sounds -----------------------------------------------------------------
-- Played through the UI channel (only you hear them). C.sound queues one, `delay`
-- ms from now, so a deal plays card by card instead of all at once.
local soundQueue = {}
local _kgSoundAttached = false
local _kgLastSoundNow = nil
local playQueued

local function _playUISound(name)
    getSoundManager():playUISound(name)
end

local function _rebaseSoundClock(now)
    if _kgLastSoundNow ~= nil and now < _kgLastSoundNow then
        for i = 1, #soundQueue do
            local item = soundQueue[i]
            local rem = (item.at or _kgLastSoundNow) - _kgLastSoundNow
            if rem < 0 then rem = 0 end
            local maxDelay = item.delay or 0
            if rem > maxDelay then rem = maxDelay end
            item.at = now + rem
        end
    end
    _kgLastSoundNow = now
end

local function _attachSoundTick()
    if _kgSoundAttached then return end
    if Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        if pcall(Events.OnTick.Add, playQueued) then _kgSoundAttached = true end
    end
end

local function _detachSoundTick()
    if not _kgSoundAttached then return end
    if Events and Events.OnTick and type(Events.OnTick.Remove) == "function" then
        pcall(Events.OnTick.Remove, playQueued)
    end
    _kgSoundAttached = false
    _kgLastSoundNow = nil
end

local function _resetSoundQueue()
    soundQueue = {}
    _detachSoundTick()
end

function C.sound(name, delay)
    if KG.sounds == false then return end
    local d = tonumber(delay) or 0
    if d < 0 then d = 0 end
    local now = getTimestampMs()
    _rebaseSoundClock(now)
    soundQueue[#soundQueue + 1] = { at = now + d, delay = d, name = name }
    _attachSoundTick()
end

playQueued = function()
    if #soundQueue == 0 then
        _detachSoundTick()
        return
    end
    local now = getTimestampMs()
    _rebaseSoundClock(now)
    for i = #soundQueue, 1, -1 do
        local item = soundQueue[i]
        if now >= item.at then
            table.remove(soundQueue, i)
            pcall(_playUISound, item.name)
        end
    end
    if #soundQueue == 0 then _detachSoundTick() end
end
if Events.OnGameStart then Events.OnGameStart.Add(_resetSoundQueue) end
if Events.OnDisconnect then Events.OnDisconnect.Add(_resetSoundQueue) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(_resetSoundQueue) end

-- The chip buttons: a soft click, not more than every 60 ms while held.
local lastChipClick = -1000
function C.chipClick()
    local now = getTimestampMs()
    if now - lastChipClick >= 60 then
        lastChipClick = now
        C.sound("KnoxGambleChipClick")
    end
end

-- Deals `count` cards one after another, starting `delay` ms from now.
function C.dealSounds(count, delay)
    for i = 1, count do C.sound("KnoxGambleCardDeal", (delay or 0) + (i - 1) * 180) end
end

-- Chips ------------------------------------------------------------------
-- Sprites from make_chips.py: one chip seen at an angle, CHIP_THICK px of edge.
local CHIP_VALUES = { 10000, 5000, 1000, 500, 100, 25, 5, 1 }
local CHIP_W, CHIP_H, CHIP_THICK = 128, 76, 12
local chipTextures = {}
local function chipTexture(value)
    if chipTextures[value] == nil then
        chipTextures[value] = getTexture("media/textures/KnoxGamble/Chips/KnoxGamble_Chip_" .. value .. ".png") or false
    end
    return chipTextures[value] or nil
end

-- An amount as casino chips: the fewest chips, one colour per stack, at most
-- `perStack` high and `maxStacks` stacks (the smallest chips drop off if it won't fit).
function C.chipStacks(amount, maxStacks, perStack)
    local stacks = {}
    amount = math.floor(amount or 0)
    for _, value in ipairs(CHIP_VALUES) do
        local n = math.floor(amount / value)
        amount = amount - n * value
        while n > 0 and #stacks < maxStacks do
            local count = math.min(n, perStack)
            table.insert(stacks, { value = value, count = count })
            n = n - count
        end
    end
    return stacks
end

-- Draws an amount as chip stacks side by side, centred on cx, standing on y.
-- w = one chip's width on screen.
-- An amount as mixed stacks, the way chips sit in a betting circle: the biggest
-- chips at the bottom, smaller ones on top; a new stack only when one is `perStack` high.
-- Returns a list of stacks, each a list of chip values from the bottom up.
function C.mixedStacks(amount, maxStacks, perStack)
    local stacks, current = {}, nil
    amount = math.floor(amount or 0)
    for _, value in ipairs(CHIP_VALUES) do
        local n = math.floor(amount / value)
        amount = amount - n * value
        for _ = 1, n do
            if not current or #current >= perStack then
                if #stacks >= maxStacks then return stacks end
                current = {}
                table.insert(stacks, current)
            end
            table.insert(current, value)
        end
    end
    return stacks
end

-- Draws an amount as chip stacks side by side, centred on cx, standing on y.
-- w = one chip's width on screen; mixed = stack different chips together (see C.mixedStacks);
-- spacing = distance between stacks in chip widths (below 1 they overlap, above 1 there's a gap).
function C.drawChips(win, amount, cx, y, w, maxStacks, perStack, mixed, spacing)
    local stacks
    if mixed then
        stacks = C.mixedStacks(amount, maxStacks or 2, perStack or 10)
    else
        stacks = {}
        for _, stack in ipairs(C.chipStacks(amount, maxStacks or 4, perStack or 8)) do
            local values = {}
            for c = 1, stack.count do values[c] = stack.value end
            table.insert(stacks, values)
        end
    end
    if #stacks == 0 then return end
    local h, step, gap = w * CHIP_H / CHIP_W, w * CHIP_THICK / CHIP_W, w * (spacing or 0.88)
    local left = cx - ((#stacks - 1) * gap + w) / 2
    for i, values in ipairs(stacks) do
        local x = left + (i - 1) * gap
        for c, value in ipairs(values) do
            local texture = chipTexture(value)
            if texture then win:drawTextureScaled(texture, x, y - h - (c - 1) * step, w, h, 1, 1, 1, 1) end
        end
    end
end

-- Animation ---------------------------------------------------------------
-- A window keeps a list of short animations (win.anims), drawn on top at the end of
-- its render. Each has a key naming what it brings into place ("p2" = your second
-- card, "bet" = the bet circle...); while any animation with that key is waiting or
-- running, the window doesn't draw that thing itself, so nothing shows up twice.
--   card:  { card, from = {x, y}, to = {x, y}, w, h }        a card sliding (top-left corners)
--   flip:  { back, card, to = {x, y}, w, h }                 a card turning over where it lies
--   chips: { amount, from, to, w, stacks, per, mixed, spread } chips sliding (bottom-centre);
--          from == to just holds them in place for a while
-- Times are in ms: delay before it starts, dur how long it takes.
local function ease(t) return 1 - (1 - t) * (1 - t) * (1 - t) end

function C.anim(win, a)
    if KG.animations == false then return end
    win.anims = win.anims or {}
    a.start = getTimestampMs() + (a.delay or 0)
    a.dur = math.max(1, a.dur or 250)
    table.insert(win.anims, a)
end

function C.hidden(win, key)
    local list = win.anims
    if not list or #list == 0 then return false end
    local now = getTimestampMs()
    for _, a in ipairs(list) do
        if a.key == key and now < a.start + a.dur then return true end   -- finished ones no longer count
    end
    return false
end

function C.clearAnims(win) win.anims = {} end

-- Chips that stay where they are until `untilMs` from now (e.g. a bet in its circle before it's settled).
function C.holdChips(win, key, amount, at, untilMs, style)
    if not amount or amount <= 0 then return end
    C.anim(win, { kind = "chips", key = key, amount = amount, from = at, to = at, dur = untilMs, style = style })
end

function C.moveChips(win, key, amount, from, to, delay, dur, style)
    if not amount or amount <= 0 then return end
    C.anim(win, { kind = "chips", key = key, amount = amount, from = from, to = to, delay = delay, dur = dur or 350, style = style })
end

local function drawAnim(win, a, t)
    local e = ease(t)
    if a.kind == "card" then
        local x = a.from[1] + (a.to[1] - a.from[1]) * e
        local y = a.from[2] + (a.to[2] - a.from[2]) * e
        local tex = cardTexture(a.card)
        if tex then win:drawTextureScaled(tex, x, y, a.w, a.h, 1, 1, 1, 1) end
    elseif a.kind == "tex" then              -- any picture sliding (mahjong tiles)
        local x = a.from[1] + (a.to[1] - a.from[1]) * e
        local y = a.from[2] + (a.to[2] - a.from[2]) * e
        if a.tex then win:drawTextureScaled(a.tex, x, y, a.w, a.h, 1, 1, 1, 1) end
    elseif a.kind == "flip" then
        local name, scale = a.back or "Back", 1 - 2 * t
        if t >= 0.5 then name, scale = a.card, 2 * t - 1 end
        local tex = cardTexture(name)
        local w = math.max(1, a.w * scale)
        if tex then win:drawTextureScaled(tex, a.to[1] + (a.w - w) / 2, a.to[2], w, a.h, 1, 1, 1, 1) end
    elseif a.kind == "chips" then
        local x = a.from[1] + (a.to[1] - a.from[1]) * e
        local y = a.from[2] + (a.to[2] - a.from[2]) * e
        local st = a.style or {}
        C.drawChips(win, a.amount, x, y, st.w or win:px(30), st.stacks or 2, st.per or 10, st.mixed ~= false, st.spread)
    end
end

function C.drawAnims(win)
    local list = win.anims
    if not list or #list == 0 then return end
    local now = getTimestampMs()
    local keep = {}
    for _, a in ipairs(list) do
        local t = (now - a.start) / a.dur
        if t < 1 then
            table.insert(keep, a)
            if t >= 0 then drawAnim(win, a, t) elseif a.showBefore then drawAnim(win, a, 0) end
        end
    end
    win.anims = keep
end

-- Settles one betting circle: the house pays what you won into the circle, then
-- everything comes back to your pile; or the house takes the bet.
-- stake = what's in the circle, back = what you get back from it (0 if lost).
-- holdFrom = when the stake shows up in the circle (if it's still sliding in).
function C.settleCircle(win, key, at, stake, back, dealer, bank, delay, holdFrom)
    if (stake or 0) <= 0 and (back or 0) <= 0 then return end
    back = back or 0
    holdFrom = holdFrom or 0
    local function hold(untilMs)
        if stake > 0 and untilMs > holdFrom then
            C.anim(win, { kind = "chips", key = key, amount = stake, from = at, to = at, delay = holdFrom, dur = untilMs - holdFrom })
        end
    end
    if back > stake then
        hold(delay + 700)
        C.moveChips(win, key, back - stake, dealer, { at[1] + win:px(28), at[2] }, delay, 350)
        C.anim(win, { kind = "chips", key = key, amount = back - stake, from = { at[1] + win:px(28), at[2] },
            to = { at[1] + win:px(28), at[2] }, delay = delay + 350, dur = 350 })
        C.moveChips(win, key, back, at, bank, delay + 700, 400)
    elseif back == stake then
        hold(delay)
        C.moveChips(win, key, stake, at, bank, delay, 400)
    else
        hold(delay)
        C.moveChips(win, key, stake, at, dealer, delay, 400)
        if back > 0 then C.moveChips(win, key, back, dealer, bank, delay + 450, 400) end
    end
end

-- Points on a house table (Blackjack, Three Card): the dealer's tray, your pile, and
-- where new cards come from (the top-left corner of a card leaving the shoe).
function C.housePoints(win)
    local dealer = { win.feltX + win.feltW / 2, win.feltY + win:px(40) }
    local bank = { win.feltX + win.feltW / 2, win.feltY + win:px(410) }
    local shoe = { win.feltX + win:px(560) - win.cardW / 2, win.feltY - win:px(10) }
    return dealer, bank, shoe
end

-- Text with a dark shadow so it reads on the felt.
local function feltText(win, text, x, y, font)
    win:drawTextCentre(text, x + 1, y + 1, 0, 0, 0, 0.8, font)
    win:drawTextCentre(text, x, y, 1, 1, 1, 1, font)
end

-- A bet in one of the printed betting circles (`spot` = center at scale 1, inside the felt):
-- the chips in the circle, the amount just under it.
function C.drawCircleBet(win, spot, amount)
    if not amount or amount <= 0 then return end
    local x, y = win.feltX + win:px(spot[1]), win.feltY + win:px(spot[2])
    C.drawChips(win, amount, x, y + win:px(14), win:px(30), 2, 10, true)   -- one mixed stack, two if it gets tall
    feltText(win, KG.money(amount), x, y + win:px(38), win.fontS)
end

-- What you have on you, piled at the front of a house table (the curve, under your cards).
function C.drawBankroll(win, amount)
    C.drawChips(win, amount, win.feltX + win.feltW / 2, win.feltY + win:px(410), win:px(30), 7, 8)
end

-- Text with a black outline (money amounts read clearly on any background).
C.MONEY_GREEN = { 0.55, 1, 0.55 }
function C.outlineText(win, text, x, y, color, font, centred)
    local draw = centred and win.drawTextCentre or win.drawText
    local o = math.max(1, math.floor(win.scale or 1))
    for dx = -o, o, o do
        for dy = -o, o, o do
            if dx ~= 0 or dy ~= 0 then draw(win, text, x + dx, y + dy, 0, 0, 0, 1, font) end
        end
    end
    draw(win, text, x, y, color[1], color[2], color[3], 1, font)
end

-- "Are you sure?" over a game window: a dimmed window with a box, Yes / No.
-- It's its own top-level panel laid over the window (a child would be drawn under
-- the window's cards and seats), and it follows the window if that moves.
KG.ConfirmBox = ISPanel:derive("KnoxGambleConfirm")
local Confirm = KG.ConfirmBox

local function windowXY(win)
    if win.getAbsoluteX then return win:getAbsoluteX(), win:getAbsoluteY() end
    return win.x or 0, win.y or 0
end

function C.confirm(win, text, onYes)
    if win.confirmBox then return end
    local x, y = windowXY(win)
    local box = Confirm:new(x, y, win.width, win.height)
    setmetatable(box, Confirm)
    Confirm.__index = Confirm
    box.win, box.text, box.onYesFn = win, text, onYes
    box.backgroundColor = { r = 0, g = 0, b = 0, a = 0.65 }
    box.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    box.moveWithMouse = false
    box:initialise()
    win.confirmBox = box
    box:addToUIManager()
    if box.bringToTop then box:bringToTop() end
end

function Confirm:prerender()
    local win = self.win
    if win.getIsVisible and not win:getIsVisible() then return self:close() end
    local x, y = windowXY(win)
    if x ~= self.x or y ~= self.y then
        self:setX(x)
        self:setY(y)
    end
    ISPanel.prerender(self)
    -- the box and its text are drawn here, before the Yes / No buttons, so the buttons sit on top
    local bx, by, bw, bh = self:boxRect()
    self:drawRect(bx, by, bw, bh, 0.97, 0.04, 0.09, 0.06)
    for k = 0, math.max(1, win:px(2)) - 1 do
        self:drawRectBorder(bx + k, by + k, bw - 2 * k, bh - 2 * k, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    end
    for i, line in ipairs(self:lines()) do
        local c = i == 1 and C.GOLD or { 1, 1, 1 }
        self:drawTextCentre(line, bx + bw / 2, by + win:px(20) + (i - 1) * win.hM, c[1], c[2], c[3], 1, win.fontM)
    end
end

function Confirm:lines()
    local lines = {}
    for line in string.gmatch(self.text .. "\n", "(.-)\n") do table.insert(lines, line) end
    return lines
end

function Confirm:boxRect()
    local win = self.win
    local bw = win:px(480)
    local bh = win:px(20) + #self:lines() * win.hM + win:px(16) + win.btnH + win:px(18)
    return math.floor((self.width - bw) / 2), math.floor((self.height - bh) / 2), bw, bh
end

function Confirm:createChildren()
    ISPanel.createChildren(self)
    local win = self.win
    local x, y, bw, bh = self:boxRect()
    local w = win:px(150)
    local by = y + bh - win.btnH - win:px(18)
    local function button(title, bx, onClick, color)
        local b = ISButton:new(bx, by, w, win.btnH, title, self, onClick)
        b:initialise()
        b.font = win.fontS
        C.styleButton(b, color)
        self:addChild(b)
        return b
    end
    self.yesBtn = button(KG.T("IGUI_KnoxGamble_Blackjack_Yes"), x + bw / 2 - w - win:px(10), Confirm.onYes, { 0.4, 0.85, 0.45 })
    self.noBtn = button(KG.T("IGUI_KnoxGamble_Blackjack_No"), x + bw / 2 + win:px(10), Confirm.onNo, { 0.9, 0.35, 0.3 })
end

function Confirm:close()
    if self.win.confirmBox == self then self.win.confirmBox = nil end
    self:setVisible(false)
    self:removeFromUIManager()
end

function Confirm:onYes()
    local win, fn = self.win, self.onYesFn
    self:close()
    if fn then fn(win) end
end

function Confirm:onNo() self:close() end

-- Seat and danger watch shared by every game window. `prefix` is the game's
-- command prefix ("bj_", "tc_", "pk_"); win needs tableX/Y/Z.
function C.watchSeat(win, prefix)
    local player = getPlayer()
    if not player then return end
    local health = player:getBodyDamage():getOverallBodyHealth()
    local hurt = win.lastHealth ~= nil and health < win.lastHealth - 0.01
    win.lastHealth = health
    local danger = hurt or hostileComing(player)
    local seated = C.seatedAt(player, win.tableX, win.tableY, win.tableZ)
    if seated then
        win.seatX, win.seatY = player:getX(), player:getY()
    elseif win.seatX then
        local moved = math.abs(player:getX() - win.seatX) > KG.seatDrift or math.abs(player:getY() - win.seatY) > KG.seatDrift
        seated = not moved and math.floor(player:getZ()) == win.tableZ
    end
    local reason = danger and "danger" or (not seated and "stood" or nil)
    if danger then win.dangerUntil = getTimestampMs() + 3000 end
    if not reason and win.dangerUntil and getTimestampMs() < win.dangerUntil then reason = "danger" end
    if reason and not win.pauseReason then
        win.pauseReason = reason
        send(prefix .. "pause")
    elseif reason then
        win.pauseReason = reason
    elseif win.pauseReason then
        win.pauseReason = nil
        send(prefix .. "resume")
        win.notice = KG.T("IGUI_KnoxGamble_Blackjack_BackAtTheTable")
    end
end

C.send, C.cardTexture, C.uiScale, C.fontsFor, C.styleButton, C.addTip = send, cardTexture, uiScale, fontsFor, styleButton, addTip
C.hostileComing = hostileComing
C.GOLD, C.FELT = GOLD, FELT
C.moodFromResult = function(win, net, big)
    local player = getPlayer()
    if not player then return end
    pcall(function()
        local stats = player:getStats()
        if net > 0 then
            stats:remove(CharacterStat.UNHAPPINESS, KG.winCheer * (big and 2 or 1))
        elseif net <= -KG.bigLoss then
            stats:add(CharacterStat.STRESS, KG.bigLossStress)
        end
    end)
end

-- Drawing ----------------------------------------------------------------

-- Where card i of a hand of `count` sits (x). Yours (mine = true) stop short of your bet
-- circle; the dealer's run along the top.
function W:cardX(i, count, mine)
    local x0 = mine and PLAYER_CARDS_X or CARDS_X
    local left = self.feltX + self:px(x0)
    local stop = mine and (BJ_CIRCLE[1] - 44) or 566
    local room = self:px(stop - x0) - self.cardW
    local spacing = self.cardW + self:px(8)
    if count > 1 and (count - 1) * spacing > room then spacing = math.floor(room / (count - 1)) end
    return left + (i - 1) * spacing
end

-- Other human players: the seat ("left"/"right") and its small-card positions.
function W:seatAt(state, seat)
    for _, b in ipairs(state and state.seats or {}) do if b.seat == seat then return b end end
    return nil
end

function W:seatCardX(seat, i, count)
    local s = BJ_SEATS[seat]
    local spacing = self:px(SEAT_CARD_W + 4)
    local room = self:px(s.w - SEAT_CARD_W)
    if count > 1 and (count - 1) * spacing > room then spacing = math.floor(room / (count - 1)) end
    return self.feltX + self:px(s.x) + (i - 1) * spacing
end

function W:dealSeatCard(seat, participant, n, delay)
    local _, _, shoe = C.housePoints(self)
    C.anim(self, { kind = "card", key = seat .. n, card = participant.cards[n], from = shoe,
        to = { self:seatCardX(seat, n, #participant.cards), self.feltY + self:px(SEAT_CARDS_Y) },
        w = self:px(SEAT_CARD_W), h = self:px(SEAT_CARD_H), delay = delay, dur = 220 })
end

-- Cards received for the right-hand player since the previous state.
function W:newSeatCards(before, state)
    local right, was = self:seatAt(state, "right"), self:seatAt(before, "right")
    if not right then return 0 end
    return math.max(0, #right.cards - math.max(2, was and #was.cards or 0))
end

local SEAT_RESULT = { win = "IGUI_KnoxGamble_Blackjack_SeatWins", blackjack = "IGUI_KnoxGamble_Blackjack_SeatBlackjack",
    push = "IGUI_KnoxGamble_Blackjack_SeatPush", lose = "IGUI_KnoxGamble_Blackjack_SeatLoses", bust = "IGUI_KnoxGamble_Blackjack_SeatBust" }

function W:drawSeats()
    local g = self.game
    local settled = g.phase == "done" and not self.pendingResult
    for _, b in ipairs(g.seats or {}) do
        local s = BJ_SEATS[b.seat]
        if s then
            local x, y = self.feltX + self:px(s.x), self.feltY + self:px(SEAT_CARDS_Y)
            local label = b.name
            if b.total and b.total > 0 then label = label .. "  " .. b.total end
            if settled and b.outcome and SEAT_RESULT[b.outcome] then label = label .. "  " .. KG.T(SEAT_RESULT[b.outcome]) end
            if C.roomFit then label=C.roomFit(label,self.fontS,self:px(s.w)) end
            self:drawText(label, x, y - self.hS - self:px(2), GOLD[1], GOLD[2], GOLD[3], 1, self.fontS)
            for n, card in ipairs(b.cards or {}) do
                local texture = cardTexture(card)
                if texture and not C.hidden(self, b.seat .. n) then
                    self:drawTextureScaled(texture, self:seatCardX(b.seat, n, #b.cards), y, self:px(SEAT_CARD_W), self:px(SEAT_CARD_H), 1, 1, 1, 1)
                end
            end
            local chips = settled and (b.returned or 0) or (b.bet or 0)
            if chips > 0 then C.drawCircleBet(self, s.circle, chips) end
        end
    end
end

function W:circlePoint()
    return { self.feltX + self:px(BJ_CIRCLE[1]), self.feltY + self:px(BJ_CIRCLE[2] + 14) }
end

-- A card sliding from the shoe into hand row `y`, position i of count.
function W:dealCard(key, card, i, count, y, delay)
    local _, _, shoe = C.housePoints(self)
    C.anim(self, { kind = "card", key = key, card = card, from = shoe, to = { self:cardX(i, count, y == self.playerY), y },
        w = self.cardW, h = self.cardH, delay = delay, dur = 220 })
end

-- Animations for what changed: chips into the circle and the deal, a hit, a double.
function W:handAnims(before, state)
    local player, dealer = state.player or {}, state.dealer or {}
    if state.phase == "betting" or #player < 2 then return end
    local _, bank = C.housePoints(self)
    if before.phase == "betting" or not sameStart(before.player, player) then
        C.clearAnims(self)
        local delay = state.shuffled and 900 or 0
        C.moveChips(self, "bet", state.bet, bank, self:circlePoint(), delay, 250)
        -- round the table: left seat, you, right seat, dealer; twice
        local left, right = self:seatAt(state, "left"), self:seatAt(state, "right")
        local k = 0
        for n = 1, 2 do
            if left and left.cards[n] then self:dealSeatCard("left", left, n, delay + 250 + k * 180) k = k + 1 end
            if player[n] then self:dealCard("p" .. n, player[n], n, #player, self.playerY, delay + 250 + k * 180) k = k + 1 end
            if right and right.cards[n] then self:dealSeatCard("right", right, n, delay + 250 + k * 180) k = k + 1 end
            if dealer[n] then self:dealCard("d" .. n, dealer[n], n, #dealer, self.dealerY, delay + 250 + k * 180) k = k + 1 end
        end
        -- the left seat plays straight away (it sits before you)
        if left then
            for n = 3, #left.cards do self:dealSeatCard("left", left, n, delay + 250 + k * 180 + (n - 2) * 400) end
        end
        -- a natural ends the hand at once: the right seat has already played too
        if right and state.phase == "done" then
            for n = 3, #right.cards do self:dealSeatCard("right", right, n, delay + 900 + (n - 2) * 400) end
        end
        if state.phase == "done" then self:resultAnims(state, delay + 1100, delay + 250) end   -- a natural
    elseif state.phase == "done" and before.phase == "player" then
        -- Show any final right-hand player cards before revealing the dealer.
        local right, was = self:seatAt(state, "right"), self:seatAt(before, "right")
        if right then
            local from = math.max(3, (was and #was.cards or 0) + 1)
            for n = from, #right.cards do self:dealSeatCard("right", right, n, 300 + (n - from) * 400) end
        end
        if #player > #(before.player or {}) then
            local n = #player
            if (state.bet or 0) > (before.bet or 0) then
                C.moveChips(self, "bet2", state.bet - (before.bet or 0), bank, { self:circlePoint()[1] + self:px(28), self:circlePoint()[2] }, 0, 250)
            end
            self:dealCard("p" .. n, player[n], n, n, self.playerY, 150)
        end
    elseif #player > #(before.player or {}) then
        local n = #player
        if (state.bet or 0) > (before.bet or 0) then
            C.moveChips(self, "bet2", state.bet - (before.bet or 0), bank, { self:circlePoint()[1] + self:px(28), self:circlePoint()[2] }, 0, 250)
        end
        self:dealCard("p" .. n, player[n], n, n, self.playerY, 150)
    end
end

-- The bet settles: paid into the circle and back to you, back to you, or to the house.
function W:resultAnims(state, delay, holdFrom)
    local dealer, bank = C.housePoints(self)
    local bet = state.bet or 0
    local back = (state.outcome == "lose" or state.outcome == "bust") and 0 or math.max(0, bet + (state.net or 0))
    self.holdBet = nil
    C.settleCircle(self, "bet", self:circlePoint(), bet, back, dealer, bank, delay or 0, holdFrom)
end

-- A hand on the felt: `y` is where the cards sit, the label goes just above.
function W:drawHand(cards, shown, label, total, y, prefix)
    local mine = prefix == "p"
    local left = self.feltX + self:px(mine and PLAYER_CARDS_X or CARDS_X)
    local labelY = y - self.hM - self:px(2)
    self:drawText(label, left, labelY, GOLD[1], GOLD[2], GOLD[3], 1, self.fontM)
    if total and total > 0 then
        self:drawText(tostring(total), left + getTextManager():MeasureStringX(self.fontM, label) + self:px(10), labelY,
            1, 1, 1, 1, self.fontM)
    end
    local count = math.min(#cards, shown)
    for i = 1, count do
        local texture = cardTexture(cards[i])
        if texture and not (prefix and C.hidden(self, prefix .. i)) then
            self:drawTextureScaled(texture, self:cardX(i, count, mine), y, self.cardW, self.cardH, 1, 1, 1, 1)
        end
    end
end

function W:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    self:repeatHeldChips(now)
    if now >= self.nextCheck then
        self.nextCheck = now + 500
        self:checkTable()
    end
    -- reveal the dealer's cards one at a time
    if self.shownDealer < #(self.game.dealer or {}) and now >= self.nextReveal then
        self.shownDealer = self.shownDealer + 1
        self.nextReveal = now + 600
        C.sound("KnoxGambleCardDeal")                       -- the dealer draws
        local n = self.shownDealer
        self:dealCard("d" .. n, self.game.dealer[n], n, #self.game.dealer, self.dealerY, 0)
        self:refreshButtons()
    end
    if self.pendingResult and self.shownDealer >= #(self.game.dealer or {}) then
        local result = self.pendingResult
        self.pendingResult = nil
        moodFromResult(result)
        self:resultSounds(result, 200)
        self:resultAnims(result, 200)
    end
    local header = self:headerHeight()
    self:drawRect(0, 0, self.width, header, 0.86, 0.04, 0.045, 0.04)
    self:drawRect(0, header - math.max(1,self:px(2)), self.width, math.max(1,self:px(2)), 0.95, GOLD[1], GOLD[2], GOLD[3])
    self:drawText(KG.T("IGUI_KnoxGamble_Blackjack_KnoxGambleBlackjack2"), self:px(12), math.floor((header - self.hM) / 2), GOLD[1], GOLD[2], GOLD[3], 1, self.fontM)
    C.drawFelt(self, KG.blackjackPays == 1.2 and BJ_TABLE_65 or BJ_TABLE)
end

function W:render()
    ISPanel.render(self)
    local g = self.game
    local header = self:headerHeight()
    local top = self.dealerY
    -- dealer total counts only the cards shown so far
    local dealerShown, dealerTotal = {}, 0
    for i = 1, math.min(self.shownDealer, #(g.dealer or {})) do
        if g.dealer[i] ~= "Back" then table.insert(dealerShown, g.dealer[i]) end
    end
    if #dealerShown > 0 then dealerTotal = KG.handValue(dealerShown) end
    self:drawHand(g.dealer or {}, self.shownDealer, KG.T("IGUI_KnoxGamble_Blackjack_Dealer"), dealerTotal, top, "d")
    local midY = self.messageY
    local message = self.notice or ""
    if g.phase == "done" and not self.pendingResult and g.outcome then
        local amount = (g.net or 0) > 0 and ("  +" .. KG.money(g.net)) or ((g.net or 0) < 0 and ("  -" .. KG.money(-g.net)) or "")
        message = KG.text(RESULT_TEXT[g.outcome]) .. amount
    end
    if g.phase == "done" and not self.pendingResult and self.dropNote then message = message .. "   " .. self.dropNote end
    if g.phase ~= "done" then self.dropNote = nil end
    self:drawTextCentre(message, self.width / 2, midY, 1, 1, 1, 1, self.fontM)
    self:drawHand(g.player or {}, #(g.player or {}), KG.T("IGUI_KnoxGamble_Poker_You"), g.playerTotal, self.playerY, "p")
    self:drawSeats()
    -- the bet sitting in the circle (while you play, or until it's settled; then your next bet),
    -- and your pile in front of you
    local bet = g.phase == "player" and g.bet or self.holdBet or self:currentBet()
    if not C.hidden(self, "bet") then C.drawCircleBet(self, BJ_CIRCLE, bet) end
    C.drawBankroll(self, ((g.cash or 0) or (g.chips or 0)) + (g.plaques or 0))
    -- bet and money line
    local y = self.buttonsY
    local textY = y + math.floor((self.btnH - self.hS) / 2)
    if g.phase ~= "player" then
        self:drawTextRight("$", self:px(106), textY, 1, 1, 1, 1, self.fontS)
    else
        self:drawText(KG.T("IGUI_KnoxGamble_Blackjack_Bet", KG.money(g.bet)), self:px(20), textY, 1, 1, 1, 1, self.fontS)
    end
    local wallet = (KG.T("IGUI_KnoxGamble_Blackjack_CashOnYou", KG.money(g.cash))) or (KG.T("IGUI_KnoxGamble_Blackjack_ChipsForFun", tostring(g.chips or 0)))
    if (g.plaques or 0) > 0 then wallet = KG.T("IGUI_KnoxGamble_Blackjack_InPlaques", wallet, KG.money(g.plaques)) end
    self:drawTextRight(wallet, self.width - self:px(12), self.walletY, GOLD[1], GOLD[2], GOLD[3], 1, self.fontS)
    C.drawAnims(self)
    -- paused overlay
    if self.pauseReason then
        self:drawRect(0, header, self.width, self.height - header, 0.75, 0, 0, 0)
        if self.pauseReason == "danger" then
            self:drawTextCentre(KG.T("IGUI_KnoxGamble_Blackjack_DangerTheGameIs"), self.width / 2, self.height / 2 - self.hL, 1, 0.35, 0.3, 1, self.fontL)
        else
            self:drawTextCentre(KG.T("IGUI_KnoxGamble_Blackjack_YouStoodUpSit"), self.width / 2, self.height / 2 - self.hM,
                1, 1, 1, 1, self.fontM)
        end
    end
end

function W:close()
    if self.confirmBox then self.confirmBox:close() end
    self:setVisible(false)
    self:removeFromUIManager()
    if C.window == self then C.window = nil end
end

---------------------------------------------------------------------------
-- Messages from the server
---------------------------------------------------------------------------

function C.gameNotice(key)
    local p=getPlayer();local text=getText(key)
    if p and HaloTextHelper then HaloTextHelper.addBadText(p,text)
    elseif p then p:setHaloNote(text) end
    if MewrenCasinoClient then MewrenCasinoClient.message=text end
end
function C.onCommand(command, args)
    if C.receiveRoom then C.receiveRoom(command,args) end
    KG.resolve(args)
    if args.message and MewrenCasino then args.message=MewrenCasino.localize(args.message) end
    if command=="gameError" then C.gameNotice(args.key or "IGUI_MewrenCasino_GameServerError");return end
    -- the server sends message keys: shown in this player's language
    if command == "bjState" then
        if not C.window then
            local square = C.pendingSquare
            if not square then return end
            local core = getCore()
            local scale = uiScale()
            C.window = KG.BlackjackWindow:new((core:getScreenWidth() - BASE_W * scale) / 2, 0, square, scale)
            C.window:setY(math.floor((core:getScreenHeight() - C.window.height) / 2))
            if isDebugEnabled() then
                print(string.format("[KnoxGamble] Table window: screen %dx%d, scale %.2f, window %dx%d",
                    core:getScreenWidth(), core:getScreenHeight(), scale, C.window.width, C.window.height))
            end
            C.window:initialise()
            C.window:addToUIManager()
        end
        C.window:applyState(args)
    elseif command == "bjClosed" then
        if C.window then C.window:close() end
        if args.message and getPlayer() then getPlayer():setHaloNote(args.message) end
    elseif command == "bjNotice" then
        if args.message and getPlayer() then getPlayer():setHaloNote(args.message) end
    elseif C.dispatchGame then
        C.dispatchGame(command,args)
    elseif C.onTableCommand then
        C.onTableCommand(command, args)
    end
end

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= KG.MODULE then return end
    -- (multiplayer delivers an empty table as nil)
    if type(args) ~= "table" then args = {} end
    local ok, err = pcall(C.onCommand, command, args)
    if not ok then
        print("[KnoxGamble] UI command="..tostring(command).." error="..tostring(err))
        C.gameNotice("IGUI_MewrenCasino_GameUIError")
    end
end)

-- Playing passes the time: less boredom, a little cheer (each in-game minute).
Events.EveryOneMinute.Add(function()
    local window = C.window or C.tcWindow or C.pkWindow or C.rlWindow or C.slWindow or C.dtWindow or C.bgWindow
    local player = getPlayer()
    if not window or not player or window.pauseReason then return end
    pcall(function()
        local stats = player:getStats()
        stats:remove(CharacterStat.BOREDOM, KG.boredomPerMinute)
        stats:remove(CharacterStat.UNHAPPINESS, KG.unhappyPerMinute)
    end)
end)

-- A bet left over from a game that closed mid-hand comes back.
Events.OnGameStart.Add(function() send("hello") end)
