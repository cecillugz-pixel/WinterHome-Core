-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Load = {}
MCZombieActions.Load.onStart = function(zombie, task)
    return true
end

MCZombieActions.Load.onWorking = function(zombie, task)
    if zombie:getBumpType() ~= task.anim then return true end
    return false
end

MCZombieActions.Load.onComplete = function(zombie, task)

    local brain = MCBanditBrain.Get(zombie)
    local weapon = brain.weapons[task.slot]
    local weaponItem = MCBanditCompatibility.InstanceItem(weapon.name)

    if weapon.type == "mag" and not weapon.clipIn then
        if weapon.magCount > 0 then
            weapon.bulletsLeft = weapon.magSize
            weapon.magCount = weapon.magCount - 1
            weapon.clipIn = true
            weapon.racked = false
        end
    elseif weapon.type == "nomag" then
        if weapon.bulletsLeft < weapon.ammoSize then
            local b = 1
            if weaponItem:isInsertAllBulletsReload() then
                b = weapon.ammoSize
            end
            weapon.bulletsLeft = weapon.bulletsLeft + b
            weapon.ammoCount = weapon.ammoCount - b
            weapon.racked = false
        end
    end

    return true
end