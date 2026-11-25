-- Native mannequin tint and loot-list filtering; no position correction or world scan.
local Anchor=require "MewrenBandit/StationaryAnchor"
local P={}
function P.Locked(container)
    if not container then return false end
    if Anchor.Tag(container:getParent()) then return true end
    -- A worn backpack can itself contain items; check its native outer container.
    if container:getContainingItem() then
        local root=container:getOutermostContainer()
        return root~=nil and Anchor.Tag(root:getParent())~=nil
    end
    return false
end
function P.Highlight(i,object,enabled)
    if not object then return end
    -- FBORenderObjectOutline uses a separate atlas/square projection. The native
    -- mannequin tint instead follows its actual model rendering in both modes.
    if enabled then
        if not Anchor.Tag(object) then return end
        if ISInventoryPage and ISInventoryPage.OnObjectHighlighted then
            ISInventoryPage.OnObjectHighlighted(i,object,true)
        end
        object:setOutlineHighlight(i,false)
        object:setHighlightColor(i,.65,.90,1,1)
        object:setHighlighted(i,true,false)
    else
        object:setHighlighted(i,false,false)
        if ISInventoryPage and ISInventoryPage.OnObjectHighlighted then
            ISInventoryPage.OnObjectHighlighted(i,object,false)
        end
    end
end
function P.FilterLoot(page,phase)
    -- Vanilla emits buttonsAdded before selection, weight, controls and layout.
    -- Keep the real container for native save/load; only exclude its UI entry.
    if phase~="buttonsAdded" or page.onCharacter then return end
    local removed=false
    for i=#page.backpacks,1,-1 do
        local button=page.backpacks[i]
        if P.Locked(button.inventory) then
            page.containerButtonPanel:removeChild(button)
            table.remove(page.backpacks,i)
            table.insert(page.buttonPool,button)
            if page.selectedButton==button then page.selectedButton=nil end
            if page.mouseOverButton==button then page.mouseOverButton=nil end
            removed=true
        end
    end
    if not removed then return end
    for i,button in ipairs(page.backpacks) do
        button:setY((i-1)*page.buttonSize-1)
    end
    local floor=ISInventoryPage.GetFloorContainer(page.player)
    local pane=page.inventoryPane
    if P.Locked(pane.inventory) then pane.inventory=floor end
    if P.Locked(pane.lastinventory) then pane.lastinventory=floor end
    if P.Locked(page.inventory) then page.inventory=floor end
    if P.Locked(page.forceSelectedContainer) then
        page.forceSelectedContainer=nil;page.forceSelectedContainerTime=nil
    end
    if P.Locked(page.coloredInv) then page.coloredInv=nil end
    if Anchor.Tag(page.mouseOverColoredContainer) then
        page.mouseOverColoredContainer=nil;page.mouseOverColoredContainerInv=nil
    end
end
local function guard(handler,method)
    if not handler or not handler[method] then return end
    local original=handler[method]
    handler[method]=function(self,...)
        if Anchor.Tag(self.object) then return false end
        return original(self,...)
    end
end
function P.Install()
    if P.installed then return end
    require "ISUI/ISInventoryPage"
    require "TimedActions/ISInventoryTransferAction"
    require "ISUI/LootWindow/Handlers/MannequinWearAll"
    require "ISUI/LootWindow/Handlers/MannequinSwitchOutfit"
    local originalValid=ISInventoryTransferAction.isValid
    function ISInventoryTransferAction:isValid(...)
        -- The NPC editor is the only clothing writer, including for administrators.
        if P.Locked(self.srcContainer) or P.Locked(self.destContainer) then return false end
        return originalValid(self,...)
    end
    local wear=ISLootWindowObjectControlHandler_MannequinWearAll
    local swap=ISLootWindowObjectControlHandler_MannequinSwitchOutfit
    for _,method in ipairs({"shouldBeVisible","perform","handleJoypadContextMenu"}) do
        guard(wear,method);guard(swap,method)
    end
    Events.OnRefreshInventoryWindowContainers.Add(P.FilterLoot)
    P.installed=true
end
return P
