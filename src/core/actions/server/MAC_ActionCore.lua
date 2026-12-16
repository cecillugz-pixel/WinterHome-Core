-- v0.5.3: a single authoritative server-side action bus.
-- Observation only: each consumer owns its original counters, windows, rewards,
-- and durable transaction protocol. No client progress packets are accepted.
if isClient and isClient() then return end
local B=require "MewrenActivity/Events/MACE_Behavior"
local KillRouter=require "MewrenActivity/MAC_KillRouter"
MAC_ActionCore=MAC_ActionCore or {}
local A=MAC_ActionCore
if A.loaded then return A end
A.loaded=true
-- Stable public services: consumers depend on these APIs, not each other's
-- private storage or event registration details.
A.inventory=require "MewrenActivity/MAC_ActionInventory"
A.conditions=require "MewrenActivity/MAC_Conditions"
A.matchesAction=B.matchesAction
local consumers,order={},{}
local failedOnce={}
local function logFailure(name,method,err)
    local key=name..":"..method
    if failedOnce[key] then return end
    failedOnce[key]=true
    print("[MewrenActivity/ActionCore] "..key.." failed: "..tostring(err))
end

function A.subscribe(name,handlers)
    assert(type(name)=="string" and name~="", "invalid action consumer")
    assert(type(handlers)=="table", "invalid action handlers")
    if not consumers[name] then order[#order+1]=name end
    consumers[name]=handlers
end

local function dispatch(method,...)
    for i=1,#order do
        local name=order[i]
        local fn=consumers[name][method]
        if fn then
            local ok,err=pcall(fn,...)
            if not ok then logFailure(name,method,err) end
        end
    end
end

function A.hasInterest(kind,id)
    if not B.types[kind] then return false end
    for i=1,#order do
        local fn=consumers[order[i]].hasInterest
        if fn then
            local ok,result=pcall(fn,kind,id)
            -- Observer failure must not suppress a real completed action.
            if not ok then
                logFailure(order[i],"hasInterest",result)
                return true
            end
            if result then return true end
        end
    end
    return false
end

function A.recordBehavior(player,kind,id,amount)
    if not player or not B.types[kind] or type(amount)~="number" or amount~=amount
        or amount==math.huge or amount<=0 then return false end
    -- A completed action is reported once to all interested systems, not once
    -- per task definition. Each subsystem enforces its own matching and caps.
    dispatch("onBehavior",player,kind,id,amount)
    return true
end

-- Trusted server adapters only. Client commands have no route to this API.
local sources={}
function A.registerEventSource(name,kinds,verify)
    assert(type(name)=="string" and name:match("^[%w_%-]+$") and #name<=64,"invalid event source")
    assert(type(kinds)=="table" and type(verify)=="function","types and authoritative verifier required")
    local set={}
    for _,kind in ipairs(kinds) do assert(type(kind)=="string" and #kind<=80,"invalid event type");set[kind]=true end
    sources[name]={types=set,verify=verify}
end
function A.hasEventSource(source,kind) return sources[source]~=nil and sources[source].types[kind]==true end
function A.publishEvent(source,player,event)
    local adapter=sources[source]
    if not player or not adapter or type(event)~="table" or not adapter.types[event.type]
        or type(event.receiptId)~="string" or #event.receiptId<1 or #event.receiptId>128
        or event.receiptId:find("[%c]") or event.committed~=true or type(event.data)~="table"
        or type(event.occurredAt)~="number" or event.occurredAt<0 or event.occurredAt>getTimestamp()+5
        or event.occurredAt~=math.floor(event.occurredAt) then return false,"invalid_receipt" end
    local amount=event.amount or 1
    if type(amount)~="number" or amount~=math.floor(amount) or amount<1 or amount>10000000 then return false,"invalid_amount" end
    local data,count={},0
    for key,value in pairs(event.data) do
        count=count+1
        if count>32 or type(key)~="string" or #key>64 or
            (type(value)~="string" and type(value)~="number" and type(value)~="boolean") or
            (type(value)=="string" and #value>512) or
            (type(value)=="number" and (value~=value or value==math.huge or value==-math.huge)) then return false,"invalid_payload" end
        data[key]=value
    end
    local accepted,verified=pcall(adapter.verify,player,event)
    if not accepted or verified~=true then return false,"unverified_receipt" end
    local copy={source=source,type=event.type,receiptId=event.receiptId,occurredAt=event.occurredAt,amount=amount,data=data}
    local failedReason=nil
    for _,name in ipairs(order) do
        local handler=consumers[name].onEvent
        if handler then
            local ok,result=pcall(handler,player,copy)
            if not ok then
                logFailure(name,"onEvent",result)
                failedReason="consumer_failed"
            elseif result==false and failedReason~="consumer_failed" then
                failedReason="consumer_busy"
            end
        end
    end
    if failedReason then return false,failedReason end
    return true
end

function A.confirmedKill(player,zombie)
    if not player or not zombie then return end
    dispatch("onKill",player,zombie)
end

-- Kill ownership, death deduplication, and the old-market compatibility path
-- stay in MAC_KillRouter. This is the only bridge into common action consumers.
KillRouter.subscribe("action_core",{onKill=A.confirmedKill})
return A
