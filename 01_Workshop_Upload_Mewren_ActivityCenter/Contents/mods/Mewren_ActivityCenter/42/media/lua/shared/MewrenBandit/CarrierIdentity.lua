-- Durable service ownership. Generic Naked outfit IDs are NOT proof of identity.
-- Only IDs allocated from our dedicated carrier outfits enter this registry.
local I={VERSION=1,SLOTS=32}
function I.CarrierSlot(body)
    if not body or not body.getOutfitName then return end
    local name=body:getOutfitName()
    local slot=type(name)=="string" and tonumber(name:match("^WinterHomeNPC_Carrier(%d+)$"))
    if slot and slot>=1 and slot<=I.SLOTS then return slot end
end
function I.IsService(key)
    return type(key)=="string" and key:sub(1,11)=="casino.npc."
end
function I.IDKey(id)
    return string.format("%.0f",MCBanditUtils.NormalizeID(id))
end
function I.Tag(body)
    local md=body:getModData();local tag=md and md.MewrenNPC
    if type(tag)=="table" and tag.engine=="bandits-42.21" and I.IsService(tag.id) then return tag end
end
function I.Owner(db,body)
    if not body.getPersistentOutfitID then
        local tag=I.Tag(body);return tag and tag.id
    end
    local id=MCBanditUtils.GetZombieID(body)
    local record=db.carriers and db.carriers[I.IDKey(id)]
    -- A retired actor is never allowed to reclaim the logical service, even
    -- when its old ModData/brain survived a chunk unload.
    if record and record.retired then return nil end
    if record and record.owned==true and I.IsService(record.key)
        and db.entries and db.entries[record.key] then
        local current=db.entries[record.key]
        if current.nativeCarrierRawID and current.carrierIdentityVersion==I.VERSION
            and I.IDKey(current.nativeCarrierRawID)~=I.IDKey(id) then return nil end
        return record.key,record
    end
    local tag=I.Tag(body)
    if tag and db.entries and db.entries[tag.id] then
        local d=db.entries[tag.id]
        if d.nativeCarrierRawID and d.carrierIdentityVersion==I.VERSION
            and I.IDKey(d.nativeCarrierRawID)~=I.IDKey(id) then return nil end
        return tag.id
    end
    -- No position or outfit-slot ownership: pooled zombies can retain stale
    -- outfit names, and standing at the desk does not make one an NPC.
    local brain=body:getModData().brain
    if type(brain)=="table" and I.IsService(brain.key) and db.entries and db.entries[brain.key] then
        local d=db.entries[brain.key]
        if d.nativeCarrierRawID and d.carrierIdentityVersion==I.VERSION
            and I.IDKey(d.nativeCarrierRawID)~=I.IDKey(id) then return nil end
        return brain.key
    end
end
function I.IsRetired(db,body)
    if not db or not db.carriers or not body or not body.getPersistentOutfitID then return false end
    local record=db.carriers[I.IDKey(MCBanditUtils.GetZombieID(body))]
    if not record or not record.owned then return false end
    if record.retired then return true end
    local current=db.entries and db.entries[record.key]
    -- An administrator-deleted service is also retired. This must match the
    -- published client roster, which already retires records with no entry.
    if not current then return true end
    return current and current.carrierIdentityVersion==I.VERSION
        and current.nativeCarrierRawID and I.IDKey(current.nativeCarrierRawID)~=I.IDKey(MCBanditUtils.GetZombieID(body)) or false
end
function I.Slot(db,d)
    local used={}
    for key,other in pairs(db.entries) do
        if key~=d.id and type(other.carrierSlot)=="number" then used[other.carrierSlot]=true end
    end
    local slot=d.carrierSlot
    if type(slot)~="number" or slot~=math.floor(slot) or slot<1 or slot>I.SLOTS or used[slot] then
        slot=nil
        for n=1,I.SLOTS do if not used[n] then slot=n;break end end
    end
    if not slot then error("no free dedicated NPC carrier slot") end
    d.carrierSlot=slot
    return string.format("WinterHomeNPC_Carrier%02d",slot)
end
function I.Record(db,d,rawID)
    local id=MCBanditUtils.NormalizeID(rawID)
    if id==0 then error("dedicated NPC carrier has no outfit ID") end
    db.carriers=db.carriers or {}
    local key=I.IDKey(id);local previous=db.carriers[key]
    if previous and previous.key~=d.id then error("dedicated NPC carrier ID collision") end
    -- Replacement actors must have a *new* native identity. Mark the old
    -- generation retired only after the replacement has a valid new ID.
    local oldRaw=d.nativeCarrierRawID
    if oldRaw and I.IDKey(oldRaw)~=key then
        local oldKey=I.IDKey(oldRaw)
        local old=db.carriers[oldKey]
        if not old or old.key==d.id then db.carriers[oldKey]={key=d.id,owned=true,retired=true} end
    end
    db.carriers[key]={key=d.id,owned=true,retired=false}
    d.carrierIdentityVersion=I.VERSION
    d.nativeCarrierRawID=rawID;d.carrierOutfitID=id
    return id
end
function I.Dedicated(db,body)
    local record=db.carriers and db.carriers[I.IDKey(MCBanditUtils.GetZombieID(body))]
    return record and record.owned==true
end
return I
