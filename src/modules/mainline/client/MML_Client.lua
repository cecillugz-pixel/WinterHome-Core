-- WinterHome Survivor Handbook V3.2: second-generation route-board view.
-- Adapts directly to the real MAC_TaskJournal.Base and MML_JournalStyle interfaces.
-- Zero polling loops; zero hardcoded player-facing Chinese strings (pure getText keys);
-- supports all 15 chapters, current-chapter auto-focus, Chapter 8 parallel mode,
-- unopened Ch 11-15 notice, separated legacy recheck vs claim actions,
-- progress delta sync, and HUD red-dot updates via MAC_TaskNotifications.
if isServer and isServer() then return {} end

local T = require "MewrenActivity/MAC_Transport"
local Core = require "MewrenActivity/Mainline/MML_Core"
local Notifications = require "MewrenActivity/MAC_TaskNotifications"
local Style = require "MewrenActivity/Mainline/MML_JournalStyle"
local Journal = require "MewrenActivity/MAC_TaskJournal"
local caption, lines, art, hit = Journal.caption, Journal.lines, Journal.art, Journal.hit
local Theme = require "MewrenActivity/MAC_UITheme"
local colors = Style.colors

MML_Client = MML_Client or {}
local C = MML_Client
if C.loaded then return C end
C.loaded = true

local data, view, requestedAt, actedAt = nil, nil, -10000, -10000
C.state = nil
C.view = nil

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    if getTimestamp then return getTimestamp() * 1000 end
    return 0
end

local function tr(key)
    if getText then
        return getText(key)
    end
    return key
end

local function resolveRewards(rewards)
    if type(rewards) ~= "table" then return {} end
    local out = {}
    for i, r in ipairs(rewards) do
        if type(r) == "table" and type(r.label) == "string" and r.label:match("^IGUI_") then
            local cp = {}
            for k, v in pairs(r) do cp[k] = v end
            cp.label = tr(r.label)
            out[i] = cp
        else
            out[i] = r
        end
    end
    return out
end

local function formatServerMessage(code)
    if type(code) ~= "string" or code == "" then return nil, nil end
    -- Ordinary progress updates are NOT errors; never show a red banner for them.
    if code == "progress_updated" then return nil, nil end
    if code == "missing_items" then
        return tr("IGUI_MewrenTasks_NoItems"), colors.Danger
    elseif code == "review_required" then
        return tr("IGUI_MewrenTasks_ReviewRequired"), colors.Danger
    elseif code == "max_claimed" then
        return tr("IGUI_MewrenMainline_MaxClaimed"), colors.Danger
    elseif code == "inventory_full" or code == "wallet_full" or code == "balance_full" or code == "not_enough_space" then
        return tr("IGUI_MewrenTasks_WalletFull"), colors.Danger
    elseif code == "modstorage_unavailable" then
        return tr("IGUI_MewrenMainline_StorageUnavailable"), colors.Danger
    elseif code == "corrupt_save" then
        return tr("IGUI_MewrenMainline_SaveCorrupt"), colors.Danger
    elseif code == "storage_io_error" or code == "storage_error" or code:match("^storage_error:") or code == "archive_write_failed" then
        return tr("IGUI_MewrenTasks_StorageError"), colors.Danger
    elseif code == "identity_unavailable" then
        return tr("IGUI_MewrenMainline_Text006"), colors.Danger
    elseif code == "config_unavailable" then
        return tr("IGUI_MewrenMainline_Text010"), colors.Danger
    elseif code == "busy" then
        return tr("IGUI_MewrenTasks_Busy"), colors.Action
    elseif code == "not_completed" then
        return tr("IGUI_MewrenTasks_GoalIncomplete"), colors.Danger
    elseif code == "submitted" then
        return tr("IGUI_MewrenTasks_Submitted"), colors.Success
    elseif code == "claimed" or code == "legacy_claimed" then
        return tr("IGUI_MewrenMainline_ClaimedOk"), colors.Success
    elseif code == "legacy_rechecked_settled" then
        return tr("IGUI_MewrenMainline_LegacyRecheckedSettled"), colors.Success
    elseif code == "legacy_rechecked_ready" then
        return tr("IGUI_MewrenMainline_LegacyRecheckedReady"), colors.Success
    elseif code == "confirmed" then
        return tr("IGUI_MewrenMainline_ConfirmedOk"), colors.Success
    elseif code == "reward_resolved" or code == "submission_resolved" then
        return tr("IGUI_MewrenMainline_ResolvedOk"), colors.Success
    elseif code == "chapter_unopened" then
        return tr("IGUI_MewrenJournal_Locked"), colors.Danger
    elseif code == "already_completed" then
        return tr("IGUI_MewrenTasks_GoalReady"), colors.Success
    elseif code == "already_claimed" then
        return tr("IGUI_MewrenTasks_AlreadyClaimed"), colors.Action
    else
        -- Never expose raw internal error codes or file paths to players
        return tr("IGUI_MewrenMainline_Text036"), colors.Danger
    end
end

local function send(kind, args)
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not player then return end
    return T.send(player, Core.MODULE, kind, args or {})
end

local function computeClaimableCount(st)
    if type(st) ~= "table" then return 0 end
    local count = 0
    if type(st.pendingLegacy) == "table" then
        for _, leg in ipairs(st.pendingLegacy) do
            if leg.status ~= "review" and leg.status ~= "attempting" then count = count + 1 end
        end
    end
    if type(st.chapters) == "table" then
        for _, ch in ipairs(st.chapters) do
            if ch.available and type(ch.tasks) == "table" then
                for _, t in ipairs(ch.tasks) do
                    if t.claimable then count = count + 1 end
                end
            end
        end
    end
    return count
end

local function syncNotifications(st)
    if type(st) ~= "table" then return end
    local count = type(st.claimableCount) == "number" and st.claimableCount or computeClaimableCount(st)
    Notifications.update("main", {
        claimableCount = count,
        configured = st.configured ~= false,
        enabled = st.enabled ~= false,
        error = st.error,
    })
end

Notifications.register("main", function() send("attention") end)

function C.hasClaimableRewards()
    return Notifications.hasRewards("main")
end

function C.request(force)
    local now = nowMs()
    if not force and now >= requestedAt and (now - requestedAt) < 500 then return end
    requestedAt = now
    send("status")
end

local function findChapterById(st, chId)
    for idx, ch in ipairs(st and st.chapters or {}) do
        if ch.id == chId then return ch, idx end
    end
    return nil, nil
end

local function findTaskById(st, taskId)
    for idx, ch in ipairs(st and st.chapters or {}) do
        for _, t in ipairs(ch.tasks or {}) do
            if t.id == taskId then return t, ch, idx end
        end
    end
    return nil, nil, nil
end

local function findLegacyById(st, legacyId)
    for _, leg in ipairs(st and st.pendingLegacy or {}) do
        if leg.legacyId == legacyId then return leg end
    end
    return nil
end

local function bestTaskInChapter(ch)
    if not ch or type(ch.tasks) ~= "table" or #ch.tasks == 0 then return nil end
    for _, t in ipairs(ch.tasks) do
        if t.claimable then return t.id end
    end
    for _, t in ipairs(ch.tasks) do
        if t.status == "active" then return t.id end
    end
    return ch.tasks[1].id
end

local function lastAvailableChapter(st)
    local last = nil
    for _, ch in ipairs(st and st.chapters or {}) do
        if ch.available and (ch.status == "active" or ch.status == "completed") then last = ch end
    end
    if not last then
        for _, ch in ipairs(st and st.chapters or {}) do
            if ch.available then last = ch end
        end
    end
    return last
end

local function preferredSelection(st)
    if type(st) ~= "table" or type(st.chapters) ~= "table" or #st.chapters == 0 then return nil end
    local curIdx = tonumber(st.currentChapterIdx) or 1
    local curCh = st.chapters[curIdx]
    if curCh and curCh.available then
        local tid = bestTaskInChapter(curCh)
        if tid then return "task:" .. tid end
    end
    for _, ch in ipairs(st.chapters) do
        if ch.available then
            for _, t in ipairs(ch.tasks or {}) do
                if t.claimable then return "task:" .. t.id end
            end
        end
    end
    for _, leg in ipairs(st.pendingLegacy or {}) do
        if leg.status ~= "review" and leg.status ~= "attempting" then return "legacy:" .. leg.legacyId end
    end
    local fallbackCh = lastAvailableChapter(st)
    if fallbackCh then
        local tid = bestTaskInChapter(fallbackCh)
        if tid then return "task:" .. tid end
        return "chapter:" .. fallbackCh.id
    end
    return nil
end

MML_View = Journal.Base:derive("MML_View")
local V = MML_View

-- Pilot: all new painting stays in the handbook. Other journal views remain unchanged.
local function box(p,x,y,w,h,r,g,b,a,border)
    if w<=0 or h<=0 then return end
    p.draws[#p.draws+1]={kind=border and "border" or "rect",x=x,y=y,w=w,h=h,color={r,g,b,a or 1}}
end
local function done(t)
    return t.status=="claimed" or (t.status=="completed" and not t.claimable)
end
local function counts(ch)
    local n=0
    for _,t in ipairs(ch and ch.tasks or {}) do if done(t) then n=n+1 end end
    return n,#(ch and ch.tasks or {})
end
local function taskLabel(t)
    return string.format("[%s] %s",tostring(t.designId or t.id),tostring(t.title or t.id))
end
local qualityLoaded,Quality=pcall(require,"Core/WH_ItemMeta")
local function card(r)
    -- The reward has a type, not a live inventory instance. The registry
    -- checks fixed types first and protects instance-dependent resolvers.
    if r.item and qualityLoaded and Quality then
        local tier=Quality.getTier({getFullType=function() return r.item end})
        if tier then return "UI2/Card"..string.format("%d",tier) end
    end
    return "UI2/Card1"
end
local function quantity(r)
    if r.amount==nil then return "" end
    return tr("IGUI_MewrenMainline_Text005"):gsub("%s","")..tostring(r.amount)
end
local function fitted(p,text,x,cy,w,size,c,font,center)
    font=font or UIFont.Medium
    local measured=Style.width(text,font,size*p.unit)
    size=size*math.min(1,w/math.max(1,measured))
    if center then x=x+math.max(0,w-measured)/2 end
    caption(p,text,x,cy-size*p.unit/2,size,c,nil,font)
end
local function icon(p,r,x,y,size)
    p.draws[#p.draws+1]={kind="rewardIcon",x=x,y=y,w=size,h=size,item=r.item,currency=r.currency,provider=r.provider}
end

local PilotScroll=Journal.Scroll:derive("MML_RouteScroll")
function PilotScroll:prerender()
    Journal.Scroll.prerender(self)
    if not self:isMouseOver() then return end
    local url=self:hit(self:getMouseX(),self:getMouseY())
    if not url then return end
    for _,target in ipairs(self.hits) do
        if target.url==url then
            local y=math.max(0,target.y1-self.offset)
            local bottom=math.min(self.height,target.y2-self.offset)
            if bottom>y then
                self:drawRectBorder(target.x1,y,target.x2-target.x1,bottom-y,.65,.72,.60,.40)
            end
            return
        end
    end
end

function V:new(owner)
    local o=ISPanel.new(self,owner:px(38),owner:contentY(181),owner:sz(1614),owner:sz(757))
    o.owner=owner;o.background=false;o.border=false;o.autoFocus=true
    return o
end
function V:createChildren()
    if self.childrenReady then return end
    self.childrenReady=true;ISPanel.createChildren(self)
    self.unit=Style.unit(self.owner)
    self.sceneX=self:px(361)
    self.sceneWidth=self:px(347)
    self.rightX=self:px(729)
    self.rightWidth=self:px(870)
    local function pane(x,y,w,h,scroll)
        local p=PilotScroll:new(x,y,w,h)
        p.unit=self.unit;p.contentWidth=w-(scroll and self:px(12) or 0)
        p:initialise();p:instantiate();p:setWantMouseEvents(true);self:addChild(p)
        p.activate=function(url) self:action(url) end
        p.onMouseWheel=function(sc,delta)
            sc.offset=math.max(0,math.min(sc:limit(),sc.offset+delta*self:px(48)))
            return true
        end
        return p
    end
    self.list=pane(0,0,self:px(350),self.height,true)
    self.scene=pane(self.sceneX+self:px(18),self:px(558),self:px(323),self:px(177),true)
    self.heading=pane(self.rightX,self:px(45),self:px(882),self:px(252),true)
    self.document=pane(self:px(757),self:px(324),self:px(834),self:px(155),true)
    self.reward=pane(self:px(757),self:px(486),self:px(834),self:px(185),true)
    self.controls=pane(self:px(757),self:px(679),self:px(828),self:px(63),false)
    self:rebuild()
end
function V:cacheChapter(ch,task)
    local p=self.scene
    self.sceneTitle=nil
    if not ch then return end
    local name=ch.shortName or ch.title or ch.id
    self.sceneTitle=name
    self.sceneSize=math.min(57*self.unit, self:px(295)/math.max(1,Style.width(name,UIFont.Large,1)))
    self.number=tr("IGUI_WH_BookPrefix")..string.format("%02d",ch.order or 0)..tr("IGUI_WH_BookSuffix")
    local text=task and task.guideText
    if not text or text=="" then text=task and task.conditionText or "" end
    p.contentHeight=lines(p,text,0,0,20,colors.Text,p.contentWidth,UIFont.Medium)+self:px(4)
end
function V:prerender()
    ISPanel.prerender(self)
    local u=self.unit or 1
    local function image(name,x,y,w,h)
        Theme.DrawTexture(self,"UI2/"..name,x,y,w,h,1)
    end
    image("Watch",self.sceneX,0,self.sceneWidth,self.height)
    image("Veil",self.sceneX,0,self.sceneWidth,self.height)
    self:drawRectBorder(self.sceneX,0,self.sceneWidth,self.height,.6,.22,.22,.23)
    if self.sceneTitle then
        image("Spine",self:px(379),self:px(439),self:px(4),self:px(90))
        image("Rule",self:px(379),self:px(544),self:px(310),self:px(2))
        Style.text(self,self.number,self:px(401),self:px(438),UIFont.Medium,colors.Action,26*u,true)
        Style.text(self,self.sceneTitle,self:px(401),self:px(500)-self.sceneSize/2,UIFont.Large,colors.Action,self.sceneSize,true)
    end
    image("Detail",self.rightX,self:px(314),self.rightWidth,self:px(443))
    if self.routeTitle then
        image("Route",self:px(745),self:px(7),self:px(33),self:px(33))
        Style.text(self,self.routeTitle,self:px(790),self:px(7),UIFont.Medium,colors.Action,27*u,true)
        Style.text(self,self.routeChapter,self.routeCaptionX,self:px(9),UIFont.Medium,colors.TextMuted,24*u,true)
    end
end

local function chapterSelectable(ch)
    return ch and ch.available and (ch.status=="active" or ch.status=="completed")
end

function V:action(url)
    if type(url) ~= "string" then return end
    local selectKey = url:match("^mainline://select/(.+)$")
    if selectKey then
        local selTid = selectKey:match("^task:(.+)$")
        if selTid then
            local _, selCh = findTaskById(data, selTid)
            if not chapterSelectable(selCh) then return end
        end
        self.selected = selectKey
        self.feedbackText = nil
        self.feedbackColor = nil
        if self.document then self.document.offset = 0 end
        if self.reward then self.reward.offset = 0 end
        if self.controls then self.controls.offset = 0 end
        self.autoFocus = false
        self:rebuild()
        return
    end
    local chapterId=url:match("^mainline://chapter/(.+)$")
    if chapterId then
        local ch=findChapterById(data,chapterId)
        if not chapterSelectable(ch) then return end
        local tid=bestTaskInChapter(ch)
        self.focusRoute=nil
        self.selected=tid and ("task:"..tid) or ("chapter:"..ch.id)
        self.feedbackText=nil;self.feedbackColor=nil
        for _,p in ipairs({self.heading,self.document,self.reward,self.controls}) do p.offset=0 end
        self.autoFocus=false
        self:rebuild()
        return
    end
    local action, targetId = url:match("^mainline://([%w_]+)/(.+)$")
    if not data or (action ~= "claim" and action ~= "claim_legacy" and action ~= "recheck_legacy" and action ~= "submit" and action ~= "confirm") then
        return
    end
    local now = nowMs()
    if now >= actedAt and (now - actedAt) < 600 then return end
    actedAt = now
    if action == "claim_legacy" or action == "recheck_legacy" then
        send(action, { legacyId = targetId })
    else
        send(action, { taskId = targetId })
    end
end

local function taskStatusLabel(task, available)
    local status = task and task.status or nil
    if not available or status == "unopened" then return tr("IGUI_MewrenJournal_Locked") end
    if status == "claimed" then return tr("IGUI_MewrenJournal_Completed") end
    if status == "completed" then
        return (task and task.claimable) and tr("IGUI_MewrenMainline_Text061") or tr("IGUI_MewrenJournal_Completed")
    end
    if status == "active" then return tr("IGUI_MewrenTasks_StatusInProgress") end
    return tr("IGUI_MewrenJournal_Locked")
end

function V:drawChapterNav(p,ch,idx,y)
    local active=self.displayChapter==ch and not self.displayLegacy
    local h,w=self:px(45),p.contentWidth
    local locked=not chapterSelectable(ch)
    local n,total=counts(ch)
    local c=active and colors.Action or (locked and colors.TextMuted or colors.Text)
    if active then
        art(p,"UI2/Tab",0,y,w,h)
        self.selectedNavY=y
    else
        box(p,self:px(8),y+h-1,w-self:px(20),1,.25,.25,.25,.65)
    end
    local glyph=active and "Diamond" or (locked and "Lock" or (ch.status=="completed" and "Done" or "Circle"))
    art(p,"UI2/"..glyph,self:px(18),y+(h-self:px(26))/2,self:px(26),self:px(26))
    fitted(p,ch.title or ch.id,self:px(61),y+h/2,w-self:px(118),23,c)
    fitted(p,tostring(n).."/"..tostring(total),w-self:px(52),y+h/2,self:px(46),20,c,UIFont.Small,true)
    for _,t in ipairs(ch.tasks or {}) do
        if ch.available and t.claimable then
            p.draws[#p.draws+1]={kind="reward_notification",x=w-self:px(12),y=y+self:px(2),w=self:px(10),h=self:px(10)}
            break
        end
    end
    if not locked then hit(p,"mainline://chapter/"..ch.id,0,y,w,h) end
    return y+h
end

local function button(p,url,x,y,w,h,label,disabled,gift)
    local u=p.unit
    art(p,disabled and "UI2/Disabled" or "UI2/Action",x,y,w,h)
    local c=disabled and colors.TextMuted or colors.Action
    local pad=12*u
    local size=gift and 26 or 21
    if gift then
        local left=math.max(pad,(w-Style.width(label,UIFont.Medium,size*u)-46*u)/2)
        art(p,disabled and "UI2/QuietGift" or "UI2/Gift",x+left,y+(h-32*u)/2,32*u,32*u)
        local dx=left+44*u
        fitted(p,label,x+dx,y+h/2,w-dx-pad,size,c)
    else
        fitted(p,label,x+pad,y+h/2,w-2*pad,size,c,UIFont.Medium,true)
    end
    if url and not disabled then hit(p,url,x,y,w,h) end
end

function V:drawRoute(ch)
    local p,w=self.heading,self.heading.contentWidth
    local parallel=ch.parallelMode=="chapter_parallel"
    local title=ch.title or ch.id
    if parallel then title=title..tr("IGUI_MewrenJournal_Separator")..tr("IGUI_MewrenMainline_ChapterParallel") end
    self.routeTitle=tr("IGUI_WH_BookRoute")
    self.routeCaptionX=self:px(805)+Style.width(self.routeTitle,UIFont.Medium,27*self.unit)
    self.routeChapter=Style.fit("("..title..")",UIFont.Medium,24*self.unit,self.rightX+w-self.routeCaptionX)
    local h,left=self:px(72),self:px(67)
    local step=self:px(81)
    local y=self:px(9)
    for i,t in ipairs(ch.tasks or {}) do
        local selected=self.selected=="task:"..t.id
        local locked=not ch.available or t.status=="locked" or t.status=="unopened"
        local cy=y+h/2
        local node=self:px(39)
        local live=t.status=="active" or t.status=="completed"
        if not parallel and i<#ch.tasks then
            box(p,node-self:px(1),cy,self:px(2),step,.51,.48,.41,.72)
        end
        if live and not parallel and i>1 then art(p,"UI2/Link",node-self:px(1),cy-step,self:px(2),step) end
        if live then art(p,"UI2/Glow",node-h/2,y,h,h) end
        local glyph=done(t) and "Done" or (live and "Live" or "Idle")
        art(p,"UI2/"..glyph,node-self:px(18),cy-self:px(18),self:px(36),self:px(36))
        if locked then art(p,"UI2/Lock",node-self:px(10),cy-self:px(10),self:px(20),self:px(20)) end
        art(p,selected and "UI2/Selected" or "UI2/Row",left,y,w-left,h)
        if selected then
            art(p,"UI2/Pointer",left-self:px(10),cy-self:px(6),self:px(10),self:px(12))
            if self.focusRoute~=self.selected then
                p.offset=math.max(0,math.min(p.offset,y-self:px(9)))
                p.offset=math.max(p.offset,y+h+self:px(9)-p.height)
                self.focusRoute=self.selected
            end
        end
        local rewards=resolveRewards(t.rewards)
        local cell=math.min(self:px(83),math.floor(self:px(383)/math.max(1,#rewards)))
        local start=w-self:px(147)-cell*#rewards
        local c=selected and colors.Action or (locked and colors.TextMuted or colors.Text)
        fitted(p,taskLabel(t),left+self:px(21),cy,start-left-self:px(32),27,c)
        for j,r in ipairs(rewards) do
            local x=start+(j-1)*cell
            local q=quantity(r)
            art(p,"UI2/Slot",x,cy-self:px(27),cell,self:px(54))
            if #rewards>5 then
                local side=self:px(32)
                icon(p,r,x+(cell-side)/2,cy-self:px(25),side)
                fitted(p,q,x+self:px(2),cy+self:px(15),cell-self:px(4),17,c,UIFont.Small,true)
            else
                local qw=math.min(cell*.56,Style.width(q,UIFont.Small,21*self.unit)+self:px(3))
                local side=math.min(self:px(43),cell-qw-self:px(12))
                icon(p,r,x+(cell-qw-side)/2,cy-side/2,side)
                if q~="" then fitted(p,q,x+cell-qw-self:px(7),cy+self:px(11),qw,21,c,UIFont.Small) end
            end
            if locked then box(p,x,cy-self:px(27),cell,self:px(54),.055,.055,.06,.36) end
        end
        if locked then
            art(p,"UI2/Lock",w-self:px(80),cy-self:px(13),self:px(26),self:px(26))
        else
            local dx=w-self:px(133)
            if done(t) then
                art(p,"UI2/Check",dx,cy-self:px(12),self:px(24),self:px(24))
                dx=dx+self:px(26)
            end
            fitted(p,taskStatusLabel(t,ch.available),dx,cy,w-dx-self:px(12),21,
                done(t) and colors.Success or c,UIFont.Medium,true)
        end
        if t.claimable and ch.available then
            p.draws[#p.draws+1]={kind="reward_notification",x=left+self:px(4),y=y+self:px(4),w=self:px(11),h=self:px(11)}
        end
        hit(p,"mainline://select/task:"..t.id,left,y,w-left,h)
        y=self:px(9+i*81)
    end
    p.contentHeight=y
end

function V:drawRewards(rewards)
    self.footerVisible=true
    local p=self.reward
    box(p,0,0,p.contentWidth,1,.32,.32,.33,.54)
    art(p,"UI2/Gift",0,self:px(11),self:px(30),self:px(30))
    caption(p,tr("IGUI_MewrenMainline_Text017"),self:px(44),self:px(9),27,colors.Action,p.contentWidth-self:px(46),UIFont.Medium)
    rewards=rewards or {}
    local dense=#rewards>4
    local gap=self:px(dense and 6 or 15)
    local w=math.min(self:px(dense and 200 or 182),math.floor((p.contentWidth-3*gap)/4))
    local h=self:px(dense and 59 or 126)
    local side=self:px(dense and 47 or 73)
    for i,r in ipairs(rewards) do
        local x=((i-1)%4)*(w+gap)
        local y=self:px(58)+math.floor((i-1)/4)*(h+gap)
        art(p,card(r),x,y,w,h)
        local label=(r.label or r.item or "").." "..quantity(r)
        local tx=x+self:px(7)
        local maxW=w-self:px(14)
        if dense then
            icon(p,r,tx,y+(h-side)/2,side)
            tx=tx+side+self:px(5)
            maxW=maxW-side-self:px(5)
        else
            icon(p,r,x+(w-side)/2,y+self:px(9),side)
        end
        local size=dense and 18 or 23
        local center=y+(dense and h/2 or self:px(101))
        if Style.width(label,UIFont.Medium,18*self.unit)>maxW then
            local rows=Style.wrap(label,UIFont.Medium,18*self.unit,maxW)
            local first=rows[1] or ""
            fitted(p,first,tx,center-self:px(11),maxW,18,colors.Text,UIFont.Medium,true)
            fitted(p,label:sub(#first+1),tx,center+self:px(11),maxW,18,colors.Text,UIFont.Medium,true)
        else
            fitted(p,label,tx,center,maxW,size,colors.Text,UIFont.Medium,true)
        end
    end
    if #rewards==0 then caption(p,tr("IGUI_MewrenJournal_NoReward"),0,self:px(62),20,colors.TextMuted) end
    p.contentHeight=self:px(58)+math.ceil(#rewards/4)*(h+gap)-gap
end
function V:drawPrimary(label,url,disabled)
    local p=self.controls
    local w=self:px(260)
    button(p,url,p.contentWidth-w,0,w,p.height,label,disabled,true)
    p.contentHeight=p.height
end
function V:drawTaskDetail(pane, task, ch, dy)
    fitted(pane,taskLabel(task),0,dy+self:px(25),pane.contentWidth,39,colors.Action,UIFont.Large)
    box(pane,0,dy+self:px(56),pane.contentWidth,1,.33,.33,.34,.55)
    dy=lines(pane,task.conditionText or task.title or "",0,dy+self:px(66),27,colors.Text,pane.contentWidth,UIFont.Medium)
    local current,target=tonumber(task.progress) or 0,math.max(1,tonumber(task.target) or 1)
    if done(task) then current=target end
    local value=tostring(current).." / "..tostring(target)
    local right=pane.contentWidth
    if ch.available then
        if task.canSubmit then
            right=right-self:px(214)
            button(pane,"mainline://submit/"..task.id,right+self:px(14),dy+self:px(4),self:px(200),self:px(42),tr("IGUI_MewrenMainline_Text014"),false)
        end
        if task.canConfirm then
            right=right-self:px(214)
            button(pane,"mainline://confirm/"..task.id,right+self:px(14),dy+self:px(4),self:px(200),self:px(42),tr("IGUI_MewrenMainline_Confirm"),false)
        end
    end
    local width=right-math.max(self:px(144),Style.width(value,UIFont.Medium,25*self.unit)+self:px(22))
    art(pane,"UI2/Track",0,dy+self:px(18),width,self:px(16))
    if current>0 then art(pane,"UI2/Fill",0,dy+self:px(18),width*math.min(1,current/target),self:px(16)) end
    caption(pane,value,right-Style.width(value,UIFont.Medium,25*self.unit),dy+self:px(13),25,colors.Action,nil,UIFont.Medium)
    dy=dy+self:px(48)
    self:drawRewards(resolveRewards(task.rewards))
    local label, url, disabled
    if not ch.available then
        label = tr("IGUI_MewrenJournal_Locked")
        disabled = true
    elseif task.claimable then
        label = tr("IGUI_MewrenMainline_Text061")
        url = "mainline://claim/" .. task.id
        disabled = false
    elseif task.status == "claimed" then
        label = tr("IGUI_MewrenMainline_Text021")
        disabled = true
    elseif task.status == "completed" then
        label = tr("IGUI_MewrenJournal_Completed")
        disabled = true
    elseif task.status == "locked" then
        label = tr("IGUI_MewrenJournal_Locked")
        disabled = true
    else
        label = tr("IGUI_MewrenJournal_NotClaimable")
        disabled = true
    end
    self:drawPrimary(label, url, disabled)
    return dy
end

function V:drawLegacyDetail(pane, leg, dy)
    local isReview = (leg.status == "review" or leg.status == "attempting")
    local hint = isReview
        and tr("IGUI_MewrenMainline_LegacyReviewHint")
        or tr("IGUI_MewrenMainline_LegacyHint")
    dy = lines(pane, hint, self:px(4), dy, 16, isReview and colors.Danger or colors.Text, math.floor(pane.contentWidth * 0.85))
    self:drawRewards(resolveRewards(leg.rewards))
    local label = isReview and tr("IGUI_MewrenMainline_Recheck") or tr("IGUI_MewrenMainline_Text061")
    local url = (isReview and "mainline://recheck_legacy/" or "mainline://claim_legacy/") .. leg.legacyId
    self:drawPrimary(label, url, false)
    return dy
end

function V:rebuild()
    if not self.list then return end
    local l,p=self.list,self.document
    self.footerVisible=false;self.selectedNavY=nil
    for _,pane in ipairs({l,self.heading,p,self.reward,self.controls,self.scene}) do
        if pane.clearRichText then pane:clearRichText() end
        pane.draws={};pane.hits={};pane.contentHeight=0
    end
    self.displayChapter=nil;self.displayLegacy=nil
    self.totalDone=0;self.totalTasks=0
    local ly,dy=self:px(7),0
    self.routeTitle=nil
    local ch,task,leg
    if data and type(data.chapters)=="table" and #data.chapters>0 then
        self.selected=self.selected or preferredSelection(data)
        local legacyId=self.selected and self.selected:match("^legacy:(.+)$")
        local taskId=self.selected and self.selected:match("^task:(.+)$")
        local chapterId=self.selected and self.selected:match("^chapter:(.+)$")
        if legacyId then leg=findLegacyById(data,legacyId) end
        if taskId then task,ch=findTaskById(data,taskId) end
        if not ch and chapterId then ch=findChapterById(data,chapterId) end
        if ch and not ch.available then ch=nil; task=nil end
        if not ch then
            local cur=data.chapters[tonumber(data.currentChapterIdx) or 1]
            ch=(cur and cur.available) and cur or lastAvailableChapter(data) or data.chapters[1]
            if ch and not task then
                local tid=bestTaskInChapter(ch)
                if tid then task=findTaskById(data,tid) end
            end
        end
        self.displayChapter=ch;self.displayLegacy=leg
        -- Retain the visible legacy reward entry even when all 15 chapters are present.
        if type(data.pendingLegacy)=="table" and #data.pendingLegacy>0 then
            caption(l,tr("IGUI_MewrenMainline_LegacyPending"),self:px(4),ly+self:px(5),15,colors.Action,l.contentWidth-self:px(8))
            ly=ly+self:px(28)
            for _,entry in ipairs(data.pendingLegacy) do
                local selected=entry==leg
                local h=self:px(36)
                if selected then
                    art(l,"UI2/Tab",0,ly,l.contentWidth,h-2)
                    self.selectedNavY=ly
                end
                art(l,(entry.status=="review" or entry.status=="attempting") and "Journal_Lock" or "Journal_Current",self:px(8),ly+self:px(8),self:px(18),self:px(18),1)
                caption(l,entry.title or entry.legacyId,self:px(33),ly+self:px(9),15,selected and colors.Action or colors.Text,l.contentWidth-self:px(39))
                hit(l,"mainline://select/legacy:"..entry.legacyId,0,ly,l.contentWidth,h)
                ly=ly+h
            end
        end
        for idx,row in ipairs(data.chapters) do
            ly=self:drawChapterNav(l,row,idx,ly)
            local n,total=counts(row)
            self.totalDone=self.totalDone+n;self.totalTasks=self.totalTasks+total
        end
    end
    if self.lastSelection~=self.selected then
        self.scene.offset=0;self.lastSelection=self.selected
    end
    self:cacheChapter(ch,task)
    if not task then self.focusRoute=nil end
    self.totalLabel=tostring(self.totalDone).." / "..tostring(self.totalTasks)
    self.document:setHeight(self:px(155))
    if leg then
        self.heading.contentHeight=self.heading.height
        caption(self.heading,tr("IGUI_MewrenMainline_LegacyPending"),0,0,18,colors.Action,self.heading.contentWidth)
    elseif ch then
        self:drawRoute(ch)
    else
        caption(l,tr("IGUI_MewrenMainline_Text047"),0,self:px(8),15,colors.TextMuted,l.contentWidth)
        ly=self:px(36)
    end
    if self.feedbackText and self.feedbackText~="" then
        dy=lines(p,self.feedbackText,0,dy,15,self.feedbackColor or colors.Action,p.contentWidth)
        dy=dy+self:px(5)
    end
    if leg then
        caption(p,leg.title or leg.legacyId,0,dy,22,colors.Action,p.contentWidth,UIFont.Large)
        dy=self:drawLegacyDetail(p,leg,dy+self:px(34))
    elseif task and ch then
        dy=self:drawTaskDetail(p,task,ch,dy)
    elseif ch then
        dy=dy
    else
        local msg,col
        if data and data.error then msg,col=formatServerMessage(tostring(data.error)) end
        dy=lines(p,msg or tr("IGUI_MewrenMainline_Text047"),0,dy,16,col or colors.TextMuted,p.contentWidth)
    end
    l.contentHeight=ly+self:px(6);p.contentHeight=dy+self:px(6)
    if not self.footerVisible then self.document:setHeight(self.height-self.document.y-self:px(12)) end
    self.reward:setVisible(self.footerVisible);self.controls:setVisible(self.footerVisible)
    for _,pane in ipairs({l,self.heading,p,self.reward,self.controls,self.scene}) do
        pane.offset=math.max(0,math.min(pane.offset,pane:limit()))
        pane:positionRichText()
    end
    if self.autoFocus then
        if self.selectedNavY then l.offset=math.max(0,math.min(l:limit(),self.selectedNavY-self:px(70))) end
        p.offset=0;self.reward.offset=0
        self.autoFocus=false
    end
end

function C.attach(owner)
    local v = V:new(owner)
    v:initialise()
    v:instantiate()
    v:createChildren()
    v:setWantMouseEvents(true)
    if data and type(data.chapters) == "table" and #data.chapters > 0 then
        v.selected = preferredSelection(data)
        v.autoFocus = true
        v:rebuild()
    end
    owner:addChild(v)
    owner.mainlineView = v
    view = v
    C.view = v
    v:setVisible(true)
    return v
end

function C.detach(owner)
    local v = (owner and owner.mainlineView) or view
    if v then
        if v.stopDrag then v:stopDrag() end
        if v.scene then v.scene:onMouseUpOutside() end
        for _, pane in ipairs({ v.list, v.scene, v.heading, v.document, v.reward, v.controls }) do
            if pane and pane.clearRichText then pane:clearRichText() end
        end
        if view == v then
            view = nil
            C.view = nil
        end
    end
    if owner then owner.mainlineView = nil end
end

local function applyProgressDelta(args)
    if type(data) ~= "table" or type(data.chapters) ~= "table" or type(args.taskId) ~= "string" then
        return false
    end
    for _, ch in ipairs(data.chapters) do
        for _, t in ipairs(ch.tasks or {}) do
            if t.id == args.taskId then
                if type(args.progress) == "number" then t.progress = args.progress end
                if type(args.target) == "number" then t.target = args.target end
                if args.completed == true then
                    t.status = "completed"
                    t.claimable = true
                    t.canSubmit = false
                    t.canConfirm = false
                end
                data.claimableCount = computeClaimableCount(data)
                return true
            end
        end
    end
    return false
end

local function receive(module, command, args)
    if module ~= Core.MODULE or type(args) ~= "table" then return end
    if command == "attention" then
        syncNotifications(args)
        return
    end
    if command == "progress" then
        if applyProgressDelta(args) then
            syncNotifications(data)
            if view then view:rebuild() end
        end
        return
    end
    if command ~= "status" then return end

    local old = data
    data = args
    C.state = args
    syncNotifications(args)

    if view then
        if type(args.message) == "string" and args.message ~= "" then
            view.feedbackText, view.feedbackColor = formatServerMessage(args.message)
        end
        local prevIdx = old and tonumber(old.currentChapterIdx) or nil
        local nextIdx = tonumber(args.currentChapterIdx) or 1
        if prevIdx and nextIdx ~= prevIdx then
            view.selected = preferredSelection(args)
            view.autoFocus = true
        end

        if not view.selected then
            view.selected = preferredSelection(args)
            view.autoFocus = true
        else
            local selTaskId = view.selected:match("^task:(.+)$")
            local selLegacyId = view.selected:match("^legacy:(.+)$")
            if selLegacyId and not findLegacyById(args, selLegacyId) then
                view.selected = preferredSelection(args)
                view.autoFocus = true
            elseif selTaskId and old then
                local before = findTaskById(old, selTaskId)
                local after = findTaskById(args, selTaskId)
                if before and after and after.status == "claimed" and before.status ~= "claimed" then
                    view.selected = preferredSelection(args)
                    view.autoFocus = true
                end
            end
        end
        view:rebuild()
    end
end

T.registerClient(Core.MODULE, receive)
if Events and Events.OnServerCommand then
    Events.OnServerCommand.Add(receive)
end

local function reset()
    data = nil
    C.state = nil
    view = nil
    C.view = nil
    requestedAt = -10000
    actedAt = -10000
end

if Events and Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events and Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(reset) end
if Events and Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(index)
        if index == 0 then reset() end
    end)
end

return C
