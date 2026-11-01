-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.GoTo = {}
MCZombieActions.GoTo.onStart = function(zombie, task)

    zombie:setVariable("BanditWalkType", task.walkType)

    if not MCBandit.IsMoving(zombie) then
        local dist = MCBanditUtils.DistTo(zombie:getX(), zombie:getY(), task.x, task.y)
        if dist > 2 then
            local bump
            if task.walkType == "Run" then
                bump = "IdleToRun"
            elseif task.walkType == "Walk" then
                bump = "IdleToWalk"
            end

            if bump then
                zombie:setBumpType(bump)
            end
        end
        MCBandit.SetMoving(zombie, true)
    elseif task.walkType == "Run" then
        local shouldTurn = false
        local faceDir = zombie:getDirectionAngle()
        local targetDir = MCBanditUtils.CalcAngle(zombie:getX(), zombie:getY(), task.x, task.y)
        local angleDifference = faceDir - targetDir
        if angleDifference > 180 then
            angleDifference = angleDifference - 360
        elseif angleDifference < -180 then
            angleDifference = angleDifference + 360
        end
        if math.abs(angleDifference) > 130 then
            shouldTurn = true
            local bump = "IdleToRun"
            zombie:faceLocationF(task.x, task.y)
            zombie:setBumpType(bump)
        end
    end

    if MCBanditUtils.IsController(zombie) then
        zombie:pathToLocationF(task.x, task.y, task.z)
    end

    return true
end

MCZombieActions.GoTo.onWorking = function(zombie, task)

    return false
end

MCZombieActions.GoTo.onComplete = function(zombie, task)
    return true
end



