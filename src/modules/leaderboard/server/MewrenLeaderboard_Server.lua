if isClient and isClient() then return end
require "MewrenLeaderboard_Shared"
require "MewrenLeaderboard_Guild"
local KillTracker = require "MewrenLeaderboard_KillTracker"

local W=require 'WinterHome/WH_Progress'
local Effects=require 'WinterHome/WH_Effects'
local LB = MewrenLeaderboard
LB.Server = LB.Server or {}
local Server = LB.Server

local FILE_DIR = "leaderboard"
local FILE_NAME = "stats.txt"
local FILE = FILE_DIR .. "/" .. FILE_NAME
local LEGACY_FILE_DIR = "Mewren_ServerLeaderboard"
local LEGACY_FILE = LEGACY_FILE_DIR .. "/stats.txt"
local DELETE_BACKUP_FILE = FILE_DIR .. "/stats.before-admin-delete.txt"
local MAX_LINES = 50000
local REQUEST_INTERVAL = 2
local KILL_SAMPLE_SECONDS = 2
local SAVE_INTERVAL_SECONDS = 60

local players = {}
local loaded = false
local incomplete = false
local dirty = false
local lastSaveAt = 0
local killsTracker = nil
local lastKillSampleAt = 0
local sampledWeek=W.week()
local deadPlayers = setmetatable({}, { __mode = "k" })
local requestAt = {}
local lastSampleAt = 0
local ledgerSchema = 1

-- Fish records are event based: all-time length histogram + only the largest
-- 50 individual catches are retained. Per-account personal bests are separate.
local fishTop = {}
local fishCounts = {}
local fishSequence = 0
local fishHookInstalled = false
local fishSourceId, fishSourceRecord
local recordedFish = setmetatable({}, {__mode = "k"})
local SPECIES_PREFIX = "fishSpecies:"
local MAX_SPECIES = 128
local speciesWinnersCache = nil
local speciesRowsCache = nil
local speciesCacheExcludeAdmins = nil
local boardCache = nil
local boardCacheExcludeAdmins = nil

local function invalidateBoardCache()
    boardCache = nil
    boardCacheExcludeAdmins = nil
end

local function invalidateSpeciesCache()
    speciesWinnersCache = nil
    speciesRowsCache = nil
    invalidateBoardCache()
end

local function nowSeconds()
    if getTimestampMs then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) / 1000 end
    end
    if getTimestamp then
        local ok, value = pcall(getTimestamp)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return 0
end

-- The server formats scheduled times in its JVM default time zone.
-- PZCalendar wraps java.util.Calendar, so no UTC+8 offset is hardcoded.
-- Calendar field constants: HOUR_OF_DAY=11, MINUTE=12,
-- ZONE_OFFSET=15 and DST_OFFSET=16 (both offsets in milliseconds).
local function serverLocalClock(epochSeconds)
    if not epochSeconds or epochSeconds <= 0 then return nil, nil end
    local ok, result, offset = pcall(function()
        local calendar = PZCalendar.getInstance()
        if not calendar then error("PZCalendar.getInstance returned nil") end
        calendar:setTimeInMillis(math.floor(epochSeconds * 1000))
        local hour = tonumber(calendar:get(11))
        local minute = tonumber(calendar:get(12))
        if not hour or not minute or hour < 0 or hour > 23 or minute < 0 or minute > 59 then
            error("invalid local clock fields")
        end
        -- Offset for the specific instant, including any daylight saving time.
        local totalOffset = (tonumber(calendar:get(15)) or 0)
            + (tonumber(calendar:get(16)) or 0)
        return string.format("%02d:%02d", hour, minute), math.floor(totalOffset / 60000)
    end)
    if ok then return result, offset end
    return nil, nil
end

local function offsetLabel(minutes)
    if minutes == nil then return "unknown" end
    local sign = minutes >= 0 and "+" or "-"
    local absolute = math.abs(minutes)
    return string.format("UTC%s%02d:%02d", sign, math.floor(absolute / 60), absolute % 60)
end

local function cleanNumber(v)
    local n = tonumber(v) or 0
    if n ~= n or n == math.huge or n == -math.huge then return 0 end
    return math.max(0, n)
end

local LB_ENCODE_MAP = {
    ["%"] = "%25",
    ["|"] = "%7C",
    ["\r"] = "%0D",
    ["\n"] = "%0A",
}
local function encode(s)
    return (string.gsub(tostring(s or ""), "[%%|\r\n]", LB_ENCODE_MAP))
end

local function decode(s)
    s = tostring(s or "")
    s = s:gsub("%%0A", "\n")
    s = s:gsub("%%0D", "\r")
    s = s:gsub("%%7C", "|")
    s = s:gsub("%%25", "%%")
    return s
end

local function nameOk(name)
    return type(name) == "string" and name ~= "" and #name <= 64 and not name:find("[%c]")
end

local function openStorage()
    if not getModStorage then error("getModStorage unavailable") end
    local storage = getModStorage()
    if not storage then error("mod storage unavailable") end
    return storage
end

local function storageHasFile(storage, dir, targetName)
    if not (storage and storage.list) then error("storage:list unavailable") end
    local entries = storage:list(dir)
    if not entries then error("storage:list returned nil for " .. dir) end
    if entries.size and entries.get then
        for i = 0, entries:size() - 1 do
            local entryName = tostring(entries:get(i) or ""):gsub("\\", "/"):match("([^/]+)$")
            if entryName == targetName then return true end
        end
        return false
    elseif type(entries) == "table" then
        for _, item in pairs(entries) do
            local entryName = tostring(item or ""):gsub("\\", "/"):match("([^/]+)$")
            if entryName == targetName then return true end
        end
        return false
    end
    error("storage:list returned unsupported type for " .. dir)
end

local function defaultEntry()
    return {
        deaths = 0,
        totalKills = 0,
        distanceM = 0,
        bestHours = 0,
        currentKills = 0,
        currentHours = 0,
        playMinutes = 0,
        isStaff = 0,
        playerLevel = 0,
        balance = 0,
        hasBalance = false,
        bestFishCm = 0,
        extra = {},
    }
end

-- Sandbox controls are authoritative on the server. Disabled boards are not
-- sorted or sent to clients; their saved historical values are kept intact.
local function metricEnabled(def)
    if not def then return false end
    local vars = SandboxVars and SandboxVars.MewrenServerLeaderboard
    local key = def.sandboxOption
    local value = vars and key and vars[key]
    if value == nil then return true end
    return value == true
end

local function sampleIntervalSeconds()
    local vars = SandboxVars and SandboxVars.MewrenServerLeaderboard
    local minutes = tonumber(vars and vars.SampleIntervalMinutes) or 15
    minutes = math.max(1, math.min(60, math.floor(minutes)))
    return minutes * 60
end

local function excludeAdminsEnabled()
    local v = SandboxVars and SandboxVars.MewrenServerLeaderboard
        and SandboxVars.MewrenServerLeaderboard.ExcludeAdmins
    if v == nil then return true end
    return v == true
end

-- B42 gives ordinary players the access level "user". Classify real role
-- permissions with strict tri-state semantics: true (confirmed staff), false
-- (confirmed non-staff), or nil (unknown/partial failure; never clear isStaff).
local PLAIN_LEVELS = {
    none = true,
    user = true,
    banned = true,
    priority = true,
    priorityuser = true,
}

local VANILLA_STAFF_LEVELS = {
    admin = true,
    moderator = true,
    gm = true,
    observer = true,
}

local function roleForLevel(level)
    local found, readable = nil, false
    local ok = pcall(function()
        local roles = getRoles and getRoles() or nil
        if not roles or not roles.size or not roles.get then return end
        local n = roles:size()
        if n <= 0 then return end
        for i = 0, n - 1 do
            local role = roles:get(i)
            if role and role.getName and tostring(role:getName() or ""):lower() == level then
                found = role
                readable = true
                return
            end
        end
        readable = true
    end)
    if not ok then return found, false end
    return found, readable
end

local function classifyRole(role)
    if not role then return nil end
    local checked = 0
    local hadError = false
    if role.hasAdminTool then
        local ok, result = pcall(function() return role:hasAdminTool() end)
        if ok and result == true then
            return true
        elseif ok and result == false then
            checked = checked + 1
        else
            hadError = true
        end
    end
    if role.hasAdminPower then
        local ok, result = pcall(function() return role:hasAdminPower() end)
        if ok and result == true then
            return true
        elseif ok and result == false then
            checked = checked + 1
        else
            hadError = true
        end
    end
    if role.getName then
        local ok, name = pcall(function() return tostring(role:getName() or ""):lower() end)
        if ok and name ~= "" then
            if VANILLA_STAFF_LEVELS[name] then return true end
            if PLAIN_LEVELS[name] and not hadError then return false end
        end
    end
    if hadError or checked == 0 then return nil end
    return false
end

local function classifyLevel(level)
    if type(level) ~= "string" then return nil end
    level = level:lower()
    if level == "" then return nil end
    if PLAIN_LEVELS[level] then return false end
    if VANILLA_STAFF_LEVELS[level] then return true end

    local role, readable = roleForLevel(level)
    if role then
        return classifyRole(role)
    end
    if readable then return false end
    return nil
end

local function classifyPlayer(p)
    if not p then return nil end
    if p.getRole then
        local ok, role = pcall(function() return p:getRole() end)
        if ok and role then
            return classifyRole(role)
        end
    end
    if p.getAccessLevel then
        local ok, level = pcall(function() return p:getAccessLevel() end)
        if ok and type(level) == "string" then
            return classifyLevel(level)
        end
    end
    return nil
end

local function syncPlayerStaff(p, e)
    local verdict = classifyPlayer(p)
    if verdict ~= nil then
        local staff = verdict and 1 or 0
        if e and e.isStaff ~= staff then
            e.isStaff = staff
            dirty = true
            invalidateSpeciesCache()
        end
        return verdict
    end
    return e ~= nil and cleanNumber(e.isStaff) > 0
end

local function isStaffPlayer(p)
    local name = nil
    if p and p.getUsername then
        local ok, value = pcall(function() return p:getUsername() end)
        if ok then name = value end
    end
    local e = nameOk(name) and players[name] or nil
    return syncPlayerStaff(p, e)
end

local function finiteNumber(v)
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return nil end
    return n
end

local function load()
    if loaded then return end
    loaded = true
    incomplete = false
    players = {}
    fishTop = {}
    fishCounts = {}
    fishSequence = 0
    ledgerSchema = 1
    invalidateSpeciesCache()
    local reader = nil
    local failReason = nil
    local ok, err = pcall(function()
        local storage = openStorage()
        reader = storage:reader(FILE)
        if not reader then
            if storageHasFile(storage, FILE_DIR, FILE_NAME) then
                incomplete = true
                failReason = "file exists in ModStorage but reader returned nil"
                return
            end
            -- One-time read-only fallback from pre-normalization Mewren_ServerLeaderboard/stats.txt
            reader = storage:reader(LEGACY_FILE)
            if not reader then
                if storageHasFile(storage, "Mewren_ServerLeaderboard", "stats.txt") then
                    incomplete = true
                    failReason = "legacy leaderboard file exists in ModStorage but reader returned nil"
                    return
                end
                ledgerSchema = 3
                return
            end
            dirty = true
        end
        local count = 0
        local validRecords = 0
        local line = reader:readLine()
        while line ~= nil do
            if count >= MAX_LINES then
                incomplete = true
                failReason = "exceeded the read cap"
                break
            end
            count = count + 1
            local parts = {}
            for field in string.gmatch(line .. "|", "([^|]*)|") do table.insert(parts, field) end
            if parts[1] == "M" and parts[2] == "schema" and #parts == 3 and finiteNumber(parts[3]) then
                ledgerSchema = math.max(1, math.floor(tonumber(parts[3])))
                validRecords = validRecords + 1
            elseif parts[1] == "M" and parts[2] == "fishSequence" and #parts == 3 and finiteNumber(parts[3]) then
                fishSequence = math.max(fishSequence, math.floor(cleanNumber(parts[3])))
                validRecords = validRecords + 1
            elseif parts[1] == "P" then
                local minFields = ledgerSchema >= 3 and 13 or 11
                local user = decode(parts[2])
                local fieldsOk = #parts >= minFields and nameOk(user)
                if fieldsOk then
                    for idx = 3, 11 do
                        if not finiteNumber(parts[idx]) then fieldsOk = false; break end
                    end
                end
                if fieldsOk and parts[12] ~= nil and parts[12] ~= "" and not finiteNumber(parts[12]) then
                    fieldsOk = false
                end
                if fieldsOk and parts[13] ~= nil and parts[13] ~= "" and not finiteNumber(parts[13]) then
                    fieldsOk = false
                end
                if not fieldsOk then
                    incomplete = true
                    failReason = "corrupt or truncated P record at line " .. tostring(count)
                    break
                end
                validRecords = validRecords + 1
                local e = defaultEntry()
                e.deaths = cleanNumber(parts[3])
                e.totalKills = cleanNumber(parts[4])
                e.distanceM = cleanNumber(parts[5])
                e.bestHours = cleanNumber(parts[6])
                e.currentKills = cleanNumber(parts[7])
                e.currentHours = cleanNumber(parts[8])
                e.playMinutes = cleanNumber(parts[9])
                e.playerLevel = cleanNumber(parts[11])
                -- v0.1.2 marked every ordinary "user" as staff. Never
                -- trust that legacy flag; schema 2+ is produced only after
                -- the corrected role-aware classifier has run.
                if ledgerSchema >= 2 then
                    e.isStaff = cleanNumber(parts[10]) > 0 and 1 or 0
                else
                    e.isStaff = 0
                end
                -- Appended fields are optional for older 0.1.x ledgers.
                if parts[12] ~= nil and parts[12] ~= "" then
                    e.balance = cleanNumber(parts[12])
                    e.hasBalance = true
                end
                e.bestFishCm = cleanNumber(parts[13])
                players[user] = e
            elseif parts[1] == "K" then
                local user = decode(parts[2])
                local fieldsOk = #parts == 8 and nameOk(user)
                    and finiteNumber(parts[3]) and finiteNumber(parts[4])
                    and finiteNumber(parts[6]) and finiteNumber(parts[7])
                    and (parts[8] == "0" or parts[8] == "1")
                if not fieldsOk then
                    incomplete = true
                    failReason = "corrupt or truncated K record at line " .. tostring(count)
                    break
                end
                validRecords = validRecords + 1
                local e = players[user] or defaultEntry()
                players[user] = e
                e.killState = {
                    current = math.floor(cleanNumber(parts[3])),
                    total = math.max(cleanNumber(e.totalKills), math.floor(cleanNumber(parts[4]))),
                    character = decode(parts[5]),
                    hours = cleanNumber(parts[6]),
                    life = math.max(1, math.floor(cleanNumber(parts[7]))),
                    dead = parts[8] == "1",
                }
            elseif parts[1] == "F" then
                local order = finiteNumber(parts[2]) and math.floor(cleanNumber(parts[2])) or 0
                local username = decode(parts[3])
                local length = finiteNumber(parts[4]) and (math.floor(cleanNumber(parts[4]) * 100 + 0.5) / 100) or 0
                if #parts ~= 4 or order <= 0 or not nameOk(username) or length <= 0 or length > 10000 then
                    incomplete = true
                    failReason = "corrupt or truncated F record at line " .. tostring(count)
                    break
                end
                validRecords = validRecords + 1
                fishSequence = math.max(fishSequence, order)
                fishTop[#fishTop + 1] = { order = order, username = username, value = length }
            elseif parts[1] == "H" then
                local length = finiteNumber(parts[2]) and (math.floor(cleanNumber(parts[2]) * 100 + 0.5) / 100) or 0
                local countVal = finiteNumber(parts[3]) and math.floor(cleanNumber(parts[3])) or 0
                if #parts ~= 3 or length <= 0 or length > 10000 or countVal <= 0 then
                    incomplete = true
                    failReason = "corrupt or truncated H record at line " .. tostring(count)
                    break
                end
                validRecords = validRecords + 1
                fishCounts[tostring(length)] = countVal
            elseif parts[1] == "X" then
                local user = decode(parts[2])
                local key = decode(parts[3])
                if #parts ~= 4 or not nameOk(user) or key == "" or not finiteNumber(parts[4]) then
                    incomplete = true
                    failReason = "corrupt or truncated X record at line " .. tostring(count)
                    break
                end
                validRecords = validRecords + 1
                local e = players[user] or defaultEntry()
                players[user] = e
                e.extra[key] = cleanNumber(parts[4])
            else
                incomplete = true
                failReason = "unrecognized record at line " .. tostring(count)
                break
            end
            line = reader:readLine()
        end
        if not incomplete and validRecords == 0 then
            incomplete = true
            failReason = count == 0
                and "existing file is empty (0 lines)"
                or "file contains no valid leaderboard records"
        end
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then
        incomplete = true
        players = {}
        fishTop = {}
        fishCounts = {}
        print("[MewrenLeaderboard] failed to read " .. FILE .. " (" .. tostring(err) .. "); writes are protected")
    elseif incomplete then
        if failReason ~= "exceeded the read cap" then
            players = {}
            fishTop = {}
            fishCounts = {}
        end
        print("[MewrenLeaderboard] " .. FILE .. " read anomaly (" .. tostring(failReason) .. "); writes are protected")
    end
end

local function entry(name)
    load()
    local e = players[name]
    if not e then
        e = defaultEntry()
        players[name] = e
    end
    return e
end

local function save()
    load()
    if incomplete then
        print("[MewrenLeaderboard] save skipped because the ledger was not read completely")
        return false
    end
    local lines = { "M|schema|3", "M|fishSequence|" .. tostring(fishSequence) }
    local names = {}
    for name in pairs(players) do table.insert(names, name) end
    table.sort(names)
    for _, name in ipairs(names) do
        local e = players[name]
        table.insert(lines, table.concat({
            "P", encode(name),
            tostring(math.floor(cleanNumber(e.deaths) + 0.5)),
            tostring(math.floor(cleanNumber(e.totalKills) + 0.5)),
            tostring(math.floor(cleanNumber(e.distanceM) + 0.5)),
            tostring(math.floor(cleanNumber(e.bestHours) * 10 + 0.5) / 10),
            tostring(math.floor(cleanNumber(e.currentKills) + 0.5)),
            tostring(math.floor(cleanNumber(e.currentHours) * 10 + 0.5) / 10),
            tostring(math.floor(cleanNumber(e.playMinutes) + 0.5)),
            tostring(cleanNumber(e.isStaff) > 0 and 1 or 0),
            tostring(math.floor(cleanNumber(e.playerLevel))),
            e.hasBalance and tostring(math.floor(cleanNumber(e.balance))) or "",
            tostring(cleanNumber(e.bestFishCm)),
        }, "|"))
        if e.killState then
            local k = e.killState
            lines[#lines + 1] = table.concat({
                "K", encode(name), tostring(math.floor(cleanNumber(k.current))),
                tostring(math.floor(cleanNumber(k.total))), encode(k.character),
                tostring(cleanNumber(k.hours)), tostring(math.floor(cleanNumber(k.life))),
                k.dead and "1" or "0",
            }, "|")
        end
        local extraKeys = {}
        for key in pairs(e.extra or {}) do table.insert(extraKeys, key) end
        table.sort(extraKeys)
        for _, key in ipairs(extraKeys) do
            table.insert(lines, table.concat({ "X", encode(name), encode(key), tostring(cleanNumber(e.extra[key])) }, "|"))
        end
    end
    table.sort(fishTop, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.order < b.order
    end)
    for i = 1, math.min(#fishTop, LB.TOP_LIMIT) do
        local fish = fishTop[i]
        lines[#lines + 1] = table.concat({"F", tostring(fish.order), encode(fish.username), tostring(fish.value)}, "|")
    end
    local lengthKeys = {}
    for length in pairs(fishCounts) do lengthKeys[#lengthKeys + 1] = length end
    table.sort(lengthKeys, function(a, b) return tonumber(a) > tonumber(b) end)
    for _, length in ipairs(lengthKeys) do
        lines[#lines + 1] = table.concat({"H", length, tostring(fishCounts[length])}, "|")
    end
    local content = table.concat(lines, "\n")
    if #lines > 0 then content = content .. "\n" end
    local writer = nil
    local ok, err = pcall(function()
        local storage = openStorage()
        writer = storage:writer(FILE)
        if not writer then error("storage:writer returned nil") end
        writer:write(content)
        writer:close()
        writer = nil
    end)
    if writer then pcall(function() writer:close() end) end
    if ok then
        dirty = false
        ledgerSchema = 3
        lastSaveAt = nowSeconds()
        return true
    end
    print("[MewrenLeaderboard] failed to save " .. FILE .. ": " .. tostring(err))
    return false
end

local function readLedger(path)
    local storage = openStorage()
    local reader = storage:reader(path)
    if not reader then error("reader unavailable: " .. path) end
    local lines = {}
    local ok, err = pcall(function()
        while true do
            local line = reader:readLine()
            if line == nil then return end
            if #lines >= MAX_LINES then error("too many records: " .. path) end
            lines[#lines + 1] = line
        end
    end)
    pcall(function() reader:close() end)
    if not ok then error(err) end
    return lines
end

local function writeVerifiedLedger(path, lines)
    local storage = openStorage()
    local writer = storage:writer(path)
    if not writer then error("writer unavailable: " .. path) end
    local content = table.concat(lines, "\n")
    local ok, err = pcall(function()
        writer:write(content .. (#lines > 0 and "\n" or ""))
    end)
    local closeOk, closeErr = pcall(function() writer:close() end)
    if not ok then error(err) end
    if not closeOk then error(closeErr) end
    if table.concat(readLedger(path), "\n") ~= content then
        error("write verification failed: " .. path)
    end
end

local function reduceFishCount(counts, length, removed)
    local remaining = (counts[length] or 0) - removed
    counts[length] = remaining > 0 and remaining or nil
end

local function fishLengthKey(length)
    return tostring(math.floor(cleanNumber(length) * 100 + 0.5) / 100)
end

local function deleteFromCumulativeFile(username)
    local before = readLedger(FILE)
    local kept, catches = {}, {}
    for _, line in ipairs(before) do
        local name = line:match("^[PKX]|([^|]*)")
        local fishName, length = line:match("^F|[^|]*|([^|]*)|([^|]*)")
        if name and decode(name) == username then
            -- Player entry, kill state, or custom metric.
        elseif fishName and decode(fishName) == username then
            local key = fishLengthKey(length)
            catches[key] = (catches[key] or 0) + 1
        else
            kept[#kept + 1] = line
        end
    end
    if #before == #kept then return false end
    -- Older histograms are anonymous. Subtract only catches with a retained owner.
    local after = {}
    for _, line in ipairs(kept) do
        local length, count = line:match("^H|([^|]*)|([^|]*)$")
        local removed = length and catches[fishLengthKey(length)]
        if removed then
            local remaining = math.floor(cleanNumber(count)) - removed
            if remaining > 0 then after[#after + 1] = "H|" .. length .. "|" .. remaining end
        else
            after[#after + 1] = line
        end
    end
    writeVerifiedLedger(DELETE_BACKUP_FILE, before)
    local ok, err = pcall(writeVerifiedLedger, FILE, after)
    if not ok then
        local recovered, recoveryError = pcall(writeVerifiedLedger, FILE, before)
        if not recovered then
            incomplete = true
            print("[MewrenLeaderboard] cumulative ledger locked; restore " .. DELETE_BACKUP_FILE
                .. ": " .. tostring(recoveryError))
        end
        error(err)
    end
    return true
end

local function safeCall(obj, methodName)
    local fn = obj and obj[methodName]
    if not fn then return nil end
    local ok, result = pcall(function() return fn(obj) end)
    if ok then return result end
    return nil
end

-- The market authoritative store is one bucket per *server username*.
-- Sampling reads all loaded player balances, including offline accounts;
-- no market or leaderboard command is invoked as a side effect.
local function sampleMarketBalances()
    local prefix = "YeseMarketPlayer_"
    local keys = {}
    local authoritative = YeseMarketServer and YeseMarketServer.AuthoritativeBuckets or nil
    if type(authoritative) == "table" then
        for key in pairs(authoritative) do
            if type(key) == "string" and key:sub(1, #prefix) == prefix then keys[key] = true end
        end
    end
    if ModData and ModData.getTableNames then
        local ok, names = pcall(ModData.getTableNames)
        if ok and names and names.size and names.get then
            for i = 0, names:size() - 1 do
                local key = tostring(names:get(i) or "")
                if key:sub(1, #prefix) == prefix then keys[key] = true end
            end
        elseif ok and type(names) == "table" then
            for _, value in pairs(names) do
                local key = tostring(value or "")
                if key:sub(1, #prefix) == prefix then keys[key] = true end
            end
        end
    end
    -- Read YeseMarketStats from authoritative ModStorage bucket first (zero GMD dependency).
    local stats = (type(authoritative) == "table" and authoritative["YeseMarketStats"]) or nil
    if type(stats) ~= "table" and YeseMarketServer and type(YeseMarketServer.DataBucket) == "function" then
        local okS, bucket = pcall(YeseMarketServer.DataBucket, "YeseMarketStats")
        if okS and type(bucket) == "table" then stats = bucket end
    end
    if type(stats) ~= "table" and ModData and ModData.get then
        stats = ModData.get("YeseMarketStats")
    end
    local rankData = type(stats) == "table" and stats.rankData or nil
    if type(rankData) == "table" then
        for name in pairs(rankData) do
            if nameOk(name) then keys[prefix .. name] = true end
        end
    end
    for key in pairs(keys) do
        local username = key:sub(#prefix + 1)
        if nameOk(username) then
            local coins = nil
            if YeseMarketServer and type(YeseMarketServer.GetCoinsByKey) == "function" then
                local okBal, bal = pcall(YeseMarketServer.GetCoinsByKey, key)
                if okBal and type(bal) == "number" then coins = bal end
            end
            if coins ~= nil then
                local e = entry(username)
                local balance = math.floor(cleanNumber(coins))
                if not e.hasBalance or e.balance ~= balance then
                    e.balance = balance
                    e.hasBalance = true
                    dirty = true
                end
            end
        end
    end
end

-- Total of every levelable skill on this character, including Strength/Fitness
-- and skills added by other mods. Category headers have parent Perks.None.
local function totalSkillLevels(p)
    if not (p and p.getPerkLevel and PerkFactory and PerkFactory.PerkList
            and Perks and Perks.None) then return nil end
    local list = PerkFactory.PerkList
    local ok, total = pcall(function()
        local sum = 0
        for i = 0, list:size() - 1 do
            local perk = list:get(i)
            if perk and perk:getParent() ~= Perks.None then
                local level = tonumber(p:getPerkLevel(perk)) or 0
                sum = sum + math.max(0, math.floor(level))
            end
        end
        return sum
    end)
    return ok and total or nil
end

local function syncKnownUserRoles()
    local updated = 0
    local ok = pcall(function()
        if not getUsers then return end
        local users = getUsers()
        if not (users and users.size and users.get) then return end
        for i = 0, users:size() - 1 do
            local user = users:get(i)
            if user and user.getUsername then
                local name = tostring(user:getUsername() or "")
                local e = players[name]
                if e and nameOk(name) then
                    local verdict = classifyPlayer(user)
                    if verdict ~= nil then
                        local staff = verdict and 1 or 0
                        if e.isStaff ~= staff then
                            e.isStaff = staff
                            invalidateSpeciesCache()
                            dirty = true
                            updated = updated + 1
                        end
                    end
                end
            end
        end
    end)
    if not ok then
        print("[MewrenLeaderboard] user-role sync failed; cached staff flags and online checks remain active")
        return 0
    end
    return updated
end


-- Full publication remains on the configured leaderboard schedule.
-- Lightweight authoritative kill accounting runs independently of that UI.
local function samplePlayer(p)
    if not p then return end
    local name = safeCall(p, "getUsername")
    if not nameOk(name) then return end
    local e = entry(name)
    local staff = syncPlayerStaff(p, e)
    local state = killsTracker:observe(p)
    if excludeAdminsEnabled() and staff then return end
    if state then
        e.currentKills = state.dead and 0 or state.current
        e.totalKills = state.total
    end
    local hours = safeCall(p, "isDead") == true and 0 or cleanNumber(safeCall(p, "getHoursSurvived"))
    e.currentHours = hours
    local levels = totalSkillLevels(p)
    if levels ~= nil then e.playerLevel = levels end
    if hours > cleanNumber(e.bestHours) then e.bestHours = hours end
    dirty = true
end

local function getOnlineList()
    if getOnlinePlayers then
        local ok, list = pcall(getOnlinePlayers)
        if ok and list and list.size and list.get then return list end
    end
    return nil
end

local function eachOnline(fn)
    local list = getOnlineList()
    if list and list:size() > 0 then
        for i = 0, list:size() - 1 do
            local p = list:get(i)
            if p then pcall(fn, p) end
        end
    elseif getSpecificPlayer then
        local p = getSpecificPlayer(0)
        if p then pcall(fn, p) end
    end
end

local function onlinePlayerForAccount(name)
    local list = getOnlineList()
    if list and list:size() > 0 then
        for i = 0, list:size() - 1 do
            local p = list:get(i)
            if p and p.getUsername and p:getUsername() == name then return p end
        end
        return nil
    elseif getSpecificPlayer then
        local p = getSpecificPlayer(0)
        if p and p.getUsername and p:getUsername() == name then return p end
    end
    return nil
end

killsTracker = KillTracker.new({
    entry = entry, nameOk = nameOk, safeCall = safeCall, cleanNumber = cleanNumber,
    changed = function() dirty = true; invalidateBoardCache() end,
    eligible = function(p, e)
        local staff = syncPlayerStaff(p, e)
        return not (excludeAdminsEnabled() and staff)
    end,
    onlinePlayer = onlinePlayerForAccount,
    onKill = W.kill,
})

-- Lightweight 2s RAM-only session tick: tracks survival seconds, kill ownership
-- and endurance effects in memory across all DayLength settings with zero disk I/O.
local function onlineTick()
    local now = nowSeconds()
    if now - lastKillSampleAt < KILL_SAMPLE_SECONDS then return end
    lastKillSampleAt = now
    if killsTracker and killsTracker.sampleOnline then
        killsTracker:sampleOnline(eachOnline)
    end
    local excludeAdmins = excludeAdminsEnabled()
    local sampleEndurance = Effects and Effects.sampleEndurance or nil
    if W.sampleOnline then
        local ok, err = pcall(W.sampleOnline, function(visit)
            eachOnline(function(player)
                if not (excludeAdmins and isStaffPlayer(player)) then visit(player) end
            end)
        end, math.floor(now), sampleEndurance)
        if not ok then print("[MewrenLeaderboard] weekly online sample failed: " .. tostring(err)) end
    elseif sampleEndurance then
        eachOnline(function(player)
            if not (excludeAdmins and isStaffPlayer(player)) then sampleEndurance(player) end
        end)
    end
end
local okRt, rt = pcall(require, 'Core/WH_Runtime')
if okRt and type(rt) == 'table' and type(rt.registerPausedTask) == 'function' then
    if type(rt.onStartupRetry) == 'function' then
        rt.onStartupRetry(function() return rt.registerPausedTask('mewren_leaderboard', 1000, onlineTick) end)
    else
        rt.registerPausedTask('mewren_leaderboard', 1000, onlineTick)
    end
elseif Events.OnTickEvenPaused then
    Events.OnTickEvenPaused.Add(onlineTick)
else
    Events.OnTick.Add(onlineTick)
end
local KillRouter=require 'MewrenActivity/MAC_KillRouter'
KillRouter.subscribe('leaderboard',{
    onCreate=function(zombie)killsTracker:onZombieCreate(zombie)end,
    onHit=function(zombie,attacker)killsTracker:onHitZombie(zombie,attacker)end,
    onWeaponHit=function(attacker,target)killsTracker:onWeaponHitCharacter(attacker,target)end,
    onDead=function(zombie)killsTracker:onZombieDead(zombie)end,
    onKill=function(player,zombie)
        killsTracker:onHitZombie(zombie,player)
        killsTracker:onZombieDead(zombie)
    end,
})

local function flushWeekly()
    if not W.flush then return end
    local ok, err = pcall(W.flush)
    if not ok then
        print("[MewrenLeaderboard] failed to flush weekly leaderboard: " .. tostring(err))
    end
end

local function sampleFullNow(now)
    load()
    eachOnline(samplePlayer)
    sampleMarketBalances()
    LB.Guild.Sample(metricEnabled(LB.MetricByKey.guild))
    invalidateBoardCache()
    lastSampleAt = now
end

Server.SampleBoundary=sampleFullNow

-- Only the server clock decides when sampling and persistence occur.
-- EveryOneMinute maintains RAM survival/kill sessions; disk writes align to
-- the sandbox sampleIntervalSeconds() (e.g. 15 minutes).
local function minuteTick()
    local now = nowSeconds()
    load()
    if W.rotate then
        local ok, err = pcall(W.rotate)
        if not ok then print("[MewrenLeaderboard] weekly rotation failed: " .. tostring(err)) end
    end
    if sampledWeek ~= W.week() and Server.SampleBoundary then
        Server.SampleBoundary(now)
        sampledWeek = W.week()
    end
    local interval = sampleIntervalSeconds()
    if lastSampleAt == 0 or now - lastSampleAt >= interval then
        sampleFullNow(now)
        if not incomplete then syncKnownUserRoles() end
        flushWeekly()
    end
    if dirty and now - lastSaveAt >= math.max(SAVE_INTERVAL_SECONDS, interval) then save() end
end
Events.EveryOneMinute.Add(minuteTick)

local function onDeath(c)
    if c == nil then return end
    local isZombie = safeCall(c, "isZombie") == true
    local isAnimal = safeCall(c, "isAnimal") == true
    if isZombie or isAnimal then return end
    if instanceof and not instanceof(c, "IsoPlayer") then return end
    local name = safeCall(c, "getUsername")
    if not nameOk(name) then return end
    if deadPlayers[c] then return end
    deadPlayers[c] = true
    local hours = cleanNumber(safeCall(c, "getHoursSurvived"))
    local e = entry(name)
    local staff = syncPlayerStaff(c, e)
    local state, finalized = killsTracker:finishLife(c)
    if not finalized then return end
    if excludeAdminsEnabled() and staff then return end
    if W.settleDeath then
        local ok, err = pcall(W.settleDeath, c, math.floor(nowSeconds()))
        if not ok then print("[MewrenLeaderboard] weekly death settle failed: " .. tostring(err)) end
    end
    if state then e.totalKills = state.total end
    e.deaths = cleanNumber(e.deaths) + 1
    if hours > cleanNumber(e.bestHours) then e.bestHours = hours end
    e.currentKills = 0
    e.currentHours = 0
    e.playerLevel = 0
    dirty = true
    invalidateBoardCache()
    save()
end
Events.OnCharacterDeath.Add(onDeath)
local function flushAllOnSave()
    flushWeekly()
    if dirty then save() end
end
if Events.OnSave then Events.OnSave.Add(flushAllOnSave) end
if Events.OnServerFinishSaving then Events.OnServerFinishSaving.Add(flushAllOnSave) end

-- One row means one actual landed fish. Vanilla can deliver a
-- successfully caught item either into inventory OR onto the ground (for
-- example when the landing action is interrupted). Both paths originate in
-- ISPickupFishAction on the authoritative server; no client reports are used.
local function recordFishCatch(character, item)
    local username = safeCall(character, "getUsername")
    if not nameOk(username) or not item or not item.getModData then return false end
    local ok, data = pcall(function() return item:getModData() end)
    local length = ok and type(data) == "table" and tonumber(data.fishing_FishSize) or nil
    if not length or length ~= length or length <= 0 or length > 10000 then return false end
    length = math.floor(length * 100 + 0.5) / 100
    local e = entry(username)
    local staff = syncPlayerStaff(character, e)
    if excludeAdminsEnabled() and staff then return false end

    -- Individual catches, not one row per account. Memory stays bounded even
    -- after millions of caught fish; the compact histogram enables exact
    -- competition-style ranks for personal bests outside the top 50.
    fishSequence = fishSequence + 1
    local key = tostring(length)
    fishCounts[key] = (fishCounts[key] or 0) + 1
    if length > cleanNumber(e.bestFishCm) then e.bestFishCm = length end
    fishTop[#fishTop + 1] = { order = fishSequence, username = username, value = length }
    table.sort(fishTop, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.order < b.order
    end)
    while #fishTop > LB.TOP_LIMIT do table.remove(fishTop) end
    dirty = true
    invalidateBoardCache()
    return true
end

-- A pickup and a ground-drop callback may both fire for the same action.
-- Tag the server's one-time fishing action, never the fish item itself:
-- moving an already-caught fish between bags or onto the floor cannot create
-- extra entries, and no inventory/world scan is needed.
local function recordFishActionOnce(action)
    if not action or action._mewrenLeaderboardCatchRecorded == true then return end
    -- A registered fishing provider owns final decorated catches, including drops
    -- and bonus fish. Do not double count through the legacy vanilla wrapper.
    if fishSourceId then return end
    if recordFishCatch(action.character, action.item) then
        action._mewrenLeaderboardCatchRecorded = true
    end
end

local function installFishCatchHook()
    if fishHookInstalled then return end
    local ok = pcall(require, "TimedActions/Fishing/TimedActions/ISPickupFishAction")
    if not ok or not ISPickupFishAction or not ISPickupFishAction.PickupFishUpdate
            or not ISPickupFishAction.dropFish then
        print("[MewrenLeaderboard] fish landing hooks unavailable; fishing catches cannot be recorded")
        return
    end

    local originalPickup = ISPickupFishAction.PickupFishUpdate
    local originalDrop = ISPickupFishAction.dropFish

    ISPickupFishAction.PickupFishUpdate = function(self, ...)
        local wasCollected = self.fishInInv == true
        local result = originalPickup(self, ...)
        -- fishInInv is vanilla's successful handoff flag, independent of
        -- whether the inventory can retain the fish after the handoff.
        if not wasCollected and self.fishInInv == true and not (isClient and isClient()) then
            recordFishActionOnce(self)
        end
        return result
    end

    ISPickupFishAction.dropFish = function(self, ...)
        local result = originalDrop(self, ...)
        -- The vanilla action drops an already-hooked fish into the world when
        -- the pickup sequence stops before fishInInv becomes true.
        if not (isClient and isClient()) then
            recordFishActionOnce(self)
        end
        return result
    end

    fishHookInstalled = true
    print("[MewrenLeaderboard] server fish landing hooks installed (inventory + ground, once per action)")
end

local function fishRankFor(length)
    if not length or length <= 0 then return nil end
    local rank = 1
    for value, count in pairs(fishCounts) do
        if (tonumber(value) or 0) > length then rank = rank + count end
    end
    return rank
end

local function fishingBoardFor(selfName)
    local filtered = {}
    for _, fish in ipairs(fishTop) do
        local e = players[fish.username]
        if not (excludeAdminsEnabled() and e and cleanNumber(e.isStaff) > 0) then
            filtered[#filtered + 1] = fish
        end
    end
    local rows = {}
    for i, fish in ipairs(filtered) do
        -- Each row represents a distinct catch, even for the same user.
        rows[#rows + 1] = {
            rank = fishRankFor(fish.value) or i,
            username = fish.username, value = fish.value,
        }
    end
    local selfRow = nil
    local e = selfName and players[selfName] or nil
    if e and cleanNumber(e.bestFishCm) > 0 then
        selfRow = { rank = fishRankFor(e.bestFishCm), username = selfName, value = e.bestFishCm }
    end
    return { rows = rows, selfRow = selfRow, totalPlayers = #filtered }
end

-- Server-only capability. The provider must call this only after a genuine
-- server-confirmed catch has been delivered and its final attributes computed.
-- No client command routes to this function. A second source is rejected.
function Server.RegisterFishSource(id)
    if type(id) ~= "string" or id == "" then return nil end
    if fishSourceId then return fishSourceId == id and fishSourceRecord or nil end
    fishSourceId = id
    fishSourceRecord = function(character, item)
        local username = safeCall(character, "getUsername")
        if not nameOk(username) or not item or recordedFish[item] then return false end
        local ft = safeCall(item, "getFullType")
        local data = safeCall(item, "getModData")
        local length = type(data) == "table" and tonumber(data.fishing_FishSize) or nil
        if type(data) ~= "table" or data.WH_FishRankRecorded == true then return false end
        local pounds = tonumber(safeCall(item, "getActualWeight"))
        if type(ft) ~= "string" or #ft > 160 or not ft:match("^[%w_]+%.[%w_.%-]+$")
                or not length or length ~= length or length <= 0 or length > 10000
                or not pounds or pounds ~= pounds or pounds <= 0 or pounds > 1100 then return false end
        local grams = math.floor(pounds / 2.2 * 1000 + 0.5)
        if grams <= 0 then return false end
        load()
        if incomplete then return false end
        local e = entry(username)
        local staff = syncPlayerStaff(character, e)
        if excludeAdminsEnabled() and staff then return false end
        recordedFish[item] = true
        data.WH_FishRankRecorded = true -- persist on this landed item; never mark inventory scans
        local x = e.extra
        e.bestFishCm = math.max(cleanNumber(e.bestFishCm), math.floor(length*100+0.5)/100)
        x.fishMaxGrams = math.max(cleanNumber(x.fishMaxGrams), grams)
        x.fishTotalCount = cleanNumber(x.fishTotalCount) + 1
        x.fishTotalGrams = cleanNumber(x.fishTotalGrams) + grams
        local key = SPECIES_PREFIX .. ft
        local prevBest = cleanNumber(x[key])
        if grams > prevBest then
            x[key] = grams
            if speciesWinnersCache ~= nil and speciesCacheExcludeAdmins == excludeAdminsEnabled() then
                local old = speciesWinnersCache[ft]
                if not old or grams > old.value or (grams == old.value and username < old.username) then
                    speciesWinnersCache[ft] = {fullType=ft, username=username, value=grams}
                    speciesRowsCache = nil
                end
            end
        end
        dirty = true
        invalidateBoardCache()
        return true
    end
    return fishSourceRecord
end

-- Cached per-species winning records; rebuilt only on load or staff/filter changes.
local function ensureSpeciesWinners()
    local exclude = excludeAdminsEnabled()
    if speciesWinnersCache ~= nil and speciesCacheExcludeAdmins == exclude then
        return speciesWinnersCache
    end
    local winners = {}
    for username, e in pairs(players) do
        if not (exclude and cleanNumber(e.isStaff) > 0) then
            for key, raw in pairs(e.extra or {}) do
                if key:sub(1, #SPECIES_PREFIX) == SPECIES_PREFIX then
                    local ft = key:sub(#SPECIES_PREFIX + 1)
                    local grams = cleanNumber(raw)
                    local old = winners[ft]
                    if ft ~= "" and grams > 0 and (not old or grams > old.value
                            or (grams == old.value and username < old.username)) then
                        winners[ft] = {fullType=ft, username=username, value=grams}
                    end
                end
            end
        end
    end
    speciesWinnersCache = winners
    speciesRowsCache = nil
    speciesCacheExcludeAdmins = exclude
    return winners
end

-- Only bounded per-species winning records, never the player ledger.
local function speciesRecords()
    local winners = ensureSpeciesWinners()
    if speciesRowsCache ~= nil then return speciesRowsCache end
    local rows = {}
    for _, row in pairs(winners) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.fullType < b.fullType
    end)
    while #rows > MAX_SPECIES do table.remove(rows) end
    speciesRowsCache = rows
    return rows
end

-- O(1) single-species winner query (unaffected by MAX_SPECIES display truncation).
function Server.GetFishSpeciesRecord(fullType)
    if type(fullType) ~= "string" or fullType == "" then return nil end
    load()
    local row = ensureSpeciesWinners()[fullType]
    if not row then return nil end
    return {fullType=row.fullType, name=row.fullType, username=row.username, weightKg=row.value / 1000}
end

function Server.GetFishSpeciesRecords()
    load()
    local result = {}
    for _, row in ipairs(speciesRecords()) do
        result[row.fullType] = {fullType=row.fullType, name=row.fullType,
            username=row.username, weightKg=row.value / 1000}
    end
    return result
end

local function metricValue(e, def)
    if def.extra == true then return cleanNumber(e.extra and e.extra[def.field or def.key]) end
    return cleanNumber(e[def.field or def.key])
end

local function sortBoardRows(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return tostring(a.username) < tostring(b.username)
end

local function boardFor(def, selfName)
    local excludeAdmins = excludeAdminsEnabled()
    if boardCache == nil or boardCacheExcludeAdmins ~= excludeAdmins then
        boardCache = {}
        boardCacheExcludeAdmins = excludeAdmins
    end
    local cached = boardCache[def.key]
    if not cached then
        local list = {}
        local isBalance = def.key == "balance"
        local isFishing = LB.FishingMetricByKey[def.key] ~= nil
        for username, e in pairs(players) do
            if not (excludeAdmins and cleanNumber(e.isStaff) > 0)
                    and (not isBalance or e.hasBalance) then
                local value = metricValue(e, def)
                if not isFishing or value > 0 then
                    list[#list + 1] = { username = username, value = value }
                end
            end
        end
        table.sort(list, sortBoardRows)
        local rows = {}
        local byName = {}
        for i = 1, #list do
            local row = list[i]
            local rank = i
            if i > 1 and row.value == list[i - 1].value then rank = list[i - 1].rank end
            row.rank = rank
            local packed = { rank = rank, username = row.username, value = row.value }
            if i <= LB.TOP_LIMIT then rows[#rows + 1] = packed end
            byName[row.username] = packed
        end
        cached = { rows = rows, byName = byName, totalPlayers = #list }
        boardCache[def.key] = cached
    end
    return { rows = cached.rows, selfRow = selfName and cached.byName[selfName] or nil, totalPlayers = cached.totalPlayers }
end

local function reply(player, command, args)
    if isServer and isServer() then
        sendServerCommand(player, LB.MODULE, command, args)
    else
        triggerEvent("OnServerCommand", LB.MODULE, command, args)
    end
end

local function buildSnapshot(selfName, viewerExcluded, player)
    local boards = {}
    local metrics = {}
    local fishingBoards = {}
    local fishingEnabled = metricEnabled(LB.MetricByKey.fishing)
    for _, def in ipairs(LB.Metrics) do
        if metricEnabled(def) then
            if def.entity == "guild" then
                boards[def.key] = LB.Guild.BoardFor(player)
            elseif def.key == "fishing" then
                boards[def.key] = boardFor(def,selfName)
            else
                boards[def.key] = boardFor(def, selfName)
            end
            table.insert(metrics, {
                key = def.key,
                labelKey = def.labelKey,
                valueKey = def.valueKey,
                format = def.format,
                entity = def.entity,
                nameKey = def.nameKey,
                secondaryValueKey = def.secondaryValueKey,
            })
        end
    end
    if fishingEnabled then
        for _,def in ipairs(LB.FishingMetrics) do
            if def.entity=="fishSpecies" then
                fishingBoards[def.key]={rows=speciesRecords()}
            elseif def.key=="fishing" then
                fishingBoards[def.key]=boards.fishing
            else
                fishingBoards[def.key]=boardFor(def,selfName)
            end
        end
    end
    return {
        fishingBoards=fishingBoards,
        fishingSourceReady=fishSourceId~=nil,
        weeklyBoards = select(1,W.snapshot(player)),
        honor = W.honor(player),
        version = LB.VERSION,
        topLimit = LB.TOP_LIMIT,
        metrics = metrics,
        boards = boards,
        viewerExcluded = viewerExcluded == true,
        canDeletePlayerRanking = W.isTitleAdmin(player),
        -- Display-only schedule metadata; requesting a snapshot never samples.
        nextSampleAt = lastSampleAt > 0 and (lastSampleAt + sampleIntervalSeconds()) or 0,
        -- Only this server-side clock string is displayed by the client.
        nextSampleClock = serverLocalClock(lastSampleAt > 0 and (lastSampleAt + sampleIntervalSeconds()) or 0),
    }
end

local function sendSnapshot(player, name)
    local excluded = excludeAdminsEnabled() and isStaffPlayer(player)
    reply(player, "snapshot", buildSnapshot(not excluded and name or nil, excluded, player))
end

local Commands = {}
Commands.requestSnapshot = function(player, args)
    load()
    local name = safeCall(player, "getUsername")
    if not nameOk(name) then return end
    local now = nowSeconds()
    if requestAt[name] and now - requestAt[name] < REQUEST_INTERVAL then return end
    requestAt[name] = now

    -- Read only: no statistics sampling, historical imports, disk writes,
    -- or scheduled-time resets are triggered by someone opening the UI.
    sendSnapshot(player, name)
end

Commands.deletePlayerRanking = function(player, args)
    if not W.isTitleAdmin(player) then return end
    local admin = safeCall(player, "getUsername")
    local name = type(args) == "table" and args.username or nil
    if not nameOk(admin) or not nameOk(name) then return end

    load()
    local weeklyRemoved = false
    local ok, code = pcall(function()
        if incomplete then return "save_failed" end
        local weeklyError
        weeklyRemoved, weeklyError = W.deletePlayerRanking(name)
        if weeklyError then return weeklyError end
        local removed = deleteFromCumulativeFile(name) or players[name] ~= nil
        players[name] = nil
        killsTracker.sessions[name] = nil
        for i = #fishTop, 1, -1 do
            local fish = fishTop[i]
            if fish.username == name then
                reduceFishCount(fishCounts, tostring(fish.value), 1)
                table.remove(fishTop, i)
                removed = true
            end
        end
        if removed then invalidateSpeciesCache() end
        return (removed or weeklyRemoved) and "removed" or "missing"
    end)
    if not ok then
        print("[MewrenLeaderboard] " .. admin .. " failed to finish removal for " .. name .. ": " .. tostring(code))
        code = weeklyRemoved and "partial" or "save_failed"
    elseif code == "removed" then
        print("[MewrenLeaderboard] " .. admin .. " removed personal rankings for " .. name)
    end
    reply(player, "deletePlayerRankingResult", { code = code })
    if code == "removed" or code == "missing" or code == "partial" then
        sendSnapshot(player, admin)
    end
end

local function onClientCommand(module, command, player, args)
    if module ~= LB.MODULE then return end
    local fn = Commands[command]
    if fn then fn(player, args or {}) end
end
Events.OnClientCommand.Add(onClientCommand)

-- Small extension API for future leaderboard modules. Custom values are kept
-- in the same persistent ledger under X records. Register the metric on both
-- sides through LB.RegisterMetric, then feed it here.
function Server.SetMetricValue(username, key, value)
    if not nameOk(username) or type(key) ~= "string" or key == "" then return false end
    local e = entry(username)
    e.extra[key] = cleanNumber(value)
    if key:sub(1, #SPECIES_PREFIX) == SPECIES_PREFIX then invalidateSpeciesCache() else invalidateBoardCache() end
    dirty = true
    return true
end

function Server.AddMetricValue(username, key, delta)
    if not nameOk(username) or type(key) ~= "string" or key == "" then return false end
    local e = entry(username)
    e.extra[key] = cleanNumber(e.extra[key]) + cleanNumber(delta)
    if key:sub(1, #SPECIES_PREFIX) == SPECIES_PREFIX then invalidateSpeciesCache() else invalidateBoardCache() end
    dirty = true
    return true
end

function Server.SaveNow()
    flushWeekly()
    save()
end

local function onServerStarted()
    load()
    lastSaveAt = nowSeconds()
    if not incomplete then
        local synced = syncKnownUserRoles()
        if dirty then save() end
        if synced > 0 then
            print("[MewrenLeaderboard] synced " .. tostring(synced) .. " user role(s) at startup")
        end
    end
    LB.Guild.Sample(metricEnabled(LB.MetricByKey.guild))
    installFishCatchHook()
    local clock, offset = serverLocalClock(nowSeconds())
    if clock then
        print("[MewrenLeaderboard] JVM local clock at startup: " .. clock
            .. " (effective offset " .. offsetLabel(offset) .. ")")
    else
        print("[MewrenLeaderboard] WARNING: PZCalendar local clock is unavailable; "
            .. "next update time will stay pending instead of showing an incorrect UTC time")
    end
    print("[MewrenLeaderboard] kill accounting: server hit ownership + deduplicated zombie deaths")
    print("[MewrenLeaderboard] v" .. LB.VERSION .. " loaded, " .. tostring((function() local n=0 for _ in pairs(players) do n=n+1 end return n end)()) .. " player rows")
end
Events.OnServerStarted.Add(onServerStarted)

-- The guild backend supports SP; populate its board after the world is ready.
if Events.OnGameStart then
    Events.OnGameStart.Add(function()
        LB.Guild.Sample(metricEnabled(LB.MetricByKey.guild))
    end)
end

