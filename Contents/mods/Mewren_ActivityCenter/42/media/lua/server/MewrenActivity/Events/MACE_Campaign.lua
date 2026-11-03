local Transport=require "MewrenActivity/MAC_Transport"
require "MewrenActivity/Events/MACE_Core"
require "MewrenActivity/Events/MACE_Behavior"
local Special = require "MewrenActivity/Events/MACE_Boss"
local R = require "MewrenActivity/Events/MACE_Rewards"
MACE_Campaign = MACE_Campaign or {}
local M = MACE_Campaign
local C = MACE_Core
local B = MACE_Behavior
local Daily=require "MewrenActivity/Events/MACE_DailyGoals"
local Inventory=require "MewrenActivity/MAC_ActionInventory"
local behaviorTypes = {}
local hasKillGoals = false
local definitions, data, grant = {}, nil, nil
local countedLifeKeys, countedLifeOrder = {}, {}
local countedLifeCursor, countedLifeCount, lifeSerial = 1, 0, 0
local COUNTED_LIFE_LIMIT = 4096
local KILLER_KEY = "MewrenActivityCampaignKillPlayerKey"
local COUNTED_KEY = "MewrenActivityCampaignKillCounted"
local LIFE_KEY = "MewrenActivityCampaignKillLife"
local SPECIAL_KEY = "MewrenActivityCampaignKillSpecialType"

local function validLabel(v)
    if type(v) == "string" then return v ~= "" and #v <= 240 end
    return type(v) == "table" and type(v.CN) == "string" and v.CN ~= ""
        and #v.CN <= 240
end
local function itemId(v)
    return type(v) == "string" and #v <= 120 and v:match("^[%w_]+%.[%w_]+$") ~= nil
end
local function validSpecialType(v)
    return type(v)=="string" and v~="" and #v<=80 and v:match("^[%w_.%-]+$")~=nil
end
local function validateSpecialFilter(goal,path,checkValue)
    local forms=(goal.specialType~=nil and 1 or 0)+(goal.specialTypes~=nil and 1 or 0)
    checkValue(forms==1,path,"exactly one of specialType/specialTypes required")
    if goal.specialType~=nil then
        checkValue(validSpecialType(goal.specialType),path..".specialType","invalid special type")
        return
    end
    checkValue(type(goal.specialTypes)=="table" and #goal.specialTypes>=1 and #goal.specialTypes<=16,
        path..".specialTypes","1..16 special types required")
    local seen={}
    for i,value in ipairs(goal.specialTypes) do
        checkValue(validSpecialType(value) and not seen[value],path..".specialTypes["..i.."]",
            "invalid or duplicate special type")
        seen[value]=true
    end
end
local function areaOK(a)
    if type(a) ~= "table" then return false end
    for _, k in ipairs({"x1", "y1", "x2", "y2"}) do
        if not C.integer(a[k], -100000, 100000) then return false end
    end
    return a.x1 <= a.x2 and a.y1 <= a.y2
        and (a.z == nil or C.integer(a.z, -20, 50))
end
local function inside(a, x, y, z)
    return not a or (x >= a.x1 and x <= a.x2 and y >= a.y1 and y <= a.y2
        and (a.z == nil or z == a.z))
end
local function nextUnlock(rule, now)
    if not rule or rule.type == "AFTER_MINUTES" then
        return now + ((rule and rule.minutes or 0) * 60)
    end
    local offset = rule.utcOffsetMinutes * 60
    local localNow = now + offset
    local day = math.floor(localNow / 86400) * 86400
    local nextTime = day + rule.hour * 3600 + rule.minute * 60
    if nextTime <= localNow then nextTime = nextTime + 86400 end
    return nextTime - offset
end
local function check(ok, path, why)
    if not ok then error(path .. ": " .. why) end
end

function M.validate(list, validateRewards)
    check(type(list) == "table" and #list <= 16, "campaigns", "array of at most 16 required")
    local result = {}
    for n, e in ipairs(list) do
        local p = "campaigns[" .. n .. "]"
        check(type(e) == "table" and C.validId(e.id), p .. ".id", "invalid ID")
        check(not result[e.id], p .. ".id", "duplicate campaign ID")
        check(type(e.enabled) == "boolean" and validLabel(e.title), p, getText("IGUI_WinterHome0844_f6b65ba8cdaf"))
        check(e.mode == "GLOBAL" or e.mode == "PERSONAL", p .. ".mode", "GLOBAL or PERSONAL required")
        check(e.requireStageRewardClaim == nil or type(e.requireStageRewardClaim) == "boolean",
            p .. ".requireStageRewardClaim", "boolean required")
        check(e.utcOffsetMinutes == nil or C.integer(e.utcOffsetMinutes, -720, 840),
            p .. ".utcOffsetMinutes", "-720..840 required")
        check(C.integer(e.startAt, 0, 4102444800) and C.integer(e.endAt, 0, 4102444800)
            and e.startAt < e.endAt, p .. ".startAt/endAt", "valid time window required")
        check(type(e.stages) == "table" and #e.stages >= 1 and #e.stages <= 8,
            p .. ".stages", "1..8 stages required")
        local ids = {}
        local rewardStages = 0
        for i, stage in ipairs(e.stages) do
            local sp = p .. ".stages[" .. i .. "]"
            check(type(stage) == "table" and C.validId(stage.id) and stage.id ~= "final" and not ids[stage.id]
                and validLabel(stage.label), sp .. ".id/label", getText("IGUI_WinterHome0844_ac55245dbff8"))
            ids[stage.id] = true
            check(type(stage.goals) == "table" and #stage.goals >= 1 and #stage.goals <= 8,
                sp .. ".goals", "1..8 goals required")
            local goalIds = {}
            for j, goal in ipairs(stage.goals) do
                local gp = sp .. ".goals[" .. j .. "]"
                check(type(goal) == "table" and C.validId(goal.id) and not goalIds[goal.id]
                    and validLabel(goal.label), gp, getText("IGUI_WinterHome0844_d209d4190d7a"))
                goalIds[goal.id] = true
                check(goal.type == "KILL_ZOMBIE" or goal.type == "KILL_BOSS_ZOMBIE"
                    or goal.type == "KILL_SPECIAL_ZOMBIE"
                    or goal.type == "TURN_IN" or goal.type == "DAILY_GOALS" or B.types[goal.type], gp .. ".type", "unsupported goal")
                check(C.integer(goal.personalTarget, 1, 10000000), gp .. ".personalTarget", "positive integer required")
                if e.mode == "GLOBAL" then
                    check(C.integer(goal.globalTarget, 1, 10000000), gp .. ".globalTarget", "positive integer required")
                end
                if goal.type == "DAILY_GOALS" then
                    check(e.mode=="PERSONAL",gp,"daily aggregate requires PERSONAL campaign")
                    Daily.validate(goal,gp,check,C,B)
                elseif B.types[goal.type] then
                    B.validate(goal,gp,check)
                elseif goal.type == "KILL_ZOMBIE" or goal.type == "KILL_BOSS_ZOMBIE"
                    or goal.type == "KILL_SPECIAL_ZOMBIE" then
                    check(goal.area == nil or areaOK(goal.area), gp .. ".area", "invalid area")
                    check(goal.excludeBoss==nil or type(goal.excludeBoss)=="boolean",gp..".excludeBoss","boolean required")
                    check(goal.excludeSpecial==nil or type(goal.excludeSpecial)=="boolean",gp..".excludeSpecial","boolean required")
                    if goal.type=="KILL_SPECIAL_ZOMBIE" then validateSpecialFilter(goal,gp,check) end
                else
                    check(goal.area == nil or areaOK(goal.area), gp .. ".area", "invalid delivery area")
                    check(goal.submitMode == "CAP_PERSONAL" or goal.submitMode == "ALL",
                        gp .. ".submitMode", "CAP_PERSONAL or ALL required")
                    check(type(goal.items) == "table" and #goal.items >= 1 and #goal.items <= 32,
                        gp .. ".items", "1..32 item IDs required")
                    local unique = {}
                    for k, id in ipairs(goal.items) do
                        check(itemId(id) and not unique[id], gp .. ".items[" .. k .. "]", "invalid or duplicate item ID")
                        unique[id] = true
                    end
                end
            end
            if stage.advance then
                local a = stage.advance
                check(type(a) == "table", sp .. ".advance", "object required")
                if a.type == "AFTER_MINUTES" then
                    check(C.integer(a.minutes, 0, 10080), sp .. ".advance.minutes", "0..10080 required")
                elseif a.type == "NEXT_LOCAL_TIME" then
                    check(C.integer(a.hour, 0, 23) and C.integer(a.minute, 0, 59)
                        and C.integer(a.utcOffsetMinutes, -720, 840), sp .. ".advance", "invalid local time")
                else check(false, sp .. ".advance.type", "unsupported advance") end
            end
            if stage.rewards then
                rewardStages = rewardStages + 1
                check(validLabel(stage.rewardLabel), sp .. ".rewardLabel", getText("IGUI_WinterHome0844_735f4190a5ed"))
                validateRewards(stage.rewards, sp .. ".rewards")
            end
        end
        check(e.mode == "GLOBAL" or not e.requireStageRewardClaim or rewardStages > 0, p .. ".requireStageRewardClaim",
            "at least one stage reward is required when enabled")
        check(validLabel(e.finalRewardLabel), p .. ".finalRewardLabel", getText("IGUI_WinterHome0844_01a18bd5df06"))
        check(e.rewardsPending==nil or type(e.rewardsPending)=="boolean",p..".rewardsPending","boolean required")
        if e.rewardsPending then
            check(type(e.finalRewards)=="table" and #e.finalRewards==0,p..".finalRewards","pending rewards must be empty")
        else validateRewards(e.finalRewards, p .. ".finalRewards") end
        result[e.id] = e
    end
    return result
end

function M.configure(newDefinitions, savedData, grantFunction)
    definitions, data, grant = newDefinitions, savedData, grantFunction
    behaviorTypes={}
    hasKillGoals=false
    for _,e in pairs(definitions) do
        if e.enabled then for _,stage in ipairs(e.stages) do
            for _,goal in ipairs(stage.goals) do
                if B.types[goal.type] then B.indexInterest(behaviorTypes,goal) end
                if goal.type=="DAILY_GOALS" then
                    for _,requirement in ipairs(goal.requirements) do
                        if requirement.type=="PRIZE_WHEEL_SPIN" then B.indexInterest(behaviorTypes,requirement)
                        else hasKillGoals=true end
                    end
                end
                if goal.type == "KILL_ZOMBIE" or goal.type == "KILL_BOSS_ZOMBIE"
                    or goal.type == "KILL_SPECIAL_ZOMBIE" then
                    hasKillGoals=true
                end
            end
        end end
    end
    if type(data.campaigns) ~= "table" then data.campaigns = {} end
end
local function record(e)
    local r = data.campaigns[e.id]
    if type(r) ~= "table" then
        r = {goals={}, globalDone={}, personalDone={}, claims={}, settlements={}}
        data.campaigns[e.id] = r
    end
    for _, field in ipairs({"goals", "globalDone", "personalDone", "claims", "settlements"}) do
        if type(r[field]) ~= "table" then r[field] = {} end
    end
    return r
end
local function value(r, stage, goal, account)
    local row = r.goals[stage.id] and r.goals[stage.id][goal.id]
    return row and (account and (row.players[account] or 0) or row.global) or 0
end
local function add(e, r, stage, goal, account, amount)
    r.goals[stage.id] = r.goals[stage.id] or {}
    local row = r.goals[stage.id][goal.id]
    if not row then row = {global=0,players={}}; r.goals[stage.id][goal.id] = row end
    if type(row.players)~="table" then row.players={} end
    row.global=math.max(0,tonumber(row.global) or 0)
    row.players[account] = math.min(10000000, (row.players[account] or 0) + amount)
    row.global = math.min(10000000, (row.global or 0) + amount)
end
local function addDaily(r,stage,goal,account,kind,boss,now,amount)
    r.goals[stage.id]=r.goals[stage.id] or {}
    local row=r.goals[stage.id][goal.id]
    if not row then row={global=0,players={}};r.goals[stage.id][goal.id]=row end
    return Daily.add(row,goal,account,kind,boss,now,amount)
end
local function addDeath(r, stage, goal, account)
    r.goals[stage.id] = r.goals[stage.id] or {}
    local row = r.goals[stage.id][goal.id]
    if not row then row = {global=0,players={}}; r.goals[stage.id][goal.id] = row end
    if type(row.players)~="table" then row.players={} end
    row.global=math.max(0,tonumber(row.global) or 0)
    row.global = math.min(10000000, (row.global or 0) + 1)
    if account then
        row.players[account] = math.min(10000000, (row.players[account] or 0) + 1)
    end
end
local function finished(e, r, stage, account)
    for _, goal in ipairs(stage.goals) do
        if value(r, stage, goal, account) < goal.personalTarget then return false end
    end
    return true
end
local function globalFinished(r, stage)
    for _, goal in ipairs(stage.goals) do
        if value(r, stage, goal) < goal.globalTarget then return false end
    end
    return true
end
local function updateGlobal(e, r, now)
    if e.mode ~= "GLOBAL" then return end
    for i, stage in ipairs(e.stages) do
        if not r.globalDone[stage.id] then
            local previous = i > 1 and r.globalDone[e.stages[i-1].id]
            if (i == 1 or (previous and now >= previous.unlockAt))
                and globalFinished(r, stage) then
                r.globalDone[stage.id] = {at=now, unlockAt=nextUnlock(stage.advance, now),
                    utcOffsetMinutes=stage.advance and stage.advance.utcOffsetMinutes or e.utcOffsetMinutes or 0}
            end
            return
        end
    end
end
local function updatePersonal(e, r, account, now, contributedStage)
    r.personalDone[account] = r.personalDone[account] or {}
    local done = r.personalDone[account]
    if e.mode == "GLOBAL" then
        -- GLOBAL eligibility records completed personal goals, independently
        -- of stage reward claims and the stage's reward window. Backfill old
        -- saves from their counters or successful personal reward claims.
        for _, stage in ipairs(contributedStage and {contributedStage} or e.stages) do
            if not done[stage.id] and (finished(e,r,stage,account)
                or (r.claims[account] and r.claims[account][stage.id] == true)) then
                done[stage.id] = {at=now}
            end
        end
        return
    end
    for i, stage in ipairs(e.stages) do
        if not done[stage.id] then
            local previous = i > 1 and done[e.stages[i-1].id]
            if (i == 1 or (previous and now >= previous.unlockAt))
                and finished(e,r,stage,account) then
                done[stage.id] = {at=now,unlockAt=nextUnlock(stage.advance,now)}
            end
            return
        end
    end
end
local function current(e, r, account, now)
    local done = e.mode == "GLOBAL" and r.globalDone or (r.personalDone[account] or {})
    for i, stage in ipairs(e.stages) do
        if not done[stage.id] then
            local previous = i > 1 and done[e.stages[i-1].id]
            return stage, i, (previous and previous.unlockAt or e.startAt)
        end
    end
    return nil, #e.stages + 1, nil
end
local function accountOf(player) return Transport.rewardAccountId(player) end

local function displayOffset(e)
    if e.utcOffsetMinutes ~= nil then return e.utcOffsetMinutes end
    for _, stage in ipairs(e.stages) do
        if stage.advance and stage.advance.type == "NEXT_LOCAL_TIME" then return stage.advance.utcOffsetMinutes end
    end
    return 0
end

-- A global milestone schedules advancement; it does not close the contribution
-- window. Only the next stage's stored opening time closes the previous stage.
local function stageWindow(e, r, stage, index, now)
    local previous = index > 1 and r.globalDone[e.stages[index-1].id]
    if index > 1 and not previous then return false, nil end
    local opens = previous and previous.unlockAt or e.startAt
    local done = r.globalDone[stage.id]
    local closes = index == #e.stages and e.endAt
        or (done and math.min(done.unlockAt, e.endAt)) or e.endAt
    return now >= opens and now < closes, closes
end
local function contributionStage(e, r, account, now)
    if e.mode ~= "GLOBAL" then return current(e,r,account,now) end
    for i, stage in ipairs(e.stages) do
        if stageWindow(e,r,stage,i,now) then return stage,i,e.startAt end
    end
    return nil
end
local function hasStageClaim(r, account)
    for key, claimed in pairs(r.claims[account] or {}) do
        if key ~= "final" and claimed == true then return true end
    end
    return false
end
local function hasStageCompletion(e, r, account)
    local done = r.personalDone[account] or {}
    for _, stage in ipairs(e.stages) do
        if done[stage.id] then return true end
    end
    return false
end
local function finalQualified(e, r, account)
    if e.mode == "GLOBAL" then return hasStageCompletion(e,r,account) end
    return not e.requireStageRewardClaim or hasStageClaim(r,account)
end
local function personalFinished(e, r, stage, account)
    return (e.mode == "GLOBAL" and r.personalDone[account]
        and r.personalDone[account][stage.id] ~= nil) or finished(e,r,stage,account)
end
local function stageStatus(e, r, stage, account, now, active, index)
    local stageNow, currentIndex, unlockAt = current(e,r,account,now)
    if not active then return "closed" end
    if index > currentIndex then return "locked" end
    if index == currentIndex and now < unlockAt then return "waiting" end
    if index == currentIndex then return "active" end
    return "finished"
end
function M.snapshot(player, now)
    local account = accountOf(player)
    local list = {}
    if not account or not data then return list end
    for _, e in pairs(definitions) do
        local r = record(e)
        local active = e.enabled and now >= e.startAt and now < e.endAt
        if active then
            updateGlobal(e,r,now)
            updatePersonal(e,r,account,now)
        end
        local stageNow, index, unlockAt = current(e,r,account,now)
        local stages = {}
        local availableClaim = false
        local expiredPersonal = false
        local canEarnStageReward = false
        for i, stage in ipairs(e.stages) do
            local status = stageStatus(e,r,stage,account,now,active,i)
            local window, deadline = stageWindow(e,r,stage,i,now)
            local rewardOpen = active and (e.mode == "GLOBAL" and window
                or e.mode == "PERSONAL" and status ~= "locked" and status ~= "waiting")
            local goals = {}
            for _, goal in ipairs(stage.goals) do
                goals[#goals+1] = {id=goal.id, type=goal.type, label=goal.label,
                    personal=value(r,stage,goal,account), personalTarget=goal.personalTarget,
                    global=e.mode == "GLOBAL" and value(r,stage,goal) or nil,
                    globalTarget=e.mode == "GLOBAL" and goal.globalTarget or nil,
                    canSubmit=active and (e.mode=="GLOBAL" and window
                        or e.mode=="PERSONAL" and status=="active") and goal.type=="TURN_IN"
                        and (goal.submitMode=="ALL" or value(r,stage,goal,account)<goal.personalTarget)}
                if goal.type=="DAILY_GOALS" then
                    local row=r.goals[stage.id] and r.goals[stage.id][goal.id]
                    local counts=Daily.today(row,goal,account,now)
                    for _,requirement in ipairs(goal.requirements) do
                        goals[#goals+1]={id=goal.id.."_"..requirement.id,type=requirement.type,
                            label=requirement.label,labelPrefixKey="IGUI_WinterHome0844_08df8f65a90f",personal=counts[requirement.id] or 0,
                            personalTarget=requirement.amount,canSubmit=false}
                    end
                end
            end
            local claimed = r.claims[account] and r.claims[account][stage.id] == true
            local personalDone = personalFinished(e,r,stage,account)
            local canClaim = rewardOpen and stage.rewards ~= nil and personalDone and not claimed
            if canClaim then availableClaim = true end
            if rewardOpen and stage.rewards and not claimed then canEarnStageReward = true end
            if not rewardOpen and stage.rewards and personalDone and not claimed then expiredPersonal = true end
            local previous = i > 1 and r.globalDone[e.stages[i-1].id]
            local previousRule = i > 1 and e.stages[i-1].advance
            stages[#stages+1] = {id=stage.id,label=stage.label,index=i,status=status,goals=goals,
                canClaim=canClaim, rewardOpen=rewardOpen, contributionOpen=active and e.mode=="GLOBAL" and window,
                personalComplete=personalDone,
                claimed=claimed, rewardLabel=stage.rewardLabel,rewardPreview=R.preview(stage.rewards),
                claimDeadline=e.mode=="GLOBAL" and rewardOpen and deadline or nil,
                unlockAt=(status=="waiting" or (not active and now<e.startAt and i==index))
                    and unlockAt or nil,
                utcOffsetMinutes=status=="waiting" and ((previous and previous.utcOffsetMinutes)
                    or (previousRule and previousRule.utcOffsetMinutes) or displayOffset(e)) or displayOffset(e)}
        end
        local finalClaimed = r.claims[account] and r.claims[account].final == true
        local qualified = finalQualified(e,r,account)
        local finalBlocked = active and not stageNow and not finalClaimed and (not qualified or e.rewardsPending==true)
        list[#list+1] = {id=e.id,title=e.title,mode=e.mode,stages=stages,
            code=not e.enabled and "disabled" or now<e.startAt and "not_started"
                or now>=e.endAt and "ended" or "active",
            currentStage=stageNow and stageNow.id or nil,
            finalReady=active and not stageNow and not finalClaimed and qualified and not e.rewardsPending,
            rewardsPending=e.rewardsPending==true,
            allComplete=not stageNow, finalBlocked=finalBlocked,
            finalBlockReason=finalBlocked and (e.rewardsPending and "reward_pending" or e.mode == "GLOBAL" and "personal_task"
                or availableClaim and "claim_stage"
                or expiredPersonal and "expired_stage" or "personal_task") or nil,
            canEarnStageReward=canEarnStageReward,
            finalClaimed=finalClaimed,finalRewardLabel=e.finalRewardLabel,rewardPreview=R.preview(e.finalRewards),
            endAt=e.endAt,utcOffsetMinutes=displayOffset(e),
            open=active}
    end
    table.sort(list,function(a,b) return a.id<b.id end)
    return list
end

local function kindOf(object, className)
    if not object or type(instanceof) ~= "function" then return false end
    local ok, result = pcall(instanceof, object, className)
    return ok and result == true
end
local function positionOf(object)
    if not object then return nil end
    local ok, x, y, z = pcall(function()
        return object:getX(), object:getY(), object:getZ()
    end)
    if ok and type(x)=="number" and type(y)=="number" and type(z)=="number" then
        return x,y,z
    end
end
local function onlinePlayerForAccount(account)
    if not account then return nil end
    local players = Transport.players()
    if not players then return nil end
    for i=0,players:size()-1 do
        local player=players:get(i)
        if accountOf(player)==account then return player end
    end
    return nil
end
local function zombieModData(zombie)
    if not zombie or not zombie.getModData then return nil end
    local ok,value=pcall(function() return zombie:getModData() end)
    if ok and value then return value end
end
local function ensureLifeToken(modData)
    local token=modData and modData[LIFE_KEY]
    if type(token)=="string" and token~="" and #token<=160 then return token end
    if not modData then return nil end
    lifeSerial=lifeSerial+1
    token=tostring(getTimestamp())..":"..tostring(lifeSerial)
    modData[LIFE_KEY]=token
    return token
end
local function rememberCountedLife(key)
    if countedLifeCount<COUNTED_LIFE_LIMIT then
        countedLifeCount=countedLifeCount+1
        countedLifeOrder[countedLifeCount]=key
        return
    end
    local old=countedLifeOrder[countedLifeCursor]
    if old then countedLifeKeys[old]=nil end
    countedLifeOrder[countedLifeCursor]=key
    countedLifeCursor=countedLifeCursor%COUNTED_LIFE_LIMIT+1
end
local function zombieAlreadyCounted(zombie)
    local modData=zombieModData(zombie)
    if not modData then return true end
    local key=ensureLifeToken(modData)
    if modData[COUNTED_KEY] or countedLifeKeys[key] then return true end
    modData[COUNTED_KEY]=true
    countedLifeKeys[key]=true
    rememberCountedLife(key)
    return false
end
local function specialTypeOf(zombie,modData)
    local value=modData and modData[SPECIAL_KEY]
    if validSpecialType(value) then return value end
    value=Special.specialType(zombie)
    if validSpecialType(value) and modData then modData[SPECIAL_KEY]=value end
    return validSpecialType(value) and value or nil
end

-- A pooled native object starts a fresh life here. Attribution and dedup state
-- must never survive into its next incarnation.
function M.onZombieCreate(zombie)
    local modData=zombieModData(zombie)
    if not modData then return end
    modData[KILLER_KEY]=nil
    modData[COUNTED_KEY]=nil
    modData[SPECIAL_KEY]=nil
    modData[LIFE_KEY]=nil
    ensureLifeToken(modData)
end

-- Match YeseMarket's multiplayer kill ownership: remember the last player
-- delivered by the native OnHitZombie event on the zombie itself.
function M.onHitZombie(zombie, attacker)
    -- A config-indexed O(1) fast path avoids SteamID lookup and zombie
    -- ModData changes when no enabled campaign has a kill goal.
    -- Config hot reload rebuilds the interest flag in M.configure().
    if not data or not hasKillGoals or not zombie or not kindOf(attacker,"IsoPlayer") then return end
    local account=accountOf(attacker)
    local modData=zombieModData(zombie)
    if account and modData then
        ensureLifeToken(modData)
        modData[KILLER_KEY]=account
        specialTypeOf(zombie,modData)
    end
end

-- Custom specials may apply or finish damage inside OnWeaponHitCharacter and
-- may not emit OnHitZombie. Latch every valid player/zombie pair here; death is
-- still the sole counting point, so observing both native events is harmless.
function M.onWeaponHit(attacker, target)
    if not data or not hasKillGoals or not kindOf(target,"IsoZombie")
        or not kindOf(attacker,"IsoPlayer") then return end
    M.onHitZombie(target, attacker)
end
M.onBossWeaponHit=M.onWeaponHit -- compatibility for older integration code

-- Match YeseMarket's multiplayer death path: only a death carrying a valid
-- OnHitZombie player marker is attributed and counted.
function M.hasBehaviorInterest(kind,identifier) return B.interested(behaviorTypes,kind,identifier) end
function M.recordBehavior(player,kind,identifier,amount,now)
    if not data or not behaviorTypes[kind] then return false end
    local account=accountOf(player)
    if not account then return false end
    local changed=false
    for _,e in pairs(definitions) do
        if e.enabled and now>=e.startAt and now<e.endAt then
            local r=record(e)
            updateGlobal(e,r,now)
            local stage,_,at=contributionStage(e,r,account,now)
            if stage and now>=at then
                local contributed=false
                for _,goal in ipairs(stage.goals) do
                    if goal.type=="DAILY_GOALS" then
                        if addDaily(r,stage,goal,account,kind,nil,now,amount) then changed,contributed=true,true end
                    elseif B.matches(goal,kind,identifier,player) then
                        add(e,r,stage,goal,account,amount)
                        changed,contributed=true,true
                    end
                end
                -- Advance once after every independent goal has received this behavior.
                if contributed then
                    updatePersonal(e,r,account,now,stage)
                    updateGlobal(e,r,now)
                end
            end
        end
    end
    return changed
end

local function requestedSpecial(goal,specialType)
    if goal.type=="KILL_BOSS_ZOMBIE" then return specialType=="BossZombie" end
    if goal.type~="KILL_SPECIAL_ZOMBIE" or not specialType then return false end
    if goal.specialType~=nil then return specialType==goal.specialType end
    for _,value in ipairs(goal.specialTypes or {}) do if value==specialType then return true end end
    return false
end
local function killGoalMatches(goal,specialType)
    if goal.type=="KILL_ZOMBIE" then
        return not (goal.excludeSpecial and specialType~=nil)
            and not (goal.excludeBoss and specialType=="BossZombie")
    end
    return requestedSpecial(goal,specialType)
end
local function recordAttributedDeath(account,zombie)
    if not data or not hasKillGoals or not account or not zombie then return end
    local x,y,z=positionOf(zombie)
    if not x then return end
    local modData=zombieModData(zombie)
    if not modData or zombieAlreadyCounted(zombie) then return end
    local specialType=specialTypeOf(zombie,modData)
    local now=getTimestamp()
    for _,e in pairs(definitions) do
        if e.enabled and now>=e.startAt and now<e.endAt then
            local r=record(e)
            updateGlobal(e,r,now)
            local stage,_,at=contributionStage(e,r,account,now)
            if stage and now>=at then
                for _,goal in ipairs(stage.goals) do
                    if goal.type=="DAILY_GOALS" then
                        addDaily(r,stage,goal,account,"KILL",specialType,now,1)
                        updatePersonal(e,r,account,now,stage)
                    elseif killGoalMatches(goal,specialType)
                        and inside(goal.area,x,y,z) then
                        addDeath(r,stage,goal,account)
                        updatePersonal(e,r,account,now,stage)
                    end
                end
                updateGlobal(e,r,now)
            end
        end
    end
end

function M.onConfirmedKill(player,zombie)
    if not data or not hasKillGoals or not zombie then return end
    local account=accountOf(player)
    if not account or not onlinePlayerForAccount(account) then return end
    -- Keep our own life-token dedup even when the market also deduplicates. It
    -- makes a runtime feed-mode transition incapable of double counting.
    recordAttributedDeath(account,zombie)
end

function M.onZombieDead(zombie)
    if not data or not hasKillGoals or not zombie then return end
    local modData=zombieModData(zombie)
    local account=modData and modData[KILLER_KEY] or nil
    if not account or not onlinePlayerForAccount(account) then
        if modData then modData[KILLER_KEY]=nil end
        return
    end
    modData[KILLER_KEY]=nil
    recordAttributedDeath(account,zombie)
end

local function collect(player,accepted)
    return Inventory.collectPlayer(player,function(item) return accepted[item:getFullType()]==true end)
end
local function containsItem(container, item)
    local items=container:getItems()
    if not items then return false end
    for i=0,items:size()-1 do if items:get(i)==item then return true end end
    return false
end
local function respond(send,player,id,stageId,code,amount)
    send(player,"campaignResult",{id=id,stageId=stageId,code=code,amount=amount})
end
function M.submit(player,id,stageId,goalId,send)
    local e=definitions[id];local account=accountOf(player);local now=getTimestamp()
    if not e or not account then respond(send,player,id,stageId,"unknown");return end
    if not e.enabled or now<e.startAt or now>=e.endAt then
        respond(send,player,id,stageId,"closed");return
    end
    local r=record(e)
    updateGlobal(e,r,now)
    local stage,_,at=contributionStage(e,r,account,now)
    if not stage or now<at or stage.id~=stageId then
        respond(send,player,id,stageId,"locked");return
    end
    local goal
    for _,g in ipairs(stage.goals) do if g.id==goalId then goal=g;break end end
    if not goal or goal.type~="TURN_IN" then respond(send,player,id,stageId,"unknown");return end
    if not inside(goal.area,player:getX(),player:getY(),player:getZ()) then
        respond(send,player,id,stageId,"area");return
    end
    local accepted={};for _,item in ipairs(goal.items) do accepted[item]=true end
    local candidates=collect(player,accepted)
    local cap=#candidates
    if goal.submitMode=="CAP_PERSONAL" then
        cap=math.min(cap,math.max(0,goal.personalTarget-value(r,stage,goal,account)))
    end
    if cap<1 then respond(send,player,id,stageId,"nothing");return end
    local removed={}
    local ok,err=pcall(function()
        for i=1,cap do
            local entry=candidates[i]
            if not containsItem(entry.container,entry.item) or entry.item:isEquipped() then
                error("item disappeared or became equipped")
            end
            entry.container:Remove(entry.item)
            if containsItem(entry.container,entry.item) then error("item was not removed") end
            removed[#removed+1]=entry
            sendRemoveItemFromContainer(entry.container,entry.item)
        end
    end)
    if not ok then
        print("[MewrenActivityEvents] Campaign submission failed: "..tostring(err))
        for _,entry in ipairs(removed) do pcall(function()
            entry.container:AddItem(entry.item)
            sendAddItemToContainer(entry.container,entry.item)
        end) end
        respond(send,player,id,stageId,"server_error");return
    end
    add(e,r,stage,goal,account,cap)
    updateGlobal(e,r,now);updatePersonal(e,r,account,now,stage)
    respond(send,player,id,stageId,"submitted",cap)
end

local Banner=require "MewrenUI/BannerServer"
local function award(player,e,r,account,key,rewards,send,stageId)
    if r.claims[account] and r.claims[account][key] then
        respond(send,player,e.id,stageId,"claimed");return
    end
    local claimKey=account..":"..key
    local bundle=r.settlements[claimKey]
    if (bundle and bundle.kind=="reward_bundle") or (not bundle and R.isBundle(rewards)) then
        if not bundle then
            local code
            bundle,code=R.create(rewards)
            if not bundle then respond(send,player,e.id,stageId,code);return end
            r.settlements[claimKey]=bundle
        end
        local success,code=R.grant(player,{id=e.id..":"..key},bundle,grant)
        if not success then respond(send,player,e.id,stageId,code or "server_error");return end
        r.claims[account]=r.claims[account] or {}
        r.claims[account][key]=true
        Banner.reward(player,bundle.rewards,"campaign:"..e.id..":"..tostring(e.startAt)..":"..claimKey)
        r.settlements[claimKey]=nil
        respond(send,player,e.id,stageId,"success")
        return
    end
    if r.settlements[claimKey] then
        respond(send,player,e.id,stageId,"bank_unavailable");return
    end
    if rewards[1].currency then
        local market=YeseMarketServer
        if not market or type(market.CoinRoom)~="function" or type(market.PlayerData)~="function" then
            respond(send,player,e.id,stageId,"bank_unavailable");return
        end
        local ok,room=pcall(market.CoinRoom,player)
        if not ok or type(room)~="number" then respond(send,player,e.id,stageId,"bank_unavailable");return end
        if room<rewards[1].amount then respond(send,player,e.id,stageId,"balance_full");return end
        r.settlements[claimKey]={at=getTimestamp(),amount=rewards[1].amount}
    end
    local success,code=grant(player,{id=e.id..":"..key},rewards)
    if not success then
        if rewards[1].currency then
            print("[MewrenActivityEvents] UNCERTAIN CAMPAIGN BALANCE: "..e.id..":"..claimKey)
        end
        respond(send,player,e.id,stageId,code or "server_error");return
    end
    r.claims[account]=r.claims[account] or {}
    r.claims[account][key]=true
    Banner.reward(player,rewards,"campaign:"..e.id..":"..tostring(e.startAt)..":"..claimKey)
    r.settlements[claimKey]=nil
    respond(send,player,e.id,stageId,"success")
end
function M.claim(player,id,stageId,send)
    local e=definitions[id];local account=accountOf(player);local now=getTimestamp()
    if not e or not account then respond(send,player,id,stageId,"unknown");return end
    if not e.enabled or now<e.startAt or now>=e.endAt then
        respond(send,player,id,stageId,"closed");return
    end
    local r=record(e)
    updateGlobal(e,r,now)
    updatePersonal(e,r,account,now)
    if stageId=="final" then
        if e.rewardsPending then respond(send,player,id,stageId,"reward_pending");return end
        if r.claims[account] and r.claims[account].final then
            respond(send,player,id,stageId,"claimed");return
        end
        local stage=current(e,r,account,now)
        if stage then respond(send,player,id,stageId,"incomplete");return end
        if not finalQualified(e,r,account) then
            respond(send,player,id,stageId,e.mode == "GLOBAL"
                and "personal_stage_required" or "stage_reward_required");return
        end
        award(player,e,r,account,"final",e.finalRewards,send,stageId)
        return
    end
    for i,stage in ipairs(e.stages) do
        if stage.id==stageId and stage.rewards then
            if e.mode=="GLOBAL" and not stageWindow(e,r,stage,i,now) then
                respond(send,player,id,stageId,"stage_closed");return
            end
            local status=stageStatus(e,r,stage,account,now,true,i)
            if status=="locked" or status=="waiting" or not personalFinished(e,r,stage,account) then
                respond(send,player,id,stageId,"incomplete");return
            end
            award(player,e,r,account,stageId,stage.rewards,send,stageId)
            return
        end
    end
    respond(send,player,id,stageId,"unknown")
end
function M.tick(now)
    if not data then return end
    for _,e in pairs(definitions) do
        if e.enabled and now>=e.startAt and now<e.endAt then
            local r=record(e)
            -- Re-evaluate the stage at its stored unlock time after restart.
            updateGlobal(e,r,now)
        end
    end
end
return M
