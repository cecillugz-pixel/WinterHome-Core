-- Read-only compatibility with existing saved carrier identities.
-- No allocation, binding, protection or recovery engine lives here.
local I={VERSION=1}
function I.Normalize(id)
    local n=tonumber(id)
    if not n or n~=n or n~=math.floor(n) or math.abs(n)>9007199254740991 then return 0 end
    -- Preserve signed values, exactly as the old Java-long helper did; clear
    -- only the engine's mutable hat flag (bit 15, numbered 16 in the old helper).
    return n-(math.floor(n/32768)%2)*32768
end
function I.IDKey(id)return string.format("%.0f",I.Normalize(id))end
function I.GetID(body)return I.Normalize(body:getPersistentOutfitID())end
function I.IsService(key)
    return type(key)=="string" and #key>11 and key:sub(1,11)=="casino.npc."
end
function I.Tag(body)
    local md=body:getModData();local tag=md and md.MewrenNPC
    if type(tag)=="table" and tag.engine=="bandits-42.21" and I.IsService(tag.id) then return tag end
end
return I
