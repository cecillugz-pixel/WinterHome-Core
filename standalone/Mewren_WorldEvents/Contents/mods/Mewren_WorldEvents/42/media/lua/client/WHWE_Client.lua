-- UI and map markers only. All loot, schedules and coordinates are server-authoritative.
local C=require "WHWE_Config"
WHWE_Client=WHWE_Client or {}
local M=WHWE_Client
if M.loaded then return M end
M.loaded=true
local active,markers,arrows={},{},{}
local mapAPI, bossHud
local colors={airdrop={0.16,0.8,1},boss={1,0.22,0.18},bossRewardTrial={0.78,0.40,1}}
function M.player(index)
    return (getSpecificPlayer and getSpecificPlayer(index or 0)) or (getPlayer and getPlayer())
end
local function tr(key)
    local k="IGUI_WHWE_"..key
    return getText and getText(k) or k
end
local function singlePlayer()
    return not (isClient and isClient()) and not (isServer and isServer())
end
local function canOpen(player)
    if not player then return false end
    if singlePlayer() then return true end
    if not player.getAccessLevel then return false end
    return tostring(player:getAccessLevel() or ""):lower()=="admin"
end
function M.sendAdmin(command,args)
    local p=M.player()
    if not p then return end
    if isClient and isClient() then
        sendClientCommand(p,C.module,command,args or {})
    else
        if not WHWE_Server then pcall(require,"WHWE_Server") end
        if WHWE_Server and WHWE_Server.adminAction then
            WHWE_Server.adminAction(p,command,args or {},true)
        end
    end
end
local function notice(key,event)
    local msg=tr(key)
    if event then msg=msg.." ["..tostring(event.name).." @ "..event.x..","..event.y.."]" end
    print("[MewrenWorldEvents] "..msg)
    local p=M.player()
    if p and HaloTextHelper and HaloTextHelper.addText then
        pcall(HaloTextHelper.addText,p,msg)
    end
    if ISAlert and ISAlert.instance then
        ISAlert.instance.servermsg=msg
        ISAlert.instance.servermsgTimer=4000
    end
end
local function removeMarker(kind)
    if markers[kind] and mapAPI then
        pcall(function()
            local api=mapAPI:getMarkersAPI()
            if api and api.removeMarker then api:removeMarker(markers[kind]) end
        end)
    end
    markers[kind]=nil
    if arrows[kind] then pcall(function() arrows[kind]:remove() end) end
    arrows[kind]=nil
end
local function applyMap(map, onlyKind)
    if not map or not map.mapAPI or not map.mapAPI.getMarkersAPI then return end
    if mapAPI and mapAPI~=map.mapAPI then
        for _,kind in ipairs({"airdrop","boss","bossRewardTrial"}) do removeMarker(kind) end
        onlyKind=nil
    end
    mapAPI=map.mapAPI
    for _,kind in ipairs(onlyKind and {onlyKind} or {"airdrop","boss","bossRewardTrial"}) do
        if markers[kind] then removeMarker(kind) end
        local e=active[kind]
        if e then
            local rgb=colors[kind]
            local ok,marker=pcall(function()
                return mapAPI:getMarkersAPI():addGridSquareMarker(e.bossX or e.x,e.bossY or e.y,18,rgb[1],rgb[2],rgb[3],0.95)
            end)
            if ok and marker then
                markers[kind]=marker
                if marker.setBlink then marker:setBlink(true) end
            end
        end
    end
end
local function updateArrows(onlyKind)
    for _,kind in ipairs(onlyKind and {onlyKind} or {"airdrop","boss","bossRewardTrial"}) do
        if arrows[kind] then pcall(function() arrows[kind]:remove() end);arrows[kind]=nil end
        local e=active[kind]
        local p=M.player()
        if e and p and getWorldMarkers then
            local rgb=colors[kind]
            local ok,marker=pcall(function()
                return getWorldMarkers():addDirectionArrow(p,e.bossX or e.x,e.bossY or e.y,e.bossZ or e.z,nil,rgb[1],rgb[2],rgb[3],1)
            end)
            if ok then arrows[kind]=marker end
        end
    end
end
local function redraw(onlyKind)
    local map=ISWorldMap_instance or (ISWorldMap and ISWorldMap.instance)
    if map then applyMap(map, onlyKind) end
    updateArrows(onlyKind)
end
local theme, previousMusic, nextMusicCheck
local function stopTheme()
    if not theme then return end
    local sound = getSoundManager()
    sound:stopUISound(theme)
    if sound:getMusicVolume() == 0 then sound:setMusicVolume(previousMusic) end
    theme, previousMusic = nil, nil
end
local function updateTheme()
    local event = active.boss or active.bossRewardTrial
    local player = event and M.player()
    if not player or player:isDead() then stopTheme();return end
    local radius = event.musicRadius or 200
    local dx, dy = player:getX() - event.x, player:getY() - event.y
    if dx*dx + dy*dy > radius*radius then stopTheme();return end
    if theme then return end
    local sound = getSoundManager()
    local volume = sound:getMusicVolume()
    if volume <= 0 then return end
    local instance = sound:playUISound("RE2Tyrant_Theme")
    if not instance or instance == 0 then return end
    theme, previousMusic = instance, volume
    sound:setMusicVolume(0)
end
local function tickTheme()
    if not active.boss and not active.bossRewardTrial and not theme then return end
    local now = getTimestampMs()
    if nextMusicCheck and now < nextMusicCheck then return end
    nextMusicCheck = now + 500
    updateTheme()
end
function M.onServerCommand(module,command,args)
    if module~=C.module or type(args)~="table" then return end
    if command=="State" then
        active={}
        for _,e in ipairs(args.active or {}) do
            if colors[e.kind] then active[e.kind]=e end
        end
        redraw()
        if not active.boss and not active.bossRewardTrial then stopTheme() end
    elseif (command=="Started" or command=="Updated") and args.event then
        active[args.event.kind]=args.event
        local ui=WHWE_AdminUI and WHWE_AdminUI.instance
        if ui and ui.data then ui.data[args.event.kind]=args.event end
        redraw()
    elseif command=="Ended" and args.event then
        local k=args.event.kind
        if active[k] and active[k].id==args.event.id then
            if k=="boss" or k=="bossRewardTrial" then stopTheme() end
            active[k]=nil;removeMarker(k);updateArrows()
        end
        local ui=WHWE_AdminUI and WHWE_AdminUI.instance
        if ui and ui.data and ui.data[k] and ui.data[k].id==args.event.id then
            ui.data[k]=nil
        end
    elseif command=="BossPosition" then
        local kind=args.kind=="bossRewardTrial" and "bossRewardTrial" or "boss"
        local e=active[kind]
        if not e or e.id~=args.id then return end
        e.bossX,e.bossY,e.bossZ=args.x,args.y,args.z
        if bossHud then bossHud.move(args) end
        redraw(kind)
    elseif command=="BossHud" or command=="BossReward" then
        if not bossHud and (args.id or args.eventId or command=="BossReward") then bossHud=require "WHWE_BossHUD" end
        if bossHud then
            if command=="BossHud" then bossHud.receive(args)
            else bossHud.reward(args) end
        end
    elseif command=="AdminState" then
        if WHWE_AdminUI and WHWE_AdminUI.instance then WHWE_AdminUI.instance:updateFromServer(args) end
    elseif command=="Feedback" then
        if WHWE_AdminUI and WHWE_AdminUI.instance then WHWE_AdminUI.instance:feedback(args) end
        notice(args.ok and "Ok" or "Failed")
        if not args.ok then print("[MewrenWorldEvents] reason=" .. tostring(args.reason)) end
    end
end
local function requestState()
    local p=M.player()
    if not p then return end
    if isClient and isClient() then sendClientCommand(p,C.module,"Request",{})
    else M.sendAdmin("Request",{}) end
end
local function addMenu(index,context)
    local p=M.player(index)
    if not canOpen(p) then return end
    context:addOption(tr("OpenAdmin"),nil,function()
        if not WHWE_AdminUI then
            local ok,err=pcall(require,"WHWE_AdminUI")
            if not ok then print("[MewrenWorldEvents] admin UI load error: "..tostring(err)) end
        end
        if WHWE_AdminUI then WHWE_AdminUI.open() end
    end)
end
local function installMapHook()
    local ok=pcall(require,"ISUI/Maps/ISWorldMap")
    if not ok or not ISWorldMap or not ISWorldMap.initDataAndStyle or M.mapHookInstalled then return end
    local old=ISWorldMap.initDataAndStyle
    ISWorldMap.initDataAndStyle=function(self,...)
        local result=old(self,...)
        applyMap(self)
        return result
    end
    M.mapHookInstalled=true
end
if Events.OnTick then Events.OnTick.Add(tickTheme) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(function()
    if theme then stopTheme() end
    active = {}
end) end
if Events.OnServerCommand then Events.OnServerCommand.Add(M.onServerCommand) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function() requestState() end) end
if Events.OnGameStart then Events.OnGameStart.Add(function() installMapHook();requestState() end) end
if Events.OnFillWorldObjectContextMenu then Events.OnFillWorldObjectContextMenu.Add(addMenu) end
installMapHook()
return M
