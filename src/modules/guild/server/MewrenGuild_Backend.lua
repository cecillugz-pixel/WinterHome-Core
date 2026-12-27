if isClient() and not isServer() then return end
require 'MewrenGuild_Shared'
MewrenGuildServer=MewrenGuildServer or {}
local S=MewrenGuildServer
if S._booted then return end
local G=MewrenGuild
local W=require 'WinterHome/WH_Progress'
require 'WinterHome/WH_Rewards'
local Store=require 'WinterHome/WH_Store'
local Contributions=require 'MewrenGuild/MewrenGuild_Contributions'
local function isAdmin(player)return player and player.getAccessLevel and tostring(player:getAccessLevel()):lower()=='admin' or false end
local WH_Storage=require 'Core/WH_Storage'
local _guildDb=nil
local _guildDirty=false
local function saveGuildDb()
 if not _guildDb then return true end
 local ok,err=WH_Storage.saveDomainTable('guild','registry',_guildDb)
 if ok then _guildDirty=false end
 return ok,err
end
S.saveDb=saveGuildDb
S.resetCache=function() _guildDb=nil; _guildDirty=false end
local function db()
 if not _guildDb then
  local loaded,srcTag,err=WH_Storage.loadDomainTable('guild','registry',G.DATA_KEY,function() return {} end)
  if err or type(loaded)~='table' then error('guild_storage_load_failed: '..tostring(err)) end
  _guildDb=loaded
  if srcTag=='legacy_gmd' then
   local okS,sErr=saveGuildDb()
   if not okS then _guildDb=nil; error('guild_storage_migrate_failed: '..tostring(sErr)) end
  end
 end
 local t=_guildDb
 t.guilds=type(t.guilds)=='table' and t.guilds or {}
 t.requests=type(t.requests)=='table' and t.requests or {}
 t.dailyAccounts=type(t.dailyAccounts)=='table' and t.dailyAccounts or {}
 t.shopAccounts=type(t.shopAccounts)=='table' and t.shopAccounts or {}
 t.shopSold=type(t.shopSold)=='table' and t.shopSold or {}
 t.offlineWallets=type(t.offlineWallets)=='table' and t.offlineWallets or {}
 t.offlineGuilds=type(t.offlineGuilds)=='table' and t.offlineGuilds or {}
 t.pendingCreates=type(t.pendingCreates)=='table' and t.pendingCreates or {}
 return t
end
local function touch(immediate)
 _guildDirty=true
 if immediate==true then
  saveGuildDb()
 end
end
G.getRegistry=db
G.saveRegistry=touch
if Events and Events.EveryOneMinute then
 Events.EveryOneMinute.Add(function() if _guildDirty then saveGuildDb() end end)
end
if Events and Events.OnSave then
 Events.OnSave.Add(function() if _guildDirty or _guildDb then saveGuildDb() end end)
end
-- Keep writable configuration under one mod-owned Lua-cache subdirectory.
-- B42 accepts .txt for generated files; the contents remain tab-separated.
local SHOP_FILE='MewrenGuild/MewrenGuildShop.txt'
local LEGACY_SHOP_FILE='MewrenGuildShop.tsv'
local SHOP_HEADER='# id\titem_type\tcount\tprice\tlimit\tstock\n'
-- One bounded journal per character, with one pending operation, two
-- cumulative currency totals and today's purchase counts. No tick or scan.
local function currencyShopReady()
 local ok,cur=pcall(require,'Core/WH_Currency')
 return ok and type(cur)=='table' and type(cur.reconcileGuildShop)=='function'
end
local function shopInteger(n)
 return type(n)=='number' and n>=0 and n==math.floor(n) and n<=9007199254740991
end
local function currencyJournal(user)
 local key='guild_currency_shop_'..Store.characterKey(user)
 local row=Store.load(key,{username=user,totals={recipePages=0,researchData=0},items={}})
 assert(not row.broken and row.username==user,'currency shop ledger unavailable')
 assert(type(row.totals)=='table' and type(row.items)=='table','invalid currency shop ledger')
 for _,spec in pairs(G.SHOP_CURRENCIES) do
  assert(shopInteger(row.totals[spec.field]),'invalid currency total')
 end
 if row.pending then
  local p=row.pending
  assert(type(p)=='table','invalid currency shop pending')
  local spec=G.SHOP_CURRENCIES[p.itemType]
  assert(shopInteger(p.token) and p.token>0 and shopInteger(p.day)
   and shopInteger(p.count) and p.count>0 and p.count<=100 and spec and spec.field==p.currency
   and type(p.id)=='string' and type(p.ledgerKey)=='string','invalid currency shop pending')
  if Contributions.shopDebitStatus(p.ledgerKey,user,p.token) then
   assert(not row.day or row.day<=p.day,'currency shop day moved backwards')
   if row.day~=p.day then row.day=p.day;row.items={} end
   local total=row.totals[p.currency]+p.count
   local used=(row.items[p.id] or 0)+1
   assert(shopInteger(total) and shopInteger(used),'currency shop total overflow')
   row.totals[p.currency]=total;row.items[p.id]=used
  end
  row.pending=nil
  Store.save(key,row)
 end
 return row,key
end
-- Server-only interface: Weapons reconciles the durable entitlement with
-- a watermark stored in the same account bucket as the actual balance.
function S.currencyShopTotals(user)
 local row=currencyJournal(user)
 return row.totals
end
-- Pure read-only counterpart for dry_run / reconciliation (ZERO Store.save() side-effects).
function S.currencyShopTotalsReadOnly(user)
 if type(user)~='string' or user=='' then return nil,'invalid_user' end
 local okKey,ck=pcall(Store.characterKey,user)
 if not okKey or not ck then return nil,'invalid_user' end
 local key='guild_currency_shop_'..ck
 local row,rErr=Store.loadReadOnly(key,{username=user,totals={recipePages=0,researchData=0},items={}})
 if rErr or type(row)~='table' then return nil,tostring(rErr or 'ledger_read_failed') end
 if row.broken or row.username~=user or type(row.totals)~='table' then
  return nil,'currency_shop_ledger_corrupt'
 end
 for _,spec in pairs(G.SHOP_CURRENCIES) do
  if not shopInteger(row.totals[spec.field]) then return nil,'invalid_currency_total' end
 end
 if row.pending~=nil then
  return nil,'currency_shop_pending_unresolved'
 end
 return { recipePages = row.totals.recipePages or 0, researchData = row.totals.researchData or 0 }, nil
end
local function readShopLines(reader)
 local lines={}
 local ok=pcall(function()
  while true do
   local line=reader:readLine()
   if line==nil then break end
   lines[#lines+1]=tostring(line)
   if #lines>250 then error('too many rows') end
  end
 end)
 pcall(function()reader:close()end)
 if not ok then print('[MewrenGuild] shop file read failed; keeping last valid catalog');return nil end
 return lines
end
local CANON_SHOP_FILE='guild/shop.txt'
local function openShopFile()
 local reader,srcTag=WH_Storage.openTextReader(CANON_SHOP_FILE,{SHOP_FILE,LEGACY_SHOP_FILE})
 if srcTag~='modstorage' and srcTag~='legacy_lua' and srcTag~='missing' then
  print('[MewrenGuild] cannot read '..CANON_SHOP_FILE..' ('..tostring(srcTag)..'); keeping last valid catalog');return nil
 end
 if reader and srcTag=='modstorage' then return reader end
 local legacyLines=reader and readShopLines(reader) or nil
 if reader and not legacyLines then return nil end
 local content=legacyLines and (#legacyLines>0 and table.concat(legacyLines,'\n') or '') or SHOP_HEADER:gsub('\n$','')
 local okW,wErr=WH_Storage.writeText(CANON_SHOP_FILE,content)
 if not okW then
  print('[MewrenGuild] shop initialization write failed: '..CANON_SHOP_FILE..' ('..tostring(wErr)..')');return nil
 end
 local newReader,newTag=WH_Storage.openTextReader(CANON_SHOP_FILE,nil)
 if not newReader or newTag~='modstorage' then
  print('[MewrenGuild] shop initialization could not be verified: '..CANON_SHOP_FILE);return nil
 end
 print('[MewrenGuild] '..(legacyLines and 'imported legacy shop into ' or 'created empty shop configuration: ')..CANON_SHOP_FILE)
 return newReader
end
-- Reload on state synchronization at most every 15 seconds, and before buys.
local shopLastRead=0
local function reloadShop(force)
 local now=G.now() or 0
 if not force and now>0 and now-shopLastRead<15 then return end
 shopLastRead=now
 local reader=openShopFile()
 if not reader then return end
 local lines=readShopLines(reader)
 if not lines then return end
 local catalog,seen={},{}
 for lineNo,line in ipairs(lines) do
  line=line:gsub('^\239\187\191','')
  if line:match('%S') and not line:match('^%s*#') then
   local columns={}
   for column in (line..'\t'):gmatch('(.-)\t') do columns[#columns+1]=column end
   if #columns~=6 then print('[MewrenGuild] shop row '..lineNo..' must have 6 tab-separated fields; keeping last valid catalog');return end
   local id,itemType=G.trim(columns[1]),G.trim(columns[2])
   local count,price,limit,stock=tonumber(columns[3]),tonumber(columns[4]),tonumber(columns[5]),tonumber(columns[6])
   local function integer(n,lo,hi) return n and n==math.floor(n) and n>=lo and n<=hi end
   if not id:match('^[%w_%-]+$') or #id>48 or seen[id]
      or not itemType:match('^[%w_]+%.[%w_]+$') or #itemType>100
      or not integer(count,1,100) or not integer(price,0,1000000)
      or not integer(limit,1,1000) or not integer(stock,-1,1000000000)
      or (itemType:match('^currency%.') and (not G.SHOP_CURRENCIES[itemType] or stock~=-1)) then
    print('[MewrenGuild] invalid shop row '..lineNo..'; keeping last valid catalog');return
   end
   seen[id]=true
   catalog[#catalog+1]={id=id,type=itemType,count=count,price=price,limit=limit,stock=stock}
   if #catalog>200 then print('[MewrenGuild] shop has more than 200 items; keeping last valid catalog');return end
  end
 end
 G.SHOP=catalog
end
local function shopById(id)
 for _,item in ipairs(G.SHOP) do if item.id==id then return item end end
end
local function meta(f)
 if not f then return nil end
 local name=G.factionName(f)
 local d=db();local m=d.guilds[name]
 if type(m)~='table' then
  -- Recover metadata after rename via another vanilla Faction UI.
  local owner=G.owner(f)
  for oldName,existing in pairs(d.guilds) do
   if oldName~=name and type(existing)=='table' and existing.owner==owner then
    m=existing;d.guilds[oldName]=nil;break
   end
  end
  if type(m)~='table' then
   m={reputation=0,manifesto='',contributions={},donations={},purchases={},ranks={},roles={}}
  end
  d.guilds[name]=m;touch()
 end
 if not m.progressId then
  local ids=Store.load('guild_ids',{next=0,names={}});ids.names=ids.names or {}
  if not ids.names[name] then ids.next=ids.next+1;ids.names[name]='guild_'..ids.next;Store.save('guild_ids',ids) end
  m.progressId=ids.names[name]
 end
 local progress=Store.load(m.progressId,{reputation=m.reputation or 0,tokens={}})
 m.reputation=progress.reputation
 m.owner=G.owner(f)
 m.contributions=type(m.contributions)=='table' and m.contributions or {}
 m.donations=type(m.donations)=='table' and m.donations or {}
 m.purchases=type(m.purchases)=='table' and m.purchases or {}
 m.ranks=type(m.ranks)=='table' and m.ranks or {}
 m.roles=type(m.roles)=='table' and m.roles or {}
 m.roles.officerApprove=m.roles.officerApprove~=false
 m.roles.officerKick=m.roles.officerKick==true
 m.roles.officerEditManifesto=m.roles.officerEditManifesto==true
 return m
end
-- Public character-panel source; use the same native membership and reputation
-- ledger as the actual guild XP effect. Never expose the private guild registry.
function S.characterBonus(player)
 local user=G.username(player)
 if db().pendingCreates[user] then return nil end
 local f=G.playerFaction(player);if not f then return nil end
 local m=meta(f);if not m then return nil end
 return {name=G.factionName(f),bonus=G.bonus(m.reputation or 0)/100}
end
local function guildInfo(f,m)
 local names={};for name in pairs(G.members(f))do names[#names+1]=name end;table.sort(names)
 return {guildName=G.factionName(f),owner=G.owner(f),memberCount=#names,level=G.level(m.reputation or 0),members={},unresolved=names}
end
W.refreshGuilds=function(rows)
 for id,row in pairs(rows) do
  local f=G.factionByName(row.guildName)
  if not f or meta(f).progressId~=id then
   local factions=Faction and Faction.getFactions and Faction.getFactions()
   if factions then for i=0,factions:size()-1 do
    local candidate=factions:get(i)
    if meta(candidate).progressId==id then f=candidate;break end
   end end
  end
  if f then
   local m=meta(f)
   if m.progressId==id then for k,v in pairs(guildInfo(f,m)) do row[k]=v end
   else row.members={};row.unresolved={} end
  else row.members={};row.unresolved={} end
 end
end
-- Pre-token-schema guild ledgers can contain reputation but no tokens field.
-- Missing means no receipts, NOT a broken ledger. Never replace a populated,
-- unexpected value: that could silently destroy pending credits.
local function reputationTokens(ledger,guildId)
 if ledger.tokens==nil then ledger.tokens={} end
 if type(ledger.tokens)~='table' then
  error('[MewrenGuild] unsupported reputation receipt ledger for '..tostring(guildId)..
   ' (tokens='..type(ledger.tokens)..'); original data preserved')
 end
 return ledger.tokens
end
local pushMembers
function S.addGuildReputation(guildId,amount,token,info,sourceWeek)
 if type(amount)~='number' or amount~=math.floor(amount) or amount<=0 or type(token)~='string' then return false,'invalid_reputation' end
 -- Delayed payments belong to their original calendar week, not the retry week.
 if sourceWeek~=nil and (type(sourceWeek)~='number' or sourceWeek~=math.floor(sourceWeek) or sourceWeek<0 or sourceWeek>W.week()) then return false,'invalid_reputation_week' end
 local ledger=Store.load(guildId,{reputation=0,tokens={}})
 local tokens=reputationTokens(ledger,guildId)
 local receipt=tokens[token]
 if receipt~=nil and type(receipt)~='table' then return false,'unsupported_reputation_receipt' end
 if receipt and (receipt.amount~=amount or (sourceWeek~=nil and receipt.week~=sourceWeek)) then return false,'reputation_receipt_conflict' end
 local leveledUp=false
 if not receipt then
  receipt={amount=amount,week=sourceWeek or W.week(),info=info};tokens[token]=receipt
  local before=G.level(ledger.reputation or 0)
  ledger.reputation=(tonumber(ledger.reputation) or 0)+amount;Store.save(guildId,ledger)
  leveledUp=(G.level(ledger.reputation)~=before)
 end
 if not receipt.weekCommitted then
  if receipt.week==W.week() then W.reputation(guildId,receipt.amount,receipt.info or info,token) end
  receipt.weekCommitted=true;receipt.info=nil;Store.save(guildId,ledger)
 end
 if leveledUp then
  if info and info.guildName then
   pcall(function()
    if isServer() and sendServerCommand then
     sendServerCommand(G.MODULE,'bonusChanged',{name=info.guildName})
     local f=G.factionByName(info.guildName)
     if f and pushMembers then pushMembers(f,nil) end
    elseif MewrenCharacterPanel and MewrenCharacterPanel.BonusClient then
     MewrenCharacterPanel.BonusClient.request()
    end
   end)
  end
 end
 return true
end
function S.addReputation(player,amount,token)
 local f=G.playerFaction(player);if not f then return false,'no_guild' end
 local m=meta(f)
 local ok,why=S.addGuildReputation(m.progressId,amount,token,guildInfo(f,m))
 m.reputation=Store.load(m.progressId,{}).reputation;touch();if pushMembers then pcall(pushMembers,f,player and player:getUsername()) end;return ok,why
end
function S.recoverReputation()
 local ids=Store.load('guild_ids',{next=0,names={}})
 if type(ids.names)~='table' then
  error('[MewrenGuild] guild name registry is not a table; original data preserved')
 end
 local closingWeek=Store.load('weeks',{week=W.week(),players={},guilds={}}).week
 for _,id in pairs(ids.names) do
  local ledger=Store.load(id,{reputation=0,tokens={}})
  local tokens=reputationTokens(ledger,id)
  for token,receipt in pairs(tokens) do
   if type(receipt)=='table' then
    if not receipt.weekCommitted and receipt.week==closingWeek then
     -- W.reputation persists weekly deduplication before the guild receipt
     -- is marked committed; retries never credit the same token twice.
     W.reputation(id,receipt.amount,receipt.info,token)
     receipt.weekCommitted=true
     receipt.info=nil
     Store.save(id,ledger)
    end
   elseif receipt~=true then
    -- A legacy 'true' dedupe marker has no amount/week to replay.
    -- Any unknown receipt blocks settlement, preserving original data.
    error('[MewrenGuild] unsupported reputation receipt for '..tostring(id)..
     '; original data preserved')
   end
  end
 end
end
W.beforeRotate=S.recoverReputation
function S.weeklyActivity(player)
 local f=G.playerFaction(player);return f and W.guildActivity(meta(f).progressId) or 0
end
local function rank(f,m,user)
 if user==G.owner(f) then return 'owner' end
 return m.ranks[user]=='officer' and 'officer' or 'member'
end
local function can(f,m,user,action)
 local r=rank(f,m,user)
 if r=='owner' then return true end
 if r~='officer' then return false end
 if action=='approve' then return m.roles.officerApprove end
 if action=='kick' then return m.roles.officerKick end
 if action=='manifesto' then return m.roles.officerEditManifesto end
 return false
end
local function account(m,user)
 return Contributions.open(m,user)
end
local function saveContribution(m,user)
 Contributions.save(m,user)
end
local function donationAccount(m,user,id)
 local first=tonumber(db().dailyAccounts[user]);local second=m and tonumber(m.donations[user])
 local day=first and second and math.max(first,second) or first or second
 local _,legacyId
 if m then _,legacyId=Contributions.characterLedgerKey(m,user,id) end
 return Contributions.donation(user,id,day,legacyId)
end
function S.donationState(player)
 local user=G.username(player);if user=='' then return nil,nil,nil end
 local f=G.playerFaction(player);local row,key=donationAccount(f and meta(f),user)
 return row,key,user
end
function S.characterReference(player)
 local f=G.playerFaction(player);if not f then return nil end
 local user=G.username(player);local key,legacyId=Contributions.characterLedgerKey(meta(f),user)
 return {username=user,key=key,legacyId=legacyId}
end
local function factionList()
 local out={}
 local ok,list=false,nil
 if Faction and Faction.getFactions then ok,list=pcall(function() return Faction.getFactions() end) end
 if ok and list then
  local good,size=pcall(function() return list:size() end)
  if good then
   for i=0,size-1 do
    local okF,f=pcall(function() return list:get(i) end)
    if okF and f then out[#out+1]=f end
   end
  end
 end
 if not isClient() then
  for _,f in ipairs(G.offlineAllFactions()) do out[#out+1]=f end
 end
 return out
end
local function public(f)
 local m=meta(f)
 local n=0;for _ in pairs(G.members(f)) do n=n+1 end
 return {name=G.factionName(f),tag=G.factionTag(f),owner=G.owner(f),members=n,reputation=m.reputation or 0,level=G.level(m.reputation or 0),cap=G.cap(m.reputation or 0)}
end
local function cleanApplicants(name)
 local requests=db().requests
 requests[name]=type(requests[name])=='table' and requests[name] or {}
 return requests[name]
end
local function nativeRecord(f)
 local members={};for user in pairs(G.members(f)) do members[#members+1]=user end
 table.sort(members)
 local record={name=G.factionName(f),owner=G.owner(f),tag=G.factionTag(f),members=members}
 if f.getTagColor then
  pcall(function()
   local color=f:getTagColor()
   if color then record.color={r=color:getR(),g=color:getG(),b=color:getB()} end
  end)
 end
 return record
end
local function pendingName(name)
 for _,pending in pairs(db().pendingCreates) do if pending.name==name then return true end end
 return false
end
local function snapshot(player)
 reloadShop(false)
 local user=G.username(player)
 local f=G.playerFaction(player)
 local pending=db().pendingCreates[user]
 if pending then f=nil end
 local localWallet=nil
 local isSolo=not isClient() and not isServer()
 if isSolo and not (YeseMarketServer and YeseMarketServer.Pay) then
  localWallet=math.floor(tonumber(db().offlineWallets[user]) or 0)
 end
 local marketCoins=nil
 if YeseMarketServer and type(YeseMarketServer.GetCoins)=='function' then
  local success,bal=pcall(YeseMarketServer.GetCoins,player)
  if success and bal~=nil then marketCoins=math.floor(tonumber(bal) or 0) end

 end
 local economyAvailable=localWallet~=nil or (YeseMarketServer and type(YeseMarketServer.Pay)=='function' and type(YeseMarketServer.GetCoins)=='function' and type(YeseMarketServer.AddCoins)=='function') or false
 local data={username=user,solo=isSolo,wallet=localWallet or marketCoins,usesSoloWallet=(localWallet~=nil),pendingCreate=pending~=nil,synced=true,economyAvailable=economyAvailable,config={createCost=G.config('CreateCost',500,0,1000000),renameCost=G.config('RenameCost',500,0,1000000),tagCost=G.config('TagChangeCost',500,0,1000000),cost=100,contribution=10,reputation=100},guilds={},shop={}}
 for _,item in ipairs(G.SHOP) do
  local sold=math.max(0,math.floor(tonumber(db().shopSold[item.id]) or 0))
  data.shop[#data.shop+1]={id=item.id,type=item.type,count=item.count,price=item.price,limit=item.limit,
   remaining=item.stock<0 and -1 or math.max(0,item.stock-sold),unavailable=G.SHOP_CURRENCIES[item.type]~=nil and not currencyShopReady() or nil}
 end
 data.creationAvailable=true
 if isServer() and Faction and Faction.canCreateFaction and not pending then
  local ok,allowed=pcall(Faction.canCreateFaction,player)
  data.creationAvailable=ok and allowed==true
 end
 for _,other in ipairs(factionList()) do
  if not pendingName(G.factionName(other)) then
   local row=public(other)
   row.applied=(db().requests[row.name] or {})[user]~=nil
   data.guilds[#data.guilds+1]=row
  end
 end
 table.sort(data.guilds,function(a,b)return tostring(a.name)<tostring(b.name) end)
 if f then
  local m=meta(f);local people={}
  for member in pairs(G.members(f)) do
   local c=account(m,member)
   people[#people+1]={name=member,rank=rank(f,m,member),total=c.total,weekly=c.weekly,pendingRecovery=c.pendingRecovery}
  end
  table.sort(people,function(a,b)
   if a.rank~=b.rank then return a.rank=='owner' or (a.rank=='officer' and b.rank~='owner') end
   return a.name<b.name
  end)
  local me=account(m,user)
  local donation=donationAccount(m,user)
  data.weeklyActivity=W.guildActivity(m.progressId)
  local globalShop=db().shopAccounts[user]
  local availablePurchases={}
  if type(globalShop)=='table' and globalShop.day==G.dayKey() then
   for id,count in pairs(globalShop.items or {}) do
    availablePurchases[id]={day=G.dayKey(),used=count}
   end
  end
  local currencyRows=false
  for _,item in ipairs(data.shop) do
   if G.SHOP_CURRENCIES[item.type] then currencyRows=true;break end
  end
  if currencyRows and currencyShopReady() then
   local ok,journal=pcall(currencyJournal,user)
   if ok and journal.day==G.dayKey() then
    for _,item in ipairs(data.shop) do
     if G.SHOP_CURRENCIES[item.type] then
      availablePurchases[item.id]={day=journal.day,used=math.max(journal.items[item.id] or 0,(availablePurchases[item.id] or {}).used or 0)}
     end
    end
   elseif not ok then
    for _,item in ipairs(data.shop) do if G.SHOP_CURRENCIES[item.type] then item.unavailable=true end end
   end
  end
  local applications={}
  if can(f,m,user,'approve') then
   for applicant,request in pairs(cleanApplicants(G.factionName(f))) do
    applications[#applications+1]={name=applicant,message=request.message or ''}
   end
   table.sort(applications,function(a,b)return a.name<b.name end)
  end
  data.nativeFaction=nativeRecord(f)
  data.mine={name=G.factionName(f),tag=G.factionTag(f),owner=G.owner(f),
   manifesto=m.manifesto or '',reputation=m.reputation or 0,level=G.level(m.reputation or 0),
   cap=G.cap(m.reputation or 0),members=people,me=me,
   dayDonated=((donation and donation.day==G.dayKey()) or m.donations[user]==G.dayKey() or db().dailyAccounts[user]==G.dayKey()) or false,
   donationPendingPaid=(type(donation and donation.pending)=='table' and donation.pending.paid==true),
   donationNeedsReview=(donation and donation.pending~=nil and not (type(donation.pending)=='table' and donation.pending.paid==true)) or false,
   applications=applications,canManage=can(f,m,user,'approve') or can(f,m,user,'kick') or can(f,m,user,'manifesto') or can(f,m,user,'settings'),
   rank=rank(f,m,user),permissions={approve=can(f,m,user,'approve'),kick=can(f,m,user,'kick'),
    manifesto=can(f,m,user,'manifesto')},roles=m.roles,
   purchases=availablePurchases,today=G.dayKey(),offlineFaction=f._mewrenOffline==true}
 end
 return data
end
local reply
pushMembers=function(f,excludeUser)
 if not f or not isServer() or not getOnlinePlayers or not reply then return end
 local list=getOnlinePlayers()
 if not list then return end
 for i=0,list:size()-1 do
  local p=list:get(i)
  local u=p and p:getUsername()
  if u and u~=excludeUser and G.isMember(f,u) then pcall(reply,p,true,'') end
 end
end
reply=function(player,ok,message)
 if not player then return end
 local result={ok=ok==true,message=tostring(message or ''),state=snapshot(player)}
 if not isClient() and MewrenGuildClient then
  MewrenGuildClient.receive('state',result)
 elseif sendServerCommand then
  sendServerCommand(player,G.MODULE,'state',result)
 elseif MewrenGuildClient then
  MewrenGuildClient.receive('state',result)
 end
end
local function syncNative(f,removed)
 if not removed then local m=meta(f);W.updateGuildInfo(m.progressId,guildInfo(f,m)) end
 if f.syncFaction and not removed then
  local ok,err=pcall(function() f:syncFaction() end)
  if not ok then print('[MewrenGuild] faction sync failed: '..tostring(err)) end
 end
 -- B42.20 no longer exposes syncFaction. Mirror server-owned membership
 -- into the native client Faction registry; no invitation packet is needed.
 if isServer() and sendServerCommand then
  local record=nativeRecord(f);record.removed=removed==true
  sendServerCommand(G.MODULE,'nativeFaction',record)
 elseif MewrenCharacterPanel and MewrenCharacterPanel.BonusClient then
  MewrenCharacterPanel.BonusClient.request()
 end
end
local function removeNative(f)
 local ok=pcall(function()
  if f.removeFaction then f:removeFaction()
  elseif Faction and Faction.getFactions then Faction.getFactions():remove(f)
  else error('native faction removal unavailable') end
 end)
 if ok then syncNative(f,true) end
 return ok
end
local function clearApplications(user)
 for _,requests in pairs(db().requests) do if type(requests)=='table' then requests[user]=nil end end
end
local function creationFunds(player,cost)
 if cost==0 then return true end
 local state=snapshot(player)
 if not state.economyAvailable then return false,G.tr('IGUI_MewrenGuild_EconomyUnavailable') end
 if state.wallet==nil or state.wallet<cost then return false,G.tr('IGUI_MewrenGuild_InsufficientFunds') end
 return true
end
local function marketPay(player,amount)
 if amount==0 then return true end
 if not isClient() and not isServer() and not (YeseMarketServer and YeseMarketServer.Pay) then
  local user=G.username(player)
  local ledger=db().offlineWallets
  local balance=math.floor(tonumber(ledger[user]) or 0)
  if balance<amount then return false,G.tr('IGUI_MewrenGuild_InsufficientFunds') end
  ledger[user]=balance-amount
  touch()
  return true
 end
 local s=YeseMarketServer
 if not s or type(s.Pay)~='function' then return false,G.tr('IGUI_MewrenGuild_EconomyUnavailable') end
 local ok,result=pcall(function() return s.Pay(player,amount) end)
 return ok and result==true, ok and G.tr('IGUI_MewrenGuild_InsufficientFunds') or G.tr('IGUI_MewrenGuild_EconomyUnavailable')
end
local function creationPayment(player,cost)
 local before=snapshot(player).wallet
 local paid,message=marketPay(player,cost)
 if not paid and cost>0 and before~=nil and YeseMarketServer and type(YeseMarketServer.AddCoins)=='function' then
  -- Pay() can throw during its balance transmission after subtracting coins.
  -- Restore only the observed subtraction, using the market's own API.
  local after=snapshot(player).wallet
  if after~=nil and after<before then
   pcall(YeseMarketServer.AddCoins,player,before-after)
   if snapshot(player).wallet~=before then print('[MewrenGuild] creation payment rollback failed for '..G.username(player)) end
  end
 end
 return paid,message
end
local function abortCreation(player,pending,message)
 local f=G.playerFaction(player)
 if f and G.factionName(f)==pending.name and G.owner(f)==G.username(player) then
  if isServer() then sendServerCommand(player,G.MODULE,'abortNativeCreate',{name=pending.name}) end
  removeNative(f)
 end
 db().pendingCreates[G.username(player)]=nil;touch()
 reply(player,false,message)
end
local function finishCreation(player)
 local user=G.username(player);local pending=db().pendingCreates[user]
 if not pending then
  if G.playerFaction(player) then reply(player,true,'') else reply(player,false,G.tr('IGUI_MewrenGuild_NoPendingCreate')) end
  return
 end
 local f=G.playerFaction(player)
 if getTimestamp and getTimestamp()>pending.expires then
  abortCreation(player,pending,G.tr('IGUI_MewrenGuild_CreateFailed'));return
 end
 if f and G.factionName(f)==pending.name and G.owner(f)==user and G.factionTag(f)~=pending.tag then
  -- The mod requires a tag from day one, even when vanilla's optional-tag
  -- member threshold would prevent its creation dialog from being used.
  local ok=pcall(function() f:setTag(pending.tag) end)
  if not ok or G.factionTag(f)~=pending.tag then
   abortCreation(player,pending,G.tr('IGUI_MewrenGuild_CreateFailed'));return
  end
 end
 if not f or G.factionName(f)~=pending.name or G.owner(f)~=user or G.factionTag(f)~=pending.tag then
  reply(player,true,G.tr('IGUI_MewrenGuild_Creating'));return
 end
 -- Native entity + required tag must both exist before any payment.
 local enough,message=creationFunds(player,pending.cost)
 if not enough then abortCreation(player,pending,message);return end
 local paid,err=creationPayment(player,pending.cost)
 if not paid then abortCreation(player,pending,err);return end
 db().pendingCreates[user]=nil
 meta(f).owner=user;clearApplications(user);touch(true)
 syncNative(f);reply(player,true,G.tr('IGUI_MewrenGuild_CreateSuccess'))
end
local function purchaseCurrency(player,m,user,item)
 if not currencyShopReady() then return false,G.tr('IGUI_MewrenGuild_ShopCurrencyUnavailable') end
 local date=G.dayKey()
 if not date then return false,G.tr("IGUI_MewrenGuild_V021_2129089e832d") end
 local safe,ok,message=pcall(function()
  local cur=require 'Core/WH_Currency'
  local state=cur.reconcileGuildShop(player)
  if not state then return false,G.tr('IGUI_MewrenGuild_ShopCurrencyUnavailable') end
  local row,key=currencyJournal(user)
  assert(not row.day or row.day<=date,'currency shop day moved backwards')
  local used=row.day==date and (row.items[item.id] or 0) or 0
  local global=db().shopAccounts[user]
  if global and global.day==date then used=math.max(used,tonumber((global.items or {})[item.id]) or 0) end
  if used>=item.limit then return false,G.tr("IGUI_MewrenGuild_V021_1c9cb48727a3") end
  local a=account(m,user)
  if a.available<item.price then return false,G.tr("IGUI_MewrenGuild_V021_2cc0598bb43e") end
  local currency=G.SHOP_CURRENCIES[item.type].field
  local expected=row.totals[currency]+item.count
  assert(shopInteger(expected) and shopInteger((state[currency] or 0)+item.count),'currency shop overflow')
  local ledgerKey=Contributions.characterLedgerKey(m,user)
  local token=row.seq+1
  assert(shopInteger(token),'currency shop token overflow')
  row.pending={token=token,day=date,id=item.id,itemType=item.type,currency=currency,count=item.count,ledgerKey=ledgerKey}
  Store.save(key,row)
  if not Contributions.debitShopCurrency(m,user,item.price,token) then
   currencyJournal(user)
   return false,G.tr("IGUI_MewrenGuild_V021_2cc0598bb43e")
  end
  -- account() first completes the proved debit journal, then reconciles
  -- the balance. A sync failure cannot cause an additional grant.
  local credited=cur.reconcileGuildShop(player)
  assert(credited and credited.guildShopGranted and credited.guildShopGranted[currency]==expected and row.totals[currency]==expected and not row.pending,'currency shop credit pending')
  pcall(cur.syncClient,player)
  if WHG_R1Service and type(WHG_R1Service.send)=='function' then
   local sent,err=pcall(WHG_R1Service.send,player)
   if not sent then print('[MewrenGuild] currency credited; sync failed: '..tostring(err)) end
  end
  pcall(function()
   local bridge = require "MewrenActivity/MAC_HandbookBridge"
   if bridge and type(bridge.emit) == "function" then
    bridge.emit("guild", player, "GUILD_SHOP_PURCHASED", { itemId = item.id, kind = "currency" })
   end
  end)
  return true,G.tr('IGUI_MewrenGuild_ShopCurrencySuccess')
 end)
 if not safe then
  print('[MewrenGuild] currency shop recovery required for '..user..': '..tostring(ok))
  return false,G.tr('IGUI_MewrenGuild_ShopCurrencyReview')
 end
 return ok,message
end
local function purchase(player,m,user,item)
 if G.SHOP_CURRENCIES[item.type] then return purchaseCurrency(player,m,user,item) end
 local a=account(m,user)
 local date=G.dayKey()
 if not date then return false,G.tr("IGUI_MewrenGuild_V021_2129089e832d") end
 local entries=m.purchases[user]
 if type(entries)~='table' then entries={};m.purchases[user]=entries end
 local purchased=entries[item.id]
 if type(purchased)~='table' or purchased.day~=date then purchased={day=date,used=0};entries[item.id]=purchased end
 local global=db().shopAccounts[user]
 if type(global)~='table' or global.day~=date then global={day=date,items={}};db().shopAccounts[user]=global end
 local globalCount=math.max(0,math.floor(tonumber(global.items[item.id]) or 0))
 if globalCount >= item.limit or purchased.used >= item.limit then return false,G.tr("IGUI_MewrenGuild_V021_1c9cb48727a3") end
 local sold=math.max(0,math.floor(tonumber(db().shopSold[item.id]) or 0))
 if item.stock>=0 and sold>=item.stock then return false,G.tr('IGUI_MewrenGuild_ShopOutOfStock') end
 if a.available<item.price then return false,G.tr("IGUI_MewrenGuild_V021_2cc0598bb43e") end
 -- Verify the item exists before any mutation; never trust client item IDs/prices.
 local sm=getScriptManager and getScriptManager()
 local found=nil
 if sm and sm.FindItem then
  local ok,result=pcall(function() return sm:FindItem(item.type) end)
  if ok then found=result end
 end
 if not found then return false,G.tr('IGUI_MewrenGuild_MissingItem') end
 local inv=player and player.getInventory and player:getInventory()
 if not inv then return false,G.tr("IGUI_MewrenGuild_V021_ba2bd96c5723") end
 -- First grant the item, only charge after successful creation.
 local added={}
 for i=1,item.count do
  local ok,obj=pcall(function() return inv:AddItem(item.type) end)
  if not ok or not obj then
   for _,created in ipairs(added) do pcall(function() inv:Remove(created) end) end
   return false,G.tr("IGUI_MewrenGuild_V021_14da641d2a1d")
  end
  added[#added+1]=obj
 end
 a.available=a.available-item.price
 saveContribution(m,user)
 purchased.used=purchased.used+1
 global.items[item.id]=globalCount+1
 db().shopSold[item.id]=sold+1
 -- Keep inventory addition authoritative, using the trading station sync utility if present.
 if isServer() then
  for _,obj in ipairs(added) do
   if YeseMarketServer and type(YeseMarketServer.SyncInventoryAdd)=='function' then
    pcall(YeseMarketServer.SyncInventoryAdd,player,obj)
   elseif type(sendAddItemToContainer)=='function' then
    pcall(sendAddItemToContainer,inv,obj)
   end
  end
 end
 pcall(function()
  local bridge = require "MewrenActivity/MAC_HandbookBridge"
  if bridge and type(bridge.emit) == "function" then
   bridge.emit("guild", player, "GUILD_SHOP_PURCHASED", { itemId = item.id, itemType = item.type })
  end
 end)
 return true,G.tr("IGUI_MewrenGuild_V021_18af41bddef2")..item.type
end
function S.captureGuild(player)
 local f=G.playerFaction(player);if not f then return nil end
 local m=meta(f);return {id=m.progressId,info=guildInfo(f,m)}
end
local donationEventWarnCount={}
local function logDonationEventFailure(user,reason)
 local key=tostring(user)..':'..tostring(reason)
 local n=(donationEventWarnCount[key] or 0)+1
 donationEventWarnCount[key]=n
 if n<=3 then
  print('[MewrenGuild] handbook donation event failed character='..tostring(user)..' reason='..tostring(reason)..' count='..tostring(n))
 end
end
function S.finishDonation(id,donations,actorPlayer)
 local pending=donations.pending
 if type(pending)~='table' or pending.paid~=true then return false,'review_required' end
 if type(pending.day)~='number' or pending.day~=math.floor(pending.day) or pending.day<0 then return false,'invalid_donation_day' end
 local expectedWeek=math.floor((pending.day-4)/7)
 if pending.week~=nil and pending.week~=expectedWeek then return false,'donation_week_mismatch' end
 -- A pre-R17 paid receipt has no character owner. Never guess from the
 -- currently connected alt; retain the paid receipt for reviewed recovery.
 local user=pending.username
 if not user or donations.username~=user or donations.characterSchema~=2 or (id~=nil and id~=user) then return false,'character_recovery_required' end
 local target
 for _,candidate in pairs(db().guilds)do if candidate.progressId==pending.guild then target=candidate;break end end
 if not target then return false,'guild_not_found' end
 Contributions.creditDonation(target,user,nil,pending.day,pending.week)
 local token=pending.reputationToken or ('donation-role:'..Contributions.legacyKey(user)..':'..tostring(pending.day))
 local ok,code=S.addGuildReputation(pending.guild,100,token,pending.info,pending.week or expectedWeek)
 if not ok then return false,code end
 donations.day=pending.day;donations.lastUsername=user;donations.lastGuild=pending.guild;donations.pending=nil;Store.save(Contributions.donationKey(user),donations)
 target.donations=target.donations or {};target.donations[user]=donations.day;db().dailyAccounts[user]=donations.day;touch()
 local pl=nil
 if actorPlayer and type(actorPlayer.getUsername)=='function' then
  local okU,actorUser=pcall(actorPlayer.getUsername,actorPlayer)
  if okU and actorUser==user then pl=actorPlayer end
 end
 if not pl and getPlayerFromUsername then
  local okF,found=pcall(getPlayerFromUsername,user)
  if okF and found then pl=found end
 end
 if not pl then
  logDonationEventFailure(user,'player_not_found')
 else
  local okCall,emitted,emitErr=pcall(function()
   local bridge = require "MewrenActivity/MAC_HandbookBridge"
   if not bridge or type(bridge.emit) ~= "function" then return false,'bridge_unavailable' end
   return bridge.emit("guild", pl, "GUILD_DONATED", { guild = pending.guild, day = pending.day })
  end)
  if not okCall then
   logDonationEventFailure(user,tostring(emitted))
  elseif emitted==false then
   logDonationEventFailure(user,tostring(emitErr or 'emit_failed'))
  end
 end
 return true
end
-- Retry only proved-paid receipts during player synchronization; never charge again.
-- Keep unresolved receipts for review and throttle repeated failures.
local donationResumeAttempts={}
local function resumePaidDonation(player)
 local donations,_,user=S.donationState(player)
 local pending=donations and donations.pending
 if type(pending)~='table' or pending.paid~=true then return end
 local now=G.now() or 0
 local token=tostring(pending.reputationToken or pending.day or '')..':'..tostring(pending.guild or '')
 local last=donationResumeAttempts[user]
 if last and last.token==token and now>=last.at and now-last.at<600 then return end
 donationResumeAttempts[user]={token=token,at=now}
 local safe,ok,why=pcall(S.finishDonation,user,donations,player)
 if not safe or not ok then
  print('[MewrenGuild] paid donation requires review character='..tostring(user)..' day='..tostring(pending.day)..' reason='..tostring(safe and why or ok))
  return
 end
 local f=G.playerFaction(player)
 if f then local m=meta(f);m.reputation=Store.load(m.progressId,{}).reputation end
 print('[MewrenGuild] resumed paid donation character='..tostring(user)..' day='..tostring(pending.day))
end
local ContributionRecovery=require 'MewrenGuild/MewrenGuild_ContributionRecovery'
local function recoveryTarget(args)
 if type(args)~='table' or type(args.guild)~='string' or type(args.username)~='string' then return nil,nil,'invalid_request' end
 local f=G.factionByName(args.guild);if not f then return nil,nil,'guild_not_found' end
 local m=meta(f)
 if not G.validText(args.username,100) then return nil,nil,'invalid_request' end
 if args.guildId~=m.progressId then return nil,nil,'recovery_identity_changed' end
 return m,nil
end
function S.exportContributionRecovery()
 return ContributionRecovery.export(db().guilds)
end
function S.previewContributionRecovery(actor,args)
 if not isAdmin(actor) then return nil,'admin_required' end
 local m,id,err=recoveryTarget(args);if not m then return nil,err end
 return Contributions.preview(m,args.username,id)
end
local function applyContributionRecovery(args,actor)
 local m,id,err=recoveryTarget(args);if not m then return false,err end
 local request=require('MewrenActivity/Tasks/MAT_Core').copy(args)
 request.actor=actor and actor:getUsername() or 'server-approved-file'
 if request.mode=='transfer_character' or request.mode=='transfer_character_role' then return Contributions.transfer(m,args.username,request) end
 return Contributions.apply(m,args.username,id,request)
end
function S.applyContributionRecovery(actor,args)
 if not isAdmin(actor) then return false,'admin_required' end
 return applyContributionRecovery(args,actor)
end
function S.runContributionRecoveryFile(actor)
 if not isAdmin(actor) then return false,'admin_required' end
 -- Keep a fresh diagnostic backup before the explicitly requested operation.
 S.exportContributionRecovery()
 local path,report=ContributionRecovery.applyFile(function(entry)return applyContributionRecovery(entry,actor)end)
 if not path then return false,'IGUI_MewrenGuild_RecoveryFileMissing' end
 local restored,review=0,0
 for _,entry in ipairs(report.entries) do
  if entry.ok and entry.code=='recovered' then restored=restored+1 elseif not entry.ok then review=review+1 end
 end
 print('[MewrenGuild] admin contribution recovery by '..actor:getUsername()..': '..path)
 if report.needsReview then
  local latest=S.exportContributionRecovery()
  print('[MewrenGuild] updated contribution diagnostics for review: '..latest)
 end
 return true,G.tr('IGUI_MewrenGuild_RecoveryDone')..' '..restored..' / '..G.tr('IGUI_MewrenGuild_RecoveryReview')..' '..review
end
local recoveryExported=false
local function startContributionRecovery()
 if recoveryExported then return end
 -- Startup only exports diagnostics. It NEVER executes a recovery file.
 local ok,path=pcall(S.exportContributionRecovery)
 if not ok then print('[MewrenGuild] contribution backup failed: '..tostring(path));return end
 recoveryExported=true
 print('[MewrenGuild] contribution diagnostic backup: '..tostring(path))
end
local recoveryRates=setmetatable({},{__mode='k'})
if Events.OnServerStarted then Events.OnServerStarted.Add(startContributionRecovery) end
if Events.OnGameStart then Events.OnGameStart.Add(startContributionRecovery) end

local function process(player,command,args)
 W.rotate()
 args=type(args)=='table' and args or {}
 if command=='recoveryExport' or command=='recoveryRun' then
  if not isAdmin(player) then reply(player,false,'IGUI_MewrenGuild_RecoveryAdminOnly');return end
  if command=='recoveryRun' and args.confirmed~=true then reply(player,false,'IGUI_MewrenGuild_RecoveryConfirmRequired');return end
  local now=getTimestampMs()
  if recoveryRates[player] and now-recoveryRates[player]<5000 then reply(player,false,'IGUI_MewrenGuild_RecoveryBusy');return end
  recoveryRates[player]=now
  local safe,ok,message=pcall(function()
   if command=='recoveryExport' then
    local path=S.exportContributionRecovery();print('[MewrenGuild] admin diagnostic export by '..player:getUsername()..': '..path)
    return true,'IGUI_MewrenGuild_RecoveryExported'
   end
   return S.runContributionRecoveryFile(player)
  end)
  if not safe then print('[MewrenGuild] manual recovery failed: '..tostring(ok));ok=false;message='IGUI_MewrenGuild_RecoveryInvalid' end
  reply(player,ok,message);return
 end
 if command=='sync' then resumePaidDonation(player);reply(player,true,'');return end
 local user=G.username(player)
 if user=='' then reply(player,false,G.tr("IGUI_MewrenGuild_V021_d1748a31f615"));return end
 local f=G.playerFaction(player)
 -- Server owns all mutations. SP runs through the same actions and ModData.
 if command=='soloGrant' then
  if isClient() or isServer() or (YeseMarketServer and YeseMarketServer.Pay) then
   reply(player,false,G.tr('IGUI_MewrenGuild_NoPermission'));return
  end
  local wallets=db().offlineWallets
  wallets[user]=math.min(1000000,math.max(0,math.floor(tonumber(wallets[user]) or 0))+2000)
  touch();reply(player,true,G.tr('IGUI_MewrenGuild_SingleWalletTopup'));return
 end
 if command=='finishCreate' then finishCreation(player);return end
 if command=='create' then
  if db().pendingCreates[user] then reply(player,true,G.tr('IGUI_MewrenGuild_Creating'));return end
  if f then reply(player,false,G.tr('IGUI_MewrenGuild_AlreadyJoined'));return end
  local name,tag=G.validCreateName(args.name),G.validCreateTag(args.tag)
  if not name then reply(player,false,G.tr('IGUI_MewrenGuild_InvalidName'));return end
  if not tag then reply(player,false,G.tr('IGUI_MewrenGuild_InvalidTag'));return end
  if G.factionByName(name) or pendingName(name) then reply(player,false,G.tr('IGUI_MewrenGuild_NameExists'));return end
  for _,request in pairs(db().pendingCreates) do
   if request.tag==tag then reply(player,false,G.tr('IGUI_MewrenGuild_InvalidTag'));return end
  end
  if Faction and Faction.tagExist and Faction.tagExist(tag) then reply(player,false,G.tr('IGUI_MewrenGuild_InvalidTag'));return end
  if isServer() and Faction and Faction.canCreateFaction then
   local ok,allowed=pcall(Faction.canCreateFaction,player)
   if not ok or not allowed then reply(player,false,G.tr('IGUI_MewrenGuild_CreationUnavailable'));return end
  end
  local cost=G.config('CreateCost',500,0,1000000)
  local enough,err=creationFunds(player,cost)
  if not enough then reply(player,false,err);return end
  local pending={name=name,tag=tag,cost=cost,expires=(getTimestamp and getTimestamp() or 0)+90}
  db().pendingCreates[user]=pending;touch()
  if S._wakePendingCreates then S._wakePendingCreates() end
  if isServer() and not (Faction and Faction.createFaction) then
   -- Current B42 vanilla UI uses sendFactionCreate + sendFactionChangeTag.
   -- The client performs those native requests; the server verifies their
   -- result and charges exactly once when finishCreate arrives.
   sendServerCommand(player,G.MODULE,'nativeCreate',{name=name,tag=tag})
   reply(player,true,G.tr('IGUI_MewrenGuild_Creating'));return
  end
  local created=nil
  if Faction and Faction.createFaction then
   local ok,result=pcall(Faction.createFaction,name,user)
   if ok then created=result end
  elseif not isClient() and not isServer() and Faction and Faction.new and Faction.getFactions then
   local ok,result=pcall(function()
    local nf=Faction.new(name,user);Faction.getFactions():add(nf);return nf
   end)
   if ok then created=result end
  end
  if not created and not isClient() and not isServer() then created=G.makeOfflineFaction(name,user,tag) end
  if created then
   pcall(function()
    if not G.isMember(created,user) then created:addPlayer(user) end
    created:setTag(tag)
   end)
  end
  if not created or not G.playerFaction(player) or G.factionTag(created)~=tag then
   if created then removeNative(created) end
   db().pendingCreates[user]=nil;touch()
   reply(player,false,G.tr('IGUI_MewrenGuild_CreateFailed'));return
  end
  finishCreation(player);return
 end
 if not f then
  if command=='apply' then
   local target=G.validText(args.guild,100)
   local gf=target and G.factionByName(target)
   if not gf then reply(player,false,G.tr("IGUI_MewrenGuild_V021_edb72b93b659"));return end
   local apps=cleanApplicants(target)
   if apps[user] then reply(player,true,G.tr('IGUI_MewrenGuild_AlreadyApplied'));return end
   local info=public(gf)
   if info.members>=info.cap or pendingName(target) then reply(player,false,G.tr('IGUI_MewrenGuild_GuildFull'));return end
   local n=0;for _ in pairs(apps) do n=n+1 end
   if n>=50 then reply(player,false,G.tr("IGUI_MewrenGuild_V021_4c1bf6bda9cb"));return end
   apps[user]={message='',day=G.dayKey()};touch()
   reply(player,true,G.tr("IGUI_MewrenGuild_V021_d59e18d94d41"));return
  end
  reply(player,false,G.tr("IGUI_MewrenGuild_V021_e8a1f5377245"));return
 end
 local m=meta(f);local name=G.factionName(f)
 if command=='claimPack' then
  local ok,code=WinterHomeRewards.claimPack(player,args.tier);reply(player,ok,code or '');return
 end
 if command=='transferOwner' then
  local target=G.validText(args.user,100)
  if user~=G.owner(f) or args.expectedOwner~=user or args.confirm~=true then
   reply(player,false,G.tr('IGUI_MewrenGuild_NoPermission'));return
  end
  if not target or target==user or not G.isMember(f,target) or not f.setOwner then
   reply(player,false,G.tr('IGUI_MewrenGuild_TransferInvalid'));return
  end
  local ok=pcall(function()
   f:setOwner(target)
   if not G.isMember(f,user) then f:addPlayer(user) end
  end)
  if not ok or G.owner(f)~=target then
   pcall(function()f:setOwner(user)end)
   reply(player,false,G.tr('IGUI_MewrenGuild_OperationFailed'));return
  end
  m.ranks[user]='member';m.ranks[target]=nil;m.owner=target
  syncNative(f);touch()
  reply(player,true,G.tr('IGUI_MewrenGuild_TransferSuccess'))
  if getPlayerFromUsername then
   for member in pairs(G.members(f)) do
    if member~=user then local online=getPlayerFromUsername(member);if online then reply(online,true,'') end end
   end
  end
  return
 elseif command=='leave' then
  if user==G.owner(f) then reply(player,false,G.tr('IGUI_MewrenGuild_RequiresLeader'));return end
  local ok=pcall(function() f:removePlayer(user) end)
  if not ok then reply(player,false,G.tr('IGUI_MewrenGuild_OperationFailed'));return end
  m.ranks[user]=nil
  syncNative(f);touch();reply(player,true,G.tr('IGUI_MewrenGuild_LeaveSuccess'));return
 elseif command=='disband' then
  if user~=G.owner(f) then reply(player,false,G.tr('IGUI_MewrenGuild_RequiresLeader'));return end
  local ok=removeNative(f)
  if not ok then reply(player,false,G.tr('IGUI_MewrenGuild_OperationFailed'));return end
  db().guilds[name]=nil
  local ids=Store.load('guild_ids',{next=0,names={}});ids.names=ids.names or {};ids.names[name]=nil;Store.save('guild_ids',ids)
  db().requests[name]=nil
  touch(true);reply(player,true,G.tr('IGUI_MewrenGuild_DisbandSuccess'));return
 elseif command=='donate' then
  if not G.dayKey() then reply(player,false,G.tr("IGUI_MewrenGuild_V021_0a1b4cad715a"));return end
  local id=user
  local donations,donationKey=donationAccount(m,user)
  if donations.pending then
   local safe,ok,code=pcall(S.finishDonation,id,donations,player)
   if not safe then
    print('[MewrenGuild] paid donation manual retry error character='..tostring(user)..' reason='..tostring(ok))
    reply(player,false,G.tr('IGUI_MewrenGuild_DonationReviewRequired'));return
   end
   if ok then
    m.reputation=Store.load(m.progressId,{}).reputation;touch()
    reply(player,true,G.tr('IGUI_MewrenGuild_DonationResumed'))
   else reply(player,false,G.tr('IGUI_MewrenGuild_DonationReviewRequired')..' ('..tostring(code)..')') end
   return
  end
  if donations.day==G.dayKey() or db().dailyAccounts[user]==G.dayKey() then reply(player,false,G.tr("IGUI_MewrenGuild_V021_a9203bea196e"));return end
  local cost,cp,rep=100,10,100
  local enough,reason=creationFunds(player,cost)
  if not enough then reply(player,false,reason);return end
  account(m,user);saveContribution(m,user)
  donations.pending={username=user,day=G.dayKey(),week=G.weekKey(),guild=m.progressId,info=guildInfo(f,m),reputationToken='donation-role:'..Contributions.legacyKey(user)..':'..tostring(G.dayKey())};Store.save(donationKey,donations)
  local ok,err=marketPay(player,cost)
  if not ok then reply(player,false,err);return end
  donations.pending.paid=true;Store.save(donationKey,donations)
  local committed,why=S.finishDonation(id,donations,player)
  if not committed then reply(player,false,why or 'review_required');return end
  m.reputation=Store.load(m.progressId,{}).reputation
  m.donations[user]=G.dayKey();db().dailyAccounts[user]=G.dayKey()
  touch();reply(player,true,G.tr("IGUI_MewrenGuild_V021_caade5499bd5")..cp..G.tr("IGUI_MewrenGuild_V021_053e6f52fad2")..rep..G.tr("IGUI_MewrenGuild_V021_d029a89e36c1"));return
 elseif command=='buy' then
  reloadShop(true)
  local item=shopById(args.id)
  if not item then reply(player,false,G.tr("IGUI_MewrenGuild_V021_1ae6d9f15326"));return end
  local ok,msg=purchase(player,m,user,item)
  if ok then touch() end
  reply(player,ok,msg);return
 elseif command=='approve' or command=='deny' then
  if not can(f,m,user,'approve') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_35673a7016a5"));return end
  local target=G.validText(args.user,100)
  local apps=cleanApplicants(name)
  if not target or not apps[target] then reply(player,false,G.tr("IGUI_MewrenGuild_V021_504f196a1c24"));return end
  if command=='approve' then
   if Faction and Faction.isAlreadyInFaction and Faction.isAlreadyInFaction(target) then
    reply(player,false,G.tr("IGUI_MewrenGuild_V021_257c93fd9059"));return
   end
   local count=0;for _ in pairs(G.members(f)) do count=count+1 end
   if count>=G.cap(m.reputation) then reply(player,false,G.tr("IGUI_MewrenGuild_V021_741f01c4dcc6"));return end
   local ok,err=pcall(function() f:addPlayer(target) end)
   if not ok or not G.isMember(f,target) then reply(player,false,G.tr('IGUI_MewrenGuild_OperationFailed'));return end
   clearApplications(target)
   syncNative(f)
  end
  apps[target]=nil;touch();reply(player,true,command=='approve' and G.tr("IGUI_MewrenGuild_V021_9d800aca89f2") or G.tr("IGUI_MewrenGuild_V021_8e7ff48c63d7"));return
 elseif command=='kick' then
  if not can(f,m,user,'kick') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_39f3c80ab963"));return end
  local target=G.validText(args.user,100)
  if not target or target==G.owner(f) or target==user or not G.isMember(f,target) then reply(player,false,G.tr("IGUI_MewrenGuild_V021_95886c7d0315"));return end
  if rank(f,m,user)=='officer' and rank(f,m,target)~='member' then reply(player,false,G.tr("IGUI_MewrenGuild_V021_98951a7051c5"));return end
  local ok=pcall(function() f:removePlayer(target) end)
  if not ok then reply(player,false,G.tr("IGUI_MewrenGuild_V021_51d4a54a06a2"));return end
  syncNative(f);touch();reply(player,true,G.tr("IGUI_MewrenGuild_V021_73f05fab79e0"));return
 elseif command=='setRank' then
  if not can(f,m,user,'rank') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_bbac7606a3ea"));return end
  local target=G.validText(args.user,100)
  local role=args.role
  if not target or not G.isMember(f,target) or target==G.owner(f) or (role~='member' and role~='officer') then
   reply(player,false,G.tr("IGUI_MewrenGuild_V021_0fc842ef2d46"));return
  end
  m.ranks[target]=(role=='officer') and 'officer' or nil
  touch();reply(player,true,G.tr("IGUI_MewrenGuild_V021_151fc5c057dd"));pushMembers(f,user);return
 elseif command=='setRoles' then
  if not can(f,m,user,'rank') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_f5c5cccdb7cf"));return end
  local id=tostring(args.id or '')
  if id~='officerApprove' and id~='officerKick' and id~='officerEditManifesto' then reply(player,false,G.tr("IGUI_MewrenGuild_V021_8140792dbe16"));return end
  m.roles[id]=(args.enabled==true);touch();reply(player,true,G.tr("IGUI_MewrenGuild_V021_f65b506249a2"));pushMembers(f,user);return
 elseif command=='manifesto' then
  if not can(f,m,user,'manifesto') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_0294888948fa"));return end
  local text=G.trim(tostring(args.text or ''))
  if #text>840 or text:find('[<>%z]') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_dae15bbee035"));return end
  m.manifesto=text;touch();reply(player,true,G.tr("IGUI_MewrenGuild_V021_79c341a4e46b"));pushMembers(f,user);return
 elseif command=='rename' then
  if not can(f,m,user,'settings') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_b8dd52325e96"));return end
  local newName=G.validCreateName(args.name)
  if not newName or newName==name or G.factionByName(newName) then reply(player,false,G.tr("IGUI_MewrenGuild_V021_c9621198d237"));return end
  local cost=G.config('RenameCost',500,0,1000000)
  if args.expectedCost~=nil and tonumber(args.expectedCost)~=cost then reply(player,false,G.tr('IGUI_MewrenGuild_PriceChanged'));return end
  local enough,message=creationFunds(player,cost)
  if not enough then reply(player,false,message);return end
  local ok,err=pcall(function() f:setName(newName) end)
  if not ok or G.factionName(f)~=newName then reply(player,false,G.tr("IGUI_MewrenGuild_V021_2e983503c0d4")..tostring(err or ''));return end
  local paid,payError=creationPayment(player,cost)
  if not paid then
   local reverted=pcall(function() f:setName(name) end)
   if not reverted or G.factionName(f)~=name then print('[MewrenGuild] rename rollback failed for '..user) end
   reply(player,false,payError);return
  end
  local ids=Store.load('guild_ids',{next=0,names={}});ids.names=ids.names or {};ids.names[name]=nil;ids.names[newName]=m.progressId;Store.save('guild_ids',ids)
  syncNative(f);db().guilds[name]=nil;db().guilds[newName]=m
  db().requests[newName]=db().requests[name];db().requests[name]=nil
  touch(true);reply(player,true,G.tr("IGUI_MewrenGuild_V021_de3fe29d008e"));return
 elseif command=='tag' then
  if not can(f,m,user,'settings') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_9be34ee2cd78"));return end
  local tag=G.validCreateTag(args.tag)
  if not tag or tag==G.factionTag(f) then reply(player,false,G.tr("IGUI_MewrenGuild_V021_4584bfdcd205"));return end
  if f.canCreateTag then
   local okTag,allowed=pcall(function() return f:canCreateTag() end)
   if okTag and allowed==false and G.factionTag(f)=='' then reply(player,false,G.tr("IGUI_MewrenGuild_V021_7334704d0a3b"));return end
  end
  if Faction and Faction.tagExist and G.factionTag(f)~=tag and Faction.tagExist(tag) then reply(player,false,G.tr("IGUI_MewrenGuild_V021_77f4753ef615"));return end
  local cost=G.config('TagChangeCost',500,0,1000000)
  if args.expectedCost~=nil and tonumber(args.expectedCost)~=cost then reply(player,false,G.tr('IGUI_MewrenGuild_PriceChanged'));return end
  local enough,message=creationFunds(player,cost)
  if not enough then reply(player,false,message);return end
  local oldTag=G.factionTag(f)
  local ok,err=pcall(function() f:setTag(tag) end)
  if not ok or G.factionTag(f)~=tag then reply(player,false,G.tr("IGUI_MewrenGuild_V021_6af850d4f70a")..tostring(err or ''));return end
  local paid,payError=creationPayment(player,cost)
  if not paid then
   local reverted=pcall(function() f:setTag(oldTag) end)
   if not reverted or G.factionTag(f)~=oldTag then print('[MewrenGuild] tag rollback failed for '..user) end
   reply(player,false,payError);return
  end
  syncNative(f);reply(player,true,G.tr("IGUI_MewrenGuild_V021_05c43aad6c90"));return
 elseif command=='tagColor' then
  if not can(f,m,user,'settings') then reply(player,false,G.tr("IGUI_MewrenGuild_V021_b739176c43fa"));return end
  local r=tonumber(args.r);local g=tonumber(args.g);local b=tonumber(args.b)
  if not r or not g or not b or r<0 or r>255 or g<0 or g>255 or b<0 or b>255 then reply(player,false,G.tr("IGUI_MewrenGuild_V021_4a0702aff135"));return end
  local ok,err=pcall(function() f:setTagColor(ColorInfo.new(r/255,g/255,b/255,1)) end)
  if not ok then reply(player,false,G.tr("IGUI_MewrenGuild_V021_51e090faa252")..tostring(err));return end
  syncNative(f);reply(player,true,G.tr("IGUI_MewrenGuild_V021_469404990de5"));return
 end
 reply(player,false,G.tr("IGUI_MewrenGuild_V021_f242d2db4cea"))
end
S.process=process
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~=G.MODULE then return end
 local ok,err=pcall(process,player,command,args)
 if not ok then print('[MewrenGuild] request failure '..tostring(command)..' '..tostring(err)) end
end)
local function _pollPendingCreates()
 local hasAny=false
 for user,pending in pairs(db().pendingCreates) do
  hasAny=true
  local player=getPlayerFromUsername and getPlayerFromUsername(user)
  if player then
   local f=G.playerFaction(player)
   if (f and G.factionName(f)==pending.name) or (getTimestamp and getTimestamp()>pending.expires) then finishCreation(player) end
  elseif getTimestamp and getTimestamp()>pending.expires then
   local f=G.factionByName(pending.name)
   if f and G.owner(f)==user then removeNative(f) end
   db().pendingCreates[user]=nil;touch()
  end
 end
 local stillAny=false
 for _ in pairs(db().pendingCreates) do stillAny=true;break end
 if not stillAny then return false end
end
function S._wakePendingCreates()
 local okRt, rt = pcall(require, 'Core/WH_Runtime')
 if okRt and type(rt) == 'table' and type(rt.wakeTask) == 'function' then
  rt.wakeTask('guild_pending_creates', 1000, _pollPendingCreates)
 end
end
if Events and Events.OnServerStarted then
 Events.OnServerStarted.Add(function()
  for _ in pairs(db().pendingCreates) do S._wakePendingCreates(); break end
 end)
end
-- Initialize even when no player has opened the guild window yet.
reloadShop(true)
if Events.OnServerStarted then Events.OnServerStarted.Add(function()reloadShop(true)end) end
print('[MewrenGuild] service initialized; native Faction + persistent ModData')

-- Publish readiness only after every operation and handler is installed.
S._booted=true
if not isServer() and getSpecificPlayer and getSpecificPlayer(0) then startContributionRecovery() end
