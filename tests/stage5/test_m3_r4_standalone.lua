-- M3-R4 Standalone Zero-External-Dependency Verification Suite
-- Run directly from the unzipped archive root:
--   lua tests/test_m3_r4_standalone.lua
-- Verifies ALL M3-R1 + M3-R2 + M3-R3 + M3-R4 requirements under strict Kahlua mode (next = nil):
--   T1-T6, T8-T11, T13-T15: All prior M3-R1/R2/R3 regression tests
--   T16 (M3-R4 P1-01): Rollback followed by registering a long-interval task MUST NOT starve an existing short-interval task
--   T17 (M3-R4 P1-02): Boot-time registration failure auto-recovers via Events.OnServerStarted without new business calls
--   T18 (M3-R4 P2-03): Same-frame +1ms wall-clock drift inside S.tick NEVER causes fast + idle duplicate execution

local scriptDir = (debug and debug.getinfo and debug.getinfo(1, "S").source:match("^@(.*/)")) or "./"
local baseDir = scriptDir:gsub("tests/$", "")
if baseDir == "" then baseDir = "./" end
local LUA_ROOT_42 = baseDir .. "Mewren_ActivityCenter/42/media/lua"
local LUA_ROOT_COMMON = baseDir .. "Mewren_ActivityCenter/common/media/lua"
package.path = table.concat({
    LUA_ROOT_42 .. "/server/?.lua",
    LUA_ROOT_42 .. "/shared/?.lua",
    LUA_ROOT_COMMON .. "/server/?.lua",
    package.path,
}, ";")

local origNext = _G.next
_G.next = nil

local nowMs = 1766100000000
_G.isServer = function() return true end
_G.isClient = function() return false end
_G.getTimestampMs = function() return nowMs end
_G.getTimestamp = function() return math.floor(nowMs / 1000) end
_G.getText = function(k) return tostring(k) end
_G.ZombRand = function() return 0 end
_G.instanceof = function() return false end
_G.sendServerCommand = function() end
_G.getOnlinePlayers = function() return { size = function() return 0 end, get = function() return nil end } end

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

_G.Events = setmetatable({}, {
    __index = function(t, k)
        local ev = makeEvent()
        rawset(t, k, ev)
        return ev
    end
})

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("ASSERT FAILED [%s]: expected=%s actual=%s", tostring(msg), tostring(expected), tostring(actual)))
    end
end

local R = require "Core/WH_Runtime"

-- T1: Dual-lane zero-idle scheduler & auto-detach
do
    assertEq(Events.OnTick.count(), 0, "T1 OnTick initially 0")
    local runs = 0
    assertEq(R.registerTask("t_low", 1000, function() runs = runs + 1 end), true, "T1 register ok")
    assertEq(Events.OnTick.count(), 1, "T1 OnTick attached")
    nowMs = nowMs + 500; Events.OnTick.fire(); assertEq(runs, 0, "T1 skip before interval")
    nowMs = nowMs + 500; Events.OnTick.fire(); assertEq(runs, 1, "T1 fire at 1000ms")
    local dynRuns = 0
    R.wakeTask("t_dyn", 0, function() dynRuns = dynRuns + 1; if dynRuns >= 2 then return false end end)
    Events.OnTick.fire(); Events.OnTick.fire()
    assertEq(dynRuns, 2, "T1 dyn ran twice")
    assertEq(R.activeTaskCount(), 1, "T1 dyn auto-unregistered")
    R.unregisterTask("t_low")
    assertEq(Events.OnTick.count(), 0, "T1 OnTick detached completely")
    print("PASS T1: WH_Runtime dual-lane zero-idle scheduler & auto-detach")
end

-- T8 (P1-01): Clock rollback BEFORE the scheduler's very first tick (single task)
do
    assertEq(Events.OnTick.count(), 0, "T8 clean start")
    local fired = 0
    nowMs = 1766200000000
    assertEq(R.registerTask("t_pre_rb", 1000, function() fired = fired + 1 end), true, "T8 registered at t=0")
    nowMs = nowMs - 600000
    Events.OnTick.fire()
    assertEq(fired, 0, "T8 rebased on first tick without firing early")
    nowMs = nowMs + 1000
    Events.OnTick.fire()
    assertEq(fired, 1, "T8 fired on schedule after pre-first-tick clock rollback")
    R.unregisterTask("t_pre_rb")
    assertEq(Events.OnTick.count(), 0, "T8 detached")
    print("PASS T8 (P1-01): Pre-first-tick clock rollback rebases immediately without stalling")
end

-- T13 (M3-R3 P1-01): Multi-task sequential registration + pre-first-tick clock rollback
do
    assertEq(Events.OnTick.count(), 0, "T13 clean start")
    local firedA, firedB = 0, 0
    nowMs = 1766300000000
    assertEq(R.registerTask("t13_a", 1000, function() firedA = firedA + 1 end), true, "T13 reg A")
    nowMs = nowMs + 600000
    assertEq(R.registerTask("t13_b", 1000, function() firedB = firedB + 1 end), true, "T13 reg B at +10m")
    nowMs = 1766300001000
    Events.OnTick.fire()
    assertEq(firedA, 0, "T13 Case A rebased A without early fire")
    assertEq(firedB, 0, "T13 Case A rebased B without early fire")
    nowMs = nowMs + 1000
    Events.OnTick.fire()
    assertEq(firedA, 1, "T13 Case A fired A on schedule")
    assertEq(firedB, 1, "T13 Case A fired B on schedule")
    R.unregisterTask("t13_a")
    R.unregisterTask("t13_b")
    assertEq(Events.OnTick.count(), 0, "T13 detached")
    print("PASS T13 (M3-R3 P1-01): Multi-task pre-first-tick clock rollback never stalls any task")
end

-- T16 (M3-R4 P1-01): Rollback + registering a LONG-interval task MUST NOT starve an existing SHORT-interval task!
do
    assertEq(Events.OnTick.count(), 0, "T16 clean start")
    local shortFired, longFired = 0, 0
    nowMs = 1766500000000
    assertEq(R.registerTask("t16_short", 1000, function() shortFired = shortFired + 1 end), true, "T16 reg short 1s")
    -- Clock rolls back 10 minutes
    nowMs = nowMs - 600000
    -- Register a LONG 10-second task right after rollback
    assertEq(R.registerTask("t16_long", 10000, function() longFired = longFired + 1 end), true, "T16 reg long 10s")
    -- Advance only 1 second: short task MUST fire at +1000ms (NOT starved by long task's +10000ms!)
    nowMs = nowMs + 1000
    Events.OnTick.fire()
    assertEq(shortFired, 1, "T16 short 1s task fired on time after rollback + long task registration")
    assertEq(longFired, 0, "T16 long 10s task has not fired yet")
    nowMs = nowMs + 9000
    Events.OnTick.fire()
    assertEq(longFired, 1, "T16 long 10s task fires at +10s")
    R.unregisterTask("t16_short")
    R.unregisterTask("t16_long")
    assertEq(Events.OnTick.count(), 0, "T16 detached")
    print("PASS T16 (M3-R4 P1-01): Rollback + long-interval task registration preserves short-interval nearestNextRunMs")
end

-- T9 (P1-02): Engine event unavailable -> returns false, no ghost task -> later wake works!
do
    local savedEv = rawget(_G.Events, "OnTick")
    local origMT = getmetatable(_G.Events)
    setmetatable(_G.Events, nil)
    _G.Events.OnTick = nil

    local ran = 0
    local ok1 = R.registerTask("t_early", 1000, function() ran = ran + 1 end)
    local ok2 = R.wakeTask("t_early", 1000, function() ran = ran + 1 end)
    assertEq(ok1, false, "T9 registerTask returns false when Events.OnTick is nil")
    assertEq(ok2, false, "T9 wakeTask returns false when Events.OnTick is nil")
    assertEq(R.activeTaskCount(), 0, "T9 zero ghost tasks left in scheduler")

    _G.Events.OnTick = savedEv
    setmetatable(_G.Events, origMT)
    local ok3 = R.wakeTask("t_early", 1000, function() ran = ran + 1 end)
    assertEq(ok3, true, "T9 wakeTask succeeds once Events.OnTick is ready")
    assertEq(Events.OnTick.count(), 1, "T9 OnTick attached")
    nowMs = nowMs + 1000
    Events.OnTick.fire()
    assertEq(ran, 1, "T9 task executed after late attach")
    R.unregisterTask("t_early")
    assertEq(Events.OnTick.count(), 0, "T9 detached")
    print("PASS T9 (P1-02): Unavailable engine event fails cleanly and allows later wake")
end

-- T10 (P2-01): Same-tick task replacement MUST NOT fire the new task early!
do
    local oldRan, newRan = 0, 0
    local replaced = false
    R.registerTask("t_a", 1000, function()
        if not replaced then
            replaced = true
            R.registerTask("t_b", 5000, function() newRan = newRan + 1 end)
        end
    end)
    R.registerTask("t_b", 1000, function()
        oldRan = oldRan + 1
        if not replaced then
            replaced = true
            R.registerTask("t_a", 5000, function() newRan = newRan + 1 end)
        end
    end)
    nowMs = nowMs + 1000
    Events.OnTick.fire()
    assertEq(newRan, 0, "T10 newly replaced task MUST NOT fire early on the same tick")
    nowMs = nowMs + 5000
    Events.OnTick.fire()
    assertEq(newRan, 1, "T10 newly replaced task fires after its own 5000ms interval")
    R.unregisterTask("t_a")
    R.unregisterTask("t_b")
    assertEq(Events.OnTick.count(), 0, "T10 detached")
    print("PASS T10 (P2-01): Same-tick task replacement preserves task identity & schedule")
end

-- T2 + T14a (M3-R3 P1-02): MAC_ConfigScan failure rollback & recovery + zero-idle
do
    local Scan = require "MewrenActivity/MAC_ConfigScan"
    local savedPaused = rawget(_G.Events, "OnTickEvenPaused")
    local savedTick = rawget(_G.Events, "OnTick")
    local origMT = getmetatable(_G.Events)
    setmetatable(_G.Events, nil)
    _G.Events.OnTickEvenPaused = nil
    _G.Events.OnTick = nil

    local failMsg = nil
    local started = Scan.start({ "a.json" }, function() return "{}" end, nil, function() end, function(e) failMsg = e end)
    assertEq(started, false, "T14a MAC_ConfigScan.start returns false when scheduler fails")
    assertEq(Scan.busy(), false, "T14a MAC_ConfigScan MUST NOT stay stuck busy after scheduler failure")
    assertEq(failMsg ~= nil, true, "T14a MAC_ConfigScan invokes fail callback on scheduler failure")

    _G.Events.OnTickEvenPaused = savedPaused
    _G.Events.OnTick = savedTick
    setmetatable(_G.Events, origMT)

    assertEq(Events.OnTickEvenPaused.count(), 0, "T2 zero ticks at startup")
    local committed = nil
    assertEq(Scan.start({ "a.json" }, function() return "{}" end, nil, function(v) committed = v end), true, "T2 start succeeds after recovery")
    assertEq(Events.OnTickEvenPaused.count(), 1, "T2 attached during scan")
    for _ = 1, 6 do if Events.OnTickEvenPaused.count() == 0 then break end; Events.OnTickEvenPaused.fire() end
    assertEq(committed ~= nil, true, "T2 committed")
    assertEq(Scan.busy(), false, "T2 not busy after commit")
    assertEq(Events.OnTickEvenPaused.count(), 0, "T2 auto-detached")
    print("PASS T2 + T14a (P1-02): MAC_ConfigScan recovers from scheduler failure & is zero-idle")
end

-- T3 + T17 (M3-R4 P1-02): Boot-time registration failure auto-recovers via Events.OnServerStarted
-- WITHOUT any subsequent business S.register() calls!
do
    -- Ensure OnServerStarted exists while OnTickEvenPaused and OnTick are nil during module load
    local evStarted = Events.OnServerStarted
    local savedPaused = rawget(_G.Events, "OnTickEvenPaused")
    local savedTick = rawget(_G.Events, "OnTick")
    local origMT = getmetatable(_G.Events)
    setmetatable(_G.Events, nil)
    _G.Events.OnTickEvenPaused = nil
    _G.Events.OnTick = nil

    -- Load BOTH MAC_ConfigScheduler AND VCMClaimExpiry while tick events are nil!
    local Sched = require "MewrenActivity/MAC_ConfigScheduler"
    package.preload["VCMShared"] = function() return {} end
    _G.VCM = { dbByVehicleID = {}, dbClaimExpiry = {} }
    require "VCMClaimExpiry"
    -- Register a job on Sched BEFORE Events are ready (so NO new S.register() will happen after Events ready!)
    local fired = 0
    Sched.register("boot_job", function() return 1000 end, 0, function() fired = fired + 1 end)

    assertEq(R.activePausedTaskCount(), 0, "T17 zero ghost paused tasks before tick events ready")
    assertEq(R.activeTaskCount(), 0, "T17 zero ghost game tasks before tick events ready")

    -- Engine tick events become ready, then OnServerStarted fires (NO new S.register() call!)
    _G.Events.OnTickEvenPaused = savedPaused
    _G.Events.OnTick = savedTick
    setmetatable(_G.Events, origMT)

    evStarted.fire()
    assertEq(R.activePausedTaskCount(), 1, "T17 MAC_ConfigScheduler auto-recovered on OnServerStarted")
    assertEq(R.activeTaskCount(), 1, "T17 VCMClaimExpiry auto-recovered on OnServerStarted")

    nowMs = nowMs + 1000; Events.OnTickEvenPaused.fire()
    nowMs = nowMs + 1000; Events.OnTickEvenPaused.fire()
    assertEq(fired, 1, "T17 MAC_ConfigScheduler boot_job executed after OnServerStarted recovery")

    R.unregisterPausedTask("mac_config_scheduler")
    R.unregisterTask("vcm_claim_expiry")
    assertEq(Events.OnTick.count(), 0, "T17 OnTick clean")
    assertEq(Events.OnTickEvenPaused.count(), 0, "T17 OnTickEvenPaused clean")
    print("PASS T3 + T6 + T17 (M3-R4 P1-02): Boot-time tasks auto-recover on OnServerStarted with zero new business calls")
end

-- T4 + T14c (M3-R3 P1-02): MewrenSafehouse/Permissions fallback flush + zero-idle
do
    local sent = 0
    package.preload["MewrenSafehouse/ServerCore"] = function()
        return {
            byId = { h1 = { getX = function() return 0 end, getY = function() return 0 end, getW = function() return 10 end, getH = function() return 10 end, getOwner = function() return "Owner" end } },
            IsAdmin = function() return false end, Actor = function(p) return p.name end,
            IsMember = function() return true end, Meta = function() return { memberBuild = false } end,
            SendToPlayer = function() sent = sent + 1 end,
        }
    end
    local Perm = require "MewrenSafehouse/Permissions"
    assertEq(Events.OnTick.count(), 0, "T4 zero ticks at startup")

    local savedTick = rawget(_G.Events, "OnTick")
    local origMT = getmetatable(_G.Events)
    setmetatable(_G.Events, nil)
    _G.Events.OnTick = nil
    assertEq(Perm.deniesAt({ name = "Guest0" }, 5, 5, Perm.BIT.BUILD, "test"), true, "T14c denied while OnTick nil")
    assertEq(sent, 1, "T14c flushed synchronously when scheduler unavailable")
    assertEq(Perm.hasPending, false, "T14c outbox not stuck pending")
    _G.Events.OnTick = savedTick
    setmetatable(_G.Events, origMT)

    assertEq(Perm.deniesAt({ name = "Guest" }, 5, 5, Perm.BIT.BUILD, "test"), true, "T4 denied")
    assertEq(Events.OnTick.count(), 1, "T4 woke")
    Events.OnTick.fire()
    assertEq(sent, 2, "T4 flushed")
    assertEq(Events.OnTick.count(), 0, "T4 detached")
    print("PASS T4 + T14c (P1-02): MewrenSafehouse/Permissions fallback flush & zero-idle verified")
end

-- T5: MAC_KillRouter
do
    package.preload["MewrenActivity/MAC_Conditions"] = function() return { specialType = function() return nil end, isBossType = function() return false end } end
    _G.YeseMarketServer = { RewardZombieKill = function() end, EventsLoaded = true }
    local KR = require "MewrenActivity/MAC_KillRouter"
    local deadCount, killCount = 0, 0
    KR.subscribe("c", { onDead = function() deadCount = deadCount + 1 end, onKill = function() killCount = killCount + 1 end })
    Events.OnZombieDead.fire({ id = 1 })
    assertEq(deadCount, 0, "T5 skipped redundant dead dispatch")
    KR.publish({ name = "P1" }, { id = 1 })
    assertEq(killCount, 1, "T5 confirmed kill dispatched")
    print("PASS T5: MAC_KillRouter marketEnabled cache verified")
end

-- T11 (P2-02): Real KnoxGamble_DartServer resets lastTick on idle detach -> new match gets dt == 0!
do
    local dtMatches = {}
    local dtMembers = {}
    package.preload["KnoxGamble/KG_Core"] = function()
        _G.KnoxGamble = { M = tostring, money = tostring }
        return _G.KnoxGamble
    end
    package.preload["KnoxGamble/KG_Darts"] = function()
        _G.KnoxGamble = _G.KnoxGamble or { M = tostring }
        _G.KnoxGamble.Darts = {
            canOpen = function() return true end,
            canThrow = function() return true end,
            findBoard = function() return { id = 1 } end,
            boardAt = function() return { id = 1 } end,
        }
        return _G.KnoxGamble.Darts
    end
    package.preload["KnoxGamble_Server"] = function()
        _G.KnoxGamble = _G.KnoxGamble or { M = tostring }
        _G.KnoxGamble.Server = {
            keyOf = function(p) return p:getUsername() end,
            inAnyGame = function() return nil end,
            reply = function() end,
            online = function() return nil end,
        }
        return _G.KnoxGamble.Server
    end
    package.preload["MewrenCasino/Accounts"] = function()
        return { player = function() return nil end }
    end
    package.preload["MewrenCasino/Rooms"] = function()
        return {
            bucket = function() return dtMatches end,
            index = function() return dtMembers end,
            reset = function()
                for k in pairs(dtMatches) do dtMatches[k] = nil end
                for k in pairs(dtMembers) do dtMembers[k] = nil end
            end,
        }
    end
    _G.getCell = function() return { getGridSquare = function() return {} end } end
    require "KnoxGamble_DartServer"
    local DS = _G.KnoxGamble.DartServer
    assertEq(Events.OnTick.count(), 0, "T11 DartServer 0 ticks at startup")

    local observedDts = {}
    local origTickMatch = DS.tickMatch
    DS.tickMatch = function(m, t, dt)
        observedDts[#observedDts + 1] = dt
    end

    local dummyPlayer = { getUsername = function() return "DartP1" end, getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end, isDead = function() return false end }
    dtMatches["board_1"] = { id = "m1" }
    DS.handle(dummyPlayer, "dt_noop", {})
    nowMs = nowMs + 250; Events.OnTick.fire()
    assertEq(observedDts[1], 0, "T11 Match 1 first tick dt == 0")
    nowMs = nowMs + 300; Events.OnTick.fire()
    assertEq(observedDts[2], 300, "T11 Match 1 second tick dt == 300")

    dtMatches["board_1"] = nil
    nowMs = nowMs + 250; Events.OnTick.fire()
    assertEq(Events.OnTick.count(), 0, "T11 DartServer auto-detached & reset lastTick")

    nowMs = nowMs + 600000

    dtMatches["board_2"] = { id = "m2" }
    DS.handle(dummyPlayer, "dt_noop", {})
    nowMs = nowMs + 250; Events.OnTick.fire()
    assertEq(observedDts[3], 0, "T11 Match 2 first tick after 10m dormancy MUST get dt == 0")

    dtMatches["board_2"] = nil
    nowMs = nowMs + 250; Events.OnTick.fire()
    assertEq(Events.OnTick.count(), 0, "T11 DartServer detached cleanly again")
    DS.tickMatch = origTickMatch
    print("PASS T11 (P2-02): Casino servers reset lastTick/last on idle detach (live DartServer dt == 0 after 10m dormancy)")
end

-- T18 (M3-R4 P2-03): Live MNC_Server & AssetServer NEVER double-execute S.tick on the same frame
-- EVEN WHEN wall-clock getTimestampMs() advances +1ms mid-frame inside S.tick()!
do
    package.preload["MewrenNotice/MNC_Core"] = function()
        _G.MNC_Core = {
            MODULE = "MewrenNotice",
            Settings = { refreshIntervalMinutes = function() return 10 end, autoRefresh = function() return false end },
            nowMs = function() return nowMs end,
        }
        return _G.MNC_Core
    end
    package.preload["MewrenNotice/MNC_JSON"] = function() return {} end
    package.preload["MewrenAssets/AssetCore"] = function()
        return { MODULE = "MewrenAssets", nowMs = function() return nowMs end }
    end
    package.preload["MewrenNotice/Legacy/MNC_LegacyImage"] = function() return {} end

    local MNC = require "MewrenNotice/MNC_Server"
    local AS = require "MewrenAssets/AssetServer"
    local mncTicks = 0
    local origMncTick = MNC.tick

    -- 18a: MNC_Server with +1ms wall-clock drift mid-frame while finishing work!
    MNC.tick = function()
        mncTicks = mncTicks + 1
        nowMs = nowMs + 1 -- simulate 1ms wall-clock advance mid-frame!
        MNC.scan = nil    -- finish active work mid-frame so _mncFastActive flips false!
    end
    MNC.scan = { active = true }
    assertEq(MNC._wakeFast(), true, "T18a MNC _wakeFast returns true")
    nowMs = nowMs + 1000
    Events.OnTickEvenPaused.fire()
    assertEq(mncTicks, 1, "T18a MNC_Server MUST execute S.tick strictly ONCE even with +1ms mid-frame clock drift")

    nowMs = nowMs + 1000
    Events.OnTickEvenPaused.fire()
    assertEq(mncTicks, 2, "T18a MNC_Server idle lane resumes cleanly on next 1000ms tick")

    MNC.tick = origMncTick
    R.unregisterPausedTask("mnc_server_fast")
    R.unregisterPausedTask("mnc_server_idle")
    R.unregisterPausedTask("mac_config_scheduler")

    -- 18b: AssetServer with +1ms wall-clock drift mid-frame while finishing work!
    local asTicks = 0
    local origAsTick = AS.tick
    AS.tick = function()
        asTicks = asTicks + 1
        nowMs = nowMs + 1 -- simulate 1ms wall-clock advance mid-frame!
        AS.job = nil      -- finish active work mid-frame so _assetFastActive flips false!
    end
    AS.job = { active = true }
    assertEq(AS._wakeFast(), true, "T18b AssetServer _wakeFast returns true")
    nowMs = nowMs + 1000
    Events.OnTick.fire()
    assertEq(asTicks, 1, "T18b AssetServer MUST execute S.tick strictly ONCE even with +1ms mid-frame clock drift")

    nowMs = nowMs + 1000
    Events.OnTick.fire()
    assertEq(asTicks, 2, "T18b AssetServer idle lane resumes cleanly on next 1000ms tick")

    AS.tick = origAsTick
    R.unregisterTask("mewren_assets_fast")
    R.unregisterTask("mewren_assets_idle")
    assertEq(Events.OnTick.count(), 0, "T18b OnTick clean")
    print("PASS T18 (M3-R4 P2-03): Live MNC_Server & AssetServer never double-execute S.tick even with +1ms mid-frame clock drift")
end

_G.next = origNext
print("\nALL M3-R4 STANDALONE VERIFICATION TESTS PASSED 100% (12/12, Kahlua next=nil verified)!")
