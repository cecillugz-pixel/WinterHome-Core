-- v0.5.4: one inventory enumeration contract for tasks and every activity type.
-- Includes the player's main inventory and nested bags, including bags worn on the
-- body; never offers an equipped item itself as a counted/consumable candidate.
-- Walking a worn bag is important: its contents are NOT themselves equipped.
MAC_ActionInventory=MAC_ActionInventory or {}
local I=MAC_ActionInventory

-- Iterative depth-first traversal avoids an arbitrary bag-nesting depth cutoff
-- and Java/Lua recursion overflow.  Track seen containers to avoid modded cycles.
local function scan(container,accept,visit)
    if not container then return end
    local seen={}
    local stack={}
    local function enter(node)
        if not node or seen[node] then return end
        seen[node]=true
        local items=node:getItems()
        if items then stack[#stack+1]={container=node,items=items,index=0} end
    end
    enter(container)
    while #stack>0 do
        local frame=stack[#stack]
        if frame.index>=frame.items:size() then
            stack[#stack]=nil
        else
            local item=frame.items:get(frame.index)
            frame.index=frame.index+1
            if item then
                local equipped=item.isEquipped and item:isEquipped() or false
                if not equipped and accept(item) and visit(item,frame.container) then return true end
                -- All inventory-bearing items are traversed, INCLUDING worn bags
                -- and containers matching a turn-in item ID. Containers themselves
                -- are never double counted because each item is visited once.
                local child
                if item.getInventory then
                    local ok,value=pcall(function() return item:getInventory() end)
                    if ok then child=value end
                end
                if child and child~=frame.container then enter(child) end
            end
        end
    end
    return false
end

function I.collect(container,accept,opts)
    assert(type(accept)=="function","item predicate required")
    local limit=opts and opts.limit or math.huge
    local result={}
    if limit<=0 then return result end
    scan(container,accept,function(item,owner)
        result[#result+1]={item=item,container=owner,id=item:getFullType()}
        return #result>=limit
    end)
    return result
end
function I.count(container,accept)
    local amount=0
    scan(container,accept,function()amount=amount+1;return false end)
    return amount
end
function I.collectPlayer(player,accept,opts)
    return I.collect(player and player:getInventory(),accept,opts)
end
function I.countPlayer(player,accept)
    return I.count(player and player:getInventory(),accept)
end
-- Assign each condition slot to a different physical item, including when a
-- broad early slot has to give its item to a later more specific requirement.
-- Returns source-container entries so callers can remove and rollback safely.
function I.assign(player,slots,matches)
    if #slots==0 then return {} end
    local candidates=I.collectPlayer(player,function()return true end)
    local owner,assignment={},{}
    local function match(slot,seen)
        for _,entry in ipairs(candidates) do
            local item=entry.item
            if not seen[item] and matches(slots[slot],item) then
                seen[item]=true
                local previous=owner[item]
                if not previous or match(previous,seen) then
                    owner[item]=slot
                    assignment[slot]=entry
                    return true
                end
            end
        end
        return false
    end
    for slot=1,#slots do if not match(slot,{}) then return nil end end
    local selected={}
    for slot=1,#slots do selected[#selected+1]=assignment[slot] end
    return selected
end
-- One removal implementation for task deliveries. prepare durably reserves
-- item IDs before mutation; commit durably records progress after removal.
function I.consume(selected,prepare,commit)
    local removed={}
    local ok,err=pcall(function()
        prepare()
        for _,entry in ipairs(selected) do
            local item,container=entry.item,entry.container
            assert(item:getContainer()==container and not item:isEquipped(),"inventory changed")
            container:Remove(item)
            local present=false;local contents=container:getItems()
            for i=0,contents:size()-1 do if contents:get(i)==item then present=true;break end end
            assert(not present,"item removal failed")
            removed[#removed+1]=entry
            if sendRemoveItemFromContainer then sendRemoveItemFromContainer(container,item) end
        end
    end)
    if not ok then
        for _,entry in ipairs(removed) do pcall(function()
            entry.container:AddItem(entry.item)
            if sendAddItemToContainer then sendAddItemToContainer(entry.container,entry.item) end
        end) end
        return false,tostring(err)
    end
    -- A commit failure must not restore inventory after its saved progress might
    -- already be durable. Its reservation remains available for manual recovery.
    local saved,why=pcall(commit)
    return saved,saved and nil or tostring(why)
end
return I
