-- bus_stop_bridge.lua
-- Bank API bridge for Bus Stop Fast Travel (Workshop 3711522956).
--
-- The bus mod resolves _G[SandboxVars.BusStop.BankModGlobal].API at call time
-- and expects three functions (see its shared/BusStopEconomy.lua):
--   canAfford(player, amount) -> bool, errKey, errArgs
--   deduct(player, amount)
--   formatLabel(amount) -> string
-- Server owners enable this bridge with sandbox options:
--   BusStop.UseBankPayment = true
--   BusStop.BankModGlobal  = YeseMarketBank
-- (BusStop.UseItemPayment = false makes fares balance-only.)
--
-- canAfford/deduct are only ever called by the bus mod's server-side handler
-- (BusStopServer.lua), so they run where YeseMarketServer exists — dedicated
-- server or single player. formatLabel may run on any context.
--
-- The bridge deliberately lives on its own dedicated global (YeseMarketBank),
-- NOT on the main YeseMarket namespace: the bus mod (and any other third-party
-- mod reading the configured global) only ever sees these three functions,
-- never our internal state or helpers.

YeseMarketBank = YeseMarketBank or {}

local function normalizeAmount(amount)
    return math.max(0, math.floor(tonumber(amount) or 0))
end

local function hasServerEconomy()
    return YeseMarketServer ~= nil
        and type(YeseMarketServer.GetCoins) == "function"
        and type(YeseMarketServer.Pay) == "function"
end

local function canAfford(player, amount)
    amount = normalizeAmount(amount)
    if amount <= 0 then
        return true
    end
    if not hasServerEconomy() then
        -- Should never happen (the bus mod only calls this server-side),
        -- but never trust that assumption: refuse when we cannot verify.
        print("[YeseMarket] WARNING BusAPI.canAfford called without server economy context")
        return false, "err_no_currency", { "YeseMarket", tostring(amount), "0" }
    end
    local ok, coins = pcall(function()
        return math.max(0, math.floor(tonumber(YeseMarketServer.GetCoins(player)) or 0))
    end)
    if not ok then
        print("[YeseMarket] WARNING BusAPI.canAfford failed: " .. tostring(coins))
        return false, "err_no_currency", { "YeseMarket", tostring(amount), "0" }
    end
    if coins >= amount then
        return true
    end
    -- err_no_currency is the bus mod's own translation key:
    -- "Not enough %1. Need %2, have %3." (%1 is a plain-text currency name).
    return false, "err_no_currency", {
        getText("IGUI_YeseMarket_BusFareCurrency"),
        tostring(amount),
        tostring(coins),
    }
end

local function deduct(player, amount)
    amount = normalizeAmount(amount)
    if amount <= 0 then
        return true
    end
    if not hasServerEconomy() then
        print("[YeseMarket] ERROR BusAPI.deduct called without server economy context, amount=" .. tostring(amount))
        return false
    end
    local ok, paid, err, status = pcall(YeseMarketServer.Pay, player, amount)
    if not ok or paid ~= true or status ~= "ok" then
        print("[YeseMarket] WARNING BusAPI.deduct: Pay failed for amount=" .. tostring(amount))
        return false
    end
    if type(YeseMarketServer.RecordPlayerFlow) == "function" then
        pcall(YeseMarketServer.RecordPlayerFlow, player, "out", "busFare", "", 1, amount)
    end
    return true
end

local function formatLabel(amount)
    amount = normalizeAmount(amount)
    return getText("IGUI_YeseMarket_BusFarePriceLabel", tostring(amount))
end

YeseMarketBank.API = YeseMarketBank.API or {}
YeseMarketBank.API.canAfford = canAfford
YeseMarketBank.API.deduct = deduct
YeseMarketBank.API.formatLabel = formatLabel
