-- Shared task journal visuals. Protocols and reward rules stay in each client.
require "MewrenActivity/Events/MACE_Client"
local Theme=MewrenActivityClient.UITheme
local UI=MACE_Client.UI
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local RichDocument=require "MewrenNotice/MNC_RichDocument"
local colors=Style.colors
local J={}
local function art(pane,name,x,y,w,h,alpha)
    pane.draws[#pane.draws+1]={kind="image",texture=name,x=x,y=y,w=w,h=h,alpha=alpha or 1}
end
local function ink(pane,value,x,y,font,color)
    pane.draws[#pane.draws+1]={kind="text",text=tostring(value or ""),x=x,y=y,
        font=font or UIFont.Small,h=42,size=(font==UIFont.Large and 34 or (font==UIFont.Medium and 20 or 17))*(pane.unit or 1),color=UI.rgba(color or colors.Text)}
end
local function inkShadow(pane,value,x,y,font,color)
    ink(pane,value,x,y,font,color)
    pane.draws[#pane.draws].shadow=true
end
local function caption(pane,value,x,y,size,color,width,font)
    font=font or UIFont.Small;size=size*(pane.unit or 1)
    if width then value=Style.fit(value,font,size,width) end
    inkShadow(pane,value,x,y,font,color)
    local d=pane.draws[#pane.draws];d.size=size;d.h=size+3
end
local function lines(pane,value,x,y,size,color,width,font)
    font=font or UIFont.Small
    local unit=pane.unit or 1;local step=math.ceil((size+6)*unit)
    for _,line in ipairs(Style.wrap(value,font,size*unit,width))do
        caption(pane,line,x,y,size,color,nil,font);y=y+step
    end
    return y
end
local function rich(pane,value,y,width)
    if not value or value:match("^%s*$") then return y end
    local doc=RichDocument:new(pane,0,0,width or pane.contentWidth or pane.width-18,pane.height,{
        viewportHeight=pane.height,inset=0,topMargin=0,
        feedback=function(message)pane.feedback=message end,
        activate=function(url)
            if url:match("^mainline://") or url:match("^task://") then pane.activate(url);return true end
            return false
        end})
    doc.logicalY=y;doc:setText(value);pane.documents[#pane.documents+1]=doc
    return y+doc.height+8
end
-- The same click/drag protocol as MACE_Scroll, with journal-only art and fonts.
local JournalScroll=MACE_Scroll:derive("MAC_JournalScroll")
function JournalScroll:hit(x,y)
    local right=self.contentWidth or self.width
    if x<0 or x>right or y<0 or y>self.height then return nil end
    for _,target in ipairs(self.hits)do
        if x>=target.x1 and x<=target.x2 and y+self.offset>=target.y1 and y+self.offset<=target.y2 then return target.url end
    end
end
function JournalScroll:prerender()
    ISPanel.prerender(self)
    self.offset=math.max(0,math.min(self.offset,self:limit()));self:positionRichText()
    self:setStencilRect(0,0,self.contentWidth or self.width,self.height)
    local hover=self:isMouseOver() and self:hit(self:getMouseX(),self:getMouseY()) or nil
    for _,d in ipairs(self.draws)do
        local y=d.y-self.offset
        if y+(d.h or 24)>=0 and y<=self.height then
            local c=d.color or {1,1,1,1}
            if d.kind=="image" then Theme.DrawTexture(self,d.texture,d.x,y,d.w,d.h,d.alpha)
            elseif d.kind=="rect" then self:drawRect(d.x,y,d.w,d.h,c[4],c[1],c[2],c[3])
            elseif d.kind=="border" then self:drawRectBorder(d.x,y,d.w,d.h,c[4],c[1],c[2],c[3])
            elseif d.kind=="posterFrame" then
                -- Shared carousel poster-frame nine-slice, clipped with scroll.
                Style.skin(self,"PosterFrame",d.x,y,d.w,d.h,
                    math.max(1,math.floor(11*(self.unit or 1)+.5)),d.alpha or .83)
            elseif d.kind=="text" then Style.text(self,d.text,d.x,y,d.font,{r=c[1],g=c[2],b=c[3],a=c[4]},d.size,d.shadow)
            elseif d.kind=="nav" then Style.nav(self,d,y,hover and hover==d.url,self.pressed and self.pressed==d.url)
            elseif d.kind=="button" then Style.button(self,d.x,y,d.w,d.h,hover and hover==d.url,self.pressed and self.pressed==d.url,d.disabled,d.selected)
            elseif d.kind=="arrow" then Style.arrow(self,d.x,y,d.w,d.expanded,d.locked)
            elseif d.kind=="rewardIcon" then Style.rewardIcon(self,d,y)
            elseif d.kind=="reward_notification" then Theme.DrawNotificationDot(self,d.x,y,d.w)
            elseif d.kind=="rule" then Style.rule(self,d.x,y,d.w,d.alpha) end
        end
    end
    self:clearStencilRect()
    Style.scrollbar(self,self:isMouseOver() and self:getMouseX()>=self.width-14)
end
local function hit(pane,url,x,y,w,h)
    pane.hits[#pane.hits+1]={url=url,x1=x,y1=y,x2=x+w,y2=y+h}
end
local function rule(pane,y,w)
    pane.draws[#pane.draws+1]={kind="rule",x=0,y=y,w=w,h=3,alpha=.58}
end
local function button(pane,url,x,y,w,h,label,disabled,selected)
    pane.draws[#pane.draws+1]={kind="button",x=x,y=y,w=w,h=h,url=not disabled and url or nil,disabled=disabled,selected=selected}
    local size=(pane.isPrimary and 19 or 16)*(pane.unit or 1)
    local iconSpace=pane.isPrimary and 31*(pane.unit or 1) or 0
    label=Style.fit(label,UIFont.Medium,size,w-iconSpace-20*(pane.unit or 1))
    local start=x+(w-Style.width(label,UIFont.Medium,size)-iconSpace)/2
    if pane.isPrimary then
        art(pane,disabled and "Journal_Gift" or (pane.primaryIcon or "Journal_TargetDark"),start,y+(h-24*(pane.unit or 1))/2,
            24*(pane.unit or 1),24*(pane.unit or 1),disabled and .45 or 1)
    end
    caption(pane,label,start+iconSpace,y+(h-size)/2,pane.isPrimary and 19 or 16,
        disabled and colors.TextMuted or (selected and colors.Action or colors.Black),nil,UIFont.Medium)
    pane.draws[#pane.draws].shadow=disabled or selected
    if url and not disabled then hit(pane,url,x,y,w,h) end
end
local Base=ISPanel:derive("MAC_TaskJournalView")
function Base:new(owner)
    local o=ISPanel.new(self,owner:px(16),owner:contentY(181),owner:sz(1208),owner:sz(559))
    o.owner=owner;o.background=false;o.border=false;o.selected=nil;o.message=""
    return o
end
function Base:px(value)return Style.px(value,self.unit)end
function Base:createChildren()
    if self.childrenReady then return end
    self.childrenReady=true;ISPanel.createChildren(self)
    self.unit=Style.unit(self.owner);self.layout=Style.layout(self.width,self.height,self.unit)
    if self.configureLayout then self:configureLayout(self.layout) end
    local m=self.layout
    self.rail=m.rail;self.rightX=m.rightX;self.rightWidth=m.rightWidth;self.footerHeight=m.footerHeight
    self.list=JournalScroll:new(m.listPad,m.topPad,self.rail-m.listPad*2,self.height-m.topPad*2)
    self.heading=JournalScroll:new(self.rightX+m.pad,m.topPad,self.rightWidth-m.pad*2,self:px(89))
    self.document=JournalScroll:new(self.heading.x,self:px(113),self.heading.width,self:px(300))
    self.controls=JournalScroll:new(self.rightX+self.rightWidth-m.pad-m.actionWidth,
        m.footerY+m.footerContentY-self:px(8),m.actionWidth,m.rewardHeight)
    self.controls.isPrimary=true
    self.reward=JournalScroll:new(self.rightX+m.pad,m.footerY+m.footerContentY,
        self.controls.x-self:px(16)-self.rightX-m.pad,m.rewardHeight)
    for _,pane in ipairs({self.list,self.heading,self.document,self.reward,self.controls})do
        pane.unit=self.unit
        pane.contentWidth=pane.width-(pane==self.controls and 0 or m.scrollGutter)
        pane:initialise();pane:instantiate();pane:setWantMouseEvents(true);self:addChild(pane)
        pane.activate=function(url)self:action(url)end
        pane.onMouseWheel=function(scroll,delta)
            scroll.offset=math.max(0,math.min(scroll:limit(),scroll.offset+delta*self:px(48)))
            return true
        end
    end
    self:rebuild()
end
function Base:navRow(pane,opts)
    local y=opts.y;local h=self:px(opts.chapter and 50 or 41);local w=pane.contentWidth
    local x=opts.chapter and 0 or self:px(opts.branch and 26 or 18)
    local selected=opts.selected and not opts.locked
    pane.draws[#pane.draws+1]={kind="nav",x=x,y=y,w=w-x,h=h,selected=selected,active=opts.chapter and opts.active,url=opts.url}
    if opts.chapter then pane.draws[#pane.draws+1]={kind="arrow",x=self:px(8),y=y+self:px(19),w=self:px(11),h=self:px(11),expanded=opts.expanded,locked=opts.locked} end
    local iconX=opts.chapter and self:px(32) or x+self:px(22)
    local name=opts.icon or (opts.locked and opts.chapter) and "Journal_Lock" or (opts.done and "Journal_Done"
        or ((selected or (opts.chapter and opts.active)) and "Journal_Current" or "Journal_Idle"))
    local iconSize=self:px(opts.chapter and 26 or 22)
    art(pane,name,iconX,y+math.floor((h-iconSize)/2),iconSize,iconSize,opts.locked and .65 or 1)
    local color=opts.locked and colors.TextWeak or ((selected or opts.active) and colors.Action or (opts.done and colors.TextMuted or colors.Text))
    local labelX=iconX+self:px(36)
    local count=opts.count
    local reserve=count and Style.width(count,UIFont.Small,16*self.unit)+self:px(9) or self:px(opts.notice and 22 or 5)
    caption(pane,opts.title,labelX,y+self:px(opts.chapter and 15 or 11),opts.chapter and 18 or 17,color,w-labelX-reserve)
    if count then caption(pane,count,w-reserve,y+self:px(16),16,opts.active and colors.Action or colors.TextMuted) end
    if opts.notice then pane.draws[#pane.draws+1]={kind="reward_notification",x=w-self:px(14),y=y+self:px(5),w=self:px(10),h=self:px(10)} end
    if opts.url then hit(pane,opts.url,x,y,w-x,h) end
    if not selected then rule(pane,y+h-1,w) end
    return y+h
end
local function section(pane,y,label,progressLabel,icon)
    local u=pane.unit or 1
    rule(pane,y,pane.contentWidth-12*u)
    art(pane,icon or "Journal_Target",2*u,y+12*u,21*u,21*u,1)
    caption(pane,label,31*u,y+11*u,20,colors.Action,nil,UIFont.Medium)
    if progressLabel then
        caption(pane,progressLabel,pane.contentWidth-Style.width(progressLabel,UIFont.Small,15*u)-15*u,y+15*u,15,colors.Text)
    end
    return y+38*u
end
local function taskStory(task)
    local body=tostring(task.body or "")
    -- Objective/reward markers in existing TXT are insertion directives, not prose.
    body=body:gsub("%[%[task_goal%]%]",""):gsub("%[%[task_reward%]%]","")
    -- Do not repeat the task title if the author used a Markdown H1 title.
    local first=body:match("^%s*#%s+([^\n]+)")
    if first and first:gsub("%s+$","")==task.title then body=body:gsub("^%s*#%s+[^\n]+\n?","") end
    return body
end
function Base:drawRewards(rewards)
    self.footerVisible=true
    local pane=self.reward;local u=self.unit;rewards=rewards or {}
    local columns=math.max(1,math.min(3,math.floor((pane.contentWidth+6*u)/(150*u))))
    local gap=self:px(7);local cardWidth=math.floor((pane.contentWidth-gap*(columns-1))/columns)
    local h=self:px(62);local y=0
    for index,reward in ipairs(rewards)do
        local col=(index-1)%columns;y=math.floor((index-1)/columns)*(h+gap)
        local x=col*(cardWidth+gap)
        art(pane,"Mainline_RewardCard",x,y,cardWidth,h,.97)
        pane.draws[#pane.draws+1]={kind="rewardIcon",x=x+self:px(7),y=y+(h-self:px(39))/2,w=self:px(39),h=self:px(39),
            item=reward.item,currency=reward.currency,provider=reward.provider}
        local tx=x+self:px(52);local tw=cardWidth-self:px(58)
        local quantity=(reward.amount==nil or (reward.provider and reward.amount==1)) and "" or getText("IGUI_MewrenMainline_Text005")..tostring(reward.amount)
        local title=Style.fit(reward.label,UIFont.Small,15*u,tw-Style.width(quantity,UIFont.Small,15*u))
        caption(pane,title..quantity,tx,y+(h-15*u)/2,15,colors.Text,tw)

    end
    if #rewards==0 then caption(pane,getText("IGUI_MewrenJournal_NoReward"),3,self:px(20),15,colors.TextMuted) end
    pane.contentHeight=#rewards>0 and y+h or pane.height
end
function Base:drawHeader(title,chapterName,task)
    local pane=self.heading;local y=0
    if chapterName and chapterName~="" then
        art(pane,self.headerIcon or "Journal_Sigil",0,1,self:px(20),self:px(20),1)
        caption(pane,chapterName,self:px(27),0,16,colors.Action,pane.contentWidth-self:px(27))
    end
    y=self:px(chapterName and chapterName~="" and 31 or 8)
    local rows=Style.wrap(title,UIFont.Large,36*self.unit,pane.contentWidth)
    for i,line in ipairs(rows)do
        if i>3 then break end
        if i==3 and #rows>3 then line=Style.fit(line.."...",UIFont.Large,36*self.unit,pane.contentWidth) end
        caption(pane,line,0,y,36,colors.Action,nil,UIFont.Large);y=y+self:px(44)
    end
    art(pane,"Mainline_TitleBrush",0,y-self:px(8),math.min(self:px(286),pane.contentWidth),self:px(23),.95)
    local height=y+self:px(14)
    pane:setHeight(height);pane.contentHeight=height;pane.offset=0
    self.document:setY(pane.y+height+self:px(12))
    self.document:setHeight(math.max(self:px(48),(task and self.layout.footerY-self.layout.sectionGap or self.height-self.layout.topPad)-self.document.y))
end
function Base:drawPrimary(label,url,disabled)
    self.controls.primaryIcon="Journal_TargetDark"
    button(self.controls,url,1,self:px(1),self.controls.width-2,self:px(58),label,disabled,false)
    self.controls.contentHeight=self.controls.height
end
function Base:drawGoal(pane,goal,y,submitUrl)
    local u=self.unit;local top=y;local rowHeight=self:px(30)
    local right=pane.contentWidth-self:px(12)
    if submitUrl then
        button(pane,submitUrl,right-self:px(100),top+self:px(1),self:px(100),self:px(28),getText("IGUI_MewrenMainline_Text014"),false,false)
        right=right-self:px(112)
    end
    local current,target=tonumber(goal.current) or 0,tonumber(goal.target) or 0
    local done=current>=target
    if target>1 then
        local amount=tostring(current).." / "..tostring(target)
        local width=Style.width(amount,UIFont.Small,15*u)
        caption(pane,amount,right-width,top+self:px(8),15,done and colors.Success or colors.Action)
        right=right-width-self:px(16)
    end
    -- All first-line controls share one 30px line box, independent of prose.
    art(pane,done and "Journal_Done" or "Journal_Idle",self:px(9),top+self:px(4),self:px(22),self:px(22),1)
    y=lines(pane,goal.label,self:px(48),top+self:px(6),18,colors.Action,math.max(self:px(40),right-self:px(48)))
    return math.max(y,top+rowHeight)+self:px(8)
end
function Base:prerender()
    ISPanel.prerender(self)
    self:drawRect(0,0,self.rail,self.height,1,.105,.101,.095)
    self:drawRect(self.rightX,0,self.rightWidth,self.height,1,.112,.108,.100)
    local domain=self.owner and self.owner.chromeKind or "task"
    local scene=self.sceneTexture or (domain=="notice" and "Journal_Scene_Notice"
        or (domain=="activity" and "Journal_Scene_Activity" or "Mainline_Scene"))
    Theme.DrawTexture(self,scene,self.rightX+2,2,self.rightWidth-4,self.height-4,.95)
    -- Continuous gradients, never a hard half-panel overlay.
    -- Keep the horizon visible at the upper right; darken the reading column
    -- and target/footer region without changing the scene's proportions.
    local shade={r=.065,g=.061,b=.055}
    local quietWidth=self.rightWidth*.46
    self:drawRect(self.rightX+2,2,quietWidth,self.height-4,.88,shade.r,shade.g,shade.b)
    Style.fade(self,self.rightX+2+quietWidth,2,self.rightWidth-quietWidth-4,self.height-4,shade,.88,.12,true)
    Style.fade(self,self.rightX+2,self.height*.18,self.rightWidth-4,self.height*.82-2,{r=.053,g=.050,b=.046},0,.87,false)
    if self.footerVisible then
        local y=self.layout.footerY
        self:drawRect(self.rightX+self:px(4),y,self.rightWidth-self:px(8),self.footerHeight-self:px(4),.40,.075,.073,.067)
        Style.rule(self,self.rightX+self.layout.pad,y,self.rightWidth-self.layout.pad*2,.75)
        Style.icon(self,"Journal_Gift",self.rightX+self.layout.pad,y+self:px(10),self:px(22),1)
        Style.text(self,self.footerLabel or getText("IGUI_MewrenMainline_Text017"),self.rightX+self.layout.pad+self:px(31),
            y+self:px(9),UIFont.Medium,colors.Action,20*self.unit,true)
    end
    Style.frame(self,0,0,self.rail,self.height,self.unit)
    Style.frame(self,self.rightX,0,self.rightWidth,self.height,self.unit)
end
function Base:render()
    for _,doc in ipairs(self.document.documents) do doc:renderLinkTooltip(self) end
end
function Base:stopDrag()
    for _,pane in ipairs({self.list,self.heading,self.document,self.reward,self.controls}) do pane:onMouseUpOutside() end
end
J.Base=Base;J.Scroll=JournalScroll
J.art=art;J.ink=ink;J.caption=caption;J.lines=lines;J.rich=rich
J.hit=hit;J.rule=rule;J.button=button;J.section=section;J.story=taskStory
return J
