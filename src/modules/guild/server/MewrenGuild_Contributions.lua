-- Guild operations use native character login names. No identity service is required.
-- New storage keys contain no SteamID. Existing character rows are referenced
-- in place, without copying balances, via a durable per-guild character index.
-- Old shared pools remain archival recovery sources, never the account index.
local Store=require 'WinterHome/WH_Store'
local C=require 'MewrenActivity/Tasks/MAT_Core'
require 'MewrenGuild/MewrenGuild_Shared'
local G=MewrenGuild
local M={}
function M.legacyKey(user)return 'legacy_'..Store.characterKey(user)end
local function amount(n)return math.max(0,math.floor(tonumber(n) or 0))end
local function normalized(value)
 local p=C.copy(type(value)=='table' and value or {})
 p.total=amount(p.total);p.available=amount(p.available);p.weekly=amount(p.weekly)
 if p.week~=G.weekKey() then p.week=G.weekKey();p.weekly=0 end
 return p
end
local function signature(p)
 p=p or {}
 return table.concat({amount(p.total),amount(p.available),amount(p.weekly),tostring(p.week or ''),tostring(p.donationDay or '')},':')
end
M.signature=signature
local function legacyLedgerKey(m,id)return 'contribution_'..m.progressId..'_'..id end
local function roleKey(user)return M.legacyKey(user):sub(8)end
local function roleIndex(m)return Store.load('contribution_roles_'..m.progressId,{users={}})end
local function route(m,user,id)
 local index=roleIndex(m);local ref=index.users[user]
 if ref then assert(ref.username==user,'character contribution index mismatch');return ref.key,ref.legacyId end
 -- Resolve an already isolated legacy character row by its login name, not
 -- by whichever Steam account is currently authenticating that name.
 local ids,seen={},{}
 if id then ids[1]=id;seen[id]=true end
 for candidate in pairs(m.contributions or {})do
  if type(candidate)=='string' and (candidate:match('^%d+$') or candidate:match('^test_%x+$') or candidate:match('^local_%d+$')) and not seen[candidate]then
   ids[#ids+1]=candidate;seen[candidate]=true
  end
 end
 local found,ambiguous
 for _,candidate in ipairs(ids)do
  local saved=Store.load(legacyLedgerKey(m,candidate),{})
  local row=saved.characters and saved.characters[roleKey(user)]
  if row and row.username==user then
   if found then ambiguous=true end
   found={key=legacyLedgerKey(m,candidate),legacyId=candidate,username=user}
  end
 end
 if ambiguous then found={key='contribution_roles_'..m.progressId,username=user} end
 if not found then
  local old=id and Store.load(legacyLedgerKey(m,id),{})
  if id and (old.seq>0 or type((m.contributions or {})[id])=='table') then found={key=legacyLedgerKey(m,id),legacyId=id,username=user}
  else found={key='contribution_roles_'..m.progressId,username=user} end
 end
 index.users[user]=found;Store.save('contribution_roles_'..m.progressId,index)
 return found.key,found.legacyId
end
function M.characterLedgerKey(m,user,id)return route(m,user,id)end
local function poolFor(m,user,id,saved)
 if saved.value then return saved.value end
 local _,sourceId=route(m,user,id)
 return sourceId and (m.contributions or {})[sourceId] or {}
end
function M.donationKey(user)return 'donation_role_'..roleKey(user)end
function M.donation(user,id,proofDay,legacyId)
 local key=M.donationKey(user);local row=Store.load(key,{})
 assert(not row.username or row.username==user,'donation character mismatch')
 local changed=false
 if row.characterSchema~=2 then
  -- Read the old shared receipt only as evidence. Its day must never block
  -- every alt. Import a pending payment only when its character is recorded.
  local sourceId=legacyId or id
  local old=sourceId and Store.load('donation_'..sourceId,{}) or {}
  if old.lastUsername==user and old.day and (not row.day or row.day<old.day) then row.day=old.day end
  if old.pending and old.pending.username==user and not row.pending then
   row.pending=C.copy(old.pending)
   row.pending.reputationToken=row.pending.reputationToken or ('donation:'..sourceId..':'..tostring(row.pending.day))
  end
  row.username=user;row.characterSchema=2;row.legacyReceipt=sourceId and {key='donation_'..sourceId,seq=old.seq} or nil;changed=true
 end
 if proofDay and (not row.day or row.day<proofDay)then row.day=proofDay;changed=true end
 if changed then Store.save(key,row) end
 return row,key
end
local function positive(p)return type(p)=='table' and (amount(p.total)>0 or amount(p.available)>0)end
local function load(m,user,id)
 local key,sourceId=route(m,user,id)
 local saved=Store.load(key,{})
 -- Do not replace a divergent ModData snapshot. Preserve it as review evidence.
 local mirror=sourceId and m.contributions and m.contributions[sourceId]
 local changed=false
 if not saved.characterSchema and not saved.migrationMirror and type(saved.value)=='table' and positive(mirror) and signature(saved.value)~=signature(mirror) then
  saved.migrationMirror={value=C.copy(mirror),canonicalValue=C.copy(saved.value),at=getTimestamp(),canonicalSeq=saved.seq};changed=true
 end
 if not saved.value then saved.value=C.copy(type(mirror)=='table' and mirror or {});changed=true end
 if saved.characterSchema~=2 then saved.characterSchema=2;changed=true end
 saved.characters=saved.characters or {};saved.poolRevision=saved.poolRevision or 0
 return saved,changed
end
local function sources(m,user,id,saved)
 local rows={};local legacy=M.legacyKey(user)
 local function add(key,value,reviewOnly)
  if positive(value) then
   local old=saved and saved.contributionRecovery and saved.contributionRecovery.sources or {}
   local assigned=false;local current=route(m,user,id)
   for candidate in pairs(m.contributions or {})do
    if type(candidate)=='string' and (candidate:match('^%d+$') or candidate:match('^test_%x+$') or candidate:match('^local_%d+$')) then
     local otherKey=legacyLedgerKey(m,candidate)
     if otherKey~=current then
      local other=Store.load(otherKey,{});local role=other.characters and other.characters[roleKey(user)]
      if role and role.username==user then
       for source,receipt in pairs(role.sources or {})do if source==key or receipt.signature==signature(value) then assigned=true end end
      end
     end
    end
   end
   rows[#rows+1]={key=key,value=C.copy(value),signature=signature(value),reviewOnly=reviewOnly or nil,alreadyPooled=old[key]~=nil,assignedElsewhere=assigned}
  end
 end
 if user~=id then add('username:'..user,(m.contributions or {})[user]) end
 add('legacy:'..legacy,(m.contributions or {})[legacy])
 add('legacy-ledger:'..legacy,Store.load(legacyLedgerKey(m,legacy),{}).value)
 if saved and saved.migrationMirror then local _,sourceId=route(m,user,id);add('steam-mirror:'..tostring(sourceId or 'legacy'),saved.migrationMirror.value,true) end
 return rows
end
local function rowFor(saved,user)
 local row=saved.characters[roleKey(user)]
 assert(not row or row.username==user,'character contribution owner mismatch')
 return row
end
local function pending(saved,row)
 if positive(saved.value) or positive(saved.migrationMirror and saved.migrationMirror.value) then return true end
 return row and row.needsReview==true or false
end
function M.open(m,user,id)
 m.contributions=m.contributions or {}
 local saved,changed=load(m,user,id);local row=rowFor(saved,user,id)
 if not row then
  row={username=user,value=normalized(nil),sources={},requests={},revision=0}
  local originalPool=signature(saved.value)
  local unique,first,count={},nil,0;local all=sources(m,user,id,saved)
  for _,source in ipairs(all)do
   if not source.reviewOnly and not unique[source.signature]then unique[source.signature]=true;first=source;count=count+1 end
  end
  local pool=normalized(saved.value)
  -- An identity map contains known logins, not proof that no other character
  -- uses this SteamID. Never give an entire old pool to the first known login.
  if count==1 then
   for _,source in ipairs(all)do if source.alreadyPooled then first=source;break end end
  end
  if count==1 and first.alreadyPooled and not saved.migrationMirror then
   local original=saved.contributionRecovery.sources[first.key]
   local old=normalized(first.value)
   if pool.total>=old.total and pool.available>=old.available and original.signature==first.signature then
    -- A previously reviewed seed/addition proves ownership of this old portion.
    -- The unattributed new earnings stay in the pool, never cloned to alts.
    local weekly=original.mode=='seed' and math.min(pool.weekly,old.weekly) or 0
    row.value=old;row.value.weekly=weekly
    pool.total=pool.total-old.total;pool.available=pool.available-old.available;pool.weekly=pool.weekly-weekly;saved.value=pool
    for _,source in ipairs(all)do if source.signature==first.signature then row.sources[source.key]={signature=source.signature,mode='from_pool',at=getTimestamp()} end end
   else row.needsReview=true end
  elseif count==1 and not positive(pool) and not saved.migrationMirror and not first.alreadyPooled and not first.assignedElsewhere then
   row.value=normalized(first.value)
   for _,source in ipairs(all)do if source.signature==first.signature then row.sources[source.key]={signature=source.signature,mode='seed',at=getTimestamp()} end end
  elseif count>0 then row.needsReview=true end
  if signature(saved.value)~=originalPool then saved.poolRevision=(saved.poolRevision or 0)+1 end
  if positive(row.value) then row.revision=1 end
  saved.characters[roleKey(user)]=row;changed=true
 end
 local prior=row.value;row.value=normalized(prior)
 if prior.week~=row.value.week then row.revision=(row.revision or 0)+1;changed=true end
 row.value.pendingRecovery=pending(saved,row) or nil
 if changed then Store.save(route(m,user,id),saved) end
 -- Keep the old shared ModData row unchanged; ensure new ledgers are exportable.
 local _,sourceId=route(m,user,id)
 if sourceId and m.contributions[sourceId]==nil then m.contributions[sourceId]=C.copy(saved.value) end
 return row.value
end
function M.save(m,user,id)
 local saved=Store.load(route(m,user,id),{});local row=rowFor(saved,user,id)
 assert(row and row.value,'character contribution account unavailable')
 row.revision=(row.revision or 0)+1
 Store.save(route(m,user,id),saved)
end
-- The debit and proof must be persisted in the SAME contribution row.
-- A character-wide shop journal serializes currency purchases across guilds.
function M.debitShopCurrency(m,user,price,token)
 local value=M.open(m,user)
 local key=route(m,user)
 local saved=Store.load(key,{})
 local row=rowFor(saved,user)
 assert(not saved.broken and row and row.value==value,'currency debit account unavailable')
 assert(type(token)=='number' and token>0 and token==math.floor(token),'invalid currency debit token')
 assert(type(price)=='number' and price>=0 and price==math.floor(price),'invalid currency debit price')
 if row.shopCurrencyDebit==token then return true end
 assert(not row.shopCurrencyDebit or row.shopCurrencyDebit<token,'stale currency debit token')
 if value.available<price then return false end
 value.available=value.available-price
 row.shopCurrencyDebit=token
 row.revision=(row.revision or 0)+1
 Store.save(key,saved)
 return true
end
function M.shopDebitStatus(key,user,token)
 local saved=Store.load(key,{})
 assert(not saved.broken and type(saved.characters)=='table','currency debit ledger unavailable')
 local row=rowFor(saved,user)
 assert(row and row.value,'currency debit character unavailable')
 assert(not row.shopCurrencyDebit or row.shopCurrencyDebit<=token,'currency debit proof out of sequence')
 return row.shopCurrencyDebit==token
end
function M.creditDonation(m,user,id,day,week)
 local value=M.open(m,user,id)
 if not value.donationDay or value.donationDay<day then
  value.total=value.total+10;value.available=value.available+10
  if week==G.weekKey() then value.weekly=value.weekly+10 end
  value.donationDay=day;M.save(m,user,id)
 end
end
function M.preview(m,user,id)
 local saved=Store.load(route(m,user,id),{});local row=saved.characters and saved.characters[roleKey(user)]
 if row then assert(row.username==user,'character contribution owner mismatch') end
 local rows=sources(m,user,id,saved)
 for _,source in ipairs(rows)do source.alreadyApplied=row and row.sources and row.sources[source.key]~=nil or false end
 return {accountVersion=2,guildId=m.progressId,username=user,steamId=id,expectedSeq=saved.seq,
  roleRevision=row and row.revision or 0,poolRevision=saved.poolRevision or 0,current=normalized(row and row.value),pool=C.copy(poolFor(m,user,id,saved)),sources=rows,
  pendingRecovery=pending(saved,row),characterExists=row~=nil}
end
local function exact(n)return type(n)=='number' and n>=0 and n==math.floor(n) and n<=9007199254740991 end
function M.apply(m,user,id,request)
 -- Old R14-R16 files describe a shared-wallet addition and MUST NOT replay
 -- against character accounts. They remain diagnostic evidence only.
 if type(request)~='table' or request.accountVersion~=2 or request.mode~='allocate_character' then return false,'character_recovery_plan_required' end
 if type(request.reason)~='string' or #request.reason<8 or #request.reason>500 then return false,'audit_reason_required' end
 if type(request.token)~='string' or #request.token>120 or not request.token:match('^[%w_%-]+$') then return false,'invalid_recovery_token' end
 if type(request.sources)~='table' or type(request.pool)~='table' then return false,'invalid_character_allocation' end
 local debit=request.pool
 for _,k in ipairs({'total','available','weekly'})do if not exact(debit[k])then return false,'invalid_pool_debit' end end
 if debit.available>debit.total or debit.weekly>debit.total then return false,'invalid_pool_debit' end
 local parts={user,tostring(debit.total),tostring(debit.available),tostring(debit.weekly)}
 for _,entry in ipairs(request.sources)do
  if type(entry)~='table' or type(entry.key)~='string' or type(entry.signature)~='string' then return false,'invalid_source' end
  if entry.weekly~=nil and not exact(entry.weekly) then return false,'invalid_source_weekly' end
  parts[#parts+1]=entry.key;parts[#parts+1]=entry.signature;parts[#parts+1]=tostring(entry.weekly or 0)
 end
 local fingerprint=table.concat(parts,'\n')
 local saved=Store.load(route(m,user,id),{});local existing=saved.characters and rowFor(saved,user,id)
 local previous=existing and existing.requests and existing.requests[request.token]
 if previous then return previous.signature==fingerprint,previous.signature==fingerprint and 'already_recovered' or 'recovery_token_conflict' end
 if request.expectedSeq~=nil then
  if saved.seq~=request.expectedSeq then return false,'stale_recovery_plan' end
 elseif not exact(request.expectedRoleRevision) or not exact(request.expectedPoolRevision)
  or request.expectedRoleRevision~=(existing and existing.revision or 0)
  or request.expectedPoolRevision~=(saved.poolRevision or 0)
  or request.expectedRole~=signature(normalized(existing and existing.value)) then return false,'stale_recovery_plan' end
 local pool=poolFor(m,user,id,saved)
 if request.expectedPool~=signature(pool) then return false,'source_changed' end
 local poolValue=normalized(pool)
 if debit.total>poolValue.total or debit.available>poolValue.available or debit.weekly>poolValue.weekly then return false,'pool_insufficient' end
 local all=sources(m,user,id,saved);local seen,signatures={}, {};local addTotal,addAvailable,addWeekly=0,0,0
 for _,entry in ipairs(request.sources)do
  local found
  for _,source in ipairs(all)do if source.key==entry.key and source.signature==entry.signature then found=source end end
  if not found or found.reviewOnly then return false,'source_changed' end
  if found.alreadyPooled or found.assignedElsewhere or existing and existing.sources and existing.sources[entry.key] then return false,'source_already_recovered' end
  if seen[entry.key] or signatures[found.signature] then return false,'duplicate_character_source' end
  if (entry.weekly or 0)>normalized(found.value).weekly then return false,'invalid_source_weekly' end
  addWeekly=addWeekly+(entry.weekly or 0)
  seen[entry.key]=true;signatures[found.signature]=true
  addTotal=addTotal+amount(found.value.total);addAvailable=addAvailable+amount(found.value.available)
 end
 if debit.total+addTotal==0 and debit.available+addAvailable==0 and debit.weekly==0 then return false,'empty_character_allocation' end
 local row=C.copy(existing or {username=user,value={},sources={},requests={}})
 row.sources=row.sources or {};row.requests=row.requests or {}
 local value=normalized(row.value);local before=C.copy(value)
 value.total=value.total+debit.total+addTotal;value.available=value.available+debit.available+addAvailable;value.weekly=value.weekly+debit.weekly+addWeekly
 poolValue.total=poolValue.total-debit.total;poolValue.available=poolValue.available-debit.available;poolValue.weekly=poolValue.weekly-debit.weekly
 for _,source in ipairs(all)do if signatures[source.signature] and not source.reviewOnly then row.sources[source.key]={signature=source.signature,mode='allocate_character',at=getTimestamp()} end end
 row.requests[request.token]={signature=fingerprint,at=getTimestamp()}
 row.lastRecovery={before=before,after=C.copy(value),poolDebit=C.copy(debit),actor=tostring(request.actor or 'admin'),reason=request.reason,at=getTimestamp()}
 row.needsReview=nil
 for _,source in ipairs(all)do
  if not source.reviewOnly and not source.alreadyPooled and not row.sources[source.key] then row.needsReview=true end
 end
 row.value=value;row.revision=(row.revision or 0)+1
 -- Capture a real pre-transition mirror once, before intentional pool debits.
 load(m,user,id)
 saved.characterSchema=2;saved.characters=saved.characters or {};saved.characters[roleKey(user)]=row
 saved.value=(debit.total>0 or debit.available>0 or debit.weekly>0) and poolValue or C.copy(pool)
 if debit.total>0 or debit.available>0 or debit.weekly>0 then saved.poolRevision=(saved.poolRevision or 0)+1 end
 value.pendingRecovery=pending(saved,row) or nil
 Store.save(route(m,user,id),saved)
 return true,'recovered'
end
-- Explicit administrator-only cross-ledger transfer. The source debit and its
-- durable journal share one snapshot. Retrying the same approved entry resumes
-- delivery; the target receipt makes the credit exactly once across restarts.
function M.transfer(m,user,request)
 if type(request)~='table' or request.accountVersion~=2 or (request.mode~='transfer_character' and request.mode~='transfer_character_role') then return false,'character_recovery_plan_required' end
 if type(request.reason)~='string' or #request.reason<8 or #request.reason>500 then return false,'audit_reason_required' end
 if type(request.token)~='string' or #request.token>120 or not request.token:match('^[%w_%-]+$') then return false,'invalid_recovery_token' end
 local prefix='contribution_'..m.progressId..'_'
 local sourceKey=request.sourceKey
 if type(sourceKey)~='string' or sourceKey:sub(1,#prefix)~=prefix or not sourceKey:match('^[%w_]+$') then return false,'invalid_transfer_source' end
 local sourceId=sourceKey:sub(#prefix+1)
 if not ((#sourceId==17 and sourceId:match('^%d+$')) or sourceId:match('^test_%x+$') or sourceId:match('^local_%d+$')) then return false,'invalid_transfer_source' end
 local targetKey=route(m,user)
 if request.targetKey~=targetKey then return false,'recovery_target_changed' end
 local debit=request.pool
 if type(debit)~='table' then return false,'invalid_pool_debit' end
 for _,k in ipairs({'total','available','weekly'})do if not exact(debit[k]) then return false,'invalid_pool_debit' end end
 if debit.available>debit.total or debit.weekly>debit.total or debit.total==0 then return false,'invalid_pool_debit' end
 local sourceRole=request.sourceRole
 if (sourceRole~=nil)~=(request.mode=='transfer_character_role') then return false,'invalid_transfer_source_role' end
 if sourceRole~=nil and (sourceRole~=roleKey(user) or sourceKey==targetKey) then return false,'invalid_transfer_source_role' end
 local fingerprint=table.concat({sourceKey,targetKey,user,debit.total,debit.available,debit.weekly},':')
 if sourceRole then fingerprint=fingerprint..':'..sourceRole end
 local source=Store.load(sourceKey,{})
 local target=sourceKey==targetKey and source or Store.load(targetKey,{})
 local existing=target.characters and rowFor(target,user)
 local journal=source.characterTransfers and source.characterTransfers[request.token]
 local receiptKey=sourceKey..':'..request.token
 if journal then
  if journal.signature~=fingerprint then return false,'recovery_token_conflict' end
 else
  local originRole=sourceRole and source.characters and rowFor(source,user)
  if sourceRole and not originRole then return false,'source_changed' end
  local original=originRole and originRole.value or source.value or (m.contributions or {})[sourceId] or {}
  local sourceRevision=originRole and originRole.revision or source.poolRevision or 0
  if not exact(request.expectedPoolRevision) or request.expectedPoolRevision~=sourceRevision
   or not exact(request.expectedRoleRevision) or request.expectedRoleRevision~=(existing and existing.revision or 0)
   or request.expectedRole~=signature(normalized(existing and existing.value)) then return false,'stale_recovery_plan' end
  if request.expectedPool~=signature(original) then return false,'source_changed' end
  local pool=normalized(original)
  if debit.total>pool.total or debit.available>pool.available or debit.weekly>pool.weekly then return false,'pool_insufficient' end
  local check=normalized(existing and existing.value)
  for _,k in ipairs({'total','available','weekly'})do if not exact(check[k]+debit[k]) then return false,'invalid_transfer_total' end end
  pool.total=pool.total-debit.total;pool.available=pool.available-debit.available;pool.weekly=pool.weekly-debit.weekly
  if originRole then originRole.value=pool;originRole.revision=(originRole.revision or 0)+1
  else source.value=pool;source.poolRevision=(source.poolRevision or 0)+1 end
  journal={signature=fingerprint,status='debited',week=G.weekKey(),request=C.copy(request),sourceReceipts=originRole and C.copy(originRole.sources or {}),at=getTimestamp()}
  source.characterTransfers=source.characterTransfers or {};source.characterTransfers[request.token]=journal
  -- For a same-ledger transfer debit and credit are committed together below.
  if sourceKey~=targetKey then Store.save(sourceKey,source) end
 end
 local credited=existing and existing.transfers and existing.transfers[receiptKey]
 if credited and credited.signature~=fingerprint then return false,'recovery_token_conflict' end
 if journal.status=='done' then
  if not credited then return false,'transfer_receipt_missing' end
  return true,'already_recovered'
 end
 if not credited then
  local row=C.copy(existing or {username=user,value={},sources={},requests={},revision=0})
  row.value=normalized(row.value)
  for _,k in ipairs({'total','available','weekly'})do
   local credit=k=='weekly' and journal.week~=G.weekKey() and 0 or debit[k]
   if not exact(row.value[k]+credit) then return false,'invalid_transfer_total' end
   row.value[k]=row.value[k]+credit
  end
  row.sources=row.sources or {}
  for key,value in pairs(journal.sourceReceipts or {})do row.sources[key]=row.sources[key] or C.copy(value) end
  row.transfers=row.transfers or {};row.transfers[receiptKey]={signature=fingerprint,at=getTimestamp()}
  row.revision=(row.revision or 0)+1
  row.lastRecovery={actor=tostring(request.actor or 'admin'),reason=request.reason,sourceKey=sourceKey,poolDebit=C.copy(debit),at=getTimestamp()}
  target.characters=target.characters or {};target.characters[roleKey(user)]=row;target.characterSchema=2
  if sourceKey~=targetKey then Store.save(targetKey,target) end
 end
 journal.status='done';journal.completedAt=getTimestamp();Store.save(sourceKey,source)
 return true,'recovered'
end
return M
