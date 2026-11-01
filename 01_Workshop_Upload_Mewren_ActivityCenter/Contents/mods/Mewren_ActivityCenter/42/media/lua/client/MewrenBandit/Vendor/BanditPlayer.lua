-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCBanditPlayer = MCBanditPlayer or {}

-- This function is neccessary to synchronize the ghost state of players in multiplayer game 
-- Game anti-cheat system does not allow other clients or the server to check the status of ghost mode of other players
-- so each client has to report individually their status to the server
--
-- each client needs status of all players so that the bandits will not attack any of the ghosted players

MCBanditPlayer.IsGhost = function(player)
    local gmd = GetMCBanditModDataPlayers()
    local id = MCBanditUtils.GetCharacterID(player)
    if gmd.OnlinePlayers[id] then
        return gmd.OnlinePlayers[id].isGhost
    end
    return false
end

MCBanditPlayer.GetPlayers = function()
    local world = getWorld()
    local gamemode = world:getGameMode()

    local playerList
    if gamemode == "Multiplayer" then
        playerList = getOnlinePlayers()
    else
        playerList = IsoPlayer.getPlayers()
    end
    return playerList
end

MCBanditPlayer.GetPlayerById = function(id)
    local playerList = MCBanditPlayer.GetPlayers()
    for i=0, playerList:size()-1 do
        local player = playerList:get(i)
        if player then
            local pid = MCBanditUtils.GetCharacterID(player)
            if pid == id then
                return player
            end
        end
    end
end

MCBanditPlayer.GetMasterPlayer = function(bandit)
    local gamemode = getWorld():getGameMode()
    local master
    if gamemode == "Multiplayer" then
        master = getPlayerByOnlineID(MCBandit.GetMaster(bandit))
    else
        master = getSpecificPlayer(0)
    end
    return master
end

-- A function to wake up all players on the server.
-- We always need to wake up all players to avoid time pardoxes
MCBanditPlayer.WakeEveryone = function()
    local localPlayer = getSpecificPlayer(0)

    -- Multiplayer: ask server to wake all players, and wake local player immediately.
    if isClient() then
        if localPlayer then
            localPlayer:forceAwake()
            setGameSpeed(1)
            sendClientCommand(localPlayer, 'MCNPC_Commands', 'WakeEveryone', {})
        end
        return
    end

    -- Singleplayer fallback.
    local playerList = MCBanditPlayer.GetPlayers()
    for i=0, playerList:size()-1 do
        local player = playerList:get(i)
        if player then
            player:forceAwake()
        end
    end
    setGameSpeed(1)
end

-- hostilizes friendlies that witnessed player attacking a friendly
MCBanditPlayer.CheckFriendlyFire = function(bandit, attacker)
    -- if ZombRand(6) ~= 0 then return end

    if not attacker then return end

    -- attacking zombies is ok!
    if not bandit:getVariableBoolean("Bandit") then return end

    -- this is ugly reverse dependency
    if getActivatedMods():contains("\\BanditsWeekOne") then 
        BWOPlayer.ActivateWitness(attacker, 25)
        return
    end

    -- hostility against civilians (clan=0) is handled by other mods
    local brain = MCBanditBrain.Get(bandit)
    if not brain then return end

    -- attacking hostiles is ok!
    if brain.hostile or brain.hostileP then return end

    -- attacker is not a real player
    if not instanceof(attacker, "IsoPlayer") or attacker:isNpc() then return end

    -- attacked friendly, but also other friendlies who were near to witness what player did, should become hostile
    local attackerX, attackerY = attacker:getX(), attacker:getY()
    local cache, witnesses = MCBanditZombie.Cache, MCBanditZombie.CacheLightB

    for _, witness in pairs(witnesses) do
        if not (witness.brain.hostile or witness.brain.hostileP) then
            local dx, dy = witness.x - attackerX, witness.y - attackerY
            if dx * dx + dy * dy < 144 then -- squared distance check (avoids sqrt call)
                local friendly = cache[witness.id]
                if friendly and friendly:CanSee(attacker) then
                    MCBandit.SetHostileP(friendly, true)
                    MCBandit.SetProgram(friendly, "Bandit", {})

                    local fBrain = MCBanditBrain.Get(friendly)
                    local syncData = { id = fBrain.id, hostileP = true, program = {name="Bandit", stage="Prepare"} }
                    MCBandit.ForceSyncPart(friendly, syncData)
                end
            end
        end
    end
end

