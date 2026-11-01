-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.UnbarricadeMetal = {}
MCZombieActions.UnbarricadeMetal.onStart = function(zombie, task)
    zombie:playSound("BlowTorch")
    return true
end

MCZombieActions.UnbarricadeMetal.onWorking = function(zombie, task)
    zombie:faceLocationF(task.fx, task.fy)
    
    if task.time <= 0 then return true end

    if zombie:getBumpType() ~= task.anim then 
        zombie:setBumpType(task.anim)
    end

    return false
end

MCZombieActions.UnbarricadeMetal.onComplete = function(zombie, task)

    --zombie:getEmitter():stopAll()
    zombie:getEmitter():stopAll()
    zombie:playSound("RemoveBarricadeMetal")

    if MCBanditUtils.IsController(zombie) then
        local args = {x=task.x, y=task.y, z=task.z, index=task.idx}
        sendClientCommand(getSpecificPlayer(0), 'MCNPC_Commands', 'Unbarricade', args)
    end

    if MCBanditUtils.IsController(zombie) then
        local item = MCBanditCompatibility.InstanceItem("Base.SheetMetal")
        if item then
            local square = zombie:getSquare()
            if square then
                square:AddWorldInventoryItem(item, ZombRandFloat(0.3, 0.7), ZombRandFloat(0.3, 0.7), 0)
            end
        end
    end

    return true
end