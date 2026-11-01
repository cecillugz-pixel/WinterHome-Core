-- Shared native conditions extracted from the existing activity engine.
-- No event listeners, progress storage, or reward ownership live here.
local Inventory=require "MewrenActivity/MAC_ActionInventory"
MAC_Conditions=MAC_Conditions or {}
local C=MAC_Conditions
C.types={ONLINE=true,SAFEHOUSE_MEMBER=true,SAFEHOUSE_OWNER=true,FACTION_MEMBER=true,
    SURVIVAL_DAYS=true,ZOMBIE_KILLS=true,SKILL_LEVEL=true,HAS_TRAIT=true,
    PROFESSION=true,ITEM_COUNT=true,IN_AREA=true,CASINO_MEMBER_CARD=true,CASINO_AT_TABLE=true}
local function method(object,name)
    if not object then return nil end
    local ok,value=pcall(function()return object[name] and object[name](object)end)
    return ok and value or nil
end
local function cannedFood(item,id)
    -- Java script fields are not Lua table members. Use exposed methods.
    if method(item,"getStringItemType")=="CannedFood" then return true end
    local script=method(item,"getScriptItem")
    local recipe=method(script,"getOpeningRecipe")
    if recipe=="OpenCannedFood" or recipe=="Base.OpenCannedFood" then return true end
    -- Preserve the two concrete vanilla supplies issued by the current pack,
    -- including older/modded script definitions without the category methods.
    return id=="Base.TinnedBeans" or id=="Base.CannedCornedBeef"
end
function C.itemsMatch(c,item)
    local id=item:getFullType()
    local accepted=false
    if c.item then accepted=id==c.item
    elseif c.items then
        for _,candidate in ipairs(c.items) do if id==candidate then accepted=true;break end end
    else
        accepted=c.category=="CANNED_FOOD" and cannedFood(item,id)
    end
    if not accepted then return false end
    for _,excluded in ipairs(c.excludeItems or {}) do if id==excluded then return false end end
    if c.itemRules and c.itemRules.requireFull then
        local ok,full=pcall(function() return item:getCurrentUsesFloat()>=item:getMaxUses() end)
        if not ok or not full then return false end
    end
    return true
end
function C.native(c,player)
    if not C.types[c.type] then return nil end
    local numeric={SURVIVAL_DAYS=true,ZOMBIE_KILLS=true,SKILL_LEVEL=true,ITEM_COUNT=true}
    local current,target=0,numeric[c.type] and c.amount or 1
    local t=c.type
    if t=="CASINO_AT_TABLE" then
        local q=MewrenCasino and MewrenCasino.Quest
        current=q and q.atTable(player) and 1 or 0
    elseif t=="CASINO_MEMBER_CARD" then
        local casino=MewrenCasino;local accounts=casino and casino.Accounts
        current=accounts and accounts.card(player) and 1 or 0
    elseif t=="ONLINE" then current=1
    elseif t=="SAFEHOUSE_OWNER" or t=="SAFEHOUSE_MEMBER" then
        local houses=SafeHouse and SafeHouse.getSafehouseList and SafeHouse.getSafehouseList()
        if houses then for i=0,houses:size()-1 do
            local house=houses:get(i);local name=player:getUsername()
            if house:isOwner(name) or (t=="SAFEHOUSE_MEMBER" and house:playerAllowed(name)) then current=1;break end
        end end
    elseif t=="FACTION_MEMBER" then
        current=Faction and Faction.getPlayerFaction and Faction.getPlayerFaction(player:getUsername()) and 1 or 0
    elseif t=="SURVIVAL_DAYS" then current=math.floor(math.max(0,player:getHoursSurvived())/24)
    elseif t=="ZOMBIE_KILLS" then current=math.max(0,player:getZombieKills())
    elseif t=="SKILL_LEVEL" then local perk=Perks and Perks[c.id];current=perk and player:getPerkLevel(perk) or 0
    elseif t=="HAS_TRAIT" then current=player:HasTrait(c.id) and 1 or 0
    elseif t=="PROFESSION" then current=player:getDescriptor():getProfession()==c.id and 1 or 0
    elseif t=="ITEM_COUNT" then current=Inventory.countPlayer(player,function(item)return C.itemsMatch(c,item)end)
    elseif t=="IN_AREA" then
        local x,y,z=player:getX(),player:getY(),player:getZ()
        current=x>=c.x1 and x<=c.x2 and y>=c.y1 and y<=c.y2 and (c.z==nil or z==c.z) and 1 or 0
    end
    return math.min(current,target),target
end
return C
