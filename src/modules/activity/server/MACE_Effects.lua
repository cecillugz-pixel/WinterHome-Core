-- The market files are untouched. Only calls inside its real kill settlement
-- are adapted; the native RNG, attribution and duplicate-death guard run once.
MACE_Effects=MACE_Effects or {}
local E=MACE_Effects
if E.loaded then return E end
E.loaded=true
local Core=require "MewrenActivity/Events/MACE_Core"
local definitions={}
local contexts={}
local owner,wrapped={},{ }
local unpackArgs=unpack or table.unpack
local function pack(...) return {n=select("#",...),...} end
local function current(player)
    local c=contexts[#contexts]
    return c and c.player==player and c or nil
end
local function active(e,now)
    return e.enabled==true and e.startAt and e.endAt and now>=e.startAt and now<e.endAt and Core.effectInHours(e,now)
end
function E.configure(list) definitions=list or {} end
function E.multiplier(now)
    local value=1
    -- Overlapping money events use the highest multiplier, never compound.
    for _,e in ipairs(definitions) do
        if active(e,now) then value=math.max(value,e.multiplier) end
    end
    return value
end
function E.snapshot(now)
    local rows={}
    for _,e in ipairs(definitions) do
        rows[#rows+1]={id=e.id,multiplier=e.multiplier,startAt=e.startAt,endAt=e.endAt,
            available=E.ready==true,dailyHours=e.dailyHours,
            utcOffsetMinutes=e.utcOffsetMinutes or 480,
            code=not e.enabled and "disabled" or not e.startAt and "disabled"
                or now<e.startAt and "not_started" or now>=e.endAt and "ended"
                or not E.ready and "market_unavailable"
                or not Core.effectInHours(e,now) and "outside_hours" or "active"}
    end
    return rows
end
local function balance(market,player)
    if type(market.GetCoins)=="function" then
        local ok,bal=pcall(market.GetCoins,player)
        return ok and tonumber(bal) or nil
    end
    local ok,data=pcall(market.PlayerData,player)
    return ok and type(data)=="table" and tonumber(data.coins) or nil
end
local function attach(market,name,factory)
    if market[name]==wrapped[name] and owner[name]==market then return end
    local original=market[name]
    wrapped[name]=factory(original)
    owner[name]=market
    market[name]=wrapped[name]
end
function E.install()
    if isClient and isClient() then return false end
    local m=YeseMarketServer
    local required={"RewardZombieKillsForPlayer","AddCoins","SendToPlayer",
        "QueueZombieKillRewardFlow","PlayerData"}
    for _,name in ipairs(required) do
        if not m or type(m[name])~="function" then E.ready=false;return false end
    end
    attach(m,"AddCoins",function(original)
        return function(player,amount,...)
            local c=current(player)
            if not c or c.creditStarted or type(amount)~="number" or amount<=0 then
                return original(player,amount,...)
            end
            c.creditStarted=true
            c.base=amount
            local before=balance(m,player)
            local result=pack(original(player,amount*c.factor,...))
            local after=balance(m,player)
            c.paid=before and after and math.max(0,after-before) or amount*c.factor
            return unpackArgs(result,1,result.n)
        end
    end)
    attach(m,"SendToPlayer",function(original)
        return function(player,command,args,...)
            local c=current(player)
            if c and c.paid~=nil and type(args)=="table" and args.key=="ZombieKillReward" then
                if c.paid<=0 then return end
                local copy={};for key,value in pairs(args) do copy[key]=value end
                copy.params={tostring(c.paid)}
                return original(player,command,copy,...)
            end
            return original(player,command,args,...)
        end
    end)
    attach(m,"QueueZombieKillRewardFlow",function(original)
        return function(player,amount,count,...)
            local c=current(player)
            if c and c.paid~=nil then amount=c.paid end
            return original(player,amount,count,...)
        end
    end)
    attach(m,"RewardZombieKillsForPlayer",function(original)
        return function(player,...)
            -- Reinstallation is cheap and handles a market loaded after us.
            -- Context always unwinds even when native inventory/network code fails.
            local factor=E.multiplier(getTimestamp())
            if factor<=1 or current(player) then return original(player,...) end
            local c={player=player,factor=factor}
            contexts[#contexts+1]=c
            local result=pack(pcall(original,player,...))
            contexts[#contexts]=nil
            if not result[1] then error(result[2],0) end
            if c.paid~=nil and type(result[2])=="number" then result[2]=c.paid end
            return unpackArgs(result,2,result.n)
        end
    end)
    E.ready=true
    if not E.reported then
        E.reported=true
        print("[MewrenActivityEvents] kill-money multiplier connected; market files unchanged")
    end
    return true
end
return E
