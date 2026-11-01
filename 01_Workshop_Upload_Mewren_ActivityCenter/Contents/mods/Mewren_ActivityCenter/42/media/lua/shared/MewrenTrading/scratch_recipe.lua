require "MewrenTrading/settings"
require "MewrenTrading/protocol"

YeseMarket = YeseMarket or {}
if YeseMarket.ScratchRecipeLoaded then
    return
end
YeseMarket.ScratchRecipeLoaded = true

local C = YeseMarket.Const or {}
local P = YeseMarket.Protocol or { Module = "YeseMarket", C2S = {} }
local C2S = P.C2S or {}

local function firstCreatedItem(data)
    if not data or not data.getAllCreatedItems then
        return nil
    end

    local ok, items = pcall(function()
        return data:getAllCreatedItems()
    end)
    if not ok or not items then
        return nil
    end

    if items.getFirst then
        local gotFirst, item = pcall(function()
            return items:getFirst()
        end)
        if gotFirst and item then
            return item
        end
    end

    if items.get then
        local gotIndexed, item = pcall(function()
            return items:get(0)
        end)
        if gotIndexed and item then
            return item
        end
    end

    return nil
end

-- 原版刮票配方的产出仍是普通票（Base.ScratchTicket）时，视为"未中奖"，
-- 交给服务端结算：服务端删除主背包中一张真实存在的未刮票并自行开奖。
-- 不再在物品上写 modData 标记——MP 下物品 modData 由客户端权威同步，
-- 服务端读取客户端写入的标记等于把发奖资格交给客户端。
local function createdPlainScratchTicket(data)
    local item = firstCreatedItem(data)
    if not item or not item.getFullType or item:getFullType() ~= C.SCRATCH_TICKET_TYPE then
        return false
    end
    return true
end

local function settleScratchTicket(character)
    local command = C2S.SettleScratchTicket or "SettleScratchTicket"
    local args = { auto = true }

    if isClient and isClient() then
        if YeseMarket.SendMarketCommand then
            YeseMarket.SendMarketCommand(command, args)
        elseif sendClientCommand then
            sendClientCommand(P.Module or "YeseMarket", command, args)
        end
        return
    end

    if YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() and YeseMarket.SendMarketCommand then
        YeseMarket.SendMarketCommand(command, args)
        return
    end

    if YeseMarketServer and YeseMarketServer.SettleScratchTicket then
        YeseMarketServer.SettleScratchTicket(character, args)
    end
end

local function installScratchRecipeHook()
    if YeseMarket.ScratchRecipeHookInstalled then
        return true
    end
    if not RecipeCodeOnCreate or not RecipeCodeOnCreate.scratchTicket then
        return false
    end

    local originalScratchTicket = RecipeCodeOnCreate.scratchTicket
    local ok, err = pcall(function()
        RecipeCodeOnCreate.scratchTicket = function(data, character)
            originalScratchTicket(data, character)
            if createdPlainScratchTicket(data) then
                settleScratchTicket(character)
            end
        end
    end)

    if not ok then
        print("[YeseMarket] failed to hook vanilla scratch ticket recipe: " .. tostring(err))
        return false
    end

    YeseMarket.OriginalScratchTicketRecipe = originalScratchTicket
    YeseMarket.ScratchRecipeHookInstalled = true
    return true
end

installScratchRecipeHook()
if Events and Events.OnGameStart then
    Events.OnGameStart.Add(installScratchRecipeHook)
end
