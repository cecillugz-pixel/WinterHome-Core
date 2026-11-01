-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.ClimbFence = {}
MCZombieActions.ClimbFence.onStart = function(zombie, task)
    task.tick = 0
    return true
end

MCZombieActions.ClimbFence.onWorking = function(zombie, task)

    if zombie:getBumpType() ~= task.anim then return true end

    if task.tick > 50 then
        local fd = zombie:getForwardDirection()
        fd:setLength(0.005)
        zombie:setX(zombie:getX() + fd:getX())
        zombie:setY(zombie:getY() + fd:getY())
    end

    task.tick = task.tick + 1
    return false

end

MCZombieActions.ClimbFence.onComplete = function(zombie, task)
    return true
end