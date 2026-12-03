if isClient and isClient() then return end
local W=require 'WinterHome/WH_Progress'
local F=require 'WinterHome/WH_Config'
local Store=require 'WinterHome/WH_Store'
local R={}
WinterHomeRewards=R
local function hasEntries(items)
 if type(items)~='table' then return false end
 for _ in pairs(items) do return true end
 return false
end
function R.packKey(player)
 local user=player and player.getUsername and player:getUsername()
 return 'packs_role_'..Store.characterKey(user)
end
local function rollover(key,receipts)
 if receipts.week==W.week() then return end
 receipts.pendingArchive=receipts.pendingArchive or {}
 for tier,claim in pairs(receipts.claimed or {}) do
  if claim.status=='pending' then receipts.pendingArchive[tostring(receipts.week)..':'..tier]=claim end
 end
 receipts.week=W.week();receipts.claimed={};Store.save(key,receipts)
end
function R.packState(player)
 local user=player:getUsername();local key=R.packKey(player)
 local receipts=Store.load(key,{week=W.week(),claimed={},username=user})
 assert(not receipts.username or receipts.username==user,'character_pack_mismatch')
 if not receipts.characterSchema then
  local guild=MewrenGuildServer
  local ref=guild and guild.characterReference and guild.characterReference(player)
  if ref and ref.legacyId then
   local old=Store.load('packs_'..ref.legacyId,{})
   if old.username==user then
    receipts.week=old.week or W.week();receipts.claimed=require('MewrenActivity/Tasks/MAT_Core').copy(old.claimed or {})
    receipts.pendingArchive=require('MewrenActivity/Tasks/MAT_Core').copy(old.pendingArchive or {})
   elseif old.week==W.week() and hasEntries(old.claimed) then
    -- Unowned historical item receipts are retained for manual attribution;
    -- they are neither authentication nor an 'already claimed by every alt'.
    receipts.legacyReview={week=old.week,key='packs_'..ref.legacyId,claimed=require('MewrenActivity/Tasks/MAT_Core').copy(old.claimed)}
   end
  end
  receipts.characterSchema=2;receipts.username=user;Store.save(key,receipts)
 end
 rollover(key,receipts)
 return receipts,key,user
end
function R.packs(player)
 local guild=MewrenGuildServer
 if type(guild)~='table' or type(guild.weeklyActivity)~='function' then return {},'guild_unavailable' end
 local cfg=F.reload();local activity=guild.weeklyActivity(player)
 local receipts=R.packState(player)
 local rows={}
 for i,p in ipairs(cfg.packs) do rows[i]={threshold=p.threshold,unlocked=activity>=p.threshold and not (receipts.legacyReview and receipts.legacyReview.week==W.week() and receipts.legacyReview.claimed[tostring(i)]),claimed=receipts and receipts.claimed[tostring(i)]~=nil,status=receipts and receipts.claimed[tostring(i)] and receipts.claimed[tostring(i)].status,configured=#p.items>0,items=require('MewrenActivity/Tasks/MAT_Core').copy(p.items)} end
 return rows
end
function R.claimPack(player,tier)
 if type(MewrenGuildServer)~='table' or type(MewrenGuildServer.weeklyActivity)~='function' then return false,'guild_unavailable' end
 if type(tier)~='number' or tier%1~=0 or tier<1 or tier>3 then return false,'invalid_tier' end
 if not MewrenGuild or not MewrenGuild.playerFaction(player) then return false,'no_guild' end
 local p=F.reload().packs[tier]
 if not p or #p.items==0 then return false,'reward_unconfigured' end
 if MewrenGuildServer.weeklyActivity(player)<p.threshold then return false,'tier_locked' end
 local receipts,receiptKey=R.packState(player)
 local key=tostring(tier)
 if receipts.legacyReview and receipts.legacyReview.week==W.week() and receipts.legacyReview.claimed[key] then return false,'review_required' end
 if receipts.claimed[key] then return false,receipts.claimed[key].status=='done' and 'already_claimed' or 'review_required' end
 -- Validate entire bundle before starting. Uncertain partial grants stay locked.
 for _,item in ipairs(p.items) do if not getScriptManager():FindItem(item.type) then return false,'missing_item' end end
 local inv=player:getInventory();if not inv then return false,'inventory_unavailable' end
 receipts.claimed[key]={status='pending',items=require('MewrenActivity/Tasks/MAT_Core').copy(p.items)}
 Store.save(receiptKey,receipts)
 for _,item in ipairs(p.items) do
  for i=1,item.count do
   local object=inv:AddItem(item.type)
   if not object then return false,'review_required' end
   if YeseMarketServer and YeseMarketServer.SyncInventoryAdd then YeseMarketServer.SyncInventoryAdd(player,object)
   elseif isServer() and sendAddItemToContainer then sendAddItemToContainer(inv,object) end
  end
 end
 receipts.claimed[key].status='done';Store.save(receiptKey,receipts);return true
end
local T=require 'MewrenActivity/MAC_Transport'
local function reply(player,ok,code,results,request)
 local safe,payload=pcall(function()
  local packs,unavailable
  if request==nil or request=='status' or request=='guildStatus' or request=='pack' then packs,unavailable=R.packs(player) end
  local honor
  if request~='guildStatus' and request~='pack' then honor=W.honor(player) end
  return {ok=ok and not unavailable,code=unavailable or code,honor=honor,packs=packs,serverTime=getTimestamp(),results=results,request=request}
 end)
 if not safe then payload={ok=false,code='storage_or_delivery_error',serverTime=getTimestamp(),request=request} end
 T.reply(player,'WinterHomeProgress','honor',payload)
end
function R.claimAll(player)
 local h=W.honor(player);if not h then return false,'identity_pending',{} end
 local keys={};for key,t in pairs(h.titles or {}) do
  if not t.claimed or t.currencyUnconfigured then keys[#keys+1]=key end
 end
 table.sort(keys)
 local results,success,failed,unconfigured={},false,false,false
 local config=F.reload();local cfg=config.weeklyRewards
 for _,key in ipairs(keys) do
  local t=h.titles[key];local amount=cfg[t.board] and cfg[t.board][tostring(t.rank)]
  if amount==false then amount=nil end
  local safe,ok,code=pcall(W.claim,player,key,amount,config.weeklyCurrencies and config.weeklyCurrencies[t.board])
  results[#results+1]={board=t.board,rank=t.rank,ok=safe and ok==true,code=safe and code or 'storage_or_delivery_error'}
  success=success or (safe and ok==true)
  failed=failed or not(safe and ok==true);unconfigured=unconfigured or code=='currency_unconfigured'
 end
 local code=#keys==0 and 'no_rewards' or failed and (success and 'partial_claim' or 'claim_failed') or unconfigured and 'currency_unconfigured' or 'claim_complete'
 return success,code,results
end
local rates=setmetatable({},{__mode='k'})
local function command(module,cmd,player,args)
 if module~='WinterHomeProgress' or not player then return end
 local at=getTimestampMs();rates[player]=rates[player] or {}
 local manager=cmd=='specialTitleList' or cmd=='specialTitleSave'
 local bucket=manager and 'titleManager' or (cmd=='status' or cmd=='guildStatus' or cmd=='titles') and cmd or 'action'
 args=type(args)=='table' and args or {}
 if manager then
  if not W.isTitleAdmin(player) then return end
  local token=args.token
  if type(token)~='number' or token~=math.floor(token) or token<1 or token>2147483647 then return end
  local function respond(ok,code,rank,rows,revision,limit)
   T.reply(player,'WinterHomeProgress','specialTitleManager',{ok=ok,code=code,rank=rank,rows=rows,revision=revision,limit=limit,token=token})
  end
  if rates[player][bucket] and at-rates[player][bucket]<250 then respond(false,'busy');return end
  rates[player][bucket]=at
  local safe,ok,code,rank,rows,revision,limit=pcall(function()
   local success,result,selected=true,'loaded',nil
   if cmd=='specialTitleSave' then success,result,selected=F.saveSpecial(args) end
   local list,rev,max=F.specialSnapshot()
   if not list then return false,'config_error' end
   return success,result,selected,list,rev,max
  end)
  if not safe then print('[WinterHome] title manager failed: '..tostring(ok));respond(false,'storage_error');return end
  respond(ok,code,rank,rows,revision,limit)
  return
 end
 if rates[player][bucket] and at-rates[player][bucket]<250 then return end;rates[player][bucket]=at
 local ok,success,code,results=pcall(function()
  W.rotate()
  if cmd=='titles' then
   local titles=require('WinterHome/WH_ChatTitlesServer').snapshot(player)
   T.reply(player,'WinterHomeProgress','titles',{chatTitles=titles,honor=W.honor(player),serverTime=getTimestamp()});return true
  end
  if cmd=='adminTitles' or cmd=='removeTitle' or cmd=='grantTitle' then
   if not W.isTitleAdmin(player) then return false,'admin_required' end
   -- Resolve online usernames through existing SteamID binding, never a client ID.
   local players=getOnlinePlayers and getOnlinePlayers()
   local target
   if players then for i=0,players:size()-1 do
    local p=players:get(i)
    if p:getUsername()==args.username then target=p;W.bind(p);break end
   end end
   if player:getUsername()==args.username then target=player;W.bind(player) end
   if cmd=='adminTitles' then
    local allowed,result,rows,catalog=W.adminTitles(player,args.username)
    T.reply(player,'WinterHomeProgress','adminTitles',{ok=allowed,code=result,username=args.username,titles=rows or {},catalog=catalog or {},action=args.action=='add' and 'add' or 'remove'})
    return allowed,result
   end
   if cmd=='grantTitle' then
    local granted,result=W.grantTitle(player,args.username,args.board,args.rank)
    if granted and target then reply(target,true,result,nil,'grantTitle') end
    T.reply(player,'WinterHomeProgress','adminTitleGranted',{ok=granted,code=result,username=args.username})
    return granted,result
   end
   local removed,result=W.removeTitle(player,args.username,args.key)
   if removed and target then reply(target,true,result,nil,'removeTitle') end
   T.reply(player,'WinterHomeProgress','adminTitleRemoved',{ok=removed,code=result,username=args.username})
   return removed,result
  end
  if cmd=='status' or cmd=='guildStatus' then return true end
  if cmd=='equip' then return W.equip(player,args.key,args.category) end
  if cmd=='claimAll' then return R.claimAll(player) end
  if cmd=='pack' then return R.claimPack(player,args.tier) end
  if cmd=='claim' and type(args.key)=='string' and #args.key<64 then
   local h=W.honor(player);local t=h and h.titles[args.key]
   local rewards=F.reload().weeklyRewards
   local amount=t and rewards[t.board] and rewards[t.board][tostring(t.rank)]
   if amount==false then amount=nil end
   return W.claim(player,args.key,amount,F.reload().weeklyCurrencies and F.reload().weeklyCurrencies[t.board])
  end
  return false,'invalid_request'
 end)
 if not ok then print('[WinterHome] reward request failed: '..tostring(success));success=false;code='storage_or_delivery_error' end
 -- Initial title snapshot already replied; do not send a second honor/pack packet.
 if ok and cmd=='titles' then return end
 reply(player,success,code,results,cmd)
end
T.registerServer('WinterHomeProgress',command,function()F.reload(true)end)
Events.OnClientCommand.Add(command)
return R
