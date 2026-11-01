-- The deployed native attackCollisionCheck raises OnWeaponSwingHitPoint BEFORE
-- calculateHitInfoList/processHit. WeaponHitCharacter is too late to prevent
-- ranged hit reactions, and IsoZombie.update resets shootable after its event.
-- Only the already-bound service index is visited; never the world zombie list.
local N=require "MewrenBandit/API"
local Identity=require "MewrenBandit/CarrierIdentity"
local Fixed=require "MewrenBandit/FixedPost"
if N.IntegratedHitGuard then return N.IntegratedHitGuard end
local G={revision="0.8.57",loggedBlock=false}
N.IntegratedHitGuard=G
function G.IsService(target)
 if not target or not instanceof(target,"IsoZombie") or target:isDead() then return false end
 if Fixed.IsProtected(target,MCBanditBrain.Get(target)) then return true end
 local md=target:getModData()
 local tag=md and md.MewrenNPC
 if type(tag)=="table" and tag.engine=="bandits-42.21"
  and type(tag.id)=="string" and tag.id:sub(1,11)=="casino.npc." then return true end
 if isClient() and N.Binding(target) then return true end
 local S=N.Server
 local owner=not isClient() and S and S.db and Identity.Owner(S.db,target)
 if not owner and not isClient() and S and S.db then owner=S.ReservedOwner(target) end
 if owner and S.db.entries[owner] then return true end
 local brain=N.Brain(target)
 return brain and type(brain.key)=="string" and brain.key:sub(1,11)=="casino.npc." or false
end
function G.BeforeHitList(attacker,weapon)
 if not attacker or not weapon then return end
 if isClient() then
  local client=N.Client
  for id,body in pairs(client and client.bodies or {}) do
   if body and not body:isDead() and body:getSquare() then
    local binding=N.Binding(body)
    if binding and binding.id==id and type(binding.bodyID)=="number"
     and binding.bodyID~=0 and MCBanditUtils.GetZombieID(body)==binding.bodyID then
     Fixed.Hold(body)
    end
   end
  end
 else
  local server=N.Server
  if not server or not server.db or not server.liveBodies then return end
  for id in pairs(server.db.entries or {}) do
   -- Actor verifies current saved ownership and local-square membership.
   local body=server.Actor(id)
   if body then Fixed.Hold(body) end
  end
 end
end
function G.OnWeaponHitCharacter(attacker,target,weapon,damage)
 if not G.IsService(target) then return end
 -- Set this for this individual pending native hit, after native resets and
 -- previous hit callbacks. The engine consumes/resets the flag itself.
 target:setAvoidDamage(true)
 Fixed.Hold(target)
 target:setHitForce(0)
 if not G.loggedBlock then
  G.loggedBlock=true
  print("[WinterHomeNPC 0.8.57] NPC hit guard: native protection flags and fixed posture.")
 end
end
-- Do not register Hook.WeaponHitCharacter: B42 LuaHookManager.TriggerHook
-- returns true whenever ANY listener is registered, ignoring the Lua return.
-- IsoGameCharacter then aborts normal damage/shove processing globally.
-- NPC protection stays limited to the service-specific event guard above.
function G.LogLoad()
 print("[WinterHomeNPC 0.8.57] Lua NPC protection loaded; target-engine verification required.")
 local ok,detail=pcall(function()
  local info=getModInfoByID and getModInfoByID("Mewren_ActivityCenter")
  return info and info:getVersionDir()
 end)
 if ok and detail then print("[WinterHomeNPC 0.8.57] Loaded version directory: "..tostring(detail))end
 local active=getActivatedMods and getActivatedMods()
 if active and (active:contains("Mewren_NPC") or active:contains("\\Mewren_NPC")) then
  print("[WinterHomeNPC 0.8.57] Standalone Mewren_NPC also enabled; legacy entry points may conflict.")
 end
end
Events.OnWeaponSwingHitPoint.Add(G.BeforeHitList)
Events.OnWeaponHitCharacter.Add(G.OnWeaponHitCharacter)
G.LogLoad()
return G
