require "MewrenTrading/server_runtime"
if YeseMarketServer.MarketRotationLoaded then return end
YeseMarketServer.MarketRotationLoaded = true

-- Stored with the owning catalogue, never on the player's client. Selection
-- survives saves/restarts; draws exhaust the unseen pool before a new circuit.
function YeseMarketServer.SelectDailyMarketRows(data, key, candidates, dailyCount, bucketKey)
    local eligible, ordered = {}, {}
    for _, value in ipairs(candidates or {}) do
        local id = tostring(value or "")
        if id ~= "" and not eligible[id] then eligible[id] = true; ordered[#ordered + 1] = id end
    end
    YeseMarketServer.SortRowsByTextKey(ordered, function(id) return id end)
    data.marketRotation = type(data.marketRotation) == "table" and data.marketRotation or {}
    local state = data.marketRotation[key]
    if type(state) ~= "table" then state = {}; data.marketRotation[key] = state end
    local before = tostring(state.day) .. ":" .. table.concat(type(state.today) == "table" and state.today or {}, "|")
    local seen = {}
    for id, value in pairs(type(state.seen) == "table" and state.seen or {}) do
        if value == true and eligible[id] then seen[id] = true end
    end
    local count = math.min(#ordered, math.max(1, math.min(10000, math.floor(tonumber(dailyCount) or 10))))
    local day = math.floor(YeseMarketServer.CurrentDay())
    local today, selected = {}, {}
    if tonumber(state.day) == day then
        for _, id in ipairs(type(state.today) == "table" and state.today or {}) do
            if eligible[id] and not selected[id] and #today < count then
                today[#today + 1] = id; selected[id] = true; seen[id] = true
            end
        end
    end
    local function draw()
        local pool = {}
        for _, id in ipairs(ordered) do
            if not selected[id] and not seen[id] then pool[#pool + 1] = id end
        end
        while #today < count and #pool > 0 do
            local index = ZombRand and (ZombRand(#pool) + 1) or 1
            local id = table.remove(pool, index)
            today[#today + 1] = id; selected[id] = true; seen[id] = true
        end
    end
    draw()
    if #today < count then
        seen = {}
        -- Selected end-of-circuit items count as seen in the new circuit too.
        for id in pairs(selected) do seen[id] = true end
        draw()
    end
    state.day, state.today, state.seen = day, today, seen
    local after = tostring(day) .. ":" .. table.concat(today, "|")
    if before ~= after then YeseMarketServer.Transmit(bucketKey) end
    return today, selected
end

function YeseMarketServer.DailyMarketRows(rows, data, key, count, bucketKey, idField)
    local candidates, byId = {}, {}
    for _, row in ipairs(rows or {}) do
        local id = tostring(row[idField or "id"] or "")
        if id ~= "" then candidates[#candidates + 1] = id; byId[id] = row end
    end
    local ids, selected = YeseMarketServer.SelectDailyMarketRows(data, key, candidates, count, bucketKey)
    local result = {}
    for _, id in ipairs(ids) do result[#result + 1] = byId[id] end
    return result, selected
end

function YeseMarketServer.VehicleMarketRows()
    return YeseMarketServer.DailyMarketRows(YeseMarketServer.GetVehiclePool(),
        YeseMarketServer.VehiclePoolData(), "vehicles", YeseMarketServer.Const.DAILY_VEHICLE_ITEM_COUNT,
        YeseMarketServer.Const.VEHICLE_POOL_KEY)
end

function YeseMarketServer.IsVehicleMarketActive(id)
    local _, selected = YeseMarketServer.VehicleMarketRows()
    return selected[tostring(id or "")] == true
end
