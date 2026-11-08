-- Shared task reward eligibility. Both server summaries and task controls use
-- this module; reading a task never changes reward eligibility.
local R={}
-- Completion and reward collection are separate states in the directory.
function R.mainIcon(task)
    if not task then return "Journal_Idle" end
    return task.completedAt~=nil and task.rewardStatus=="done" and "Journal_Done" or "Journal_Idle"
end
function R.dailyIcon(task,snapshot)
    return task.claimed and "Journal_Done" or "Journal_Idle"
end
function R.dailyInactive(task,snapshot)
    local claims,limit=tonumber(snapshot and snapshot.claims),tonumber(snapshot and snapshot.maxClaims)
    return not task.claimed and (task.state=="ENDED" or (claims and limit and claims>=limit)) or false
end
function R.daily(task,snapshot)
    if not task or not snapshot or snapshot.pending then return false end
    local claims,limit=tonumber(snapshot.claims),tonumber(snapshot.maxClaims)
    if not claims or not limit or claims>=limit or task.claimed or task.state~="COMPLETED" then return false end
    local goal=task.objective
    return goal~=nil and type(task.progress)=="number" and type(goal.target)=="number"
        and task.progress>=goal.target
end
function R.main(task,snapshot)
    return task~=nil and snapshot~=nil and snapshot.enabled==true and not snapshot.pending
        and task.completedAt~=nil and task.rewardStatus=="unclaimed"
        and type(task.rewards)=="table" and #task.rewards>0
end
function R.count(section,snapshot)
    local eligible=section=="daily" and R.daily or section=="main" and R.main
    local count=0
    if eligible and snapshot then
        for _,task in ipairs(snapshot.tasks or {}) do
            if eligible(task,snapshot) then count=count+1 end
        end
    end
    return count
end
function R.annotate(section,snapshot)
    local eligible=section=="daily" and R.daily or R.main
    for _,task in ipairs(snapshot.tasks or {}) do task.claimable=eligible(task,snapshot) end
    snapshot.claimableCount=R.count(section,snapshot)
    return snapshot
end
return R
