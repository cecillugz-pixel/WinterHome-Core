if isClient and isClient() then return end
local Core=require "MewrenUI/BannerCore"
local T=require "MewrenActivity/MAC_Transport"
MewrenUI=MewrenUI or {}
if MewrenUI.Banners then return MewrenUI.Banners end
local B={serial=0}
MewrenUI.Banners=B
-- Public API for future server modules. Presentation failure never fails a grant.
function B.show(player,kind,title,key,rewards)
    if not player or (kind~="new" and kind~="complete" and kind~="reward" and kind~="info") then return false end
    local ok,result=pcall(function()
        B.serial=B.serial+1
        local data={kind=kind,title=Core.clean(title),key=tostring(key or ("notice:"..B.serial))}
        data.id=kind..":"..data.key
        if kind=="reward" then
            data.rewards=Core.rewards(rewards)
            if #data.rewards==0 then return false end
        elseif data.title=="" then return false end
        T.reply(player,Core.MODULE,"show",data)
        return true
    end)
    if not ok then
        if not B.warned then B.warned=true;print("[MewrenBanner] feedback delivery failed: "..tostring(result)) end
        return false
    end
    return result
end
function B.reward(player,rewards,key) return B.show(player,"reward",nil,key,rewards) end
return B
