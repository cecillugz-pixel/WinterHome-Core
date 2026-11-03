-- Presentation adapters only: these never register engine locations, change
-- exclusivity or edit the inventory. Covers the two user-supplied clothing packs.
local R = {}
local locations = {
    ["MZ:Gorget"]={"neck"},["MZ:GorgetUP"]={"neck"},
    ["MZ:Shield"]={"forearm_l"},["MZ:LeftArm"]={"upperarm_l"},["MZ:RightArm"]={"upperarm_r"},
    ["MZ:Chainmail"]={"vest"},["MZ:Tabard"]={"torso"},
    ["MZ:KneeLeft"]={"knee_l"},["MZ:KneeRight"]={"knee_r"},
    ["MZ:BeltSheath"]={"waist"},["MZ:BackSheath"]={"back"},
    KATTAJ1UpperArms={"shoulder_l","shoulder_r"},
    KATTAJ1LowerArms={"forearm_l","forearm_r"},
    KATTAJ1UpperLegs={"thigh_l","thigh_r"},
    KATTAJ1LowerLegs={"shin_l","shin_r"},
    KATTAJ1Balaclava={"face"},KATTAJ1BackFanny={"back"},
    KATTAJ1BeltLeft={"waist"},KATTAJ1BeltRight={"waist"},
    KATTAJ1BeltBackLeft={"waist"},KATTAJ1BeltBackRight={"waist"},
}
local items = {
    ["MZ.LeftMetalGlove"]={"glove_l"},["MZ.RightMetalGlove"]={"glove_r"},
}
local normalizedLocations={}
for name,slots in pairs(locations) do
    normalizedLocations[name:lower()]=slots
    -- Legacy unnamespaced positions can be represented as base:<name> by
    -- B42 adapters. Never strip arbitrary third-party namespaces.
    if not name:find(":",1,true) then normalizedLocations["base:"..name:lower()]=slots end
end
function R.classify(location,fullType)
    local slots=items[fullType]
    if slots then return slots,5 end
    -- Authors sometimes reuse an unrelated native engine position. These rules
    -- use full item IDs, never the player's translated item name.
    if fullType then
        if fullType:match("^Base%.Military_Stockings") then return {"socks"},30 end
        if fullType:match("^Base%.Military_ThermalUnderwear") then return {"thermal"},30 end
        if fullType:match("^Base%.Military_BagFront_") then return {"vest"},60 end
        if fullType:match("^MZ%.Cloak_") or fullType:match("^MZ%.FurCape_") then return {"back"},60 end
        if fullType:match("^MZ%.Tabard") then return {"torso"},65 end
    end
    return normalizedLocations[tostring(location):lower()],50
end
return R
