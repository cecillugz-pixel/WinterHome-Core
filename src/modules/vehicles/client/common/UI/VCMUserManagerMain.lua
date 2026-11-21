local WHSkin = require "VCM/VCM_WinterHomeSkin"
require "VCMVehiclePreview"
require "VCMStorage/Cursor"

local padTop = WHSkin.headerInset()

-- Reuse the existing icons. Tints follow WinterHome's warm-gold/ivory/bronze UI;
-- the underlying faction field is intentionally unchanged for save compatibility.
local ACCESS_ICONS = {
    {
        field = "personal",
        texture = getTexture("media/ui/vcm_personal.png"),
        label = "IGUI_VCM_User_Manager_tabButton_Personal",
        tint = { r = 1.00, g = 0.78, b = 0.43 }
    },
    {
        field = "safehouse",
        texture = getTexture("media/ui/vcm_safehouse.png"),
        label = "IGUI_VCM_User_Manager_tabButton_Safehouse",
        tint = { r = 0.94, g = 0.84, b = 0.69 }
    },
    {
        field = "faction",
        texture = getTexture("media/ui/vcm_factions.png"),
        label = "IGUI_VCM_User_Manager_tabButton_Faction",
        tint = { r = 0.83, g = 0.67, b = 0.47 }
    }
}

local function formatRecordDateTime(timestamp)
    if type(timestamp) ~= "number" then return "-" end
    return VCM.formatBeijingTime(timestamp)
end

local function formatClaimExpiry(record)
    if record.ClaimExpiresAt == 0 then return getText("IGUI_VCM_ClaimExpiryDisabled") end
    return formatRecordDateTime(record.ClaimExpiresAt)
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
    if record and record.StorageState == "PACKED" then return getText("IGUI_VCM_Storage_Stored") end
    if not record or type(record.LastLocationX) ~= "number" or type(record.LastLocationY) ~= "number" then
        return "-"
    end
    return string.format("X %d   Y %d   Z %d", record.LastLocationX, record.LastLocationY, tonumber(record.LastLocationZ) or 0)
end

-- Derpy Autodrive's map context menu uses MapForNav:add_goal(player, x, y).
-- Check its current client state before calling that method: add_goal silently
-- does nothing when another route planner is selected.
local function navigationStatus(record)
    if record and record.StorageState == "PACKED" then return nil, "IGUI_VCM_Storage_Stored" end
    if not record or type(record.LastLocationX) ~= "number" or type(record.LastLocationY) ~= "number"
        or record.LastLocationX ~= record.LastLocationX or record.LastLocationY ~= record.LastLocationY then
        return nil, "IGUI_VCM_NavNoLocation"
    end
    local nav = MapForNav
    if type(nav) ~= "table" or type(nav.add_goal) ~= "function" or type(nav.clear_goal) ~= "function"
        or type(nav.get_goals) ~= "function" or type(nav.get_nav_path) ~= "function" then
        return nil, "IGUI_VCM_NavMissing"
    end
    if nav.step ~= "idle" or nav.gen_link_finished ~= true then
        return nil, "IGUI_VCM_NavLoading"
    end
    if nav.Options and nav.Options.ManualStreets then
        return nil, "IGUI_VCM_NavEditing"
    end
    if not nav.Options or nav.Options.use_SelfRoute ~= true then
        return nil, "IGUI_VCM_NavRouteMode"
    end
    return nav, nil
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

local function textSize(font, scale)
    return (font == UIFont.Small and 24 or 25) * (scale or WHSkin.uiScale())
end
local function measureText(font, text, scale)
    return WHSkin.Journal.width(text, font, textSize(font, scale))
end
local function truncateText(text, font, maxWidth)
    return WHSkin.Journal.fit(text, font, textSize(font), maxWidth)
end
local function pixelText(ui, text, x, y, r, g, b, a, font)
    local scale = ui.whScale or (ui.parent and ui.parent.whScale) or WHSkin.uiScale()
    WHSkin.Journal.text(ui, text, x, y, font, {r=r,g=g,b=b,a=a}, textSize(font, scale), false)
end
local function drawCentered(ui, text, x, y, width, font, r, g, b, a)
    local scale = ui.whScale or WHSkin.uiScale()
    local fitted = WHSkin.Journal.fit(text, font, textSize(font, scale), width)
    local textWidth = measureText(font, fitted, scale)
    pixelText(ui, fitted, x + math.max(0, (width - textWidth) / 2), y, r, g, b, a, font)
end

local function addFocusLink(previous, current)
    if previous then
        previous.nextFocus = current
        current.prevFocus = previous
    end
    return current
end

local function isInSameSafehouse(username, ownerID)
    if not username or not ownerID then return false end
    if username == ownerID then return true end

    local ok, result = pcall(function()
        return SafeHouse.isInSameSafehouse(username, ownerID)
    end)
    return ok and result == true
end

local function isInSameFaction(player, ownerID)
    if not player or not ownerID then return false end
    if player:getUsername() == ownerID then return true end

    local ok, result = pcall(function()
        return Faction.isInSameFaction(player, ownerID)
    end)
    return ok and result == true
end

local function getVehicleAccess(player, record)
    if not player or type(record) ~= "table" then return nil end
    local username = player:getUsername()
    local ownerID = record.OwnerPlayerID
    if not username or not ownerID then return nil end

    local personal = ownerID == username
    local safehouse = record.AllowSafehouseAccess == true
        and (personal or isInSameSafehouse(username, ownerID))
    local faction = record.AllowFactionAccess == true
        and (personal or isInSameFaction(player, ownerID))

    if not personal and not safehouse and not faction then return nil end
    return {
        personal = personal,
        safehouse = safehouse,
        faction = faction
    }
end

local function collectVehicleEntries()
    local entries = {}
    local player = getPlayer()
    if not player or not VCM.dbByVehicleID then return entries end

    for vehicleID, record in pairs(VCM.dbByVehicleID) do
        local access = getVehicleAccess(player, record)
        if access then
            table.insert(entries, {
                vehicleID = vehicleID,
                record = record,
                access = access
            })
        end
    end

    table.sort(entries, function(a, b)
        local nameA = string.lower(getVehicleDisplayName(a.record))
        local nameB = string.lower(getVehicleDisplayName(b.record))
        if nameA == nameB then return tostring(a.vehicleID) < tostring(b.vehicleID) end
        return nameA < nameB
    end)
    return entries
end

VCM.UI.UserManagerMain = ISCollapsableWindow:derive("VCM.UI.UserManagerMain")

function VCM.UI.UserManagerMain:initialise()
    ISCollapsableWindow.initialise(self)
end

function VCM.UI.UserManagerMain:getSelectedVehicleID()
    local selected = self.listVehicles and self.listVehicles.items[self.listVehicles.selected] or nil
    return selected and selected.item or nil
end

function VCM.UI.UserManagerMain:updatePreviewModel(vehicleID, script)
    VCM.setVehiclePreviewModel(self, vehicleID, script)
end

function VCM.UI.UserManagerMain:setVehiclePreview(vehicleID)
    local record = vehicleID and VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID] or nil
    self.selectedVehicleID = record and vehicleID or nil
    self.detailRecord = record
    self.conditionPercent = record and tonumber(record.LastConditionPercent) or nil
    self.fuelPercent = record and tonumber(record.LastFuelPercent) or nil

    if not record then
        self.canManageSelected = false
        self.canReleaseSelected = false
        self:updatePreviewModel(nil, "")
        self.btnModify:setEnable(false)
        self.btnModify.title = getText("IGUI_VCM_User_Manager_btnManagePermissions")
        self.btnUnclaim:setEnable(false)
        if self.btnSummon then self.btnSummon:setEnable(false) end
        if self.btnForceRecovery then self.btnForceRecovery:setEnable(false) end
        return
    end

    self:updatePreviewModel(vehicleID, record.CarModel or "")
    local canManage = VCM.canManageVehiclePermissions(getPlayer(), vehicleID)
    local canRelease = VCM.canUnclaimVehicle(getPlayer(), vehicleID)
    self.canManageSelected = canManage
    self.canReleaseSelected = canRelease
    self.btnModify:setEnable(canManage)
    self.btnUnclaim:setEnable(canRelease and record.StorageState ~= "PACKED")
    if self.btnSummon then
        self.btnSummon:setEnable(canManage and record.StorageState == "PACKED")
    end
    if self.btnForceRecovery then
        self.btnForceRecovery:setEnable(record.OwnerPlayerID == getPlayer():getUsername())
    end
    self.btnModify.title = getText("IGUI_VCM_User_Manager_btnManagePermissions")
end

function VCM.UI.UserManagerMain:btnSummon_onClick()
    local id = self:getSelectedVehicleID()
    local record = id and VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    if not record or record.StorageState ~= "PACKED"
        or not VCM.canManageVehiclePermissions(getPlayer(), id) then return end
    local player, script = getPlayer(), record.CarModel
    self:close()
    VCMStorage.Cursor.open(player, id, script)
end


function VCM.UI.UserManagerMain:btnForceRecovery_onClick()
    local id = self:getSelectedVehicleID()
    local record = id and VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    local player = getPlayer()
    if not record or not player or record.OwnerPlayerID ~= player:getUsername() then return end
    self:closeReleaseDialog()
    self.pendingForceVehicleID = id
    local scale = WHSkin.uiScale()
    local width = math.min(math.floor(540 * scale), getCore():getScreenWidth() - 30)
    local height = math.floor(180 * scale)
    local message = getText("IGUI_VCM_Storage_ForceConfirm", getVehicleDisplayName(record))
    self.modDialog = ISModalDialog:new((getCore():getScreenWidth() - width) / 2,
        (getCore():getScreenHeight() - height) / 2, width, height,
        message, true, self, VCM.UI.UserManagerMain.btnForceRecovery_onConfirmClick,
        player:getPlayerNum(), nil)
    self.modDialog:initialise()
    WHSkin.modal(self.modDialog)
    self.modDialog:addToUIManager()
end

function VCM.UI.UserManagerMain:btnForceRecovery_onConfirmClick(btn)
    local id = self.pendingForceVehicleID
    self.pendingForceVehicleID = nil
    self.modDialog = nil
    if not id or btn.internal == "NO" then return end
    local record = VCM.dbByVehicleID and VCM.dbByVehicleID[id]
    local player = getPlayer()
    if not record or not player or record.OwnerPlayerID ~= player:getUsername() then return end
    local script = record.CarModel
    self:close()
    VCMStorage.Cursor.open(player, id, script, "force")
end

function VCM.UI.UserManagerMain:btnBuySlot_onClick()
    local state = VCM.clientQuota
    if not state or not isClient() then return end
    if VCM.purchasePending then
        -- Retry the same ID; the server deduplicates a completed debit.
        VCM.purchasePendingAt = getTimestamp()
        sendClientCommand(getPlayer(), "VCM", "buyClaimSlot", VCM.purchaseQuote)
        return
    end
    if not state.enabled then return end
    VCM.purchaseSeq = (VCM.purchaseSeq or 0) + 1
    local id = tostring(getTimestamp()) .. "_" .. tostring(ZombRand(1000000000)) .. "_" .. tostring(VCM.purchaseSeq)
    VCM.purchasePending = id
    VCM.purchaseQuote = { requestID = id, currency = state.currency, price = state.price }
    VCM.purchasePendingAt = getTimestamp()
    sendClientCommand(getPlayer(), "VCM", "buyClaimSlot", VCM.purchaseQuote)
end

function VCM.UI.UserManagerMain:btnNavigate_onClick()
    if not (SandboxVars.VCM and SandboxVars.VCM.EnableAutodriveNavigation == true) then return end
    local vehicleID = self:getSelectedVehicleID()
    local record = vehicleID and VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID]
    local player = getPlayer()
    if not player or not getVehicleAccess(player, record) then return end

    local nav, reason = navigationStatus(record)
    if not nav then
        player:setHaloNote(getText(reason), 250, 200, 150, 300)
        return
    end

    local x, y = record.LastLocationX, record.LastLocationY
    local previous = {}
    for _, goal in ipairs(nav:get_goals(player) or {}) do
        previous[#previous + 1] = { x = goal.x, y = goal.y }
    end

    -- Replace the previous itinerary so the selected vehicle is the only
    -- destination. Rebuild the old goals if Derpy rejects the new one.
    local ok = pcall(function()
        nav:clear_goal(player)
        nav:add_goal(player, x, y)
    end)
    local goals = nav:get_goals(player)
    if not ok or not goals or #goals ~= 1 or goals[1].x ~= x or goals[1].y ~= y then
        pcall(function()
            nav:clear_goal(player)
            for i = #previous, 1, -1 do
                nav:add_goal(player, previous[i].x, previous[i].y, i ~= 1)
            end
        end)
        player:setHaloNote(getText("IGUI_VCM_NavFailed"), 250, 200, 150, 300)
        return
    end

    local path = nav:get_nav_path(player)
    local result = path and #path >= 2 and "IGUI_VCM_NavSuccess" or "IGUI_VCM_NavNoRoute"
    local mapOpened = false
    if ISWorldMap and type(ISWorldMap.ShowWorldMap) == "function" then
        local showOk = pcall(ISWorldMap.ShowWorldMap, player:getPlayerNum())
        local map = ISWorldMap_instance
        local visibleOk, visible = pcall(function() return map and map:isVisible() end)
        mapOpened = showOk and visibleOk and visible == true
        if mapOpened then
            if map.mapAPI then
                pcall(function() map.mapAPI:transitionTo(x, y, map.mapAPI:getZoomF()) end)
            end
            self:close()
        end
    end
    if not mapOpened and result == "IGUI_VCM_NavSuccess" then
        result = "IGUI_VCM_NavSuccessOpenMap"
    end
    player:setHaloNote(getText(result), 170, 225, 170, 300)
end

function VCM.UI.UserManagerMain:closeReleaseDialog()
    if self.modDialog then
        self.modDialog:destroy()
        self.modDialog = nil
    end
    self.pendingReleaseVehicleID = nil
    self.pendingForceVehicleID = nil
end

function VCM.UI.UserManagerMain:btnModify_onClick(btn)
    if btn.internal ~= "btnModify" then return end
    local vehicleID = self:getSelectedVehicleID()
    if not vehicleID or not VCM.canManageVehiclePermissions(getPlayer(), vehicleID) then return end
    self:closeReleaseDialog()

    if self.panelModify then
        self.panelModify:close()
        self.panelModify = nil
    end

    local scale = WHSkin.uiScale()
    local screenWidth = getCore():getScreenWidth()
    local screenHeight = getCore():getScreenHeight()
    local preferredWidth = math.floor(540 * scale)
    local preferredHeight = math.floor(390 * scale)
    if VCM.UI.getUserPermissionPanelSize then
        preferredWidth, preferredHeight = VCM.UI.getUserPermissionPanelSize()
    end
    local width = math.min(preferredWidth, screenWidth - 30)
    local height = math.min(preferredHeight, screenHeight - 30)
    self.panelModify = VCM.UI.UserPermissionPanel:new((screenWidth - width) / 2, (screenHeight - height) / 2, width, height, vehicleID)
    self.panelModify:initialise()
    self.panelModify:addToUIManager()
    self.panelModify:setVisible(true)
end

function VCM.UI.UserManagerMain:btnUnclaim_onClick(btn)
    if btn.internal ~= "btnUnclaim" then return end
    local vehicleID = self:getSelectedVehicleID()
    if not vehicleID or not VCM.canUnclaimVehicle(getPlayer(), vehicleID) then return end

    self:closeReleaseDialog()
    if self.panelModify then
        self.panelModify:close()
        self.panelModify = nil
    end
    local record = VCM.dbByVehicleID and VCM.dbByVehicleID[vehicleID] or nil
    if not record then return end

    self.pendingReleaseVehicleID = vehicleID
    local scale = WHSkin.uiScale()
    local dialogWidth = math.min(math.floor(360 * scale), getCore():getScreenWidth() - 30)
    local dialogHeight = math.floor(120 * scale)
    local message = getText("IGUI_VCM_User_Manager_ReleaseDetails",
        getText("IGUI_VCM_User_Manager_ConfirmRelease"), getVehicleDisplayName(record))
    self.modDialog = ISModalDialog:new((getCore():getScreenWidth() - dialogWidth) / 2, (getCore():getScreenHeight() - dialogHeight) / 2, dialogWidth, dialogHeight, message, true, self, VCM.UI.UserManagerMain.btnUnclaim_onConfirmClick, getPlayer():getPlayerNum(), nil)
    self.modDialog:initialise()
    WHSkin.modal(self.modDialog)
    self.modDialog:addToUIManager()
end

function VCM.UI.UserManagerMain:btnUnclaim_onConfirmClick(btn, _, _)
    local vehicleID = self.pendingReleaseVehicleID
    self.pendingReleaseVehicleID = nil
    self.modDialog = nil
    if btn.internal == "NO" or not vehicleID then return end
    if not VCM.canUnclaimVehicle(getPlayer(), vehicleID) then return end

    self.btnUnclaim:setEnable(false)
	sendClientCommand(getPlayer(), "VCM", "unclaimVehicle", { VehicleID = vehicleID })
end

function VCM.UI.UserManagerMain:listVehiclesOnMouseDown(x, y)
    if #self.items == 0 then return end
    local row = self:rowAt(x, y)
    if row > #self.items then row = #self.items end
    if row < 1 then return end
    if row ~= self.selected then getSoundManager():playUISound("UISelectListItem") end
    self.selected = row
    self.parent:listVehiclesOnSelectedChange()
end

function VCM.UI.UserManagerMain:listVehiclesOnJoypadDirUp()
    ISScrollingListBox.onJoypadDirUp(self)
    self.parent:listVehiclesOnSelectedChange()
end

function VCM.UI.UserManagerMain:listVehiclesOnJoypadDirDown()
    ISScrollingListBox.onJoypadDirDown(self)
    self.parent:listVehiclesOnSelectedChange()
end

function VCM.UI.UserManagerMain:drawVehicleRow(y, item, alt)
    if y + self:getYScroll() + self.itemheight < 0 or y + self:getYScroll() >= self.height then
        return y + self.itemheight
    end

    local scale = self.parent and self.parent.layout and self.parent.layout.scale or WHSkin.uiScale()
    local selected = self.selected == item.index
    if selected then
        WHSkin.Journal.button(self,2,y+1,self.width-4,self.itemheight-2,false,false,false,true)
    elseif alt then
        self:drawRect(2,y+1,self.width-4,self.itemheight-2,.15,.52,.43,.29)
    end

    local rowPad = math.floor(8 * scale)
    local iconVerticalMargin = math.max(5, math.floor(6 * scale))
    local iconSize = math.max(10, math.min(math.floor(28 * scale), self.itemheight - iconVerticalMargin * 2))
    local iconGap = math.max(2, math.floor(10 * scale))
    local iconGroupWidth = iconSize * #ACCESS_ICONS + iconGap * (#ACCESS_ICONS - 1)
    local iconX = self.width - rowPad - iconGroupWidth
    local iconY = y + math.floor((self.itemheight - iconSize) / 2)
    local title = truncateText(item.text, UIFont.NewSmall, math.max(0, iconX - rowPad - iconGap - math.floor(4 * scale)))
    local titleY = y + math.max(1, math.floor((self.itemheight - textSize(UIFont.NewSmall, scale)) / 2))
    pixelText(self, title, rowPad, titleY, selected and .94 or .87, selected and .94 or .84, selected and .94 or .79, 1, UIFont.NewSmall)

    for index, icon in ipairs(ACCESS_ICONS) do
        local active = item.access and item.access[icon.field] == true
        local alpha = active and 1 or 0.38
        local tint = icon.tint
        if icon.texture then
            self:drawTextureScaled(icon.texture, iconX + (index - 1) * (iconSize + iconGap), iconY,
                iconSize, iconSize, alpha, tint.r, tint.g, tint.b)
        end
    end
    self:drawRect(2,y+self.itemheight-1,self.width-4,1,.28,.52,.46,.34)
    return y + self.itemheight
end

-- No selected icon means "all"; otherwise match the union of the lit icons.
-- One vehicle may belong to several categories (e.g. owned and shared).
function VCM.UI.UserManagerMain:matchesAccessFilter(access)
    local filters = self.accessFilters or {}
    if not filters.personal and not filters.safehouse and not filters.faction then return true end
    return (filters.personal and access.personal)
        or (filters.safehouse and access.safehouse)
        or (filters.faction and access.faction)
        or false
end

function VCM.UI.UserManagerMain:onAccessFilterClick(button)
    local field = button and button.internal
    if not field or not self.accessFilters or self.accessFilters[field] == nil then return end
    self.accessFilters[field] = not self.accessFilters[field]
    if getSoundManager() then getSoundManager():playUISound("UISelectListItem") end
    self:updateListVehicles()
end

function VCM.UI.UserManagerMain:updateListVehicles(preferredVehicleID)
    if not self.listVehicles then return end
    preferredVehicleID = preferredVehicleID or self:getSelectedVehicleID()
    self.listVehicles:clear()

    local entries = collectVehicleEntries()
    local selectedIndex = 0
    for _, entry in ipairs(entries) do
        if self:matchesAccessFilter(entry.access) then
            self.listVehicles:addItem(getVehicleDisplayName(entry.record), entry.vehicleID)
            local listItem = self.listVehicles.items[#self.listVehicles.items]
            if listItem then listItem.access = entry.access end
            if entry.vehicleID == preferredVehicleID then selectedIndex = #self.listVehicles.items end
        end
    end

    self.emptyList = #self.listVehicles.items == 0
    local nextVehicleID = nil
    if self.emptyList then
        self.listVehicles.selected = 0
    else
        self.listVehicles.selected = selectedIndex > 0 and selectedIndex or 1
        nextVehicleID = self.listVehicles.items[self.listVehicles.selected].item
    end
    if self.panelModify and self.panelModify.vehicleID ~= nextVehicleID then
        self.panelModify:close()
        self.panelModify = nil
    end
    self:setVehiclePreview(nextVehicleID)
end

function VCM.UI.UserManagerMain:listVehiclesOnSelectedChange()
    if self.panelModify then
        self.panelModify:close()
        self.panelModify = nil
    end
    self:closeReleaseDialog()
    self:setVehiclePreview(self:getSelectedVehicleID())
end


function VCM.UI.UserManagerMain:createChildren()
    ISCollapsableWindow.createChildren(self)
    WHSkin.attachWindow(self)
    padTop = WHSkin.headerInset(self.whScale)

    local scale = self.whScale
    local margin = math.floor(20 * scale)
    local gap = math.floor(16 * scale)
    local legendHeight = math.floor(50 * scale)
    local contentTop = padTop + math.floor(6 * scale)
    local bodyY = contentTop + legendHeight + math.floor(5 * scale)
    local footerHeight = math.floor(104 * scale)
    local bodyHeight = self.height - bodyY - footerHeight - margin
    local listWidth = math.floor(460 * scale)
    local headerHeight = math.floor(42 * scale)
    self.accessFilters = self.accessFilters or { personal = false, safehouse = false, faction = false }
    self.layout = {
        margin = margin,
        gap = gap,
        legendY = contentTop,
        legendHeight = legendHeight,
        bodyY = bodyY,
        bodyHeight = bodyHeight,
        listX = margin,
        listWidth = listWidth,
        headerHeight = headerHeight,
        detailX = margin + listWidth + gap,
        detailWidth = self.width - margin * 2 - listWidth - gap,
        scale = scale
    }

    -- The existing three legend cells become click targets; no extra row is added.
    -- The buttons are transparent: their selected frames are drawn by WHSkin.segment.
    self.filterButtons = {}
    local legendWidth = (self.width - margin * 2 - gap * 2) / #ACCESS_ICONS
    for index, icon in ipairs(ACCESS_ICONS) do
        local x = margin + (index - 1) * (legendWidth + gap)
        local button = ISButton:new(x, contentTop, legendWidth, legendHeight, "",
            self, VCM.UI.UserManagerMain.onAccessFilterClick)
        button.internal = icon.field
        button:initialise()
        button:instantiate()
        button:setDisplayBackground(false)
        button:setTooltip(getText(icon.label) .. " - " .. getText("IGUI_VCM_User_Manager_FilterHint"))
        button.joypadParent = self
        self:addChild(button)
        self.filterButtons[index] = button
    end

    local quotaAreaHeight = math.floor(104 * scale)
    self.listVehicles = ISScrollingListBox:new(self.layout.listX + 1, bodyY + headerHeight, listWidth - 2, bodyHeight - headerHeight - quotaAreaHeight)
    self.listVehicles.onMouseDown = self.listVehiclesOnMouseDown
    self.listVehicles.onJoypadDirUp = self.listVehiclesOnJoypadDirUp
    self.listVehicles.onJoypadDirDown = self.listVehiclesOnJoypadDirDown
    self.listVehicles.doDrawItem = self.drawVehicleRow
    self.listVehicles.drawBorder = false
    self.listVehicles.joypadParent = self
    self.listVehicles:initialise()
    self.listVehicles:instantiate()
    self.listVehicles:setFont(UIFont.NewSmall, 6)
    -- setFont() recalculates the native row height, so apply the final height
    -- afterwards. This guarantees enough top/bottom clearance for all three
    -- status icons at every supported UI-font scale.
    self.listVehicles.itemheight = math.floor(60 * scale)
    WHSkin.list(self.listVehicles)
    self:addChild(self.listVehicles)
    self.focusTail = addFocusLink(self.focusTail, self.listVehicles)

    self.layout.quotaY = bodyY + bodyHeight - quotaAreaHeight + math.floor(5 * scale)
    self.btnBuySlot = ISButton:new(self.layout.listX + math.floor(4 * scale), self.layout.quotaY + math.floor(40 * scale), listWidth - math.floor(8 * scale), math.floor(52 * scale), "", self, VCM.UI.UserManagerMain.btnBuySlot_onClick)
    self.btnBuySlot:initialise()
    self.btnBuySlot:instantiate()
    self.btnBuySlot.joypadParent = self
    WHSkin.button(self.btnBuySlot)
    self:addChild(self.btnBuySlot)
    self.focusTail = addFocusLink(self.focusTail, self.btnBuySlot)

    local previewHeaderHeight = headerHeight
    local detailFontHeight = textSize(UIFont.NewSmall, scale)
    local detailSmallFontHeight = textSize(UIFont.Small, scale)
    local detailTopPad = math.floor(24 * scale)
    local detailBottomPad = math.floor(24 * scale)
    local detailBarGap = math.max(2, math.floor(3 * scale))
    local detailBarHeight = math.max(5, math.floor(10 * scale))
    local minDetailRowHeight = math.max(detailFontHeight, detailSmallFontHeight) + math.floor(6 * scale)
    local minInfoHeight = detailTopPad + 4 * minDetailRowHeight + detailFontHeight
        + detailBarGap + detailBarHeight + detailBottomPad
    -- Give the four detail rows and two status bars the available height.
    local desiredPreviewHeight = math.max(math.floor(122 * scale), math.floor((bodyHeight - headerHeight) * 0.39))
    local previewHeight = math.max(math.floor(60 * scale),
        math.min(desiredPreviewHeight, bodyHeight - headerHeight - gap - minInfoHeight))
    self.layout.previewY = bodyY + previewHeaderHeight
    self.layout.previewHeight = previewHeight
    self.vehiclePreview = VCM.createVehiclePreview(self, self.layout.detailX + 1,
        self.layout.previewY, self.layout.detailWidth - 2, previewHeight)

    self.layout.infoY = self.layout.previewY + previewHeight + gap
    self.layout.infoHeight = bodyY + bodyHeight - self.layout.infoY
    self.layout.detailTopPad = detailTopPad
    self.layout.detailBottomPad = detailBottomPad
    self.layout.detailBarGap = detailBarGap
    self.layout.detailBarHeight = detailBarHeight
    self.layout.infoLineHeight = math.min(math.floor(60 * scale),
        math.floor((self.layout.infoHeight - detailTopPad - detailBottomPad - detailFontHeight
            - detailBarGap - detailBarHeight) / 4))

    -- The button occupies the right side of the coordinate row, while the
    -- complete X/Y/Z string keeps its original width in the left column.
    local infoPad = math.floor(24 * scale)
    local infoColumnGap = math.floor(20 * scale)
    local infoColumnWidth = math.floor((self.layout.detailWidth - infoPad * 2 - infoColumnGap) / 2)
    local navX = self.layout.detailX + infoPad + infoColumnWidth + infoColumnGap
    local navRowY = self.layout.infoY + detailTopPad + self.layout.infoLineHeight
    local navHeight = math.max(math.floor(52 * scale), detailFontHeight + math.floor(14 * scale))
    local navY = navRowY - math.floor((navHeight - detailFontHeight) / 2)
    if VCM.getSettings().EnableAutodriveNavigation == true then
        self.btnNavigate = ISButton:new(navX, navY, math.min(infoColumnWidth, math.floor(190 * scale)),
            navHeight,
            getText("IGUI_VCM_NavButton"), self, VCM.UI.UserManagerMain.btnNavigate_onClick)
        self.btnNavigate:initialise()
        self.btnNavigate:instantiate()
        self.btnNavigate:setEnable(false)
        self.btnNavigate:setTooltip(getText("IGUI_VCM_NavNoLocation"))
        self.btnNavigate.joypadParent = self
        WHSkin.button(self.btnNavigate, "action")
    self:addChild(self.btnNavigate)
        self.focusTail = addFocusLink(self.focusTail, self.btnNavigate)
    end

    local manageButtonWidth = math.min(math.floor(240 * scale), math.floor(self.width * 0.255))
    local releaseButtonWidth = math.min(math.floor(184 * scale), math.floor(self.width * 0.22))
    local buttonHeight = math.floor(52 * scale)
    local buttonY = self.height - margin - buttonHeight
    local releaseButtonX = self.width - margin - releaseButtonWidth
    local manageButtonX = releaseButtonX - gap - manageButtonWidth
    local summonButtonWidth = math.floor(184 * scale)
    local summonX = manageButtonX - gap - summonButtonWidth
    local recoverButtonWidth = math.floor(180 * scale)
    local recoverX = summonX - gap - recoverButtonWidth
    self.btnForceRecovery = ISButton:new(recoverX, buttonY, recoverButtonWidth, buttonHeight,
        getText("IGUI_VCM_Storage_Force"), self, VCM.UI.UserManagerMain.btnForceRecovery_onClick)
    self.btnForceRecovery:initialise()
    self.btnForceRecovery:instantiate()
    self.btnForceRecovery:setEnable(false)
    self.btnForceRecovery:setTooltip(getText("IGUI_VCM_Storage_ForceTooltip"))
    self.btnForceRecovery.joypadParent = self
    WHSkin.button(self.btnForceRecovery, "action")
    self:addChild(self.btnForceRecovery)
    self.focusTail = addFocusLink(self.focusTail, self.btnForceRecovery)
    self.btnSummon = ISButton:new(summonX, buttonY, summonButtonWidth, buttonHeight,
        getText("IGUI_VCM_Storage_Summon"), self, VCM.UI.UserManagerMain.btnSummon_onClick)
    self.btnSummon:initialise()
    self.btnSummon:instantiate()
    self.btnSummon:setEnable(false)
    self.btnSummon:setTooltip(getText("IGUI_VCM_Storage_SummonTooltip"))
    self.btnSummon.joypadParent = self
    WHSkin.button(self.btnSummon,"action")
    self:addChild(self.btnSummon)
    self.focusTail = addFocusLink(self.focusTail, self.btnSummon)
    self.btnModify = ISButton:new(manageButtonX, buttonY, manageButtonWidth, buttonHeight, getText("IGUI_VCM_User_Manager_btnManagePermissions"), self, VCM.UI.UserManagerMain.btnModify_onClick)
    self.btnModify.internal = "btnModify"
    self.btnModify:initialise()
    self.btnModify:instantiate()
    self.btnModify:setEnable(false)
    self.btnModify:setTooltip(getText("IGUI_VCM_User_Manager_btnModify_Tooltip"))
    self.btnModify.joypadParent = self
    WHSkin.button(self.btnModify,"action")
    self:addChild(self.btnModify)
    self.focusTail = addFocusLink(self.focusTail, self.btnModify)

    self.btnUnclaim = ISButton:new(releaseButtonX, buttonY, releaseButtonWidth, buttonHeight, getText("IGUI_VCM_User_Manager_btnRelease"), self, VCM.UI.UserManagerMain.btnUnclaim_onClick)
    self.btnUnclaim.internal = "btnUnclaim"
    self.btnUnclaim:initialise()
    self.btnUnclaim:instantiate()
    self.btnUnclaim:setEnable(false)
    self.btnUnclaim:setTooltip(getText("IGUI_VCM_User_Manager_btnRelease_Tooltip"))
    self.btnUnclaim.joypadParent = self
    WHSkin.button(self.btnUnclaim,"danger")
    self:addChild(self.btnUnclaim)
    self.focusTail = addFocusLink(self.focusTail, self.btnUnclaim)
    self:updateListVehicles()
end

function VCM.UI.UserManagerMain:close()
    if self.panelModify then
        self.panelModify:close()
        self.panelModify = nil
    end
    self:closeReleaseDialog()
    if VCM.UI.UserInstance == self then VCM.UI.UserInstance = nil end
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
end

function VCM.UI.UserManagerMain:prerender()
    ISCollapsableWindow.prerender(self)
    WHSkin.chrome(self)
    if not self.layout then return end
    local now = getTimestamp()
    if isClient() and (not self.lastQuotaRequest or now - self.lastQuotaRequest >= 5) then
        self.lastQuotaRequest = now
        VCM.requestClaimQuota()
    end
    local state = VCM.clientQuota
    local validState = state and getPlayer() and state.username == getPlayer():getUsername()
    self.btnBuySlot:setVisible(validState == true and (state.configured == true or VCM.purchasePending ~= nil))
    if not validState then
        self.btnBuySlot.title = getText("IGUI_VCM_BuyLoading")
    elseif VCM.purchasePending then
        self.btnBuySlot.title = getText(now - (VCM.purchasePendingAt or now) >= 10
            and "IGUI_VCM_BuyRetry" or "IGUI_VCM_BuyPending")
    elseif state.unlimited then
        self.btnBuySlot.title = getText("IGUI_VCM_BuyAdmin")
    elseif not state.configured then
        self.btnBuySlot.title = getText("IGUI_VCM_BuyDisabled")
    elseif state.limitReached then
        self.btnBuySlot.title = getText("IGUI_VCM_BuyLimit")
    elseif not state.price or not state.currency then
        self.btnBuySlot.title = getText("IGUI_VCM_BuyDisabled")
    elseif not state.marketReady then
        self.btnBuySlot.title = getText("IGUI_VCM_BuyMarketMissing")
    else
        self.btnBuySlot.title = getText("IGUI_VCM_BuySlot", tostring(state.price), getText("IGUI_VCM_Currency_" .. state.currency))
    end
    if validState then
        self.btnBuySlot:setTooltip(getText("IGUI_VCM_BuyTooltip", tostring(state.firstCap or "?"),
            tostring(state.secondCap or "?")) .. " <LINE> " .. getText("IGUI_VCM_QuotaBreakdown",
            tostring(state.base or 0), tostring(state.extra or 0)))
    end
    self.btnBuySlot:setEnable(validState == true and
        ((VCM.purchasePending ~= nil and now - (VCM.purchasePendingAt or now) >= 10)
        or (VCM.purchasePending == nil and state.enabled == true)))
    if self.btnNavigate then
        local navRecord = self:getSelectedVehicleID()
        navRecord = navRecord and VCM.dbByVehicleID and VCM.dbByVehicleID[navRecord]
        local canNavigate = navRecord and getVehicleAccess(getPlayer(), navRecord)
        local nav, reason = navigationStatus(canNavigate and navRecord or nil)
        self.btnNavigate:setEnable(nav ~= nil)
        self.btnNavigate:setTooltip(getText(reason or "IGUI_VCM_NavTooltip"))
    end
    local l = self.layout
    local segW=(self.width-l.margin*2-l.gap*2)/3
    for i, icon in ipairs(ACCESS_ICONS) do
        WHSkin.segment(self,l.margin+(i-1)*(segW+l.gap),l.legendY,
            segW,l.legendHeight,self.accessFilters and self.accessFilters[icon.field] == true)
    end
    WHSkin.surface(self,l.listX,l.bodyY,l.listWidth,l.bodyHeight)
    WHSkin.surface(self,l.detailX,l.bodyY,l.detailWidth,l.headerHeight+l.previewHeight)
    WHSkin.surface(self,l.detailX,l.infoY,l.detailWidth,l.infoHeight)
end

function VCM.UI.UserManagerMain:render()
    ISCollapsableWindow.render(self)
    if not self.layout then return end
    self.tooltip = nil
    local l = self.layout
    local scale = l.scale
    local fontHeight = textSize(UIFont.NewSmall, scale)
    local legendWidth = (self.width - l.margin * 2 - l.gap * 2) / #ACCESS_ICONS
    local legendIconSize = math.floor(24 * scale)
    local legendIconY = l.legendY + math.floor((l.legendHeight - legendIconSize) / 2)
    for index, icon in ipairs(ACCESS_ICONS) do
        local cellX = l.margin + (index - 1) * (legendWidth + l.gap)
        local textGap = math.floor(4 * scale)
        local text = truncateText(getText(icon.label), UIFont.Small, legendWidth - legendIconSize - textGap - math.floor(10 * scale))
        local textWidth = measureText(UIFont.Small, text)
        local contentWidth = legendIconSize + textGap + textWidth
        local iconX = cellX + math.max(0, (legendWidth - contentWidth) / 2)
        local active = self.accessFilters and self.accessFilters[icon.field] == true
        local tint = icon.tint
        if icon.texture then
            self:drawTextureScaled(icon.texture, iconX, legendIconY, legendIconSize, legendIconSize,
                active and 1 or 0.72, tint.r, tint.g, tint.b)
        end
        pixelText(self, text, iconX + legendIconSize + textGap,
            l.legendY + math.max(1, math.floor((l.legendHeight - textSize(UIFont.Small, scale)) / 2)),
            active and 0.97 or 0.73, active and 0.80 or 0.70,
            active and 0.54 or 0.63, 1, UIFont.Small)
    end

    local sectionY = l.bodyY + math.max(2, (l.headerHeight - fontHeight) / 2)
    pixelText(self, getText("IGUI_VCM_User_Manager_VehicleList"), l.listX + math.floor(8 * scale), sectionY, 0.86, 0.74, 0.54, 1, UIFont.NewSmall)
    local player = getPlayer()
    local state = VCM.clientQuota
    local count = player and VCM.getOwnClaimCount(player:getUsername()) or 0
    local quotaText = getText("IGUI_VCM_Quota", tostring(count), "…")
    if player then
        if VCM.hasVehicleDrivingBypass(player) then
            quotaText = getText("IGUI_VCM_QuotaAdmin", tostring(count))
        elseif state and state.username == player:getUsername() then
            quotaText = getText("IGUI_VCM_Quota", tostring(count), tostring((state.base or VCM.getBaseClaimLimit()) + (state.extra or 0)))
        end
    end
    pixelText(self, truncateText(quotaText, UIFont.NewSmall, l.listWidth - math.floor(12 * scale)), l.listX + math.floor(6 * scale), l.quotaY, 0.82, 0.76, 0.64, 1, UIFont.NewSmall)
    local previewTitle = getText("IGUI_VCM_User_Manager_VehiclePreview")
    local previewTitleX = l.detailX + math.floor(8 * scale)
    pixelText(self, previewTitle, previewTitleX, sectionY, 0.86, 0.74, 0.54, 1, UIFont.NewSmall)
    local previewTitleWidth = measureText(UIFont.NewSmall, previewTitle)
    local hintMaxWidth = l.detailWidth - math.floor(24 * scale) - previewTitleWidth
    local hint = truncateText(getText("IGUI_VCM_User_Manager_PreviewHint"), UIFont.Small, hintMaxWidth)
    local hintWidth = measureText(UIFont.Small, hint)
    if hintMaxWidth > 0 then
        pixelText(self, hint, l.detailX + l.detailWidth - math.floor(8 * scale) - hintWidth, sectionY + 1, 0.48, 0.52, 0.48, 1, UIFont.Small)
    end

    if self.emptyList then
        local filters = self.accessFilters or {}
        local isFiltered = filters.personal or filters.safehouse or filters.faction
        local emptyKey = isFiltered and "IGUI_VCM_User_Manager_FilterEmpty"
            or "IGUI_VCM_User_Manager_listVehicles_NoVehicle"
        drawCentered(self, getText(emptyKey), l.listX, l.bodyY + l.headerHeight + math.floor(22 * scale), l.listWidth, UIFont.NewSmall, 0.62, 0.62, 0.62, 1)
    end

    if self.previewUnavailable then
        drawCentered(self, getText("IGUI_VCM_PreviewUnavailable"), l.detailX,
            l.previewY + l.previewHeight / 2, l.detailWidth, UIFont.Small, 0.62, 0.62, 0.62, 1)
    end

    local record = self.detailRecord
    if not record then
        drawCentered(self, getText("IGUI_VCM_User_Manager_NoSelection"), l.detailX, l.infoY + math.floor(l.infoHeight / 2) - fontHeight, l.detailWidth, UIFont.NewSmall, 0.58, 0.58, 0.58, 1)
        return
    end

    local innerPad = math.floor(24 * scale)
    local colGap = math.floor(20 * scale)
    local colWidth = math.floor((l.detailWidth - innerPad * 2 - colGap) / 2)
    local leftX = l.detailX + innerPad
    local rightX = leftX + colWidth + colGap
    local y = l.infoY + l.detailTopPad
    local lineHeight = l.infoLineHeight
    local labelColor = WHSkin.Ink.TextMuted
    local valueColor = WHSkin.Ink.Text

    local function drawPair(label, value, x, py, width)
        local labelText = truncateText(label .. ":", UIFont.Small, width * 0.42)
        pixelText(self, labelText, x, py, labelColor.r, labelColor.g, labelColor.b, 1, UIFont.Small)
        local labelWidth = math.min(width * 0.42, measureText(UIFont.Small, labelText) + math.floor(5 * scale))
        pixelText(self, truncateText(value, UIFont.NewSmall, width - labelWidth), x + labelWidth, py - 1, valueColor.r, valueColor.g, valueColor.b, 1, UIFont.NewSmall)
    end

    drawPair(getText("IGUI_VCM_User_Manager_lblVehicleOwner"), tostring(record.OwnerPlayerID or "-"), leftX, y, colWidth)
    drawPair(getText("IGUI_VCM_User_Manager_lblVehicleID"), tostring(self.selectedVehicleID or "-"), rightX, y, colWidth)
    y = y + lineHeight
    drawPair(getText("IGUI_VCM_User_Manager_lblVehicleLocation"), formatLocation(record), leftX, y, colWidth)
    y = y + lineHeight
    drawPair(getText("IGUI_VCM_User_Manager_lblVehicleLastLocationUpdate"), formatRecordDateTime(record.LastLocationUpdateDateTime), leftX, y, colWidth)
    drawPair(getText("IGUI_VCM_User_Manager_lblVehicleStatusUpdate"), formatRecordDateTime(record.LastStatusUpdateDateTime), rightX, y, colWidth)
    y = y + lineHeight
    drawPair(getText("IGUI_VCM_User_Manager_lblVehicleExpiryDate"), formatClaimExpiry(record), leftX, y, l.detailWidth - innerPad * 2)

    local barHeight = l.detailBarHeight
    local barLabelY = l.infoY + l.infoHeight - l.detailBottomPad - barHeight - l.detailBarGap - fontHeight
    local barY = barLabelY + fontHeight + l.detailBarGap
    local function drawStatusBar(label, valueText, percent, x, width, color)
        local fullLabel = label
        local fullValue = valueText
        valueText = truncateText(valueText, UIFont.NewSmall, width * 0.66)
        local valueWidth = measureText(UIFont.NewSmall, valueText)
        label = truncateText(label, UIFont.Small, width - valueWidth - math.floor(5 * scale))
        pixelText(self, label, x, barLabelY, 0.67, 0.70, 0.67, 1, UIFont.Small)
        pixelText(self, valueText, x + width - valueWidth, barLabelY - 1, 0.88, 0.91, 0.86, 1, UIFont.NewSmall)
        local mouseX, mouseY = self:getMouseX(), self:getMouseY()
        if mouseX >= x and mouseX <= x + width and mouseY >= barLabelY - 1 and mouseY <= barY + barHeight then
            self.tooltip = fullLabel .. ": " .. fullValue
        end
        self:drawRect(x, barY, width, barHeight, 0.90, 0.12, 0.12, 0.12)
        if type(percent) == "number" then
            local clamped = math.max(0, math.min(100, percent))
            self:drawRect(x, barY, width * clamped / 100, barHeight, 0.95, color.r, color.g, color.b)
        end
        self:drawRectBorder(x,barY,width,barHeight,.65,.52,.45,.33)
    end

    local conditionColor = { r = 0.38, g = 0.70, b = 0.35 }
    if self.conditionPercent and self.conditionPercent < 35 then conditionColor = { r = 0.78, g = 0.31, b = 0.25 }
    elseif self.conditionPercent and self.conditionPercent < 65 then conditionColor = { r = 0.78, g = 0.62, b = 0.25 } end
    drawStatusBar(getText("IGUI_VCM_User_Manager_lblVehicleCondition"), formatCondition(record), self.conditionPercent, leftX, colWidth, conditionColor)
    drawStatusBar(getText("IGUI_VCM_User_Manager_lblVehicleFuel"), formatFuel(record), self.fuelPercent, rightX, colWidth, { r = 0.31, g = 0.57, b = 0.76 })

    local footerText
    if self.canManageSelected then
        footerText = getText("IGUI_VCM_User_Manager_OwnerEditable")
    else
        footerText = getText("IGUI_VCM_User_Manager_SharedReadOnlyHint")
    end
    WHSkin.Journal.text(self, WHSkin.Journal.fit(footerText, UIFont.Small, 22 * scale, self.width - l.margin * 2),
        l.margin, self.btnModify.y - math.floor(36 * scale), UIFont.Small, WHSkin.Ink.TextMuted, 22 * scale, false)
end

function VCM.UI.UserManagerMain:new(x, y, width, height)
    local originalHeight=height
    height=math.min(getCore():getScreenHeight()-30,height+WHSkin.headerInset(width / 1400))
    y=math.max(15,y-(height-originalHeight)/2)
    local o = ISCollapsableWindow:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.showBackground = true
    o.backgroundColor = { r = 0.07, g = 0.075, b = 0.07, a = 0.98 }
    o.showBorder = true
    o.borderColor = { r = 0.35, g = 0.35, b = 0.35, a = 1 }
    o.title = "" -- Branded title is rendered by WHSkin.chrome; avoid vanilla duplicate.
    o.whScale = width / 1400
    o.width = width
    o.height = height
    o.visibleTarget = o
    o.moveWithMouse = true
    o.pin = true
    o.focusTail = nil
    o.whTitle = getText("IGUI_VCM_WindowTitle")
    o.whByline = getText("IGUI_MewrenJournal_Byline")
    o.whCenterTitleOnly = false
    o.whHideHeaderArt = false
    o:setResizable(false)
    o:setDrawFrame(false)
    return o
end
