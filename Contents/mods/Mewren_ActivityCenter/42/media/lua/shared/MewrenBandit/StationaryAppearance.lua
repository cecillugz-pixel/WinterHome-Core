-- Reuse the descriptor format already used by the original appearance editor.
local Rich=require "MewrenBandit/NativeAppearance"
local Support=require "MewrenBandit/AppearanceSupport"
local A={}
function A.Build(entry)
    local outfit=entry.appearance or {clothing={Shirt="Base.Shirt_FormalWhite",
        Pants="Base.Trousers_Suit",Shoes="Base.Shoes_Black"},tint={}}
    local desc=SurvivorFactory.CreateSurvivor()
    if outfit.schema==2 then
        for _,row in ipairs(outfit.items or {}) do
            local item=instanceItem(row.item)
            if not item or not item:getClothingItem() then error("NPC clothing unavailable: "..tostring(row.item)) end
        end
        Rich.LoadDescriptor(desc,outfit)
    else
        Support.LoadLegacy(desc,outfit,entry.female)
    end
    local hv=desc:getHumanVisual();hv:removeBlood();hv:removeDirt()
    -- Never borrow the player's descriptor, inventory, health or identity.
    desc:setForename(MewrenNPC.Localize(entry.name) or "");desc:setSurname("")
    return desc
end
return A
