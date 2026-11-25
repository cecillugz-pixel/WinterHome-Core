-- Independent equipment data model. UI widgets never own or clone inventory items.
local MCP = require "MewrenCharacterPanel/MCP_Core"
local ClothingRules = require "MewrenCharacterPanel/MCP_ClothingRules"
local D = require "MewrenCharacterPanel/MCP_ProfileData"
local E = {}
MCP.Equipment = E
E.definitions, E.byId = {}, {}
E.customLocations, E.classifiers = {}, {}
local routesByObject, routesByName = {}, {}

local function compact(value)
    return tostring(value or ""):lower():gsub("[^%w]", "")
end

function E.locationKey(location)
    return tostring(location or "")
end

local function define(id, cn, en, row, side, parent)
    local d = {id=id, cn=cn, en=en, row=row, side=side, parent=parent, key="Slot_"..id}
    E.definitions[#E.definitions+1], E.byId[id] = d, d
end

local rows = {
    {"head",getText("IGUI_WinterHome0844_ae549a2e68a7"),"Head","face",getText("IGUI_WinterHome0844_68f587e764b7"),"Face"},
    {"neck",getText("IGUI_WinterHome0844_16a569a44d76"),"Neck","necklace",getText("IGUI_WinterHome0844_f0286578ebbd"),"Necklace"},
    {"shoulder_l",getText("IGUI_WinterHome0844_97516055bb41"),"L shoulder","shoulder_r",getText("IGUI_WinterHome0844_5238c795e0e2"),"R shoulder"},
    {"torso",getText("IGUI_WinterHome0844_fd6709d36e51"),"Upper body","vest",getText("IGUI_WinterHome0844_23cc45d3c75d"),"Body armour"},
    {"upperarm_l",getText("IGUI_WinterHome0844_dc3062b3dd76"),"L upper arm","upperarm_r",getText("IGUI_WinterHome0844_dc3062b3dd76"),"R upper arm"},
    {"forearm_l",getText("IGUI_WinterHome0844_195bcc3f275d"),"L lower arm","forearm_r",getText("IGUI_WinterHome0844_195bcc3f275d"),"R lower arm"},
    {"glove_l",getText("IGUI_WinterHome0844_dd393f376304"),"L hand","glove_r",getText("IGUI_WinterHome0844_f4fdd40c6b4c"),"R hand"},
    {"waist",getText("IGUI_WinterHome0844_aedfa0e452cb"),"Waist","back",getText("IGUI_WinterHome0844_1ffb4b1f3d2c"),"Back equipment"},
    {"pants",getText("IGUI_WinterHome0844_baf1039ba4cb"),"Lower body","underwear",getText("IGUI_WinterHome0844_79192c9007e4"),"Base layers"},
    {"thigh_l",getText("IGUI_WinterHome0844_c71861762dca"),"L thigh","thigh_r",getText("IGUI_WinterHome0844_c71861762dca"),"R thigh"},
    {"shin_l",getText("IGUI_WinterHome0844_e097251fbf73"),"L lower leg","shin_r",getText("IGUI_WinterHome0844_e097251fbf73"),"R lower leg"},
    {"shoes",getText("IGUI_WinterHome0844_1b654b4bfd61"),"Footwear","socks",getText("IGUI_WinterHome0844_473a59e4ff6b"),"Socks"},
}
for row, pair in ipairs(rows) do
    define(pair[1],pair[2],pair[3],row,"left")
    define(pair[4],pair[5],pair[6],row,"right")
end
-- Detail IDs remain independently addressable for future upgrades and adapters.
-- Only the 24 roots above create visible main cells.
define("elbow_l",getText("IGUI_WinterHome0844_af92092e69a1"),"L elbow",6,"left","forearm_l")
define("elbow_r",getText("IGUI_WinterHome0844_2ceaa7ca534c"),"R elbow",6,"right","forearm_r")
define("knee_l",getText("IGUI_WinterHome0844_14c8bad1e6a6"),"L knee",11,"left","shin_l")
define("knee_r",getText("IGUI_WinterHome0844_a74538f33f9c"),"R knee",11,"right","shin_r")
define("thermal",getText("IGUI_WinterHome0844_7ff77acbc85d"),"Thermal layer",9,"right","underwear")
define("shorts",getText("IGUI_WinterHome0844_c9534e65fd9b"),"Shorts",9,"left","pants")
define("skirt",getText("IGUI_WinterHome0844_08986602cfe8"),"Skirts",9,"left","pants")
define("suit",getText("IGUI_WinterHome0844_84bfd916a639"),"Full outfits",4,"left","torso")
define("wrist_l",getText("IGUI_WinterHome0844_00da7cbe13ff"),"L wrist",7,"left","glove_l")
define("ring_l1",getText("IGUI_WinterHome0844_ae465e4bbbf9"),"L middle finger",7,"left","glove_l")
define("ring_l2",getText("IGUI_WinterHome0844_803bce928f68"),"L ring finger",7,"left","glove_l")
define("wrist_r",getText("IGUI_WinterHome0844_8bde89d9cfa1"),"R wrist",7,"right","glove_r")
define("ring_r1",getText("IGUI_WinterHome0844_f2dd76c1fbd1"),"R middle finger",7,"right","glove_r")
define("ring_r2",getText("IGUI_WinterHome0844_2e63d5989b69"),"R ring finger",7,"right","glove_r")
define("head_extra",getText("IGUI_WinterHome0844_d9bb030720d3"),"Ear accessories",1,"left","head")
define("face_extra",getText("IGUI_WinterHome0844_a1795306879c"),"Face accessories",1,"right","face")

local function route(slot, priority)
    return {slot=slot, priority=priority or 50}
end
local function native(fields, slots, priority)
    for field in fields:gmatch("%S+") do
        local rs = {}
        for slot in slots:gmatch("%S+") do rs[#rs+1] = route(slot,priority) end
        routesByName[compact(field)] = rs
        local obj = ItemBodyLocation and ItemBodyLocation[field]
        if obj then routesByObject[obj], routesByName[compact(tostring(obj))] = rs, rs end
    end
end

native("HAT FULL_HAT","head",10)
native("MASK MASK_EYES MASK_FULL SCBA SCBANOTANK","face",10)
native("EYES LEFT_EYE RIGHT_EYE","face",30)
native("EARS EAR_TOP","head_extra")
native("NOSE","face_extra")
native("NECK NECK_TEXTURE SCARF GORGET","neck")
native("NECKLACE NECKLACE_LONG","necklace")
native("SHOULDERPAD_LEFT","shoulder_l")
native("SHOULDERPAD_RIGHT","shoulder_r")
native("SPORT_SHOULDERPAD SPORT_SHOULDERPAD_ON_TOP","shoulder_l shoulder_r")
native("CUIRASS TORSO_EXTRA_VEST_BULLET","vest",10)
native("TORSO_EXTRA_VEST TORSO_EXTRA WEBBING AMMO_STRAP","vest",30)
native("VEST_TEXTURE","vest",40)
native("JACKET JACKET_DOWN JACKET_BULKY JACKET_HAT JACKET_HAT_BULKY JACKET_SUIT FULL_TOP","torso",10)
native("SWEATER SWEATER_HAT JERSEY","torso",30)
native("SHIRT SHORT_SLEEVE_SHIRT","torso",40)
native("TSHIRT TANK_TOP TORSO1 UNDERWEAR_TOP","torso",60)
native("LEFT_ARM","upperarm_l")
native("RIGHT_ARM","upperarm_r")
native("ELBOW_LEFT","elbow_l")
native("ELBOW_RIGHT","elbow_r")
native("FORE_ARM_LEFT","forearm_l")
native("FORE_ARM_RIGHT","forearm_r")
native("HANDS","glove_l glove_r",10)
native("HANDS_LEFT","glove_l",20)
native("HANDS_RIGHT","glove_r",20)
native("LEFT_WRIST","wrist_l")
native("RIGHT_WRIST","wrist_r")
native("LEFT_MIDDLE_FINGER","ring_l1")
native("LEFT_RING_FINGER","ring_l2")
native("RIGHT_MIDDLE_FINGER","ring_r1")
native("RIGHT_RING_FINGER","ring_r2")
native("BELT BELT_EXTRA FANNY_PACK_FRONT FANNY_PACK_BACK SHOULDER_HOLSTER ANKLE_HOLSTER","waist")
native("BACK SATCHEL","back")
native("UNDERWEAR UNDERWEAR_BOTTOM UNDERWEAR_EXTRA1 UNDERWEAR_EXTRA2","underwear")
native("LEGS1","thermal")
native("SHORTS_SHORT SHORT_PANTS","shorts")
native("PANTS PANTS_SKINNY","pants")
native("SKIRT LONG_SKIRT","skirt")
native("PANTS_EXTRA TORSO1LEGS1 DRESS LONG_DRESS BODY_COSTUME FULL_SUIT BOILERSUIT FULL_SUIT_HEAD FULL_SUIT_HEAD_SCBA FULL_ROBE BATH_ROBE","suit")
native("THIGH_LEFT","thigh_l")
native("THIGH_RIGHT","thigh_r")
native("KNEE_LEFT","knee_l")
native("KNEE_RIGHT","knee_r")
native("CALF_LEFT CALF_LEFT_TEXTURE GAITER_LEFT","shin_l")
native("CALF_RIGHT CALF_RIGHT_TEXTURE GAITER_RIGHT","shin_r")
native("SOCKS","socks")
native("SHOES","shoes")
-- Known unusual worn equipment still has a reachable place.
native("BELLY_BUTTON","waist")
native("TAIL","back")
native("CODPIECE","underwear")
native("LEGS5","pants")
native("BANDAGE WOUND ZED_DMG","torso",100)

-- Makeup uses engine worn locations to render appearance, but is not equipment.
-- Keep the actual worn items (and profile previews) intact; exclude only the
-- equipment presentation and its actions. Do not infer this from missing icons.
local appearanceObjects, appearanceNames = {}, {}
for field in ("MAKE_UP_FULL_FACE MAKE_UP_EYES MAKE_UP_EYES_SHADOW MAKE_UP_LIPS"):gmatch("%S+") do
    appearanceNames[compact(field)] = true
    local obj = ItemBodyLocation and ItemBodyLocation[field]
    if obj then
        appearanceObjects[obj] = true
        appearanceNames[compact(tostring(obj))] = true
    end
end

function E.isAppearanceOnly(location, item, fullTypeOverride)
    if location and appearanceObjects[location] then return true end
    local key = tostring(location or "")
    if appearanceNames[compact(key)] then return true end
    if not key:find(":",1,true) or key:lower():sub(1,5)=="base:" then
        local name = key:match("^[^:]+:(.*)$") or key
        if appearanceNames[compact(name)] then return true end
    end
    local fullType = fullTypeOverride
    if not fullType and item and item.getFullType then fullType = item:getFullType() end
    return type(fullType)=="string" and fullType:lower():match("^base%.makeup_")~=nil
end

function E.label(id)
    local d = E.byId[id]
    return d and MCP.text(d.key,d.cn) or tostring(id)
end

-- Public extension API; accepts ItemBodyLocation objects or exact location strings.
function E.registerLocation(location, slotIds, priority)
    assert(location ~= nil, "location is required")
    if type(slotIds)=="string" then slotIds={slotIds} end
    assert(type(slotIds)=="table" and #slotIds>0, "slotIds must be a non-empty array")
    local rs={}
    for _,id in ipairs(slotIds) do
        assert(E.byId[id], "Unknown character-panel slot: "..tostring(id))
        rs[#rs+1]=route(id,priority)
    end
    E.customLocations[location], E.customLocations[tostring(location)] = rs, rs
    if MCP.invalidateEquipment then MCP.invalidateEquipment() end
end

function E.registerClassifier(id, callback)
    assert(type(callback)=="function", "classifier must be a function")
    for _,d in ipairs(E.classifiers) do
        if d.id==id then
            d.callback=callback
            if MCP.invalidateEquipment then MCP.invalidateEquipment() end
            return
        end
    end
    E.classifiers[#E.classifiers+1]={id=id,callback=callback}
    if MCP.invalidateEquipment then MCP.invalidateEquipment() end
end

local function validRoutes(value)
    if type(value)=="string" then value={value} end
    if type(value)~="table" then return nil end
    local result={}
    for _,v in ipairs(value) do
        local id=type(v)=="table" and v.slot or v
        if E.byId[id] then result[#result+1]=route(id,type(v)=="table" and v.priority or nil) end
    end
    return #result>0 and result or nil
end

function E.classify(location, item, fullTypeOverride)
    if E.isAppearanceOnly(location,item,fullTypeOverride) then return {},false end
    local exact=E.customLocations[location] or E.customLocations[tostring(location)]
    if exact then return exact,false end
    for _,d in ipairs(E.classifiers) do
        local ok,value=pcall(d.callback,location,item)
        if ok then
            local result=validRoutes(value)
            if result then return result,false end
        else MCP.warnOnce("classifier:"..tostring(d.id),value) end
    end
    local fullType=fullTypeOverride or (item and MCP.safe(function() return item:getFullType() end))
    local slots,priority=ClothingRules.classify(location,fullType)
    if slots then
        local result={}
        for _,id in ipairs(slots) do result[#result+1]=route(id,priority) end
        return result,false
    end
    exact=routesByObject[location]
    if exact then return exact,false end
    local key=tostring(location or "")
    -- Legacy string IDs and the vanilla namespace are equivalent; custom namespaces
    -- are never silently mistaken for vanilla even when their final names match.
    if not key:find(":",1,true) or key:lower():sub(1,5)=="base:" then
        local localName=key:match("^[^:]+:(.*)$") or key
        exact=routesByName[compact(localName)] or routesByName[compact(key)]
        if exact then return exact,false end
    end
    -- Unrecognised worn locations remain inside the body-area system. Coverage
    -- can place an item without requiring its mod's private location names.
    -- getCoveredParts belongs to Clothing, not every InventoryItem. Kahlua logs
    -- calls to absent methods even when pcall catches them, so check first.
    local parts
    if item and item.getCoveredParts then
        parts = item:getCoveredParts()
    elseif item and item.getBloodClothingType and BloodClothingType and BloodClothingType.getCoveredParts then
        local bloodTypes = item:getBloodClothingType()
        if bloodTypes then parts = BloodClothingType.getCoveredParts(bloodTypes) end
    end
    if parts then
        local present={}
        for i=0,parts:size()-1 do present[compact(parts:get(i))]=true end
        local candidates={
            {"torso_upper","torso_lower","torso"}, {"head",getText("IGUI_WinterHomeIdentity_ae549a2e68a7"),"head"}, {"neck",getText("IGUI_WinterHomeIdentity_16a569a44d76"),"neck"},
            {"hand_l","hand_r","glove"}, {"upperarm_l",getText("IGUI_WinterHomeIdentity_dc3062b3dd76"),"upperarm"},
            {"forearm_l",getText("IGUI_WinterHomeIdentity_195bcc3f275d"),"forearm"}, {"upperleg_l","upperleg_r","thigh"},
            {"lowerleg_l","lowerleg_r","shin"}, {"foot_l","foot_r","shoes"},
        }
        for _,group in ipairs(candidates) do
            local left,right=present[compact(group[1])],present[compact(group[2])]
            if left or right then
                if group[3]=="torso" or group[3]=="head" or group[3]=="neck" or group[3]=="shoes" then
                    return {route(group[3],90)},false
                end
                local out={}
                if left then out[#out+1]=route(group[3].."_l",90) end
                if right then out[#out+1]=route(group[3].."_r",90) end
                return out,false
            end
        end
    end
    return {route("torso",100)},true
end

function E.itemLocation(item)
    local location=MCP.safe(function() return item:getBodyLocation() end)
    if not location or tostring(location)=="" then
        location=MCP.safe(function() return item:canBeEquipped() end)
    end
    return location
end

function E.scan(player)
    local result={bySlot={},records={},byItem={},wornCount=0,unknownCount=0,signatureParts={"p:"..tostring(player)}}
    for _,d in ipairs(E.definitions) do result.bySlot[d.id]={} end
    local function record(item,location,kind)
        if not item or E.isAppearanceOnly(location,item) then return nil end
        local r=result.byItem[item]
        if not r then
            r={item=item,location=location,kind=kind,name=MCP.safe(function() return item:getName() end,"?"),slots={}}
            result.byItem[item]=r;result.records[#result.records+1]=r
        end
        return r
    end
    local function add(r,id,priority)
        if not r or r.slots[id] then return end
        r.slots[id]=true
        result.bySlot[id][#result.bySlot[id]+1]={record=r,item=r.item,priority=priority or 50}
    end
    local worn=player and player:getWornItems()
    if worn then
        for i=0,worn:size()-1 do
            local w=worn:get(i)
            local item,location=w:getItem(),w:getLocation()
            if item then result.signatureParts[#result.signatureParts+1]="w:"..tostring(item)..":"..tostring(location) end
            local r=record(item,location,"worn")
            if r then
                if not r.isWorn then r.isWorn=true;result.wornCount=result.wornCount+1 end
                local routes,unknown=E.classify(location,item)
                if unknown and not r.unknown then r.unknown=true;result.unknownCount=result.unknownCount+1 end
                for _,rs in ipairs(routes) do add(r,rs.slot,rs.priority) end
            end
        end
    end
    for _,entries in pairs(result.bySlot) do
        table.sort(entries,function(a,b)
            if a.priority~=b.priority then return a.priority<b.priority end
            if a.record.name~=b.record.name then return a.record.name<b.record.name end
            return tostring(a.item)<tostring(b.item)
        end)
    end
    result.weapons=D.attachedWeapons(player)
    local weaponParts={}
    for _,item in ipairs(result.weapons or {}) do weaponParts[#weaponParts+1]=tostring(item) end
    result.weaponSignature=result.weapons and table.concat(weaponParts,"|") or nil
    result.signature=table.concat(result.signatureParts,"|")
    result.signatureParts=nil
    return result
end

return E
