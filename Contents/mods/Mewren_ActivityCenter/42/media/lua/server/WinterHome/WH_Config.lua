local F=require 'MewrenActivity/Tasks/MAT_Config'
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local Store=require 'WinterHome/WH_Store'
local Titles=require 'WinterHome/WH_TitleDefinitions'
local S={current={weeklyRewards={kills={},survival={},guild={}},packs={}}}
local backup=Store.load('config_valid',{})
if backup.config then S.current=backup.config end
local last=-100
local function integer(n,lo,hi)return type(n)=='number' and n==math.floor(n) and n>=lo and n<=hi end
function S.reload(force)
 local at=getTimestamp()
 if not force and at-last<15 then return S.current end
 last=at
 local ok,candidate,signature=pcall(function()
  local raw=F.read('WinterHome/config.json',false,true)
  if not raw then return nil end
  local titleRaw=F.read('WinterHome/titles.json',false,true)
  local signature=raw..'\n'..(titleRaw or '')
  if backup.signature==signature then S.error=nil;return nil end
  local cfg=J.decode(raw)
  assert(cfg.schemaVersion==1 and type(cfg.weeklyRewards)=='table' and type(cfg.packs)=='table','invalid progression config')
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
  assert(#cfg.packs==3,'three resource tiers required')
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
  for _,board in ipairs({'kills','survival','guild'}) do
   local rows=cfg.titles[board];assert(type(rows)=='table' and #rows==3,'three titles per board required')
   for _,t in ipairs(rows) do
    assert(type(t.name)=='string' and #t.name>0 and #t.name<=96 and not t.name:find('[%c<>]'),'invalid title name')
    assert(type(t.enabled)=='boolean' and type(t.bonus)=='number' and t.bonus>=0 and t.bonus<=1,'invalid title properties')
    assert(type(t.color)=='table','invalid title color')
    for _,channel in ipairs({'r','g','b'}) do local v=t.color[channel];assert(type(v)=='number' and v>=0 and v<=1,'invalid title color') end
   end
  end
  return cfg,signature
 end)
 if ok and candidate then backup.config=candidate;backup.signature=signature;Store.save('config_valid',backup);S.current=candidate;S.error=nil
 elseif not ok then S.error=tostring(candidate);print('[WinterHome] retaining last valid config: '..S.error) end
 return S.current
end
return S
