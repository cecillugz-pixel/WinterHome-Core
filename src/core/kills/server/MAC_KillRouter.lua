-- The market is the only authoritative source of a confirmed player kill.
-- This module does not alter market attribution, deduplication or payouts.
if isClient and isClient() then return end
MAC_KillRouter = MAC_KillRouter or {}
local R = MAC_KillRouter
if R.loaded then return R end
R.loaded = true

local lists = {create={},dead={},hit={},weaponHit={},confirmed={}}
local slots = {create="onCreate",dead="onDead",hit="onHit",weaponHit="onWeaponHit",confirmed="onKill"}

-- Derive readiness from the existing market runtime state. No extra protocol
-- flag is needed and no code in market event registration needs changing.
local cachedMarketReady = false
function R.marketEnabled()
    if cachedMarketReady then return true end
    local market=YeseMarketServer
    if type(market)=="table" and type(market.RewardZombieKill)=="function"
            and (market.EventsLoaded==true
                or (YeseMarket and YeseMarket.SinglePlayerServerLoaded==true)) then
        cachedMarketReady = true
        return true
    end
    return false
end

function R.subscribe(name,handlers)
    assert(type(name)=="string" and name~="", "invalid kill router consumer")
    assert(type(handlers)=="table", "invalid kill router handlers")
    for event,method in pairs(slots) do
        local list=lists[event]
        for i=#list,1,-1 do
            if list[i].name==name then table.remove(list,i) end
        end
        if handlers[method] then
            assert(type(handlers[method])=="function", "invalid kill router callback")
            list[#list+1]={name=name,fn=handlers[method]}
        end
    end
end
local function dispatch(event,...)
    local list=lists[event]
    for i=1,#list do
        local item=list[i]
        local ok,err=pcall(item.fn,...)
        if not ok then
            print("[MewrenActivity/KillRouter] "..item.name.." "..event.." failed: "..tostring(err))
        end
    end
end

-- Invoked solely AFTER the market's original RewardZombieKill() has resolved
-- the player and passed the original zombieRewardAlreadyPaid() check.
function R.publish(player,zombie)
    if not player or not zombie then return false end
    dispatch("confirmed",player,zombie)
    return true
end

-- Optional hit observation for special mods. It never increments kill progress.
function R.notePlayerDamage(player,zombie)
    if not player or not zombie then return false end
    dispatch("hit",zombie,player)
    return true
end
MewrenActivityKillFeed = {
    publish=function(player,zombie) return R.publish(player,zombie) end,
    notePlayerDamage=function(player,zombie) return R.notePlayerDamage(player,zombie) end,
}

if Events.OnZombieCreate then
    Events.OnZombieCreate.Add(function(zombie) dispatch("create",zombie) end)
end
-- Only older non-Boss consumers may use the standalone native fallback.
-- Campaign/Boss no longer subscribes to this error-prone death path.
if Events.OnZombieDead then
    Events.OnZombieDead.Add(function(zombie)
        if not R.marketEnabled() and #lists.dead > 0 then dispatch("dead",zombie) end
    end)
end
if Events.OnHitZombie then
    Events.OnHitZombie.Add(function(zombie,attacker) dispatch("hit",zombie,attacker) end)
end
-- Some Tank skills can apply lethal damage during OnWeaponHitCharacter,
-- before the usual market OnHitZombie hook runs. For identified Boss targets
-- only, pass that same trusted player hit to the market's EXISTING last-hit
-- marker. This does not change market ownership, dedup or reward code.
local Special=require "MewrenActivity/MAC_Conditions"
local function noteBossHitToMarket(attacker,target)
    if not R.marketEnabled() or type(instanceof)~="function" then return end
    if not instanceof(attacker,"IsoPlayer") or not instanceof(target,"IsoZombie") then return end
    local kind=Special.specialType(target)
    if not Special.isBossType(kind) then return end
    local market=YeseMarketServer
    if market and type(market.MarkZombieKillRewardAttacker)=="function" then
        local ok,err=pcall(market.MarkZombieKillRewardAttacker,target,attacker)
        if not ok then print("[MewrenActivity/KillRouter] boss hit marker failed: "..tostring(err)) end
    end
end
if Events.OnWeaponHitCharacter then
    Events.OnWeaponHitCharacter.Add(function(attacker,target,...)
        -- Keep other action observers unchanged; they only snapshot Boss type.
        noteBossHitToMarket(attacker,target)
        dispatch("weaponHit",attacker,target,...)
    end)
end
return R
