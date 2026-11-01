-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

local function ShovePlayer (attacker, player)
    local facing = player:isBehind(attacker)

    player:clearVariable("BumpFallType")
    player:setBumpType("stagger")

    if MCBanditUtils.MCBanditRand(3) == 1 then
        player:setBumpFall(true)
    else
        player:setBumpFall(false)
    end

    if facing then
        player:setBumpFallType("pushedFront")
    else
        player:setBumpFallType("pushedBehind")
    end
end

local function ShoveZombie (attacker, zombie)
    local F=MCBanditFixedPost
    local N=MewrenNPC
    if F and (F.IsProtected(zombie,MCBanditBrain.Get(zombie)) or (N and N.Binding(zombie))) then
        F.Hold(zombie);return
    end
    local behind = attacker:isBehind(zombie)

    zombie:setHitFromBehind(attacker:isBehind(zombie))
    zombie:setPlayerAttackPosition(zombie:testDotSide(attacker))
    zombie:setHitForce(1)
    --zombie:setStaggerBack(true)
    zombie:setKnockedDown(true)
    --zombie:setOnFloor(true)
    
end

MCZombieActions.Push = {}
MCZombieActions.Push.onStart = function(bandit, task)

    local anim = MCBanditUtils.Choice({"Shove", "HighKick", "FrontKick"})

    local primaryItem = bandit:getPrimaryHandItem()
    if primaryItem and primaryItem:IsWeapon() then
        local primaryItemType = WeaponType.getWeaponType(primaryItem)

        if primaryItemType == WeaponType.FIREARM then
            anim = MCBanditUtils.Choice({"WhipRifle1", "WhipRifle2"})
        elseif primaryItemType == WeaponType.HANDGUN then
            anim = MCBanditUtils.Choice({"WhipPistol1", "WhipPistol2"})
        end
    end

    if anim then
        task.anim = anim
        bandit:setBumpType(anim)
    else
        return false
    end

    return true
end

MCZombieActions.Push.onWorking = function(bandit, task)
    bandit:faceLocationF(task.x, task.y)

    local bumpType = bandit:getBumpType()
    if bumpType ~= task.anim then return task.hit == true end

    if not task.hit and task.time <= 60 then

        task.hit = true

        local enemy = MCBanditZombie.Cache[task.eid]
        if enemy then 
            local brainBandit = MCBanditBrain.Get(bandit)
            local brainEnemy = MCBanditBrain.Get(enemy)
            if MCBanditUtils.AreEnemies(brainEnemy, brainBandit) then
            -- if not brainEnemy or not brainEnemy.clan or brainBandit.clan ~= brainEnemy.clan or (brainBandit.hostile and not brainEnemy.hostile) then 
                ShoveZombie (bandit, enemy)
            end
        end

        if MCBandit.IsHostile(bandit) then
            local playerList = MCBanditPlayer.GetPlayers()
            for i=0, playerList:size()-1 do
                local player = playerList:get(i)
                if player then
                    local eid = MCBanditUtils.GetCharacterID(player)
                    if player:isAlive() and eid == task.eid then
                        ShovePlayer (bandit, player)
                    end
                end
            end
        end
    end
    return false
end

MCZombieActions.Push.onComplete = function(bandit, task)
    return true
end
