-- Mewren's Guild System v0.2.1: native Faction is the only guild identity.
MewrenGuild = MewrenGuild or {}
local G=MewrenGuild
-- All player-facing strings are sourced from B42 Translate/IG_UI.json.
-- Direct Chinese literals in Lua are not safe when Java UI strings are bridged.
local translationCache={}
function G.tr(key)
 if type(key)~='string' then return tostring(key or '') end
 if type(isServer)=='function' and isServer() and type(isClient)=='function' and not isClient() then return key end
 if translationCache[key] then return translationCache[key] end
 local value=key
 if type(getText)=='function' then
  local ok,v=pcall(getText,key)
  if ok and type(v)=='string' and v~='' then value=v end
 end
 translationCache[key]=value
 return value
end
G.VERSION='0.8.57'
G.MODULE='Mewren_GuildSystem'
G.DATA_KEY='Mewren_GuildSystem_v020'
G.MAX_LEVEL=10
G.LEVEL_REPUTATION={0,3500,10700,22800,42400,77400,132400,217400,342400,522400}
G.LEVEL_BONUS={3,6,9,12,15,18,21,24,27,30}
-- Server catalog is loaded from Lua/MewrenGuild/MewrenGuildShop.txt (tab-separated).
-- An absent/empty file means the shop starts empty.
G.SHOP={}
-- Reserved account-currency product types; client display uses the same
-- registry as the server. These paths reuse the gunsmith UI art.
G.SHOP_CURRENCIES={
 ['currency.recipePages']={field='recipePages',name='IGUI_MewrenGuild_ShopRecipePages',texture='media/textures/WinterHomeGrowth/Gunsmith/Symbols/pages.png'},
 ['currency.researchData']={field='researchData',name='IGUI_MewrenGuild_ShopResearchData',texture='media/textures/WinterHomeGrowth/Gunsmith/Symbols/research.png'},
}
function G.config(key,default,minVal,maxVal)
 local cfg=SandboxVars and SandboxVars.MewrenGuild
 local v=math.floor(tonumber(cfg and cfg[key]) or default)
 return math.max(minVal or 0,math.min(v,maxVal or 100000000))
end
function G.level(rep)
 local n=1;rep=tonumber(rep) or 0
 for i=1,10 do if rep>=G.LEVEL_REPUTATION[i] then n=i end end
 return n
end
function G.bonus(rep) return G.LEVEL_BONUS[G.level(rep)] end
function G.cap(rep) return 5+(G.level(rep)-1)*3 end
function G.nextRep(rep)
 local lv=G.level(rep)
 return lv>=10 and G.LEVEL_REPUTATION[10] or G.LEVEL_REPUTATION[lv+1]
end
function G.now()
 -- Prefer Project Zomboid's real-world epoch API, not accelerated world time.
 if getTimestamp then
  local ok,v=pcall(getTimestamp)
  if ok and tonumber(v) and tonumber(v)>1000000000 then return math.floor(tonumber(v)) end
 end
 if os and os.time then
  local ok,v=pcall(os.time)
  if ok and tonumber(v) and tonumber(v)>1000000000 then return math.floor(tonumber(v)) end
 end
 return nil
end
function G.dayKey()
 local now=G.now(); if not now then return nil end
 return math.floor((now+28800)/86400)
end
function G.weekKey()
 local today=G.dayKey();if not today then return nil end
 return math.floor((today-4)/7) -- Monday 00:00 UTC+8
end
function G.username(player)
 if not player then return '' end
 local ok,v=pcall(function() return player:getUsername() end)
 if ok and v and tostring(v)~='' then return tostring(v) end
 if type(isClient)=='function' and not isClient() then
  local ok2,n=pcall(function() return player:getFullName() end)
  if ok2 and n and n~='' then return tostring(n) end
  return 'LocalPlayer'
 end
 return ''
end
function G.trim(s)
 s=tostring(s or '')
 return (s:gsub('^%s+',''):gsub('%s+$',''))
end
function G.validText(v,maxBytes)
 if type(v)~='string' then return nil end
 v=G.trim(v)
 if v=='' or #v>(maxBytes or 96) or v:find('[\r\n%z]') or v:find('[<>]') then return nil end
 return v
end
-- Match the B42 vanilla creation dialogs (Lua string length is in bytes).
function G.validCreateName(value)
 local name=G.validText(value,15)
 return name and #name>=3 and name or nil
end
function G.validCreateTag(value) return G.validText(value,4) end
local function offlineRecords()
 if type(isClient)=='function' and isClient() then return nil end
 if not ModData or not ModData.getOrCreate then return nil end
 local registry=ModData.getOrCreate(G.DATA_KEY)
 registry.offlineGuilds=registry.offlineGuilds or {}
 return registry.offlineGuilds
end
function G.offlineRecords() return offlineRecords() end
local function offlineFaction(name,record)
 if not record then return nil end
 local f={_mewrenOffline=true,_data=record}
 function f:getName() return self._data.name end
 function f:getOwner() return self._data.owner end
 function f:setOwner(user) self._data.owner=user end
 function f:getTag() return self._data.tag or '' end
 function f:getTagColor() return self._data.tagColor end
 function f:getPlayers()
  local arr={};for user,on in pairs(self._data.members or {}) do if on then arr[#arr+1]=user end end
  table.sort(arr)
  return {size=function()return #arr end,get=function(_,i)return arr[i+1]end}
 end
 function f:addPlayer(user) self._data.members[user]=true end
 function f:removePlayer(user) self._data.members[user]=nil end
 function f:setName(nextName)
  local records=offlineRecords();if not records then return end
  records[self._data.name]=nil;self._data.name=nextName;records[nextName]=self._data
 end
 function f:setTag(tag) self._data.tag=tag end
 function f:setTagColor(color) self._data.tagColor=color end
 function f:syncFaction() end
 function f:removeFaction()
  local records=offlineRecords();if records then records[self._data.name]=nil end
 end
 return f
end
function G.offlineFaction(name)
 local records=offlineRecords()
 return records and offlineFaction(name,records[name]) or nil
end
function G.offlineAllFactions()
 local out={};local records=offlineRecords() or {}
 for name,record in pairs(records) do out[#out+1]=offlineFaction(name,record) end
 return out
end
function G.makeOfflineFaction(name,owner,tag)
 local records=offlineRecords();if not records or records[name] then return nil end
 records[name]={name=name,owner=owner,tag=tag or '',members={[owner]=true}}
 return offlineFaction(name,records[name])
end
function G.factionByName(name)
 if Faction and Faction.getFaction then
  local ok,f=pcall(function() return Faction.getFaction(name) end)
  if ok and f then return f end
 end
 if type(isClient)=='function' and not isClient() then return G.offlineFaction(name) end
 return nil
end
function G.playerFaction(player)
 if not player then return nil end
 if Faction and Faction.getPlayerFaction then
  local ok,f=pcall(function() return Faction.getPlayerFaction(player) end)
  if ok and f then return f end
 end
 if type(isClient)=='function' and not isClient() then
  local user=G.username(player)
  for name,record in pairs(offlineRecords() or {}) do
   if record.members and record.members[user] then return G.offlineFaction(name) end
  end
 end
 return nil
end
function G.factionName(f)
 if not f then return '' end
 local ok,v=pcall(function() return f:getName() end)
 return ok and tostring(v or '') or ''
end
function G.factionTag(f)
 if not f then return '' end
 local ok,v=pcall(function() return f:getTag() end)
 return ok and tostring(v or '') or ''
end
function G.members(f)
 local result={}
 if f then
  local ok,players=pcall(function() return f:getPlayers() end)
  if ok and players then
   local good,count=pcall(function() return players:size() end)
   if good then
    for i=0,math.min(count-1,99) do
     local okName,name=pcall(function() return players:get(i) end)
     if okName and name then result[tostring(name)]=true end
    end
   end
  end
  local okOwner,owner=pcall(function() return f:getOwner() end)
  if okOwner and owner then result[tostring(owner)]=true end
 end
 return result
end
function G.owner(f)
 if not f then return '' end
 local ok,v=pcall(function() return f:getOwner() end)
 return ok and tostring(v or '') or ''
end
function G.isMember(f,user)
 if not f or user=='' then return false end
 return G.members(f)[user]==true
end
function G.rankName(rank)
 if rank=='owner' then return G.tr("IGUI_MewrenGuild_V021_bf7586d19a15") end
 if rank=='officer' then return G.tr("IGUI_MewrenGuild_V021_a939322f0a44") end
 return G.tr("IGUI_MewrenGuild_V021_21dffbd46e26")
end
function G.shopById(id)
 for _,item in ipairs(G.SHOP) do if item.id==id then return item end end
end
