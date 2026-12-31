require "MewrenTrading/settings"
require "MewrenTrading/catalog"
require "MewrenTrading/protocol"
require "MewrenTrading/trait_rules"
require "MewrenTrading/client_api"
require "MewrenTrading/economy"
require "MewrenTrading/single_player_bridge"
require "MewrenTrading/extra_life"
require "MewrenTrading/vehicle_ticket_patch"
require "MewrenTrading/managed_catalog_client"
require "MewrenTrading/animal_catalog_client"
require "MewrenTrading/ui/bootstrap"
require "ISUI/ISInventoryPaneContextMenu"

if YeseMarket.EventsLoaded then
    return
end
YeseMarket.EventsLoaded = true

local C = YeseMarket.Const
local P = (YeseMarket and YeseMarket.Protocol) or { Module = "YeseMarket", C2S = {}, S2C = {} }
local C2S = P.C2S or {}
local S2C = P.S2C or {}
local unpackArgs = unpack or (table and table.unpack) or function() return nil end
local pendingTraitWindowRefreshTicks = 0
local pendingInitialStateRequest = nil
local INITIAL_STATE_RETRY_MS = 2500
local INITIAL_STATE_MAX_RETRIES = 3

local function scheduleInitialStateRequest(window, player)
    pendingInitialStateRequest = {
        window = window,
        player = player,
        readyAt = (getTimestampMs and getTimestampMs() or 0) + 50,
        ticks = 2,
        attempts = 0,
        baselineRevision = math.max(0, math.floor(tonumber(YeseMarket.SharedStateRevision) or 0)),
    }
end

local function processInitialStateRequest()
    local pending = pendingInitialStateRequest
    if not pending then
        return
    end
    local window = pending.window
    if window ~= YeseMarket.Window or not window or (window.getIsVisible and not window:getIsVisible()) then
        pendingInitialStateRequest = nil
        return
    end
    local currentRevision = math.max(0, math.floor(tonumber(YeseMarket.SharedStateRevision) or 0))
    if currentRevision > pending.baselineRevision then
        pendingInitialStateRequest = nil
        return
    end
    pending.ticks = math.max(0, math.floor(tonumber(pending.ticks) or 0) - 1)
    local now = getTimestampMs and getTimestampMs() or 0
    if pending.ticks > 0 or (pending.readyAt > 0 and now < pending.readyAt) then
        return
    end
    if YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() and YeseMarket.InitializeSinglePlayerBackend then
        pendingInitialStateRequest = nil
        local initialized = YeseMarket.InitializeSinglePlayerBackend(pending.player, true)
        if initialized ~= true and window.completeInitialOpen then
            window:completeInitialOpen()
        end
        return
    end
    -- Clear or schedule before sending: the handler can run synchronously.
    pending.attempts = pending.attempts + 1
    if pending.attempts <= INITIAL_STATE_MAX_RETRIES then
        pending.readyAt = now + INITIAL_STATE_RETRY_MS
        pending.ticks = 0
    else
        pendingInitialStateRequest = nil
    end
    YeseMarket.SendMarketCommand(C2S.RequestState)
end

local function localizeTraitRows(rows)
    if type(rows) ~= "table" then
        return {}
    end
    local result = {}
    for _, row in ipairs(rows) do
        if YeseMarket.Traits and YeseMarket.Traits.LocalizeTraitInfo then
            table.insert(result, YeseMarket.Traits.LocalizeTraitInfo(row))
        else
            table.insert(result, row)
        end
    end
    return result
end

local function text(key)
    local fallback = "IGUI_YeseMarket_" .. tostring(key)
    if YeseMarket.Text then
        local ok, value = pcall(function() return YeseMarket.Text(key) end)
        if ok and value and value ~= "" and value ~= fallback then
            return value
        end
    end
    return fallback
end

local itemParamNoticeKeys = {
    TradeListedBroadcast = 2,
    BuyOrderCreatedBroadcast = 2,
    TradeCancelledBroadcast = 2,
    AdminTradeDelistedOwner = 1,
    AdminBuyOrderDelistedOwner = 1,
    AuctionCreatedBroadcast = 2,
    AuctionCreatedBroadcastMore = 2,
    AuctionOutbid = 1,
    AuctionOutbidMore = 1,
    AuctionWon = 1,
    AuctionWonMore = 1,
    AuctionWonBroadcast = 2,
    AuctionWonBroadcastMore = 2,
    AuctionFailedBroadcast = 1,
    AuctionFailedBroadcastMore = 1,
    AuctionCancelledBroadcast = 1,
    AuctionCancelledBroadcastMore = 1,
}

local itemParamMessageKeys = {
    AdminTradeDelisted = 2,
    AdminBuyOrderDelisted = 2,
    MysteryBoxOpened = 1,
}

local silentMessageKeys = {
    SkillRestoreStored = true,
    VehicleCatalogBatchResult = true,
    AnimalCatalogBatchResult = true,
    FurnitureCatalogBatchResult = true,
    SkillRestoreNoMoney = true,
    SkillRestoreRecipeNoMoney = true,
    SkillRestoreSkillsDone = true,
    SkillRestoreRecipesDone = true,
    SkillRestoreSkillsNothing = true,
    SkillRestoreRecipesNothing = true,
}

local function localizedItemParams(params, itemIndex)
    if not itemIndex then
        return params
    end
    local localized = {}
    for index, value in ipairs(params or {}) do
        localized[index] = value
    end
    local itemType = tostring(localized[itemIndex] or "")
    if itemType ~= "" and YeseMarket.ItemDisplayName then
        localized[itemIndex] = YeseMarket.ItemDisplayName(itemType, itemType)
    end
    return localized
end

local function localizedNoticeParams(key, params)
    return localizedItemParams(params, itemParamNoticeKeys[tostring(key or "")])
end

local function normalizePlayerNum(playerNum)
    if type(playerNum) == "number" then
        return playerNum
    end
    if playerNum and playerNum.getPlayerNum then
        local ok, value = pcall(function() return playerNum:getPlayerNum() end)
        if ok and value then
            return value
        end
    end
    return 0
end

local function hasOption(context, name)
    if not context or type(context.options) ~= "table" then
        return false
    end
    for _, option in ipairs(context.options) do
        if option and option.name == name then
            return true
        end
    end
    return false
end

local function addOpenOption(playerNum, context)
    local title = text("OpenMenu")
    if not context or hasOption(context, title) or not context.addOption then
        return
    end
    local normalizedPlayerNum = normalizePlayerNum(playerNum)
    context:addOption(title, nil, function()
        YeseMarket.Open(normalizedPlayerNum)
    end)
end

local tradeNamePattern = nil
local tradeNamePatternReady = false

local function vanillaTradeNamePattern()
    if tradeNamePatternReady then
        return tradeNamePattern
    end
    tradeNamePatternReady = true
    local ok, template = pcall(function()
        return getText("ContextMenu_Trade")
    end)
    if ok and type(template) == "string" and string.find(template, "%%1") ~= nil then
        local marker = "\1"
        local pre = string.gsub(template, "%%1", marker)
        local escaped = string.gsub(pre, "([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
        tradeNamePattern = "^" .. string.gsub(escaped, marker, ".+") .. "$"
    end
    return tradeNamePattern
end

-- 隐藏原版右键玩家的「交易」选项（由 Java createMenuEntries 添加，OnFill 事件时已在菜单里）。
local function removeVanillaTradeOptions(context)
    if context == nil or type(context.options) ~= "table" then
        return
    end
    if isClient == nil or isClient() ~= true then
        return
    end
    local onTrade = ISWorldObjectContextMenu ~= nil and ISWorldObjectContextMenu.onTrade or nil
    local namePattern = vanillaTradeNamePattern()
    local index = 1
    local removedAny = false
    while index <= #context.options do
        local option = context.options[index]
        local isTrade = option ~= nil and onTrade ~= nil and option.onSelect == onTrade
        if not isTrade and option ~= nil and namePattern ~= nil and type(option.name) == "string" then
            isTrade = string.match(option.name, namePattern) ~= nil
        end
        if isTrade then
            removedAny = true
            table.remove(context.options, index)
            if type(context.optionPool) == "table" then
                table.insert(context.optionPool, option)
            end
        else
            if option ~= nil then
                option.id = index
            end
            index = index + 1
        end
    end
    if removedAny then
        context.numOptions = #context.options + 1
        if context.calcHeight ~= nil then
            pcall(function() context:calcHeight() end)
        end
        if context.calcWidth ~= nil and context.setWidth ~= nil then
            pcall(function() context:setWidth(context:calcWidth()) end)
        end
    end
end

local function moneyDepositAmount(player)
    if not player then
        return 0, 0
    end
    -- 右键菜单直接展示兑换比率，必须拿到最新沙盒值：引擎保证 SandboxVars 在世界
    -- 载入后(单机/主机)和联机同步后是实时权威值，这里按需刷新 Const 缓存，
    -- 避免还没开过交易站窗口时显示启动期的旧值
    if YeseMarket.ApplySandboxOptions then
        pcall(YeseMarket.ApplySandboxOptions)
    end
    local moneyPerCoin = math.max(1, math.floor(tonumber(C.MONEY_PER_COIN) or 100))
    local depositLimit = math.max(moneyPerCoin, math.floor(tonumber(C.MONEY_DEPOSIT_LIMIT) or 1000))
    local count = 0
    local inventory = player.getInventory and player:getInventory() or nil
    local items = inventory and inventory.getItems and inventory:getItems() or nil
    if items then
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if item and item.getFullType and item:getFullType() == C.MONEY_TYPE then
                count = count + 1
                if count >= depositLimit then
                    break
                end
            end
        end
    end
    local usable = math.floor(count / moneyPerCoin) * moneyPerCoin
    return usable, usable / moneyPerCoin
end

local function depositMoney()
    YeseMarket.SendMarketCommand(C2S.DepositMoney)
end

local function mainInventoryItemCount(player, fullType, limit)
    if not YeseMarket.FindInventoryItems then
        return 0
    end
    local found = YeseMarket.FindInventoryItems(player, fullType, limit)
    return found and #found or 0
end

local function showNotice(player, message, color)
    if not message or message == "" then
        return
    end
    YeseMarket.ShowRadioNotice(player, message, color)
end

function YeseMarket.Open(playerNum)
    playerNum = normalizePlayerNum(playerNum)
    local player = getSpecificPlayer(playerNum or 0)
    if not player then return end
    if YeseMarket.Window then
        if YeseMarket.Window.getIsVisible and YeseMarket.Window:getIsVisible() then
            YeseMarket.Window.player = player
            if YeseMarket.Window.clampToScreen then
                YeseMarket.Window:clampToScreen()
            end
            if YeseMarket.Window.bringToTop then
                YeseMarket.Window:bringToTop()
            end
            YeseMarket.SendMarketCommand(C2S.RequestState)
            return
        end
        YeseMarket.Window:close()
    end

    local screenW = getCore():getScreenWidth()
    local screenH = getCore():getScreenHeight()
    local width = math.max(1, math.min(1550, screenW - 24))
    local height = math.max(1, math.min(935, screenH - 24))
    if YeseMarket.UILayout and YeseMarket.UILayout.WindowSize then
        width, height = YeseMarket.UILayout.WindowSize(screenW, screenH)
    else
        width = math.max(math.min(620, screenW), width)
        height = math.max(math.min(520, screenH), height)
    end
    -- Fixed size comes from the current screen; old resized dimensions are ignored.
    local x = tonumber(YeseMarket.WindowX) or math.max(20, (getCore():getScreenWidth() - width) / 2)
    local y = tonumber(YeseMarket.WindowY) or math.max(20, (getCore():getScreenHeight() - height) / 2)
    if YeseMarket.ClampWindowPosition then
        x, y = YeseMarket.ClampWindowPosition(x, y, width, height)
    end
    YeseMarket.Window = YeseMarket.UI:new(x, y, width, height, player)
    YeseMarket.Window:initialise()
    YeseMarket.Window:addToUIManager()
    if YeseMarket.Window.bringToTop then
        YeseMarket.Window:bringToTop()
    end
    -- In single player this request executes server work synchronously.  Defer
    -- it until the shell has had a chance to render, rather than blocking the
    -- context-menu click on catalog/bootstrap work.
    scheduleInitialStateRequest(YeseMarket.Window, player)
end

local function addWorldContext(playerNum, context, worldObjects, test)
    removeVanillaTradeOptions(context)
    if test then
        return
    end
    -- Market opening entry moved to the vanilla left-side HUD.
end

local function addInventoryContext(playerNum, context, items, test)
    if test then
        return
    end
    playerNum = normalizePlayerNum(playerNum)
    local player = getSpecificPlayer(playerNum)
    local clicked = items and items[1]
    if clicked and not instanceof(clicked, "InventoryItem") then
        clicked = clicked.items and clicked.items[1] or nil
    end

    if clicked and clicked:getFullType() == C.TICKET_TYPE and YeseMarket.IsVehicleTicketInInventory(player, clicked) and context and context.addOption then
        context:addOption(text("UseVehicleTicket"), clicked, function(item)
            ISTimedActionQueue.add(YeseMarket.VehicleTicketAction:new(player, item))
        end)
    end

    if clicked and clicked:getFullType() == C.MONEY_TYPE and player and YeseMarket.IsInMainInventory(player, clicked) and context and context.addOption then
        local moneyCount, coinCount = moneyDepositAmount(player)
        if moneyCount >= math.max(1, math.floor(tonumber(C.MONEY_PER_COIN) or 100)) then
            context:addOption(string.format(text("DepositMoneyContext"), moneyCount, coinCount), clicked, function()
                depositMoney()
            end)
        end
    end

    if clicked and player and YeseMarket.IsInMainInventory(player, clicked) and context and context.addOption then
        local fullType = clicked:getFullType()
        if fullType == C.SCRATCH_WINNER_TYPE then
            context:addOption(text("ScratchWinnerRedeemContext"), clicked, function()
                YeseMarket.SendMarketCommand(C2S.RedeemScratchWinner)
            end)
        elseif fullType == C.SCRATCH_LOSER_TYPE then
            local needed = math.max(1, math.floor(tonumber(C.SCRATCH_LOSER_RECYCLE_COUNT) or 10))
            if mainInventoryItemCount(player, C.SCRATCH_LOSER_TYPE, needed) >= needed then
                context:addOption(string.format(text("ScratchLoserRecycleContext"), needed), clicked, function()
                    YeseMarket.SendMarketCommand(C2S.RecycleScratchLosers)
                end)
            end
        end
    end

    -- Keep item-specific YeseMarket context actions above, but do not add
    -- the generic "Open Survivor Trading Post" entry to inventory right-click menus.
end

local createMenuWrapper = nil
local wrappedCreateMenuOriginal = nil
local neatBuildingToggleHooked = false

-- 调用链上的 createMenu 包装器（例如 Neat Building disablecontextmenuwhendrag.lua）
-- 可能在 ISEntityUI.players 仍为 nil 时写成 ISEntityUI.players[playerNum]。
-- 原版把 players 留到 EnsurePlayers/ReadIni 才建成 table；Kahlua 的 and 不会先检查中间字段，
-- 右键世界会变成 attempted index: 0.0 of non-table: null。
-- 先走官方 EnsurePlayers，再用 pcall 调用原函数，避免第三方包装器把整次右键菜单打掉。
local function callWorldObjectCreateMenu(original, player, worldobjects, x, y, test)
    if type(original) ~= "function" then
        return nil
    end
    if ISEntityUI ~= nil and ISEntityUI.players == nil then
        local ensurePlayers = ISEntityUI.EnsurePlayers
        if type(ensurePlayers) == "function" then
            pcall(ensurePlayers)
        end
    end
    local ok, result = pcall(original, player, worldobjects, x, y, test)
    if ok then
        return result
    end
    print("[YeseMarket] ISWorldObjectContextMenu.createMenu failed: " .. tostring(result))
    return nil
end

-- 右键玩家时 Java 侧 createMenuEntries 返回 true，createMenu 提前 return true，
-- OnFillWorldObjectContextMenu 不会触发，只能包装 createMenu 在返回后清理。
-- 注意不能再用 ISContextMenu.get 取实例（它会 clear 菜单），用 getPlayerContextMenu。
-- 用函数引用判断是否已是本包装器，这样 Neat Building 开关把 createMenu 换回去后可以再包一层。
local function wrapVanillaCreateMenu()
    if type(ISWorldObjectContextMenu) ~= "table" or type(ISWorldObjectContextMenu.createMenu) ~= "function" then
        return
    end
    if ISWorldObjectContextMenu.createMenu == createMenuWrapper then
        return
    end
    wrappedCreateMenuOriginal = ISWorldObjectContextMenu.createMenu
    createMenuWrapper = function(player, worldobjects, x, y, test)
        local result = callWorldObjectCreateMenu(wrappedCreateMenuOriginal, player, worldobjects, x, y, test)
        local context = result
        if type(context) ~= "table" and type(getPlayerContextMenu) == "function" then
            local ok, fetched = pcall(getPlayerContextMenu, player)
            if ok then
                context = fetched
            end
        end
        pcall(removeVanillaTradeOptions, context)
        return result
    end
    ISWorldObjectContextMenu.createMenu = createMenuWrapper
end

local function hookNeatBuildingCreateMenuToggle()
    if neatBuildingToggleHooked then
        return
    end
    if type(NB_RegisterUiToggleCallback) ~= "function" then
        return
    end
    neatBuildingToggleHooked = true
    NB_RegisterUiToggleCallback(function(_enabled)
        wrapVanillaCreateMenu()
    end)
end

local compostInteractionPatched = false

-- B42 原版 bug 防御：堆肥箱实体脚本 entity_composter.txt 把 ContextMenuConfig 的
-- customSubmenu 指向 ContextMenuCode.CompostInteraction，但 Java 侧
-- doContextConfigOptions 对 customSubmenu 统一按新约定只传
-- (context, {option, entity, playerObj, extraParam}) 两个参数，而原版函数仍是旧签名
-- (context, option, compost, playerObj, param)，playerObj 为 nil 导致右键堆肥箱必崩
-- （attempted index: getInventory of non-table: null）。
-- 堆肥箱建成时 BuildRecipeCode.composter.OnCreate 会在同格创建旧系统 IsoCompost
-- （AddSpecialObject），实体选项触发时优先接通它，保住取肥功能。
local function findCompostOnEntitySquare(entity)
    if entity == nil or entity.getSquare == nil then
        return nil
    end
    local ok, square = pcall(function() return entity:getSquare() end)
    if not ok or square == nil or square.getSpecialObjects == nil then
        return nil
    end
    local specials = square:getSpecialObjects()
    if specials == nil then
        return nil
    end
    for i = 0, specials:size() - 1 do
        local obj = specials:get(i)
        if obj ~= nil and instanceof(obj, "IsoCompost") then
            return obj
        end
    end
    return nil
end

local function patchCompostInteraction()
    if compostInteractionPatched then
        return
    end
    if type(ContextMenuCode) ~= "table" or type(ContextMenuCode.CompostInteraction) ~= "function" then
        return
    end
    compostInteractionPatched = true
    local original = ContextMenuCode.CompostInteraction
    ContextMenuCode.CompostInteraction = function(context, option, compost, playerObj, param)
        if playerObj == nil and type(option) == "table" then
            local params = option
            option = params.option
            playerObj = params.playerObj
            param = params.extraParam
            compost = params.entity
            -- 实体本身没有 getCompost 时，找同格的 IsoCompost（已建成堆肥箱）
            if compost ~= nil and compost.getCompost == nil then
                compost = findCompostOnEntitySquare(compost)
            end
            if option == nil or playerObj == nil or compost == nil or compost.getCompost == nil then
                -- 建造中的堆肥箱还没有 IsoCompost，无肥可取，置灰防崩
                if type(option) == "table" then
                    option.notAvailable = true
                end
                return
            end
        end
        return original(context, option, compost, playerObj, param)
    end
end

local function onStart()
    YeseMarket.SharedStateRevision = 0
    pendingInitialStateRequest = nil
    wrapVanillaCreateMenu()
    hookNeatBuildingCreateMenuToggle()
    patchCompostInteraction()
    -- 世界已初始化（ItemPickerJava.Parse 完毕、全部 mod 脚本/掉落表就绪），
    -- 重建物品资格缓存；单机共用一个 Lua 状态，同时覆盖单机服务端逻辑
    if YeseMarket.ManagedCatalog and YeseMarket.ManagedCatalog.RefreshEligibleFullTypes then
        YeseMarket.ManagedCatalog.RefreshEligibleFullTypes()
    end
    if YeseMarket.ResetEmoteEntitlements then
        YeseMarket.ResetEmoteEntitlements()
    end
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() and YeseMarket.InitializeSinglePlayerBackend then
        YeseMarket.InitializeSinglePlayerBackend(player)
        YeseMarket.SendMarketCommand(C2S.RequestEmoteEntitlements)
        return
    end
    -- Server RequestState includes EmoteEntitlements in the same login sync (avoids P1-01 throttle collision).
    YeseMarket.SendMarketCommand(C2S.RequestState)
end

local function refreshWindowState(mode)
    local window = YeseMarket.Window
    if not window then
        return
    end
    if window.invalidateState then
        window:invalidateState(mode)
    elseif window.refresh then
        local domains = {}
        domains[tostring(mode or "full")] = true
        window:refresh(domains)
    end
end

local function requestTraitWindowRefresh(ticks)
    ticks = math.max(1, math.floor(tonumber(ticks) or 1))
    pendingTraitWindowRefreshTicks = math.max(pendingTraitWindowRefreshTicks or 0, ticks)
end

local function onTick()
    local window = YeseMarket.Window
    processInitialStateRequest()
    if window and window.finishDeferredOpen then
        window:finishDeferredOpen()
    end
    local managedClient = YeseMarket.ManagedCatalogClient
    if managedClient ~= nil and managedClient.UpdateCandidateScan ~= nil then
        local changed, domain = managedClient.UpdateCandidateScan(24)
        if changed and domain ~= nil then
            refreshWindowState(domain)
        end
    end
    if (pendingTraitWindowRefreshTicks or 0) <= 0 then
        return
    end
    pendingTraitWindowRefreshTicks = pendingTraitWindowRefreshTicks - 1
    if pendingTraitWindowRefreshTicks <= 0 then
        refreshWindowState("player")
    end
end

local function applySharedState(args)
    args = args or {}
    if type(args.sandboxConfig) == "table" and YeseMarket.ApplyServerSandboxConfig then
        YeseMarket.ApplyServerSandboxConfig(args.sandboxConfig)
    end
    local econ = YeseMarket.DataBucket(C.ECONOMY_KEY)
    econ.day = args.economy and args.economy.day or econ.day or -1
    econ.nextRefreshWorldHours = args.economy and args.economy.nextRefreshWorldHours or econ.nextRefreshWorldHours
    econ.prices = args.economy and args.economy.prices or econ.prices or {}
    econ.trends = args.economy and args.economy.trends or econ.trends or {}
    econ.fuelPrice = args.economy and args.economy.fuelPrice or econ.fuelPrice
    econ.fuelPriceFactor = args.economy and args.economy.fuelPriceFactor or econ.fuelPriceFactor
    econ.fuelPriceTrend = args.economy and args.economy.fuelPriceTrend or econ.fuelPriceTrend
    econ.fuelPricePeriod = args.economy and args.economy.fuelPricePeriod or econ.fuelPricePeriod
    if args.vehicles ~= nil then
        YeseMarket.Vehicles = args.vehicles or {}
    end
    if args.vehicleServices ~= nil then
        YeseMarket.VehicleServices = args.vehicleServices or {}
    end
    if args.vehicleGoods ~= nil then
        YeseMarket.VehicleGoods = args.vehicleGoods or {}
    end
    if args.animals ~= nil then
        YeseMarket.Animals = args.animals or {}
    end
    if args.furnitureCatalog ~= nil then
        YeseMarket.FurnitureGoods = args.furnitureCatalog or {}
    end
    if args.emoteRotation ~= nil then
        YeseMarket.EmoteRotation = args.emoteRotation
    end
    YeseMarket.SetDynamicMarket(args.goods or YeseMarket.DynamicGoods or {}, args.recycleGoods or YeseMarket.DynamicRecycleGoods or {}, econ.day, args.mewGoods or YeseMarket.DynamicMewGoods or {})
    YeseMarket.AdminPriceOverrides = type(args.priceOverrides) == "table" and args.priceOverrides or YeseMarket.AdminPriceOverrides or {
        service = {},
        vehicle = {},
    }
    YeseMarket.AdminPriceOverrides.service = type(YeseMarket.AdminPriceOverrides.service) == "table" and YeseMarket.AdminPriceOverrides.service or {}
    YeseMarket.AdminPriceOverrides.vehicle = type(YeseMarket.AdminPriceOverrides.vehicle) == "table" and YeseMarket.AdminPriceOverrides.vehicle or {}
    if args.lottery ~= nil then
        local lottery = YeseMarket.DataBucket(C.LOTTERY_KEY)
        for key, value in pairs(args.lottery or {}) do
            lottery[key] = value
        end
        lottery.history = type(lottery.history) == "table" and lottery.history or {}
    end
    -- Count a successfully applied payload, not merely a received packet.
    YeseMarket.SharedStateRevision = math.max(0, math.floor(tonumber(YeseMarket.SharedStateRevision) or 0)) + 1
end

local function applyManagedCatalogState(args, player)
    args = type(args) == "table" and args or {}
    local catalogChanged = false
    local resultChanged = false
    local itemChanged = false
    local transferChanged = false
    if YeseMarket.ManagedCatalogClient and YeseMarket.ManagedCatalogClient.ApplyAdminState then
        catalogChanged, resultChanged, itemChanged, transferChanged = YeseMarket.ManagedCatalogClient.ApplyAdminState(args)
    end
    if catalogChanged then
        refreshWindowState(itemChanged and "managedCatalogItem" or "managedCatalog")
    end
    if resultChanged then
        refreshWindowState("managedCatalogResult")
    end
    if transferChanged then
        refreshWindowState("managedCatalogTransfer")
    end
    if args.ok == false and type(args.errorKey) == "string" and args.errorKey ~= "" then
        showNotice(player, YeseMarket.Text(args.errorKey), args.color)
    end
end

local function isManagedCatalogTransferResult(command)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.TransferResultCommand == nil then
        return false
    end
    return command == client.TransferResultCommand()
end

local function applyManagedCatalogTransferResult(args)
    local client = YeseMarket.ManagedCatalogClient
    if client == nil or client.ApplyTransferResult == nil then
        return
    end
    if client.ApplyTransferResult(args) then
        refreshWindowState("managedCatalogTransfer")
    end
end

local function applyAnimalCatalogState(args, player)
    local client = YeseMarket.AnimalCatalogClient
    if client ~= nil and client.ApplyState ~= nil and client.ApplyState(args) then
        refreshWindowState("animalCatalog")
    end
    if args and args.ok == false and type(args.errorKey) == "string" and args.errorKey ~= "" then
        showNotice(player, YeseMarket.Text(args.errorKey), args.color)
    elseif args and args.ok == true and tostring(args.id or "") ~= "" then
        showNotice(player, YeseMarket.Text("AnimalCatalog_Saved"), args.color)
    end
end

local function applyAnimalCatalogTransferResult(args, player)
    local client = YeseMarket.AnimalCatalogClient
    if client ~= nil and client.ApplyTransferResult ~= nil and client.ApplyTransferResult(args) then
        refreshWindowState("animalCatalogTransfer")
        if args and args.ok == false and type(args.errorKey) == "string" and args.errorKey ~= "" then
            showNotice(player, YeseMarket.Text(args.errorKey), args.color)
        elseif args and args.ok == true and args.operation == "export" then
            showNotice(player, YeseMarket.Text("AnimalCatalog_ExportSuccess"), args.color)
        elseif args and args.ok == true and args.operation == "import" then
            showNotice(player, YeseMarket.Text("AnimalCatalog_ImportSuccess"), args.color)
        end
    end
end

local function applyTradeState(args)
    local receivedAt = 0
    if getTimestamp ~= nil then
        local ok, value = pcall(function() return getTimestamp() end)
        value = tonumber(ok and value or nil)
        if value ~= nil and value > 0 then receivedAt = math.floor(value) end
    end
    local serverNow = math.max(0, math.floor(tonumber(args and args.serverNow) or 0))
    local existing = type(YeseMarket.ClientTrades) == "table" and YeseMarket.ClientTrades or {}
    local pageReady = args and args.pageReady == true
    if pageReady ~= true then
        existing.tradeActiveListings = math.max(0, math.floor(tonumber(args and args.tradeActiveListings) or existing.tradeActiveListings or 0))
        existing.serverNow = serverNow
        existing.receivedAt = receivedAt
        existing.serverTimeOffset = serverNow > 0 and receivedAt > 0 and (serverNow - receivedAt) or existing.serverTimeOffset
        existing.paged = true
        existing.pageReady = existing.pageReady == true
        existing.list = existing.list or {}
        existing.buyOrders = existing.buyOrders or {}
        existing.pageRows = existing.pageRows or {}
        existing.mineListings = existing.mineListings or {}
        existing.tradeGroups = existing.tradeGroups or {}
        existing.buyOrderGroups = existing.buyOrderGroups or {}
        YeseMarket.ClientTrades = existing
        return
    end
    YeseMarket.ClientTrades = {
        list = (args and args.trades) or {},
        buyOrders = (args and args.buyOrders) or {},
        pageRows = (args and args.pageRows) or {},
        mineListings = (args and args.mineListings) or {},
        tradeGroups = {},
        buyOrderGroups = {},
        tradeActiveListings = math.max(0, math.floor(tonumber(args and args.tradeActiveListings) or 0)),
        paged = true,
        pageReady = true,
        page = math.max(1, math.floor(tonumber(args and args.page) or 1)),
        pageSize = math.max(1, math.floor(tonumber(args and args.pageSize) or 20)),
        total = math.max(0, math.floor(tonumber(args and args.total) or 0)),
        totalPages = math.max(1, math.floor(tonumber(args and args.totalPages) or 1)),
        filter = tostring(args and args.filter or "all"),
        category = tostring(args and args.category or "all"),
        mineOnly = args and args.mineOnly == true or false,
        sort = tostring(args and args.sort or "oldest"),
        query = tostring(args and args.query or ""),
        serverNow = serverNow,
        receivedAt = receivedAt,
        serverTimeOffset = serverNow > 0 and receivedAt > 0 and (serverNow - receivedAt) or nil,
    }
end

local function applyAuctionState(args)
    local receivedAt = 0
    if getTimestamp ~= nil then
        local ok, value = pcall(function() return getTimestamp() end)
        value = tonumber(ok and value or nil)
        if value ~= nil and value > 0 then receivedAt = math.floor(value) end
    end
    local serverNow = math.max(0, math.floor(tonumber(args and args.serverNow) or 0))
    YeseMarket.ClientAuctions = {
        list = (args and args.auctions) or {},
        serverNow = serverNow,
        receivedAt = receivedAt,
        serverTimeOffset = serverNow > 0 and receivedAt > 0 and (serverNow - receivedAt) or nil,
    }
end

local function applyAdminAccountState(args)
    local rows = {}
    for _, row in ipairs(type(args and args.accounts) == "table" and args.accounts or {}) do
        local accountKey = tostring(row and row.accountKey or "")
        local playerName = tostring(row and row.playerName or "")
        if accountKey ~= "" and playerName ~= "" then
            table.insert(rows, {
                accountKey = accountKey,
                playerName = playerName,
                balance = math.max(0, math.floor(tonumber(row.balance) or 0)),
                mewCoins = math.max(0, math.floor(tonumber(row.mewCoins) or 0)),
                recipePages = tonumber(row.recipePages),
                researchData = tonumber(row.researchData),
                gunsmithRevision = tonumber(row.gunsmithRevision),
            })
        end
    end
    YeseMarket.AdminAccountRows = rows
end

local function applyAdminBalanceResult(args)
    args = args or {}
    local accountKey = tostring(args.accountKey or "")
    for _, row in ipairs(YeseMarket.AdminAccountRows or {}) do
        if tostring(row.accountKey or "") == accountKey then
            local currency=args.currency
            if currency=="recipePages" or currency=="researchData" then
                local revision=tonumber(args.gunsmithRevision)
                if revision and (not row.gunsmithRevision or revision>=row.gunsmithRevision) then
                    row[currency]=tonumber(args.newBalance or args.oldBalance)
                    row.gunsmithRevision=revision
                end
            else
                row.balance = math.max(0, math.floor(tonumber(args.newBalance or args.oldBalance) or tonumber(row.balance) or 0))
            end
            break
        end
    end
end

local function applyAdminAccountFlowPage(args)
    args = type(args) == "table" and args or {}
    local rows = {}
    for _, row in ipairs(type(args.rows) == "table" and args.rows or {}) do
        if type(row) == "table" then
            table.insert(rows, {
                time = tostring(row.time or ""),
                playerName = row.playerName and tostring(row.playerName) or nil,
                kind = tostring(row.kind or ""),
                direction = tostring(row.direction or "out") == "in" and "in" or "out",
                item = tostring(row.item or ""),
                amount = math.max(0, math.floor(tonumber(row.amount) or 0)),
                coins = math.max(0, math.floor(tonumber(row.coins) or 0)),
                peer = row.peer and tostring(row.peer) or nil,
                label = row.label and tostring(row.label) or nil,
                labelKey = row.labelKey and tostring(row.labelKey) or nil,
                cash = row.cash ~= nil and math.max(0, math.floor(tonumber(row.cash) or 0)) or nil,
                items = type(row.items) == "table" and row.items or nil,
            })
        end
    end
    YeseMarket.AdminAccountFlowPage = {
        scope = args.scope=="market" and "market" or "account",
        currency = args.currency,
        accountKey = tostring(args.accountKey or ""),
        playerName = tostring(args.playerName or ""),
        day = math.max(0, math.floor(tonumber(args.day) or 0)),
        page = math.max(1, math.floor(tonumber(args.page) or 1)),
        pageSize = math.max(1, math.floor(tonumber(args.pageSize) or 1)),
        total = math.max(0, math.floor(tonumber(args.total) or 0)),
        totalPages = math.max(1, math.floor(tonumber(args.totalPages) or 1)),
        rows = rows,
    }
end

local function applyPlayerState(player, args)
    local pdata = YeseMarket.PlayerData(player)
    if args and args.partial == true then
        if args.coins ~= nil then
            pdata.coins = math.max(0, math.floor(tonumber(args.coins) or 0))
        end
        if args.mewCoins ~= nil then
            pdata.mewCoins = math.max(0, math.floor(tonumber(args.mewCoins) or 0))
        end
        pdata.stateRevision = math.max(0, math.floor(tonumber(pdata.stateRevision) or 0)) + 1
        return
    end
    local previousCharges = pdata.extraLifeCharges or 0
    pdata.stateReady = true
    pdata.mewCheckoutNonce = args and args.mewCheckoutNonce or nil
    pdata.mewCoins = math.max(0, math.floor(tonumber(args and args.mewCoins) or 0))
    pdata.coins = args and (args.coins or pdata.coins or 0) or pdata.coins or 0
    pdata.flowDay = math.floor(tonumber(args and args.flowDay) or tonumber(pdata.flowDay) or -1)
    pdata.flowIncome = math.max(0, math.floor(tonumber(args and args.flowIncome) or tonumber(pdata.flowIncome) or 0))
    pdata.flowExpense = math.max(0, math.floor(tonumber(args and args.flowExpense) or tonumber(pdata.flowExpense) or 0))
    pdata.recentAccountFlows = type(args and args.recentAccountFlows) == "table" and args.recentAccountFlows or pdata.recentAccountFlows or {}
    pdata.extraLifeCharges = math.max(0, math.min(C.EXTRA_LIFE_MAX or 5, math.floor(tonumber(args and args.extraLifeCharges) or tonumber(pdata.extraLifeCharges) or 0)))
    pdata.extraLifeMax = math.max(1, math.floor(tonumber(args and args.extraLifeMax) or tonumber(pdata.extraLifeMax) or tonumber(C.EXTRA_LIFE_MAX) or 5))
    pdata.traitShopAddedCount = math.max(0, math.floor(tonumber(args and args.traitShopAddedCount) or tonumber(pdata.traitShopAddedCount) or 0))
    pdata.traitShopAddedTraits = type(args and args.traitShopAddedTraits) == "table" and args.traitShopAddedTraits or pdata.traitShopAddedTraits or {}
    pdata.traitShopOwnedTraits = type(args and args.traitShopOwnedTraits) == "table" and localizeTraitRows(args.traitShopOwnedTraits) or pdata.traitShopOwnedTraits or {}
    pdata.traitShopOwnedTraitsReady = type(args and args.traitShopOwnedTraits) == "table" or pdata.traitShopOwnedTraitsReady == true
    pdata.pendingDeliveries = type(args and args.pendingDeliveries) == "table" and args.pendingDeliveries or pdata.pendingDeliveries or {}
    local receivedAt = 0
    if getTimestamp ~= nil then
        local okStamp, stampValue = pcall(function() return getTimestamp() end)
        stampValue = tonumber(okStamp and stampValue or nil)
        if stampValue ~= nil and stampValue > 0 then
            receivedAt = math.floor(stampValue)
        end
    end
    local serverNow = math.max(0, math.floor(tonumber(args and args.serverNow) or 0))
    pdata.serverNow = serverNow
    pdata.receivedAt = receivedAt
    if serverNow > 0 and receivedAt > 0 then
        pdata.serverTimeOffset = serverNow - receivedAt
    else
        pdata.serverTimeOffset = nil
    end
    local lotteryState = type(args and args.playerLottery) == "table" and args.playerLottery or args and args.lottery
    pdata.lottery = type(lotteryState) == "table" and lotteryState or pdata.lottery or { tickets = {}, prizes = {}, ticketCount = 0 }
    pdata.lottery.tickets = type(pdata.lottery.tickets) == "table" and pdata.lottery.tickets or {}
    pdata.lottery.prizes = type(pdata.lottery.prizes) == "table" and pdata.lottery.prizes or {}
    pdata.lottery.ticketCount = math.max(0, math.floor(tonumber(pdata.lottery.ticketCount) or #pdata.lottery.tickets or 0))
    if type(args and args.traitRestore) == "table" then pdata.traitRestore = args.traitRestore end
    pdata.skillRestore = type(args and args.skillRestore) == "table" and args.skillRestore or pdata.skillRestore or { skills = {}, totalSkillXp = 0, remainingSkillXp = 0, totalRecipes = 0, remainingRecipes = 0, autoRecipes = 0 }
    pdata.skillRestore.skills = type(pdata.skillRestore.skills) == "table" and pdata.skillRestore.skills or {}
    pdata.skillRestore.totalSkillXp = math.max(0, math.floor(tonumber(pdata.skillRestore.totalSkillXp) or 0))
    pdata.skillRestore.remainingSkillXp = math.max(0, math.floor(tonumber(pdata.skillRestore.remainingSkillXp) or 0))
    pdata.skillRestore.totalRecipes = math.max(0, math.floor(tonumber(pdata.skillRestore.totalRecipes) or 0))
    pdata.skillRestore.remainingRecipes = math.max(0, math.floor(tonumber(pdata.skillRestore.remainingRecipes) or 0))
    pdata.skillRestore.autoRecipes = math.max(0, math.floor(tonumber(pdata.skillRestore.autoRecipes) or 0))
    if args ~= nil and args.recycleQuota ~= nil then
        pdata.recycleQuota = type(args.recycleQuota) == "table" and args.recycleQuota or nil
    end
    pdata.tradeFeeRate = tonumber(args and args.tradeFeeRate) or tonumber(pdata.tradeFeeRate)
    pdata.tradeMineListings = math.max(0, math.floor(tonumber(args and args.tradeMineListings) or tonumber(pdata.tradeMineListings) or 0))
    pdata.tradeActiveListings = math.max(0, math.floor(tonumber(args and args.tradeActiveListings) or tonumber(pdata.tradeActiveListings) or 0))
    if YeseMarket.HandleExtraLifePlayerState then
        YeseMarket.HandleExtraLifePlayerState(player, pdata, previousCharges, pdata.extraLifeCharges)
    end
    pdata.stateRevision = math.max(0, math.floor(tonumber(pdata.stateRevision) or 0)) + 1
end

local function applyTraitShopMessageState(player, params)
    if type(params) ~= "table" then
        return
    end
    if params.traitShopAddedCount == nil and type(params.traitShopAddedTraits) ~= "table" and type(params.traitShopOwnedTraits) ~= "table" then
        return
    end

    local pdata = YeseMarket.PlayerData(player)
    if params.traitShopAddedCount ~= nil then
        pdata.traitShopAddedCount = math.max(0, math.floor(tonumber(params.traitShopAddedCount) or 0))
    end
    if type(params.traitShopAddedTraits) == "table" then
        pdata.traitShopAddedTraits = params.traitShopAddedTraits
    end
    if type(params.traitShopOwnedTraits) == "table" then
        pdata.traitShopOwnedTraits = localizeTraitRows(params.traitShopOwnedTraits)
        pdata.traitShopOwnedTraitsReady = true
    end
end

local function applyStatsState(args)
    local stats = YeseMarket.DataBucket(C.STATS_KEY)
    local incomingStats = (args and args.stats) or {}
    stats.day = incomingStats.day or stats.day or -1
    stats.todayVolume = incomingStats.todayVolume or stats.todayVolume or 0
    stats.yesterdayVolume = incomingStats.yesterdayVolume or stats.yesterdayVolume or 0
    stats.soldItems = incomingStats.soldItems or stats.soldItems or {}
    stats.recentEvents = incomingStats.recentEvents or stats.recentEvents or {}
end

function YeseMarket.HandleServerCommand(command, args, player)
    if command == S2C.SharedState then
        if type(args) ~= "table" or type(args.goods) ~= "table" then return end
        applySharedState(args)
        refreshWindowState("shared")
        local window = YeseMarket.Window
        if window and window.initialStateReady ~= true and window.completeInitialOpen then
            window:completeInitialOpen()
        end
        return
    elseif command == S2C.TradeState then
        applyTradeState(args)
        refreshWindowState("trades")
        return
    end

    player = player or (getSpecificPlayer and getSpecificPlayer(0) or nil)
    if not player then return end

    if command == S2C.AuctionState then
        applyAuctionState(args)
        refreshWindowState("auction")
    elseif command == S2C.PlayerState then
        applyPlayerState(player, args)
        refreshWindowState("player")
    elseif command == S2C.RedeemAdminState then
        YeseMarket.RedeemAdminState = type(args) == "table" and args or {}
        refreshWindowState("redeemAdmin")
    elseif command == S2C.RedeemResult then
        YeseMarket.RedeemResult = type(args) == "table" and args or {}
        refreshWindowState("redeem")
        refreshWindowState("redeemAdmin")
    elseif command == S2C.MewMarketResult then
        local payload = type(args) == "table" and args or {}
        local healed = YeseMarket.SettleMewMarketResult and YeseMarket.SettleMewMarketResult(player, payload) or false
        local page = YeseMarket.ActiveMewMarketPage
        if page and page.onPurchaseResult then page:onPurchaseResult(payload) end
        if healed then
            refreshWindowState("emoteEntitlements")
        end
        if YeseMarket.ShowRadioNotice then YeseMarket.ShowRadioNotice(player, YeseMarket.Text(payload.key or "MewShopInvalidRequest")) end
    elseif command == S2C.MewLedgerPage then
        YeseMarket.MewLedgerPage = type(args) == "table" and args or {}
        refreshWindowState("mewLedger")
    elseif command == S2C.MewCurrencyResult then
        YeseMarket.MewCurrencyResult = type(args) == "table" and args or {}
        refreshWindowState("mewResult")
    elseif command == S2C.AdminAccountState then
        applyAdminAccountState(args)
        refreshWindowState("adminAccounts")
    elseif command == S2C.AdminAccountFlowPage then
        applyAdminAccountFlowPage(args)
        refreshWindowState("adminAccountFlow")
    elseif command == S2C.ManagedCatalogState then
        applyManagedCatalogState(args, player)
    elseif command == S2C.VehicleCatalogState then
        YeseMarket.VehicleCatalogPage = type(args) == "table" and args or {}
        refreshWindowState("vehicleManage")
    elseif isManagedCatalogTransferResult(command) then
        applyManagedCatalogTransferResult(args)
    elseif command == S2C.AnimalCatalogState then
        applyAnimalCatalogState(args, player)
    elseif YeseMarket.AnimalCatalogClient ~= nil
            and YeseMarket.AnimalCatalogClient.TransferResultCommand ~= nil
            and command == YeseMarket.AnimalCatalogClient.TransferResultCommand() then
        applyAnimalCatalogTransferResult(args, player)
    elseif command == S2C.AdminBalanceResult then
        applyAdminBalanceResult(args)
        refreshWindowState("adminAccounts")
    elseif command == S2C.StatsState then
        applyStatsState(args)
        refreshWindowState("stats")
    elseif command == S2C.FuelPrepayResult and YeseMarket.HandleFuelPrepayResult then
        YeseMarket.HandleFuelPrepayResult(player, args or {})
    elseif command == S2C.TraitRollResult and YeseMarket.HandleTraitRollResult then
        YeseMarket.HandleTraitRollResult(player, args or {})
    elseif command == S2C.MysteryBoxRollResult and YeseMarket.HandleMysteryBoxRollResult then
        YeseMarket.HandleMysteryBoxRollResult(player, args or {})
    elseif command == S2C.RepairToolUses and YeseMarket.ApplyVehicleRepairToolUses then
        YeseMarket.ApplyVehicleRepairToolUses(player, args or {})
    elseif command == S2C.EmoteEntitlements and YeseMarket.ApplyEmoteEntitlements then
        if YeseMarket.ApplyEmoteEntitlements(args) then
            refreshWindowState("emoteEntitlements")
        end
    elseif command == S2C.EmoteUnlocked and YeseMarket.ApplyEmoteUnlocked then
        if YeseMarket.ApplyEmoteUnlocked(args and args.emoteId or "") then
            refreshWindowState("emoteEntitlements")
        end
    elseif command == S2C.Message and args and args.key then
        local tradePage = YeseMarket.ActiveTradePage
        if tradePage and args.tradeRequestId then tradePage:onTradeResult(args) end
        local params = type(args.params) == "table" and args.params or {}
        params = localizedItemParams(params, itemParamMessageKeys[tostring(args.key or "")])
        -- 批量操作回执：经全局注册表转发给当前活跃的管理页（替代页面级 wrapper，杜绝链式失效）
        local batchObserver = YeseMarket.BatchResultObservers and YeseMarket.BatchResultObservers[tostring(args.key or "")]
        if batchObserver ~= nil then
            local obsOk, obsErr = pcall(batchObserver, args)
            if not obsOk then
                print("[YeseMarket] batch result observer failed: " .. tostring(obsErr))
            end
        end
        if args.key == "TraitShopAdded" then
            applyTraitShopMessageState(player, params)
            requestTraitWindowRefresh(8)
        elseif args.key == "TraitRestoreDone" then
            requestTraitWindowRefresh(8)
        elseif args.key == "TraitShopRemoved" then
            applyTraitShopMessageState(player, params)
            requestTraitWindowRefresh(8)
        elseif args.key == "ExtraLifeEmpty" and YeseMarket.NoteExtraLifeRejected then
            YeseMarket.NoteExtraLifeRejected()
        end
        if YeseMarket.NoteVehicleSkinResult then
            YeseMarket.NoteVehicleSkinResult(args.key)
        end
        if not silentMessageKeys[tostring(args.key or "")] then
            local text = YeseMarket.Text(args.key, unpackArgs(params))
            if args.say and player.Say then
                player:Say(text)
            else
                showNotice(player, text, args.color)
            end
        end
    elseif command == S2C.Notice and args and args.message then
        showNotice(player, args.message, args.color)
    elseif command == S2C.Notice and args and args.key then
        local params = localizedNoticeParams(args.key, type(args.params) == "table" and args.params or {})
        local ok, message = pcall(function()
            return YeseMarket.Text(args.key, unpackArgs(params))
        end)
        if ok and message and message ~= "" then
            showNotice(player, message, args.color)
        end
    end
end

local function onServerCommand(module, command, args)
    if module ~= (P.Module or "YeseMarket") then
        return
    end
    YeseMarket.HandleServerCommand(command, args)
end

Events.OnGameStart.Add(onStart)
Events.OnFillWorldObjectContextMenu.Add(addWorldContext)
Events.OnFillInventoryObjectContextMenu.Add(addInventoryContext)
if Events.OnTick then
    Events.OnTick.Add(onTick)
end
if Events.OnServerCommand then
    Events.OnServerCommand.Add(onServerCommand)
end
local function onSessionReset()
    if YeseMarket.ResetEmoteEntitlements then
        YeseMarket.ResetEmoteEntitlements()
    end
end
if Events.OnDisconnect then
    Events.OnDisconnect.Add(onSessionReset)
end
if Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(onSessionReset)
end
