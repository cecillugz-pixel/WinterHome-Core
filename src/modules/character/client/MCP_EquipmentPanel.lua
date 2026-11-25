require "ISUI/ISPanel"
require "ISUI/ISUI3DModel"
require "ISUI/ISToolTipInv"
local MCP = require "MewrenCharacterPanel/MCP_Core"
local E = require "MewrenCharacterPanel/MCP_Equipment"
local A = require "MewrenCharacterPanel/MCP_Actions"
local T = require "MewrenCharacterPanel/MCP_Theme"
local C = T.colors
local WEAPON_COUNT=5
local WEAPON_SLOT="attached_weapons"
local glyphs={head="head",face="face",neck="neck",necklace="necklace",
    shoulder_l="shoulder",shoulder_r="shoulder",torso="torso",vest="vest",
    upperarm_l="upperarm",upperarm_r="upperarm",forearm_l="forearm",forearm_r="forearm",
    glove_l="hand",glove_r="hand",waist="waist",back="back",pants="pants",underwear="underwear",
    thigh_l="thigh",thigh_r="thigh",shin_l="shin",shin_r="shin",shoes="shoes",socks="socks"}

local function fitted(ui,item,x,y,size)
    local tex=MCP.safe(function() return item:getTex() end)
    if not tex then return end
    local w,h=tex:getWidthOrig(),tex:getHeightOrig()
    if w<=0 or h<=0 then return end
    local scale=math.min(size/w,size/h)
    local r=MCP.safe(function() return item:getR() end,1)
    local g=MCP.safe(function() return item:getG() end,1)
    local b=MCP.safe(function() return item:getB() end,1)
    ui:drawTextureScaled(tex,x+(size-w*scale)/2,y+(size-h*scale)/2,w*scale,h*scale,1,r,g,b)
end

local function square(ui,x,y,size,occupied)
    T.rect(ui,x,y,size,size,C.shell)
    if occupied then T.rect(ui,x+1,y+1,size-2,size-2,C.raised,.60) end
    T.border(ui,x,y,size,size,C.border,occupied and .95 or .55)
    if size>=28 then
        T.rect(ui,x+2,y+2,5,1,C.muted,.30)
        T.rect(ui,x+2,y+2,1,5,C.muted,.30)
    end
end
local function clearDrag()
    if ISMouseDrag then
        ISMouseDrag.dragging=nil;ISMouseDrag.itemsToDrag=nil;ISMouseDrag.dragOwner=nil
    end
end

-- A floating continuation of the equipment cells, without window chrome.
-- The item already shown in the main cell is not repeated here.
local Popup=ISPanel:derive("MCPEquipmentPopup")
function Popup:new(controller)
    local o=ISPanel.new(self,0,0,1,1)
    o.controller=controller;o.entries={};o.background=false
    return o
end
function Popup:entryAt(x,y)
    if x<0 or y<0 or x>=self.width or y>=self.height then return nil end
    local col,row=math.floor(x/self.pitch),math.floor(y/self.pitch)
    if x%self.pitch>=self.cellSize or y%self.pitch>=self.cellSize then return nil end
    return self.entries[row*self.columnCount+col+1]
end
function Popup:refreshItems()
    local weapons=self.slotId==WEAPON_SLOT
    local all=weapons and self.controller:weaponEntries() or self.controller:entriesForSlot(self.slotId)
    local first=weapons and WEAPON_COUNT+1 or 2
    if #all<first then self:close();return end
    self.entries={}
    for i=first,#all do self.entries[#self.entries+1]=all[i] end
    local size=self.anchor and self.anchor.squareSize or self.controller.layout.size
    local screen=getCore()
    local pitch=size+3
    local maxCols=math.max(1,math.floor((screen:getScreenWidth()-8+3)/pitch))
    local maxRows=math.max(1,math.floor((screen:getScreenHeight()-8+3)/pitch))
    local columns=math.min(maxCols,math.max(math.min(4,#self.entries),math.ceil(#self.entries/maxRows)))
    local rows=math.ceil(#self.entries/columns)
    self.cellSize=size;self.pitch=pitch;self.columnCount=columns
    self:setWidth(columns*pitch-3);self:setHeight(rows*pitch-3)
    self:placeAtAnchor()
end
function Popup:placeAtAnchor()
    if not self.anchor then return end
    local screen=getCore()
    if self.slotId==WEAPON_SLOT then
        local x=self.anchor:getAbsoluteX()+(self.anchor.width-self.width)/2
        local y=self.anchor:getAbsoluteY()-self.height-3
        if y<4 then y=self.anchor:getAbsoluteY()+self.anchor.height+3 end
        self:setX(math.max(4,math.min(x,screen:getScreenWidth()-self.width-4)))
        self:setY(math.max(4,math.min(y,screen:getScreenHeight()-self.height-4)))
        return
    end
    local inwardLeft=E.byId[self.slotId].side=="right"
    local x=inwardLeft and self.anchor:getAbsoluteX()-self.width-3
        or self.anchor:getAbsoluteX()+self.anchor.width+3
    if x<4 then x=self.anchor:getAbsoluteX()+self.anchor.width+3 end
    if x+self.width>screen:getScreenWidth()-4 then x=self.anchor:getAbsoluteX()-self.width-3 end
    self:setX(math.max(4,math.min(x,screen:getScreenWidth()-self.width-4)))
    self:setY(math.max(4,math.min(self.anchor:getAbsoluteY(),screen:getScreenHeight()-self.height-4)))
end
function Popup:update()
    ISPanel.update(self)
    if self:getIsVisible() then self:placeAtAnchor() end
end
function Popup:prerender()
    for i,entry in ipairs(self.entries) do
        local x=((i-1)%self.columnCount)*self.pitch
        local y=math.floor((i-1)/self.columnCount)*self.pitch
        square(self,x,y,self.cellSize,true)
        fitted(self,entry.item,x+2,y+2,self.cellSize-4)
    end
    if self:isMouseOver() then
        local x,y=self:getMouseX(),self:getMouseY()
        local entry=self:entryAt(x,y)
        if entry then
            local col,row=math.floor(x/self.pitch),math.floor(y/self.pitch)
            T.border(self,col*self.pitch,row*self.pitch,self.cellSize,self.cellSize,C.action,1)
            self.controller:showTooltip(entry.item,self)
        else self.controller:hideTooltip(self) end
    end
end
function Popup:open(id,anchor)
    self.slotId=id;self.anchor=anchor;self:setVisible(true)
    self:refreshItems();self:bringToTop()
end
function Popup:close()
    self:setVisible(false);self.controller:hideTooltip()
end
function Popup:onMouseDown() return true end
function Popup:onMouseUp(x,y)
    if self.controller.owner.readOnly then return true end
    local entry=self:entryAt(x,y)
    local drag=ISMouseDrag and A.draggedItem(ISMouseDrag.dragging)
    if self.slotId==WEAPON_SLOT then
        if not drag and entry then self.controller:context(entry.item) end
        return true
    end
    if drag then
        if entry then self.controller:wear(drag,entry.targetSlot) end
        clearDrag()
    elseif entry then self.controller:context(entry.item) end
    return true
end
function Popup:onRightMouseUp(x,y) return self:onMouseUp(x,y) end
function Popup:onMouseMoveOutside() self.controller:hideTooltip(self) end
function Popup:onMouseDownOutside()
    if not self.anchor or not self.anchor:isMouseOver() then self:close() end
    return false
end

local Cell=ISPanel:derive("MCPEquipmentCell")
function Cell:new(x,y,size,mini,controller,id)
    local o=ISPanel.new(self,x,y,size+mini,size)
    o.controller=controller;o.slotId=id;o.squareSize=size;o.miniSize=mini;o.background=false
    o.mirror=E.byId[id].side=="right"
    o.mainX=o.mirror and mini or 0
    o.miniX=o.mirror and 0 or size
    return o
end
function Cell:entryIndex(x,y)
    if x>=self.mainX and x<self.mainX+self.squareSize and y>=0 and y<self.squareSize then return 1 end
    if x>=self.miniX and x<self.miniX+self.miniSize and y>=0 and y<self.squareSize then
        local n=math.floor(y/self.miniSize)+2
        if n<=4 then return n end
    end
end
function Cell:prerender()
    local entries=self.controller:entriesForSlot(self.slotId)
    local size=self.squareSize
    local mainX=self.mainX
    square(self,mainX,0,size,entries[1]~=nil)
    if entries[1] then fitted(self,entries[1].item,mainX+3,3,size-6)
    else
        local tex=T.texture("Slot_"..glyphs[self.slotId])
        if tex then
            local iconSize=math.floor(size*.68)
            self:drawTextureScaled(tex,mainX+(size-iconSize)/2,(size-iconSize)/2,iconSize,iconSize,.65,
                C.weak.r,C.weak.g,C.weak.b)
        end
    end
    -- Draw occupied mini previews only, following Equipment UI.
    for i=2,math.min(4,#entries) do
        local x,y=self.miniX,(i-2)*self.miniSize
        square(self,x,y,self.miniSize,true)
        fitted(self,entries[i].item,x+1,y+1,self.miniSize-2)
    end
    if #entries>4 then
        T.rect(self,mainX+size-24,size-15,23,14,C.shell,.94)
        T.write(self,"+"..tostring(#entries-4),mainX+size-3,size-14,11,C.action,"right")
    end
    if self:isMouseOver() then
        T.border(self,mainX,0,size,size,C.action,1)
        local label=E.label(self.slotId)
        local fontSize=math.min(18,math.floor(size/2)-2)
        local lines=T.wrap(label,size-4,fontSize,UIFont.Small)
        local lineHeight=fontSize+1
        local labelY=math.max(1,math.floor((size-#lines*lineHeight)/2))
        for i,line in ipairs(lines) do
            T.outlinedWrite(self,line,mainX+size/2,labelY+(i-1)*lineHeight,fontSize,C.text,"center")
        end
        local index=self:entryIndex(self:getMouseX(),self:getMouseY())
        if index and entries[index] then self.controller:showTooltip(entries[index].item,self)
        else self.controller:hideTooltip(self) end
    end
end
function Cell:onMouseDown() return true end
function Cell:onMouseUp(x,y)
    if self.controller.owner.readOnly then
        if not (ISMouseDrag and ISMouseDrag.dragging) then self.controller:openSlot(self.slotId,self) end
        return true
    end
    local drag=ISMouseDrag and A.draggedItem(ISMouseDrag.dragging)
    if drag then
        local entries=self.controller:entriesForSlot(self.slotId)
        local index=self:entryIndex(x,y)
        if index and index>1 and entries[index] then self.controller:wear(drag,entries[index].targetSlot)
        else self.controller:wearGroup(drag,self.slotId) end
        clearDrag()
    else self.controller:openSlot(self.slotId,self) end
    return true
end
function Cell:onRightMouseUp(x,y)
    if self.controller.owner.readOnly then return true end
    local entries=self.controller:entriesForSlot(self.slotId)
    local index=self:entryIndex(x,y)
    if index and entries[index] then self.controller:context(entries[index].item) end
    return true
end
function Cell:onMouseMoveOutside() self.controller:hideTooltip(self) end

-- Fixed five-cell readout of actual attached weapons. No slot assignment or drag actions.
local WeaponBar=ISPanel:derive("MCPWeaponBar")
function WeaponBar:new(x,y,w,size,controller)
    local o=ISPanel.new(self,x,y,w,size+19)
    o.controller=controller;o.squareSize=size;o.gap=4;o.background=false
    o.startX=math.floor((w-(WEAPON_COUNT*size+(WEAPON_COUNT-1)*o.gap))/2)
    return o
end
function WeaponBar:indexAt(x,y)
    if y<18 or y>=18+self.squareSize then return nil end
    local dx=x-self.startX
    if dx<0 then return nil end
    local pitch=self.squareSize+self.gap
    local i=math.floor(dx/pitch)+1
    if i<=WEAPON_COUNT and dx%pitch<self.squareSize then return i end
end
function WeaponBar:prerender()
    local entries=self.controller:weaponEntries()
    local known=self.controller.snapshot and self.controller.snapshot.weapons~=nil
    local title=known and MCP.text("Weapons","Weapons") or MCP.text("WeaponsUnrecorded","Weapons: not recorded")
    T.write(self,title,self.width/2,0,13,C.muted,"center")
    local size=self.squareSize
    local index=self:isMouseOver() and self:indexAt(self:getMouseX(),self:getMouseY()) or nil
    for i=1,WEAPON_COUNT do
        local x=self.startX+(i-1)*(size+self.gap)
        local entry=entries[i]
        square(self,x,18,size,entry~=nil)
        if entry then fitted(self,entry.item,x+3,21,size-6) end
        if i==WEAPON_COUNT and #entries>WEAPON_COUNT then
            T.rect(self,x+size-23,18+size-15,22,14,C.shell,.94)
            T.write(self,"+"..tostring(#entries-WEAPON_COUNT),x+size-2,18+size-14,11,C.action,"right")
        end
        if index==i then T.border(self,x,18,size,size,C.action,1) end
    end
    if index and entries[index] then self.controller:showTooltip(entries[index].item,self)
    else self.controller:hideTooltip(self) end
end
function WeaponBar:onMouseDown() return true end
function WeaponBar:onMouseUp(x,y)
    if ISMouseDrag and ISMouseDrag.dragging then return true end
    if self:indexAt(x,y)==WEAPON_COUNT then self.controller:openWeaponOverflow(self) end
    return true
end
function WeaponBar:onRightMouseUp(x,y)
    if self.controller.owner.readOnly then return true end
    local entry=self.controller:weaponEntries()[self:indexAt(x,y) or 0]
    if entry then self.controller:context(entry.item) end
    return true
end
function WeaponBar:onMouseMoveOutside() self.controller:hideTooltip(self) end

local Panel=ISPanel:derive("MCPEquipmentPanel")
MCP.EquipmentPanel=Panel
function Panel.computeLayout(width,height)
    local top,bottom,gap=82,14,4
    local available=height-top-bottom
    local rows=12
    local size=math.max(24,math.min(50,math.floor((available-(rows-1)*gap)/rows)))
    local mini=math.max(8,math.floor(size/3))
    local side=size+mini
    local step=math.floor((available-size)/(rows-1))
    local avatarW=math.min(320,width-2*side-40)
    local groupW=avatarW+2*side+16
    local left=math.floor((width-groupW)/2)
    return {rows=rows,size=size,mini=mini,side=side,step=step,top=top,gap=gap,
        left=left,avatarW=avatarW,labels=0}

end
function Panel.preferredWidth(height)
    local probe=Panel.computeLayout(1000,height)
    return 2*probe.side+320+16+28
end
function Panel:new(x,y,w,h,owner)
    local o=ISPanel.new(self,x,y,w,h)
    o.owner=owner;o.cells={};o.presentation={};o.needsRefresh=false
    o.background=false
    return o
end
function Panel:createChildren()
    ISPanel.createChildren(self)
    local layout=Panel.computeLayout(self.width,self.height)
    self.layout=layout
    self.avatarX=layout.left+layout.side+8;self.avatarY=78
    self.avatarW=layout.avatarW
    local weaponSize=math.max(16,math.min(layout.size,math.floor((self.avatarW-16)/WEAPON_COUNT)))
    local weaponY=self.height-weaponSize-29
    self.avatarH=math.max(1,weaponY-self.avatarY-4)
    self.avatar=ISUI3DModel:new(self.avatarX,self.avatarY,self.avatarW,self.avatarH)
    self.avatar:initialise();self.avatar:instantiate();self:addChild(self.avatar)
    self.avatar:setState("idle");self.avatar:setDirection(IsoDirections.S)
    self.avatar:setIsometric(false);self.avatar:setDoRandomExtAnimations(false);self.avatar:setVisible(false)
    self.avatar:setZoom(-3);self.avatar:setYOffset(0)
    self.weaponBar=WeaponBar:new(self.avatarX,weaponY,self.avatarW,weaponSize,self)
    self.weaponBar:initialise();self.weaponBar:instantiate();self:addChild(self.weaponBar)
    for _,d in ipairs(E.definitions) do
        if d.row>0 and not d.parent then
            local start=d.side=="left" and layout.left or self.avatarX+self.avatarW+8
            local cell=Cell:new(start,layout.top+(d.row-1)*layout.step,layout.size,layout.mini,self,d.id)
            cell:initialise();cell:instantiate();self:addChild(cell);self.cells[d.id]=cell
        end
    end
end
function Panel:weaponEntries()
    return self.snapshot and self.snapshot.weaponEntries or {}
end
function Panel:openWeaponOverflow(anchor)
    if #self:weaponEntries()<=WEAPON_COUNT then return end
    self:hideTooltip()
    if self.popup and self.popup:getIsVisible() and self.popup.slotId==WEAPON_SLOT then self.popup:close();return end
    if not self.popup then
        self.popup=Popup:new(self)
        self.popup:initialise();self.popup:instantiate();self.popup:addToUIManager()
    end
    self.popup:open(WEAPON_SLOT,anchor)
end
function Panel:entriesForSlot(id)
    if self.presentation[id] then return self.presentation[id] end
    local out,seen={},{}
    local function append(target)
        for _,entry in ipairs(self.snapshot and self.snapshot.bySlot[target] or {}) do
            if not seen[entry.item] then
                seen[entry.item]=true
                out[#out+1]={item=entry.item,record=entry.record,targetSlot=target,priority=entry.priority}
            end
        end
    end
    append(id)
    for _,d in ipairs(E.definitions) do if d.parent==id then append(d.id) end end
    -- A combined category still puts real outer armour first, including items
    -- routed through detail IDs such as knees, elbows and thermal layers.
    table.sort(out,function(a,b)
        local ap,bp=a.priority or 50,b.priority or 50
        if ap~=bp then return ap<bp end
        return a.record.name<b.record.name
    end)
    self.presentation[id]=out
    return out
end
function Panel:showTooltip(item,owner)
    if not item then return end
    if not self.tooltip then
        self.tooltip=ISToolTipInv:new(item)
        self.tooltip:initialise();self.tooltip:instantiate();self.tooltip:addToUIManager()
    end
    self.tooltipOwner=owner;self.tooltip.owner=owner
    self.tooltip:setItem(item);self.tooltip:setCharacter(self.owner.readOnly and getPlayer() or self.player)
    self.tooltip:setVisible(true);self.tooltip:bringToTop()
end
function Panel:hideTooltip(owner)
    if owner and self.tooltipOwner~=owner then return end
    if self.tooltip then self.tooltip:setVisible(false) end
    self.tooltipOwner=nil
end
function Panel:context(item)
    if self.owner.readOnly then return false end
    self:hideTooltip()
    local ok,err=pcall(A.context,item,self.player,getMouseX(),getMouseY())
    if not ok then MCP.warnOnce("context",err) end
end
function Panel:wear(item,id)
    if self.owner.readOnly then return false end
    local ok,err=pcall(A.wear,item,id,self.player)
    if not ok then MCP.warnOnce("wear",err) end
end
function Panel:wearGroup(item,id)
    if self.owner.readOnly then return false end
    if A.findWearOption(item,id) then self:wear(item,id);return end
    for _,d in ipairs(E.definitions) do
        if d.parent==id and A.findWearOption(item,d.id) then self:wear(item,d.id);return end
    end
end
function Panel:openSlot(id,anchor)
    if #self:entriesForSlot(id)<=1 then
        if self.popup then self.popup:close() end
        return
    end
    self:hideTooltip()
    if self.popup and self.popup:getIsVisible() and self.popup.slotId==id then self.popup:close();return end
    if not self.popup then
        self.popup=Popup:new(self)
        self.popup:initialise();self.popup:instantiate();self.popup:addToUIManager()
    end
    self.popup:open(id,anchor or self.cells[id])
end
function Panel:refresh(force)
    local player=self.owner:getSubject()
    if not player then return end
    self.player=player
    local ok,snapshot=pcall(E.scan,player)
    if not ok then MCP.warnOnce("scan",snapshot);return end
    local previous=self.snapshot
    local wornChanged=not previous or previous.signature~=snapshot.signature
    local weaponChanged=not previous or previous.weaponSignature~=snapshot.weaponSignature
    if weaponChanged or not previous.weaponEntries then
        snapshot.weaponEntries={}
        for _,item in ipairs(snapshot.weapons or {}) do snapshot.weaponEntries[#snapshot.weaponEntries+1]={item=item} end
    else snapshot.weaponEntries=previous.weaponEntries end
    self.snapshot=snapshot
    local appearanceChanged=wornChanged or (force and not weaponChanged)
    if appearanceChanged then self.presentation={} end
    if self.popup and self.popup:getIsVisible() then
        if (self.popup.slotId==WEAPON_SLOT and weaponChanged) or
           (self.popup.slotId~=WEAPON_SLOT and appearanceChanged) then self.popup:refreshItems() end
    end
    if appearanceChanged or not self.modelReady then
        local modelOK,err=false,player.previewError
        if not self.owner.readOnly or player.previewDescriptor then
            modelOK,err=pcall(function()
                if self.owner.readOnly then self.avatar:setSurvivorDesc(player.previewDescriptor)
                else self.avatar:setCharacter(player) end
            end)
        end
        self.modelReady=modelOK;self.modelError=err;self.avatar:setVisible(modelOK)
        if not modelOK and err then MCP.warnOnce("avatar",err) end
    end
end
function Panel:refreshNow(force)
    self.needsRefresh=false;self.needsAppearance=false
    self:refresh(force)
end
function Panel:update()
    ISPanel.update(self)
    if not self:getIsVisible() or not self.owner:getIsVisible() then return end
    -- Coalesce native change events; idle frames never scan equipment.
    if self.needsRefresh then self:refreshNow(self.needsAppearance) end
    if self.tooltipOwner and not self.tooltipOwner:isMouseOver() then self:hideTooltip() end
end
function Panel:prerender()
    T.panel(self,0,0,self.width,self.height)
    T.rect(self,self.avatarX,self.avatarY,self.avatarW,self.avatarH,C.shell,.48)
    T.rect(self,16,68,self.width-32,1,C.border,.65)
    if not self.modelReady then
        T.write(self,MCP.text("AppearanceUnavailable",""),self.avatarX+self.avatarW/2,self.avatarY+self.avatarH/2,18,C.muted,"center")
    end
    local cached=self.owner.overviewCache or {}
    T.write(self,MCP.text("Level",getText("IGUI_MewrenGuild_TableLevel")),18,27,21,C.muted)
    local name=T.fit(cached.profession or "-",math.min(210,self.width-220),UIFont.Medium,23)
    local nameW=T.measure(name,UIFont.Medium,23)
    local iconSize=38
    local iconX=self.width-18-nameW-iconSize-10
    T.levelNumber(self,cached.level or 0,76,12,44,math.max(24,iconX-90))
    if cached.professionTexture then
        self:drawTextureScaled(cached.professionTexture,iconX,17,iconSize,iconSize,1,1,1,1)
    end
    T.write(self,name,self.width-18,24,23,C.text,"right",UIFont.Medium)

end
function Panel:deactivate()
    self.needsRefresh=false;self.needsAppearance=false
    self:hideTooltip()
    if self.avatar and self.avatar.mouseDown then self.avatar:onMouseUpOutside(0,0) end
    if self.popup then self.popup:close() end
end
function Panel:dispose()
    self:deactivate()
    if self.popup then self.popup:removeFromUIManager();self.popup=nil end
    if self.tooltip then self.tooltip:removeFromUIManager();self.tooltip=nil end
end
function MCP.invalidateEquipment(appearance)
    local w=MCP.window
    if w and not w.readOnly and w.current=="overview" and w:getIsVisible() and w.equipment then
        w.equipment.needsRefresh=true
        if appearance~=false then w.equipment.needsAppearance=true end
    end
end
local function onChanged(player)
    if not player or player==getPlayer() then MCP.invalidateEquipment(true) end
end
local function onHandsChanged(player)
    if player==getPlayer() then MCP.invalidateEquipment(false) end
end
if not MCP._equipmentEventsAdded then
    MCP._equipmentEventsAdded=true
    if Events.OnClothingUpdated then Events.OnClothingUpdated.Add(onChanged) end
    if Events.OnEquipPrimary then Events.OnEquipPrimary.Add(onHandsChanged) end
    if Events.OnEquipSecondary then Events.OnEquipSecondary.Add(onHandsChanged) end
end
return Panel
