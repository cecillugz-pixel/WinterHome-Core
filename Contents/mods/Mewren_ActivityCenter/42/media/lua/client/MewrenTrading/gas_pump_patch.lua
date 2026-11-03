require "MewrenTrading/settings"
require "MewrenTrading/client_api"
require "Vehicles/TimedActions/ISRefuelFromGasPump"
require "TimedActions/ISTakeFuel"
require "TimedActions/ISTimedActionQueue"

if YeseMarket.GasPumpLoaded then
    return
end
YeseMarket.GasPumpLoaded = true

local P = YeseMarket.Protocol or { C2S = {}, S2C = {} }
local PREPAY_TIMEOUT_TICKS = 600

local oldVehicleGetDuration = ISRefuelFromGasPump.getDuration
local oldVehicleStop = ISRefuelFromGasPump.stop
local oldVehiclePerform = ISRefuelFromGasPump.perform
local oldVehicleComplete = ISRefuelFromGasPump.complete

local oldTakeFuelGetDuration = ISTakeFuel.getDuration
local oldTakeFuelStop = ISTakeFuel.stop
local oldTakeFuelPerform = ISTakeFuel.perform
local oldTakeFuelComplete = ISTakeFuel.complete

local oldTimedActionAdd = ISTimedActionQueue.add

YeseMarket.FuelPrepayResults = YeseMarket.FuelPrepayResults or {}

local function sayKey(player, key)
    key = tostring(key or "")
    if key ~= "" then
        YeseMarket.Say(player, key)
    end
end

local function newToken(source)
    local randomPart = 0
    if ZombRand then
        randomPart = ZombRand(100000000)
    end
    local worldTick = 0
    if getGameTime and getGameTime() and getGameTime().getWorldAgeHours then
        local ok, value = pcall(function()
            return getGameTime():getWorldAgeHours()
        end)
        if ok and tonumber(value) then
            worldTick = math.floor(tonumber(value) * 1000)
        end
    end
    return tostring(source or "fuel") .. "_" .. tostring(worldTick) .. "_" .. tostring(randomPart)
end

local function isVehicleFuelAction(action)
    if not action then
        return false
    end
    if action.Type == "ISRefuelFromGasPump" then
        return true
    end
    return instanceof and instanceof(action, "ISRefuelFromGasPump")
end

local function isContainerFuelAction(action)
    if not action then
        return false
    end
    if action.Type == "ISTakeFuel" then
        return true
    end
    return instanceof and instanceof(action, "ISTakeFuel")
end

local function fuelActionSource(action)
    if not action or action.yeseMarketFuelPrepayConfirmed or action.yeseMarketFuelPrepayAction then
        return nil
    end
    if isVehicleFuelAction(action) then
        return "vehicle"
    end
    if isContainerFuelAction(action) then
        return "container"
    end
    return nil
end

local function plannedFuelUnits(action, source)
    if source == "vehicle" then
        return math.max(0, (tonumber(action and action.tankTarget) or 0) - (tonumber(action and action.tankStart) or 0))
    end
    if source == "container" then
        return math.max(0, tonumber(action and action.amount) or 0)
    end
    return 0
end

local function refreshVehiclePlan(action)
    if not action or not oldVehicleGetDuration then
        return false
    end
    local ok = pcall(function()
        action.maxTime = oldVehicleGetDuration(action)
    end)
    return ok == true
end

local function refreshContainerPlan(action)
    if not action then
        return false
    end
    local petrolCan = action.petrolCan
    local fuelStation = action.fuelStation
    if not petrolCan or not fuelStation or not petrolCan.getFluidContainer or not fuelStation.getPipedFuelAmount then
        return false
    end

    local ok, freeCapacity, itemStart, pumpCurrent, freeInventoryCapacity = pcall(function()
        local container = petrolCan:getFluidContainer()
        local free = container and container:getFreeCapacity() or 0
        local current = container and container:getAmount() or 0
        local pump = tonumber(fuelStation:getPipedFuelAmount()) or 0
        local inventoryFree = 0
        if action.character and action.character.getFreeInventoryCapacity then
            local multiplier = tonumber(ZomboidGlobals and ZomboidGlobals.EquippedOrWornEncumbranceMultiplier) or 1
            if multiplier <= 0 then
                multiplier = 1
            end
            inventoryFree = action.character:getFreeInventoryCapacity() / multiplier
        end
        return free, current, pump, inventoryFree
    end)
    if not ok then
        return false
    end

    action.amount = math.min(math.max(0, pumpCurrent or 0), math.max(0, freeCapacity or 0), math.max(0, freeInventoryCapacity or 0))
    action.itemStart = math.max(0, tonumber(itemStart) or 0)
    action.itemTarget = action.itemStart + action.amount
    return true
end

local function prepareFuelPlan(action, source)
    if source == "vehicle" then
        refreshVehiclePlan(action)
    elseif source == "container" then
        refreshContainerPlan(action)
    end

    local units = plannedFuelUnits(action, source)
    if units <= 0 then
        local maxTime = math.max(0, tonumber(action and action.maxTime) or 0)
        if maxTime > 1 then
            units = maxTime / 50
        end
    end
    return math.max(0, tonumber(units) or 0)
end

local function hasKnownZeroBalance(player)
    local pdata = YeseMarket.PlayerData(player)
    if not pdata or pdata.stateReady ~= true then
        return false
    end
    return math.max(0, math.floor(tonumber(pdata.coins) or 0)) <= 0
end

local function applyApprovedFuelUnits(action, source, approvedUnits)
    approvedUnits = math.max(0, tonumber(approvedUnits) or 0)
    if approvedUnits <= 0 then
        return false
    end

    if source == "vehicle" then
        refreshVehiclePlan(action)
        local requested = plannedFuelUnits(action, source)
        local units = math.min(approvedUnits, requested)
        if units <= 0 then
            return false
        end

        local tankStart = tonumber(action.tankStart) or 0
        local pumpStart = tonumber(action.pumpStart) or 0
        local unitSize = tonumber(Vehicles and Vehicles.JerryCanLitres) or 8
        unitSize = unitSize / 8
        if unitSize <= 0 then
            unitSize = 1
        end

        action.tankTarget = tankStart + units
        action.pumpTarget = pumpStart - units / unitSize
        action.amountSent = tankStart
        action.yeseMarketFuelPlannedUnits = units
        action.maxTime = math.max(1, units * 50)
        return true
    end

    if source == "container" then
        refreshContainerPlan(action)
        local requested = plannedFuelUnits(action, source)
        local units = math.min(approvedUnits, requested)
        if units <= 0 then
            return false
        end

        action.amount = units
        action.itemTarget = (tonumber(action.itemStart) or 0) + units
        action.yeseMarketFuelPlannedUnits = units
        if oldTakeFuelGetDuration then
            local ok, duration = pcall(function()
                return oldTakeFuelGetDuration(action)
            end)
            action.maxTime = math.max(1, tonumber(ok and duration or nil) or (units * 50))
        else
            action.maxTime = math.max(1, units * 50)
        end
        return true
    end

    return false
end

-- 实测本次动作真正加入的燃油量（车辆=油箱当前量-起始量；容器=油桶当前量-起始量）
local function deliveredFuelUnits(action)
    if not action then
        return 0
    end
    local planned = tonumber(action.yeseMarketFuelPlannedUnits) or 0
    local source = tostring(action.yeseMarketFuelSource or "")
    local ok, used = pcall(function()
        if source == "vehicle" then
            local part = action.part
            if not part or not part.getContainerContentAmount then
                return nil
            end
            return (tonumber(part:getContainerContentAmount()) or 0) - (tonumber(action.tankStart) or 0)
        end
        if source == "container" then
            local petrolCan = action.petrolCan
            if not petrolCan or not petrolCan.getFluidContainer then
                return nil
            end
            local container = petrolCan:getFluidContainer()
            if not container or not container.getAmount then
                return nil
            end
            return (tonumber(container:getAmount()) or 0) - (tonumber(action.itemStart) or 0)
        end
        return nil
    end)
    used = tonumber(ok and used or nil)
    if used == nil then
        -- 无法实测时按原计划量计费，避免异常路径变成免费加油
        return math.max(0, planned)
    end
    used = math.max(0, used)
    if planned > 0 and used > planned then
        used = planned
    end
    return used
end

-- 队列中已有加油相关动作（报价等待/车辆加油/油桶取油）时拒绝再次排队，防止连点
local function hasQueuedFuelAction(character)
    if not character or not ISTimedActionQueue.hasActionType then
        return false
    end
    return ISTimedActionQueue.hasActionType(character, "YeseMarketFuelPrepayAction")
            or ISTimedActionQueue.hasActionType(character, "ISRefuelFromGasPump")
            or ISTimedActionQueue.hasActionType(character, "ISTakeFuel")
end

local function settlePayment(action)
    if not action or action.yeseMarketFuelSettled then
        return
    end
    local token = tostring(action.yeseMarketFuelToken or "")
    if token == "" then
        return
    end
    action.yeseMarketFuelSettled = true
    YeseMarket.SendMarketCommand(P.C2S.FuelPumpSettle, {
        token = token,
        usedUnits = deliveredFuelUnits(action),
    })
end

function YeseMarket.HandleFuelPrepayResult(player, args)
    local token = tostring(args and args.token or "")
    if token == "" then
        return
    end
    YeseMarket.FuelPrepayResults[token] = args or {}
end

YeseMarket.FuelPrepayAction = ISBaseTimedAction:derive("YeseMarketFuelPrepayAction")

function YeseMarket.FuelPrepayAction:isValid()
    if not self.originalAction then
        return false
    end
    if self.originalAction.isValid then
        local ok, valid = pcall(function()
            return self.originalAction:isValid()
        end)
        return ok and valid ~= false
    end
    return true
end

function YeseMarket.FuelPrepayAction:waitToStart()
    return false
end

function YeseMarket.FuelPrepayAction:start()
    self:setActionAnim("Loot")
    YeseMarket.FuelPrepayResults[self.token] = nil
    YeseMarket.SendMarketCommand(P.C2S.FuelPumpPrepay, {
        token = self.token,
        source = self.source,
        units = self.requestedUnits,
    })
end

function YeseMarket.FuelPrepayAction:update()
    self.waitTicks = (self.waitTicks or 0) + 1
    local result = YeseMarket.FuelPrepayResults[self.token]
    if result then
        YeseMarket.FuelPrepayResults[self.token] = nil
        local ok = result.ok == true or result.ok == 1 or result.ok == "true"
        local approvedUnits = math.max(0, tonumber(result.units) or 0)
        if ok and applyApprovedFuelUnits(self.originalAction, self.source, approvedUnits) then
            self.originalAction.yeseMarketFuelPrepayConfirmed = true
            self.originalAction.yeseMarketFuelToken = self.token
            self.originalAction.yeseMarketFuelSource = self.source
            self.originalAction.yeseMarketFuelPaidCost = math.max(0, math.floor(tonumber(result.cost) or 0))
            self.completedOk = true
            self:forceComplete()
            return
        end

        sayKey(self.character, result.key or "FuelNoMoney")
        self:forceStop()
        return
    end

    if self.waitTicks > PREPAY_TIMEOUT_TICKS then
        sayKey(self.character, "FuelSyncing")
        self:forceStop()
    end
end

function YeseMarket.FuelPrepayAction:stop()
    if not self.completedOk then
        -- 报价等待被中断（走开/超时/批准应用失败）：命令按序到达无竞态，
        -- 通知服务端核销报价单（usedUnits=0 不扣款），释放占用的购买额度
        YeseMarket.SendMarketCommand(P.C2S.FuelPumpSettle, {
            token = self.token,
            usedUnits = 0,
        })
    end
    YeseMarket.FuelPrepayResults[self.token] = nil
    ISBaseTimedAction.stop(self)
end

function YeseMarket.FuelPrepayAction:perform()
    if self.completedOk and self.originalAction then
        oldTimedActionAdd(self.originalAction)
    end
    ISBaseTimedAction.perform(self)
end

-- 注意：不要给本动作定义 complete()。B42 引擎以"metatable 上存在 complete"为标记
-- 把动作纳入 NetTimedAction 网络同步，而本类只在 client 侧加载，服务端解析不到类名
-- 必然拒收并把动作 forceStop（与报价回执竞态，远端玩家加油被随机掐断）。
-- complete 的 Lua 返回值在引擎里经 pcallvoid 丢弃，本地队列也不调用它，删除无任何影响。

function YeseMarket.FuelPrepayAction:new(character, originalAction, source, requestedUnits)
    local o = ISBaseTimedAction.new(self, character)
    o.originalAction = originalAction
    o.source = tostring(source or "fuel")
    o.requestedUnits = math.max(0, tonumber(requestedUnits) or 0)
    o.token = newToken(o.source)
    o.waitTicks = 0
    o.maxTime = -1
    o.stopOnWalk = true
    o.stopOnRun = true
    o.stopOnAim = true
    o.yeseMarketFuelPrepayAction = true
    return o
end

function ISTimedActionQueue.add(action)
    if YeseMarket.Const and YeseMarket.Const.FUEL_CHARGING_ENABLED == false then
        return oldTimedActionAdd(action)
    end
    local source = fuelActionSource(action)
    if source then
        if hasQueuedFuelAction(action.character) then
            sayKey(action.character, "FuelAlreadyFueling")
            return nil
        end
        local units = prepareFuelPlan(action, source)
        if hasKnownZeroBalance(action.character) then
            sayKey(action.character, "FuelNoMoney")
            return nil
        end
        if units > 0 then
            return oldTimedActionAdd(YeseMarket.FuelPrepayAction:new(action.character, action, source, units))
        end
    end
    return oldTimedActionAdd(action)
end

function ISRefuelFromGasPump:stop()
    settlePayment(self)
    oldVehicleStop(self)
end

function ISRefuelFromGasPump:perform()
    settlePayment(self)
    oldVehiclePerform(self)
end

function ISRefuelFromGasPump:complete()
    local ok = oldVehicleComplete(self)
    settlePayment(self)
    return ok
end

function ISTakeFuel:stop()
    settlePayment(self)
    oldTakeFuelStop(self)
end

function ISTakeFuel:perform()
    settlePayment(self)
    oldTakeFuelPerform(self)
end

function ISTakeFuel:complete()
    local ok = oldTakeFuelComplete(self)
    settlePayment(self)
    return ok
end
