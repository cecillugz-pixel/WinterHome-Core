if isServer() then return end
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "KnoxGamble_Client"
local C=require "MewrenCasino/Config"
local furniture=require "MewrenCasino/Furniture"
MewrenCasinoClient=MewrenCasinoClient or {state={},gameSeq=0}
local U=MewrenCasinoClient
U.pendingRequests=U.pendingRequests or {};U.requestSeq=U.requestSeq or 0
local panel,hud
local function money(n)return KnoxGamble.money(n or 0)end
local function notify(ok,text)
 if not text or text=="" then return end
 U.message=tostring(C.localize(text));U.messageOK=ok==true
 local p=getPlayer()
 if p and HaloTextHelper then if ok then HaloTextHelper.addGoodText(p,U.message) else HaloTextHelper.addBadText(p,U.message) end end
end
local function request(cmd,args)
 args=args or {}
 if cmd~="state" and U.inflight then return end
 if cmd~="state" and not U.nonce then
  U.waitingService={command=cmd,args=args};request("state");return
 end
 args.nonce=U.nonce
 local grant=panel and panel.context
 if grant and cmd~="state" and cmd~="registerCard" then
  if not grant.valid then notify(false,getText("IGUI_MewrenCasino_UI_001"));return end
  if grant.npcID then
   args.npcID=grant.npcID;args.npcAction=grant.actionID;args.npcTicket=grant.ticket
  end
 end
 U.requestSeq=U.requestSeq+1;args.mcRequestId=U.requestSeq
 if cmd~="state" then U.inflight=U.requestSeq;U.pendingRequests[U.requestSeq]={command=cmd,time=getTimestampMs()} end
 if isClient() then sendClientCommand(getPlayer(),"Mewren_Casino",cmd,args)
 else require "MewrenCasino_Runtime";C.LocalCommand("Mewren_Casino",cmd,getPlayer(),args) end
end
U.service=request
local function blankCard()
 local function scan(inv,depth)
  if depth>16 then return end
  local list=inv:getItems()
  for i=0,list:size()-1 do
   local item=list:get(i)
   if item:getFullType()=="KnoxGamble.RewardsCard" and not item:getModData().mcOwner then return item:getID() end
   if instanceof(item,"InventoryContainer") then local id=scan(item:getInventory(),depth+1);if id then return id end end
  end
 end
 return scan(getPlayer():getInventory(),0)
end
local function button(win,x,y,w,text,fn)
 local b=ISButton:new(x,y,w,34,text,win,fn)
 b:initialise();b:instantiate()
 b.backgroundColor={r=.12,g=.115,b=.10,a=.94}
 b.backgroundColorMouseOver={r=.38,g=.30,b=.13,a=.98}
 b.borderColor={r=.72,g=.57,b=.28,a=.95}
 b.textColor={r=1,g=.94,b=.75,a=1}
 win:addChild(b);return b
end
local P=require "MewrenCasino/ServiceUI"(U,C,request,blankCard,notify)
-- Leave the service through its existing NPC interaction grant, then ask the NPC
-- to show its FIRST dialogue menu again. Never reopen a cached/stale UI panel.
function P:BackToNPC()
 local ctx=self.context
 local npc=MewrenNPC
 local client=npc and npc.Client
 local player=ctx and (ctx.player or getPlayer())
 local entry=ctx and client and client.entries and client.entries[ctx.npcID]
 if not (ctx and ctx.valid and ctx.npcID and entry and player
      and (not ctx.lease or entry.lease==ctx.lease)
      and npc and type(npc.Near)=="function" and npc.Config
      and npc.Near(player,entry.position,npc.Config.interactRadius)
      and client and type(client.RequestDialogue)=="function") then
  -- If the NPC is missing, has been replaced, or is too far away, end safely.
  self:Close()
  return
 end
 local id=ctx.npcID
 -- The NPC keeps interactionWindow pointed to this view. Releasing it BEFORE
 -- RequestDialogue is necessary: RequestDialogue refuses an active interaction.
 self:Close(true)
 if type(ctx.finish)=="function" then ctx.finish(self)
 elseif type(client.FinishInteraction)=="function" then client.FinishInteraction(self)
 else return end
 ctx.valid=false
 client.RequestDialogue(player,id)
end
function P:Close(keepInteraction)
 if self.cardDetail and self.cardDetail.onClose then self.cardDetail:onClose();self.cardDetail=nil end
 self:setVisible(false);self:removeFromUIManager()
 if panel==self then panel=nil end
 if keepInteraction~=true and self.context and self.context.finish then self.context.finish(self)end
end
function U.openServices(context,data)
 if not context or not context.valid then notify(false,getText("IGUI_MewrenCasino_UI_042"));return end
 if panel then panel:Close(true) end
 panel=P:new(context,data);panel:initialise();panel:addToUIManager();U.message="";request("state")
 return panel
end
function U.openMembership(player,item)
 require "KnoxGamble_Rewards"
 KnoxGamble.Client.openRewards(player or getPlayer(),item)
end
function U.openReissue()
 local win=ISPanel:new((getCore():getScreenWidth()-440)/2,(getCore():getScreenHeight()-140)/2,440,140);win.moveWithMouse=true;win:initialise()
 local entry=ISTextEntryBox:new(getPlayer():getUsername(),20,28,400,30);entry:initialise();entry:instantiate();win:addChild(entry)
 button(win,20,86,190,getText("IGUI_MewrenCasino_UI_043"),function(target)request("reissueCard",{username=entry:getText()});target:removeFromUIManager()end)
 button(win,230,86,190,getText("IGUI_MewrenCasino_UI_044"),function(target)target:removeFromUIManager()end);win:addToUIManager()
end
local H=ISPanel:derive("MewrenCasinoBalanceHUD")
function H:render()
 ISPanel.render(self);local s=U.state
 local icon=s.member and getTexture("media/textures/MewrenCasino/Tier_"..tostring(s.tier or "bronze")..".png")
 if icon then self:drawTextureScaledAspect(icon,10,10,28,28,1,1,1,1) end
 self:drawText(getText("IGUI_MewrenCasino_UI_031")..money(s.total),46,10,.94,.88,.68,1,UIFont.Medium)
 self:drawText(getText("IGUI_MewrenCasino_UI_045")..money(s.redeemable)..getText("IGUI_MewrenCasino_UI_033")..money(s.reward),12,43,.82,.86,.89,1,UIFont.Small)
 self:drawText(s.member and s.tierName or getText("IGUI_MewrenCasino_UI_034"),12,67,.94,.82,.5,1,UIFont.Small)
end
local function visibleZone(p)
 for _,v in ipairs(U.state.zones or {}) do if p:getX()>=v.x1 and p:getX()<=v.x2 and p:getY()>=v.y1 and p:getY()<=v.y2 and (v.z==nil or math.floor(p:getZ())==v.z) then return true end end
 return false
end
local last,requested=0,0
local function tick()
 local now=getTimestampMs();if now-last<500 then return end;last=now
 local p=getPlayer();if not p then return end
 for id,entry in pairs(U.itemMetadata or {}) do
  local md=entry.md
  local item=p:getInventory():getItemWithIDRecursiv(id)
  if item then for key,value in pairs(md) do item:getModData()[key]=value end;U.itemMetadata[id]=nil
  elseif now-entry.time>30000 then U.itemMetadata[id]=nil end
 end
 if U.helloPending and now-(U.helloAt or 0)>3000 then U.helloAt=now;KnoxGamble.Client.send("hello",{}) end
 for seq,entry in pairs(U.gameOutbox or {}) do
  if now-entry.time>10000 then
   U.gameOutbox[seq]=nil;KnoxGamble.Client.gameNotice("IGUI_MewrenCasino_GameTimeout")
   KnoxGamble.Client.send("hello",{})
  end
 end
 for id,entry in pairs(U.pendingRequests) do if now-entry.time>8000 then U.pendingRequests[id]=nil;if U.inflight==id then U.inflight=nil end;notify(false,getText("IGUI_MewrenCasino_UI_046"));request("state") end end
 if now-requested>30000 or requested==0 then requested=now;request("state") end
 if panel and panel.context then
  -- NPC-specific distance and ticket renewal belong only to NPC-origin windows.
  local ctx=panel.context
  if ctx.valid==false then panel:Close()
  elseif ctx.npcID then
   local npc=MewrenNPC
   local e=npc and npc.Client and npc.Client.entries and npc.Client.entries[ctx.npcID]
   if not e or not npc.Near(p,e.position,npc.Config.interactRadius) then
    ctx.valid=false;panel:Close()
   elseif now>=panel.renewAt and not U.inflight then
    panel.renewAt=now+90000;npc.Client.RequestOpen(p,ctx.npcID,ctx.actionID)
   end
  elseif type(ctx.isValid)=="function" and not ctx.isValid(p) then ctx.valid=false;panel:Close() end
 end
 if not hud then hud=H:new(getCore():getScreenWidth()-355,110,335,96);hud:initialise();hud.backgroundColor={r=.04,g=.055,b=.07,a=.9};hud.moveWithMouse=true;hud:setCapture(false);hud:addToUIManager() end
 hud:setVisible(visibleZone(p))
end
local function onServer(module,cmd,args)
 if module~="Mewren_Casino" then return end;args=args or {}
 if cmd=="State" then
  C.localizeData(args)
  args.tierName=C.localize(args.tierName);args.error=C.localize(args.error)
  if args.nextTier then args.nextTier.name=C.localize(args.nextTier.name) end
  U.state=args;U.ready=true
  if panel then panel:refreshFromState() end
  if args.error then notify(false,args.error) end
 elseif cmd=="ItemMetadata" then
  U.itemMetadata=U.itemMetadata or {};U.itemMetadata[args.itemId]={md=args.md,time=getTimestampMs()}
 elseif cmd=="ServiceToken" then
  U.nonce=args.nonce
  if U.waitingService then local q=U.waitingService;U.waitingService=nil;request(q.command,q.args) end
 elseif cmd=="Result" then
  if args.requestId then U.pendingRequests[args.requestId]=nil;if U.inflight==args.requestId then U.inflight=nil end end
  notify(args.ok,args.message)
 elseif cmd=="GameToken" then
  if U.gameEpoch==args.epoch then U.gameSeq=math.max(U.gameSeq or 0,args.seq or 0)
  else U.gameEpoch=args.epoch;U.gameSeq=args.seq or 0 end
  local queue=U.pendingGames or {};U.pendingGames={};U.helloPending=false
  for _,entry in ipairs(queue) do KnoxGamble.Client.send(entry.command,entry.args) end
 elseif cmd=="GameAck" then
  local entry=U.gameOutbox and U.gameOutbox[args.seq]
  if entry and entry.args.mcEpoch==args.epoch then U.gameOutbox[args.seq]=nil end
 elseif cmd=="GameRetry" then
  local entry=U.gameOutbox and U.gameOutbox[args.seq]
  if entry and entry.args.mcEpoch==args.epoch then
   U.gameOutbox[args.seq]=nil
   if not entry.args.mcRetried then entry.args.mcRetried=true;KnoxGamble.Client.send(entry.command,entry.args)
   else KnoxGamble.Client.gameNotice("IGUI_MewrenCasino_GameSessionError") end
  end
 end
end
local function localAdmin(p) return p and ((not isServer() and not isClient()) or string.lower(tostring(p:getAccessLevel()))=="admin") end
local function worldMenu(num,context,objects,test)
    if test then return end
    local p=getSpecificPlayer(num);if not p then return end
    local sq=objects[1] and objects[1]:getSquare();if not sq then return end
    if localAdmin(p) then
        local opt=context:addOption(getText("IGUI_MewrenCasino_Menu_AdminTools"),nil,nil);local sub=ISContextMenu:getNew(context);context:addSubMenu(opt,sub)
        local function add(title,cmd,args) sub:addOption(title,nil,function() request(cmd,args or {}) end) end
        sub:addOption(getText("IGUI_MewrenCasino_UI_047"),nil,U.openReissue)
        local at={x=sq:getX(),y=sq:getY(),z=sq:getZ()}
        add(getText("IGUI_MewrenCasino_Admin_SetFirstCorner"),"zoneStart",at);add(getText("IGUI_MewrenCasino_Admin_SetSecondCorner"),"zoneEnd",at)
        local kinds={};for kind in pairs(furniture) do kinds[#kinds+1]=kind end;table.sort(kinds)
        for _,kind in ipairs(kinds) do local def=furniture[kind]
            local item=sub:addOption(getText("IGUI_MewrenCasino_Menu_PlacePrefix")..getText(def.labelKey),nil,nil);local faces=ISContextMenu:getNew(sub);sub:addSubMenu(item,faces)
            for _,face in ipairs({"S","E","N","W"}) do
                if def.faces[face] then
                    local args={x=at.x,y=at.y,z=at.z,kind=kind,face=face}
                    faces:addOption(face,nil,function() request("spawn",args) end)
                end
            end
        end

    end
end
function U.membershipBadge()
 if not U.state.member then return nil end
 return {tier=U.state.tier,texture="media/textures/MewrenCasino/Tier_"..tostring(U.state.tier)..".png",tooltip=U.state.tierName,clickable=false}
end
Events.OnTick.Add(tick)
U.Receive=onServer
Events.OnServerCommand.Add(onServer)
Events.OnFillWorldObjectContextMenu.Add(worldMenu)
return U
