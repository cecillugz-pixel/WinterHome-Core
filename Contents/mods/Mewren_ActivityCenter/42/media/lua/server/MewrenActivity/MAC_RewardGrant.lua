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
            return math.floor(tonumber(market.PlayerData(player).coins) or 0),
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
                return market.PlayerData(player).coins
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
            if not market or not market.GetVehicleScript or not market.RememberVehicleTicket
                or not market.PlayerData or not market.PlayerKey or not market.Transmit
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
    local ticketLedgers = {}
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
                    if event.grantKey then md.MewrenMainlineGrantKey=event.grantKey end
                    md.vehicleId = r.vehicleScript
                    md.vehicleScript = r.vehicleScript
                    md.vehicleNameKey = name
                    md.marketDay = market.CurrentDay and math.floor(market.CurrentDay()) or 0
                    md.YeseMarketIssuedTicket = true
                    local ledgerId = market.RememberVehicleTicket(player, item,
                        { id = r.vehicleScript, script = r.vehicleScript, name = name }, 0)
                    if not ledgerId then error("vehicle ticket registration failed") end
                    ticketLedgers[#ticketLedgers + 1] = ledgerId
                    -- A custom name is permanent per item and cannot follow each
                    -- viewer's board language. Without one, keep the item type's
                    -- localized display name; the YeseMarket ledger still has name.
                    if r.ticketName and item.setName then item:setName(r.ticketName) end
                    if item.transmitModData then item:transmitModData() end
                end
            end
        end
        for i = 1, #added do
            sendAddItemToContainer(inventory, added[i])
            syncedCount = i
        end
    end)
    if not ok then
        if #ticketLedgers > 0 then
            pcall(function()
                local market = YeseMarketServer
                local accountData = market.PlayerData(player)
                for i = 1, #ticketLedgers do
                    if accountData.vehicleTickets then
                        accountData.vehicleTickets[ticketLedgers[i]] = nil
                    end
                end
                market.Transmit(market.PlayerKey(player))
            end)
        end
        for i = 1, syncedCount do
            pcall(function() sendRemoveItemFromContainer(inventory, added[i]) end)
        end
        for i = 1, #added do pcall(function() inventory:Remove(added[i]) end) end
        log("Reward error " .. event.id .. ": " .. tostring(err))
        return false, "inventory_error"
    end
    return true
end
return G
