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
    return os.time() * 1000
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
        return tr("IGUI_MewrenMainline_Unopened"), colors.Danger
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
            if leg.status ~= "review" then count = count + 1 end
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

local function preferredSelection(st)
    if type(st) ~= "table" or type(st.chapters) ~= "table" or #st.chapters == 0 then return nil end
    local curIdx = tonumber(st.currentChapterIdx) or 1
    local curCh = st.chapters[curIdx]
    if curCh then
        if curCh.available then
            local tid = bestTaskInChapter(curCh)
            if tid then return "task:" .. tid end
        else
            return "chapter:" .. curCh.id
        end
    end
    for _, ch in ipairs(st.chapters) do
        if ch.available then
            for _, t in ipairs(ch.tasks or {}) do
                if t.claimable then return "task:" .. t.id end
            end
        end
    end
    for _, leg in ipairs(st.pendingLegacy or {}) do
        if leg.status ~= "review" then return "legacy:" .. leg.legacyId end
    end
    local first = st.chapters[1]
    if first and first.tasks and first.tasks[1] then
        return "task:" .. first.tasks[1].id
    end
    return first and ("chapter:" .. first.id) or nil
end

MML_View = Journal.Base:derive("MML_View")
local V = MML_View

-- Pilot: all new painting stays in the handbook. Other journal views remain unchanged.
local function box(p,x,y,w,h,r,g,b,a,border)
    if w<=0 or h<=0 then return end
    p.draws[#p.draws+1]={kind=border and "border" or "rect",x=x,y=y,w=w,h=h,color={r,g,b,a or 1}}
end
local function done(t)
    return t.status=="claimed" or t.status=="migrated_skipped"
end
local function counts(ch)
    local n=0
    for _,t in ipairs(ch and ch.tasks or {}) do if done(t) then n=n+1 end end
    return n,#(ch and ch.tasks or {})
end
local function taskLabel(t)
    return string.format("[%s] %s",tostring(t.designId or t.id),tostring(t.title or t.id))
end
local function quantity(r) return r.amount==nil and "" or tostring(r.amount) end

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
    local o=ISPanel.new(self,owner:px(16),owner:contentY(181),owner:sz(1208),owner:sz(608))
    o.owner=owner;o.background=false;o.border=false;o.autoFocus=true
    return o
end
function V:createChildren()
    if self.childrenReady then return end
    self.childrenReady=true;ISPanel.createChildren(self)
    self.unit=Style.unit(self.owner)
    self.rail=self:px(240)
    self.sceneX=self.rail+self:px(12)
    self.sceneWidth=self:px(248)
    self.rightX=self.sceneX+self.sceneWidth+self:px(14)
    self.rightWidth=self.width-self.rightX
    local inset=self:px(10)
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
    local x=self.rightX+inset
    local width=self.rightWidth-inset*2
    self.list=pane(inset,inset,self.rail-inset*2,self.height-inset*2,true)
    self.heading=pane(x,inset,width,self:px(258),true)
    self.document=pane(x,self:px(280),width,self:px(164),true)
    self.reward=pane(x,self.height-self:px(143),width,self:px(94),true)
    self.controls=pane(x,self.height-self:px(43),width,self:px(39),false)
    self:rebuild()
end
function V:cacheChapter(ch)
    self.chapterTitleLines={};self.chapterCountText="";self.chapterNote=nil;self.chapterFraction=0
    if not ch then return end
    local n,total=counts(ch)
    self.chapterTitleLines=Style.wrap(ch.shortName or ch.title or ch.id,UIFont.Large,26*self.unit,self.sceneWidth-self:px(30))
    self.chapterCountText=tostring(n).." / "..tostring(total)
    self.chapterFraction=total>0 and n/total or 0
    local note=not ch.available and tr("IGUI_MewrenMainline_Unopened")
        or (ch.parallelMode=="chapter_parallel" and tr("IGUI_MewrenMainline_ChapterParallel") or nil)
    if note then self.chapterNote=Style.fit(note,UIFont.Small,15*self.unit,self.sceneWidth-self:px(30)) end
end
function V:prerender()
    ISPanel.prerender(self)
    local u=self.unit or 1
    self:drawRect(0,0,self.rail,self.height,1,.105,.108,.108)
    self:drawRect(self.sceneX,0,self.sceneWidth,self.height,1,.085,.090,.091)
    self:drawRect(self.rightX,0,self.rightWidth,self.height,1,.100,.103,.103)
    local imageHeight=self.height-self:px(170)
    Style.cover(self,Theme.Texture("Mainline_Scene"),self.sceneX,0,self.sceneWidth,imageHeight,.96)
    self:drawRect(self.sceneX,imageHeight-self:px(38),self.sceneWidth,self:px(38),.45,.065,.068,.068)
    local x,y=self.sceneX+self:px(15),imageHeight+self:px(15)
    if self.displayChapter then
        self:drawRect(x-self:px(7),y,self:px(2),self:px(32),1,.83,.69,.45)
        for _,line in ipairs(self.chapterTitleLines or {}) do
            Style.text(self,line,x,y,UIFont.Large,colors.Action,26*u,true)
            y=y+self:px(32)
        end
        y=y+self:px(8)
        Style.text(self,self.chapterCountText,x,y,UIFont.Medium,colors.Text,18*u,false)
        y=y+self:px(28)
        local barW=self.sceneWidth-self:px(30)
        self:drawRect(x,y,barW,self:px(4),1,.24,.25,.25)
        if self.chapterFraction>0 then self:drawRect(x,y,barW*self.chapterFraction,self:px(4),1,.78,.65,.43) end
        if self.chapterNote then Style.text(self,self.chapterNote,x,y+self:px(13),UIFont.Small,colors.TextMuted,15*u,false) end
    end
    self:drawRectBorder(0,0,self.rail,self.height,.55,.30,.31,.30)
    self:drawRectBorder(self.sceneX,0,self.sceneWidth,self.height,.55,.30,.31,.30)
    self:drawRectBorder(self.rightX,0,self.rightWidth,self.height,.55,.30,.31,.30)
end
function V:action(url)
    if type(url) ~= "string" then return end
    local selectKey = url:match("^mainline://select/(.+)$")
    if selectKey then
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
        if not ch then return end
        local tid=bestTaskInChapter(ch)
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

local function taskStatusLabel(status, available)
    if not available or status == "unopened" then return tr("IGUI_MewrenMainline_Unopened") end
    if status == "claimed" then return tr("IGUI_MewrenJournal_Completed") end
    if status == "completed" then return tr("IGUI_MewrenMainline_Text061") end
    if status == "active" then return tr("IGUI_MewrenTasks_StatusInProgress") end
    if status == "migrated_skipped" then return tr("IGUI_MewrenMainline_MigratedSkipped") end
    return tr("IGUI_MewrenJournal_Locked")
end

local function taskNavIcon(t, available)
    if not available or t.status == "unopened" or t.status == "locked" then return "Journal_Lock" end
    if t.status == "claimed" or t.status == "migrated_skipped" then return "Journal_Done" end
    if t.status == "completed" or t.status == "active" then return "Journal_Current" end
    return "Journal_Idle"
end

function V:drawChapterNav(pane,ch,idx,y)
    local h,w=self:px(35),pane.contentWidth
    local n,total=counts(ch)
    local selected=self.displayChapter==ch and not self.displayLegacy
    local locked=not ch.available or ch.status=="locked"
    if selected then
        box(pane,0,y,w,h-1,.24,.21,.16,.95)
        box(pane,0,y,self:px(3),h-1,.83,.69,.45,1)
    end
    local icon=(locked and "Journal_Lock") or (ch.status=="completed" and "Journal_Done")
        or ((ch.status=="active" or selected) and "Journal_Current" or "Journal_Idle")
    art(pane,icon,self:px(8),y+self:px(8),self:px(18),self:px(18),locked and .68 or 1)
    local c=selected and colors.Action or (locked and colors.TextWeak or colors.Text)
    local count=tostring(n).."/"..tostring(total)
    local reserve=Style.width(count,UIFont.Small,13*self.unit)+self:px(12)
    caption(pane,ch.title or ch.id,self:px(33),y+self:px(9),15,c,w-self:px(37)-reserve)
    caption(pane,count,w-reserve,y+self:px(10),13,c)
    for _,t in ipairs(ch.tasks or {}) do
        if ch.available and t.claimable then
            pane.draws[#pane.draws+1]={kind="reward_notification",x=w-self:px(10),y=y+self:px(2),w=self:px(8),h=self:px(8)}
            break
        end
    end
    box(pane,0,y+h-1,w,1,.26,.27,.27,.75)
    hit(pane,"mainline://chapter/"..ch.id,0,y,w,h)
    if selected then self.selectedNavY=y end
    return y+h
end
local function flatButton(pane,url,x,y,w,h,label,disabled)
    box(pane,x,y,w,h,disabled and .20 or .29,disabled and .21 or .24,disabled and .21 or .15,1)
    box(pane,x,y,w,h,disabled and .36 or .70,disabled and .37 or .57,disabled and .36 or .34,.85,true)
    local size=16*(pane.unit or 1)
    label=Style.fit(label,UIFont.Medium,size,w-8*(pane.unit or 1))
    caption(pane,label,x+(w-Style.width(label,UIFont.Medium,size))/2,y+(h-size)/2,16,
        disabled and colors.TextWeak or colors.Action,nil,UIFont.Medium)
    if url and not disabled then hit(pane,url,x,y,w,h) end
end
function V:drawRoute(ch)
    local p,w=self.heading,self.heading.contentWidth
    local title=ch.title or ch.id
    if ch.parallelMode=="chapter_parallel" then title=title..tr("IGUI_MewrenJournal_Separator")..tr("IGUI_MewrenMainline_ChapterParallel") end
    caption(p,title,0,self:px(2),19,colors.Action,w,UIFont.Medium)
    local y=self:px(32)
    for _,t in ipairs(ch.tasks or {}) do
        local h=self:px(39)
        local selected=self.selected=="task:"..t.id
        local locked=not ch.available or t.status=="locked" or t.status=="unopened"
        box(p,self:px(22),y,w-self:px(22),h-2,selected and .23 or .15,selected and .20 or .155,selected and .15 or .16,1)
        if selected then
            box(p,self:px(22),y,self:px(3),h-2,.83,.69,.45,1)
            box(p,self:px(22),y,w-self:px(22),h-2,.68,.56,.35,.8,true)
        end
        if ch.parallelMode~="chapter_parallel" then box(p,self:px(10),y,self:px(1),h+self:px(3),.39,.36,.29,.65) end
        art(p,taskNavIcon(t,ch.available),0,y+self:px(9),self:px(22),self:px(22),locked and .63 or 1)
        local rewards=resolveRewards(t.rewards)
        local cell=math.min(self:px(43),math.floor((w-self:px(255))/math.max(1,#rewards)))
        local rewardX=w-#rewards*cell-self:px(4)
        local c=selected and colors.Action or (locked and colors.TextWeak or (done(t) and colors.Success or colors.Text))
        caption(p,taskLabel(t),self:px(33),y+self:px(10),16,c,math.max(self:px(60),rewardX-self:px(40)))
        for i,r in ipairs(rewards) do
            local x=rewardX+(i-1)*cell
            box(p,x,y+self:px(3),cell-self:px(3),h-self:px(8),.085,.092,.094,.95)
            p.draws[#p.draws+1]={kind="rewardIcon",x=x+self:px(3),y=y+self:px(4),w=math.min(cell-self:px(7),self:px(27)),h=self:px(25),item=r.item,currency=r.currency,provider=r.provider}
            local q=quantity(r)
            if q~="" then
                local qw=Style.width(q,UIFont.Small,11*self.unit)
                caption(p,q,x+cell-self:px(4)-qw,y+h-self:px(15),11,locked and colors.TextMuted or colors.Text)
            end
            if locked then box(p,x,y+self:px(3),cell-self:px(3),h-self:px(8),.055,.055,.055,.42) end
        end
        if t.claimable and ch.available then
            p.draws[#p.draws+1]={kind="reward_notification",x=self:px(24),y=y+self:px(2),w=self:px(8),h=self:px(8)}
        end
        hit(p,"mainline://select/task:"..t.id,self:px(22),y,w-self:px(22),h-2)
        y=y+h+self:px(3)
    end
    p.contentHeight=y
    local h=math.min(self:px(287),math.max(self:px(72),y))
    p:setHeight(h)
    self.document:setY(p.y+h+self:px(10))
    self.document:setHeight(math.max(self:px(55),self.reward.y-self.document.y-self:px(5)))
end
function V:drawRewards(rewards)
    self.footerVisible=true
    local p=self.reward
    caption(p,tr("IGUI_MewrenMainline_Text017"),0,0,16,colors.Action,p.contentWidth,UIFont.Medium)
    rewards=rewards or {}
    local gap=self:px(5)
    local columns=math.min(4,math.max(1,#rewards))
    local w=math.floor((p.contentWidth-gap*(columns-1))/columns)
    local h=self:px(#rewards<=4 and 62 or 34)
    local iconSize=self:px(#rewards<=4 and 43 or 28)
    for i,r in ipairs(rewards) do
        local x=((i-1)%columns)*(w+gap)
        local y=self:px(22)+math.floor((i-1)/columns)*(h+gap)
        box(p,x,y,w,h,.145,.153,.155,1)
        box(p,x,y,w,h,.29,.30,.30,.65,true)
        p.draws[#p.draws+1]={kind="rewardIcon",x=x+self:px(5),y=y+(h-iconSize)/2,w=iconSize,h=iconSize,item=r.item,currency=r.currency,provider=r.provider}
        local q=quantity(r)
        local qty=q~="" and (" "..tr("IGUI_MewrenMainline_Text005")..q) or ""
        local tx=x+iconSize+self:px(10)
        local tw=w-iconSize-self:px(15)
        local label=Style.fit(r.label or r.item or "",UIFont.Small,13*self.unit,math.max(self:px(12),tw-Style.width(qty,UIFont.Small,13*self.unit)))
        caption(p,label..qty,tx,y+(h-self:px(13))/2,13,colors.Text,tw)
    end
    if #rewards==0 then caption(p,tr("IGUI_MewrenJournal_NoReward"),0,self:px(28),14,colors.TextMuted) end
    p.contentHeight=math.max(p.height,self:px(22)+math.ceil(#rewards/columns)*(h+gap)-gap)
end
function V:drawPrimary(label,url,disabled)
    local p=self.controls
    local w=math.min(self:px(225),p.contentWidth)
    flatButton(p,url,p.contentWidth-w,1,w,p.height-2,label,disabled)
    p.contentHeight=p.height
end
function V:drawTaskDetail(pane, task, ch, dy)
    if not ch.available then
        dy = lines(pane, ch.dependencyNote or tr("IGUI_MewrenMainline_Unopened"),
            self:px(4), dy, 16, colors.Danger, math.floor(pane.contentWidth * 0.90))
        dy = dy + self:px(8)
    end
    caption(pane,taskLabel(task),0,dy,22,colors.Action,pane.contentWidth,UIFont.Large)
    dy=dy+self:px(32)
    dy=lines(pane,task.conditionText or task.title or "",0,dy,16,colors.Text,pane.contentWidth-self:px(5))
    local current,target=tonumber(task.progress) or 0,math.max(1,tonumber(task.target) or 1)
    if done(task) then current=target end
    local value=tostring(current).." / "..tostring(target)
    local reserve=Style.width(value,UIFont.Small,14*self.unit)+self:px(12)
    local width=pane.contentWidth-reserve
    box(pane,0,dy+self:px(7),width,self:px(5),.26,.27,.27,1)
    if current>0 then box(pane,0,dy+self:px(7),width*math.min(1,current/target),self:px(5),.82,.68,.44,1) end
    caption(pane,value,width+self:px(8),dy,14,colors.Action)
    dy=dy+self:px(24)
    caption(pane,taskStatusLabel(task.status,ch.available),0,dy,14,colors.TextMuted,pane.contentWidth)
    dy=dy+self:px(22)
    if ch.available and task.canSubmit then
        flatButton(pane,"mainline://submit/"..task.id,0,dy,self:px(150),self:px(31),tr("IGUI_MewrenMainline_Text014"),false)
        dy=dy+self:px(37)
    end
    if ch.available and task.canConfirm then
        flatButton(pane,"mainline://confirm/"..task.id,0,dy,self:px(150),self:px(31),tr("IGUI_MewrenMainline_Confirm"),false)
        dy=dy+self:px(37)
    end
    if task.guideText and task.guideText~="" and task.guideText~=task.conditionText then
        dy=lines(pane,task.guideText,0,dy,13,colors.TextMuted,pane.contentWidth-self:px(5))
    end

    self:drawRewards(resolveRewards(task.rewards))
    local label, url, disabled
    if not ch.available then
        label = tr("IGUI_MewrenMainline_Unopened")
        disabled = true
    elseif task.claimable then
        label = tr("IGUI_MewrenMainline_Text061")
        url = "mainline://claim/" .. task.id
        disabled = false
    elseif task.status == "claimed" then
        label = tr("IGUI_MewrenMainline_Text021")
        disabled = true
    elseif task.status == "migrated_skipped" then
        label = tr("IGUI_MewrenMainline_MigratedSkipped")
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
    local isReview = (leg.status == "review")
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
    for _,pane in ipairs({l,self.heading,p,self.reward,self.controls}) do
        if pane.clearRichText then pane:clearRichText() end
        pane.draws={};pane.hits={};pane.contentHeight=0
    end
    self.displayChapter=nil;self.displayLegacy=nil
    self.totalDone=0;self.totalTasks=0
    local ly,dy=0,0
    local ch,task,leg
    if data and type(data.chapters)=="table" and #data.chapters>0 then
        self.selected=self.selected or preferredSelection(data)
        local legacyId=self.selected and self.selected:match("^legacy:(.+)$")
        local taskId=self.selected and self.selected:match("^task:(.+)$")
        local chapterId=self.selected and self.selected:match("^chapter:(.+)$")
        if legacyId then leg=findLegacyById(data,legacyId) end
        if taskId then task,ch=findTaskById(data,taskId) end
        if not ch and chapterId then ch=findChapterById(data,chapterId) end
        if not ch then ch=data.chapters[tonumber(data.currentChapterIdx) or 1] or data.chapters[1] end
        self.displayChapter=ch;self.displayLegacy=leg
        -- Retain the visible legacy reward entry even when all 15 chapters are present.
        if type(data.pendingLegacy)=="table" and #data.pendingLegacy>0 then
            caption(l,tr("IGUI_MewrenMainline_LegacyPending"),self:px(4),ly+self:px(5),15,colors.Action,l.contentWidth-self:px(8))
            ly=ly+self:px(28)
            for _,entry in ipairs(data.pendingLegacy) do
                local selected=entry==leg
                local h=self:px(36)
                if selected then
                    box(l,0,ly,l.contentWidth,h-2,.24,.21,.16,1)
                    box(l,0,ly,self:px(3),h-2,.83,.69,.45,1)
                    self.selectedNavY=ly
                end
                art(l,entry.status=="review" and "Journal_Lock" or "Journal_Current",self:px(8),ly+self:px(8),self:px(18),self:px(18),1)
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
    self:cacheChapter(ch)
    self.totalLabel=tostring(self.totalDone).." / "..tostring(self.totalTasks)
    self.totalLabelWidth=Style.width(self.totalLabel,UIFont.Medium,18*self.unit)
    if leg then
        caption(self.heading,tr("IGUI_MewrenMainline_LegacyPending"),0,0,18,colors.Action,self.heading.contentWidth)
        self.heading:setHeight(self:px(34));self.heading.contentHeight=self.heading.height
        self.document:setY(self.heading.y+self.heading.height+self:px(10))
        self.document:setHeight(self.reward.y-self.document.y-self:px(5))
    elseif ch then
        self:drawRoute(ch)
    else
        self.heading:setHeight(self:px(34));self.heading.contentHeight=self.heading.height
        self.document:setY(self.heading.y+self.heading.height+self:px(10))
        self.document:setHeight(self.height-self.document.y-self:px(10))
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
        dy=lines(p,ch.dependencyNote or tr("IGUI_MewrenMainline_ChapterPreview"),0,dy,16,colors.Text,p.contentWidth)
    else
        local msg,col
        if data and data.error then msg,col=formatServerMessage(tostring(data.error)) end
        dy=lines(p,msg or tr("IGUI_MewrenMainline_Text047"),0,dy,16,col or colors.TextMuted,p.contentWidth)
    end
    l.contentHeight=ly+self:px(6);p.contentHeight=dy+self:px(6)
    self.reward:setVisible(self.footerVisible);self.controls:setVisible(self.footerVisible)
    for _,pane in ipairs({l,self.heading,p,self.reward,self.controls}) do
        pane.offset=math.max(0,math.min(pane.offset,pane:limit()))
        pane:positionRichText()
    end
    if self.autoFocus then
        if self.selectedNavY then l.offset=math.max(0,math.min(l:limit(),self.selectedNavY-self:px(70))) end
        self.heading.offset=0;p.offset=0;self.reward.offset=0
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
        for _, pane in ipairs({ v.list, v.heading, v.document, v.reward, v.controls }) do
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
