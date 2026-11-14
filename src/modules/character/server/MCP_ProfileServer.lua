if isClient and isClient() then return end
require "MewrenCharacterPanel/MCP_BonusServer"
local D=require "MewrenCharacterPanel/MCP_ProfileData"
MewrenCharacterProfiles=MewrenCharacterProfiles or {}
local S=MewrenCharacterProfiles
S.appearanceWarnings=S.appearanceWarnings or {}
local function profiles()
    local data=ModData.getOrCreate(D.DATA_KEY)
    data.profiles=data.profiles or {}
    return data.profiles
end
function S.Capture(player)
    local ok,data=pcall(D.capture,player)
    if not ok then
        print("[MewrenCharacterPanel] character snapshot failed: "..tostring(data))
        return nil
    end
    if data then
        profiles()[data.username]=data
        if not data.human and not S.appearanceWarnings[data.username] then
            S.appearanceWarnings[data.username]=true
            print("[MewrenCharacterPanel] appearance capture unavailable for "..data.username)
        elseif data.human then S.appearanceWarnings[data.username]=nil end
    end
    return data
end
local function online(name)
    local players=getOnlinePlayers and getOnlinePlayers()
    if players then
        for i=0,players:size()-1 do local player=players:get(i)
            if D.call(player,"getUsername")==name then return player end
        end
    end
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if D.call(player,"getUsername")==name then return player end
end
local function captureOnline()
    local players=getOnlinePlayers and getOnlinePlayers()
    local localPlayer=getSpecificPlayer and getSpecificPlayer(0)
    local localCaptured=false
    if players then for i=0,players:size()-1 do
        local player=players:get(i)
        S.Capture(player)
        if player==localPlayer then localCaptured=true end
    end end
    -- SP can return an empty online-player list while its local player exists.
    if localPlayer and not localCaptured then S.Capture(localPlayer) end
end
local function importSinglePlayerProfiles()
    if isServer and isServer() then return end
    local ok,err=pcall(function()
        if not (IsoPlayer and IsoPlayer.getAllSavedPlayers) then return end
        local players=IsoPlayer.getAllSavedPlayers()
        if not players then return end
        local saved=profiles()
        for i=0,players:size()-1 do
            local player=players:get(i)
            local name=D.call(player,"getUsername")
            -- Keep newer snapshots already recorded by this mod.
            if D.validName(name) and not saved[name] then S.Capture(player) end
        end
    end)
    if not ok then print("[MewrenCharacterPanel] saved character import failed: "..tostring(err)) end
end
local function reply(player,args)
    if isServer and isServer() then sendServerCommand(player,D.MODULE,"profile",args)
    else triggerEvent("OnServerCommand",D.MODULE,"profile",args) end
end
local function command(module,command,player,args)
    if module~=D.MODULE or command~="viewProfile" or not player then return end
    args=type(args)=="table" and args or {}
    if not D.validName(args.username) then return end
    local target=online(args.username)
    local data=target and S.Capture(target) or profiles()[args.username]
    if data and WinterHomeProgress then
        local id=WinterHomeProgress.accountForName(args.username)
        if id then data.honor=WinterHomeProgress.publicHonorForId(id) end
    end
    reply(player,{username=args.username,requestId=args.requestId,data=data,online=target~=nil,
        status=data and "ready" or (target and "error" or "missing")})
end
Events.OnClientCommand.Add(command)
Events.EveryOneMinute.Add(captureOnline)
if Events.OnSave then Events.OnSave.Add(captureOnline) end
if Events.OnCharacterDeath then Events.OnCharacterDeath.Add(function(player)
    if D.call(player,"getUsername") then S.Capture(player) end
end) end
if Events.OnServerStarted then Events.OnServerStarted.Add(captureOnline) end
if Events.OnGameStart then Events.OnGameStart.Add(function()
    importSinglePlayerProfiles()
    captureOnline()
end) end
return S
