-- Capture/restore only the vehicle body and installed parts. Cargo is never cloned.
if isClient() then return end
require "VCMStorage/Core"
require "VCMStorage/Json"
local M = VCMStorage
local copy = M.Json.copy
local Snapshot = {}
M.Snapshot = Snapshot

Snapshot.VERSION = 1
Snapshot.BLOOD = { "Front", "Rear", "Left", "Right" } -- BaseVehicle.bloodIntensity ids (BaseVehicle.java:6265)

-- Same rule as ISVehicleMenu.getVehicleDisplayName (client only), falling back to the script name.
function Snapshot.displayName(vehicle)
    local sc = vehicle:getScript()
    if not sc then return vehicle:getScriptName() end
    local name = sc:getName()
    local text = getTextOrNull("IGUI_VehicleName" .. (sc:getCarModelName() or name))
    if string.find(name, "Burnt") then
        local unburnt = getTextOrNull("IGUI_VehicleName" .. string.gsub(name, "Burnt", ""))
        text = getText("IGUI_VehicleNameBurntCar", unburnt or text or name)
    end
    return text or vehicle:getScriptName()
end

-- modData as the engine would save it; values it would drop (userdata, functions, e.g. damnlib's `_vehicle`)
-- are left out and their paths appended to `skipped`.
local function modDataOf(obj, path, skipped)
    if obj:hasModData() then return M.Json.storable(obj:getModData(), path, skipped) end
    return nil
end

local function capturePart(part, skipped)
    local id = part:getId()
    local ps = { cond = part:getCondition() }
    local item = part:getInventoryItem()
    if item then
        ps.item = item:getFullType()
        ps.icond = item:getCondition()
        ps.imodData = modDataOf(item, "parts." .. id .. ".imodData", skipped)
        if item:IsDrainable() then ps.uses = item:getCurrentUsesFloat() end
    end
    ps.modData = modDataOf(part, "parts." .. id .. ".modData", skipped)
    local inv = part:getItemContainer()
    if inv then
        ps.cap = inv:getCapacity()
    elseif part:isContainer() then
        ps.amount = part:getContainerContentAmount() -- fuel, air; also kept in part modData.contentAmount
    end
    local door = part:getDoor()
    if door then ps.door = { open = door:isOpen(), locked = door:isLocked(), broken = door:isLockBroken() } end
    local win = part:getWindow()
    if win then ps.window = { open = win:isOpen() } end
    local light = part:getLight()
    if light then ps.light = light:getActive() end
    return ps
end

-- Plain table of everything we restore. snap.skipped lists modData paths the engine would not persist either.
function Snapshot.capture(vehicle)
    local key = vehicle:getCurrentKey()
    local snap = {
        v = Snapshot.VERSION,
        script = vehicle:getScriptName(),
        name = Snapshot.displayName(vehicle),
        skin = vehicle:getSkinIndex(),
        hsv = { vehicle:getColorHue(), vehicle:getColorSaturation(), vehicle:getColorValue() },
        rust = vehicle:getRust(),
        blood = {},
        engine = { vehicle:getEngineQuality(), vehicle:getEngineLoudness(), vehicle:getEnginePower() },
        keyId = vehicle:getKeyId(),
        -- a key in the ignition goes with the car (Pack leaves it there); Snapshot.restore puts a new one in, with
        -- the name the player gave it, if any (the client sets that name: capped, vanilla's rename box takes 28)
        ignition = key ~= nil,
        keyName = key and key:isCustomName() and string.sub(key:getName(), 1, 64) or nil,
        hotwired = vehicle:isHotwired(),
        alarmed = vehicle:isAlarmed(),
        headlights = vehicle:getHeadlightsOn(),
        parts = {},
        skipped = {},
    }
    snap.modData = modDataOf(vehicle, "modData", snap.skipped)
    for _, id in ipairs(Snapshot.BLOOD) do snap.blood[id] = vehicle:getBloodIntensity(id) end
    local total, count = 0, 0
    for i = 0, vehicle:getPartCount() - 1 do
        local part = vehicle:getPartByIndex(i)
        local ps = capturePart(part, snap.skipped)
        snap.parts[part:getId()] = ps
        local types = part:getItemType()
        total = total + ((types and not types:isEmpty() and not ps.item) and 0 or ps.cond)
        count = count + 1
    end
    local status = Snapshot.fuelStatus(vehicle) or {}
    if count > 0 then status.LastConditionPercent = math.max(0, math.min(100, math.floor(total / count * 10 + 0.5) / 10)) end
    status.LastStatusUpdateDateTime = getTimestamp()
    return snap, status
end

-- Position-only driving samples need no part traversal to read fuel.
function Snapshot.fuelStatus(vehicle)
    local ok, tank = pcall(function() return vehicle:getGasTank() end)
    if not ok or not tank then
        local fallback, value = pcall(function() return vehicle:getPartById("GasTank") end)
        tank = fallback and value or nil
    end
    if not tank then return nil end
    local amount, capacity = tonumber(tank:getContainerContentAmount()), tonumber(tank:getContainerCapacity())
    if not amount or not capacity or capacity <= 0 then return nil end
    local function round(n) return math.floor(n * 10 + 0.5) / 10 end
    return { LastFuelAmount = round(math.max(0, amount)), LastFuelCapacity = round(capacity),
        LastFuelPercent = math.max(0, math.min(100, round(amount / capacity * 100))),
        LastStatusUpdateDateTime = getTimestamp() }, tank:getId(), amount
end

local function replaceModData(md, src)
    local keys = {}
    for k in pairs(md) do keys[#keys + 1] = k end
    for _, k in ipairs(keys) do md[k] = nil end
    if src then
        for k, v in pairs(src) do md[k] = copy(v) end
    end
end

local function callPartLua(vehicle, part, tableName, ...)
    local t = part:getTable(tableName)
    if not (t and t.complete) then return end
    local ok, err = pcall(VehicleUtils.callLua, t.complete, vehicle, part, ...)
    if not ok then M.log("part " .. part:getId() .. " " .. tableName .. ".complete failed: " .. tostring(err)) end
end

-- Condition and modData as captured. Runs again once every part is in: an install hook may write other parts
-- (tsarslib Tuning2 guards park the condition of the parts they protect in that part's modData and set it to 100).
local function restoreState(part, ps)
    part:setCondition(ps.cond) -- also writes item condition
    local item = part:getInventoryItem()
    if item and ps.icond then item:setConditionNoSound(ps.icond) end
    replaceModData(part:getModData(), ps.modData)
end

local function restorePart(vehicle, part, ps)
    -- hooks read the original modData: tsarslib Tuning2 takes the item back out of a slot whose tuning2 names no model
    -- (ATATuning2Utils.ModelByModData), and in a fresh spawn it names none unless that slot rolled a random part
    replaceModData(part:getModData(), ps.modData)
    local cur = part:getInventoryItem()
    local item = nil
    if ps.item then
        item = cur
        if not item or item:getFullType() ~= ps.item then item = instanceItem(ps.item) end
        if item then
            item:setConditionNoSound(ps.icond or ps.cond)
            replaceModData(item:getModData(), ps.imodData)
            part:setInventoryItem(item) -- recomputes capacity from item condition, model flags
            callPartLua(vehicle, part, "install") -- KI5/damnlib switch models here
        else
            if cur then
                part:setInventoryItem(nil)
                callPartLua(vehicle, part, "uninstall", cur)
            end
            error("part " .. part:getId() .. ": item type missing " .. tostring(ps.item))
        end
    elseif cur then
        part:setInventoryItem(nil)
        callPartLua(vehicle, part, "uninstall", cur)
    end
    restoreState(part, ps)
    if item and ps.uses then item:setCurrentUsesFloat(ps.uses) end
    if ps.amount then
        part:setContainerContentAmount(ps.amount, true, true)
        -- Physics-only (Bullet native); a dedicated server has no Bullet and throws UnsatisfiedLinkError.
        local wi = part:getWheelIndex()
        local capacity = part:getContainerCapacity()
        if not isServer() and wi >= 0 and capacity > 0 then vehicle:setTireInflation(wi, ps.amount / capacity) end
    end
    -- door/window/light last: InstallComplete.Door unlocks the door (Vehicles.lua:960-967)
    local door = part:getDoor()
    if door and ps.door then
        door:setOpen(ps.door.open == true)
        door:setLocked(ps.door.locked == true)
        door:setLockBroken(ps.door.broken == true)
    end
    local win = part:getWindow()
    if win and ps.window then win:setOpen(ps.window.open == true) end
    local light = part:getLight()
    if light and ps.light ~= nil then light:setActive(ps.light == true) end
end

local function transmitAll(vehicle)
    vehicle:transmitEngine()
    vehicle:transmitRust() -- flag 4096 carries skin, HSV, rust, blood, hotwired, alarmed together
    vehicle:transmitColorHSV()
    vehicle:transmitSkinIndex()
    vehicle:transmitBlood()
    vehicle:transmitAlarmed()
    for i = 0, vehicle:getPartCount() - 1 do
        local part = vehicle:getPartByIndex(i)
        vehicle:transmitPartItem(part)
        vehicle:transmitPartCondition(part)
        vehicle:transmitPartModData(part)
        vehicle:transmitPartUsedDelta(part)
        if part:getDoor() then vehicle:transmitPartDoor(part) end
        if part:getWindow() then vehicle:transmitPartWindow(part) end
        if part:getLight() then vehicle:transmitPartLight(part) end
    end
end

-- First field Snapshot.restore needs that is missing or malformed, or nil. Unpack.spawn checks it before spawning,
-- so a truncated or hand-edited record fails cleanly instead of throwing after the vehicle already exists.
function Snapshot.missing(snap)
    if type(snap.script) ~= "string" then return "script" end
    if type(snap.keyId) ~= "number" then return "keyId" end
    if type(snap.rust) ~= "number" then return "rust" end
    if type(snap.parts) ~= "table" then return "parts" end
    for _, k in ipairs({ "hsv", "engine" }) do
        local t = snap[k]
        if type(t) ~= "table" or type(t[1]) ~= "number" or type(t[2]) ~= "number" or type(t[3]) ~= "number" then
            return k
        end
    end
    return nil
end

-- Writes the snapshot onto a freshly spawned vehicle in the same tick (before its first full update).
-- Part containers are emptied (spawn loot, random glovebox key); never clone cargo.
-- opts.transmit: also flag every transmit* afterwards (test knob; the first full update already carries all).
local function isDamnManagedVehicle(vehicle, md)
    if not (DAMN and DAMN.Parts) then return false end
    if md and md["damnlib_migrated"] then return true end
    local script = vehicle and vehicle:getScript()
    if not script then return false end
    local fullName = script:getFullName()
    if fullName and DAMN.vehicleIsManaged and DAMN:vehicleIsManaged(fullName) then
        return true
    end
    local loaded = DAMN.Parts.loadedByVehicleScript
    if loaded then
        if fullName and loaded[fullName] ~= nil then return true end
        local shortName = script:getName()
        if shortName and loaded[shortName] ~= nil then return true end
    end
    return false
end

function Snapshot.restore(vehicle, snap, opts)
    vehicle:setKeyId(snap.keyId)
    if snap.skin and snap.skin >= 0 then vehicle:setSkinIndex(snap.skin) end
    vehicle:setColorHSV(snap.hsv[1], snap.hsv[2], snap.hsv[3])
    vehicle:setRust(snap.rust)
    for id, v in pairs(snap.blood or {}) do vehicle:setBloodIntensity(id, v) end
    vehicle:setEngineFeature(snap.engine[1], snap.engine[2], snap.engine[3])
    vehicle:setHotwired(snap.hotwired == true)
    vehicle:setAlarmed(snap.alarmed == true)
    -- the key the car had in its ignition: a new one with the same keyId and colour (createVehicleKey, named like vanilla
    -- unless the player renamed it). The first full update carries it (BaseVehicle.save writes the ignition key item).
    if snap.ignition then
        -- only another MOD's spawn key can be there: made before setKeyId above, it fits nothing
        local stray = vehicle:getCurrentKey()
        local box = stray and stray:getContainer()
        if box then box:Remove(stray) end
        local key = vehicle:createVehicleKey()
        if key and type(snap.keyName) == "string" then
            key:setName(snap.keyName)
            key:setCustomName(true) -- after setName: it copies the name into modData (InventoryItem.java:3256-3258)
        end
        vehicle:setCurrentKey(key)
    end
    -- before the parts so install.complete sees the original data, again after to undo what it wrote
    -- (damnlib migrates/saves vehicle modData from its part hooks)
    replaceModData(vehicle:getModData(), snap.modData)
    local itemSlots = {}
    for i = 0, vehicle:getPartCount() - 1 do
        local part = vehicle:getPartByIndex(i)
        local ps = snap.parts[part:getId()]
        local types = part:getItemType()
        if ps then
            restorePart(vehicle, part, ps)
        elseif types and not types:isEmpty() then
            local generated = part:getInventoryItem()
            if generated then
                part:setInventoryItem(nil)
                callPartLua(vehicle, part, "uninstall", generated)
            end
        end
        if types and not types:isEmpty() then
            itemSlots[#itemSlots + 1] = part:getId()
        end
        local inv = part:getItemContainer()
        if inv then inv:removeAllItems() end
    end
    for i = 0, vehicle:getPartCount() - 1 do
        local part = vehicle:getPartByIndex(i)
        local ps = snap.parts[part:getId()]
        if ps then restoreState(part, ps) end
    end
    local md = vehicle:getModData()
    replaceModData(md, snap.modData)
    -- damnlib's client Init installs a random default into any empty slot missing defaultPartSet_<part>
    -- (damnlib DAMN_Parts.lua:345-415). Stamp every item-bearing slot on DAMN-managed vehicles so both
    -- snapshot-empty slots and parts uninstalled later stay empty, without polluting vanilla vehicles.
    if isDamnManagedVehicle(vehicle, md) then
        for _, id in ipairs(itemSlots) do md["defaultPartSet_" .. id] = "true" end
    end
    vehicle:setHeadlightsOn(snap.headlights == true)
    vehicle:updatePartStats()
    vehicle:updateBulletStats()
    vehicle:doDamageOverlay()
    if opts and opts.transmit then transmitAll(vehicle) end
end

return Snapshot
