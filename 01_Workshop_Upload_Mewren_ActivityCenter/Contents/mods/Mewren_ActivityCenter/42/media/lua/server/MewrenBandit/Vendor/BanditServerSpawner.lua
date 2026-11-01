-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
local LogLevel=0
local FixedPost=require "MewrenBandit/FixedPost"
local function copyBrainData(value, copies)
    if type(value) ~= "table" then return value end
    copies = copies or {}
    if copies[value] then return copies[value] end

    local copy = {}
    copies[value] = copy
    for key, item in pairs(value) do
        copy[key] = copyBrainData(item, copies)
    end
    return copy
end

-- builds a brain without touching the world, so it can also be used for virtual (bodyless) bandits
-- args: program, stage, permanent, key, occupation, loyal, pid, hostile, hostileP, voice, fullname
local function makeBrain(id, bandit, clan, args, bx, by, bz, female)

    local brain = {}

    -- auto-generated properties 
    brain.id = id
    brain.inVehicle = false

    brain.born = getGameTime():getWorldAgeHours()
    brain.bornCoords = {}
    brain.bornCoords.x = bx
    brain.bornCoords.y = by
    brain.bornCoords.z = bz

    brain.stationary = false
    brain.sleeping = false
    brain.aiming = false
    brain.moving = false
    brain.endurance = 1.00
    brain.speech = 0.00
    brain.sound = 0.00
    brain.infection = 0

    -- properties taken from bandit custom profile
    local general = bandit.general
    brain.clan = general.cid
    brain.cid = general.cid
    brain.bid = general.bid
    brain.female = general.female or false
    brain.skin = general.skin or 1
    brain.hairType = general.hairType or 1
    brain.hairColor = general.hairColor or 1
    brain.beardType = general.beardType or 1
    brain.eatBody = false

    local health = general.health or 5
    brain.health = MCBanditUtils.Lerp(health, 1, 9, 1, 2.6)

    local accuracyBoost = general.sight or 5
    brain.accuracyBoost = MCBanditUtils.Lerp(accuracyBoost, 1, 9, -8, 8)

    local enduranceBoost = general.endurance or 5
    brain.enduranceBoost = MCBanditUtils.Lerp(enduranceBoost, 1, 9, 0.25, 1.75)

    local strengthBoost = general.strength or 5
    brain.strengthBoost = MCBanditUtils.Lerp(strengthBoost, 1, 9, 0.25, 1.75)

    brain.exp = {0, 0, 0}
    if general.exp1 and general.exp2 and general.exp3 then
        brain.exp = {general.exp1, general.exp2, general.exp3}
    end

    brain.weapons = {}
    brain.weapons.melee = "Base.BareHands"
    brain.weapons.primary = {["bulletsLeft"] = 0, ["magCount"] = 0}
    brain.weapons.secondary = {["bulletsLeft"] = 0, ["magCount"] = 0}

    if bandit.weapons then
        if bandit.weapons.melee then
            brain.weapons.melee = MCBanditCompatibility.GetLegacyItem(bandit.weapons.melee)
        end
        for _, slot in pairs({"primary", "secondary"}) do
            brain.weapons[slot].bulletsLeft = 0
            brain.weapons[slot].magCount = 0
            if bandit.weapons[slot] and bandit.ammo[slot] then
                brain.weapons[slot] = MCBanditWeapons.Make(bandit.weapons[slot], bandit.ammo[slot])
            end
        end
    end

    brain.clothing = copyBrainData(bandit.clothing or {})
    brain.tint = copyBrainData(bandit.tint or {})
    brain.bag = copyBrainData(bandit.bag)

    brain.loot = {}
    brain.inventory = {}
    brain.tasks = {}

    -- bandit differentiators
    brain.rnd = {ZombRand(2), ZombRand(10), ZombRand(100), ZombRand(1000), ZombRand(10000)}

    brain.personality = {}

    -- addiction and sickness
    brain.personality.alcoholic = (ZombRand(50) == 0)
    brain.personality.smoker = (ZombRand(4) == 0)
    brain.personality.compulsiveCleaner = (ZombRand(90) == 0)

    -- collectors
    brain.personality.comicsCollector = (ZombRand(80) == 0)
    brain.personality.gameCollector = (ZombRand(220) == 0)
    brain.personality.hottieCollector = (ZombRand(100) == 0)
    brain.personality.toyCollector = (ZombRand(220) == 0)
    brain.personality.videoCollector = (ZombRand(220) == 0)
    brain.personality.underwearCollector = (ZombRand(150) == 0)

    -- heritage
    brain.personality.fromPoland = (ZombRand(120) == 0) -- ku chwale ojczyzny!

    -- properties from clan
    local spawn = clan.spawn
    brain.hostile = not spawn.friendly -- global hostility
    brain.hostileP = brain.hostile -- hostility against players

    -- properties taken from args, 
    brain.program = {}
    brain.program.name = args.program
    brain.program.stage = args.stage or "Prepare"
    brain.programFallback = args.program

    -- bwo uses it
    brain.occupation = copyBrainData(args.occupation)
    brain.permaInv = copyBrainData(args.permaInv)
    brain.loyal = args.loyal or false

    brain.master = args.pid
    brain.permanent = args.permanent and true or false
    brain.key = args.key

    -- enforcing args
    if args.hostile ~= nil then brain.hostile = args.hostile end
    if args.hostileP ~= nil then brain.hostileP = args.hostileP end
    brain.voice = args.voice or MCBandit.PickVoiceByGender(female)
    brain.fullname = args.fullname or MCBanditNames.GenerateName(bandit.general.female)

    return brain
end

-- args: program, permanent, key
local function banditize(zombie, bandit, clan, args)
    local id = MCBanditUtils.GetZombieID(zombie)
    if LogLevel >= 3 then print ("[BANDITS] banditize started id " .. id) end

    local brain = makeBrain(id, bandit, clan, args, zombie:getX(), zombie:getY(), zombie:getZ(), zombie:isFemale())
    if FixedPost.IsFixed(brain) then
        FixedPost.Hold(zombie)
        zombie:setHealth(brain.health)
    end
    brain.spawnedAtMs = getTimestampMs()

    MCBandit.ApplyVisuals(zombie, brain)
    -- ready!

    local gmd = GetMCBanditClusterData(id)
    gmd[id] = brain
    TransmitMCBanditCluster(id)

    

    if LogLevel >= 3 then print ("[BANDITS] banditize finished id " .. id) end

    -- zombie:getModData().IsBandit = true
end


-- NPC carriers are requested by an administrator, not by the ambient zombie
-- population. The normal outfit helper can decline allocations in protected
-- safehouses (or when zombie population is disabled). For those locations use
-- the server's explicit real-zombie allocation API instead.
local function isSafehousePost(sp)
    if not SafeHouse or not SafeHouse.isSafeHouse then return false end
    local cell=getCell()
    local square=cell and cell:getGridSquare(math.floor(sp.x),math.floor(sp.y),math.floor(sp.z))
    if not square then return false end
    local ok,house=pcall(SafeHouse.isSafeHouse,square,nil,false)
    return ok and house~=nil and house~=false
end

local function discardCarrier(zombie)
    if not zombie then return end
    local S=MewrenNPC and MewrenNPC.Server
    if S and S.DiscardCarrier then S.DiscardCarrier(zombie);return end
    zombie:removeFromWorld()
    zombie:removeFromSquare()
end

local function spawnExplicitCarrier(sp,outfit,femaleChance,health)
    local mgr=VirtualZombieManager and VirtualZombieManager.instance
    if not mgr then return nil end
    local zombie=mgr:createRealZombieNow(sp.x,sp.y,sp.z)
    if not zombie then return nil end
    -- Keep an ordinary persistent outfit ID: the existing Bandits cluster and
    -- restart-recovery logic both use it as the engine identity.
    local ok,why=pcall(function()
        zombie:setFemaleEtc(femaleChance==100)
        zombie:dressInPersistentOutfit(outfit)
        zombie:setHealth(health)
        if MCBanditUtils.GetZombieID(zombie)==0 then
            error("explicit carrier has no persistent outfit ID")
        end
    end)
    if not ok then discardCarrier(zombie);error(why) end
    return zombie
end

local function spawnIndividual(sp, args)
    local knockedDown = false
    local crawler = false
    local fallOnFront = false
    local fakeDead = false
    local invulnerable = true -- fixed service carriers never enter ordinary combat
    local sitting = false
    local outfit = args.carrierOutfit or ("Naked" .. (1 + ZombRand(100)))

    local bid = args.bid
    if not bid then return end

    local bandit = MCBanditCustom.GetById(bid)
    if bandit then

        local clan = MCBanditCustom.ClanGet(bandit.cid)
        if not clan then return end

        local femaleChance = bandit.general.female and 100 or 0
        local health = 1 -- client needs to update this later

        local zombie
        if isSafehousePost(sp) then
            zombie=spawnExplicitCarrier(sp,outfit,femaleChance,health)
        else
            local zombieList=MCBanditCompatibility.AddZombiesInOutfit(sp.x,sp.y,sp.z,outfit,femaleChance,
                crawler,fallOnFront,fakeDead,knockedDown,invulnerable,sitting,health)
            if zombieList and zombieList:size()>0 then zombie=zombieList:get(0) end
            if not zombie then
                zombie=spawnExplicitCarrier(sp,outfit,femaleChance,health)
            end
        end
        -- An empty allocation must not be banditized or marked successful.
        if not zombie then return nil end
        FixedPost.Hold(zombie)
        -- Never clone a previous actor's persistent outfit ID here. The new
        -- native actor must have an independent identity and generation.
        if args.carrierOutfit then
            local Identity=require "MewrenBandit/CarrierIdentity"
            local db=MewrenNPC.Server.db
            local free=false
            for attempt=1,32 do
                local id=MCBanditUtils.GetZombieID(zombie)
                local owner=db.carriers[Identity.IDKey(id)]
                local cluster=GetMCBanditClusterData(id);local existing=cluster and cluster[id]
                -- A replacement may never reuse any previously owned native
                -- ID, even if it belonged to the same service generation.
                if id~=0 and not owner and not existing then
                    free=true;break
                end
                zombie:dressInPersistentOutfit(outfit)
            end
            if not free then discardCarrier(zombie);error("dedicated carrier identity allocation failed") end
        end
        -- Adapter boundary: undo this exact native allocation if initialization fails.
        local ok,why=pcall(banditize,zombie,bandit,clan,args)
        if not ok then
            discardCarrier(zombie)
            error(why)
        end
        return zombie
    end
end


return {SpawnIndividual=spawnIndividual,MakeBrain=makeBrain}
