-- Fixed casino counters use the existing Bandits body and human animation tree.
-- This is a service policy, not another creation or behavior engine.
require "MewrenBandit/NativeShared"
local Appearance=require "MewrenBandit/Appearance"
local Identity=require "MewrenBandit/CarrierIdentity"
MCBanditFixedPost=MCBanditFixedPost or {}
local F=MCBanditFixedPost
F.HEALTH=2.6
function F.IsFixed(brain)
    return type(brain)=="table" and type(brain.key)=="string" and brain.key:sub(1,11)=="casino.npc."
end
function F.IsProtected(body,brain)
    return F.IsFixed(brain) or Identity.Tag(body)~=nil or Identity.CarrierSlot(body)~=nil
end
function F.Hold(body)
    if not body or body:isDead() then return end
    body:setCollidable(true);body:setSolid(true)
    body:setShootable(false)
    -- The native update consumes this pending vehicle pointer immediately
    -- AFTER OnZombieUpdate. Drop the contact before damage/stance processing.
    if body.setVehicle4TestCollision then body:setVehicle4TestCollision(nil) end
    if body.setInvulnerable then body:setInvulnerable(true) end
    if body.setNoDamage then body:setNoDamage(true) end
    body:setAvoidDamage(true)
    if body:isOnFire() then body:StopBurning() end
    -- Protection must not depend on a usable appearance/brain or a later AI tick.
    -- Native packets can independently restore these posture flags.
    -- The engine's fall packet and hit reaction have independent stance bits.
    -- An idle state alone retains these and can display a living prone body.
    body:setUsePhysicHitReaction(false)
    body:setKnockedDown(false)
    body:setOnFloor(false)
    body:setStaggerBack(false)
    body:setBecomeCrawler(false)
    body:setAlwaysKnockedDown(false)
    body:setFakeDead(false)
    body:setForceFakeDead(false)
    body:setHitReaction("")
    -- B42.21 exposes HitReactionNetworkAI as a Java userdata without callable
    -- isSetup/isStarted/reset members in Kahlua. Never index that object.
    -- Use the existing supported actor hit/posture setters above and below.
    body:setIgnoreStaggerBack(true)
    body:setHitForce(0)
    body:setBumpFall(false)
    if body.setBumpStaggered then body:setBumpStaggered(false) end
    if body:getBumpType()~="" then body:setBumpDone(true);body:setBumpType("") end
    if body:getActionStateName()~="idle" then body:changeState(ZombieIdleState.instance()) end
    body:setUseless(true);body:setNoTeeth(true);body:setTarget(nil);body:clearAggroList()
    body:getPathFindBehavior2():cancel();body:setPath2(nil)
    body:setVariable("NoLungeTarget",true)
    if body.setIgnoreMovement then body:setIgnoreMovement(true) end
end
function F.Bound(body,brain)
    return body and not body:isDead() and F.IsFixed(brain)
        and MCBanditBrain.Get(body)==brain
end
function F.Ready(body,brain)
    return body and not body:isDead() and F.IsFixed(brain) and body:getVariableBoolean("Bandit")
        and MCBanditBrain.Get(body)==brain and Appearance.IsReady(body,brain)
end
-- Exclude fixed service actors from combat targeting and native shove reactions.
function F.ProtectPosture(body,brain)
    if not F.IsFixed(brain) or body:isDead() then return false end
    F.Hold(body)
    return true
end
function F.Configure(brain,position,name)
    if not F.IsFixed(brain) then return false end
    local changed=brain.servicePostVersion~=1
    local post=brain.servicePost
    if position and (not post or post.x~=position.x or post.y~=position.y or post.z~=position.z) then
        brain.servicePost={x=position.x,y=position.y,z=position.z};changed=true
    elseif not post and brain.bornCoords then
        local p=brain.bornCoords
        brain.servicePost={x=p.x,y=p.y,z=p.z};changed=true
    end
    if changed then
        brain.servicePostVersion=1
        brain.tasks={}
        brain.weapons={melee="Base.BareHands",primary={bulletsLeft=0,magCount=0},secondary={bulletsLeft=0,magCount=0}}
        brain.personality={}
        brain.program={name="CasinoGuard",stage="Main"}
        brain.programFallback="CasinoGuard"
    end
    brain.stationary=true
    if brain.health~=F.HEALTH then brain.health=F.HEALTH;changed=true end
    brain.moving=false;brain.aim=false;brain.aiming=false
    brain.hostile=false;brain.hostileP=false
    -- Enforce this for migrated/recovered brains as well as new spawns.
    if brain.permanent~=true then brain.permanent=true;changed=true end
    return changed
end
function F.Apply(body,brain)
    if not F.IsFixed(brain) or body:isDead() then return false end
    -- Apply native protection BEFORE any asset/model operation can fail.
    F.Hold(body)
    Appearance.Pull(brain)
    F.Configure(brain)
    if MCBanditBrain.Get(body)~=brain or not body:getVariableBoolean("Bandit") then
        MCBanditBrain.Update(body,brain)
        body:setVariable("Bandit",true)
        body:setVariable("ZombieHitReaction","Chainsaw")
        body:setVariable("NoLungeTarget",true)
        body:setVariable("BanditWalkType","Walk")
        body:setWalkType("Walk")
        MCBandit.ApplyVisuals(body,brain,true)
    end
    -- Clear even locked tasks saved by a previous mobile/combat session.
    -- PZ's Kahlua environment has no global next(); tasks are an array in Bandits.
    if brain.tasks and #brain.tasks>0 then brain.tasks={} end
    if not body:getModData().MCBanditFixedPost then body:clearAttachedItems() end
    body:getModData().MCBanditFixedPost=true
    body:setUseless(true)
    body:setNoTeeth(true)
    body:setTarget(nil)
    body:clearAggroList()
    body:getPathFindBehavior2():cancel()
    body:setPath2(nil)
    if body.setIgnoreMovement then body:setIgnoreMovement(true) end
    if body.setMoving then body:setMoving(false) end
    body:setVariable("bMoving",false)
    body:setVariable("isMoving",false)
    body:setVariable("bPathfind",false)
    -- bAttack is read-only in B42.21; clearing target/tasks already prevents combat.
    body:setVariable("BanditPrimary","")
    body:setVariable("BanditPrimaryType","")
    body:setVariable("BanditSecondary","")
    if body:getPrimaryHandItem() or body:getSecondaryHandItem() then
        body:setPrimaryHandItem(nil);body:setSecondaryHandItem(nil)
        body:resetEquippedHandsModels()
    end
    if body:getBumpType()~="" then body:setBumpDone(true);body:setBumpType("") end
    if body:getActionStateName()~="idle" then body:changeState(ZombieIdleState.instance()) end
    -- Native collisions/network interpolation can displace a body without an AI task.
    -- Keep the saved counter coordinate authoritative on both server and client.
    local p=brain.servicePost
    if p then
        if body:getX()~=p.x then body:setX(p.x) end
        if body:getY()~=p.y then body:setY(p.y) end
        if body:getZ()~=p.z then body:setZ(p.z) end
    end
    Appearance.Refresh(body,brain)
    body:getModData().MCServiceReady=F.Ready(body,brain)==true
    -- Sync the saved definition (already copied into Bandits' existing
    -- fullname) to the game's original SurvivorDesc after applying visuals.
    -- No new name accessor and no extra per-body name cache.
    local desc=body:getDescriptor()
    local name=brain.fullname
    if desc and type(name)=="string" and name~="" then
        if desc:getForename()~=name then desc:setForename(name) end
        if desc:getSurname()~="" then desc:setSurname("") end
    end
    local facing=brain.serviceFacing
    if facing and ((facing.x-body:getX())^2+(facing.y-body:getY())^2)>0.0001 then
        body:faceLocationF(facing.x,facing.y)
    end
    MCBanditCompatibility.SurpressZombieSounds(body)
    if brain.serviceAppearance then
        local voice=brain.serviceAppearance.voice;local desc=body:getDescriptor()
        desc:setVoicePrefix(voice.prefix);desc:setVoiceType(voice.type);desc:setVoicePitch(voice.pitch)
    end
    return true
end
function F.Release(body)
    if not body:getModData().MCBanditFixedPost then return end
    if body.setIgnoreMovement then body:setIgnoreMovement(false) end
    body:setShootable(true)
    body:setUsePhysicHitReaction(true)
    if body.setInvulnerable then body:setInvulnerable(false) end
    if body.setNoDamage then body:setNoDamage(false) end
    body:setAvoidDamage(false)
    body:setIgnoreStaggerBack(false)
    body:getModData().MCBanditFixedPost=nil
end
return F

