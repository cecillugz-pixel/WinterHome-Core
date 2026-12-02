if isClient and isClient() then return end
local T=require "MewrenActivity/MAC_Transport"
local Feedback=require "MewrenActivity/MAC_ProgressBanners"
local C=require "MewrenActivity/Tasks/MAT_Core"
local F=require "MewrenActivity/Tasks/MAT_Config"
local D=require "MewrenActivity/Tasks/MAT_Store"
local Behavior=require "MewrenActivity/Events/MACE_Behavior"
local Scheduler=require "MewrenActivity/MAC_ConfigScheduler"
local KillRouter=require "MewrenActivity/MAC_KillRouter"
local Actions=require "MewrenActivity/MAC_ActionCore"
local Inventory=Actions.inventory
local RewardState=require "MewrenActivity/MAC_TaskRewardState"
MAT_Server=MAT_Server or {}
local S=MAT_Server
if S.loaded then return S end
S.loaded=true
local cache,locks,baselines,rates={},{},setmetatable({},{__mode="k"}),setmetatable({},{__mode="k"})
local absent={}
local pool,signature,initialized=nil,nil,false
local lastTick=0
local lastDay=nil
local function reload()
    local ok,candidate,sig=pcall(F.load)
    if not ok then
        S.configError=tostring(candidate)
        print("[MewrenTasks] "..getText("IGUI_MewrenTasks_PoolRetained")..S.configError)
        return false
    end
    if not candidate then S.configError=nil;return false end
    local changed=signature~=sig
    pool,signature=candidate,sig;S.configError=nil
    if changed and S.refreshImageReferences then pcall(S.refreshImageReferences) end
    return true
end
local function initialize()
    if initialized then return end
    initialized=true;reload()
end
local function account(player,readOnly)
    initialize()
    local day=C.day()
    local unavailable
    if not pool or not pool.enabled then
        unavailable=S.configError and "pool_unavailable" or "daily_empty"
    end
    local id,identityError=C.identity(player)
    if not id then return nil,unavailable or identityError or "steam_pending" end
    local key=id.."_"..day
    if cache[key]==false then return nil,"storage_error" end
    local row=cache[key]
    if not row then
        local found
        if not absent[key] then
            local ok,value=pcall(D.load,id,day)
            if not ok then cache[key]=false;print("[MewrenTasks] "..getText("IGUI_MewrenTasks_StoreReadError")..tostring(value));return nil,"storage_error" end
            found=value
            if not found then absent[key]=day end
        end
        row=found
        if not row then
            if readOnly then return nil,unavailable or "daily_empty" end
            if unavailable then return nil,unavailable end
            row={account=id,day=day,seq=0,claims=0,rerolls=0,rules=C.copy(pool.rules),tasks=C.draw(pool)}
            local saved,err=pcall(D.save,row)
            if not saved then cache[key]=false;return nil,"storage_error" end
        end
        cache[key]=row;absent[key]=nil
    end
    if row.broken then return nil,"storage_error" end
    Feedback.prime(player,"daily",row)
    return row
end
function S.completedDailyCount(player)
    -- Read the committed shared ledger. Activity queries never allocate tasks,
    -- sample goals, change quota, or turn an uncertain payout into completion.
    local row,err=account(player,true)
    return row and row.claims or 0,err
end
local status
local function complete(row) return row.claims>=row.rules.maxRewardClaims end
local function bump(row,kind,identifier,amount,subject,player)
    if complete(row) or row.pending or amount<=0 then return false end
    local changed,newlyCompleted=false,false
    for _,task in ipairs(row.tasks) do
        local o=task.definition.objective;local matches=o.type==kind
        if matches and (kind=="CRAFT_RECIPE" or kind=="VEHICLE_REPAIR") then
            matches=Behavior.matchesAction(o,kind,identifier,nil,false)
        end
        if matches and kind=="KILL_ZOMBIE" then
            if o.area then matches=subject~=nil and Behavior.inside(o.area,subject)
            else matches=subject==nil or identifier=="market_confirmed" end
        end
        if matches and not task.claimed and task.progress<o.target then
            task.progress=math.min(o.target,task.progress+amount);changed=true
            if task.progress>=o.target then newlyCompleted=true end
        end
    end
    if changed then D.save(row) end
    if newlyCompleted and player and status then status(player,nil,nil,true) end
    return changed
end
local function sample(player,row)
    if KillRouter.marketEnabled() then
        -- Never mix the player's native cumulative delta with verified kill events.
        baselines[player]=nil
        return
    end
    local kills=math.max(0,tonumber(player:getZombieKills()) or 0)
    local prior=baselines[player]
    baselines[player]={kills=kills,day=row.day,account=row.account}
    if prior and prior.day==row.day and prior.account==row.account then
        bump(row,"KILL_ZOMBIE",nil,math.max(0,kills-prior.kills),nil,player)
    end
end
status=function(player,code,result,attentionOnly)
    local row,err=account(player)
    if not row then return T.reply(player,C.MODULE,attentionOnly and "attention" or "status",{error=code or err,tasks={},claims=0,claimableCount=0,result=result}) end
    local tasks={}
    for _,task in ipairs(row.tasks) do
        local d=task.definition
        tasks[#tasks+1]={id=d.id,title=d.title,body=d.body,category=d.category,
            objective=d.objective,rewards=C.copy(d.rewards or {}),progress=task.progress,claimed=task.claimed,state=C.state(row,task)}
    end
    local response={day=row.day,seq=row.seq,tasks=tasks,claims=row.claims,maxClaims=row.rules.maxRewardClaims,
        rerolls=row.rerolls or 0,reward=row.rules.reward.amount,pending=row.pending~=nil,error=code,result=result,refreshCaption=getText("IGUI_MewrenTasks_RefreshCaption")}
    RewardState.annotate("daily",response)
    if attentionOnly then
        return T.reply(player,C.MODULE,"attention",{day=row.day,seq=row.seq,claimableCount=response.claimableCount})
    end
    T.reply(player,C.MODULE,"status",response)
end
local function taskById(row,id)
    for _,task in ipairs(row.tasks) do if task.definition.id==id then return task end end
end
local Conditions=require "MewrenActivity/MAC_Conditions"
local function validItem(item,o)return Conditions.itemsMatch(o,item)end

local function collect(player,o,needed)
    return Inventory.collectPlayer(player,function(item) return validItem(item,o) end,{limit=needed})
end
local function submit(player,row,task)
    local o=task.definition.objective
    if o.type~="TURN_IN_ITEM" then return "invalid_action" end
    local needed=o.target-task.progress;if needed<=0 then return "goal_ready" end
    local items=collect(player,o,needed)
    if #items==0 then return "no_items" end
    local ok=Inventory.consume(items,function()
        local ids={};for _,pair in ipairs(items) do ids[#ids+1]=tostring(pair.item:getID()) end
        row.pending={kind="SUBMIT",task=task.definition.id,username=player:getUsername(),amount=#items,items=ids}
        D.save(row)
    end,function()
        task.progress=math.min(o.target,task.progress+#items)
        row.pending=nil;D.save(row)
    end)
    if not ok then return "review_required" end

    return "submitted"
end
local function claim(player,row,task)
    if task.claimed then return "already_claimed" end
    if task.progress<task.definition.objective.target then return "goal_incomplete" end
    local market=YeseMarketServer
    if not market or type(market.PlayerData)~="function" or type(market.AddCoins)~="function" or type(market.CoinRoom)~="function" then return "market_unavailable" end
    local amount=row.rules.reward.amount
    local ok,before,room=pcall(function() return tonumber(market.PlayerData(player).coins),market.CoinRoom(player) end)
    if not ok or not before or type(room)~="number" then return "market_unavailable" end
    if room<amount then return "wallet_full" end
    local reputation=tonumber(task.definition.rewards and task.definition.rewards.guildReputation) or 0
    local guild=nil
    if reputation>0 and MewrenGuild and MewrenGuild.playerFaction and MewrenGuild.playerFaction(player) then
        if not MewrenGuildServer or not MewrenGuildServer.captureGuild or not MewrenGuildServer.addGuildReputation then
            return "guild_unavailable"
        end
        guild=MewrenGuildServer.captureGuild(player)
        if not guild or type(guild.id)~="string" or guild.id=="" then return "guild_unavailable" end
    end
    row.pending={kind="CLAIM",task=task.definition.id,username=player:getUsername(),before=before,amount=amount,guild=guild}
    D.save(row)
    local paid,result=pcall(market.AddCoins,player,amount)
    local readable,after=pcall(function() return tonumber(market.PlayerData(player).coins) end)
    if readable and after==before+amount then
        row.pending.paid=true;D.save(row)
        if reputation>0 and row.pending.guild then
            local guild=MewrenGuildServer
            if not guild or not guild.addGuildReputation then return 'review_required' end
            local ok,credited=pcall(guild.addGuildReputation,row.pending.guild.id,reputation,
                'task:'..row.account..':'..row.day..':'..task.definition.id,row.pending.guild.info)
            if not ok or credited~=true then return 'review_required' end
        end
        task.claimed=true;row.claims=row.claims+1;row.pending=nil;D.save(row)
        if market.RecordPlayerFlow then pcall(market.RecordPlayerFlow,player,"in","activity_center",task.definition.id,1,amount,{label=getText("IGUI_MewrenTasks_RewardFlowLabel")}) end
        if market.SendPlayerState then pcall(market.SendPlayerState,player) end
        return "claimed"
    end
    if readable and after==before and (not paid or result==false) then
        row.pending=nil;D.save(row);return "market_unavailable"
    end
    print("[MewrenTasks] "..getText("IGUI_MewrenTasks_ClaimReviewLog")..row.account.." day="..row.day.." task="..task.definition.id)
    return "review_required"
end
function S.recoverPending(player,delivered)
 local row,err=account(player,true);if not row then return false,err end
 local pending=row.pending;if not pending then return false,'no_pending' end
 if delivered==false then
  if pending.paid then return false,'payment_already_confirmed' end
  row.pending=nil;D.save(row);if status then status(player,nil,nil,true) end;return true
 end
 local task=taskById(row,pending.task);if not task then return false,'invalid_task' end
 if pending.kind=='SUBMIT' then task.progress=math.min(task.definition.objective.target,task.progress+pending.amount)
 elseif pending.kind=='CLAIM' then
  local reputation=task.definition.rewards and task.definition.rewards.guildReputation or 0
  if reputation>0 and pending.guild then
   if not MewrenGuildServer or not MewrenGuildServer.addGuildReputation then return false,'guild_unavailable' end
   local ok,credited,reason=pcall(MewrenGuildServer.addGuildReputation,pending.guild.id,reputation,
       'task:'..row.account..':'..row.day..':'..task.definition.id,pending.guild.info)
   if not ok or credited~=true then return false,reason or 'guild_unavailable' end
  end
  if not task.claimed then task.claimed=true;row.claims=row.claims+1 end
 else return false,'invalid_pending' end
 row.pending=nil;D.save(row);if status then status(player,nil,nil,true) end;return true
end
function S.pendingState(player)
 local row=account(player,true)
 return row and {seq=row.seq,pending=row.pending,claims=row.claims} or nil
end
function S.imageBodies()
    local bodies,seen={},{}
    local function add(d) if d.body and not seen[d.body] then seen[d.body]=true;bodies[#bodies+1]=d.body end end
    for _,d in ipairs(pool and pool.tasks or {}) do add(d) end
    for _,row in pairs(cache) do if row then for _,task in ipairs(row.tasks) do add(task.definition) end end end
    return bodies
end
function S.refreshImageReferences()
    local names={}
    local K=require "MewrenNotice/MNC_Core"
    for _,body in ipairs(S.imageBodies()) do
        for _,name in ipairs(K.imageNames(body)) do names[#names+1]=name end
    end
    require("MewrenAssets/AssetServer").setReferences("tasks","notice",names)
end
function S.hasBehaviorInterest(kind,id)
    if kind~="CRAFT_RECIPE" and kind~="VEHICLE_REPAIR" then return false end
    for _,row in pairs(cache) do if row and not row.broken and not row.pending and not complete(row) then
        for _,task in ipairs(row.tasks) do local o=task.definition.objective
            if not task.claimed and task.progress<o.target and o.type==kind and (not id or Behavior.matchesAction(o,kind,id,nil,false)) then return true end
        end
    end end
    return false
end
function S.recordBehavior(player,kind,id,amount)
    if (kind~="CRAFT_RECIPE" and kind~="VEHICLE_REPAIR") or type(amount)~="number" or amount~=amount
        or amount==math.huge or amount<=0 then return end
    local row=account(player);if row then bump(row,kind,id,math.floor(amount),nil,player) end
end
local seenDeaths=setmetatable({},{__mode="k"})
local function zombieDead(zombie)
    if not zombie or seenDeaths[zombie] or not zombie:isDead() then return end
    local player=zombie:getAttackedBy()
    if not player or not instanceof(player,"IsoPlayer") then return end
    seenDeaths[zombie]=true
    local row=account(player)
    if row then bump(row,"KILL_ZOMBIE",nil,1,zombie,player) end
end
local function confirmedKill(player,zombie)
    -- One kill contributes to all matching ordinary/area objectives exactly once.
    -- A single bump means only one authoritative snapshot write per kill.
    local row=account(player)
    if row then bump(row,"KILL_ZOMBIE","market_confirmed",1,zombie,player) end
end
-- Legacy no-market death path still runs through the shared kill router.
KillRouter.subscribe("daily_tasks_legacy",{
    onCreate=function(zombie) seenDeaths[zombie]=nil end,
    onDead=zombieDead,
})
-- The same confirmed action drives tasks, event conditions and campaigns.
Actions.subscribe("daily_tasks",{
    hasInterest=S.hasBehaviorInterest,
    onBehavior=S.recordBehavior,
    onKill=confirmedKill,
})
local function onCommand(module,command,player,args)
    if module~=C.MODULE or not player then return end
    local now=getTimestampMs();local rate=rates[player] or {};rates[player]=rate
    local key=(command=="status" or command=="attention") and "status" or "action"
    if rate[key] and now>=rate[key] and now-rate[key]<250 then return end
    rate[key]=now
    local row,err=account(player)
    if not row then return status(player,err,nil,command=="attention") end
    if command=="attention" then return status(player,nil,nil,true) end
    if command=="status" then
        if row.pending and row.pending.paid then S.recoverPending(player,true) end
        local ok,why=pcall(sample,player,row)
        return status(player,not ok and "storage_error" or nil)
    end
    if command=="reroll" then
        if type(args)~="table" or args.day~=row.day then return status(player,"stale_day") end
        if locks[row.account] or row.pending then return status(player,"busy") end
        if complete(row) or (row.rerolls or 0)>=1 then return status(player,"quota_reached") end
        if not pool or not pool.enabled or #row.tasks~=7 then return status(player,"pool_unavailable") end
        locks[row.account]=true
        local ok,why=pcall(function()
            local keep={}
            for _,task in ipairs(row.tasks) do
                if task.claimed or task.progress>=task.definition.objective.target then keep[#keep+1]=task end
            end
            local rows=require("MewrenActivity/Tasks/MAT_Draw").draw(pool,nil,C.copy,keep)
            row.tasks=rows;row.rerolls=1;D.save(row)
        end)
        locks[row.account]=nil
        return status(player,ok and "rerolled" or "pool_unavailable")
    end
    if command~="claim" and command~="submit" then return end
    local result
    if type(args)=="table" and type(args.id)=="string" and #args.id<=64 and type(args.day)=="string"
        and type(args.requestId)=="number" and args.requestId==math.floor(args.requestId)
        and args.requestId>=1 and args.requestId<=2147483647 then
        result={kind=command,id=args.id,day=args.day,requestId=args.requestId}
    end
    if type(args)~="table" or args.day~=row.day or type(args.id)~="string" or #args.id>64 then return status(player,"stale_day",result) end
    if locks[row.account] then return status(player,"busy",result) end
    locks[row.account]=true
    local ok,code=pcall(function()
        sample(player,row)
        if row.pending then return "review_required" end
        if complete(row) then return "quota_reached" end
        local task=taskById(row,args.id);if not task then return "invalid_task" end
        if command=="claim" then return claim(player,row,task) end
        return submit(player,row,task)
    end)
    locks[row.account]=nil
    if not ok then print("[MewrenTasks] "..getText("IGUI_MewrenTasks_ActionErrorLog")..tostring(code));code=row.broken and "storage_error" or row.pending and "review_required" or "storage_error" end
    status(player,code,result)
end
local function tick()
    local now=getTimestampMs();if now>=lastTick and now-lastTick<1000 then return end;lastTick=now
    initialize()
    local players=T.players()
    if players then for i=0,players:size()-1 do
        local player=players:get(i)
        local ok,err=pcall(function() local row=account(player);if row then sample(player,row);Feedback.observe(player,"daily",row) end end)
        if not ok then print("[MewrenTasks] "..getText("IGUI_MewrenTasks_ProgressErrorLog")..tostring(err)) end
    end end
    -- Keep current-day states only; persisted snapshots remain on disk.
    local day=C.day();local rolled=lastDay~=nil and lastDay~=day;lastDay=day
    for key,row in pairs(cache) do if row and row.day~=day then cache[key]=nil end end
    for key,value in pairs(absent) do if value~=day then absent[key]=nil end end
    if rolled and players and status then for i=0,players:size()-1 do pcall(status,players:get(i),nil,nil,true) end end
end
Scheduler.register("tasks",function() return Scheduler.minutes("TaskConfigCheckMinutes") end,1/3,function() F.scan(function() reload() end,function(err) S.configError=err;print("[MewrenTasks] "..getText("IGUI_MewrenTasks_PoolRetained")..err) end) end)
T.registerServer(C.MODULE,onCommand,initialize)
Events.OnClientCommand.Add(onCommand)
local configTickEvent=Events.OnTickEvenPaused or Events.OnTick
configTickEvent.Add(tick)
if Events.OnServerStarted then Events.OnServerStarted.Add(initialize) end
if Events.OnGameStart then Events.OnGameStart.Add(initialize) end
-- Establish a baseline at login instead of requiring the task window to be open.
if Events.OnPlayerLogin then Events.OnPlayerLogin.Add(function(player) local row=account(player);if row then sample(player,row) end end) end
return S
