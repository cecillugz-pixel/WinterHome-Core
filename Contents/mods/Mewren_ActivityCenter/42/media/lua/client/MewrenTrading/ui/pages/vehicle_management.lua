require "ISUI/ISPanel"
require "Vehicles/ISUI/ISUI3DScene"
require "MewrenTrading/ui/page_registry"
require "MewrenTrading/ui/components/batch_select"

YeseMarket = YeseMarket or {}

local BatchSelect = YeseMarket.UIBatchSelect

local CATEGORY_KEYS = {
    all = "VehicleManage_CategoryAll",
    standard = "Vehicle_FilterStandard",
    commercial = "Vehicle_FilterCommercial",
    performance = "Vehicle_FilterPerformance",
    smashed = "Vehicle_FilterSmashed",
    burnt = "Vehicle_FilterBurnt",
    service = "VehicleManage_ServiceType",
}

local LIST_COLUMN_SPECS = {
    { key = "check", minWidth = 24, weight = 7 },
    { key = "name", minWidth = 144, weight = 31 },
    { key = "kind", minWidth = 88, weight = 22 },
    { key = "status", minWidth = 80, weight = 20 },
    { key = "price", minWidth = 88, weight = 22 },
}

local BATCH_CHUNK_SIZE = 50
local BATCH_TIMEOUT_MS = 15000

local function nowMilliseconds()
    if getTimestampMs ~= nil then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) ~= nil then
            return tonumber(value)
        end
    end
    return 0
end

local function prepare(control)
    control:initialise()
    control:instantiate()
    return control
end

local function selectedData(combo, fallback)
    local selected = combo and combo.selected or 1
    local option = combo and combo.options and combo.options[selected] or nil
    if option ~= nil and option.data ~= nil then return option.data end
    return fallback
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

-- 车辆储物/油箱容量由管理员手动录入（自由文本，如 "55"、"39~59"），
-- 存于车辆池条目的 storage 表，随目录数据下发到玩家端展示。
local STORAGE_FIELDS = {
    { key = "trunk", labelKey = "Vehicle_StorageTrunk" },
    { key = "truckbed", labelKey = "Vehicle_StorageTruckBed" },
    { key = "roof", labelKey = "Vehicle_StorageRoofRack" },
    { key = "gastank", labelKey = "Vehicle_StorageGasTank" },
}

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

local function categoryOf(script)
    if script == nil then return nil end
    local name = tostring(scriptValue(script, "getName") or "")
    if string.find(name, "Burnt", 1, true) ~= nil then return "burnt" end
    if string.find(name, "Smashed", 1, true) ~= nil then return "smashed" end
    local mechanicType = math.floor(tonumber(scriptValue(script, "getMechanicType")) or -1)
    if mechanicType == 2 then return "commercial" end
    if mechanicType == 3 then return "performance" end
    if mechanicType == 0 then return "burnt" end
    if mechanicType == 1 then return "standard" end
    return nil
end

local function localizedVehicleName(script, fallbackId)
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

-- 服务端不持有玩家当前语言的车辆翻译。仅将本机中文名称命中转换为
-- 服务端可重新校验的车辆脚本 ID；分页、分类和状态筛选仍由服务端负责。
function YeseMarket.LocalizedVehicleSearchIds(scriptIds, query)
    query = string.lower(tostring(query or ""))
    query = string.match(query, "^%s*(.-)%s*$") or ""
    if query == "" then return {} end
    local matched = {}
    local seen = {}
    local manager = getScriptManager and getScriptManager() or nil
    if type(scriptIds) == "table" and manager ~= nil and manager.getVehicle ~= nil then
    for _, rawId in ipairs(scriptIds) do
        local id = tostring(rawId or "")
        if id ~= "" and seen[id] ~= true then
            seen[id] = true
            local ok, script = pcall(function() return manager:getVehicle(id) end)
            if ok and script ~= nil then
                local displayName = string.lower(localizedVehicleName(script, id))
                if string.find(displayName, query, 1, true) ~= nil then
                    table.insert(matched, id)
                end
            end
        end
    end
    end
    local services = {
        { id = YeseMarket.Const.VEHICLE_REPAIR_TOOL_ID, item = YeseMarket.Const.VEHICLE_REPAIR_TOOL_TYPE },
        { id = YeseMarket.Const.VEHICLE_LICENSE_ID, item = YeseMarket.Const.VEHICLE_LICENSE_TYPE },
        { id = YeseMarket.Const.VEHICLE_SKIN_TOOL_ID, item = YeseMarket.Const.VEHICLE_SKIN_TOOL_TYPE },
    }
    for _, service in ipairs(services) do
        local id = tostring(service.id or "")
        if id ~= "" and seen[id] ~= true and YeseMarket.ItemDisplayName ~= nil then
            local ok, value = pcall(function()
                return YeseMarket.ItemDisplayName(service.item, id)
            end)
            if ok and value ~= nil and string.find(string.lower(tostring(value)), query, 1, true) ~= nil then
                seen[id] = true
                table.insert(matched, id)
            end
        end
    end
    return matched
end

local function itemTexture(fullType)
    local manager = getScriptManager and getScriptManager() or nil
    if manager == nil or manager.getItem == nil then return nil end
    local ok, item = pcall(function() return manager:getItem(tostring(fullType or "")) end)
    if not ok or item == nil or item.getNormalTexture == nil then return nil end
    ok, item = pcall(function() return item:getNormalTexture() end)
    if ok then return item end
    return nil
end

local VehiclePreview = ISUI3DScene:derive("YeseMarketVehicleManagePreview")

function VehiclePreview:prerender()
    ISUI3DScene.prerender(self)
    self:drawRectBorderStatic(0, 0, self.width, self.height, 0.28, 0.55, 0.46, 0.34)
end

function VehiclePreview:onMouseMove(dx, dy)
    if self.mouseDown ~= true or self.javaObject == nil then return end
    local ok, rotation = pcall(function() return self.javaObject:fromLua0("getViewRotation") end)
    if ok and rotation ~= nil then
        pcall(function()
            self.javaObject:fromLua3("setViewRotation", rotation:x() + dy, rotation:y() + dx, rotation:z())
        end)
    end
end

function VehiclePreview:resetView()
    if self.javaObject == nil then return end
    pcall(function() self:setView("UserDefined") end)
    pcall(function() self.javaObject:fromLua3("setViewRotation", 20.0, -45.0, 0.0) end)
    pcall(function() self.javaObject:fromLua1("setZoom", 4) end)
    pcall(function() self.javaObject:fromLua1("setDrawGrid", false) end)
end

function VehiclePreview:clearScript()
    self.currentScript = nil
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
        end
    end
    pcall(function() self.javaObject:fromLua2("setObjectVisible", "previewVeh", true) end)
    self:resetView()
    self:setVisible(true)
end

function VehiclePreview:new(x, y, width, height)
    local o = ISUI3DScene.new(self, x, y, width, height)
    o.background = false
    o.gizmoAxis = "None"
    o.currentScript = nil
    return o
end

local Header = ISPanel:derive("YeseMarketVehicleManageHeader")

function Header:new(x, y, width, height, page)
    local o = ISPanel.new(self, x, y, width, height)
    o.page = page
    o.background = false
    o.border = false
    return o
end

function Header:prerender()
    local colors = self.page.context.theme.Colors
    self.page.context.theme.DrawRoundedSurface(self, 0, 0, self.width, self.height, {
        fill = colors.PanelRaised,
        border = colors.BorderSoft,
        borderAlpha = 0.42,
        radius = 6,
    })
end

function Header:render()
    local page = self.page
    local colors = page.context.theme.Colors
    local primitives = page.context.primitives
    local layout = page.listColumnLayout
    if layout == nil then return end
    if not layout.valid then return end
    local font = UIFont.Small
    local manager = getTextManager()
    local textY = primitives.TableContentY(0, self.height, manager:getFontHeight(font))
    local headers = {
        { key = "name", text = page:text("VehicleManage_ListVehicle"), align = "left" },
        { key = "kind", text = page:text("VehicleManage_ListType"), align = "center" },
        { key = "status", text = page:text("VehicleManage_ListStatus"), align = "center" },
        { key = "price", text = page:text("VehicleManage_ListBasePrice"), align = "center" },
    }
    for _, header in ipairs(headers) do
        local cell = layout.byKey[header.key]
        local text = primitives.FitText(header.text, font, cell.contentRight - cell.contentLeft)
        local textWidth = manager:MeasureStringX(font, text)
        local textX = primitives.TableContentX(cell, textWidth, header.align)
        self:drawText(text, textX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, font)
    end
end

local Editor = ISPanel:derive("YeseMarketVehicleManageEditor")

function Editor:new(x, y, width, height, page)
    local o = ISPanel.new(self, x, y, width, height)
    o.page = page
    o.background = false
    o.border = false
    return o
end

function Editor:initialise()
    ISPanel.initialise(self)
    local page = self.page
    self.preview = prepare(VehiclePreview:new(16, 48, 160, 120))
    pcall(function() self.preview.javaObject:fromLua1("createVehicle", "previewVeh") end)
    self.preview:resetView()
    self.preview:clearScript()
    self:addChild(self.preview)
    self.priceEntry = prepare(page.context.primitives.CreateTextEntry(16, 116, 160, "", {}))
    self.priceEntry.target = page
    self.priceEntry.onTextChangeFunction = function(target) target:updateEditorState() end
    self:addChild(self.priceEntry)
    -- 储物容量手动录入：四个自由文本框（如 "55"、"39~59"，留空 = 玩家端不显示该项）
    self.storageInputs = {}
    for _, spec in ipairs(STORAGE_FIELDS) do
        local entry = prepare(page.context.primitives.CreateTextEntry(0, 0, 1, "", {}))
        entry:setVisible(false)
        self.storageInputs[spec.key] = entry
        self:addChild(entry)
    end
    self.saveButton = prepare(page.context.primitives.CreateButton(16, 164, 160, 34, page:text("VehicleManage_Add"), page, function(target) target:onSave() end, "action"))
    self:addChild(self.saveButton)
    self.disableButton = prepare(page.context.primitives.CreateButton(188, 164, 160, 34, page:text("VehicleManage_Disable"), page, function(target) target:onDisable() end, "danger"))
    self:addChild(self.disableButton)
end

function Editor:setRow(row)
    self.itemIcon = nil
    if row ~= nil and row.kind == "vehicle" then
        self.preview:setScript(row.id, row.script)
    else
        self.preview:clearScript()
        if row ~= nil and row.kind == "service" then
            self.itemIcon = row.texture
        end
    end
    local storage = row ~= nil and type(row.storage) == "table" and row.storage or {}
    for _, spec in ipairs(STORAGE_FIELDS) do
        self.storageInputs[spec.key]:setText(tostring(storage[spec.key] or ""))
    end
end

function Editor:prerender()
    local colors = self.page.context.theme.Colors
    self.page.context.theme.DrawRoundedSurface(self, 0, 0, self.width, self.height, {
        fill = colors.Panel,
        border = colors.Border,
        radius = self.page.context.theme.Metrics.Radius,
    })
end

function Editor:render()
    local page = self.page
    local row = page.selectedRow
    local colors = page.context.theme.Colors
    self:drawText(page:text("VehicleManage_Editor"), 16, 16, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
    if row == nil then
        self:drawText(page:text("VehicleManage_SelectFirst"), 16,
            page.context.theme.Metrics.ModalHeaderHeight,
            colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        return
    end
    if row.kind == "service" and self.itemIcon ~= nil and self.height >= self.previewY + 48 then
        self:drawTextureScaledAspect(self.itemIcon, 16, self.previewY, 48, 48, 1, 1, 1, 1)
    end
    self:drawText(tostring(row.displayName or ""), 16, self.infoY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
    self:drawText(tostring(row.typeLabel or ""), 16,
        self.infoY + page.context.theme.Metrics.SmallFontHeight + 4,
        colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
    if row.kind == "vehicle" then
        local columnGap = 12
        local columnWidth = math.max(1, math.floor((self.width - 32 - columnGap) / 2))
        local stats = {
            { label = page:text("Vehicle_Seats"), value = row.seats, column = 0 },
            { label = page:text("Vehicle_EngineForce"), value = row.engineForce, column = 1 },
        }
        for _, stat in ipairs(stats) do
            local statX = 16 + stat.column * (columnWidth + columnGap)
            if self.statsY + self.statRowHeight <= self.priceLabelY then
                local value = stat.value ~= nil and tostring(stat.value) or "-"
                self:setStencilRect(statX, self.statsY, columnWidth, self.statRowHeight)
                self:drawText(tostring(stat.label or "") .. ": " .. value, statX, self.statsY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
                self:clearStencilRect()
            end
        end
        -- 储物容量输入行的左侧标签（输入框本体在 relayout 布局）
        if self.storageVisible == true then
            for index, spec in ipairs(STORAGE_FIELDS) do
                local rowY = self.storageTop + (index - 1) * self.storageRowHeight
                local labelY = page.context.theme.CenterTextY(rowY, self.storageEntryHeight, UIFont.Small)
                self:setStencilRect(16, rowY, self.storageLabelWidth, self.storageRowHeight)
                self:drawText(page:text(spec.labelKey), 16, labelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
                self:clearStencilRect()
            end
        end
    end
    self:drawText(page:text("VehicleManage_PriceLabel"), 16, self.priceLabelY, colors.Currency.r, colors.Currency.g, colors.Currency.b, 1, UIFont.Small)
end

function Editor:relayout()
    local Metrics = self.page.context.theme.Metrics
    local innerWidth = math.max(1, self.width - 32)
    local buttonHeight = math.min(Metrics.ControlHeight, math.max(1, self.height - 1))
    local buttonY = math.max(0, self.height - buttonHeight - 16)
    local entryHeight = Metrics.FormControlHeight
    local priceY = math.max(1, buttonY - entryHeight - 12)
    self.priceLabelY = math.max(1, priceY - Metrics.SmallFontHeight - 4)
    self.infoY = Metrics.ModalHeaderHeight
    self.previewY = self.infoY + Metrics.SmallFontHeight * 2 + 12
    self.statRowHeight = Metrics.SmallFontHeight + 4
    local isVehicle = self.page.selectedRow ~= nil and self.page.selectedRow.kind == "vehicle"
    -- 储物容量输入区：价格标签上方四行（左标签 + 输入框），空间不足时整体隐藏
    self.storageEntryHeight = entryHeight
    self.storageRowHeight = entryHeight + 6
    self.storageLabelWidth = 72
    self.storageTop = self.priceLabelY - 8 - self.storageRowHeight * #STORAGE_FIELDS
    self.storageVisible = isVehicle and self.storageTop >= self.previewY + 48
    for index, spec in ipairs(STORAGE_FIELDS) do
        local input = self.storageInputs[spec.key]
        local rowY = self.storageTop + (index - 1) * self.storageRowHeight
        input:setX(16 + self.storageLabelWidth + 8)
        input:setY(rowY)
        input:setWidth(math.max(1, innerWidth - self.storageLabelWidth - 8))
        input:setHeight(entryHeight)
        input:setVisible(self.storageVisible == true)
    end
    local statsBottom = self.storageVisible == true and self.storageTop or self.priceLabelY
    self.statsY = math.max(84, statsBottom - self.statRowHeight - 8)
    self.previewHeight = math.max(0, self.statsY - self.previewY - 8)
    local showPreview = self.previewHeight >= 40 and isVehicle
    self.preview:setX(16)
    self.preview:setY(self.previewY)
    self.preview:setWidth(innerWidth)
    self.preview:setHeight(math.max(1, self.previewHeight))
    self.preview:setVisible(showPreview)
    self.priceEntry:setX(16)
    self.priceEntry:setY(priceY)
    self.priceEntry:setWidth(innerWidth)
    self.priceEntry:setHeight(entryHeight)
    local gap = 10
    local buttonWidth = math.max(1, math.floor((innerWidth - gap) / 2))
    self.saveButton:setX(16)
    self.saveButton:setY(buttonY)
    self.saveButton:setWidth(buttonWidth)
    self.saveButton:setHeight(buttonHeight)
    self.disableButton:setX(16 + buttonWidth + gap)
    self.disableButton:setY(buttonY)
    self.disableButton:setWidth(buttonWidth)
    self.disableButton:setHeight(buttonHeight)
end

local Page = ISPanel:derive("YeseMarketPageVehicleManagement")

function Page:new(context)
    local o = ISPanel.new(self, 0, 0, 1, 1)
    o.context = context
    o.root = nil
    o.snapshot = {}
    o.sourceRows = {}
    o.filteredRows = {}
    o.listPage = 1
    o.listTotalPages = 1
    o.listTotal = 0
    o.vehicleSearchIds = nil
    o.searchDirty = false
    o.searchDirtyAt = 0
    o.selectedRow = nil
    o.categoryFilter = "all"
    o.statusFilter = "all"
    -- 批量选择状态：按 kind|id 记录，过滤/重建列表不清选择
    o.batchSelection = BatchSelect.New()
    o.batchBarVisible = false
    o.batchStatusText = ""
    o.batchPending = false
    o.batchChunks = nil
    o.batchChunkIndex = 0
    o.batchTotal = 0
    o.batchDone = 0
    o.batchSaved = 0
    o.batchFailedCount = 0
    o.batchStartedAt = nil
    o.batchObserverInstalled = false
    o.batchObserverOriginal = nil
    o.background = false
    o.border = false
    return o
end

function Page:rowIdentity(row)
    if type(row) ~= "table" then return "" end
    return tostring(row.kind or "") .. "|" .. tostring(row.id or "")
end

function Page:text(key, ...)
    return self.context.text(key, ...)
end

function Page:typeLabel(script, category)
    if category == "service" then return self:text("VehicleManage_ServiceType") end
    local mechanicType = scriptValue(script, "getMechanicType")
    if mechanicType ~= nil and getText ~= nil and category ~= "smashed" then
        local key = "IGUI_VehicleType_" .. tostring(math.floor(tonumber(mechanicType) or 1))
        local ok, value = pcall(function() return getText(key) end)
        if ok and value ~= nil and tostring(value) ~= "" and tostring(value) ~= key then return tostring(value) end
    end
    if CATEGORY_KEYS[category] ~= nil then return self:text(CATEGORY_KEYS[category]) end
    return self:text("Category_other")
end

function Page:serviceName(row)
    local fallback = tostring(row.item or row.id or "")
    if YeseMarket.ItemDisplayName ~= nil then
        local ok, value = pcall(function() return YeseMarket.ItemDisplayName(row.item, fallback) end)
        if ok and value ~= nil and tostring(value) ~= "" then return tostring(value) end
    end
    return fallback
end

function Page:updateListColumnLayout(width)
    width = math.max(1, math.floor(tonumber(width) or 1))
    if self.listColumnLayout ~= nil and self.listColumnWidth == width then return end
    local scrollBarWidth = tonumber(self.context.theme.Metrics.ScrollBarWidth) or 0
    self.listColumnLayout = self.context.primitives.ResolveTableColumns(width, LIST_COLUMN_SPECS, {
        leftInset = 6,
        rightInset = scrollBarWidth + 8,
        gap = 4,
        cellPadding = 6,
    })
    self.listColumnWidth = width
end

function Page:configuredVehicleMap()
    local result = {}
    for _, row in ipairs(self.snapshot.vehicles or {}) do
        local id = tostring(row and (row.script or row.id) or "")
        if id ~= "" then result[id] = row end
    end
    return result
end

function Page:enumerateRows()
    local serverPage = type(YeseMarket.VehicleCatalogPage) == "table" and YeseMarket.VehicleCatalogPage or nil
    if serverPage ~= nil and serverPage.pageReady == true then
        if type(serverPage.searchIds) == "table" then
            self.vehicleSearchIds = serverPage.searchIds
        end
        local rows = {}
        for _, received in ipairs(serverPage.pageRows or {}) do
            local row = received
            if row.kind == "service" then
                row.displayName = self:serviceName(row)
                row.typeLabel = self:text("VehicleManage_ServiceType")
                row.texture = itemTexture(row.item)
            else
                row.typeLabel = self:text(CATEGORY_KEYS[row.category] or CATEGORY_KEYS.standard)
                local manager = getScriptManager and getScriptManager() or nil
                if manager ~= nil and manager.getVehicle ~= nil then
                    local ok, script = pcall(function() return manager:getVehicle(row.id) end)
                    if ok then
                        row.script = script
                        row.displayName = localizedVehicleName(script, row.id)
                        local details = vehicleDetails(self, script)
                        for key, value in pairs(details) do row[key] = value end
                    end
                end
            end
            table.insert(rows, row)
        end
        self.sourceRows = rows
        self.listPage = math.max(1, math.floor(tonumber(serverPage.page) or 1))
        self.listTotalPages = math.max(1, math.floor(tonumber(serverPage.totalPages) or 1))
        self.listTotal = math.max(0, math.floor(tonumber(serverPage.total) or 0))
        return
    end
    self.sourceRows = {}
end

function Page:matches(row, query)
    if self.categoryFilter ~= "all" and row.category ~= self.categoryFilter then return false end
    if self.statusFilter == "listed" and row.enabled ~= true then return false end
    if self.statusFilter == "unlisted" and row.enabled == true then return false end
    if query == "" then return true end
    return string.find(string.lower(tostring(row.displayName or "")), query, 1, true) ~= nil
end

function Page:filterRows()
    local query = string.lower(tostring(self.searchEntry:getText() or ""))
    self.filteredRows = {}
    self.list:clear()
    self.list.smoothScrollTargetY = 0
    self.list.smoothScrollY = 0
    self.list:setYScroll(0)
    for _, row in ipairs(self.sourceRows) do
        if self:matches(row, query) then
            table.insert(self.filteredRows, row)
            self.list:addItem(row.displayName, row)
        end
    end
    self:clearSelection()
    if self.pagePrevButton ~= nil then self.pagePrevButton:setEnable((self.listPage or 1) > 1) end
    if self.pageNextButton ~= nil then self.pageNextButton:setEnable((self.listPage or 1) < (self.listTotalPages or 1)) end
end

function Page:requestCatalogPage(resetPage)
    if resetPage == true then self.listPage = 1 end
    local query = tostring(self.searchEntry and self.searchEntry:getText() or "")
    return self.context.actions.Send("RequestVehicleCatalogPage", {
        page = math.max(1, math.floor(tonumber(self.listPage) or 1)),
        pageSize = 50,
        query = string.lower(query),
        category = tostring(self.categoryFilter or "all"),
        status = tostring(self.statusFilter or "all"),
        localizedVehicleIds = YeseMarket.LocalizedVehicleSearchIds(self.vehicleSearchIds, query),
        includeSearchIds = self.vehicleSearchIds == nil,
    })
end

function Page:goToListPage(page)
    page = math.max(1, math.min(math.max(1, self.listTotalPages), math.floor(tonumber(page) or 1)))
    if page == self.listPage then return end
    self.listPage = page
    self:requestCatalogPage(false)
end

function Page:clearSelection()
    self.selectedRow = nil
    if self.list ~= nil then self.list.selected = 0 end
    if self.editor ~= nil then
        self.editor:setRow(nil)
        self.editor.priceEntry:setText("")
        self:updateEditorState()
        self.editor:relayout()
    end
end

function Page:updateEditorState()
    if self.editor == nil then return end
    local row = self.selectedRow
    local price = math.floor(tonumber(self.editor.priceEntry:getText()) or 0)
    self.editor.priceEntry:setVisible(true)
    self.editor.priceEntry:setEditable(row ~= nil)
    self.editor.saveButton:setVisible(true)
    self.editor.saveButton:setEnable(row ~= nil and price > 0)
    self.editor.disableButton:setEnable(row ~= nil and row.enabled == true)
    self.editor.disableButton:setVisible(row ~= nil and row.enabled == true)
    self.editor.saveButton:setTitle(self:text(row ~= nil and row.enabled == true and "VehicleManage_Save" or "VehicleManage_Add"))
    local isVehicle = row ~= nil and row.kind == "vehicle"
    for _, spec in ipairs(STORAGE_FIELDS) do
        self.editor.storageInputs[spec.key]:setEditable(isVehicle)
    end
end

function Page:onFiltersChanged()
    self.categoryFilter = selectedData(self.categoryCombo, "all")
    self.statusFilter = selectedData(self.statusCombo, "all")
    self:requestCatalogPage(true)
end

function Page:onSearchChanged()
    self.searchDirty = true
    self.searchDirtyAt = nowMilliseconds()
end

function Page:onListSelected(row)
    if type(row) ~= "table" then return end
    local mouseX = tonumber(self.list:getMouseX()) or -1
    local mouseY = tonumber(self.list:getMouseY()) or -1
    if BatchSelect.HitTest(row, mouseX, mouseY) then
        -- 点复选框只切换勾选，不打开编辑器；新勾选清掉上一批的汇总文字
        BatchSelect.Toggle(self.batchSelection, self:rowIdentity(row))
        self.batchStatusText = nil
        self:updateBatchBar()
        return
    end
    self.selectedRow = row
    self.editor:setRow(row)
    self.editor.priceEntry:setText(row.base > 0 and tostring(row.base) or "")
    self:updateEditorState()
    self.editor:relayout()
end

function Page:onSave()
    local row = self.selectedRow
    local price = math.floor(tonumber(self.editor.priceEntry:getText()) or 0)
    if row == nil or price <= 0 then return end
    local payload = {
        kind = row.kind,
        id = row.id,
        enabled = true,
        price = price,
    }
    if row.kind == "vehicle" then
        -- 手动录入的储物容量随保存整体下发（空串 = 清除该项）
        local storage = {}
        for _, spec in ipairs(STORAGE_FIELDS) do
            storage[spec.key] = tostring(self.editor.storageInputs[spec.key]:getText() or "")
        end
        payload.storage = storage
    end
    self.context.actions.Send("SetVehicleCatalogEntry", payload)
    self:clearSelection()
end

function Page:onDisable()
    local row = self.selectedRow
    if row == nil or row.enabled ~= true then return end
    self.context.actions.Send("SetVehicleCatalogEntry", {
        kind = row.kind,
        id = row.id,
        enabled = false,
        price = math.max(1, math.floor(tonumber(row.base) or 1)),
    })
    self:clearSelection()
end

-- 批量操作条：有勾选时显示，布局随之下移；触发整体重排
function Page:updateBatchBar()
    if self.batchSelectAllButton == nil then return end
    local count = BatchSelect.Count(self.batchSelection)
    self.batchBarVisible = count > 0
    local pending = self.batchPending == true
    local controls = {
        self.batchSelectAllButton, self.batchClearButton, self.batchApplyButton,
        self.batchPriceEntry, self.batchEnableCombo,
    }
    for _, control in ipairs(controls) do
        if control ~= nil then control:setVisible(self.batchBarVisible) end
    end
    self.batchSelectAllButton:setEnable(not pending)
    self.batchClearButton:setEnable(not pending)
    self.batchApplyButton:setEnable(not pending and count > 0)
    self:relayout({ x = self.x, y = self.y, w = self.width, h = self.height })
end

function Page:batchSelectedRows()
    local rows = {}
    for _, row in ipairs(self.sourceRows or {}) do
        local identity = self:rowIdentity(row)
        if identity ~= "" and BatchSelect.IsChecked(self.batchSelection, identity) then
            table.insert(rows, row)
        end
    end
    return rows
end

function Page:batchSelectAllVisible()
    local page = self
    BatchSelect.SelectAllFromList(self.batchSelection, self.filteredRows, function(row)
        return page:rowIdentity(row)
    end)
    self:updateBatchBar()
end

function Page:batchApply()
    if self.batchPending == true then return end
    self.batchPriceEntry:setError(false)
    local patch = {}
    local rawPrice = tostring(self.batchPriceEntry:getText() or "")
    if rawPrice ~= "" then
        local maximumPrice = (YeseMarket.Const and YeseMarket.Const.MAX_VEHICLE_PRICE) or 999999
        local price = tonumber(rawPrice)
        if price == nil or price ~= math.floor(price) or price < 1 or price > maximumPrice then
            self.batchPriceEntry:setError(true)
            return
        end
        patch.price = math.floor(price)
    end
    local enabledOption = selectedData(self.batchEnableCombo, "keep")
    if enabledOption == "on" or enabledOption == "off" then
        patch.enabled = enabledOption == "on"
    end
    if patch.price == nil and patch.enabled == nil then
        -- 全部"保持不变"时不发送
        self.batchStatusText = self:text("VehicleManage_BatchNoChanges")
        return
    end
    local entries = {}
    for _, row in ipairs(self:batchSelectedRows()) do
        local entry = { kind = row.kind, id = row.id }
        if patch.price ~= nil then entry.price = patch.price end
        if patch.enabled ~= nil then entry.enabled = patch.enabled end
        table.insert(entries, entry)
    end
    if #entries <= 0 then return end
    -- 单次批量上限 50 条，超出提示减少选择，不发送
    if #entries > BATCH_CHUNK_SIZE then
        self.batchStatusText = self:text("VehicleManage_BatchTooMany", tostring(BATCH_CHUNK_SIZE))
        self:updateBatchBar()
        return
    end
    self:batchSendChunks(entries)
end

-- 每条命令最多 50 条分片发送，回包驱动下一片
function Page:batchSendChunks(entries)
    local chunks = {}
    for index = 1, #entries, BATCH_CHUNK_SIZE do
        local chunk = {}
        for cursor = index, math.min(index + BATCH_CHUNK_SIZE - 1, #entries) do
            table.insert(chunk, entries[cursor])
        end
        table.insert(chunks, chunk)
    end
    self.batchPending = true
    self.batchChunks = chunks
    self.batchChunkIndex = 0
    self.batchTotal = #entries
    self.batchDone = 0
    self.batchSaved = 0
    self.batchFailedCount = 0
    self:batchSendNextChunk()
end

function Page:batchSendNextChunk()
    self.batchChunkIndex = self.batchChunkIndex + 1
    local chunk = self.batchChunks and self.batchChunks[self.batchChunkIndex] or nil
    if chunk == nil then
        self:batchFinish()
        return
    end
    self.batchStartedAt = nowMilliseconds()
    local sent = self.context.actions.Send("BatchSetVehicleCatalogEntries", { entries = chunk })
    if sent ~= true then
        -- 发送失败：整片记为失败并直接收尾
        self.batchFailedCount = self.batchFailedCount + #chunk
        self:batchFinish()
        return
    end
    self.batchStatusText = self:text("VehicleManage_BatchApplying", tostring(self.batchDone), tostring(self.batchTotal))
    self:updateBatchBar()
end

function Page:onBatchChunkResult(args)
    if self.batchPending ~= true then return end
    local params = type(args) == "table" and type(args.params) == "table" and args.params or {}
    local chunk = self.batchChunks and self.batchChunks[self.batchChunkIndex] or {}
    self.batchDone = math.min(self.batchTotal, self.batchDone + #chunk)
    self.batchSaved = self.batchSaved + math.max(0, math.floor(tonumber(params[1]) or 0))
    self.batchFailedCount = self.batchFailedCount + math.max(0, math.floor(tonumber(params[2]) or 0))
    if self.batchChunks ~= nil and self.batchChunkIndex < #self.batchChunks then
        self:batchSendNextChunk()
    else
        self:batchFinish()
    end
end

-- 批量收尾清理：重置批量字段并清空勾选（正常完成与超时共用）
function Page:batchResetControls()
    self.batchPending = false
    self.batchChunks = nil
    self.batchStartedAt = nil
    self.batchPriceEntry:setText("")
    self.batchPriceEntry:setError(false)
    self.batchEnableCombo:selectData("keep")
    BatchSelect.Clear(self.batchSelection)
end

function Page:batchFinish()
    self.batchStatusText = self:text("VehicleManage_BatchSummary",
        tostring(self.batchSaved), tostring(self.batchFailedCount))
    -- 与导入导出一致：批量结果通过电台频道通知本人（状态栏文字可能被截断）
    if YeseMarket.ShowRadioNotice then
        YeseMarket.ShowRadioNotice(self.context.player, self.batchStatusText)
    end
    self:batchResetControls()
    self:updateBatchBar()
end

-- 批量回包观察：注册到全局分发表（event_handlers 收到 Message 时转发），
-- 不再包装 HandleServerCommand，避免链式 wrapper 失效导致回执丢失。页面失活时注销。
function Page:installBatchResponseObserver()
    YeseMarket.BatchResultObservers = YeseMarket.BatchResultObservers or {}
    local owner = self
    YeseMarket.BatchResultObservers["VehicleCatalogBatchResult"] = function(args)
        if owner.active == true then
            owner:onBatchChunkResult(args)
        end
    end
end

function Page:removeBatchResponseObserver()
    if YeseMarket.BatchResultObservers then
        YeseMarket.BatchResultObservers["VehicleCatalogBatchResult"] = nil
    end
end

function Page:onExport()
    self.context.actions.Send("ExportVehiclePool", {})
end

function Page:onImportMerge()
    self.context.actions.Send("ImportVehiclePool", { mode = "merge" })
end

function Page:closeReplaceModal()
    if self.replaceModal ~= nil then self.context.modalLayer.Close(self.replaceModal) end
    self.replaceModal = nil
end

function Page:onImportReplace()
    self:closeReplaceModal()
    local core = getCore and getCore() or nil
    local screenWidth = core and core:getScreenWidth() or 1024
    local screenHeight = core and core:getScreenHeight() or 720
    local width = 440
    local Metrics = self.context.theme.Metrics
    local bodyY = Metrics.ModalHeaderHeight + 14
    local buttonY = bodyY + Metrics.SmallFontHeight + 28
    local height = math.min(screenHeight - 40, math.max(190, buttonY + Metrics.ControlHeight + 18))
    local modal = prepare(self.context.primitives.CreateModal(
        math.max(0, math.floor((screenWidth - width) / 2)),
        math.max(0, math.floor((screenHeight - height) / 2)),
        width,
        height,
        { title = self:text("VehicleManage_ImportReplace") }
    ))
    modal.ownerPage = self
    modal.bodyY = bodyY
    local page = self
    modal.render = function(panel)
        local body = page.context.primitives.FitText(page:text("VehicleManage_ConfirmReplace"), UIFont.Small, panel.width - 48)
        panel:drawText(body, 24, panel.bodyY, page.context.theme.Colors.TextMuted.r, page.context.theme.Colors.TextMuted.g, page.context.theme.Colors.TextMuted.b, 1, UIFont.Small)
    end
    local confirm = prepare(self.context.primitives.CreateButton(230, buttonY, 186, Metrics.ControlHeight, self:text("VehicleManage_ImportReplace"), self, function(target)
        target.context.actions.Send("ImportVehiclePool", { mode = "replace" })
        target:closeReplaceModal()
    end, "danger"))
    modal:addChild(confirm)
    local cancel = prepare(self.context.primitives.CreateButton(24, buttonY, 186, Metrics.ControlHeight, self:text("Cancel"), self, function(target) target:closeReplaceModal() end, "muted"))
    modal:addChild(cancel)
    self.replaceModal = modal
    self.context.modalLayer.Open(modal, self)
end

function Page:drawRow(y, entry, alt)
    local row = entry.item
    local colors = self.context.theme.Colors
    local primitives = self.context.primitives
    local selected = self.list.selected == entry.index
    self.context.theme.DrawRoundedSurface(self.list, 2, y + 2, math.max(1, self.list.width - 4), entry.height - 4, {
        fill = selected and colors.Selection or (alt and colors.PanelRaised or colors.Panel),
        border = selected and colors.Action or colors.BorderSoft,
        borderAlpha = selected and 0.78 or 0.2,
        radius = 6,
    })
    local layout = self.listColumnLayout
    if layout == nil then return y + entry.height end
    if not layout.valid then return y + entry.height end
    -- 复选框列：命中矩形记录在行上，点击只切换勾选、不打开编辑器
    local checkCell = layout.byKey.check
    if checkCell ~= nil then
        local checkBoxSize = 18
        local checkBoxX = primitives.TableContentX(checkCell, checkBoxSize, "center")
        local checkBoxY = primitives.TableContentY(y, entry.height, checkBoxSize)
        BatchSelect.DrawCheckbox(self.list, checkBoxX, checkBoxY, checkBoxSize,
            BatchSelect.IsChecked(self.batchSelection, self:rowIdentity(row)), true)
        BatchSelect.RecordHitRect(row, checkBoxX, checkBoxY, checkBoxSize)
    end
    local font = UIFont.Small
    local manager = getTextManager()
    local textHeight = manager:getFontHeight(font)
    local textY = primitives.TableContentY(y, entry.height, textHeight)
    local nameCell = layout.byKey.name
    local nameX = nameCell.contentLeft
    if row.texture ~= nil then
        local iconSize = 30
        self.list:drawTextureScaledAspect(row.texture, nameX, primitives.TableContentY(y, entry.height, iconSize), iconSize, iconSize, 1, 1, 1, 1)
        nameX = nameX + iconSize + 8
    end
    local nameWidth = math.max(0, nameCell.contentRight - nameX)
    local fittedName = primitives.FitText(row.displayName, font, nameWidth)
    primitives.SetRowTooltip(entry, row.displayName, fittedName)
    self.list:drawText(fittedName, nameX, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, font)

    local kindCell = layout.byKey.kind
    local kindText = primitives.FitText(row.typeLabel, font, kindCell.contentRight - kindCell.contentLeft)
    local kindX = primitives.TableContentX(kindCell, manager:MeasureStringX(font, kindText), "center")
    self.list:drawText(kindText, kindX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, font)

    local statusKey = row.enabled == true and "VehicleManage_StatusListed" or "VehicleManage_StatusUnlisted"
    local statusColor = row.enabled == true and colors.Success or colors.TextMuted
    local statusCell = layout.byKey.status
    local statusText = primitives.FitText(self:text(statusKey), font, statusCell.contentRight - statusCell.contentLeft)
    local statusX = primitives.TableContentX(statusCell, manager:MeasureStringX(font, statusText), "center")
    self.list:drawText(statusText, statusX, textY, statusColor.r, statusColor.g, statusColor.b, 1, font)

    local priceCell = layout.byKey.price
    if row.base > 0 then
        local iconSize = 18
        local iconGap = 4
        local priceText = primitives.FitText(row.base, font, math.max(0, priceCell.contentRight - priceCell.contentLeft - iconSize - iconGap))
        local priceWidth = iconSize + iconGap + manager:MeasureStringX(font, priceText)
        local priceX = primitives.TableContentX(priceCell, priceWidth, "center")
        primitives.DrawCurrencyValue(self.list, priceText, priceX, textY, { align = "left", color = colors.Currency, font = font, iconSize = iconSize, gap = iconGap })
    else
        local emptyText = "-"
        local emptyX = primitives.TableContentX(priceCell, manager:MeasureStringX(font, emptyText), "center")
        self.list:drawText(emptyText, emptyX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, font)
    end
    return y + entry.height
end

function Page:initialise()
    ISPanel.initialise(self)
    self.root = prepare(self.context.primitives.CreateCard(0, 0, 1, 1, { raised = false }))
    local page = self
    self.root.render = function(panel)
        local colors = page.context.theme.Colors
        page.context.theme.DrawPageHeading(panel,page:text("VehicleManage_Title"))
        page.context.theme.DrawPageNote(panel,page:text("VehicleManage_SearchHint"))
        if page.pageStatusRect ~= nil then
            local status = page:text("CatalogAdmin_PageStatus", page.listPage or 1, page.listTotalPages or 1, page.listTotal or 0)
            local fitted = page.context.primitives.FitText(status, UIFont.Small, page.pageStatusRect.w)
            panel:drawTextCentre(fitted, page.pageStatusRect.x + math.floor(page.pageStatusRect.w / 2),
                page.pageStatusRect.y, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
        -- 批量操作条：已选 N + 进度/汇总文字（控件本体在 relayout 布局）
        if page.batchBarVisible == true and page.batchBarRect ~= nil then
            page.context.theme.DrawRoundedSurface(panel, page.batchBarRect.x, page.batchBarRect.y,
                page.batchBarRect.w, page.batchBarRect.h, {
                    fill = colors.Panel,
                    alpha = 0.72,
                    border = colors.BorderSoft,
                    borderAlpha = 0.62,
                    radius = 6,
                })
            local countText = page:text("VehicleManage_BatchSelected", tostring(BatchSelect.Count(page.batchSelection)))
            panel:drawText(countText, page.batchBarRect.x + 8, page.batchBarRect.y + 9,
                colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
            if page.batchStatusRect ~= nil and tostring(page.batchStatusText or "") ~= "" then
                local fitted = page.context.primitives.FitText(page.batchStatusText, UIFont.Small, math.max(0, page.batchStatusRect.w))
                panel:drawText(fitted, page.batchStatusRect.x, page.batchStatusRect.y,
                    colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
    end
    self:addChild(self.root)
    local filters = function(target) target:onFiltersChanged() end
    self.searchEntry = prepare(self.context.primitives.CreateTextEntry(0, 0, 1, "", {}))
    self.searchEntry:setClearButton(true)
    self.searchEntry:setTooltip(self:text("VehicleManage_SearchHint"))
    self.searchEntry.target = self
    self.searchEntry.onTextChangeFunction = function(target) target:onSearchChanged() end
    self.root:addChild(self.searchEntry)
    self.categoryCombo = prepare(self.context.primitives.CreateComboBox(0, 0, 1, self, filters, {}))
    local categories = { "all", "standard", "commercial", "performance", "smashed", "burnt" }
    for _, category in ipairs(categories) do self.categoryCombo:addOptionWithData(self:text(CATEGORY_KEYS[category]), category) end
    self.root:addChild(self.categoryCombo)
    self.statusCombo = prepare(self.context.primitives.CreateComboBox(0, 0, 1, self, filters, {}))
    self.statusCombo:addOptionWithData(self:text("VehicleManage_StatusAll"), "all")
    self.statusCombo:addOptionWithData(self:text("VehicleManage_StatusListed"), "listed")
    self.statusCombo:addOptionWithData(self:text("VehicleManage_StatusUnlisted"), "unlisted")
    self.root:addChild(self.statusCombo)
    self.exportButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 32, self:text("VehicleManage_Export"), self, Page.onExport, "muted"))
    self.root:addChild(self.exportButton)
    self.mergeButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 32, self:text("VehicleManage_ImportMerge"), self, Page.onImportMerge, "muted"))
    self.root:addChild(self.mergeButton)
    self.replaceButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 32, self:text("VehicleManage_ImportReplace"), self, Page.onImportReplace, "danger"))
    self.root:addChild(self.replaceButton)
    -- 批量操作条控件：布局在 relayout 里按 batchBarVisible 决定位置与可见性
    self.batchSelectAllButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 34, self:text("VehicleManage_BatchSelectAll"), self, function(target) target:batchSelectAllVisible() end, "muted"))
    self.batchSelectAllButton:setVisible(false)
    self.root:addChild(self.batchSelectAllButton)
    self.batchClearButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 34, self:text("VehicleManage_BatchClear"), self, function(target)
        BatchSelect.Clear(target.batchSelection)
        target:updateBatchBar()
    end, "muted"))
    self.batchClearButton:setVisible(false)
    self.root:addChild(self.batchClearButton)
    self.batchApplyButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 34, self:text("VehicleManage_BatchApply"), self, function(target) target:batchApply() end, "primary"))
    self.batchApplyButton:setVisible(false)
    self.root:addChild(self.batchApplyButton)
    self.batchPriceEntry = prepare(self.context.primitives.CreateTextEntry(0, 0, 1, "", {}))
    self.batchPriceEntry:setOnlyNumbers(true)
    self.batchPriceEntry:setTooltip(self:text("VehicleManage_PriceLabel"))
    self.batchPriceEntry:setVisible(false)
    self.root:addChild(self.batchPriceEntry)
    local function onBatchFieldChanged() end
    self.batchEnableCombo = prepare(self.context.primitives.CreateComboBox(0, 0, 1, self, onBatchFieldChanged, {}))
    self.batchEnableCombo:addOptionWithData(self:text("VehicleManage_BatchKeep"), "keep")
    self.batchEnableCombo:addOptionWithData(self:text("VehicleManage_BatchList"), "on")
    self.batchEnableCombo:addOptionWithData(self:text("VehicleManage_BatchDelist"), "off")
    -- 悬停提示走 ThemedComboBox 自带的 ISToolTip（ISComboBox 无 setTooltip，直接赋 tooltip 字段）
    self.batchEnableCombo.tooltip = self:text("VehicleManage_BatchEnableTip")
    self.batchEnableCombo:setVisible(false)
    self.root:addChild(self.batchEnableCombo)
    self.header = prepare(Header:new(0, 0, 1, self.context.theme.Metrics.TableHeaderHeight, self))
    self.root:addChild(self.header)
    self.list = prepare(self.context.primitives.CreateList(0, 0, 1, 1))
    self.list.itemheight = self.context.theme.Metrics.InteractiveRowHeight
    self.list.doDrawItem = function(list, y, entry, alt) return page:drawRow(y, entry, alt) end
    self.list:setOnMouseDownFunction(self, Page.onListSelected)
    self.context.primitives.AttachVerticalScroll(self.list, {})
    local originalListRender = self.list.render
    self.list.render = function(list)
        originalListRender(list)
        if #page.filteredRows == 0 then
            local colors = page.context.theme.Colors
            list:drawTextCentre(page:text("VehicleManage_Empty"), math.floor(list.width / 2), 24, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
    end
    self.root:addChild(self.list)
    self.pagePrevButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 32, self:text("CatalogAdmin_PagePrev"), self, function(target)
        target:goToListPage((target.listPage or 1) - 1)
    end, "muted"))
    self.root:addChild(self.pagePrevButton)
    self.pageNextButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 32, self:text("CatalogAdmin_PageNext"), self, function(target)
        target:goToListPage((target.listPage or 1) + 1)
    end, "muted"))
    self.root:addChild(self.pageNextButton)
    self.editor = Editor:new(0, 0, 1, 1, self)
    self.editor:initialise()
    self.root:addChild(self.editor)
    self:updateEditorState()
end

function Page:activate()
    self.active = true
    self:setVisible(true)
    self.root:setVisible(true)
    self:installBatchResponseObserver()
    self:updateBatchBar()
    self:refresh({ full = true })
    self:requestCatalogPage(true)
end

function Page:deactivate()
    self.active = false
    self:closeReplaceModal()
    self:removeBatchResponseObserver()
    self.batchPending = false
    self.batchChunks = nil
    self.batchStartedAt = nil
    self:clearSelection()
    self.root:setVisible(false)
    self:setVisible(false)
end

function Page:prerender()
    ISPanel.prerender(self)
    -- 批量分片超时：终止本次批量并提示，收尾清理与正常完成一致
    if self.batchPending == true and self.batchStartedAt ~= nil
            and nowMilliseconds() - self.batchStartedAt >= BATCH_TIMEOUT_MS then
        self.batchStatusText = self:text("VehicleManage_RequestTimeout")
        if YeseMarket.ShowRadioNotice then
            YeseMarket.ShowRadioNotice(self.context.player, self.batchStatusText)
        end
        self:batchResetControls()
        self:updateBatchBar()
    end
end

function Page:update()
    if self.active ~= true then return end
    if self.searchDirty == true and nowMilliseconds() - self.searchDirtyAt >= 250 then
        self.searchDirty = false
        self:requestCatalogPage(true)
    end
end

function Page:refresh(domains)
    domains = domains or { full = true }
    if domains.full == true or domains.shared == true or domains.vehicles == true or domains.vehicleManage == true then
        self.snapshot = self.context.store.Snapshot(self.context.player)
        self:enumerateRows()
        self:filterRows()
    end
end

function Page:relayout(rect)
    rect = rect or { x = 0, y = 0, w = 1, h = 1 }
    self:setX(math.floor(tonumber(rect.x) or 0))
    self:setY(math.floor(tonumber(rect.y) or 0))
    self:setWidth(math.max(1, math.floor(tonumber(rect.w or rect.width) or 1)))
    self:setHeight(math.max(1, math.floor(tonumber(rect.h or rect.height) or 1)))
    self.root:setX(0)
    self.root:setY(0)
    self.root:setWidth(self.width)
    self.root:setHeight(self.height)
    local gap = 10
    local Metrics = self.context.theme.Metrics
    local titleHeight = Metrics.PageTitleHeight
    local toolbarHeight = Metrics.FormControlHeight
    local editorWidth = math.min(360, math.max(220, math.floor(self.width * 0.34)))
    editorWidth = math.min(editorWidth, math.max(1, self.width - 280))
    local listWidth = math.max(1, self.width - editorWidth - gap * 3)
    local editorX = gap * 2 + listWidth
    local toolbarAvailable = math.max(3, listWidth - gap * 3)
    local searchWidth = math.max(1, math.floor(toolbarAvailable * 0.36))
    local categoryWidth = math.max(1, math.floor(toolbarAvailable * 0.32))
    local statusWidth = math.max(1, toolbarAvailable - searchWidth - categoryWidth)
    self.searchEntry:setX(gap)
    self.searchEntry:setY(titleHeight + gap)
    self.searchEntry:setWidth(searchWidth)
    self.categoryCombo:setX(gap + searchWidth + gap)
    self.categoryCombo:setY(titleHeight + gap)
    self.categoryCombo:setWidth(categoryWidth)
    self.statusCombo:setX(self.categoryCombo.x + categoryWidth + gap)
    self.statusCombo:setY(titleHeight + gap)
    self.statusCombo:setWidth(statusWidth)
    local pagerWidth = 76
    local pagerGap = 8
    local pagerTextWidth = math.min(156, math.max(92, math.floor(listWidth * 0.22)))
    local nextX = math.max(gap, listWidth - pagerWidth)
    local prevX = math.max(gap, nextX - pagerGap - pagerWidth)
    local pagerTextX = math.max(gap, prevX - pagerGap - pagerTextWidth)
    self.pageStatusRect = {
        x = pagerTextX,
        y = self.context.theme.CenterTextY(6, toolbarHeight, UIFont.Small),
        w = math.max(0, prevX - pagerGap - pagerTextX),
    }
    self.pagePrevButton:setX(prevX)
    self.pagePrevButton:setY(6)
    self.pagePrevButton:setWidth(pagerWidth)
    self.pagePrevButton:setHeight(toolbarHeight)
    self.pageNextButton:setX(nextX)
    self.pageNextButton:setY(6)
    self.pageNextButton:setWidth(pagerWidth)
    self.pageNextButton:setHeight(toolbarHeight)
    self.pagePrevButton:setEnable((self.listPage or 1) > 1)
    self.pageNextButton:setEnable((self.listPage or 1) < (self.listTotalPages or 1))
    local transferY = self.height - toolbarHeight - gap
    -- 批量操作条（有勾选时显示）把表头与列表整体下移
    local batchBarHeight = self.batchBarVisible == true and (toolbarHeight + 8) or 0
    local headerY = titleHeight + gap + toolbarHeight + gap + batchBarHeight
    local batchBarTop = titleHeight + gap + toolbarHeight + gap
    self.batchBarRect = { x = gap, y = batchBarTop, w = listWidth, h = toolbarHeight }
    self.batchStatusRect = nil
    if self.batchBarVisible == true and self.batchSelectAllButton ~= nil then
        local countTextWidth = 68
        local selectAllWidth = 118
        local clearWidth = 96
        local priceWidth = 120
        local applyWidth = 90
        local selectAllX = gap + countTextWidth + 8
        local clearX = selectAllX + selectAllWidth + 8
        local priceX = clearX + clearWidth + 8
        local enableX = priceX + priceWidth + 8
        local applyX = gap + math.max(0, listWidth - applyWidth)
        -- 宽度不足时压缩启用下拉框，保证右侧应用按钮不被遮挡
        local enableWidth = math.max(64, applyX - 8 - enableX)
        self.batchSelectAllButton:setX(selectAllX); self.batchSelectAllButton:setY(batchBarTop); self.batchSelectAllButton:setWidth(selectAllWidth); self.batchSelectAllButton:setHeight(toolbarHeight)
        self.batchClearButton:setX(clearX); self.batchClearButton:setY(batchBarTop); self.batchClearButton:setWidth(clearWidth); self.batchClearButton:setHeight(toolbarHeight)
        self.batchPriceEntry:setX(priceX); self.batchPriceEntry:setY(batchBarTop); self.batchPriceEntry:setWidth(priceWidth); self.batchPriceEntry:setHeight(toolbarHeight)
        self.batchEnableCombo:setX(enableX); self.batchEnableCombo:setY(batchBarTop); self.batchEnableCombo:setWidth(enableWidth); self.batchEnableCombo:setHeight(toolbarHeight)
        self.batchApplyButton:setX(applyX); self.batchApplyButton:setY(batchBarTop); self.batchApplyButton:setWidth(applyWidth); self.batchApplyButton:setHeight(toolbarHeight)
        self.batchStatusRect = {
            x = enableX + enableWidth + 12,
            y = self.context.theme.CenterTextY(batchBarTop, toolbarHeight, UIFont.Small),
            w = math.max(0, applyX - (enableX + enableWidth + 12) - 8),
        }
    end
    self.header:setHeight(Metrics.TableHeaderHeight)
    local listTop = headerY + Metrics.TableHeaderHeight + 4
    local showTransfers = transferY > listTop + 8
    self.exportButton:setVisible(showTransfers)
    self.mergeButton:setVisible(showTransfers)
    self.replaceButton:setVisible(showTransfers)
    local transferWidth = math.max(1, math.floor((listWidth - gap * 2) / 3))
    self.exportButton:setX(gap)
    self.exportButton:setY(transferY)
    self.exportButton:setWidth(transferWidth)
    self.exportButton:setHeight(toolbarHeight)
    self.mergeButton:setX(gap + transferWidth + gap)
    self.mergeButton:setY(transferY)
    self.mergeButton:setWidth(transferWidth)
    self.mergeButton:setHeight(toolbarHeight)
    self.replaceButton:setX(gap + (transferWidth + gap) * 2)
    self.replaceButton:setY(transferY)
    self.replaceButton:setWidth(transferWidth)
    self.replaceButton:setHeight(toolbarHeight)
    local listBottom = showTransfers and (transferY - gap) or (self.height - gap)
    local showList = listBottom > listTop
    self.header:setVisible(showList)
    self.list:setVisible(showList)
    self.header:setX(gap)
    self.header:setY(headerY)
    self.header:setWidth(listWidth)
    self.list:setX(gap)
    self.list:setY(listTop)
    self.list:setWidth(listWidth)
    self.list:setHeight(math.max(1, listBottom - listTop))
    self:updateListColumnLayout(listWidth)
    self.editor:setX(editorX)
    self.editor:setY(titleHeight + gap)
    self.editor:setWidth(editorWidth)
    self.editor:setHeight(math.max(1, self.height - titleHeight - gap * 2))
    self.editor:relayout()
end

function Page:destroy()
    self:closeReplaceModal()
    if self.root ~= nil then self.root:setVisible(false) end
    self.sourceRows = {}
    self.filteredRows = {}
    self:clearSelection()
end

local function createPage(context)
    local page = Page:new(context)
    page:initialise()
    return page
end

YeseMarket.UIPageRegistry.Register("vehicleManage", createPage)

return Page
