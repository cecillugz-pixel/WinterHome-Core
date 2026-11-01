require "ISUI/ISPanel"
require "ISUI/ISUIElement"
require "MewrenTrading/ui/page_registry"

YeseMarket = YeseMarket or {}

local trendTextures = nil

local CATEGORY_KEYS = {
    all = "Vehicle_FilterAll",
    standard = "Vehicle_FilterStandard",
    commercial = "Vehicle_FilterCommercial",
    performance = "Vehicle_FilterPerformance",
    smashed = "Vehicle_FilterSmashed",
    burnt = "Vehicle_FilterBurnt",
}

local function vehicleScript(scriptName)
    local manager = getScriptManager and getScriptManager() or nil
    if manager == nil or manager.getVehicle == nil then
        return nil
    end
    local value = tostring(scriptName or "")
    if value == "" then
        return nil
    end
    local ok, script = pcall(function() return manager:getVehicle(value) end)
    if ok and script ~= nil then
        return script
    end
    local shortName = string.match(value, "%.([^%.]+)$")
    if shortName ~= nil then
        ok, script = pcall(function() return manager:getVehicle(shortName) end)
        if ok then
            return script
        end
    end
    return nil
end

local function scriptValue(script, methodName)
    if script == nil then return nil end
    local method = script[methodName]
    if method == nil then return nil end
    local ok, value = pcall(function() return method(script) end)
    if ok then return value end
    return nil
end

local function compactNumber(value)
    local number = tonumber(value)
    if number == nil then return nil end
    if math.abs(number - math.floor(number)) < 0.001 then
        return tostring(math.floor(number))
    end
    return string.format("%.1f", number)
end

-- 车辆储物/油箱容量由管理员在车辆管理页手动录入（车辆池条目的 storage 表），
-- 这里只按固定顺序转成显示条目，空项跳过。
local STORAGE_FIELDS = {
    { key = "trunk", labelKey = "Vehicle_StorageTrunk" },
    { key = "truckbed", labelKey = "Vehicle_StorageTruckBed" },
    { key = "roof", labelKey = "Vehicle_StorageRoofRack" },
    { key = "gastank", labelKey = "Vehicle_StorageGasTank" },
}

local function storageEntriesFromRow(page, row)
    local entries = {}
    local storage = type(row) == "table" and type(row.storage) == "table" and row.storage or nil
    if storage == nil then return entries end
    for _, spec in ipairs(STORAGE_FIELDS) do
        local value = tostring(storage[spec.key] or "")
        if value ~= "" then
            table.insert(entries, { label = page:text(spec.labelKey), capacity = value })
        end
    end
    return entries
end

local function vehicleDetails(page, script)
    if script == nil then return {} end
    local seats = scriptValue(script, "getPassengerCount")
    if seats == nil then seats = scriptValue(script, "getSeats") end
    local engineForce = tonumber(scriptValue(script, "getEngineForce"))
    return {
        seats = compactNumber(seats),
        engineForce = engineForce ~= nil and page:text("Vehicle_Horsepower", compactNumber(engineForce / 10)) or nil,
    }
end

local function vehicleCategory(script)
    if script == nil then return nil end
    local scriptName = tostring(scriptValue(script, "getName") or "")
    if string.find(scriptName, "Burnt", 1, true) ~= nil then return "burnt" end
    if string.find(scriptName, "Smashed", 1, true) ~= nil then return "smashed" end
    local mechanicType = math.floor(tonumber(scriptValue(script, "getMechanicType")) or -1)
    if mechanicType == 1 then return "standard" end
    if mechanicType == 2 then return "commercial" end
    if mechanicType == 3 then return "performance" end
    if mechanicType == 0 then return "burnt" end
    return nil
end

local function localizedVehicleName(script, fallbackId)
    if script == nil then return tostring(fallbackId or "") end
    local modelName = scriptValue(script, "getCarModelName") or scriptValue(script, "getName")
    if modelName ~= nil and tostring(modelName) ~= "" and getText ~= nil then
        local key = "IGUI_VehicleName" .. tostring(modelName)
        local ok, value = pcall(function() return getText(key) end)
        if ok and value ~= nil and tostring(value) ~= "" and tostring(value) ~= key then
            return tostring(value)
        end
    end
    if modelName ~= nil and tostring(modelName) ~= "" then return tostring(modelName) end
    local scriptName = tostring(scriptValue(script, "getName") or "")
    if scriptName ~= "" then return scriptName end
    local fullName = tostring(scriptValue(script, "getFullName") or "")
    if fullName ~= "" then return fullName end
    return tostring(fallbackId or "")
end

local function loadTrendTextures()
    if trendTextures ~= nil then
        return trendTextures
    end
    trendTextures = {}
    if getTexture == nil then
        return trendTextures
    end
    local names = {
        up = "trend_up.png",
        down = "trend_down.png",
    }
    for trend, name in pairs(names) do
        local ok, texture = pcall(function()
            return getTexture("media/textures/ui/" .. name)
        end)
        if ok and texture ~= nil then
            trendTextures[trend] = texture
        end
    end
    return trendTextures
end

local function vehicleTrend(row, trends)
    if type(row) ~= "table" or row.vehicleDisplayKind ~= "vehicle" or type(trends) ~= "table" then
        return nil
    end
    local id = row.id
    if id == nil or tostring(id) == "" then
        id = row.script
    end
    if id == nil or tostring(id) == "" then
        return nil
    end
    local trend = trends[tostring(id)]
    if trend == "up" or trend == "down" or trend == "flat" then
        return trend
    end
    return nil
end

local function serviceItemFullType(row)
    if type(row) ~= "table" or row.vehicleDisplayKind == "vehicle" then
        return nil
    end
    local fullType = row.item or row.fullType
    if fullType == nil or tostring(fullType) == "" then
        return nil
    end
    return tostring(fullType)
end

local function serviceItemTexture(row)
    local fullType = serviceItemFullType(row)
    if fullType == nil or ScriptManager == nil or ScriptManager.instance == nil then
        return nil
    end
    local itemOk, scriptItem = pcall(function()
        return ScriptManager.instance:getItem(fullType)
    end)
    if not itemOk or scriptItem == nil then
        return nil
    end
    local textureOk, texture = pcall(function()
        return scriptItem:getNormalTexture()
    end)
    if textureOk then
        return texture
    end
    return nil
end

local VehiclePreview = ISUIElement:derive("YeseMarketVehicleCardPreview")

function VehiclePreview:instantiate()
    if UI3DScene == nil then return end
    self.javaObject = UI3DScene.new(self)
    self.javaObject:setX(self.x)
    self.javaObject:setY(self.y)
    self.javaObject:setWidth(self.width)
    self.javaObject:setHeight(self.height)
    self.javaObject:setAnchorLeft(self.anchorLeft)
    self.javaObject:setAnchorRight(self.anchorRight)
    self.javaObject:setAnchorTop(self.anchorTop)
    self.javaObject:setAnchorBottom(self.anchorBottom)
    self.javaObject:setConsumeMouseEvents(false)
end

local function projectedVehicleSize(scene, script)
    local extents = scriptValue(script, "getExtents")
    local ok, width, height = pcall(function()
        local ex, ey, ez = 1.8, 1.8, 4.8
        if extents ~= nil then ex, ey, ez = extents:x(), extents:y(), extents:z() end
        local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
        for _, x in ipairs({ -ex / 2, ex / 2 }) do
            for _, y in ipairs({ -ey / 2, ey / 2 }) do
                for _, z in ipairs({ -ez / 2, ez / 2 }) do
                    local sx = tonumber(scene:sceneToUIX(x, y, z))
                    local sy = tonumber(scene:sceneToUIY(x, y, z))
                    if not sx or not sy then error("projection unavailable") end
                    minX, maxX = math.min(minX, sx), math.max(maxX, sx)
                    minY, maxY = math.min(minY, sy), math.max(maxY, sy)
                end
            end
        end
        return maxX - minX, maxY - minY
    end)
    if ok and width > 0 and height > 0 and width < math.huge and height < math.huge then return width, height end
    return nil, nil
end

function VehiclePreview:resetView(script)
    if self.javaObject == nil then return end
    if self.fittedScript == self.currentScript and self.fittedWidth == self.width and self.fittedHeight == self.height then return end
    pcall(function() self.javaObject:fromLua1("setView", "UserDefined") end)
    pcall(function() self.javaObject:fromLua3("setViewRotation", 20.0, -45.0, 0.0) end)
    pcall(function() self.javaObject:fromLua1("setZoom", 1) end)
    pcall(function() self.javaObject:fromLua1("setDrawGrid", false) end)
    -- Zoom levels are discrete, not scale factors. Use the engine projection to
    -- fill the new preview area, with a little clearance around tall/long cars.
    -- This runs only when a pooled card changes model or dimensions.
    local low, high, best = 1, 20, 1
    local width, height = projectedVehicleSize(self.javaObject, script)
    if width ~= nil then
        while low <= high do
            local zoom = math.floor((low + high) / 2)
            pcall(function() self.javaObject:fromLua1("setZoom", zoom) end)
            width, height = projectedVehicleSize(self.javaObject, script)
            if width == nil then break end
            if width <= self.width * .88 and height <= self.height * .86 then
                best, low = zoom, zoom + 1
            else high = zoom - 1 end
        end
    else
        -- Some game builds do not expose projection helpers to Lua.
        best = 4
    end
    pcall(function() self.javaObject:fromLua1("setZoom", best) end)
    self.fittedScript, self.fittedWidth, self.fittedHeight = self.currentScript, self.width, self.height
end

function VehiclePreview:clearScript()
    self.currentScript = nil
    self.fittedScript = nil
    if self.javaObject ~= nil then
        pcall(function() self.javaObject:fromLua2("setObjectVisible", "previewVeh", false) end)
    end
    self:setVisible(false)
end

function VehiclePreview:setScript(scriptName, script)
    local value = tostring(scriptName or "")
    if value == "" or self.javaObject == nil then
        self:clearScript()
        return
    end
    if self.currentScript ~= value then
        self.currentScript = value
        pcall(function() self.javaObject:fromLua2("setVehicleScript", "previewVeh", value) end)
        local offset = scriptValue(script, "getCenterOfMassOffset")
        if offset ~= nil then
            pcall(function()
                self.javaObject:fromLua4("setObjectPosition", "previewVeh", -offset:x(), -offset:y() / 2, -offset:z())
            end)
        else
            pcall(function() self.javaObject:fromLua4("setObjectPosition", "previewVeh", 0.0, 0.0, 0.0) end)
        end
    end
    self:resetView(script)
    pcall(function() self.javaObject:fromLua2("setObjectVisible", "previewVeh", true) end)
    self:setVisible(true)
end

function VehiclePreview:onMouseDown(x, y)
    return false
end

function VehiclePreview:onMouseUp(x, y)
    return false
end

function VehiclePreview:onRightMouseDown(x, y)
    return false
end

function VehiclePreview:onRightMouseUp(x, y)
    return false
end

function VehiclePreview:onMouseWheel(del)
    if self.grid then return self.grid.viewport:onMouseWheel(del) end
    return false
end

function VehiclePreview:new(x, y, width, height)
    local o = ISUIElement.new(self, x, y, width, height)
    o.currentScript = nil
    return o
end

local Grid = require "MewrenTrading/ui/components/catalogue_grid"

local function createPage(context)
    local text = context.text
    local formatter = { text = function(_, key, ...) return text(key, ...) end }
    local trends = loadTrendTextures()
    local itemTextures = {}
    local function typeLabel(script, category)
        local mechanicType = scriptValue(script, "getMechanicType")
        if mechanicType ~= nil and getText ~= nil and category ~= "smashed" then
            local key = "IGUI_VehicleType_" .. tostring(math.floor(tonumber(mechanicType) or 1))
            local ok, value = pcall(getText, key)
            if ok and value ~= nil and tostring(value) ~= "" and tostring(value) ~= key then return tostring(value) end
        end
        return text(CATEGORY_KEYS[category] or "Category_other")
    end
    local function serviceDescription(row)
        if row.vehicleDisplayKind == "vehicleTool" then return text("Vehicle_ServiceRepairDescription") end
        if row.vehicleDisplayKind == "vehicleSkin" then return text("Vehicle_ServiceSkinDescription") end
        return text("Vehicle_ServiceLicenseDescription")
    end
    local function serviceName(row)
        local fullType = serviceItemFullType(row)
        if fullType ~= nil and YeseMarket.ItemDisplayName ~= nil then
            local ok, name = pcall(YeseMarket.ItemDisplayName, fullType, fullType)
            if ok and name ~= nil and tostring(name) ~= "" then return tostring(name) end
        end
        return tostring(fullType or row.id or "")
    end
    local function serviceTexture(row)
        local fullType = serviceItemFullType(row)
        if fullType == nil then return nil end
        if itemTextures[fullType] == nil then itemTextures[fullType] = serviceItemTexture(row) or false end
        return itemTextures[fullType] ~= false and itemTextures[fullType] or nil
    end

    local root = Grid.Create(context, {
        title = "Vehicle_Title",
        rows = function(snapshot)
            local result = {}
            local economy = type(snapshot.economy) == "table" and snapshot.economy or {}
            local priceTrends = type(economy.trends) == "table" and economy.trends or {}
            for _, raw in ipairs(snapshot.vehicleGoods or {}) do
                if type(raw) == "table" and tostring(raw.id or "") ~= "" and tostring(raw.vehicleDisplayKind or "vehicle") == "vehicle" then
                    local row = context.store.Copy(raw)
                    row.vehicleDisplayKind = tostring(row.vehicleDisplayKind or "vehicle")
                    local view = { id = row.id, raw = row,
                        price = math.max(0, math.floor(tonumber(row.marketPrice) or 0)) }
                    if row.vehicleDisplayKind == "vehicle" then
                        local script = vehicleScript(row.script)
                        local category = vehicleCategory(script) or "other"
                        local details = vehicleDetails(formatter, script)
                        view.name = localizedVehicleName(script, row.script or row.id)
                        view.category, view.categoryName = category, text(CATEGORY_KEYS[category] or "Category_other")
                        view.badge = typeLabel(script, category)
                        view.valid = script ~= nil
                        view.previewScript = script and tostring(row.script) or nil
                        view.vehicleScript = script
                        view.description = text("Vehicle_Seats") .. ": " .. tostring(details.seats or "-")
                            .. " / " .. text("Vehicle_EngineForce") .. ": " .. tostring(details.engineForce or "-")
                        local tooltip = { view.description }
                        for _, entry in ipairs(storageEntriesFromRow(formatter, row)) do
                            tooltip[#tooltip + 1] = tostring(entry.label) .. ": " .. tostring(entry.capacity)
                        end
                        view.tooltip = table.concat(tooltip, "\n")
                        view.trendTexture = trends[vehicleTrend(row, priceTrends)]
                    else
                        view.name = serviceName(row)
                        view.texture = serviceTexture(row)
                        view.category, view.categoryName = "service", text("Vehicle_ServiceSection")
                        view.badge = text("Market_Service")
                        view.description = serviceDescription(row)
                    end
                    result[#result + 1] = view
                end
            end
            return result
        end,
        command = function(row)
            local args = { id = row.id }
            if row.vehicleDisplayKind == "vehicle" and getText then
                local name = localizedVehicleName(vehicleScript(row.script), row.script or row.id)
                local key = "IGUI_YeseMarket_VehicleTicketName"
                local ok, ticketName = pcall(getText, key, name)
                if ok and type(ticketName) == "string" and ticketName ~= "" and ticketName ~= key then
                    args.ticketName = ticketName
                end
            end
            return "BuyVehicle", args
        end,
        syncCard = function(card, view, grid)
            if view == nil or view.previewScript == nil then
                if card.vehiclePreview then card.vehiclePreview:clearScript() end
                return
            end
            local geometry = Grid.CardContentLayout(card, view)
            if card.vehiclePreview == nil then
                local preview = VehiclePreview:new(geometry.previewX, geometry.previewY, geometry.previewWidth, geometry.previewHeight)
                preview.grid = grid
                preview:initialise(); preview:instantiate()
                if preview.javaObject ~= nil then
                    pcall(function() preview.javaObject:fromLua1("setMaxZoom", 20) end)
                    pcall(function() preview.javaObject:fromLua1("createVehicle", "previewVeh") end)
                end
                card:addChild(preview)
                card.vehiclePreview = preview
            end
            local preview = card.vehiclePreview
            preview.tooltip = card.tooltip
            preview:setX(geometry.previewX); preview:setY(geometry.previewY)
            preview:setWidth(geometry.previewWidth); preview:setHeight(geometry.previewHeight)
            if preview.currentScript ~= view.previewScript then
                preview:setScript(view.previewScript, view.vehicleScript)
            else
                preview:resetView(view.vehicleScript)
                preview:setVisible(preview.javaObject ~= nil)
            end
        end,
        deactivated = function(grid)
            for _, card in ipairs(grid.cards) do
                if card.vehiclePreview then card.vehiclePreview:clearScript() end
            end
        end,
    })
    root.search.tooltip = text("Vehicle_SearchHint")
    return root
end

YeseMarket.UIPageRegistry.Register("vehicles", createPage)
return { Create = createPage }
