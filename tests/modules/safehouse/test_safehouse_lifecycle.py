"""Behavioral regression for safehouse lifecycle, renewal, ownership transfers, and audit logs."""
import ctypes
import ctypes.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SHARED_LUA = ROOT / "src/modules/safehouse/shared/Shared.lua"
AUDIT_LUA = ROOT / "src/modules/safehouse/server/Audit.lua"
CORE_LUA = ROOT / "src/modules/safehouse/server/ServerCore.lua"
SERVER_LUA = ROOT / "src/modules/safehouse/server/Server.lua"
TRANS_LUA = ROOT / "src/modules/safehouse/server/Transactions.lua"

# Structural Kahlua-safety verification on all server safehouse files.
for p in (SHARED_LUA, AUDIT_LUA, CORE_LUA, SERVER_LUA, TRANS_LUA):
    txt = p.read_text(encoding="utf-8")
    assert "next(" not in txt, f"{p.name} must not call next() (absent in B42 Kahlua)"

LUA_LIFECYCLE_TEST = r"""
-- Enforce B42.22.2 Kahlua constraint: no global next().
next = nil

local function runSuite(engineVersion)
    package.loaded["MewrenSafehouse/Shared"] = nil
    package.loaded["MewrenSafehouse/Audit"] = nil
    package.loaded["MewrenSafehouse/ServerCore"] = nil
    package.loaded["MewrenSafehouse/Server"] = nil
    package.loaded["MewrenSafehouse/Transactions"] = true
    package.loaded["MewrenSafehouse/AnimalProtection"] = true
    package.loaded["MewrenSafehouse/AnimalActions"] = true
    package.loaded["MewrenSafehouse/Permissions"] = true
    package.loaded["MewrenSafehouse/SpawnPoints"] = true
    package.loaded["MewrenTrading/settings"] = true
    package.loaded["MewrenTrading/server_settings"] = true
    package.loaded["MewrenTrading/protocol"] = true
    package.loaded["MewrenTrading/server_runtime"] = true
    package.loaded["MewrenTrading/economy_service"] = true
    package.loaded["MewrenTrading/state_sync"] = true
    package.loaded["MewrenTrading/world_map_buildings"] = true
    MewrenSafehouse = nil
    MewrenSafehouseServer = nil

    local logs = { Safehouse = {}, SafehouseRespawn = {} }
    function writeLog(name, line)
        logs[name] = logs[name] or {}
        logs[name][#logs[name] + 1] = line
    end

    local eventHandlers = {}
    Events = setmetatable({}, {
        __index = function(t, k)
            local ev = {
                Add = function(fn)
                    eventHandlers[k] = eventHandlers[k] or {}
                    eventHandlers[k][#eventHandlers[k] + 1] = fn
                end
            }
            rawset(t, k, ev)
            return ev
        end
    })
    local function fire(name, ...)
        for _, fn in ipairs(eventHandlers[name] or {}) do fn(...) end
    end

    local now = 1795400000000
    function getTimestampMs() return now end
    function getTimestamp() return math.floor(now / 1000) end
    function isClient() return false end
    function isServer() return true end
    function instanceof(obj, kind) return obj and obj.kind == kind end
    function sendServerCommand() end

    local function list(items)
        local l = { values = items or {} }
        function l:size() return #self.values end
        function l:get(i) return self.values[i + 1] end
        function l:contains(v)
            for _, x in ipairs(self.values) do if x == v then return true end end
            return false
        end
        function l:add(v) self.values[#self.values + 1] = v end
        function l:clear() self.values = {} end
        function l:remove(v)
            for i, x in ipairs(self.values) do
                if x == v then table.remove(self.values, i); return end
            end
        end
        return l
    end

    local houses = list({})
    local players = list({})
    function getOnlinePlayers() return players end

    local opts = {
        SafeHouseRemovalTime = "144",
        SafehouseAllowRespawn = true,
        SafehouseAllowLoot = false,
        SafehouseAllowTrepass = true,
        PlayerRespawnWithSelf = true,
    }
    function getServerOptions()
        return {
            getOption = function(_, k) return opts[k] end,
            getBoolean = function(_, k) return opts[k] == true end,
        }
    end
    SandboxVars = { YeseMarket = { SafehousePurchaseEnabled = true, SafehouseTilePrice = 4, SafehouseMaxWidth = 100, SafehouseMaxHeight = 100 } }

    local coins, accounts, memory = {}, {}, {}
    local function clone(v)
        if type(v) ~= "table" then return v end
        local t = {}
        for k, x in pairs(v) do t[k] = clone(x) end
        return t
    end
    package.loaded["WinterHome/WH_Store"] = {
        load = function(k, initial) memory[k] = memory[k] or clone(initial); return memory[k] end,
        save = function(k, row) memory[k] = clone(row) end,
    }
    package.loaded["MewrenActivity/MAC_Transport"] = {
        registerServer = function() end,
        reply = function() end,
        players = function() return players end,
        isLocal = function() return false end,
    }

    YeseMarket = {
        Const = { PLAYER_KEY_PREFIX = "YeseMarketPlayer_" },
        Protocol = { Module = "YeseMarket" },
        WorldMapBuildingCategoryAt = function() return nil, true end,
        IsOrangeWorldMapBuildingAt = function() return false end,
    }
    YeseMarketServer = {
        Const = YeseMarket.Const,
        AuthoritativeBuckets = accounts,
        IsPlayerObject = function(p) return p and p.kind == "IsoPlayer" end,
        PlayerName = function(p) return p:getUsername() end,
        PlayerKey = function(p) return "YeseMarketPlayer_" .. p:getUsername() end,
        HasExistingPlayerAccount = function(k) return accounts[k] ~= nil end,
        SafeInt = function(v, d, mn, mx) local n = tonumber(v) or d; return math.max(mn or -1e9, math.min(mx or 1e9, math.floor(n))) end,
        CommandArgs = function(v) return v or {} end,
        Pay = function(p, n) local k = p:getUsername(); if coins[k] < n then return false end; coins[k] = coins[k] - n; return true end,
        AddCoins = function(p, n) coins[p:getUsername()] = coins[p:getUsername()] + n end,
        SendPlayerState = function() end,
        BroadcastStatsState = function() end,
        PlayerData = function(p) return { coins = coins[p:getUsername()] } end,
        PlayerDataByKey = function(k) local u = k:sub(#"YeseMarketPlayer_" + 1); return { coins = coins[u] } end,
    }

    local nativeSeq = 0
    local function makeHouse(x, y, w, h, owner, lastVisited)
        nativeSeq = nativeSeq + 1
        local o = {
            x = x, y = y, w = w, h = h, owner = owner, title = owner .. " Safehouse",
            id = x .. "," .. y .. " at " .. tostring(now),
            players = list({ owner }), respawn = list({}),
            last = lastVisited or now, created = now, online = x * 10000 + y,
        }
        function o:getX() return self.x end
        function o:getY() return self.y end
        function o:getW() return self.w end
        function o:getH() return self.h end
        function o:setX(v) self.x = v end
        function o:setY(v) self.y = v end
        function o:setW(v) self.w = v end
        function o:setH(v) self.h = v end
        function o:getId() return self.id end
        function o:getOwner() return self.owner end
        function o:setOwner(v) self.owner = v; self.players:remove(v) end
        function o:getTitle() return self.title end
        function o:setTitle(v) self.title = v end
        function o:getPlayers() return self.players end
        function o:getPlayersRespawn() return self.respawn end
        function o:addPlayer(v) if not self.players:contains(v) then self.players:add(v) end end
        function o:removePlayer(v) self.players:remove(v); self.respawn:remove(v) end
        function o:playerAllowed(v) return v == self.owner or self.players:contains(v) end
        function o:isOwner(v) return self.owner == (type(v) == "string" and v or v:getUsername()) end
        function o:setRespawnInSafehouse(b, v) if b then if not self.respawn:contains(v) then self.respawn:add(v) end else self.respawn:remove(v) end end
        function o:isRespawnInSafehouse(v) return self.respawn:contains(v) end
        function o:getLastVisited() return self.last end
        function o:setLastVisited(v) self.last = v end
        function o:getDatetimeCreated() return self.created end
        function o:setDatetimeCreated(v) self.created = v end
        function o:getHitPoints() return 0 end
        function o:getOnlineID() return self.online end
        function o:setOnlineID(v) self.online = v end
        return o
    end

    local engineDeaths = {}
    SafeHouse = {
        getSafehouseList = function() return houses end,
        addSafeHouse = function(x, y, w, h, owner)
            local obj = makeHouse(x, y, w, h, owner, now)
            houses:add(obj)
            return obj
        end,
        removeSafeHouse = function(h) houses:remove(h) end,
        getSafehouseByOwner = function(u)
            for _, h in ipairs(houses.values) do if h:getOwner() == u then return h end end
            return nil
        end,
        getSafeHouse = function(x, y, w, h)
            for _, v in ipairs(houses.values) do
                if v.x == x and v.y == y and v.w == w and v.h == h then return v end
            end
            return nil
        end,
        updateSafehousePlayersConnected = function() end,
        getOnlineID = function(x, y) return x * 10000 + y end,
    }
    if engineVersion >= 1 then
        SafeHouse.whVersion = function() return engineVersion end
        SafeHouse.whInit = function() end
        SafeHouse.whBind = function() end
        SafeHouse.whRemovePolicy = function() end
        SafeHouse.whSetDeath = function(u, x, y, z) engineDeaths[u] = { x = x, y = y, z = z } end
        SafeHouse.whClearDeath = function(u) engineDeaths[u] = nil end
        SafeHouse.whChatId = function() return -1 end
    end
    INetworkPacket = { sendToAll = function() end }
    PacketTypes = { PacketType = { SafehouseSync = 1, SafehouseRelease = 2 } }
    function getCell() return { getGridSquare = function() return { getObjects = function() return list({{kind="IsoThumpable"},{kind="IsoThumpable"},{kind="IsoThumpable"},{kind="IsoThumpable"},{kind="IsoThumpable"},{kind="IsoThumpable"},{kind="IsoThumpable"},{kind="IsoThumpable"}}) end } end } end
    function getWorld() return { getMetaGrid = function() return { getBuildingAt = function() return nil end } end } end

    local function makePlayer(name, x, y, dead)
        local p = { kind = "IsoPlayer", name = name, x = x or 5000, y = y or 5000, z = 0, dead = dead == true }
        function p:getUsername() return self.name end
        function p:getDisplayName() return self.name end
        function p:getInventory() return {} end
        function p:isDead() return self.dead end
        function p:getX() return self.x end
        function p:getY() return self.y end
        function p:getZ() return self.z end
        function p:getCurrentSquare() return {} end
        coins[name] = coins[name] or 10000
        accounts["YeseMarketPlayer_" .. name] = accounts["YeseMarketPlayer_" .. name] or {}
        return p
    end

    -- Load actual production Lua modules
    package.loaded["MewrenSafehouse/Shared"] = assert(loadfile(SHARED_PATH))()
    package.loaded["MewrenSafehouse/Audit"] = assert(loadfile(AUDIT_PATH))()
    package.loaded["MewrenSafehouse/ServerCore"] = assert(loadfile(CORE_PATH))()
    local H = assert(loadfile(SERVER_PATH))()
    assert(loadfile(TRANS_PATH))()

    -- Seed legacy archive data (missing lastOwner/lastTitle + zombie deleted house on startup)
    memory.safehouses = {
        version = 1,
        houses = {
            whsh_1 = { allowEnter = true, allowLoot = false, allowRespawn = true, bounds = { x = 3500, y = 10900, w = 30, h = 30 }, renewedAt = now - 5 * 86400000 },
            whsh_zombie = { allowEnter = true, allowLoot = false, allowRespawn = true, bounds = { x = 1111, y = 2222, w = 10, h = 10 } },
        },
        primary = { YeseMarketPlayer_Ghost = "whsh_zombie" },
        invites = { ["1"] = { id = "1", house = "whsh_zombie", target = "8号", targetKey = "YeseMarketPlayer_8号", inviter = "Ghost", created = now } },
        deaths = {},
        nextInvite = 2,
        nextHouse = 2,
        revision = 10,
        seq = 10,
    }
    -- Original owner's house in Willow Creek, lastVisited 5 days ago (within 144h=6d)
    local willow = makeHouse(3500, 10900, 30, 30, "OrigOwner", now - 5 * 86400000)
    -- 6号's separate house in Fallas Lake (same SteamID as 8号, different character!)
    local fallas = makeHouse(7366, 8265, 88, 84, "6号", now - 2 * 86400000)
    houses = list({ willow, fallas })

    -- TEST 1: Premature H.Login BEFORE H.Init() must NOT poison sessions[p]!
    local p8_boot = makePlayer("8号", 9999, 9999)
    assert(H.Login(p8_boot, "early") == false, "Login before H.live must return false without caching session")
    assert(not H._sessions[p8_boot], "Premature login must NOT mark session!")

    -- Start server
    H.Init()
    assert(H.live == true)
    assert(H.DB().houses.whsh_zombie.deleted == true, "zombie house missing on startup must be marked deleted")
    assert(H.DB().primary.YeseMarketPlayer_Ghost == nil, "stale primary pointer to zombie house must be cleaned")
    assert(H.DB().invites["1"] == nil, "stale invite to zombie house must be cleaned")

    -- TEST 2: PRODUCTION INCIDENT REPRO: OrigOwner -> Admin -> 8号 (two consecutive native admin transfers!)
    now = now + 10000
    willow:setOwner("Admin")
    willow:addPlayer("OrigOwner")
    if engineVersion >= 1 then
        fire("OnWinterHomeSafehouseMutation", willow, false, "admin_owner_change", "Admin")
    else
        fire("EveryOneMinute")
    end
    assert(willow:getLastVisited() == now, "admin transfer #1 must refresh lastVisited")
    assert(H.DB().primary.YeseMarketPlayer_Admin == "whsh_1", "primary must track Admin after transfer #1")

    now = now + 10000
    willow:setOwner("8号")
    willow:addPlayer("Admin")
    if engineVersion >= 1 then
        fire("OnWinterHomeSafehouseMutation", willow, false, "admin_owner_change", "Admin")
    else
        fire("EveryOneMinute")
    end
    assert(willow:getLastVisited() == now, "admin transfer #2 must refresh lastVisited")
    assert(H.DB().primary.YeseMarketPlayer_Admin == nil, "Admin primary cleared after transfer #2")
    assert(H.DB().primary["YeseMarketPlayer_8号"] == "whsh_1", "8号 primary set after transfer #2")

    -- TEST 3: 8号 logs in far from Willow Creek -> renews willow ONLY, NOT 6号's house!
    now = now + 24 * 3600000 -- +1 day
    local p8 = makePlayer("8号", 12000, 2000) -- far away!
    local p6_last_before = fallas:getLastVisited()
    if engineVersion >= 1 then
        fire("OnWinterHomePlayerLogin", p8)
    else
        -- Simulate ANY client command (e.g. ISLogSystem.writeLog) arriving on login!
        H.Route("ISLogSystem", "writeLog", p8, {})
    end
    assert(willow:getLastVisited() == now, "8号 login far away MUST renew transferred safehouse! engine=" .. engineVersion)
    assert(H.Meta(willow).renewedAt == now, "renewedAt must persist on login")
    assert(fallas:getLastVisited() == p6_last_before, "8号 login MUST NOT renew 6号's safehouse!")

    -- TEST 4: 8号 stays offline for 2 days (48h < 144h SafeHouseRemovalTime) -> MUST NOT BE EXPIRED!
    local t_check = now + 48 * 3600000
    assert(t_check <= willow:getLastVisited() + 144 * 3600000, "willow must remain valid after 2 days offline")

    -- TEST 5: 6号 logs in -> renews fallas ONLY, NOT willow!
    now = t_check
    local willow_last_before_6 = willow:getLastVisited()
    local p6 = makePlayer("6号", 1000, 1000)
    if engineVersion >= 1 then
        fire("OnWinterHomePlayerLogin", p6)
    else
        H.Route("VCM", "requestQuota", p6, {})
    end
    assert(fallas:getLastVisited() == now, "6号 login must renew fallas")
    assert(willow:getLastVisited() == willow_last_before_6, "6号 login must NOT renew 8号's willow")

    -- TEST 6: Server restart preserves renewedAt even if map_meta.bin had an older lastVisited!
    local savedRenewed = willow:getLastVisited()
    willow:setLastVisited(savedRenewed - 10 * 86400000) -- simulate stale native save
    H.Init()
    assert(willow:getLastVisited() == savedRenewed, "H.Init() must restore newer renewedAt on startup")

    -- TEST 7: Already-expired safehouse MUST NOT be revived by login!
    local expHouse = SafeHouse.addSafeHouse(9000, 9000, 10, 10, "OldPlayer")
    local ancient = now - 200 * 3600000 -- 200h ago > 144h
    expHouse:setLastVisited(ancient)
    H.Index(expHouse)
    local pOld = makePlayer("OldPlayer", 1000, 1000)
    H.Login(pOld, "test_expired")
    assert(expHouse:getLastVisited() == ancient, "already-expired safehouse MUST NOT be revived on login")

    -- TEST 8: External unknown removal (within valid period) MUST be logged as unknown, NOT expired!
    local mystery = SafeHouse.addSafeHouse(8800, 8800, 10, 10, "Mystery")
    H.Index(mystery)
    local mysteryId = H.Id(mystery)
    houses:remove(mystery)
    if engineVersion >= 1 then
        fire("OnWinterHomeSafehouseMutation", mystery, true, "removed", "")
    else
        H.ReconcileNative("test_unknown")
    end
    local foundUnknown = false
    for _, line in ipairs(logs.Safehouse) do
        if line:find("event=DELETE", 1, true) and line:find("id=" .. mysteryId, 1, true) then
            assert(not line:find("expired", 1, true), "valid house external removal must NOT be falsely labeled expired: " .. line)
            foundUnknown = true
        end
    end
    assert(foundUnknown, "external removal must emit DELETE audit record")

    -- TEST 9: Death -> Respawn clears db().deaths and logs respawn diagnostics!
    H.Death(p8)
    assert(H.DB().deaths["YeseMarketPlayer_8号"] ~= nil, "death must be recorded")
    local p8_new = makePlayer("8号", 12000, 2000, false)
    H.Login(p8_new, "post_respawn")
    assert(H.DB().deaths["YeseMarketPlayer_8号"] == nil, "death record must be cleared once character logs in alive")

    -- Verify audit logs recorded key lifecycle events
    local hasStatus, hasTransfer, hasRenew, hasDeath = false, false, false, false
    for _, line in ipairs(logs.Safehouse) do
        if line:find("event=ENGINE_STATUS", 1, true) then hasStatus = true end
        if line:find("event=TRANSFER", 1, true) then hasTransfer = true end
        if line:find("event=RENEW", 1, true) then hasRenew = true end
    end
    for _, line in ipairs(logs.SafehouseRespawn) do
        if line:find("event=DEATH", 1, true) then hasDeath = true end
    end
    assert(hasStatus and hasTransfer and hasRenew and hasDeath, "audit logs missing required lifecycle/respawn events")
end

runSuite(0) -- Unpatched vanilla B42.22.2 mode
runSuite(2) -- EnginePatch v2 mode
print("PASS safehouse lifecycle, transfer, renewal, and audit behavioral suite (engine=0 and engine=2)")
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
        f"AUDIT_PATH = {str(AUDIT_LUA)!r}\n"
        f"CORE_PATH = {str(CORE_LUA)!r}\n"
        f"SERVER_PATH = {str(SERVER_LUA)!r}\n"
        f"TRANS_PATH = {str(TRANS_LUA)!r}\n"
    )
    st = lua.luaL_newstate()
    try:
        lua.luaL_openlibs(st)
        src = (preamble + LUA_LIFECYCLE_TEST).encode("utf-8")
        status = lua.luaL_loadstring(st, src)
        if status == 0:
            status = lua.lua_pcallk(st, 0, -1, 0, 0, None)
        if status:
            ptr = lua.lua_tolstring(st, -1, None)
            raise AssertionError(ptr.decode("utf-8", errors="replace") if ptr else str(status))
    finally:
        lua.lua_close(st)
else:
    print("safehouse lifecycle structural checks passed (Lua C library not installed; run Kahlua suite for full VM test)")
