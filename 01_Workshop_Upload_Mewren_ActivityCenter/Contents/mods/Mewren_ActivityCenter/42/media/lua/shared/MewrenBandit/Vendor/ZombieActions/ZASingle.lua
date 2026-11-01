-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Single = {}
MCZombieActions.Single.onStart = function(zombie, task)
    return true
end

MCZombieActions.Single.onWorking = function(zombie, task)
    if zombie:getBumpType() ~= task.anim then return true end
    return false
end

MCZombieActions.Single.onComplete = function(zombie, task)
    return true
end