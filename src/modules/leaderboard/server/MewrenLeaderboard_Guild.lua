if isClient and isClient() then return end
require "MewrenLeaderboard_Shared"

local Store=require 'WinterHome/WH_Store'
local LB = MewrenLeaderboard
LB.Guild = LB.Guild or {}
local Guild = LB.Guild
local ranked = {}
local state = "pending"

local function api()
    local g = MewrenGuild
    if type(g) ~= "table" or type(g.DATA_KEY) ~= "string"
            or type(g.level) ~= "function" or type(g.factionName) ~= "function"
            or type(g.owner) ~= "function" then return nil end
    return g
end

local function registry(g)
    if type(g.getRegistry) == "function" then
        local okR, data = pcall(g.getRegistry)
        if okR and type(data) == "table" then return data end
    end
    local okS, WH_Storage = pcall(require, "Core/WH_Storage")
    if okS and type(WH_Storage) == "table" and type(WH_Storage.loadDomainTable) == "function" then
        local data = WH_Storage.loadDomainTable("guild", "registry", g.DATA_KEY, nil)
        if type(data) == "table" then return data end
    end
    return {}
end

local function reputationOf(data, name, owner)
    local records = type(data.guilds) == "table" and data.guilds or {}
    local m = records[name]
    -- Mirror the guild backend's owner-based rename recovery without writing
    -- to its registry or initializing any private account/permission records.
    if type(m) ~= "table" and owner ~= "" then
        for _, candidate in pairs(records) do
            if type(candidate) == "table" and candidate.owner == owner then
                m = candidate
                break
            end
        end
    end
    local record=type(m)=='table' and m.progressId and Store.load(m.progressId,{reputation=m.reputation or 0})
    local n=tonumber(record and record.reputation or type(m)=='table' and m.reputation) or 0
    if n ~= n or n == math.huge or n == -math.huge then n = 0 end
    return math.floor(math.max(0, n))
end

function Guild.Sample(enabled)
    if not enabled then
        ranked = {}
        state = "disabled"
        return
    end
    local g = api()
    if not g then
        ranked = {}
        state = "unavailable"
        return
    end
    local ok, result = pcall(function()
        local data = registry(g)
        local rows, seen = {}, {}
        local function memberCount(owner, members)
            local seen={};owner=tostring(owner or "")
            if owner~="" then seen[owner]=true end
            if members and members.size and members.get then
                for i=0,members:size()-1 do seen[tostring(members:get(i))]=true end
            elseif type(members)=="table" then
                for key,value in pairs(members) do
                    local name=type(key)=="number" and value or (value==true and key or nil)
                    if type(name)=="string" and name~="" then seen[name]=true end
                end
            end
            local n=0;for name in pairs(seen) do if name~="" then n=n+1 end end
            return n
        end
        local function add(name, owner, members)
            if type(name) ~= "string" or name == "" or seen[name] then return end
            seen[name] = true
            local rep = reputationOf(data, name, tostring(owner or ""))
            rows[#rows + 1] = { guildName = name, owner=tostring(owner or ""), memberCount=memberCount(owner,members), reputation = rep, level = g.level(rep) }
        end
        -- Native Faction is the authoritative multiplayer guild identity.
        -- Metadata alone is never ranked: removed guilds must disappear.
        if Faction and Faction.getFactions then
            local factions = Faction.getFactions()
            if factions then
                for i = 0, factions:size() - 1 do
                    local f = factions:get(i)
                    if f then add(g.factionName(f), g.owner(f), f:getPlayers()) end
                end
            end
        end
        -- Guild v0.3.9 also supports persisted single-player guild identities.
        for name, record in pairs(type(data.offlineGuilds) == "table" and data.offlineGuilds or {}) do
            if type(record) == "table" then add(record.name or name, record.owner, record.members) end
        end
        table.sort(rows, function(a, b)
            if a.reputation ~= b.reputation then return a.reputation > b.reputation end
            if a.level ~= b.level then return a.level > b.level end
            return a.guildName < b.guildName
        end)
        for i,row in ipairs(rows) do row.rank=(i>1 and row.reputation==rows[i-1].reputation) and rows[i-1].rank or i end
        return rows
    end)
    if ok then
        ranked = result
        state = "ready"
    else
        ranked = {}
        state = "unavailable"
        print("[MewrenLeaderboard] guild snapshot unavailable: " .. tostring(result))
    end
end

local function viewerGuildName(player)
    local g = api()
    if not g or not player then return nil end
    if Faction and Faction.getPlayerFaction then
        local ok, faction = pcall(Faction.getPlayerFaction, player)
        if ok and faction then return g.factionName(faction) end
    end
    local ok, username = pcall(function() return player:getUsername() end)
    if not ok or not username then return nil end
    local data = registry(g)
    for name, record in pairs(type(data.offlineGuilds) == "table" and data.offlineGuilds or {}) do
        if type(record) == "table" and (record.owner == username
                or (type(record.members) == "table" and record.members[username] == true)) then
            return record.name or name
        end
    end
    return nil
end

function Guild.BoardFor(player)
    local rows, selfRow = {}, nil
    local ok, name = pcall(viewerGuildName, player)
    if not ok then name = nil end
    for i, row in ipairs(ranked) do
        -- Reputation remains server-side: only the rank and requested columns travel.
        local visible={rank=row.rank,guildName=row.guildName,owner=row.owner,
            memberCount=row.memberCount,level=row.level,reputation=row.reputation,value=row.reputation}
        if i <= LB.TOP_LIMIT then rows[#rows + 1] = visible end
        if row.guildName == name then selfRow = visible end
    end
    return { rows = rows, selfRow = selfRow, totalGuilds = #ranked,
        status = state, viewerHasGuild = name ~= nil and name ~= "" }
end

return Guild
