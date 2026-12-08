if isClient() then return end
local N=require "MewrenBandit/API"
local D=require "MewrenBandit/Story"
local JSON=require "MewrenActivity/MAC_JSON"
local Identity=require "MewrenActivity/Tasks/MAT_Core"
local Actions=require "MewrenActivity/MAC_ActionCore"
local Main=require "MewrenActivity/Mainline/MML_Server"
local Access=require "MewrenBandit/CasinoStoryAccess"
local H={sessions=setmetatable({},{__mode="k"}),rates=setmetatable({},{__mode="k"})}
local proof
local interactionProof
local function send(player,cmd,data) N.Server.Send(player,cmd,data) end
local function context(player,d)
 local tasks={}
 return {task=function(id)
  if not tasks[id] then local value,err=Main.queryNPC(player,id);tasks[id]={value,err} end
  return tasks[id][1],tasks[id][2]
 end,flag=function(key)
  local flags,err=Access.flags(player,d)
  return flags and flags[key]==true or false,err
 end}
end
local function valid(player,s)
 local S=N.Server;local d=S.db.entries[s.id]
 if not d or d.lease~=s.lease or d.dialogueMode~="story" or not S.EffectiveStory(d)
  or s.username~=player:getUsername() or s.online~=player:getOnlineID() or player:isDead() then return nil,"stale_dialogue" end
 local body=S.Body(d.id)
 if not body or not N.Near(player,{x=body:getX(),y=body:getY(),z=body:getZ()},N.Config.interactRadius) then return nil,"too_far" end
 return d
end
Actions.registerEventSource("npc",{"NPC_DIALOGUE_CONFIRMED","NPC_INTERACTION_STARTED"},function(player,event)
  if event.type=="NPC_INTERACTION_STARTED" then
   local p=interactionProof
   if not p or p.player~=player or p.event~=event or N.Server.db.entries[p.npc.id]~=p.npc then return false end
   local body=N.Server.Body(p.npc.id)
   return body~=nil and not player:isDead() and N.Near(player,{x=body:getX(),y=body:getY(),z=body:getZ()},N.Config.interactRadius)
  end
 if not proof or proof.player~=player or proof.event~=event then return false end
 local d=valid(player,proof.session)
 if not d or d~=proof.npc or not D.Match(proof.node.when,context(player,d)) then return false end
 return D.Match(proof.option.when,context(player,d)) and D.Match(proof.option.enabledWhen,context(player,d))
end)
function H.StartInteraction(player,d)
  if not Main.wantsInteraction(d) then return true end
  -- Future lottery availability must not silently suppress an opening NPC event.
  -- The normal reward provider still validates every actual claim later.
  local ready,why=Main.eventReadyNPC(player);if not ready then return false,why end
  local event={type="NPC_INTERACTION_STARTED",receiptId=getRandomUUID(),occurredAt=getTimestamp(),committed=true,amount=1,
   data={npcId=d.id,npcKey=d.npcKey or d.id,storyKey=d.storyKey or ""}}
  interactionProof={player=player,npc=d,event=event}
  local ok,accepted,reason=pcall(Actions.publishEvent,"npc",player,event);interactionProof=nil
  if not ok then return false,"consumer_failed" end
  if accepted then Main.syncNPC(player) end
  return accepted,reason
end
local function closed(player,s,reason)
 H.sessions[player]=nil
 send(player,"storyClosed",{id=s.id,session=s.token,lease=s.lease,message=reason})
end
function H.Invalidate(id)
 for player,s in pairs(H.sessions) do if s.id==id then closed(player,s,"stale_dialogue") end end
end
-- Coalesce committed mainline changes in the existing session lifecycle tick.
function H.MarkDirty(player)
 if player then local s=H.sessions[player];if s then s.dirty=true end
 else for _,s in pairs(H.sessions) do s.dirty=true end end
end
Main.onNPCStateChanged=H.MarkDirty
local function entry(d,ctx)
 local story=N.Server.EffectiveStory(d)
 local nodes=D.Index(story)
 for _,e in ipairs(story.entries or {}) do
  if D.Match(e.when,ctx) and D.Match(nodes[e.node].when,ctx) then return e.node,nodes end
 end
 return story.entry,nodes
end
local function normalize(player,s,d)
 local ctx=context(player,d);local selected,nodes=entry(d,ctx)
 if s.entry~=selected or not nodes[s.node] or not D.Match(nodes[s.node].when,ctx) then
  s.entry=selected;s.node=selected;s.page=1;s.history={}
 end
 return nodes,ctx
end
local function payload(player,s,d)
 local nodes,ctx=normalize(player,s,d);local node=nodes[s.node];local options={}
 if s.page==D.Pages(node) then
  for _,o in ipairs(node.options or {}) do
   if D.Match(o.when,ctx) then
    local ready,why=D.Match(o.enabledWhen,ctx)
    if ready and s.used[node.id..":"..o.id] then ready=false;why=N.Text("IGUI_MewrenBandit_StoryAlreadyConfirmed") end
    local destination=o.next or o.topic
    if ready and destination and not o.event and not o.submit and not o.setFlag and not D.Match(nodes[destination].when,ctx) then
     ready=false;why=N.Text("IGUI_MewrenBandit_StoryNextBlocked")
    end
    if ready and o.service then
     local found=false
     for _,a in ipairs(d.actions) do if a.id==o.service and N.Services[a.service] and Access.allowed(player,d,a.id) then found=true end end
     if not found then ready=false;why=N.Text("IGUI_MewrenBandit_StoryServiceMissing") end
    end
    options[#options+1]={id=o.id,label=o.label,ready=ready,reason=not ready and (o.disabledText or why) or nil}
   end
  end
 end
 local actions={}
 for _,a in ipairs(d.actions) do if Access.visible(player,d,a.id) then actions[#actions+1]={id=a.id,label=a.label,ready=N.Services[a.service]~=nil} end end
 local nextReady=node.next and D.Match(nodes[node.next].when,ctx) or false
 return {id=d.id,name=d.name,lease=d.lease,portrait=d.portrait,actions=actions,dialogue=D.Text(node,s.page),
  story={session=s.token,revision=s.revision,node=node.id,page=s.page,pages=D.Pages(node),options=options,
   canContinue=s.page<D.Pages(node) or nextReady,canBack=false}}
end
local function reply(player,s,d,message,force,push,ack)
 local data=payload(player,s,d)
 local signature=JSON.encode(data)
 local changed=s.signature~=signature
 s.dirty=nil
 if push and not changed then return end
 if force or changed then
  s.revision=s.revision+1;data.story.revision=s.revision
  signature=JSON.encode(data)
 end
 s.signature=signature
 data.request=s.request;data.story.message=message;data.story.ack=ack
 if push then data.story.push=true end
 send(player,"dialogue",data)
end
function H.Open(player,d,request)
 if d.dialogueMode~="story" or not N.Server.EffectiveStory(d) then H.sessions[player]=nil;return false end
 local selected=entry(d,context(player,d))
 local s={id=d.id,lease=d.lease,username=player:getUsername(),online=player:getOnlineID(),token=getRandomUUID(),
  revision=0,node=selected,entry=selected,page=1,history={},used={},receipts={},steps=0}
 s.request=request;H.sessions[player]=s;reply(player,s,d,nil,true);s.request=nil;return true
end
local function move(s,key)
 if key and key~=s.node then
  s.node=key;s.page=1
 end
end
local function confirm(player,s,d,node,o)
 local key=node.id..":"..o.id
 if o.event then
  local id,err=Identity.identity(player);if not id then return false,err end
  local ready,why=Main.eventReadyNPC(player);if not ready then return false,why end
  local receipt=s.receipts[key]
  if not receipt then receipt={id=getRandomUUID(),at=getTimestamp()};s.receipts[key]=receipt end
  local event={type="NPC_DIALOGUE_CONFIRMED",receiptId=receipt.id,occurredAt=receipt.at,committed=true,amount=1,
   data={npcId=d.id,npcKey=d.npcKey or d.id,storyKey=d.storyKey or "",dialogueId=o.event.dialogueId,nodeId=node.id,optionId=o.id}}
  proof={player=player,session=s,npc=d,node=node,option=o,event=event}
  local ok,accepted,why=pcall(Actions.publishEvent,"npc",player,event)
  proof=nil
  if not ok then return false,"consumer_failed" end
  if not accepted then return false,why end
  s.used[key]=true;Main.syncNPC(player)
 elseif o.submit then
  return Main.submitNPC(player,o.submit.task,o.submit.goal)
 elseif o.setFlag then
  local flags,err=Access.flags(player,d,true);if not flags then return false,err end
  local count=0;for _ in pairs(flags) do count=count+1 end
  if flags[o.setFlag.key]==nil and count>=D.MAX_FLAGS then return false,"flag_limit" end
  flags[o.setFlag.key]=o.setFlag.value;s.used[key]=true
 end
 return true,N.Text("IGUI_MewrenBandit_StoryConfirmed")
end
function H.Command(player,args)
 if type(args.id)~="string" or #args.id>128 or type(args.session)~="string" or #args.session>128
  or type(args.operation)~="string" or #args.operation>16
  or (args.request~=nil and (type(args.request)~="number" or args.request<1 or args.request>2147483647 or args.request~=math.floor(args.request)))
  or (args.option~=nil and (type(args.option)~="string" or #args.option>64)) then return end
 local s=H.sessions[player]
 if not s then
  send(player,"storyClosed",{id=args.id,session=args.session,message=N.Text("IGUI_MewrenBandit_StoryExpired")});return
 end
 -- A stale close/request must never affect a newer session.
 if args.id~=s.id or args.session~=s.token then return end
 local d,why=valid(player,s)
 if not d then closed(player,s,why);return end
 if args.operation=="end" then closed(player,s);return end
 -- Legacy clients may still send refresh; new clients never do.
 local function respond(message,force) reply(player,s,d,message,force,false,args.request) end
 if args.lease~=s.lease or args.revision~=s.revision then respond(N.Text("IGUI_MewrenBandit_StoryStateUpdated"),true);return end
 if args.operation=="refresh" then respond();return end
 local now=getTimestampMs()
 if H.rates[player] and now-H.rates[player]<150 then respond(N.Text("IGUI_MewrenBandit_StoryRateLimited"),true);return end
 H.rates[player]=now
 s.steps=s.steps+1
 if s.steps>512 then closed(player,s,N.Text("IGUI_MewrenBandit_StoryMaxSteps"));return end
 local previousNode=s.node;local previousPage=s.page
 local nodes,ctx=normalize(player,s,d)
 if previousNode~=s.node or previousPage~=s.page then respond(N.Text("IGUI_MewrenBandit_StoryTaskStateUpdated"),true);return end
 local node=nodes[s.node]
 if args.operation=="continue" and s.page<D.Pages(node) then s.page=s.page+1
 elseif args.operation=="continue" and node.next and D.Match(nodes[node.next].when,ctx) then move(s,node.next)
 elseif args.operation=="choose" and s.page==D.Pages(node) then
  local option
  for _,o in ipairs(node.options or {}) do if o.id==args.option then option=o;break end end
  if not option or s.used[node.id..":"..option.id] or not D.Match(option.when,ctx) or not D.Match(option.enabledWhen,ctx) then
   respond(option and (option.disabledText or N.Text("IGUI_MewrenBandit_StoryChoiceBlocked")) or N.Text("IGUI_MewrenBandit_StoryInvalidChoice"),true);return
  end
  local destination=option.next or option.topic
  if destination and not option.event and not option.submit and not option.setFlag and not D.Match(nodes[destination].when,ctx) then
   respond(N.Text("IGUI_MewrenBandit_StoryNextBlocked"),true);return
  end
  if option.service then
   local ok,reason=N.Server.OpenService(player,d.id,option.service,nil,s.lease,nil,s.token)
   if ok then H.sessions[player]=nil else respond(reason or N.Text("IGUI_MewrenBandit_StoryServiceOpenFailed"),true) end
   return
  end
  local ok,reason=confirm(player,s,d,node,option)
  if not ok then respond(reason or N.Text("IGUI_MewrenBandit_StoryOperationFailed"),true);return end
  if option.close then closed(player,s,reason);return end
  move(s,destination);respond(reason or N.Text("IGUI_MewrenBandit_StoryOperationSuccess"),true);return
 else respond(N.Text("IGUI_MewrenBandit_StoryOperationUnavailable"),true);return end
 respond(nil,true)
end
function H.Tick()
 local connected
 if isServer() then
  connected={};local players=getOnlinePlayers()
  for i=0,players:size()-1 do connected[players:get(i)]=true end
 end
 for player,s in pairs(H.sessions) do
  if connected and not connected[player] then H.sessions[player]=nil
  else
   local d,why=valid(player,s)
   if not d then closed(player,s,why)
   elseif s.dirty then
    local ok,err=pcall(reply,player,s,d,nil,false,true)
    if not ok then
     print("[MewrenNPC/Story] state push failed: "..tostring(err))
     closed(player,s,"storage_error")
    end
   end
  end
 end
end
return H
