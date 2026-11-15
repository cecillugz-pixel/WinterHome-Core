-- The server-owned activity models and journal widgets are preserved, but
-- the presentation has a dedicated hero, article, objectives and reward grid.
require "MewrenActivity/Journal/MAC_JournalKit"
require "MewrenActivity/Events/MACE_Client"
if MACE_EventsPage~=nil then return MACE_EventsPage end
local Kit=MAC_JournalKit
local Journal,Style,colors=Kit.Journal,Kit.Style,Kit.colors
local RichDocument=require "MewrenNotice/MNC_RichDocument"
local ImageAdapter=require "MewrenNotice/MNC_ImageAdapter"
local Images=require "MewrenNotice/MNC_Client"
local Theme=require "MewrenActivity/MAC_UITheme"
local Intro=require "MewrenActivity/Events/MACE_Intro"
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
            if url:match("^activity://") or url:match("^exchange://") or url:match("^campaign://") or url:match("^task://") or url=="detail://rules" or url=="detail://intro" then
                pane.activate(url);return true
            end
            return false
        end})
    doc.logicalY=y;doc:setText(text);pane.documents[#pane.documents+1]=doc
    return y+doc.height+8
end
function Page:new(owner)
    local o=Journal.Base.new(self,owner)
    -- The shared header is 55px shorter; use that space for actual content.
    -- Keep the window's original lower boundary, without a blank bottom band.
    o.height=owner:sz(614)
    o.sceneTexture=nil
    o.footerLabel=tx("Reward")
    return o
end
function Page:configureLayout(m)
    -- The original journal scroll controllers remain, but their geometry is
    -- determined by the selected event's actual task/reward availability.
    m.rail=self:px(680);m.listPad=0;m.panelGap=0
    m.rightX=0;m.rightWidth=self.width;m.pad=self:px(24)
    m.topPad=self:px(12);m.footerHeight=self:px(120)
    m.footerY=self.height-m.footerHeight
end
function Page:createChildren()
    -- Preserve the original rich-text, drag/scroll and claim controllers.
    Journal.Base.createChildren(self)
    local function place(p,x,y,w,h,gutter)
        p:setX(self:px(x));p:setY(self:px(y))
        p:setWidth(self:px(w));p:setHeight(self:px(h))
        p.contentWidth=p.width-self:px(gutter or 0)
        p.offset=0
    end
    -- The hero is native to this page; the old independent heading box was
    -- responsible for placing small text over an otherwise empty backdrop.
    self.heading:setVisible(false)
    place(self.document,43,234,635,146,14)
    place(self.list,37,444,663,143,12)
    place(self.reward,750,445,414,86,8)
    place(self.controls,944,533,220,58,0)
    self.controls.isPrimary=true
    self:rebuild()
end
function Page:placeScroll(p,x,y,w,h,gutter)
    p:setX(self:px(x));p:setY(self:px(y))
    p:setWidth(self:px(w));p:setHeight(self:px(h))
    p.contentWidth=p.width-self:px(gutter or 0)
end
function Page:clear()
    for _,pane in ipairs({self.list,self.heading,self.document,self.reward,self.controls})do
        if pane then pane:clearRichText();pane.draws={};pane.hits={};pane.contentHeight=0 end
    end
end
function Page:request()MACE.request(true)end
function Page:action(url)
    if type(url)~="string" then return end
    if url=="detail://rules" or url=="detail://intro" then
        self.showRules=url=="detail://rules"
        self.document.offset=0
        self:rebuild()
        return
    end
    local id=url:match("^event://select/([%w_%-]+)$")
    if id then
        if self.selected~=id then
            self.message="";self.document.offset=0;self.reward.offset=0;self.showRules=false
        end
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
    -- The single large hero title is painted with the banner, not in a
    -- separate small journal heading scroll pane.
    self.heroTitle=title or ""
    self.heroStatus=status or ""
    self.heading:setVisible(false)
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
    return cards
end
-- Goal geometry follows task objectives; only the slim count bar is additional.
function Page:progress(pane,row,y,width)
    -- One complete task card. All progress and action URLs remain server-owned.
    local px=function(v)return self:px(v)end
    local top=y+self:px(4)
    local cardW=width
    local cardH=px(73)
    local action=row.action
    local actionW=action and px(140) or 0
    Kit.fill(pane,0,top,cardW,cardH,{r=.111,g=.105,b=.096,a=.93},.93)
    Kit.edge(pane,0,top,cardW,cardH,colors.BorderSoft,.45)
    Journal.art(pane,row.done and "Journal_Done" or "Journal_Target",
        px(12),top+px(13),px(32),px(32),1)
    local available=math.max(px(110),cardW-px(76)-actionW)
    Journal.caption(pane,Style.fit(row.label or "",UIFont.Medium,18*self.unit,available),
        px(57),top+px(11),18,colors.Text,available,UIFont.Medium)
    local current=tonumber(row.current) or 0
    local target=tonumber(row.target) or 0
    local amount=tostring(row.current or 0).." / "..tostring(row.target or 0)
    Journal.caption(pane,amount,px(57),top+px(45),15,
        row.done and colors.Success or colors.Action,px(90))
    if target>0 then
        Kit.meter(pane,px(152),top+px(51),math.max(px(55),available-px(114)),px(7),
            current/target,self.unit)
    end
    if action then
        Journal.button(pane,action.url,cardW-actionW-px(10),top+px(18),actionW,px(36),
            action.text or tx("Submit"),not action.url,false)
    end
    return top+cardH+self:px(7)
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
            -- The only collectible reward uses the existing independent claim.
        elseif row.kind=="heading" then
            if not row.singleStage then
                Journal.caption(pane,row.label or "",self:px(8),y+self:px(5),17,
                    colors.Action,width-self:px(14),UIFont.Medium)
                y=y+self:px(30)
            end
            if row.status and row.status~="" then
                Journal.caption(pane,row.status,self:px(8),y,14,colors.TextMuted,
                    width-self:px(14))
                y=y+self:px(20)
            end
        elseif row.kind=="progress" then
            -- Keep the server's exchange action next to its prerequisite.
            local nextRow=rows[i+1]
            if nextRow and nextRow.kind=="reward" and not nextRow.collectible then
                local copy={};for k,v in pairs(row)do copy[k]=v end
                copy.action={text=nextRow.text,url=nextRow.url};row=copy;i=i+1
            end
            y=self:progress(pane,row,y,width)
        elseif row.kind=="goal" then
            local begin=#pane.draws+1
            local top=y+self:px(4)
            local finish=Kit.liveRows(pane,{row},top+self:px(9),width-self:px(14),self.unit)
            local h=math.max(self:px(74),finish-top+self:px(10))
            -- Insert the card behind the already generated goal icons/text.
            table.insert(pane.draws,begin,{kind="rect",x=0,y=top,w=width,h=h,
                color=Kit.rgba({r=.111,g=.105,b=.096,a=.93})})
            table.insert(pane.draws,begin+1,{kind="border",x=0,y=top,w=width,h=h,
                color=Kit.rgba({r=colors.BorderSoft.r,g=colors.BorderSoft.g,
                    b=colors.BorderSoft.b,a=.45})})
            y=top+h+self:px(7)
        elseif row.kind=="reward" then
            y=self:inlineReward(pane,row,y,width)
        elseif row.kind=="submit" and row.url then
            Journal.button(pane,row.url,width-self:px(157),y,self:px(151),self:px(38),
                row.text,false,false)
            y=y+self:px(48)
        end
        i=i+1
    end
    return y
end
-- Executable rows depend exclusively on the selected JSON event ID.
-- TXT insertion markers remain valid legacy source text, but no longer
-- control where tasks, exchanges, progress or rewards appear in the UI.
function Page:prepare(row)
    self.footerRow=nil;self.footerVisible=false;self.lastSection=nil
    self.liveRowsData={}
    if row.kind=="activity" or row.kind=="campaign" then
        self.liveRowsData=V.rows(row.kind,row.id) or {}
    end
    local count=0
    for _,r in ipairs(self.liveRowsData) do
        if r.collectible and r.rewardLabel and r.rewardLabel~="" then
            count=count+1;self.footerRow=r
        end
    end
    if count~=1 then self.footerRow=nil end
    self.footerVisible=self.footerRow~=nil
end
function Page:description(row)
    if not row then return "","" end
    -- Servers with the new projection send it once per catalog revision.
    -- Compatibility with previously published servers uses the same pure
    -- parser locally, without requiring a coordinated server upgrade.
    if row.kind=="note" then return V.label(row.body),"" end
    local intro,rules=Intro.split(V.label(row.body))
    if row.intro then intro=V.label(row.intro) end
    if row.rules then rules=V.label(row.rules) end
    return intro,rules
end
function Page:drawDescription()
    local pane=self.document
    local width=pane.contentWidth-self:px(8)
    local text=self.showRules and self.rulesText or self.introText
    local y=richText(pane,text or "",0,width)
    if (text or ""):match("%S")==nil then
        Journal.caption(pane,getText("IGUI_MewrenActivity_IntroEmpty"),self:px(4),self:px(6),17,
            colors.TextMuted,width)
        y=math.max(y,self:px(30))
    end
    if self.rulesText and self.rulesText:match("%S") then
        -- An optional link retains legacy participation restrictions. Most
        -- short descriptions display fully without any scroll bar.
        local label=getText(self.showRules and "IGUI_MewrenActivity_BackToIntro"
            or "IGUI_MewrenActivity_ViewRules")
        local url=self.showRules and "detail://intro" or "detail://rules"
        local buttonWidth=self:px(150)
        local at=math.max(y+self:px(6),self:px(10))
        Journal.button(pane,url,width-buttonWidth,at,buttonWidth,self:px(31),label,false,false)
        y=at+self:px(38)
    end
    return y
end
function Page:rebuild()
    if not self.list then return end
    self:clear();self.footerVisible=false;self.footerRow=nil
    self.liveRowsData={}
    self.imageVersion=ImageAdapter.version()
    local data,catalog=V.data(),V.catalog()
    local chosen,first
    local requested=self.owner and self.owner.pendingEventId
    for _,row in ipairs(catalog) do
        if row.visible~=false then
            first=first or row
            if row.id==(requested or self.selected) then chosen=row end
        end
    end
    if requested and chosen then self.owner.pendingEventId=nil end
    chosen=chosen or first
    if (not self.selectedRow or self.selectedRow.id~=(chosen and chosen.id)) then
        self.showRules=false
        if self.document then self.document.offset=0 end
    end
    self.selected=chosen and chosen.id or nil
    self.displayedEvent=nil
    self.liveCode=chosen and V.code(chosen) or nil
    self.selectedRow=chosen
    if chosen and not V.conflict() then self:prepare(chosen) end
    self.hasTasks=false;self.taskHeight=0
    self.introText,self.rulesText=self:description(chosen)
    local previews={}
    for _,r in ipairs(self.liveRowsData or {}) do
        if r.kind=="progress" or r.kind=="goal" or r.kind=="submit"
            or (r.kind=="reward" and r.collectible) then
            self.hasTasks=true
        end
        if r.kind=="reward" and r.collectible then
            for _,reward in ipairs(self:rewardCards(r)) do
                previews[#previews+1]=reward
            end
        end
    end
    self.rewardVisible=#previews>0 or self.footerRow~=nil
    if self.hasTasks then
        -- A whole-width information row now gives descriptions about five to
        -- six comfortable lines instead of the previous 87px viewport.
        self:placeScroll(self.document,42,232,623,148,12)
        self:placeScroll(self.list,36,439,self.rewardVisible and 664 or 1136,156,12)
        self:placeScroll(self.reward,750,445,414,self.footerRow and 86 or 141,10)
        self:placeScroll(self.controls,944,533,220,58,0)
    else
        self:placeScroll(self.document,43,233,637,330,14)
    end
    self:drawHeader(chosen and V.label(chosen.title) or tx("Events"),
        chosen and V.status(self.liveCode,V.effect(chosen.id) or chosen) or "")
    local dy=0
    if V.conflict() then
        self.hasTasks=false;self.footerRow=nil;self.rewardVisible=false
        dy=Journal.lines(self.document,tx("Conflict"),0,0,17,
            colors.Danger,self.document.contentWidth)
    elseif chosen then
        dy=self:drawDescription()
        -- Models are independent of the old [[campaign:id]] and
        -- [[activity:id]] insertion directives in the TXT.
        if self.hasTasks then
            self.taskHeight=self:liveRows(self.list,self.liveRowsData or {},0,
                self.list.contentWidth-self:px(6))+self:px(4)
        end
        if data and data.health=="ok" then self.displayedEvent=chosen end
    else
        dy=Journal.lines(self.document,data and
            ((data.health=="config_error" or data.health=="stale")
                and tx("ConfigError") or tx("Empty")) or tx("Loading"),
            0,0,17,colors.TextMuted,self.document.contentWidth)
    end
    if self.message and self.message~="" then
        dy=Journal.lines(self.document,self.message,0,dy+self:px(8),
            16,colors.Action,self.document.contentWidth)
    end
    self.document.contentHeight=dy+self:px(14)
    self.list.contentHeight=(self.taskHeight or 0)+self:px(12)
    self.reward.draws={};self.reward.hits={};self.reward.contentHeight=0
    if self.rewardVisible then
        local pane=self.reward
        if #previews>0 then
            local gap=self:px(10)
            local cols=math.min(4,math.max(1,#previews))
            local cardW=math.floor((pane.contentWidth-gap*(cols-1))/cols)
            local cardH=self:px(89)
            for index,reward in ipairs(previews) do
                local col=(index-1)%cols
                local line=math.floor((index-1)/cols)
                local x=col*(cardW+gap)
                local y=line*(cardH+self:px(9))
                Journal.art(pane,"Mainline_RewardCard",x,y,cardW,cardH,.90)
                local icon=self:px(46)
                pane.draws[#pane.draws+1]={kind="rewardIcon",x=x+(cardW-icon)/2,
                    y=y+self:px(5),w=icon,h=icon,item=reward.item,
                    currency=reward.currency,provider=reward.provider}
                Journal.caption(pane,Style.fit(reward.label or "",UIFont.Small,
                    12*self.unit,cardW-self:px(9)),x+self:px(5),y+self:px(61),12,
                    colors.Text,cardW-self:px(9))
                if reward.amount and reward.amount~=1 then
                    Journal.caption(pane,"x"..tostring(reward.amount),x+self:px(7),
                        y+self:px(44),12,colors.Action,cardW-self:px(10))
                end
            end
            pane.contentHeight=math.ceil(#previews/cols)*(cardH+self:px(9))
        elseif self.footerRow and self.footerRow.rewardLabel then
            pane.contentHeight=Journal.lines(pane,self.footerRow.rewardLabel,0,
                self:px(5),17,colors.Text,pane.contentWidth)+self:px(9)
        end
    end
    if self.footerRow and self.hasTasks then
        self:drawPrimary(buttonLabel(self.footerRow),self.footerRow.url,
            not self.footerRow.url)
    end
    self.list:setVisible(self.hasTasks)
    self.reward:setVisible(self.hasTasks and self.rewardVisible)
    self.controls:setVisible(self.hasTasks and self.footerRow~=nil)
    for _,pane in ipairs({self.document,self.list,self.reward,self.controls}) do
        pane.offset=math.max(0,math.min(pane.offset,pane:limit()))
        pane:positionRichText()
    end
end
local function displayCategory(row)
    if not row then return "" end
    local keys={campaign="CatalogCampaign",effect="CatalogEffect",
        note="CatalogNotice",activity="CatalogActivity"}
    local key="IGUI_MewrenActivity_"..(keys[row.kind] or "CatalogActivity")
    local localized=getText(key)
    return localized~=key and localized or "Activity"
end
function Page:prerender()
    ISPanel.prerender(self)
    local u=self.unit
    local px=function(v)return self:px(v) end
    local row=self.selectedRow
    local function fill(x,y,w,h,a,r,g,b)
        self:drawRect(px(x),px(y),px(w),px(h),a,r,g,b)
    end
    local function label(text,x,y,font,tone,size,w)
        if not text then return end
        local value=tostring(text)
        if w then value=Style.fit(value,font,size*u,px(w)) end
        Style.text(self,value,px(x),px(y),font,tone,size*u,true)
    end
    local function thinFrame(x,y,w,h)
        -- The worn-gold poster frame is used sparingly at low opacity;
        -- no separate heavy JournalFrame is placed around each section.
        Style.skin(self,"PosterFrame",px(x),px(y),px(w),px(h),px(10),.56)
    end
    local function section(key,fallback,x,y,icon)
        if icon then Style.icon(self,icon,px(x),px(y),px(22),1) end
        local token="IGUI_MewrenActivity_"..key
        local value=getText(token)
        if value==token then value=fallback end
        label(value,x+32,y-1,UIFont.Medium,colors.Action,22,500)
    end
    -- The three pages retain the one outer shell and shared 80px header.
    -- This page never draws a separate window title/header scene.
    -- HERO: one real banner, or a neutral black canvas. Never random scenery.
    local hx,hy,hw,hh=20,10,1168,165
    fill(hx,hy,hw,hh,1,.029,.029,.029)
    local poster
    if row then
        for _,slide in ipairs((V.banners() or {}).slides or {}) do
            if slide.eventId==row.id and (slide.detailImage or slide.image) then
                poster=Images.imageTexture(slide.detailImage or slide.image)
                if poster then break end
            end
        end
    end
    if poster then
        -- Real posters may already carry authored headings and lighting;
        -- preserve their colors instead of painting a heavy fake overlay.
        Style.cover(self,poster,px(hx),px(hy),px(hw),px(hh),1)
    end
    thinFrame(hx,hy,hw,hh)
    -- The parent's standard return button occupies the left of the hero.
    -- Text begins after it and always comes from the selected server record.
    if not poster then
        -- Artwork banners already include their authored event typography.
        -- Do not stamp a second title over a real event's poster artwork.
        if row then
            label(displayCategory(row),205,38,UIFont.Small,colors.Action,18,660)
            label(self.heroTitle or V.label(row.title),205,76,UIFont.Large,
                colors.Text,36,830)
        else
            label(self.heroTitle,225,76,UIFont.Large,colors.Text,32,850)
        end
    end

    -- ONE continuous information band. The right-hand side is a column of
    -- metadata in the same panel, not a second framed journal window.
    local infoY=185
    local infoH=self.hasTasks and 207 or 407
    fill(20,infoY,1168,infoH,.80,.086,.081,.076)
    thinFrame(20,infoY,1168,infoH)
    if self.showRules then
        section("Rules","Activity rules",42,194,"Journal_Target")
    else
        section("Intro","About the activity",42,194,"Journal_Target")
    end
    if self.hasTasks then
        fill(689,202,1,170,.48,.52,.46,.34)
    end
    if row then
        local mx=self.hasTasks and 718 or 743
        label(self.heroStatus,mx,208,UIFont.Medium,activeColor(self.liveCode),19,412)
        local when=V.time(row)
        if type(when)=="string" then
            label(when:gsub("\n.*",""),mx,245,UIFont.Small,
                colors.TextMuted,16,self.hasTasks and 428 or 387)
        end
        -- A task's numeric progress appears only inside its task card.
        -- The information band shows status/time, never the first task again.
        if row.kind=="effect" then
            local e=V.effect(row.id)
            if e and type(e.multiplier)=="number" then
                label(tx("KillMultiplier")..tostring(e.multiplier),mx,278,
                    UIFont.Small,colors.Action,17,400)
            end
        end
    end
    if self.hasTasks then
        -- Tasks and reward layouts adapt to what the server actually defines.
        local lowerY=408
        local lowerH=189
        local tasksW=self.rewardVisible and 692 or 1168
        fill(20,lowerY,tasksW,lowerH,.78,.082,.080,.075)
        thinFrame(20,lowerY,tasksW,lowerH)
        section("Objectives","Activity tasks",39,415,"Journal_Target")
        if self.rewardVisible then
            fill(729,lowerY,459,lowerH,.78,.082,.080,.075)
            thinFrame(729,lowerY,459,lowerH)
            section("Rewards","Rewards",746,415,"Journal_Gift")
        end
    end
    if self.imageVersion~=ImageAdapter.version() then self:rebuild() end
    if self.displayedEvent and self.owner and self.owner:getIsVisible()
        and self:getIsVisible() and self.owner.section=="detail" then
        MACE.markDisplayed(self.displayedEvent)
    end
end

return Page
