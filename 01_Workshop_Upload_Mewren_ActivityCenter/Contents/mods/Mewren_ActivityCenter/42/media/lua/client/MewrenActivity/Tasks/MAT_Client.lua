local T=require "MewrenActivity/MAC_Transport"
local Core=require "MewrenActivity/Tasks/MAT_Core"
local Rewards=require "MewrenActivity/MAC_TaskRewardState"
local Notifications=require "MewrenActivity/MAC_TaskNotifications"
require "MewrenActivity/Events/MACE_Client"
local Journal=require "MewrenActivity/MAC_TaskJournal"
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Images=require "MewrenNotice/MNC_ImageAdapter"
MAT_Client=MAT_Client or {}
local C=MAT_Client
if C.loaded then return C end
C.loaded=true
local Theme=MewrenActivityClient.UITheme
local colors=Style.colors
local UI=MACE_Client.UI
local data,view=nil,nil
local requestedAt=-10000
local actedAt=-10000
local actionSerial,pendingAction=0,nil
local function tx(key,...) return getText("IGUI_MewrenTasks_"..key,...) end
local messages={
 reroll_used=getText('IGUI_WH_rerollUsed'),rerolled=getText('IGUI_WH_rerolled'),
 daily_empty=tx("DailyEmpty"),
 steam_pending=tx("SteamPending"),steam_bridge_missing=tx("SteamBridgeMissing"),pool_unavailable=tx("PoolUnavailable"),
 storage_error=tx("StorageError"),stale_day=tx("StaleDay"),
 busy=tx("Busy"),review_required=tx("ReviewRequired"),
 quota_reached=tx("QuotaReached"),invalid_task=tx("InvalidTask"),
 invalid_action=tx("InvalidAction"),goal_ready=tx("GoalReady"),
 submitted=tx("Submitted"),already_claimed=tx("AlreadyClaimed"),
 goal_incomplete=tx("GoalIncomplete"),market_unavailable=tx("MarketUnavailable"),
 wallet_full=tx("WalletFull"),claimed=tx("ClaimSuccess")
}
local function send(command,args)
    local p=getSpecificPlayer and getSpecificPlayer(0)
    if p then return T.send(p,Core.MODULE,command,args or {}) end
end
Notifications.register("daily",function()send("attention",{})end)
function C.hasClaimableRewards() return Notifications.hasRewards("daily") end
function C.request()
    local now=getTimestampMs()
    if now>=requestedAt and now-requestedAt<500 then return end
    requestedAt=now;send("status",{})
end
local function canAct(task,kind)
    if not task or not data or data.pending or task.state=="ENDED" or task.claimed then return false end
    local o=task.objective
    if (tonumber(data.claims) or 0)>=(tonumber(data.maxClaims) or 3) then return false end
    if kind=="claim" then return Rewards.daily(task,data) end
    return kind=="submit" and o.type=="TURN_IN_ITEM" and task.progress<o.target
end
local function action(url)
    local kind,id=url:match("^task://([%w_]+)/([%w_%-]+)$")
    if not data or not id or (kind~="claim" and kind~="submit") then return end
    local now=getTimestampMs()
    if now>=actedAt and now-actedAt<600 then return end
    if not view or view.owner.section~="daily" or view.selected~=id then return end
    local task
    for _,row in ipairs(data.tasks or {}) do if row.id==id then task=row;break end end
    if not canAct(task,kind) then return end
    actedAt=now;requestedAt=now
    view:clearFeedback()
    actionSerial=actionSerial%2147483647+1
    pendingAction={view=view,id=id,day=data.day,kind=kind,requestId=actionSerial}
    send(kind,{id=id,day=data.day,requestId=actionSerial})
end
MAT_TasksView=Journal.Base:derive("MAT_TasksView")
local View=MAT_TasksView
function View:new(owner)
    return Journal.Base.new(self,owner)
end
function View:clearFeedback()
    self.message="";self.messageTask=nil;self.messageDay=nil
    if pendingAction and pendingAction.view==self then pendingAction=nil end
end
function View:action(url)
    if url=='daily://reroll' then
        if data and not data.pending and (data.rerolls or 0)<1 and data.day~=nil and (tonumber(data.claims) or 0)<(tonumber(data.maxClaims) or 3) then send('reroll',{day=data.day}) end
        return
    end
    local id=type(url)=="string" and url:match("^daily://select/([%w_%-]+)$")
    if id then
        self:clearFeedback();self.selected=id;self.document.offset=0;self.reward.offset=0;self:rebuild()
    else action(url) end
end
local function goalLabel(task)
    local o=task.objective
    if o.type=="KILL_ZOMBIE" then return o.area and tx("RegionalKillGoal",o.area.name) or tx("KillGoal")
    elseif o.type=="TURN_IN_ITEM" then return tx("TurnInGoal",o.itemLabel or tx("RequiredItems"))
    elseif o.type=="VEHICLE_REPAIR" then return tx("RepairGoal",o.partLabel or tx("AnyVehiclePart"))
    else return tx("CraftGoal") end
end
function View:drawDaily(task)
    local p=self.document
    self:drawHeader(task.title,tx("Daily").." / "..tx("RefreshCaption"),task)
    local y=Journal.rich(p,Journal.story(task),0,math.floor(p.contentWidth*.80))
    local objective=task.objective
    local done=task.progress>=objective.target
    y=Journal.section(p,y+self:px(8),tx("GoalHeading"),getText("IGUI_MewrenJournal_Progress")..(done and "1 / 1" or "0 / 1"))
    y=self:drawGoal(p,{label=goalLabel(task),current=task.progress,target=objective.target},y,
        canAct(task,"submit") and ("task://submit/"..task.id) or nil)
    local rewards={{label=getText('IGUI_MewrenJournal_DailyCurrency'),amount=data.reward or 0,currency='YeseMarket'}}
    local rep=task.rewards and tonumber(task.rewards.guildReputation) or 0
    if rep>0 then rewards[#rewards+1]={label=getText('IGUI_MewrenGuild_ReputationLabel'),amount=rep,provider='guildReputation'} end
    self:drawRewards(rewards)
    local ready=canAct(task,"claim")
    local label=task.claimed and tx("RewardClaimed")
        or (task.state=="ENDED" or (tonumber(data.claims) or 0)>=(tonumber(data.maxClaims) or 3)) and tx("QuotaExhausted")
        or data.pending and tx("ReviewRequiredShort")
        or ready and getText("IGUI_MewrenMainline_Text061") or getText("IGUI_MewrenJournal_NotClaimable")
    self:drawPrimary(label,ready and ("task://claim/"..task.id) or nil,not ready)
    return y
end
function View:rebuild()
    if not self.list then return end
    self.imageVersion=Images.version();self.footerVisible=false
    for _,pane in ipairs({self.list,self.heading,self.document,self.reward,self.controls})do
        pane:clearRichText();pane.draws={};pane.hits={}
    end
    local daily=self.owner.section=="daily"
    local tasks=daily and data and data.tasks or {}
    local chosen
    for _,task in ipairs(tasks)do if task.id==self.selected then chosen=task end end
    chosen=chosen or tasks[1];self.selected=chosen and chosen.id
    local ly=0
    if daily then
        local quota=tx("TodayRewardQuota",tostring(data and data.claims or 0),tostring(data and data.maxClaims or 3))
        Journal.caption(self.list,quota,self:px(8),self:px(5),16,colors.Action,self.list.contentWidth-self:px(16))
        ly=self:px(36)

    end
    -- Seven daily tasks form one list; icon state follows reward collection.
    for _,task in ipairs(tasks)do
        ly=self:navRow(self.list,{y=ly,title=task.title,selected=task.id==self.selected,
            icon=Rewards.dailyIcon(task,data),done=task.claimed,locked=Rewards.dailyInactive(task,data),
            notice=Rewards.daily(task,data),url="daily://select/"..task.id})
        ly=ly+self:px(14)
    end
    if daily and data then
        ly=math.max(ly+self:px(10),self.list.height-self:px(76))
        local allowed=(data.rerolls or 0)<1 and data.day~=nil and (tonumber(data.claims) or 0)<(tonumber(data.maxClaims) or 3) and not data.pending
        Journal.button(self.list,allowed and 'daily://reroll' or nil,self:px(8),ly,self.list.contentWidth-self:px(16),self:px(36),getText(allowed and 'IGUI_WH_reroll' or 'IGUI_WH_rerollUsed'),not allowed,false)
        ly=ly+self:px(36)
        Journal.caption(self.list,getText('IGUI_WH_rerollHint'),self:px(8),ly+self:px(6),14,colors.TextMuted,self.list.contentWidth-self:px(16))
        ly=ly+self:px(28)
    end
    local y=0
    if chosen then y=self:drawDaily(chosen)
    else
        self:drawHeader(tx("Daily"),"",nil)
        y=Journal.rich(self.document,data and messages[data.error] or tx("Syncing"),self:px(8))
        if not y then y=0 end
    end
    if daily and data and self.messageTask==self.selected and self.messageDay==data.day and self.message~="" then
        y=UI.appendText(self.document,self.message,UIFont.Small,colors.Action,8,y+self:px(12),self.document.contentWidth)
    end
    self.list.contentHeight=ly+self:px(12);self.document.contentHeight=y+self:px(16)
    self.reward:setVisible(self.footerVisible);self.controls:setVisible(self.footerVisible)
    for _,pane in ipairs({self.list,self.document,self.reward,self.controls})do
        pane.offset=math.min(pane.offset,pane:limit());pane:positionRichText()
    end
end
function View:prerender()
    if self.imageVersion~=Images.version() then self:rebuild() end
    Journal.Base.prerender(self)
end
function C.attach(owner)
    local v=View:new(owner);v:initialise();v:instantiate();v:createChildren();v:setWantMouseEvents(true)
    owner:addChild(v);owner.tasksView=v;view=v
end
local function receive(module,command,args)
    if module~=Core.MODULE or type(args)~="table" then return end
    if command=="attention" then Notifications.update("daily",args);return end
    if command~="status" then return end
    if data and data.day and args.day then
        if tonumber(args.day)<tonumber(data.day) or (args.day==data.day and (args.seq or 0)<(data.seq or 0)) then return end
    end
    if view and data and args.day~=data.day then view:clearFeedback() end
    data=args
    Notifications.update("daily",args)
    if view then
        local result=args.result
        local pending=pendingAction
        if type(result)=="table" and pending and pending.view==view and result.requestId==pending.requestId
            and result.id==pending.id and result.day==pending.day and result.kind==pending.kind then
            pendingAction=nil
            if view.owner.section=="daily" and view.selected==result.id and args.day==result.day then
                view.message=""
                -- Unsuccessful submissions are silent; durable pending state is shown separately.
                if args.error and args.error~="no_items" and (result.kind~="submit" or args.error=="submitted") then
                    view.message=messages[args.error] or tx("Unavailable")
                end
                view.messageTask=result.id;view.messageDay=result.day
            end
        end
        view:rebuild()
    end
end
T.registerClient(Core.MODULE,receive)
Events.OnServerCommand.Add(receive)
Events.OnTick.Add(function()
    if not view or not view.owner:getIsVisible() or view.owner.section~="daily" then return end
    local now=getTimestampMs()
    if now<requestedAt or now-requestedAt>=2000 then C.request() end
end)
local function reset() data=nil;view=nil;pendingAction=nil;requestedAt=-10000;actedAt=-10000 end
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(reset) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index) if index==0 then reset() end end) end
return C
