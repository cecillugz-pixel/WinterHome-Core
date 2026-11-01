-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Rack = {}
MCZombieActions.Rack.onStart = function(zombie, task)
    return true
end

MCZombieActions.Rack.onWorking = function(zombie, task)
    if zombie:getBumpType() ~= task.anim then return true end
    return false
end

MCZombieActions.Rack.onComplete = function(zombie, task)

    local brain = MCBanditBrain.Get(zombie)
    local weapon = brain.weapons[task.slot]
    weapon.racked = true

    return true
end