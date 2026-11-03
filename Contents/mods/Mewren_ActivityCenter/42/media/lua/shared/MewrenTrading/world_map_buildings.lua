YeseMarket = YeseMarket or {}

if YeseMarket.WorldMapBuildingCategoryAt ~= nil then
    return
end

local CELL_SIZE = 300
local cellCache = {}
local boundsCache = {}
local mapDirectoryOwners = nil

local function safeCall(callback)
    local ok, value = pcall(callback)
    if ok then
        return value
    end
    return nil
end

local function unknownResult()
    return {
        known = false,
        features = {},
    }
end

local function cachedResult(cache, key)
    return cache[key]
end

local function attribute(line, name)
    if line == nil then
        return nil
    end
    return tostring(line):match(name .. "%s*=%s*[\"']([^\"']*)[\"']")
end

local function collectionValues(source)
    if source == nil then
        return nil
    end

    local values = {}
    local count = safeCall(function()
        return source:size()
    end)
    if tonumber(count) ~= nil then
        for index = 0, math.floor(tonumber(count)) - 1 do
            local value = safeCall(function()
                return source:get(index)
            end)
            if value ~= nil and tostring(value) ~= "" then
                values[#values + 1] = tostring(value)
            end
        end
        return values
    end

    for _, value in ipairs(source) do
        if value ~= nil and tostring(value) ~= "" then
            values[#values + 1] = tostring(value)
        end
    end
    return values
end

local function directoryValues()
    if getLotDirectories == nil then
        return nil
    end
    return collectionValues(safeCall(function()
        return getLotDirectories()
    end))
end

local function directoryOwnerValues(directory)
    if mapDirectoryOwners == nil then
        mapDirectoryOwners = {}
        if getActivatedMods ~= nil and getMapFoldersForMod ~= nil then
            local modIds = collectionValues(safeCall(function()
                return getActivatedMods()
            end)) or {}
            for _, modId in ipairs(modIds) do
                local folders = collectionValues(safeCall(function()
                    return getMapFoldersForMod(modId)
                end)) or {}
                for _, folder in ipairs(folders) do
                    local key = tostring(folder):lower()
                    local owners = mapDirectoryOwners[key]
                    if owners == nil then
                        owners = {}
                        mapDirectoryOwners[key] = owners
                    end
                    owners[#owners + 1] = tostring(modId)
                end
            end
        end
    end
    return mapDirectoryOwners[tostring(directory):lower()] or {}
end

local function openMapReader(directory, path)
    local reader = nil
    if getGameFilesInput ~= nil then
        reader = safeCall(function()
            return getGameFilesInput(path)
        end)
        if reader ~= nil then
            return reader, true, true
        end
    end

    if getModFileReader ~= nil then
        local owners = directoryOwnerValues(directory)
        for index = #owners, 1, -1 do
            reader = safeCall(function()
                return getModFileReader(owners[index], path, false)
            end)
            if reader ~= nil then
                return reader, false, true
            end
        end
    end
    return nil, false, getGameFilesInput ~= nil or getModFileReader ~= nil
end

local function readCell(directory, cellX, cellY)
    local path = "media/maps/" .. tostring(directory) .. "/worldmap.xml"
    local reader, gameInput, supported = openMapReader(directory, path)
    if reader == nil then
        return nil, supported
    end

    local foundCell = false
    local inTargetCell = false
    local feature = nil
    local features = {}
    local readOk = true

    local ok = pcall(function()
        while true do
            local line = reader:readLine()
            if line == nil then
                break
            end

            if not inTargetCell then
                if tostring(line):find("<cell", 1, true) ~= nil then
                    local parsedX = tonumber(attribute(line, "x"))
                    local parsedY = tonumber(attribute(line, "y"))
                    if parsedX ~= nil and parsedY ~= nil
                            and (parsedY > cellY or (parsedY == cellY and parsedX > cellX)) then
                        break
                    elseif parsedX == cellX and parsedY == cellY then
                        foundCell = true
                        inTargetCell = true
                    end
                end
            else
                if tostring(line):find("</cell>", 1, true) ~= nil then
                    break
                elseif tostring(line):find("<feature", 1, true) ~= nil then
                    feature = { polygon = false, points = {}, category = nil }
                elseif feature ~= nil then
                    if tostring(line):find("<geometry", 1, true) ~= nil then
                        feature.polygon = attribute(line, "type") == "Polygon"
                    elseif tostring(line):find("<point", 1, true) ~= nil and feature.polygon then
                        local pointX = tonumber(attribute(line, "x"))
                        local pointY = tonumber(attribute(line, "y"))
                        if pointX ~= nil and pointY ~= nil then
                            feature.points[#feature.points + 1] = { x = pointX, y = pointY }
                        end
                    elseif tostring(line):find("<property", 1, true) ~= nil
                            and attribute(line, "name") == "building" then
                        feature.category = attribute(line, "value")
                    elseif tostring(line):find("</feature>", 1, true) ~= nil then
                        if feature.polygon and feature.category ~= nil and #feature.points >= 3 then
                            features[#features + 1] = feature
                        end
                        feature = nil
                    end
                end
            end
        end
    end)
    if not ok then
        readOk = false
    end
    if gameInput and endFileInput ~= nil then
        pcall(function()
            endFileInput()
        end)
    else
        pcall(function()
            reader:close()
        end)
    end

    if not readOk then
        return nil, false
    end
    return { found = foundCell, features = features }, true
end

local function pointOnSegment(x, y, first, second)
    local cross = (x - first.x) * (second.y - first.y) - (y - first.y) * (second.x - first.x)
    if math.abs(cross) > 0.000001 then
        return false
    end
    return x >= math.min(first.x, second.x) and x <= math.max(first.x, second.x)
        and y >= math.min(first.y, second.y) and y <= math.max(first.y, second.y)
end

local function containsPoint(points, x, y)
    local inside = false
    local previous = points[#points]
    for index = 1, #points do
        local current = points[index]
        if pointOnSegment(x, y, previous, current) then
            return true
        end
        if (current.y > y) ~= (previous.y > y) then
            local crossingX = (previous.x - current.x) * (y - current.y)
                / (previous.y - current.y) + current.x
            if x < crossingX then
                inside = not inside
            end
        end
        previous = current
    end
    return inside
end

local function loadCell(cellX, cellY)
    local key = tostring(cellX) .. ":" .. tostring(cellY)
    local cached = cachedResult(cellCache, key)
    if cached ~= nil then
        return cached
    end

    local directories = directoryValues()
    if directories == nil then
        cellCache[key] = unknownResult()
        return cellCache[key]
    end

    for _, directory in ipairs(directories) do
        local parsed, readable = readCell(directory, cellX, cellY)
        if not readable then
            cellCache[key] = unknownResult()
            return cellCache[key]
        end
        if parsed ~= nil and parsed.found then
            cellCache[key] = { known = true, features = parsed.features }
            return cellCache[key]
        end
    end

    cellCache[key] = unknownResult()
    return cellCache[key]
end

local function isOrangeCategory(category)
    if category == nil then
        return false
    end
    local normalized = tostring(category):lower()
    return normalized == "residential" or normalized == "yes"
end

function YeseMarket.WorldMapBuildingCategoryAt(worldX, worldY)
    worldX = tonumber(worldX)
    worldY = tonumber(worldY)
    if worldX == nil or worldY == nil or worldX ~= worldX or worldY ~= worldY then
        return nil, false
    end

    local cellX = math.floor(worldX / CELL_SIZE)
    local cellY = math.floor(worldY / CELL_SIZE)
    local localX = worldX - cellX * CELL_SIZE
    local localY = worldY - cellY * CELL_SIZE
    local cell = loadCell(cellX, cellY)
    if cell.known ~= true then
        return nil, false
    end

    for _, feature in ipairs(cell.features) do
        if containsPoint(feature.points, localX, localY) then
            return feature.category, true
        end
    end
    return nil, true
end

function YeseMarket.IsOrangeWorldMapBuildingAt(worldX, worldY)
    local category, known = YeseMarket.WorldMapBuildingCategoryAt(worldX, worldY)
    if known ~= true then
        return false
    end
    return isOrangeCategory(category)
end

function YeseMarket.IsOrangeWorldMapBuildingInBounds(x, y, w, h)
    x = tonumber(x)
    y = tonumber(y)
    w = tonumber(w)
    h = tonumber(h)
    if x == nil or y == nil or w == nil or h == nil
            or x ~= x or y ~= y or w ~= w or h ~= h then
        return false
    end
    x = math.floor(x)
    y = math.floor(y)
    w = math.floor(w)
    h = math.floor(h)
    if w <= 0 or h <= 0 then
        return false
    end

    local key = tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(w) .. ":" .. tostring(h)
    local cached = cachedResult(boundsCache, key)
    if cached ~= nil then
        return cached.value == true
    end

    local allKnown = true
    for tileY = y, y + h - 1 do
        for tileX = x, x + w - 1 do
            local category, known = YeseMarket.WorldMapBuildingCategoryAt(tileX + 0.5, tileY + 0.5)
            if known ~= true then
                allKnown = false
            elseif isOrangeCategory(category) then
                boundsCache[key] = { known = true, value = true }
                return true
            end
        end
    end

    if allKnown then
        boundsCache[key] = { known = true, value = false }
    else
        local retry = unknownResult()
        retry.value = false
        boundsCache[key] = retry
    end
    return false
end
