-- Behavioral unit tests for WinterHome-Core Activity Center & Shared Assets refactor.
-- Runs offline in standard Lua 5.1 with minimal PZ API mocks (and _G.os removed to prove Kahlua safety).

package.path = "src/modules/activity/shared/?.lua;src/modules/activity/server/?.lua;src/modules/activity/client/?.lua;"
    .. "src/core/resources/shared/?.lua;src/core/resources/server/?.lua;src/core/resources/client/?.lua;"
    .. "src/modules/notices/shared/?.lua;src/modules/notices/shared/Legacy/?.lua;"
    .. "src/modules/notices/client/?.lua;" .. package.path

local passed = 0
local function check(cond, msg)
    if not cond then error("ASSERTION FAILED: " .. tostring(msg), 2) end
    passed = passed + 1
end

-- Map PZ require paths to repo source paths
local pathMap = {
    ["MewrenActivity/Events/MACE_Core"] = "src/modules/activity/shared/MACE_Core.lua",
    ["MewrenActivity/Events/MACE_Intro"] = "src/modules/activity/shared/MACE_Intro.lua",
    ["MewrenActivity/Events/MACE_JSON"] = "src/modules/activity/shared/MACE_JSON.lua",
    ["MewrenActivity/Events/MACE_ConfigFiles"] = "src/modules/activity/server/MACE_ConfigFiles.lua",
    ["MewrenActivity/Events/MACE_Content"] = "src/modules/activity/server/MACE_Content.lua",
    ["MewrenActivity/Events/MACE_TextLayout"] = "src/modules/activity/client/MACE_TextLayout.lua",
    ["MewrenAssets/AssetCore"] = "src/core/resources/shared/AssetCore.lua",
    ["MewrenAssets/AssetServer"] = "src/core/resources/server/AssetServer.lua",
    ["MewrenAssets/AssetClient"] = "src/core/resources/client/AssetClient.lua",
    ["MewrenNotice/Legacy/MNC_LegacyImage"] = "src/modules/notices/shared/Legacy/MNC_LegacyImage.lua",
    ["MewrenNotice/Legacy/MNC_LegacyCore"] = "src/modules/notices/shared/Legacy/MNC_LegacyCore.lua",
    ["MewrenNotice/Legacy/MNC_LegacyReaderHelpers"] = "src/modules/notices/shared/Legacy/MNC_LegacyReaderHelpers.lua",
    ["MewrenNotice/MNC_Core"] = "src/modules/notices/shared/MNC_Core.lua",
    ["MewrenNotice/MNC_Text"] = "src/modules/notices/shared/MNC_Text.lua",
    ["MewrenNotice/MNC_JSON"] = "src/modules/notices/shared/MNC_JSON.lua",
    ["MewrenActivity/MAC_JSON"] = "src/modules/activity/shared/MAC_JSON.lua",
    ["MewrenNotice/MNC_Settings"] = "src/modules/notices/shared/MNC_Settings.lua",
}
local origRequire = require
local loadedMods = {}
_G.require = function(name)
    if loadedMods[name] ~= nil then return loadedMods[name] end
    if pathMap[name] then
        local chunk = assert(loadfile(pathMap[name]))
        local res = chunk()
        loadedMods[name] = res == nil and true or res
        return loadedMods[name]
    end
    return origRequire(name)
end

-- Remove os.date to verify Kahlua compatibility!
local savedOs = _G.os
_G.os = nil

-- Minimal PZ API mocks
local nowMs = 1795881600000 -- 2026-11-29 00:00:00 UTC+8 (2026-11-28 16:00:00 UTC)
_G.getTimestampMs = function() return nowMs end
_G.getTimestamp = function() return math.floor(nowMs / 1000) end
_G.getFileSeparator = function() return "/" end
_G.getMyDocumentFolder = function() return "/mock/Zomboid" end
_G.getText = function(k) return k end
_G.isClient = function() return false end
_G.isServer = function() return false end

local eventListeners = {}
local function makeEvent(name)
    eventListeners[name] = {}
    return { Add = function(fn) eventListeners[name][#eventListeners[name]+1] = fn end }
end
_G.Events = {
    OnClientCommand = makeEvent("OnClientCommand"),
    OnServerCommand = makeEvent("OnServerCommand"),
    OnTick = makeEvent("OnTick"),
    OnTickEvenPaused = makeEvent("OnTickEvenPaused"),
    OnDisconnect = makeEvent("OnDisconnect"),
    OnMainMenuEnter = makeEvent("OnMainMenuEnter"),
}

-- Virtual filesystem for AssetServer / AssetClient
local vfs = {}
local function makeValidPng(w, h, payloadByte, payloadLen)
    local function be32(n)
        return string.char(math.floor(n/16777216)%256, math.floor(n/65536)%256, math.floor(n/256)%256, n%256)
    end
    local hdr = string.char(137,80,78,71,13,10,26,10) .. be32(13) .. "IHDR" .. be32(w) .. be32(h)
        .. string.char(8,6,0,0,0,0,0,0,0)
    local iend = string.char(0,0,0,0,73,69,78,68,174,66,96,130)
    return hdr .. string.rep(string.char(payloadByte or 65), payloadLen or 14000) .. iend
end

_G.getFileInput = function(path)
    local content = vfs[path]
    if not content then return nil end
    local pos = 1
    return {
        available = function() return #content - pos + 1 end,
        readInt = function()
            if pos + 3 > #content then error("EOF") end
            local b1,b2,b3,b4 = string.byte(content, pos, pos+3)
            pos = pos + 4
            local v = ((b1*256+b2)*256+b3)*256+b4
            if v >= 2147483648 then v = v - 4294967296 end
            return v
        end,
        read = function()
            if pos > #content then return -1 end
            local b = string.byte(content, pos)
            pos = pos + 1
            return b
        end,
        close = function() end,
    }
end
_G.getFileOutput = function(path)
    local buf = {}
    return {
        writeBytes = function(_, s) buf[#buf+1] = s end,
        write = function(_, b) buf[#buf+1] = string.char(b % 256) end,
        close = function() vfs[path] = table.concat(buf) end,
    }
end
_G.getFileWriter = function(path)
    local buf = {}
    return {
        write = function(_, s) buf[#buf+1] = s end,
        close = function() vfs[path] = table.concat(buf) end,
    }
end
_G.getFileReader = function(path)
    local content = vfs[path]
    if not content then return nil end
    local lines = {}
    for line in (content .. "\n"):gmatch("([^\n]*)\n") do lines[#lines+1] = line end
    local i = 0
    return {
        readLine = function()
            i = i + 1
            if i > #lines or (i == #lines and lines[i] == "") then return nil end
            return lines[i]
        end,
        close = function() end,
    }
end
local textureLoadCount = 0
local failNewTextureReads = 0
local allowedOldPath = nil
_G.getTexture = function(path)
    textureLoadCount = textureLoadCount + 1
    if failNewTextureReads > 0 and path ~= allowedOldPath then
        failNewTextureReads = failNewTextureReads - 1
        return nil
    end
    return { path = path }
end
local mockPlayer = { getUsername = function() return "tester" end }
_G.getSpecificPlayer = function(idx) return idx == 0 and mockPlayer or nil end

-- ============================================================================
-- TEST 1: MACE_Core pure Lua UTC date & cross-midnight effectInHours (no os.date!)
-- ============================================================================
local Core = require "MewrenActivity/Events/MACE_Core"
check(Core.formatLocalTime(0, 0) == "1970-01-01 00:00", "epoch UTC")
check(Core.formatLocalTime(1795881600, 480) == "2026-11-29 00:00", "2026-11-29 UTC+8")
check(Core.formatLocalTime(1709164800, 0) == "2024-02-29 00:00", "leap day 2024-02-29")
check(Core.claimKey({ claim = { mode = "MONTHLY" } }, nil, "acc1", 1795881600) == "account:acc1:MONTHLY:2026:11", "MONTHLY claimKey without os.date")

-- Normal dailyHours 20:00-20:30 (1200..1230)
local normalEffect = { utcOffsetMinutes = 480, dailyHours = { startMinute = 1200, endMinute = 1230 } }
check(Core.effectInHours(normalEffect, 1795881600 + 19*3600 + 59*60) == false, "before normal window")
check(Core.effectInHours(normalEffect, 1795881600 + 20*3600) == true, "inside normal window")
check(Core.effectInHours(normalEffect, 1795881600 + 20*3600 + 30*60) == false, "at end of normal window")

-- Cross-midnight dailyHours 23:00-01:30 (1380..90)
local nightEffect = { utcOffsetMinutes = 480, dailyHours = { startMinute = 1380, endMinute = 90 } }
check(Core.effectInHours(nightEffect, 1795881600 + 22*3600 + 59*60) == false, "before night window")
check(Core.effectInHours(nightEffect, 1795881600 + 23*3600 + 15*60) == true, "late night inside window")
check(Core.effectInHours(nightEffect, 1795881600 + 0*3600 + 45*60) == true, "post-midnight inside window")
check(Core.effectInHours(nightEffect, 1795881600 + 1*3600 + 30*60) == false, "after post-midnight end")

-- ============================================================================
-- TEST 2: AssetServer + AssetClient full loopback, fast encode, error reply,
--         hot-reload invalidation, and texture cache hit
-- ============================================================================
local AssetCore = require "MewrenAssets/AssetCore"
local AssetServer = require "MewrenAssets/AssetServer"
local AssetClient = require "MewrenAssets/AssetClient"

-- Path traversal rejection
check(AssetCore.key("activity", "../secret.png") == nil, "reject path traversal")
check(AssetCore.key("activity", "bad/file.png") == nil, "reject slash")
check(AssetCore.key("activity", "evil.lua") == nil, "reject non-png")
check(AssetCore.key("activity", "good_banner.png") == "activity/good_banner.png", "accept valid png")

-- 2a. Disallowed key gets immediate error reply (no 120s deadlock)
AssetServer.setReferences("activities", "activity", { "poster_a.png" })
AssetClient.lookup("activity", "not_allowed.png")
nowMs = nowMs + 200
AssetClient.tick()
local disallowedRef = AssetClient.refs["activity/not_allowed.png"]
check(disallowedRef.asked == nil and disallowedRef.retry ~= nil, "disallowed key clears asked and backs off immediately")

-- 2b. Full transfer of poster_a.png
local pngV1 = makeValidPng(1200, 597, 65)
vfs["MewrenActivityCenter/activities/images/poster_a.png"] = pngV1
AssetClient.lookup("activity", "poster_a.png")
for step = 1, 30 do
    nowMs = nowMs + 200
    AssetClient.tick()
    AssetServer.tick()
end
local tex1 = AssetClient.texture("activity", "poster_a.png")
check(tex1 ~= nil, "poster_a.png transferred and loaded")
local loadCountBefore = textureLoadCount
local tex1Again = AssetClient.texture("activity", "poster_a.png")
check(tex1Again == tex1 and textureLoadCount == loadCountBefore, "texture() hits in-memory cache without re-calling getTexture")

-- 2c. Hot-reload same-name PNG replacement via invalidateScope WITHOUT waiting 60s TTL!
local hashV1 = AssetClient.refs["activity/poster_a.png"].hash
local pngV2 = makeValidPng(1200, 597, 66, 18500)
vfs["MewrenActivityCenter/activities/images/poster_a.png"] = pngV2
local tBeforeHotReload = nowMs
AssetServer.invalidateScope("activity")
check(AssetServer.entries["activity/poster_a.png"] == nil, "invalidateScope clears server entry immediately")
-- Simulate getTexture() temporarily returning nil for the first 3 reads of the new PNG!
allowedOldPath = tex1.path
failNewTextureReads = 3
-- Keep showing old texture on EVERY SINGLE TICK with zero flicker until new hash is readable and atomically swaps in
local sawSwap = false
local agedDuringFallback = false
for step = 1, 30 do
    nowMs = nowMs + 200
    AssetClient.tick()
    AssetServer.tick()
    -- Once new hash has arrived (ref.hash ~= hashV1) while still falling back to hashV1,
    -- age old disk entry past 60s so hit() MUST execute remember() during fallback!
    local refA = AssetClient.refs["activity/poster_a.png"]
    if refA and refA.hash and refA.hash ~= hashV1 and not AssetClient.ready[refA.hash] then
        AssetClient.disk[hashV1].used = nowMs - 65000
        agedDuringFallback = (agedDuringFallback or 0) + 1
    end
    local curTex = AssetClient.texture("activity", "poster_a.png")
    check(curTex ~= nil, "zero blank frame during hot-reload tick " .. tostring(step))
    check(AssetClient.disk[hashV1].bytes == #pngV1, "old disk byte size intact on fallback tick " .. tostring(step))
    if curTex.path ~= tex1.path then sawSwap = true end
end
check((agedDuringFallback or 0) >= 2, "exercised repeated >60s disk refreshes while displaying old hash after new hash arrived")
check(sawSwap, "texture atomically swapped to new hash during hot-reload")
check(nowMs - tBeforeHotReload < AssetCore.TTL, "hot-reload completed well before 60s TTL")
local tex2 = AssetClient.texture("activity", "poster_a.png")
check(tex2 ~= nil and tex2.path ~= tex1.path, "replaced same-name PNG immediately downloads new hash & new texture")
check(AssetClient.disk[hashV1].bytes == #pngV1, "old disk entry retains its own byte size during/after hot-reload")
check(AssetClient.disk[AssetClient.refs["activity/poster_a.png"].hash].bytes == #pngV2, "new disk entry records new byte size")

-- 2c-2. Transient unreadable PNG during reload keeps old image visible and recovers within ~6s once file is back
vfs["MewrenActivityCenter/activities/images/poster_a.png"] = nil -- simulate half-copied / temporarily missing file
AssetServer.invalidateScope("activity")
for step = 1, 5 do
    nowMs = nowMs + 200
    AssetClient.tick()
    AssetServer.tick()
    check(AssetClient.texture("activity", "poster_a.png") == tex2, "transient read error keeps previous texture visible")
end
local pngV3 = makeValidPng(1200, 597, 67, 16000)
vfs["MewrenActivityCenter/activities/images/poster_a.png"] = pngV3
local tRecoverStart = nowMs
local recovered = false
for step = 1, 45 do
    nowMs = nowMs + 200
    AssetClient.tick()
    AssetServer.tick()
    local cur = AssetClient.texture("activity", "poster_a.png")
    check(cur ~= nil, "zero blank frame during transient recovery tick " .. tostring(step))
    if cur.path ~= tex2.path then recovered = true; break end
end
check(recovered and (nowMs - tRecoverStart) < 12000, "recovered to pngV3 quickly (<12s) without waiting 60s TTL")

-- 2c-3. Half-written PNG (valid header+IHDR, missing IEND trailer) uses short 5s retry, not 60s TTL
local tex3 = AssetClient.texture("activity", "poster_a.png")
local fullPngV4 = makeValidPng(1200, 597, 68, 15000)
vfs["MewrenActivityCenter/activities/images/poster_a.png"] = fullPngV4:sub(1, #fullPngV4 - 12) -- truncated before IEND
AssetServer.invalidateScope("activity")
for step = 1, 8 do
    nowMs = nowMs + 200
    AssetClient.tick()
    AssetServer.tick()
    check(AssetClient.texture("activity", "poster_a.png") == tex3, "half-written PNG keeps previous texture visible")
end
vfs["MewrenActivityCenter/activities/images/poster_a.png"] = fullPngV4 -- copy finishes with IEND
local tHalfStart = nowMs
local halfRecovered = false
for step = 1, 50 do
    nowMs = nowMs + 200
    AssetClient.tick()
    AssetServer.tick()
    local cur = AssetClient.texture("activity", "poster_a.png")
    check(cur ~= nil, "zero blank frame during half-written PNG recovery")
    if cur.path ~= tex3.path then halfRecovered = true; break end
end
check(halfRecovered and (nowMs - tHalfStart) < 12000, "half-written PNG recovers to complete PNG within 12s")

-- 2c-4. Removing 3 in-flight downloads frees all 3 pending slots immediately for a 4th valid image
vfs["MewrenActivityCenter/activities/images/inflight_1.png"] = makeValidPng(1200, 597, 70, 60000)
vfs["MewrenActivityCenter/activities/images/inflight_2.png"] = makeValidPng(1200, 597, 71, 60000)
vfs["MewrenActivityCenter/activities/images/inflight_3.png"] = makeValidPng(1200, 597, 79, 60000)
vfs["MewrenActivityCenter/activities/images/valid_3.png"] = makeValidPng(1200, 597, 72, 14000)
AssetServer.setReferences("activities", "activity", { "poster_a.png", "inflight_1.png", "inflight_2.png", "inflight_3.png", "valid_3.png" })
AssetClient.lookup("activity", "inflight_1.png")
AssetClient.lookup("activity", "inflight_2.png")
AssetClient.lookup("activity", "inflight_3.png")
local pendingCount = 0
for step = 1, 30 do
    nowMs = nowMs + 60
    AssetClient.tick()
    AssetServer.tick()
    pendingCount = 0
    for _ in pairs(AssetClient.pending) do pendingCount = pendingCount + 1 end
    if pendingCount == 3 then break end
end
check(pendingCount == 3, "all 3 download slots occupied by inflight_1..3")
AssetServer.setReferences("activities", "activity", { "poster_a.png", "valid_3.png" })
AssetServer.invalidateScope("activity")
AssetClient.lookup("activity", "valid_3.png")
local tSlotStart = nowMs
local texValid3 = nil
for step = 1, 45 do
    nowMs = nowMs + 100
    AssetClient.tick()
    AssetServer.tick()
    texValid3 = AssetClient.texture("activity", "valid_3.png")
    if texValid3 then break end
end
check(texValid3 ~= nil and (nowMs - tSlotStart) < 12000, "removed in-flight downloads freed slots so valid_3 finished in <12s")

-- 2c-5. Removing 2 images that are ALREADY queued for disk write (C.queue) frees queue & slots immediately
vfs["MewrenActivityCenter/activities/images/queued_1.png"] = makeValidPng(1200, 597, 73, 120000)
vfs["MewrenActivityCenter/activities/images/queued_2.png"] = makeValidPng(1200, 597, 74, 120000)
vfs["MewrenActivityCenter/activities/images/valid_4.png"] = makeValidPng(1200, 597, 75, 14000)
AssetServer.setReferences("activities", "activity", { "poster_a.png", "queued_1.png", "queued_2.png", "valid_4.png" })
AssetClient.lookup("activity", "queued_1.png")
AssetClient.lookup("activity", "queued_2.png")
local bothQueued = false
for step = 1, 80 do
    nowMs = nowMs + 60
    AssetClient.tick()
    AssetServer.tick()
    if #AssetClient.queue == 2 then bothQueued = true; break end
end
check(bothQueued, "both queued_1 and queued_2 entered C.queue")
AssetServer.setReferences("activities", "activity", { "poster_a.png", "valid_4.png" })
AssetServer.invalidateScope("activity")
AssetClient.lookup("activity", "valid_4.png")
local tQueueStart = nowMs
local texValid4 = nil
for step = 1, 45 do
    nowMs = nowMs + 100
    AssetClient.tick()
    AssetServer.tick()
    texValid4 = AssetClient.texture("activity", "valid_4.png")
    if texValid4 then break end
end
check(texValid4 ~= nil and (nowMs - tQueueStart) < 12000, "removed queued write jobs freed queue & slots so valid_4 finished in <12s")

-- 2c-6. Staying idle for 10+ minutes NEVER evicts client refs or server hot entries
local texBeforeIdle = AssetClient.texture("activity", "poster_a.png")
check(texBeforeIdle ~= nil, "poster_a ready before 10-minute idle")
nowMs = nowMs + 650000 -- > 10 minutes idle
AssetClient.tick()
AssetServer.tick()
check(AssetClient.refs["activity/poster_a.png"] ~= nil, "client ref survives >10min idle without vanishing")
check(AssetClient.texture("activity", "poster_a.png") == texBeforeIdle, "texture stays immediately available after >10min idle")
check(AssetServer.entries["activity/poster_a.png"] ~= nil, "server hot cache entry survives >10min idle while still referenced")

-- 2c-7. Disconnect + reconnect renders cached image on frame 1 from persisted refs file with ZERO network wait
AssetClient.reset()
check(next(AssetClient.refs) == nil and next(AssetClient.textures) == nil, "reset clears in-memory refs and texture cache")
local instantTex = AssetClient.texture("activity", "poster_a.png")
check(instantTex ~= nil and instantTex.path == texBeforeIdle.path, "after reconnect, cached image renders on frame 1 from persisted refs before any network tick")

-- 2c-8. cleanDisk protects currently active C.refs hashes even when >30 days old / >128MB, while deleting unreferenced stale hashes
local activeHash = AssetClient.refs["activity/poster_a.png"].hash
local staleHash = "deadbeefcafebabe"
AssetClient.disk[staleHash] = { bytes = 140 * 1024 * 1024, used = 1 }
AssetClient.disk[activeHash].used = 1
nowMs = nowMs + 35 * 86400000 -- 35 days later
AssetClient.tick()
check(AssetClient.disk[activeHash] ~= nil, "cleanDisk protects active referenced hash beyond 30 days & 128MB")
check(AssetClient.disk[staleHash] == nil, "cleanDisk evicts unreferenced stale hash")

-- 2c-9. Disconnect mid hot-reload (new hash announced via info, NOT downloaded yet) persists old displayHash so reconnect still renders frame 1
local texBeforeMidReload = AssetClient.texture("activity", "poster_a.png")
local oldHashMid = AssetClient.refs["activity/poster_a.png"].hash
local pngV5 = makeValidPng(1200, 597, 81, 40000)
vfs["MewrenActivityCenter/activities/images/poster_a.png"] = pngV5
AssetServer.invalidateScope("activity")
local sawNewInfoNotReady = false
for step = 1, 20 do
    nowMs = nowMs + 60
    AssetClient.tick()
    AssetServer.tick()
    local ref = AssetClient.refs["activity/poster_a.png"]
    if ref and ref.hash and ref.hash ~= oldHashMid and not AssetClient.ready[ref.hash] then
        sawNewInfoNotReady = true
        break
    end
end
check(sawNewInfoNotReady, "captured mid-reload window where new hash arrived but is not yet cached on disk")
AssetClient.reset() -- disconnect mid-download
local texAfterMidDisconnect = AssetClient.texture("activity", "poster_a.png")
check(texAfterMidDisconnect ~= nil and texAfterMidDisconnect.path == texBeforeMidReload.path,
    "disconnecting mid hot-reload persists old cached displayHash so reconnect renders immediately on frame 1")

-- 2c-10. Cross-server isolation: different server IP/port uses separate refs_<scope>.txt
local savedIsClient, savedIP, savedPort = _G.isClient, _G.getServerIP, _G.getServerPort
_G.isClient = function() return true end
_G.getServerIP = function() return "1.2.3.4" end
_G.getServerPort = function() return 16261 end
AssetClient.reset()
AssetClient.refs["activity/poster_a.png"] = { hash = oldHashMid, bytes = AssetClient.disk[oldHashMid].bytes, displayHash = oldHashMid, displayBytes = AssetClient.disk[oldHashMid].bytes, used = nowMs }
AssetClient.diskDirty = true
AssetClient.reset() -- saves to Server A refs file
_G.getServerIP = function() return "5.6.7.8" end
_G.getServerPort = function() return 16261 end
AssetClient.reset()
local texOnServerB = AssetClient.texture("activity", "poster_a.png")
check(texOnServerB == nil, "Server B does not inherit Server A's same-name refs mapping")
_G.isClient, _G.getServerIP, _G.getServerPort = savedIsClient, savedIP, savedPort
AssetClient.reset()

-- 2c-11. Fair round-robin under 12 concurrent clients downloading multi-chunk PNG (not just describe)
local savedIsServer, savedSendServer = _G.isServer, _G.sendServerCommand
local partsPerClient = {}
_G.isServer = function() return true end
_G.sendServerCommand = function(p, mod, cmd, args)
    if cmd == "part" then
        local u = p:getUsername()
        partsPerClient[u] = (partsPerClient[u] or 0) + 1
    end
end
-- Ensure poster_a is encoded & cached on server first
vfs["MewrenActivityCenter/activities/images/poster_a.png"] = makeValidPng(1200, 597, 82, 40000)
AssetServer.invalidateScope("activity")
local warmP = { getUsername = function() return "warm_client" end }
AssetServer.request(warmP, "describe", { key = "activity/poster_a.png" })
for step = 1, 10 do nowMs = nowMs + 50; AssetServer.tick() end
local cachedHash = AssetServer.entries["activity/poster_a.png"].hash
check(cachedHash ~= nil, "server cached poster_a for 12-client fairness test")
AssetServer.clients = {}
for i = 1, 12 do
    local fakeP = { getUsername = function() return string.format("player_%02d", i) end }
    AssetServer.request(fakeP, "get", { key = "activity/poster_a.png", hash = cachedHash, from = 1 })
end
for step = 1, 12 do
    nowMs = nowMs + 50
    AssetServer.tick()
end
local minParts, maxParts = 9999, 0
for i = 1, 12 do
    local c = partsPerClient[string.format("player_%02d", i)] or 0
    if c < minParts then minParts = c end
    if c > maxParts then maxParts = c end
end
check(minParts >= 4 and (maxParts - minParts) <= 4,
    string.format("12 concurrent clients all received balanced chunk progress (min=%d, max=%d)", minParts, maxParts))
_G.isServer, _G.sendServerCommand = savedIsServer, savedSendServer
AssetServer.clients = {}

-- 2c-12. Prefetched-but-never-rendered image establishes displayHash, AND pruneScope retires removed activity refs for cleanDisk
vfs["MewrenActivityCenter/activities/images/prefetched_only.png"] = makeValidPng(1200, 597, 83, 18000)
AssetServer.setReferences("activities", "activity", { "poster_a.png", "prefetched_only.png" })
AssetClient.prefetch("activity", "prefetched_only.png")
for step = 1, 30 do
    nowMs = nowMs + 60
    AssetClient.tick()
    AssetServer.tick()
    local r = AssetClient.refs["activity/prefetched_only.png"]
    if r and r.displayHash then break end
end
local prefRef = AssetClient.refs["activity/prefetched_only.png"]
check(prefRef ~= nil and prefRef.displayHash == prefRef.hash and prefRef.displayHash ~= nil,
    "prefetched image establishes displayHash even without ever calling texture()")
-- A -> B -> C consecutive hot-reload where B finished in background without rendering, then C disconnects mid-download
local hashA = prefRef.hash
vfs["MewrenActivityCenter/activities/images/prefetched_only.png"] = makeValidPng(1200, 597, 84, 19000)
AssetServer.invalidateScope("activity")
AssetClient.prefetch("activity", "prefetched_only.png")
for step = 1, 30 do
    nowMs = nowMs + 60
    AssetClient.tick()
    AssetServer.tick()
    if prefRef.displayHash ~= hashA then break end
end
local hashB = prefRef.displayHash
check(hashB ~= nil and hashB ~= hashA, "consecutive hot-reload A->B updates displayHash to B even without rendering B")
local prefHash = hashB
AssetClient.pruneScope("activity", { "poster_a.png" })
check(AssetClient.refs["activity/prefetched_only.png"] == nil, "pruneScope removes retired activity ref")
AssetClient.disk[prefHash].used = 1
nowMs = nowMs + 35 * 86400000
AssetClient.tick()
check(AssetClient.disk[prefHash] == nil, "cleanDisk reclaims retired activity PNG after pruneScope")

-- 2c-13. Silent server (describe never replies) bounds background prefetch to 3 timeouts and stops
local savedIsClient2, savedSendClient = _G.isClient, _G.sendClientCommand
local describeCount = 0
_G.isClient = function() return true end
_G.sendClientCommand = function(p, mod, cmd, args)
    if cmd == "describe" and args and args.key == "activity/silent_timeout.png" then
        describeCount = describeCount + 1
    end
end
AssetClient.prefetch("activity", "silent_timeout.png")
for step = 1, 6 do
    AssetClient.tick()
    nowMs = nowMs + 16000
end
check(describeCount == 3 and AssetClient.refs["activity/silent_timeout.png"].prefetch == nil,
    string.format("describe timeout bounds background prefetch to 3 attempts (got %d)", describeCount))
_G.isClient, _G.sendClientCommand = savedIsClient2, savedSendClient

-- ============================================================================
-- TEST 3: MACE_Content validation (categoryLabel, timeText, cross-midnight dailyHours)
-- ============================================================================
local Content = require "MewrenActivity/Events/MACE_Content"
-- Stub MACE_ConfigFiles.readDescription
loadedMods["MewrenActivity/Events/MACE_ConfigFiles"] = {
    readDescription = function() return "Test description body" end
}
local prepared = Content.prepare({
    activities = {},
    campaigns = {},
    effects = {
        {
            id = "night_double",
            enabled = true,
            visible = true,
            title = { CN = "夜间双倍" },
            categoryLabel = "  夜间活动  ",
            timeText = { CN = "每日 23:00 - 01:30" },
            type = "ZOMBIE_KILL_MONEY_MULTIPLIER",
            multiplier = 2,
            utcOffsetMinutes = 480,
            startTime = "2026-01-01 00:00",
            endTime = "2099-12-31 23:59",
            dailyHours = { startMinute = 1380, endMinute = 90 },
            content = { CN = "test.txt" },
            images = { image = "a.png", listImage = "b.png", detailImage = "c.png", artOnly = true },
            carousel = { enabled = true, priority = 50 },
        }
    },
    notes = {
        {
            id = "empty_override",
            visible = true,
            title = "测试公告",
            categoryLabel = "   ",
            timeText = "",
            content = { CN = "test.txt" },
        }
    },
    plainTexts = {},
})
local byId = {}
for _, row in ipairs(prepared) do byId[row.id] = row end
check(byId.night_double.categoryLabel.CN == "夜间活动", "trimmed string categoryLabel")
check(byId.night_double.timeText == "每日 23:00 - 01:30", "table CN timeText supported")
check(byId.empty_override.categoryLabel == nil, "blank categoryLabel rejected to nil")
check(byId.empty_override.timeText == nil, "empty timeText rejected to nil so authoritative schedule is preserved")


-- ============================================================================
-- TEST 4: Production Core.effectDailyWindow clamping & outside_hours vs ended
-- ============================================================================
local baseDay = 1795881600 -- 2026-11-29 00:00 UTC+8
-- 4a. Cross-midnight 23:00-01:00 clamped by overall endAt = 23:10
local clamped = Core.effectDailyWindow({
    code = "active", utcOffsetMinutes = 480,
    startAt = baseDay, endAt = baseDay + 23*3600 + 10*60,
    dailyHours = { startMinute = 23*60, endMinute = 60 }
}, baseDay + 23*3600 + 5*60)
check(clamped.code == "active" and clamped.endAt == baseDay + 23*3600 + 10*60 and clamped.nextAt == nil,
    "cross-midnight effect endAt clamped to overall endAt (23:10) with nil nextAt")

-- 4b. Daily 20:00-20:30 valid through 2099, queried at 21:00 -> not_started (unified 3-state, NOT outside_hours or ended) + tomorrow nextAt
local recurring = Core.effectDailyWindow({
    code = "outside_hours", utcOffsetMinutes = 480,
    startAt = baseDay, endAt = baseDay + 10*86400,
    dailyHours = { startMinute = 20*60, endMinute = 20*60 + 30 }
}, baseDay + 21*3600)
check(recurring.code == "not_started" and recurring.nextAt == baseDay + 86400 + 20*3600,
    "recurring daily effect outside hours reports unified not_started with tomorrow's nextAt")

-- 4c. Daily 20:00-20:30 whose overall endAt is today 22:00, queried at 21:00 -> ended + nil nextAt
local finalDay = Core.effectDailyWindow({
    code = "outside_hours", utcOffsetMinutes = 480,
    startAt = baseDay, endAt = baseDay + 22*3600,
    dailyHours = { startMinute = 20*60, endMinute = 20*60 + 30 }
}, baseDay + 21*3600)
check(finalDay.code == "ended" and finalDay.nextAt == nil,
    "daily effect with no remaining windows before overall endAt reports ended")

-- 4d. Overall effect ends at 18:00 BEFORE daily 20:00-20:30 window -> ended, bounds stay [startAt, 18:00] (NOT 20:00..20:00!)
local earlyEnd = Core.effectDailyWindow({
    code = "outside_hours", utcOffsetMinutes = 480,
    startAt = baseDay, endAt = baseDay + 18*3600,
    dailyHours = { startMinute = 20*60, endMinute = 20*60 + 30 }
}, baseDay + 17*3600)
check(earlyEnd.code == "ended" and earlyEnd.startAt == baseDay and earlyEnd.endAt == baseDay + 18*3600 and earlyEnd.nextAt == nil,
    "effect ending before daily window starts retains real overall bounds [00:00, 18:00]")

-- ============================================================================
-- TEST 5: MACE_Client status handler does NOT re-call Assets.prefetch on same-revision periodic refreshes
-- ============================================================================
do
    local prefetchCalls = {}
    local pruneCalls = 0
    local origPrefetch, origPrune = AssetClient.prefetch, AssetClient.pruneScope
    AssetClient.prefetch = function(scope, name)
        prefetchCalls[#prefetchCalls + 1] = scope .. "/" .. tostring(name)
    end
    AssetClient.pruneScope = function(scope, names)
        pruneCalls = pruneCalls + 1
    end
    -- Stub UI/transport dependencies needed to load MACE_Client cleanly
    _G.ISPanel = { derive = function(self, name) return { new = function() return {} end } end }
    _G.MewrenActivityClient = { UITheme = { Colors = { Text = { r=1,g=1,b=1,a=1 } } } }
    local registeredHandler = nil
    loadedMods["MewrenActivity/MAC_Transport"] = {
        registerClient = function(mod, fn) registeredHandler = fn end,
        send = function() end,
        isLocal = function() return true end,
    }
    loadedMods["ISUI/ISPanel"] = _G.ISPanel
    loadedMods["MewrenActivity/Events/MACE_Layout"] = { palette = {} }
    loadedMods["MewrenActivity/Events/MACE_Model"] = { update = function() end, reset = function() end, rows = function() return {} end, pending = {} }
    loadedMods["MewrenActivity/Events/MACE_TextLayout"] = { segments = function() return {} end }
    loadedMods["MewrenNotice/MNC_RichDocument"] = {}
    loadedMods["MewrenNotice/MNC_ImageAdapter"] = {}
    loadedMods["MewrenActivity/MAC_Settings"] = { eventRefreshMilliseconds = function() return 15000 end }
    loadedMods["MewrenActivity/Mainline/MML_JournalStyle"] = {}
    dofile("src/modules/activity/client/MACE_Client.lua")
    check(type(registeredHandler) == "function", "MACE_Client registered status handler")
    -- 5a. Initial status (rev1) with catalog + banners -> triggers prefetch + prune
    registeredHandler("MewrenActivityEvents", "status", {
        revision = "rev1",
        banners = { intervalMs = 7000, slides = { { image = "hero.png" } } },
        catalog = { { id = "ev1", visible = true, images = { image = "hero.png", listImage = "thumb.png", detailImage = "detail.png" }, body = { CN = "hello" } } },
        activityStates = {},
        readVersions = {},
    })
    check(#prefetchCalls == 4 and pruneCalls == 1, "initial status (rev1) prefetches slide + row.images.* and prunes once")
    -- 5b. Routine periodic status (same rev1, banners still sent unconditionally by server, catalog=nil) -> MUST NOT re-prefetch!
    registeredHandler("MewrenActivityEvents", "status", {
        revision = "rev1",
        banners = { intervalMs = 7000, slides = { { image = "hero.png" } } },
        catalog = nil,
        activityStates = {},
        readVersions = {},
    })
    check(#prefetchCalls == 4 and pruneCalls == 1, "periodic status with same revision + banners does NOT re-call Assets.prefetch")
    -- 5c. Config reload (rev2) -> triggers prefetch + prune again
    registeredHandler("MewrenActivityEvents", "status", {
        revision = "rev2",
        banners = { intervalMs = 7000, slides = { { image = "hero2.png" } } },
        catalog = { { id = "ev1", visible = true, images = { image = "hero2.png" }, body = { CN = "updated" } } },
        activityStates = {},
        readVersions = {},
    })
    check(#prefetchCalls == 6 and pruneCalls == 2, "new revision (rev2) triggers fresh prefetch and prune")
    AssetClient.prefetch, AssetClient.pruneScope = origPrefetch, origPrune
end

_G.os = savedOs
print(string.format("PASS test_activity_refactor_behavior (%d assertions)", passed))
