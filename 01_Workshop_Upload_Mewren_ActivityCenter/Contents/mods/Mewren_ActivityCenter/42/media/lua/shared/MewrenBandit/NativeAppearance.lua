-- Plain data boundary around the game's SurvivorDesc/HumanVisual/ItemVisual APIs.
-- No player object, world spawn, item transfer or character-creation state transition.
local N=require "MewrenBandit/API"
local Clean=require "MewrenBandit/CleanAppearance"
local R={}
local stubble={"Base.M_Hair_Stubble","Base.M_Beard_Stubble","Base.F_Hair_Stubble"}
local function finite(v,lo,hi)
    return type(v)=="number" and v==v and v>=lo and v<=hi
end
local function integer(v,lo,hi)return finite(v,lo,hi) and v==math.floor(v)end
local function color(c)
    if type(c)~="table" or not finite(c.r,0,1) or not finite(c.g,0,1) or not finite(c.b,0,1) then return nil end
    return {r=c.r,g=c.g,b=c.b}
end
local function rgb(c)return {r=c:getRedFloat(),g=c:getGreenFloat(),b=c:getBlueFloat()}end
local function immutable(c)return ImmutableColor.new(c.r,c.g,c.b,1)end
local function contains(list,value)
    for i=0,list:size()-1 do if list:get(i)==value then return true end end
    return false
end
function R.Location(location)
    if not location then return nil end
    if type(location)=="string" then return location:gsub("^.*[:%.]","") end
    return location:getTranslationName()
end
function R.ItemLocation(item)
    return R.Location(item:getBodyLocation() or item:canBeEquipped())
end
function R.Read(desc)
    local hv=desc:getHumanVisual()
    local out={schema=2,female=desc:isFemale(),forename=desc:getForename() or "",surname=desc:getSurname() or "",
        skinIndex=hv:getSkinTextureIndex(),bodyHair=hv:getBodyHairIndex(),hairModel=hv:getHairModel() or "",
        beardModel=hv:getBeardModel() or "",hairColor=rgb(hv:getHairColor()),beardColor=rgb(hv:getBeardColor()),
        bodyVisuals={},items={},voice={prefix=desc:getVoicePrefix(),type=desc:getVoiceType(),pitch=desc:getVoicePitch()}}
    for _,id in ipairs(stubble) do if hv:hasBodyVisualFromItemType(id) then out.bodyVisuals[#out.bodyVisuals+1]=id end end
    local worn=desc:getWornItems()
    for i=0,worn:size()-1 do
        local row=worn:get(i);local item=row:getItem();local ci=item:getClothingItem();local v=item:getVisual()
        if ci and v then
            v:pickUninitializedValues(ci)
            out.items[#out.items+1]={item=item:getFullType(),location=R.Location(row:getLocation()),
                tint=rgb(v:getTint(ci)),hue=v:getHue(ci),baseTexture=v:getBaseTexture(),
                textureChoice=v:getTextureChoice(),decal=v:getDecal(ci) or ""}
        end
    end
    return out
end
-- Only catalog entries installed on this server may enter saved definitions.
function R.Validate(raw)
    if type(raw)~="table" or raw.schema~=2 or type(raw.female)~="boolean" then return nil end
    if not integer(raw.skinIndex,0,4) or (raw.bodyHair~=-1 and raw.bodyHair~=0) then return nil end
    if type(raw.hairModel)~="string" or not contains(getAllHairStyles(raw.female),raw.hairModel) then return nil end
    if type(raw.beardModel)~="string" or (raw.beardModel~="" and (raw.female or not contains(getAllBeardStyles(),raw.beardModel))) then return nil end
    local hair,beard=color(raw.hairColor),color(raw.beardColor)
    if not hair or not beard then return nil end
    local names={}
    for _,key in ipairs({"forename","surname"}) do
        local value=raw[key]
        if type(value)~="string" or #value>128 then return nil end
        names[key]=value=="" and "" or N.ValidName(value)
        if not names[key] then return nil end
    end
    local voice=raw.voice
    if type(voice)~="table" or type(voice.prefix)~="string" or #voice.prefix>80
        or not integer(voice.type,0,3) or not finite(voice.pitch,-100,100) then return nil end
    local validVoice=false;local styles=getAllVoiceStyles()
    for i=0,styles:size()-1 do
        local style=styles:get(i)
        if style:getPrefix()==voice.prefix and style:getVoiceType()==voice.type then validVoice=true;break end
    end
    if not validVoice then return nil end
    if type(raw.bodyVisuals)~="table" or #raw.bodyVisuals>3 or type(raw.items)~="table" or #raw.items>64 then return nil end
    local out={schema=2,female=raw.female,forename=names.forename,surname=names.surname,
        skinIndex=raw.skinIndex,bodyHair=raw.bodyHair,hairModel=raw.hairModel,beardModel=raw.beardModel,
        hairColor=hair,beardColor=beard,bodyVisuals={},items={},voice={prefix=voice.prefix,type=voice.type,pitch=voice.pitch}}
    local seen={}
    for _,id in ipairs(raw.bodyVisuals) do
        local valid=false
        for _,known in ipairs(stubble) do if id==known then valid=true end end
        if not valid or seen[id] or (raw.female and id~="Base.F_Hair_Stubble")
            or (not raw.female and id=="Base.F_Hair_Stubble") then return nil end
        seen[id]=true;out.bodyVisuals[#out.bodyVisuals+1]=id
    end
    seen={}
    for _,row in ipairs(raw.items) do
        if type(row)~="table" or type(row.item)~="string" or #row.item>160 or type(row.location)~="string" or #row.location>100 then return nil end
        local item=instanceItem(row.item)
        local ci=item and item:getClothingItem()
        if not ci or R.ItemLocation(item)~=row.location or seen[row.location] then return nil end
        if row.location=="Wound" or row.location=="ZedDmg" then return nil end
        local tint=color(row.tint)
        if not tint or not finite(row.hue,0,1) then return nil end
        if not integer(row.baseTexture,-1,math.max(0,ci:getBaseTextures():size()-1))
            or not integer(row.textureChoice,-1,math.max(0,ci:getTextureChoices():size()-1)) then return nil end
        if type(row.decal)~="string" or #row.decal>160 then return nil end
        if row.decal~="" and not contains(getAllDecalNamesForItem(item),row.decal) then return nil end
        seen[row.location]=true
        out.items[#out.items+1]={item=row.item,location=row.location,tint=tint,hue=row.hue,
            baseTexture=row.baseTexture,textureChoice=row.textureChoice,decal=row.decal}
    end
    return out
end
function R.WithLegacyClothes(previous,outfit)
    if not previous or previous.schema~=2 then return outfit end
    local desc=SurvivorFactory.CreateSurvivor();R.LoadDescriptor(desc,previous)
    desc:getWornItems():clear()
    for _,loc in ipairs(MCBanditCompatibility.GetBodyLocationsOrdered()) do
        local kind=outfit.clothing and outfit.clothing[loc]
        local item=kind and instanceItem(kind)
        if item and item:getClothingItem() then
            local tint=outfit.tint and outfit.tint[loc]
            if tint then
                local c=MCBanditUtils.dec2rgb(tint);item:getVisual():setTint(immutable(c))
            end
            desc:setWornItem(item:getBodyLocation() or item:canBeEquipped(),item)
        end
    end
    return R.Read(desc)
end
local function visual(item,row)
    local v=item:getVisual()
    v:setTint(immutable(row.tint));v:setHue(row.hue)
    v:setBaseTexture(row.baseTexture);v:setTextureChoice(row.textureChoice);v:setDecal(row.decal)
    v:removeBlood();v:removeDirt()
    return v
end
local function bodyVisual(hv,a)
    hv:setSkinTextureIndex(a.skinIndex);hv:setBodyHairIndex(a.bodyHair)
    hv:setHairModel(a.hairModel);hv:setBeardModel(a.beardModel)
    hv:setHairColor(immutable(a.hairColor));hv:setBeardColor(immutable(a.beardColor))
    hv:setNaturalHairColor(immutable(a.hairColor));hv:setNaturalBeardColor(immutable(a.beardColor))
    for _,id in ipairs(stubble) do hv:removeBodyVisualFromItemType(id) end
    for _,id in ipairs(a.bodyVisuals) do hv:addBodyVisualFromItemType(id) end
end
local function voice(desc,a)
    desc:setForename(a.forename);desc:setSurname(a.surname)
    desc:setVoicePrefix(a.voice.prefix);desc:setVoiceType(a.voice.type);desc:setVoicePitch(a.voice.pitch)
end
-- The vanilla editor owns an isolated descriptor. It is never the admin's descriptor.
function R.LoadDescriptor(desc,a)
    desc:setFemale(a.female)
    local hv=desc:getHumanVisual();hv:setSkinTextureName(nil);bodyVisual(hv,a);voice(desc,a)
    hv:removeBlood();hv:removeDirt()
    desc:getWornItems():clear()
    for _,row in ipairs(a.items) do
        local item=instanceItem(row.item)
        if item and item:getClothingItem() then
            visual(item,row)
            desc:setWornItem(item:getBodyLocation() or item:canBeEquipped(),item)
        end
    end
end
-- Finish the carrier's deferred vanilla outfit BEFORE installing our visuals.
-- Model creation/streaming must not replay its original Naked outfit afterwards.
-- Use the raw existing ID (including engine flags), never allocate a new identity.
function R.PrepareCarrier(body)
    local hv=body:getHumanVisual()
    if not hv then return false end
    if not body:isPersistentOutfitInit() then
        local id=body:getPersistentOutfitID()
        -- MP online-ID binding can arrive before the outfit ID. It already
        -- proves service ownership; still show the saved appearance meanwhile.
        if id and id~=0 then body:dressInPersistentOutfitID(id)
        else body:setPersistentOutfitID(id or 0,true) end
    end
    hv:setOutfit(nil)
    return true
end
local function sameColor(actual,expected)
    -- Network colors can be quantized to bytes.
    return actual and math.abs(actual:getRedFloat()-expected.r)<0.005
        and math.abs(actual:getGreenFloat()-expected.g)<0.005
        and math.abs(actual:getBlueFloat()-expected.b)<0.005
end
-- Inspect live data, not a saved "already applied" flag. A later vanilla packet
-- can replace clothing/hair without changing the server's appearance revision.
function R.Matches(body,a)
    if not body:isPersistentOutfitInit() or body:isFemale()~=a.female then return false end
    local hv=body:getHumanVisual()
    if not hv or hv:getSkinTexture()~=MCBandit.GetSkinTexture(a.female,a.skinIndex+1)
        or hv:getSkinTextureIndex()~=a.skinIndex or hv:getBodyHairIndex()~=a.bodyHair
        or (hv:getHairModel() or "")~=a.hairModel or (hv:getBeardModel() or "")~=a.beardModel
        or not sameColor(hv:getHairColor(),a.hairColor)
        or not sameColor(hv:getBeardColor(),a.beardColor) then return false end
    for _,id in ipairs(stubble) do
        local wanted=false
        for _,saved in ipairs(a.bodyVisuals) do if saved==id then wanted=true;break end end
        if hv:hasBodyVisualFromItemType(id)~=wanted then return false end
    end
    local visuals=body:getItemVisuals()
    if visuals:size()~=#a.items then return false end
    for i,row in ipairs(a.items) do
        local v=visuals:get(i-1)
        if v:getItemType()~=row.item then return false end
        local ci=v:getClothingItem()
        if not ci or not sameColor(v:getTint(ci),row.tint)
            or math.abs(v:getHue(ci)-row.hue)>0.005
            or (row.baseTexture>=0 and v:getBaseTexture()~=row.baseTexture)
            or (row.textureChoice>=0 and v:getTextureChoice()~=row.textureChoice)
            or (v:getDecal(ci) or "")~=row.decal then return false end
    end
    return true
end
-- Legacy appearances do not contain native hair/texture fields. Remember their
-- successfully applied live shape locally so later empty/replaced outfits heal.
function R.Stamp(body)
    local hv=body:getHumanVisual();if not hv then return nil end
    local visuals=body:getItemVisuals()
    local fields={tostring(body:isFemale()),hv:getSkinTexture() or "",
        hv:getHairModel() or "",hv:getBeardModel() or "",tostring(visuals:size())}
    for i=0,visuals:size()-1 do fields[#fields+1]=visuals:get(i):getItemType() or "" end
    return table.concat(fields,"\n")
end
-- Run only after the established Bandits bind. Keep its carrier, identity and health.
function R.Apply(body,a)
    -- Resolve all assets first. A temporarily unavailable item must not erase
    -- the current outfit or be recorded as a successful naked appearance.
    local prepared={}
    for _,row in ipairs(a.items) do
        local item=instanceItem(row.item)
        if not item or not item:getClothingItem() then return false,"clothing unavailable: "..row.item end
        local v=ItemVisual.new();v:copyFrom(visual(item,row));v:setInventoryItem(nil)
        prepared[#prepared+1]=v
    end
    if not R.PrepareCarrier(body) then return false,"carrier outfit not ready" end
    body:setFemaleEtc(a.female)
    local hv=body:getHumanVisual();bodyVisual(hv,a)
    hv:setSkinTextureName(MCBandit.GetSkinTexture(a.female,a.skinIndex+1))
    body:getWornItems():clear();local visuals=body:getItemVisuals();visuals:clear()
    -- WornItems in the vanilla descriptor are already in Human body-location order.
    for _,v in ipairs(prepared) do visuals:add(v) end
    voice(body:getDescriptor(),a)
    Clean.Apply(body,true)
    body:resetModel()
    body:resetModelNextFrame()
    return true
end
return R
