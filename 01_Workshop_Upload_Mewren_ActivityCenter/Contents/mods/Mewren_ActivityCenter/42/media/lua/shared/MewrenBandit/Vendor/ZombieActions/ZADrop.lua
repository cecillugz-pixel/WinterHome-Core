-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Drop = {}
MCZombieActions.Drop.onStart = function(zombie, task)
    return true
end

MCZombieActions.Drop.onWorking = function(zombie, task)
    if zombie:getBumpType() ~= task.anim then return true end
    return false
end

MCZombieActions.Drop.onComplete = function(zombie, task)
    if MCBanditUtils.IsController(zombie) then
        local item = MCBanditCompatibility.InstanceItem(task.itemType)
        local brain = MCBanditBrain.Get(zombie)
        if item then
            item = MCBanditUtils.ModifyWeapon(item, brain)
            local square = zombie:getSquare()
            if square then 
                square:AddWorldInventoryItem(item, ZombRandFloat(0.2, 0.8), ZombRandFloat(0.2, 0.8), 0)
            end
        end
    end
    return true
end

