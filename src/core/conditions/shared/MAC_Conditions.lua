-- Shared native conditions extracted from the existing activity engine.
-- No event listeners, progress storage, or reward ownership live here.
local Inventory=require "MewrenActivity/MAC_ActionInventory"
-- B42 replacements accepted alongside legacy IDs embedded in existing task rows.
local legacyItems={
    ["Base.TreeBranch"]="Base.TreeBranch2",
    ["Base.CannedCarrots"]="Base.CannedCarrots2",
    ["Base.MetalPipe"]="Base.Pipe",
}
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
        for _,candidate in ipairs(c.items) do
            if id==candidate or id==legacyItems[candidate] then accepted=true;break end
        end
    else
        accepted=c.category=="CANNED_FOOD" and cannedFood(item,id)
    end
    if not accepted then return false end
    for _,excluded in ipairs(c.excludeItems or {}) do if id==excluded then return false end end
    if c.itemRules and c.itemRules.requireFull then
        local ok,full=pcall(function()
            local max=item:getMaxUses()
            return max>0 and item:getCurrentUses()>=max
        end)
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
        local found=nil
        if MewrenGuild and type(MewrenGuild.playerFaction)=="function" then
            local okG,f=pcall(MewrenGuild.playerFaction,player)
            if okG and f then found=f end
        end
        if not found and Faction and Faction.getPlayerFaction then
            local okP,fP=pcall(Faction.getPlayerFaction,player)
            if okP and fP then
                found=fP
            else
                local uname=method(player,"getUsername")
                if uname then
                    local okU,fU=pcall(Faction.getPlayerFaction,uname)
                    if okU and fU then found=fU end
                end
            end
        end
        current=found and 1 or 0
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

-- Shared zombie predicates. No kill attribution, event subscriptions, payout,
-- or progress storage: the trading system remains the only kill authority.
-- Reuse the former campaign cache key so live zombie ModData stays compatible.
local SPECIAL_KEY = "MewrenActivityCampaignKillSpecialType"
local function zombieMethod(object, name)
    if not object or not object[name] then return nil end
    local ok, value = pcall(function() return object[name](object) end)
    if ok then return value end
end
function C.validSpecialType(value)
    return type(value)=="string" and value~="" and #value<=80
        and value:match("^[%w_.%-]+$")~=nil
end
function C.isBossType(value)
    if type(value)~="string" then return false end
    local name=value:lower()
    return name=="bosszombie" or name=="tank"
end
function C.isBossZombie(zombie)
    local md=zombieMethod(zombie,"getModData")
    if not md or md.ProjectALifeOwned==true then return false end
    local native=BossZombie and BossZombie.Internal
    if native and type(native.isBossZombie)=="function" then
        local ok,result=pcall(native.isBossZombie,zombie)
        -- Respect an explicit false from the Boss mod's recycled-object check.
        if ok and type(result)=="boolean" then return result end
    end
    local outfit
    if zombieMethod(zombie,"shouldDressInRandomOutfit")~=true then
        outfit=zombieMethod(zombie,"getOutfitName")
    end
    if type(outfit)=="string" and outfit~="" then
        return outfit=="BossZombie" or outfit:sub(1,11)=="BossZombie_"
    end
    if type(md.bossIs)=="boolean" then return md.bossIs end
    return md.bossZombie==true
end
-- Keep legacy callers working, without a second predicate implementation.
C.isBoss = C.isBossZombie
function C.specialType(zombie)
    local md=zombieMethod(zombie,"getModData")
    if not md or md.ProjectALifeOwned==true then return nil end
    if C.validSpecialType(md.WHZI_specialType) then return md.WHZI_specialType end
    if C.isBossZombie(zombie) then return "BossZombie" end
    -- A provider label is a compatibility fallback, NOT a Boss identity.
    if C.validSpecialType(md.WHZI_ExternalOwner) then return md.WHZI_ExternalOwner end
    return nil
end
function C.observeSpecialType(zombie,modData)
    local md=modData or zombieMethod(zombie,"getModData")
    local cached=md and md[SPECIAL_KEY]
    if C.validSpecialType(cached) and C.isBossType(cached) then return cached end
    local current=C.specialType(zombie)
    if C.validSpecialType(current) then
        if md then md[SPECIAL_KEY]=current end
        return current
    end
    return C.validSpecialType(cached) and cached or nil
end
function C.resetSpecialType(zombie)
    local md=zombieMethod(zombie,"getModData")
    if md then md[SPECIAL_KEY]=nil end
end
-- One shared reward category for market policy and future consumers.
-- WHZI_ExternalOwner is a provider/source label, not evidence of a special zombie.
-- The existing Boss type cache survives identity changes before death.
function C.killRewardCategory(zombie)
    local md=zombieMethod(zombie,"getModData")
    if not md or md.ProjectALifeOwned==true then return "ordinary" end
    if C.isBossType(md[SPECIAL_KEY]) or C.isBossType(md.WHZI_specialType)
        or C.isBossZombie(zombie) then
        return "boss"
    end
    if C.validSpecialType(md.WHZI_specialType) then return "special" end
    return "ordinary"
end
function C.matchesKillGoal(goal,specialType)
    if not goal then return false end
    if goal.type=="KILL_ZOMBIE" then
        return not (goal.excludeSpecial and specialType~=nil)
            and not (goal.excludeBoss and C.isBossType(specialType))
    elseif goal.type=="KILL_BOSS_ZOMBIE" then
        return C.isBossType(specialType)
    elseif goal.type=="KILL_SPECIAL_ZOMBIE" then
        if not specialType then return false end
        if goal.specialType~=nil then return specialType==goal.specialType end
        for _,value in ipairs(goal.specialTypes or {}) do
            if value==specialType then return true end
        end
    end
    return false
end
function C.validateSpecialFilter(goal,path,check)
    local forms=(goal.specialType~=nil and 1 or 0)+(goal.specialTypes~=nil and 1 or 0)
    check(forms==1,path,"exactly one of specialType/specialTypes required")
    if goal.specialType~=nil then
        check(C.validSpecialType(goal.specialType),path..".specialType","invalid special type")
        return
    end
    check(type(goal.specialTypes)=="table" and #goal.specialTypes>=1 and #goal.specialTypes<=16,
        path..".specialTypes","1..16 special types required")
    local seen={}
    for i,value in ipairs(goal.specialTypes) do
        check(C.validSpecialType(value) and not seen[value],path..".specialTypes["..i.."]",
            "invalid or duplicate special type")
        seen[value]=true
    end
end
return C
