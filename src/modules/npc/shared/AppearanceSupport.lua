-- Descriptor-only helpers. Body-location order and RGB packing retain the
-- supplied B42 Bandits compatibility data; see common/NPC_THIRD_PARTY_BANDITS.md.
-- No actor, combat, global sandbox changes or AI bootstrap.
local H={}
function H.BodyLocations()
    return {
            "UnderwearBottom", "UnderwearTop", "UnderwearExtra1", "UnderwearExtra2", "Underwear", "Codpiece", "Torso1Legs1", "Legs1",
            "Ears", "EarTop", "Nose", "Hat", "FullHat", "SCBA",
            "Mask", "MaskEyes", "Eyes", "RightEye", "LeftEye",
            "Neck", "Necklace", "Necklace_Long", "Gorget", "Scarf",
            "Pants", "Pants_Skinny", "PantsExtra", "ShortPants", "ShortsShort", "LongSkirt", "Skirt", "Dress", "LongDress",
            "TankTop", "Tshirt", "ShortSleeveShirt", "Shirt", "Jersey",
            "VestTexture", "Sweater", "SweaterHat", "TorsoExtraVest", "Cuirass", "TorsoExtra",
            "Jacket", "JacketHat", "Jacket_Down", "JacketHat_Bulky", "Jacket_Bulky", "JacketSuit", "FullTop",
            "RightWrist", "Right_MiddleFinger", "Right_RingFinger", "LeftWrist", "Left_MiddleFinger", "Left_RingFinger", "Hands", "HandsRight", "HandsLeft",
            "BathRobe", "FullSuit", "FullSuitHead", "Boilersuit", "Tail", "TorsoExtraVestBullet",
            "ShoulderpadRight", "ShoulderpadLeft", "Elbow_Right", "Elbow_Left", "ForeArm_Right", "ForeArm_Left",
            "Thigh_Right", "Thigh_Left", "Knee_Right", "Knee_Left", "Calf_Right", "Calf_Left",
            "FannyPackFront", "FannyPackBack", "Webbing", "Satchel", "Back",
            "AmmoStrap", "AnkleHolster", "BeltExtra", "ShoulderHolster",
            "Socks", "Shoes"
        }
end
function H.RGBToInteger(r,g,b)
    return math.floor(r*255+0.5)*65536+math.floor(g*255+0.5)*256+math.floor(b*255+0.5)
end
function H.IntegerToRGB(value)
    return {r=math.floor(value/65536)/255,g=math.floor((value%65536)/256)/255,b=(value%256)/255}
end
function H.LoadLegacy(desc,outfit,female)
    outfit=outfit or {}
    desc:setFemale(female==true)
    local hv=desc:getHumanVisual()
    hv:setSkinTextureName(nil);hv:setSkinTextureIndex(0);hv:setBodyHairIndex(-1)
    -- The old clothing-only schema saved no face/hair. Choose a stable neutral
    -- human appearance rather than randomising it after each reconnect.
    hv:setHairModel("Bald");hv:setBeardModel("")
    local c=ImmutableColor.new(.1,.1,.1,1)
    hv:setHairColor(c);hv:setBeardColor(c)
    hv:removeBlood();hv:removeDirt()
    desc:getWornItems():clear()
    for _,loc in ipairs(H.BodyLocations()) do
        local kind=outfit.clothing and outfit.clothing[loc]
        if kind then
            local item=instanceItem(kind)
            if not item or not item:getClothingItem() then error("NPC clothing unavailable: "..tostring(kind)) end
            local tint=outfit.tint and outfit.tint[loc]
            if tint then
                local rgb=H.IntegerToRGB(tint)
                item:getVisual():setTint(ImmutableColor.new(rgb.r,rgb.g,rgb.b,1))
            end
            local v=item:getVisual();v:removeBlood();v:removeDirt()
            desc:setWornItem(item:getBodyLocation() or item:canBeEquipped(),item)
        end
    end
end
return H
