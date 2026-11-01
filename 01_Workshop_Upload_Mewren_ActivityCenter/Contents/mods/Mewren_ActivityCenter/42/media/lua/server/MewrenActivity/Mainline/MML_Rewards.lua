if isClient and isClient() then return end
local G=require "MewrenActivity/MAC_RewardGrant"
local D=require "MewrenActivity/Mainline/MML_Store"
local R={providers={}}
function R.register(name,provider)
    assert(require("MewrenActivity/Mainline/MML_Core").id(name) and type(provider)=="table"
        and type(provider.grant)=="function" and type(provider.lookup)=="function","idempotent grant + lookup required")
    R.providers[name]=provider
end
local function key(row,task,reward) return row.account..":"..task.definition.id..":"..reward.id end
local function providerFor(name)
    local provider=R.providers[name]
    if not provider and (name=="casino_bonus" or name=="casino_ticket") then
        -- Complete the existing bridge before a claim instead of waiting for its tick.
        local quest=MewrenCasino and MewrenCasino.Quest
        if quest and type(quest.install)=="function" then pcall(quest.install) end
        provider=R.providers[name]
    end
    return provider
end
-- Reconcile only trusted idempotent provider receipts. Passive refresh never
-- grants an unpaid reward and never resets an ordinary item/currency payment.
function R.reconcile(player,row,task)
    local state=task.reward
    if not task.completedAt or (state.status~="review" and state.status~="pending") then return false end
    local changed=false
    for _,reward in ipairs(task.definition.rewards or {}) do
        local entry=state.entries and state.entries[reward.id]
        if entry and (entry.status=="attempting" or entry.status=="review") and reward.provider then
            local provider=providerFor(reward.provider)
            if provider then
                local ok,status,receipt=pcall(provider.lookup,player,key(row,task,reward))
                if ok and status=="done" then
                    entry.status="done";entry.receipt=type(receipt)=="table" and receipt or nil;changed=true
                elseif ok and status=="unpaid" then
                    entry.status="unclaimed";changed=true
                end
            end
        end
    end
    if not changed then
        -- The final slot receipt can have been saved just before a crash,
        -- leaving only the aggregate state stuck in pending/review.
        local allDone,allSafe,hasDone=true,true,false
        for _,reward in ipairs(task.definition.rewards or {}) do
            local entry=state.entries and state.entries[reward.id]
            if not entry or entry.status~="done" then allDone=false end
            if entry and entry.status=="done" then hasDone=true
            elseif not entry or entry.status~="unclaimed" then allSafe=false end
        end
        -- Repair only known paid/unattempted slots left pending by v0.8.21.
        -- No uncertain slot is reset; passive repair never issues a payment.
        if not allDone and not (state.status=="pending" and allSafe and hasDone) then return false end
    end
    local done,uncertain=true,false
    for _,reward in ipairs(task.definition.rewards or {}) do
        local entry=state.entries and state.entries[reward.id]
        if not entry or entry.status~="done" then done=false end
        if entry and (entry.status=="attempting" or entry.status=="review") then uncertain=true end
        if entry and entry.status=="done" and reward.bind then
            for field,binding in pairs(reward.bind) do
                local value=entry.receipt and entry.receipt[field]
                if (type(value)~="string" and type(value)~="number") or
                    (row.bindings and row.bindings[binding]~=nil and row.bindings[binding]~=value) then
                    done=false;uncertain=true
                else row.bindings=row.bindings or {};row.bindings[binding]=value end
            end
        end
    end
    state.status=uncertain and "review" or (done and "done" or "unclaimed")
    D.save(row)
    return true
end
function R.claim(player,row,task)
    if not task.completedAt then return false,"goal_incomplete" end
    local state=task.reward
    if state.status=="done" then return true,"already_claimed" end
    if state.status=="pending" or state.status=="review" then
        R.reconcile(player,row,task)
        if state.status=="done" then return true,"already_claimed" end
        if state.status~="unclaimed" then return false,"review_required" end
    end
    state.entries=state.entries or {}
    -- Preflight every unpaid dependency before committing the first reward slot.
    for _,reward in ipairs(task.definition.rewards or {}) do
        local entry=state.entries[reward.id]
        if not entry or entry.status~="done" then
            if reward.provider then
                local provider=providerFor(reward.provider)
                if not provider then
                    print("[MewrenMainlineReward] task="..task.definition.id.." provider="..reward.provider.." unavailable before payment")
                    return false,"provider_unavailable"
                end
                local ok,status=pcall(provider.lookup,player,key(row,task,reward))
                if not ok or (status~="unpaid" and status~="done") then
                    print("[MewrenMainlineReward] task="..task.definition.id.." provider="..reward.provider.." preflight="..tostring(status))
                    return false,"provider_unavailable"
                end
            else
                local ok,ready,code=pcall(G.grant,player,{id=task.definition.id,grantKey=key(row,task,reward)},{reward},true)
                if not ok or not ready then return false,code or "reward_unavailable" end
            end
        end
    end
    for _,reward in ipairs(task.definition.rewards or {}) do
        local entry=state.entries[reward.id] or {status="unclaimed"};state.entries[reward.id]=entry
        local provider=reward.provider and providerFor(reward.provider)
        if reward.provider and not provider and entry.status~="done" then return false,"provider_unavailable" end
        if entry.status=="attempting" or entry.status=="review" then
            if not provider then state.status="review";D.save(row);return false,"review_required" end
            local ok,status,receipt=pcall(provider.lookup,player,key(row,task,reward))
            if ok and status=="done" then entry.status="done";entry.receipt=receipt;D.save(row)
            elseif ok and status=="unpaid" then entry.status="unclaimed";D.save(row)
            else state.status="review";D.save(row);return false,"review_required" end
        end
        if entry.status~="done" then
            entry.status="attempting";state.status="pending";D.save(row)
            local ok,paid,receipt
            if provider then ok,paid,receipt=pcall(provider.grant,player,key(row,task,reward),reward)
            else ok,paid,receipt=pcall(G.grant,player,{id=task.definition.id,grantKey=key(row,task,reward)},{reward}) end
            if not ok or not paid then
                -- A provider may have committed before its reply/notification
                -- failed. Read its durable receipt before deciding the outcome.
                local checked,status,confirmed
                if provider then checked,status,confirmed=pcall(provider.lookup,player,key(row,task,reward)) end
                if checked and status=="done" then
                    paid=true;receipt=confirmed
                elseif checked and status=="unpaid" then
                    entry.status="unclaimed";state.status="unclaimed";D.save(row)
                    return false,"reward_unavailable"
                else
                    print("[MewrenMainlineReward] task="..task.definition.id.." slot="..reward.id.." requires receipt review")
                    entry.status="review";state.status="review";D.save(row)
                    return false,"review_required"
                end
            end
            entry.status="done";entry.receipt=type(receipt)=="table" and receipt or nil;D.save(row)
        end
        if reward.bind then
        for field,binding in pairs(reward.bind) do
            local value=entry.receipt and entry.receipt[field]
            if (type(value)~="string" and type(value)~="number") or
                (row.bindings and row.bindings[binding]~=nil and row.bindings[binding]~=value) then
                state.status="review";D.save(row);return false,"review_required"
            end
            row.bindings=row.bindings or {};row.bindings[binding]=value
        end
        D.save(row)
        end
    end
    state.status="done";D.save(row)
    return true,"claimed"
end
return R
