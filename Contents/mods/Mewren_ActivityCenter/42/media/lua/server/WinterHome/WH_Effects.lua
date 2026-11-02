if isClient and isClient() then return end
local W=require 'WinterHome/WH_Progress'
local E={}
WinterHomeTitleEffects=E
local values={kills={0.02,0.015,0.01},survival={0.02,0.015,0.01},guild={0.02,0.01,0.005}}
function E.forPlayer(player)
 local result={damage=0,endurance=0,xp=0}
 local h=W.honor(player);if not h then return result end
 for _,key in pairs(h.equipped or {}) do
  local title=h.titles[key]
  if title and title.claimed and title.expires>getTimestamp() then
   local bonus=values[title.board] and values[title.board][title.rank] or 0
   local field=({kills='damage',survival='endurance',guild='xp'})[title.board]
   if field then result[field]=bonus end
  end
 end
 return result
end
function E.onWeaponHit(attacker,target,bodyPart,weapon,damage)
 if not attacker or not target or not instanceof(attacker,'IsoPlayer') or not instanceof(target,'IsoZombie') then return end
 if type(damage)~='number' or damage~=damage or damage<=0 or damage==math.huge then return end
 local bonus=E.forPlayer(attacker).damage
 if bonus<=0 then return end
 -- Apply only a transient extra portion of this server-confirmed hit. Native
 -- character base damage, XP levels and multipliers are never overwritten.
 local health=target:getHealth()
 if health<=0 then return end
 target:setHealth(math.max(0,health-damage*bonus))
end
local samples=setmetatable({},{__mode='k'})
function E.sampleEndurance(player)
 local stats=player:getStats()
 local current=stats:get(CharacterStat.ENDURANCE)
 local previous=samples[player];samples[player]=current
 if player:isDead() or not previous or current<=previous or current>=1 then return end
 local bonus=E.forPlayer(player).endurance
 if bonus>0 then
  local adjusted=math.min(1,current+(current-previous)*bonus)
  stats:set(CharacterStat.ENDURANCE,adjusted);samples[player]=adjusted
 end
end
if Events.OnWeaponHitCharacter then Events.OnWeaponHitCharacter.Add(E.onWeaponHit) end
return E
