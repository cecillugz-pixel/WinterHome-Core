-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Aim = {}
MCZombieActions.Aim.onStart = function(zombie, task)
    task.tick = 1
    zombie:setBumpType(task.anim)
    return true
end

MCZombieActions.Aim.onWorking = function(zombie, task)
    task.tick = task.tick + 1
    zombie:faceLocationF(task.x, task.y)
    if zombie:getBumpType() ~= task.anim then 
        if task.tick < 10 then
            zombie:setBumpType(task.anim)
            -- print (task.tick .. " " .. task.anim)
        else
            return true
        end
    end
    return false
end

MCZombieActions.Aim.onComplete = function(zombie, task)
    MCBandit.SetAim(zombie, true)
    return true
end