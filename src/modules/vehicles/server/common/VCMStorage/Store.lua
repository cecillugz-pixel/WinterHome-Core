-- Permanent vehicle archive: 256 buckets, two alternating complete copies.
-- Keep MVC1 header/footer and existing directory for old-version migration.
-- Writes target the older side and are read back before being accepted.
if isClient() then return end
require "VCMStorage/Core"
require "VCMStorage/Json"
local M = VCMStorage
local Json = M.Json
require "VCMStorage/ArchiveCompat"
local Compat = M.ArchiveCompat
local Store = {}
M.Store = Store

Store.ROOT = "VCMVehicleStorage/"
Store.BUCKETS = 256
local status = {} -- compact per-ID identity index, populated once at startup
local buckets = {}
local dir
local indexReady = false

local function clean(s)
    s = string.gsub(tostring(s or ""), "[^%w%-_]", "_")
    return s ~= "" and s or "unknown"
end

-- This world's folder: one per dedicated (or hosted) server, one per single-player save.
function Store.dir()
    if not dir then
        local world = getWorld():getWorld()
        local name = isServer() and ("MP_" .. clean(world)) or ("SP_" .. clean(getCore():getGameMode()) .. "_" .. clean(world))
        dir = Store.ROOT .. name .. "/"
    end
    return dir
end

-- Explicit arithmetic avoids Kahlua's 32-bit quotient truncation.
function Store.bucketOf(id) return Compat.bucket(id) end
function Store.legacyBucketOf(id) return Compat.legacyBucket(id) end

function Store.path(b, side)
    local n = tostring(b)
    while #n < 3 do n = "0" .. n end
    return Store.dir() .. "b" .. n .. side .. ".txt"
end

local function readText(path)
    local r = getFileReader(path, false)
    if not r then return nil end
    local lines = {}
    local line = r:readLine()
    while line do
        lines[#lines + 1] = line
        line = r:readLine()
    end
    r:close()
    return table.concat(lines, "\n")
end

-- A complete copy { gen, lines = { "<id> <json>", ... } }; nil when the file is missing, false when it is there but
-- incomplete (no header, footer, or a footer that does not match).
local function readCopy(b, side)
    local r = getFileReader(Store.path(b, side), false)
    if not r then return nil end
    local head = r:readLine()
    local lines, last = {}, nil
    local line = r:readLine()
    while line do
        if last then lines[#lines + 1] = last end
        last = line
        line = r:readLine()
    end
    r:close()
    local gen = head and tonumber(string.match(head, "^MVC1 (%d+)$"))
    local fgen, n = nil, nil
    if last then fgen, n = string.match(last, "^END (%d+) (%d+)$") end
    if not gen or tonumber(fgen) ~= gen or tonumber(n) ~= #lines then return false end
    return { gen = gen, lines = lines }
end

local function indexBucketLines(lines)
    local byId = {}
    for _, line in ipairs(lines) do
        local id, json = string.match(line, "^([^ ]+) (.*)$")
        local nid = tonumber(id)
        if nid and json then byId[nid] = json end
    end
    return byId
end

-- Current complete copy cached in RAM; fail closed when neither copy is readable.
local function state(b)
    local bk = buckets[b]
    if bk then
        if bk.corrupt then return nil, "CORRUPT" end
        return bk
    end
    local a, c = readCopy(b, "a"), readCopy(b, "b")
    if a and (not c or a.gen > c.gen) then
        bk = { gen = a.gen, side = "a", byId = indexBucketLines(a.lines), decoded = {} }
    elseif c then
        bk = { gen = c.gen, side = "b", byId = indexBucketLines(c.lines), decoded = {} }
    elseif a == false or c == false then
        M.log("bucket " .. b .. ": no complete copy, records stay untouched until an admin fixes the files")
        buckets[b] = { corrupt = true }
        return nil, "CORRUPT"
    else
        bk = { gen = 0, byId = {}, decoded = {} }
    end
    buckets[b] = bk
    return bk
end

local function currentLines(b, bk)
    if not bk.side then return {} end
    local copy = readCopy(b, bk.side)
    if not copy or copy.gen ~= bk.gen then return nil end -- changed behind the server's back
    return copy.lines
end

local function find(lines, capsuleId)
    for _, line in ipairs(lines) do
        local id, json = string.match(line, "^([^ ]+) (.*)$")
        if tonumber(id) == capsuleId then return json end
    end
    return nil
end

-- Writes bucket b with `changes` (capsuleId -> record json, or false to drop it) into the older copy
-- using the in-memory bucket cache (skipping synchronous full-file read-back on the main thread).
local function rewrite(b, changes, decodedChanges)
    local bk, why = state(b)
    if not bk then return nil, why end
    local gen = bk.gen + 1
    local out = { "MVC1 " .. gen }
    local nextById = {}
    for id, raw in pairs(bk.byId) do
        local change = changes[id]
        if change == nil then
            nextById[id] = raw
            out[#out + 1] = tostring(id) .. " " .. raw
        elseif change then
            nextById[id] = change
            out[#out + 1] = tostring(id) .. " " .. change
        end
    end
    for id, change in pairs(changes) do
        if change and nextById[id] == nil then
            nextById[id] = change
            out[#out + 1] = tostring(id) .. " " .. change
        end
    end
    out[#out + 1] = "END " .. gen .. " " .. (#out - 1)
    local text = table.concat(out, "\n")
    local side = bk.side == "a" and "b" or "a"
    local file = Store.path(b, side)
    local w = getFileWriter(file, true, false)
    if not w then return nil, "WRITE_FAILED" end
    local ok = pcall(function()
        w:write(text)
        w:close()
    end)
    if not ok then return nil, "WRITE_FAILED" end
    -- getFileWriter swallows I/O errors; verify the written side before advancing RAM state.
    if readText(file) ~= text then return nil, "WRITE_FAILED" end
    bk.gen, bk.side, bk.byId = gen, side, nextById
    for id, change in pairs(changes) do
        if change then
            bk.decoded[id] = decodedChanges and decodedChanges[id] or nil
        else
            bk.decoded[id] = nil
        end
    end
    return true
end

-- Legacy overflow paths are deterministic for an existing claim. Read them
-- only during startup migration or an explicit administrator orphan adoption.
-- Never write these files again; the canonical bucket is the sole authority.
local function decodeRecord(copy, id)
    if not copy then return nil end
    local raw = find(copy.lines, id)
    if not raw then return nil end
    local s = Json.decode(raw)
    if type(s) ~= "table" then return nil, "CORRUPT" end
    return s
end

function Store.readLegacy(id)
    local b = Compat.legacyBucket(id)
    if b == Compat.bucket(id) then return nil, "NO_SNAPSHOT" end
    local a, c = readCopy(b, "a"), readCopy(b, "b")
    local newest, older
    if a and (not c or a.gen > c.gen) then newest, older = a, c
    elseif c then newest, older = c, a
    elseif a == false or c == false then return nil, "CORRUPT"
    else return nil, "NO_SNAPSHOT" end
    local s, why = decodeRecord(newest, id)
    if not s then return nil, why or "NO_SNAPSHOT" end
    if s.archiveVersion == 1 and s.legacyNeedsSample and s.script == nil then
        local previous = decodeRecord(older, id)
        local recovered, changed = Compat.recoverPlaceholder(id, s, previous, M.Snapshot.missing, Json.copy)
        return recovered, nil, changed
    end
    return s
end

local function remember(id, snap)
    status[id] = { state = snap.state, settled = snap.settled == true,
        recoveryGeneration = tonumber(snap.recoveryGeneration) or 0,
        priorRecoveryGeneration = tonumber(snap.priorRecoveryGeneration),
        scrapped = snap.scrapped == true, released = snap.released == true,
        archiveVersion = snap.archiveVersion, revision = tonumber(snap.revision) or 0,
        entitySql = snap.entitySql, mutationPending = snap.mutationPending == true,
        hasSnapshot = M.Snapshot ~= nil and not M.Snapshot.missing(snap),
        legacyNeedsSample = snap.legacyNeedsSample == true }
end

function Store.read(id)
    local b = Store.bucketOf(id)
    local bk, why = state(b)
    if not bk then return nil, why end
    local cached = bk.decoded[id]
    if cached then
        return Json.copy(cached)
    end
    local text = bk.byId[id]
    if not text then return nil, "NO_SNAPSHOT" end
    local snap, err = Json.decode(text)
    if type(snap) ~= "table" then
        M.log("record " .. tostring(id) .. " unreadable: " .. tostring(err))
        return nil, "CORRUPT"
    end
    bk.decoded[id] = snap
    remember(id, snap)
    return Json.copy(snap)
end

function Store.status(id)
    if status[id] == nil and not indexReady then
        if not Store.read(id) then status[id] = false end
    end
    return status[id] or false
end
function Store.finishIndex() indexReady = true end

function Store.write(id, snap)
    if type(id) ~= "number" or id ~= id or id ~= math.floor(id) then return nil, "BAD_ID" end
    local text, bad = Json.encode(snap)
    if not text then return nil, "MODDATA_UNSUPPORTED", bad end
    local snapCopy = Json.copy(snap)
    local ok, why = rewrite(Store.bucketOf(id), { [id] = text }, { [id] = snapCopy })
    if not ok then
        M.log("record " .. tostring(id) .. " not written: " .. tostring(why))
        return nil, why
    end
    remember(id, snapCopy)
    return true
end

-- Called once at startup. Never overwrite a malformed record by treating it
-- as missing; retain the bucket intact for operator recovery.
function Store.records(b)
    local bk, why = state(b)
    if not bk then return nil, why end
    local lines = currentLines(b, bk)
    if not lines then return nil, "CORRUPT" end
    local out = {}
    for _, line in ipairs(lines) do
        local token, text = string.match(line, "^([^ ]+) (.*)$")
        local id = tonumber(token)
        local snap = text and Json.decode(text)
        if not id or type(snap) ~= "table" or out[id] then
            buckets[b] = { corrupt = true }
            return nil, "CORRUPT"
        end
        out[id] = snap
    end
    local repaired, older = {}, nil
    for id, snap in pairs(out) do
        if snap.archiveVersion == 1 and snap.legacyNeedsSample and snap.script == nil and bk.side then
            if older == nil then
                older = readCopy(b, bk.side == "a" and "b" or "a") or false
            end
            if older and older.gen < bk.gen then
                local recovered, changed = Compat.recoverPlaceholder(id, snap, decodeRecord(older, id),
                    M.Snapshot.missing, Json.copy)
                if changed then out[id], repaired[id] = recovered, true end
            end
        end
        remember(id, out[id])
    end
    return out, bk.gen, repaired
end

-- Old packed records store their SQL identity/location in the history.
function Store.recordedCar(snap)
    local h = snap.history or {}
    for i = #h, 1, -1 do
        local e = h[i]
        if (e.ev == "PACKED" or e.ev == "UNPACKED" or e.ev == "RESTORED") and e.car ~= nil then return e end
    end
    return {}
end

function Store._resetForTests()
    buckets, status, dir, indexReady = {}, {}, nil, false
end

return Store
