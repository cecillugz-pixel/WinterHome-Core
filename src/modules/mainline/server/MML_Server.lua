if isClient and isClient() then return end
local C=require "MewrenActivity/Mainline/MML_Core"
local O=require "MewrenActivity/Mainline/MML_Objectives"
local VehicleClaim=require "MewrenActivity/Mainline/MML_VehicleClaim"
local F=require "MewrenActivity/Mainline/MML_Config"
local D=require "MewrenActivity/Mainline/MML_Store"
local R=require "MewrenActivity/Mainline/MML_Rewards"
local RewardState=require "MewrenActivity/MAC_TaskRewardState"
local T=require "MewrenActivity/MAC_Transport"
local Feedback=require "MewrenActivity/MAC_ProgressBanners"
local Identity=require "MewrenActivity/Tasks/MAT_Core"
local Actions=require "MewrenActivity/MAC_ActionCore"
local B=require "MewrenActivity/Events/MACE_Behavior"
local Kills=require "MewrenActivity/MAC_KillRouter"
local Scheduler=require "MewrenActivity/MAC_ConfigScheduler"
MML_Server=MML_Server or {}
local S=MML_Server
if S.loaded then return S end
S.loaded=true
local cfg,files,initialized,initialScanPending=nil,nil,false,true
local cache,locks,rates={},{},setmetatable({},{__mode="k"})
local actionRates=setmetatable({},{__mode="k"})
local lastTick=0
local function log(message) print("[MewrenMainline] "..tostring(message)) end
local function notifyNPC(player)
    if S.onNPCStateChanged then S.onNPCStateChanged(player) end
end
local function saveRow(player,row)
    D.save(row);notifyNPC(player)
end
local function configFailure(err) S.configError=tostring(err);log(getText("IGUI_MewrenMainline_Text019")..tostring(err)) end
local function sameFiles(a,b)
    if not a or not b then return false end
    for path,value in pairs(a) do if b[path]~=value then return false end end
    for path,value in pairs(b) do if a[path]~=value then return false end end
    return true
end
local status
local function broadcastAttention()
    if not status then return end
    local players=T.players()
    if players then for i=0,players:size()-1 do pcall(status,players:get(i),nil,true) end end
end
local function accept(candidate,captured)
    local prevConfigured,prevEnabled=(cfg~=nil),(cfg and cfg.enabled or false)
    -- Removing the external entry disables content without deleting progress.
    if not candidate then cfg=nil;files=nil;S.configError=nil;if prevConfigured or prevEnabled then broadcastAttention();notifyNPC(nil) end;return end
    if cfg and sameFiles(files,captured) then S.configError=nil;return end
    -- Preserve an immutable archived copy while allowing edits to config/TXT/JSON
    -- without requiring the maintainer to bump the external releaseId each time.
    local originalId=candidate.releaseId
    if (cfg and cfg.releaseId==originalId)
        or D.archiveStatus(originalId,captured)=="different" then
        candidate.releaseId=F.revisionId(originalId,captured)
    end
    -- This still rejects corruption or a theoretical digest collision.
    assert(D.archiveStatus(candidate.releaseId,captured)~="different",
        "internal mainline revision collision")
    for _,row in pairs(cache) do if type(row)=="table" then
        for _,group in ipairs({row.chapters,row.branches}) do for _,snapshot in pairs(group) do
            if not snapshot.completedAt then for _,id in ipairs(snapshot.definition.tasks or {}) do
                assert(row.tasks[id] or candidate.tasks[id],"cannot remove an accepted sequence's future task: "..id)
            end end
        end end
    end end
    D.saveConfig(candidate,captured);cfg=candidate;files=captured;S.configError=nil;notifyNPC(nil)
    log(getText("IGUI_MewrenMainline_Text031")..candidate.releaseId)
    if (cfg~=nil)~=prevConfigured or (cfg and cfg.enabled or false)~=prevEnabled then broadcastAttention() end
end
function S.reload()
    return F.scan(accept,configFailure)
end
local function initialize()
    if initialized then return end;initialized=true
    -- A saved archive is recovery data, never an implicitly installed task pack.
    if not F.read(F.base.."config.json") then return end
    local ok,saved,captured=pcall(D.loadConfig)
    if ok then cfg,files=saved,captured else configFailure(saved) end
end
local function account(player,create)
    initialize()
    local id,err=Identity.identity(player);if not id then return nil,err end
    if cache[id]==false then return nil,"storage_error" end
    local row=cache[id]
    if not row then
        local ok,value=pcall(D.load,id)
        if not ok then cache[id]=false;log(value);return nil,"storage_error" end
        row=value
        if not row and create then row=C.newRow(id) end
        if row then cache[id]=row end
    end
    if row and row.broken then return nil,"storage_error" end
    if row and cfg and cfg.enabled and not locks[row.account] and C.updateVehicleTask(row,cfg,getTimestamp()) then
        C.advance(row,cfg,getTimestamp());saveRow(player,row)
    end
    Feedback.prime(player,"main",row)
    return row
end
local function finish(row,task)
    if not task.completedAt and C.satisfied(task.definition.objective,task.progress) then
        task.completedAt=getTimestamp();return true
    end
    return false
end
-- Generic initialization, controlled entirely by the external configuration.
local function begin(row)
    if row.started then return false end
    row.started=true;row.read.invite=true;row.unread.invite=nil
    C.advance(row,cfg,getTimestamp())
    local first=cfg.chapters[cfg.chapterOrder[1]].tasks[1]
    local task=assert(row.tasks[first],"missing initial task")
    task.progress[task.definition.objective.key]=1
    row.read["task:"..first]=true;row.unread["task:"..first]=nil
    finish(row,task);C.advance(row,cfg,getTimestamp())
    return true
end
local function autoStart(player)
    if not cfg or not cfg.enabled or not cfg.autoStart then return nil end
    local row=account(player,true)
    if row and not row.pending and not locks[row.account] and begin(row) then saveRow(player,row) end
    return row
end
local function sample(player,row)
    if not cfg or not cfg.enabled or not row.started or row.pending then return false end
    local changed=require("MewrenActivity/Mainline/MML_QuickClaimTest").apply(row,cfg)
    local completedAny=false
    if require("MewrenActivity/Mainline/MML_CasinoStoryUpdate").apply(row,cfg) then changed=true end
    for _,task in pairs(row.tasks) do
        if R.reconcile(player,row,task) then changed=true end
    end
    if C.advance(row,cfg,getTimestamp()) then changed=true end
    -- Freeze this list: a newly activated task never consumes the same sample/action.
    local active=C.active(row)
    for _,id in ipairs(active) do
        local task=row.tasks[id]
        -- 旧 v0.8.10/11 会给尚未完成的任务按“名下已有车辆”自动加进度。
        -- 首次升级后清掉这类旧进度；新成功认领事件会先设置 v2 标记，不会误清。
        if not task.vehicleClaimActionV2 then
            local containsClaim=false
            C.leaves(task.definition.objective,function(c)
                if c.type=="VEHICLE_CLAIM_CONFIRMED" then
                    containsClaim=true
                    task.progress[c.key]=nil
                end
            end)
            if containsClaim then task.vehicleClaimActionV2=true;changed=true end
        end
        C.leaves(task.definition.objective,function(c)
            if c.area and not B.inside(c.area,player) then return end
            local value
            -- 车辆认领是“任务激活后的一次成功操作”，不能通过已有车辆状态补判。
            -- 进度仅由 VCM 服务端认领成功回调增加，不在周期采样中修改。
            if c.type~="VEHICLE_CLAIM_CONFIRMED" then value=O.native(c,player) end
            if value~=nil and task.progress[c.key]~=value then task.progress[c.key]=value;changed=true end
        end)
        Feedback.sampled(player,row,id)
        if finish(row,task) then changed=true;completedAny=true end
    end
    if C.advance(row,cfg,getTimestamp()) then changed=true end
    if changed then saveRow(player,row);if completedAny and status then status(player,nil,true) end end
    return changed
end
local function bump(player,kind,identifier,amount,subject)
    if not cfg or not cfg.enabled then return end
    local row=account(player,false)
    if not row or not row.started or row.pending or locks[row.account] then return end
    local changed,completedAny=false,false
    for _,id in ipairs(C.active(row)) do
        local task=row.tasks[id]
        C.leaves(task.definition.objective,function(c)
            local matches=c.type==kind
            if matches and B.types[kind] then matches=B.matchesAction(c,kind,identifier,player,true) end
            if matches and c.area then matches=B.inside(c.area,subject or player) end
            if matches then
                -- 真正收到服务端 VCM 成功认领动作时才标记 v2，避免升级时的存量进度清理。
                if kind=="VEHICLE_CLAIM_CONFIRMED" and not task.vehicleClaimActionV2 then
                    task.vehicleClaimActionV2=true
                    changed=true
                end
                local before=task.progress[c.key] or 0
                task.progress[c.key]=math.min(c.amount,before+math.floor(amount))
                if task.progress[c.key]~=before then changed=true end
            end
        end)
        if finish(row,task) then changed=true;completedAny=true end
    end
    if changed then C.advance(row,cfg,getTimestamp());saveRow(player,row);if completedAny and status then status(player,nil,true) end end
end
-- 只接受车辆认领管理模组已经成功写入的服务端操作，不接受客户端自行发送完成消息。
local function confirmedVehicleClaim(player)
    initialize()
    bump(player,"VEHICLE_CLAIM_CONFIRMED",nil,1)
end
-- 尽量在脚本加载时绑定，tick 会兼容后加载的车辆管理模组。
VehicleClaim.install(confirmedVehicleClaim)
-- Server-only success callback from the committed VCM pack transaction.
function S.confirmedVehicleStorage(player)
    initialize()
    bump(player,"VEHICLE_STORAGE_CONFIRMED",nil,1)
end
function S.confirmedVehicleSummon(player)
    initialize()
    bump(player,"VEHICLE_SUMMON_CONFIRMED",nil,1)
end
local function event(player,event)
    if not cfg or not cfg.enabled then return true end
    local row,identityError=account(player,false)
    if not row then return identityError==nil end
    if not row.started then return true end
    if row.pending then return false end
    if locks[row.account] then return false end
    local receipt=event.source..":"..event.receiptId
    if row.receipts[receipt] then return true end
    local changed,notify=false,false
    local function apply(task)
        if event.data.taskId and event.data.taskId~=task.definition.id then return end
        if event.occurredAt<task.acceptedAt then return end
        C.leaves(task.definition.objective,function(c)
            if O.matches(c,event,row) and (not c.area or B.inside(c.area,player)) then
                local before=task.progress[c.key] or 0
                if before<c.amount then
                    task.progress[c.key]=math.min(c.amount,before+(event.amount or 1));changed=true
                    row.bindings=row.bindings or {}
                    for field,binding in pairs(c.bind or {}) do row.bindings[binding]=event.data[field] end
                end
            end
        end)
        if finish(row,task) then changed=true;notify=true end
    end
    -- Before activation, only branches already unlocked by the current chapter
    -- can consume their opening NPC dialogue. Starting one does not start others.
    local active=C.active(row)
    for _,id in ipairs(active) do apply(row.tasks[id]) end
    for _,id in ipairs(cfg.branchOrder) do
        local d=cfg.branches[id]
        local chapter=row.chapters[d.chapterId]
        if d.enabled and not row.branches[id] and row.currentChapter==d.chapterId and chapter
            and event.occurredAt>=chapter.enteredAt
            and O.matches(d.trigger,event,row) then
            row.branches[id]={definition=C.copy(d),startedAt=event.occurredAt}
            local first=C.activate(row,cfg.tasks[d.tasks[1]],event.occurredAt)
            -- The verified opening event itself is the first story node.
            apply(first);changed=true;notify=true
        end
    end
    if changed then
        local count=0;for _ in pairs(row.receipts) do count=count+1 end
        assert(count<100000,"receipt archive full; administrator migration required")
        row.receipts[receipt]={type=event.type,at=event.occurredAt}
        C.advance(row,cfg,getTimestamp());saveRow(player,row)
        if notify and status then status(player,nil,true) end
    end
    return true
end
local function submit(player,row,task,goalKey)
    if not task or task.completedAt then return "invalid_task" end
    local goal
    C.leaves(task.definition.objective,function(c)if c.key==goalKey and c.type=="TURN_IN_ITEM" then goal=c end end)
    if not goal then return "invalid_action" end
    if goal.area and not B.inside(goal.area,player) then return "area" end
    local needed=goal.amount-(task.progress[goal.key] or 0);if needed<=0 then return "goal_ready" end
    local selected=Actions.inventory.collectPlayer(player,function(item)return O.itemsMatch(goal,item)end,{limit=needed})
    if #selected==0 then return "no_items" end
    local ok=Actions.inventory.consume(selected,function()
        local ids={};for _,entry in ipairs(selected) do ids[#ids+1]=tostring(entry.item:getID()) end
        row.pending={kind="SUBMIT",task=task.definition.id,goal=goal.key,items=ids,amount=#selected,
            before=task.progress[goal.key] or 0,at=getTimestamp()};saveRow(player,row)
    end,function()
        task.progress[goal.key]=(task.progress[goal.key] or 0)+#selected
        row.pending=nil;finish(row,task);C.advance(row,cfg,getTimestamp());saveRow(player,row)
    end)
    return ok and "submitted" or "review_required"
end
status=function(player,code,attentionOnly)
    local row,err=account(player,false)
    if attentionOnly then
        local claimableCount,hasUnread=0,false
        if row and cfg then
            if cfg.enabled and not row.pending then
                for _,task in pairs(row.tasks or {}) do
                    local rewards=task.definition and task.definition.rewards
                    if task.completedAt~=nil and task.reward and task.reward.status=="unclaimed" and type(rewards)=="table" and #rewards>0 then
                        claimableCount=claimableCount+1
                    end
                end
            end
            if cfg.enabled and row.unread then
                for _ in pairs(row.unread) do hasUnread=true;break end
            end
        else
            hasUnread=cfg and cfg.enabled or false
        end
        return T.reply(player,C.MODULE,"attention",{seq=row and row.seq or 0,releaseId=cfg and cfg.releaseId,
            enabled=cfg and cfg.enabled or false,configured=cfg~=nil,claimableCount=claimableCount,unread=hasUnread,error=code or err or (not cfg and "mainline_empty" or nil)})
    end
    local response={title=cfg and cfg.title,releaseId=cfg and cfg.releaseId,
        configured=cfg~=nil,autoStart=cfg and cfg.autoStart or false,
        enabled=cfg and cfg.enabled or false,error=code or err,configError=S.configError,
        inviteRead=row and row.read.invite or false,started=row and row.started or false,seq=row and row.seq or 0,tasks={},chapters={},branches={},previewTitles={},unread=false}
    if not cfg and not response.error then response.error="mainline_empty" end
    if row and cfg then
        response.completedAt=row.completedAt
        response.pending=row.pending~=nil
        for _ in pairs(row.unread) do response.unread=true;break end
        response.currentChapter=row.currentChapter
        local chapterIds,chapterSeen={},{}
        for _,id in ipairs(cfg and cfg.chapterOrder or {}) do chapterIds[#chapterIds+1]=id;chapterSeen[id]=true end
        for id in pairs(row.chapters) do if not chapterSeen[id] then chapterIds[#chapterIds+1]=id end end
        for _,id in ipairs(chapterIds) do
            local saved=row.chapters[id];local d=saved and saved.definition or cfg.chapters[id];local display=cfg.chapters[id] or d
            response.chapters[#response.chapters+1]={id=id,title=display.title,mode=d.mode,
                completedAt=saved and saved.completedAt,entered=saved~=nil,tasks=d.tasks,guide=saved and display.guide or nil}
            if saved then
                for _,taskId in ipairs(d.tasks or {}) do
                    local definition=cfg.tasks[taskId] or (row.tasks[taskId] and row.tasks[taskId].definition)
                    if definition then response.previewTitles[taskId]=definition.title end
                end
            end
        end
        for id,task in pairs(row.tasks) do
            local d=task.definition;local display=cfg.tasks[id] or d;local goals={}
            if id=="main_02_02" and (d.contentVersion or 1)<8 then display=d end
            -- 已领取任务的判定与进度保持快照；仅展示名称以当前有效热更新配置为准。
            -- 不再写死车辆认领目标的中文文案，避免覆盖配置或显示历史错误标签。
            local currentGoalLabels={}
            if type(display.objective)=="table" then
                C.leaves(display.objective,function(entry)
                    if entry.key and type(entry.label)=="string" and entry.label~="" then
                        currentGoalLabels[entry.key]={type=entry.type,label=entry.label}
                    end
                end)
            end
            C.leaves(d.objective,function(c)
                local missing=C.eventTypes[c.type] and not Actions.hasEventSource(c.source,c.type)
                -- 认领事件由服务端车辆模块成功操作回调提供；旧配置的绑定车 ID 要求对本目标无效。
                if c.type=="VEHICLE_CLAIM_CONFIRMED" then missing=not VehicleClaim.available() end
                if c.type=="VEHICLE_STORAGE_CONFIRMED" then missing=not (VCMStorage and VCMStorage.Play and type(VCMStorage.Play.pack)=="function") end
                if c.type=="VEHICLE_SUMMON_CONFIRMED" then missing=not (VCMStorage and VCMStorage.Play and type(VCMStorage.Play.summon)=="function") end
                local live=currentGoalLabels[c.key]
                local label=(live and live.type==c.type and live.label) or c.label
                goals[#goals+1]={key=c.key,type=c.type,label=label,current=task.progress[c.key] or 0,target=c.amount,
                    missing=missing or nil,canSubmit=c.type=="TURN_IN_ITEM" and not task.completedAt and not row.pending}
            end)
            local rewards={};for _,r in ipairs(d.rewards or {}) do rewards[#rewards+1]={label=r.label,amount=r.amount,item=r.item,currency=r.currency,provider=r.provider} end
            response.tasks[#response.tasks+1]={id=id,title=display.title,body=display.body,storyBody=display.storyBody,
                completedAt=task.completedAt,acceptedAt=task.acceptedAt,goals=goals,rewardStatus=task.reward.status,
                rewards=rewards,unread=row.unread["task:"..id] or false}
        end
        local branchIds,branchSeen={},{}
        for _,id in ipairs(cfg and cfg.branchOrder or {}) do branchIds[#branchIds+1]=id;branchSeen[id]=true end
        for id in pairs(row.branches) do if not branchSeen[id] then branchIds[#branchIds+1]=id end end
        for _,id in ipairs(branchIds) do
            local d=cfg.branches[id];local saved=row.branches[id]
            if saved or (d and d.enabled and not d.hiddenUntilStarted and row.currentChapter==d.chapterId) then
                local definition=saved and saved.definition or d
                local display=d or definition
                response.branches[#response.branches+1]={id=id,title=display.title,body=display.body,
                    storyBody=display.storyBody,tasks=definition.tasks,started=saved~=nil,
                    completedAt=saved and saved.completedAt,chapterId=definition.chapterId,
                    unread=row.unread["clue:"..id..":"..definition.contentVersion] or false,clueKey="clue:"..id..":"..definition.contentVersion,triggerAvailable=Actions.hasEventSource(definition.trigger.source,definition.trigger.type)}
            end
        end
    else response.unread=cfg and cfg.enabled or false end
    table.sort(response.tasks,function(a,b)return a.acceptedAt==b.acceptedAt and a.id<b.id or a.acceptedAt<b.acceptedAt end)
    RewardState.annotate("main",response)
    if attentionOnly then
        return T.reply(player,C.MODULE,"attention",{seq=response.seq,releaseId=response.releaseId,
            enabled=response.enabled,configured=response.configured,claimableCount=response.claimableCount,error=response.error})
    end
    T.reply(player,C.MODULE,"status",response)
end
local function command(module,kind,player,args)
    if module~=C.MODULE or not player then return end
    initialize()
    if kind=="status" or kind=="attention" then
        local now=getTimestampMs();if rates[player] and now>=rates[player] and now-rates[player]<250 then return end;rates[player]=now
        local ok,err=pcall(function()local row=account(player,false);if row and kind=="status" then sample(player,row) end;status(player,nil,kind=="attention")end)
        if not ok then log(err);status(player,"storage_error",kind=="attention") end
        return
    end
    if kind~="start" and kind~="claim" and kind~="submit" and kind~="read" then return end
    local now=getTimestampMs()
    if actionRates[player] and now>=actionRates[player] and now-actionRates[player]<200 then return end
    actionRates[player]=now
    if not cfg or not cfg.enabled then return status(player,"mainline_empty") end
    if type(args)~="table" or args.releaseId~=cfg.releaseId then return status(player,"stale_config") end
    local row,err=account(player,true);if not row then return status(player,err) end
    if row.seq~=args.seq then return status(player,"stale_state") end
    if locks[row.account] then return status(player,"busy") end
    locks[row.account]=true
    local ok,code=pcall(function()
        if row.pending then return "review_required" end
        if kind=="read" then
            local key=args.key
            if (key=="invite" and not row.read.invite) or (type(key)=="string" and row.unread[key]) then
                row.read[key]=true;row.unread[key]=nil
                local branchId=type(key)=="string" and key:match("^clue:([%w_%-]+):%d+$")
                if branchId then
                    local prefix="clue:"..branchId..":"
                    for old in pairs(row.unread) do if old:sub(1,#prefix)==prefix then row.unread[old]=nil end end
                end
                saveRow(player,row)
            end
            return
        end
        if kind=="start" then
            if row.started then return "already_started" end
            begin(row);saveRow(player,row);return "started"
        end
        local task=row.tasks[args.id]
        if not task then return "invalid_task" end
        if kind=="submit" then return submit(player,row,task,args.goal) end
        local _,why=R.claim(player,row,task)
        C.advance(row,cfg,getTimestamp());saveRow(player,row);return why
    end)
    locks[row.account]=nil
    if not ok then log(code);code=row.broken and "storage_error" or "review_required" end
    status(player,code)
end
-- Server-only NPC bridge. Read copies of accepted task snapshots; never expose
-- account rows or activate arbitrary tasks. Delivery uses the same submit/locks
-- and write-ahead inventory transaction as the journal command above.
function S.queryNPC(player,taskId)
    initialize()
    if not C.id(taskId) then return nil,"invalid_task" end
    if not cfg or not cfg.enabled then return nil,"mainline_empty" end
    local row,err=account(player,false)
    if err then return nil,err end
    if row and (row.pending or locks[row.account]) then return nil,row.pending and "review_required" or "busy" end
    local task=row and row.tasks[taskId]
    if not task and not cfg.tasks[taskId] then return nil,"invalid_task" end
    local result={state="inactive",goals={},seq=row and row.seq or 0,releaseId=cfg.releaseId}
    if task then
        result.state=task.completedAt and (task.reward.status=="done" and "claimed" or "completed") or "active"
        C.leaves(task.definition.objective,function(goal)result.goals[goal.key]=task.progress[goal.key] or 0 end)
    end
    return result
end
function S.eventReadyNPC(player)
    initialize()
    local row,err=account(player,false)
    if err then return false,err end
    if row and (row.pending or locks[row.account]) then return false,row.pending and "review_required" or "busy" end
    if row then sample(player,row) end
    return true
end
function S.wantsInteraction(d)
    initialize()
    if not cfg or not cfg.enabled then return false end
    local event={type="NPC_INTERACTION_STARTED",source="npc",data={npcId=d.id,npcKey=d.npcKey or d.id,storyKey=d.storyKey or ""}}
    for _,id in ipairs(cfg.branchOrder) do
        local b=cfg.branches[id]
        if b.enabled and b.trigger.type==event.type and O.matches(b.trigger,event,{}) then return true end
    end
    return false
end
function S.canConsumeEvents(player)
    initialize()
    if not cfg or not cfg.enabled then return false end
    local row=account(player,false)
    return row~=nil and row.started and not row.pending and not locks[row.account] and not row.broken
end
function S.captureEvent(player,kind,source)
    initialize()
    if not cfg or not cfg.enabled then return {} end
    local row=account(player,false)
    if not row or not row.started or row.broken then return {} end
    local result={}
    for _,id in ipairs(C.active(row)) do
        local interested=false
        C.leaves(row.tasks[id].definition.objective,function(c)
            if c.type==kind and c.source==source then interested=true end
        end)
        if interested then result[#result+1]={taskId=id,acceptedAt=row.tasks[id].acceptedAt} end
    end
    return result
end
function S.syncNPC(player) initialize();status(player) end
function S.submitNPC(player,taskId,goalKey)
    initialize()
    if not cfg or not cfg.enabled then return false,"mainline_empty" end
    if not C.id(taskId) or not C.id(goalKey) then return false,"invalid_action" end
    local row,err=account(player,false)
    if not row then return false,err or "invalid_task" end
    if locks[row.account] then return false,"busy" end
    if row.pending then return false,"review_required" end
    locks[row.account]=true
    local ok,code=pcall(submit,player,row,row.tasks[taskId],goalKey)
    locks[row.account]=nil
    if not ok then log(code);code=row.broken and "storage_error" or "review_required" end
    status(player,code)
    return ok and code=="submitted",code
end
function S.registerRewardProvider(name,provider) R.register(name,provider) end
-- Server-only administration: resolving an uncertain reward is an audited
-- decision, never a client 'complete task' command.
function S.resolveReward(player,taskId,slotId,paid,reference)
    assert(type(reference)=="string" and #reference>=3 and #reference<=240,"audit reference required")
    assert(type(paid)=="boolean","paid boolean required")
    local row=assert(account(player,false));assert(not locks[row.account],"busy")
    local task=assert(row.tasks[taskId]);local entry=assert(task.reward.entries and task.reward.entries[slotId])
    assert(entry.status=="review" or entry.status=="attempting","no uncertain reward")
    entry.status=paid and "done" or "unclaimed";entry.resolution=reference;task.reward.status="unclaimed";saveRow(player,row)
    if status then status(player,nil,true) end
    log("reward review "..row.account.."/"..taskId.."/"..slotId.." paid="..tostring(paid).." ref="..reference)
end
function S.resolveSubmission(player,credited,reference)
    assert(type(reference)=="string" and #reference>=3 and #reference<=240,"audit reference required")
    assert(type(credited)=="boolean","credited boolean required")
    local row=assert(account(player,false));assert(not locks[row.account],"busy")
    local pending=assert(row.pending);assert(pending.kind=="SUBMIT","no pending delivery")
    local task=assert(row.tasks[pending.task]);local goal
    C.leaves(task.definition.objective,function(c)if c.key==pending.goal then goal=c end end)
    assert(goal and C.integer(pending.before,0,goal.amount) and C.integer(pending.amount,1,100),"invalid delivery reservation")
    task.progress[goal.key]=math.min(goal.amount,pending.before+(credited and pending.amount or 0))
    row.resolutions=row.resolutions or {};row.resolutions[#row.resolutions+1]={kind="SUBMIT",task=pending.task,
        at=getTimestamp(),credited=credited,reference=reference,items=pending.items}
    row.pending=nil;finish(row,task);if cfg then C.advance(row,cfg,getTimestamp()) end;saveRow(player,row)
    if status then status(player,nil,true) end
    log("delivery review "..row.account.."/"..pending.task.." credited="..tostring(credited).." ref="..reference)
end
local function tick()
    initialize()
    VehicleClaim.install(confirmedVehicleClaim)
    if initialScanPending and not require("MewrenActivity/MAC_ConfigScan").busy() then initialScanPending=not S.reload() end
    local now=getTimestampMs();if now>=lastTick and now-lastTick<1000 then return end;lastTick=now
    local players=T.players();local online={}
    if players then for i=0,players:size()-1 do
        local player=players:get(i)
        local ok,err=pcall(function()
            local row=autoStart(player) or account(player,false);if row then online[row.account]=true;sample(player,row);Feedback.observe(player,"main",row,cfg) end
        end)
        if not ok then log(err) end
    end end
    for id in pairs(cache) do if not online[id] then cache[id]=nil end end
end
Actions.subscribe("mainline",{hasInterest=function(kind,id)
    if not cfg or not cfg.enabled then return false end
    for _,row in pairs(cache) do if type(row)=="table" and not row.broken and not row.pending then
        for _,tid in ipairs(C.active(row)) do
            local interested=false
            C.leaves(row.tasks[tid].definition.objective,function(c)
                if c.type==kind and B.matchesAction(c,kind,id,nil,false) then interested=true end
            end)
            if interested then return true end
        end
    end end
    return false
end,onBehavior=function(player,kind,id,amount)bump(player,kind,id,amount)end,
    onKill=function(player,zombie)bump(player,"KILL_ZOMBIE",nil,1,zombie)end,onEvent=event})
local seen=setmetatable({},{__mode="k"})
Kills.subscribe("mainline_legacy",{onCreate=function(zombie)seen[zombie]=nil end,onDead=function(zombie)
    if not zombie or seen[zombie] or not zombie:isDead() then return end
    local player=zombie:getAttackedBy()
    if player and instanceof(player,"IsoPlayer") then seen[zombie]=true;bump(player,"KILL_ZOMBIE",nil,1,zombie) end
end})
Scheduler.register("mainline",function()return Scheduler.minutes("TaskConfigCheckMinutes")end,2/3,S.reload)
T.registerServer(C.MODULE,command,initialize)
Events.OnClientCommand.Add(command)
local tickEvent=Events.OnTickEvenPaused or Events.OnTick;tickEvent.Add(tick)
if Events.OnServerStarted then Events.OnServerStarted.Add(initialize) end
if Events.OnGameStart then Events.OnGameStart.Add(initialize) end
if Events.OnPlayerLogin then Events.OnPlayerLogin.Add(function(player)initialize();autoStart(player)end) end
return S
