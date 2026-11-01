require "MewrenActivity/Tasks/MAT_JSON"
MAT_Core=MAT_Core or {}
local C=MAT_Core
C.MODULE="MewrenTaskCenter"
function C.copy(v) return MAT_JSON.decode(MAT_JSON.encode(v)) end
function C.day() return tostring(math.floor((getTimestamp()+480*60)/86400)) end
local identities=setmetatable({},{__mode="k"})
-- Default remains SteamID; the alternate namespace is for isolated local tests.
function C.useSteamID()
    local options=SandboxVars and SandboxVars.MewrenActivityCenter
    return not options or options.UseSteamID~=false
end
function C.testIdentity(username)
    if type(username)~="string" or username=="" or #username>100 then return nil end
    -- UTF-8 names and punctuation become filesystem-safe, reversible hex bytes.
    return "test_"..(username:lower():gsub(".",function(c) return string.format("%02x",string.byte(c)) end))
end
local function exactSteamID(id)
    return type(id)=="string" and id:match("^%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d$") and id~="00000000000000000"
end
function C.identity(player)
    if not player then return nil,"steam_pending" end
    if not C.useSteamID() then
        local ok,name=pcall(function() return player:getUsername() end)
        if ok then
            local id=C.testIdentity(name)
            if id then return id end
        end
        return nil,"steam_pending"
    end
    if not (isServer and isServer()) and not (isClient and isClient()) then
        return "local_"..tostring(player:getPlayerNum())
    end
    local server=isServer and isServer()
    local username=player:getUsername()
    local cached=identities[player]
    if cached and cached.username==username then return cached.id end
    if server then
        -- The native client-only lookup cannot identify dedicated-server players.
        -- The startup bridge converts the authenticated Java long before Lua sees it.
        local ok,protocol=pcall(function() return getSteamIDFromUsername(nil) end)
        if not ok or protocol~="mewren-steam-identity-v1" then return nil,"steam_bridge_missing" end
    end
    if getSteamIDFromUsername then
        local ok,id=pcall(getSteamIDFromUsername,username)
        if ok and exactSteamID(id) then
            identities[player]={username=username,id=id}
            return id
        end
    end
    return nil,"steam_pending"
end
function C.state(row,task)
    if task.claimed then return "COMPLETED" end
    if row.claims>=row.rules.maxRewardClaims then return "ENDED" end
    return task.progress>=task.definition.objective.target and "COMPLETED" or "IN_PROGRESS"
end
function C.draw(pool,random)
    return require("MewrenActivity/Tasks/MAT_Draw").draw(pool,random,C.copy)
end
return C
