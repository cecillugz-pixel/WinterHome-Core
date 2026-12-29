-- One application protocol: native packets in multiplayer, direct dispatch in
-- singleplayer. Never replace global sendClientCommand/sendServerCommand.
MAC_Transport=MAC_Transport or {}
local T=MAC_Transport
if T.loaded then return T end
T.loaded=true
local servers,clients={},{}
local modules={WinterHomeProgress="WinterHome/WH_Rewards",MewrenMainline="MewrenActivity/Mainline/MML_Server",
    MewrenActivityCenter="MewrenActivity/MAC_Server",
    MewrenActivityEvents="MewrenActivity/Events/MACE_Server"}
local warnings={}
function T.isLocal()
    return not (isClient and isClient()) and not (isServer and isServer())
end
function T.accountId(player)
    if not player then return nil end
    local ok,name=pcall(function() return player:getUsername() end)
    if ok and type(name)=="string" and #name>0 and #name<=100 then
        return "username:"..string.lower(name)
    end
    if T.isLocal() then
        local found,index=pcall(function() return player:getPlayerNum() end)
        return "singleplayer:"..tostring(found and tonumber(index) or 0)
    end
end
-- All rewards use the same server-authoritative lookup as the daily task module.
-- Never substitute a username or a character ID when Steam is pending.
function T.rewardAccountId(player)
    if not player then return nil,"steam_pending" end
    local core=require "MewrenActivity/Tasks/MAT_Core"
    local id,reason=core.identity(player)
    if not id then return nil,reason or "steam_pending" end
    if not core.useSteamID() then return "test:"..id end
    if T.isLocal() then return T.accountId(player) end
    return "steam:"..id
end
-- Resolve username-only trusted integrations only if their Steam identity is known.
-- Never treat an offline/unmapped username as a new reward account.
function T.rewardAccountFromUsername(username)
    if type(username)~="string" or username=="" then return nil end
    local core=require "MewrenActivity/Tasks/MAT_Core"
    if not core.useSteamID() then
        local id=core.testIdentity(username)
        return id and ("test:"..id) or nil
    end
    local online=T.players()
    if online then
        for i=0,online:size()-1 do
            local player=online:get(i)
            if player and type(player.getUsername)=="function" then
                local ok,name=pcall(function() return player:getUsername() end)
                if ok and name and name:lower()==username:lower() then
                    return T.rewardAccountId(player)
                end
            end
        end
    end
    if T.isLocal() then return nil end
    local lower = username:lower()
    if MAC_Server and type(MAC_Server.getUsernameSteam) == "function" then
        local mapped = MAC_Server.getUsernameSteam(lower)
        if mapped ~= nil then return mapped end
    end
    local okS, WH_Storage = pcall(require, "Core/WH_Storage")
    if okS and type(WH_Storage) == "table" then
        local data, dErr, dMeta = nil, nil, nil
        if type(WH_Storage.loadDualSlotReadOnly) == "function" then
            data, dErr, dMeta = WH_Storage.loadDualSlotReadOnly("activity", "accounts")
        end
        local incompleteFirst = (dErr == "corrupt_save") and type(dMeta) == "table"
            and dMeta.source == "modstorage" and dMeta.migrated == false
        if dErr and not incompleteFirst then
            return nil
        end
        if type(data) ~= "table" and type(WH_Storage.loadDomainTable) == "function" then
            local canFallback = incompleteFirst or (dErr == nil and (type(dMeta) ~= "table" or dMeta.source == "fresh"))
            if canFallback then
                local legacyData, _, legacyErr = WH_Storage.loadDomainTable("activity", "accounts", "MewrenActivityCenter_v1", nil)
                if not legacyErr and type(legacyData) == "table" then
                    data = legacyData
                end
            end
        end
        local mappings = type(data) == "table" and data.usernameSteam or nil
        if type(mappings) == "table" then return mappings[lower] end
    end
    return nil
end
function T.players()
    if not T.isLocal() then return getOnlinePlayers and getOnlinePlayers() end
    local result={}
    if getSpecificPlayer then
        for index=0,3 do
            local player=getSpecificPlayer(index)
            if player then result[#result+1]=player end
        end
    end
    return {size=function() return #result end,get=function(_,index) return result[index+1] end}
end
function T.registerServer(module,handler,initialize)
    servers[module]={handler=handler,initialize=initialize,ready=false}
end
function T.registerClient(module,handler) clients[module]=handler end
function T.reply(player,module,command,args)
    if T.isLocal() then
        local receive=clients[module]
        if receive then receive(module,command,args or {}) end
        return
    end
    return sendServerCommand(player,module,command,args or {})
end
local function fail(player,module,reason)
    if warnings[module]~=tostring(reason) then
        warnings[module]=tostring(reason)
        print("[MewrenActivity][SP] "..module..": "..tostring(reason))
    end
    local args=module=="MewrenActivityEvents" and
        {health="config_error",list={},campaigns={},catalog={},effects={},error="local_runtime_unavailable"}
        or {error="local_runtime_unavailable"}
    T.reply(player,module,"status",args)
    return false
end
function T.ensure(module)
    if not T.isLocal() then return false,"not_singleplayer" end
    local entry=servers[module]
    if not entry then
        if not modules[module] then return false,"unknown_module" end
        local ok,err=pcall(require,modules[module])
        if not ok then return false,err end
        entry=servers[module]
    end
    if not entry then return false,"server_handler_unavailable" end
    if not entry.ready then
        local ok,err=pcall(entry.initialize)
        if not ok then return false,err end
        entry.ready=true
    end
    return true,entry
end
function T.send(player,module,command,args)
    if not T.isLocal() then return sendClientCommand(player,module,command,args or {}) end
    local ok,entry=T.ensure(module)
    if not ok then return fail(player,module,entry) end
    local sent,err=pcall(entry.handler,module,command,player,args or {})
    if not sent then return fail(player,module,err) end
    return true
end
return T
