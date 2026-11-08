-- Shared client responsibility, separate from the guild. No polling or frame hook.
if isServer() and not isClient() then return end
require 'ISUI/ISEquippedItem'
if ISEquippedItem._whClientEntryCleanup then return end
ISEquippedItem._whClientEntryCleanup=true
-- The native sidebar is created through initialise(), not a separately managed HUD registry.
local function removeEntry(ui)
    local button=ui.clientBtn
    if not button then return end
    local y=button:getY();local amount=button:getHeight()+15
    if ui.adminBtn then amount=ui.adminBtn:getY()-y end
    ui:removeChild(button);button:setVisible(false);ui.clientBtn=nil
    for _,child in pairs(ui.children or {}) do
        if child and child.getY and child.setY and child:getY()>y then child:setY(child:getY()-amount) end
    end
    ui:setHeight(math.max(1,ui:getHeight()-amount))
end
-- B42.21 constructs the sidebar's children in initialise().
local initialise=ISEquippedItem.initialise
function ISEquippedItem:initialise(...)
    initialise(self,...);removeEntry(self)
end
local function existing()
    local ui=ISEquippedItem.instance
    if ui and ui.clientBtn then removeEntry(ui) end
end
Events.OnGameStart.Add(existing)
