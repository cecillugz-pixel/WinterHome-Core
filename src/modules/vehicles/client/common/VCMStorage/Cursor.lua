-- Vehicle-only placement cursor adapted from Minidoracat's ThrowCursor.
-- Reuses the exact footprint math and ghost-tile rendering; no capsule, throw or safehouse rules.
require "VCMStorage/Core"
require "VCMStorage/Footprint"
local M, Footprint = VCMStorage, VCMStorage.Footprint
local Cursor, Class = {}, nil
M.Cursor = Cursor
function Cursor.open(player, vehicleID, script, mode)
    if not player or not vehicleID or type(script) ~= "string" then return end
    if not getScriptManager():getVehicle(script) then
        player:setHaloNote(getText("IGUI_VCM_Storage_SCRIPT_MISSING"), 250, 200, 150, 300)
        return
    end
    local cursor = Cursor.new(player, vehicleID, script, mode)
    Cursor.current = cursor
    getCell():setDrag(cursor, player:getPlayerNum())
    return cursor
end
function Cursor:judge(square)
    self.box = nil
    if not square then return "UNLOADED" end
    local x, y, z = square:getX(), square:getY(), square:getZ()
    local p = self.character
    self.dir = Footprint.dirOf(x - p:getX(), y - p:getY())
    local script = getScriptManager():getVehicle(self.script)
    if not script then return "SCRIPT_MISSING" end
    local why, box = Footprint.clear(script, x, y, z, self.dir)
    self.box = box
    return Footprint.reach(p:getX(), p:getY(), p:getZ(), x, y, z, M.PACK_RANGE, false) or why
end
function Cursor:isValid(square)
    self.why = self:judge(square)
    return self.why == nil
end
function Cursor:render(x, y, z, square)
    if getCell():getDrag(self.player) ~= self then return self:hideTooltip() end
    local good = self.why == nil
    local col = good and getCore():getGoodHighlitedColor() or getCore():getBadHighlitedColor()
    local sprite = self:getFloorCursorSprite()
    local box = self.box
    if box then
        for bx = box.x1, box.x2 do
            for by = box.y1, box.y2 do
                sprite:RenderGhostTileColor(bx, by, z, col:getR(), col:getG(), col:getB(), 0.5)
            end
        end
    end
    sprite:RenderGhostTileColor(x, y, z, 1, 1, 1, 0.8)
    if not self.tooltip then
        self.tooltip = ISWorldObjectContextMenu.addToolTip()
        self.tooltip:setVisible(true)
        self.tooltip:addToUIManager()
        self.tooltip.followMouse = not self.joypad
    end
    self.tooltip.description = getText(good and "IGUI_VCM_Storage_CursorHint"
        or ("IGUI_VCM_Storage_" .. tostring(self.why)))
end
function Cursor:hideTooltip()
    if self.tooltip then
        self.tooltip:removeFromUIManager()
        self.tooltip:setVisible(false)
        self.tooltip = nil
    end
end
function Cursor:deactivate()
    self:hideTooltip()
    if Cursor.current == self then Cursor.current = nil end
end
function Cursor:create(x, y, z)
    self:hideTooltip()
    local sq = getCell():getGridSquare(x, y, z)
    if not sq or self:judge(sq) then return end
    local args = { VehicleID = self.vehicleID, x = x, y = y, z = z, dir = self.dir }
    local force = self.mode == "force"
    if isClient() then
        sendClientCommand(self.character, "VCM", force and "storageForceRestore" or "storageSummon", args)
    elseif M.Play then
        if force then M.Play.forceRestore(self.character, args)
        else M.Play.summon(self.character, args) end
    end
end
function Cursor:getAPrompt()
    return self.why == nil and getText("IGUI_VCM_Storage_Summon") or nil
end
function Cursor:getLBPrompt() return nil end
function Cursor:getRBPrompt() return nil end
function Cursor.new(player, vehicleID, script, mode)
    if not Class then
        Class = ISBuildingObject:derive("VCMStoragePlacementCursor")
        for k, v in pairs(Cursor) do Class[k] = v end
    end
    local o = {}
    setmetatable(o, Class)
    Class.__index = Class
    o:init()
    o.character = player
    o.player = player:getPlayerNum()
    o.vehicleID = vehicleID
    o.script = script
    o.mode = mode
    o.joypad = JoypadState.players[o.player + 1] ~= nil
    o.skipBuildAction = true
    o.skipWalk2 = true
    o.noNeedHammer = true
    o.dragNilAfterPlace = true
    return o
end
return Cursor
