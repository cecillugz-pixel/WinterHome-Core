local modules = ROOT .. "/src/modules/"
local leaderboard = modules .. "leaderboard/"
local progression = modules .. "progression/server/"
local shared = dofile(leaderboard .. "shared/MewrenLeaderboard_Shared.lua")
local json = dofile(modules .. "activity/shared/MAC_JSON.lua")
local file = "Mewren_ServerLeaderboard/stats.txt"
local backup = "Mewren_ServerLeaderboard/stats.before-admin-delete.txt"
local target = "Alice|%CN"
local encoded = "Alice%7C%25CN"
local targetEntry = "P|" .. encoded .. "|0|30|0|0|30|0|0|0|0||40\n"
local bobEntry = "P|Alice2|1|9|0|0|9|0|0|0|0||20\n"
local disk = {
    [file] = "M|schema|3\n" .. targetEntry
        .. "K|" .. encoded .. "|30|30|1|1|1|0\n"
        .. "X|" .. encoded .. "|fishSpecies:Base.Trout|2500\n"
        .. "F|1|" .. encoded .. "|40\nF|2|Alice2|40\nH|40|2\n"
        .. bobEntry .. "X|Alice2|fishSpecies:Base.Trout|1200\n",
}
local now, snapshot, result, failNext = 7000000
local function copy(value)
    return type(value) == "table" and json.decode(json.encode(value)) or value
end
local function event()
    local e = {}
    e.Add = function(fn) e.fn = fn end
    return e
end
Events = setmetatable({}, { __index = function(t, k)
    local e = event()
    rawset(t, k, e)
    return e
end })
isClient = function() return false end
isServer = function() return true end
getTimestamp = function() return now end
getFileReader = function(path)
    if not disk[path] then return nil end
    local lines = disk[path]:gmatch("([^\n]+)")
    return { readLine = lines, close = function() end }
end
getFileWriter = function(path, _, append)
    disk[path] = append and (disk[path] or "") or ""
    return {
        write = function(_, data)
            if failNext == path then
                failNext = nil
                disk[path] = "incomplete write"
                error("simulated write error")
            end
            disk[path] = disk[path] .. data
        end,
        close = function() end,
    }
end
sendServerCommand = function(_, module, command, args)
    assert(module == shared.MODULE)
    if command == "snapshot" then snapshot = args
    elseif command == "deletePlayerRankingResult" then result = args.code
    else error(command) end
end
local config = {
    read = function(path) return disk[path] end,
    write = function(path, data) disk[path] = data end,
}
local store, weekly
local upstream = require
require = function(path)
    if path == "MewrenLeaderboard_Shared" or path == "MewrenLeaderboard_Guild" then return shared end
    if path == "MewrenLeaderboard_KillTracker" then return dofile(leaderboard .. "server/MewrenLeaderboard_KillTracker.lua") end
    if path == "WinterHome/WH_Store" then return store end
    if path == "WinterHome/WH_Progress" then return weekly end
    if path == "WinterHome/WH_Effects" then return {} end
    if path == "MewrenActivity/Tasks/MAT_Config" then return config end
    if path == "MewrenActivity/Tasks/MAT_JSON" then return json end
    if path == "MewrenActivity/Tasks/MAT_Core" then
        return { copy = copy, identity = function(p) return p:getUsername() end }
    end
    if path == "MewrenActivity/MAC_KillRouter" then return { subscribe = function() end } end
    return upstream(path)
end
shared.Guild = { BoardFor = function() return { rows = {} } end }
local function player(name, level)
    return { getUsername = function() return name end, getAccessLevel = function() return level or "user" end }
end
local moderator, admin = player("Moderator", "moderator"), player("Admin", "admin")
local function boot()
    store = dofile(progression .. "WH_Store.lua")
    weekly = dofile(progression .. "WH_Progress.lua")
    weekly.honor = function() return {} end
    dofile(leaderboard .. "server/MewrenLeaderboard_Server.lua")
end
local function command(player, command, args)
    Events.OnClientCommand.fn(shared.MODULE, command, player, args or {})
end
local function remove(player, username)
    result = nil
    command(player, "deletePlayerRanking", { username = username })
    return result
end
boot()
local week = weekly.week()
local targetId = "role_" .. store.characterKey(target)
local otherId = "role_" .. store.characterKey("Alice2")
local weeks = store.load("weeks", {
    week = week, playerSchema = 2,
    players = {
        [targetId] = { username = target, kills = 50, seconds = 10000, accountId = "target" },
        [otherId] = { username = "Alice2", kills = 10, seconds = 4000, accountId = "other" },
    },
    guilds = {},
})
store.save("weeks", weeks)
assert(shared.Server.GetFishSpeciesRecord("Base.Trout").username == target)
command(moderator, "requestSnapshot")
assert(not snapshot.canDeletePlayerRanking)
local original = disk[file]
assert(remove(moderator, target) == nil and disk[file] == original and weeks.players[targetId])
assert(remove(admin, "Nobody") == "missing" and disk[file] == original)
weeks.frozen = { week = week }
assert(remove(admin, target) == "settling" and disk[file] == original and weeks.players[targetId])
weeks.frozen = nil

failNext = file
assert(remove(admin, target) == "partial")
assert(not weeks.players[targetId] and disk[file] == original and disk[backup] == original)
assert(remove(admin, target) == "removed")
assert(snapshot.canDeletePlayerRanking)
assert(snapshot.boards.totalKills.rows[1].username == "Alice2")
assert(snapshot.weeklyBoards.weeklyKills.rows[1].username == "Alice2")
assert(snapshot.weeklyBoards.weeklyKills.rows[1].rank == 1)
assert(shared.Server.GetFishSpeciesRecord("Base.Trout").username == "Alice2")
assert(not disk[file]:find(encoded, 1, true))
assert(disk[file]:find(bobEntry, 1, true) and disk[file]:find("H|40|1", 1, true))
assert(remove(admin, target) == "missing")

boot()
command(admin, "requestSnapshot")
assert(snapshot.boards.totalKills.rows[1].username == "Alice2")
assert(#snapshot.weeklyBoards.weeklyKills.rows == 1)
now = weekly.ends(week) + 1
weekly.rotate()
assert(store.load("honor_other", {}).titles[tostring(week) .. ":kills"].rank == 1)
assert(store.load("honor_target", {}).titles == nil)
-- A fresh record can be created by normal gameplay. Deletion is not a ban.
weekly.kill(player(target))
assert(weekly.snapshot(admin).weeklyKills.rows[1].username == target)
print("Leaderboard deletion: admin-only, verified rollback and retry, restart, and weekly reward settlement passed")
