if isClient and isClient() then return end
require "MewrenCharacterPanel/MCP_BonusServer"
local D=require "MewrenCharacterPanel/MCP_ProfileData"
MewrenCharacterProfiles=MewrenCharacterProfiles or {}
local S=MewrenCharacterProfiles
S.appearanceWarnings=S.appearanceWarnings or {}
local WH_Storage=require "Core/WH_Storage"
local _profileRoot=nil
local function profileRoot()
    if not _profileRoot then
        local loaded, srcTag, err = WH_Storage.loadDomainTable("character", "profiles", D.DATA_KEY, function()
            return { profiles = {} }
        end)
        if err or type(loaded) ~= "table" then
            error("character_profiles_load_failed: " .. tostring(err))
        end
        _profileRoot = loaded
        _profileRoot.profiles = _profileRoot.profiles or {}
        if srcTag == "legacy_gmd" then
            WH_Storage.saveDomainTable("character", "profiles", _profileRoot)
        end
    end
    return _profileRoot
end
function S.SaveProfiles()
    if not _profileRoot then return true end
    return WH_Storage.saveDomainTable("character", "profiles", _profileRoot)
end
function S.ResetCache() _profileRoot = nil end
local function profiles()
    return profileRoot().profiles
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
Events.EveryHours.Add(captureOnline)
if Events.OnSave then Events.OnSave.Add(function() captureOnline(); S.SaveProfiles() end) end
if Events.OnCharacterDeath then Events.OnCharacterDeath.Add(function(player)
    if D.call(player,"getUsername") then S.Capture(player) end
end) end
local function isEmptyTable(t)
    for _ in pairs(t) do return false end
    return true
end
local function compactStoredProfiles()
    local root=profileRoot()
    if root.sparsePartsVersion==2 then return 0,0,0,0 end
    local saved=root.profiles
    if type(saved)~="table" or isEmptyTable(saved) then return 0,0,0,0 end
    local t0=getTimestampMs and getTimestampMs() or 0
    local checked,rewritten,removedRows,removedFields=0,0,0,0
    for _,profile in pairs(saved) do
        checked=checked+1
        local r,f,c=D.compactProfile(profile)
        if c then
            rewritten=rewritten+1
            removedRows=removedRows+r
            removedFields=removedFields+f
        end
    end
    root.sparsePartsVersion=2
    local elapsedMs=getTimestampMs and math.max(0,getTimestampMs()-t0) or 0
    print(string.format("[MewrenCharacterPanel] compacted profiles: checked=%d rewritten=%d removedRows=%d removedFields=%d elapsedMs=%d",
        checked,rewritten,removedRows,removedFields,elapsedMs))
    return checked,rewritten,removedRows,removedFields
end
S.CompactStoredProfiles=compactStoredProfiles
if Events.OnServerStarted then Events.OnServerStarted.Add(function()
    compactStoredProfiles()
    captureOnline()
end) end
if Events.OnGameStart then Events.OnGameStart.Add(function()
    compactStoredProfiles()
    importSinglePlayerProfiles()
    captureOnline()
end) end
return S
