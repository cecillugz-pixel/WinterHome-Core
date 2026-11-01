-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}
-- Resolve at callback time: NativeShared loads task modules before FixedPost.
local function protect(zombie)
    local F=MCBanditFixedPost
    if not F then return false end
    local N=MewrenNPC
    local brain=(N and N.Brain(zombie)) or MCBanditBrain.Get(zombie)
    if not F.IsProtected(zombie,brain) and not (N and N.Binding(zombie)) then return false end
    F.Hold(zombie)
    return true
end

MCZombieActions.Die = {}
MCZombieActions.Die.onStart = function(zombie, task)
    if protect(zombie) then return true end
    zombie:clearAttachedItems()
    if task.fire == true then
        MCBandit.Say(zombie, "BURN", true)
    else
        MCBandit.Say(zombie, "DRAGDOWN", true)
    end
    return true
end

MCZombieActions.Die.onWorking = function(zombie, task)
    if protect(zombie) then return true end
    if zombie:getBumpType() ~= task.anim then return true end
    return false
end

MCZombieActions.Die.onComplete = function(zombie, task)
    if protect(zombie) then return true end
    --zombie:Kill(getCell():getFakeZombieForHit(), true)

    zombie:setHealth(0)
    zombie:clearAttachedItems()
    zombie:changeState(ZombieOnGroundState.instance())
    zombie:setAttackedBy(getCell():getFakeZombieForHit())
    zombie:die()

    return true
end
