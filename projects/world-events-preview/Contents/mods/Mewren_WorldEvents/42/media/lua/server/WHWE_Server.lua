-- Minimal, authoritative shared event service. No combat or zombie implementation here.
if isClient and isClient() then return end
local C = require "WHWE_Config"
if WHWE_Server and WHWE_Server.loaded then return end
WHWE_Server = WHWE_Server or {}
local S = WHWE_Server
S.loaded = true
local state
local bossSpawner
local bossCleanup
local pendingRetry = {}

local function log(message) print("[MewrenWorldEvents] " .. tostring(message)) end
local function clock()
    return getTimestampMs()
end
local function integer(value)
    local n = tonumber(value)
    if n and n == n and n ~= math.huge and n ~= -math.huge then return math.floor(n) end
    return nil
end
local function minutes(value)
    return math.max(60000, (integer(value) or 1) * 60000)
end
local function config(kind)
    return kind == "airdrop" and C.airdrop or (kind == "boss" and C.boss or nil)
end
local function onlinePlayers()
    return getOnlinePlayers and getOnlinePlayers() or nil
end
local function serialize(e)
    if not e then return nil end
    return { id=e.id, kind=e.kind, x=e.x, y=e.y, z=e.z,
        name=e.name, phase=e.phase, starts=e.starts, expires=e.expires }
end
local function deliver(player, command, payload)
    if player and isServer and isServer() then
        sendServerCommand(player, C.module, command, payload)
    elseif WHWE_Client and WHWE_Client.onServerCommand then
        WHWE_Client.onServerCommand(C.module, command, payload)
    end
end
local function broadcast(command, payload)
    local players = onlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then deliver(p, command, payload) end
        end
    elseif not (isServer and isServer()) then
        deliver(nil, command, payload)
    end
end
local function sendState(player)
    local current = {}
    for _, kind in ipairs({"airdrop", "boss"}) do
        if state.active[kind] then current[#current + 1] = serialize(state.active[kind]) end
    end
    deliver(player, "State", { active = current })
end
local function prepare()
    if state then return state end
    if not ModData or not ModData.getOrCreate then return nil end
    state = ModData.getOrCreate(C.saveKey)
    state.active = type(state.active) == "table" and state.active or {}
    state.nextAt = type(state.nextAt) == "table" and state.nextAt or {}
    state.deferred = type(state.deferred) == "table" and state.deferred or {}
    state.seq = integer(state.seq) or 0
    local now = clock()
    for _, kind in ipairs({"airdrop", "boss"}) do
        if not integer(state.nextAt[kind]) then
            state.nextAt[kind] = now + minutes(config(kind).intervalMinutes)
        end
    end
    return state
end
local function pickPoint()
    local points = C.points
    if type(points) ~= "table" then return nil end
    local valid = {}
    for index, point in ipairs(points) do
        if type(point) == "table" and integer(point.x) and integer(point.y) and integer(point.z or 0) then
            valid[#valid + 1] = index
        end
    end
    if #valid == 0 then return nil end
    if #valid > 1 then
        for i = #valid, 1, -1 do
            if valid[i] == state.lastPoint then table.remove(valid, i) end
        end
    end
    local roll = ZombRand and (ZombRand(#valid) + 1) or math.random(#valid)
    local index = valid[roll]
    return points[index], index
end
local function squareAt(e)
    local cell = getCell and getCell() or nil
    return cell and cell:getGridSquare(e.x, e.y, e.z) or nil
end
local function findDrop(square, id)
    if not square or not square.getWorldObjects then return nil end
    local objects = square:getWorldObjects()
    if not objects then return nil end
    for i=0,objects:size()-1 do
        local object=objects:get(i)
        local item=object and object.getItem and object:getItem() or nil
        local md=item and item.getModData and item:getModData() or nil
        if md and md.WHWE_eventId == id then return object end
    end
    return nil
end
local function createDrop(e, square)
    local existing = findDrop(square, e.id)
    if existing then return true end
    local item = InventoryItemFactory and InventoryItemFactory.CreateItem(C.airdrop.containerType)
    if not item or not item.getItemContainer then return false, "invalid_container_type" end
    local inventory = item:getItemContainer()
    if not inventory then return false, "container_has_no_inventory" end
    for _, entry in ipairs(C.airdrop.loot or {}) do
        local itemType = type(entry) == "table" and entry.item or nil
        local count = math.min(100, math.max(0, integer(entry.count) or 0))
        for _ = 1, count do
            local loot = itemType and InventoryItemFactory.CreateItem(itemType) or nil
            if loot then inventory:AddItem(loot) else log("skipped invalid loot: " .. tostring(itemType)); break end
        end
    end
    item:getModData().WHWE_eventId = e.id
    local object = square:AddWorldInventoryItem(item, 0.5, 0.5, 0)
    if not object then return false, "world_item_creation_failed" end
    return true
end
local function materialize(e)
    if e.phase ~= "pending" then return end
    local square = squareAt(e)
    if not square then return end -- Do not force-load unloaded world chunks.
    local success, result, why
    if e.kind == "airdrop" then
        success, result, why = pcall(createDrop, e, square)
    elseif e.kind == "boss" then
        if not bossSpawner then return end
        success, result, why = pcall(bossSpawner, serialize(e), square)
    end
    if not success or not result then
        if not pendingRetry[e.id] or clock() - pendingRetry[e.id] > 60000 then
            log("spawn deferred " .. e.id .. ": " .. tostring(success and why or result))
            pendingRetry[e.id] = clock()
        end
        return
    end
    e.phase = "spawned" -- Persisted; never spawn again when a chunk reloads.
    if e.kind == "boss" and type(why) == "string" then e.externalId = why end
    broadcast("Updated", {event = serialize(e)})
    log("spawned " .. e.id)
end
local function cleanupDeferred()
    for i = #state.deferred, 1, -1 do
        local e = state.deferred[i]
        if e.kind == "airdrop" then
            local square = squareAt(e)
            if square then
                local obj = findDrop(square, e.id)
                if obj then
                    local ok, err = pcall(function() obj:removeFromWorld(); obj:removeFromSquare() end)
                    if not ok then log("cleanup failed " .. e.id .. ": " .. tostring(err)) end
                    if ok then table.remove(state.deferred, i) end
                else
                    table.remove(state.deferred, i) -- Loot already removed or collected.
                end
            end
        else
            table.remove(state.deferred, i)
        end
    end
end
function S.endEvent(kind, reason)
    if not prepare() then return false end
    local e = state.active[kind]
    if not e then return false end
    if kind == "airdrop" and e.phase == "spawned" then
        state.deferred[#state.deferred + 1] = serialize(e)
    elseif kind == "boss" and bossCleanup then
        local ok, err = pcall(bossCleanup, serialize(e), e.externalId)
        if not ok then log("boss cleanup error: " .. tostring(err)) end
    end
    state.active[kind] = nil
    broadcast("Ended", { event=serialize(e), reason=reason or "ended" })
    log("ended " .. e.id .. " " .. tostring(reason))
    return true
end
function S.startEvent(kind, override)
    if not prepare() or not C.enabled then return false, "disabled" end
    local spec = config(kind)
    if not spec then return false, "unknown_kind" end
    if state.active[kind] then return false, "already_active" end
    if kind == "boss" and not bossSpawner then return false, "no_boss_adapter" end
    local point, index
    if override then point = override else point, index = pickPoint() end
    if not point then return false, "no_points_configured" end
    local x, y, z = integer(point.x), integer(point.y), integer(point.z or 0)
    if not x or not y or not z then return false, "invalid_point" end
    state.seq = state.seq + 1
    local now = clock()
    local e = { id=tostring(now) .. "_" .. tostring(state.seq), kind=kind, x=x, y=y, z=z,
        name=type(point.name)=="string" and point.name or kind,
        phase="pending", starts=now, expires=now+minutes(spec.lifetimeMinutes) }
    state.active[kind] = e
    if index then state.lastPoint = index end
    state.nextAt[kind] = now + minutes(spec.intervalMinutes)
    broadcast("Started", {event=serialize(e)})
    materialize(e)
    log("started " .. kind .. " " .. e.id .. " at " .. x .. "," .. y .. "," .. z)
    return true, e.id
end
-- Only the infection/zombie mod may register a boss factory and cleanup callback.
function S.registerBossAdapter(spawn, cleanup)
    if type(spawn) ~= "function" then return false end
    bossSpawner = spawn
    bossCleanup = type(cleanup) == "function" and cleanup or nil
    return true
end
function S.bossDefeated(id)
    if not prepare() then return false end
    local active = state.active.boss
    if not active or active.id ~= id then return false end
    return S.endEvent("boss", "defeated")
end
local function canAdmin(player)
    if not player or not player.getAccessLevel then return false end
    local level = tostring(player:getAccessLevel() or "")
    return level ~= "" and level:lower() ~= "none"
end
local function onClientCommand(module, command, player, args)
    if module ~= C.module or not prepare() then return end
    if command == "Request" then sendState(player); return end
    if not canAdmin(player) then return end
    if command == "ForceHere" then
        local x,y,z=integer(player:getX()),integer(player:getY()),integer(player:getZ())
        if x and y and z then
            local ok,reason = S.startEvent("airdrop", { x=x, y=y, z=z, name="Test" })
            deliver(player,"Feedback",{ok=ok, reason=reason})
        end
    elseif command == "Force" then
        local kind = type(args)=="table" and args.kind or "airdrop"
        local ok,reason = S.startEvent(kind)
        deliver(player,"Feedback",{ok=ok,reason=reason})
    elseif command == "Stop" then
        local kind = type(args)=="table" and args.kind or "airdrop"
        local ok = S.endEvent(kind,"admin")
        deliver(player,"Feedback",{ok=ok,reason=ok and "ended" or "no_active"})
    end
end
function S.tick()
    if not prepare() or not C.enabled then return end
    local now = clock()
    for _,kind in ipairs({"airdrop", "boss"}) do
        local active = state.active[kind]
        if active and now >= (integer(active.expires) or now) then
            S.endEvent(kind,"expired")
        elseif active then
            materialize(active)
        else
            local spec = config(kind)
            if spec.enabled and now >= (integer(state.nextAt[kind]) or now) then
                local ok, reason = S.startEvent(kind)
                if not ok then
                    state.nextAt[kind] = now + minutes(spec.intervalMinutes)
                    log("skipped " .. kind .. ": " .. tostring(reason))
                end
            end
        end
    end
    cleanupDeferred()
end
if Events.OnInitGlobalModData then Events.OnInitGlobalModData.Add(prepare) end
if Events.OnServerStarted then Events.OnServerStarted.Add(function() prepare(); S.tick() end) end
if Events.EveryOneMinute then Events.EveryOneMinute.Add(S.tick) end
if Events.OnClientCommand then Events.OnClientCommand.Add(onClientCommand) end
return S
