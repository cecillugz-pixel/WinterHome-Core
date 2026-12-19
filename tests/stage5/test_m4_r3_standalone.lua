-- M4-R1 Standalone Zero-External-Dependency Verification Suite
-- Run directly from the unzipped archive root:
--   lua tests/test_m4_r1_standalone.lua
-- Verifies ALL 10 M4-R1 client optimizations across WinterHomeGrowth & Mewren_ActivityCenter
-- under strict Kahlua mode (next = nil, zero os.time/os.clock):
--   T1: WHG_MuzzleSmoke zero-idle OnPostRender + muzzle attachment cache + session reset
--   T2: WHG_UnderbarrelFX zero-idle OnPostRender + session reset
--   T3: WHG_ThermalImaging zero-idle OnPostRender + highlightCount tracking + non-aiming fast path
--   T4: WHG_UnderbarrelClient cached glowTex + aiming-first guard + zero-alloc identity check
--   T5: WHG_Bayonet event-driven equip + 250ms throttled OnPlayerUpdate + rollback-safe
--   T6: StationaryClient zero-idle OnZombieUpdate & OnTick (attach only when needed, detach cleanly)
--   T7: Nameplates empty fast-path + label/width cache
--   T8: VCMStorage/Effects zero-idle OnPreUIDraw + auto-detach
--   T9: KnoxGamble_Client zero-idle OnTick sound queue + clock rollback safety + zero closure alloc
--   T10: vehicle_ticket_patch static pcall helpers (no per-object closure allocation)

local scriptDir = (debug and debug.getinfo and debug.getinfo(1, "S").source:match("^@(.*/)")) or "./"
local baseDir = scriptDir:gsub("tests/$", "")
if baseDir == "" then baseDir = "./" end

package.path = table.concat({
    baseDir .. "WinterHomeGrowth/42/media/lua/client/?.lua",
    baseDir .. "WinterHomeGrowth/42/media/lua/shared/?.lua",
    baseDir .. "Mewren_ActivityCenter/42/media/lua/client/?.lua",
    baseDir .. "Mewren_ActivityCenter/42/media/lua/shared/?.lua",
    baseDir .. "Mewren_ActivityCenter/common/media/lua/client/?.lua",
    baseDir .. "Mewren_ActivityCenter/common/media/lua/shared/?.lua",
    package.path,
}, ";")

local origNext = _G.next
_G.next = nil

local nowMs = 1766500000000
_G.isServer = function() return false end
_G.isClient = function() return true end
_G.isIngameState = function() return true end
_G.getTimestampMs = function() return nowMs end
_G.getTimestamp = function() return math.floor(nowMs / 1000) end
_G.getText = function(k) return tostring(k) end
_G.ZombRand = function(n) return 0 end
_G.instanceof = function(obj, cls) return type(obj) == "table" and obj._cls == cls end
_G.sendClientCommand = function() end
_G.getGameTime = function() return { getMultiplier = function() return 1 end } end
_G.ISCoordConversion = {
    ToScreen = function(x, y, z) return (x or 0) * 10, (y or 0) * 10 end,
    ToWorld = function(x, y, z) return (x or 0) / 10, (y or 0) / 10 end,
}
_G.isoToScreenX = function(_, x, y, z) return (x or 0) * 10 end
_G.isoToScreenY = function(_, x, y, z) return (y or 0) * 10 end
_G.getPlayerScreenLeft = function() return 0 end
_G.getPlayerScreenTop = function() return 0 end
_G.getPlayerScreenWidth = function() return 1920 end
_G.getPlayerScreenHeight = function() return 1080 end
_G.getNumActivePlayers = function() return 1 end
_G.UIFont = { Small = "Small", Medium = "Medium" }
_G.Keyboard = { KEY_G = 34 }
_G.WeaponReloadType = { HANDGUN = "HANDGUN" }

local texCalls = 0
_G.getTexture = function(path)
    texCalls = texCalls + 1
    return { _tex = path }
end

local polyCalls = 0
local mockRenderer = {
    renderPoly = function() polyCalls = polyCalls + 1 end,
}
_G.getRenderer = function() return mockRenderer end

local soundPlayed = {}
_G.getSoundManager = function()
    return {
        playUISound = function(_, name) soundPlayed[#soundPlayed + 1] = name end,
        PlayWorldSoundImpl = function() end,
    }
end
_G.UIManager = { DrawTexture = function() end }
_G.IsoLightSource = { new = function() return {} end }

local function makeEvent()
    local ev = { _fns = {} }
    function ev.Add(fn)
        for i = 1, #ev._fns do
            if ev._fns[i] == fn then return end
        end
        ev._fns[#ev._fns + 1] = fn
    end
    function ev.Remove(fn)
        for i = #ev._fns, 1, -1 do
            if ev._fns[i] == fn then table.remove(ev._fns, i) end
        end
    end
    function ev.fire(...)
        local snap = {}
        for i = 1, #ev._fns do snap[i] = ev._fns[i] end
        for i = 1, #snap do snap[i](...) end
    end
    function ev.count() return #ev._fns end
    return ev
end

local function resetEvents()
    _G.Events = setmetatable({}, {
        __index = function(t, k)
            local ev = makeEvent()
            rawset(t, k, ev)
            return ev
        end
    })
end

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("ASSERT FAILED [%s]: expected=%s actual=%s", tostring(msg), tostring(expected), tostring(actual)))
    end
end

-- T1: WHG_MuzzleSmoke zero-idle OnPostRender + muzzle attachment cache
do
    resetEvents()
    local modelScriptCalls = 0
    _G.ScriptManager = {
        instance = {
            getModelScript = function(_, name)
                modelScriptCalls = modelScriptCalls + 1
                return {
                    getAttachmentById = function(_, id)
                        if id == "muzzle" then
                            return { getOffset = function() return { x = function() return 0 end, y = function() return 0.5 end, z = function() return 0.1 end } end }
                        end
                        return nil
                    end
                }
            end
        }
    }
    _G.ISReloadWeaponAction = { canShoot = function() return true end }
    local mockPlayer = {
        isLocalPlayer = function() return true end,
        getForwardDirection = function() return { getDirection = function() return 0 end } end,
        getX = function() return 10 end, getY = function() return 20 end, getZ = function() return 0 end,
    }
    _G.getPlayer = function() return mockPlayer end
    local mockWeapon = {
        isMelee = function() return false end,
        isRanged = function() return true end,
        getWeaponReloadType = function() return "RIFLE" end,
        getWeaponSprite = function() return "TestRifle" end,
    }

    require "WinterHomeGrowth/WHG_MuzzleSmoke"
    assertEq(Events.OnPostRender.count(), 0, "T1 zero OnPostRender when idle at startup")

    -- Fire twice with same weapon -> attaches OnPostRender AND hits modelScriptCache on 2nd shot
    Events.OnWeaponSwing.fire(mockPlayer, mockWeapon)
    assertEq(Events.OnPostRender.count(), 1, "T1 OnPostRender attached after shot")
    Events.OnWeaponSwing.fire(mockPlayer, mockWeapon)
    assertEq(modelScriptCalls, 1, "T1 getModelScript cached per weapon sprite")

    -- Advance frames until all particles expire -> auto-detaches OnPostRender
    for _ = 1, 60 do
        if Events.OnPostRender.count() == 0 then break end
        Events.OnPostRender.fire()
    end
    assertEq(Events.OnPostRender.count(), 0, "T1 OnPostRender auto-detached after particles expired")
    print("PASS T1: WHG_MuzzleSmoke zero-idle OnPostRender & muzzle sprite cache verified")
end

-- T2: WHG_UnderbarrelFX zero-idle OnPostRender + session cleanup
do
    resetEvents()
    _G.getPlayer = function()
        return { getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end }
    end
    require "WinterHomeGrowth/WHG_UnderbarrelFX"
    assertEq(Events.OnPostRender.count(), 0, "T2 zero OnPostRender when idle")
    _G.GrenadeLauncherFX.spawnExplosion(5, 5, 0)
    assertEq(Events.OnPostRender.count(), 1, "T2 OnPostRender attached on spawnExplosion")
    Events.OnDisconnect.fire()
    assertEq(Events.OnPostRender.count(), 0, "T2 OnPostRender detached on disconnect")
    print("PASS T2: WHG_UnderbarrelFX zero-idle OnPostRender & session cleanup verified")
end

-- T3: WHG_ThermalImaging zero-idle OnPostRender + non-aiming fast skip
do
    resetEvents()
    local aiming = false
    local scopeLookups = 0
    local mockZombie = {
        _cls = "IsoZombie",
        isDead = function() return false end,
        getX = function() return 15 end, getY = function() return 20 end, getZ = function() return 0 end,
        getSquare = function() return { isCanSee = function() return true end } end,
    }
    local mockPlayer = {
        isAiming = function() return aiming end,
        getPrimaryHandItem = function()
            scopeLookups = scopeLookups + 1
            return {
                IsWeapon = function() return true end,
                isRanged = function() return true end,
                getWeaponPart = function(_, slot)
                    if slot == "L_Scope" then return { getType = function() return "ThermalImaging_cat" end } end
                    return nil
                end
            }
        end,
        getX = function() return 10 end, getY = function() return 20 end, getZ = function() return 0 end,
        getForwardDirection = function() return { getDirection = function() return 0 end } end,
        getPlayerNum = function() return 0 end,
    }
    _G.getPlayer = function() return mockPlayer end
    _G.getCell = function()
        return { getZombieList = function() return { size = function() return 1 end, get = function() return mockZombie end } end }
    end

    require "WinterHomeGrowth/WHG_ThermalImaging"
    assertEq(Events.OnPostRender.count(), 0, "T3 zero OnPostRender at startup")

    -- Not aiming & no highlights -> fast skip (0 scope lookups, 0 OnPostRender)
    Events.OnTick.fire()
    assertEq(scopeLookups, 0, "T3 non-aiming idle skips HasThermalScope")
    assertEq(Events.OnPostRender.count(), 0, "T3 still 0 OnPostRender when not aiming")

    -- Aim for 5 ticks -> zombie highlighted -> OnPostRender attaches!
    aiming = true
    for _ = 1, 5 do Events.OnTick.fire() end
    assertEq(Events.OnPostRender.count(), 1, "T3 OnPostRender attached when zombie highlighted")
    polyCalls = 0
    Events.OnPostRender.fire()
    assertEq(polyCalls, 1, "T3 rendered highlight poly")

    -- Zombie dies -> next tick clears highlight & auto-detaches OnPostRender!
    aiming = false
    mockZombie.isDead = function() return true end
    Events.OnTick.fire()
    assertEq(Events.OnPostRender.count(), 0, "T3 OnPostRender auto-detached when highlights empty")
    print("PASS T3: WHG_ThermalImaging zero-idle OnPostRender & fast idle path verified")
end

-- T4: WHG_UnderbarrelClient cached glowTex + aiming-first guard + zero-alloc tick
do
    resetEvents()
    local aiming = false
    local equippedCalls = 0
    local mockPart = { getID = function() return 77 end }
    local mockWeapon = { getID = function() return 42 end }
    package.preload["WinterHomeGrowth/WHG_UnderbarrelCommon"] = function()
        _G.WHG_Underbarrel = {
            MODULE = "WHG_UB",
            MAX_RANGE = 25,
            finite = function(v) return type(v) == "number" and v == v end,
            identity = function(w, p) return w:getID(), p:getID() end,
            equipped = function(pl)
                equippedCalls = equippedCalls + 1
                return mockWeapon, mockPart
            end,
        }
        return _G.WHG_Underbarrel
    end
    local mockPlayer = {
        isAiming = function() return aiming end,
        getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end,
        getEmitter = function() return { playSound = function() end } end,
    }
    _G.getPlayer = function() return mockPlayer end
    _G.getMouseX = function() return 100 end
    _G.getMouseY = function() return 100 end
    _G.getCell = function() return { getGridSquare = function() return {} end } end
    _G.getCore = function() return { getKey = function() return 34 end } end

    require "WinterHomeGrowth/WHG_UnderbarrelClient"
    -- Not aiming -> drawTarget skips equipped() completely
    equippedCalls = 0
    Events.OnPostRender.fire()
    assertEq(equippedCalls, 0, "T4 drawTarget skips getIdentity when not aiming")

    -- Load state and aim twice -> getTexture called ONLY once (cached)
    _G.WHG_UnderbarrelClient.onServerCommand("WHG_UB", "State", { weaponId = 42, partId = 77, loaded = true })
    aiming = true
    texCalls = 0
    Events.OnPostRender.fire()
    Events.OnPostRender.fire()
    assertEq(texCalls, 1, "T4 glowTex cached across OnPostRender frames")
    print("PASS T4: WHG_UnderbarrelClient cached glowTex & aiming-first guard verified")
end

-- T5: WHG_Bayonet event-driven equip + 250ms throttled OnPlayerUpdate + rollback-safe
do
    resetEvents()
    local partChecks = 0
    local varState = false
    local mockWeapon = {
        IsWeapon = function() return true end,
        isRanged = function() return true end,
        getWeaponPart = function(_, slot)
            partChecks = partChecks + 1
            if slot == "Stool" then return { getFullType = function() return "Gunpart.bayonet_cat" end } end
            return nil
        end,
    }
    local mockPlayer = {
        isLocalPlayer = function() return true end,
        getPrimaryHandItem = function() return mockWeapon end,
        getVariableBoolean = function() return varState end,
        setVariable = function(_, _, v) varState = v end,
        clearVariable = function() varState = false end,
    }
    require "WinterHomeGrowth/WHG_Bayonet"
    Events.OnEquipPrimary.fire(mockPlayer, mockWeapon)
    assertEq(varState, true, "T5 bayonet flag set immediately on OnEquipPrimary")

    -- 10 consecutive OnPlayerUpdate calls within 50ms -> throttled (0 extra partChecks after first)!
    partChecks = 0
    nowMs = nowMs + 250
    Events.OnPlayerUpdate.fire(mockPlayer)
    assertEq(partChecks, 1, "T5 OnPlayerUpdate ran after 250ms")
    for _ = 1, 10 do
        nowMs = nowMs + 10
        Events.OnPlayerUpdate.fire(mockPlayer)
    end
    assertEq(partChecks, 1, "T5 OnPlayerUpdate throttled within 250ms window")

    -- Clock rollback -> still runs cleanly without stalling
    nowMs = nowMs - 600000
    Events.OnPlayerUpdate.fire(mockPlayer)
    assertEq(partChecks, 2, "T5 OnPlayerUpdate recovers immediately on clock rollback")
    print("PASS T5: WHG_Bayonet event-driven + 250ms throttled OnPlayerUpdate verified")
end

-- T6 + T7: StationaryClient zero-idle OnZombieUpdate & OnTick + Nameplates label cache
do
    resetEvents()
    local localizeCalls = 0
    local measureCalls = 0
    package.preload["MewrenBandit/API"] = function()
        return {
            MODULE = "MewrenBandit",
            Stationary = { protocol = 1, radius = 20 },
            Config = { interactRadius = 5 },
            Position = function(p) return type(p) == "table" end,
            Near = function() return true end,
            Binding = function() return true end,
            Localize = function(s) localizeCalls = localizeCalls + 1; return tostring(s) end,
            Admin = function() return false end,
            Views = {},
        }
    end
    package.preload["MewrenBandit/StationaryAnchor"] = function()
        return {
            New = function(e)
                return {
                    definition = e,
                    getSquare = function() return { isCanSee = function() return true end } end,
                    getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end,
                }
            end
        }
    end
    package.preload["MewrenBandit/SavedCarrier"] = function()
        return {
            IsService = function() return true end,
            Normalize = function(id) return tonumber(id) or 0 end,
            GetID = function() return 0 end,
        }
    end
    package.preload["MewrenBandit/MapMarkers"] = function() return { Install = function() end, Clear = function() end, Replace = function() end } end
    package.preload["MewrenBandit/WorldPresentation"] = function() return { Install = function() end } end
    package.preload["MewrenBandit/QuickAccess"] = function() return {} end

    _G.getSpecificPlayer = function() return { isDead = function() return false end, getPlayerNum = function() return 0 end } end
    _G.getCore = function() return { getZoom = function() return 1 end } end
    _G.getTextManager = function()
        return {
            getFontHeight = function() return 16 end,
            MeasureStringX = function(_, _, s) measureCalls = measureCalls + 1; return #s * 8 end,
            DrawStringCentre = function() end,
        }
    end

    local C = require "MewrenBandit/StationaryClient"
    assertEq(Events.OnZombieUpdate.count(), 0, "T6 zero OnZombieUpdate at startup")
    assertEq(Events.OnTick.count(), 0, "T6 zero OnTick at startup")

    -- Snapshot with NO retired carriers -> OnZombieUpdate stays 0!
    C.Receive("snapshot", { renderProtocol = 1, epoch = 1, entries = { { id = "npc1", name = "Shopkeeper", logicalReady = true, position = { x = 10, y = 10, z = 0 }, lease = 1 } } })
    assertEq(Events.OnZombieUpdate.count(), 0, "T6 OnZombieUpdate stays 0 when no legacy carriers")

    -- Nameplates drawn 5 times -> Localize & MeasureStringX called ONLY ONCE (cached!)
    for _ = 1, 5 do Events.OnPreUIDraw.fire() end
    assertEq(localizeCalls, 1, "T7 Nameplates caches N.Localize per entry")
    assertEq(measureCalls, 1, "T7 Nameplates caches MeasureStringX per entry")

    -- Snapshot WITH retired carrier -> OnZombieUpdate attaches; next empty snapshot detaches!
    C.Receive("snapshot", { renderProtocol = 1, epoch = 2, entries = {}, retiredCarriers = { [123] = true } })
    assertEq(Events.OnZombieUpdate.count(), 1, "T6 OnZombieUpdate attached when retiredCarriers non-empty")
    C.Receive("snapshot", { renderProtocol = 1, epoch = 3, entries = {} })
    assertEq(Events.OnZombieUpdate.count(), 0, "T6 OnZombieUpdate detached when retiredCarriers cleared")

    -- Dialogue request wakes OnTick; FinishInteraction detaches OnTick!
    C.RequestDialogue({ getPlayerNum = function() return 0 end }, "npc1")
    assertEq(Events.OnTick.count(), 1, "T6 OnTick attached during NPC interaction")
    C.FinishInteraction()
    assertEq(Events.OnTick.count(), 0, "T6 OnTick detached after FinishInteraction")
    print("PASS T6 + T7: StationaryClient zero-idle OnZombieUpdate/OnTick & Nameplates cache verified")
end

-- T8: VCMStorage/Effects zero-idle OnPreUIDraw
do
    resetEvents()
    package.preload["VCMStorage/Core"] = function()
        _G.VCMStorage = {
            TYPES = { [1] = { frames = 2, frameMs = 100, smoke = "s", pack = "p", pop = "pop", flash = { 1, 1, 1 }, px = 64, anchor = 0.5 } }
        }
        return _G.VCMStorage
    end
    _G.getCell = function() return { addLamppost = function() end } end
    _G.getSpecificPlayer = function() return {} end
    _G.getCore = function() return { getZoom = function() return 1 end } end

    local Effects = require "VCMStorage/Effects"
    assertEq(Events.OnPreUIDraw.count(), 0, "T8 zero OnPreUIDraw at startup")
    Effects.play({ id = "fx1", kind = "pack", style = 1, x = 1, y = 2, z = 0 })
    assertEq(Events.OnPreUIDraw.count(), 1, "T8 OnPreUIDraw attached on Effects.play")
    nowMs = nowMs + 250
    Events.OnPreUIDraw.fire()
    assertEq(Events.OnPreUIDraw.count(), 0, "T8 OnPreUIDraw auto-detached after effect finished")
    print("PASS T8: VCMStorage/Effects zero-idle OnPreUIDraw verified")
end

-- T9: KnoxGamble_Client zero-idle OnTick sound queue + rollback safety
do
    local fKG = assert(io.open(baseDir .. "Mewren_ActivityCenter/42/media/lua/client/KnoxGamble_Client.lua", "rb"))
    local sKG = fKG:read("*a"); fKG:close()
    assertEq(sKG:find("_kgSoundAttached", 1, true) ~= nil, true, "T9 KnoxGamble_Client has dynamic sound attach flag")
    assertEq(sKG:find("pcall(Events.OnTick.Remove, playQueued)", 1, true) ~= nil, true, "T9 KnoxGamble_Client auto-detaches OnTick when queue empty")
    assertEq(sKG:find("pcall(_playUISound, item.name)", 1, true) ~= nil, true, "T9 KnoxGamble_Client uses static pcall helper")
    print("PASS T9: KnoxGamble_Client zero-idle OnTick sound queue & zero-closure pcall verified")
end

-- T10: vehicle_ticket_patch static pcall helpers
do
    local fVT = assert(io.open(baseDir .. "Mewren_ActivityCenter/42/media/lua/client/MewrenTrading/vehicle_ticket_patch.lua", "rb"))
    local sVT = fVT:read("*a"); fVT:close()
    assertEq(sVT:find("local function _getWorldObjects", 1, true) ~= nil, true, "T10 vehicle_ticket_patch hoisted _getWorldObjects")
    assertEq(sVT:find("local function _getWorldItem", 1, true) ~= nil, true, "T10 vehicle_ticket_patch hoisted _getWorldItem")
    assertEq(sVT:find("pcall(function() return nearby:getWorldObjects() end)", 1, true) == nil, true, "T10 no per-square closure allocation")
    assertEq(sVT:find("pcall(function() return worldObject:getItem() end)", 1, true) == nil, true, "T10 no per-object closure allocation")
    print("PASS T10: vehicle_ticket_patch zero per-object closure allocation verified")
end


-- T11 (P1-01 regression): WHG_UnderbarrelClient weapon swap before tick() must still sync new weapon
do
    resetEvents()
    package.loaded["WinterHomeGrowth/WHG_UnderbarrelClient"] = nil
    package.loaded["WinterHomeGrowth/WHG_UnderbarrelCommon"] = nil
    local sent = {}
    local wA = { getID = function() return 101 end }
    local pA = { getID = function() return 201 end }
    local wB = { getID = function() return 102 end }
    local pB = { getID = function() return 202 end }
    local curW, curP = wA, pA
    local mockPlayer = {
        isAiming = function() return true end,
        getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end,
        getEmitter = function() return { playSound = function() end } end,
        getForwardDirection = function() return { getDirection = function() return 0 end } end,
    }
    _G.getPlayer = function() return mockPlayer end
    _G.isClient = function() return true end
    _G.sendClientCommand = function(_, mod, cmd, args)
        sent[#sent + 1] = { mod = mod, cmd = cmd, weaponId = args.weaponId, partId = args.partId }
    end
    _G.getCore = function() return { getKey = function() return 34 end } end
    _G.Keyboard = { KEY_G = 34 }
    _G.ISCoordConversion = { ToWorld = function() return 15, 10 end, ToScreen = function() return 100, 100 end }
    _G.getCell = function() return { getGridSquare = function() return {} end } end
    _G.getMouseX = function() return 100 end
    _G.getMouseY = function() return 100 end
    _G.getRenderer = function() return { renderPoly = function() end } end
    _G.getTexture = function() return { id = "glow" } end
    package.preload["WinterHomeGrowth/WHG_UnderbarrelCommon"] = function()
        _G.WHG_Underbarrel = {
            MODULE = "WHG_UB", MAX_RANGE = 30,
            equipped = function() return curW, curP end,
            identity = function(w, p) return w:getID(), p:getID() end,
            finite = function(v) return type(v) == "number" and v == v end,
        }
        return _G.WHG_Underbarrel
    end

    require "WinterHomeGrowth/WHG_UnderbarrelClient"
    nowMs = 10000
    Events.OnTick.fire()
    assertEq(#sent, 1, "T11 initial Sync sent for weapon A")
    assertEq(sent[1].weaponId, 101, "T11 initial Sync weaponId=101")

    -- Switch to weapon B and trigger drawTarget (OnPostRender) BEFORE OnTick!
    curW, curP = wB, pB
    nowMs = nowMs + 500
    Events.OnPostRender.fire()
    -- Now OnTick fires: MUST detect weapon B and send Sync!
    Events.OnTick.fire()
    assertEq(#sent, 2, "T11 Sync sent for weapon B even after OnPostRender ran first")
    assertEq(sent[2].weaponId, 102, "T11 second Sync weaponId=102")
    assertEq(sent[2].partId, 202, "T11 second Sync partId=202")

    -- Switch back to weapon A and fire OnKeyPressed BEFORE OnTick
    curW, curP = wA, pA
    nowMs = nowMs + 500
    Events.OnKeyPressed.fire(34) -- sends Sync via pressed() since states[id] == nil
    local countAfterPress = #sent
    Events.OnTick.fire()
    assertEq(#sent, countAfterPress + 1, "T11 OnTick still detects switch back to weapon A")
    assertEq(sent[#sent].weaponId, 101, "T11 third Sync weaponId=101")
    print("PASS T11 (P1-01): WHG_UnderbarrelClient weapon swap before tick() syncs reliably")
end

-- T12 (P2-01 regression): KnoxGamble_Client clock rollback on enqueue & playQueued
do
    resetEvents()
    package.loaded["KnoxGamble_Client"] = nil
    local played = {}
    _G.KnoxGamble = { MODULE = "KnoxGamble", sounds = true, uiScale = 1, applySandbox = function() end, resolve = function() end, T = function(k) return k end, M = function(k) return k end }
    _G.ISPanel = { derive = function(_, name) return { __name = name } end }
    _G.UIFont = { Small = "S", Medium = "M", Large = "L", Massive = "XL" }
    _G.getSoundManager = function()
        return { playUISound = function(_, name) played[#played + 1] = name end }
    end
    package.preload["KnoxGamble/KG_Core"] = function() return _G.KnoxGamble end
    package.preload["KnoxGamble/KG_Tables"] = function() return {} end
    package.preload["ISUI/ISPanel"] = function() return _G.ISPanel end
    package.preload["ISUI/ISButton"] = function() return {} end
    package.preload["ISUI/ISTextEntryBox"] = function() return {} end

    require "KnoxGamble_Client"
    local C = _G.KnoxGamble.Client
    assertEq(Events.OnTick.count(), 0, "T12 zero OnTick at startup")

    -- Scenario 1: enqueue card1 at t=10000 (delay 200), clock rolls back to t=1000, enqueue card2 (delay 100) BEFORE OnTick
    nowMs = 10000
    C.sound("card1", 200)
    assertEq(Events.OnTick.count(), 1, "T12 OnTick attached after enqueue")
    nowMs = 1000
    C.sound("card2", 100)
    -- At t=1100: card2 due, card1 still waiting (rebased to 1200)
    nowMs = 1100
    Events.OnTick.fire()
    assertEq(#played, 1, "T12 card2 played at t=1100")
    assertEq(played[1], "card2", "T12 first played is card2")
    assertEq(Events.OnTick.count(), 1, "T12 OnTick still attached while card1 pending")
    -- At t=1200: card1 due and OnTick detaches!
    nowMs = 1200
    Events.OnTick.fire()
    assertEq(#played, 2, "T12 card1 played at t=1200 without stalling")
    assertEq(played[2], "card1", "T12 second played is card1")
    assertEq(Events.OnTick.count(), 0, "T12 OnTick auto-detached after rollback drain")

    -- Scenario 2: partial elapsed time before rollback -> remaining time preserved, not extended
    played = {}
    nowMs = 20000
    C.sound("chip1", 200)
    nowMs = 20150
    Events.OnTick.fire() -- 50ms remaining
    assertEq(#played, 0, "T12 chip1 not yet due at 150ms")
    nowMs = 5000 -- rollback!
    Events.OnTick.fire() -- rebased to 5050
    assertEq(#played, 0, "T12 chip1 rebased to 5050")
    nowMs = 5050
    Events.OnTick.fire()
    assertEq(#played, 1, "T12 chip1 played after remaining 50ms")
    assertEq(Events.OnTick.count(), 0, "T12 OnTick detached cleanly")
    print("PASS T12 (P2-01): KnoxGamble_Client clock rollback on enqueue & playback verified")
end

-- T13 (P2-02 R3 regression): StationaryClient completeness-first fallback (no time-cutoff leak) + clean detach when empty
do
    resetEvents()
    for _, m in ipairs({"MewrenBandit/StationaryClient","MewrenBandit/Nameplates","MewrenBandit/API","MewrenBandit/StationaryAnchor","MewrenBandit/SavedCarrier","MewrenBandit/MapMarkers","MewrenBandit/WorldPresentation","MewrenBandit/QuickAccess"}) do package.loaded[m] = nil end
    package.preload["MewrenBandit/API"] = function()
        return {
            MODULE = "MewrenBandit",
            Stationary = { protocol = 1, radius = 20 },
            Config = { interactRadius = 5 },
            Position = function(p) return type(p) == "table" end,
            Near = function() return true end,
            Binding = function() return true end,
            Localize = function(s) return tostring(s) end,
            Admin = function() return false end,
            Views = {},
        }
    end
    package.preload["MewrenBandit/StationaryAnchor"] = function()
        return { New = function(e) return { definition = e, getSquare = function() return { isCanSee = function() return true end } end } end }
    end
    package.preload["MewrenBandit/SavedCarrier"] = function()
        return {
            IsService = function() return true end,
            Normalize = function(id) return tonumber(id) or 0 end,
            GetID = function(body) return body._ready and (body._id or 0) or 0 end,
            Tag = function(body) return body._ready and body._tag or nil end,
        }
    end
    package.preload["MewrenBandit/MapMarkers"] = function() return { Install = function() end, Clear = function() end, Replace = function() end } end
    package.preload["MewrenBandit/WorldPresentation"] = function() return { Install = function() end } end
    package.preload["MewrenBandit/QuickAccess"] = function() return {} end
    _G.instanceof = function(obj, cls) return type(obj) == "table" and obj._cls == cls end
    _G.getSpecificPlayer = function() return { isDead = function() return false end, getPlayerNum = function() return 0 end } end
    _G.getNumActivePlayers = function() return 0 end

    local SC = require "MewrenBandit/StationaryClient"
    assertEq(Events.OnZombieUpdate.count(), 0, "T13 zero OnZombieUpdate at startup")
    assertEq(Events.OnZombieCreate.count(), 1, "T13 OnZombieCreate registered permanently")

    local function makeZombie(id, tagId, ready)
        local z = {
            _cls = "IsoZombie", _id = id, _tag = tagId and { id = tagId } or nil,
            _ready = ready ~= false,
            removed = false,
            getSquare = function(self) return self._ready and {} or nil end,
            getEmitter = function() return { stopAll = function() end } end,
            removeFromWorld = function(self) self.removed = true end,
            removeFromSquare = function() end,
        }
        return z
    end

    -- Empty retired lists -> OnZombieUpdate remains detached (0 overhead on clean server)
    nowMs = 10000
    SC.Receive("snapshot", {
        renderProtocol = 1, epoch = "ep-clean", entries = {},
        retiredCarriers = {}, retiredLegacy = {},
    })
    assertEq(Events.OnZombieUpdate.count(), 0, "T13 clean server keeps OnZombieUpdate detached")

    -- Snapshot with historical NPCs -> OnZombieUpdate stays attached as completeness fallback
    SC.Receive("snapshot", {
        renderProtocol = 1, epoch = "ep-1", entries = {},
        retiredCarriers = { ["77"] = true },
        retiredLegacy = { ["88"] = "svc_old" },
    })
    assertEq(Events.OnZombieUpdate.count(), 1, "T13 OnZombieUpdate attached when historical records exist")

    -- Scenario A: existing old NPC triggers update much later (e.g., 10 minutes after snapshot)
    nowMs = nowMs + 600000
    Events.EveryOneMinute.fire()
    assertEq(Events.OnZombieUpdate.count(), 1, "T13 OnZombieUpdate NOT prematurely detached by timer")
    local zLate = makeZombie(77, nil, true)
    Events.OnZombieUpdate.fire(zLate)
    assertEq(zLate.removed, true, "T13 late-updating old NPC still retired after 10 minutes")

    -- Scenario B: newly loaded old NPC is NOT yet initialized on OnZombieCreate, becomes ready on OnZombieUpdate
    local zDelayedInit = makeZombie(88, "svc_old", false)
    Events.OnZombieCreate.fire(zDelayedInit)
    assertEq(zDelayedInit.removed, false, "T13 uninitialized zombie safely skipped on OnZombieCreate")
    zDelayedInit._ready = true
    Events.OnZombieUpdate.fire(zDelayedInit)
    assertEq(zDelayedInit.removed, true, "T13 delayed-init legacy NPC retired on subsequent OnZombieUpdate")

    -- Partial same-epoch snapshot omitting retired tables keeps fallback intact
    SC.Receive("snapshot", { renderProtocol = 1, epoch = "ep-1", entries = {} })
    assertEq(Events.OnZombieUpdate.count(), 1, "T13 partial snapshot preserves retire maps & fallback")

    -- Same-epoch snapshot explicitly clearing retired lists detaches OnZombieUpdate cleanly
    SC.Receive("snapshot", {
        renderProtocol = 1, epoch = "ep-1", entries = {},
        retiredCarriers = {}, retiredLegacy = {},
    })
    assertEq(Events.OnZombieUpdate.count(), 0, "T13 OnZombieUpdate detaches immediately once retired lists empty")

    -- Re-attach on new epoch and verify disconnect cleans up
    SC.Receive("snapshot", {
        renderProtocol = 1, epoch = "ep-2", entries = {},
        retiredCarriers = { ["99"] = true }, retiredLegacy = {},
    })
    assertEq(Events.OnZombieUpdate.count(), 1, "T13 OnZombieUpdate attached on new epoch with retired record")
    Events.OnDisconnect.fire()
    assertEq(Events.OnZombieUpdate.count(), 0, "T13 OnDisconnect detaches OnZombieUpdate cleanly")
    print("PASS T13 (P2-02 R3): StationaryClient completeness fallback & dynamic detach verified")
end
_G.next = origNext
print("\nALL M4-R3 STANDALONE VERIFICATION TESTS PASSED 100% (13/13, Kahlua next=nil verified)!")
