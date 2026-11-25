require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"
require "MewrenTrading/state_sync"
pcall(require, "Vehicles/Vehicles")

if YeseMarketServer.VehiclesLoaded then
    return
end
YeseMarketServer.VehiclesLoaded = true

local C = YeseMarketServer.Const
local S2C = ((YeseMarket and YeseMarket.Protocol) and YeseMarket.Protocol.S2C) or {}
local MAX_COMMAND_NUMBER = YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647
local function vehicleSquare(vehicle)
    if not vehicle or not vehicle.getSquare then
        return nil
    end
    local ok, square = pcall(function()
        return vehicle:getSquare()
    end)
    if ok then
        return square
    end
    return nil
end

local function playerDirection(player)
    if player and player.getDir then
        local ok, dir = pcall(function()
            return player:getDir()
        end)
        if ok and dir then
            return dir
        end
    end
    return IsoDirections and IsoDirections.S or nil
end

local function directionOffset(dir)
    if not IsoDirections or not dir then
        return 0, 1
    end
    if dir == IsoDirections.N then return 0, -1 end
    if dir == IsoDirections.S then return 0, 1 end
    if dir == IsoDirections.E then return 1, 0 end
    if dir == IsoDirections.W then return -1, 0 end
    if dir == IsoDirections.NE then return 1, -1 end
    if dir == IsoDirections.NW then return -1, -1 end
    if dir == IsoDirections.SE then return 1, 1 end
    if dir == IsoDirections.SW then return -1, 1 end
    return 0, 1
end

local function squareHasVehicle(square)
    if not square or not square.getVehicleContainer then
        return false
    end
    local ok, vehicle = pcall(function()
        return square:getVehicleContainer()
    end)
    return ok and vehicle ~= nil
end

local function squareIsBlocked(square)
    if not square then
        return true
    end
    if squareHasVehicle(square) then
        return true
    end
    local checks = {
        { method = "isSolid", failWhen = true },
        { method = "isSolidTrans", failWhen = true },
    }
    for _, check in ipairs(checks) do
        if square[check.method] then
            local ok, value = pcall(function()
                return square[check.method](square)
            end)
            if ok and value == check.failWhen then
                return true
            end
        end
    end
    if square.isFree then
        local ok, free = pcall(function()
            return square:isFree(false)
        end)
        if ok and not free then
            return true
        end
    end
    return false
end

local MAX_SPAWN_CANDIDATES = 32
local getWorldSquare = getSquare

local function lookupSpawnSquare(x, y, z)
    -- Dedicated servers resolve spawn squares through ServerMap, matching
    -- IsoChunk.doSpawnedVehiclesInInvalidPosition / AddVehicleCommand.
    if ServerMap ~= nil then
        local instance = ServerMap.instance
        if instance ~= nil and instance.getGridSquare then
            local okServer, serverSquare = pcall(function()
                return instance:getGridSquare(x, y, z)
            end)
            if okServer and serverSquare then
                return serverSquare
            end
        end
    end
    if getCell then
        local cell = getCell()
        if cell and cell.getGridSquare then
            local ok, square = pcall(function()
                return cell:getGridSquare(x, y, z)
            end)
            if ok and square then
                return square
            end
        end
    end
    if getWorldSquare then
        local okGlobal, globalSquare = pcall(function()
            return getWorldSquare(x, y, z)
        end)
        if okGlobal and globalSquare then
            return globalSquare
        end
    end
    return nil
end

local function squareKey(square)
    if not square or not square.getX or not square.getY or not square.getZ then
        return nil
    end
    local ok, x, y, z = pcall(function()
        return square:getX(), square:getY(), square:getZ()
    end)
    if not ok then
        return nil
    end
    return tostring(math.floor(tonumber(x) or 0)) .. "," .. tostring(math.floor(tonumber(y) or 0)) .. "," .. tostring(math.floor(tonumber(z) or 0))
end

local function squareIsOutside(square)
    if not square or not square.isOutside then
        return false
    end
    local ok, outside = pcall(function()
        return square:isOutside()
    end)
    return ok and outside == true
end

local function considerSpawnSquare(square, seen, preferred, fallback)
    if squareIsBlocked(square) then
        return
    end
    local key = squareKey(square)
    if not key or seen[key] then
        return
    end
    seen[key] = true
    if squareIsOutside(square) then
        table.insert(preferred, square)
    else
        -- Indoor squares can still work when they sit in a vehicle zone (garages).
        table.insert(fallback, square)
    end
end

-- Official AddVehicleCommand rejects z > 0. Collect several nearby ground
-- squares so a single overlapping or indoor tile does not consume the ticket.
local function findSpawnSquares(player)
    local dir = playerDirection(player)
    local preferred = {}
    local fallback = {}
    local seen = {}
    if not player then
        return preferred, dir
    end
    local dx, dy = directionOffset(dir)
    local x = math.floor(player:getX())
    local y = math.floor(player:getY())
    local z = 0

    for distance = 2, 8 do
        considerSpawnSquare(lookupSpawnSquare(x + dx * distance, y + dy * distance, z), seen, preferred, fallback)
    end
    for radius = 2, 10 do
        for ox = -radius, radius do
            for oy = -radius, radius do
                if math.abs(ox) == radius or math.abs(oy) == radius then
                    considerSpawnSquare(lookupSpawnSquare(x + ox, y + oy, z), seen, preferred, fallback)
                end
            end
        end
    end

    local squares = {}
    local i = 1
    while i <= #preferred and #squares < MAX_SPAWN_CANDIDATES do
        table.insert(squares, preferred[i])
        i = i + 1
    end
    i = 1
    while i <= #fallback and #squares < MAX_SPAWN_CANDIDATES do
        table.insert(squares, fallback[i])
        i = i + 1
    end
    return squares, dir
end

-- addVehicleDebug always returns a BaseVehicle, even when
-- doSpawnedVehiclesInInvalidPosition refused placement (no square / not in DB).
local function vehicleEnteredWorld(vehicle)
    if vehicle == nil or type(vehicle) == "string" or type(vehicle) == "boolean" or type(vehicle) == "number" then
        return false
    end
    return vehicleSquare(vehicle) ~= nil
end

local function partId(part)
    if not part or not part.getId then
        return ""
    end
    local ok, value = pcall(function()
        return part:getId()
    end)
    if not ok or value == nil then
        return ""
    end
    return tostring(value)
end

local function fillSpawnedGasTank(vehicle, part)
    local contentType = nil
    if part.getContainerContentType then
        local ok, value = pcall(function()
            return part:getContainerContentType()
        end)
        if ok and value ~= nil then
            contentType = tostring(value)
        end
    end
    if partId(part) ~= "GasTank" and contentType ~= "Gasoline" then
        return
    end
    if not part.getContainerCapacity or not part.setContainerContentAmount then
        return
    end
    local ok, capacity = pcall(function()
        return part:getContainerCapacity()
    end)
    capacity = tonumber(ok and capacity or nil)
    if not capacity or capacity <= 0 then
        return
    end
    pcall(function()
        part:setContainerContentAmount(capacity)
    end)
    if vehicle.transmitPartModData then
        pcall(function()
            vehicle:transmitPartModData(part)
        end)
    end
end

local function fillSpawnedBattery(vehicle, part)
    if partId(part) ~= "Battery" or not part.getInventoryItem then
        return
    end
    local ok, item = pcall(function()
        return part:getInventoryItem()
    end)
    if not ok or not item then
        return
    end
    if item.setUsedDelta then
        pcall(function()
            item:setUsedDelta(1)
        end)
    elseif item.getMaxUses and item.setCurrentUses then
        local usesOk, maxUses = pcall(function()
            return item:getMaxUses()
        end)
        maxUses = math.floor(tonumber(usesOk and maxUses or 0) or 0)
        if maxUses > 0 then
            pcall(function()
                item:setCurrentUses(maxUses)
            end)
        end
    end
    if vehicle.transmitPartUsedDelta then
        pcall(function()
            vehicle:transmitPartUsedDelta(part)
        end)
    end
end

local function setSpawnedEngineQuality(vehicle)
    if not vehicle.getPartById or not vehicle.setEngineFeature then
        return
    end
    local partOk, enginePart = pcall(function()
        return vehicle:getPartById("Engine")
    end)
    if not partOk or not enginePart or not vehicle.getScript then
        return
    end
    local scriptOk, script = pcall(function()
        return vehicle:getScript()
    end)
    if not scriptOk or not script then
        return
    end
    local loudness = 0
    if script.getEngineLoudness then
        local ok, value = pcall(function()
            return script:getEngineLoudness()
        end)
        loudness = tonumber(ok and value or nil) or 0
    end
    local attraction = 1
    if SandboxVars and SandboxVars.ZombieAttractionMultiplier ~= nil then
        attraction = tonumber(SandboxVars.ZombieAttractionMultiplier) or 1
    end
    loudness = math.floor(loudness * attraction)
    if loudness < 0 then
        loudness = 0
    end
    local power = 0
    if script.getEngineForce then
        local ok, value = pcall(function()
            return script:getEngineForce()
        end)
        power = math.floor(tonumber(ok and value or 0) or 0)
    end
    if power < 0 then
        power = 0
    end
    pcall(function()
        vehicle:setEngineFeature(100, loudness, power)
    end)
end

local function initializeSpawnedVehicle(vehicle, expectedFullName)
    if not vehicleEnteredWorld(vehicle) then
        return false
    end

    local ok, initialized = pcall(function()
        local actualScript = vehicle:getScript()
        if not actualScript or not actualScript.getFullName then
            return false
        end
        local actualFullName = actualScript:getFullName()
        if not actualFullName or tostring(actualFullName) ~= expectedFullName then
            return false
        end

        -- 不调用 repair()，避免装上脚本里没有的缺件。
        -- 已有零件满耐久，并灌满油箱、电瓶，引擎品质设为 100。
        pcall(function()
            if vehicle.setGoodCar then
                vehicle:setGoodCar(false)
            end
            if vehicle.getPartCount and vehicle.getPartByIndex then
                local count = vehicle:getPartCount()
                local index = 0
                while count and index < count do
                    local part = vehicle:getPartByIndex(index)
                    if part and part.setCondition then
                        part:setCondition(100)
                        if vehicle.transmitPartCondition then
                            vehicle:transmitPartCondition(part)
                        end
                        if part.getInventoryItem and vehicle.transmitPartItem then
                            local itemOk, item = pcall(function()
                                return part:getInventoryItem()
                            end)
                            if itemOk and item then
                                vehicle:transmitPartItem(part)
                            end
                        end
                        fillSpawnedGasTank(vehicle, part)
                        fillSpawnedBattery(vehicle, part)
                    end
                    index = index + 1
                end
            end
            if vehicle.updatePartStats then
                vehicle:updatePartStats()
            end
            setSpawnedEngineQuality(vehicle)
            if vehicle.transmitEngine then
                vehicle:transmitEngine()
            end
        end)

        pcall(function()
            local key = vehicle:createVehicleKey()
            if key then
                vehicle:setCurrentKey(key)
            end
        end)

        pcall(function()
            local passengerDoor = vehicle:getPassengerDoor(0)
            if not passengerDoor or not passengerDoor.getDoor then
                return
            end
            local door = passengerDoor:getDoor()
            if door and door.setLocked then
                door:setLocked(false)
            end
        end)
        return true
    end)
    return ok and initialized == true and vehicleEnteredWorld(vehicle)
end

local function removeSpawnedVehicle(vehicle)
    if not vehicleEnteredWorld(vehicle) then
        return true
    end
    local ok = pcall(function()
        vehicle:permanentlyRemove()
    end)
    return ok and not vehicleEnteredWorld(vehicle)
end

-- Returns spawned vehicle, or nil plus whether the world is clean.
-- worldClean=false means a vehicle remains in the world and the ticket must be consumed.
local function trySpawnVehicleAtSquare(spawnScript, dir, square)
    if not addVehicleDebug or not square then
        return nil, true
    end
    local spawnDir = dir
    if not spawnDir and IsoDirections ~= nil then
        spawnDir = IsoDirections.S
    end
    local ok, vehicle = pcall(function()
        return addVehicleDebug(spawnScript, spawnDir, nil, square)
    end)
    if not ok or not vehicleEnteredWorld(vehicle) then
        return nil, true
    end
    if initializeSpawnedVehicle(vehicle, spawnScript) then
        return vehicle, true
    end
    return nil, removeSpawnedVehicle(vehicle)
end

local function vehicleDistanceOk(player, vehicle)
    if not player or not vehicle or not player.DistTo or not vehicle.getX or not vehicle.getY then
        return false
    end
    local ok, distance = pcall(function()
        return player:DistTo(vehicle:getX(), vehicle:getY())
    end)
    if not ok or (tonumber(distance) or 9999) > 8 then
        return false
    end
    -- Z 轴 fail-closed：取不到楼层信息视为不在同层，防跨楼层修车
    if not player.getZ or not vehicle.getZ then
        return false
    end
    local okZ, dz = pcall(function()
        return math.abs(player:getZ() - vehicle:getZ())
    end)
    return okZ and (tonumber(dz) or 9999) < 1
end

local function repairToolMaxUses(item)
    local maxUses = math.max(1, math.floor(tonumber(C.VEHICLE_REPAIR_TOOL_MAX_USES) or 10))
    if item and item.getUseDelta then
        local ok, useDelta = pcall(function()
            return item:getUseDelta()
        end)
        useDelta = tonumber(ok and useDelta or nil)
        if useDelta and useDelta > 0 then
            return math.max(1, math.floor((1 / useDelta) + 0.0001))
        end
    end
    return maxUses
end

local function repairToolDrainableUses(item, maxUses)
    if not item then
        return nil
    end
    if item.getCurrentUses then
        local ok, value = pcall(function()
            return item:getCurrentUses()
        end)
        value = math.floor(tonumber(ok and value or nil) or -1)
        if value >= 0 then
            return math.max(0, math.min(maxUses, value))
        end
    end
    if item.getCurrentUsesFloat and item.getUseDelta then
        local ok, currentUsesFloat, useDelta = pcall(function()
            return item:getCurrentUsesFloat(), item:getUseDelta()
        end)
        currentUsesFloat = tonumber(ok and currentUsesFloat or nil)
        useDelta = tonumber(ok and useDelta or nil)
        if currentUsesFloat and useDelta and useDelta > 0 then
            return math.max(0, math.min(maxUses, math.floor((currentUsesFloat / useDelta) + 0.0001)))
        end
    end
    return nil
end

local function syncRepairToolUses(item, uses)
    if not item then
        return nil, 0, repairToolMaxUses(item)
    end
    local maxUses = repairToolMaxUses(item)
    uses = math.max(0, math.min(maxUses, math.floor(tonumber(uses) or 0)))
    local synced = false
    if item.setUsedDelta and item.getUseDelta then
        local ok = pcall(function()
            item:setUsedDelta(math.max(0, math.min(1, uses * item:getUseDelta())))
        end)
        synced = synced or ok
    end
    if synced then
        YeseMarketServer.SyncInventoryStats(item)
    end
    return item, uses, maxUses
end

local function repairToolUses(item)
    local maxUses = repairToolMaxUses(item)
    if not item then
        return nil, 0, maxUses
    end
    local uses = repairToolDrainableUses(item, maxUses)
    if uses == nil then
        uses = 0
    end
    return syncRepairToolUses(item, uses)
end

function YeseMarketServer.InitializeVehicleRepairTool(item)
    local maxUses = repairToolMaxUses(item)
    syncRepairToolUses(item, maxUses)
    return item ~= nil
end

local function firstUsableRepairTool(player)
    local tools = YeseMarketServer.FindMainInventoryItems(player, C.VEHICLE_REPAIR_TOOL_TYPE)
    for _, tool in ipairs(tools or {}) do
        local _, uses, maxUses = repairToolUses(tool)
        if uses and uses > 0 then
            return tool, uses, maxUses
        end
    end
    return nil, 0
end

local function consumeRepairToolUse(player, tool)
    local _, uses = repairToolUses(tool)
    if not tool or uses <= 0 then
        return false, 0
    end
    local remaining = uses - 1
    if remaining <= 0 then
        if not YeseMarketServer.RemoveInventoryItem(player, tool) then
            return false, uses
        end
        return true, 0
    end
    syncRepairToolUses(tool, remaining)
    YeseMarketServer.MarkInventoryDirty(player)
    return true, remaining
end

local function ticketItemId(item)
    if not item then
        return nil
    end
    -- Do not fall back to getKeyId: regular items often report -1 and would collide.
    local methods = { "getID", "getId" }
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

local function ticketLedgerIdFromItem(item)
    if not item or not item.getModData then
        return nil
    end
    local ok, data = pcall(function()
        return item:getModData()
    end)
    if not ok or type(data) ~= "table" then
        return nil
    end
    local value = data.YeseMarketTicketLedgerId
    if value == nil or tostring(value) == "" then
        return nil
    end
    return tostring(value)
end

local function vehicleTicketLedger(player)
    local data = YeseMarketServer.PlayerData(player)
    data.vehicleTickets = type(data.vehicleTickets) == "table" and data.vehicleTickets or {}
    return data.vehicleTickets
end

local function normalizeVehicleTicketRow(row, price)
    local script = YeseMarketServer.SafeTrimmedString(row and (row.script or row.vehicleScript), 128)
    local vehicleId = YeseMarketServer.SafeTrimmedString(row and (row.id or row.vehicleId or script), 128)
    if script == "" then
        return nil
    end
    return {
        script = script,
        vehicleScript = script,
        vehicleId = vehicleId ~= "" and vehicleId or script,
        name = YeseMarketServer.SafeString(row and (row.name or row.vehicleNameKey) or YeseMarketServer.VehicleDisplayName(script), 128),
        price = YeseMarketServer.SafeInt(price or (row and (row.price or row.base)), 0, 0, MAX_COMMAND_NUMBER),
        day = YeseMarketServer.SafeInt(row and (row.day or row.marketDay), YeseMarketServer.CurrentDay and YeseMarketServer.CurrentDay() or 0, 0, MAX_COMMAND_NUMBER),
    }
end

function YeseMarketServer.RememberVehicleTicket(player, ticket, vehicleRow, price)
    if not YeseMarketServer.IsPlayerObject(player) or not ticket then
        return nil
    end
    local ticketId = ticketItemId(ticket) or ticketLedgerIdFromItem(ticket)
    if not ticketId then
        local stamp = 0
        if getTimestamp then
            local okTs, ts = pcall(function()
                return getTimestamp()
            end)
            if okTs then
                stamp = math.floor(tonumber(ts) or 0)
            end
        end
        if stamp <= 0 and os and os.time then
            stamp = math.floor(tonumber(os.time()) or 0)
        end
        local playerKey = ""
        if YeseMarketServer.PlayerKey then
            playerKey = YeseMarketServer.SafeTrimmedString(YeseMarketServer.PlayerKey(player), 64)
        end
        ticketId = "ticket-" .. tostring(stamp) .. "-" .. playerKey
    end
    local row = normalizeVehicleTicketRow(vehicleRow, price)
    if not ticketId or ticketId == "" or not row then
        return nil
    end
    local ledger = vehicleTicketLedger(player)
    ledger[ticketId] = row
    if ticket.getModData then
        local ok, data = pcall(function()
            return ticket:getModData()
        end)
        if ok and type(data) == "table" then
            data.YeseMarketTicketLedgerId = ticketId
            data.YeseMarketIssuedTicket = true
        end
    end
    YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    return ticketId
end

local function ticketRowMatches(row, requestedScript, requestedId)
    if type(row) ~= "table" then
        return false
    end
    local script = YeseMarketServer.SafeTrimmedString(row.script or row.vehicleScript, 128)
    local vehicleId = YeseMarketServer.SafeTrimmedString(row.vehicleId or row.id or script, 128)
    if script == "" then
        return false
    end
    if requestedScript ~= "" and requestedScript ~= script then
        return false
    end
    if requestedId ~= "" and requestedId ~= vehicleId and requestedId ~= script then
        return false
    end
    return true
end

local function consumeVehicleTicket(player, ticket, ticketId, ledgerId, ledger)
    if type(ledger) ~= "table" then
        ledger = {}
    end
    if not YeseMarketServer.RemoveInventoryItem(player, ticket) then
        return false
    end
    local changed = false
    if ticketId then
        if ledger[ticketId] then
            ledger[ticketId] = nil
            changed = true
        end
    end
    if ledgerId and ledgerId ~= ticketId then
        if ledger[ledgerId] then
            ledger[ledgerId] = nil
            changed = true
        end
    end
    if changed then
        YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    end
    return true
end

-- 燃油容器（油箱）当前油量；非燃油容器返回 nil
local function fuelContainerAmount(part)
    if not part or not part.isContainer or not part.getContainerContentType then
        return nil
    end
    local ok, result = pcall(function()
        if not part:isContainer() or part:getContainerContentType() ~= "Gasoline" then
            return nil
        end
        return tonumber(part:getContainerContentAmount()) or 0
    end)
    if ok then
        return result
    end
    return nil
end

-- Market tools mutate the same vehicle as vanilla mechanics. Use VCM's
-- existing authoritative refresh entry, without a market-side scanner.
local function refreshClaimedVehicle(vehicle, part)
    if VCM and VCM.refreshVehicleState then VCM.refreshVehicleState(vehicle, true, part) end
end
local function archiveAllowsVehicle(vehicle)
    local play = VCMStorage and VCMStorage.Play
    return not play or play.canInteract(vehicle)
end

function YeseMarketServer.RepairVehiclePart(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local vehicleId = YeseMarketServer.SafeInt(args.vehicle, 0, nil, MAX_COMMAND_NUMBER)
    local partId = YeseMarketServer.SafeTrimmedString(args.part, 128)
    if not vehicleId or partId == "" or not getVehicleById then
        YeseMarketServer.Reply(player, "VehicleRepairNoVehicle")
        return
    end

    local okVehicle, vehicle = pcall(function()
        return getVehicleById(vehicleId)
    end)
    if not okVehicle or not vehicle or not vehicleSquare(vehicle) or not vehicleDistanceOk(player, vehicle)
        or not archiveAllowsVehicle(vehicle) then
        YeseMarketServer.Reply(player, "VehicleRepairNoVehicle")
        return
    end

    local okPart, part = pcall(function()
        return vehicle:getPartById(partId)
    end)
    if not okPart or not part then
        YeseMarketServer.Reply(player, "VehicleRepairNoVehicle")
        return
    end

    local condition = 100
    if part.getCondition then
        local okCondition, value = pcall(function()
            return part:getCondition()
        end)
        condition = math.floor(tonumber(okCondition and value or 100) or 100)
    end
    local hasItem = false
    if part.getInventoryItem then
        local okItem, value = pcall(function()
            return part:getInventoryItem()
        end)
        hasItem = okItem and value ~= nil
    end
    -- 引擎/加热器/警灯/车门车窗等内置组件不可拆装（模板无 itemType），放行
    local builtIn = false
    if not hasItem and part.getItemType then
        local okType, itemTypes = pcall(function()
            return part:getItemType()
        end)
        builtIn = okType and (itemTypes == nil or (itemTypes.isEmpty ~= nil and itemTypes:isEmpty()))
    end
    if not hasItem and not builtIn then
        YeseMarketServer.Reply(player, "VehicleRepairNoPart")
        return
    end
    if condition >= 100 then
        YeseMarketServer.Reply(player, "VehicleRepairPartAlreadyFull")
        return
    end

    -- 修理油箱不补油：repair() 会把容器灌满，先记下当前油量
    local savedFuel = fuelContainerAmount(part)

    local tool, _, maxUses = firstUsableRepairTool(player)
    if not tool then
        YeseMarketServer.Reply(player, "VehicleRepairNeedTool")
        return
    end
    local toolId = ticketItemId(tool)

    local okRepair = pcall(function()
        part:repair()
    end)
    if not okRepair then
        YeseMarketServer.Reply(player, "VehicleRepairNoVehicle")
        return
    end

    -- 恢复修理前的油量并同步（content amount 经部件 modData 同步给客户端）
    if savedFuel ~= nil then
        pcall(function()
            part:setContainerContentAmount(savedFuel)
        end)
        if vehicle.transmitPartModData then
            pcall(function()
                vehicle:transmitPartModData(part)
            end)
        end
    end

    local consumed, remaining = consumeRepairToolUse(player, tool)
    if not consumed then
        -- 扣工具失败则回滚部件耐久与油量，避免"先修后扣"的免费修车窗口
        pcall(function()
            part:setCondition(condition)
        end)
        if savedFuel ~= nil then
            pcall(function()
                part:setContainerContentAmount(savedFuel)
            end)
        end
        if vehicle.transmitPartModData then
            pcall(function()
                vehicle:transmitPartModData(part)
            end)
        end
        YeseMarketServer.Reply(player, "VehicleRepairNeedTool")
        return
    end

    refreshClaimedVehicle(vehicle, part)
    YeseMarketServer.SendToPlayer(player, S2C.RepairToolUses or "RepairToolUses", {
        itemId = toolId,
        remaining = remaining,
        max = maxUses or repairToolMaxUses(tool),
    })
end

function YeseMarketServer.SpawnVehicle(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local requestedScript = YeseMarketServer.SafeTrimmedString(args.script, 128)
    local requestedId = YeseMarketServer.SafeTrimmedString(args.id, 128)

    -- Client only offers the action for main-inventory tickets; revalidate the same scope.
    local tickets = YeseMarketServer.FindMainInventoryItems(player, C.TICKET_TYPE)
    local ticket = nil
    local script = nil
    local ticketId = nil
    local ledgerId = nil
    local ledger = vehicleTicketLedger(player)
    local redeemedRow, rewardGrantKey

    for _, item in ipairs(tickets or {}) do
        local id = ticketItemId(item)
        local storedId = ticketLedgerIdFromItem(item)
        local row = nil
        if id then
            row = ledger[id]
        end
        if not row and storedId then
            row = ledger[storedId]
        end
        if ticketRowMatches(row, requestedScript, requestedId) then
            ticket = item
            ticketId = id
            ledgerId = storedId
            script = row.script or row.vehicleScript
            redeemedRow = row
            if item.getModData then
                local ok, md = pcall(function() return item:getModData() end)
                if ok and type(md)=="table" and type(md.MewrenMainlineGrantKey)=="string" then
                    rewardGrantKey = md.MewrenMainlineGrantKey
                end
            end
            break
        end
    end

    if not ticket then YeseMarketServer.Reply(player, "NeedVehicleTicket"); return end
    local vehicleScript = YeseMarketServer.GetVehicleScript and YeseMarketServer.GetVehicleScript(script) or nil
    if not vehicleScript then YeseMarketServer.Reply(player, "VehicleSpawnFailed"); return end
    local spawnScript = nil
    if vehicleScript.getFullName then
        local ok, value = pcall(function() return vehicleScript:getFullName() end)
        if ok and value and tostring(value) ~= "" then
            spawnScript = tostring(value)
        end
    end
    if not spawnScript then YeseMarketServer.Reply(player, "VehicleSpawnFailed"); return end

    local squares, dir = findSpawnSquares(player)
    if not squares or #squares < 1 then
        YeseMarketServer.Reply(player, "VehicleSpawnFailed")
        return
    end

    -- Spawn first, consume ticket only after the vehicle is actually in the world.
    -- addVehicleDebug always returns an object; indoor/collision positions are not placed.
    local vehicle = nil
    local leftoverVehicle = false
    local i = 1
    while i <= #squares do
        local spawned, worldClean = trySpawnVehicleAtSquare(spawnScript, dir, squares[i])
        if spawned then
            vehicle = spawned
            break
        end
        if worldClean == false then
            leftoverVehicle = true
            break
        end
        i = i + 1
    end

    if leftoverVehicle then
        -- Vehicle remains in the world after a failed init; consume so this is not a duplicate.
        if not consumeVehicleTicket(player, ticket, ticketId, ledgerId, ledger) then
            print("[YeseMarket][Vehicle] WARNING: vehicle left in world after init failure, and ticket could not be removed")
        else
            print("[YeseMarket][Vehicle] WARNING: spawned vehicle could not be initialized or removed; ticket consumed")
        end
        YeseMarketServer.Reply(player, "VehicleSpawned")
        return
    end

    if not vehicle then
        print(string.format("[YeseMarket][Vehicle] spawn failed script=%s candidates=%s", tostring(spawnScript), tostring(#squares)))
        YeseMarketServer.Reply(player, "VehicleSpawnFailed")
        return
    end

    local ticketConsumed = consumeVehicleTicket(player, ticket, ticketId, ledgerId, ledger)
    if not ticketConsumed then
        local removed = removeSpawnedVehicle(vehicle)
        if removed then
            YeseMarketServer.Reply(player, "NeedVehicleTicket")
            return
        end
        print("[YeseMarket][Vehicle] WARNING: vehicle spawned but ticket could not be removed")
    end

    if ticketConsumed and YeseMarketServer.ActivityBridge then
        YeseMarketServer.ActivityBridge.vehicle(player,vehicle,ledger,ticketId,ledgerId,redeemedRow,rewardGrantKey)
    end
    YeseMarketServer.Reply(player, "VehicleSpawned")
end

local function vehicleSkinCount(vehicle)
    if not vehicle or not vehicle.getScript then
        return 0
    end
    local okScript, script = pcall(function()
        return vehicle:getScript()
    end)
    if not okScript or not script or not script.getSkinCount then
        return 0
    end
    local ok, value = pcall(function()
        return script:getSkinCount()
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

local skinChangeBusy = {}

local function refundSkinTool(player)
    local item = YeseMarketServer.AddInventoryItem(player, C.VEHICLE_SKIN_TOOL_TYPE)
    if not item then
        print("[YeseMarket][Vehicle] WARNING: skin tool consumed but could not be returned")
    end
    return item ~= nil
end

local function skinChangePlayerKey(player)
    if not YeseMarketServer.PlayerKey then
        return nil
    end
    return YeseMarketServer.PlayerKey(player)
end

local function inventoryItemNumericId(item)
    if not item or not item.getID then
        return nil
    end
    local ok, value = pcall(function()
        return item:getID()
    end)
    if not ok or value == nil then
        return nil
    end
    local id = math.floor(tonumber(value) or 0)
    if id <= 0 then
        return nil
    end
    return id
end

local function skinToolMarkedSpent(item)
    if not item or not item.getModData then
        return false
    end
    local ok, data = pcall(function()
        return item:getModData()
    end)
    if not ok or type(data) ~= "table" then
        return false
    end
    return data.YeseMarketSkinToolSpent == true
end

local function markSkinToolSpent(item, spent)
    if not item or not item.getModData then
        return
    end
    pcall(function()
        local data = item:getModData()
        if type(data) ~= "table" then
            return
        end
        if spent == true then
            data.YeseMarketSkinToolSpent = true
        else
            data.YeseMarketSkinToolSpent = nil
        end
    end)
end

local function releaseHeldSkinTool(player, tool)
    if not player or not tool then
        return
    end
    if player.removeFromHands then
        pcall(function()
            player:removeFromHands(tool)
        end)
    end
    if player.getPrimaryHandItem and player.setPrimaryHandItem then
        local ok, hand = pcall(function()
            return player:getPrimaryHandItem()
        end)
        if ok and hand == tool then
            pcall(function()
                player:setPrimaryHandItem(nil)
            end)
        end
    end
    if player.getSecondaryHandItem and player.setSecondaryHandItem then
        local ok, hand = pcall(function()
            return player:getSecondaryHandItem()
        end)
        if ok and hand == tool then
            pcall(function()
                player:setSecondaryHandItem(nil)
            end)
        end
    end
end

local function playerInventory(player)
    if not player or not player.getInventory then
        return nil
    end
    local ok, inventory = pcall(function()
        return player:getInventory()
    end)
    if not ok then
        return nil
    end
    return inventory
end

local function skinToolStillPresent(player, tool, itemId)
    local inventory = playerInventory(player)
    if inventory and itemId and inventory.getItemWithIDRecursiv then
        local ok, found = pcall(function()
            return inventory:getItemWithIDRecursiv(itemId)
        end)
        if ok and found then
            return true
        end
    end
    local tools = YeseMarketServer.FindMainInventoryItems(player, C.VEHICLE_SKIN_TOOL_TYPE)
    local index = 1
    while tools and index <= #tools do
        if tools[index] == tool then
            return true
        end
        index = index + 1
    end
    if player and player.getPrimaryHandItem then
        local ok, hand = pcall(function()
            return player:getPrimaryHandItem()
        end)
        if ok and hand == tool then
            return true
        end
    end
    if player and player.getSecondaryHandItem then
        local ok, hand = pcall(function()
            return player:getSecondaryHandItem()
        end)
        if ok and hand == tool then
            return true
        end
    end
    return false
end

local function consumeSkinTool(player, tool, itemId)
    releaseHeldSkinTool(player, tool)
    YeseMarketServer.RemoveInventoryItem(player, tool)
    local inventory = playerInventory(player)
    if inventory and itemId and inventory.removeItemWithIDRecurse then
        pcall(function()
            inventory:removeItemWithIDRecurse(itemId)
        end)
    end
    releaseHeldSkinTool(player, tool)
    if skinToolStillPresent(player, tool, itemId) then
        return false
    end
    return true
end

local function firstUnspentSkinTool(player)
    local tools = YeseMarketServer.FindMainInventoryItems(player, C.VEHICLE_SKIN_TOOL_TYPE)
    local index = 1
    while tools and index <= #tools do
        local tool = tools[index]
        if tool and skinToolMarkedSpent(tool) == true then
            consumeSkinTool(player, tool, inventoryItemNumericId(tool))
        elseif tool then
            return tool
        end
        index = index + 1
    end
    return nil
end

local function transmitVehicleSkin(vehicle)
    pcall(function()
        if vehicle.updateSkin then
            vehicle:updateSkin()
        end
        if vehicle.transmitSkinIndex then
            vehicle:transmitSkinIndex()
        end
    end)
end

local function applyVehicleSkinChange(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local vehicleId = YeseMarketServer.SafeInt(args.vehicle, 0, nil, MAX_COMMAND_NUMBER)
    local rawSkin = tonumber(args.skin)
    local skinIndex = -1
    if rawSkin ~= nil then
        skinIndex = math.floor(rawSkin)
    end
    if not vehicleId or vehicleId <= 0 or rawSkin == nil or rawSkin ~= skinIndex or skinIndex < 0 or skinIndex > 64 or not getVehicleById then
        YeseMarketServer.Reply(player, "VehicleSkinNoVehicle")
        return
    end

    local okVehicle, vehicle = pcall(function()
        return getVehicleById(vehicleId)
    end)
    if not okVehicle or not vehicle or not vehicleSquare(vehicle) or not vehicleDistanceOk(player, vehicle)
        or not archiveAllowsVehicle(vehicle) then
        YeseMarketServer.Reply(player, "VehicleSkinNoVehicle")
        return
    end

    local count = vehicleSkinCount(vehicle)
    if count <= 1 or skinIndex >= count then
        YeseMarketServer.Reply(player, "VehicleSkinUnavailable")
        return
    end
    local beforeSkin = vehicleSkinIndex(vehicle)
    if beforeSkin == skinIndex then
        YeseMarketServer.Reply(player, "VehicleSkinAlreadyApplied")
        return
    end

    local tool = firstUnspentSkinTool(player)
    if not tool then
        YeseMarketServer.Reply(player, "VehicleSkinNeedTool")
        return
    end
    local itemId = inventoryItemNumericId(tool)
    markSkinToolSpent(tool, true)
    if consumeSkinTool(player, tool, itemId) ~= true then
        markSkinToolSpent(tool, false)
        YeseMarketServer.Reply(player, "VehicleSkinNeedTool")
        return
    end

    local setOk = pcall(function()
        vehicle:setSkinIndex(skinIndex)
    end)
    local afterSkin = vehicleSkinIndex(vehicle)
    if setOk and afterSkin == skinIndex then
        transmitVehicleSkin(vehicle)
        refreshClaimedVehicle(vehicle)
        YeseMarketServer.Reply(player, "VehicleSkinChanged")
        return
    end
    if afterSkin ~= beforeSkin then
        transmitVehicleSkin(vehicle)
        refreshClaimedVehicle(vehicle)
        YeseMarketServer.Reply(player, "VehicleSkinChanged")
        return
    end
    refundSkinTool(player)
    YeseMarketServer.Reply(player, "VehicleSkinFailed")
end

function YeseMarketServer.ChangeVehicleSkin(player, args)
    local playerKey = skinChangePlayerKey(player)
    if playerKey and skinChangeBusy[playerKey] == true then
        return
    end
    if playerKey then
        skinChangeBusy[playerKey] = true
    end
    local ok, err = pcall(function()
        applyVehicleSkinChange(player, args)
    end)
    if playerKey then
        skinChangeBusy[playerKey] = nil
    end
    if not ok then
        print(string.format("[YeseMarket][Vehicle] ChangeVehicleSkin failed: %s", tostring(err)))
    end
end
