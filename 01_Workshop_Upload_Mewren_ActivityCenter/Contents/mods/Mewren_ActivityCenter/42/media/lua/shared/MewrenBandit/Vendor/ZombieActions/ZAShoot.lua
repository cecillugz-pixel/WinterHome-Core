-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Shoot = {}
MCZombieActions.Shoot.onStart = function(bandit, task)
    bandit:setBumpType(task.anim)
    return true
end

MCZombieActions.Shoot.onWorking = function(bandit, task)
    local enemy = MCBanditZombie.Cache[task.eid] or MCBanditPlayer.GetPlayerById(task.eid)
    if not enemy then return true end
    bandit:faceLocationF(enemy:getX(), enemy:getY())

    if task.time <= 0 then
        return true
    end

    if bandit:getBumpType() ~= task.anim then 
        bandit:setBumpType(task.anim)
    end

    return false
end

MCZombieActions.Shoot.onComplete = function(bandit, task)

    local bumpType = bandit:getBumpType()
    if bumpType ~= task.anim then return true end

    local shooter = bandit
    local sx, sy, sz, sd = shooter:getX(), shooter:getY(), shooter:getZ(), shooter:getDirectionAngle()
    local brainShooter = MCBanditBrain.Get(shooter)
    local weapon = brainShooter.weapons[task.slot]
    local weaponItem = MCBanditCompatibility.InstanceItem(weapon.name)
    if not weaponItem then return true end

    weaponItem = MCBanditUtils.ModifyWeapon(weaponItem, brainShooter)

    local enemy = MCBanditZombie.Cache[task.eid] or MCBanditPlayer.GetPlayerById(task.eid)
    if not enemy then return true end

    if not MCBanditUtils.IsFacing(sx, sy, sd, enemy:getX(), enemy:getY(), 5) then 
        return true
    end

    -- deplete round
    weapon.bulletsLeft = weapon.bulletsLeft - 1
    -- Bandit.UpdateItemsToSpawnAtDeath(shooter, brainShooter)

    -- handle flash and projectile
    MCBanditCompatibility.StartMuzzleFlash(shooter)
    local reloadType = weaponItem:getWeaponReloadType()
    local projectiles = MCBanditUtils.GetProjectileCount(reloadType)
    MCBanditProjectile.Add(brainShooter.id, sx, sy, sz, sd, projectiles)

    -- handle real and "world" sound 
    -- local emitter = getWorld():getFreeEmitter(sx, sy, sz)
    local emitter = shooter:getEmitter()
    local swingSound = weaponItem:getSwingSound()
    -- emitter:stopAll()
    local long = emitter:playSound(swingSound)
    -- emitter:setParameterValueByName(long, "CameraZoom", 1.0)

    --[[
    local wsm = getWorldSoundManager()
    local radius = weaponItem:getSoundRadius()
    local volume = weaponItem:getSoundVolume()
    wsm:addSound(zombie, math.floor(sx), math.floor(sy), math.floor(sz), radius, volume, false)]]

    -- alert nearby zombies

    local patched = zombie.isBanditPatch
    local radius = weaponItem:getSoundRadius()
    local volume = weaponItem:getSoundVolume()
    local zombieList = MCBanditZombie.CacheLightZ
    for id, zombie in pairs(zombieList) do
        local dist = math.abs(sx - zombie.x) + math.abs(sy - zombie.y)
        if dist < radius then
            local zombie = MCBanditZombie.Cache[id]
            if zombie and not zombie:isMoving() then
                local asn = zombie:getActionStateName()
                if asn == "idle" then
                    zombie:spottedNew(shooter, true)
                    zombie:addAggro(shooter, 1)
                    zombie:setTarget(shooter)
                    -- zombie:pathToLocationF(sx, sy, sz)
                end
            end
        end
    end

    -- manage line of fire damage to characters and objects
    if MCBanditUtils.LineClear(shooter, enemy) then
        MCBanditUtils.ManageLineOfFire(shooter, enemy, weaponItem)
    end

    -- handle post-shot things
    if not weaponItem:isManuallyRemoveSpentRounds() then
        shooter:playSound(weaponItem:getShellFallSound())
    end

    if weaponItem:isRackAfterShoot() then
        weapon.racked = false
    end

    return true
end