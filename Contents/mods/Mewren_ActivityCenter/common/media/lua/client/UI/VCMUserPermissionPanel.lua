local WHSkin = require "VCM/VCM_WinterHomeSkin"
local padTop = WHSkin.headerInset(WHSkin.uiScale(520,520))

local GROUP_PERMISSIONS = {
    { field = "AllowFactionAccess", label = "IGUI_VCM_User_Permissions_lblAllowFactionAccess" },
    { field = "AllowSafehouseAccess", label = "IGUI_VCM_User_Permissions_lblAllowSafehouseAccess" }
}

local ACCESS_PERMISSIONS = {
    { field = "AllowDrive", label = "IGUI_VCM_User_Permissions_lblAllowDrive" },
    { field = "AllowPassenger", label = "IGUI_VCM_User_Permissions_lblAllowPassenger" }
}

local MAINTENANCE_PERMISSIONS = {
    { field = "AllowSiphonFuel", label = "IGUI_VCM_User_Permissions_lblAllowSiphonFuel" },
    { field = "AllowUninstallParts", label = "IGUI_VCM_User_Permissions_lblAllowUninstallParts" },
    { field = "AllowTakeEngineParts", label = "IGUI_VCM_User_Permissions_lblAllowTakeEngineParts" },
    { field = "AllowInflatTires", label = "IGUI_VCM_User_Permissions_lblAllowInflatTires" },
    { field = "AllowDeflatTires", label = "IGUI_VCM_User_Permissions_lblAllowDeflatTires" }
}

local TOWING_PERMISSIONS = {
    { field = "AllowAttachVehicle", label = "IGUI_VCM_User_Permissions_lblAllowAttachVehicle" },
    { field = "AllowDetechVehicle", label = "IGUI_VCM_User_Permissions_lblAllowDetechVehicle" }
}

local ALL_PERMISSIONS = {}
for _, permission in ipairs(GROUP_PERMISSIONS) do table.insert(ALL_PERMISSIONS, permission) end
for _, permission in ipairs(ACCESS_PERMISSIONS) do table.insert(ALL_PERMISSIONS, permission) end
for _, permission in ipairs(MAINTENANCE_PERMISSIONS) do table.insert(ALL_PERMISSIONS, permission) end
for _, permission in ipairs(TOWING_PERMISSIONS) do table.insert(ALL_PERMISSIONS, permission) end

local function getPermissionMetrics(scale)
    local margin = math.floor(20 * scale)
    local gap = math.floor(10 * scale)
    local topInset = math.floor(10 * scale)
    local summaryHeight = math.floor(46 * scale)
    local sectionHeaderHeight = math.floor(38 * scale)
    local tickSize = math.floor(46 * scale)
    local rowPitch = tickSize + math.floor(10 * scale)
    local groupHeight = sectionHeaderHeight + tickSize + math.floor(10 * scale)
    local categoryHeight = sectionHeaderHeight + rowPitch * (#MAINTENANCE_PERMISSIONS - 1) + tickSize + math.floor(10 * scale)
    local towingHeight = groupHeight
    local buttonHeight = math.floor(52 * scale)
    local hintHeight = math.floor(30 * scale)
    local summaryY = WHSkin.headerInset(scale) + topInset
    local requiredHeight = summaryY + summaryHeight + gap + groupHeight + gap + sectionHeaderHeight
        + categoryHeight + gap + towingHeight + gap + hintHeight + gap + buttonHeight + margin

    return {
        margin = margin,
        gap = gap,
        summaryY = summaryY,
        summaryHeight = summaryHeight,
        sectionHeaderHeight = sectionHeaderHeight,
        tickSize = tickSize,
        rowPitch = rowPitch,
        groupHeight = groupHeight,
        categoryHeight = categoryHeight,
        towingHeight = towingHeight,
        buttonHeight = buttonHeight,
        hintHeight = hintHeight,
        requiredHeight = requiredHeight,
        scale = scale
    }
end

function VCM.UI.getUserPermissionPanelSize()
    local baseWidth = 960
    local scale = WHSkin.uiScale(baseWidth, 844)
    local metrics = getPermissionMetrics(scale)
    return math.floor(baseWidth * scale), math.ceil(metrics.requiredHeight)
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

local function addFocusLink(previous, current)
    if not current then return previous end
    if previous then
        previous.nextFocus = current
        current.prevFocus = previous
    end
    return current
end

VCM.UI.UserPermissionPanel = ISCollapsableWindow:derive("VCM.UI.UserPermissionPanel")

function VCM.UI.UserPermissionPanel:initialise()
    ISCollapsableWindow.initialise(self)
end

function VCM.UI.UserPermissionPanel:close()
    if VCM.UI.UserInstance and VCM.UI.UserInstance.panelModify == self then
        VCM.UI.UserInstance.panelModify = nil
    end
    if VCM.UI.AdminInstance and VCM.UI.AdminInstance.panelModify == self then
        VCM.UI.AdminInstance.panelModify = nil
    end
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
end

function VCM.UI.UserPermissionPanel:btnCancel_onClick(btn)
    self:close()
end

function VCM.UI.UserPermissionPanel:btnConfirm_onClick(btn)
    local record = VCM.dbByVehicleID and VCM.dbByVehicleID[self.vehicleID] or nil
    if not record or not VCM.canManageVehiclePermissions(getPlayer(), self.vehicleID) then
        self:close()
        return
    end

    local update = { VehicleID = self.vehicleID }
    local changed = 0
    for _, permission in ipairs(ALL_PERMISSIONS) do
        local box = self.permissionBoxes[permission.field]
        local newValue = box and box:isSelected(1) == true or false
        local oldValue = record[permission.field] == true
        if newValue ~= oldValue then
            update[permission.field] = newValue
            changed = changed + 1
        end
    end

    if changed > 0 then
        sendClientCommand(getPlayer(), "VCM", "updateSpecifyVehicleUserPermission", update)
    end
    self:close()
end

function VCM.UI.UserPermissionPanel:addPermissionBox(permission, x, y, width, height)
    local box = ISTickBox:new(x, y, width, height, "", self, nil)
    box.internal = permission.field
    local scale = self.layout and self.layout.scale or 1
    local fullLabel = getText(permission.label)
    box.textGap = math.max(4, math.floor(6 * scale))
    box:initialise()
    box:instantiate()
    box:addOption(fullLabel)
    box.itemHgt = height
    box:setHeight(height)
    box.tooltip = fullLabel
    box:setSelected(1, self.record and self.record[permission.field] == true)
    -- ISTickBox has no setEnable() method in Build 42.20.4; its native
    -- interaction gate is the public `enable` field.
    box.enable = self.isEditable
    box.joypadParent = self
    WHSkin.check(box, fullLabel)
    self:addChild(box)
    self.permissionBoxes[permission.field] = box
    self.focusTail = addFocusLink(self.focusTail, box)
    return box
end

function VCM.UI.UserPermissionPanel:addPermissionGroup(list, x, y, width, rowPitch)
    local tickSize = self.layout and self.layout.tickSize or rowPitch
    for index, permission in ipairs(list) do
        self:addPermissionBox(permission, x, y + (index - 1) * rowPitch, width, tickSize)
    end
end

function VCM.UI.UserPermissionPanel:createChildren()
    ISCollapsableWindow.createChildren(self)
    padTop = WHSkin.headerInset(WHSkin.uiScale(960,844))

    self.record = VCM.dbByVehicleID and VCM.dbByVehicleID[self.vehicleID] or nil
    self.isEditable = self.record ~= nil and VCM.canManageVehiclePermissions(getPlayer(), self.vehicleID)

    local scale = self.whScale
    WHSkin.attachWindow(self)
    local metrics = getPermissionMetrics(scale)
    local margin = metrics.margin
    local gap = metrics.gap
    local summaryY = metrics.summaryY
    local summaryHeight = metrics.summaryHeight
    local groupY = summaryY + summaryHeight + gap
    local groupHeight = metrics.groupHeight
    local publicHeaderY = groupY + groupHeight + gap
    local publicHeaderHeight = metrics.sectionHeaderHeight
    local categoriesY = publicHeaderY + publicHeaderHeight
    local buttonHeight = metrics.buttonHeight
    local buttonY = self.height - margin - buttonHeight
    local tickSize = metrics.tickSize
    local rowPitch = metrics.rowPitch
    local categoryHeaderHeight = metrics.sectionHeaderHeight
    local towingHeight = metrics.towingHeight
    local categoryGap = gap
    local categoryHeight = metrics.categoryHeight
    local towingY = categoriesY + categoryHeight + categoryGap
    local innerWidth = self.width - margin * 2
    local columnWidth = math.floor((innerWidth - gap) / 2)

    self.layout = {
        margin = margin,
        gap = gap,
        summaryY = summaryY,
        summaryHeight = summaryHeight,
        groupY = groupY,
        groupHeight = groupHeight,
        publicHeaderY = publicHeaderY,
        publicHeaderHeight = publicHeaderHeight,
        categoriesY = categoriesY,
        categoryHeight = categoryHeight,
        towingY = towingY,
        towingHeight = towingHeight,
        columnWidth = columnWidth,
        tickSize = tickSize,
        rowPitch = rowPitch,
        categoryHeaderHeight = categoryHeaderHeight,
        buttonY = buttonY,
        buttonHeight = buttonHeight,
        scale = scale
    }

    local groupBoxY = groupY + metrics.sectionHeaderHeight
    self:addPermissionBox(GROUP_PERMISSIONS[1], margin + math.floor(7 * scale), groupBoxY, columnWidth - math.floor(14 * scale), tickSize)
    self:addPermissionBox(GROUP_PERMISSIONS[2], margin + columnWidth + gap + math.floor(7 * scale), groupBoxY, columnWidth - math.floor(14 * scale), tickSize)

    local categoryBoxY = categoriesY + categoryHeaderHeight
    self:addPermissionGroup(ACCESS_PERMISSIONS, margin + math.floor(7 * scale), categoryBoxY, columnWidth - math.floor(14 * scale), rowPitch)
    self:addPermissionGroup(MAINTENANCE_PERMISSIONS, margin + columnWidth + gap + math.floor(7 * scale), categoryBoxY, columnWidth - math.floor(14 * scale), rowPitch)

    local towingBoxY = towingY + metrics.sectionHeaderHeight
    self:addPermissionBox(TOWING_PERMISSIONS[1], margin + math.floor(7 * scale), towingBoxY, columnWidth - math.floor(14 * scale), tickSize)
    self:addPermissionBox(TOWING_PERMISSIONS[2], margin + columnWidth + gap + math.floor(7 * scale), towingBoxY, columnWidth - math.floor(14 * scale), tickSize)

    local buttonWidth = math.floor(150 * scale)
    self.btnCancel = ISButton:new(self.width - margin - buttonWidth * 2 - gap, buttonY, buttonWidth, buttonHeight, getText("UI_Cancel"), self, VCM.UI.UserPermissionPanel.btnCancel_onClick)
    self.btnCancel.internal = "btnCancel"
    self.btnCancel.borderColor = { r = 0.42, g = 0.42, b = 0.42, a = 1 }
    self.btnCancel.backgroundColor = { r = 0.12, g = 0.12, b = 0.12, a = 1 }
    self.btnCancel.backgroundColorMouseOver = { r = 0.20, g = 0.20, b = 0.20, a = 1 }
    self.btnCancel:initialise()
    self.btnCancel:instantiate()
    self.btnCancel.joypadParent = self
    WHSkin.button(self.btnCancel,"muted")
    self:addChild(self.btnCancel)
    self.focusTail = addFocusLink(self.focusTail, self.btnCancel)

    self.btnConfirm = ISButton:new(self.width - margin - buttonWidth, buttonY, buttonWidth, buttonHeight, getText("UI_Ok"), self, VCM.UI.UserPermissionPanel.btnConfirm_onClick)
    self.btnConfirm.internal = "btnConfirm"
    self.btnConfirm.borderColor = { r = 0.50, g = 0.67, b = 0.43, a = 1 }
    self.btnConfirm.backgroundColor = { r = 0.16, g = 0.25, b = 0.16, a = 1 }
    self.btnConfirm.backgroundColorMouseOver = { r = 0.22, g = 0.34, b = 0.21, a = 1 }
    self.btnConfirm:initialise()
    self.btnConfirm:instantiate()
    self.btnConfirm:setEnable(self.isEditable)
    self.btnConfirm.joypadParent = self
    WHSkin.button(self.btnConfirm,"action")
    self:addChild(self.btnConfirm)
    self.focusTail = addFocusLink(self.focusTail, self.btnConfirm)
end

function VCM.UI.UserPermissionPanel:prerender()
    ISCollapsableWindow.prerender(self)
    WHSkin.chrome(self)
    if not self.layout then return end
    local l = self.layout
    local leftX = l.margin
    local rightX = l.margin + l.columnWidth + l.gap

    WHSkin.surface(self,l.margin,l.summaryY,self.width-l.margin*2,l.summaryHeight)

    WHSkin.surface(self,l.margin,l.groupY,self.width-l.margin*2,l.groupHeight,"raised")
    WHSkin.Journal.rule(self,l.margin+6,l.groupY+l.groupHeight-5,self.width-l.margin*2-12,.64)

    WHSkin.surface(self,leftX,l.categoriesY,l.columnWidth,l.categoryHeight)
    WHSkin.surface(self,rightX,l.categoriesY,l.columnWidth,l.categoryHeight)
    WHSkin.surface(self,l.margin,l.towingY,self.width-l.margin*2,l.towingHeight)
end

function VCM.UI.UserPermissionPanel:render()
    ISCollapsableWindow.render(self)
    if not self.layout then return end
    local l = self.layout
    local scale = l.scale
    local textX = l.margin + math.floor(7 * scale)
    local record = self.record
    local vehicleName = getVehicleDisplayName(record)

    local function heading(text, x, y, width, color)
        local size = 25 * scale
        WHSkin.Journal.text(self, WHSkin.Journal.fit(text, UIFont.NewSmall, size, width),
            x, y + math.floor(5 * scale), UIFont.NewSmall, color or WHSkin.Ink.Action, size, false)
    end
    heading(vehicleName, textX, l.summaryY, self.width - l.margin * 2 - 14 * scale, WHSkin.Ink.Text)
    heading(getText("IGUI_VCM_User_Permissions_GroupSharingTitle"), textX, l.groupY, self.width - l.margin * 2 - 14 * scale)
    heading(getText("IGUI_VCM_User_Permissions_PublicTitle"), l.margin, l.publicHeaderY, self.width - l.margin * 2, WHSkin.Ink.Text)
    heading(getText("IGUI_VCM_User_Permissions_CategoryAccess"), textX, l.categoriesY, l.columnWidth - 14 * scale)
    heading(getText("IGUI_VCM_User_Permissions_CategoryMaintenance"), l.margin + l.columnWidth + l.gap + 7 * scale, l.categoriesY, l.columnWidth - 14 * scale)
    heading(getText("IGUI_VCM_User_Permissions_CategoryTowing"), textX, l.towingY, self.width - l.margin * 2 - 14 * scale)

    local statusText = self.isEditable and getText("IGUI_VCM_User_Permissions_EditableHint") or getText("IGUI_VCM_Vehicle_No_Permission")
    WHSkin.Journal.text(self, WHSkin.Journal.fit(statusText, UIFont.Small, 22 * scale, self.width - l.margin * 2),
        l.margin, l.buttonY - math.floor(40 * scale), UIFont.Small, WHSkin.Ink.TextMuted, 22 * scale, false)
end

function VCM.UI.UserPermissionPanel:new(x, y, width, height, vehicleID)
    local o = ISCollapsableWindow:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.showBackground = true
    o.backgroundColor = { r = 0.07, g = 0.075, b = 0.07, a = 0.99 }
    o.showBorder = true
    o.borderColor = { r = 0.36, g = 0.36, b = 0.36, a = 1 }
    o.title = "" -- Branded title is rendered by WHSkin.chrome; avoid vanilla duplicate.
    o.width = width
    o.height = height
    o.visibleTarget = o
    o.moveWithMouse = true
    o.pin = true
    o.vehicleID = vehicleID
    o.whScale = math.min(width / 960, WHSkin.uiScale(960,844))
    o.permissionBoxes = {}
    o.focusTail = nil
    o.whTitle = getText("IGUI_VCM_User_Permissions_lblVehiclePermissions")
    o.whByline = false
    o.whCenterTitleOnly = true
    o.whHideHeaderArt = true
    o:setResizable(false)
    o:setDrawFrame(false)
    return o
end
