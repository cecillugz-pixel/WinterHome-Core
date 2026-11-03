-- One centralized kill event source for the Activity Center.
-- Preferred: YeseMarket authoritative server kill (last hit + death + dedup).
-- Compatibility: the pre-v0.5.2 native handlers run if the market lacks our
-- explicit ActivityKillFeedEnabled capability. Never count both paths.
if isClient and isClient() then return end
MAC_KillRouter = MAC_KillRouter or {}
local R = MAC_KillRouter
if R.loaded then return R end
R.loaded = true
local lists = {create={},dead={},hit={},weaponHit={},confirmed={}}
local slots = {create="onCreate",dead="onDead",hit="onHit",weaponHit="onWeaponHit",confirmed="onKill"}

function R.marketEnabled()
    return type(YeseMarketServer)=="table" and YeseMarketServer.ActivityKillFeedEnabled==true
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
function R.publish(player,zombie)
    -- Called only by the market after validating a player and deduplicating
    -- the dead zombie, not from client commands or a random coin reward.
    if not R.marketEnabled() or not player or not zombie then return end
    dispatch("confirmed",player,zombie)
end
-- Optional one-line bridge for any special mod that mutates HP inside its own
-- callback. Calling this before setHealth/damage guarantees attribution is
-- latched even if death fires synchronously before later event listeners.
function R.notePlayerDamage(player,zombie)
    if not player or not zombie then return false end
    dispatch("hit",zombie,player)
    return true
end
MewrenActivityKillFeed={
    publish=function(player,zombie) return R.publish(player,zombie) end,
    notePlayerDamage=function(player,zombie) return R.notePlayerDamage(player,zombie) end,
}

-- Creation and hit observation stay active in both modes. They never increment
-- progress; consumers use them only to latch this incarnation's owner/type
-- before a custom damage handler can synchronously kill the zombie. Only the
-- death submission switches between native fallback and confirmed market feed.
if Events.OnZombieCreate then
    Events.OnZombieCreate.Add(function(zombie)
        dispatch("create",zombie)
    end)
end
if Events.OnZombieDead then
    Events.OnZombieDead.Add(function(zombie)
        if not R.marketEnabled() then dispatch("dead",zombie) end
    end)
else
    print("[MewrenActivity/KillRouter] WARNING: OnZombieDead unavailable")
end
if Events.OnHitZombie then
    Events.OnHitZombie.Add(function(zombie,attacker)
        dispatch("hit",zombie,attacker)
    end)
end
if Events.OnWeaponHitCharacter then
    Events.OnWeaponHitCharacter.Add(function(attacker,target,...)
        dispatch("weaponHit",attacker,target,...)
    end)
end
return R
