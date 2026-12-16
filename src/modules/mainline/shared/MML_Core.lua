-- WinterHome Survivor Handbook V3.2 (MewrenMainline) shared core definitions.
MML_Core = MML_Core or {}
local C = MML_Core

C.MODULE = "MewrenMainline"
C.SCHEMA_VERSION = 2
C.RELEASE_ID = "winterhome_handbook_v3_2"
C.MAX_RECEIPTS = 32

C.EVENTS = {
    -- Ch 2: Market
    MARKET_PURCHASE_SETTLED = true,
    PLAYER_LISTING_PURCHASE_SETTLED = true,
    BUY_ORDER_FILLED = true,
    MARKET_SELL_ORDER_PUBLISHED = true,
    MARKET_BUY_ORDER_PUBLISHED = true,
    MARKET_SELL_SETTLED = true,
    -- Ch 3: Safehouse & Vehicles
    SAFEHOUSE_PURCHASE_CONFIRMED = true,
    VEHICLE_VOUCHER_REDEEMED = true,
    VEHICLE_CLAIM_CONFIRMED = true,
    VEHICLE_REFUELED = true,
    VEHICLE_STORAGE_CONFIRMED = true,
    VEHICLE_SUMMON_CONFIRMED = true,
    -- Ch 4: Outpost & Appearance
    APPEARANCE_CHANGED = true,
    -- Ch 5: Casino
    CASINO_EXCHANGE_SETTLED = true,
    CASINO_ROUND_SETTLED = true,
    CASINO_TICKET_SCRATCHED = true,
    -- Ch 6: Guild
    GUILD_DONATED = true,
    GUILD_SHOP_PURCHASED = true,
    -- Ch 7: Building & AutoGate
    BUILD_ENTITY = true,
    CRAFT_RECIPE = true,
    AUTOGATE_INSTALLED = true,
    AUTOGATE_REMOTE_OPENED = true,
    -- Ch 8: Farming, Animal Husbandry, Fishing
    CROP_PLANTED = true,
    ANIMAL_CLAIMED = true,
    ANIMAL_STOWED = true,
    ANIMAL_SUMMONED = true,
    FISH_CAUGHT = true,
    CROP_HARVESTED = true,
    ANIMAL_PRODUCE_COLLECTED = true,
    ANIMAL_BUTCHERED = true,
    -- Ch 9: Firearms
    FIREARM_EQUIPPED = true,
    FIREARM_RELOADED = true,
    FIREARM_ATTACHMENT_INSTALLED = true,
    -- Ch 10: Weapons Growth
    GUNSMITH_OPERATION = true,
    -- Ch 11-15: V6.1 Dungeon & SurvivorPDA contracts (unopened until external modules arrive)
    DUNGEON_ENTERED = true,
    DUNGEON_CLEARED = true,
    DUNGEON_CRATE_CLAIMED = true,
    TECH_RECIPE_UNLOCKED = true,
    TECH_ITEM_CRAFTED = true,
    RADIO_COMM_RECEIVED = true,
    PDA_EVENT_COMPLETED = true,
    DRONE_RECON_USED = true,
}

C.CONDITIONS = {
    SAFEHOUSE_MEMBER = true,
    FACTION_MEMBER = true,
    CASINO_MEMBER_CARD = true,
    IN_AREA = true,
    EQUIPPED_FIREARM = true,
}

function C.copy(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local out = {}
    seen[v] = out
    for k, val in pairs(v) do
        out[C.copy(k, seen)] = C.copy(val, seen)
    end
    return out
end

function C.trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function C.hasText(s, maxLen)
    if type(s) ~= "string" then return false end
    local t = C.trim(s)
    if #t == 0 then return false end
    if maxLen and #t > maxLen then return false end
    return true
end

function C.isInt(n, lo, hi)
    if type(n) ~= "number" or n ~= math.floor(n) then return false end
    if lo and n < lo then return false end
    if hi and n > hi then return false end
    return true
end

function C.inList(list, value)
    if type(list) ~= "table" or value == nil then return false end
    for i = 1, #list do
        if list[i] == value then return true end
    end
    return false
end

function C.matchFilter(filter, data)
    if type(filter) ~= "table" then return true end
    if type(data) ~= "table" then return false end
    for k, expected in pairs(filter) do
        if k == "entityIn" then
            if not C.inList(expected, data.entity) then return false end
        elseif k == "recipeIn" then
            if not C.inList(expected, data.recipe) then return false end
        else
            if data[k] ~= expected then return false end
        end
    end
    return true
end

return C
