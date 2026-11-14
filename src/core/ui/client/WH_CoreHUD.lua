-- Core-owned Winter Home launchers. The external HUD no longer owns these entries.
-- The two explicit lists are the only ordering rules; no row caps or auto wrapping.
require "ISUI/ISButton"
require "MewrenHUD/MewrenHUD_EntryBridge"
require "MewrenHUD/MewrenHUD_EntryStyle"

WinterHomeCoreHUD = WinterHomeCoreHUD or {}
local H = WinterHomeCoreHUD
if H.loaded then return H end
H.loaded = true

local R = MewrenHUDRegistry
local D = MewrenHUDEntryStyle
local SIZE, GAP, EDGE = 48, 8, 12
local primary = {
    "CharacterPanel", "VehicleManager", "MewrenSafehouse",
    "MewrenGuild", "MewrenTaskCenter", "SurvivorMarket",
}
local public = {"ServerLeaderboard", "MewrenSchedule", "MewrenActivityCenter", "MewrenNoticeCenter"}
H.buttons = {}

local function clock()
    if getTimeInMillis then return getTimeInMillis() end
    if getTimestampMs then return getTimestampMs() end
    return 0
end
local function value(entry, field, fallback)
    local v = entry.spec[field]
    if v == nil then return fallback end
    if type(v) ~= "function" then return v end
    local ok, result = pcall(v, 0)
    if not ok then R.warn(entry.id..":"..field, result); return fallback end
    return result == nil and fallback or result
end
local function call(entry, field)
    local fn = entry.spec[field]
    if not fn then return end
    local ok, err = pcall(fn, 0)
    if not ok then R.warn(entry.id..":"..field, err) end
end
local function clicked(owner, button)
    local entry = R.entries[button.entryId]
    if entry and button.enable then call(entry, "onClick") end
end
local function rightClicked(button)
    local entry = R.entries[button.entryId]
    if entry and button.enable then call(entry, "onRightClick") end
    return true
end
local function makeButton(id)
    local button = ISButton:new(0, 0, SIZE, SIZE, "", H, clicked)
    button:initialise(); button:instantiate()
    button:setDisplayBackground(false)
    button:forceImageSize(36, 36)
    button.entryId = id
    button.onRightMouseUp = rightClicked
    button:addToUIManager()
    H.buttons[id] = button
    return button
end
local function removeButton(id)
    local button = H.buttons[id]
    if button then
        D.forget(button)
        button:removeFromUIManager()
        H.buttons[id] = nil
    end
    R.release(id, 0, H)
end
local function rowWidth(count)
    return count > 0 and (count*SIZE + (count-1)*GAP) or 0
end
local function placeRow(ids, x, y)
    for i,id in ipairs(ids) do
        local button = H.buttons[id]
        if button then
            local bx = math.floor(x+(i-1)*(SIZE+GAP))
            local by = math.floor(y)
            if button:getX() ~= bx then button:setX(bx) end
            if button:getY() ~= by then button:setY(by) end
        end
    end
end
local function mapBounds(s)
    -- Respect the fixed minimap provided by the HUD mod; use its usual
    -- right-corner position if the map has not been created yet.
    local map = getPlayerMiniMap and getPlayerMiniMap(0)
    if map and map:getWidth() > 0 and map:getHeight() > 0 then
        return {x=map:getX(), y=map:getY(), w=map:getWidth()}
    end
    return {x=s.x+s.w-EDGE-240, y=s.y+s.h-EDGE-48-32-240, w=240}
end
function H.refresh()
    local player = getSpecificPlayer and getSpecificPlayer(0)
    if not player or player:isDead() then H.stop(); return end
    local data = getPlayerData and getPlayerData(0)
    local equipped = data and data.equipped
    local canShow = not equipped or equipped:getIsVisible()
    local keep = {}
    local function include(sequence)
        local visible = {}
        for _,id in ipairs(sequence) do
            local entry = R.entries[id]
            if canShow and entry and value(entry, "isVisible", true) ~= false
                and R.acquire(id, 0, H) then
                keep[id] = true
                visible[#visible+1] = id
                local button = H.buttons[id] or makeButton(id)
                local enabled = value(entry, "isEnabled", true) ~= false
                if button.enable ~= enabled then button:setEnable(enabled) end
                local title = value(entry, "title", id)
                if not entry.spec.appearance and button.tooltip ~= title then button:setTooltip(title) end
                local active = value(entry, "isActive", false) == true
                D.sync(button, entry.spec, active, title, 0)
                if not entry.spec.appearance then
                    local icon = value(entry, "getIcon", nil)
                    if icon == nil then icon = active and entry.spec.iconActive or entry.spec.icon end
                    if icon ~= button.entryIcon then
                        button.entryIcon = icon
                        button:setImage(type(icon) == "string" and getTexture(icon) or icon)
                        button:setTitle(button.image and "" or "?")
                    end
                end
                if not button:getIsVisible() then button:setVisible(true) end
            end
        end
        return visible
    end
    local main = include(primary)
    local extras = include(public)
    for id in pairs(H.buttons) do
        if not keep[id] then removeButton(id) end
    end
    local sx, sy = getPlayerScreenLeft(0), getPlayerScreenTop(0)
    local sw, sh = getPlayerScreenWidth(0), getPlayerScreenHeight(0)
    local right, bottom = sx+sw-EDGE, sy+sh-EDGE
    placeRow(main, right-rowWidth(#main), bottom-SIZE)
    local map = mapBounds({x=sx,y=sy,w=sw,h=sh})
    placeRow(extras, right-rowWidth(#extras), map.y-SIZE-GAP)
end
function H.stop()
    for id in pairs(H.buttons) do removeButton(id) end
    R.releaseOwner(0, H)
end
local nextUpdate = 0
Events.OnTick.Add(function()
    local t = clock()
    if t < nextUpdate then return end
    nextUpdate = t+100
    H.refresh()
end)
Events.OnGameStart.Add(function() nextUpdate = 0 end)
Events.OnCreatePlayer.Add(function(index) if index == 0 then nextUpdate = 0 end end)
if Events.OnResolutionChange then Events.OnResolutionChange.Add(function() nextUpdate = 0 end) end
if Events.OnDisconnect then Events.OnDisconnect.Add(H.stop) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(H.stop) end
return H
