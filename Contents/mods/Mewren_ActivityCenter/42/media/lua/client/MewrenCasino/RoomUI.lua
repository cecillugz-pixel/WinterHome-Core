-- Shared transport/status presenter. Each game retains its own layout and rule controls.
if isServer() then return end
require "KnoxGamble_Tables"
require "KnoxGamble_Roulette"
require "KnoxGamble_Board"
require "KnoxGamble_Darts"
require "KnoxGamble_Craps"
require "KnoxGamble_Mahjong"
local KG=KnoxGamble
local C=KG.Client
if C.roomUIBound then return C end
C.roomUIBound=true
local states={}
function C.receiveRoom(command,args)
    local game=string.sub(command,1,2)
    if args.room then states[game]=args.room end
    if string.sub(command,-6)=="Closed" then states[game]=nil end
end
function C.roomArgs(command,args)
    local room=states[string.sub(command,1,2)]
    if room then args.roomEpoch=room.epoch;args.roomRound=room.round;args.roomRevision=room.revision;args.roomAction=room.action end
end
-- Truncate complete characters in both PZ's UTF-16 string implementation and Lua UTF-8.
local function fit(text,font,width)
    local tm=getTextManager();if tm:MeasureStringX(font,text)<=width then return text end
    local parts={};local i=1
    while i<=#text do
        local c=string.byte(text,i);local n=1
        if c and c>=194 and c<=244 then
            local size=c<224 and 2 or (c<240 and 3 or 4);local valid=true
            for k=1,size-1 do local b=string.byte(text,i+k);if not b or b<128 or b>191 then valid=false end end
            if valid then n=size end
        end
        parts[#parts+1]=string.sub(text,i,i+n-1);i=i+n
    end
    local out="";for _,p in ipairs(parts) do if tm:MeasureStringX(font,out..p..getText("IGUI_MewrenActivity_Ellipsis"))>width then break end;out=out..p end
    return out..getText("IGUI_MewrenActivity_Ellipsis")
end
C.roomFit=fit
local function bind(class,game,refresh)
    local create,update,render=class.createChildren,class[refresh],class.render
    class.createChildren=function(self,...)
        create(self,...)
        local pad=self:px(10);local h=(self.hS or 16)+self:px(10)
        self.roomFooterY=self.height+pad
        self:setHeight(self.roomFooterY+h+pad)
        if game=="pk" or game=="mj" then
            local b=ISButton:new(self.width-self:px(140)-pad,self.roomFooterY,self:px(140),h,getText("IGUI_KnoxGamble_Craps_Ready"),self,function()
                C.send(game.."_ready",{})
            end)
            b.font=self.fontS;b:initialise();C.styleButton(b,C.GOLD);self:addChild(b);self.roomReadyBtn=b
        end
        if self[refresh] then self[refresh](self) end
    end
    class[refresh]=function(self,...)
        update(self,...)
        local room=states[game]
        if self.roomReadyBtn then
            self.roomReadyBtn:setVisible(room and room.canReady==true and not room.queued or false)
            self.roomReadyBtn:setEnable(not self.pauseReason)
            self.roomReadyBtn:setTitle(room and room.ready and getText("IGUI_WinterHome0844_cf98b1208cf1") or (room and room.solo and getText("IGUI_KnoxGamble_Checkers_Start") or getText("IGUI_KnoxGamble_Craps_Ready")))
        end
    end
    class.render=function(self,...)
        render(self,...)
        local room=states[game];if not room or not self.roomFooterY then return end
        local labels={}
        for _,p in ipairs(room.players or {}) do labels[#labels+1]=p.name..(p.queued and getText("IGUI_WinterHome0844_be77a935a4dc") or (p.ready and getText("IGUI_WinterHome0844_69e053ff8953") or "")) end
        local width=self.width-self:px((game=="pk" or game=="mj") and 170 or 20)
        local mode=room.mode=="fun" and getText("IGUI_WinterHome0844_dbf93396a8d9") or getText("IGUI_WinterHome0844_fbc9296a5396")
        if room.buyInRequired then mode=mode..getText("IGUI_WinterHome0844_35058dbb8da8")..tostring(room.buyInRequired) end
        self:drawText(fit(mode.."  "..table.concat(labels,"  "),self.fontS,width),self:px(10),self.roomFooterY+self:px(4),0.85,0.7,0.32,1,self.fontS)
    end
end
-- Blackjack keeps the original centre/left/right card positions; real seats use side-card widgets.
local W=KG.BlackjackWindow
local oldRefresh=W.refreshButtons
function W:refreshButtons()
    oldRefresh(self)
    if not self.dealBtn then return end
    local g=self.game;local busy=g.phase=="player";local ready=g.ready==true;local queued=g.waitingNext==true
    self.dealBtn:setTitle(ready and getText("IGUI_WinterHome0844_cf98b1208cf1") or ((g.playerCount or 1)==1 and getText("IGUI_KnoxGamble_Checkers_Start") or getText("IGUI_KnoxGamble_Craps_Ready")))
    self.dealBtn:setVisible(not busy and not queued)
    self.betBox:setVisible(not busy and not ready and not queued)
    self.allInBtn:setVisible(not busy and not ready and not queued)
    for _,b in ipairs(self.chipBtns) do b:setVisible(not busy and not ready and not queued) end
    local enabled=busy and g.yourTurn==true and not self.pauseReason and not g.paused
    self.hitBtn:setVisible(busy and not queued);self.standBtn:setVisible(busy and not queued)
    self.hitBtn:setEnable(enabled);self.standBtn:setEnable(enabled)
    self.doubleBtn:setVisible(enabled and g.canDouble==true);self.doubleBtn:setEnable(enabled)
end
function W:onDeal()
    if self.game.ready then C.send("bj_unready") else C.send("bj_ready",{bet=self:currentBet()}) end
end
function W:onLeave() C.confirm(self,getText("IGUI_WinterHome0844_c49a2f784011"),function()C.send("bj_leave")end) end
-- Three-card tables retain their own ante/Pair Plus/action controls.
local T=KG.ThreeCardWindow
local oldThree=T.kgRefresh
function T:kgRefresh()
    oldThree(self)
    if not self.dealBtn then return end
    local g=self.game;local busy=g.phase=="decide";local ready=g.ready==true;local queued=g.waitingNext==true
    self.dealBtn:setTitle(ready and getText("IGUI_WinterHome0844_cf98b1208cf1") or ((g.playerCount or 1)==1 and getText("IGUI_KnoxGamble_Checkers_Start") or getText("IGUI_KnoxGamble_Craps_Ready")));self.dealBtn:setVisible(not busy and not queued)
    self.anteBox:setVisible(not busy and not ready and not queued);self.ppBox:setVisible(not busy and not ready and not queued)
    for _,b in ipairs(self.chips) do b:setVisible(not busy and not ready and not queued) end
    self.playBtn:setVisible(busy and not queued);self.foldBtn:setVisible(busy and not queued)
    local enabled=g.yourTurn==true and not self.pauseReason and not g.paused
    self.playBtn:setEnable(enabled);self.foldBtn:setEnable(enabled)
end
function T:onDeal()
    if self.game.ready then C.send("tc_unready") else C.send("tc_ready",{ante=self:boxValue(self.anteBox,10),pairPlus=self:boxValue(self.ppBox,0)}) end
end
function T:onLeave() C.confirm(self,getText("IGUI_WinterHome0844_2e044ca7ff9b"),function()C.send("tc_leave")end) end
-- Three-card peers are shown without exposing their hidden hands.
local trender=T.render
function T:render(...)
    trender(self,...)
    for i,s in ipairs(self.game.seats or {}) do
        local y=self.dealerY+self.cardH+self:px(18)+(i-1)*(self.hS+self:px(4))
        self:drawText(fit(s.name..(s.ready and getText("IGUI_WinterHome0844_693bcb902eb3") or ""),self.fontS,self.feltW-self:px(80)),self.feltX+self:px(40),y,0.85,0.7,0.32,1,self.fontS)
    end
end
bind(KG.BlackjackWindow,"bj","refreshButtons")
bind(KG.ThreeCardWindow,"tc","kgRefresh")
bind(KG.PokerWindow,"pk","kgRefresh")
bind(KG.MahjongWindow,"mj","refresh")
bind(KG.BoardWindow,"bg","kgRefresh")
bind(KG.DartWindow,"dt","kgRefresh")
bind(KG.RouletteWindow,"rl","kgRefresh")
bind(KG.CrapsWindow,"cr","refresh")
return C
