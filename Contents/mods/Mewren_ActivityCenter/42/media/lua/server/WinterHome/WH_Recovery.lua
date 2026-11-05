if isClient and isClient() then return end
local Store=require 'WinterHome/WH_Store'
local C=require 'MewrenActivity/Tasks/MAT_Core'
local R={}
WinterHomeRecovery=R
local function admin(player)
 return player and player.getAccessLevel and tostring(player:getAccessLevel()):lower()=='admin'
end
local function state(player,scope)
 if scope=='daily' then
  local id=C.identity(player);if not id then error('identity_pending') end
  return MAT_Server and MAT_Server.pendingState(player),nil,id
 end
 if scope=='donation' then
  assert(MewrenGuildServer and MewrenGuildServer.donationState,'guild_unavailable')
  local row,key,user=MewrenGuildServer.donationState(player);assert(row and user,'character_unavailable');return row,key,user
 end
 if scope=='pack' then return require('WinterHome/WH_Rewards').packState(player) end
 local id=C.identity(player);if not id then error('identity_pending') end
 local prefix=({title='honor_'})[scope]
 assert(prefix,'invalid_scope')
 return Store.load(prefix..id,{}),prefix..id,id
end
function R.inspect(actor,target,scope)
 assert(admin(actor),'admin_required')
 local row=state(target,scope)
 return row and C.copy(row) or nil
end
function R.resolve(actor,target,args)
 assert(admin(actor),'admin_required')
 assert(type(args)=='table' and type(args.reason)=='string' and #args.reason>=8 and #args.reason<=500,'audit_reason_required')
 assert(args.decision=='delivered' or args.decision=='not_delivered','invalid_decision')
 local row,key,id=state(target,args.scope);assert(row and row.seq==args.expectedSeq,'stale_review')
 local yes=args.decision=='delivered'
 -- Intent is durable before mutation. Repeating the same review requires a
 -- fresh sequence; an interrupted review remains visible to the administrator.
 local audit=Store.load('recovery_audit',{entries={}})
 local record={actor=actor:getUsername(),target=id,targetUsername=target:getUsername(),scope=args.scope,key=args.key,reason=args.reason,decision=args.decision,seq=row.seq,at=getTimestamp(),status='intent'}
 audit.entries[#audit.entries+1]=record;Store.save('recovery_audit',audit)
 local ok,why
 if args.scope=='daily' then ok,why=MAT_Server.recoverPending(target,yes)
 elseif args.scope=='donation' then
  assert(row.pending and row.pending.username==target:getUsername(),'no_character_pending')
  if yes then row.pending.paid=true;Store.save(key,row);ok,why=MewrenGuildServer.finishDonation(id,row)
  else assert(not row.pending.paid,'payment_already_confirmed');row.pending=nil;Store.save(key,row);ok=true end
 elseif args.scope=='title' then
  local t=row.titles and row.titles[args.key];assert(t and t.pending,'no_pending')
  if yes then t.claimed=true;t.currencyUnconfigured=nil end
  t.pending=nil;Store.save(key,row);ok=true
 elseif args.scope=='pack' then
  local archived=row.pendingArchive and row.pendingArchive[args.key]
  local claim=archived or (row.claimed and row.claimed[args.key]);assert(claim and claim.status=='pending','no_pending')
  if archived then
   claim.status=yes and 'confirmed_delivered' or 'confirmed_not_delivered'
  elseif yes then claim.status='done' else row.claimed[args.key]=nil end
  Store.save(key,row);ok=true
 end
 record.status=ok and 'done' or 'rejected';record.result=why;Store.save('recovery_audit',audit)
 return ok,why
end
Events.OnClientCommand.Add(function(module,command,actor,args)
 if module~='WinterHomeRecovery' or not admin(actor) then return end
 args=type(args)=='table' and args or {}
 local target=type(args.username)=='string' and getPlayerFromUsername and getPlayerFromUsername(args.username)
 if not target then return end
 local ok,result,why=pcall(function()
  if command=='inspect' then return R.inspect(actor,target,args.scope) end
  if command=='resolve' then return R.resolve(actor,target,args) end
 end)
 if isServer() then sendServerCommand(actor,module,'result',{ok=ok,result=ok and result or nil,error=not ok and tostring(result) or why}) end
end)
return R
