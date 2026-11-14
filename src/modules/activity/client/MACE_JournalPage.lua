-- Activity presentation uses the task journal's actual layout, textures and controls.
-- Definitions need only TXT + JSON; no activity icon field or per-event art is used.
require "MewrenActivity/Journal/MAC_JournalKit"
require "MewrenActivity/Events/MACE_Client"
if MACE_EventsPage~=nil then return MACE_EventsPage end
local Kit=MAC_JournalKit
local Journal,Style,colors=Kit.Journal,Kit.Style,Kit.colors
local RichDocument=require "MewrenNotice/MNC_RichDocument"
local ImageAdapter=require "MewrenNotice/MNC_ImageAdapter"
local Images=require "MewrenNotice/MNC_Client"
local Theme=require "MewrenActivity/MAC_UITheme"
local Parser=require "MewrenNotice/Legacy/MNC_LegacyParser"
local MACE=MACE_Client
local V=MACE.view
MACE_EventsPage=Journal.Base:derive("MACE_EventsPage")
local Page=MACE_EventsPage
local function tx(key)return getText("IGUI_MewrenEvents_"..key)end
local function activeColor(code)
    return (code=="active" or code=="ready" or code=="incomplete" or code=="claimed")
        and colors.Success or colors.TextMuted
end
local function richText(pane,text,y,width)
    if not text or text:match("^%s*$") then return y end
    local doc=RichDocument:new(pane,0,0,width,pane.height,{
        viewportHeight=pane.height,inset=0,topMargin=0,
        feedback=function(message)pane.feedback=message end,
        activate=function(url)
            if url:match("^activity://") or url:match("^exchange://") or url:match("^campaign://") or url:match("^task://") then
                pane.activate(url);return true
            end
            return false
        end})
    doc.logicalY=y;doc:setText(text);pane.documents[#pane.documents+1]=doc
    return y+doc.height+8
end
local widePipeOK,widePipe=pcall(string.char,65372)
if not widePipeOK then widePipe=string.char(239,189,156) end
local function titleKey(s)
    return tostring(s or ""):gsub("%s",""):gsub(widePipe,"|")
end
function Page:new(owner)
    local o=Journal.Base.new(self,owner)
    o.sceneTexture="Mainline_Scene"
    o.footerLabel=tx("Reward")
    return o
end
function Page:configureLayout(m)
    -- Preserve the claim and reward controls; move the old event-list rail
    -- to the dedicated middle-level catalog.
    m.rail=self:px(1);m.listPad=0;m.panelGap=0
    m.rightX=0;m.rightWidth=self.width
    m.pad=self:px(28);m.topPad=self:px(153)
    m.footerHeight=self:px(123);m.footerY=self.height-m.footerHeight
end
function Page:clear()
    for _,pane in ipairs({self.list,self.heading,self.document,self.reward,self.controls})do
        if pane then pane:clearRichText();pane.draws={};pane.hits={};pane.contentHeight=0 end
    end
end
function Page:request()MACE.request(true)end
function Page:action(url)
    if type(url)~="string" then return end
    local id=url:match("^event://select/([%w_%-]+)$")
    if id then
        if self.selected~=id then self.message="";self.document.offset=0;self.reward.offset=0 end
        self.selected=id;self:rebuild();return
    end
    if url:match("^activity://") or url:match("^exchange://") or url:match("^campaign://") then
        V.send(url);self.message="";self:rebuild()
    end
end
-- Text-only navigation. All rows use the same standard selection background.
function Page:navRow(pane,row)
    local px=function(v)return self:px(v)end
    local x,w,y=px(2),pane.contentWidth-px(4),row.y
    local labelX=x+px(14)
    local titleWidth=w-px(row.notice and 40 or 28)
    local lines=Style.wrap(row.title,UIFont.Medium,21*self.unit,titleWidth)
    local h=math.max(px(78),#lines*px(27)+px(40))
    pane.draws[#pane.draws+1]={kind="nav",x=x,y=y,w=w,h=h,selected=row.selected,url=row.url}
    local textY=y+px(12)
    for _,line in ipairs(lines)do
        Journal.caption(pane,line,labelX,textY,21,row.selected and colors.Action or colors.Text,titleWidth,UIFont.Medium)
        textY=textY+px(27)
    end
    Journal.caption(pane,row.status,labelX,textY+px(2),18,activeColor(row.code),titleWidth)
    if row.notice then pane.draws[#pane.draws+1]={kind="reward_notification",x=x+w-px(16),y=y+px(8),w=px(9),h=px(9)}end
    Journal.hit(pane,row.url,x,y,w,h)
    if not row.selected then
        pane.draws[#pane.draws+1]={kind="rule",x=x+px(8),y=y+h,w=w-px(16),h=3,alpha=.3}
    end
    return y+h+px(6)
end
-- Header typography and brush are the task journal's, with no activity icon.
function Page:drawHeader(title,status)
    local pane,u=self.heading,self.unit
    Journal.caption(pane,status,0,0,15,activeColor(self.liveCode),pane.contentWidth)
    local y=self:px(28)
    for _,line in ipairs(Style.wrap(title,UIFont.Large,30*u,pane.contentWidth))do
        Journal.caption(pane,line,0,y,30,colors.Action,nil,UIFont.Large);y=y+self:px(38)
    end
    Journal.art(pane,"Mainline_TitleBrush",0,y-self:px(7),math.min(self:px(286),pane.contentWidth),self:px(22),.95)
    local selected=self.selectedRow
    if selected then
        local when=V.time(selected)
        if type(when)=="string" and when~="" then
            Journal.caption(pane,when:gsub("\n.*",""),0,y+self:px(13),16,colors.TextMuted,pane.contentWidth)
            y=y+self:px(25)
        end
    end
    local height=y+self:px(12)
    pane:setHeight(height);pane.contentHeight=height;pane.offset=0
    self.document:setY(pane.y+height+self:px(8))
    local bottom=self.footerVisible and self.layout.footerY-self.layout.sectionGap or self.height-self.layout.topPad
    self.document:setHeight(math.max(self:px(48),bottom-self.document.y))
end
function Page:section(pane,y,label)
    self.lastSection=label
    return Kit.section(pane,y,label,nil,label==tx("Reward") and "Journal_Gift" or "Journal_Target")
end
local function buttonLabel(row)
    if row.processing then return tx("Processing")end
    if row.rewardsPending then return tx("PendingReward")end
    if row.code=="claimed" then return tx("Claimed")end
    if row.url then return row.actionText or tx("ClaimReward")end
    if row.code=="incomplete" then return tx("Incomplete")end
    return V.status(row.code)
end
function Page:rewardCards(row)
    local cards={}
    for _,r in ipairs(row.rewardPreview or {})do
        local label=r.label or (r.item and Kit.itemName(r.item))
            or (r.provider=="casino_ticket" and tx("TicketReward"))
            or (r.provider=="casino_bonus" and tx("ChipReward"))
            or (r.currency and Kit.currencyName(r.currency))
        if label then cards[#cards+1]={label=label,amount=r.amount,item=r.item,currency=r.currency,provider=r.provider}end
    end
    if #cards==0 then cards[1]={label=row.rewardLabel}end
    return cards
end
-- Goal geometry follows task objectives; only the slim count bar is additional.
function Page:progress(pane,row,y,width)
    local px=function(v)return self:px(v)end
    local u=self.unit
    local action=row.action
    local labelX=px(38)
    local aw=action and math.min(px(140),math.floor(width*.29)) or 0
    local right=width-(action and aw+px(12) or 0)-px(4)
    local amount=tostring(row.current or 0).." / "..tostring(row.target or 0)
    local amountWidth=Style.width(amount,UIFont.Small,15*u)
    Journal.art(pane,row.done and "Journal_Done" or "Journal_Idle",px(7),y+px(4),px(22),px(22),1)
    local endY=Journal.lines(pane,row.label,labelX,y+px(5),18,colors.Text,
        math.max(px(30),right-amountWidth-px(14)-labelX))
    Journal.caption(pane,amount,right-amountWidth,y+px(8),15,row.done and colors.Success or colors.Action)
    local height=math.max(endY-y,px(32))
    if action then
        Journal.button(pane,action.url,width-aw,y+px(1),aw,px(33),action.text or tx("Submit"),not action.url,false)
        height=math.max(height,px(35))
    end
    local target=tonumber(row.target) or 0
    -- A one-kill goal must also show its empty/full progress bar (0/1, 1/1).
    if target>0 then
        Kit.meter(pane,labelX,y+height+px(2),math.max(px(20),right-labelX),px(5),
            (tonumber(row.current) or 0)/target,u)
        height=height+px(12)
    end
    return y+height+px(8)
end
function Page:inlineReward(pane,row,y,width)
    if not row.collectible then
        local label=row.text or ""
        if row.url then
            local w=math.min(width,math.max(self:px(112),Style.width(label,UIFont.Medium,16*self.unit)+self:px(32)))
            Journal.button(pane,row.url,width-w,y,w,self:px(36),label,false,false)
            return y+self:px(46)
        end
        return Journal.lines(pane,label,0,y,16,colors.TextMuted,width)+self:px(8)
    end
    y=self:section(pane,y,tx("Reward"))
    y=Journal.lines(pane,row.rewardLabel or row.text,0,y,17,colors.Text,width)
    local label=buttonLabel(row)
    local w=math.min(width,math.max(self:px(150),Style.width(label,UIFont.Medium,16*self.unit)+self:px(32)))
    Journal.button(pane,row.url,width-w,y+self:px(6),w,self:px(36),label,not row.url,false)
    return y+self:px(50)
end
function Page:liveRows(pane,rows,y,width)
    local i=1
    while i<=#rows do
        local row=rows[i]
        if row==self.footerRow then
            -- The sole collectible reward is drawn in the task-style fixed footer.
        elseif row.kind=="heading" then
            if row.singleStage then
                if self.lastSection~=tx("Progress")then y=self:section(pane,y,tx("Progress"))end
            else
                y=self:section(pane,y,row.label or "")
                if row.status and row.status~="" then
                    y=Journal.lines(pane,row.status,0,y,15,colors.TextMuted,width)+self:px(4)
                end
            end
        elseif row.kind=="progress" then
            -- Exchange actions sit beside the relevant requirement, without repeating it.
            local nextRow=rows[i+1]
            if nextRow and nextRow.kind=="reward" and not nextRow.collectible then
                local copy={};for k,v in pairs(row)do copy[k]=v end
                copy.action={text=nextRow.text,url=nextRow.url};row=copy;i=i+1
            end
            y=self:progress(pane,row,y,width)
        elseif row.kind=="goal" then
            y=Kit.liveRows(pane,{row},y,width,self.unit)
        elseif row.kind=="reward" then
            y=self:inlineReward(pane,row,y,width)
        elseif row.kind=="submit" and row.url then
            local w=math.min(width,self:px(140))
            Journal.button(pane,row.url,width-w,y,w,self:px(34),row.text,false,false);y=y+self:px(44)
        end
        i=i+1
    end
    return y
end
function Page:prepare(row)
    self.footerRow=nil;self.footerVisible=false;self.lastSection=nil
    self.segments=V.segments(V.label(row.body))
    local count=0
    for _,segment in ipairs(self.segments)do
        if segment.kind=="activity" or segment.kind=="campaign" then
            segment.rows=V.rows(segment.kind,segment.id)
            for _,r in ipairs(segment.rows)do
                if r.collectible and r.rewardLabel and r.rewardLabel~="" then count=count+1;self.footerRow=r end
            end
        end
    end
    if count~=1 then self.footerRow=nil end
    self.footerVisible=self.footerRow~=nil
end
-- The administrator controls ordering with headings and existing insertion markers.
-- No dates, status cards or objectives are injected into unrelated prose.
function Page:compile(pane,row,y)
    local width=pane.contentWidth-self:px(8)
    local firstContent=true
    for _,segment in ipairs(self.segments or {})do
        if segment.kind=="markdown" then
            local markdown={}
            local fenced,fenceCount
            local function flush()
                if #markdown>0 then y=richText(pane,table.concat(markdown,"\n"),y,width);markdown={}end
            end
            for line in (segment.text.."\n"):gmatch("([^\n]*)\n")do
                local character,count,_,info=Parser.fenceInfo(line)
                local wasFenced=fenced~=nil
                if character then
                    if not fenced then fenced=character;fenceCount=count
                    elseif character==fenced and count>=fenceCount and info:match("^%s*$")then fenced=nil end
                end
                local level,label=line:match("^%s*(#+)%s+(.+)%s*$")
                local repeated=not wasFenced and not character and firstContent and level
                    and titleKey(label)==titleKey(V.label(row.title))
                if repeated then
                    -- The generated header owns the event title, including old H1 TXT files.
                elseif not wasFenced and not character and level and (#level==2 or #level==3)then
                    flush();firstContent=false
                    label=label:gsub("%s+$","")
                    if not (self.footerRow and label==tx("Reward"))then y=self:section(pane,y,label)end
                else
                    markdown[#markdown+1]=line
                    if line:match("%S")then firstContent=false end
                end
            end
            flush()
        elseif segment.kind=="event_time" then
            -- Match the readable body copy, rather than the smaller status/meta text.
            y=Journal.lines(pane,V.time(row),0,y,20,colors.Text,width)+self:px(8)
        elseif segment.kind=="event_status" then
            local data,e=V.data(),row.kind=="effect" and V.effect(row.id)
            if data and (data.health=="config_error" or data.health=="stale")then
                y=self:liveRows(pane,V.rows("activity",row.id),y,width)
            elseif e then
                local code=V.code(row)
                y=Journal.lines(pane,V.status(code,e),0,y,17,activeColor(code),width)+self:px(3)
                y=Journal.lines(pane,tx("KillMultiplier")..tostring(e.multiplier),0,y,19,colors.Action,width)+self:px(6)
            end
        elseif segment.kind=="activity" or segment.kind=="campaign" then
            y=self:liveRows(pane,segment.rows or {},y,width)+self:px(4)
        end
    end
    return y
end
function Page:rebuild()
    if not self.list then return end
    self.list:setVisible(false)
    self:clear();self.footerVisible=false;self.footerRow=nil
    self.imageVersion=ImageAdapter.version()
    local data,catalog=V.data(),V.catalog()
    local chosen,first
    local requested=self.owner and self.owner.pendingEventId
    for _,row in ipairs(catalog)do
        if row.visible~=false then first=first or row
            if row.id==(requested or self.selected) then chosen=row end
        end
    end
    if requested and chosen then self.owner.pendingEventId=nil end
    chosen=chosen or first;self.selected=chosen and chosen.id or nil
    self.displayedEvent=nil;self.liveCode=chosen and V.code(chosen)or nil
    self.selectedRow=chosen
    self.list.contentHeight=0
    if chosen and not V.conflict()then self:prepare(chosen)end
    self:drawHeader(chosen and V.label(chosen.title)or tx("Events"),chosen and V.status(self.liveCode,V.effect(chosen.id)or chosen)or "")
    local dy=0
    if V.conflict()then
        self.footerVisible=false;dy=Journal.lines(self.document,tx("Conflict"),0,0,17,colors.Danger,self.document.contentWidth)
    elseif chosen then
        dy=self:compile(self.document,chosen,0)
        if data and data.health=="ok"then self.displayedEvent=chosen end
    else
        dy=Journal.lines(self.document,data and ((data.health=="config_error"or data.health=="stale")and tx("ConfigError")or tx("Empty"))or tx("Loading"),0,0,17,colors.TextMuted,self.document.contentWidth)
    end
    if self.message and self.message~=""then dy=Journal.lines(self.document,self.message,0,dy+self:px(8),16,colors.Action,self.document.contentWidth)end
    self.document.contentHeight=dy+self:px(14)
    if self.footerRow then
        self:drawRewards(self:rewardCards(self.footerRow))
        self:drawPrimary(buttonLabel(self.footerRow),self.footerRow.url,not self.footerRow.url)
    end
    self.reward:setVisible(self.footerVisible);self.controls:setVisible(self.footerVisible)
    for _,pane in ipairs({self.document,self.reward,self.controls})do
        pane.offset=math.max(0,math.min(pane.offset,pane:limit()));pane:positionRichText()
    end
end
function Page:prerender()
    Journal.Base.prerender(self)
    local u=self.unit
    local px=function(v)return self:px(v) end
    local x,y,w,h=20,12,1168,126
    local pic=nil
    local row=self.selectedRow
    if row then
        local banners=V.banners() or {}
        for _,slide in ipairs(banners.slides or {}) do
            if slide.eventId==row.id then pic=Images.imageTexture(slide.image);break end
        end
    end
    self:drawRect(px(x),px(y),px(w),px(h),1,.085,.079,.07)
    if pic then
        self:drawTextureScaled(pic,px(x),px(y),px(w),px(h),1,1,1,1)
    else
        Theme.DrawTexture(self,"Mainline_Scene",px(x),px(y),px(w),px(h),.93)
    end
    Style.fade(self,px(x),px(y),px(410),px(h),{r=.035,g=.033,b=.034},.87,.04,true)
    Style.frame(self,px(x),px(y),px(w),px(h),u)
    if self.imageVersion~=ImageAdapter.version()then self:rebuild()end
    local owner=self.owner
    if self.displayedEvent and owner and owner:getIsVisible()and self:getIsVisible()
        and owner.section=="detail" then MACE.markDisplayed(self.displayedEvent) end
end
return Page
