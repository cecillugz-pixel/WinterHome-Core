-- Steam authenticates ownership; guild currency belongs to a character.
-- Character rows and the quarantined R10-R16 shared balance live in ONE atomic
-- Steam ledger. Moving reviewed money never requires a two-file debit/credit.
local Store=require 'WinterHome/WH_Store'
local C=require 'MewrenActivity/Tasks/MAT_Core'
require 'MewrenGuild/MewrenGuild_Shared'
local G=MewrenGuild
local M={}
function M.legacyKey(user)return 'legacy_'..user:gsub('.',function(c)return string.format('%02x',string.byte(c))end)end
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
local function ledgerKey(m,id)return 'contribution_'..m.progressId..'_'..id end
local function roleKey(user)return M.legacyKey(user):sub(8)end
local function positive(p)return type(p)=='table' and (amount(p.total)>0 or amount(p.available)>0)end
local function load(m,id)
 local saved=Store.load(ledgerKey(m,id),{})
 -- Do not replace a divergent ModData snapshot. Preserve it as review evidence.
 local mirror=m.contributions and m.contributions[id]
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
   rows[#rows+1]={key=key,value=C.copy(value),signature=signature(value),reviewOnly=reviewOnly or nil,alreadyPooled=old[key]~=nil}
  end
 end
 if user~=id then add('username:'..user,(m.contributions or {})[user]) end
 add('legacy:'..legacy,(m.contributions or {})[legacy])
 add('legacy-ledger:'..legacy,Store.load(ledgerKey(m,legacy),{}).value)
 if saved and saved.migrationMirror then add('steam-mirror:'..id,saved.migrationMirror.value,true) end
 return rows
end
local function rowFor(saved,user,id)
 local row=saved.characters[roleKey(user)]
 assert(not row or row.username==user and row.steamId==id,'character contribution owner mismatch')
 return row
end
local function pending(saved,row)
 if positive(saved.value) or positive(saved.migrationMirror and saved.migrationMirror.value) then return true end
 return row and row.needsReview==true or false
end
function M.open(m,user,id)
 m.contributions=m.contributions or {}
 if not id then
  -- Offline/member-list reads must never move or claim a character's source.
  local old=m.contributions[user] or m.contributions[M.legacyKey(user)]
  if not old then old=Store.load(ledgerKey(m,M.legacyKey(user)),{}).value end
  return normalized(old)
 end
 local saved,changed=load(m,id);local row=rowFor(saved,user,id)
 if not row then
  row={username=user,steamId=id,value=normalized(nil),sources={},requests={},revision=0}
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
  elseif count==1 and not positive(pool) and not saved.migrationMirror and not first.alreadyPooled then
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
 if changed then Store.save(ledgerKey(m,id),saved) end
 -- Keep the old shared ModData row unchanged; ensure new ledgers are exportable.
 if m.contributions[id]==nil then m.contributions[id]=C.copy(saved.value) end
 return row.value
end
function M.save(m,user,id)
 local saved=Store.load(ledgerKey(m,assert(id,'identity_pending')),{});local row=rowFor(saved,user,id)
 assert(row and row.value,'character contribution account unavailable')
 row.revision=(row.revision or 0)+1
 Store.save(ledgerKey(m,id),saved)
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
 if not id then return nil,'identity_pending' end
 local saved=Store.load(ledgerKey(m,id),{});local row=saved.characters and saved.characters[roleKey(user)]
 if row then assert(row.username==user and row.steamId==id,'character contribution owner mismatch') end
 local rows=sources(m,user,id,saved)
 for _,source in ipairs(rows)do source.alreadyApplied=row and row.sources and row.sources[source.key]~=nil or false end
 return {accountVersion=2,guildId=m.progressId,username=user,steamId=id,expectedSeq=saved.seq,
  roleRevision=row and row.revision or 0,poolRevision=saved.poolRevision or 0,current=normalized(row and row.value),pool=C.copy(saved.value or (m.contributions or {})[id] or {}),sources=rows,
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
 local saved=Store.load(ledgerKey(m,id),{});local existing=saved.characters and rowFor(saved,user,id)
 local previous=existing and existing.requests and existing.requests[request.token]
 if previous then return previous.signature==fingerprint,previous.signature==fingerprint and 'already_recovered' or 'recovery_token_conflict' end
 if request.expectedSeq~=nil then
  if saved.seq~=request.expectedSeq then return false,'stale_recovery_plan' end
 elseif not exact(request.expectedRoleRevision) or not exact(request.expectedPoolRevision)
  or request.expectedRoleRevision~=(existing and existing.revision or 0)
  or request.expectedPoolRevision~=(saved.poolRevision or 0)
  or request.expectedRole~=signature(normalized(existing and existing.value)) then return false,'stale_recovery_plan' end
 local pool=saved.value or (m.contributions or {})[id] or {}
 if request.expectedPool~=signature(pool) then return false,'source_changed' end
 local poolValue=normalized(pool)
 if debit.total>poolValue.total or debit.available>poolValue.available or debit.weekly>poolValue.weekly then return false,'pool_insufficient' end
 local all=sources(m,user,id,saved);local seen,signatures={}, {};local addTotal,addAvailable,addWeekly=0,0,0
 for _,entry in ipairs(request.sources)do
  local found
  for _,source in ipairs(all)do if source.key==entry.key and source.signature==entry.signature then found=source end end
  if not found or found.reviewOnly then return false,'source_changed' end
  if found.alreadyPooled or existing and existing.sources and existing.sources[entry.key] then return false,'source_already_recovered' end
  if seen[entry.key] or signatures[found.signature] then return false,'duplicate_character_source' end
  if (entry.weekly or 0)>normalized(found.value).weekly then return false,'invalid_source_weekly' end
  addWeekly=addWeekly+(entry.weekly or 0)
  seen[entry.key]=true;signatures[found.signature]=true
  addTotal=addTotal+amount(found.value.total);addAvailable=addAvailable+amount(found.value.available)
 end
 if debit.total+addTotal==0 and debit.available+addAvailable==0 and debit.weekly==0 then return false,'empty_character_allocation' end
 local row=C.copy(existing or {username=user,steamId=id,value={},sources={},requests={}})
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
 load(m,id)
 saved.characterSchema=2;saved.characters=saved.characters or {};saved.characters[roleKey(user)]=row;saved.value=poolValue
 if debit.total>0 or debit.available>0 or debit.weekly>0 then saved.poolRevision=(saved.poolRevision or 0)+1 end
 value.pendingRecovery=pending(saved,row) or nil
 Store.save(ledgerKey(m,id),saved)
 return true,'recovered'
end
return M
