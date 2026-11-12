-- Client presentation only; no client-side random roll or world spawning.
local C = require "WHWE_Config"
if WHWE_Client and WHWE_Client.loaded then return end
WHWE_Client = WHWE_Client or {}
local M = WHWE_Client
M.loaded = true
local active, markers, arrows = {}, {}, {}
local mapAPI
local colors = {airdrop={0.16,0.8,1}, boss={1,0.22,0.18}}
local function player() return getPlayer and getPlayer() or (getSpecificPlayer and getSpecificPlayer(0)) end
local function textFor(key)
    local translated = getText and getText("IGUI_WHWE_" .. key)
    return translated or key
end
local function notify(key, e)
    local msg = textFor(key) .. (e and (" [" .. tostring(e.name) .. " @ " .. tostring(e.x) .. "," .. tostring(e.y) .. "]") or "")
    print("[MewrenWorldEvents] " .. msg)
    local p = player()
    if p and HaloTextHelper and HaloTextHelper.addText then
        pcall(HaloTextHelper.addText, p, msg)
    end
    if ISAlert and ISAlert.instance then
        ISAlert.instance.servermsg = msg
        ISAlert.instance.servermsgTimer = 4000
    end
end
local function removeMarker(kind)
    if markers[kind] and mapAPI and mapAPI.getMarkersAPI then
        pcall(function()
            local api=mapAPI:getMarkersAPI()
            if api and api.removeMarker then api:removeMarker(markers[kind]) end
        end)
    end
    markers[kind] = nil
    if arrows[kind] then pcall(function() arrows[kind]:remove() end) end
    arrows[kind] = nil
end
local function applyMap(map)
    if not map or not map.mapAPI or not map.mapAPI.getMarkersAPI then return end
    if mapAPI and mapAPI ~= map.mapAPI then
        for _,kind in ipairs({"airdrop","boss"}) do removeMarker(kind) end
    end
    mapAPI = map.mapAPI
    for _,kind in ipairs({"airdrop","boss"}) do
        removeMarker(kind)
        local e = active[kind]
        if e then
            local rgb = colors[kind]
            local ok, marker = pcall(function()
                return mapAPI:getMarkersAPI():addGridSquareMarker(e.x,e.y,18,rgb[1],rgb[2],rgb[3],0.95)
            end)
            if ok and marker then
                markers[kind] = marker
                if marker.setBlink then marker:setBlink(true) end
            end
        end
    end
end
local function updateArrows()
    for _, kind in ipairs({"airdrop","boss"}) do
        if arrows[kind] then pcall(function() arrows[kind]:remove() end); arrows[kind] = nil end
        local e = active[kind]
        if e and getWorldMarkers and player() then
            local rgb=colors[kind]
            local ok, arrow=pcall(function()
                return getWorldMarkers():addDirectionArrow(player(),e.x,e.y,e.z,nil,rgb[1],rgb[2],rgb[3],1)
            end)
            if ok then arrows[kind]=arrow end
        end
    end
end
local function redraw()
    if mapAPI then
        local map = ISWorldMap_instance or (ISWorldMap and ISWorldMap.instance)
        if map then applyMap(map) end
    end
    updateArrows()
end
function M.onServerCommand(module, command, args)
    if module ~= C.module or type(args) ~= "table" then return end
    if command == "State" then
        active = {}
        for _,e in ipairs(args.active or {}) do
            if e.kind == "airdrop" or e.kind == "boss" then active[e.kind] = e end
        end
        redraw()
    elseif (command == "Started" or command == "Updated") and args.event then
        active[args.event.kind] = args.event
        redraw()
        if command == "Started" then notify("Started",args.event) end
    elseif command == "Ended" and args.event then
        local kind=args.event.kind
        if active[kind] and active[kind].id == args.event.id then
            active[kind] = nil
            removeMarker(kind)
            updateArrows()
        end
        notify("Ended",args.event)
    elseif command == "Feedback" then
        notify(args.ok and "Ok" or "Failed",nil)
        print("[MewrenWorldEvents] admin result: " .. tostring(args.reason))
    end
end
local function requestState()
    local p = player()
    if not p then return end
    if isClient and isClient() then
        sendClientCommand(p,C.module,"Request",{})
    elseif WHWE_Server and WHWE_Server.tick then
        WHWE_Server.tick()
    end
end
local function onContextMenu(playerNum, context)
    local p = getSpecificPlayer and getSpecificPlayer(playerNum) or player()
    if not p or not p.getAccessLevel then return end
    local access=tostring(p:getAccessLevel() or "")
    if access == "" or access:lower() == "none" then return end
    local function issue(command)
        if isClient and isClient() then
            sendClientCommand(p,C.module,command,{})
        elseif WHWE_Server then
            if command == "ForceHere" then
                WHWE_Server.startEvent("airdrop",{x=p:getX(),y=p:getY(),z=p:getZ(),name="Test"})
            elseif command == "Stop" then WHWE_Server.endEvent("airdrop","admin") end
        end
    end
    context:addOption(textFor("TestHere"),nil,function() issue("ForceHere") end)
    context:addOption(textFor("StopTest"),nil,function() issue("Stop") end)
end
local function installMapHook()
    local ok=pcall(require,"ISUI/Maps/ISWorldMap")
    if not ok or not ISWorldMap or not ISWorldMap.initDataAndStyle then return end
    if M.mapHookInstalled then return end
    local original=ISWorldMap.initDataAndStyle
    ISWorldMap.initDataAndStyle=function(self,...)
        local result=original(self,...)
        applyMap(self)
        return result
    end
    M.mapHookInstalled=true
end
if Events.OnServerCommand then Events.OnServerCommand.Add(M.onServerCommand) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function() requestState() end) end
if Events.OnGameStart then Events.OnGameStart.Add(function() installMapHook(); requestState() end) end
if Events.OnFillWorldObjectContextMenu then Events.OnFillWorldObjectContextMenu.Add(onContextMenu) end
installMapHook()
return M
