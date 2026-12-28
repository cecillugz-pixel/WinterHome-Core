if isClient and isClient() then return end
local Store=require 'WinterHome/WH_Store'
local C=require 'MewrenActivity/Tasks/MAT_Core'
local R={}
WinterHomeRecovery=R
local function admin(player)
 return player and player.getAccessLevel and tostring(player:getAccessLevel()):lower()=='admin'
end
local function state(player,scope)
 assert(scope=='daily','invalid_scope')
 local id=C.identity(player);if not id then error('identity_pending') end
 return MAT_Server and MAT_Server.pendingState(player),nil,id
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
 local ok,why=MAT_Server.recoverPending(target,yes)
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
