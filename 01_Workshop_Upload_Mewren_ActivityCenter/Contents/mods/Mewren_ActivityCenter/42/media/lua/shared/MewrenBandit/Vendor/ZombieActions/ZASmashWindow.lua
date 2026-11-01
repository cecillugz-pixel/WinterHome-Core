-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.SmashWindow = {}
MCZombieActions.SmashWindow.onStart = function(zombie, task)
    return true
end

MCZombieActions.SmashWindow.onWorking = function(zombie, task)
    zombie:faceLocationF(task.x, task.y)
    if zombie:getBumpType() ~= task.anim then return true end
    return false
end

MCZombieActions.SmashWindow.onComplete = function(zombie, task)

    local cell = getCell()
    local square = cell:getGridSquare(task.x, task.y, task.z)
    if square then
        local window = square:getWindow()
        if window then
            window:smashWindow()
        end
    end
    return true
end