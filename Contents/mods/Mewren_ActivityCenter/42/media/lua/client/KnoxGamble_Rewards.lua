if isServer() then return end
-- Knox Gamble: the Knox Rewards card (client side). Right-click a card to sign it or look at it;
-- right-click a gas station register to spend points on tickets. The server keeps the record.

require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tickets"
require "KnoxGamble/KG_Rewards"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "KnoxGamble_Client"
require "KnoxGamble_Tables"
require "KnoxGamble_Tickets"

local MemberCard = require "MewrenCasino/MemberCardView"
local KG = KnoxGamble
local C = KG.Client
local RW, TK = KG.Rewards, KG.Tickets

local CARD_W, CARD_H = 428, 270               -- the card on screen at scale 1 (art 856x540)
local BASE_W = 460
local TIER_COLOUR = { bronze = { 0.85, 0.55, 0.3 }, silver = { 0.82, 0.84, 0.88 }, gold = { 1, 0.82, 0.3 }, platinum = { 0.85, 0.93, 1 } }
local GAME_NAMES = { blackjack = "IGUI_KnoxGamble_Game_Blackjack", threecard = "IGUI_KnoxGamble_Game_ThreeCardPoker",
    roulette = "IGUI_KnoxGamble_Game_Roulette", slots = "IGUI_KnoxGamble_Game_SlotMachine" }

-- Second chance for this player, as the client last heard it (the server decides).
function C.losersNeeded(player)
    local st = C.rewards
    if st and st.hasCard and st.need then return st.need end
    return TK.secondChance                  -- (never the server's card scan: this runs while drawing)
end

local function tierById(id)
    for _, t in ipairs(RW.TIERS) do if t.id == id then return t end end
    return RW.TIERS[1]
end

KG.RewardsWindow = ISPanel:derive("KnoxGambleRewards")
local RWin = KG.RewardsWindow

function RWin:new(scale)
    local o = ISPanel:new(0, 0, math.floor(BASE_W * scale), 400)
    setmetatable(o, self)
    self.__index = self
    o.scale = scale
    o.moveWithMouse = true
    o.fontS, o.fontM, o.fontL = C.fontsFor(scale)
    local tm = getTextManager()
    o.hS, o.hM, o.hL = tm:getFontHeight(o.fontS), tm:getFontHeight(o.fontM), tm:getFontHeight(o.fontL)
    o.backgroundColor = { r = 0.05, g = 0.05, b = 0.06, a = 0.97 }
    o.borderColor = { r = C.GOLD[1], g = C.GOLD[2], b = C.GOLD[3], a = 1 }
    o.header = math.max(o.hM, o.hS + o:px(10)) + o:px(14)
    o.cardW, o.cardH = o:px(CARD_W), o:px(CARD_H)
    o.cardX, o.cardY = math.floor((o.width - o.cardW) / 2), o.header + o:px(10)
    o.infoY = o.cardY + o.cardH + o:px(12)
    o.btnH = o.hS + o:px(10)
    o.btnY = o.infoY + o.hM + o.hS * 9 + o:px(24)
    o:setHeight(o.btnY + o.btnH + o:px(12))
    return o
end

function RWin:px(n) return math.floor(n * self.scale + 0.5) end

function RWin:createChildren()
    ISPanel.createChildren(self)
    local b = ISButton:new(self.width - self:px(132), self.btnY, self:px(120), self.btnH, KG.T("IGUI_KnoxGamble_Ticket_Close"), self, RWin.onClose)
    b:initialise()
    b.font = self.fontS
    C.styleButton(b, { 0.9, 0.35, 0.3 })
    self:addChild(b)
end

function RWin:onClose()
    self:setVisible(false)
    self:removeFromUIManager()
    if C.rwWindow == self then C.rwWindow = nil end
end

function RWin:prerender()
    ISPanel.prerender(self)
    self:drawRect(0, 0, self.width, self.header, 0.6, 0.12, 0.1, 0.04)
    self:drawText(KG.T("IGUI_KnoxGamble_Rewards_Title"), self:px(12), math.floor((self.header - self.hM) / 2), C.GOLD[1], C.GOLD[2], C.GOLD[3], 1, self.fontM)
    local st = C.rewards
    local tier = st and tierById(st.tier)
    MemberCard.draw(self,self.cardX,self.cardY,self.cardW,self.cardH,st and {
        tierLabel=KG.T(tier.name),tier=tier.id,points=st.points,owner=self.ownerName,
    },self.fontS,self.fontM,self.fontL)
    if not st then return end
    local colour = TIER_COLOUR[tier.id] or C.GOLD
    -- below the card: progress, perks, record
    local x, y = self:px(16), self.infoY
    local function line(text, c, font)
        c = c or { 0.9, 0.9, 0.9 }
        self:drawText(text, x, y, c[1], c[2], c[3], 1, font or self.fontS)
        y = y + (font == self.fontM and self.hM or self.hS)
    end
    if st.enabled == false then line(KG.T("IGUI_KnoxGamble_Rewards_OffHere"), { 1, 0.5, 0.4 }, self.fontM) end
    if st.nextAt then
        local nextTier = tierById(st.nextTier)
        line(KG.T("IGUI_KnoxGamble_Rewards_Progress", KG.money(st.bet or 0), KG.money(st.nextAt), KG.T(nextTier.name)), colour, self.fontM)
        local bw, bh = self.width - self:px(32), self:px(8)
        local frac = math.max(0, math.min(1, (st.bet or 0) / st.nextAt))
        self:drawRect(x, y + self:px(2), bw, bh, 1, 0.15, 0.15, 0.15)
        self:drawRect(x, y + self:px(2), bw * frac, bh, 1, colour[1], colour[2], colour[3])
        y = y + bh + self:px(6)
    else
        line(KG.T("IGUI_KnoxGamble_Rewards_TopTier", KG.money(st.bet or 0)), colour, self.fontM)
    end
    line(KG.T("IGUI_KnoxGamble_Rewards_Perks", tostring(st.need or 0), tostring(st.bonus or 0)), { 0.75, 0.9, 0.75 })
    line(KG.T("IGUI_KnoxGamble_Rewards_HowPoints", KG.money(st.pointsPer or 10)))
    line(KG.T("IGUI_KnoxGamble_Rewards_Plays", tostring(st.plays or 0), tostring(st.jackpots or 0)))
    for _, game in ipairs({ "blackjack", "threecard", "roulette", "slots" }) do
        local best = st.best and st.best[game]
        if best and best > 0 then line(KG.T("IGUI_KnoxGamble_Rewards_Best", KG.T(GAME_NAMES[game]), KG.money(best))) end
    end
    if (st.ticketWins or 0) > 0 then line(KG.T("IGUI_KnoxGamble_Rewards_Tickets", tostring(st.ticketWins), KG.money(st.ticketBest or 0))) end
    if not st.hasCard then line(KG.T("IGUI_KnoxGamble_Rewards_CarryIt"), { 1, 0.75, 0.4 }) end
    if self.message then line(self.message, { 1, 1, 1 }) end
end

function C.openRewards(player, item)
    if not C.rwWindow then
        local win = RWin:new(C.uiScale())
        win:initialise()
        win:addToUIManager()
        C.center(win)
        C.rwWindow = win
    end
    C.rwWindow.ownerName = item and item:getModData().kgOwnerName or (player and player:getUsername())
    C.send("rw_state")
end

function C.onRewardsCommand(command,args)
 if command=="rwState" then C.rewards=args;if C.rwWindow then C.rwWindow.ownerName=args.ownerName or C.rwWindow.ownerName end end
end
local function register(player,item)
 MewrenCasinoClient.service("registerCard",{itemId=item:getID()})
end
Events.OnFillInventoryObjectContextMenu.Add(function(playerNum,context,items)
 local ok,actual=pcall(ISInventoryPane.getActualItems,items);if not ok or not actual then return end
 local p=getSpecificPlayer(playerNum);if not p then return end
 for _,item in ipairs(actual) do
  if item:getFullType()==RW.ITEM then
   local md=item:getModData();local owner=md.mcOwner
   if not owner then context:addOption(getText("IGUI_MewrenCasino_CardRegister"),p,register,item)
   elseif owner==MewrenCasinoClient.state.sid or md.kgOwnerName==p:getUsername() then
    context:addOption(getText("IGUI_MewrenCasino_CardInspect"),p,C.openRewards,item)
   else
    local option=context:addOption(getText("IGUI_KnoxGamble_Rewards_SignedBy",tostring(md.kgOwnerName or owner)));option.notAvailable=true
   end
   return
  end
 end
end)
