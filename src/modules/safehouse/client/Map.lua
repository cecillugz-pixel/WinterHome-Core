require 'ISUI/AdminPanel/ZoneEditor/ISMultiplayerZoneEditor'
require 'ISUI/AdminPanel/ZoneEditor/MultiplayerZoneEditorMode_Safehouse'
require 'ISUI/Maps/ISMapDefinitions'
local C=require 'MewrenSafehouse/Client'
local L=require 'MewrenSafehouse/Localization'
local S=require 'MewrenSafehouse/Shared'
local Style=require 'MewrenActivity/Mainline/MML_JournalStyle'
local Editor=ISMultiplayerZoneEditor
local NativeMode=MultiplayerZoneEditorMode_Safehouse
local ReadOnly=NativeMode:derive('MewrenSafehouseReadOnlyMode')
-- Reuse the native renderer and its native SafeHouse collection, without
-- constructing the admin details, add button, selection list or resize handles.
function ReadOnly:new(editor) return MultiplayerZoneEditorMode.new(self,editor) end
function ReadOnly:createChildren() end
function ReadOnly:prerender() end
function ReadOnly:renderResizer() end
-- The native safehouse renderer assumes a fullscreen editor: it draws every
-- rectangle and title without respecting an embedded map's viewport.
function ReadOnly:render()
    -- Orthographic map: calculate the world-space viewport only once per frame.
    local api=self.mapAPI
    local left,top=api:uiToWorldX(0,0),api:uiToWorldY(0,0)
    local right,bottom=api:uiToWorldX(self.width,self.height),api:uiToWorldY(self.width,self.height)
    local minX,maxX=math.min(left,right),math.max(left,right)
    local minY,maxY=math.min(top,bottom),math.max(top,bottom)
    -- Native UI clipping handles titles and outlines crossing the panel edge.
    self:clampStencilRectToParent(0,0,self.width,self.height)
    local houses=SafeHouse.getSafehouseList()
    for i=0,houses:size()-1 do
        local h=houses:get(i)
        local x1,y1,x2,y2=h:getX(),h:getY(),h:getX2(),h:getY2()
        if x2>=minX and x1<=maxX and y2>=minY and y1<=maxY then
            self:renderRect(x1,y1,x2,y2,0,0,1,0.5)
            self:drawText(h:getTitle(),api:worldToUIX(x1,y1)+4,
                api:worldToUIY(x1,y1)+2,0,0,0,1,UIFont.Small)
        end
    end
    self:clearStencilRect()
end
function ReadOnly:renderRect(x1,y1,x2,y2,r,g,b,a)
    local role=self.editor.categories[x1..':'..y1..':'..x2..':'..y2]
    if role=='owner' then return NativeMode.renderRect(self,x1,y1,x2,y2,1,0,0,a) end
    if role=='member' then return NativeMode.renderRect(self,x1,y1,x2,y2,0,1,0,a) end
    -- Do not override the native blue color for any other safehouse.
    return NativeMode.renderRect(self,x1,y1,x2,y2,r,g,b,a)
end
local function noEdit()return false end
for _,name in ipairs({'onAddZone','createNewZone','onNewZoneNameEntered','setZoneBounds','onMouseDown','onMouseUp','onMouseUpOutside','onMouseMove','onMouseMoveOutside','onRightMouseDown','onKeyPress','onKeyRelease'}) do
    ReadOnly[name]=noEdit
end
function ReadOnly:undisplay()self:setVisible(false)end
MewrenSafehouseMap=Editor:derive('MewrenSafehouseMap')
local M=MewrenSafehouseMap
function M:new(x,y,w,h)
    local o=Editor.new(self,x,y,w,h);o.categories={};o.dirty=true;return o
end
-- Reuse the vanilla colored building classifications instead of the admin
-- editor's monochrome style (residential orange, service categories colored).
function M:initDefaultStyle()
    MapUtils.initDefaultStyleV1(self)
end
function M:createChildren()
    self.mode={Safehouse=ReadOnly:new(self)};self.currentMode='Safehouse'
    local mode=self.mode.Safehouse;mode:initialise();self:addChild(mode)
    -- Native editor data/style setup, camera and coordinate conversion.
    self:initDataAndStyle()
    self.mapAPI:setBoolean('ImagePyramid',false)
    self.mapAPI:setBoolean('Features',true)
    self:setHideUnvisitedAreas(false)
    self:setShowPlayers(false);self:setShowRemotePlayers(false);self:setShowPlayerNames(false)
    self:setShowCellGrid(false);self:setShowTileGrid(false);self:setIsometric(false)
    self.mapAPI:setBoolean('Animals',false);self.mapAPI:resetView()
end
function M:invalidate()self.dirty=true end
function M:prerender()
    ISPanelJoypad.prerender(self)
    if not self.dirty then return end
    self.dirty=false;self.categories={}
    local houses=SafeHouse.getSafehouseList();local name=C.data.username
    for i=0,houses:size()-1 do
        local h=houses:get(i)
        local role=h:getOwner()==name and 'owner'
            or h:getPlayers():contains(name) and 'member' or nil
        if role then self.categories[h:getX()..':'..h:getY()..':'..h:getX2()..':'..h:getY2()]=role end
    end
end
function M:render()
    -- The native fullscreen editor render resizes itself and hides the world.
    -- Only that fullscreen shell is replaced when embedding in our shared tab.
    ISPanelJoypad.render(self)
end
function M:onMouseUp(x,y)
    if not self.dragMoved then
        local wx,wy=self.mapAPI:uiToWorldX(x,y),self.mapAPI:uiToWorldY(x,y)
        local houses=SafeHouse.getSafehouseList()
        for i=0,houses:size()-1 do
            local h=houses:get(i)
            if wx>=h:getX() and wx<h:getX()+h:getW() and wy>=h:getY() and wy<h:getY()+h:getH() then
                C.message=L.text('MapInfo',h:getTitle(),h:getOwner(),h:getW()*h:getH());break
            end
        end
    end
    return Editor.onMouseUp(self,x,y)
end
function M:stopDrag()self.dragging=false;self.dragMoved=false end
M.onKeyPress=noEdit;M.onKeyRelease=noEdit;M.onSwitchMode=noEdit
function M:close()self:stopDrag();self:setVisible(false)end
Events.OnSafehousesChanged.Add(function()
    if C.window and C.window.mapCanvas then
        C.window.mapCanvas:invalidate()
        if not S.engine() and C.window:getIsVisible() then C.send('State')end
    end
end)
return M
