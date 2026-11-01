-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.FaceLocation = {}
MCZombieActions.FaceLocation.onStart = function(zombie, task)
    zombie:faceLocationF(task.x, task.y)
    return true
end

MCZombieActions.FaceLocation.onWorking = function(zombie, task)
    zombie:faceLocationF(task.x, task.y)
    if task.time == 0 then
        return true
    end

    return false
end

MCZombieActions.FaceLocation.onComplete = function(zombie, task)
    return true
end

