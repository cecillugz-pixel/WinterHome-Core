-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
-- keep your globals exactly as before
MCBanditZombie = MCBanditZombie or {}

-- consists of IsoZombie instances
MCBanditZombie.Cache = MCBanditZombie.Cache or {}

-- cache light consists of only necessary properties for fast manipulation
-- this cache has all zombies and bandits
MCBanditZombie.CacheLight = MCBanditZombie.CacheLight or {}

-- this cache has all zombies without bandits
MCBanditZombie.CacheLightZ = MCBanditZombie.CacheLightZ or {}
MCBanditZombie.CacheLightZCnt = 0

-- this cache has all bandit without zombies
MCBanditZombie.CacheLightB = MCBanditZombie.CacheLightB or {}
MCBanditZombie.CacheLightBCnt = 0

-- localize frequently-used globals for speed
local GetZombieID = MCBanditUtils.GetZombieID
local IsReanimated = MCBanditCompatibility.IsReanimatedForGrappleOnly
local GetBrain = MCBanditBrain.Get
local LastTieredZombieUpdatesState = nil

local function removeZombieFromCaches(id)
    MCBanditZombie.Cache[id] = nil
    MCBanditZombie.CacheLight[id] = nil
    MCBanditZombie.CacheLightB[id] = nil
    MCBanditZombie.CacheLightZ[id] = nil
end

local function getRoomId(zombie)
    local square = zombie:getSquare()
    if not square then return nil end
    
    local room = square:getRoom()
    if room then
        local roomDef = room:getRoomDef()
        if roomDef then
            return roomDef:getIDString()
        end
    end
end

local function onZombieUpdate(zombie)
    if isServer() then return end
    local ts = getTimestampMs()
    -- cheap early-outs first
    if IsReanimated(zombie) or not zombie:isAlive() then
        local id = GetZombieID(zombie)
        if MCBanditZombie.Cache[id] then removeZombieFromCaches(id) end
        return
    end

    local id = GetZombieID(zombie)

    -- always store the raw zombie reference
    MCBanditZombie.Cache[id] = zombie

    -- reuse existing light table to avoid allocating each tick
    local light = MCBanditZombie.CacheLight[id]
    if not light then
        light = {}
        MCBanditZombie.CacheLight[id] = light
    end

    -- update only what changed (optional micro-optimization)
    light.id = id
    light.x = zombie:getX()
    light.y = zombie:getY()
    light.z = zombie:getZ()
    light.d = zombie:getDirectionAngle()

    local isBandit = zombie:getVariableBoolean("Bandit")
    light.isBandit = isBandit

    if isBandit then
        -- if GetBrain is expensive, consider caching it on enter-bandit only
        light.brain = GetBrain(zombie)
        light.rid = getRoomId(zombie)
        MCBanditZombie.CacheLightB[id] = light
        MCBanditZombie.CacheLightZ[id] = nil
    else
        light.brain = nil
        MCBanditZombie.CacheLightZ[id] = light
        MCBanditZombie.CacheLightB[id] = nil
    end
    -- THIS IS NOW WELL OPTIMIZED
    --print ("time: " .. getTimestampMs() - ts .. "ms, bandit count: " .. BanditZombie.CacheLightBCnt .. ", zombie count: " .. BanditZombie.CacheLightZCnt)
end

local function onZombieDead(zombie)
    if isServer() then return end
    local id = GetZombieID(zombie)
    if MCBanditZombie.Cache[id] then removeZombieFromCaches(id) end
end

local function flush()
    if isServer() then return end

    local prevCacheLight = MCBanditZombie.CacheLight

    -- prepare local cache vars
    local cache = {}
    local cacheLight = {}
    local cacheLightB = {}
    local cacheLightZ = {}

    local cell = getCell()
    local zombieList = cell:getZombieList()
    local zombieListSize = zombieList:size()

    local bcnt, zcnt = 0, 0

    for i = 0, zombieListSize - 1 do
        local zombie = zombieList:get(i)

        if not MCBanditCompatibility.IsReanimatedForGrappleOnly(zombie) then

            local id = MCBanditUtils.GetZombieID(zombie)

            cache[id] = zombie

            local zx, zy, zz, zd = zombie:getX(), zombie:getY(), zombie:getZ(), zombie:getDirectionAngle()

            local light = prevCacheLight[id]
            if not light then
                light = {}
            end

            light.id = id
            light.x = zx
            light.y = zy
            light.z = zz
            light.d = zd

            local isBandit = zombie:getVariableBoolean("Bandit")
            light.isBandit = isBandit
            if isBandit  then
                light.brain = MCBanditBrain.Get(zombie)
                light.rid = getRoomId(zombie)
                cacheLightB[id] = light
                bcnt = bcnt + 1
            else
                light.brain = nil
                light.rid = nil
                cacheLightZ[id] = light
                zcnt = zcnt + 1
            end
            cacheLight[id] = light
        end

    end

    -- recreate global cache vars with new findings
    MCBanditZombie.Cache = cache
    MCBanditZombie.CacheLight = cacheLight
    MCBanditZombie.CacheLightB = cacheLightB
    MCBanditZombie.CacheLightZ = cacheLightZ
    MCBanditZombie.CacheLightBCnt = bcnt
    MCBanditZombie.CacheLightZCnt = zcnt

    -- without this enforcement, bandits can only move and not do any other action while outside of player view
    -- but it tanks performance, so only enable if necessary 
    -- Embedded NPC subset does not change global graphics options or restore bodyless companions.

end

-- returns IsoZombie by id
MCBanditZombie.GetInstanceById = function(id)
    if MCBanditZombie.Cache[id] then
        return MCBanditZombie.Cache[id]
    end
    return nil
end

-- returns all cache
MCBanditZombie.GetAll = function()
    return MCBanditZombie.CacheLight
end

-- returns all cached zombies
MCBanditZombie.GetAllZ = function()
    return MCBanditZombie.CacheLightZ
end

-- returns all cached bandits
MCBanditZombie.GetAllB = function()
    return MCBanditZombie.CacheLightB
end

-- returns size of zombie cache
MCBanditZombie.GetAllCnt = function()
    return MCBanditZombie.LastSize
end

Events.OnZombieUpdate.Remove(onZombieUpdate)
Events.OnZombieUpdate.Add(onZombieUpdate)

Events.OnZombieDead.Remove(onZombieDead)
Events.OnZombieDead.Add(onZombieDead)

Events.EveryOneMinute.Remove(flush)
Events.EveryOneMinute.Add(flush)
