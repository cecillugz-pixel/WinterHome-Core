-- Server-authoritative airdrop reward. One ordinary, player-pickable backpack,
-- deliberately placed like vanilla Place Item (not a furniture/vehicle container).
-- Existing bags are never reclaimed, moved or used to block a future drop.
if isClient and isClient() then return end
local C=require "WHWE_Config"
local A={}
local function log(msg) print("[MewrenWorldEvents/Airdrop] "..tostring(msg)) end

-- Same-event check only: stops a pending event from duplicating on chunk load
-- or after a server restart. Other events may reuse the identical tile.
function A.find(square, eventId)
    local objects=square and square.getWorldObjects and square:getWorldObjects()
    if not objects then return nil end
    for i=0,objects:size()-1 do
        local obj=objects:get(i)
        local item=obj and obj.getItem and obj:getItem()
        if item and item.getModData then
            local data=item:getModData()
            if data and data.WHWE_airdropEventId==eventId then return obj end
        end
    end
    return nil
end

-- A compact, order-independent snapshot of the actual contents. Item IDs
-- also detect swapping one instance for another of the same item type.
-- This runs only when a drop is placed and when the existing low-frequency
-- event scheduler checks the ONE active drop, never across world containers.
function A.contentsSignature(bag)
    local container=bag and bag.getItemContainer and bag:getItemContainer()
    local items=container and container.getItems and container:getItems()
    if not items or not items.size or not items.get then return nil end
    local rows={}
    for i=0,items:size()-1 do
        local item=items:get(i)
        if not item or not item.getFullType or not item.getID then return nil end
        local kind,id=item:getFullType(),item:getID()
        if kind==nil or id==nil then return nil end
        rows[#rows+1]=tostring(kind)..":"..tostring(id)
    end
    table.sort(rows)
    return table.concat(rows,"|")
end

-- Compatibility for a v0.2.9 event already active at update time: compare
-- the live bag against the event's original fixed loot plan once, then start
-- tracking the exact individual items. This avoids silently accepting a bag
-- that was looted before installing this version.
function A.matchesLoot(bag, expected)
    local container=bag and bag.getItemContainer and bag:getItemContainer()
    local items=container and container.getItems and container:getItems()
    if not items or not items.size or not items.get then return nil end
    local want,actual={},{}
    local total=0
    for _,row in ipairs(expected or {}) do
        if type(row.item)~="string" or type(row.count)~="number" then return nil end
        want[row.item]=(want[row.item] or 0)+row.count
        total=total+row.count
    end
    if total~=items:size() then return false end
    for i=0,items:size()-1 do
        local item=items:get(i)
        if not item or not item.getFullType then return nil end
        local kind=item:getFullType()
        if type(kind)~="string" then return nil end
        actual[kind]=(actual[kind] or 0)+1
    end
    for kind,count in pairs(want) do
        if actual[kind]~=count then return false end
    end
    return true
end

function A.spawn(event, square)
    if not square then return false,"square_unloaded" end
    local existing=A.find(square,event.id)
    if existing then
        local bag=existing:getItem()
        local data=bag and bag.getModData and bag:getModData()
        -- Do not take an already-looted world bag as the new baseline.
        return true, data and data.WHWE_airdropOriginalContents or nil
    end
    -- B42 Lua exposes the vanilla item constructor as instanceItem().
    -- The Java InventoryItemFactory class is NOT a guaranteed Lua global.
    if not instanceItem then return false,"native_instance_item_unavailable" end
    local bagId=event.bagItem or C.airdrop.bagItem or "Base.Bag_DuffelBag"
    local bag=instanceItem(bagId)
    if not bag then return false,"bag_item_not_found" end
    local contents=bag.getItemContainer and bag:getItemContainer()
    if not contents or not contents.AddItem then return false,"item_is_not_a_bag" end
    for _,row in ipairs(event.loot or {}) do
        for _=1,row.count do
            if not contents:AddItem(row.item) then
                log("invalid loot item "..tostring(row.item))
                return false,"loot_item_not_found"
            end
        end
    end
    local original=A.contentsSignature(bag)
    if original==nil then return false,"bag_contents_unavailable" end
    bag:getModData().WHWE_airdropOriginalContents=original
    bag:getModData().WHWE_airdropEventId=event.id
    bag:getModData().WHWE_airdropKind="airdrop"
    -- Vanilla ISDropWorldItemAction uses the same AddWorldInventoryItem API,
    -- then marks the created IsoWorldInventoryObject to ignore sandbox cleanup.
    local item=square:AddWorldInventoryItem(bag,0.5,0.5,0.0,false)
    if not item then return false,"world_placement_failed" end
    local world=item.getWorldItem and item:getWorldItem()
    if not world then return false,"world_object_unavailable" end
    -- A successful call must actually register the reward as a world object
    -- on the selected tile, rather than only creating a direction marker.
    if not A.find(square,event.id) then return false,"world_item_not_on_square" end
    world:setIgnoreRemoveSandbox(true)
    world:setExtendedPlacement(false)
    world:transmitCompleteItemToClients()
    log("placed pickable bag "..event.id.." ("..bagId..")")
    return true,original
end
return A
