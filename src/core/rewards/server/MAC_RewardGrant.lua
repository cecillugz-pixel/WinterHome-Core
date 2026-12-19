-- Existing activity reward executor, shared without copying its transaction rules.
if isClient and isClient() then return end
local G={}
local function log(message) print("[MewrenActivity/Rewards] "..tostring(message)) end
function G.grant(player, event, rewards, dryRun)
    local currencyReward = rewards[1]
    if currencyReward.currency == "YeseMarket" then
        local market = YeseMarketServer
        if not market or type(market.AddCoins) ~= "function"
            or type(market.CoinRoom) ~= "function"
            or type(market.PlayerData) ~= "function" then
            return false, "bank_unavailable"
        end
        local ok, before, room = pcall(function()
            local bal = type(market.GetCoins) == "function" and market.GetCoins(player) or tonumber(market.PlayerData(player).coins)
            return math.floor(tonumber(bal) or 0),
                market.CoinRoom(player)
        end)
        if not ok or type(room) ~= "number" then return false, "bank_unavailable" end
        if room < currencyReward.amount then return false, "balance_full" end
        if dryRun then return true end
        local paid, newBalance = pcall(market.AddCoins, player, currencyReward.amount)
        if not paid then
            -- AddCoins may throw during transmission after updating the account.
            -- Treat an already credited balance as paid, so retry cannot pay twice.
            local readOk, current = pcall(function()
                return type(market.GetCoins) == "function" and market.GetCoins(player) or market.PlayerData(player).coins
            end)
            if readOk and current == before + currencyReward.amount then
                paid, newBalance = true, current
                if type(market.Transmit) == "function"
                    and type(market.PlayerKey) == "function" then
                    pcall(function() market.Transmit(market.PlayerKey(player)) end)
                end
            end
        end
        if not paid or newBalance ~= before + currencyReward.amount then
            log("Balance reward failed for " .. event.id .. ": " .. tostring(newBalance))
            return false, "bank_unavailable", true
        end
        if type(market.RecordPlayerFlow) == "function" then
            local flowOk, flowErr = pcall(market.RecordPlayerFlow, player,
                "in", "activity_reward", event.id, 1, currencyReward.amount,
                { label = "Notice Board activity: " .. event.id })
            if not flowOk then log("Balance ledger error: " .. tostring(flowErr)) end
        end
        if type(market.SendPlayerState) == "function" then
            local syncOk, syncErr = pcall(market.SendPlayerState, player)
            if not syncOk then log("Balance state sync error: " .. tostring(syncErr)) end
        end
        return true
    end
    local inventory = player:getInventory()
    if not inventory then return false, "inventory_error" end
    -- Preflight every item before adding the first one.
    for i = 1, #rewards do
        local r = rewards[i]
        local manager = ScriptManager and ScriptManager.instance
        local scriptOk, scriptItem = pcall(function()
            return manager and (manager:getItem(r.item) or manager:getSpecificItem(r.item))
        end)
        if not scriptOk or not scriptItem then
            log("Unknown item " .. r.item .. " for " .. event.id)
            return false, "item_error"
        end
        if r.item == "YeseMarket.VehicleTicket" then
            local market = YeseMarketServer
            if not market or not market.GetVehicleScript
                or not market.GetVehicleScript(r.vehicleScript) then
                log("Vehicle ticket integration unavailable for " .. event.id
                    .. " script=" .. r.vehicleScript)
                return false, "item_error"
            end
        end
    end
    if dryRun then return true end
    local added = {}
    local syncedCount = 0
    local ok, err = pcall(function()
        for i = 1, #rewards do
            local r = rewards[i]
            for n = 1, r.amount do
                local item = inventory:AddItem(r.item)
                if not item then error("AddItem returned nil: " .. r.item) end
                added[#added + 1] = item
                if r.item == "YeseMarket.VehicleTicket" then
                    local market = YeseMarketServer
                    local name = market.VehicleDisplayName and market.VehicleDisplayName(r.vehicleScript)
                        or r.vehicleScript
                    local md = item:getModData()
                    md.vehicleScript = r.vehicleScript
                    md.vehicleNameKey = name
                    -- A custom name is permanent per item and cannot follow each
                    -- viewer's board language. Without one, keep the item type's
                    -- localized display name; the YeseMarket ledger still has name.
                    if r.ticketName and item.setName then item:setName(r.ticketName) end
                end
            end
        end
        if isServer and isServer() then
            for i = 1, #added do
                local obj = added[i]
                if YeseMarketServer and type(YeseMarketServer.SyncInventoryAdd) == "function" then
                    YeseMarketServer.SyncInventoryAdd(player, obj)
                elseif type(sendAddItemToContainer) == "function" then
                    sendAddItemToContainer(inventory, obj)
                end
                syncedCount = i
                if obj.transmitModData then pcall(function() obj:transmitModData() end) end
            end
        end
    end)
    if not ok then
        for i = 1, syncedCount do
            pcall(function() sendRemoveItemFromContainer(inventory, added[i]) end)
        end
        for i = 1, #added do pcall(function() inventory:Remove(added[i]) end) end
        log("Reward error " .. event.id .. ": " .. tostring(err))
        return false, "inventory_error"
    end
    return true
end
-- V3.2 Survivor Handbook helpers: verified fullFluid support (e.g. full Base.PetrolCan) & clean entry wrappers.
local function matchesFluidType(fc, wantedName)
    if not fc then return false end
    local wantedLower = string.lower(tostring(wantedName or ""))
    if fc.getPrimaryFluid then
        local okF, primary = pcall(function() return fc:getPrimaryFluid() end)
        if okF and primary then
            local okN, fname = pcall(function()
                if type(primary) == "string" then return primary end
                if primary.getFluidTypeString then return primary:getFluidTypeString() end
                if primary.getTranslatedName then return primary:getTranslatedName() end
                return tostring(primary)
            end)
            if okN and type(fname) == "string" and string.lower(fname):find(wantedLower, 1, true) then
                return true
            end
        end
    end
    if fc.contains and Fluid and Fluid[wantedName] then
        local okC, has = pcall(function() return fc:contains(Fluid[wantedName]) end)
        if okC and has then return true end
    end
    return false
end

local function fillFluidIfRequested(item, entry)
    if not item or type(entry) ~= "table" or not entry.fullFluid then return true end
    local wanted = tostring(entry.fullFluid)
    local filled = false
    pcall(function()
        if item.getFluidContainer then
            local fc = item:getFluidContainer()
            if fc and fc.getCapacity and fc.addFluid then
                local cap = tonumber(fc:getCapacity()) or 0
                if cap > 0 then
                    if fc.Empty then fc:Empty() end
                    local fluidObj = (Fluid and Fluid[wanted]) or wanted
                    fc:addFluid(fluidObj, cap)
                    local amt = fc.getAmount and (tonumber(fc:getAmount()) or 0) or 0
                    if amt >= cap * 0.99 and matchesFluidType(fc, wanted) then
                        filled = true
                        return
                    end
                end
            end
        end
        if not filled and item.setUsedDelta and item.getUsedDelta then
            item:setUsedDelta(1.0)
            local delta = tonumber(item:getUsedDelta()) or 0
            if delta >= 0.99 then
                filled = true
            end
        end
    end)
    if not filled then
        return false, "fluid_fill_failed"
    end
    return true
end

function G.grantCurrency(player, currency, amount, receiptId)
    return G.grant(player, { id = tostring(receiptId or "handbook") }, { { currency = currency, amount = amount } }, false)
end

function G.grantItem(player, entry)
    if type(entry) ~= "table" or type(entry.item) ~= "string" then return false, "item_error" end
    if not entry.fullFluid then
        return G.grant(player, { id = tostring(entry.key or "handbook") }, { entry }, false)
    end
    local inv = player and player.getInventory and player:getInventory() or nil
    if not inv then return false, "inventory_error" end
    local manager = ScriptManager and ScriptManager.instance
    local okS, scriptItem = pcall(function()
        return manager and (manager:getItem(entry.item) or manager:getSpecificItem(entry.item))
    end)
    if not okS or not scriptItem then return false, "item_unavailable" end
    local count = math.max(1, math.floor(tonumber(entry.amount) or 1))
    local added = {}
    local okAdd, errAdd = pcall(function()
        for _ = 1, count do
            local obj = inv:AddItem(entry.item)
            if not obj then error("add_failed") end
            added[#added + 1] = obj
            local okF, errF = fillFluidIfRequested(obj, entry)
            if not okF then error(errF or "fluid_fill_failed") end
        end
    end)
    if not okAdd then
        for _, obj in ipairs(added) do pcall(function() inv:Remove(obj) end) end
        local code = tostring(errAdd or "item_error")
        if code:find("fluid_fill_failed", 1, true) then code = "fluid_fill_failed" end
        return false, code
    end
    if isServer and isServer() then
        for _, obj in ipairs(added) do
            if YeseMarketServer and type(YeseMarketServer.SyncInventoryAdd) == "function" then
                pcall(YeseMarketServer.SyncInventoryAdd, player, obj)
            elseif type(sendAddItemToContainer) == "function" then
                pcall(sendAddItemToContainer, inv, obj)
            end
        end
    end
    return true
end
return G

