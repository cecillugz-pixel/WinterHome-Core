-- Read-only diagnostics and explicitly approved repair plans. No map scan,
-- no ModData replacement and no automatic summing of ambiguous balances.
local F=require 'MewrenActivity/Tasks/MAT_Config'
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local C=require 'MewrenActivity/Tasks/MAT_Core'
local Contributions=require 'MewrenGuild/MewrenGuild_Contributions'
local R={}
local ROOT='MewrenGuild/Recovery/'
local function readLedger(key)
 if type(key)~='string' or not key:match('^[%w_]+$') then return nil end
 local latest
 for slot=0,1 do
  local raw=F.read('WinterHome/'..key..'_'..slot..'.json',false,true)
  if raw then
   local ok,row=pcall(J.decode,raw)
   if ok and type(row)=='table' and type(row.seq)=='number' and row.seq%2==slot and (not latest or row.seq>latest.seq) then latest=row end
  end
 end
 return latest
end
function R.export(guilds)
 local users=(readLedger('identities') or {}).users or {}
 local ids=(readLedger('guild_ids') or {}).names or {}
 local base='contributions-'..tostring(getTimestamp());local suffix=1
 while F.read(ROOT..base..'-index.json',false,true) do suffix=suffix+1;base='contributions-'..tostring(getTimestamp())..'-'..suffix end
 local index={schemaVersion=1,kind='guild-contribution-diagnostics',accountVersion=2,recoveryVersion=4,serverTime=getTimestamp(),files={},identities=users}
 local guildNumber=0
 for name,m in pairs(guilds or {}) do
  guildNumber=guildNumber+1
  local keys={};for key in pairs(m.contributions or {}) do keys[#keys+1]=key end;table.sort(keys)
  local gid=m.progressId or ids[name]
  local characterIndex=gid and readLedger('contribution_roles_'..gid)
  local roleLedger=characterIndex
  local native=MewrenGuild and MewrenGuild.factionByName(name)
  local members={}
  if native then for user in pairs(MewrenGuild.members(native))do members[#members+1]=user end;table.sort(members) end
  for offset=1,math.max(1,#keys),32 do
   local part={schemaVersion=1,guild=name,guildId=gid,owner=m.owner,reputation=m.reputation,contributions={},ledgers={},donationReceipts={},characterDonationReceipts={},donations=C.copy(m.donations or {}),characterAccounts=true,members=members,characterIndex=characterIndex,characterKeys={}}
   for _,user in ipairs(members)do part.characterKeys[user]=Contributions.legacyKey(user):sub(8) end
   for user in pairs(characterIndex and characterIndex.users or {})do part.characterKeys[user]=Contributions.legacyKey(user):sub(8) end
   if roleLedger then part.ledgers['contribution_roles_'..gid]=roleLedger end
   for _,user in ipairs(members) do part.characterDonationReceipts[user]=readLedger(Contributions.donationKey(user)) end
   local function addLedger(id)
    if not gid or not id then return end
    local key='contribution_'..gid..'_'..id
    if not part.ledgers[key] then part.ledgers[key]=readLedger(key) end
    local record=part.ledgers[key]
    for _,role in pairs(record and record.characters or {})do
     if type(role.username)=='string' then part.characterKeys[role.username]=Contributions.legacyKey(role.username):sub(8);part.characterDonationReceipts[role.username]=readLedger(Contributions.donationKey(role.username)) end
    end
    if not id:match('^legacy_') and not part.donationReceipts[id] then part.donationReceipts[id]=readLedger('donation_'..id) end
   end
   -- Historical file identifiers are enumerated only for this manual export.
   -- This is not an identity lookup or a normal guild-account dependency.
   if offset==1 then
    local seen={};for _,oldId in pairs(users)do
     if type(oldId)=='string' and oldId:match('^%d+$') and not seen[oldId] then seen[oldId]=true;addLedger(oldId) end
    end
   end
   for _,ref in pairs(characterIndex and characterIndex.users or {})do
    if type(ref.key)=='string' then
     local record=readLedger(ref.key);part.ledgers[ref.key]=record
     for _,role in pairs(record and record.characters or {})do
      if type(role.username)=='string' then part.characterKeys[role.username]=Contributions.legacyKey(role.username):sub(8);part.characterDonationReceipts[role.username]=readLedger(Contributions.donationKey(role.username)) end
     end
    end
   end
   for i=offset,math.min(#keys,offset+31) do
    local key=keys[i];part.contributions[key]=C.copy(m.contributions[key])
    addLedger(users[key])
    if key:match('^%d+$') or key:match('^legacy_%x+$') or key:match('^test_%x+$') or key:match('^local_%d+$') then addLedger(key) end
    if not key:match('^legacy_') then
     addLedger('legacy_'..key:gsub('.',function(c)return string.format('%02x',string.byte(c))end))
    end
   end
   local path=ROOT..base..'-g'..guildNumber..'-p'..math.floor((offset-1)/32+1)..'.json'
   F.write(path,J.encode(part));index.files[#index.files+1]=path
  end
 end
 local path=ROOT..base..'-index.json';F.write(path,J.encode(index))
 return path
end
function R.applyFile(apply,provided)
 local raw=provided or F.read(ROOT..'approved-contribution-merges.json',false,true)
 if not raw then return nil end
 local plan=J.decode(raw)
 assert(plan.schemaVersion==1 and plan.approved==true and type(plan.entries)=='table','invalid approved contribution recovery plan')
 for _,entry in ipairs(plan.entries) do assert(type(entry)=='table','invalid contribution recovery entry') end
 local result={schemaVersion=1,serverTime=getTimestamp(),entries={}}
 for _,entry in ipairs(plan.entries) do
  local safe,ok,why=pcall(apply,entry)
  local code=safe and why or tostring(ok)
  result.entries[#result.entries+1]={guild=entry.guild,username=entry.username,ok=safe and ok==true,code=code}
  if code=='stale_recovery_plan' or code=='source_changed' or code=='recovery_identity_changed' or code=='identity_pending' or code=='recovery_target_changed' or code=='pool_insufficient' then result.needsReview=true end
 end
 local path=ROOT..'merge-results-'..tostring(getTimestamp())..'.json';F.write(path,J.encode(result));return path,result
end
return R
