-- Workshop-first installation: supply external editable defaults automatically.
-- Existing players' task state, wallets, identity bindings and unrelated configs
-- are never traversed or copied. Old daily config/definition edits are backed up.
if isClient and isClient() then return end
local F=require 'MewrenActivity/Tasks/MAT_Config'
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local B={}
function B.install()
 -- Preserve an operator's existing title definitions before installing defaults.
 if not F.read('Titles/titles.json',false,true) then
  local legacy=F.read('WinterHome/titles.json',false,true)
  if legacy then F.write('Titles/titles.json',legacy) end
 end
 local manifest=assert(F.read('media/WinterHomeDefaults/manifest.json',true),'missing bundled configuration manifest')
 for _,path in ipairs(J.decode(manifest).files) do
  assert(not path:find('..',1,true) and (path:sub(1,#'MewrenActivityCenter/tasks/daily/')=='MewrenActivityCenter/tasks/daily/' or path:sub(1,11)=='WinterHome/' or path=='Titles/titles.json'),'invalid default path')
  if not F.read(path,false,true) then
   local content=assert(F.read('media/WinterHomeDefaults/'..path,true),'missing bundled default '..path)
   F.write(path,content)
  end
 end
 local migration='WinterHome/weekly-rewards-r7.json'
 if not F.read(migration,false,true) then
  local raw=F.read('WinterHome/config.json',false,true)
  if raw then
   local cfg=J.decode(raw)
   local bundled=J.decode(assert(F.read('media/WinterHomeDefaults/WinterHome/config.json',true)))
   F.write('WinterHome/migration-backups/weekly-rewards-pre-r7.json',raw)
   cfg.weeklyRewards=bundled.weeklyRewards;cfg.weeklyCurrencies=bundled.weeklyCurrencies
   F.write('WinterHome/config.json',J.encode(cfg))
   F.write(migration,J.encode({version=7}))
  end
 end
 -- Migrate only the old default resource thresholds, preserving pack contents,
 -- customized thresholds, currency rules and all existing weekly claim receipts.
 local packMigration='WinterHome/guild-pack-thresholds-v2.json'
 if not F.read(packMigration,false,true) then
  local raw=F.read('WinterHome/config.json',false,true)
  if raw then
   local cfg=J.decode(raw);local packs=cfg.packs
   if type(packs)=='table' and #packs==3 and packs[1].threshold==1000 and packs[2].threshold==2000 and packs[3].threshold==3000 then
    F.write('WinterHome/migration-backups/guild-pack-thresholds-pre-v2.json',raw)
    packs[2].threshold=2500;packs[3].threshold=5000
    F.write('WinterHome/config.json',J.encode(cfg))
   end
   F.write(packMigration,J.encode({version=2}))
  end
 end
 -- Populate previously empty reward tiers without replacing operator rewards.
 -- Existing claims remain in their account ledger and are never reset.
 local firearmMigration='WinterHome/guild-pack-firearms-v1.json'
 if not F.read(firearmMigration,false,true) then
  local raw=F.read('WinterHome/config.json',false,true)
  if raw then
   local cfg=J.decode(raw)
   local bundled=J.decode(assert(F.read('media/WinterHomeDefaults/WinterHome/config.json',true)))
   local changed=false
   for i,pack in ipairs(cfg.packs or {}) do
    if type(pack.items)=='table' and #pack.items==0 and bundled.packs[i] then
     pack.items=bundled.packs[i].items;changed=true
    end
   end
   if changed then
    F.write('WinterHome/migration-backups/guild-pack-firearms-pre-v1.json',raw)
    F.write('WinterHome/config.json',J.encode(cfg))
   end
   F.write(firearmMigration,J.encode({version=1}))
  end
 end
 local base='MewrenActivityCenter/tasks/daily/' 
 local raw=F.read(base..'config.json',false,true)
 local config=J.decode(raw)
 local changed=config.daily.taskCount~=7 or config.daily.maxRewardClaims~=3
 if changed then
  local backup='WinterHome/migration-backups/daily-config.json'
  if not F.read(backup,false,true) then F.write(backup,raw) end
  config.daily.taskCount=7;config.daily.maxRewardClaims=3
  F.write(base..'config.json',J.encode(config))
 end
 local files=listFilesInZomboidLuaDirectory(base..'definitions')
 if files then for i=0,files:size()-1 do
  local name=tostring(files:get(i)):gsub('\\','/'):match('([^/]+)$')
  if name and name:match('^[%w_%-]+%.task%.json$') then
   local path=base..'definitions/'..name;local original=F.read(path,false,true)
   if original then
    local def=J.decode(original);local desired=def.category=='COMBAT' and 20 or 0
    if not def.rewards or def.rewards.guildReputation==nil then
     local backup='WinterHome/migration-backups/'..name
     if not F.read(backup,false,true) then F.write(backup,original) end
     def.rewards=def.rewards or {};def.rewards.guildReputation=desired;F.write(path,J.encode(def))
    end
   end
  end
 end end
 return true
end
local ok,err=pcall(B.install)
if not ok then print('[WinterHome] configuration installation incomplete; restart resumes safely: '..tostring(err)) end
return B
