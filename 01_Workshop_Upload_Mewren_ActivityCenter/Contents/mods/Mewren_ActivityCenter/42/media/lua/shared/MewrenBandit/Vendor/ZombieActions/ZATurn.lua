-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Turn = {}
MCZombieActions.Turn.onStart = function(zombie, task)
    return true
end

MCZombieActions.Turn.onWorking = function(zombie, task)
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

MCZombieActions.Turn.onComplete = function(zombie, task)
    -- zombie:setDirectionAngle(task.dir)
    --zombie:setForwardDirection(task.x, task.y)
    zombie:faceLocationF(task.x, task.y)
    return true
end