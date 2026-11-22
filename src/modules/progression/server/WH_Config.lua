local F=require 'MewrenActivity/Tasks/MAT_Config'
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local Store=require 'WinterHome/WH_Store'
local Titles=require 'WinterHome/WH_TitleDefinitions'
local PACK_FILE='MewrenGuild/WeeklyActivity/config.json'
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
  local raw=F.read('WinterHome/config.json',false,true)
  if not raw then return nil end
  local titleRaw=F.read('Titles/titles.json',false,true)
  local packRaw=F.read(PACK_FILE,false,true)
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
   assert(type(rows)=='table' and #rows==(board=='special' and 6 or 3),'invalid title group size')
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
-- Use the existing shared scheduler; retain the 15-second hot-update interval.
-- The non-event fallback is used by standalone validation/tools only.
if not (isClient and isClient()) and Events and (Events.OnTickEvenPaused or Events.OnTick) then
 local Scheduler=require 'MewrenActivity/MAC_ConfigScheduler'
 Scheduler.register('winterhome_progress',function()return 15000 end,0,function()S.reload(true)end)
 scheduled=true
end
return S
