local F=require 'MewrenActivity/Tasks/MAT_Config'
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local Store=require 'WinterHome/WH_Store'
local Titles=require 'WinterHome/WH_TitleDefinitions'
local WH_Storage=require 'Core/WH_Storage'
local CONFIG_FILE='progression/config.json'
local LEGACY_CONFIG_FILE='WinterHome/config.json'
local PACK_FILE='guild/weekly_activity_config.json'
local LEGACY_PACK_FILE='MewrenGuild/WeeklyActivity/config.json'
local TITLE_FILE='progression/titles.json'
local LEGACY_TITLE_FILE='Titles/titles.json'
-- B42 file writer requires a supported final extension; .json.bak is rejected.
local TITLE_BACKUP='progression/titles-backup.json'
local function readExternalText(canon, legacy)
 local raw, err = WH_Storage.readText(canon)
 if err and err ~= 'missing' then error('storage read failed ('..canon..'): '..tostring(err)) end
 if raw ~= nil then return raw end
 if legacy then return F.read(legacy, false, true) end
 return nil
end
local function writeExternalText(canon, content)
 local ok, err = WH_Storage.writeText(canon, content)
 if not ok then error('storage write failed ('..canon..'): '..tostring(err)) end
end
local SPECIAL_LIMIT=64
local S={current={weeklyRewards={kills={},survival={},guild={}},packs={}}}
local backup=Store.load('config_valid',{})
if backup.config then
 S.current=backup.config
 -- Never resurrect old bundled pack defaults from an earlier config cache.
 if backup.packSource~=PACK_FILE then S.current.packs={} end
end
local last=-100
local scheduled=false
local initialized=false
S.revision=0
local function integer(n,lo,hi)return type(n)=='number' and n==math.floor(n) and n>=lo and n<=hi end
function S.reload(force)
 if scheduled and initialized and not force then return S.current end
 local at=getTimestamp()
 if not force and at-last<15 then return S.current end
 last=at;initialized=true
 local ok,candidate,signature=pcall(function()
  local raw=readExternalText(CONFIG_FILE,LEGACY_CONFIG_FILE)
  if not raw then return nil end
  local titleRaw=readExternalText(TITLE_FILE,LEGACY_TITLE_FILE)
  local packRaw=readExternalText(PACK_FILE,LEGACY_PACK_FILE)
  local signature='separate-weekly-activity-v2\n'..raw..'\n'..(titleRaw or '')..'\n'..(packRaw or '')
  if backup.signature==signature then S.error=nil;return nil end
  local cfg=J.decode(raw)
  assert(cfg.schemaVersion==1 and type(cfg.weeklyRewards)=='table','invalid progression config')
  for _,board in ipairs({'kills','survival','guild'}) do
   assert(type(cfg.weeklyRewards[board])=='table','missing weekly currency configuration')
   for rank,amount in pairs(cfg.weeklyRewards[board]) do
    local n=tonumber(rank);assert(n and n%1==0 and n>=1 and n<=(board=='guild' and 3 or 10),'invalid reward rank')
    assert(amount==false or integer(amount,0,100000000),'invalid currency amount')
   end
  end
  if cfg.weeklyCurrencies then
   for _,board in ipairs({'kills','survival','guild'}) do assert(cfg.weeklyCurrencies[board]=='YeseMarket' or cfg.weeklyCurrencies[board]=='MewCoins','invalid weekly currency') end
  end
  -- Missing external file disables resource rewards; do not create a file,
  -- import legacy packs, or invent thresholds/items. Other features stay live.
  cfg.packs={}
  if packRaw then
   local document=J.decode(packRaw)
   assert(document.schemaVersion==1 and type(document.packs)=='table' and #document.packs==3,'three resource tiers required')
   cfg.packs=document.packs
  end
  local previous=0
  for _,pack in ipairs(cfg.packs) do
   assert(integer(pack.threshold,1,100000000) and pack.threshold>previous and type(pack.items)=='table','invalid resource tier')
   previous=pack.threshold
   for _,item in ipairs(pack.items) do
    assert(type(item.type)=='string' and item.type:match('^[%w_]+%.[%w_]+$') and integer(item.count,1,100),'invalid resource item')
   end
  end
  local titleDocument=titleRaw and J.decode(titleRaw)
  if titleDocument then assert(titleDocument.schemaVersion==1,'invalid title schema') end
  cfg.titles=titleDocument and titleDocument.titles or Titles.defaults
  assert(type(cfg.titles)=='table','invalid title definitions')
  -- Existing operator-managed Titles/titles.json is never overwritten by an update.
  -- Old installations have no special group; take its names from the bundled JSON
  -- instead of using getText() on the dedicated server (which can return the key).
  if cfg.titles.special==nil then
   local bundled=J.decode(assert(F.read('media/WinterHomeDefaults/Titles/titles.json',true),'missing bundled title defaults'))
   assert(bundled.schemaVersion==1 and type(bundled.titles)=='table','invalid bundled title defaults')
   cfg.titles.special=bundled.titles.special
  end
  for _,board in ipairs({'kills','survival','guild','special'}) do
   local rows=cfg.titles[board]
   assert(type(rows)=='table','invalid title group')
   if board=='special' then
    local previous=S.current.titles and S.current.titles.special
    assert(#rows>=6 and #rows<=SPECIAL_LIMIT and (not previous or #rows>=#previous),'invalid special title group size')
    for k in pairs(rows) do assert(integer(k,1,#rows),'invalid special title index') end
   else
    assert(#rows==3,'invalid title group size')
   end
   for _,t in ipairs(rows) do
    assert(type(t.name)=='string' and #t.name>0 and #t.name<=96 and not t.name:find('[%c<>]'),'invalid title name')
    assert(type(t.enabled)=='boolean' and type(t.bonus)=='number' and t.bonus>=0 and t.bonus<=1 and (board~='special' or t.bonus==0),'invalid title properties')
    assert(type(t.color)=='table','invalid title color')
    for _,channel in ipairs({'r','g','b'}) do local v=t.color[channel];assert(type(v)=='number' and v>=0 and v<=1,'invalid title color') end
   end
  end
  return cfg,signature
 end)
 if ok and candidate then backup.config=candidate;backup.signature=signature;backup.packSource=PACK_FILE;Store.save('config_valid',backup);S.current=candidate;S.error=nil;S.revision=S.revision+1
  if WinterHomeChatTitlesServer then WinterHomeChatTitlesServer.configChanged(candidate.titles) end
 elseif not ok then S.error=tostring(candidate);print('[WinterHome] retaining last valid config: '..S.error) end
 return S.current
end
-- Administrator edits are append-only; ranks are permanent ownership IDs.
function S.specialSnapshot()
 local cfg=S.reload(true)
 if S.error or not cfg.titles or not cfg.titles.special then return nil end
 return cfg.titles.special,S.revision,SPECIAL_LIMIT
end
function S.saveSpecial(args)
 local rows,revision=S.specialSnapshot()
 if not rows then return false,'config_error' end
 if args.revision~=revision then return false,'stale' end
 local rank=args.rank
 if not integer(rank,0,#rows) or type(args.name)~='string' or type(args.enabled)~='boolean' then return false,'invalid' end
 local name=args.name:match('^%s*(.-)%s*$')
 if #name==0 or #name>96 or name:find('[%c<>]') then return false,'invalid' end
 local color=args.color
 if type(color)~='table' then return false,'invalid' end
 for _,channel in ipairs({'r','g','b'}) do
  local v=color[channel]
  if type(v)~='number' or not(v>=0 and v<=1) then return false,'invalid' end
 end
 if rank==0 then
  if #rows>=SPECIAL_LIMIT then return false,'limit' end
  rank=#rows+1
 end
 local old=rows[rank]
 for board,group in pairs(S.current.titles) do
  if type(group)=='table' then for i,item in ipairs(group) do
   if (board~='special' or i~=rank) and item.name==name and (not old or old.name~=name) then return false,'duplicate' end
  end end
 end
 if old and old.name==name and old.enabled==args.enabled and old.color.r==color.r and old.color.g==color.g and old.color.b==color.b then
  return true,'saved',rank
 end
 local raw=readExternalText(TITLE_FILE,LEGACY_TITLE_FILE)
 if not raw or not readExternalText(CONFIG_FILE,LEGACY_CONFIG_FILE) then return false,'config_error' end
 local doc=J.decode(raw)
 -- Older external files may not yet have the six bundled special definitions.
 doc.titles.special=doc.titles.special or J.decode(J.encode(rows))
 doc.titles.special[rank]={name=name,enabled=args.enabled,bonus=0,color={r=color.r,g=color.g,b=color.b}}
 local encoded=J.encode(doc)
 -- Kahlua's number-to-string conversion may round RGB fractions. Verify
 -- against the exact serialized value, rather than the packet's float.
 local expected=J.decode(encoded).titles.special[rank]
 -- Keep an operator-readable previous version before touching the live file.
 local backedUp,backupError=pcall(writeExternalText,TITLE_BACKUP,raw)
 if not backedUp then
  print('[WinterHome] special title backup failed: '..tostring(backupError))
  return false,'storage_error'
 end
 local ok,err=pcall(function()
  writeExternalText(TITLE_FILE,encoded)
  local cfg=S.reload(true)
  local saved=cfg.titles and cfg.titles.special and cfg.titles.special[rank]
  assert(not S.error and saved and saved.name==name and saved.enabled==args.enabled and saved.color.r==expected.color.r and saved.color.g==expected.color.g and saved.color.b==expected.color.b,'title reload verification failed')
 end)
 if not ok then
  local restored=pcall(function()
   writeExternalText(TITLE_FILE,raw)
   S.reload(true)
   assert(not S.error,'rollback reload failed')
  end)
  print('[WinterHome] special title save failed; rollback='..tostring(restored)..': '..tostring(err))
  return false,'storage_error'
 end
 return true,'saved',rank
end
-- Use the existing shared scheduler; retain the 15-second hot-update interval.
-- The non-event fallback is used by standalone validation/tools only.
if not (isClient and isClient()) and Events and (Events.OnTickEvenPaused or Events.OnTick) then
 local Scheduler=require 'MewrenActivity/MAC_ConfigScheduler'
 Scheduler.register('winterhome_progress',function()return 15000 end,0,function()S.reload(true)end)
 scheduled=true
end
return S
