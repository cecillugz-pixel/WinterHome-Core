require "MewrenLeaderboard_Shared"
require "MewrenLeaderboard_Window"

local LB = MewrenLeaderboard

local function sendCommand(command, args)
    if isClient and isClient() then
        sendClientCommand(LB.MODULE, command, args)
    else
        local p = getPlayer and getPlayer() or nil
        if p then triggerEvent("OnClientCommand", LB.MODULE, command, p, args) end
    end
end

local function requestSnapshot()
    sendCommand("requestSnapshot", {})
end

function LB.DeletePlayerRanking(username)
    sendCommand("deletePlayerRanking", { username = username })
end

function LB.Open(playerNum)
    if LB.Window and LB.Window.getIsVisible and LB.Window:getIsVisible() then
        LB.Window:bringToTop()
        return LB.Window
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local w = math.min(920, math.max(760, sw - 180))
    local h = math.min(660, math.max(560, sh - 140))
    local x = math.floor((sw - w) / 2)
    local y = math.floor((sh - h) / 2)
    local win = LB.UI.Window:new(x, y, w, h)
    win:initialise()
    win:instantiate()
    win:createChildren()
    win:addToUIManager()
    win:setVisible(true)
    win:bringToTop()
    LB.Window = win
    requestSnapshot()
    return win
end

function LB.Toggle(playerNum)
    if LB.Window and LB.Window.getIsVisible and LB.Window:getIsVisible() then
        LB.Window:close()
    else
        LB.Open(playerNum or 0)
    end
end

function LB.OpenProfile(username)
    local panel = MewrenCharacterPanel
    if panel and type(panel.openProfile) == "function" then
        if LB.Window then LB.Window.profileMessage = nil end
        panel.openProfile(username)
        return true
    end
    if LB.Window then
        LB.Window.profileMessage = LB.SafeText("IGUI_MewrenLeaderboard_ProfileMissing", getText("IGUI_MewrenLeaderboard_ProfileMissing"))
    end
    return false
end

local function onServerCommand(module, command, args)
    if module ~= LB.MODULE then return end
    if command == "snapshot" then
        -- A late server reply must not reopen a closed window.
        if LB.Window and LB.Window.setSnapshot then LB.Window:setSnapshot(args or {}) end
    elseif command == "deletePlayerRankingResult" and LB.Window and args then
        LB.Window.deleteMessage = getText("IGUI_MewrenLeaderboard_Delete_" .. tostring(args.code))
    end
end
Events.OnServerCommand.Add(onServerCommand)

local lastRefresh=0
Events.OnTick.Add(function()
 local win=LB.Window
 if not win or not win:getIsVisible() then return end
 local at=getTimestampMs()
 if at-lastRefresh>=10000 then lastRefresh=at;requestSnapshot() end
end)
