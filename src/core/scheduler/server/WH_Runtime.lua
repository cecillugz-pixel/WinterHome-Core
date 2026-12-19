-- WinterHome Core: unified zero-idle dual-lane scheduler, OnClientCommand router, and versioned snapshot cache.
-- M3-R2:
--   P1-01: Initialize lastTickNowMs on registration so pre-first-tick clock rollback rebases immediately.
--   P1-02: Fail-closed (return false, no ghost task) when engine event is unavailable; re-wake attaches cleanly once ready.
--   P2-01: Snapshot exact task reference in due queue so same-tick replacement never fires the new task early.
--   100% Kahlua B42 compatible (zero next(), zero os.time/os.clock).
if isClient and isClient() then return {} end

WH_Runtime = WH_Runtime or {}
local R = WH_Runtime

local function nowMs()
    if type(getTimestampMs) == "function" then
        return getTimestampMs()
    end
    if type(getTimestamp) == "function" then
        return getTimestamp() * 1000
    end
    return 0
end

-- 1. Dual-lane zero-idle scheduler (game OnTick + OnTickEvenPaused).
local function createLane(getEvent)
    local tasks = {}
    local taskCount = 0
    local attached = false
    local nearestNextRunMs = 0
    local zeroIntervalCount = 0
    local lastTickNowMs = 0
    local laneTick

    local function detachIfEmpty()
        if taskCount <= 0 and attached then
            local ev = getEvent()
            if ev and type(ev.Remove) == "function" then
                pcall(ev.Remove, laneTick)
            end
            attached = false
            nearestNextRunMs = 0
            zeroIntervalCount = 0
            lastTickNowMs = 0
        end
    end

    local function recomputeNearest()
        if zeroIntervalCount > 0 then
            nearestNextRunMs = 0
            return
        end
        local minAt = nil
        for _, t in pairs(tasks) do
            if minAt == nil or t.nextRunMs < minAt then
                minAt = t.nextRunMs
            end
        end
        nearestNextRunMs = minAt or 0
    end

    laneTick = function()
        if taskCount <= 0 then
            detachIfEmpty()
            return
        end
        local now = nowMs()
        -- P1-01: lastTickNowMs is initialized at registration time, so even a rollback BEFORE the first tick is caught.
        local jumpedBack = (lastTickNowMs > 0 and now < lastTickNowMs)
        lastTickNowMs = now

        if not jumpedBack and zeroIntervalCount == 0 and nearestNextRunMs > 0 and now < nearestNextRunMs then
            return
        end

        local due = nil
        local minNext = nil
        for id, t in pairs(tasks) do
            if t.intervalMs == 0 then
                due = due or {}
                due[#due + 1] = { id = id, task = t }
            else
                if jumpedBack or t.nextRunMs > now + t.intervalMs then
                    t.nextRunMs = now + t.intervalMs
                end
                if now >= t.nextRunMs then
                    t.nextRunMs = now + t.intervalMs
                    due = due or {}
                    due[#due + 1] = { id = id, task = t }
                end
                if minNext == nil or t.nextRunMs < minNext then
                    minNext = t.nextRunMs
                end
            end
        end

        if due then
            for i = 1, #due do
                local entry = due[i]
                local id = entry.id
                local t = entry.task
                -- P2-01: Verify exact task identity so same-tick replacement/unregistration never fires the new task early.
                if tasks[id] == t then
                    local ok, keepOrErr = pcall(t.fn, now)
                    if not ok then
                        print("[WH_Runtime] task '" .. tostring(id) .. "' error: " .. tostring(keepOrErr))
                    elseif keepOrErr == false then
                        if tasks[id] == t then
                            tasks[id] = nil
                            taskCount = taskCount - 1
                            if t.intervalMs == 0 and zeroIntervalCount > 0 then
                                zeroIntervalCount = zeroIntervalCount - 1
                            end
                        end
                    end
                end
            end
            recomputeNearest()
        else
            nearestNextRunMs = (zeroIntervalCount > 0) and 0 or (minNext or 0)
        end

        detachIfEmpty()
    end

    local function ensureAttached()
        if attached then return true end
        local ev = getEvent()
        if not ev or type(ev.Add) ~= "function" then
            return false
        end
        local ok = pcall(ev.Add, laneTick)
        if not ok then return false end
        attached = true
        return true
    end

    local function register(id, intervalMs, fn, keepExisting)
        if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
        -- P1-02: Never register a ghost task if the engine event is not ready yet.
        if not ensureAttached() then
            return false
        end
        local existing = tasks[id]
        if existing and keepExisting then
            return true
        end
        local interval
        if intervalMs == 0 then
            interval = 0
        else
            interval = math.max(50, math.floor(tonumber(intervalMs) or 1000))
        end
        if not existing then
            taskCount = taskCount + 1
        elseif existing.intervalMs == 0 and zeroIntervalCount > 0 then
            zeroIntervalCount = zeroIntervalCount - 1
        end
        if interval == 0 then
            zeroIntervalCount = zeroIntervalCount + 1
        end
        local now = nowMs()
        -- P1-01: Update clock anchor on every registration; if clock rolled back since last anchor,
        -- rebase all existing tasks immediately so multi-task pre-first-tick rollbacks never stall.
        if lastTickNowMs > 0 and now < lastTickNowMs then
            for _, existingTask in pairs(tasks) do
                if existingTask.intervalMs > 0 then
                    existingTask.nextRunMs = now + existingTask.intervalMs
                end
            end
            nearestNextRunMs = 0
        end
        lastTickNowMs = now
        local nextAt = (interval == 0) and 0 or (now + interval)
        tasks[id] = {
            id = id,
            intervalMs = interval,
            nextRunMs = nextAt,
            fn = fn,
        }
        -- P1-01: Always recompute global nearestNextRunMs across all tasks
        -- so registering a long-interval task after rollback never starves shorter tasks.
        recomputeNearest()
        return true
    end

    local function unregister(id)
        local t = tasks[id]
        if t then
            tasks[id] = nil
            taskCount = taskCount - 1
            if t.intervalMs == 0 and zeroIntervalCount > 0 then
                zeroIntervalCount = zeroIntervalCount - 1
            end
            recomputeNearest()
        end
        detachIfEmpty()
    end

    local function count()
        return taskCount
    end

    return {
        register = register,
        unregister = unregister,
        count = count,
    }
end

local gameLane = createLane(function()
    return Events and Events.OnTick or nil
end)

local pausedLane = createLane(function()
    return Events and (Events.OnTickEvenPaused or Events.OnTick) or nil
end)

function R.registerTask(id, intervalMs, fn)
    return gameLane.register(id, intervalMs, fn, false)
end

function R.wakeTask(id, intervalMs, fn)
    return gameLane.register(id, intervalMs, fn, true)
end

function R.unregisterTask(id)
    gameLane.unregister(id)
end

function R.activeTaskCount()
    return gameLane.count()
end

function R.registerPausedTask(id, intervalMs, fn)
    return pausedLane.register(id, intervalMs, fn, false)
end

function R.wakePausedTask(id, intervalMs, fn)
    return pausedLane.register(id, intervalMs, fn, true)
end

function R.unregisterPausedTask(id)
    pausedLane.unregister(id)
end

function R.activePausedTaskCount()
    return pausedLane.count()
end

-- P1-02: Zero-polling unified startup retry via existing OnServerStarted / OnGameStart events.
local startupRetries = {}
local hookedServerStarted = false
local hookedGameStart = false

local function runStartupRetries()
    if #startupRetries == 0 then return end
    local remaining = {}
    for i = 1, #startupRetries do
        local fn = startupRetries[i]
        local ok, done = pcall(fn)
        if not (ok and done == true) then
            remaining[#remaining + 1] = fn
        end
    end
    startupRetries = remaining
end

local function ensureStartupHooks()
    if not hookedServerStarted and Events and Events.OnServerStarted and type(Events.OnServerStarted.Add) == "function" then
        if pcall(Events.OnServerStarted.Add, runStartupRetries) then
            hookedServerStarted = true
        end
    end
    if not hookedGameStart and Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        if pcall(Events.OnGameStart.Add, runStartupRetries) then
            hookedGameStart = true
        end
    end
end

function R.onStartupRetry(retryFn)
    if type(retryFn) ~= "function" then return false end
    local ok, done = pcall(retryFn)
    if ok and done == true then
        return true
    end
    startupRetries[#startupRetries + 1] = retryFn
    ensureStartupHooks()
    return false
end

-- 2. Unified OnClientCommand dispatcher with optional per-player cooldown throttle + disconnect cleanup.
local routes = {}
local commandAttached = false

local function onClientCommand(moduleName, command, player, args)
    local modRoutes = routes[moduleName]
    if not modRoutes then return end
    local entry = modRoutes[command] or modRoutes["*"]
    if not entry then return end

    if entry.cooldownMs and entry.cooldownMs > 0 and player then
        local pKey = tostring(player.getUsername and player:getUsername() or "anon")
        local now = nowMs()
        local last = entry.lastCall[pKey] or 0
        if now - last < entry.cooldownMs then
            return
        end
        entry.lastCall[pKey] = now
    end

    local ok, err = pcall(entry.handler, player, args or {}, command, moduleName)
    if not ok then
        print("[WH_Runtime] command " .. tostring(moduleName) .. "." .. tostring(command) .. " error: " .. tostring(err))
    end
end

function R.evictPlayer(playerOrName)
    local pKey = type(playerOrName) == "string" and playerOrName
        or (playerOrName and playerOrName.getUsername and playerOrName:getUsername())
    if not pKey or pKey == "" then return end
    for _, modRoutes in pairs(routes) do
        for _, entry in pairs(modRoutes) do
            if entry.lastCall then entry.lastCall[pKey] = nil end
        end
    end
end

function R.registerCommand(moduleName, command, handler, opts)
    if type(moduleName) ~= "string" or type(command) ~= "string" or type(handler) ~= "function" then
        return false
    end
    routes[moduleName] = routes[moduleName] or {}
    routes[moduleName][command] = {
        handler = handler,
        cooldownMs = opts and tonumber(opts.cooldownMs) or 0,
        lastCall = {},
    }
    if not commandAttached and Events and Events.OnClientCommand then
        Events.OnClientCommand.Add(onClientCommand)
        if Events.OnPlayerDisconnect then
            Events.OnPlayerDisconnect.Add(R.evictPlayer)
        end
        commandAttached = true
    end
    return true
end

function R.dispatchCommand(moduleName, command, player, args)
    onClientCommand(moduleName, command, player, args)
end

-- 3. Versioned snapshot cache (eliminates redundant per-request catalog/state rebuilds).
function R.createSnapshotCache(builder)
    assert(type(builder) == "function", "WH_Runtime: builder must be a function")
    local cache = {
        version = 0,
        dirty = true,
        value = nil,
    }
    function cache:get()
        if self.dirty then
            self.value = builder()
            self.dirty = false
            self.version = self.version + 1
        end
        return self.value, self.version
    end
    function cache:invalidate()
        self.dirty = true
    end
    function cache:getVersion()
        return self.version
    end
    return cache
end

R.nowMs = nowMs
return R
