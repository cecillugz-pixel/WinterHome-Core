-- Maintain remote and locally owned NPCs alike; no dependency on zombie AI ticks.
if isServer() then return end
local N=require "MewrenBandit/API"
local Fixed=require "MewrenBandit/FixedPost"
local Identity=require "MewrenBandit/CarrierIdentity"
local M={errors=setmetatable({},{__mode="k"}),ready=setmetatable({},{__mode="k"})};N.FixedStartup=M
function M.Apply(body)
    if not body or not instanceof(body,"IsoZombie") or body:isDead() then return end
    local id=MCBanditUtils.GetZombieID(body)
    if N.FixedRoster.retired[Identity.IDKey(id)] then
        body:getEmitter():stopAll();body:removeFromWorld();body:removeFromSquare();return
    end
    local brain=N.Brain(body)
    if not Fixed.IsProtected(body,brain) then return end
    if N.Client then N.Client.ObserveBody(body) end
    Fixed.Hold(body)
    if not Fixed.IsFixed(brain) then return end
    local ok,why=pcall(Fixed.Apply,body,brain)
    if not ok and M.errors[body]~=tostring(why) then
        M.errors[body]=tostring(why)
        print("[MewrenBandit] FIXED_CLIENT_RETRY service="..tostring(brain.key).." reason="..tostring(why))
    elseif ok then
        M.errors[body]=nil
        if Fixed.Ready(body,brain) and M.ready[body]~=brain.key then
            M.ready[body]=brain.key
            print("[MewrenBandit] FIXED_CLIENT_READY service="..brain.key.." livingAppearance=verified")
        end
    end
end
-- OnZombieCreate and Bandits' existing OnZombieUpdate are the only takeover
-- paths. No 250 ms sweep of the entire loaded zombie population.
if Events.OnZombieCreate then Events.OnZombieCreate.Add(M.Apply) end
Events.OnGameStart.Add(function()N.FixedRoster.Request()end)
return M
