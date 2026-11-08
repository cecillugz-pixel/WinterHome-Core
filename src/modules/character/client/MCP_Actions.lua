require "ISUI/ISInventoryPaneContextMenu"
local MCP = require "MewrenCharacterPanel/MCP_Core"
local E = require "MewrenCharacterPanel/MCP_Equipment"
local A = {}
MCP.Actions = A
local extraLocations = {}

function A.draggedItem(value)
    if not value then return nil end
    if instanceof and instanceof(value,"InventoryItem") then return value end
    if type(value)=="table" then
        if value.items then return A.draggedItem(value.items[1]) end
        if value[1] then return A.draggedItem(value[1]) end
    end
    return nil
end

local function belongs(location,item,id,fullType)
    local routes=E.classify(location,item,fullType)
    for _,r in ipairs(routes) do if r.slot==id then return true end end
    return false
end

local function extraLocation(item,extra)
    local module=MCP.safe(function() return item:getModule() end,"Base")
    local fullType=extra:find(".",1,true) and extra or module.."."..extra
    if extraLocations[fullType]~=nil then return extraLocations[fullType] or nil,fullType end
    -- Template is never inserted into an inventory; cache only its location.
    local template=MCP.safe(function() return instanceItem(fullType) end)
    local location=template and E.itemLocation(template)
    extraLocations[fullType]=location or false
    return location,fullType
end

function A.findWearOption(item,id)
    if not item then return nil end
    local default=E.itemLocation(item)
    if E.isAppearanceOnly(default,item) then return nil end
    if default and belongs(default,item,id) then return {location=default} end
    local extras=MCP.safe(function() return item:getClothingItemExtra() end)
    if extras then
        for i=0,extras:size()-1 do
            local extra=extras:get(i)
            local location,fullType=extraLocation(item,extra)
            if location and belongs(location,item,id,fullType) then return {location=location,extra=extra} end
        end
    end
    return nil
end

function A.wear(item,id,player)
    if not getPlayer or player~=getPlayer() then return false,"ReadOnly" end
    if not item or not player then return false,"NoPlayer" end
    if E.isAppearanceOnly(E.itemLocation(item),item) then return false,"AppearanceOnly" end
    local playerNum=player:getPlayerNum()
    if id=="primary" or id=="secondary" then
        local twoHands=MCP.safe(function() return item:isRequiresEquippedBothHands() end,false)
        ISInventoryPaneContextMenu.equipWeapon(item,id=="primary" or twoHands,twoHands,playerNum)
    else
        local option=A.findWearOption(item,id)
        if not option then return false,"WrongSlot" end
        if player:isEquipped(item) and not option.extra then return true,"AlreadyEquipped" end
        if option.extra then
            ISInventoryPaneContextMenu.onClothingItemExtra(item,option.extra,player)
        else ISInventoryPaneContextMenu.onWearItems({item},playerNum) end
    end
    if MCP.invalidateEquipment then MCP.invalidateEquipment() end
    return true,"ActionQueued"
end

function A.unequip(item,player)
    if not getPlayer or player~=getPlayer() then return false end
    if not item or not player or not player:isEquipped(item) then return false end
    if E.isAppearanceOnly(E.itemLocation(item),item) then return false end
    -- One real item, one native queued action, even if two UI cells show it.
    ISInventoryPaneContextMenu.unequipItem(item,player:getPlayerNum())
    if MCP.invalidateEquipment then MCP.invalidateEquipment() end
    return true
end

function A.context(item,player,x,y)
    if not getPlayer or player~=getPlayer() then return nil end
    if not item or not player then return nil end
    if E.isAppearanceOnly(E.itemLocation(item),item) then return nil end
    local container=item:getContainer()
    if not container then return nil end
    local playerNum=player:getPlayerNum()
    local inventory=getPlayerInventory and getPlayerInventory(playerNum)
    local pane=inventory and inventory.inventoryPane
    -- Native inventory records include a representative followed by the real items.
    local stack={items={item,item},count=2,name=item:getName(),
        cat=item:getDisplayCategory() or item:getCategory(),
        weight=item:getUnequippedWeight(),invPanel=pane}
    return ISInventoryPaneContextMenu.createMenu(playerNum,container:isInCharacterInventory(player),{stack},x,y,pane)
end

return A
