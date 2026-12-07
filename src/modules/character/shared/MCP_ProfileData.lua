-- Primitive-only character snapshots. No inventory transfer or gameplay commands.
local D={MODULE="MewrenCharacterPanel",DATA_KEY="Mewren_CharacterProfiles_v1"}
local unpackArgs=unpack or table.unpack
function D.call(object,method,...)
    if not object then return nil end
    local args={...}
    local ok,value=pcall(function()
        local fn=object[method]
        if fn then return fn(object,unpackArgs(args)) end
    end)
    if ok then return value end
end
function D.validName(name)
    return type(name)=="string" and name~="" and #name<=128 and not name:find("[%c]")
end
function D.list(rows)
    return {size=function() return #rows end,get=function(_,i) return rows[i+1] end}
end
-- B42.22 removed the Last Stand string methods from HumanVisual/ItemVisual.
-- Persist primitives using the public getters/setters present in the game JAR.
local humanFields={"BodyHairIndex","SkinTextureIndex","HairModel","BeardModel","NonAttachedHair"}
local humanColors={"SkinColor","HairColor","BeardColor","NaturalHairColor","NaturalBeardColor"}
local itemFields={"ItemType","ClothingItemName","AlternateModelName","Hue","BaseTexture","TextureChoice"}
local function colorData(color)
    if not color then return nil end
    local r,g,b=D.call(color,"getRedFloat"),D.call(color,"getGreenFloat"),D.call(color,"getBlueFloat")
    if type(r)=="number" and type(g)=="number" and type(b)=="number" then return {r=r,g=g,b=b} end
end
local function visualData(visual,isHuman)
    if not visual then return nil end
    local result={schema=2,parts={},values={},colors={}}
    for _,field in ipairs(isHuman and humanFields or itemFields) do
        local value=D.call(visual,"get"..field)
        if type(value)=="number" or type(value)=="string" then result.values[field]=value end
    end
    if isHuman then
        result.values.SkinTextureName=D.call(visual,"getSkinTexture")
        for _,field in ipairs(humanColors) do result.colors[field]=colorData(D.call(visual,"get"..field)) end
        if type(result.values.SkinTextureIndex)~="number" or not result.colors.SkinColor then return nil end
    else
        result.colors.Tint=colorData(D.call(visual,"getTint"))
        local clothing=D.call(visual,"getClothingItem")
        if clothing then result.values.Decal=D.call(visual,"getDecal",clothing) end
    end
    if BloodBodyPartType and BloodBodyPartType.FromIndex and BloodBodyPartType.MAX then
        local count=BloodBodyPartType.ToIndex(BloodBodyPartType.MAX)
        for i=0,count-1 do
            local part=BloodBodyPartType.FromIndex(i)
            local blood=D.call(visual,"getBlood",part)
            local dirt=D.call(visual,"getDirt",part)
            local hole=D.call(visual,"getHole",part)
            local basic=D.call(visual,"getBasicPatch",part)
            local denim=D.call(visual,"getDenimPatch",part)
            local leather=D.call(visual,"getLeatherPatch",part)
            local row
            if type(blood)=="number" and blood>0 then row=row or {index=i}; row.blood=blood end
            if type(dirt)=="number" and dirt>0 then row=row or {index=i}; row.dirt=dirt end
            if type(hole)=="number" and hole>0 then row=row or {index=i}; row.hole=hole end
            if type(basic)=="number" and basic>0 then row=row or {index=i}; row.basic=basic end
            if type(denim)=="number" and denim>0 then row=row or {index=i}; row.denim=denim end
            if type(leather)=="number" and leather>0 then row=row or {index=i}; row.leather=leather end
            if row then result.parts[#result.parts+1]=row end
        end
    end
    return result
end
local partEffectFields={blood=true,dirt=true,hole=true,basic=true,denim=true,leather=true}
function D.compactVisual(visual)
    if type(visual)~="table" or visual.schema~=2 or type(visual.parts)~="table" then
        return 0,0,false
    end
    local src=visual.parts
    local n=#src
    if n==0 then return 0,0,false end
    -- Leave sparse/holey arrays or tables with extra non-array keys untouched.
    local totalKeys=0
    for k in pairs(src) do
        if type(k)~="number" or k<1 or k>n or math.floor(k)~=k then
            return 0,0,false
        end
        totalKeys=totalKeys+1
    end
    if totalKeys~=n then return 0,0,false end
    for i=1,n do
        local row=src[i]
        if type(row)~="table" or type(row.index)~="number" then
            return 0,0,false
        end
    end
    local out={}
    local removedRows,removedFields,changed=0,0,false
    for i=1,n do
        local row=src[i]
        local hasKeptValue=false
        local compact={index=row.index}
        for k,v in pairs(row) do
            if k~="index" then
                if partEffectFields[k] and type(v)=="number" and v==0 then
                    removedFields=removedFields+1
                    changed=true
                else
                    compact[k]=v
                    hasKeptValue=true
                end
            end
        end
        if hasKeptValue then
            out[#out+1]=compact
        else
            removedRows=removedRows+1
            changed=true
        end
    end
    if changed then visual.parts=out end
    return removedRows,removedFields,changed
end
function D.compactProfile(profile)
    if type(profile)~="table" then return 0,0,false end
    local removedRows,removedFields,changed=0,0,false
    local function apply(vis)
        local r,f,c=D.compactVisual(vis)
        removedRows=removedRows+r
        removedFields=removedFields+f
        if c then changed=true end
    end
    if type(profile.human)=="table" then apply(profile.human) end
    if type(profile.equipment)=="table" then
        for _,entry in ipairs(profile.equipment) do
            if type(entry)=="table" then apply(entry.visual) end
        end
    end
    if type(profile.bodyVisuals)=="table" then
        for _,body in ipairs(profile.bodyVisuals) do
            apply(body)
        end
    end
    return removedRows,removedFields,changed
end
-- Read the native attached collection only; never scan inventory or infer slots.
-- nil means unavailable (including historical profiles), {} means known empty.
function D.attachedWeapons(player)
    local attached=D.call(player,"getAttachedItems")
    local count=D.call(attached,"size")
    if type(count)~="number" then return nil end
    local out,seen={},{}
    for i=0,count-1 do
        local item=D.call(attached,"getItemByIndex",i)
        if item and not seen[item] and instanceof(item,"HandWeapon") then
            seen[item]=true
            out[#out+1]=item
        end
    end
    return out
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
    local data={username=name,appearanceSchema=2,capturedAt=getTimestamp and getTimestamp() or 0,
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
    local weapons=D.attachedWeapons(player)
    if weapons then
        data.weapons={}
        for _,item in ipairs(weapons) do
            local fullType=D.call(item,"getFullType")
            if type(fullType)=="string" then
                data.weapons[#data.weapons+1]={fullType=fullType,name=D.call(item,"getName"),
                    condition=D.call(item,"getCondition")}
            end
        end
    end
    local human=D.call(player,"getHumanVisual")
    data.human=visualData(human,true)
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
            if row.blood~=nil and (type(row.blood)~="number" or row.blood>0) then D.call(visual,"setBlood",part,row.blood) end
            if row.dirt~=nil and (type(row.dirt)~="number" or row.dirt>0) then D.call(visual,"setDirt",part,row.dirt) end
            if type(row.hole)=="number" and row.hole>0 then D.call(visual,"setHole",part) end
            if type(row.basic)=="number" and row.basic>0 then D.call(visual,"setBasicPatch",part) end
            if type(row.denim)=="number" and row.denim>0 then D.call(visual,"setDenimPatch",part) end
            if type(row.leather)=="number" and row.leather>0 then D.call(visual,"setLeatherPatch",part) end
        end
    end
end
local function applyVisual(visual,data,isHuman)
    if not visual or not data or data.schema~=2 then return false end
    local values=data.values or {}
    if isHuman and (type(values.SkinTextureIndex)~="number" or not (data.colors and data.colors.SkinColor)) then
        return false
    end
    for _,field in ipairs(isHuman and humanFields or itemFields) do
        if values[field]~=nil then visual["set"..field](visual,values[field]) end
    end
    if isHuman and values.SkinTextureName then visual:setSkinTextureName(values.SkinTextureName) end
    if not isHuman and values.Decal then visual:setDecal(values.Decal) end
    for _,field in ipairs(isHuman and humanColors or {"Tint"}) do
        local color=data.colors and data.colors[field]
        if color then visual["set"..field](visual,ImmutableColor.new(color.r,color.g,color.b)) end
    end
    applyParts(visual,data)
    return true
end
local function itemCopy(row)
    local item
    if row.fullType then
        local ok,result=pcall(instanceItem,row.fullType)
        if ok then item=result end
    end
    if item then
        -- These are detached preview items; they never enter any inventory.
        if row.name then D.call(item,"setName",row.name) end
        if row.condition then D.call(item,"setCondition",row.condition) end
        if row.wetness then D.call(item,"setWetness",row.wetness) end
        local ok=pcall(applyVisual,D.call(item,"getVisual"),row.visual,false)
        if not ok then return nil end
    end
    return item
end
function D.preview(data)
    local traits={};for _,id in ipairs(data.traits or {}) do traits[#traits+1]=D.resolve(CharacterTrait,id) end
    local descriptor,previewError
    local ok,result=pcall(function()
        if not data.human or data.human.schema~=2 then
            previewError=data.appearanceSchema==2 and "server_human_visual_unavailable" or "historical_snapshot_without_b42_appearance"
            return nil
        end
        local desc=SurvivorDesc.new(false);desc:setFemale(data.female==true)
        local human=desc:getHumanVisual()
        assert(applyVisual(human,data.human,true),"appearance data could not be applied")
        for _,body in ipairs(data.bodyVisuals or {}) do
            if body.schema==2 then
                local visual=ItemVisual.new()
                applyVisual(visual,body,false)
                human:getBodyVisuals():add(visual)
            end
        end
        return desc
    end)
    if ok then descriptor=result else previewError=tostring(result) end
    local worn={}
    for _,row in ipairs(data.equipment or {}) do
        local item=itemCopy(row)
        if item then
            local location=D.resolve(ItemBodyLocation,row.location)
            worn[#worn+1]={getItem=function() return item end,getLocation=function() return location end}
            if descriptor then
                local wornOK,wornError=pcall(descriptor.setWornItem,descriptor,location,item)
                if not wornOK then descriptor=nil;previewError=tostring(wornError) end
            end
        end
    end
    local weapons
    if type(data.weapons)=="table" then
        weapons={}
        for _,row in ipairs(data.weapons) do
            local item=itemCopy(row)
            if item then weapons[#weapons+1]=item end
        end
    end
    local subject={_mcpProfile=data,previewDescriptor=descriptor,previewError=previewError}
    function subject:getAttachedItems()
        if not weapons then return nil end
        return {size=function() return #weapons end,getItemByIndex=function(_,i) return weapons[i+1] end}
    end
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
