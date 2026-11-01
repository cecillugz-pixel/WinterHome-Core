-- Appearance definitions use the original Bandits clothing application.
require "MewrenBandit/NativeShared"
local Rich=require "MewrenBandit/NativeAppearance"
local Clean=require "MewrenBandit/CleanAppearance"
local N=require "MewrenBandit/API"
local applied=setmetatable({},{__mode="k"})
local A={}
function A.Copy(t)
    local out={};for k,v in pairs(t or {}) do out[k]=v end;return out
end
function A.Default()
    return {clothing={Shirt="Base.Shirt_FormalWhite",Pants="Base.Trousers_Suit",Shoes="Base.Shoes_Black"},tint={}}
end
function A.Capture(player)
    local allowed={}
    for _,loc in ipairs(MCBanditCompatibility.GetBodyLocationsOrdered()) do
        allowed[loc:lower():gsub("[^%w]","")]=loc
    end
    local out={clothing={},tint={}}
    local count=0
    local worn=player:getWornItems()
    for i=0,worn:size()-1 do
        local row=worn:get(i);local item=row:getItem();local location=row:getLocation()
        local function lookup(value)
            local key=tostring(value):gsub("^.*[:%.]",""):lower():gsub("[^%w]","")
            return allowed[key]
        end
        local loc=lookup(location)
        if not loc and type(location)~="string" and location and location.getTranslationName then
            loc=lookup(location:getTranslationName())
        end
        if item and loc and item:getClothingItem() then
            local kind=item:getFullType()
            if type(kind)=="string" and #kind<=160 then
                out.clothing[loc]=kind
                out.tint[loc]=MCBanditUtils.rgb2dec(item:getColorRed(),item:getColorGreen(),item:getColorBlue())
                count=count+1
            end
        end
        if count>=64 then break end
    end
    if count==0 then return nil end
    return out
end
function A.Configure(brain,d)
    local rev=d.appearanceRevision or 0
    local changed=brain.serviceDefinitionRevision~=d.lease
    if brain.serviceAppearanceRevision~=rev then
        local outfit=d.appearance or A.Default()
        brain.clothing=A.Copy(outfit.clothing);brain.tint=A.Copy(outfit.tint)
        brain.serviceAppearance=outfit.schema==2 and N.Copy(outfit) or nil
        if brain.serviceAppearance then
            brain.serviceAppearance.forename=N.Localize(d.name)
            brain.serviceAppearance.surname=""
            brain.female=outfit.female;brain.skin=outfit.skinIndex+1
        end
        brain.serviceAppearanceRevision=rev;changed=true
    end
    brain.serviceDefinitionRevision=d.lease
    brain.fullname=N.Localize(d.name)
    brain.serviceFaceOnUse=d.faceOnUse~=false
    brain.serviceFacing=d.facing
    brain.serviceFacingRevision=d.facingRevision or 0
    return changed
end
-- GlobalModData packets replace tables; copy only server-managed fields into the
-- already-bound brain without resetting its native identity or local idle state.
function A.Pull(brain)
    local cluster=GetMCBanditClusterData(brain.id)
    local entry=isClient() and N.Client and N.Client.entries and N.Client.entries[brain.key]
    if isClient() and type(brain.key)=="string" and brain.key:sub(1,11)=="casino.npc." and not entry then return end
    local source=(entry and entry.brain and entry.brain.id==brain.id and entry.brain) or (cluster and cluster[brain.id])
    if not source or source==brain or source.key~=brain.key then return end
    -- GMD clusters and nearby service snapshots arrive independently.
    -- An older packet must never roll a bound actor's saved presentation back.
    if (tonumber(source.serviceCarrierGeneration) or 0)<(tonumber(brain.serviceCarrierGeneration) or 0) then return end
    brain.serviceCarrierGeneration=source.serviceCarrierGeneration
    if (tonumber(source.serviceDefinitionRevision) or 0)>(tonumber(brain.serviceDefinitionRevision) or -1) then
        brain.serviceDefinitionRevision=source.serviceDefinitionRevision
        brain.fullname=source.fullname
        brain.serviceFaceOnUse=source.serviceFaceOnUse
        brain.servicePost=source.servicePost
    end
    if (tonumber(source.serviceAppearanceRevision) or 0)>(tonumber(brain.serviceAppearanceRevision) or -1) then
        brain.clothing=A.Copy(source.clothing);brain.tint=A.Copy(source.tint)
        brain.serviceAppearance=source.serviceAppearance and N.Copy(source.serviceAppearance) or nil
        brain.female=source.female;brain.skin=source.skin
        brain.serviceAppearanceRevision=source.serviceAppearanceRevision
    end
    if (tonumber(source.serviceFacingRevision) or 0)>(tonumber(brain.serviceFacingRevision) or -1) then
        brain.serviceFacing=source.serviceFacing
        brain.serviceFacingRevision=source.serviceFacingRevision
    end
end
function A.Invalidate(body)
    applied[body]=nil
    body:getModData().MCServiceAppearanceRevision=nil
end
function A.IsHuman(body)
    local hv=body and body:getHumanVisual()
    local skin=hv and hv:getSkinTexture()
    return type(skin)=="string" and (skin:find("^FemaleBody")~=nil or skin:find("^MaleBody")~=nil)
end
function A.IsReady(body,brain)
    if not A.IsHuman(body) or not body:isPersistentOutfitInit() then return false end
    if brain.serviceAppearance then return Rich.Matches(body,brain.serviceAppearance)==true end
    local present={};local visuals=body:getItemVisuals()
    for i=0,visuals:size()-1 do present[visuals:get(i):getItemType()]=true end
    for _,kind in pairs(brain.clothing or {}) do if not present[kind] then return false end end
    local state=applied[body]
    return state and state.ready==true and state.brain==brain
        and body:getModData().MCServiceAppearanceRevision==(brain.serviceAppearanceRevision or 0)
        and Rich.Stamp(body)==state.stamp or false
end
function A.Refresh(body,brain)
    -- Network/streaming can restore carrier stains without changing revision.
    Clean.Apply(body)
    local rev=brain.serviceAppearanceRevision or 0
    local md=body:getModData()
    local now=getTimestampMs()
    local state=applied[body]
    if state and state.brain==brain and state.rev==rev and state.appearance==brain.serviceAppearance then
        if now<state.nextCheck then return state.ready==true and A.IsReady(body,brain) end
        state.nextCheck=now+1000
        if state.ready and md.MCServiceAppearanceRevision==rev then
            if brain.serviceAppearance then
                if A.IsReady(body,brain) then return true end
            elseif A.IsReady(body,brain) then return true end
        end
    else
        state={brain=brain,rev=rev,appearance=brain.serviceAppearance}
        applied[body]=state
    end
    -- Only fixed service actors call Refresh. Each machine independently repairs
    -- late network/streaming overwrites; no full-roster scan or per-frame redress.
    state.nextCheck=now+1000
    local ok,success,why=pcall(function()
        if brain.serviceAppearance then return Rich.Apply(body,brain.serviceAppearance) end
        if not Rich.PrepareCarrier(body) then return false,"carrier outfit not ready" end
        MCBandit.ApplyVisuals(body,brain,true)
        return true
    end)
    -- A successful setter call is not proof of a living native model.
    state.ready=ok and success==true and A.IsHuman(body) and body:isPersistentOutfitInit()
        and (not brain.serviceAppearance or Rich.Matches(body,brain.serviceAppearance)==true)
    if state.ready then
        Clean.Apply(body,true)
        md.MCServiceAppearanceRevision=rev
        state.stamp=not brain.serviceAppearance and Rich.Stamp(body) or nil
        state.error=nil
    else
        local hv=body:getHumanVisual();local visuals=body:getItemVisuals()
        local reason=tostring(ok and (why or "living appearance not verified") or success)
            .." skin="..tostring(hv and hv:getSkinTexture()).." items="..tostring(visuals and visuals:size())
        if state.error~=reason then
            state.error=reason
            print("[MewrenBandit] APPEARANCE_RETRY service="..tostring(brain.key).." reason="..reason)
        end
    end
    return state.ready
end
return A

