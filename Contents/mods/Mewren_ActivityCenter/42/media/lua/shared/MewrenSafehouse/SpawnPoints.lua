MewrenSafehouse = MewrenSafehouse or {}
if MewrenSafehouse.SpawnPointsLoaded then
    return
end
MewrenSafehouse.SpawnPointsLoaded = true

local cachedPoints = nil

local function intValue(value)
    return math.floor(tonumber(value) or 0)
end

local function addPoint(list, point)
    if type(point) ~= "table" then
        return
    end
    local posX = tonumber(point.posX)
    local posY = tonumber(point.posY)
    if posX == nil or posY == nil then
        return
    end
    local x = math.floor(posX)
    local y = math.floor(posY)
    -- B41 风格的出生点使用 worldX/worldY（300 格一个 cell）加格内偏移；
    -- B42 的 spawnpoints.lua 直接写绝对坐标，只有 posX/posY。
    local worldX = tonumber(point.worldX)
    local worldY = tonumber(point.worldY)
    if worldX ~= nil and worldY ~= nil then
        x = math.floor(worldX) * 300 + x
        y = math.floor(worldY) * 300 + y
    end
    table.insert(list, { x = x, y = y })
end

local function collectRegionPoints(list, points)
    if type(points) ~= "table" then
        return
    end
    for _, group in pairs(points) do
        if type(group) == "table" then
            if group.posX ~= nil or group.worldX ~= nil then
                addPoint(list, group)
            else
                for _, point in ipairs(group) do
                    addPoint(list, point)
                end
            end
        end
    end
end

local function loadSpawnRegions()
    if SpawnRegionMgr == nil then
        pcall(function()
            require "SpawnRegions"
        end)
    end
    if SpawnRegionMgr == nil or SpawnRegionMgr.getSpawnRegionsAux == nil then
        return nil
    end
    local ok, regions = pcall(function()
        return SpawnRegionMgr.getSpawnRegionsAux()
    end)
    if ok then
        return regions
    end
    return nil
end

local function collectForcedSpawnPoint(list)
    if getServerOptions == nil then
        return
    end
    pcall(function()
        local options = getServerOptions()
        if options == nil or options.getOption == nil then
            return
        end
        local value = options:getOption("SpawnPoint")
        if type(value) ~= "string" or value == "" then
            return
        end
        local parts = value:split(",")
        local x = tonumber(parts[1])
        local y = tonumber(parts[2])
        if x ~= nil and y ~= nil and (x ~= 0 or y ~= 0) then
            table.insert(list, { x = math.floor(x), y = math.floor(y) })
        end
    end)
end

local function collectSpawnPoints()
    if cachedPoints ~= nil then
        return cachedPoints
    end
    local list = {}
    local regions = loadSpawnRegions()
    if type(regions) == "table" then
        for _, region in ipairs(regions) do
            collectRegionPoints(list, region and region.points)
        end
    end
    collectForcedSpawnPoint(list)
    cachedPoints = list
    return cachedPoints
end

function MewrenSafehouse.BoundsContainSpawnPoint(x, y, w, h)
    x = intValue(x)
    y = intValue(y)
    w = intValue(w)
    h = intValue(h)
    if w <= 0 or h <= 0 then
        return false
    end
    for _, point in ipairs(collectSpawnPoints()) do
        if point.x >= x and point.x < x + w and point.y >= y and point.y < y + h then
            return true
        end
    end
    return false
end
