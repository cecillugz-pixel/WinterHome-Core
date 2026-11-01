-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Unload = {}
MCZombieActions.Unload.onStart = function(zombie, task)
    return true
end

MCZombieActions.Unload.onWorking = function(zombie, task)
    if zombie:getBumpType() ~= task.anim then return true end
    return false
end

MCZombieActions.Unload.onComplete = function(zombie, task)

    local brain = MCBanditBrain.Get(zombie)
    local weapon = brain.weapons[task.slot]

    if weapon.type == "mag" and weapon.clipIn then
        weapon.clipIn = false
        weapon.racked = false

        local weaponItem = MCBanditCompatibility.InstanceItem(weapon.name)
        if weaponItem:isManuallyRemoveSpentRounds() then
            shooter:playSound(item:getShellFallSound())
            shooter:playSound(item:getShellFallSound())
        end
        
        if MCBanditUtils.IsController(zombie) then
            local item = MCBanditCompatibility.InstanceItem(task.drop)
            if item then
                local square = zombie:getSquare()
                if square then
                    square:AddWorldInventoryItem(item, ZombRandFloat(0.2, 0.8), ZombRandFloat(0.2, 0.8), 0)
                end
            end
        end
    end

    return true
end