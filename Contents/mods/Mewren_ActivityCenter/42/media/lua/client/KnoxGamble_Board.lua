-- Knox Gamble: the checkers and chess window (client side).
-- Put a Checker Board on a table (with the red and black game pieces on the table or on you), sit
-- next to it and right-click it. The board on the left (your pieces at the bottom), a chalkboard on
-- the right: the setup before a game, the players, pieces left and the clock during it.
-- Click a piece, then where it goes (each hop of a multi-jump in turn; a pawn reaching the end asks
-- which piece it becomes). The server checks every move. Chess uses the same board and pieces from
-- the Chess Pieces items; GAME_UI holds what differs between the two games.

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tables"
require "KnoxGamble/KG_Checkers"
require "KnoxGamble/KG_Chess"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Roulette"
require "KnoxGamble_Slots"
require "KnoxGamble_Darts"

local KG = KnoxGamble
local C = KG.Client
local CK = KG.Checkers
local CH = KG.Chess
local Base = KG.TableBase

KG.BoardWindow = Base:derive("KnoxGambleBoard")
local BW = KG.BoardWindow

local BASE_W = 1000
local BOARD_X, BOARD = 20, 600
local FRAME = 64 / 1024                  -- the board texture's frame (make_checkers_art.py)
local CHALK_X, CHALK_W, INSET = 640, 340, 24
local HOP_MS = 260                       -- a piece sliding one hop
local GREEN, RED = { 0.4, 0.85, 0.45 }, { 0.9, 0.35, 0.3 }
local CHALK, CHALK_DIM, CHALK_YELLOW = { 0.94, 0.94, 0.9 }, { 0.72, 0.76, 0.72 }, { 0.98, 0.86, 0.46 }
local OPPONENTS = { { "easy", KG.M("IGUI_KnoxGamble_Checkers_Easy") }, { "medium", KG.M("IGUI_KnoxGamble_Checkers_Medium") }, { "hard", KG.M("IGUI_KnoxGamble_Checkers_Hard") }, { "player", KG.M("IGUI_KnoxGamble_Checkers_Player") } }
local OPP_TEXT = {
    easy = KG.M("IGUI_KnoxGamble_Checkers_EasyCasualPlayerWho", KG.money(CK.LEVELS.easy.maxStake)),
    medium = KG.M("IGUI_KnoxGamble_Checkers_MediumThinksFewMoves", KG.money(CK.LEVELS.medium.maxStake)),
    hard = KG.M("IGUI_KnoxGamble_Checkers_HardSeesTrapsComing", KG.money(CK.LEVELS.hard.maxStake)),
    player = KG.M("IGUI_KnoxGamble_Checkers_AnotherSurvivorSeatedAt"),
}
local HELP = {
    { KG.M("IGUI_KnoxGamble_Checkers_Moving"), KG.M("IGUI_KnoxGamble_Checkers_PiecesMoveOneSquare") },
    { KG.M("IGUI_KnoxGamble_Checkers_Jumping"), KG.M("IGUI_KnoxGamble_Checkers_JumpAnEnemyPiece") },
    { KG.M("IGUI_KnoxGamble_Poker_Kings"), KG.M("IGUI_KnoxGamble_Checkers_APieceThatReaches") },
    { KG.M("IGUI_KnoxGamble_Checkers_Winning"), KG.M("IGUI_KnoxGamble_Checkers_TakeAllYourOpponent") },
    { KG.M("IGUI_KnoxGamble_Common_PlayingForCash"), KG.M("IGUI_KnoxGamble_Checkers_BothPutInThe") },
}
local textures = {}
-- `name` from Checkers/ (or Darts/ for the chalkboard), or "Chess/..." for chess.
local function tex(name)
    if textures[name] == nil then
        local base = "media/textures/KnoxGamble/"
        textures[name] = (string.find(name, "/", 1, true) and getTexture(base .. name .. ".png"))
            or getTexture(base .. "Checkers/" .. name .. ".png") or getTexture(base .. "Darts/" .. name .. ".png") or false
    end
    return textures[name] or nil
end
local PIECE_TEX = { b = "Black", B = "BlackKing", r = "Red", R = "RedKing" }

local CHESS_OPP_TEXT = {
    easy = KG.M("IGUI_KnoxGamble_Chess_EasyText", KG.money(CH.LEVELS.easy.maxStake)),
    medium = KG.M("IGUI_KnoxGamble_Chess_MediumText", KG.money(CH.LEVELS.medium.maxStake)),
    hard = KG.M("IGUI_KnoxGamble_Chess_HardText", KG.money(CH.LEVELS.hard.maxStake)),
    player = KG.M("IGUI_KnoxGamble_Checkers_AnotherSurvivorSeatedAt"),
}
local CHESS_HELP = {
    { KG.M("IGUI_KnoxGamble_Chess_HelpPiecesTitle"), KG.M("IGUI_KnoxGamble_Chess_HelpPieces") },
    { KG.M("IGUI_KnoxGamble_Chess_HelpSpecialTitle"), KG.M("IGUI_KnoxGamble_Chess_HelpSpecial") },
    { KG.M("IGUI_KnoxGamble_Chess_HelpCheckTitle"), KG.M("IGUI_KnoxGamble_Chess_HelpCheck") },
    { KG.M("IGUI_KnoxGamble_Chess_HelpDrawsTitle"), KG.M("IGUI_KnoxGamble_Chess_HelpDraws") },
    { KG.M("IGUI_KnoxGamble_Common_PlayingForCash"), KG.M("IGUI_KnoxGamble_Checkers_BothPutInThe") },
}
local GAME_UI = {
    checkers = {
        rules = CK, levels = CK.LEVELS, oppText = OPP_TEXT, help = HELP, first = "b", flip = "r",
        title = "IGUI_KnoxGamble_Checkers_Title", header = "IGUI_KnoxGamble_Checkers_KnoxGambleCheckers",
        play = "IGUI_KnoxGamble_Checkers_PlayCheckers", helpTitle = "IGUI_KnoxGamble_Checkers_HowToPlayCheckers",
        needs = "IGUI_KnoxGamble_Checkers_NeedsRedAndBlack", board = "Board",
        sideName = { b = "IGUI_KnoxGamble_Checkers_Black", r = "IGUI_KnoxGamble_Checkers_Red" },
        icon = { b = "Black", r = "Red" },
        piece = function(p) return PIECE_TEX[p] end,
    },
    chess = {
        rules = CH, levels = CH.LEVELS, oppText = CHESS_OPP_TEXT, help = CHESS_HELP, first = "w", flip = "b",
        title = "IGUI_KnoxGamble_Chess_Title", header = "IGUI_KnoxGamble_Chess_Header",
        play = "IGUI_KnoxGamble_Chess_PlayChess", helpTitle = "IGUI_KnoxGamble_Chess_HowToPlayChess",
        needs = "IGUI_KnoxGamble_Chess_NeedsPieces", board = "Chess/Board",
        sideName = { w = "IGUI_KnoxGamble_Chess_WhiteTag", b = "IGUI_KnoxGamble_Chess_BlackTag" },
        icon = { w = "Chess/wK", b = "Chess/bK" },
        piece = function(p) return "Chess/" .. (p == string.upper(p) and "w" or "b") .. string.upper(p) end,
    },
}

function BW:new(square, scale)
    local o = ISPanel:new(0, 0, math.floor(BASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o:kgInit(square, scale)
    o.backgroundColor = { r = 0.07, g = 0.045, b = 0.03, a = 0.98 }
    o.hand = (scale >= 1.5 and UIFont.Handwritten) or o.fontM
    o.hH = getTextManager():getFontHeight(o.hand)
    o.bx, o.by, o.bs = o:px(BOARD_X), o.header + o.pad, o:px(BOARD)
    o.cell = o.bs * (1 - 2 * FRAME) / 8
    o.ox, o.oy = o.bx + o.bs * FRAME, o.by + o.bs * FRAME
    o.chX, o.chY, o.chW, o.chH = o:px(CHALK_X), o.by, o:px(CHALK_W), o.bs
    o.inX, o.inW = o.chX + o:px(INSET), o.chW - 2 * o:px(INSET)
    o.ribbonY = o.by + o.bs + o.pad
    o.ribbonH = o.hM + o:px(14)
    o:setHeight(o.ribbonY + o.ribbonH + o:px(12))
    o.st = { phase = "lobby", seats = {}, board = {}, opponent = "medium", mode = "cash", stake = 0 }
    o.view = "setup"
    return o
end

local function cx(x) return CHALK_X + INSET + x end

function BW:ui() return GAME_UI[self.st.game] or GAME_UI.checkers end
function BW:isChess() return self.st.game == "chess" end

-- A piece's name, for the bar at the bottom when you pick it up.
local PIECE_NAME = {
    P = "IGUI_KnoxGamble_Chess_Pawn", N = "IGUI_KnoxGamble_Chess_Knight", B = "IGUI_KnoxGamble_Chess_Bishop",
    R = "IGUI_KnoxGamble_Chess_Rook", Q = "IGUI_KnoxGamble_Chess_Queen", K = "IGUI_KnoxGamble_Chess_King",
}
function BW:pieceName(p)
    if not p then return "" end
    if self:isChess() then return KG.T(PIECE_NAME[string.upper(p)]) end
    return KG.T((p == "B" or p == "R") and "IGUI_KnoxGamble_Checkers_KingPiece" or "IGUI_KnoxGamble_Checkers_Checker")
end

-- The chess position the server sent, for working out legal moves here (the server checks again).
function BW:chessPos()
    local st = self.st
    local c = st.chess or {}
    local castle = c.castle or {}
    return { board = st.boardT, turn = st.turn, castle = { K = castle.K == true, Q = castle.Q == true, k = castle.k == true, q = castle.q == true },
        ep = c.ep, half = c.half or 0, history = {} }
end

function BW:createChildren()
    ISPanel.createChildren(self)
    self.leaveBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Leave"), BW.onLeave, RED, BASE_W - 90, self:px(8), 80)
    self.helpBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"), BW.onHelp, C.GOLD, BASE_W - 240, self:px(8), 140)
    local innerW = CHALK_W - 2 * INSET
    local y = self.chY + self:px(20) + self.hL + self:px(10) + self.hH + self:px(4)
    self.oppBtns = {}
    local ow = math.floor((innerW - 15) / 4)
    for i, entry in ipairs(OPPONENTS) do
        local b = self:addBtn(entry[2], BW.onOpponent, C.GOLD, cx((i - 1) * (ow + 5)), y, ow)
        b.internal = entry[1]
        table.insert(self.oppBtns, b)
    end
    self.oppDescY = y + self.btnH + self:px(8)
    y = self.oppDescY + self.hS * 3 + self:px(14)

    self.stakeBox = self:addBox(10, cx(136), y, 100)
    self.stakeBox.minValue = KG.minBet
    self.setStakeBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Set"), BW.onSetStake, C.GOLD, cx(242), y, innerW - 242)
    y = y + self.btnH + self:px(6)
    local chipW = math.floor((innerW - 18) / 4)
    for i, step in ipairs({ -100, -10, 10, 100 }) do
        self:addChip(step, self.stakeBox, step > 0 and GREEN or RED, cx((i - 1) * (chipW + 6)), y, chipW)
    end
    local bottom = self.chY + self.chH - self:px(INSET) - self.btnH
    self.startBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Start"), BW.onStart, GREEN, cx(0), bottom, innerW)
    self.changeBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_ChangeGame"), BW.onChange, C.GOLD, cx(0), bottom - self.btnH - self:px(6), innerW)

    local half = math.floor((innerW - 6) / 2)
    self.drawBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_OfferADraw"), BW.onDraw, C.GOLD, cx(0), bottom, half)
    self.resignBtn = self:addBtn(KG.T("IGUI_KnoxGamble_Checkers_Resign"), BW.onResign, RED, cx(half + 6), bottom, innerW - half - 6)
    self:kgRefresh()
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

function BW:setup(changes)
    local st = self.st
    local args = { opponent = st.opponent, mode = st.mode, stake = st.stake }
    for k, v in pairs(changes) do args[k] = v end
    if (tonumber(args.stake) or 0) < KG.minBet then args.stake = self:boxValue(self.stakeBox, 10) end
    C.send("bg_setup", args)
end

function BW:onOpponent(button) self:setup({ opponent = button.internal }) end

function BW:onSetStake() self:setup({ stake = self:boxValue(self.stakeBox, 10) }) end
function BW:onCashIn() C.send("bg_cashin") end
function BW:onStart() self.view = "game"; C.send("bg_start", { stake = self.st.stake }) end
function BW:onChange() self.view = "setup"; self:kgRefresh() end
function BW:onHelp() self.showHelp = not self.showHelp; self:kgRefresh() end
function BW:onDraw() C.send("bg_draw") end

function BW:onResign()
    local st = self.st
    C.confirm(self, st.mode=="fun" and getText("IGUI_WinterHome0844_2d536e410bcb") or KG.T("IGUI_KnoxGamble_Checkers_ResignYouLoseThe", KG.money(st.stake)),
        function() C.send("bg_resign") end)
end

function BW:onLeave()
    local st = self.st
    if st.phase == "playing" then
        C.confirm(self, st.mode=="fun" and getText("IGUI_WinterHome0844_97f8d124de41") or KG.T("IGUI_KnoxGamble_Checkers_LeaveLosesCash", KG.money(st.stake)),
            function() C.send("bg_leave") end)
    else
        C.send("bg_leave")
    end
end

function BW:kgRefresh()
    if not self.startBtn then return end
    local st = self.st
    if st.phase == "lobby" then self.view = "setup" elseif st.phase == "playing" then self.view = "game" end
    local setup = self.view == "setup" and not self.showHelp
    local host = st.host == true
    for _, b in ipairs(self.oppBtns) do
        b:setVisible(setup)
        b:setEnable(host)
    end



    local stakeShown = setup and st.mode=="cash" and host
    self.stakeBox:setVisible(stakeShown)
    self.setStakeBtn:setVisible(stakeShown)
    for _, b in ipairs(self.chips or {}) do b:setVisible(stakeShown) end
    local over = st.phase == "over"
    local playing = st.phase == "playing" and not self.showHelp
    self.startBtn:setVisible(not self.showHelp and (setup or (over and self.view == "game")))
    self.changeBtn:setVisible(not self.showHelp and over and self.view == "game" and host)
    self.drawBtn:setVisible(playing)
    self.resignBtn:setVisible(playing)
    self.drawBtn:setTitle(st.drawOffer and not st.drawOfferMine and KG.T("IGUI_KnoxGamble_Checkers_AcceptTheDraw") or KG.T("IGUI_KnoxGamble_Checkers_OfferADraw"))
    self.drawBtn:setEnable(not st.drawOfferMine)
    local me = st.me and st.seats[st.me]
    local title
    if over and self.view == "game" then title = KG.T("IGUI_KnoxGamble_Darts_PlayAgain")
    elseif st.mode=="fun" then title=host and getText("IGUI_WinterHome0844_099402dfd537") or getText("IGUI_WinterHome0844_21b0c667d61f")
    elseif host then title = KG.T("IGUI_KnoxGamble_Darts_StartStake", KG.money(st.stake))
    else title = KG.T("IGUI_KnoxGamble_Darts_AcceptStake", KG.money(st.stake)) end
    if me and me.ready and st.phase == "lobby" then title = KG.T("IGUI_KnoxGamble_Checkers_WaitingForTheOther") end
    self.startBtn:setTitle(title)
    self.startBtn:setEnable(not (me and me.ready and st.phase == "lobby") and not self.pauseReason)

    self.helpBtn:setTitle(self.showHelp and KG.T("IGUI_KnoxGamble_Checkers_BackToTheGame") or KG.T("IGUI_KnoxGamble_Checkers_HowToPlay"))
end

---------------------------------------------------------------------------
-- Messages from the server
---------------------------------------------------------------------------

local function toBoard(list)
    local b = {}
    for i = 1, 64 do b[i] = (list and list[i] and list[i] ~= "") and list[i] or false end
    return b
end

function BW:mySide()
    local seat = self.st.me and self.st.seats[self.st.me]
    return seat and seat.side or self:ui().first
end

function BW:kgApply(state)
    local old = self.st
    self.st = state
    state.boardT = toBoard(state.board)
    if state.message then self.notice = state.message end
    -- a new move: slide it in (from the board before it)
    if state.last and old.boardT and state.moveNo and old.moveNo and state.moveNo == old.moveNo + 1 then
        self.anim = { from = state.last.from, path = state.last.path, caps = state.last.caps,
            piece = old.boardT[state.last.from], before = old.boardT, start = getTimestampMs(), hops = 0 }
    end
    if state.moveNo ~= old.moveNo then self.sel, self.promo = nil, nil end
    if self.anim then self.anim.capture = #self.anim.caps > 0 or (old.boardT and old.boardT[state.last.path[#state.last.path]] and true) end
    if state.phase == "playing" and old.phase == "playing" and state.turn ~= old.turn and state.turn == self:mySide() then
        C.sound("KnoxGambleYourTurn", HOP_MS * (state.last and #state.last.path or 1))
    end
    if state.result and not old.result then self.resultPending = true end
    self.awaiting = false
    self:kgRefresh()
end

function BW:showResult()
    local st, r = self.st, self.st.result
    if not r then return end
    local why = r.why and KG.T("IGUI_KnoxGamble_Common_Why", r.why) or ""
    if r.draw then
        self.resultText = KG.T("IGUI_KnoxGamble_Checkers_Draw")
        self.notice = KG.T("IGUI_KnoxGamble_Checkers_DrawResult", why) .. (KG.T("IGUI_KnoxGamble_Common_StakesReturned") or "")
    elseif r.winner == st.me then
        self.resultText = KG.T("IGUI_KnoxGamble_Checkers_ResultYouWin")
        self.notice = KG.T("IGUI_KnoxGamble_Common_YouWinResult", why) .. ((r.pot or 0) > 0 and KG.T("IGUI_KnoxGamble_Common_PotIsYours", KG.money(r.pot)) or "")
        if (r.inPlaques or 0) > 0 then self.notice = KG.T("IGUI_KnoxGamble_Poker_InPlaques", self.notice, KG.money(r.inPlaques)) end
        C.sound("KnoxGambleWin")
    else
        local seat = st.seats[r.winner or 0]
        local name = seat and seat.name or KG.T("IGUI_KnoxGamble_Common_They")
        self.resultText = KG.T("IGUI_KnoxGamble_Darts_Wins", name)
        self.notice = KG.T("IGUI_KnoxGamble_Common_WinsResult", name, why) ..
            (KG.T("IGUI_KnoxGamble_Darts_YouLost", KG.money(st.stake)) or "")
    end
    if C.moodFromResult and true and not r.draw then
        C.moodFromResult(self, r.winner == st.me and st.stake or -st.stake, false)
    end
end

---------------------------------------------------------------------------
-- The board: squares on screen (your pieces at the bottom)
---------------------------------------------------------------------------

function BW:screenOf(i)
    local r, c = CK.rowOf(i), CK.colOf(i)
    if self:mySide() == self:ui().flip then r, c = 7 - r, 7 - c end
    return self.ox + c * self.cell, self.oy + r * self.cell
end

function BW:squareAt(x, y)
    local c, r = math.floor((x - self.ox) / self.cell), math.floor((y - self.oy) / self.cell)
    if c < 0 or c > 7 or r < 0 or r > 7 then return nil end
    if self:mySide() == self:ui().flip then r, c = 7 - r, 7 - c end
    return CK.sq(r, c)
end

function BW:myTurn()
    local st = self.st
    return st.phase == "playing" and st.turn == self:mySide() and not self.awaiting and not self.anim
        and not self.pauseReason and not self.showHelp
end

function BW:legal()
    if not self:myTurn() then return {} end
    if self:isChess() then
        -- chess moves as from + path { to }, like checkers (promotions: one entry per piece)
        local out = {}
        for _, m in ipairs(CH.moves(self:chessPos())) do
            table.insert(out, { from = m.from, path = { m.to }, caps = {}, promo = m.promo })
        end
        return out
    end
    return CK.moves(self.st.boardT, self:mySide())
end

-- The moves still possible for the selected piece and the hops clicked so far.
function BW:candidates()
    local out = {}
    if not self.sel then return out end
    for _, m in ipairs(self:legal()) do
        if m.from == self.sel.from and #m.path > #self.sel.path then
            local ok = true
            for k, v in ipairs(self.sel.path) do if m.path[k] ~= v then ok = false end end
            if ok then table.insert(out, m) end
        end
    end
    return out
end

function BW:onMouseDown(x, y)
    if x < self.bx or x > self.bx + self.bs or y < self.by or y > self.by + self.bs then
        return ISPanel.onMouseDown(self, x, y)
    end
    if self.promo then return self:pickPromotion(x, y) end
    local i = self:squareAt(x, y)
    if not i or not self:myTurn() then return true end
    local board = self.st.boardT
    -- a click on one of your pieces that can move: pick it up
    local sideOf = self:isChess() and CH.sideOf or CK.sideOf
    local mine = board[i] and sideOf(board[i]) == self:mySide()
    if mine and (not self.sel or #self.sel.path == 0) then
        -- any of your pieces can be picked up; if it can't move, the squares it could reach show red
        self.sel = { from = i, path = {} }
        C.chipClick()
        local canMove = false
        for _, m in ipairs(self:legal()) do if m.from == i then canMove = true end end
        local name = self:pieceName(board[i])
        if not canMove then
            local legal = self:legal()
            local why = (not self:isChess() and #legal > 0 and #legal[1].caps > 0) and KG.T("IGUI_KnoxGamble_Checkers_YouMustJumpPick")
                or (self:isChess() and self.st.chess and self.st.chess.check) and KG.T("IGUI_KnoxGamble_Chess_GetOutOfCheck")
                or KG.T("IGUI_KnoxGamble_Checkers_ThatPieceCanT")
            self.notice = KG.T("IGUI_KnoxGamble_Common_PieceNote", name, why)
        else
            self.notice = name
        end
        return true
    end
    -- a click on the next landing square
    for _, m in ipairs(self:candidates()) do
        if m.path[#self.sel.path + 1] == i then
            table.insert(self.sel.path, i)
            if self:isChess() and m.promo then
                self.promo = { from = self.sel.from, to = i }         -- which piece? (drawn over the board)
                C.chipClick()
                return true
            end
            if #m.path == #self.sel.path then
                self.awaiting = true
                C.send("bg_move", { from = self.sel.from, path = self.sel.path, to = self:isChess() and i or nil, moveNo = self.st.moveNo })
            else
                C.chipClick()
                self.notice = KG.T("IGUI_KnoxGamble_Checkers_KeepJumpingClickThe")
            end
            return true
        end
    end
    if self.sel and #self.sel.path == 0 then
        local blocked = false
        for _, b in ipairs(self:reach(self.sel.from)) do if b == i then blocked = true end end
        if blocked then
            self.notice = KG.T("IGUI_KnoxGamble_Checkers_CantGoThere")
        else
            self.sel = nil
        end
    end
    return true
end

-- The squares a piece could go to by how it moves (stopping at the first piece in the way, which is
-- included): what's shown red when the rules or other pieces don't allow it right now.
local KNIGHT = { { -2, -1 }, { -2, 1 }, { -1, -2 }, { -1, 2 }, { 1, -2 }, { 1, 2 }, { 2, -1 }, { 2, 1 } }
local ALL8 = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
local DIAG = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
function BW:reach(i)
    local board = self.st.boardT
    local p = board and board[i]
    if not p then return {} end
    local r, c = CK.rowOf(i), CK.colOf(i)
    local out = {}
    local function add(rr, cc)
        if rr >= 0 and rr <= 7 and cc >= 0 and cc <= 7 then table.insert(out, CK.sq(rr, cc)) return true end
        return false
    end
    local function ray(d)
        local rr, cc = r + d[1], c + d[2]
        while add(rr, cc) and not board[CK.sq(rr, cc)] do rr, cc = rr + d[1], cc + d[2] end
    end
    local k = string.upper(p)
    if not self:isChess() then
        local up = CK.sideOf(p) == "b" and -1 or 1
        local dirs = (p == "B" or p == "R") and DIAG or { { up, -1 }, { up, 1 } }
        for _, d in ipairs(dirs) do add(r + d[1], c + d[2]) end
    elseif k == "P" then
        local up = p == "P" and -1 or 1
        add(r + up, c)
        if (p == "P" and r == 6) or (p == "p" and r == 1) then add(r + 2 * up, c) end
        add(r + up, c - 1)
        add(r + up, c + 1)
    elseif k == "N" or k == "K" then
        for _, d in ipairs(k == "N" and KNIGHT or ALL8) do add(r + d[1], c + d[2]) end
    else
        local sets = k == "B" and { DIAG } or (k == "R" and { ORTH } or { DIAG, ORTH })
        for _, set in ipairs(sets) do for _, d in ipairs(set) do ray(d) end end
    end
    return out
end

-- The promotion picker: four pieces in a row over the middle of the board.
local PROMOS = { "Q", "R", "B", "N" }
function BW:promoRect(k)
    local s = self.cell * 1.2
    local x0 = self.bx + self.bs / 2 - 2 * s - self:px(9)
    return x0 + (k - 1) * (s + self:px(6)), self.by + self.bs / 2 - s / 2, s
end

function BW:pickPromotion(x, y)
    for k, promo in ipairs(PROMOS) do
        local px, py, s = self:promoRect(k)
        if x >= px and x <= px + s and y >= py and y <= py + s then
            self.awaiting = true
            C.send("bg_move", { from = self.promo.from, to = self.promo.to, promo = promo, moveNo = self.st.moveNo })
            self.promo = nil
            return true
        end
    end
    self.promo, self.sel = nil, nil                    -- a click elsewhere: think again
    return true
end

-- Seated and safe: the window pauses if you stand up or danger comes (the server keeps its own
-- watch for the money; this only stops you moving by accident).
function BW:watch()
    local player = getPlayer()
    if not player then return end
    local health = player:getBodyDamage():getOverallBodyHealth()
    local hurt = self.lastHealth ~= nil and health < self.lastHealth - 0.01
    self.lastHealth = health
    local danger = hurt or C.hostileComing(player)
    if danger then self.dangerUntil = getTimestampMs() + 3000 end
    local t = self.st.table
    local seated = not t or C.seatedAt(player, t.x, t.y, t.z)
    local reason = danger and "danger" or (not seated and "stood" or nil)
    if not reason and self.dangerUntil and getTimestampMs() < self.dangerUntil then reason = "danger" end
    self.pauseReason = reason
end

function BW:prerender()
    ISPanel.prerender(self)
    local now = getTimestampMs()
    if now >= self.nextCheck then
        self.nextCheck = now + 400
        self:watch()
        self:kgRefresh()
    end
    self:repeatChips(now)
    -- the sliding move: a click per hop, a clack for each jump, a chime on crowning
    local a = self.anim
    if a then
        local hops = math.floor((now - a.start) / HOP_MS)
        while a.hops < math.min(hops, #a.path) do
            a.hops = a.hops + 1
            C.sound(a.capture and "KnoxGambleChipBet" or "KnoxGambleChipClick")
        end
        if now - a.start >= HOP_MS * #a.path then
            local final = self.st.boardT[a.path[#a.path]]
            if final and a.piece and final ~= a.piece then C.sound("KnoxGambleBonus") end
            self.anim = nil
        end
    end
    if self.resultPending and not self.anim then
        self.resultPending = nil
        self:showResult()
    end
    self:drawHeader(KG.T(self:ui().header))
    local board = tex(self:ui().board)
    if board then self:drawTextureScaled(board, self.bx, self.by, self.bs, self.bs, 1, 1, 1, 1) end
    local chalk = tex("Chalkboard")
    if chalk then self:drawTextureScaled(chalk, self.chX, self.chY, self.chW, self.chH, 1, 1, 1, 1) end
end

function BW:drawPiece(piece, x, y, alpha)
    local t = piece and tex(self:ui().piece(piece))
    if not t then return end
    local s = self.cell * 0.9
    self:drawTextureScaled(t, x + (self.cell - s) / 2, y + (self.cell - s) / 2, s, s, alpha or 1, 1, 1, 1)
end

function BW:render()
    ISPanel.render(self)
    local st = self.st
    local now = getTimestampMs()
    local a = self.anim
    local board = a and a.before or st.boardT
    if board and st.phase ~= "lobby" then
        -- the last move, lightly marked
        if st.last and not a then
            for _, i in ipairs({ st.last.from, st.last.path[#st.last.path] }) do
                local x, y = self:screenOf(i)
                self:drawRect(x, y, self.cell, self.cell, 0.22, 1, 0.85, 0.3)
            end
        end
        -- chess: the king of the side to move, in check
        if not a and self:isChess() and st.chess and st.chess.check then
            local king = st.turn == "w" and "K" or "k"
            for i = 1, 64 do
                if board[i] == king then
                    local x, y = self:screenOf(i)
                    self:drawRect(x, y, self.cell, self.cell, 0.45, 0.9, 0.15, 0.1)
                end
            end
        end
        local moving = {}
        if a then
            moving[a.from] = true
            local done = math.floor((now - a.start) / HOP_MS)
            for k, i in ipairs(a.caps) do if k <= done then moving[i] = "gone" end end
        end
        for i = 1, 64 do
            if board[i] and moving[i] ~= true and moving[i] ~= "gone" then
                local x, y = self:screenOf(i)
                self:drawPiece(board[i], x, y, 1)
            end
        end
        if a then
            -- slide from square to square along the path
            local t = (now - a.start) / HOP_MS
            local k = math.min(#a.path, math.floor(t) + 1)
            local from = k == 1 and a.from or a.path[k - 1]
            local to = a.path[k]
            local f = math.min(1, t - (k - 1))
            local x0, y0 = self:screenOf(from)
            local x1, y1 = self:screenOf(to)
            self:drawPiece(a.piece, x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, 1)
        end
        -- your move: the pieces that can move, the one in your hand, where it can go
        if self:myTurn() then
            if self.sel then
                local x, y = self:screenOf(self.sel.from)
                for k = 0, self:px(3) - 1 do self:drawRectBorder(x + k, y + k, self.cell - 2 * k, self.cell - 2 * k, 1, 1, 0.85, 0.3) end
                for _, i in ipairs(self.sel.path) do
                    local px, py = self:screenOf(i)
                    self:drawRect(px + self.cell * 0.35, py + self.cell * 0.35, self.cell * 0.3, self.cell * 0.3, 0.8, 1, 0.85, 0.3)
                end
                local open = {}
                for _, m in ipairs(self:candidates()) do
                    local n = m.path[#self.sel.path + 1]
                    open[n] = true
                    local nx, ny = self:screenOf(n)
                    self:drawRect(nx + self.cell * 0.38, ny + self.cell * 0.38, self.cell * 0.24, self.cell * 0.24, 0.85, 0.45, 1, 0.5)
                end
                if #self.sel.path == 0 then
                    for _, b in ipairs(self:reach(self.sel.from)) do
                        if not open[b] then
                            local bx, by = self:screenOf(b)
                            self:drawRect(bx + 2, by + 2, self.cell - 4, self.cell - 4, 0.38, 0.9, 0.12, 0.1)
                        end
                    end
                end
            else
                local seen = {}
                for _, m in ipairs(self:legal()) do
                    if not seen[m.from] then
                        seen[m.from] = true
                        local x, y = self:screenOf(m.from)
                        self:drawRectBorder(x + 1, y + 1, self.cell - 2, self.cell - 2, 0.7, 0.45, 1, 0.5)
                    end
                end
            end
        end
    end
    if self.promo then
        self:drawRect(self.bx, self.by, self.bs, self.bs, 0.45, 0, 0, 0)
        self:drawTextCentre(KG.T("IGUI_KnoxGamble_Chess_PromoteTo"), self.bx + self.bs / 2, self.by + self.bs / 2 - self.cell * 0.6 - self.hM - self:px(6), 1, 1, 1, 1, self.fontM)
        for k, promo in ipairs(PROMOS) do
            local px, py, s = self:promoRect(k)
            self:drawRect(px, py, s, s, 0.95, 0.9, 0.84, 0.7)
            self:drawRectBorder(px, py, s, s, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
            local t = tex(self:ui().piece(self:mySide() == "w" and promo or string.lower(promo)))
            if t then self:drawTextureScaled(t, px, py, s, s, 1, 1, 1, 1) end
        end
    end
    if self.showHelp then
        self:drawHelp()
    elseif self.view == "setup" then
        self:drawSetup()
    else
        self:drawGame()
    end
    -- the message ribbon
    self:drawRect(self.bx, self.ribbonY, self.width - 2 * self.bx, self.ribbonH, 1, 0.03, 0.02, 0.015)
    self:drawRectBorder(self.bx, self.ribbonY, self.width - 2 * self.bx, self.ribbonH, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    local text = self.notice or ""
    if st.phase == "playing" and not self.notice and self:isChess() and st.chess and st.chess.check and self:myTurn() then
        text = KG.T("IGUI_KnoxGamble_Chess_YouAreInCheck")
    elseif st.phase == "playing" and not self.notice then
        text = self:myTurn() and KG.T("IGUI_KnoxGamble_Checkers_YourMove") or (st.thinking and KG.T("IGUI_KnoxGamble_Checkers_TheComputerIsThinking") or KG.T("IGUI_KnoxGamble_Checkers_WaitingForYourOpponent"))
    end
    self:drawTextCentre(text, self.width / 2, self.ribbonY + (self.ribbonH - self.hM) / 2, 1, 1, 1, 1, self.fontM)
    if self.pauseReason and st.phase == "playing" then
        self:drawPause(self.pauseReason == "danger" and nil or KG.T("IGUI_KnoxGamble_Checkers_YouStoodUpSit"))
    end
end

function BW:chalk(text, x, y, colour, font, align)
    text = KG.text(text)
    colour = colour or CHALK
    if align == "centre" then self:drawTextCentre(text, x, y, colour[1], colour[2], colour[3], 1, font)
    elseif align == "right" then self:drawTextRight(text, x, y, colour[1], colour[2], colour[3], 1, font)
    else self:drawText(text, x, y, colour[1], colour[2], colour[3], 1, font) end
end

BW.wrap = KG.DartWindow.wrap

function BW:drawWallet(y)
    local st = self.st
    self:chalk(st.mode=="fun" and getText("IGUI_WinterHome0844_0ec21be721f2") or KG.T("IGUI_KnoxGamble_Common_CashOnYou", KG.money(st.cash or 0)), self.inX, y, CHALK_DIM, self.fontS)
    if (st.plaques or 0) > 0 then
        self:chalk(KG.T("IGUI_KnoxGamble_Slots_InPlaques", KG.money(st.plaques)), self.inX, y + self.hS + self:px(2), CHALK_DIM, self.fontS)
    end
end

function BW:drawSetup()
    local st = self.st
    local midX = self.inX + self.inW / 2
    local y = self.chY + self:px(20)
    self:chalk(KG.T(self:ui().play), midX, y, CHALK_YELLOW, self.fontL, "centre")
    y = y + self.hL + self:px(10)
    self:chalk(KG.T("IGUI_KnoxGamble_Checkers_PlayAgainst"), self.inX, y, CHALK_YELLOW, self.hand)
    y = self.oppDescY
    for i, line in ipairs(self:wrap(self:ui().oppText[st.opponent] or "", self.fontS, self.inW)) do
        if i > 3 then break end
        self:chalk(line, self.inX, y, CHALK_DIM, self.fontS)
        y = y + self.hS
    end
    for _, b in ipairs(self.oppBtns) do
        if b.internal == st.opponent and b:getIsVisible() then
            self:drawRectBorder(b.x - self:px(3), b.y - self:px(3), b.width + self:px(6), b.height + self:px(6), 1, CHALK[1], CHALK[2], CHALK[3])
        end
    end
    local foot = (self.height-self:px(72)) - self:px(8) - (self.hS + self:px(2)) * 4
    local names = {}
    for _, seat in ipairs(st.seats or {}) do
        local sideKey = self:ui().sideName[seat.side]
        table.insert(names, seat.name .. (sideKey and KG.T(sideKey) or "") .. (seat.ready and KG.T("IGUI_KnoxGamble_Checkers_Ready") or ""))
    end
    self:chalk(KG.T("IGUI_KnoxGamble_Checkers_AtTheTable", table.concat(names, "; ")), self.inX, foot, CHALK, self.fontS)
    self:chalk(KG.T("IGUI_MewrenCasino_NoSupplies"),self.inX,foot+self.hS+self:px(2),CHALK_DIM,self.fontS)
    self:drawWallet(foot + 2 * (self.hS + self:px(2)))
end

local function clock(ms)
    local s = math.max(0, math.ceil((ms or 0) / 1000))
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

function BW:drawGame()
    local st = self.st
    local midX = self.inX + self.inW / 2
    local y = self.chY + self:px(20)
    self:chalk(KG.T(self:ui().title), midX, y, CHALK_YELLOW, self.fontL, "centre")
    y = y + self.hL + self:px(2)
    local sub = st.mode=="fun" and getText("IGUI_WinterHome0844_e0c13f875d62") or KG.T("IGUI_KnoxGamble_Checkers_EachWinnerTakes", KG.money(st.stake), KG.money(st.stake * 2))
    self:chalk(sub, midX, y, CHALK_DIM, self.fontS, "centre")
    y = y + self.hS + self:px(10)
    self:drawRect(self.inX, y, self.inW, math.max(1, self:px(2)), 0.55, CHALK[1], CHALK[2], CHALK[3])
    y = y + self:px(12)
    local icon = self.hH
    for _, seat in ipairs(st.seats or {}) do
        local top = y
        local turn = st.phase == "playing" and st.turn == seat.side
        local t = tex(self:ui().icon[seat.side] or "Black")
        if t then self:drawTextureScaled(t, self.inX, y, icon, icon, 1, 1, 1, 1) end
        self:chalk(seat.name .. (seat.me and KG.T("IGUI_KnoxGamble_Common_YouTag") or ""), self.inX + icon + self:px(8), y, turn and CHALK or CHALK_DIM, self.hand)
        y = y + self.hH + self:px(4)
        local n = st.count or {}
        local left = seat.side == "b" and n.b or n.r
        local kings = seat.side == "b" and n.B or n.R
        local line = KG.T("IGUI_KnoxGamble_Checkers_PiecesKings", left or 0, kings or 0)
        if self:isChess() then
            line = (turn and st.chess and st.chess.check) and KG.T("IGUI_KnoxGamble_Chess_Check") or KG.T(self:ui().sideName[seat.side] or "")
        end
        if turn and st.timeLeft then line = line .. "   |   " .. clock(st.timeLeft - (getTimestampMs() - (self.stAt or getTimestampMs()))) end
        if turn and seat.cpu and st.thinking then line = KG.T("IGUI_KnoxGamble_Checkers_Thinking", line) end
        if seat.away then line = KG.T("IGUI_KnoxGamble_Checkers_AwayFromTheTable", line) end
        self:chalk(line, self.inX + icon + self:px(8), y, CHALK_DIM, self.fontS)
        y = y + self.hS + self:px(14)
        if turn then self:drawRectBorder(self.inX - self:px(8), top - self:px(4), self.inW + self:px(16), y - top - self:px(6), 0.5, CHALK_YELLOW[1], CHALK_YELLOW[2], CHALK_YELLOW[3]) end
    end
    if st.drawOffer and not st.drawOfferMine then
        self:chalk(KG.T("IGUI_KnoxGamble_Checkers_OffersDraw", st.drawOffer), self.inX, y, CHALK_YELLOW, self.fontS)
        y = y + self.hS + self:px(6)
    end
    if st.dangerPaused then self:chalk(KG.T("IGUI_KnoxGamble_Checkers_DangerTheClockIs"), self.inX, y, RED, self.fontS) end
    if st.phase == "over" and self.resultText then
        self:chalk(self.resultText, midX, self.changeBtn.y - self.hL - self:px(16), CHALK_YELLOW, self.fontL, "centre")
    elseif st.phase == "playing" then
        self:drawWallet(self.drawBtn.y - self:px(10) - (self.hS + self:px(2)) * 2)
    end
end

function BW:drawHelp()
    local x, w = self.bx, self.width - 2 * self.bx
    local top = self.by
    self:drawRect(x, top, w, self.bs, 0.96, 0.13, 0.17, 0.15)
    self:drawRectBorder(x, top, w, self.bs, 1, C.GOLD[1], C.GOLD[2], C.GOLD[3])
    local y = top + self:px(14)
    self:chalk(KG.T(self:ui().helpTitle), self.width / 2, y, CHALK_YELLOW, self.fontL, "centre")
    y = y + self.hL + self:px(10)
    local colW = (w - self:px(60)) / 2
    local cols = { x + self:px(20), x + self:px(40) + colW }
    local col, yy = 1, y
    for i, section in ipairs(self:ui().help) do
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
-- Opening it: right-click the Checker Board on a table
---------------------------------------------------------------------------

local BOARD_ITEM = "Base.CheckerBoard"
local PIECES = { checkers = { "Base.GamePieceRed", "Base.GamePieceBlack" }, chess = { "Base.ChessWhite", "Base.ChessBlack" } }

local function boardOn(square)
    return KG.gameTableSquare(square)
end


function C.openCheckers(player, square)
    C.pendingBoardSquare = square
    C.send("bg_open", { x = square:getX(), y = square:getY(), z = square:getZ(), game = "checkers" })
end

function C.openChess(player, square)
    C.pendingBoardSquare = square
    C.send("bg_open", { x = square:getX(), y = square:getY(), z = square:getZ(), game = "chess" })
end

function C.onBoardCommand(command, args)
    local player = getPlayer()
    if command == "bgState" then
        local win = C.bgWindow
        if not win and C.pendingBoardSquare then
            win = BW:new(C.pendingBoardSquare, C.uiScale())
            win:initialise()
            win:addToUIManager()
            C.center(win)
            C.bgWindow = win
        end
        if win then
            win.stAt = getTimestampMs()
            win:kgApply(args)
        end
    elseif command == "bgClosed" then
        if C.bgWindow then C.bgWindow:closeWindow("bgWindow") end
        if args.message and player then player:setHaloNote(args.message) end
    end
end

local previous = C.onRouletteCommand
function C.onRouletteCommand(command, args)
    if command == "bgState" or command == "bgClosed" then return C.onBoardCommand(command, args) end
    if previous then return previous(command, args) end
end

-- Table interactions are registered once by KnoxGamble_Client.
