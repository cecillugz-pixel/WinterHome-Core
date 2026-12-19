require "MewrenTrading/settings"
require "MewrenTrading/client_api"
pcall(require, "Vehicles/ISUI/ISVehicleMechanics")
require "TimedActions/ISBaseTimedAction"

if YeseMarket.VehicleTicketLoaded then
    return
end
YeseMarket.VehicleTicketLoaded = true

YeseMarket.VehicleTicketAction = ISBaseTimedAction:derive("YeseMarketVehicleTicketAction")

function YeseMarket.VehicleTicketAction:isValid()
    return self.item and YeseMarket.IsVehicleTicketInInventory(self.character, self.item)
end

function YeseMarket.VehicleTicketAction:update() end

function YeseMarket.VehicleTicketAction:start()
    self:setActionAnim("Loot")
end

function YeseMarket.VehicleTicketAction:stop()
    ISBaseTimedAction.stop(self)
end

function YeseMarket.VehicleTicketAction:perform()
    local itemId = self.item.getID and self.item:getID() or (self.item.getId and self.item:getId())
    if itemId ~= nil then
        YeseMarket.SendMarketCommand("SpawnVehicle", { itemId = tostring(itemId) })
    end
    ISBaseTimedAction.perform(self)
end

function YeseMarket.VehicleTicketAction:new(character, item)
    local o = ISBaseTimedAction.new(self, character)
    o.item = item
    o.maxTime = 80
    return o
end

local function firstRepairTool(player)
    local items = YeseMarket.FindInventoryItems(player, YeseMarket.Const.VEHICLE_REPAIR_TOOL_TYPE, 1)
    return items and items[1] or nil
end

local function itemObjectId(item)
    if not item then
        return nil
    end
    local methods = { "getID", "getId", "getKeyId" }
    for _, method in ipairs(methods) do
        if item[method] then
            local ok, value = pcall(function()
                return item[method](item)
            end)
            if ok and value ~= nil and tostring(value) ~= "" then
                return tostring(value)
            end
        end
    end
    return nil
end

local function repairToolUses(item)
    local maxUses = math.max(1, math.floor(tonumber(YeseMarket.Const.VEHICLE_REPAIR_TOOL_MAX_USES) or 10))
    if item and item.getUseDelta then
        local ok, useDelta = pcall(function()
            return item:getUseDelta()
        end)
        useDelta = tonumber(ok and useDelta or nil)
        if useDelta and useDelta > 0 then
            maxUses = math.max(1, math.floor((1 / useDelta) + 0.0001))
        end
    end
    if not item then
        return 0, maxUses
    end
    local uses = nil
    if item.getCurrentUses then
        local ok, value = pcall(function()
            return item:getCurrentUses()
        end)
        value = math.floor(tonumber(ok and value or nil) or -1)
        if value >= 0 then
            uses = value
        end
    end
    if uses == nil and item.getCurrentUsesFloat and item.getUseDelta then
        local ok, currentUsesFloat, useDelta = pcall(function()
            return item:getCurrentUsesFloat(), item:getUseDelta()
        end)
        currentUsesFloat = tonumber(ok and currentUsesFloat or nil)
        useDelta = tonumber(ok and useDelta or nil)
        if currentUsesFloat and useDelta and useDelta > 0 then
            uses = math.floor((currentUsesFloat / useDelta) + 0.0001)
        end
    end
    if uses == nil then
        uses = 0
    end
    uses = math.max(0, math.min(maxUses, math.floor(uses)))
    return uses, maxUses
end

function YeseMarket.ApplyVehicleRepairToolUses(playerObj, args)
    args = type(args) == "table" and args or {}
    local remaining = math.floor(tonumber(args.remaining or args.uses) or -1)
    if remaining < 0 then
        return
    end
    local maxUses = math.max(1, math.floor(tonumber(args.max or YeseMarket.Const.VEHICLE_REPAIR_TOOL_MAX_USES) or 10))
    remaining = math.max(0, math.min(maxUses, remaining))
    local targetId = tostring(args.itemId or args.item or "")
    local items = YeseMarket.FindInventoryItems(playerObj, YeseMarket.Const.VEHICLE_REPAIR_TOOL_TYPE)
    local fallback = nil
    local target = nil
    for _, item in ipairs(items or {}) do
        fallback = fallback or item
        if targetId ~= "" and itemObjectId(item) == targetId then
            target = item
            break
        end
    end
    local item = target
    if not item and targetId == "" then
        item = fallback
    end
    if not item then
        return
    end
    if item.setUsedDelta and item.getUseDelta then
        pcall(function()
            item:setUsedDelta(math.max(0, math.min(1, remaining * item:getUseDelta())))
        end)
    end
    if item.getContainer then
        local ok, container = pcall(function()
            return item:getContainer()
        end)
        if ok and container and container.setDrawDirty then
            pcall(function()
                container:setDrawDirty(true)
            end)
        end
    end
end

local function partNeedsRepair(part)
    if not part or not part.getCondition then
        return false
    end
    if math.floor(tonumber(part:getCondition()) or 100) >= 100 then
        return false
    end
    -- 实际安装了配件且耐久未满的部位可修
    local okItem, item = pcall(function()
        return part:getInventoryItem()
    end)
    if okItem and item ~= nil then
        return true
    end
    -- 引擎/加热器/警灯/车门车窗等内置组件不可拆装（模板无 itemType），
    -- getInventoryItem 恒为 nil，按无 itemType 放行
    if not part.getItemType then
        return false
    end
    local okType, itemTypes = pcall(function()
        return part:getItemType()
    end)
    if not okType then
        return false
    end
    if itemTypes == nil then
        return true
    end
    if itemTypes.isEmpty and itemTypes:isEmpty() then
        return true
    end
    return false
end

local function canRepairPartWithTool(playerObj, part)
    if not playerObj or not partNeedsRepair(part) then
        return false, nil, 0, 0
    end
    local item = firstRepairTool(playerObj)
    local uses, maxUses = repairToolUses(item)
    return item ~= nil and uses > 0, item, uses, maxUses
end

local function useVehicleRepairTool(playerObj, part)
    if not playerObj or not part or not part.getVehicle or not part.getId then
        return
    end
    local canRepair = canRepairPartWithTool(playerObj, part)
    if not canRepair then
        YeseMarket.Say(playerObj, "VehicleRepairNeedTool")
        return
    end
    local vehicle = part:getVehicle()
    if not vehicle or not vehicle.getId then
        YeseMarket.Say(playerObj, "VehicleRepairNoVehicle")
        return
    end
    YeseMarket.SendMarketCommand("RepairVehiclePart", {
        vehicle = vehicle:getId(),
        part = part:getId(),
    })
end

local function addVehicleRepairPartOption(mechanics, part)
    if not mechanics or not mechanics.context or not part then
        return
    end
    if not partNeedsRepair(part) then
        return
    end
    local playerObj = getSpecificPlayer and getSpecificPlayer(mechanics.playerNum) or mechanics.chr
    local canRepair = canRepairPartWithTool(playerObj, part)
    local label = YeseMarket.Text("UseVehicleRepairTool")
    local option = mechanics.context:addOption(label, playerObj, useVehicleRepairTool, part)
    if not canRepair then
        option.notAvailable = true
    end
    mechanics.context:setVisible(true)
end

if ISVehicleMechanics and ISVehicleMechanics.doPartContextMenu and not YeseMarket.VehicleRepairPartMenuPatched then
    YeseMarket.VehicleRepairPartMenuPatched = true
    local originalDoPartContextMenu = ISVehicleMechanics.doPartContextMenu
    function ISVehicleMechanics:doPartContextMenu(part, x, y)
        originalDoPartContextMenu(self, part, x, y)
        if part then
            addVehicleRepairPartOption(self, part)
        end
    end
end

local function vehicleSkinCount(vehicle)
    if not vehicle or not vehicle.getSkinCount then
        return 0
    end
    local ok, value = pcall(function()
        return vehicle:getSkinCount()
    end)
    value = math.floor(tonumber(ok and value or 0) or 0)
    if value < 0 then
        return 0
    end
    return value
end

local function vehicleSkinIndex(vehicle)
    if not vehicle or not vehicle.getSkinIndex then
        return -1
    end
    local ok, value = pcall(function()
        return vehicle:getSkinIndex()
    end)
    if not ok then
        return -1
    end
    return math.floor(tonumber(value) or -1)
end

local skinToolUsePending = false
local skinToolUsePendingAt = 0
local SKIN_TOOL_PENDING_MS = 3000

local function skinToolResultKey(key)
    return key == "VehicleSkinNoVehicle"
        or key == "VehicleSkinUnavailable"
        or key == "VehicleSkinAlreadyApplied"
        or key == "VehicleSkinNeedTool"
        or key == "VehicleSkinFailed"
        or key == "VehicleSkinChanged"
end

function YeseMarket.NoteVehicleSkinResult(key)
    if skinToolResultKey(tostring(key or "")) then
        skinToolUsePending = false
        skinToolUsePendingAt = 0
    end
end

local function skinToolNowMs()
    if not getTimestampMs then
        return 0
    end
    local ok, value = pcall(getTimestampMs)
    if not ok then
        return 0
    end
    return math.floor(tonumber(value) or 0)
end

local function skinToolUseBlocked()
    if skinToolUsePending ~= true then
        return false
    end
    local nowMs = skinToolNowMs()
    if nowMs > 0 and skinToolUsePendingAt > 0 and nowMs - skinToolUsePendingAt >= SKIN_TOOL_PENDING_MS then
        skinToolUsePending = false
        skinToolUsePendingAt = 0
        return false
    end
    return true
end

local function useVehicleSkinTool(playerObj, vehicle, skinIndex)
    if skinToolUseBlocked() then
        return
    end
    skinToolUsePending = true
    skinToolUsePendingAt = skinToolNowMs()
    if not playerObj or not vehicle or not vehicle.getId then
        skinToolUsePending = false
        skinToolUsePendingAt = 0
        return
    end
    local items = YeseMarket.FindInventoryItems(playerObj, YeseMarket.Const.VEHICLE_SKIN_TOOL_TYPE, 1)
    if not items or not items[1] then
        skinToolUsePending = false
        skinToolUsePendingAt = 0
        YeseMarket.Say(playerObj, "VehicleSkinNeedTool")
        return
    end
    local sent = YeseMarket.SendMarketCommand("ChangeVehicleSkin", {
        vehicle = vehicle:getId(),
        skin = skinIndex,
    })
    if sent ~= true then
        skinToolUsePending = false
        skinToolUsePendingAt = 0
    end
end

local function addVehicleSkinMenu(player, context, vehicle)
    if not context or not context.addOption or not vehicle or not ISContextMenu then
        return
    end
    local playerObj = getSpecificPlayer and getSpecificPlayer(player) or nil
    if not playerObj then
        return
    end
    if skinToolUseBlocked() then
        return
    end
    local items = YeseMarket.FindInventoryItems(playerObj, YeseMarket.Const.VEHICLE_SKIN_TOOL_TYPE, 1)
    if not items or not items[1] then
        return
    end
    local parent = context:addOption(YeseMarket.Text("UseVehicleSkinTool"), nil, nil)
    local submenu = ISContextMenu:getNew(context)
    context:addSubMenu(parent, submenu)
    local count = vehicleSkinCount(vehicle)
    if count <= 1 then
        local option = submenu:addOption(YeseMarket.Text("VehicleSkinNone"), nil, nil)
        option.notAvailable = true
        return
    end
    local current = vehicleSkinIndex(vehicle)
    local index = 0
    while index < count do
        local labelKey = "VehicleSkinOption"
        if current == index then
            labelKey = "VehicleSkinCurrent"
        end
        local option = submenu:addOption(YeseMarket.Text(labelKey, index + 1), playerObj, useVehicleSkinTool, vehicle, index)
        if current == index then
            option.notAvailable = true
        end
        index = index + 1
    end
end

local TICKET_TYPE = YeseMarket.Const and YeseMarket.Const.TICKET_TYPE or "YeseMarket.VehicleTicket"
local ticketScanAttached = false
local ticketScanDirty = false
local ticketLastScanMs = -10000
local TICKET_SCAN_MIN_INTERVAL_MS = 500

local function scriptText(script, methodName)
    if not script or not script[methodName] then
        return nil
    end
    local ok, value = pcall(function() return script[methodName](script) end)
    if ok and value ~= nil and tostring(value) ~= "" then
        return tostring(value)
    end
    return nil
end

local function localizedBoundVehicleName(scriptName)
    if scriptName == nil or tostring(scriptName) == "" or getScriptManager == nil then
        return nil
    end
    local manager = getScriptManager()
    if not manager or not manager.getVehicle then
        return nil
    end
    local okScript, script = pcall(function() return manager:getVehicle(tostring(scriptName)) end)
    if not okScript or not script then
        return nil
    end
    local modelName = scriptText(script, "getCarModelName") or scriptText(script, "getName")
    if modelName == nil or getText == nil then
        return modelName
    end
    local key = "IGUI_VehicleName" .. modelName
    local ok, value = pcall(function() return getText(key) end)
    if not ok or value == nil or tostring(value) == "" or tostring(value) == key then
        return modelName
    end
    local shortName = scriptText(script, "getName") or ""
    if string.find(shortName, "Burnt", 1, true) then
        local burntKey = "IGUI_VehicleNameBurntCar"
        local okBurnt, burnt = pcall(function() return getText(burntKey, tostring(value)) end)
        if okBurnt and burnt ~= nil and tostring(burnt) ~= "" and tostring(burnt) ~= burntKey then
            return tostring(burnt)
        end
    end
    return tostring(value)
end

local function expectedTicketName(item)
    local modData = nil
    if item.getModData then
        local ok, value = pcall(function() return item:getModData() end)
        if ok then
            modData = value
        end
    end
    local scriptName = modData and modData.vehicleScript or nil
    if scriptName == nil or tostring(scriptName) == "" then
        return nil
    end
    local vehicleName = localizedBoundVehicleName(scriptName)
    if vehicleName == nil or vehicleName == "" or getText == nil then
        return nil
    end
    local key = "IGUI_YeseMarket_VehicleTicketName"
    local ok, value = pcall(function() return getText(key, vehicleName) end)
    if ok and type(value) == "string" and value ~= "" and value ~= key then
        return value
    end
    return nil
end

local function currentItemName(item)
    if not item.getName then
        return ""
    end
    local ok, value = pcall(function() return item:getName() end)
    if ok and value ~= nil then
        return tostring(value)
    end
    return ""
end

local function writeTicketName(item, name)
    if not name or name == "" or currentItemName(item) == name then
        return
    end
    if item.setName then
        pcall(function() item:setName(name) end)
    end
    if item.setCustomName then
        pcall(function() item:setCustomName(true) end)
    end
    if item.syncItemFields then
        pcall(function() item:syncItemFields() end)
    end
end

local function applyLocalTicketName(item)
    if not item or not item.getFullType then
        return
    end
    local okType, fullType = pcall(function() return item:getFullType() end)
    if not okType or fullType ~= TICKET_TYPE then
        return
    end
    local expected = expectedTicketName(item)
    if expected then
        writeTicketName(item, expected)
        return
    end
    local current = currentItemName(item)
    if current ~= "Vehicle Voucher" and current ~= "IGUI_YeseMarket_VehicleTicketName" then
        return
    end
    if getItemNameFromFullType == nil then
        return
    end
    local ok, translated = pcall(function() return getItemNameFromFullType(TICKET_TYPE) end)
    if ok and type(translated) == "string" and translated ~= "" and translated ~= current and translated ~= TICKET_TYPE then
        writeTicketName(item, translated)
    end
end

local function scanItemList(items)
    if not items or not items.size or not items.get then
        return
    end
    local index = 0
    local count = items:size()
    while index < count do
        applyLocalTicketName(items:get(index))
        index = index + 1
    end
end

local function _getInventory(player) return player:getInventory() end
local function _getItems(inventory) return inventory:getItems() end
local function _getWorldObjects(square) return square:getWorldObjects() end
local function _getWorldItem(worldObject) return worldObject:getItem() end

local function refreshLocalTicketNames()
    if getSpecificPlayer == nil then
        return
    end
    local player = getSpecificPlayer(0)
    if not player then
        return
    end
    if player.getInventory then
        local ok, inventory = pcall(_getInventory, player)
        if ok and inventory and inventory.getItems then
            local okItems, items = pcall(_getItems, inventory)
            if okItems then
                scanItemList(items)
            end
        end
    end
    if getCell == nil or not player.getCurrentSquare then
        return
    end
    local square = player:getCurrentSquare()
    local cell = getCell()
    if not square or not cell or not cell.getGridSquare then
        return
    end
    local originX = square:getX()
    local originY = square:getY()
    local originZ = square:getZ()
    local dx = -1
    while dx <= 1 do
        local dy = -1
        while dy <= 1 do
            local nearby = cell:getGridSquare(originX + dx, originY + dy, originZ)
            if nearby and nearby.getWorldObjects then
                local okObjects, objects = pcall(_getWorldObjects, nearby)
                if okObjects and objects and objects.size and objects.get then
                    local index = 0
                    local count = objects:size()
                    while index < count do
                        local worldObject = objects:get(index)
                        if worldObject and worldObject.getItem then
                            local okItem, item = pcall(_getWorldItem, worldObject)
                            if okItem then
                                applyLocalTicketName(item)
                            end
                        end
                        index = index + 1
                    end
                end
            end
            dy = dy + 1
        end
        dx = dx + 1
    end
end

local _runTicketNameScanTick
local function _detachTicketScanTick()
    if not ticketScanAttached then return end
    if Events and Events.OnTick and type(Events.OnTick.Remove) == "function" then
        pcall(Events.OnTick.Remove, _runTicketNameScanTick)
    end
    ticketScanAttached = false
end

local function _nowTicketMs()
    if getTimestampMs then return getTimestampMs() end
    if getTimestamp then return getTimestamp() * 1000 end
    return 0
end

_runTicketNameScanTick = function()
    if not ticketScanDirty then
        _detachTicketScanTick()
        return
    end
    local now = _nowTicketMs()
    if now < ticketLastScanMs then ticketLastScanMs = now - TICKET_SCAN_MIN_INTERVAL_MS end
    if now - ticketLastScanMs < TICKET_SCAN_MIN_INTERVAL_MS then
        return
    end
    ticketScanDirty = false
    ticketLastScanMs = now
    refreshLocalTicketNames()
    if not ticketScanDirty then
        _detachTicketScanTick()
    end
end

local function scheduleTicketNameRefresh()
    ticketScanDirty = true
    if ticketScanAttached then return end
    if Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        if pcall(Events.OnTick.Add, _runTicketNameScanTick) then
            ticketScanAttached = true
            return
        end
    end
    ticketScanDirty = false
    refreshLocalTicketNames()
end

local function _resetTicketScanState()
    ticketScanDirty = false
    ticketLastScanMs = -10000
    _detachTicketScanTick()
end

if Events then
    if Events.OnGameStart then Events.OnGameStart.Add(scheduleTicketNameRefresh) end
    if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(scheduleTicketNameRefresh) end
    if Events.OnContainerUpdate then Events.OnContainerUpdate.Add(scheduleTicketNameRefresh) end
    if Events.OnFillInventoryObjectContextMenu then Events.OnFillInventoryObjectContextMenu.Add(scheduleTicketNameRefresh) end
    if Events.OnFillWorldObjectContextMenu then Events.OnFillWorldObjectContextMenu.Add(scheduleTicketNameRefresh) end
    if Events.OnServerCommand then
        Events.OnServerCommand.Add(function(moduleName)
            local mod = (YeseMarket and YeseMarket.Protocol and YeseMarket.Protocol.Module) or "YeseMarket"
            if moduleName == mod then scheduleTicketNameRefresh() end
        end)
    end
    if Events.OnDisconnect then Events.OnDisconnect.Add(_resetTicketScanState) end
    if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(_resetTicketScanState) end
end

pcall(require, "Vehicles/ISUI/ISVehicleMenu")
if ISVehicleMenu and ISVehicleMenu.FillMenuOutsideVehicle and not YeseMarket.VehicleSkinMenuPatched then
    YeseMarket.VehicleSkinMenuPatched = true
    local originalFillMenuOutsideVehicle = ISVehicleMenu.FillMenuOutsideVehicle
    function ISVehicleMenu.FillMenuOutsideVehicle(player, context, vehicle, test)
        originalFillMenuOutsideVehicle(player, context, vehicle, test)
        addVehicleSkinMenu(player, context, vehicle)
    end
end
