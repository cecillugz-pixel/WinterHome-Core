-- Sign-in page of the activity center, painted by the task-journal widgets.
-- The month calendar, the selected day reward and the claim control reuse the
-- same frames, buttons and glyphs as the daily task journal.
require "MewrenActivity/Journal/MAC_JournalKit"
if MAC_SignPage~=nil then return MAC_SignPage end
local Kit=MAC_JournalKit
local Journal=Kit.Journal
local Style=Kit.Style
local colors=Kit.colors
local art=Journal.art
local Client=MewrenActivityClient
MAC_SignPage=Journal.Base:derive("MAC_SignPage")
local Page=MAC_SignPage
local function tx(key) return getText("IGUI_MewrenActivity_"..key) end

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
    local day=url:match("^sign://select/(%d+)$")
    if day then
        Client.selectedDay=tonumber(day)
        self:rebuild();return
    end
    if url=="sign://claim" then Client.claimSign();return end
    if url=="activity://retry" then Client.retry() end
end
-- Seven columns of day plates; claimed/ready/locked share the journal glyphs.
function Page:drawGrid(pane,top,selected,count,d)
    local gap=self:px(5)
    local cell=math.floor((pane.contentWidth-gap*6)/7)
    local h=math.max(self:px(36),math.floor(cell*.96))
    for index=1,28 do
        local col=(index-1)%7;local row=math.floor((index-1)/7)
        local x=col*(cell+gap);local y=top+row*(h+gap)
        local claimed=index<=count
        local ready=Client.signReady(d,index)
        local special=index%7==0
        local chosen=index==selected
        local url="sign://select/"..index
        pane.draws[#pane.draws+1]={kind="button",x=x,y=y,w=cell,h=h,selected=chosen,url=url}
        Journal.hit(pane,url,x,y,cell,h)
        Kit.caption(pane,string.format("%02d",index),x+self:px(5),y+self:px(3),15,
            chosen and colors.Action or (claimed and colors.TextMuted or colors.Text))
        local icon=claimed and "Journal_Done"
            or ((ready or special) and "Journal_Gift" or "Journal_Lock")
        local size=self:px(15)
        art(pane,icon,x+cell-size-self:px(4),y+h-size-self:px(3),size,size,
            (claimed or ready or special) and 1 or .55)
    end
    return top+4*(h+gap)
end
function Page:drawLegend(pane,y)
    local rows={{"Journal_Done",tx("Claimed"),colors.TextMuted},
        {"Journal_Gift",tx("Ready"),colors.Action},
        {"Journal_Lock",tx("NotAvailable"),colors.TextWeak}}
    for _,row in ipairs(rows) do
        art(pane,row[1],self:px(9),y,self:px(14),self:px(14),.9)
        Kit.caption(pane,row[2],self:px(29),y-self:px(2),14,row[3],pane.contentWidth-self:px(38))
        y=y+self:px(20)
    end
    return y
end
function Page:rebuild()
    if not self.list then return end
    self.footerVisible=false
    self:clear()
    local d=Client.data
    local list,document=self.list,self.document
    local count=math.max(0,math.min(28,tonumber(d and d.days) or 0))
    local day=Client.signDay()
    local ready=Client.signReady(d,day)
    local reward=d and d.signRewards and d.signRewards[day] or nil
    -- Rail: month progress, the 28 plates and the state legend.
    Kit.caption(list,tx("MonthSign").."  "..tostring(count).." / 28",
        self:px(8),self:px(3),16,colors.Action,list.contentWidth-self:px(16))
    local listY=self:drawLegend(list,self:drawGrid(list,self:px(34),day,count,d)+self:px(8))
    list.contentHeight=listY+self:px(10)
    -- Reading column.
    local usable=d~=nil and not d.error and d.signEnabled~=false
    self:drawHeader(tx("DayPrize")..tostring(day)..tx("DaySuffix"),tx("SignCalendar"),usable and {} or nil)
    local y=0
    if not d then
        y=Journal.lines(document,Client.loadingText(),0,y,17,colors.TextMuted,document.contentWidth-self:px(8))
    elseif d.error then
        y=Journal.lines(document,tx("ServerError"),0,y,17,colors.Danger,document.contentWidth-self:px(8))
        Journal.button(document,"activity://retry",0,y+self:px(10),self:px(160),self:px(38),tx("Retry"),false,false)
        y=y+self:px(58)
    elseif d.signEnabled==false then
        y=Journal.lines(document,tx("NotAvailable"),0,y,17,colors.TextMuted,document.contentWidth-self:px(8))
    else
        y=Kit.section(document,y,tx("Reward"),tostring(count).." / 28","Journal_Gift")
        local state=day<=count and tx("Claimed") or (ready and tx("Ready") or tx("NotAvailable"))
        y=Journal.lines(document,tx("DayPrize")..tostring(day)..tx("DaySuffix").."  "..state,0,y+self:px(2),17,
            ready and colors.Action or colors.Text, document.contentWidth-self:px(8))
        y=Kit.section(document,y+self:px(6),tx("SignSpecial"),nil,"Journal_Sigil")
        for index=1,28 do
            if index%7==0 then
                local row=d.signRewards and d.signRewards[index]
                local text=tostring(index).."  "..((row and row.label) or tx("NoReward"))
                Journal.lines(document,text,self:px(4),y,16,
                    index<=count and colors.Success or colors.Text,
                    document.contentWidth-self:px(12))
                y=y+self:px(21)
            end
        end
        y=y+self:px(4)
    end
    if usable then
        self:drawRewards(Kit.rewardCards(reward))
        local label,url
        if ready then label,url=tx("ClaimSign"),"sign://claim"
        elseif day<=count then label,url=tx("Claimed"),nil
        else label,url=tx("NotAvailable"),nil end
        self:drawPrimary(label,url,url==nil)
    end
    document.contentHeight=y+self:px(14)
    self.reward:setVisible(self.footerVisible)
    self.controls:setVisible(self.footerVisible)
    for _,pane in ipairs({list,document,self.reward,self.controls}) do
        pane.offset=math.min(pane.offset,pane:limit());pane:positionRichText()
    end
end
return Page
