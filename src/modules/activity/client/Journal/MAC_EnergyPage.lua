-- Daily activity page: milestone rail, action checklist and reward footer.
require "MewrenActivity/Journal/MAC_JournalKit"
if MAC_EnergyPage~=nil then return MAC_EnergyPage end
local Kit=MAC_JournalKit
local Journal=Kit.Journal
local Style=Kit.Style
local colors=Kit.colors
local art=Journal.art
local Client=MewrenActivityClient
MAC_EnergyPage=Journal.Base:derive("MAC_EnergyPage")
local Page=MAC_EnergyPage
local function tx(key) return getText("IGUI_MewrenActivity_"..key) end
local ACTION_ICONS={ONLINE_MINUTES="UI_Online",ZOMBIE_KILLS="UI_Kills",SIGN_IN="UI_Calendar",
    MARKET_TRANSACTION="UI_Coin",
    GUILD_CONTRIBUTION="UI_Coin",WORLD_BOSS="UI_Kills",AIRDROP="UI_Gift",FISHING_CONTEST="UI_Star"}

function Page:new(owner) return Journal.Base.new(self,owner) end
function Page:clear()
    for _,pane in ipairs({self.list,self.heading,self.document,self.reward,self.controls}) do
        if pane then pane:clearRichText();pane.draws={};pane.hits={} end
    end
end
function Page:stopDrag()
    for _,pane in ipairs({self.list,self.heading,self.document,self.reward,self.controls}) do
        if pane then pane:onMouseUpOutside() end
    end
end
function Page:request() Client.request() end
function Page:action(url)
    if type(url)~="string" then return end
    local points=url:match("^energy://select/(%d+)$")
    if points then
        Client.selectedMilestone=tonumber(points)
        self:rebuild();return
    end
    points=url:match("^energy://claim/(%d+)$")
    if points then Client.claimMilestone(tonumber(points));return end
    if url=="sign://claim" then Client.claimSign();return end
    if url=="activity://retry" then Client.retry() end
end
function Page:selectedMilestone(d)
    local milestones=d and d.milestones or {}
    local chosen
    for _,row in ipairs(milestones) do
        if Client.selectedMilestone and tonumber(row.points)==Client.selectedMilestone then chosen=row end
    end
    if chosen then return chosen end
    for _,row in ipairs(milestones) do
        if Client.milestoneReady(d,row) then return row end
    end
    local reached
    for _,row in ipairs(milestones) do
        if (tonumber(d and d.activity) or 0)>=(tonumber(row.points) or 0) then reached=row end
    end
    return reached or milestones[1]
end
function Page:drawActions(pane,d,y)
    local actions=d.actions or {}
    local done=0
    for _,row in ipairs(actions) do if row.done then done=done+1 end end
    y=Kit.section(pane,y,tx("Actions"),tostring(done).." / "..tostring(#actions),"Journal_Target")
    if #actions==0 then
        return Journal.lines(pane,tx("NoActions"),self:px(4),y+self:px(2),16,colors.TextWeak,
            pane.contentWidth-self:px(12))
    end
    for _,row in ipairs(actions) do
        local finished=row.done==true
        art(pane,ACTION_ICONS[row.type] or "Journal_Target",self:px(4),y+self:px(2),
            self:px(20),self:px(20),finished and .8 or 1)
        local labelW=pane.contentWidth-self:px(150)
        local endY=Journal.lines(pane,row.label or "",self:px(30),y,17,
            finished and colors.TextMuted or colors.Text,labelW)
        local value=tostring(row.current or 0).." / "..tostring(row.target or 0)
        local valueX=pane.contentWidth-Style.width(value,UIFont.Small,15*self.unit)-self:px(56)
        Journal.caption(pane,value,valueX,y+self:px(2),15,finished and colors.Success or colors.Action)
        Journal.caption(pane,"+"..tostring(row.points or 0),pane.contentWidth-
            Style.width("+"..tostring(row.points or 0),UIFont.Small,15*self.unit)-self:px(4),
            y+self:px(2),15,colors.TextMuted)
        y=math.max(endY,y+self:px(25))+self:px(4)
    end
    return y
end
function Page:rebuild()
    if not self.list then return end
    self.footerVisible=false
    self:clear()
    local d=Client.data
    local list,document=self.list,self.document
    local activity=tonumber(d and d.activity) or 0
    local target=tonumber(d and d.activityTarget) or 100
    local usable=d~=nil and not d.error and d.activityEnabled~=false
    local chosen=self:selectedMilestone(d)
    -- Rail: current score, the meter and one row per milestone.
    Kit.caption(list,tx("DailyActivity").."  "..tostring(activity).." / "..tostring(target),
        self:px(8),self:px(3),16,colors.Action,list.contentWidth-self:px(16))
    Kit.meter(list,self:px(8),self:px(30),list.contentWidth-self:px(16),self:px(9),
        target>0 and activity/target or 0,self.unit)
    local y=self:px(52)
    for _,row in ipairs(d and d.milestones or {}) do
        local points=tonumber(row.points) or 0
        local claimed=Client.milestoneClaimed(points)
        local ready=Client.milestoneReady(d,row)
        y=self:navRow(list,{y=y,title=row.label or tostring(points),count=tostring(points),
            icon=claimed and "Journal_Done" or (ready and "Journal_Gift" or "Journal_Idle"),
            selected=chosen~=nil and tonumber(chosen.points)==points,done=claimed,notice=ready,
            url="energy://select/"..points})
        y=y+self:px(6)
    end
    list.contentHeight=y+self:px(10)
    -- Reading column.
    self:drawHeader(tx("DailyActivity"),tx("ActivityLabel"),usable and {} or nil)
    local dy=0
    if not d then
        dy=Journal.lines(document,Client.loadingText(),0,dy,17,colors.TextMuted,document.contentWidth-self:px(8))
    elseif d.error then
        dy=Journal.lines(document,tx("ServerError"),0,dy,17,colors.Danger,document.contentWidth-self:px(8))
        Journal.button(document,"activity://retry",0,dy+self:px(10),self:px(160),self:px(38),tx("Retry"),false,false)
        dy=dy+self:px(58)
    elseif d.activityEnabled==false then
        dy=Journal.lines(document,tx("NotAvailable"),0,dy,17,colors.TextMuted,document.contentWidth-self:px(8))
    else
        dy=Kit.meter(document,0,dy,document.contentWidth-self:px(16),self:px(10),
            target>0 and activity/target or 0,self.unit)
        dy=dy+self:px(18)
        if chosen then
            local points=tonumber(chosen.points) or 0
            local claimed=Client.milestoneClaimed(points)
            local ready=Client.milestoneReady(d,chosen)
            local state=claimed and tx("Claimed") or (ready and tx("Ready") or tx("NotReached"))
            dy=Journal.lines(document,tx("Milestone").."  "..tostring(points).."  "..state,0,dy,17,
                ready and colors.Action or colors.Text,document.contentWidth-self:px(8))
            dy=dy+self:px(8)
        end
        dy=self:drawActions(document,d,dy)
        dy=dy+self:px(4)
    end
    if usable then
        self:drawRewards(Kit.rewardCards(chosen))
        local label,url
        if chosen and Client.milestoneClaimed(tonumber(chosen.points) or 0) then
            label,url=tx("Claimed"),nil
        elseif chosen and Client.milestoneReady(d,chosen) then
            label,url=tx("Claim"),"energy://claim/"..tostring(tonumber(chosen.points) or 0)
        else
            label,url=tx("NotReached"),nil
        end
        self:drawPrimary(label,url,url==nil)
    end
    document.contentHeight=dy+self:px(14)
    self.reward:setVisible(self.footerVisible)
    self.controls:setVisible(self.footerVisible)
    for _,pane in ipairs({list,document,self.reward,self.controls}) do
        pane.offset=math.min(pane.offset,pane:limit());pane:positionRichText()
    end
end
return Page
