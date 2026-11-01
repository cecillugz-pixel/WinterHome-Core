-- Fixed NPCs always have a clean living appearance. No saved stain settings.
local C={}
local checked=setmetatable({},{__mode="k"})
local function cleanVisual(visual,parts)
    if not visual then return false end
    local changed=false
    for i=0,parts-1 do
        local part=BloodBodyPartType.FromIndex(i)
        if visual:getBlood(part)>0 or visual:getDirt(part)>0 then changed=true end
    end
    if changed then visual:removeBlood();visual:removeDirt() end
    return changed
end
function C.Apply(body,force)
    if not body or body:isDead() then return false end
    local now=getTimestampMs()
    if not force and now<(checked[body] or 0) then return false end
    checked[body]=now+1000
    local hv=body:getHumanVisual()
    if not hv then return false end
    local parts=BloodBodyPartType.MAX:index()
    local changed=cleanVisual(hv,parts)
    local items=body:getItemVisuals()
    for i=0,items:size()-1 do
        if cleanVisual(items:get(i),parts) then changed=true end
    end
    -- Remove native zombie injury overlays, while preserving hair/stubble.
    local overlays=hv:getBodyVisuals();local remove={}
    for i=0,overlays:size()-1 do
        local visual=overlays:get(i);local kind=visual and visual:getItemType()
        if type(kind)=="string" and kind:find("^Base%.ZedDmg_") then
            remove[#remove+1]=kind
        elseif visual and cleanVisual(visual,parts) then changed=true end
    end
    for _,kind in ipairs(remove) do hv:removeBodyVisualFromItemType(kind);changed=true end
    if changed then body:resetModelNextFrame() end
    return changed
end
return C
