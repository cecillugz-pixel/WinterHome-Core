local WHSkin = require "VCM/VCM_WinterHomeSkin"
require "VCMVehiclePreview"

local padTop = WHSkin.headerInset(WHSkin.uiScale(1280,864))

local function formatRecordDateTime(timestamp)
    if type(timestamp) ~= "number" then return "-" end
    return VCM.formatBeijingTime(timestamp)
end

local function formatCondition(record)
    if not record or type(record.LastConditionPercent) ~= "number" then
        return getText("IGUI_VCM_User_Manager_StatusUnavailable")
    end
    return string.format("%.1f%%", record.LastConditionPercent)
end

local function formatFuel(record)
    if not record or type(record.LastFuelAmount) ~= "number" or type(record.LastFuelCapacity) ~= "number"
        or type(record.LastFuelPercent) ~= "number" then
        return getText("IGUI_VCM_User_Manager_StatusUnavailable")
    end
    return getText("IGUI_VCM_Common_FuelFormat", string.format("%.1f", record.LastFuelAmount),
        string.format("%.1f", record.LastFuelCapacity), string.format("%.1f", record.LastFuelPercent))
end

local function formatLocation(record)
    if not record or type(record.LastLocationX) ~= "number" or type(record.LastLocationY) ~= "number" then return "-" end
    return string.format("%d, %d, %d", record.LastLocationX, record.LastLocationY, tonumber(record.LastLocationZ) or 0)
end

local function getVehicleDisplayName(record)
    if not record or not record.CarModel then return "-" end
    local displayName = tostring(record.CarModel)
    local index = string.find(displayName, "%.")
    if index then
        displayName = getTextOrNull("IGUI_VehicleName" .. string.sub(displayName, index + 1)) or displayName
    end
    return displayName
end

local function dropLastUTF8Character(text)
    local length = string.len(text)
    if length == 0 then return text end
    local index = length
    while index > 1 do
        local byte = string.byte(text, index)
        if not byte or byte < 128 or byte >= 192 then break end
        index = index - 1
    end
    return string.sub(text, 1, index - 1)
end

local function truncateText(text, font, maxWidth)
    text = tostring(text or "")
    if maxWidth <= 0 then return "" end
    if getTextManager():MeasureStringX(font, text) <= maxWidth then return text end
    local suffix = "..."
    local suffixWidth = getTextManager():MeasureStringX(font, suffix)
    while string.len(text) > 0 and getTextManager():MeasureStringX(font, text) + suffixWidth > maxWidth do
        text = dropLastUTF8Character(text)
    end
    return text .. suffix
end

local function drawCentered(ui, text, x, y, width, font, r, g, b, a)
    local textWidth = getTextManager():MeasureStringX(font, text)
    ui:drawText(text, x + math.max(0, (width - textWidth) / 2), y, r, g, b, a, font)
end

local function hasAdminCapability()
    local player = getPlayer()
    return VCM.isFullAdmin(player)
end

local function addFocusLink(previous, current)
    if previous then
        previous.nextFocus = current
        current.prevFocus = previous
    end
    return current
end

VCM.UI.AdminManagerMain = ISCollapsableWindow:derive("VCM.UI.AdminManagerMain")

function VCM.UI.AdminManagerMain:initialise()
    ISCollapsableWindow.initialise(self)
end

function VCM.UI.AdminManagerMain:getSelectedEntry()
    local selected = self.listData and self.listData.items[self.listData.selected] or nil
    return selected and selected.item or nil
end

function VCM.UI.AdminManagerMain:listDataOnMouseDown(x, y)
    if #self.items == 0 then return end
    local row = self:rowAt(x, y)
    if row > #self.items then row = #self.items end
    if row < 1 then return end
    if row ~= self.selected then getSoundManager():playUISound("UISelectListItem") end
    self.selected = row
    self.parent:listOnSelectionChange()
end

function VCM.UI.AdminManagerMain:listDataOnJoypadDirUp()
    ISScrollingListBox.onJoypadDirUp(self)
    self.parent:listOnSelectionChange()
end

function VCM.UI.AdminManagerMain:listDataOnJoypadDirDown()
    ISScrollingListBox.onJoypadDirDown(self)
    self.parent:listOnSelectionChange()
end


function VCM.UI.AdminManagerMain:setVehiclePreview(entry)
    local record = entry and VCM.dbByVehicleID and VCM.dbByVehicleID[entry.vehicleID] or nil
    local vehicleID = record and entry.vehicleID or nil
    local script = record and (record.CarModel or "") or ""
    self.selectedEntry = record and entry or nil
    self.detailRecord = record
    VCM.setVehiclePreviewModel(self, vehicleID, script)
end

function VCM.UI.AdminManagerMain:listOnSelectionChange()
    local entry = self:getSelectedEntry()
    self:setVehiclePreview(entry)

    local canAdmin = entry ~= nil and hasAdminCapability()
    self.btnModifyPermissions:setEnable(canAdmin)
    self.btnDelete:setEnable(canAdmin)
    self.btnViewSafehouse:setEnable(canAdmin and SafeHouse.hasSafehouse(entry.OwnerPlayerID) ~= nil)
    self.btnViewFaction:setEnable(canAdmin and Faction.getPlayerFaction(entry.OwnerPlayerID) ~= nil)

    if self.panelModify and (not entry or self.panelModify.vehicleID ~= entry.vehicleID) then
        self.panelModify:close()
        self.panelModify = nil
    end
end

function VCM.UI.AdminManagerMain:drawData(y, item, alt)
    if y + self:getYScroll() + self.itemheight < 0 or y + self:getYScroll() >= self.height then
        return y + self.itemheight
    end

    local entry = item.item
    local scale = self.parent and self.parent.layout and self.parent.layout.scale or WHSkin.uiScale(1280,864)
    local selected = self.selected == item.index
    if selected then
        WHSkin.Journal.button(self,1,y+1,self.width-2,self.itemheight-2,false,false,false,true)
    elseif alt then
        self:drawRect(1,y+1,self.width-2,self.itemheight-2,.15,.52,.43,.29)
    end

    local columns = self.columns
    local starts = { columns[1].size, columns[2].size, columns[3].size, columns[4].size, columns[5].size }
    local ends = { columns[2].size, columns[3].size, columns[4].size, columns[5].size, self.width }
    local values = { entry.OwnerPlayerID, tostring(entry.vehicleID), entry.carFullName, entry.ClaimDateTime, entry.Location }
    local pad = math.floor(8 * scale)
    local textY = y + math.max(1, math.floor((self.itemheight - getTextManager():getFontHeight(self.font)) / 2)) - 1
    local clipY = math.max(0, y + self:getYScroll())
    local clipY2 = math.min(self.height, y + self:getYScroll() + self.itemheight)

    for index = 1, 5 do
        if index > 1 then
            self.javaObject:DrawTextureScaledColor(nil, starts[index], y, 1, self.itemheight, self.borderColor.r, self.borderColor.g, self.borderColor.b, self.borderColor.a)
        end
        self:setStencilRect(starts[index], clipY, ends[index] - starts[index], clipY2 - clipY)
        local text = truncateText(values[index], self.font, ends[index] - starts[index] - pad * 2)
        self:drawText(text,starts[index]+pad,textY,selected and .20 or .87,selected and .16 or .84,selected and .12 or .79,1,self.font)
        self:clearStencilRect()
    end
    self:drawRect(1,y+self.itemheight-1,self.width-2,1,.33,.52,.46,.34)
    return y + self.itemheight
end

function VCM.UI.AdminManagerMain:filterStringCompare(mainText, compareText)
    local needle = string.lower(tostring(compareText or ""))
    if needle == "" then return true end
    return string.find(string.lower(tostring(mainText or "")), needle, 1, true) ~= nil
end

function VCM.UI.AdminManagerMain:onFilterChange()
    local manager = self.target or self.parent
    if manager and manager.applyFilters then manager:applyFilters() end
end

function VCM.UI.AdminManagerMain:clearFilters(btn)
    self.textFilterUsername:setText("")
    self.textFilterVehicleName:setText("")
    self:applyFilters()
end

function VCM.UI.AdminManagerMain:buildData()
    local data = {}
    if VCM.dbByVehicleID then
        for vehicleID, record in pairs(VCM.dbByVehicleID) do
            if record and record.OwnerPlayerID then
                table.insert(data, {
                    OwnerPlayerID = tostring(record.OwnerPlayerID),
                    carFullName = getVehicleDisplayName(record),
                    vehicleID = vehicleID,
                    Location = formatLocation(record),
                    ClaimDateTime = formatRecordDateTime(record.ClaimDateTime)
                })
            end
        end
    end

    table.sort(data, function(a, b)
        local ownerA = string.lower(a.OwnerPlayerID)
        local ownerB = string.lower(b.OwnerPlayerID)
        if ownerA == ownerB then
            local nameA = string.lower(a.carFullName)
            local nameB = string.lower(b.carFullName)
            if nameA == nameB then return tostring(a.vehicleID) < tostring(b.vehicleID) end
            return nameA < nameB
        end
        return ownerA < ownerB
    end)
    self.varData = data
end

function VCM.UI.AdminManagerMain:applyFilters(preferredVehicleID)
    if not self.listData then return end
    local selectedEntry = self:getSelectedEntry()
    preferredVehicleID = preferredVehicleID or (selectedEntry and selectedEntry.vehicleID or nil)
    self.listData:clear()

    local usernameFilter = self.textFilterUsername and self.textFilterUsername:getInternalText() or ""
    local vehicleFilter = self.textFilterVehicleName and self.textFilterVehicleName:getInternalText() or ""
    local selectedIndex = 0
    for _, entry in ipairs(self.varData) do
        local ownerMatches = self:filterStringCompare(entry.OwnerPlayerID, usernameFilter)
        local vehicleMatches = self:filterStringCompare(entry.carFullName, vehicleFilter)
            or self:filterStringCompare(tostring(entry.vehicleID), vehicleFilter)
        if ownerMatches and vehicleMatches then
            self.listData:addItem(entry.OwnerPlayerID, entry)
            if entry.vehicleID == preferredVehicleID then selectedIndex = #self.listData.items end
        end
    end

    self.resultCount = #self.listData.items
    if self.resultCount > 0 then
        self.listData.selected = selectedIndex > 0 and selectedIndex or 1
    else
        self.listData.selected = 0
    end
    self:listOnSelectionChange()
end

function VCM.UI.AdminManagerMain:reloadData(preferredVehicleID)
    self:buildData()
    self:applyFilters(preferredVehicleID)
end

function VCM.UI.AdminManagerMain:refreshSelectedVehicleState(vehicleID)
    local entry = self:getSelectedEntry()
    if entry and entry.vehicleID == vehicleID then
        local record = VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID]
        if record then entry.Location = formatLocation(record) end
        self:listOnSelectionChange()
    end
end

function VCM.UI.AdminManagerMain:createActionButton(internal, title, tooltip, x, y, width, height, destructive)
    local button = ISButton:new(x, y, width, height, title, self, VCM.UI.AdminManagerMain.btnOnClick)
    button.internal = internal
    if destructive then
        button.borderColor = { r = 0.66, g = 0.31, b = 0.28, a = 1 }
        button.backgroundColor = { r = 0.28, g = 0.10, b = 0.09, a = 1 }
        button.backgroundColorMouseOver = { r = 0.42, g = 0.15, b = 0.12, a = 1 }
    else
        button.borderColor = { r = 0.43, g = 0.52, b = 0.40, a = 1 }
        button.backgroundColor = { r = 0.12, g = 0.18, b = 0.12, a = 1 }
        button.backgroundColorMouseOver = { r = 0.19, g = 0.28, b = 0.18, a = 1 }
    end
    button:initialise()
    button:instantiate()
    button:setEnable(false)
    button:setTooltip(tooltip)
    button.joypadParent = self
    WHSkin.button(button,destructive and "danger" or "action")
    self:addChild(button)
    self.focusTail = addFocusLink(self.focusTail, button)
    return button
end

function VCM.UI.AdminManagerMain:createChildren()
    ISCollapsableWindow.createChildren(self)
    WHSkin.attachWindow(self)
    padTop = WHSkin.headerInset(WHSkin.uiScale(1280,864))

    local scale = math.min(WHSkin.uiScale(1280,864), math.max(0.80, (self.height - WHSkin.headerInset()) / 387))
    local margin = math.floor(9 * scale)
    local gap = math.floor(7 * scale)
    local filterY = padTop + math.floor(6 * scale)
    local filterHeight = math.floor(38 * scale)
    local entryY = filterY + math.floor(15 * scale)
    local entryHeight = math.floor(21 * scale)
    local clearWidth = math.floor(80 * scale)
    local ownerWidth = math.floor(217 * scale)
    local vehicleWidth = math.floor(200 * scale)
    local filterGap = math.floor(10 * scale)
    local fieldStartX = margin + math.floor(4 * scale)
    local fieldSpace = self.width - fieldStartX - margin - clearWidth - filterGap * 2
    if ownerWidth + vehicleWidth > fieldSpace then
        local shrink = fieldSpace / (ownerWidth + vehicleWidth)
        ownerWidth = math.floor(ownerWidth * shrink)
        vehicleWidth = math.floor(vehicleWidth * shrink)
    end

    self.textFilterUsername = ISTextEntryBox:new("", fieldStartX, entryY, ownerWidth, entryHeight)
    self.textFilterUsername.font = UIFont.NewSmall
    self.textFilterUsername:initialise()
    self.textFilterUsername:instantiate()
    self.textFilterUsername.onTextChange = self.onFilterChange
    self.textFilterUsername.target = self
    self.textFilterUsername:setClearButton(true)
    self.textFilterUsername.joypadParent = self
    WHSkin.field(self.textFilterUsername)
    self:addChild(self.textFilterUsername)
    self.focusTail = addFocusLink(self.focusTail, self.textFilterUsername)

    local vehicleFilterX = self.textFilterUsername:getRight() + filterGap
    self.textFilterVehicleName = ISTextEntryBox:new("", vehicleFilterX, entryY, vehicleWidth, entryHeight)
    self.textFilterVehicleName.font = UIFont.NewSmall
    self.textFilterVehicleName:initialise()
    self.textFilterVehicleName:instantiate()
    self.textFilterVehicleName.onTextChange = self.onFilterChange
    self.textFilterVehicleName.target = self
    self.textFilterVehicleName:setClearButton(true)
    self.textFilterVehicleName.joypadParent = self
    WHSkin.field(self.textFilterVehicleName)
    self:addChild(self.textFilterVehicleName)
    self.focusTail = addFocusLink(self.focusTail, self.textFilterVehicleName)

    self.btnClearFilter = ISButton:new(self.textFilterVehicleName:getRight() + filterGap, entryY, clearWidth, entryHeight, getText("IGUI_VCM_Admin_Manager_btnClearFilter"), self, VCM.UI.AdminManagerMain.clearFilters)
    self.btnClearFilter.internal = "btnClearFilter"
    self.btnClearFilter.borderColor = { r = 0.42, g = 0.42, b = 0.42, a = 1 }
    self.btnClearFilter.backgroundColor = { r = 0.12, g = 0.12, b = 0.12, a = 1 }
    self.btnClearFilter.backgroundColorMouseOver = { r = 0.20, g = 0.20, b = 0.20, a = 1 }
    self.btnClearFilter:initialise()
    self.btnClearFilter:instantiate()
    self.btnClearFilter.joypadParent = self
    WHSkin.button(self.btnClearFilter)
    self:addChild(self.btnClearFilter)
    self.focusTail = addFocusLink(self.focusTail, self.btnClearFilter)

    local bodyY = filterY + filterHeight + gap
    local bodyHeight = self.height - bodyY - margin
    local usableWidth = self.width - margin * 2 - gap
    local tableRatio = 0.571
    local tableWidth = math.floor(usableWidth * tableRatio)
    local detailX = margin + tableWidth + gap
    local detailWidth = self.width - margin - detailX
    self.layout = {
        margin = margin,
        gap = gap,
        filterY = filterY,
        filterHeight = filterHeight,
        bodyY = bodyY,
        bodyHeight = bodyHeight,
        tableX = margin,
        tableWidth = tableWidth,
        detailX = detailX,
        detailWidth = detailWidth,
        tableFooterHeight = math.floor(22 * scale),
        scale = scale
    }

    -- ISScrollingListBox draws column headers one item-height above the widget.
    -- Reserve that row explicitly so the header begins at bodyY instead of
    -- overlapping the filter controls above it.
    local tableRowHeight = math.max(getTextManager():getFontHeight(UIFont.Small) + math.floor(10 * scale), math.floor(25 * scale))
    self.layout.tableHeaderHeight = tableRowHeight
    self.listData = ISScrollingListBox:new(margin, bodyY + tableRowHeight, tableWidth, bodyHeight - self.layout.tableFooterHeight - tableRowHeight)
    self.listData:initialise()
    self.listData:instantiate()
    self.listData.joypadParent = self
    self.listData.doDrawItem = self.drawData
    self.listData.onMouseDown = self.listDataOnMouseDown
    self.listData.onJoypadDirUp = self.listDataOnJoypadDirUp
    self.listData.onJoypadDirDown = self.listDataOnJoypadDirDown
    self.listData.drawBorder = true
    self.listData.itemheight = tableRowHeight
    self.listData:addColumn(getText("IGUI_VCM_Admin_Manager_listUsername"), 0)
    self.listData:addColumn(getText("IGUI_VCM_Admin_Manager_listVehicleID"), math.floor(tableWidth * 0.17))
    self.listData:addColumn(getText("IGUI_VCM_Admin_Manager_listCarName"), math.floor(tableWidth * 0.35))
    self.listData:addColumn(getText("IGUI_VCM_Admin_Manager_listClaimedDate"), math.floor(tableWidth * 0.57))
    self.listData:addColumn(getText("IGUI_VCM_Admin_Manager_listLocation"), math.floor(tableWidth * 0.79))
    self.listData:setFont(UIFont.Small, 3)
    WHSkin.list(self.listData)
    self:addChild(self.listData)
    self.focusTail = addFocusLink(self.focusTail, self.listData)

    local headerHeight = math.floor(24 * scale)
    local actionButtonHeight = math.floor(25 * scale)
    local actionGap = math.floor(5 * scale)
    local actionY = bodyY + bodyHeight - actionButtonHeight * 2 - actionGap - math.floor(2 * scale)
    local desiredInfoHeight = (getTextManager():getFontHeight(UIFont.NewSmall) + math.floor(2 * scale)) * 4 + math.floor(6 * scale)
    local availablePreviewHeight = actionY - gap - desiredInfoHeight - (bodyY + headerHeight) - gap
    local previewHeight = math.max(math.floor(70 * scale), math.min(math.floor(115 * scale), availablePreviewHeight))
    self.layout.headerHeight = headerHeight
    self.layout.previewY = bodyY + headerHeight
    self.layout.previewHeight = previewHeight
    self.vehiclePreview = VCM.createVehiclePreview(self, detailX + 1,
        self.layout.previewY, detailWidth - 2, previewHeight)

    local actionX = detailX
    local actionWidth = detailWidth
    local halfActionWidth = math.floor((actionWidth - actionGap) / 2)
    self.layout.infoY = self.layout.previewY + previewHeight + math.max(1, math.floor(1 * scale))
    self.layout.actionY = actionY
    self.layout.infoHeight = actionY - gap - self.layout.infoY

    self.btnViewSafehouse = self:createActionButton("btnViewSafehouse", getText("IGUI_VCM_Admin_Manager_btnViewSafehouse"), getText("IGUI_VCM_Admin_Manager_btnViewSafehouse_Tooltip"), actionX, actionY, halfActionWidth, actionButtonHeight, false)
    self.btnViewFaction = self:createActionButton("btnViewFaction", getText("IGUI_VCM_Admin_Manager_btnViewFaction"), getText("IGUI_VCM_Admin_Manager_btnViewFaction_Tooltip"), actionX + halfActionWidth + actionGap, actionY, halfActionWidth, actionButtonHeight, false)
    self.btnModifyPermissions = self:createActionButton("btnModifyPermissions", getText("IGUI_VCM_Admin_Manager_btnModifyPermissions"), getText("IGUI_VCM_Admin_Manager_btnModifyPermissions_Tooltip"), actionX, actionY + actionButtonHeight + actionGap, halfActionWidth, actionButtonHeight, false)
    self.btnDelete = self:createActionButton("btnDelete", getText("IGUI_VCM_Admin_Manager_btnDelete"), getText("IGUI_VCM_Admin_Manager_btnDelete_Tooltip"), actionX + halfActionWidth + actionGap, actionY + actionButtonHeight + actionGap, halfActionWidth, actionButtonHeight, true)

    self:reloadData()
end

function VCM.UI.AdminManagerMain:btnOnClick(btn)
    local entry = self:getSelectedEntry()
    if not entry or not hasAdminCapability() then return end

    if self.panelModify then
        self.panelModify:close()
        self.panelModify = nil
    end
    if self.modDialog then
        self.modDialog:close()
        self.modDialog:removeFromUIManager()
        self.modDialog = nil
    end

    if btn.internal == "btnViewSafehouse" then
        local safehouse = SafeHouse.hasSafehouse(entry.OwnerPlayerID)
        if not safehouse then return end
        local safehouseUI = ISSafehouseUI:new(getCore():getScreenWidth() / 2 - 250, getCore():getScreenHeight() / 2 - 225, 500, 450, safehouse, getPlayer())
        safehouseUI:initialise()
        safehouseUI:addToUIManager()
    elseif btn.internal == "btnViewFaction" then
        local faction = Faction.getPlayerFaction(entry.OwnerPlayerID)
        if not faction then return end
        local factionUI = ISFactionUI:new(getCore():getScreenWidth() / 2 - 250, getCore():getScreenHeight() / 2 - 225, 500, 450, faction, getPlayer())
        factionUI:initialise()
        factionUI:addToUIManager()
    elseif btn.internal == "btnModifyPermissions" then
        local scale = WHSkin.uiScale(1280,864)
        local screenWidth = getCore():getScreenWidth()
        local screenHeight = getCore():getScreenHeight()
        local preferredWidth = math.floor(540 * scale)
        local preferredHeight = math.floor(390 * scale)
        if VCM.UI.getUserPermissionPanelSize then
            preferredWidth, preferredHeight = VCM.UI.getUserPermissionPanelSize()
        end
        local width = math.min(preferredWidth, screenWidth - 30)
        local height = math.min(preferredHeight, screenHeight - 30)
        self.panelModify = VCM.UI.UserPermissionPanel:new((screenWidth - width) / 2, (screenHeight - height) / 2, width, height, entry.vehicleID)
        self.panelModify:initialise()
        self.panelModify:addToUIManager()
        self.panelModify:setVisible(true)
    elseif btn.internal == "btnDelete" then
        self.pendingDelete = entry
        local scale = WHSkin.uiScale(1280,864)
        local dialogWidth = math.min(math.floor(400 * scale), getCore():getScreenWidth() - 30)
        local dialogHeight = math.floor(150 * scale)
        local message = getText("IGUI_VCM_Admin_Manager_ReleaseDetails",
            getText("IGUI_VCM_Admin_Manager_ConfirmRelease"), entry.carFullName, entry.OwnerPlayerID)
        self.modDialog = ISModalDialog:new((getCore():getScreenWidth() - dialogWidth) / 2, (getCore():getScreenHeight() - dialogHeight) / 2, dialogWidth, dialogHeight, message, true, self, VCM.UI.AdminManagerMain.btnUnclaim_onConfirmClick, getPlayer():getPlayerNum(), nil)
        self.modDialog:initialise()
        WHSkin.modal(self.modDialog)
        self.modDialog:addToUIManager()
    end
end

function VCM.UI.AdminManagerMain:btnUnclaim_onConfirmClick(btn, _, _)
    if btn.internal == "NO" then
        self.pendingDelete = nil
        self.modDialog = nil
        return
    end

    local entry = self.pendingDelete
    self.pendingDelete = nil
    self.modDialog = nil
    if not entry then return end
	sendClientCommand(getPlayer(), "VCM", "unclaimVehicle", { VehicleID = entry.vehicleID })
	-- Wait for the server's release broadcast before removing the row.
end

function VCM.UI.AdminManagerMain:close()
    if self.panelModify then
        self.panelModify:close()
        self.panelModify = nil
    end
    if self.modDialog then
        self.modDialog:close()
        self.modDialog:removeFromUIManager()
        self.modDialog = nil
    end
    if VCM.UI.AdminInstance == self then VCM.UI.AdminInstance = nil end
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
end

function VCM.UI.AdminManagerMain:prerender()
    ISCollapsableWindow.prerender(self)
    WHSkin.chrome(self)
    if not self.layout then return end
    local l = self.layout
    local tableFooterY = l.bodyY + l.bodyHeight - l.tableFooterHeight
    WHSkin.surface(self,l.tableX,l.bodyY,l.tableWidth,l.bodyHeight)
    WHSkin.surface(self,l.margin,l.filterY,self.width-l.margin*2,l.filterHeight)
    WHSkin.surface(self,l.detailX,l.bodyY,l.detailWidth,l.headerHeight+l.previewHeight)
    WHSkin.surface(self,l.detailX,l.infoY,l.detailWidth,l.infoHeight)
    self:drawRect(l.detailX + math.floor(l.detailWidth / 2), l.infoY, 1, l.infoHeight, 0.55, 0.23, 0.23, 0.23)
    for row = 1, 3 do
        local rowY = l.infoY + math.floor(l.infoHeight * row / 4)
        self:drawRect(l.detailX, rowY, l.detailWidth, 1, 0.55, 0.23, 0.23, 0.23)
    end
end

function VCM.UI.AdminManagerMain:render()
    ISCollapsableWindow.render(self)
    if not self.layout then return end
    local l = self.layout
    local scale = l.scale
    local fontHeight = getTextManager():getFontHeight(UIFont.NewSmall)
    local filterLabelY = l.filterY + math.floor(5 * scale)
    self:drawText(getText("IGUI_VCM_Admin_Manager_FilterOwner"), self.textFilterUsername.x, filterLabelY, 0.62, 0.66, 0.62, 1, UIFont.Small)
    self:drawText(getText("IGUI_VCM_Admin_Manager_FilterVehicle"), self.textFilterVehicleName.x, filterLabelY, 0.62, 0.66, 0.62, 1, UIFont.Small)
    local countText = getText("IGUI_VCM_Admin_Manager_ResultCountValue", tostring(self.resultCount or 0))
    local countWidth = getTextManager():MeasureStringX(UIFont.NewSmall, countText)
    self:drawText(countText, self.width - l.margin - math.floor(8 * scale) - countWidth, filterLabelY, 0.86, 0.74, 0.54, 1, UIFont.NewSmall)

    local totalText = getText("IGUI_VCM_Admin_Manager_TotalRecords", tostring(self.resultCount or 0))
    local totalY = l.bodyY + l.bodyHeight - l.tableFooterHeight
        + math.max(1, math.floor((l.tableFooterHeight - getTextManager():getFontHeight(UIFont.Small)) / 2))
    self:drawText(totalText, l.tableX + math.floor(7 * scale), totalY, 0.67, 0.71, 0.66, 1, UIFont.Small)

    local sectionY = l.bodyY + math.max(2, (l.headerHeight - fontHeight) / 2)
    local previewTitle = getText("IGUI_VCM_Admin_Manager_SelectedVehicle")
    local previewTitleX = l.detailX + math.floor(8 * scale)
    self:drawText(previewTitle, previewTitleX, sectionY, 0.86, 0.74, 0.54, 1, UIFont.NewSmall)
    local previewTitleWidth = getTextManager():MeasureStringX(UIFont.NewSmall, previewTitle)
    local hintMaxWidth = l.detailWidth - math.floor(23 * scale) - previewTitleWidth
    local hint = truncateText(getText("IGUI_VCM_User_Manager_PreviewHint"), UIFont.Small, hintMaxWidth)
    local hintWidth = getTextManager():MeasureStringX(UIFont.Small, hint)
    if hintMaxWidth > 0 then
        self:drawText(hint, l.detailX + l.detailWidth - math.floor(7 * scale) - hintWidth, sectionY + 1, 0.48, 0.52, 0.48, 1, UIFont.Small)
    end

    if self.previewUnavailable then
        drawCentered(self, getText("IGUI_VCM_PreviewUnavailable"), l.detailX,
            l.previewY + l.previewHeight / 2, l.detailWidth, UIFont.Small, 0.62, 0.62, 0.62, 1)
    end

    local record = self.detailRecord
    local entry = self.selectedEntry
    if not record or not entry then
        drawCentered(self, getText("IGUI_VCM_User_Manager_NoSelection"), l.detailX, l.infoY + math.max(10, l.infoHeight / 2 - fontHeight), l.detailWidth, UIFont.NewSmall, 0.58, 0.58, 0.58, 1)
        return
    end

    local innerPad = math.floor(8 * scale)
    local colGap = math.floor(8 * scale)
    local totalWidth = l.detailWidth - innerPad * 2
    local colWidth = math.floor((totalWidth - colGap) / 2)
    local leftX = l.detailX + innerPad
    local rightX = leftX + colWidth + colGap
    local startY = l.infoY + math.floor(6 * scale)
    local rowHeight = math.max(fontHeight + 1, math.floor((l.infoHeight - math.floor(9 * scale)) / 4))
    local labelColor = WHSkin.Ink.TextMuted
    local valueColor = WHSkin.Ink.Text
    local labelWidth = math.floor(colWidth * 0.40)

    local function drawPair(label, value, x, row)
        local y = startY + rowHeight * row
        self:drawText(truncateText(label .. ":", UIFont.Small, labelWidth), x, y, labelColor.r, labelColor.g, labelColor.b, 1, UIFont.Small)
        self:drawText(truncateText(value, UIFont.NewSmall, colWidth - labelWidth), x + labelWidth, y - 1, valueColor.r, valueColor.g, valueColor.b, 1, UIFont.NewSmall)
    end

    drawPair(getText("IGUI_VCM_Admin_Manager_listCarName"), entry.carFullName, leftX, 0)
    drawPair(getText("IGUI_VCM_Admin_Manager_listUsername"), entry.OwnerPlayerID, leftX, 1)
    drawPair(getText("IGUI_VCM_Admin_Manager_listVehicleID"), tostring(entry.vehicleID), leftX, 2)
    drawPair(getText("IGUI_VCM_Admin_Manager_listClaimedDate"), formatRecordDateTime(record.ClaimDateTime), leftX, 3)
    drawPair(getText("IGUI_VCM_Admin_Manager_listLocation"), formatLocation(record), rightX, 0)
    drawPair(getText("IGUI_VCM_User_Manager_lblVehicleCondition"), formatCondition(record), rightX, 1)
    drawPair(getText("IGUI_VCM_User_Manager_lblVehicleFuel"), formatFuel(record), rightX, 2)

    local enabled = getText("IGUI_VCM_Common_Enabled")
    local disabled = getText("IGUI_VCM_Common_Disabled")
    local factionValue = record.AllowFactionAccess and enabled or disabled
    local safehouseValue = record.AllowSafehouseAccess and enabled or disabled
    drawPair(getText("IGUI_VCM_Admin_Manager_GroupSharing"), getText("IGUI_VCM_Admin_Manager_GroupSharingValue", factionValue, safehouseValue), rightX, 3)
end

function VCM.UI.AdminManagerMain:new(x, y, width, height)
    local originalHeight=height
    height=math.min(getCore():getScreenHeight()-30,height+WHSkin.headerInset(WHSkin.uiScale(1280,864)))
    y=math.max(15,y-(height-originalHeight)/2)
    local o = ISCollapsableWindow:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.showBackground = true
    o.backgroundColor = { r = 0.07, g = 0.075, b = 0.07, a = 0.98 }
    o.showBorder = true
    o.borderColor = { r = 0.35, g = 0.35, b = 0.35, a = 1 }
    o.title = "" -- Branded title is rendered by WHSkin.chrome; avoid vanilla duplicate.
    o.width = width
    o.height = height
    o.visibleTarget = o
    o.moveWithMouse = true
    o.pin = true
    o.varData = {}
    o.resultCount = 0
    o.focusTail = nil
    o:setResizable(false)
    o:setDrawFrame(false)
    return o
end
