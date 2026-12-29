-- Multiplayer clients must not initialize authoritative server services.
if isClient and isClient() then return end
local Transport=require "MewrenActivity/MAC_Transport"
-- Integrated event engine; old claim/progress storage remains authoritative.
local conflict=false
if getActivatedMods then
 local ok,value=pcall(function() return getActivatedMods():contains("NoticeBoardActivities") end)
 conflict=ok and value==true
end
if conflict then
 MACE_Conflict=true
 print("[MewrenActivityEvents] Disable NoticeBoardActivities before enabling integrated events")
 return
end
if MACE_Server and MACE_Server.loaded then return end
require "MewrenActivity/Events/MACE_Core"
require "MewrenActivity/Events/MACE_JSON"
require "MewrenActivity/Events/MACE_Campaign"
require "MewrenActivity/Events/MACE_ConfigFiles"
require "MewrenActivity/Events/MACE_Behavior"
local R = require "MewrenActivity/Events/MACE_Rewards"
local C = MACE_Core
local B = MACE_Behavior
MACE_Server = MACE_Server or {}
local S = MACE_Server
S.loaded=true
S.banners={intervalMs=7000,slides={}}
local Content=require "MewrenActivity/Events/MACE_Content"
local Effects=require "MewrenActivity/Events/MACE_Effects"
local nextBridgeCheck=0
local eventsById, order = {}, {}
local uiText = {}
local lastRequest = {}
local busy = {}
local killSessions, onlineSessions = {}, {}
local data
local providerHistory
local configValid = false
local loadedText
local lastRejectedText
local lastPollAt = 0
local grantRewards
local Scheduler=require "MewrenActivity/MAC_ConfigScheduler"
local KillRouter=require "MewrenActivity/MAC_KillRouter"
local Actions=require "MewrenActivity/MAC_ActionCore"
local Inventory=Actions.inventory
local KILL_SAMPLE_INTERVAL_MS = 2000
local lastKillSampleAt = 0
local lastRateCleanupAt = 0
local behaviorTargets = {}
local behaviorIdentifiers = {}

local function log(message)
    print("[MewrenActivityEvents] " .. message)
end

local function validLabel(label, limit)
    if type(label) == "string" then
        return label ~= "" and #label <= limit
    end
    if type(label) ~= "table" then return false end
    return type(label.CN) == "string" and label.CN ~= "" and #label.CN <= limit
end

-- Validation reports the activity and precise field at the first failure.
local function fail(path, why) error(path .. ": " .. why, 0) end
local function check(ok, path, why) if not ok then fail(path, why) end end
local function internalId(value)
    return type(value) == "string" and #value <= 100
        and value:match("^[%w_]+$") ~= nil
end
local function itemId(value)
    return type(value) == "string" and #value <= 120
        and value:match("^[%w_]+%.[%w_]+$") ~= nil
end
local function conditionWalk(c, path, depth, optional)
    check(type(c) == "table" and depth <= 4, path, "condition object/depth 0..4 required")
    local group, children = nil, nil
    for _, name in ipairs({"all", "any", "atLeast"}) do
        if c[name] ~= nil then
            check(group == nil, path, "only one combination is allowed")
            group, children = name, c[name]
        end
    end
    if group then
        if group == "atLeast" then
            check(type(children) == "table" and C.integer(children.count, 1, 8), path .. ".atLeast.count", "invalid count")
            children = children.conditions
        end
        check(type(children) == "table" and #children >= 1 and #children <= 8,
            path .. "." .. group, "1..8 children required")
        if group == "atLeast" then
            check(c.atLeast.count <= #children, path .. ".atLeast.count", "exceeds children")
        end
        for i = 1, #children do
            conditionWalk(children[i], path .. "." .. group .. "[" .. i .. "]", depth + 1,
                optional or group ~= "all")
        end
        return
    end
    check(validLabel(c.label, 120), path .. ".label", getText("IGUI_WinterHome0844_0f5d85f01bed"))
    local t = c.type
    if B.validate(c,path,check) then
        check(C.validId(c.key),path..".key","stable unique behavior key required")
        check(C.integer(c.amount,1,10000000),path..".amount","positive integer required")
        check(c.scope==nil or c.scope=="WINDOW" or c.scope=="LIFETIME",path..".scope","WINDOW or LIFETIME required")
        check(c.progressScope==nil or c.progressScope=="PERSONAL" or c.progressScope=="GLOBAL",
            path..".progressScope","PERSONAL or GLOBAL required")
        return
    end
    local simple = { ONLINE=true, SAFEHOUSE_MEMBER=true, SAFEHOUSE_OWNER=true,
        FACTION_MEMBER=true, MANUAL=true }
    local numbers = { SURVIVAL_DAYS=true, ZOMBIE_KILLS=true,
        WINDOW_ZOMBIE_KILLS=true, PERIOD_ZOMBIE_KILLS=true, ONLINE_MINUTES=true }
    if simple[t] then return end
    if numbers[t] then
        check(C.integer(c.amount, 1, 10000000), path .. ".amount", "positive integer required")
        return
    end
    if t == "COUNTER" then
        check(internalId(c.key), path .. ".key", "invalid counter key")
        check(c.scope == "WINDOW" or c.scope == "LIFETIME", path .. ".scope", "WINDOW or LIFETIME required")
        check(C.integer(c.amount, 1, 10000000), path .. ".amount", "positive integer required")
        return
    end
    if t == "ACTIVITY_CLAIMED" or t == "ACTIVITY_NOT_CLAIMED" then
        check(C.validId(c.activityId), path .. ".activityId", "invalid activity ID")
        return
    end
    if t == "SKILL_LEVEL" or t == "HAS_TRAIT" or t == "PROFESSION" then
        check(internalId(c.id), path .. ".id", "invalid internal ID")
        if t == "SKILL_LEVEL" then
            check(C.integer(c.amount, 1, 10), path .. ".amount", "level 1..10 required")
        end
        return
    end
    if t == "ITEM_COUNT" or t == "TURN_IN_ITEM" then
        local forms = (c.item ~= nil and 1 or 0) + (c.items ~= nil and 1 or 0)
            + (c.category ~= nil and 1 or 0)
        check(forms == 1, path, "exactly one of item, items, category required")
        if c.item ~= nil then
            check(itemId(c.item), path .. ".item", "full item ID required")
        elseif c.items ~= nil then
            check(type(c.items) == "table" and #c.items >= 1 and #c.items <= C.MAX_ITEMS,
                path .. ".items", "1..100 item IDs required")
            local seen = {}
            for i, id in ipairs(c.items) do
                check(itemId(id) and not seen[id], path .. ".items[" .. i .. "]", "invalid or duplicate item ID")
                seen[id] = true
            end
        else
            check(c.category == "CANNED_FOOD", path .. ".category", "unsupported item category")
        end
        if c.excludeItems ~= nil then
            check(c.category == "CANNED_FOOD" and type(c.excludeItems) == "table"
                and #c.excludeItems <= C.MAX_ITEMS, path .. ".excludeItems", "category exclusion list required")
            local seen = {}
            for i, id in ipairs(c.excludeItems) do
                check(itemId(id) and not seen[id], path .. ".excludeItems[" .. i .. "]", "invalid or duplicate item ID")
                seen[id] = true
            end
        end
        check(C.integer(c.amount, 1, C.MAX_ITEMS), path .. ".amount", "invalid amount")
        check(t ~= "TURN_IN_ITEM" or not optional, path, "TURN_IN_ITEM only inside mandatory all branches")
        return
    end
    if t == "IN_AREA" then
        for _, field in ipairs({"x1", "y1", "x2", "y2"}) do
            check(C.integer(c[field], -100000, 100000), path .. "." .. field, "integer coordinate required")
        end
        check(c.x1 <= c.x2 and c.y1 <= c.y2, path, "invalid rectangle")
        check(c.z == nil or C.integer(c.z, -20, 50), path .. ".z", "invalid floor")
        return
    end
    fail(path .. ".type", "unsupported condition " .. tostring(t))
end
local function walkLeaves(c, fn)
    local children = c.all or c.any or (c.atLeast and c.atLeast.conditions)
    if children then for i = 1, #children do walkLeaves(children[i], fn) end
    else fn(c) end
end
local function hasType(c, wanted)
    local found = false
    walkLeaves(c, function(leaf) if wanted[leaf.type] then found = true end end)
    return found
end
-- Mandatory IN_AREA siblings under ALL also constrain new behavior contributions.
-- ANY alternatives retain their existing claim semantics; leaf.area is unambiguous for counters.
local function mandatoryAreas(c,out)
    if c.type=="IN_AREA" then out[#out+1]=c end
    if c.all then for _,child in ipairs(c.all) do mandatoryAreas(child,out) end end
end
local function walkBehaviorTargets(c,fn,inherited)
    local areas={}
    for _,a in ipairs(inherited or {}) do areas[#areas+1]=a end
    if c.all then mandatoryAreas(c,areas) end
    local children=c.all or c.any or (c.atLeast and c.atLeast.conditions)
    if children then for _,child in ipairs(children) do walkBehaviorTargets(child,fn,areas) end
    elseif B.types[c.type] then fn(c,areas) end
end
local function validateReward(r, path)
    check(type(r) == "table", path, "reward object required")
    if r.provider~=nil then
        check(r.provider=="casino_bonus" or r.provider=="casino_ticket" or r.provider=="skin_unlock",
            path..".provider","unsupported reward provider")
        local limit=(r.provider=="skin_unlock" and 1) or (r.provider=="casino_ticket" and 100) or 10000000
        check(C.integer(r.amount,1,limit),path..".amount","invalid provider reward amount")
        check(r.item==nil and r.currency==nil and r.vehicleScript==nil and r.vehicleScripts==nil,
            path,"provider cannot have item/currency fields")
        check(r.label==nil or validLabel(r.label,200),path..".label","invalid provider label")
        if r.provider=="skin_unlock" then
            check(r.skinID=="winterhome.katana.crimson_requiem",path..".skinID","unsupported skin entitlement")
            check(r.source=="halloween_2026" and r.reference=="night_patrol_300",
                path,"invalid skin reward provenance")
            check(r.ticketType==nil,path..".ticketType","ticket type on skin reward")
        else
            check(r.skinID==nil and r.source==nil and r.reference==nil,path,"skin fields on casino reward")
            if r.provider=="casino_ticket" then
                check(r.ticketType==nil or r.ticketType=="lucky" or r.ticketType=="sevens"
                    or r.ticketType=="gold" or r.ticketType=="jackpot",
                    path..".ticketType","invalid scratch ticket type")
            else
                check(r.ticketType==nil,path..".ticketType","ticket type on chip reward")
            end
        end
        return false
    end
    if r.currency ~= nil then
        check(r.currency == "YeseMarket" and C.integer(r.amount, 1, 10000000), path, "invalid YeseMarket balance")
        check(r.item == nil and r.vehicleScript == nil and r.vehicleScripts == nil, path, "currency cannot have item fields")
        return true
    end
    check(itemId(r.item) and C.integer(r.amount, 1, C.MAX_ITEMS), path, "invalid item or amount")
    if r.item == "YeseMarket.VehicleTicket" then
        check(r.amount == 1, path .. ".amount", "one vehicle ticket required")
        check((r.vehicleScript == nil) ~= (r.vehicleScripts == nil), path, "exactly one of vehicleScript/vehicleScripts required")
        if r.vehicleScripts then
            check(type(r.vehicleScripts) == "table" and #r.vehicleScripts >= 1,
                path .. ".vehicleScripts", "non-empty vehicle script pool required")
            local seen = {}
            for i, script in ipairs(r.vehicleScripts) do
                check(itemId(script) and not seen[script], path .. ".vehicleScripts[" .. i .. "]", "invalid or duplicate vehicle script")
                seen[script] = true
            end
        else
            check(itemId(r.vehicleScript), path .. ".vehicleScript", "vehicle script required")
        end
        check(r.ticketName == nil or (type(r.ticketName) == "string" and #r.ticketName <= 200
            and not r.ticketName:find("[%c]")), path .. ".ticketName", "invalid ticket name")
    else check(r.vehicleScript == nil and r.vehicleScripts == nil and r.ticketName == nil, path, "ticket fields on ordinary item") end
    return false
end
local function validateRewards(rewards, path)
    check(type(rewards) == "table" and #rewards >= 1 and #rewards <= C.MAX_REWARDS,
        path, "1..8 rewards required")
    local currency = 0
    for i = 1, #rewards do
        if validateReward(rewards[i], path .. "[" .. i .. "]") then currency = currency + 1 end
    end
    check(currency <= 1, path, "at most one balance entry required")
end
local function validEvent(e, path)
    check(type(e) == "table" and C.validId(e.id), path .. ".id", "invalid activity ID")
    check(type(e.enabled) == "boolean", path .. ".enabled", "boolean required")
    -- An exchange parent has no independent reward; each option supplies its label.
    if e.exchanges == nil or e.rewardLabel ~= nil then
        check(validLabel(e.rewardLabel, 240), path .. ".rewardLabel", getText("IGUI_WinterHome0844_0e4939d3cf5f"))
    end
    if e.displayText then
        check(type(e.displayText) == "table", path .. ".displayText", "object required")
        for key, value in pairs(e.displayText) do
            check(({claimPrefix=true,incomplete=true,claimed=true,processing=true})[key]
                and type(value) == "string" and #value <= 120,
                path .. ".displayText." .. tostring(key), "invalid override")
        end
    end
    if e.exchanges ~= nil then
        check(type(e.exchanges)=="table" and #e.exchanges>=1 and #e.exchanges<=16,
            path..".exchanges","1..16 options required")
        check(e.condition==nil and e.claim==nil and e.rewards==nil and e.randomRewards==nil,
            path,"exchange parent must not have a separate claim")
        local seen={}
        e._exchanges={}
        for i,x in ipairs(e.exchanges) do
            local p=path..".exchanges["..i.."]"
            check(type(x)=="table" and internalId(x.id) and not seen[x.id],p..".id","unique option ID required")
            seen[x.id]=true
            check(validLabel(x.label,120),p..".label","Chinese option label required")
            check(type(x.input)=="table" and itemId(x.input.item)
                and C.integer(x.input.amount,1,C.MAX_ITEMS),p..".input","item and amount required")
            check(x.claim==nil or type(x.claim)=="table",p..".claim","claim object required")
            local virtual={id=e.id.."__"..x.id,enabled=e.enabled,
                rewardLabel=x.label,condition={type="TURN_IN_ITEM",label=x.label,
                    item=x.input.item,amount=x.input.amount},
                rewards=x.rewards,claim=x.claim or {mode="REPEATABLE"},
                startAt=e.startAt,endAt=e.endAt,schedule=e.schedule}
            check(C.validId(virtual.id),p..".id","combined activity and option ID too long")
            validEvent(virtual,p)
            e._exchanges[x.id]=virtual
        end
        return
    end
    conditionWalk(e.condition, path .. ".condition", 0, false)
    local behaviorKeys={}
    walkLeaves(e.condition,function(c)
        if B.types[c.type] then
            check(not behaviorKeys[c.key],path..".condition.key","duplicate behavior key: "..c.key)
            behaviorKeys[c.key]=true
        end
    end)
    check(type(e.claim) == "table", path .. ".claim", "claim object required")
    local mode = e.claim.mode
    check(({ONCE_ACCOUNT=true, ONCE_CHARACTER=true, DAILY=true, WEEKLY=true,
        MONTHLY=true, PER_WINDOW=true, REPEATABLE=true})[mode], path .. ".claim.mode", "unsupported mode")
    if e.claim.maxPerDay ~= nil or e.claim.utcOffsetMinutes ~= nil then
        check(mode == "DAILY", path .. ".claim", "daily quota and time zone require DAILY mode")
        check(C.integer(e.claim.maxPerDay or 1, 1, 100), path .. ".claim.maxPerDay", "invalid daily quota")
        check(C.integer(e.claim.utcOffsetMinutes or 0, -720, 840),
            path .. ".claim.utcOffsetMinutes", "invalid UTC offset")
    end
    if mode == "REPEATABLE" then
        check(C.integer(e.claim.cooldownSeconds or 0, 0, 31536000), path .. ".claim.cooldownSeconds", "invalid cooldown")
        check(e.claim.maxTotal == nil or C.integer(e.claim.maxTotal, 1, 1000000), path .. ".claim.maxTotal", "invalid maxTotal")
    end
    local schedule = e.schedule
    if schedule then
        check(type(schedule) == "table", path .. ".schedule", "object required")
        check(({ALWAYS=true,ONCE=true,DAILY=true,WEEKLY=true})[schedule.type],
            path .. ".schedule.type", "supported: ALWAYS, ONCE, DAILY, WEEKLY")
        if schedule.type == "DAILY" or schedule.type == "WEEKLY" then
            check(C.integer(schedule.utcOffsetMinutes, -720, 840), path .. ".schedule.utcOffsetMinutes", "explicit UTC offset required")
            check(C.integer(schedule.hour, 0, 23) and C.integer(schedule.minute, 0, 59),
                path .. ".schedule.hour/minute", "hour 0..23 and minute 0..59 required")
            if schedule.type == "WEEKLY" then
                check(C.integer(schedule.weekday, 1, 7), path .. ".schedule.weekday", "Monday=1..Sunday=7")
            end
            check(C.integer(schedule.durationSeconds, 1,
                (schedule.type == "DAILY" and 86400 or 604800)),
                path .. ".schedule.durationSeconds", "duration exceeds period")
        end
    end
    if e.startAt ~= nil then check(C.integer(e.startAt, 0, 4102444800), path .. ".startAt", "invalid timestamp") end
    if e.endAt ~= nil then check(C.integer(e.endAt, 0, 4102444800), path .. ".endAt", "invalid timestamp") end
    check(not e.startAt or not e.endAt or e.startAt < e.endAt, path .. ".endAt", "must exceed startAt")
    check(not schedule or (schedule.type ~= "DAILY" and schedule.type ~= "WEEKLY")
        or (e.startAt == nil and e.endAt == nil), path .. ".schedule", "automatic schedule cannot use startAt/endAt")
    if hasType(e.condition, {WINDOW_ZOMBIE_KILLS=true}) then
        check(e.startAt ~= nil and e.endAt ~= nil and mode == "ONCE_ACCOUNT",
            path .. ".condition", "legacy window kills requires single ONCE_ACCOUNT window")
    end
    if e.claimAfterEnd ~= nil then check(type(e.claimAfterEnd) == "boolean", path .. ".claimAfterEnd", "boolean required") end
    if e.graceSeconds ~= nil then check(C.integer(e.graceSeconds, 0, 604800), path .. ".graceSeconds", "invalid grace") end
    if e.graceSeconds and e.graceSeconds > 0 then
        check(e.claimAfterEnd == true, path .. ".claimAfterEnd", "required for grace")
    end
    if e.globalLimit then
        check(type(e.globalLimit) == "table" and C.integer(e.globalLimit.count, 1, 1000000), path .. ".globalLimit.count", "invalid limit")
        check(e.globalLimit.scope == "LIFETIME" or e.globalLimit.scope == "WINDOW", path .. ".globalLimit.scope", "invalid scope")
    end
    if e.rewards ~= nil then validateRewards(e.rewards, path .. ".rewards") end
    if e.randomRewards ~= nil then
        check(type(e.randomRewards) == "table" and #e.randomRewards >= 1 and #e.randomRewards <= 8,
            path .. ".randomRewards", "1..8 weighted groups required")
        for i, group in ipairs(e.randomRewards) do
            check(type(group) == "table" and C.integer(group.weight, 1, 100000),
                path .. ".randomRewards[" .. i .. "].weight", "invalid weight")
            validateRewards(group.rewards, path .. ".randomRewards[" .. i .. "].rewards")
        end
    end
    check((e.rewards == nil) ~= (e.randomRewards == nil), path, "exactly one of rewards/randomRewards required")
    if hasType(e.condition, {TURN_IN_ITEM=true}) then
        local function hasCurrency(list)
            for _, r in ipairs(list) do if r.currency then return true end end
            return false
        end
        check(not (e.rewards and hasCurrency(e.rewards)),path .. ".rewards",
            "TURN_IN_ITEM cannot combine with non-rollbackable balance")
        if e.randomRewards then for i, group in ipairs(e.randomRewards) do
            check(not hasCurrency(group.rewards),path .. ".randomRewards["..i.."]",
                "TURN_IN_ITEM cannot combine with non-rollbackable balance")
        end end
    end
end

local TEXT_KEYS = {
    configError = true,
    unknown = true, badId = true, claimPrefix = true,
    incomplete = true, claimed = true, processing = true,
    lockedMark = true, claimedMark = true, statusSeparator = true,
    progressSeparator = true,
}
local STATUS_KEYS = {
    disabled = true, not_started = true, ended = true,
    account_error = true, character_error = true, cooldown = true,
    server_error = true, balance_full = true, bank_unavailable = true, full = true,
}
local RESULT_KEYS = {
    success = true, claimed = true, cooldown = true, incomplete = true,
    disabled = true, not_started = true, ended = true,
    account_error = true, character_error = true, unknown = true,
    item_error = true, vehicle_pool_empty = true, inventory_error = true, server_error = true,
    balance_full = true, bank_unavailable = true, full = true,
}
local RELOAD_KEYS = { updated = true, unchanged = true, invalid = true }

local function validTextGroup(group, allowed)
    if type(group) ~= "table" then return false end
    for key, value in pairs(group) do
        if not allowed[key] or type(value) ~= "string" or #value > 300 then
            return false
        end
    end
    return true
end

local function validUiText(texts)
    if texts == nil then return true end -- Existing server files are not overwritten.
    if type(texts) ~= "table" then return false end
    for key, value in pairs(texts) do
        if key == "status" then
            if not validTextGroup(value, STATUS_KEYS) then return false end
        elseif key == "result" then
            if not validTextGroup(value, RESULT_KEYS) then return false end
        elseif key == "reload" then
            if not validTextGroup(value, RELOAD_KEYS) then return false end
        elseif not TEXT_KEYS[key] or type(value) ~= "string" or #value > 300 then
            return false
        end
    end
    return true
end

local function decodeDefinitions(parsed)
    if type(parsed) ~= "table" or type(parsed.activities) ~= "table" then
        error("configuration needs an activities array")
    end
    if not validUiText(parsed.uiText) then error("invalid uiText") end
    local list = parsed.activities
    if #list > C.MAX_EVENTS then error("too many activities") end
    local byId, ordered = {}, {}
    for i = 1, #list do
        local event = list[i]
        validEvent(event, (parsed._origins and parsed._origins[event.id])
            or ("activities[" .. i .. "] id=" .. tostring(event and event.id)))
        if byId[event.id] then error("duplicate activity ID: " .. event.id) end
        byId[event.id] = event
        ordered[#ordered + 1] = event.id
    end
    local ok, campaigns = pcall(MACE_Campaign.validate, parsed.campaigns or {}, validateRewards)
    if not ok then
        local index = tonumber(tostring(campaigns):match("campaigns%[(%d+)%]"))
        local definition = index and parsed.campaigns and parsed.campaigns[index]
        local origin = definition and parsed._origins and parsed._origins[definition.id]
        error((origin and origin .. ": " or "") .. tostring(campaigns))
    end
    for id in pairs(campaigns) do
        if byId[id] then error("duplicate activity/campaign ID: " .. id) end
    end
    return byId, ordered, parsed.uiText or {}, campaigns
end

local function selectCarousel(interval,catalog)
    local selected={}
    for _,row in ipairs(catalog) do
        if row.visible~=false and row.carousel and row.carousel.enabled
            and row.images and row.images.image then selected[#selected+1]=row end
    end
    table.sort(selected,function(a,b)
        if a.carousel.priority~=b.carousel.priority then return a.carousel.priority>b.carousel.priority end
        return a.id<b.id
    end)
    local slides={}
    for _,row in ipairs(selected) do
        slides[#slides+1]={eventId=row.id,image=row.images.image,artOnly=row.images.artOnly}
    end
    return {intervalMs=(interval or 7)*1000,slides=slides}
end

local function rejectConfig(reason, readingCatalog)
    if lastRejectedText ~= reason then log("Config error: " .. reason) end
    lastRejectedText = reason
    configValid = false
    -- Text remains readable even on the first invalid configuration load.
    -- All execution is disabled; the error appears at the live mechanic marker.
    if readingCatalog then Content.commit(readingCatalog, data.noticeVersions)
    elseif not loadedText then Content.commit({}) end
    S.banners = {intervalMs = 7000, slides = {}}
    Effects.configure({})
    eventsById, order = {}, {}
    behaviorTargets = {}
    behaviorIdentifiers = {}
    MACE_Campaign.configure({}, data, grantRewards)
    return false, "invalid"
end

local function refreshConfig(bootstrap, force)
    local readOk, definitions, fingerprint, source = pcall(MACE_ConfigFiles.load, bootstrap)
    if not readOk then return rejectConfig(tostring(definitions)) end
    if configValid and fingerprint == loadedText then
        if force then
            local assets=require("MewrenAssets/AssetServer")
            if assets and assets.invalidateScope then assets.invalidateScope("activity") end
        end
        return true, "unchanged"
    end
    local contentOK, catalog = pcall(Content.prepare, definitions)
    if not contentOK then
        return rejectConfig(tostring(catalog), Content.readOnly(definitions))
    end
    local parsed, byId, ordered, texts, campaigns = pcall(decodeDefinitions, definitions)
    if not parsed then return rejectConfig(tostring(byId), catalog) end
    S.banners=selectCarousel(definitions.carouselIntervalSeconds,catalog)
    eventsById, order, uiText = byId, ordered, texts
    behaviorTargets = {}
    behaviorIdentifiers = {}
    for _,id in ipairs(order) do
        local event=eventsById[id]
        -- Compile repeatedly queried condition presence once per config reload.
        -- Only runtime metadata is attached; user JSON and claim data do not change.
        event._hasKillCounter=not event._exchanges and hasType(event.condition,
            {WINDOW_ZOMBIE_KILLS=true,PERIOD_ZOMBIE_KILLS=true})
        event._hasLegacyKillCounter=not event._exchanges and hasType(event.condition,{WINDOW_ZOMBIE_KILLS=true})
        event._hasOnlineCounter=not event._exchanges and hasType(event.condition,{ONLINE_MINUTES=true})
        if not event._exchanges then
            walkBehaviorTargets(event.condition,function(c,areas)
                if event.enabled and B.types[c.type] then
                    behaviorTargets[c.type]=behaviorTargets[c.type] or {}
                    table.insert(behaviorTargets[c.type],{event=event,condition=c,areas=areas})
                    B.indexInterest(behaviorIdentifiers,c)
                end
            end)
        end
    end
    MACE_Campaign.configure(campaigns, data, grantRewards)
    Content.commit(catalog,data.noticeVersions);Effects.configure(definitions.effects or {})
    configValid = true
    loadedText = fingerprint
    lastRejectedText = nil
    local count = 0
    for _ in pairs(campaigns) do count = count + 1 end
    log("Loaded " .. #order .. " activities, " .. count .. " campaigns, " .. #(definitions.effects or {}) .. " effects (" .. source .. ")")
    return true, "updated"
end

local WH_Storage = require "Core/WH_Storage"
local function saveEventData()
    if not data then return true end
    local ok, err = WH_Storage.saveDomainTable("activity", "events", data)
    if not ok then
        log("ERROR: saveEventData failed: " .. tostring(err))
    end
    return ok, err
end
local function ensureLoaded()
    if data then return end
    local loaded, srcTag, err = WH_Storage.loadDomainTable("activity", "events", C.DATA_KEY, function()
        return {}
    end)
    if err or type(loaded) ~= "table" then
        error("mace_storage_load_failed: " .. tostring(err))
    end
    data = loaded
    if srcTag == "legacy_gmd" then saveEventData() end
    if not S._maceSaveHooked and Events then
        S._maceSaveHooked = true
        if Events.OnSave then Events.OnSave.Add(function() saveEventData() end) end
        if Events.OnServerFinishSaving then Events.OnServerFinishSaving.Add(function() saveEventData() end) end
        if Events.OnPlayerDisconnect then Events.OnPlayerDisconnect.Add(function() saveEventData() end) end
    end
    if type(data.claims) ~= "table" then data.claims = {} end
    if type(data.manual) ~= "table" then data.manual = {} end
    if type(data.killWindows) ~= "table" then data.killWindows = {} end
    for _, name in ipairs({"periods", "progress", "counters", "online", "globalClaims", "completed", "settlements", "noticeVersions", "eventReads"}) do
        if type(data[name]) ~= "table" then data[name] = {} end
    end
    if type(data.campaigns) ~= "table" then data.campaigns = {} end
    refreshConfig(true, false)
    Effects.install()
    lastPollAt = getTimestampMs()
end

local function accountId(player) return Transport.rewardAccountId(player) end

-- The persisted active slot is authoritative. Editing a schedule never changes
-- its slot or ID. Only crossing its previously persisted next boundary advances it.
local function scheduleSlot(event, now)
    local sc = event.schedule
    local length = sc.type == "DAILY" and 86400 or 604800
    local offset = sc.utcOffsetMinutes * 60
    local phase = sc.hour * 3600 + sc.minute * 60
    if sc.type == "WEEKLY" then phase = phase + (sc.weekday - 1) * 86400 end
    local origin = sc.type == "WEEKLY" and -3 * 86400 or 0
    local start = math.floor((now + offset - origin - phase) / length) * length
        + origin + phase - offset
    return start, start + sc.durationSeconds, start + length
end
local function automatic(event)
    return event.schedule and (event.schedule.type == "DAILY" or event.schedule.type == "WEEKLY")
end
local function periodFor(event, now)
    if not automatic(event) then return "once", event.startAt, event.endAt end
    local id = event.id
    local row = data.periods[id]
    if type(row) ~= "table" then
        local start, finish, boundary = scheduleSlot(event, now)
        row = { seq = 1, id = "p1:" .. tostring(start), start = start,
            finish = finish, boundary = boundary, previous = nil }
        data.periods[id] = row
    elseif now >= row.boundary then
        -- A skipped shutdown interval only creates the presently active slot.
        local start, finish, boundary = scheduleSlot(event, now)
        -- On edited rules, a freshly computed slot can predate the saved
        -- boundary. Defer until a future genuine boundary in that case.
        if start >= row.boundary then
            row.previous = { id = row.id, start = row.start, finish = row.finish }
            row.seq = (tonumber(row.seq) or 1) + 1
            row.id = "p" .. tostring(row.seq) .. ":" .. tostring(start)
            row.start, row.finish, row.boundary = start, finish, boundary
        else
            row.boundary = boundary > now and boundary or now + 1
        end
    end
    return row.id, row.start, row.finish
end
local function openFor(event, now)
    local period, start, finish = periodFor(event, now)
    return event.enabled and (not start or now >= start)
        and (not finish or now < finish), period, start, finish
end
local function progressKey(event, account, period)
    return event.id .. ":" .. account .. ":" .. period
end
local function currentKills(event, player, account, now, period, active)
    local legacy = hasType(event.condition, {WINDOW_ZOMBIE_KILLS=true})
    local key = legacy and (event.id .. ":" .. account)
        or progressKey(event, account, period)
    local storage = legacy and data.killWindows or data.progress
    local row = storage[key]
    if type(row) ~= "table" then
        row = { total = 0, characters = {} }
        storage[key] = row
    end
    -- Market-backed window/period progress is already updated by onConfirmedKill.
    if KillRouter.marketEnabled() then
        return math.max(0,math.floor(tonumber(row.total) or 0))
    end
    -- Failover from a market kill feed to native sampling must rebaseline,
    -- never retrospectively re-add kills that the market already counted.
    if row.source=="market" then
        row.characters={}
        row.lastSampleMs=nil
        row.source="native"
    end
    -- Old startAt/endAt are advisory fields, never record identity.
    local descriptor = player:getDescriptor()
    local characterId = descriptor and descriptor:getID()
    local kills = tonumber(player:getZombieKills())
    if type(characterId) ~= "number" or characterId <= 0 or not kills or kills < 0 then
        return math.max(0, math.floor(tonumber(row.total) or 0))
    end
    -- One SteamID may have multiple distinct online characters. Only use the
    -- character as a kill-counter baseline, never as a reward/account quota.
    local identity = (player:getUsername() or ""):lower() .. ":" .. tostring(characterId)
    local previous = row.characters and row.characters[identity]
    if type(row.characters) ~= "table" then row.characters = {} end
    local nowMs = getTimestampMs()
    local sessions=killSessions[account] or {}
    -- Follow the SAME character object across server samples, not the last
    -- character seen on this Steam account (which could be another login).
    local continuous = sessions[identity] == player and row.lastSampleMs
        and nowMs >= row.lastSampleMs
    if active and continuous and type(previous) == "number" and kills > previous then
        row.total = math.min(10000000, math.max(0, math.floor(tonumber(row.total) or 0))
            + math.floor(kills - previous))
    end
    row.characters[identity] = math.floor(kills)
    row.lastAccount, row.lastCharacter, row.lastSampleMs = account, identity, nowMs
    sessions[identity]=player
    killSessions[account]=sessions
    return math.max(0, math.floor(tonumber(row.total) or 0))
end
function S.recordConfirmedKill(player,zombie)
    if not configValid then return end
    local account=accountId(player)
    if not account then return end
    local now=getTimestamp()
    for _,id in ipairs(order) do
        local event=eventsById[id]
        -- Also supports a definition injected by an admin/test harness rather
        -- than passing through refreshConfig's normal flag compilation.
        if event._hasKillCounter==nil then
            event._hasKillCounter=hasType(event.condition,{WINDOW_ZOMBIE_KILLS=true,PERIOD_ZOMBIE_KILLS=true})
            event._hasLegacyKillCounter=hasType(event.condition,{WINDOW_ZOMBIE_KILLS=true})
        end
        if event._hasKillCounter then
            local active,period=openFor(event,now)
            if active then
                local legacy=event._hasLegacyKillCounter
                local key=legacy and (event.id..":"..account) or progressKey(event,account,period)
                local storage=legacy and data.killWindows or data.progress
                local row=storage[key]
                if type(row)~="table" then row={total=0,characters={}};storage[key]=row end
                row.total=math.min(10000000,math.max(0,math.floor(tonumber(row.total) or 0))+1)
                row.source="market"
            end
        end
    end
end

local function onlineMinutes(event, account, period)
    local row = data.online[progressKey(event, account, period)]
    return row and math.floor((tonumber(row.seconds) or 0) / 60) or 0
end
local function sampleProgress()
    if not configValid then return end
    local now, nowMs = getTimestamp(), getTimestampMs()
    local players = Transport.players()
    if not players then return end
    local seen,seenPlayers = {},{}
    for i = 0, players:size() - 1 do
        local player = players:get(i)
        local account = accountId(player)
        if account then
            seen[account] = true
            seenPlayers[player]=true
            for _, id in ipairs(order) do
                local event = eventsById[id]
                if event._hasKillCounter or event._hasOnlineCounter then
                    local active, period = openFor(event, now)
                    if event._hasKillCounter then
                        -- Closed samples update a baseline, never the total.
                        currentKills(event, player, account, now, period, active)
                    end
                    if event._hasOnlineCounter then
                    local key = progressKey(event, account, period)
                    local row = data.online[key] or {seconds=0}
                    data.online[key] = row
                    if active and onlineSessions[account] == true
                        and row.lastMs and row.lastMs <= nowMs
                        and nowMs - row.lastMs <= 10000 and row.wasActive then
                        row.seconds = math.min(600000000, (row.seconds or 0)
                            + (nowMs - row.lastMs) / 1000)
                    end
                    row.lastMs, row.wasActive = nowMs, active
                    onlineSessions[account] = true
                    end
                end -- conditional progress sampling required by this event
            end
        end
    end
    for account,sessions in pairs(killSessions) do
        if not seen[account] then killSessions[account] = nil
        else
            for id,player in pairs(sessions) do
                if not seenPlayers[player] then sessions[id]=nil end
            end
        end
    end
    for account in pairs(onlineSessions) do if not seen[account] then onlineSessions[account] = nil end end
end

local function safehouseMember(player)
    local houses = SafeHouse.getSafehouseList()
    if not houses then return false end
    local username = player:getUsername()
    for i = 0, houses:size() - 1 do
        local house = houses:get(i)
        if house:isOwner(username) or house:playerAllowed(username) then return true end
    end
    return false
end

local Conditions=require "MewrenActivity/MAC_Conditions"
local acceptsItem=Conditions.itemsMatch

local function itemCount(player, condition)
    -- Same physical inventory scope as all item turn-in actions.
    return Inventory.countPlayer(player,function(item) return acceptsItem(condition,item) end)
end
local function claimRecord(event, player, account, now, period)
    local key = C.claimKey(event, player, account, now)
    if not key then return nil end
    if automatic(event) and (event.claim.mode == "PER_WINDOW"
        or event.claim.mode == "ONCE_ACCOUNT" or event.claim.mode == "ONCE_CHARACTER") then
        key = key .. ":period:" .. period
    end
    return event.id .. ":" .. key
end
local function conditionProgress(c, player, account, event, period, active)
    local children = c.all or c.any or (c.atLeast and c.atLeast.conditions)
    if children then
        local metCount, entries = 0, {}
        for i = 1, #children do
            local met, part = conditionProgress(children[i], player, account, event, period, active)
            if met then metCount = metCount + 1 end
            for _, entry in ipairs(part) do entries[#entries+1] = entry end
        end
        local need = c.all and #children or (c.atLeast and c.atLeast.count or 1)
        return metCount >= need, entries
    end
    local current, target = 0, 1
    local t = c.type
    local sampled,nativeTarget=Conditions.native(c,player)
    if sampled~=nil then current,target=sampled,nativeTarget
    elseif t == "WINDOW_ZOMBIE_KILLS" or t == "PERIOD_ZOMBIE_KILLS" then
        target=c.amount; current=math.min(target,currentKills(event,player,account,getTimestamp(),period,active))
    elseif t == "ONLINE_MINUTES" then
        target=c.amount; current=math.min(target,onlineMinutes(event,account,period))
    elseif t == "COUNTER" then
        target=c.amount
        local scopeKey = c.scope == "LIFETIME" and "lifetime" or period
        current=math.min(target, tonumber(data.counters[progressKey(event,account,scopeKey) .. ":" .. c.key]) or 0)
    elseif B.types[t] then
        target=c.amount
        local scopeKey=c.scope=="LIFETIME" and "lifetime" or period
        local who=c.progressScope=="GLOBAL" and "global" or account
        current=math.min(target,tonumber(data.counters[progressKey(event,who,scopeKey)..":behavior:"..c.key]) or 0)
    elseif t == "MANUAL" then current=data.manual[event.id .. ":" .. account] == true and 1 or 0
    elseif t == "TURN_IN_ITEM" then
        target=c.amount;current=math.min(target,itemCount(player,c))
    elseif t == "ACTIVITY_CLAIMED" or t == "ACTIVITY_NOT_CLAIMED" then
        local other=eventsById[c.activityId]
        local found=false
        if other then
            local otherPeriod=periodFor(other,getTimestamp())
            local key=claimRecord(other,player,account,getTimestamp(),otherPeriod)
            found=key and data.claims[key] and data.claims[key].count>0 or false
        end
        current=(t=="ACTIVITY_CLAIMED" and found or t=="ACTIVITY_NOT_CLAIMED" and not found) and 1 or 0
    end
    return current>=target,{{type=t,label=c.label,current=current,target=target}}
end
local function globalKey(event, period)
    return event.id .. ":" .. (event.globalLimit.scope == "LIFETIME" and "lifetime" or period)
end
local function stateFor(event, player, account, now)
    if not configValid then return {code="server_error"} end
    if not account then return {code="account_error"} end
    local active, period, start, finish=openFor(event,now)
    local grace=event.claimAfterEnd and (event.graceSeconds or 0) or 0
    local inGrace=event.enabled and finish and now>=finish and now<finish+grace
    if not active and not inGrace then
        return {code=not event.enabled and "disabled" or
            (start and now<start and "not_started" or "ended")}
    end
    local key=claimRecord(event,player,account,now,period)
    if not key then return {code="character_error"} end
    local limit=C.limitState(event,data.claims[key],now)
    local met, conditions=conditionProgress(event.condition,player,account,event,period,active)
    local completionKey=progressKey(event,account,period)
    if active and met then data.completed[completionKey]=true end
    if inGrace then met=data.completed[completionKey]==true and met end
    if limit then return {code=limit,conditions=conditions,period=period,key=key} end
    if not met then return {code="incomplete",conditions=conditions} end
    if event.globalLimit and (data.globalClaims[globalKey(event,period)] or 0)>=event.globalLimit.count then
        return {code="full",conditions=conditions}
    end
    return {code="ready",conditions=conditions,period=period,key=key}
end

local function send(player, command, payload)
    -- Send the matching text revision with every reply, including reload toasts.
    payload.uiText = uiText
    Transport.reply(player, C.MODULE, command, payload)
end

-- Public display state. Only this projection is consumed by activity cards.
-- Core reward eligibility/progress and external gameplay are never inferred
-- from an administrator's free-form timeText.
local function phase(enabled,first,last,now)
    if enabled==false then return "disabled" end
    if first and now<first then return "not_started" end
    if last and now>=last then return "ended" end
    return "active"
end
local function noteState(row,now)
    local s=row.schedule
    if not s then
        if row.startAt and row.endAt then
            return {code=phase(true,row.startAt,row.endAt,now),startAt=row.startAt,endAt=row.endAt}
        end
        return {code="notice"}
    end
    if s.type=="ALWAYS" then return {code="active",schedule=s} end
    if not s.durationSeconds then return {code="notice",schedule=s} end
    local length=s.type=="HOURLY" and 3600 or s.type=="DAILY" and 86400 or 604800
    local offset=(s.utcOffsetMinutes or row.utcOffsetMinutes or 480)*60
    local origin=s.type=="WEEKLY" and -3*86400 or 0
    local shift=(s.hour or 0)*3600+s.minute*60
    if s.type=="WEEKLY" then shift=shift+(s.weekday-1)*86400 end
    local start=math.floor((now+offset-origin)/length)*length+origin+shift-offset
    if now<start and now<start-length+s.durationSeconds then start=start-length end
    local finish=start+s.durationSeconds
    return {code=phase(true,start,finish,now),startAt=start,endAt=finish,
        nextAt=now<start and start or start+length,schedule=s}
end
local phases={active=true,not_started=true,ended=true,disabled=true,unknown=true,notice=true,market_unavailable=true}
local function externalState(row,now)
    local providers=WinterHomeActivityStatusProviders
    local fn=type(providers)=="table" and providers[row.statusSource]
    if type(fn)~="function" then return {code="unknown"} end
    local ok,value=pcall(fn,now)
    if not ok or type(value)~="table" or not phases[value.code] then return {code="unknown"} end
    local out={code=value.code}
    for _,k in ipairs({"startAt","endAt","nextAt"}) do
        local n=value[k]
        if type(n)=="number" and n==n and n>=0 and n<=4102444800 then out[k]=math.floor(n) end
    end
    local s=value.schedule
    if type(s)=="table" then
        local q={}
        for _,k in ipairs({"type","hour","minute","weekday","durationSeconds","intervalMinutes","utcOffsetMinutes"}) do
            local n=s[k]
            if k=="type" then
                if n=="DAILY" or n=="WEEKLY" or n=="HOURLY" or n=="INTERVAL" or n=="ALWAYS" then q[k]=n end
            elseif type(n)=="number" and n==n and math.abs(n)<604801 then q[k]=n end
        end
        if q.type then out.schedule=q end
    end
    return out
end
local stateAt,stateConfig,stateRows,stateSignature,stateSerial=nil,nil,{},nil,0
local function publicStates(now)
    local revision=Content.revision()
    if now==stateAt and revision==stateConfig then return stateRows,tostring(stateSerial) end
    local rows,parts,effects={},{},{}
    for _,e in ipairs(Effects.snapshot(now)) do effects[e.id]=e end
    for _,row in ipairs(Content.get()) do
        if row.visible~=false then
            local result
            if not configValid then result={code="unknown"}
            elseif row.statusSource then result=externalState(row,now)
            elseif row.kind=="effect" then
                local e=effects[row.id]
                if not e then result={code="unknown"}
                else
                    result={code=e.code,startAt=e.startAt,endAt=e.endAt}
                    if e.dailyHours then
                        result=C.effectDailyWindow(e,now)
                    end
                end
            elseif row.kind=="activity" then
                local event=eventsById[row.id]
                if event then
                    local _,_,first,last=openFor(event,now)
                    result={code=phase(event.enabled,first,last,now),startAt=first,endAt=last,schedule=event.schedule}
                else result={code="unknown"} end
            elseif row.kind=="campaign" then
                result={code=phase(row.enabled,row.startAt,row.endAt,now),startAt=row.startAt,endAt=row.endAt}
            else result=noteState(row,now) end
            rows[row.id]=result
            local q=result.schedule or {}
            parts[#parts+1]=table.concat({row.id,result.code,tostring(result.startAt),tostring(result.endAt),
                tostring(result.nextAt),tostring(q.type),tostring(q.hour),tostring(q.minute),tostring(q.weekday),
                tostring(q.durationSeconds),tostring(q.intervalMinutes),tostring(q.utcOffsetMinutes)},":")
        end
    end
    local signature=revision.."|"..table.concat(parts,"|")
    if signature~=stateSignature then stateSerial=stateSerial+1;stateSignature=signature end
    stateRows=rows;stateAt=now;stateConfig=revision
    return rows,tostring(stateSerial)
end

local function snapshot(player,knownRevision)
    ensureLoaded()
    local account, now = accountId(player), getTimestamp()
    local list = {}
    for i = 1, #order do
        local event = eventsById[order[i]]
        local exchanges
        if event._exchanges then
            exchanges={}
            for _,option in ipairs(event.exchanges) do
                local virtual=event._exchanges[option.id]
                local okExchange,exchangeState=pcall(stateFor,virtual,player,account,now)
                if not okExchange then
                    log("Exchange status error "..virtual.id..": "..tostring(exchangeState))
                    exchangeState={code="server_error"}
                end
                -- When the activity is scheduled/not started/ended, stateFor
                -- deliberately returns only a status. Exchange options still
                -- need the ordinary item-progress row (0/5, 3/5, 5/5), so
                -- sample the same server-authoritative inventory as claiming.
                -- This read does NOT unlock a claim, consume items, or update
                -- saved completion/progress: code remains the original status.
                local progress=exchangeState.conditions
                if type(progress)~="table" or #progress==0 then
                    local itemCondition=virtual.condition
                    local okCount,held=pcall(itemCount,player,itemCondition)
                    if okCount and type(held)=="number" then
                        progress={{type="TURN_IN_ITEM",label=itemCondition.label,
                            current=math.max(0,math.min(itemCondition.amount,math.floor(held))),
                            target=itemCondition.amount}}
                    else
                        log("Exchange inventory progress error "..virtual.id..": "..tostring(held))
                        exchangeState.code="server_error"
                    end
                end
                exchanges[#exchanges+1]={id=option.id,label=option.label,
                    code=exchangeState.code,conditions=progress}
            end
        end
        local ok, state
        if event._exchanges then
            ok=true;state={code=exchanges[1] and exchanges[1].code or "server_error"}
        else ok,state=pcall(stateFor,event,player,account,now) end
        if not ok then
            log("Status error " .. event.id .. ": " .. tostring(state))
            state = { code = "server_error" }
        end
        list[#list + 1] = {
            id = event.id, rewardLabel = event.rewardLabel,rewardPreview=R.preview(event.rewards),
            displayText = event.displayText,
            code = state.code, conditions = state.conditions, exchanges=exchanges,
        }
    end
    local reads={}
    local record=data.eventReads[Transport.accountId(player)]
    for _,row in ipairs(Content.get()) do
        if row.visible~=false and type(record)=="table" then reads[row.id]=record[row.id] end
    end
    local public,publicRevision=publicStates(now)
    send(player, "status", { list = list, campaigns = MACE_Campaign.snapshot(player,now),
        activityStates=public,stateRevision=publicRevision,
        catalog=knownRevision~=Content.revision() and Content.get() or nil,revision=Content.revision(),
        readVersions=reads, configError=not configValid and lastRejectedText or nil,
        effects=Effects.snapshot(now),banners=S.banners,now=now,
        health = configValid and "ok" or (loadedText and "stale" or "config_error") })
end

grantRewards = require("MewrenActivity/MAC_RewardGrant").grant
local Banner=require "Core/WH_NotifyServer"

local function turnIns(condition, out)
    if condition.type == "TURN_IN_ITEM" then out[#out+1] = condition end
    local children=condition.all or condition.any or
        (condition.atLeast and condition.atLeast.conditions)
    if children then for _, child in ipairs(children) do turnIns(child,out) end end
end
local function chosenRewards(event, key)
    if event.rewards then return event.rewards end
    data.pending = data.pending or {}
    local chosen = data.pending[key]
    if type(chosen) == "table" and type(chosen.rewards) == "table" then
        return chosen.rewards
    end
    local sum=0
    for _,group in ipairs(event.randomRewards) do sum=sum+group.weight end
    local roll=ZombRand and (ZombRand(sum)+1) or math.random(sum)
    for i,group in ipairs(event.randomRewards) do
        roll=roll-group.weight
        if roll<=0 then
            -- Persist the actual selected reward, so later configuration edits
            -- cannot silently reroll a failed attempt.
            data.pending[key]={index=i,rewards=group.rewards}
            return group.rewards
        end
    end
    error("random reward selection failed")
end
local function preflightBalance(player,rewards)
    local reward=rewards[1]
    if reward.currency ~= "YeseMarket" then return true end
    local market=YeseMarketServer
    if not market or type(market.AddCoins)~="function"
        or type(market.GetCoins)~="function" or type(market.CoinRoom)~="function" then
        return false,"bank_unavailable"
    end
    local ok,room=pcall(market.CoinRoom,player)
    if not ok or type(room)~="number" then return false,"bank_unavailable" end
    if room<reward.amount then return false,"balance_full" end
    return true
end
local function claim(player, id, exchangeId)
    ensureLoaded()
    if not C.validId(id) then return end
    if not configValid then send(player,"result",{id=id,exchangeId=exchangeId,code="server_error"}); return end
    local event=eventsById[id]
    if not event then send(player,"result",{id=id,exchangeId=exchangeId,code="unknown"}); return end
    if event._exchanges then
        if not C.validId(exchangeId) or not event._exchanges[exchangeId] then
            send(player,"result",{id=id,exchangeId=exchangeId,code="unknown"});return
        end
        event=event._exchanges[exchangeId]
    elseif exchangeId~=nil then
        send(player,"result",{id=id,exchangeId=exchangeId,code="unknown"});return
    end
    local account,now=accountId(player),getTimestamp()
    local ok,state=pcall(stateFor,event,player,account,now)
    if not ok then
        log("Claim check error "..id..": "..tostring(state))
        send(player,"result",{id=id,exchangeId=exchangeId,code="server_error"}); return
    end
    if state.code~="ready" then
        send(player,"result",{id=id,exchangeId=exchangeId,code=state.code}); snapshot(player); return
    end
    local key=state.key
    if data.settlements[key] and data.settlements[key].kind ~= "reward_bundle" then
        -- An earlier AddCoins call had an ambiguous outcome. Never pay twice.
        send(player,"result",{id=id,exchangeId=exchangeId,code=data.settlements[key].kind=="item_exchange"
            and "server_error" or "bank_unavailable"}); return
    end
    local rewards=chosenRewards(event,key)
    local bundle = data.settlements[key]
    if not bundle and R.isBundle(rewards) then
        local code
        bundle,code=R.create(rewards)
        if not bundle then send(player,"result",{id=id,exchangeId=exchangeId,code=code});return end
        -- Provider receipts historically used only account + event ID. Keep
        -- that identity for the first/unfinished legacy claim, but each later
        -- repeat or calendar period needs its own stable receipt namespace.
        local prefix=event.id..":account:"..account
        if not providerHistory then
            -- Index saved claim history once per server process, not once per
            -- exchange. Successful claims maintain this small account/event index.
            providerHistory={}
            for claimKey,record in pairs(data.claims) do
                if type(claimKey)=="string" and type(record)=="table" and (record.count or 0)>0 then
                    local owner=claimKey:match("^([^:]+:account:[^:]+)")
                    if owner then providerHistory[owner]=true end
                end
            end
        end
        if providerHistory[prefix] then
            bundle.providerRef=key..":"..tostring(((data.claims[key] or {}).count or 0)+1)
        end
        data.settlements[key]=bundle
    end
    local ready,err=true,nil
    if not bundle then ready,err=preflightBalance(player,rewards) end
    if ready then
        if bundle then ready,err=R.preflight(player,event,bundle,grantRewards)
        else ready,err=grantRewards(player,event,rewards,true) end
    end
    if not ready then send(player,"result",{id=id,exchangeId=exchangeId,code=err}); return end
    local requirements={}
    turnIns(event.condition,requirements)
    local inventory=player:getInventory()
    -- Match each required unit to a distinct inventory object. An earlier broad
    -- match can be reassigned when a later condition has fewer alternatives.
    table.sort(requirements,function(a,b)
        local ar = a.item and 1 or a.items and #a.items + 1 or C.MAX_ITEMS + 2
        local br = b.item and 1 or b.items and #b.items + 1 or C.MAX_ITEMS + 2
        return ar < br
    end)
    local slots={}
    for _,condition in ipairs(requirements) do
        for i=1,condition.amount do slots[#slots+1]=condition end
    end
    local selected=Inventory.assign(player,slots,acceptsItem)
    if not selected then send(player,"result",{id=id,exchangeId=exchangeId,code="incomplete"}); return end
    if exchangeId then
        -- Preserve an ambiguous settlement as a block on this option. Each
        -- complete request consumes exactly one fixed input bundle.
        data.settlements[key]={kind="item_exchange",stage="removing",at=now,
            option=exchangeId,account=account,bundle=bundle}
    end
    local removed={}
    local function contains(container,item)
        if not container then return false end
        local items=container:getItems()
        if not items then return false end
        for i=0,items:size()-1 do if items:get(i)==item then return true end end
        return false
    end
    local removeOk,removeErr=pcall(function()
        for _,entry in ipairs(selected) do
            local item,source=entry.item,entry.container
            if item:getContainer()~=source or not contains(source,item) or item:isEquipped() then
                error("turn-in disappeared or became equipped")
            end
            source:Remove(item)
            if contains(source,item) then error("turn-in removal failed") end
            removed[#removed+1]=entry
            sendRemoveItemFromContainer(source,item)
        end
    end)
    if not removeOk then log("Turn-in error "..id..": "..tostring(removeErr)) end
    local function restore()
        local restored=true
        for _,entry in ipairs(removed) do
            local item=entry.item
            if not contains(entry.container,item) then
                local ok=pcall(function()
                    entry.container:AddItem(item)
                    sendAddItemToContainer(entry.container,item)
                end)
                if not ok or not contains(entry.container,item) then
                    local fallback=pcall(function()
                        inventory:AddItem(item)
                        sendAddItemToContainer(inventory,item)
                    end)
                    if not fallback or not contains(inventory,item) then restored=false end
                end
            end
        end
        if exchangeId then
            if restored then data.settlements[key]=nil
            else
                data.settlements[key].stage="manual_recovery"
                log("CRITICAL: exchange rollback needs manual recovery id="..id.." account="..account)
            end
        end
        return restored
    end
    local awarded,errorCode=false,"inventory_error"
    if removeOk then
        if exchangeId then data.settlements[key].stage="granting" end
        if not bundle and rewards[1].currency then
            local bank=YeseMarketServer
            local okBefore,before=pcall(function() return bank.GetCoins(player) end)
            local journal=data.settlements[key] or {}
            journal.before=okBefore and before or nil
            journal.amount=rewards[1].amount; journal.periodId=state.period; journal.at=now
            data.settlements[key]=journal
        end
        if bundle then
            local grantOk
            grantOk,awarded,errorCode=pcall(R.grant,player,event,bundle,grantRewards)
            if not grantOk then log("Reward exception "..id..": "..tostring(awarded));awarded=false;errorCode="inventory_error" end
        else
            local grantOk
            grantOk,awarded,errorCode=pcall(grantRewards,player,event,rewards)
            if not grantOk then log("Reward exception "..id..": "..tostring(awarded));awarded=false;errorCode="inventory_error" end
        end
    end
    if not awarded then
        if not bundle and rewards[1].currency then
            log("UNCERTAIN BALANCE SETTLEMENT id="..id.." key="..key
                .."; inspect YeseMarket balance and ModData settlements before retry")
        end
        if exchangeId and removeOk then
            -- A grant can fail after crediting currency or some bundle items.
            -- Keep inputs consumed and retain the journal; automatic rollback
            -- here would permit free rewards and erase reconciliation evidence.
            data.settlements[key].stage="manual_recovery"
            log("UNCERTAIN EXCHANGE GRANT id="..id.." option="..exchangeId.." account="..tostring(account))
        else restore() end
        send(player,"result",{id=id,exchangeId=exchangeId,code=errorCode}); return
    end
    local old=data.claims[key] or {count=0}
    data.claims[key]={count=old.count+1,last=now,periodId=state.period}
    if providerHistory then providerHistory[event.id..":account:"..account]=true end
    if event.globalLimit then
        local gkey=globalKey(event,state.period)
        data.globalClaims[gkey]=(data.globalClaims[gkey] or 0)+1
    end
    local paidRewards=bundle and bundle.rewards or rewards
    data.settlements[key]=nil
    if data.pending then data.pending[key]=nil end
    Banner.reward(player,paidRewards,"event:"..key..":"..tostring(old.count+1))
    log("CLAIM id="..id.." account="..account.." period="..state.period.." count="..data.claims[key].count)
    send(player,"result",{id=id,exchangeId=exchangeId,code="success"}); snapshot(player)
end

-- Optional integration API for server-side admin scripts; no client can call this directly.
-- Called only by authoritative action observers, never by a client progress packet.
function S.hasBehaviorInterest(kind,identifier)
    return configValid and B.interested(behaviorIdentifiers,kind,identifier) or false
end
function S.recordBehavior(player,kind,identifier,amount)
    if isClient and isClient() then return false end
    ensureLoaded()
    if not configValid or not B.types[kind] or not C.integer(amount,1,1000000) then return false end
    local account=accountId(player)
    if not account then return false end
    local now=getTimestamp()
    local changed=false
    for _,target in ipairs(behaviorTargets[kind] or {}) do
        local event,c=target.event,target.condition
        local active,period=openFor(event,now)
        local inArea=true
        for _,area in ipairs(target.areas) do if not B.inside(area,player) then inArea=false;break end end
        if active and inArea and B.matches(c,kind,identifier,player) then
            local scopeKey=c.scope=="LIFETIME" and "lifetime" or period
            for _,who in ipairs({account,"global"}) do
                local key=progressKey(event,who,scopeKey)..":behavior:"..c.key
                data.counters[key]=math.min(10000000,(tonumber(data.counters[key]) or 0)+amount)
            end
            changed=true
        end
    end
    return changed
end

function S.setManualEligibility(eventId, username, allowed)
    ensureLoaded()
    if not C.validId(eventId) or not eventsById[eventId]
        or type(username) ~= "string" or username == "" then
        return false
    end
    local account=Transport.rewardAccountFromUsername(username)
    if not account then return false end
    data.manual[eventId .. ":" .. account] = allowed == true or nil
    log("MANUAL id=" .. eventId .. " account=" .. account .. " allowed=" .. tostring(allowed == true))
    return true
end

-- Server Lua integration only. No client command routes to this function.
function S.addProgress(eventId, username, counterKey, amount)
    ensureLoaded()
    local event=eventsById[eventId]
    if not event or not C.validId(eventId) or type(username)~="string"
        or event._exchanges or username=="" or not internalId(counterKey) or not C.integer(amount,1,1000000) then
        return false
    end
    local scope
    walkLeaves(event.condition,function(c)
        if c.type=="COUNTER" and c.key==counterKey then scope=c.scope end
    end)
    if not scope then return false end
    local now=getTimestamp()
    local active,period=openFor(event,now)
    if not active then return false end
    local account=Transport.rewardAccountFromUsername(username)
    if not account then return false end
    local key=progressKey(event,account,scope=="LIFETIME" and "lifetime" or period)..":"..counterKey
    data.counters[key]=math.min(10000000,(tonumber(data.counters[key]) or 0)+amount)
    return true
end

local function onCommand(module, command, player, args)
    if module ~= C.MODULE then return end
    if not player then return end
    local username = Transport.accountId(player)
    if not username then return end
    local now = getTimestampMs()
    local rateKey = username .. ":" .. command
    local delay = (command=="status" or command=="activityStates") and 1500 or (command == "reload" and 5000 or 400)
    if now - (lastRequest[rateKey] or 0) < delay then return end
    lastRequest[rateKey] = now
    if command == "status" then
        snapshot(player,type(args)=="table" and args.revision)
    elseif command=="activityStates" then
        ensureLoaded()
        local rows,version=publicStates(getTimestamp())
        if type(args)~="table" or args.stateRevision~=version or args.revision~=Content.revision() then
            send(player,"activityStates",{activityStates=rows,stateRevision=version,revision=Content.revision()})
        end
    elseif command=="readEvents" and type(args)=="table" and type(args.events)=="table" then
        ensureLoaded()
        local accepted={}
        if configValid then
            local record=data.eventReads[username]
            if type(record)~="table" then record={};data.eventReads[username]=record end
            -- Only the sender's current, visible catalog entries can be acknowledged.
            for _,row in ipairs(Content.get()) do
                if row.visible~=false and args.events[row.id]==row.noticeVersion then
                    record[row.id]=row.noticeVersion;accepted[row.id]=row.noticeVersion
                end
            end
        end
        send(player,"readResult",{accepted=accepted})
    elseif command == "reload" then
        local access = player:getAccessLevel()
        if not Transport.isLocal() and (type(access) ~= "string" or string.lower(access) ~= "admin") then return end
        ensureLoaded()
        local ok, result = refreshConfig(false, true)
        lastPollAt = now
        log("reload requested username=" .. username .. " result=" .. (ok and result or "invalid"))
        send(player, "reloadResult", { code = ok and result or "invalid" })
        snapshot(player)
    elseif (command == "campaignSubmit" or command == "campaignClaim")
        and type(args) == "table" and C.validId(args.id) and C.validId(args.stageId)
        and (command ~= "campaignSubmit" or C.validId(args.goalId)) then
        local lockKey = accountId(player) or username
        if busy[lockKey] then return end
        busy[lockKey] = true
        local ok, err = pcall(function()
            if command == "campaignSubmit" then
                MACE_Campaign.submit(player,args.id,args.stageId,args.goalId,send)
            else MACE_Campaign.claim(player,args.id,args.stageId,send) end
        end)
        busy[lockKey] = nil
        if not ok then
            log("Campaign command error: "..tostring(err))
            send(player,"campaignResult",{id=args.id,stageId=args.stageId,code="server_error"})
        end
        snapshot(player)
    elseif (command == "claim" or command=="exchange") and type(args) == "table" and C.validId(args.id) then
        local lockKey = accountId(player) or username
        if busy[lockKey] then return end
        busy[lockKey] = true
        local ok, err = pcall(claim, player, args.id,command=="exchange" and args.exchangeId or nil)
        busy[lockKey] = nil
        if not ok then
            log("Uncaught claim error: " .. tostring(err))
            send(player, "result", { id = args.id, exchangeId=args.exchangeId, code = "server_error" })
        end
    end
end

local function onTick()
    if not data then return end
    local now = getTimestampMs()
    if now>=nextBridgeCheck then
        Effects.install();nextBridgeCheck=now+5000
    end
    if now - lastKillSampleAt >= KILL_SAMPLE_INTERVAL_MS then
        lastKillSampleAt = now
        sampleProgress()
        MACE_Campaign.tick(getTimestamp())
    end
    if now - lastRateCleanupAt >= 60000 then
        lastRateCleanupAt = now
        for k, at in pairs(lastRequest) do
            if now < at or now - at > 600000 then lastRequest[k] = nil end
        end
    end
    -- Disk checks are scheduled independently from live progress/boundary ticks.
end

Scheduler.register("activity_events",function() return Scheduler.minutes("ActivityConfigCheckMinutes") end,0,function() ensureLoaded();MACE_ConfigFiles.scan(function() refreshConfig(false,false) end) end)
Transport.registerServer(C.MODULE,onCommand,ensureLoaded)
Events.OnGameStart.Add(ensureLoaded)
Events.OnServerStarted.Add(ensureLoaded)
Events.OnClientCommand.Add(onCommand)
local okRt, rt = pcall(require, "Core/WH_Runtime")
if okRt and type(rt) == "table" and type(rt.registerPausedTask) == "function" then
    if type(rt.onStartupRetry) == "function" then
        rt.onStartupRetry(function() return rt.registerPausedTask("mace_server", 1000, onTick) end)
    else
        rt.registerPausedTask("mace_server", 1000, onTick)
    end
else
    Events.OnTickEvenPaused.Add(onTick)
end
-- Boss identity observation only. Campaign kills are committed exclusively
-- through Actions.onKill from the market's confirmed-kill observer.
KillRouter.subscribe("campaigns_special_identity",{
    onCreate=MACE_Campaign.onZombieCreate,
    onHit=MACE_Campaign.onHitZombie,
    onWeaponHit=MACE_Campaign.onWeaponHit,
})
Actions.subscribe("activity_event_conditions",{
    hasInterest=S.hasBehaviorInterest,
    onBehavior=S.recordBehavior,
    onKill=S.recordConfirmedKill,
})
Actions.subscribe("campaigns",{
    hasInterest=MACE_Campaign.hasBehaviorInterest,
    onBehavior=function(player,kind,id,amount)
        -- Previously campaign events passed through S.recordBehavior's strict
        -- integer gate. Keep that gate even though consumers are now isolated.
        if not C.integer(amount,1,1000000) or not configValid then return false end
        return MACE_Campaign.recordBehavior(player,kind,id,amount,getTimestamp())
    end,
    onKill=MACE_Campaign.onConfirmedKill,
})
return S
