-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Time = {}
MCZombieActions.Time.onStart = function(zombie, task)
    return true
end

MCZombieActions.Time.onWorking = function(zombie, task)
    -- zombie:addLineChatElement(task.action .. task.time, 0.5, 0.5, 0.5)
    if zombie:getBumpType() ~= task.anim then return true end
    return false
--[[
    if not zombie:getVariableString("BumpAnimFinished") then
        return false
    else
        return true
    end
    ]]
end

MCZombieActions.Time.onComplete = function(zombie, task)
    return true
end
