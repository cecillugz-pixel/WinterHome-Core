if isClient and isClient() then return end
if MewrenCharacterBonusServer then return MewrenCharacterBonusServer end
local B=require 'MewrenCharacterPanel/MCP_Bonuses'
local S={}
MewrenCharacterBonusServer=S
-- Registered providers read the actual source systems, never client-supplied
-- numbers, owned-but-unequipped titles, native skill boosts or saved UI totals.
B.registerProvider('guild',function(player)
 local guild=MewrenGuildServer
 if not guild or not guild.characterBonus then error('guild source not ready') end
 local source=guild.characterBonus(player)
 if not source then return {} end
 return {{stat='xp',value=source.bonus,sourceName=source.name,sourceKey='UI_MCP_BonusGuild'}}
end)
B.registerProvider('titles',function(player,now)
 local effects=WinterHomeTitleEffects
 if not effects or not effects.forPlayer then error('title source not ready') end
 local values=effects.forPlayer(player) -- all active runtime fields, no title IDs
 local honor=WinterHomeProgress and WinterHomeProgress.honor(player)
 local names,expires={},nil
 for _,key in pairs(honor and honor.equipped or {})do
  local t=honor.titles and honor.titles[key]
  if t and not t.revoked and t.claimed and t.enabled~=false and type(t.expires)=='number' and t.expires>now then
   names[#names+1]=t.name or tostring(key)
   expires=not expires and t.expires or math.min(expires,t.expires)
  end
 end
 table.sort(names)
 local rows={}
 for stat,value in pairs(values or {})do
  if type(value)=='number' and value~=0 then
   rows[#rows+1]={stat=stat,value=value,sourceName=table.concat(names,' / '),
    sourceKey='UI_MCP_BonusTitle',expiresAt=expires}
  end
 end
 return rows
end)
function S.snapshot(player)
 return B.collect(player,getTimestamp())
end
local last=setmetatable({},{__mode='k'})
local function command(module,action,player,args)
 if module~=B.MODULE or action~='bonuses' or not player then return end
 args=type(args)=='table' and args or {}
 local id=args.requestId
 if type(id)~='number' or id~=math.floor(id) or id<1 or id>2147483647 then return end
 local at=getTimestamp()
 if last[player] and at>=last[player] and at-last[player]<2 then return end
 last[player]=at
 local reply={requestId=id,username=player:getUsername(),data=S.snapshot(player)}
 if isServer and isServer() then sendServerCommand(player,B.MODULE,'bonuses',reply)
 else triggerEvent('OnServerCommand',B.MODULE,'bonuses',reply)end
end
S.command=command
Events.OnClientCommand.Add(command)
return S
