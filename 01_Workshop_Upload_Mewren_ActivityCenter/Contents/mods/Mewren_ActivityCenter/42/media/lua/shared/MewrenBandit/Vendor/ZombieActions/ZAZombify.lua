-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCZombieActions = MCZombieActions or {}

MCZombieActions.Zombify = {}
local function protect(zombie)
    local F=MCBanditFixedPost
    if not F then return false end
    local N=MewrenNPC
    local brain=(N and N.Brain(zombie)) or MCBanditBrain.Get(zombie)
    if not F.IsProtected(zombie,brain) then return false end
    F.Hold(zombie)
    if F.IsFixed(brain) then F.Apply(zombie,brain) end
    return true
end
MCZombieActions.Zombify.onStart = function(zombie, task)
    if protect(zombie) then return true end
    zombie:clearAttachedItems()
    return true
end

MCZombieActions.Zombify.onWorking = function(zombie, task)
    if protect(zombie) then return true end
    if zombie:getBumpType() ~= task.anim then return true end
    return false
end

MCZombieActions.Zombify.onComplete = function(zombie, task)
    if protect(zombie) then return true end
    zombie:changeState(ZombieOnGroundState.instance())
    local id = MCBanditUtils.GetCharacterID(zombie)
    local args = {}
    args.id = id
    if isClient() then
        sendClientCommand(getSpecificPlayer(0), 'MCNPC_Commands', 'BanditRemove', args)
    else
        MCBanditServer.Commands.MCBanditRemove(getSpecificPlayer(0), args)
    end
    return true
end
