-- Permanent task graph; independent of daily quotas and refresh dates.
local JSON=require "MewrenActivity/MAC_JSON"
MML_Core=MML_Core or {}
local C=MML_Core
C.MODULE="MewrenMainline"
C.eventTypes={SAFEHOUSE_PURCHASE_CONFIRMED=true,VEHICLE_VOUCHER_REDEEMED=true,
    VEHICLE_CLAIM_CONFIRMED=true,VEHICLE_STORAGE_CONFIRMED=true,MARKET_PURCHASE_SETTLED=true,MARKET_SELL_SETTLED=true,
    MARKET_BUY_ORDER_PUBLISHED=true,MARKET_SELL_ORDER_PUBLISHED=true,PLAYER_LISTING_PURCHASE_SETTLED=true,BUY_ORDER_FILLED=true,
    NPC_DIALOGUE_CONFIRMED=true,NPC_INTERACTION_STARTED=true,CASINO_EXCHANGE_SETTLED=true,CASINO_TICKET_SCRATCHED=true,CASINO_WELCOME_GRANT_SETTLED=true,CASINO_ROUND_SETTLED=true}
function C.copy(v) return JSON.decode(JSON.encode(v)) end
function C.id(v) return type(v)=="string" and #v>0 and #v<=64 and v:match("^[%w_%-]+$")~=nil end
function C.integer(v,lo,hi) return type(v)=="number" and v==math.floor(v) and v>=lo and v<=hi end
function C.leaves(c,fn)
    local list=c.all or c.any or (c.atLeast and c.atLeast.conditions)
    if list then for _,part in ipairs(list) do C.leaves(part,fn) end else fn(c) end
end
function C.satisfied(c,progress)
    local list=c.all or c.any or (c.atLeast and c.atLeast.conditions)
    if list then
        local count=0;for _,part in ipairs(list) do if C.satisfied(part,progress) then count=count+1 end end
        return count>=(c.all and #list or (c.atLeast and c.atLeast.count or 1))
    end
    return (progress[c.key] or 0)>=(c.amount or 1)
end
function C.newRow(account)
    return {schemaVersion=1,account=account,seq=0,started=false,tasks={},chapters={},branches={},
        receipts={},read={},unread={invite=true},currentChapter=nil}
end
function C.invite(row,key)
    if row.unread[key] then return false end
    row.unread[key]=true;return true
end
function C.activate(row,definition,now)
    if row.tasks[definition.id] then return row.tasks[definition.id],false end
    local task={definition=C.copy(definition),acceptedAt=now,progress={},reward={status="unclaimed"}}
    if not definition.rewards or #definition.rewards==0 then task.reward.status="done" end
    row.tasks[definition.id]=task;C.invite(row,"task:"..definition.id)
    return task,true
end
-- Upgrade only the unfinished vehicle chapter; never reopen an archived chapter
-- or alter any reward slot that has already been paid or is under review.
function C.updateVehicleTask(row,cfg)
    local chapter=row.chapters.chapter_03
    local task=row.tasks.main_02_02
    local target=cfg and cfg.tasks and cfg.tasks.main_02_02
    if not chapter or chapter.completedAt or row.currentChapter~="chapter_03"
        or not task or not target or (target.contentVersion or 0)<7
        or (task.definition.contentVersion or 0)>=target.contentVersion
        or row.pending or row.broken or task.reward.status~="unclaimed" then return false end
    for _,entry in pairs(task.reward.entries or {}) do
        if entry.status~="unclaimed" or entry.receipt~=nil then return false end
    end
    local goals={}
    C.leaves(target.objective,function(goal) goals[goal.key]=goal.type end)
    if not target.objective.all or #target.objective.all~=3
        or goals.redeem_starter_vehicle~="VEHICLE_VOUCHER_REDEEMED"
        or goals.claim_starter_vehicle~="VEHICLE_CLAIM_CONFIRMED"
        or goals.store_starter_vehicle~="VEHICLE_STORAGE_CONFIRMED" then return false end
    local progress={}
    C.leaves(target.objective,function(goal)
        progress[goal.key]=math.min(goal.amount,task.progress[goal.key] or 0)
    end)
    task.definition=C.copy(target)
    task.progress=progress
    task.vehicleClaimActionV2=true
    if not C.satisfied(task.definition.objective,progress) then task.completedAt=nil end
    C.invite(row,"task:"..target.id)
    return true
end
function C.released(task)
    return task and task.completedAt~=nil and
        (not task.definition.advanceAfterReward or task.reward.status=="done")
end
function C.active(row)
    local result={}
    for id,task in pairs(row.tasks) do if not task.completedAt then result[#result+1]=id end end
    table.sort(result);return result
end
-- Bound graph walk: finishing a task without a reward never requires another click.
-- Only already accepted definitions are snapshots; future tasks use the new release.
function C.advance(row,cfg,now)
    if not row.started then return false end
    local changed=false
    local function sequence(snapshot)
        for _,id in ipairs(snapshot.tasks or {}) do
            local task=row.tasks[id]
            if not task then
                local d=cfg.tasks[id]
                if not d then return false end
                C.activate(row,d,now);changed=true;return false
            end
            if not C.released(task) then return false end
        end
        return true
    end
    for _,id in ipairs(cfg.chapterOrder) do
        local d=cfg.chapters[id]
        local chapter=row.chapters[id]
        if not chapter then
            chapter={definition=C.copy(d),enteredAt=now};row.chapters[id]=chapter;changed=true
        end
        if not chapter.completedAt then
            row.currentChapter=id
            if chapter.definition.mode=="EXPLORATION" then
                -- This chapter has no implicit graduation rule.
                for _,bid in ipairs(cfg.branchOrder) do
                    local branch=cfg.branches[bid]
                    if branch.chapterId==id and branch.enabled and not branch.hiddenUntilStarted and not row.branches[bid]
                        and not row.read["clue:"..bid..":"..branch.contentVersion] then
                        if C.invite(row,"clue:"..bid..":"..branch.contentVersion) then changed=true end
                    end
                end
                break
            end
            if not sequence(chapter.definition) then break end
            chapter.completedAt=now;changed=true
        end
    end
    for _,branch in pairs(row.branches) do
        if not branch.completedAt and sequence(branch.definition) then branch.completedAt=now;changed=true end
    end
    local last=row.chapters[cfg.chapterOrder[#cfg.chapterOrder]]
    local finished=last and last.completedAt and last.definition.mode=="SEQUENTIAL"
    if finished and not row.completedAt then row.completedAt=now;changed=true
    elseif not finished and row.completedAt then row.completedAt=nil;changed=true end
    return changed
end
return C
