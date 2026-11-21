-- Boss rank payout confirmation. Presentation ONLY; both currencies
-- have already been credited by the authoritative server before this opens.
require "ISUI/ISPanel"
require "ISUI/ISButton"
local C=require "WHWE_Config"
local RewardPopup={}
local Window=ISPanel:derive("WHWE_RewardPopupWindow")
local queue,active,seen={},nil,{}
local ASSET_ROOT="media/textures/WinterHomeGrowth/Gunsmith/"
local assets={
    coins=ASSET_ROOT.."Journal_Coin.png",
    pages=ASSET_ROOT.."Symbols/pages.png",
}
local function tr(key,...)
    return getText("IGUI_WHWE_"..key,...)
end
local function safeInt(value)
    local n=tonumber(value)
    if not n or n~=n or n<0 or n==math.huge then return 0 end
    return math.floor(n)
end

function Window:new(data)
    local core=getCore()
    local width,height=460,286
    local x=math.floor((core:getScreenWidth()-width)/2)
    local y=math.floor((core:getScreenHeight()-height)/2)
    local o=ISPanel.new(self,x,y,width,height)
    o.data=data
    o.background=false
    o.moveWithMouse=true
    return o
end

function Window:initialise()
    ISPanel.initialise(self)
    local b=ISButton:new(160,232,140,34,tr("BossPopupConfirm"),self,Window.onConfirm)
    b:initialise()
    b:instantiate()
    b.backgroundColor={r=0.28,g=0.34,b=0.22,a=0.98}
    b.borderColor={r=0.73,g=0.69,b=0.48,a=1}
    self:addChild(b)
    self.confirmButton=b
end

function Window:prerender()
    self:drawRect(0,0,self.width,self.height,0.96,0.065,0.075,0.085)
    self:drawRectBorder(0,0,self.width,self.height,0.95,0.63,0.57,0.39)
    self:drawRect(8,8,self.width-16,53,0.65,0.18,0.20,0.19)
    self:drawTextCentre(tr("BossPopupTitle"),self.width/2,17,0.98,0.88,0.64,1,UIFont.Large)
    local subtitle=tr(self.data.trial and "BossPopupTrialRank" or "BossPopupRank",
        tostring(safeInt(self.data.rank)))
    self:drawTextCentre(subtitle,self.width/2,67,0.80,0.84,0.84,1,UIFont.Small)
    local boxes={
        {x=20,key="BossPopupCoins",icon=assets.coins,count=self.data.coins},
        {x=239,key="BossPopupPages",icon=assets.pages,count=self.data.pages},
    }
    for _,entry in ipairs(boxes) do
        self:drawRect(entry.x,98,201,109,0.77,0.14,0.16,0.17)
        self:drawRectBorder(entry.x,98,201,109,0.82,0.49,0.47,0.36)
        local texture=getTexture(entry.icon)
        if texture then
            self:drawTextureScaled(texture,entry.x+13,119,52,52,1,1,1,1)
        else
            -- Missing art must never prevent confirming already-granted prizes.
            self:drawRect(entry.x+13,119,52,52,1,0.28,0.32,0.30)
        end
        self:drawText(tr(entry.key),entry.x+76,116,0.82,0.83,0.78,1,UIFont.Small)
        self:drawText("x "..tostring(safeInt(entry.count)),entry.x+76,144,
            1,0.89,0.57,1,UIFont.Medium)
    end
    self:drawTextCentre(tr("BossPopupCredited"),self.width/2,213,
        0.66,0.72,0.68,1,UIFont.Small)
end

local showNext
function Window:onConfirm()
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if player and self.data and self.data.id then
        if isClient and isClient() then
            if sendClientCommand then
                sendClientCommand(player,C.module,"AckBossReward",{id=self.data.id})
            end
        elseif WHWE_Server and WHWE_Server.adminAction then
            WHWE_Server.adminAction(player,"AckBossReward",{id=self.data.id},true)
        end
    end
    self:removeFromUIManager()
    active=nil
    showNext()
end

showNext=function()
    if active or #queue==0 then return end
    local data=table.remove(queue,1)
    active=Window:new(data)
    active:initialise()
    active:instantiate()
    active:addToUIManager()
    if active.bringToTop then active:bringToTop() end
end

function RewardPopup.show(data)
    if type(data)~="table" or type(data.id)~="string"
        or safeInt(data.coins)<1 or safeInt(data.pages)<1 then return end
    if seen[data.id] then return end
    seen[data.id]=true
    queue[#queue+1]={
        id=data.id,rank=safeInt(data.rank),coins=safeInt(data.coins),
        pages=safeInt(data.pages),trial=data.trial==true
    }
    showNext()
end

function RewardPopup.reset()
    if active then active:removeFromUIManager();active=nil end
    queue,seen={},{}
end
return RewardPopup
