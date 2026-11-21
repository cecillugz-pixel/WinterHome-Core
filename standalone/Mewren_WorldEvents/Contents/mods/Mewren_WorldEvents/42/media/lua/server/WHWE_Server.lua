-- Lightweight server-authoritative world-event coordinator.
-- Boss entities belong to an external zombie/infection mod; only an adapter lives here.
if isClient and isClient() then return end
local C = require "WHWE_Config"
local Airdrop = require "WHWE_Airdrop"
WHWE_Server = WHWE_Server or {}
local S = WHWE_Server
if S.loaded then return S end
S.loaded = true
local state, bossSpawner, bossCleanup, tyrantAdapter
local BOSS_WARNING_LEAD_MINUTES = 10
local BOSS_HUD_UPDATE_MS = 5000
local BOSS_REWARD_MIN_DAMAGE = 20 -- actual HP, equivalent to 1,000 HUD damage
local bossHudNextAt
local bossPositionReader, bossPositionNextAt, trackedTyrant
local BOSS_POSITION_INTERVAL_MS = 10000
local DAY_MS, UTC8_MS = 86400000, 28800000
local CLEANUP_RETRY_MS, CLEANUP_WINDOW_MS = 60000, 900000
local retryLog = {}
local KINDS = {"airdrop", "boss", "bossTest"}
local PRIVATE_SAFETY_RADIUS = 500 -- A physical Tyrant is never client-instanced.
local PRIVATE_MAX_TESTERS = 8
local function log(msg) print("[MewrenWorldEvents] " .. tostring(msg)) end
local function nowMs() return getTimestampMs() end
local function integer(value)
    local n = tonumber(value)
    if n and n == n and n ~= math.huge and n ~= -math.huge then return math.floor(n) end
end
-- Beijing (UTC+8) wall-clock settings; do not base this on the server timezone.
local function parseBossStartTime(value)
    if type(value) ~= "string" then return nil end
    local hh, mm = value:match("^(%d%d):(%d%d)$")
    hh, mm = tonumber(hh), tonumber(mm)
    if not hh or not mm or hh > 23 or mm > 59 then return nil end
    return hh * 60 + mm
end
local function formatBossStartTime(minutes)
    minutes = integer(minutes) or 1230
    return string.format("%02d:%02d", math.floor(minutes / 60), minutes % 60)
end
local function copyRows(rows, fields)
    local result = {}
    for _, row in ipairs(rows or {}) do
        local rec = {}
        for _, field in ipairs(fields) do rec[field] = row[field] end
        result[#result + 1] = rec
    end
    return result
end
local function copyPoints(rows) return copyRows(rows, {"x", "y", "z", "name"}) end
local function copyLoot(rows) return copyRows(rows, {"item", "count"}) end
local function copyPresets(presets)
    local result = {}
    for _, preset in ipairs(presets or {}) do
        result[#result+1] = {id=preset.id, name=preset.name, loot=copyLoot(preset.loot)}
    end
    return result
end
local function presetById(id)
    for _,preset in ipairs(state.settings.airdrop.presets) do
        if preset.id == id then return preset end
    end
    return nil
end
local function pickPreset(id)
    if id ~= nil then return presetById(id) end
    local pool=state.settings.airdrop.presets
    if #pool==0 then return nil end
    local index=ZombRand and (ZombRand(#pool)+1) or math.random(#pool)
    return pool[index]
end
local function minuteMs(n) return math.max(1, integer(n) or 1) * 60000 end
local function specs(kind)
    if kind=="airdrop" then return state.settings.airdrop end
    if kind=="boss" or kind=="bossTest" then return state.settings.boss end
end
local function serialize(e)
    if not e then return nil end
    return {id=e.id, kind=e.kind, name=e.name, x=e.x, y=e.y, z=e.z,
        phase=e.phase, spawnError=e.spawnError, starts=e.starts, expires=e.expires,
        presetId=e.presetId, presetName=e.presetName,
        bossX=e.bossX, bossY=e.bossY, bossZ=e.bossZ,
        privateTest=e.privateTest == true}
end
local function deliver(player, command, args)
    if isServer and isServer() then
        if player and sendServerCommand then sendServerCommand(player, C.module, command, args) end
    elseif WHWE_Client and WHWE_Client.onServerCommand then
        WHWE_Client.onServerCommand(C.module, command, args)
    end
end
local function eachPlayer(callback)
    if isServer and isServer() then
        local players = getOnlinePlayers and getOnlinePlayers() or nil
        if players then for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then callback(p) end
        end end
    else
        local player = WHWE_Client and WHWE_Client.player and WHWE_Client.player()
        callback(player)
    end
end
local function broadcast(command, args)
    eachPlayer(function(player) deliver(player, command, args) end)
end
-- The event system owns event state, while Megaphone owns ALL public notices.
-- Deliberately no direct MMORPGChat dependency or second announcement packet.
local missingMegaphoneLogged=false
local function publicNotice(event, action, reason)
    if event and event.privateTest then return true end -- Never invoke global megaphone.
    local speaker=MewrenMegaphoneServer
    if not speaker then
        local ok=pcall(require,"MewrenMegaphone_Server")
        if ok then speaker=MewrenMegaphoneServer end
    end
    if not speaker or type(speaker.BroadcastLocalizedSystem)~="function" then
        if not missingMegaphoneLogged then
            missingMegaphoneLogged=true
            log("megaphone integration unavailable; public announcements disabled")
        end
        return false
    end
    local prefix=event.kind=="airdrop" and "IGUI_WHWE_BroadcastAirdrop" or "IGUI_WHWE_BroadcastBoss"
    local suffix
    if action=="warning" then suffix="Warning"
    elseif action=="start" and event.kind=="boss" and event.phase=="pending" then suffix="Rally"
    elseif action=="start" then suffix="Started"
    elseif reason=="claimed" or reason=="defeated" then suffix="Claimed"
    elseif reason=="expired" then suffix="Expired"
    else suffix="Stopped" end
    local params = {}
    if event.kind == "boss" and action == "warning" then
        params={formatBossStartTime(state.settings.boss.startMinute)}
    elseif event.kind ~= "airdrop" then
        -- Boss location notices carry coordinates; airdrops never disclose them.
        local x,y,z=tonumber(event.x) or 0,tonumber(event.y) or 0,tonumber(event.z) or 0
        local place=type(event.name)=="string" and event.name or ""
        if place=="" or place=="Admin" or place=="Site" or place==event.kind then
            place={key="IGUI_WHWE_BroadcastUnspecifiedArea",params={}}
        end
        params={place,string.format("%d, %d, %d",x,y,z)}
    end
    local ok,result=pcall(speaker.BroadcastLocalizedSystem,prefix..suffix,params,false)
    if not ok or result~=true then
        log("megaphone notice failed: "..tostring(ok and result or result))
        return false
    end
    return true
end
local function prepare()
    if state then return state end
    if not ModData or not ModData.getOrCreate then return nil end
    state = ModData.getOrCreate(C.saveKey)
    state.active = type(state.active) == "table" and state.active or {}
    state.nextAt = type(state.nextAt) == "table" and state.nextAt or {}
    state.settings = type(state.settings) == "table" and state.settings or {}
    if type(state.settings.airdrop) ~= "table" then
        state.settings.airdrop = {enabled=C.airdrop.enabled == true,
            intervalMinutes=C.airdrop.intervalMinutes, lifetimeMinutes=C.airdrop.lifetimeMinutes,
            bagItem=C.airdrop.bagItem,
            presets=copyPresets(C.airdrop.presets)}
    end
    local a = state.settings.airdrop
    -- One-time migration from v0.2.4's single fixed loot list.
    if type(a.presets) ~= "table" then
        local legacy = type(a.loot)=="table" and a.loot or
            (C.airdrop.presets[1] and C.airdrop.presets[1].loot or {})
        a.presets={{id="preset_1",name="Default",loot=copyLoot(legacy)}}
    end
    for _,preset in ipairs(a.presets) do
        if type(preset.loot) ~= "table" then preset.loot={} end
    end
    a.presetSeq=integer(a.presetSeq) or 1
    if type(a.bagItem) ~= "string" then a.bagItem=C.airdrop.bagItem end
    a.enabled = a.enabled == true
    a.intervalMinutes = math.max(1, integer(a.intervalMinutes) or 120)
    a.lifetimeMinutes = math.max(1, integer(a.lifetimeMinutes) or 30)
    state.points = type(state.points) == "table" and state.points or copyPoints(C.points)
    -- Separate, persistent Boss configuration. Never share the airdrop point pool.
    if type(state.settings.boss) ~= "table" then
        state.settings.boss = {enabled=C.boss.enabled == true,
            lifetimeMinutes=C.boss.lifetimeMinutes,
            hudRadius=C.boss.hudRadius,
            points=copyPoints(C.boss.points)}
    end
    local b = state.settings.boss
    b.enabled = b.enabled == true
    b.lifetimeMinutes = math.min(120, math.max(1, integer(b.lifetimeMinutes) or 15))
    -- v0.2.16 had a 100-tile default; migrate that legacy value to 200 once.
    -- Preserve other radii previously chosen by administrators.
    if b.startMinute == nil and integer(b.hudRadius) == 100 then b.hudRadius = 200 end
    b.hudRadius = math.min(1000, math.max(10, integer(b.hudRadius) or C.boss.hudRadius or 200))
    b.startMinute = math.min(1439, math.max(0, integer(b.startMinute) or C.boss.startMinute or 1230))
    b.points = type(b.points) == "table" and b.points or copyPoints(C.boss.points)
    state.seq = integer(state.seq) or 0
    state.revision = integer(state.revision) or 0
    if not integer(state.nextAt.airdrop) then
        state.nextAt.airdrop = nowMs() + minuteMs(a.intervalMinutes)
    end
    state.bossCleanup = type(state.bossCleanup) == "table" and state.bossCleanup or {}
    state.testRewardLedger=type(state.testRewardLedger)=="table" and state.testRewardLedger or {}
    state.testRewardOrder=type(state.testRewardOrder)=="table" and state.testRewardOrder or {}
    state.testRewardDays=type(state.testRewardDays)=="table" and state.testRewardDays or {}
    state.bossHistory=type(state.bossHistory)=="table" and state.bossHistory or {}
    state.bossRewardDays=type(state.bossRewardDays)=="table" and state.bossRewardDays or {}
    return state
end
local function playerKey(player)
    local key = player and player.getUsername and player:getUsername()
    return type(key) == "string" and key ~= "" and key or nil
end
local function isParticipant(e, player)
    return e and e.privateTest and type(e.participants)=="table"
        and e.participants[playerKey(player)] == true
end
local function eventMessage(e, command, payload)
    if e and e.privateTest then
        eachPlayer(function(p)
            if isParticipant(e,p) then deliver(p, command, payload) end
        end)
    else
        broadcast(command, payload)
    end
end
-- Never invite outsiders into a live private Boss encounter. This protects
-- nearby players from uninvited contact, but cannot provide world instancing.
local function outsiderNearby(e)
    if not e or not e.privateTest then return false end
    local close = false
    eachPlayer(function(p)
        if not close and p and not isParticipant(e,p) and p.getX and p.getY then
            local ok,x,y=pcall(function()return p:getX(),p:getY() end)
            if ok and type(x)=="number" and type(y)=="number" then
                local dx,dy=x-(e.bossX or e.x),y-(e.bossY or e.y)
                if dx*dx+dy*dy <= PRIVATE_SAFETY_RADIUS*PRIVATE_SAFETY_RADIUS then
                    close=true
                end
            end
        end
    end)
    return close
end
local function nextPublicBossMinutes(now)
    local b=state.settings.boss
    if not b.enabled then return nil end
    local current=(now+UTC8_MS)%DAY_MS
    local left=(b.startMinute*60000-current+DAY_MS)%DAY_MS
    return left/60000
end
local function bossHudEvent(now, player)
    local e=state.active.bossTest
    if e and isParticipant(e,player)
        and (e.phase == "pending" or e.phase == "spawned")
        and now<e.expires then return e,false end
    -- The live public event must always take precedence over a past test result.
    e=state.active.boss
    if e and (e.phase == "pending" or e.phase == "spawned")
        and now<e.expires then return e,false end
    local result=state.lastBossTestResult
    if result and isParticipant(result,player) and now<result.expires then return result,true end
    e=state.lastBossResult
    if e and now<e.expires then return e,true end
end
local function sendBossHud(player, now)
    local e, finished = bossHudEvent(now, player)
    if not e then
        deliver(player, "BossHud", {serverNow=now})
        return
    end
    local scores = e.scores
    local key = playerKey(player)
    deliver(player, "BossHud", {
        id=e.id, x=e.bossX or e.x, y=e.bossY or e.y, starts=e.starts, phase=e.phase,
        expires=e.expires, serverNow=now, finished=finished,
        hasScores=scores ~= nil and #scores.top > 0,
        hudRadius=state.settings.boss.hudRadius,
        privateTest=e.privateTest == true,
        minRewardDamage=BOSS_REWARD_MIN_DAMAGE,
        rows=scores and scores.top or {},
        selfScore=scores and key and scores.byPlayer[key] or nil,
    })
end
local function pushBossHud(now, privateEvent)
    eachPlayer(function(player)
        if not privateEvent or isParticipant(privateEvent,player) then
            sendBossHud(player, now)
        end
    end)
end
local function rankBossScores(scores)
    local ordered = {}
    for key, score in pairs(scores.totals) do
        ordered[#ordered + 1] = {key=key, name=score.name, damage=score.damage}
    end
    table.sort(ordered, function(a, b)
        if a.damage == b.damage then return a.key < b.key end
        return a.damage > b.damage
    end)
    scores.top, scores.byPlayer = {}, {}
    for rank, score in ipairs(ordered) do
        local row = {name=score.name, damage=score.damage, rank=rank}
        scores.byPlayer[score.key] = row
        if rank <= 10 then scores.top[rank] = row end
    end
end
local function sendState(player)
    local rows = {}
    for _, kind in ipairs(KINDS) do
        local e=state.active[kind]
        if e and (not e.privateTest or isParticipant(e,player)) then
            rows[#rows + 1] = serialize(e)
        end
    end
    deliver(player, "State", {active=rows})
    sendBossHud(player, nowMs())
end
local function adminPayload()
    return {enabled=state.settings.airdrop.enabled,
        intervalMinutes=state.settings.airdrop.intervalMinutes,
        lifetimeMinutes=state.settings.airdrop.lifetimeMinutes,
        points=copyPoints(state.points), bossPoints=copyPoints(state.settings.boss.points), presets=copyPresets(state.settings.airdrop.presets),
        bossEnabled=state.settings.boss.enabled, bossLifetimeMinutes=state.settings.boss.lifetimeMinutes,
        bossHudRadius=state.settings.boss.hudRadius,
        bossStartTime=formatBossStartTime(state.settings.boss.startMinute),
        bagItem=state.settings.airdrop.bagItem,
        nextAt=state.nextAt.airdrop, serverNow=nowMs(),
        airdrop=serialize(state.active.airdrop), boss=serialize(state.active.boss),
        bossTest=serialize(state.active.bossTest),
        bossTestParticipants=state.active.bossTest and state.active.bossTest.participantNames or {},
        bossTestSafetyRadius=PRIVATE_SAFETY_RADIUS,
        revision=state.revision, bossAdapterReady=bossSpawner ~= nil, eventKinds=copyRows({{kind="airdrop",ready=true},{kind="boss",ready=bossSpawner~=nil}}, {"kind","ready"})}
end
local function sendAdminState(player)
    deliver(player, "AdminState", adminPayload())
end
local function pointKey(p)
    return tostring(p.x) .. ":" .. tostring(p.y) .. ":" .. tostring(p.z)
end
local function pointPool(kind)
    if kind == "boss" or kind == "bossTest" then return state.settings.boss.points end
    return state.points
end
local function pickPoint(kind)
    local pool=pointPool(kind)
    if #pool==0 then return nil end
    local index=ZombRand and (ZombRand(#pool)+1) or math.random(#pool)
    return pool[index]
end
-- For an admin test at the player's feet, prefer the player's actual loaded
-- square; the generic cell lookup remains authoritative for distant events.
local function squareAt(e, preferredSquare)
    if preferredSquare and preferredSquare.getX and preferredSquare.getY and preferredSquare.getZ
        and preferredSquare:getX() == e.x and preferredSquare:getY() == e.y
        and preferredSquare:getZ() == e.z then
        return preferredSquare
    end
    local cell = getCell and getCell() or nil
    return cell and cell:getGridSquare(e.x, e.y, e.z) or nil
end
-- Returns true if a real entity was placed, nil if the square is unloaded,
-- false with a precise failure reason otherwise. A position arrow is not proof
-- that an item was successfully materialized.
local function materialize(e, preferredSquare, suppressUpdate)
    if not e or e.phase ~= "pending" then return false, "not_pending" end
    local square = squareAt(e, preferredSquare)
    if not square then return nil, "square_unloaded" end
    if e.kind ~= "airdrop" and not bossSpawner then return false, "no_boss_adapter" end
    if e.privateTest and outsiderNearby(e) then return false, "spectator_nearby" end
    local ok, result, reason
    if e.kind == "airdrop" then
        ok, result, reason = pcall(Airdrop.spawn, e, square)
    else
        ok, result, reason = pcall(bossSpawner, serialize(e), square)
    end
    if not ok or not result then
        local detail = tostring(ok and (reason or "unknown") or result)
        e.spawnError = detail:sub(1, 240)
        local now = nowMs()
        if not retryLog[e.id] or now - retryLog[e.id] >= 60000 then
            retryLog[e.id] = now
            log("spawn failed " .. e.kind .. " " .. e.id .. " at " .. e.x .. "," .. e.y .. "," .. e.z .. ": " .. detail)
        end
        return false, ok and (reason or "unknown") or "spawn_exception"
    end
    e.spawnError = nil
    if e.kind == "airdrop" then
        -- Snapshot the initial contents when this particular reward is placed.
        -- nil only for a pre-upgrade world bag: legacy verification below.
        if type(reason)=="string" then e.lootSignature=reason end
        e.x, e.y, e.z = square:getX(), square:getY(), square:getZ()
    elseif type(reason) == "string" then
        e.externalId = reason
        if bossPositionReader then bossPositionNextAt = nowMs() + BOSS_POSITION_INTERVAL_MS end
    end
    e.phase = "spawned"
    if not suppressUpdate then
        eventMessage(e,"Updated", {event=serialize(e)})
        if e.kind ~= "airdrop" then
            pushBossHud(nowMs(),e.privateTest and e or nil)
            publicNotice(e, "start")
        end
    end
    log("spawned " .. e.kind .. " " .. e.id)
    return true, "spawned"
end
-- The backpack itself is the reward. Once its world object is removed
-- (usually because a player picked it up), end the public marker session.
-- We never delete, confiscate or modify the item in the player's inventory.
function S.onObjectAboutToBeRemoved(object)
    if not state or not object or not object.getItem then return end
    local e = state.active.airdrop
    if not e or e.phase ~= "spawned" then return end
    local item = object:getItem()
    if not item or not item.getModData then return end
    local data = item:getModData()
    if data and data.WHWE_airdropEventId == e.id then
        S.endEvent("airdrop", "claimed")
    end
end
-- Check whether loot has been added/removed or the entire bag picked up.
-- Only one active event tile, on the existing low-frequency scheduler; never
-- scan other containers. An unloaded tile is NOT evidence of a claim.
function S.checkAirdropClaimed()
    if not state then return false end
    local e = state.active.airdrop
    if not e or e.phase ~= "spawned" then return false end
    local square = squareAt(e)
    if not square or not square.getWorldObjects then return false end
    local object=Airdrop.find(square,e.id)
    if not object then return S.endEvent("airdrop", "claimed") end
    local bag=object:getItem()
    local ok,signature=pcall(Airdrop.contentsSignature,bag)
    if not ok or signature==nil then return false end
    if type(e.lootSignature)~="string" then
        -- A running session from an older version has no recorded snapshot.
        -- Verify the original fixed loot quantities before adopting the
        -- currently observed item identities as the baseline.
        local valid,untouched=pcall(Airdrop.matchesLoot,bag,e.loot)
        if valid and untouched==false then
            return S.endEvent("airdrop", "claimed")
        end
        if valid and untouched==true then
            e.lootSignature=signature
        end
        return false
    end
    if signature~=e.lootSignature then
        return S.endEvent("airdrop", "claimed")
    end
    return false
end
-- Removal is an event decision. The adapter only removes the requested entity.
local function cleanBoss(ticket)
    if not bossCleanup then return false end
    local ok, removed, reason = pcall(bossCleanup, ticket.event, ticket.pid)
    if ok and removed == true then return true end
    log("boss cleanup pending " .. ticket.event.id .. ": " .. tostring(ok and reason or removed))
    return false
end
local function retryBossCleanup(now)
    for id, ticket in pairs(state.bossCleanup) do
        if now >= ticket.untilAt then
            state.bossCleanup[id] = nil
            log("boss cleanup retry window elapsed " .. id .. " pid=" .. ticket.pid)
        elseif bossCleanup and now >= ticket.nextAt then
            if cleanBoss(ticket) then state.bossCleanup[id] = nil
            else ticket.nextAt = now + CLEANUP_RETRY_MS end
        end
    end
end
local function sendTestSettlement(e, scores)
    -- A dry-run receipt, NEVER a grant, wallet mutation or item delivery.
    -- Private rehearsals NEVER issue the official ranked rewards.
    if not e or not e.privateTest then return end
    local byPlayer=scores and scores.byPlayer or {}
    eachPlayer(function(p)
        if isParticipant(e,p) then
            local own=byPlayer[playerKey(p)]
            deliver(p,"BossTestSettlement",{
                eventId=e.id, rank=own and own.rank or 0,
                damage=own and own.damage or 0, participants=scores and #scores.top or 0,
                dryRun=true, paid=false
            })
        end
    end)
    log("PRIVATE_BOSS_TEST_SETTLED id="..e.id
        .." participants="..tostring(#(e.participantNames or {}))
        .." paid=false")
end

-- Rank prize ladder: 1st=1400/12, 10th=500/3, 11th+=400/2.
-- Server only uses true HP; the HUD uses x50. Threshold stays fixed
-- at 1,000 displayed damage even if an admin changes Boss max HP.
local BOSS_REWARD_ITEM = "WinterHomeGrowth.ClassifiedBlueprintDossier"
local function bossPrizeForRank(rank)
    rank = integer(rank) or 11
    return math.max(400, 1500 - rank * 100), math.max(2, 13 - rank)
end
-- One persistent settlement record per character; a partial payout cannot
-- re-credit the completed currency component. Unknown mutations need review.
local function payBossPrize(player, record, claim)
    if claim.status ~= "pending" or not record or not record.id then return end
    local market = YeseMarketServer
    if not market or type(market.AddCoins) ~= "function"
        or type(market.PlayerData) ~= "function"
        or type(market.CoinRoom) ~= "function"
        or type(market.PlayerKey) ~= "function" then return end
    local keyOK, account = pcall(market.PlayerKey, player)
    if not keyOK or type(account) ~= "string" or account == "" then return end
    local invOK, inventory = pcall(function() return player:getInventory() end)
    if not invOK or not inventory or type(sendAddItemToContainer) ~= "function" then return end
    local mgr = (ScriptManager and ScriptManager.instance)
        or (getScriptManager and getScriptManager())
    local scriptOK, scriptItem = pcall(function()
        if mgr and mgr.getItem then return mgr:getItem(BOSS_REWARD_ITEM) end
        if mgr and mgr.FindItem then return mgr:FindItem(BOSS_REWARD_ITEM) end
    end)
    if not scriptOK or not scriptItem then return end
    if claim.coinState == "attempting" or claim.itemState == "attempting" then
        claim.status = "review"
        return
    end
    if claim.coinState ~= "done" then
        local balanceOK, before, room = pcall(function()
            return integer(market.PlayerData(player).coins), market.CoinRoom(player)
        end)
        if not balanceOK or not before or type(room) ~= "number"
            or room < claim.coins then return end
        claim.coinState = "attempting"
        local creditOK = pcall(market.AddCoins, player, claim.coins)
        local afterOK, after = pcall(function()
            return integer(market.PlayerData(player).coins)
        end)
        if afterOK and after == before + claim.coins then
            claim.coinState = "done"
            if type(market.RecordPlayerFlow) == "function" then
                pcall(market.RecordPlayerFlow, player, "in", "world_boss",
                    record.id, 1, claim.coins, {label="World Boss rank "..claim.rank})
            end
            if type(market.SendPlayerState) == "function" then
                pcall(market.SendPlayerState, player)
            end
        elseif afterOK and after == before then
            claim.coinState = nil -- proven unchanged; safe on next player request
            return
        else
            claim.status = "review"
            log("BOSS_REWARD_REVIEW event="..record.id.." account="..account
                .." phase=coins api="..tostring(creditOK))
            return
        end
    end
    if claim.itemState ~= "done" then
        claim.itemState = "attempting"
        local added = {}
        local ok, err = pcall(function()
            for _ = 1, claim.materials do
                local item = inventory:AddItem(BOSS_REWARD_ITEM)
                if not item then error("AddItem failed") end
                added[#added+1] = item
            end
            for _, item in ipairs(added) do sendAddItemToContainer(inventory, item) end
        end)
        if not ok then
            local reverted = true
            for _, item in ipairs(added) do
                local rollbackOK = pcall(function()
                    if sendRemoveItemFromContainer then
                        sendRemoveItemFromContainer(inventory, item)
                    end
                    inventory:Remove(item)
                end)
                if not rollbackOK then reverted = false end
            end
            claim.itemState = reverted and nil or "attempting"
            if not reverted then claim.status = "review" end
            log("BOSS_REWARD_ITEM_ERROR event="..record.id.." account="..account
                .." reason="..tostring(err).." rollback="..tostring(reverted))
            return
        end
        claim.itemState = "done"
    end
    claim.status = "paid"
    deliver(player, "BossReward", {id=record.id, coins=claim.coins, materials=claim.materials})
    log("BOSS_REWARD_PAID event="..record.id.." account="..account
        .." rank="..claim.rank.." coins="..claim.coins.." materials="..claim.materials)
end
-- Only Boss death and existing player Request; no extra scanning/timer.
local function payPendingBossPrizes(player)
    local key = playerKey(player)
    if not key then return end
    for _, record in ipairs(state.bossHistory) do
        local claim = record.settlement and record.settlement[key]
        if claim and claim.status == "pending" then
            payBossPrize(player, record, claim)
        end
    end
end
function S.endEvent(kind, reason)
    if not prepare() then return false, "storage_unavailable" end
    local e = state.active[kind]
    if not e then return false, "no_active" end
    -- Airdrop bags are permanent player-owned rewards once placed.
    -- Ending a session ONLY removes the marker/event state; it never reclaims loot.
    state.active[kind] = nil
    retryLog[e.id] = nil
    if kind == "boss" or kind == "bossTest" then
        local scores=e.scores
        if scores then rankBossScores(scores) end
        e.endedAt=nowMs()
        e.endReason=reason or "ended"
        e.settlement={}
        if reason=="defeated" and scores then
            local day=math.floor(((integer(e.starts) or e.endedAt)+UTC8_MS)/DAY_MS)
            for key,row in pairs(scores.byPlayer) do
                if row.damage>0 then
                    local claim={damage=row.damage,rank=row.rank}
                    if e.privateTest then
                        claim.status="dry_run"
                    elseif row.damage<BOSS_REWARD_MIN_DAMAGE then
                        claim.status="below_minimum"
                    elseif (integer(state.bossRewardDays[key]) or -1)>=day then
                        claim.status="daily_limit"
                    else
                        local coins,materials=bossPrizeForRank(row.rank)
                        claim.status,claim.coins,claim.materials="pending",coins,materials
                        claim.day=day
                        state.bossRewardDays[key]=day
                    end
                    e.settlement[key]=claim
                end
            end
            if e.privateTest then state.lastBossTestResult=e
            else state.lastBossResult=e end
        end
        -- One bounded persistent result per session. No second damage ledger.
        state.bossHistory[#state.bossHistory+1]={
            id=e.id,kind=e.kind,pid=e.externalId,reason=e.endReason,
            endedAt=e.endedAt,scores=scores,settlement=e.settlement}
        if #state.bossHistory>32 then table.remove(state.bossHistory,1) end
        if kind=="boss" and reason=="defeated" then eachPlayer(payPendingBossPrizes) end
        bossHudNextAt, bossPositionNextAt, trackedTyrant = nil, nil, nil
    end
    if (kind == "boss" or kind=="bossTest") and reason ~= "defeated"
        and type(e.externalId) == "string" then
        local now = nowMs()
        local ticket = {event=serialize(e), pid=e.externalId,
            nextAt=now+CLEANUP_RETRY_MS, untilAt=now+CLEANUP_WINDOW_MS}
        if not cleanBoss(ticket) then state.bossCleanup[e.id] = ticket end
    end
    -- If an event ran longer than its interval, do not immediately chain another one.
    local spec = specs(kind)
    if kind == "airdrop" and spec and (integer(state.nextAt[kind]) or 0) <= nowMs() then
        state.nextAt[kind] = nowMs() + minuteMs(spec.intervalMinutes)
    end
    eventMessage(e,"Ended", {event=serialize(e),reason=reason or "ended"})
    if kind == "boss" or kind=="bossTest" then
        pushBossHud(nowMs(),e.privateTest and e or nil)
        if e.privateTest and reason=="defeated" then sendTestSettlement(e,e.scores) end
    end
    publicNotice(e,"end",reason)
    log("ended " .. e.id .. " " .. tostring(reason))
    return true, "ended"
end
function S.startEvent(kind, override, forcedPresetId, manual, preferredSquare, scheduledAt, privateRoster)
    if not prepare() or not C.enabled then return false, "disabled" end
    local spec = specs(kind)
    if not spec then return false, "unknown_kind" end
    if state.active[kind] then return false, "already_active" end
    if (kind=="boss" or kind=="bossTest")
        and (state.active.boss or state.active.bossTest) then return false,"boss_slot_busy" end
    if kind == "bossTest" and (not manual or type(privateRoster)~="table"
        or type(privateRoster.participants)~="table") then return false,"invalid_test_roster" end
    if (kind=="boss" or kind=="bossTest") and not bossSpawner then return false, "no_boss_adapter" end
    -- Freeze this event's chosen loot at start; later admin edits affect only new events.
    local chosenPreset = nil
    if kind == "airdrop" then
        chosenPreset=pickPreset(forcedPresetId)
        if not chosenPreset then return false, forcedPresetId and "invalid_preset" or "no_presets_configured" end
    end
    local point = override or pickPoint(kind)
    if not point then return false, "no_points_configured" end
    local x, y, z = integer(point.x), integer(point.y), integer(point.z or 0)
    if not x or not y or not z then return false, "invalid_point" end
    state.seq = state.seq + 1
    local now = nowMs()
    local expires = now + minuteMs(spec.lifetimeMinutes)
    if scheduledAt then expires = scheduledAt + minuteMs(spec.lifetimeMinutes) end
    local e = {id=tostring(now) .. "_" .. tostring(state.seq), kind=kind,
        x=x, y=y, z=z, name=type(point.name) == "string" and point.name or kind,
        starts=scheduledAt or now, expires=expires, phase="pending"}
    if kind=="boss" or kind=="bossTest" then
        e.scores={totals={},top={},byPlayer={}}
    end
    if kind=="bossTest" then
        state.lastBossTestResult=nil
        e.privateTest=true
        e.participants=privateRoster.participants
        e.participantNames=privateRoster.names
        if outsiderNearby(e) then return false,"spectator_nearby" end
    end
    if kind == "airdrop" then
        e.presetId = chosenPreset.id
        e.presetName = chosenPreset.name
        e.loot = copyLoot(chosenPreset.loot)
        e.bagItem = spec.bagItem or C.airdrop.bagItem or "Base.Bag_DuffelBag"
    end
    state.active[kind] = e
    -- An admin test should not postpone the next automatic event.
    -- If the scheduled time passes while a manual session is still active,
    -- endEvent() skips the missed occurrence instead of running it twice.
    -- Try before announcing: at an administrator's loaded square a failed
    -- entity must NOT produce a successful-looking location arrow.
    local placed, placeReason = materialize(e, preferredSquare, true)
    if not placed and ((manual and preferredSquare) or (kind ~= "airdrop" and placed == false)) then
        state.active[kind] = nil
        retryLog[e.id] = nil
        log("event start rejected " .. e.id .. ": " .. tostring(placeReason))
        return false, placeReason or "spawn_exception"
    end
    if kind == "airdrop" and not manual then state.nextAt[kind] = now + minuteMs(spec.intervalMinutes) end
    eventMessage(e,"Started", {event=serialize(e)})
    -- Private sessions never send updates or HUD to public clients.
    if kind == "boss" or kind=="bossTest" then
        pushBossHud(now,e.privateTest and e or nil)
    end
    publicNotice(e,"start")
    log("started " .. kind .. " " .. e.id .. " at " .. x .. "," .. y .. "," .. z .. " (" .. e.phase .. ")")
    return true, e.phase
end
-- Trusted server input only: callers pass validated, post-hit effective damage.
function S.recordBossDamage(eventId, pid, player, damage)
    if not prepare() then return false end
    local e=state.active.boss
    if not e or e.id~=eventId then e=state.active.bossTest end
    local key=playerKey(player)
    local now=nowMs()
    if not e or e.phase ~= "spawned" or e.id ~= eventId
        or type(pid) ~= "string" or e.externalId ~= pid
        or not key or (e.privateTest and not isParticipant(e,player))
        or now >= e.expires or type(damage) ~= "number"
        or damage ~= damage or damage <= 0 or damage == math.huge then return false end
    -- The active event itself is Global ModData; accepted damage survives server saves.
    local scores=e.scores
    if not scores then
        scores={totals={},top={},byPlayer={}}
        e.scores=scores
    end
    local old = scores.totals[key]
    local total = (old and old.damage or 0) + damage
    if total == math.huge then return false end
    local name = player.getDisplayName and player:getDisplayName()
    scores.totals[key] = {name=type(name) == "string" and name ~= "" and name or key, damage=total}
    if not bossHudNextAt then bossHudNextAt = now + BOSS_HUD_UPDATE_MS end
    return true
end
-- One cheap clock gate per frame; only sort and send every five seconds.
local function tickBossScores()
    if not bossHudNextAt then return end
    local now=nowMs()
    if now<bossHudNextAt then return end
    local e=state and (state.active.boss or state.active.bossTest)
    if not e or e.phase~="spawned" or now>=e.expires then
        bossHudNextAt=nil
        return
    end
    bossHudNextAt=now+BOSS_HUD_UPDATE_MS
    if e.scores then rankBossScores(e.scores) end
    pushBossHud(now,e.privateTest and e or nil)
end
-- Call only after the reward backend confirms delivery to this character.
function S.notifyBossReward(player, eventId, detail)
    if not prepare() or not playerKey(player) then return false end
    local result = state.lastBossResult
    if not result or result.id ~= eventId or type(detail) ~= "string" or detail == ""
        or #detail > 256 then return false end
    deliver(player, "BossReward", {id=eventId, detail=detail})
    return true
end
function S.registerBossAdapter(spawn, cleanup, position)
    if type(spawn) ~= "function" then return false end
    bossSpawner = spawn
    tyrantAdapter = false
    bossPositionReader = type(position) == "function" and position or nil
    bossCleanup = type(cleanup) == "function" and cleanup or nil
    return true
end
function S.bossDefeated(id, pid, deadAtMs)
    if not prepare() or type(id) ~= "string" then return false end
    local ticket = state.bossCleanup[id]
    if ticket and ticket.pid == pid then
        state.bossCleanup[id] = nil
        return false
    end
    local e=state.active.boss
    if not e or e.id~=id then e=state.active.bossTest end
    if not e or e.id ~= id or e.phase ~= "spawned" then return false end
    if (tyrantAdapter or pid ~= nil) and e.externalId ~= pid then return false end
    local at = integer(deadAtMs) or nowMs()
    if at >= e.expires then return S.endEvent(e.kind, "expired") end
    if at < e.starts then return false end
    return S.endEvent(e.kind, "defeated")
end
local function bindTyrant()
    if bossSpawner then return end
    local boss = RE2TyrantBoss
    if type(boss) ~= "table" or type(boss.SpawnWorldBoss) ~= "function"
        or type(boss.RemoveWorldBoss) ~= "function"
        or type(boss.RegisterWorldBossDeathHandler) ~= "function" then return end
    if not boss.RegisterWorldBossDeathHandler(S.bossDefeated) then return end
    -- Effective applied damage (after health-pool clamping), never client claims.
    if type(boss.RegisterWorldBossDamageHandler)=="function" then
        local ok,accepted=pcall(boss.RegisterWorldBossDamageHandler,S.recordBossDamage)
        if not ok or not accepted then log("Tyrant damage handler unavailable") end
    end
    S.registerBossAdapter(function(e)
        local zombie, pid = boss.SpawnWorldBoss(e.x, e.y, e.z, e.id)
        if not zombie then return false, pid end
        trackedTyrant = zombie
        return true, pid
    end, function(e, pid) return boss.RemoveWorldBoss(e.id, pid) end, function(id, pid)
        local zombie = trackedTyrant
        if not zombie or zombie:isDead() or not zombie:getCurrentSquare() then return end
        local data = zombie:getModData()
        if data.RE2TyrantBoss ~= true or data.WHZI_worldBossEventId ~= id
            or data.RE2TyrantAssignedPID ~= pid then return end
        return zombie:getX(), zombie:getY(), zombie:getZ()
    end)
    tyrantAdapter = true
end
-- OnTick only checks the active timer. It samples the one tracked entity at most every 10 seconds.
local function tickBossPosition()
    if not bossPositionNextAt then return end
    local now = nowMs()
    if now < bossPositionNextAt then return end
    local e=state.active.boss or state.active.bossTest
    if not e or e.phase ~= "spawned" or now >= e.expires then
        bossPositionNextAt = nil
        return
    end
    bossPositionNextAt = now + BOSS_POSITION_INTERVAL_MS
    local ok, x, y, z = pcall(bossPositionReader, e.id, e.externalId)
    if not ok then return end
    x, y, z = integer(x), integer(y), integer(z)
    if not x or not y or not z then return end
    if x == (e.bossX or e.x) and y == (e.bossY or e.y) and z == (e.bossZ or e.z) then return end
    e.bossX, e.bossY, e.bossZ = x, y, z
    eventMessage(e,"BossPosition", {id=e.id, x=x, y=y, z=z, kind=e.kind})
end
local function tickBossSchedule(now)
    local b = state.settings.boss
    local untilPublic=nextPublicBossMinutes(now)
    if b.enabled and untilPublic and untilPublic<=30 and state.active.bossTest then
        -- Real scheduled activity always takes priority over a private rehearsal.
        S.endEvent("bossTest","public_schedule_priority")
    end
    if not b.enabled or not bossSpawner or #pointPool("boss") == 0 then return end
    local localMs = now + UTC8_MS
    local minute = math.floor((localMs % DAY_MS) / 60000)
    local localMidnightUtc = localMs - (localMs % DAY_MS) - UTC8_MS
    local startMinute = b.startMinute
    local noticeMinute = (startMinute - BOSS_WARNING_LEAD_MINUTES + 1440) % 1440
    local slot = localMidnightUtc + startMinute * 60000
    if minute == noticeMinute then
        -- A 00:05 Boss needs its 23:55 warning on the PREVIOUS Beijing date.
        local warnedSlot = noticeMinute > startMinute and (slot + DAY_MS) or slot
        if state.lastBossNotice ~= warnedSlot then
            if publicNotice({kind="boss"}, "warning") then state.lastBossNotice = warnedSlot end
        end
    elseif minute == startMinute and state.lastBossSlot ~= slot then
        -- One automatic start attempt per Beijing calendar day/time slot.
        state.lastBossSlot = slot
        if not state.active.boss then
            local ok, reason = S.startEvent("boss", nil, nil, false, nil, slot)
            if not ok then log("scheduled boss skipped: " .. tostring(reason)) end
        end
    end
end
local function validatePoint(args)
    if type(args) ~= "table" then return nil end
    local x,y,z=integer(args.x),integer(args.y),integer(args.z or 0)
    if not x or not y or not z or math.abs(x)>100000 or math.abs(y)>100000 or z < -10 or z > 30 then return nil end
    local name = type(args.name) == "string" and args.name:sub(1, 80) or ""
    return {x=x, y=y, z=z, name=name ~= "" and name or "Site"}
end
local function validPresetName(name)
    if type(name)~="string" then return nil end
    name=name:match("^%s*(.-)%s*$")
    if name=="" or #name>120 then return nil end
    return name
end
local function validItem(item)
    if type(item) ~= "string" or #item > 180 or not item:match("^[^%.%s]+%.[^%.%s]+$") then return false end
    if getScriptManager then
        local mgr = getScriptManager()
        if mgr and mgr.FindItem then
            local ok, script = pcall(mgr.FindItem, mgr, item)
            return ok and script ~= nil
        end
    end
    return true -- missing script manager in mock/local environment, native spawn still verifies
end
local function validBag(item)
    if not validItem(item) then return false end
    if not instanceItem then return false end
    local ok,bag=pcall(instanceItem,item)
    if not ok or not bag or not bag.getItemContainer then return false end
    local valid,contents=pcall(bag.getItemContainer,bag)
    return valid and contents~=nil
end
local function isAdmin(player, singlePlayerDirect)
    if singlePlayerDirect and not (isClient and isClient()) and not (isServer and isServer()) then return true end
    if not player or not player.getAccessLevel then return false end
    local ok, level = pcall(player.getAccessLevel, player)
    return ok and tostring(level or ""):lower() == "admin"
end
-- The UI identifies participants by their exact online game usernames.
-- The issuing administrator is enrolled automatically; no global invite.
local function privateRoster(player, names)
    local owner=playerKey(player)
    if not owner then return nil,"player_unavailable" end
    if type(names)~="string" or #names>600 then return nil,"invalid_test_roster" end
    local requested,display={[owner]=true},{owner}
    for raw in (names:gsub("，","," )..","):gmatch("([^,]*),") do
        local name=raw:match("^%s*(.-)%s*$")
        if name~="" then
            if #name>80 or name:find("[%c]") then return nil,"invalid_test_roster" end
            if not requested[name] then
                requested[name]=true
                display[#display+1]=name
            end
        end
    end
    if #display>PRIVATE_MAX_TESTERS then return nil,"too_many_testers" end
    local online={[owner]=true}
    eachPlayer(function(p)
        local name=playerKey(p)
        if name then online[name]=true end
    end)
    for name in pairs(requested) do
        if not online[name] then return nil,"tester_not_online" end
    end
    return {participants=requested,names=display}
end
local function change(command, args, player)
    args = type(args) == "table" and args or {}
    if command == "SaveSettings" then
        local interval=integer(args.intervalMinutes)
        local lifetime=integer(args.lifetimeMinutes)
        if not interval or not lifetime or interval < 1 or lifetime < 1 or interval > 525600 or lifetime > 525600 then
            return false, "invalid_minutes"
        end
        local s=state.settings.airdrop
        local bagItem=args.bagItem or s.bagItem
        if not validBag(bagItem) then return false, "invalid_bag" end
        local wasEnabled=s.enabled
        local changedInterval=s.intervalMinutes ~= interval
        s.enabled=args.enabled == true
        s.intervalMinutes=interval; s.lifetimeMinutes=lifetime; s.bagItem=bagItem
        if changedInterval or (s.enabled and not wasEnabled) then state.nextAt.airdrop=nowMs()+minuteMs(interval) end
        return true, "saved"
    elseif command == "SaveBossSettings" then
        local lifetime=integer(args.lifetimeMinutes)
        local radius=integer(args.hudRadius)
        local startMinute=parseBossStartTime(args.startTime)
        if not lifetime or lifetime < 1 or lifetime > 120 then return false, "invalid_boss_lifetime" end
        if not radius or radius < 10 or radius > 1000 then return false, "invalid_boss_radius" end
        if not startMinute then return false, "invalid_boss_start_time" end
        local b=state.settings.boss
        b.enabled=args.enabled == true
        b.lifetimeMinutes=lifetime
        b.hudRadius=radius
        b.startMinute=startMinute
        pushBossHud(nowMs())
        return true, "saved"
    elseif command == "AddBossPoint" then
        local p=validatePoint(args)
        if not p then return false, "invalid_point" end
        local pool=state.settings.boss.points
        for _,existing in ipairs(pool) do
            if pointKey(existing)==pointKey(p) then return false, "duplicate_point" end
        end
        pool[#pool+1]=p
        return true, "point_added"
    elseif command == "RemoveBossPoint" then
        local pool=state.settings.boss.points
        local i=integer(args.index)
        if not i or i < 1 or i > #pool then return false, "invalid_selection" end
        table.remove(pool,i)
        return true, "point_removed"
    elseif command == "AddPoint" then
        local p=validatePoint(args)
        if not p then return false, "invalid_point" end
        for _, existing in ipairs(state.points) do
            if pointKey(existing) == pointKey(p) then return false, "duplicate_point" end
        end
        state.points[#state.points+1]=p
        return true, "point_added"
    elseif command == "RemovePoint" then
        local i=integer(args.index)
        if not i or i < 1 or i > #state.points then return false, "invalid_selection" end
        table.remove(state.points,i)
        return true, "point_removed"
    elseif command == "CreatePreset" then
        local name=validPresetName(args.name)
        if not name then return false,"invalid_preset_name" end
        local id
        repeat
            state.settings.airdrop.presetSeq=state.settings.airdrop.presetSeq+1
            id="preset_"..tostring(state.settings.airdrop.presetSeq)
        until not presetById(id)
        state.settings.airdrop.presets[#state.settings.airdrop.presets+1]={id=id,name=name,loot={}}
        return true,id
    elseif command == "RenamePreset" then
        local preset=presetById(args.presetId)
        local name=validPresetName(args.name)
        if not preset then return false,"invalid_preset" end
        if not name then return false,"invalid_preset_name" end
        preset.name=name
        return true,"preset_renamed"
    elseif command == "RemovePreset" then
        local pool=state.settings.airdrop.presets
        for i,preset in ipairs(pool) do
            if preset.id==args.presetId then
                table.remove(pool,i)
                return true,"preset_removed"
            end
        end
        return false,"invalid_preset"
    elseif command == "AddLoot" then
        local preset=presetById(args.presetId)
        if not preset then return false,"invalid_preset" end
        local fullType=args.item
        local count=integer(args.count)
        if not validItem(fullType) or not count or count < 1 or count > 1000 then
            return false, "invalid_item"
        end
        for _, row in ipairs(preset.loot) do
            if row.item == fullType then row.count = count; return true, "loot_saved" end
        end
        preset.loot[#preset.loot+1]={item=fullType,count=count}
        return true, "loot_saved"
    elseif command == "RemoveLoot" then
        local preset=presetById(args.presetId)
        if not preset then return false,"invalid_preset" end
        local i=integer(args.index)
        if not i or i < 1 or i > #preset.loot then return false, "invalid_selection" end
        table.remove(preset.loot,i)
        return true, "loot_removed"
    elseif command == "StartPrivateBossTest" then
        if state.active.boss or state.active.bossTest then return false,"boss_slot_busy" end
        local remain=nextPublicBossMinutes(nowMs())
        if remain and remain <= 30 then return false,"public_boss_soon" end
        local roster,why=privateRoster(player,args.testers or "")
        if not roster then return false,why end
        local point,preferred
        if args.mode=="here" then
            preferred=player and player.getCurrentSquare and player:getCurrentSquare() or nil
            if not preferred or not preferred.getX then return false,"square_unloaded" end
            point={x=preferred:getX(),y=preferred:getY(),z=preferred:getZ(),name="Private Test"}
        elseif args.mode=="selected" then
            local index=integer(args.index)
            local points=pointPool("bossTest")
            if not index or index<1 or index>#points then return false,"invalid_selection" end
            point=points[index]
        elseif args.mode=="random" then
            point=pickPoint("bossTest")
            if not point then return false,"no_points_configured" end
        else
            return false,"invalid_mode"
        end
        return S.startEvent("bossTest",point,nil,true,preferred,nil,roster)
    elseif command == "StopPrivateBossTest" then
        return S.endEvent("bossTest","admin")
    elseif command == "PreviewPrivateBossSettlement" then
        local e=state.active.bossTest or state.lastBossTestResult
        if not e then return false,"no_active" end
        local scores=e.scores
        if scores then rankBossScores(scores) end
        sendTestSettlement(e,scores)
        return true,"test_settlement_preview"
    elseif command == "PayoutPrivateBossTest" then
        -- EXPLICIT administrator-only one-coin real-wallet smoke test.
        -- Never invoked by kill/death/timer paths and NEVER used for official awards.
        local e=state.lastBossTestResult
        if not e or not e.privateTest or not e.scores or nowMs()>=e.expires then
            return false,"test_not_settled"
        end
        local market=YeseMarketServer
        if not market or type(market.AddMewCoins)~="function"
            or type(market.PlayerKey)~="function" then return false,"test_bank_unavailable" end
        local day=math.floor((nowMs()+UTC8_MS)/DAY_MS)
        local ledger=state.testRewardLedger[e.id]
        if type(ledger)~="table" then
            ledger={}
            state.testRewardLedger[e.id]=ledger
            state.testRewardOrder[#state.testRewardOrder+1]=e.id
            while #state.testRewardOrder>64 do
                local older=table.remove(state.testRewardOrder,1)
                state.testRewardLedger[older]=nil
            end
        end
        local paid,already,failed,eligible=0,0,0,0
        eachPlayer(function(p)
            local name=playerKey(p)
            local score=name and e.scores.byPlayer and e.scores.byPlayer[name]
            if isParticipant(e,p) and score and score.damage>0 then
                eligible=eligible+1
                local keyOk,key=pcall(market.PlayerKey,p)
                if not keyOk or type(key)~="string" or key=="" then
                    failed=failed+1
                elseif state.testRewardDays[key]==day or ledger[key] then
                    already=already+1
                else
                    -- Conservatively mark an attempt BEFORE the external mutation.
                    -- An exception after credit is never retried automatically.
                    ledger[key]={day=day,status="attempted",name=name}
                    state.testRewardDays[key]=day
                    local apiOk,ok,balance,why=pcall(market.AddMewCoins,p,1,
                        "worldboss_private_test_"..e.id,"MewrenWorldEvents")
                    if apiOk and ok==true then
                        ledger[key].status="paid"
                        ledger[key].balance=balance
                        paid=paid+1
                        deliver(p,"BossTestPayout",{eventId=e.id,paid=true,amount=1,
                            balance=balance})
                    else
                        ledger[key].status="review"
                        failed=failed+1
                        log("PRIVATE_BOSS_TEST_PAYOUT_REVIEW event="..e.id..
                            " account="..tostring(key).." reason="..tostring(why or balance))
                    end
                end
            end
        end)
        log("PRIVATE_BOSS_TEST_PAYOUT event="..e.id.." paid="..paid
            .." duplicate="..already.." review="..failed.." eligible="..eligible)
        if eligible==0 then return false,"no_test_scores" end
        if failed>0 then return false,"test_payout_review" end
        if paid==0 then return false,"test_payout_limit" end
        return true,"test_payout_done"
    elseif command == "ForceEvent" then
        -- One administrator entry point for every known event kind. The Boss
        -- remains an external adapter and never instantiates a placeholder zombie.
        local kind, mode = args.kind, args.mode
        local forcedPresetId = kind=="airdrop" and args.presetId or nil
        if kind ~= "airdrop" and kind ~= "boss" then return false, "unknown_kind" end
        if mode == "here" then
            if not player or not player.getX then return false, "player_unavailable" end
            local square = player.getCurrentSquare and player:getCurrentSquare() or nil
            if square and square.getX and square.getY and square.getZ then
                return S.startEvent(kind, {x=square:getX(),y=square:getY(),z=square:getZ(),name="Admin"},forcedPresetId,true,square)
            end
            -- This is a manual LOCAL test. Do not silently mark a pending
            -- event successful if the actual player tile cannot be read.
            return false, "square_unloaded"
        elseif mode == "random" then
            return S.startEvent(kind,nil,forcedPresetId,true)
        elseif mode == "selected" then
            local index=integer(args.index)
            local pool = pointPool(kind)
            if not index or index < 1 or index > #pool then return false, "invalid_selection" end
            return S.startEvent(kind,pool[index],forcedPresetId,true)
        end
        return false, "invalid_mode"
    elseif command == "StopEvent" then
        if args.kind ~= "airdrop" and args.kind ~= "boss" then return false, "unknown_kind" end
        return S.endEvent(args.kind, "admin")
    -- Transitional compatibility for v0.2 test scripts/old UI instances.
    elseif command == "ForceHere" then
        return change("ForceEvent", {kind="airdrop",mode="here"},player)
    elseif command == "ForceRandom" then
        return change("ForceEvent", {kind="airdrop",mode="random"},player)
    elseif command == "ForceSelected" then
        return change("ForceEvent", {kind="airdrop",mode="selected",index=args.index},player)
    elseif command == "StopAirdrop" then
        return change("StopEvent", {kind="airdrop"},player)
    elseif command == "ForceBoss" then
        return change("ForceEvent", {kind="boss",mode="random"},player)
    end
    return false, "unknown_command"
end
function S.adminAction(player, command, args, localDirect)
    if not prepare() then return false, "storage_unavailable" end
    if command == "Request" then payPendingBossPrizes(player); sendState(player); return true end
    if not isAdmin(player, localDirect) then return false, "permission_denied" end
    bindTyrant()
    if command == "AdminRequest" then sendAdminState(player); return true end
    local ok, result = change(command, args, player)
    if ok then
        state.revision = state.revision + 1
        sendAdminState(player)
        -- New persistent coordinates/loot become authoritative for the next event.
    end
    local feedbackReason = ok and "ok" or result
    if ok and (command == "ForceEvent" or command=="PayoutPrivateBossTest") then
        feedbackReason=result
    end
    deliver(player, "Feedback", {ok=ok, reason=feedbackReason, command=command, kind=args and args.kind})
    return ok, result
end
local function onClientCommand(module, command, player, args)
    if module ~= C.module then return end
    S.adminAction(player, command, args, false)
end
function S.tick()
    if not prepare() or not C.enabled then return end
    local now = nowMs()
    bindTyrant()
    retryBossCleanup(now)
    if state.lastBossResult and now >= state.lastBossResult.expires then state.lastBossResult = nil end
    tickBossScores()
    for _, kind in ipairs(KINDS) do
        local active=state.active[kind]
        if active then
            if active.privateTest and outsiderNearby(active) then
                S.endEvent(kind,"spectator_nearby")
            elseif kind == "airdrop" and active.phase == "spawned" and S.checkAirdropClaimed() then
                -- Claim already broadcast an Ended packet to everyone.
            elseif now >= (integer(active.expires) or now) then S.endEvent(kind, "expired")
            elseif active.phase == "pending" then
                local placed = materialize(active)
                if kind ~= "airdrop" and placed == false and active.phase == "pending" then
                    S.endEvent("boss", "spawn_failed")
                end
            end
        elseif kind == "airdrop" then
            local spec=specs(kind)
            if spec.enabled and now >= (integer(state.nextAt[kind]) or now) then
                local ok, reason=S.startEvent(kind)
                if not ok then
                    state.nextAt[kind]=now+minuteMs(spec.intervalMinutes)
                    log("scheduled event skipped " .. kind .. ": " .. tostring(reason))
                end
            end
        end
    end
    tickBossSchedule(now)
end
-- Event-only chunk callback. Never scans or deletes previous event rewards.
function S.onChunkLoaded(chunk)
    if not state or not chunk then return end
    local wx,wy=tonumber(chunk.wx),tonumber(chunk.wy)
    if not wx or not wy then return end
    -- Like airdrops, a Boss event becomes active before the target is loaded.
    -- On arrival, materialize only the single matching pending event; no map scan.
    for _,kind in ipairs(KINDS) do
        local active=state.active[kind]
        if active and active.phase=="pending"
            and math.floor(active.x/10)==wx and math.floor(active.y/10)==wy then
            if nowMs() >= (integer(active.expires) or 0) then
                S.endEvent(kind,"expired")
            else
                local placed=materialize(active)
                if kind~="airdrop" and placed==false and active.phase=="pending" then
                    S.endEvent("boss","spawn_failed")
                end
            end
        end
    end
end
local privateSafetyNextAt=0
local function tickPrivateSafety()
    local e=state and state.active.bossTest
    if not e then return end
    local now=nowMs()
    if now<privateSafetyNextAt then return end
    privateSafetyNextAt=now+1000 -- checks only while private test is active
    if outsiderNearby(e) then S.endEvent("bossTest","spectator_nearby") end
end
if Events.OnInitGlobalModData then Events.OnInitGlobalModData.Add(prepare) end
if Events.OnServerStarted then Events.OnServerStarted.Add(function()
    if not prepare() then return end
    bindTyrant()
    if state.active.boss then S.endEvent("boss", "restart") end
    if state.active.bossTest then S.endEvent("bossTest", "restart") end
    S.tick()
end) end
if Events.EveryOneMinute then Events.EveryOneMinute.Add(S.tick) end
if Events.OnTick then
    Events.OnTick.Add(tickBossScores)
    Events.OnTick.Add(tickBossPosition)
    Events.OnTick.Add(tickPrivateSafety)
end
if Events.LoadChunk then Events.LoadChunk.Add(S.onChunkLoaded) end
if Events.OnObjectAboutToBeRemoved then Events.OnObjectAboutToBeRemoved.Add(S.onObjectAboutToBeRemoved) end
if Events.OnClientCommand then Events.OnClientCommand.Add(onClientCommand) end
return S
