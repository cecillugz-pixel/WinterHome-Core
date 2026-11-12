-- Primitive-only character snapshots. No inventory transfer or gameplay commands.
local D={MODULE="MewrenCharacterPanel",DATA_KEY="Mewren_CharacterProfiles_v1"}
function D.call(object,method,...)
    if not object or not object[method] then return nil end
    local ok,value=pcall(object[method],object,...)
    if ok then return value end
end
function D.validName(name)
    return type(name)=="string" and name~="" and #name<=128 and not name:find("[%c]")
end
function D.list(rows)
    return {size=function() return #rows end,get=function(_,i) return rows[i+1] end}
end
local function lastStand(visual)
    -- HumanVisual can serialize directly. ItemVisual body overlays may have no
    -- inventory item; getLastStandString dereferences that binding in B42.
    if visual.getInventoryItem and not D.call(visual,"getInventoryItem") then
        local fullType=D.call(visual,"getItemType")
        if not fullType or not instanceItem or not D.call(visual,"getScriptItem") then return nil end
        local ok,item=pcall(instanceItem,fullType)
        if not ok or not item then return nil end
        local copy=D.call(item,"getVisual")
        if not copy or copy==visual or not copy.copyFrom or not copy.setInventoryItem then return nil end
        if not pcall(copy.copyFrom,copy,visual) then return nil end
        -- Bind only the detached copy, never the player's original body visual.
        D.call(copy,"setInventoryItem",item)
        if not D.call(copy,"getInventoryItem") then return nil end
        return D.call(copy,"getLastStandString")
    end
    return D.call(visual,"getLastStandString")
end
local function visualData(visual)
    if not visual then return nil end
    local result={lastStand=lastStand(visual),parts={}}
    if BloodBodyPartType and BloodBodyPartType.FromIndex and BloodBodyPartType.MAX then
        local count=BloodBodyPartType.ToIndex(BloodBodyPartType.MAX)
        for i=0,count-1 do
            local part=BloodBodyPartType.FromIndex(i)
            result.parts[#result.parts+1]={index=i,blood=D.call(visual,"getBlood",part),
                dirt=D.call(visual,"getDirt",part),hole=D.call(visual,"getHole",part),
                basic=D.call(visual,"getBasicPatch",part),denim=D.call(visual,"getDenimPatch",part),
                leather=D.call(visual,"getLeatherPatch",part)}
        end
    end
    return result
end
function D.favouriteWeapon(player)
 local md=D.call(player,'getModData') or {};local best,count=nil,0
 for key,value in pairs(md) do
  local weapon=type(key)=='string' and key:match('^Fav:(.+)')
  if weapon and type(value)=='number' and value>count then best,count=weapon,value end
 end
 return best
end
function D.capture(player)
    local name=D.call(player,"getUsername")
    if not D.validName(name) then return nil end
    local descriptor=D.call(player,"getDescriptor")
    local stats=D.call(player,"getStats")
    local endurance=stats and CharacterStat and D.call(stats,"get",CharacterStat.ENDURANCE)
    local data={username=name,capturedAt=getTimestamp and getTimestamp() or 0,
        profession=tostring(D.call(descriptor,"getCharacterProfession") or ""),
        characterName=tostring(D.call(descriptor,'getForename') or '')..' '..tostring(D.call(descriptor,'getSurname') or ''),
        honor=WinterHomeProgress and WinterHomeProgress.publicHonor(player) or nil,
        favouriteWeapon=D.favouriteWeapon(player),
        bonuses=MewrenCharacterBonusServer and MewrenCharacterBonusServer.snapshot(player) or nil,
        female=D.call(player,"isFemale")==true,
        health=D.call(D.call(player,"getBodyDamage"),"getHealth"),endurance=endurance,
        hours=D.call(player,"getHoursSurvived"),kills=D.call(player,"getZombieKills"),
        weight=D.call(D.call(player,"getNutrition"),"getWeight"),
        carry=D.call(D.call(player,"getInventory"),"getCapacityWeight"),maxWeight=D.call(player,"getMaxWeight"),
        skills={},traits={},equipment={},bodyVisuals={}}
    local xp=D.call(player,"getXp")
    local perks=PerkFactory and PerkFactory.PerkList
    if perks then
        for i=0,perks:size()-1 do
            local perk=perks:get(i)
            if perk and perk:getParent() and perk:getParent()~=Perks.None then
                data.skills[tostring(D.call(perk,"getId") or perk)]={level=D.call(player,"getPerkLevel",perk) or 0,xp=D.call(xp,"getXP",perk) or 0,boost=D.call(xp,"getPerkBoost",D.call(perk,"getType") or perk) or 0,multiplier=D.call(xp,"getMultiplier",D.call(perk,"getType") or perk) or 0}
            end
        end
    end
    local known=D.call(D.call(player,"getCharacterTraits"),"getKnownTraits")
    if known then for i=0,known:size()-1 do data.traits[#data.traits+1]=tostring(known:get(i)) end end
    local worn=D.call(player,"getWornItems")
    if worn then
        for i=0,worn:size()-1 do
            local entry=worn:get(i);local item=entry:getItem()
            if item then data.equipment[#data.equipment+1]={location=tostring(entry:getLocation()),
                fullType=D.call(item,"getFullType"),name=D.call(item,"getName"),
                condition=D.call(item,"getCondition"),wetness=D.call(item,"getWetness"),
                visual=visualData(D.call(item,"getVisual"))} end
        end
    end
    local human=D.call(player,"getHumanVisual")
    data.human=visualData(human)
    local bodies=D.call(human,"getBodyVisuals")
    if bodies then for i=0,bodies:size()-1 do data.bodyVisuals[#data.bodyVisuals+1]=visualData(bodies:get(i)) end end
    local ok,faction=pcall(function() return Faction and Faction.getPlayerFaction(player) end)
    if ok and faction then data.guild=D.call(faction,"getName") end
    return data
end
function D.resolve(kind,id)
    if not id or id=="" then return nil end
    if kind and kind.get and ResourceLocation and ResourceLocation.of then
        local ok,value=pcall(function() return kind.get(ResourceLocation.of(id)) end)
        if ok and value then return value end
    end
    return id
end
local function applyParts(visual,data)
    if not visual or not data then return end
    for _,row in ipairs(data.parts or {}) do
        local part=BloodBodyPartType and BloodBodyPartType.FromIndex(row.index)
        if part then
            if row.blood then D.call(visual,"setBlood",part,row.blood) end
            if row.dirt then D.call(visual,"setDirt",part,row.dirt) end
            if row.hole and row.hole>0 then D.call(visual,"setHole",part) end
            if row.basic and row.basic>0 then D.call(visual,"setBasicPatch",part) end
            if row.denim and row.denim>0 then D.call(visual,"setDenimPatch",part) end
            if row.leather and row.leather>0 then D.call(visual,"setLeatherPatch",part) end
        end
    end
end
local function itemCopy(row)
    local item
    if row.visual and row.visual.lastStand and ItemVisual and ItemVisual.createLastStandItem then
        local ok,result=pcall(ItemVisual.createLastStandItem,row.visual.lastStand)
        if ok then item=result end
    end
    if not item and row.fullType then
        local ok,result=pcall(instanceItem,row.fullType)
        if ok then item=result end
    end
    if item then
        -- These are detached preview items; they never enter any inventory.
        if row.name then D.call(item,"setName",row.name) end
        if row.condition then D.call(item,"setCondition",row.condition) end
        if row.wetness then D.call(item,"setWetness",row.wetness) end
        applyParts(D.call(item,"getVisual"),row.visual)
    end
    return item
end
function D.preview(data)
    local traits={};for _,id in ipairs(data.traits or {}) do traits[#traits+1]=D.resolve(CharacterTrait,id) end
    local descriptor
    local ok,result=pcall(function()
        if not data.human or not data.human.lastStand then return nil end
        local desc=SurvivorDesc.new(false);desc:setFemale(data.female==true)
        local human=desc:getHumanVisual()
        if not human or not human.loadLastStandString then return nil end
        if human:loadLastStandString(data.human.lastStand)==false then return nil end
        applyParts(human,data.human)
        for _,body in ipairs(data.bodyVisuals or {}) do
            if body.lastStand and ItemVisual then
                local item=ItemVisual.createLastStandItem(body.lastStand)
                if item and item:getVisual() then human:getBodyVisuals():add(item:getVisual()) end
            end
        end
        return desc
    end)
    if ok then descriptor=result end
    local worn={}
    for _,row in ipairs(data.equipment or {}) do
        local item=itemCopy(row)
        if item then
            local location=D.resolve(ItemBodyLocation,row.location)
            worn[#worn+1]={getItem=function() return item end,getLocation=function() return location end}
            if descriptor then D.call(descriptor,"setWornItem",location,item) end
        end
    end
    local subject={_mcpProfile=data,previewDescriptor=descriptor}
    function subject:getUsername() return data.username end
    function subject:getPerkLevel(perk) local row=data.skills[tostring(D.call(perk,"getId") or perk)];return row and row.level or 0 end
    function subject:getXp() return {
 getXP=function(_,perk)local row=data.skills[tostring(D.call(perk,"getId") or perk)];return row and row.xp or 0 end,
 getPerkBoost=function(_,perk)local row=data.skills[tostring(D.call(perk,"getId") or perk)];return row and row.boost or 0 end,
 getMultiplier=function(_,perk)local row=data.skills[tostring(D.call(perk,"getId") or perk)];return row and row.multiplier or 0 end} end
    function subject:getDescriptor() return {getForename=function()return data.characterName or '' end,getSurname=function()return '' end,getCharacterProfession=function() return D.resolve(CharacterProfession,data.profession) end} end
    function subject:getCharacterTraits() return {getKnownTraits=function() return D.list(traits) end} end
    function subject:hasTrait() return true end
    function subject:getWornItems() return D.list(worn) end
    function subject:getStats() return {get=function() return data.endurance end} end
    function subject:getBodyDamage() return {getHealth=function() return data.health end} end
    function subject:getNutrition() return {getWeight=function() return data.weight end} end
    function subject:getInventory() return {getCapacityWeight=function() return data.carry end} end
    function subject:getMaxWeight() return data.maxWeight end
    function subject:getHoursSurvived() return data.hours end
    function subject:getZombieKills() return data.kills end
    return subject
end
return D
