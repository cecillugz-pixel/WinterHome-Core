local T=require "MewrenActivity/MAC_Transport"
local Core=require "MewrenActivity/Mainline/MML_Core"
local Rewards=require "MewrenActivity/MAC_TaskRewardState"
local Notifications=require "MewrenActivity/MAC_TaskNotifications"
require "MewrenActivity/Events/MACE_Client"
MML_Client=MML_Client or {}
local C=MML_Client
if C.loaded then return C end
C.loaded=true
local Theme=MewrenActivityClient.UITheme
local UI=MACE_Client.UI
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Journal=require "MewrenActivity/MAC_TaskJournal"
local art,ink,caption,rich,hit,rule,button,section,taskStory=Journal.art,Journal.ink,Journal.caption,Journal.rich,Journal.hit,Journal.rule,Journal.button,Journal.section,Journal.story
local colors=Style.colors
local data,view,requestedAt,actedAt=nil,nil,-10000,-10000
local function send(kind,args)
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if not player then return end
    args=args or {}
    if kind~="status" and kind~="attention" then
        if not data then return end
        args.releaseId=data.releaseId;args.seq=data.seq
    end
    return T.send(player,Core.MODULE,kind,args)
end
Notifications.register("main",function()send("attention")end)
function C.hasClaimableRewards() return Notifications.hasRewards("main") end
function C.request(force)
    local now=getTimestampMs()
    if not force and now>=requestedAt and now-requestedAt<500 then return end
    requestedAt=now;send("status")
end
function C.hasUnread() return data and data.unread or false end
local function preferredTask(snapshot)
    for _,task in ipairs(snapshot.tasks or {}) do
        if task.completedAt and task.rewardStatus~="done" then return task.id end
    end
    -- Follow chapter/task order rather than a retired tracking preference.
    local tasks={}
    for _,task in ipairs(snapshot.tasks or {}) do tasks[task.id]=task end
    for _,chapter in ipairs(snapshot.chapters or {})do
        if chapter.entered and not chapter.completedAt then
            for _,id in ipairs(chapter.tasks or {})do
                if tasks[id] and not tasks[id].completedAt then return id end
            end
        end
    end
    for _,task in ipairs(snapshot.tasks or {}) do if not task.completedAt then return task.id end end
end
local function preferredSelection(snapshot)
    local id=preferredTask(snapshot);if id then return "task:"..id end
    for _,chapter in ipairs(snapshot.chapters or {}) do
        if chapter.entered and not chapter.completedAt and chapter.guide then return "guide:"..chapter.id end
    end
end
local function activeChapter(snapshot)
    if not snapshot then return nil end
    for _,chapter in ipairs(snapshot.chapters or {}) do
        if chapter.entered and not chapter.completedAt then return chapter.id end
    end
end
local function progress(task)
    local current,total=0,0
    for _,g in ipairs(task and task.goals or {}) do
        if (tonumber(g.target) or 0)>0 then
            total=total+1
            if (tonumber(g.current) or 0)>=(tonumber(g.target) or 0) then current=current+1 end
        end
    end
    return current,total
end
MML_View=Journal.Base:derive("MML_View")
local V=MML_View
function V:new(owner)
    local o=Journal.Base.new(self,owner)
    o.expanded={};o.fullyArchived={};o.autoFocus=true
    return o
end
function V:action(url)
    if type(url)~="string" then return end
    local select=url:match("^mainline://select/(.+)$")
    if select then
        self.selected=select;self.document.offset=0;self.reward.offset=0
        self.autoFocus=false;self:rebuild();return
    end
    local expand=url:match("^mainline://expand/(.+)$")
    if expand then
        self.expanded[expand]=not self:isExpanded(expand)
        self.autoFocus=false;self:rebuild();return
    end
    local action,id,goal=url:match("^mainline://([%w_]+)/([%w_%-]+)/([%w_%-]+)$")
    if not action then action,id=url:match("^mainline://([%w_]+)/([%w_%-]+)$") end
    if not data or not data.enabled or (action~="start" and action~="claim" and action~="submit") then return end
    local now=getTimestampMs();if now>=actedAt and now-actedAt<600 then return end
    actedAt=now
    send(action,{id=id,goal=goal})
end
function V:isExpanded(key)
    if self.expanded[key]~=nil then return self.expanded[key] end
    if key:match("^completed:") then return false end
    local id=key:match("^ongoing:(.+)$") or key
    for _,chapter in ipairs(data and data.chapters or {})do
        if chapter.id==id then return chapter.entered==true end
    end
    return false
end
local function paidTask(task)
    return task and task.completedAt~=nil and task.rewardStatus=="done"
end
-- Build two views over the same authoritative task objects. Branch metadata
-- supplies membership/order only, never an extra directory or a title prefix.
local function chapterTasks(chapter,tasks,branches)
    local ongoing,completed,seen={},{},{}
    local function append(ids)
        for _,id in ipairs(ids or {})do
            local task=tasks[id]
            if task and not seen[id] then
                seen[id]=true
                local group=paidTask(task) and completed or ongoing
                group[#group+1]=task
            end
        end
    end
    append(chapter.tasks)
    for _,branch in ipairs(branches or {})do
        if branch.chapterId==chapter.id then append(branch.tasks) end
    end
    return ongoing,completed
end
function V:drawChapter(pane,entry,y,group)
    local chapter,rows=entry.chapter,entry.tasks
    local key=group..":"..chapter.id
    local expanded=self:isExpanded(key)
    local notice=false
    for _,task in ipairs(rows)do if Rewards.main(task,data) then notice=true end end
    y=self:navRow(pane,{y=y,chapter=true,active=group=="ongoing",icon="Journal_Current",
        title=chapter.title,count=getText("IGUI_MewrenJournal_TaskCount",tostring(#rows)),
        expanded=expanded,notice=notice,url="mainline://expand/"..key})
    if expanded then
        if group=="ongoing" and chapter.guide then
            y=self:navRow(pane,{y=y,title=chapter.guide.title,icon="Journal_Current",selected=self.selected=="guide:"..chapter.id,
                url="mainline://select/guide:"..chapter.id})
        end
        for _,task in ipairs(rows)do
            y=self:navRow(pane,{y=y,title=task.title,done=paidTask(task),icon=Rewards.mainIcon(task),
                selected=self.selected=="task:"..task.id,notice=Rewards.main(task,data),
                url="mainline://select/task:"..task.id})
        end
        if #rows==0 and not chapter.guide then
            caption(pane,getText("IGUI_MewrenJournal_NoActiveTasks"),self:px(40),y+self:px(6),14,colors.TextWeak,pane.contentWidth-self:px(50))
            y=y+self:px(35)
        end
    end
    return y+self:px(8)
end
function V:drawFooter(task)
    local rewards=task.rewards or {}
    self:drawRewards(rewards)
    local disabled=not Rewards.main(task,data)
    local label=getText("IGUI_MewrenJournal_NotClaimable")
    if task.completedAt then
        label=task.rewardStatus=="review" and getText("IGUI_MewrenMainline_Text042")
            or task.rewardStatus=="done" and (#rewards==0 and getText("IGUI_MewrenJournal_Completed") or getText("IGUI_MewrenMainline_Text021"))
            or getText("IGUI_MewrenMainline_Text061")
    end
    local url=not disabled and ("mainline://claim/"..task.id) or nil
    self:drawPrimary(label,url,disabled)
end
function V:drawTask(pane,task,y)
    -- Keep prose on the quiet side of the scene; native CN Markdown stays live.
    y=rich(pane,taskStory(task),y,math.floor(pane.contentWidth*.80))
    local current,total=progress(task)
    y=section(pane,y+self:px(8),getText("IGUI_MewrenMainline_Text018"),getText("IGUI_MewrenJournal_Progress")..current.." / "..total)
    for _,g in ipairs(task.goals or {}) do
        local submit=g.canSubmit and not task.completedAt and data.enabled and not data.pending
        local label=g.label..(g.missing and getText("IGUI_MewrenMainline_Text062") or "")
        y=self:drawGoal(pane,{label=label,current=g.current,target=g.target},y,
            submit and ("mainline://submit/"..task.id.."/"..g.key) or nil)
    end
    self:drawFooter(task)
    if task.storyBody then
        local key="story:"..task.id
        y=y+self:px(12);rule(pane,y,pane.contentWidth-self:px(14))
        local label=getText("IGUI_MewrenMainline_Text028")..(self.expanded[key] and "  [-]" or "  [+]")
        caption(pane,label,4,y+self:px(12),16,colors.Action)
        hit(pane,"mainline://expand/"..key,2,y,pane.contentWidth-self:px(18),self:px(38));y=y+self:px(44)
        if self.expanded[key] then y=rich(pane,task.storyBody,y) end
    end
    self.readKey=task.unread and ("task:"..task.id) or nil
    return y
end
function V:rebuild()
    if not self.list then return end
    local l,p=self.list,self.document
    self.footerVisible=false
    self.readKey=nil
    for _,pane in ipairs({l,self.heading,p,self.reward,self.controls}) do pane:clearRichText();pane.draws={};pane.hits={} end
    local ly,dy=0,0
    local tasks={}
    for _,task in ipairs(data and data.tasks or {}) do tasks[task.id]=task end
    if data and data.started then
        local ongoing,completed={},{}
        for _,chapter in ipairs(data.chapters or {})do
            if chapter.entered then
                local activeRows,paidRows=chapterTasks(chapter,tasks,data.branches)
                if #activeRows>0 or not chapter.completedAt then
                    ongoing[#ongoing+1]={chapter=chapter,tasks=activeRows}
                end
                if #paidRows>0 then
                    completed[#completed+1]={chapter=chapter,tasks=paidRows}
                end
                local fullyArchived=chapter.completedAt~=nil and #activeRows==0
                if fullyArchived and not self.fullyArchived[chapter.id] then
                    self.expanded["completed:"..chapter.id]=false
                end
                self.fullyArchived[chapter.id]=fullyArchived
            end
        end
        local function group(label,chapters,empty,id)
            caption(l,label,self:px(8),ly+self:px(5),16,colors.Action,l.contentWidth-self:px(16))
            ly=ly+self:px(31)
            if #chapters==0 then
                caption(l,empty,self:px(20),ly+self:px(4),14,colors.TextWeak,l.contentWidth-self:px(32))
                ly=ly+self:px(35)
            end
            for _,entry in ipairs(chapters)do ly=self:drawChapter(l,entry,ly,id) end
        end
        group(getText("IGUI_MewrenJournal_Ongoing"),ongoing,getText("IGUI_MewrenJournal_NoOngoing"),"ongoing")
        ly=ly+self:px(12)
        group(getText("IGUI_MewrenJournal_Completed"),completed,getText("IGUI_MewrenJournal_NoCompleted"),"completed")
    else
        ink(l,getText("IGUI_MewrenMainline_Text009"),18,14,UIFont.Medium,colors.Action)
        ly=70
    end
    local taskId=self.selected and self.selected:match("^task:(.+)$")
    local task=taskId and tasks[taskId] or nil
    if task then
        local chapterName=""
        for _,chapter in ipairs(data.chapters or {})do
            for _,id in ipairs(chapter.tasks or {})do if id==task.id then chapterName=chapter.title end end
            for _,branch in ipairs(data.branches or {})do if branch.chapterId==chapter.id then
                for _,id in ipairs(branch.tasks or {})do if id==task.id then chapterName=chapter.title end end
            end end
        end
        self:drawHeader(task.title,chapterName,task)
        dy=self:drawTask(p,task,dy)
    else
        local guideId=self.selected and self.selected:match("^guide:(.+)$")
        local guideChapter
        for _,chapter in ipairs(data and data.chapters or {}) do if chapter.id==guideId and chapter.entered then guideChapter=chapter end end
        if guideChapter and guideChapter.guide then
            local guide=guideChapter.guide
            self:drawHeader(guide.title,guideChapter.title,nil)
            dy=rich(p,guide.body,dy)
            dy=section(p,dy+self:px(8),getText("IGUI_MewrenCasinoStory_Exploring"),nil)
            dy=rich(p,guide.goal,dy)
        else
        local branchId=self.selected and self.selected:match("^branch:(.+)$")
        local branch=nil
        for _,item in ipairs(data and data.branches or {}) do if item.id==branchId then branch=item end end
        if branch then
            self:drawHeader(branch.title,"",nil)
            dy=rich(p,branch.body or "",dy)
            if branch.storyBody then dy=rich(p,branch.storyBody,dy+16) end
            self.readKey=branch.unread and branch.clueKey or nil
        else
            local title=(data and data.title) or getText("IGUI_MewrenMainline_Text009")
            self:drawHeader(title,"",nil)
            if not data then dy=UI.appendText(p,getText("IGUI_MewrenMainline_Text047"),UIFont.Small,colors.TextMuted,8,dy+12,p.contentWidth)
            elseif data.configured==false then dy=UI.appendText(p,getText("IGUI_MewrenMainline_Text010"),UIFont.Small,colors.TextMuted,8,dy+12,p.contentWidth)
            elseif not data.started and data.enabled and not data.autoStart then
                button(p,"mainline://start/begin",3,dy+self:px(12),self:px(200),self:px(42),getText("IGUI_MewrenMainline_Text034"),false,false)
                dy=dy+self:px(62)
            elseif not data.enabled then dy=UI.appendText(p,getText("IGUI_MewrenMainline_Disabled"),UIFont.Small,colors.TextMuted,8,dy+12,p.contentWidth) end
            self.readKey=data and not data.inviteRead and "invite" or nil
        end
        end
    end
    l.contentHeight=ly+self:px(12);p.contentHeight=dy+self:px(16)
    self.reward:setVisible(self.footerVisible);self.controls:setVisible(self.footerVisible)
    for _,pane in ipairs({l,p,self.reward,self.controls}) do pane.offset=math.min(pane.offset,pane:limit());pane:positionRichText() end
    if self.autoFocus then
        l.offset=0
        l:positionRichText();self.autoFocus=false
    end
end
function C.attach(owner)
    local v=V:new(owner);v:initialise();v:instantiate();v:createChildren();v:setWantMouseEvents(true)
    if data and data.started then
        v.selected=preferredSelection(data)
        v:rebuild()
    end
    owner:addChild(v);owner.mainlineView=v;view=v;v:setVisible(false)
end
local function receive(module,kind,args)
    if module~=Core.MODULE or type(args)~="table" then return end
    if kind=="attention" then Notifications.update("main",args);return end
    if kind~="status" then return end
    if data and args.configured~=false and (args.seq or 0)<(data.seq or 0) then return end
    local old=data;data=args
    Notifications.update("main",args)
    if view then
        if args.configured==false then view.selected=nil;view.readKey=nil;view.autoFocus=true;view.expanded={};view.fullyArchived={} end
        local nextChapter=activeChapter(args)
        local previousChapter=activeChapter(old)
        if nextChapter and nextChapter~=previousChapter then
            view.autoFocus=true
            view.selected=preferredSelection(args)
            view.expanded["ongoing:"..nextChapter]=true
            if previousChapter then view.expanded["ongoing:"..previousChapter]=false end
        end
        if args.started and not view.selected then
            view.selected=preferredSelection(args);view.autoFocus=true
        end
        local selection=view.selected and view.selected:match("^task:(.+)$")
        local advance=not view.selected and args.started and (not old or not old.started)
        if selection and old then
            local before,after
            for _,task in ipairs(old.tasks or {}) do if task.id==selection then before=task end end
            for _,task in ipairs(args.tasks or {}) do if task.id==selection then after=task end end
            advance=before and after and after.completedAt and after.rewardStatus=="done"
                and (not before.completedAt or before.rewardStatus~="done")
        end
        if advance then
            view.selected=preferredSelection(args);view.autoFocus=true
        end
        view:rebuild()
    end
end
T.registerClient(Core.MODULE,receive);Events.OnServerCommand.Add(receive)
Events.OnTick.Add(function()
    if not view or not view.owner:getIsVisible() or view.owner.section~="main" then return end
    local now=getTimestampMs()
    if view.readKey and data and data.enabled then
        local key=view.readKey;view.readKey=nil;send("read",{key=key});return
    end
    if now<requestedAt or now-requestedAt>=2000 then C.request() end
end)
local function reset()data=nil;view=nil;requestedAt=-10000;actedAt=-10000 end
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(reset) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index)if index==0 then reset()end end) end
return C
