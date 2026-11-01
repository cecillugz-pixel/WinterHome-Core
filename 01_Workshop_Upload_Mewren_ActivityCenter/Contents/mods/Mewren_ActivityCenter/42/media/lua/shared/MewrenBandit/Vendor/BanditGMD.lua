-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCBanditGlobalData = {}
MCBanditGlobalDataPlayers = {}
MCBanditClusters = {}
MCBanditClusterCount = 32

local function getClusterName(c)
    return "MewrenNPCBandits_BanditC"  .. tostring(c)
end

local function getClusterId(id)
    return math.floor(math.abs(id) % MCBanditClusterCount)
end

-- v0.6.5 wrote the raw outfit ID while its update loop looked up the normalized
-- ID. Re-key that exact existing service brain; never allocate another carrier.
local function normalizeRoster(data)
    local moves={}
    for oldKey,brain in pairs(data) do
        if type(brain)=="table" and type(brain.key)=="string"
            and brain.key:sub(1,11)=="casino.npc." and brain.id~=nil then
            local id=MCBanditUtils.NormalizeID(brain.id)
            if id~=oldKey or id~=brain.id then
                moves[#moves+1]={old=oldKey,id=id,brain=brain}
            end
        end
    end
    local changed=false
    for _,move in ipairs(moves) do
        if not data[move.id] or data[move.id]==move.brain then
            data[move.old]=nil
            move.brain.id=move.id
            data[move.id]=move.brain
            changed=true
        end
    end
    return changed
end

local function initBanditModData(isNewGame)

    -- BANDIT GLOBAL MODDATA
    local globalData = ModData.getOrCreate("MewrenNPCBandits_Bandit")
    if isClient() then
        ModData.request("MewrenNPCBandits_Bandit")
    end
    
    if not globalData.Scenes then globalData.Scenes = {} end
    if not globalData.MCBandits then globalData.MCBandits = {} end
    if not globalData.Posts then globalData.Posts = {} end
    if not globalData.Bases then globalData.Bases = {} end
    if not globalData.Kills then globalData.Kills = {} end
    if not globalData.VisitedBuildings then globalData.VisitedBuildings = {} end
    if not globalData.Wanderers then globalData.Wanderers = {} end
    MCBanditGlobalData = globalData

    -- BANDIT PLAYERS GLOBAL MODDATA
    local globalDataPlayers = ModData.getOrCreate("MewrenNPCBandits_BanditPlayers")
    if isClient() then
        ModData.request("MewrenNPCBandits_BanditPlayers")
    end
   
    globalDataPlayers.OnlinePlayers = {}
    MCBanditGlobalDataPlayers = globalDataPlayers

    -- BANDIT CLUSTERS GLOBAL MODDATA
    for i = 0, MCBanditClusterCount - 1 do
        local clusterName = getClusterName(i)
        MCBanditClusters[i] = ModData.getOrCreate(clusterName)
        local repaired=normalizeRoster(MCBanditClusters[i])
        if repaired and not isClient() then ModData.transmit(clusterName) end
        print ("[BANDITS] GMD Cluster " .. clusterName .. " created.")
        if isClient() then
            ModData.request(clusterName)
        end
    end

end

local function loadBanditModData(key, globalData)
    if isClient() then
        if key and globalData then
            if key == "MewrenNPCBandits_Bandit" then
                MCBanditGlobalData = globalData
            elseif key == "MewrenNPCBandits_BanditPlayers" then
                MCBanditGlobalDataPlayers = globalData
            end
            for i = 0, MCBanditClusterCount - 1 do
                if key == getClusterName(i) then
                    normalizeRoster(globalData)
                    MCBanditClusters[i] = globalData
                end
            end
        end
    end
end

function GetMCBanditModData()
    return MCBanditGlobalData
end

function GetMCBanditModDataPlayers()
    return MCBanditGlobalDataPlayers
end

function GetMCBanditCluster(id)
    return getClusterId(id)
end

function GetMCBanditClusterData(id)
    local c = getClusterId(id)
    return MCBanditClusters[c]
end

function TransmitMCBanditModData()
    ModData.transmit("MewrenNPCBandits_Bandit")
end

function TransmitMCBanditModDataPlayers()
    ModData.transmit("MewrenNPCBandits_BanditPlayers")
end

function TransmitMCBanditCluster(id)
    local c = getClusterId(id)
    ModData.transmit(getClusterName(c))
end

function TransmitMCBanditClusterExpicit(c)
    ModData.transmit(getClusterName(c))
end

local function everyTenMinutes()
    for i = 0, MCBanditClusterCount - 1 do
        local globalData = MCBanditClusters[i]
        local cnt = 0
        for _, _ in pairs(globalData) do
            cnt = cnt + 1
        end
        -- print ("[BANDITS] GMD Cluster " .. i .. " is " .. cnt .. " long.")
    end
end


Events.OnInitGlobalModData.Add(initBanditModData)
Events.OnReceiveGlobalModData.Add(loadBanditModData)

Events.EveryTenMinutes.Remove(everyTenMinutes)
Events.EveryTenMinutes.Add(everyTenMinutes)
