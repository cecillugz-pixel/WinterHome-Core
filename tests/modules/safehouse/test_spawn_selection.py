"""Behavioral regression for B42.22.2 respawn selection (engine-patched and vanilla Lua modes)."""
import ctypes
import ctypes.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPAWN_LUA = ROOT / "src/modules/safehouse/client/Spawn.lua"
SHARED_LUA = ROOT / "src/modules/safehouse/shared/Shared.lua"
LOC_LUA = ROOT / "src/modules/safehouse/shared/Localization.lua"

# Always verify key structural invariants even if Lua C library is absent.
code = SPAWN_LUA.read_text(encoding="utf-8")
assert "SafehouseAllowRespawn" in code
assert "whCanRespawn" in code
assert "sendSafehouseChangeRespawn" in code
assert "CoopMapSpawnSelect" in code
assert "WHSH:area:" in code
assert "WHSH:death" in code
assert "next(" not in code, "B42 Kahlua has no global next()"

LUA_BEHAVIOR_TEST = r"""
-- Enforce B42.22.2 Kahlua constraint: no global next().
next = nil

local function list(items)
    local l = { values = items or {} }
    function l:size() return #self.values end
    function l:get(i) return self.values[i + 1] end
    function l:contains(v)
        for _, x in ipairs(self.values) do if x == v then return true end end
        return false
    end
    function l:add(v) self.values[#self.values + 1] = v end
    function l:remove(v)
        for i, x in ipairs(self.values) do
            if x == v then table.remove(self.values, i); return end
        end
    end
    return l
end

local function makeHouse(x, y, w, h, owner, title, members, respawners)
    local o = {
        x = x, y = y, w = w, h = h, owner = owner, title = title or (owner .. " House"),
        players = list(members or { owner }),
        respawn = list(respawners or {}),
    }
    function o:getX() return self.x end
    function o:getY() return self.y end
    function o:getW() return self.w end
    function o:getH() return self.h end
    function o:getOwner() return self.owner end
    function o:getTitle() return self.title end
    function o:getPlayers() return self.players end
    function o:isRespawnInSafehouse(u) return self.respawn:contains(u) end
    function o:setRespawnInSafehouse(b, u)
        if b then
            if not self.respawn:contains(u) then self.respawn:add(u) end
        else
            self.respawn:remove(u)
        end
    end
    return o
end

local events = {}
Events = setmetatable({}, {
    __index = function(t, k)
        local ev = {
            Add = function(fn)
                events[k] = events[k] or {}
                events[k][#events[k] + 1] = fn
            end
        }
        rawset(t, k, ev)
        return ev
    end
})
local function fireEvent(name, ...)
    for _, fn in ipairs(events[name] or {}) do fn(...) end
end

local state = {
    user = "8号",
    engineVer = 0,
    allowRespawn = true,
    respawnWithSelf = true,
    spawnPoint = "0,0,0",
    houses = list({}),
    deaths = {},
    policyAllowRespawn = {},
    player0 = nil,
    selectedRegionStr = "",
    respawnPackets = {},
}

function isServer() return false end
function isClient() return true end
function getClientUsername() return state.user end
function getCore() return { isChallenge = function() return false end } end
function getSpecificPlayer(i) return i == 0 and state.player0 or nil end
function getTextOrNull(k, a) return a and (k .. ":" .. tostring(a)) or k end
function getText(k, a) return getTextOrNull(k, a) end
function setSpawnRegion(v) state.selectedRegionStr = v end
function sendSafehouseChangeRespawn(h, user, doAdd)
    state.respawnPackets[#state.respawnPackets + 1] = { house = h, user = user, value = doAdd }
    -- Simulate server applying SafehouseChangeRespawnPacket in FIFO order before CreatePlayerPacket
    h:setRespawnInSafehouse(doAdd, user)
end
function getServerOptions()
    return {
        getBoolean = function(_, k)
            if k == "SafehouseAllowRespawn" then return state.allowRespawn end
            if k == "PlayerRespawnWithSelf" then return state.respawnWithSelf end
            return false
        end,
        getOption = function(_, k)
            if k == "SpawnPoint" then return state.spawnPoint end
            return ""
        end
    }
end

SafeHouse = {
    getSafehouseList = function() return state.houses end,
    hasSafehouse = function(u)
        for i = 0, state.houses:size() - 1 do
            local h = state.houses:get(i)
            if h:getOwner() == u or h:getPlayers():contains(u) then return h end
        end
        return nil
    end,
    whVersion = function() return state.engineVer end,
    whGetDeath = function(u) return state.deaths[u] or "" end,
    whClearDeath = function(u) state.deaths[u] = nil end,
    whCanRespawn = function(u, x, y, w, hh)
        if not state.allowRespawn then return false end
        for i = 0, state.houses:size() - 1 do
            local h = state.houses:get(i)
            if h:getX() == x and h:getY() == y and h:getW() == w and h:getH() == hh then
                local isOwner = h:getOwner() == u
                if not isOwner and not h:getPlayers():contains(u) then return false end
                if not h:isRespawnInSafehouse(u) then return false end
                if isOwner then return true end
                return state.policyAllowRespawn[h] ~= false
            end
        end
        return false
    end,
}

-- Simulate exact B42.22.2 CreatePlayerPacket.processServer() (both vanilla and EnginePatch v2)
local function simulateServerCreatePlayer(username, regionName, deadPlayerCoords)
    local x, y, z = 0, 0, 0
    if regionName and regionName:sub(1, 10) == "WithPlayer" and #regionName > 10 then
        if state.respawnWithSelf and deadPlayerCoords then
            x, y, z = deadPlayerCoords.x, deadPlayerCoords.y, deadPlayerCoords.z
        end
    elseif state.spawnPoint ~= "" and state.spawnPoint ~= "0,0,0" then
        local a, b, c = state.spawnPoint:match("^(%d+),(%d+),(%d+)$")
        x, y, z = tonumber(a), tonumber(b), tonumber(c)
    elseif regionName == "Muldraugh, KY" then
        x, y, z = 10600, 9900, 0
    elseif regionName == "Riverside, KY" then
        x, y, z = 6300, 5300, 0
    end
    if x == 0 and y == 0 then
        x, y, z = 8100, 11500, 0 -- random fallback
    end

    if state.engineVer == 0 then
        -- Exact vanilla B42.22.2 CreatePlayerPacket lines 650-683!
        if state.allowRespawn then
            local safe = SafeHouse.hasSafehouse(username)
            if safe and safe:isRespawnInSafehouse(username) then
                x = safe:getX() + math.floor(safe:getH() / 2)
                y = safe:getY() + math.floor(safe:getW() / 2)
                z = 0
            end
        end
        return x, y, z
    else
        -- EnginePatch v2 HousingBridge.resolve()
        if regionName and regionName:sub(1, 10) == "WithPlayer" then
            if deadPlayerCoords and state.respawnWithSelf then
                state.deaths[username] = nil
                return x, y, z
            elseif state.respawnWithSelf and state.deaths[username] then
                local dx, dy, dz = state.deaths[username]:match("^(-?%d+),(-?%d+),(-?%d+)$")
                state.deaths[username] = nil
                return tonumber(dx), tonumber(dy), tonumber(dz)
            end
        elseif regionName == "WHSH:death" then
            if state.respawnWithSelf and state.deaths[username] then
                local dx, dy, dz = state.deaths[username]:match("^(-?%d+),(-?%d+),(-?%d+)$")
                state.deaths[username] = nil
                return tonumber(dx), tonumber(dy), tonumber(dz)
            end
        elseif regionName and regionName:sub(1, 10) == "WHSH:area:" then
            local hx, hy, hw, hh = regionName:sub(11):match("^(-?%d+):(-?%d+):(%d+):(%d+)$")
            state.deaths[username] = nil
            if hx and SafeHouse.whCanRespawn(username, tonumber(hx), tonumber(hy), tonumber(hw), tonumber(hh)) then
                return tonumber(hx) + math.floor(tonumber(hw) / 2), tonumber(hy) + math.floor(tonumber(hh) / 2), 0
            end
        else
            state.deaths[username] = nil
        end
        return x, y, z
    end
end

SpawnRegionMgr = {
    getSpawnRegions = function()
        return {
            { name = "Muldraugh, KY", points = { unemployed = { { posX = 10600, posY = 9900, posZ = 0 } } } },
            { name = "Riverside, KY", points = { unemployed = { { posX = 6300, posY = 5300, posZ = 0 } } } },
        }
    end
}

MapSpawnSelect = {}
function MapSpawnSelect:getFixedSpawnRegion()
    if state.spawnPoint ~= "" and state.spawnPoint ~= "0,0,0" then
        return { { name = "FixedSpawn", points = { unemployed = { { posX = 5000, posY = 5000, posZ = 0 } } } } }
    end
    return nil
end
function MapSpawnSelect:getSafehouseSpawnRegion()
    if not state.allowRespawn then return nil end
    local safe = SafeHouse.hasSafehouse(state.user)
    if safe and safe:isRespawnInSafehouse(state.user) then
        return { { name = safe:getTitle(), points = { unemployed = { { posX = safe:getX(), posY = safe:getY(), posZ = 0 } } } } }
    end
    return nil
end
function MapSpawnSelect:getSpawnRegions()
    return self:getSafehouseSpawnRegion() or SpawnRegionMgr.getSpawnRegions()
end
function MapSpawnSelect:clickNext()
    if self.selectedRegion then
        setSpawnRegion(self.selectedRegion.name)
    end
end
function MapSpawnSelect:useDefaultSpawnRegion()
    local r = self:getSpawnRegions()[1]
    self.selectedRegion = r
    return r
end

CoopMapSpawnSelect = setmetatable({ Type = "CoopMapSpawnSelect" }, { __index = MapSpawnSelect })
function CoopMapSpawnSelect:clickNext()
    if self.selectedRegion then
        setSpawnRegion(self.selectedRegion.key or self.selectedRegion.name)
    end
end
function CoopMapSpawnSelect:fillList()
    local rows = self:getSpawnRegions()
    if state.respawnWithSelf then
        rows[#rows + 1] = { name = "Respawn With Player 1", key = "WithPlayer1" }
    end
    self.rows = rows
    return rows
end

package.loaded["MewrenTrading/settings"] = true
package.loaded["OptionScreens/MapSpawnSelect"] = true
package.loaded["OptionScreens/CoopMapSpawnSelect"] = true
YeseMarket = { Const = {} }

assert(loadfile(SHARED_PATH))()
package.loaded["MewrenSafehouse/Shared"] = MewrenSafehouse
package.loaded["MewrenSafehouse/Localization"] = assert(loadfile(LOC_PATH))()
assert(loadfile(SPAWN_PATH))()

-- ============================================================================
-- SCENARIO GROUP 1: UNPATCHED VANILLA B42.22.2 (S.engine() == false)
-- ============================================================================
state.engineVer = 0
local ownHouse = makeHouse(3500, 10900, 40, 20, "8号", "柳溪安全屋", { "8号" }, { "8号" })
local joinedHouse = makeHouse(7366, 8265, 88, 84, "Friend", "朋友安全屋", { "Friend", "8号", "6号" }, { "8号", "6号" })
state.houses = list({ ownHouse, joinedHouse })
state.user = "8号"
state.player0 = { getUsername = function() return "8号" end, isDead = function() return true end }

-- 1A: Choosing WithPlayer1 (death point) MUST NOT be hijacked to ownHouse or joinedHouse!
local coop = setmetatable({ Type = "CoopMapSpawnSelect" }, { __index = CoopMapSpawnSelect })
local rows = coop:fillList()
local withPlayerRow
for _, r in ipairs(rows) do if r.key == "WithPlayer1" then withPlayerRow = r end end
assert(withPlayerRow, "CoopMapSpawnSelect must offer WithPlayer1")
coop.selectedRegion = withPlayerRow
coop:clickNext()
assert(state.selectedRegionStr == "WithPlayer1", "must transmit WithPlayer1")
assert(not ownHouse:isRespawnInSafehouse("8号"), "ownHouse respawn flag must be cleared before CreatePlayerPacket")
assert(not joinedHouse:isRespawnInSafehouse("8号"), "joinedHouse respawn flag must be cleared before CreatePlayerPacket")
assert(joinedHouse:isRespawnInSafehouse("6号"), "same-SteamID alt character 6号 must remain untouched!")
local sx, sy, sz = simulateServerCreatePlayer("8号", state.selectedRegionStr, { x = 12345, y = 6789, z = 1 })
assert(sx == 12345 and sy == 6789 and sz == 1, "vanilla server MUST spawn at exact death point, got " .. sx .. "," .. sy .. "," .. sz)

-- 1B: After player spawns alive, OnCreatePlayer restores opt-in preferences for next death!
state.player0 = { getUsername = function() return "8号" end, isDead = function() return false end }
fireEvent("OnCreatePlayer", 0, state.player0)
assert(ownHouse:isRespawnInSafehouse("8号"), "ownHouse respawn preference must be restored after spawn")
assert(joinedHouse:isRespawnInSafehouse("8号"), "joinedHouse respawn preference must be restored after spawn")

-- 1C: Navigating Back from character creation to MapSpawnSelect restores safehouse choice!
state.player0 = { getUsername = function() return "8号" end, isDead = function() return true end }
coop.selectedRegion = rows[1] -- Muldraugh, KY (town)
coop:clickNext()
assert(not ownHouse:isRespawnInSafehouse("8号"), "town choice clears vanilla override")
local tx, ty, tz = simulateServerCreatePlayer("8号", state.selectedRegionStr, { x = 12345, y = 6789, z = 1 })
assert(tx == 10600 and ty == 9900 and tz == 0, "vanilla server MUST spawn in Muldraugh, got " .. tx .. "," .. ty)
-- Simulate clicking Back before finishing spawn: getSpawnRegions() restores preference
local backRows = coop:fillList()
assert(ownHouse:isRespawnInSafehouse("8号"), "going back to spawn menu must restore safehouse option")
local shRow
for _, r in ipairs(backRows) do if r._whVanillaSafehouse then shRow = r end end
assert(shRow, "safehouse option must still be selectable after going back")
coop.selectedRegion = shRow
coop:clickNext()
assert(ownHouse:isRespawnInSafehouse("8号"), "choosing safehouse must keep respawn enabled")

-- ============================================================================
-- SCENARIO GROUP 2: ENGINE PATCH v2 (S.engine() == true)
-- ============================================================================
state.engineVer = 2
state.user = "8号"
state.deaths["8号"] = "4100,11200,-1"
state.deaths["6号"] = "7446,8328,0"
ownHouse:setRespawnInSafehouse(true, "8号")
joinedHouse:setRespawnInSafehouse(true, "8号")

-- 2A: In-session CoopMapSpawnSelect lists towns + ownHouse + joinedHouse + single WithPlayer1 (NO duplicate WHSH:death!)
state.player0 = { getUsername = function() return "8号" end, isDead = function() return true end }
local erows = coop:fillList()
local deathCount, ownRow, joinRow, townRow = 0, nil, nil, nil
for _, r in ipairs(erows) do
    if r.key == "WithPlayer1" or r.key == "WHSH:death" then deathCount = deathCount + 1 end
    if r.key == "WHSH:area:3500:10900:40:20" then ownRow = r end
    if r.key == "WHSH:area:7366:8265:88:84" then joinRow = r end
    if r.name == "Riverside, KY" then townRow = r end
end
assert(deathCount == 1, "CoopMapSpawnSelect must have exactly ONE death option, got " .. deathCount)
assert(ownRow and joinRow and townRow, "must expose own house, joined house, and ordinary towns")

-- 2B: Choose joinedHouse specifically -> spawns in joinedHouse center (correct W/H, not ownHouse!)
coop.selectedRegion = joinRow
coop:clickNext()
assert(state.selectedRegionStr == "WHSH:area:7366:8265:88:84")
local jx, jy, jz = simulateServerCreatePlayer("8号", state.selectedRegionStr, { x = 4100, y = 11200, z = -1 })
assert(jx == 7366 + 44 and jy == 8265 + 42 and jz == 0, "must spawn in joinedHouse center")
assert(state.deaths["8号"] == nil, "consumed death must be cleared after respawn")
assert(state.deaths["6号"] == "7446,8328,0", "6号 death must NOT be affected by 8号 respawn")

-- 2C: Next death: switch from WHSH:area back to town -> stale WHSH key MUST be overwritten!
state.deaths["8号"] = "9000,9000,0"
coop.selectedRegion = townRow
coop:clickNext()
assert(state.selectedRegionStr == "Riverside, KY", "town selection must overwrite stale WHSH:area key!")
local rx, ry, rz = simulateServerCreatePlayer("8号", state.selectedRegionStr, { x = 9000, y = 9000, z = 0 })
assert(rx == 6300 and ry == 5300 and rz == 0, "must spawn in Riverside")

-- 2D: Reconnect-while-dead (MapSpawnSelect, player0 == nil) -> offers WHSH:death and spawns at persisted basement death!
state.player0 = nil
state.deaths["8号"] = "4100,11200,-1"
local mapScreen = setmetatable({}, { __index = MapSpawnSelect })
local mrows = mapScreen:getSpawnRegions()
local whDeathRow
for _, r in ipairs(mrows) do if r.key == "WHSH:death" then whDeathRow = r end end
assert(whDeathRow, "MapSpawnSelect on reconnect-while-dead must offer WHSH:death")
mapScreen.selectedRegion = whDeathRow
mapScreen:clickNext()
assert(state.selectedRegionStr == "WHSH:death")
local dx, dy, dz = simulateServerCreatePlayer("8号", state.selectedRegionStr, nil)
assert(dx == 4100 and dy == 11200 and dz == -1, "reconnect death respawn must preserve exact basement coords")

-- 2E: Revoked safehouse permission or SafehouseAllowRespawn=false removes option and falls back safely
state.policyAllowRespawn[joinedHouse] = false
local mrows2 = mapScreen:getSpawnRegions()
for _, r in ipairs(mrows2) do
    assert(r.key ~= "WHSH:area:7366:8265:88:84", "revoked joined house must not appear in spawn list")
end
local fx, fy, fz = simulateServerCreatePlayer("8号", "WHSH:area:7366:8265:88:84", nil)
assert(fx == 8100 and fy == 11500 and fz == 0, "unauthorized house token must safely fall back, not spawn in house")

-- 2F: Fixed SpawnPoint works without being clobbered
state.spawnPoint = "5000,5000,0"
local fx2, fy2, fz2 = simulateServerCreatePlayer("8号", "FixedSpawn", nil)
assert(fx2 == 5000 and fy2 == 5000 and fz2 == 0, "fixed SpawnPoint must be preserved")

-- ============================================================================
-- SCENARIO GROUP 3: SERVER-ONLY AGENT + VANILLA STEAM CLIENT (PRODUCTION MP!)
-- ============================================================================
state.engineVer = 0 -- Vanilla Steam client has NO -javaagent!
state.spawnPoint = "0,0,0"
state.policyAllowRespawn[joinedHouse] = true
ownHouse:setRespawnInSafehouse(true, "8号")
joinedHouse:setRespawnInSafehouse(true, "8号")
MewrenSafehouseClient = {
    data = {
        serverEngine = true,
        houses = {
            { x = 3500, y = 10900, w = 40, h = 20, policy = { allowRespawn = true } },
            { x = 7366, y = 8265, w = 88, h = 84, policy = { allowRespawn = true } },
        },
    }
}
state.respawnPackets = {}
state.player0 = { getUsername = function() return "8号" end, isDead = function() return true end }
local m3rows = coop:fillList()
local m3join, m3wp
for _, r in ipairs(m3rows) do
    if r.key == "WHSH:area:7366:8265:88:84" then m3join = r end
    if r.key == "WithPlayer1" then m3wp = r end
end
assert(m3join and m3wp, "server-only agent mode must expose WHSH:area joined house AND WithPlayer1 to vanilla client")
coop.selectedRegion = m3join
coop:clickNext()
assert(state.selectedRegionStr == "WHSH:area:7366:8265:88:84", "vanilla client sends exact WHSH:area token to server agent")
assert(#state.respawnPackets == 0, "server-only agent mode must NOT send extra SafehouseChangeRespawn packets")
assert(not ownHouse:isRespawnInSafehouse("8号"), "local client flag cleared so vanilla IsoWorld.init won't preload wrong house")
-- Restore on OnCreatePlayer
state.player0 = { getUsername = function() return "8号" end, isDead = function() return false end }
fireEvent("OnCreatePlayer", 0, state.player0)
assert(ownHouse:isRespawnInSafehouse("8号"), "local client flag restored after spawn")
assert(#state.respawnPackets == 0, "local restore must not send network packets in server-agent mode")

print("PASS safehouse respawn full behavioral matrix (vanilla + engine v2 + server-only agent)")
"""

so = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
if so:
    lua = ctypes.CDLL(so)
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lua.luaL_loadstring.restype = ctypes.c_int
    lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int,
                               ctypes.c_int, ctypes.c_longlong, ctypes.c_void_p]
    lua.lua_pcallk.restype = ctypes.c_int
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_close.argtypes = [ctypes.c_void_p]
    preamble = (
        f"SHARED_PATH = {str(SHARED_LUA)!r}\n"
        f"LOC_PATH = {str(LOC_LUA)!r}\n"
        f"SPAWN_PATH = {str(SPAWN_LUA)!r}\n"
    )
    st = lua.luaL_newstate()
    try:
        lua.luaL_openlibs(st)
        src = (preamble + LUA_BEHAVIOR_TEST).encode("utf-8")
        status = lua.luaL_loadstring(st, src)
        if status == 0:
            status = lua.lua_pcallk(st, 0, -1, 0, 0, None)
        if status:
            ptr = lua.lua_tolstring(st, -1, None)
            raise AssertionError(ptr.decode("utf-8", errors="replace") if ptr else str(status))
    finally:
        lua.lua_close(st)
else:
    print("safehouse spawn structural checks passed (Lua C library not installed; run Kahlua suite for full VM test)")
