local C=require "MewrenActivity/Mainline/MML_Core"
local F=require "MewrenActivity/Mainline/MML_Config"
local U={}
local function unstartedTrialReward(task,target)
    if target.id~="wh4_casino_05" or target.contentVersion<4 or task.reward.status~="unclaimed" then return false end
    local old,new=task.definition.rewards,target.rewards
    if not old or not new or #old~=1 or #new~=1 or old[1].id~="bonus" or new[1].id~="bonus"
        or old[1].provider~="casino_bonus" or new[1].provider~="casino_bonus"
        or old[1].amount~=100 or new[1].amount~=50 then return false end
    -- A committed, uncertain or partially paid slot keeps its original amount.
    for _,entry in pairs(task.reward.entries or {}) do
        if entry.status~="unclaimed" or entry.receipt~=nil then return false end
    end
    return true
end
local function intro(row,cfg)
    local task=row.tasks.wh4_casino_01
    local target=cfg.tasks.wh4_casino_01
    if not task or task.completedAt or row.pending or not target
        or task.definition.objective.type~="CASINO_AT_TABLE"
        or target.contentVersion<2 or target.objective.type~="NPC_DIALOGUE_CONFIRMED"
        or target.objective.source~="npc" or not target.objective.filters
        or target.objective.filters.dialogueId~="wh4_g01_introduction" then return false end
    -- Verify the backup before changing the saved active goal.
    local path=F.base.."state/casino_intro_v2_backup_"..row.account.."_"..row.seq..".json"
    local JSON=require "MewrenActivity/MAC_JSON"
    local original=JSON.encode(row)
    local saved=F.read(path,16777216)
    if saved then assert(saved==original,"casino intro backup differs")
    else F.write(path,original,16777216) end
    local d=task.definition
    d.objective=C.copy(target.objective);d.contentVersion=target.contentVersion
    d.title=target.title;d.body=target.body;d.storyBody=target.storyBody
    task.progress={};task.casinoIntroV2=true
    return true
end
function U.apply(row,cfg)
    if row.pending or row.broken then return false end
    local changed=intro(row,cfg)
    local edits={};local version=3
    for id,task in pairs(row.tasks) do
        local target=cfg.tasks[id]
        if id:match("^wh4_casino_0[1-9]$") and target and target.contentVersion>=3 then
            local goal=not task.completedAt and (task.definition.contentVersion or 1)<target.contentVersion
            local reward=unstartedTrialReward(task,target)
            if goal or reward then
                edits[#edits+1]={task=task,target=target,goal=goal,reward=reward}
                version=math.max(version,target.contentVersion)
            end
        end
    end
    if #edits==0 then return changed end
    local JSON=require "MewrenActivity/MAC_JSON"
    local original=JSON.encode(row)
    local path=F.base.."state/casino_story_v"..version.."_backup_"..row.account.."_"..row.seq..".json"
    local previous=F.read(path,16777216)
    if previous then assert(previous==original,"casino story backup differs") else F.write(path,original,16777216) end
    for _,edit in ipairs(edits) do
        local task,target=edit.task,edit.target
        if edit.goal then
            local progress={}
            C.leaves(target.objective,function(goal)
                -- Older round counters did not enforce this configuration's stake.
                progress[goal.key]=target.id=="wh4_casino_05" and 0 or math.min(goal.amount,task.progress[goal.key] or 0)
            end)
            task.definition.objective=C.copy(target.objective)
            task.definition.title=target.title;task.definition.contentVersion=target.contentVersion
            task.definition.body=target.body;task.definition.storyBody=target.storyBody
            task.progress=progress;task.casinoStoryV3=true
        end
        if edit.reward then task.definition.rewards=C.copy(target.rewards) end
    end
    -- Paid/uncertain reward definitions, all receipts and bindings are immutable.
    return true
end
return U
