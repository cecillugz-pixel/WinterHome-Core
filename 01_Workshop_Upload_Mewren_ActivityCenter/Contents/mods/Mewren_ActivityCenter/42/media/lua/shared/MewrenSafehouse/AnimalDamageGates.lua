-- Ported from uploaded JeevesClaims/JC_DamageGates.lua; algorithm unchanged.
--[[
    Jeeve's Claims - Animal damage gate

    This file refuses PLAYER-caused weapon damage to a claimed animal, and it
    is the first protection in this mod that the SERVER enforces for an animal
    rather than the attacking player's own game.

    ------------------------------------------------------------------
    THE HOOK, AND WHY THE OLD NOTE SAID THERE WAS NONE
    ------------------------------------------------------------------
    Every note in this mod up to 1.37.0 said damage could not be intercepted.
    That was read off the wrong end of the function. IsoGameCharacter.Hit()
    (42.20 decompile, IsoGameCharacter.java:5689-5726) runs in this order:

        5705  triggerEvent("OnWeaponHitCharacter", wielder, this, weapon, dmg)
        5707  if (LuaHookManager.TriggerHook("WeaponHitCharacter", ...)) return 0
        5710  if (this.avoidDamage) { this.avoidDamage = false; return 0.0f; }
        5724  damage = processHitDamage(...);  hitConsequences(...)

    The Lua event fires FIVE LINES ABOVE the avoidDamage check, triggerEvent is
    synchronous on the main thread (LuaEventManager.java:264 queues only when
    off-thread, and server packets are processed in the main loop --
    GameServer.java:870-913), and setAvoidDamage(boolean) is public and exposed
    (IsoGameCharacter.java:10918). So setting the flag inside the event lands
    in time and Hit() returns 0 before processHitDamage or hitConsequences ever
    run. The flag is one-shot -- Hit() clears it -- which is exactly the shape a
    per-swing gate wants, and it is neither saved nor networked.

    ------------------------------------------------------------------
    WHY THIS IS SERVER-AUTHORITATIVE, UNLIKE THE FIFTEEN ACTION GATES
    ------------------------------------------------------------------
    PlayerHitAnimalPacket is handlingType=3 (Server|Client). HitCharacter's
    default processServer relays the hit and then runs processClient ->
    process() -> WeaponHit.process(), which calls target.Hit(...) on the SERVER
    (zombie/network/fields/hit/WeaponHit.java:52). The server executes Hit() for
    real, so this event fires there and this gate holds against a modified
    client. That is what the fifteen timed-action gates in JC_HorseActions
    cannot do.

    Registered in shared/ deliberately, so ONE piece of logic serves both sides:
    the server for authority, the attacker's own client so its local copy of the
    animal never briefly shows a hit the server is about to refuse.

    ------------------------------------------------------------------
    WHAT THIS DELIBERATELY DOES NOT STOP
    ------------------------------------------------------------------
    Only a wielder that is an IsoPlayer is refused. Everything else passes
    through untouched, and that is the design line, not a limitation:

      * a zombie mauling the cow            (wielder is IsoZombie)
      * a predator                          (IsoAnimal.HitByAnimal, no event)
      * fire                                (CombatManager.applyDamage ->
                                             IsoGameCharacter.applyDamage:14410,
                                             a direct health write that never
                                             touches Hit() at all)
      * starvation, thirst, disease

    A player-placed explosive IS refused, and that is intended: IsoTrap.explosion
    passes the placer as the wielder (IsoTrap.java:784, 792), falling back to
    getFakeZombieForHit() when there is none -- which is an IsoZombie and so
    passes through.

    Two things a player does are NOT covered and cannot be, today:

      * RUNNING THE ANIMAL OVER. VehicleHitField.process calls setHealth(0.0f)
        on the server (VehicleHitField.java:47) with no event anywhere in the
        chain. The only lever is IsoAnimal.setIsInvincible, which blocks every
        setHealth-routed decrease including the zombie and the predator -- so it
        would buy roadkill protection by making the animal immortal, which is
        the opposite of what this feature is for.
      * FIRE. It has no attacker at all; a torched barn and a spreading
        wildfire are the same code path.

    Both are stated in the sandbox tooltip rather than left for a player to
    discover, for the reason DR-0099 records: an overstated mitigation on a
    public page is worse than an honest gap.
--]]

-- MewrenSafehouseAnimalProtection is NOT captured at file scope. Files in a directory load in
-- case-insensitive alphabetical order (LuaManager.java:1194), so
-- "jc_damagegates" sorts BEFORE "jeevesclaimsshared" and the table does not
-- exist yet when this file runs -- the same reason JC_VersionStamp reads its
-- VERSION at fire time instead of at load. Resolved per call; the event only
-- fires in-game, long after every file is loaded.
local function jc() return MewrenSafehouseAnimalProtection end

-- One halo per player per second. A full-auto burst is a dozen Hit() calls in
-- under a second and each one comes through here; without this the refusal
-- reads as a wall of text over the shooter's head.
local JC_LastHaloAt = {}
local JC_HALO_THROTTLE_MS = 1000

-- Same throttle on the server print, per attacker. A griefer emptying a
-- magazine into a cow should produce a log line, not sixty.
local JC_LastLogAt = {}
local JC_LOG_THROTTLE_MS = 5000

local function throttled(store, key, windowMs)
    if not key then return false end
    local now = jc().tryGet(function() return getTimeInMillis() end, 0)
    local last = store[key]
    if last and (now - last) < windowMs then return false end
    store[key] = now
    return true
end

--- Refuse this hit if a player without the "damage" capability is swinging at
--- a claimed animal.
---
--- Every field access is narrowed or wrapped. This runs on EVERY weapon hit
--- against EVERY character in the world -- players and zombies included -- so
--- an error here would be an error thousands of times a session, and the first
--- guard is the cheap one that rejects the overwhelming majority of calls.
local function OnWeaponHitCharacter(wielder, target, weapon, damage)
    if not wielder or not target then return end

    -- Cheapest discriminator first: this is a zombie hit or a player-on-player
    -- hit in almost every call, and neither is our business.
    if not jc().tryGet(function() return instanceof(target, "IsoAnimal") end, false) then
        return
    end
    if not jc().tryGet(function() return instanceof(wielder, "IsoPlayer") end, false) then
        -- Zombie, predator, or the engine's fake-zombie stand-in. Not ours.
        return
    end

    if not jc().isAnimalDamageProtectionEnabled() then return end
    if not jc().isClaimableAnimal(target) then return end

    local owner = jc().getAnimalOwner(target)
    if not owner then return end                    -- unclaimed: open season
    if jc().canAnimal(target, wielder, "damage") then return end

    -- The refusal itself. Hit() reads this five lines below the event that
    -- brought us here and returns 0 without applying anything.
    target:setAvoidDamage(true)

    local username = jc().tryGet(function() return wielder:getUsername() end, nil)

    -- Halo only where the attacker can see it. On a dedicated server this
    -- branch is never taken; the client copy of this file draws it there.
    if jc().tryGet(function() return wielder:isLocalPlayer() end, false) then
        if throttled(JC_LastHaloAt, username or "?", JC_HALO_THROTTLE_MS) then
            jc().halo(wielder, "UI_MewrenSafehouseAnimalProtection_AnimalProtected", tostring(owner))
        end
    end

    if isServer() and throttled(JC_LastLogAt, username or "?", JC_LOG_THROTTLE_MS) then
        print("[MewrenSafehouseAnimalProtection] Refused damage: " .. tostring(username)
            .. " -> animal owned by " .. tostring(owner))
    end
end

Events.OnWeaponHitCharacter.Add(function(wielder, target, weapon, damage)
    -- protectedCallVoid already swallows an error here (Event.java:57), but it
    -- swallows it into the log on every hit. Fail quietly and let the hit
    -- through rather than turn a bad claim lookup into a combat-log flood.
    local ok, err = pcall(OnWeaponHitCharacter, wielder, target, weapon, damage)
    if not ok and throttled(JC_LastLogAt, "_error", JC_LOG_THROTTLE_MS) then
        print("[MewrenSafehouseAnimalProtection] Damage gate error: " .. tostring(err))
    end
end)

print("[MewrenSafehouseAnimalProtection] Animal damage gate installed (OnWeaponHitCharacter)")
