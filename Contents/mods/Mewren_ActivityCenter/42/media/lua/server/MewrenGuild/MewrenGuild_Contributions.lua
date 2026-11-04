-- Account migration/recovery for the existing guild contribution currency.
-- Never delete old rows, infer balance from reputation, or blindly sum histories.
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
 return table.concat({amount(p.total),amount(p.available),amount(p.weekly),tostring(p.week or ''),tostring(p.donationDay or '')},':')
end
local function ledgerKey(m,id)return 'contribution_'..m.progressId..'_'..id end
local function sources(m,user,id)
 local rows={};local legacy=M.legacyKey(user)
 local function add(key,value,reviewOnly)
  if type(value)=='table' and (amount(value.total)>0 or amount(value.available)>0) then
   rows[#rows+1]={key=key,value=C.copy(value),signature=signature(value),reviewOnly=reviewOnly or nil}
  end
 end
 if user~=id then add('username:'..user,m.contributions[user]) end
 add('legacy:'..legacy,m.contributions[legacy])
 add('legacy-ledger:'..legacy,Store.load(ledgerKey(m,legacy),{}).value)
 local archive=id and Store.load(ledgerKey(m,id),{}).migrationMirror
 if archive then add('steam-mirror:'..id,archive.value,true) end
 return rows
end
function M.open(m,user,id)
 m.contributions=m.contributions or {}
 if not id then
  -- A member-list read while Steam is unresolved must not move the old account
  -- into a temporary key or create/persist a zero account.
  local old=m.contributions[user] or m.contributions[M.legacyKey(user)]
  if not old then old=Store.load(ledgerKey(m,M.legacyKey(user)),{}).value end
  return normalized(old)
 end
 local saved=Store.load(ledgerKey(m,id),{})
 local mirror=m.contributions[id];local changed=false
 if not saved.migrationMirror and type(saved.value)=='table' and type(mirror)=='table'
  and (amount(mirror.total)>0 or amount(mirror.available)>0) and signature(saved.value)~=signature(mirror) then
  -- Preserve divergent same-account evidence, but never sum this potentially
  -- overlapping snapshot. One backup only; do not grow per-transaction history.
  saved.migrationMirror={value=C.copy(mirror),canonicalValue=C.copy(saved.value),at=getTimestamp(),canonicalSeq=saved.seq};changed=true
 end
 local prior=saved.value or m.contributions[id]
 local p=normalized(prior)
 local applied=saved.contributionRecovery or {sources={}}
 local unique,first,count={},nil,0
 for _,source in ipairs(sources(m,user,id)) do
  if not source.reviewOnly and not applied.sources[source.key] and not unique[source.signature] then
   unique[source.signature]=true;count=count+1;first=source
  end
 end
 changed=changed or type(prior)=='table' and prior.week~=p.week
 local empty=p.total==0 and p.available==0 and p.weekly==0 and not p.donationDay
 if count==1 and empty and (not saved.migrationMirror or signature(saved.migrationMirror.value)==first.signature) then
  -- A single old balance can seed an untouched account without overlap.
  p=normalized(first.value)
  for _,source in ipairs(sources(m,user,id)) do
   if source.signature==first.signature then applied.sources[source.key]={signature=source.signature,mode='seed',at=getTimestamp()} end
  end
  saved.contributionRecovery=applied;changed=true
 elseif not saved.value and type(prior)=='table' then changed=true end
 saved.value=p
 if changed then Store.save(ledgerKey(m,id),saved) end
 m.contributions[id]=p
 return p
end
function M.preview(m,user,id)
 if not id then return nil,'identity_pending' end
 M.open(m,user,id)
 local saved=Store.load(ledgerKey(m,id),{})
 local rows=sources(m,user,id)
 for _,source in ipairs(rows) do
  source.alreadyApplied=saved.contributionRecovery and saved.contributionRecovery.sources[source.key]~=nil or false
 end
 return {guildId=m.progressId,username=user,steamId=id,expectedSeq=saved.seq,current=C.copy(saved.value),sources=rows}
end
function M.apply(m,user,id,request)
 if type(request)~='table' or request.mode~='add_disjoint' then return false,'explicit_disjoint_merge_required' end
 if type(request.reason)~='string' or #request.reason<8 or #request.reason>500 then return false,'audit_reason_required' end
 local plan,err=M.preview(m,user,id);if not plan then return false,err end
 local saved=Store.load(ledgerKey(m,id),{})
 local recovery=saved.contributionRecovery or {sources={}}
 local previous=recovery.sources[request.sourceKey]
 if previous then
  if previous.signature==request.expectedSource then return true,'already_recovered' end
  return false,'source_already_recovered'
 end
 if request.expectedSeq~=saved.seq then return false,'stale_recovery_plan' end
 local chosen
 for _,source in ipairs(plan.sources) do if source.key==request.sourceKey then chosen=source end end
 if not chosen or chosen.signature~=request.expectedSource then return false,'source_changed' end
 local before=C.copy(saved.value);local added=normalized(chosen.value);local result=normalized(before)
 result.total=result.total+added.total;result.available=result.available+added.available
 -- This repair restores historical currency, not this week's contribution.
 added.weekly=0
 if added.donationDay and (not result.donationDay or added.donationDay>result.donationDay) then result.donationDay=added.donationDay end
 -- Mark matching mirrors in the SAME atomic ledger save as the restored money.
 for _,source in ipairs(plan.sources) do
  if source.signature==chosen.signature then recovery.sources[source.key]={signature=source.signature,mode='add_disjoint',at=getTimestamp()} end
 end
 recovery.last={before=before,added=added,after=C.copy(result),source=request.sourceKey,actor=tostring(request.actor or 'server'),at=getTimestamp(),reason=tostring(request.reason or '')}
 saved.contributionRecovery=recovery;saved.value=result;Store.save(ledgerKey(m,id),saved)
 m.contributions[id]=result
 return true,'recovered'
end
return M
