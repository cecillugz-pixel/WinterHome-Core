local Transport=require "MewrenActivity/MAC_Transport"
-- Descriptions and live event controls are children of the Activity Center.
require "ISUI/ISPanel"
require "MewrenActivity/Events/MACE_Core"
local U=require "MewrenActivity/Events/MACE_Layout"
local Model=require "MewrenActivity/Events/MACE_Model"
local Text=require "MewrenActivity/Events/MACE_TextLayout"
local RichDocument=require "MewrenNotice/MNC_RichDocument"
local ImageAdapter=require "MewrenNotice/MNC_ImageAdapter"
local Settings=require "MewrenActivity/MAC_Settings"
MACE_Client=MACE_Client or {}
local C=MACE_Client
if C.loaded then return C end
C.loaded=true
local Theme=MewrenActivityClient.UITheme
local colors=Theme.Colors
local requestedAt=-10000
local receivedAt=0
local firstRequestedAt=0
local data=nil
local revision=nil
local catalog={}
local banners={intervalMs=7000,slides={}}
local views={}
local readVersions={}
local pendingReads={}
local lastReadSentAt=-10000
local conflict=false
-- The World Events mod already broadcasts State/Started/Updated/Ended packets.
-- Mirror only the public airdrop phase; never inspect loot or scan the map here.
local worldAirdropActive=false
local worldAirdropId=nil
local worldStateRequestAt=-100000
local WORLD_MODULE="MewrenWorldEvents"
local WORLD_REQUEST_INTERVAL=30000
local function worldAirdropNote(row)
    return row and row.kind=="note"
        and (row.statusSource=="world.airdrop" or row.id=="wh_hourly_airdrop_onthehour")
end
if getActivatedMods then
    local ok,value=pcall(function() return getActivatedMods():contains("NoticeBoardActivities") end)
    conflict=ok and value==true
end
local function tx(key)
    return getText("IGUI_MewrenEvents_"..key)
end
local function resolveLabel(value)
    if type(value)=="table" then value=value.CN or value.EN or "" end
    if type(value)~="string" then return "" end
    return (value:gsub("[%a][%w_]*",function(key)
        if key:match("^IGUI_") or key:match("^UI_") then return getText(key) end
        return key
    end))
end
local function label(value) return resolveLabel(value) end
local function unread(row)
    return row and row.visible~=false and type(row.noticeVersion)=="number"
        and (pendingReads[row.id] or readVersions[row.id])~=row.noticeVersion
end
function C.hasUnreadEvents()
    if conflict or not data or data.health~="ok" then return false end
    for _,row in ipairs(catalog) do if unread(row) then return true end end
    return false
end
local function flushReads(now)
    if now-lastReadSentAt<1000 and now>=lastReadSentAt then return end
    if conflict or not data or data.health~="ok" then return end
    -- Kahlua exposes pairs but not the standard Lua next global. Build the
    -- batch lazily so idle ticks neither call next nor allocate empty tables.
    local batch=nil
    for id,version in pairs(pendingReads) do
        if not batch then batch={} end
        batch[id]=version
    end
    if not batch then return end
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if not player then return end
    lastReadSentAt=now
    Transport.send(player,MACE_Core.MODULE,"readEvents",{events=batch})
end
local function status(code,row)
    -- Plain articles without dates remain previews; dated notes derive their
    -- state from the start and end of the configured time window.
    if code=="notice" then return tx("TextOnly") end
    if code=="disabled" and row and not row.startAt then return tx("Unscheduled") end
    local names={active="Active",ready="Ready",incomplete="Active",claimed="Claimed",
        disabled="Disabled",not_started="NotStarted",ended="Ended",market_unavailable="MarketMissing",outside_hours="OutsideHours"}
    return tx(names[code] or "Unknown")
end
local function effect(id)
    for _,row in ipairs(data and data.effects or {}) do if row.id==id then return row end end
end
local function eventCode(row)
    if row.kind=="note" then
        -- External events are active only while the world-event provider says
        -- its real spawned airdrop exists. A missing/early event stays upcoming.
        if worldAirdropNote(row) then return worldAirdropActive and "active" or "not_started" end
        if row.schedule and (row.schedule.type=="HOURLY" or row.schedule.type=="DAILY") then
            return "active"
        end
        if not row.startAt or not row.endAt then return "notice" end
        if not data or type(data.now)~="number" then return "unknown" end
        -- Use authoritative server time, not the player's local clock.
        local now=data.now+math.max(0,getTimestampMs()-receivedAt)/1000
        if now<row.startAt then return "not_started" end
        if now>=row.endAt then return "ended" end
        return "active"
    end
    if row.kind=="effect" then
        local e=effect(row.id)
        if not e then return "unknown" end
        if e.code=="disabled" or type(data.now)~="number" or e.available==nil
            or not e.startAt or not e.endAt then return e.code end
        -- Display scheduled boundaries against the last authoritative server
        -- time; the automatic network interval never delays actual payouts.
        local now=data.now+math.max(0,getTimestampMs()-receivedAt)/1000
        if now<e.startAt then return "not_started" end
        if now>=e.endAt then return "ended" end
        local hours=e.dailyHours
        if hours and type(hours.startMinute)=="number"
            and type(hours.endMinute)=="number" then
            -- UTC-offset civil minutes: before today's window = not started,
            -- inside = active, after = ended. Midnight starts a fresh cycle.
            local localMinute=math.floor((now+(e.utcOffsetMinutes or 480)*60)/60)%1440
            if localMinute<hours.startMinute then return "not_started" end
            if localMinute>=hours.endMinute then return "ended" end
        end
        if not e.available then return "market_unavailable" end
        return MACE_Core.effectInHours(e,now) and "active" or "outside_hours"
    end
    return Model.code(row.kind,row.id)
end
local catalogGroups={}
local function sortCatalog()
    -- Freeze one authoritative time for the whole comparison. Claim/completion
    -- states do not change an event's calendar phase (including claim grace).
    local now=data and type(data.now)=="number"
        and data.now+math.max(0,getTimestampMs()-receivedAt)/1000 or nil
    local groups,previous={},{}
    local changed=false
    for index,row in ipairs(catalog) do
        local code=eventCode(row)
        local group
        if row.enabled==false or code=="disabled" or code=="ended" then group=3
        elseif code=="not_started" or code=="notice" or code=="unknown"
            or code=="market_unavailable" then group=2
        elseif now and type(row.startAt)=="number" and type(row.endAt)=="number" then
            group=now<row.startAt and 2 or now>=row.endAt and 3 or 1
        else group=1 end
        groups[row.id]=group;previous[index]=row
        if catalogGroups[row.id]~=group then changed=true end
    end
    table.sort(catalog,function(a,b)
        local ag,bg=groups[a.id],groups[b.id]
        if ag~=bg then return ag<bg end
        local ao,bo=a.sort or 100,b.sort or 100
        if ao~=bo then return ao<bo end
        return a.id<b.id
    end)
    for index,row in ipairs(catalog) do
        if previous[index]~=row then changed=true;break end
    end
    catalogGroups=groups
    return changed
end
local function localTime(timestamp,offset)
    return os.date("!%Y-%m-%d %H:%M",timestamp+(offset or 480)*60)
end
local function timeText(row)
    -- Runtime kill-money effects use their DAILY window even when the effect
    -- engine also requires a long overall validity range. Show the actual
    -- repeat time to players, not the technical lifetime of the effect.
    if row.kind=="effect" then
        local h=(effect(row.id) or row).dailyHours
        if h and type(h.startMinute)=="number" and type(h.endMinute)=="number" then
            local function clock(minutes)
                return string.format("%02d:%02d",math.floor(minutes/60),minutes%60)
            end
            local first,last=clock(h.startMinute),clock(h.endMinute)
            -- ASCII separators remain visible with B42's game font.
            return tx("Daily").." | "..first.." - "..last,{first,last}
        end
    end
    -- Display-only recurring notices intentionally have no artificial end date.
    if row.kind=="note" and row.schedule then
        local period=row.schedule
        if period.type=="HOURLY" then
            local minute=period.minute or 0
            local detail=minute==0 and tx("OnTheHour")
                or string.format("%02d"..tx("MinuteMark"),minute)
            return tx("Hourly").." | "..detail
        elseif period.type=="DAILY" then
            return tx("Daily").." | "..string.format("%02d:%02d",period.hour,period.minute)
        end
    end
    if row.startAt and row.endAt then
        local off=row.utcOffsetMinutes or 480
        local zone=off==480 and tx("BeijingTime") or ("UTC"..(off>=0 and "+" or "-")
            ..string.format("%02d:%02d",math.floor(math.abs(off)/60),math.abs(off)%60))
        local first,last=localTime(row.startAt,off),localTime(row.endAt,off)
        local text=first..tx("TimeRangeSeparator")..last.." ("..zone..")"
        local hours=(effect(row.id) or row).dailyHours
        if hours then
            local function clock(minutes)return string.format("%02d:%02d",math.floor(minutes/60),minutes%60)end
            text=text.."\n"..tx("DailyWindow")..clock(hours.startMinute)..tx("TimeRangeSeparator")..clock(hours.endMinute)
        end
        return text,{first,last}
    end
    local s=row.schedule
    if s and (s.type=="DAILY" or s.type=="WEEKLY") then
        local day=s.type=="DAILY" and tx("Daily") or tx("Weekday"..tostring(s.weekday))
        local time=string.format("%02d:%02d",s.hour,s.minute)
        return day.." | "..time.." / "
            ..tx("Duration")..tostring(math.floor(s.durationSeconds/60))..tx("Minutes"),{time}
    end
    return row.kind=="effect" and tx("Unscheduled") or tx("SeeRules")
end
function C.request(force)
    local now=getTimestampMs()
    if now-requestedAt<1500 and now>=requestedAt then return end
    requestedAt=now
    if firstRequestedAt==0 then firstRequestedAt=now end
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if player and (Transport.isLocal() or sendClientCommand) then
        Transport.send(player,MACE_Core.MODULE,"status",{revision=revision})
    end
end
local function sendAction(url)
    local now=getTimestampMs()
    if Model.pending[url] and now-Model.pending[url]<8000 then return end
    local id=url:match("^activity://([%w_%-]+)$")
    local command,args,pendingKey
    if id then command,args,pendingKey="claim",{id=id},id
    else
        local option
        id,option=url:match("^exchange://([%w_%-]+)/([%w_%-]+)$")
        if id then command,args="exchange",{id=id,exchangeId=option} end
        local stage,goal
        if not id then
            id,stage,goal=url:match("^campaign://submit/([%w_%-]+)/([%w_%-]+)/([%w_%-]+)$")
            if id then command,args="campaignSubmit",{id=id,stageId=stage,goalId=goal}
            else
                id,stage=url:match("^campaign://claim/([%w_%-]+)/([%w_%-]+)$")
                if id then command,args="campaignClaim",{id=id,stageId=stage} end
            end
        end
        pendingKey=url
    end
    if not command or not MACE_Core.validId(id) then return end
    if Model.pending[pendingKey] and now-Model.pending[pendingKey]<8000 then return end
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if not player then return end
    Model.pending[pendingKey]=now
    Transport.send(player,MACE_Core.MODULE,command,args)
end

MACE_Scroll=ISPanel:derive("MACE_Scroll")
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Scroll=MACE_Scroll
function Scroll:new(x,y,w,h)
    local o=ISPanel.new(self,x,y,w,h)
    o.background=false;o.border=false;o.offset=0;o.contentHeight=0;o.draws={};o.hits={};o.documents={}
    return o
end
function Scroll:limit()
    return math.max(0,(self.contentHeight or 0)-self.height)
end
function Scroll:thumb()
    if self:limit()<=0 then return nil end
    local h=math.max(32,self.height*self.height/self.contentHeight)
    return self.offset/self:limit()*(self.height-h),h
end
function Scroll:onMouseWheel(delta)
    self.offset=math.max(0,math.min(self:limit(),self.offset+delta*48));return true
end
function Scroll:onMouseDown(x,y)
    local top,h=self:thumb()
    if top and x>=self.width-14 then
        self.dragging=true;self.dragY=y;self.dragOffset=self.offset
        self:setCapture(true)
        if y<top or y>top+h then
            self.offset=math.max(0,math.min(self:limit(),(y-h/2)/(self.height-h)*self:limit()))
            self.dragOffset=self.offset
        end
        return true
    end
    self.pressed=self:hit(x,y)
    return true
end
function Scroll:onMouseMove(dx,dy)
    if self.dragging then
        local _,h=self:thumb()
        if h then self.offset=math.max(0,math.min(self:limit(),self.dragOffset+
            (self:getMouseY()-self.dragY)/math.max(1,self.height-h)*self:limit())) end
    end
    return true
end
function Scroll:onMouseMoveOutside(dx,dy) return self:onMouseMove(dx,dy) end
function Scroll:hit(x,y)
    if x<0 or x>self.width-14 or y<0 or y>self.height then return nil end
    for _,hit in ipairs(self.hits) do
        if x>=hit.x1 and x<=hit.x2 and y+self.offset>=hit.y1 and y+self.offset<=hit.y2 then return hit.url end
    end
end
function Scroll:onMouseUp(x,y)
    local url=not self.dragging and self:hit(x,y)
    if url and url==self.pressed and self.activate then self.activate(url) end
    self.dragging=false;self.pressed=nil;self:setCapture(false);return true
end
function Scroll:onMouseUpOutside() self.dragging=false;self.pressed=nil;self:setCapture(false);return true end
function Scroll:clearRichText()
    for _,doc in ipairs(self.documents) do doc:dispose() end
    self.documents={}
end
function Scroll:positionRichText()
    for _,doc in ipairs(self.documents) do
        local top=doc.logicalY-self.offset
        local y=math.max(0,top)
        local bottom=math.min(self.height,top+doc.height)
        doc:place(y,math.max(0,bottom-y),math.min(0,top))
    end
end
function Scroll:prerender()
    ISPanel.prerender(self)
    self.offset=math.min(self.offset,self:limit())
    self:positionRichText()
    self:setStencilRect(0,0,self.width,self.height)
    local hover=self:isMouseOver() and self:hit(self:getMouseX(),self:getMouseY()) or nil
    for _,d in ipairs(self.draws) do
        local y=d.y-self.offset
        if y+(d.h or 24)>=0 and y<=self.height then
            local c=d.color or {colors.Text.r,colors.Text.g,colors.Text.b,1}
            if d.kind=="image" then
                local texture=Theme.Texture(d.texture)
                if texture then self:drawTextureScaled(texture,d.x,y,d.w,d.h,d.alpha or 1,1,1,1) end
            elseif d.kind=="rect" then self:drawRect(d.x,y,d.w,d.h,c[4],c[1],c[2],c[3])
            elseif d.kind=="border" then self:drawRectBorder(d.x,y,d.w,d.h,c[4],c[1],c[2],c[3])
            elseif d.kind=="journalRow" then
                Style.nav(self,{x=d.x,w=d.w,h=d.h,selected=d.selected,url=d.url},y,hover==d.url,false)
                Style.rule(self,d.x+3,y+d.h-2,d.w-6,.38)
            elseif d.kind=="text" then self:drawText(d.text,d.x,y,c[1],c[2],c[3],c[4],d.font)
            elseif d.kind=="reward_notification" or (d.kind=="notification" and unread(d.event)) then
                Theme.DrawNotificationDot(self,d.x,y,d.w)
            elseif d.kind=="button" then
                Style.button(self,d.x,y,d.w,d.h,hover==d.url,self.pressed==d.url,d.disabled,false)
                c=d.disabled and U.palette.disabledText or U.palette.buttonBorder
                for _,span in ipairs(d.spans) do
                    self:drawText(span.text,d.x+span.x,y+span.y,c[1],c[2],c[3],c[4],d.font)
                end
            end
        end
    end
    self:clearStencilRect()
    local top,h=self:thumb()
    if top then
        Style.scrollbar(self,self.mouseOver==true)
    end
end

local function rgba(c) return {c.r,c.g,c.b,c.a or 1} end
local function appendText(pane,text,font,color,x,y,width)
    local lines=U.wrap(font,text,width)
    local h=Theme.FontHeight(font,18)+6
    for _,line in ipairs(lines) do
        pane.draws[#pane.draws+1]={kind="text",text=line,x=x,y=y,font=font,h=h,color=rgba(color)}
        y=y+h
    end
    return y
end
local function appendRichText(pane,text,y,underlines)
    if text:match("^%s*$") then return y end
    local doc=RichDocument:new(pane,0,0,pane.width-14,pane.height,{
        viewportHeight=pane.height,
        underlines=underlines,
        feedback=function(message) pane.feedback=message end,
        activate=function(url)
            if url:match("^activity://") or url:match("^exchange://") or url:match("^campaign://") or url:match("^task://") then
                if pane.activate then pane.activate(url) end
                return true
            end
            return false
        end})
    doc.logicalY=y
    doc:setText(text)
    pane.documents[#pane.documents+1]=doc
    return y+doc.height+8
end
local function appendRows(pane,rows,x,y,width)
    local layout=U.layout(rows,width,UIFont.Small)
    for _,d in ipairs(layout.draws) do d.x=d.x+x;d.y=d.y+y;pane.draws[#pane.draws+1]=d end
    for _,hit in ipairs(layout.hits) do
        pane.hits[#pane.hits+1]={url=hit.url,x1=x+hit.x1,x2=x+hit.x2,y1=y+hit.y1,y2=y+hit.y2}
    end
    return y+layout.height
end
C.UI={appendText=appendText,appendRichText=appendRichText,appendRows=appendRows,rgba=rgba}
-- v0.7.18: classic list + reading panel, preserved protocol below.

local function compileDocument(pane,row)
    pane.draws={};pane.hits={}
    local w=math.max(60,pane.width-46)
    local y=0
    local rawBody=label(row.body)
    -- Plain TXT owns its title. Do not repeat an existing # heading.
    local body=(row.kind=="note" and rawBody:match("^%s*#%s+")) and rawBody
        or ("# "..label(row.title).."\n\n"..rawBody)
    local markdown,underlines={},{}
    local function flush()
        y=appendRichText(pane,table.concat(markdown,"\n"),y,underlines)
        markdown,underlines={},{}
    end
    for _,segment in ipairs(Text.segments(body)) do
        if segment.kind=="markdown" then markdown[#markdown+1]=segment.text
        elseif segment.kind=="activity" or segment.kind=="campaign" then
            flush()
            y=appendRows(pane,Model.rows(segment.kind,segment.id),23,y,w)
        elseif segment.kind=="event_time" then
            -- Time and multiplier are ordinary paragraphs in the same native
            -- document as the surrounding headings. No separate font/margins.
            local text,times=timeText(row)
            markdown[#markdown+1]=text
            for _,time in ipairs(times or {}) do underlines[#underlines+1]=time end
        elseif segment.kind=="event_status" then
            local e=row.kind=="effect" and effect(row.id)
            if data and (data.health=="config_error" or data.health=="stale") then
                flush()
                y=appendRows(pane,Model.rows("activity",row.id),23,y,w)
            elseif e then
                markdown[#markdown+1]=tx("Multiplier")..tostring(e.multiplier)..tx("Times")
            end
        end
    end
    flush()
    pane.contentHeight=y+16;pane.offset=math.min(pane.offset,pane:limit())
    pane:positionRichText()
end

MACE_EventsView=ISPanel:derive("MACE_EventsView")
local View=MACE_EventsView
function View:new(owner)
    local o=ISPanel.new(self,owner:px(22),owner:contentY(181),owner:sz(1199),owner:sz(546))
    o.background=false;o.border=false;o.owner=owner;o.selected=nil;o.message=""
    return o
end
function View:createChildren()
    if self.childrenReady then return end
    self.childrenReady=true
    ISPanel.createChildren(self)
    local rail=math.floor(self.width*.235)
    self.list=Scroll:new(0,0,rail,self.height)
    self.document=Scroll:new(rail+12,0,self.width-rail-12,self.height)
    for _,pane in ipairs({self.list,self.document}) do pane.unit=self.owner.scale;pane:initialise();pane:instantiate();pane:setWantMouseEvents(true);self:addChild(pane) end
    self.list.activate=function(id) self.selected=id;self.document.offset=0;self:rebuild() end
    self.document.activate=function(url) sendAction(url);self:rebuild() end
    self:rebuild()
end
function View:rebuild()
    if not self.list then return end
    self.document:clearRichText()
    self.imageVersion=ImageAdapter.version()
    self.list.draws={};self.list.hits={}
    local y=16
    local chosen,first=nil,nil
    for _,row in ipairs(catalog) do
        if row.visible~=false then
            first=first or row
            if row.id==self.selected then chosen=row end
        end
    end
    chosen=chosen or first;self.selected=chosen and chosen.id or nil
    self.displayedEvent=nil
    self.liveCode=chosen and eventCode(chosen) or nil
    for _,row in ipairs(catalog) do
        if row.visible~=false then
            local top=y;local selected=row.id==self.selected
            local titleLines=U.wrap(UIFont.Small,label(row.title),self.list.width-60)
            local fontHeight=Theme.FontHeight(UIFont.Small,18)
            local lineStep=fontHeight+2
            local titleHeight=fontHeight+(#titleLines-1)*lineStep
            local gap,padding=2,14
            local h=math.max(76,titleHeight+gap+fontHeight+padding*2)
            local cardTop=top-4
            local textTop=cardTop+(h-titleHeight-gap-fontHeight)/2
            self.list.draws[#self.list.draws+1]={kind="journalRow",x=8,y=cardTop,w=self.list.width-24,h=h,
                selected=selected,url=row.id}
            for index,line in ipairs(titleLines) do
                self.list.draws[#self.list.draws+1]={kind="text",text=line,x=22,
                    y=textTop+(index-1)*lineStep,font=UIFont.Small,h=fontHeight,
                    color=rgba(selected and colors.Action or colors.Text)}
            end
            local code=eventCode(row)
            local active=code=="notice" or code=="active" or code=="ready" or code=="incomplete" or code=="claimed"
            appendText(self.list,status(code,effect(row.id) or row),UIFont.Small,
                active and ((code=="claimed" or code=="ready") and colors.Success or colors.StatusActive) or colors.TextWeak,22,textTop+titleHeight+gap,self.list.width-52)
            self.list.hits[#self.list.hits+1]={url=row.id,x1=8,x2=self.list.width-16,y1=top-4,y2=top-4+h}
            self.list.draws[#self.list.draws+1]={kind="notification",event=row,x=self.list.width-32,y=top+3,w=10,h=10}
            y=top+h+8
        end
    end
    self.list.contentHeight=y+8
    if conflict then
        self.document.draws={};self.document.hits={}
        self.document.contentHeight=appendText(self.document,tx("Conflict"),UIFont.Small,colors.Danger,18,20,self.document.width-44)
    elseif chosen then
        compileDocument(self.document,chosen)
        if data and data.health=="ok" then self.displayedEvent=chosen end
    else
        self.document.draws={};self.document.hits={}
        self.document.contentHeight=appendText(self.document,data and ((data.health=="config_error" or data.health=="stale") and tx("ConfigError") or tx("Empty")) or tx("Loading"),UIFont.Small,colors.TextMuted,18,20,self.document.width-44)
    end
    if self.message~="" then
        local p=self.document
        p.contentHeight=appendText(p,self.message,UIFont.Small,colors.Action,18,p.contentHeight+8,p.width-44)+16
    end
end
function View:prerender()
    ISPanel.prerender(self)
    if self.imageVersion~=ImageAdapter.version() then self:rebuild() end
    local rail=self.list and self.list.width or math.floor(self.width*.235)
    self:drawRect(0,0,rail,self.height,1,.102,.098,.092)
    self:drawRect(rail+12,0,self.width-rail-12,self.height,1,.102,.098,.092)
    -- Keep the event reading area flat and clean; no enlarged scene icons.
    Style.frame(self,0,0,rail,self.height,self.owner.scale)
    Style.frame(self,rail+12,0,self.width-rail-12,self.height,self.owner.scale)
    -- A background rebuild is never a read. Acknowledge only the description
    -- actually displayed in the visible event page, including its default row.
    if self.owner.section=="events" and self.owner:getIsVisible() and self:getIsVisible()
        and not conflict and data and data.health=="ok" and unread(self.displayedEvent) then
        local row=self.displayedEvent
        pendingReads[row.id]=row.noticeVersion
    end
end
function View:render()
    if self.document.feedback then
        local c=colors.Action
        self:drawText(self.document.feedback,18,self.height-20,c.r,c.g,c.b,1,UIFont.Small)
    end
    for _,doc in ipairs(self.document.documents) do doc:renderLinkTooltip(self) end
end
function View:stopDrag()
    for _,pane in ipairs({self.list,self.document}) do if pane then pane:onMouseUpOutside() end end
end
function C.attach(window)
    -- The catalog and single-event detail are two independent screens. Only
    -- the detail owns claim/exchange controls; catalog entries are read-only.
    local Catalog=require "MewrenActivity/Events/MACE_CatalogPage"
    local catalogView=Catalog:new(window)
    catalogView:initialise();catalogView:instantiate();catalogView:createChildren()
    catalogView:setWantMouseEvents(true)
    window:addChild(catalogView);window.catalogView=catalogView;catalogView:setVisible(false)
    C.registerPage(catalogView)
    local Page=require "MewrenActivity/Events/MACE_JournalPage"
    local detail=Page:new(window);detail:initialise();detail:instantiate();detail:createChildren()
    detail:setWantMouseEvents(true);window:addChild(detail);window.eventsView=detail;detail:setVisible(false)
    C.registerPage(detail)
end

-- Second-generation presentation lives in MACE_JournalPage; this module only
-- exports read-only accessors so the page can never mutate protocol state.
C.view={
    data=function() return data end,
    catalog=function() return catalog end,
    banners=function() return banners end,
    conflict=function() return conflict end,
    label=label,
    code=eventCode,
    status=status,
    effect=effect,
    time=timeText,
    segments=Text.segments,
    rows=Model.rows,
    unread=unread,
    send=sendAction,
}
function C.registerPage(page)
    -- Keep both screens in the same live-update cohort; previous code replaced
    -- the entire registration on each attach.
    if not getmetatable(views) then setmetatable(views,{__mode="v"}) end
    views[#views+1]=page
end
-- A story is acknowledged only while its description is actually on screen.
function C.markDisplayed(row)
    if not row or not data or data.health~="ok" or conflict then return end
    if unread(row) then pendingReads[row.id]=row.noticeVersion end
end
local function rebuild(message)
    for _,view in pairs(views) do if view then if message then view.message=message end;view:rebuild() end end
end
-- Reuse the existing World Events public protocol; the provider alone decides
-- when a bag is spawned/claimed/expired. Requests are only made while UI opens.
local function requestWorldState()
    local now=getTimestampMs()
    if now>=worldStateRequestAt and now-worldStateRequestAt<WORLD_REQUEST_INTERVAL then return end
    if not (isClient and isClient()) or not sendClientCommand then return end
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if not player then return end
    worldStateRequestAt=now
    sendClientCommand(player,WORLD_MODULE,"Request",{})
end
local function onWorldEventCommand(module,command,args)
    if module~=WORLD_MODULE or type(args)~="table" then return end
    local active,id=worldAirdropActive,worldAirdropId
    if command=="State" then
        active=false;id=nil
        for _,event in ipairs(args.active or {}) do
            if event.kind=="airdrop" then
                id=event.id
                active=event.phase=="spawned"
                break
            end
        end
    elseif (command=="Started" or command=="Updated") and type(args.event)=="table"
        and args.event.kind=="airdrop" then
        id=args.event.id;active=args.event.phase=="spawned"
    elseif command=="Ended" and type(args.event)=="table"
        and args.event.kind=="airdrop" then
        if id==nil or id==args.event.id then id=nil;active=false end
    else return end
    local changed=active~=worldAirdropActive
    worldAirdropActive=active;worldAirdropId=id
    if changed then sortCatalog();rebuild() end
end
Events.OnServerCommand.Add(onWorldEventCommand)
local function receiveServerCommand(module,command,args)
    if module~=MACE_Core.MODULE or type(args)~="table" then return end
    if command=="status" then
        data=args;receivedAt=getTimestampMs()
        if type(args.banners)=="table" and type(args.banners.slides)=="table" then banners=args.banners end
        if type(args.catalog)=="table" then catalog=args.catalog end
        if type(args.readVersions)=="table" then readVersions=args.readVersions end
        local current={}
        for _,row in ipairs(catalog) do current[row.id]=row.noticeVersion end
        for id,version in pairs(pendingReads) do
            if current[id]~=version or readVersions[id]==version then pendingReads[id]=nil end
        end
        revision=args.revision or revision;Model.update(args);sortCatalog();rebuild()
    elseif command=="readResult" and type(args.accepted)=="table" then
        for id,version in pairs(args.accepted) do
            readVersions[id]=version
            if pendingReads[id]==version then pendingReads[id]=nil end
        end
    elseif command=="result" or command=="campaignResult" then
        if command=="result" then
            if type(args.exchangeId)=="string" then
                Model.pending["exchange://"..tostring(args.id).."/"..args.exchangeId]=nil
            else Model.pending[args.id]=nil end
        else
            for key in pairs(Model.pending) do
                local id,stage=key:match("^campaign://%a+/([%w_%-]+)/([%w_%-]+)")
                if id==args.id and stage==args.stageId then Model.pending[key]=nil end
            end
        end
        local prefix=command=="campaignResult" and "Campaign_Result_" or "Result_"
        local key="UI_NoticeBoardActivities_"..prefix..tostring(args.code)
        local message=args.code=="submitted" and getText(key,args.amount or "") or getText(key)
        rebuild(message);C.request(true)
    elseif command=="reloadResult" then rebuild(getText("UI_NoticeBoardActivities_Reload_"..tostring(args.code))) end
end
Transport.registerClient("MewrenActivityEvents",receiveServerCommand)
Events.OnServerCommand.Add(receiveServerCommand)
local nextBoundaryCheck=0
local function onTick()
    local now=getTimestampMs()
    flushReads(now)
    local w=MewrenActivityClient.window
    if not w or not w:getIsVisible() then return end
    if w.kind=="events" then requestWorldState() end
    local interval=data and data.health=="ok" and Settings.eventRefreshMilliseconds() or 5000
    if now-requestedAt>=interval or now<requestedAt then C.request(false) end
    if now>=nextBoundaryCheck or now<nextBoundaryCheck-1000 then
        nextBoundaryCheck=now+1000
        local orderChanged=sortCatalog()
        local view=w.eventsView
        if view then
            if orderChanged then C.request(true);rebuild()
            else
                for _,row in ipairs(catalog) do
                    if row.id==view.selected and view.liveCode~=eventCode(row) then rebuild();break end
                end
            end
        end
    end
    if not data and firstRequestedAt>0 and now-firstRequestedAt>=15000 then
        rebuild(tx("NoServer"));firstRequestedAt=now
    end
    local expired=false
    for key,at in pairs(Model.pending) do if now-at>=8000 then Model.pending[key]=nil;expired=true end end
    if expired then rebuild() end
end
local configTickEvent=Events.OnTickEvenPaused or Events.OnTick
configTickEvent.Add(onTick)
local function reset()
    data=nil;catalog={};banners={intervalMs=7000,slides={}};revision=nil;requestedAt=-10000;receivedAt=0;firstRequestedAt=0;views={};Model.reset()
    readVersions={};pendingReads={};catalogGroups={};lastReadSentAt=-10000;nextBoundaryCheck=0
    worldAirdropActive=false;worldAirdropId=nil;worldStateRequestAt=-100000
end
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(reset) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index) if index==0 then reset() end end) end
return C
