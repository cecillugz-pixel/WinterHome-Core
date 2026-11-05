-- Reuse the native backend fixture; every account below is synthetic.
dofile(arg[1]..'/02_Maintainer/Validation/Progression/contribution_recovery_contract.lua')
local Store=require 'WinterHome/WH_Store'
local Parts=require 'MewrenGuild/MewrenGuild_Contributions'
local C=require 'MewrenActivity/Tasks/MAT_Core'
local G=MewrenGuild
local S=MewrenGuildServer
local faction=Faction.getFaction('NativeGuild')
local m=ModData.getOrCreate(G.DATA_KEY).guilds.NativeGuild
local admin={getUsername=function()return 'audit_admin'end,getAccessLevel=function()return 'admin'end}
C.identity=function()error('guild recovery must not authenticate Steam')end
local W=require 'WinterHome/WH_Progress';W.bind=C.identity;W.accountForName=C.identity
local function balance(total,available,weekly)return {total=total,available=available,weekly=weekly or 0,week=G.weekKey()}end
local function pool(id,total,available,weekly)
 local key='contribution_'..m.progressId..'_'..id
 local row=Store.load(key,{value=balance(total,available,weekly),characters={},characterSchema=2,poolRevision=0})
 Store.save(key,row);m.contributions[id]=C.copy(row.value);return key,row
end
local function open(user,total,available)
 faction:addPlayer(user);Parts.open(m,user)
 local key=Parts.characterLedgerKey(m,user)
 local data=Store.load(key,{});local row=data.characters[Parts.legacyKey(user):sub(8)]
 row.value=balance(total,available);Parts.save(m,user);return key
end
local function plan(sourceKey,user,total,available,weekly,token)
 local key=Parts.characterLedgerKey(m,user)
 local saved=Store.load(key,{});local role=saved.characters and saved.characters[Parts.legacyKey(user):sub(8)]
 local source=Store.load(sourceKey,{})
 return {guild='NativeGuild',guildId=m.progressId,username=user,accountVersion=2,mode='transfer_character',sourceKey=sourceKey,targetKey=key,
  expectedRoleRevision=role and role.revision or 0,expectedPoolRevision=source.poolRevision or 0,expectedRole=Parts.signature(role and role.value or balance(0,0)),expectedPool=Parts.signature(source.value),
  pool={total=total,available=available,weekly=weekly or 0},token=token,reason='manually reviewed separate legacy source and exact character allocation'}
end
local k,source=pool('76561198090000111',200,150,20)
open('split_alpha',30,17);open('split_beta',20,11)
local first=plan(k,'split_alpha',120,90,10,'split_alpha_once')
assert(not S.applyContributionRecovery({getAccessLevel=function()return ''end},first))
assert(S.applyContributionRecovery(admin,first))
assert(Parts.open(m,'split_alpha').available==107 and Parts.open(m,'split_alpha').total==150)
assert(source.value.available==60 and source.value.total==80)
local second=plan(k,'split_beta',80,60,10,'split_beta_once')
assert(S.applyContributionRecovery(admin,second))
assert(Parts.open(m,'split_beta').available==71 and source.value.available==0)
assert(S.applyContributionRecovery(admin,first));assert(Parts.open(m,'split_alpha').available==107)
Parts.open(m,'split_alpha').available=100;Parts.save(m,'split_alpha')
assert(S.applyContributionRecovery(admin,first));assert(Parts.open(m,'split_alpha').available==100,'replay must retain subsequent spending')
local conflict=C.copy(first);conflict.pool.available=89
local ok,code=S.applyContributionRecovery(admin,conflict);assert(not ok and code=='recovery_token_conflict')
print('PASS real admin backend without Steam: independent existing roles, exact old-pool split, preserved new earnings/spending, conservation, replay and token conflict')
local k2=pool('76561198090000222',50,40)
local stale=plan(k2,'split_alpha',50,40,0,'stale_target')
Parts.creditDonation(m,'split_alpha',nil,G.dayKey()+3,G.weekKey())
ok,code=S.applyContributionRecovery(admin,stale);assert(not ok and code=='stale_recovery_plan')
assert(Store.load(k2,{}).value.available==40)
local bad=plan(k2,'split_alpha',50,41,0,'excess')
ok,code=S.applyContributionRecovery(admin,bad);assert(not ok and code=='pool_insufficient')
print('PASS target changes reject stale plan without debiting source; over-allocation is rejected')

if arg[2] then
 local f=assert(io.open(arg[2],'r'));local bundle=require('MewrenActivity/Tasks/MAT_JSON').decode(f:read('*a'));f:close()
 local v=bundle.sourceValue or balance(200,150,20)
 local sourceKey,source=pool(bundle.sourceId,v.total,v.available,v.weekly)
 open('e2e_alpha',30,17);open('e2e_beta',20,11)
 for _,role in ipairs(bundle.historicalRoles or {})do
  local key,ledger=pool(role.id,0,0);ledger.characters[Parts.legacyKey(role.username):sub(8)]={username=role.username,value=C.copy(role.value),revision=role.revision,sources={},requests={}};Store.save(key,ledger)
 end
 -- Match the synthetic export's actual per-role revision, independently of
 -- unrelated accounts in the shared destination container.
 local data=Store.load(Parts.characterLedgerKey(m,'e2e_alpha'),{})
 for _,name in ipairs({'e2e_alpha','e2e_beta'})do data.characters[Parts.legacyKey(name):sub(8)].revision=1 end
 for _,role in ipairs(bundle.targets or {})do data.characters[Parts.legacyKey(role.username):sub(8)].value=C.copy(role.value) end
 Store.save(Parts.characterLedgerKey(m,'e2e_alpha'),data)
 for key,value in pairs(bundle.rawSources or {})do m.contributions[key]=C.copy(value) end
 if bundle.history then m.contributions[Parts.legacyKey('e2e_alpha')]=balance(40,30) end
 local F=require 'MewrenActivity/Tasks/MAT_Config'
 local J=require 'MewrenActivity/Tasks/MAT_JSON'
 F.write('MewrenGuild/Recovery/approved-contribution-merges.json',J.encode({schemaVersion=1,approved=true,entries=bundle.requests}))
 assert(S.runContributionRecoveryFile(admin))
 local expected=bundle.expected and bundle.expected[1] or bundle.history and 137 or 107
 local expectedBeta=bundle.expected and bundle.expected[2] or 71
 assert(Parts.open(m,'e2e_alpha').available==expected and Parts.open(m,'e2e_beta').available==expectedBeta and source.value.available==0)
 assert(S.runContributionRecoveryFile(admin));assert(Parts.open(m,'e2e_alpha').available==expected)
 print('PASS exact offline-generated native JSON executes against real Lua accounts, preserving current income/spending and total pool conservation')
end

-- Inject interruption at either cross-ledger boundary and reload only the real
-- persistence modules, as on server restart. No hand-edited transaction state.
local function reboot()
 for _,name in ipairs({'WinterHome/WH_Store','MewrenGuild/MewrenGuild_Contributions'})do package.loaded[name]=nil end
 Store=require 'WinterHome/WH_Store';Parts=require 'MewrenGuild/MewrenGuild_Contributions'
end
for _,boundary in ipairs({'before_credit','after_credit'})do
 local id=boundary=='before_credit' and '76561198090000333' or '76561198090000444'
 local key=pool(id,100,80,10);local user='resume_'..boundary
 local targetKey=open(user,20,7);local request=plan(key,user,100,80,10,'resume_once')
 local save=Store.save
 Store.save=function(saveKey,row)
  if saveKey==targetKey then
   if boundary=='after_credit' then save(saveKey,row)end
   error('simulated server interruption '..boundary)
  end
  return save(saveKey,row)
 end
 assert(not pcall(Parts.transfer,m,user,request));Store.save=save
 reboot()
 assert(Store.load(key,{}).value.available==0)
 local current=Parts.open(m,user)
 if boundary=='before_credit' then assert(current.available==7)else assert(current.available==87)end
 -- New income/spending while a debited journal awaits manual resume is retained.
 current.available=current.available+3;current.total=current.total+3;Parts.save(m,user)
 assert(Parts.transfer(m,user,request))
 assert(Parts.open(m,user).available==90)
 assert(Parts.transfer(m,user,request));assert(Parts.open(m,user).available==90)
 reboot();assert(Parts.transfer(m,user,request));assert(Parts.open(m,user).available==90)
end
print('PASS actual interruption before/after credit, durable debit, manual resume, intervening income, module reload and repeated replay never duplicate or lose funds')
-- Same-ledger legacy roles remain supported; one snapshot commits both sides.
local sameKey,same=pool('76561198090000555',100,75)
local idx=Store.load('contribution_roles_'..m.progressId,{users={}})
idx.users.same_role={username='same_role',key=sameKey,legacyId='76561198090000555'};Store.save('contribution_roles_'..m.progressId,idx)
Parts.open(m,'same_role')
assert(Parts.transfer(m,'same_role',plan(sameKey,'same_role',100,75,0,'same_once')))
assert(Parts.open(m,'same_role').available==75 and same.value.available==0)
print('PASS legacy same-ledger transfer remains atomic and native index is unchanged')

-- A journal resumed next week credits historical total/available but cannot
-- inflate the new week's activity/contribution counters.
local k3=pool('76561198090000777',10,10,10)
local dest=open('next_week',20,7);local request=plan(k3,'next_week',10,10,10,'next_week_once')
local save=Store.save
Store.save=function(key,row)if key==dest then error('interrupted before credit')end;return save(key,row)end
assert(not pcall(Parts.transfer,m,'next_week',request));Store.save=save;reboot()
local originalWeek=G.weekKey;local nextWeek=originalWeek()+1;G.weekKey=function()return nextWeek end
assert(Parts.transfer(m,'next_week',request))
assert(Parts.open(m,'next_week').available==17 and Parts.open(m,'next_week').weekly==0)
G.weekKey=originalWeek
print('PASS next-week manual resume preserves total/available and does not add old weekly contribution into the new week')

-- A role can have several old account containers. Native routing must stay
-- usable and must not re-seed an original snapshot already imported there.
local roleName='automatic_multi_account'
local legacy=Parts.legacyKey(roleName)
local oldValue=balance(100,80)
local multi={progressId='guild_auto_multi',contributions={[legacy]=C.copy(oldValue)}}
local sourceKeys={}
for i,v in ipairs({balance(120,87),balance(10,7,10)})do
 local id=i==1 and '76561198090000901' or '76561198090000902'
 multi.contributions[id]=balance(0,0)
 local key='contribution_'..multi.progressId..'_'..id;sourceKeys[i]=key
 local ledger=Store.load(key,{value=balance(0,0),characterSchema=2,characters={}})
 ledger.characters[legacy:sub(8)]={username=roleName,value=v,revision=1,sources=i==1 and {['legacy:'..legacy]={signature=Parts.signature(oldValue)}} or {},requests={}}
 Store.save(key,ledger)
end
assert(Parts.open(multi,roleName).available==0,'old imported role snapshot must not be auto-seeded again')
local target=Parts.characterLedgerKey(multi,roleName);assert(target=='contribution_roles_'..multi.progressId)
for i,key in ipairs(sourceKeys)do
 local p=Parts.preview(multi,roleName);local origin=Store.load(key,{}).characters[legacy:sub(8)]
 local request={accountVersion=2,mode='transfer_character_role',sourceKey=key,sourceRole=legacy:sub(8),targetKey=target,
  pool=C.copy(origin.value),expectedPoolRevision=origin.revision,expectedPool=Parts.signature(origin.value),expectedRoleRevision=p.roleRevision,expectedRole=Parts.signature(p.current),token='auto_role_'..i,reason='automatically matched native username across separate historical account containers'}
 if i==1 then
  local save=Store.save;Store.save=function(key,row)if key==target then error('interrupted role-account credit')end;return save(key,row)end
  assert(not pcall(Parts.transfer,multi,roleName,request));Store.save=save;reboot()
 end
 assert(Parts.transfer(multi,roleName,request));assert(Parts.transfer(multi,roleName,request))
end
assert(Parts.open(multi,roleName).available==94 and Parts.open(multi,roleName).total==130)
print('PASS multiple historical accounts for one native role: route remains independent, imported old snapshot is not cloned, two current account balances accumulate once with spending retained')
