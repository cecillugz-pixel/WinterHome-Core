-- Shared display/request state. Rewards are claimed in the weekly board only.
if isServer() and not isClient() then return end
require 'ISUI/ISContextMenu'
local Transport=require 'MewrenActivity/MAC_Transport'
local H={packs={},honor={badges={},titles={},equipped={}},receivedAt=0}
WinterHomeHonorClient=H
function H.send(command,args)
 local p=getSpecificPlayer(0)
 if p then Transport.send(p,'WinterHomeProgress',command,args or {}) end
end
function H.serverNow()
 return H.serverTime and H.serverTime+math.max(0,(getTimestampMs()-H.receivedAt)/1000) or getTimestamp()
end
function H.available(t)
 return t and not t.revoked and t.enabled~=false and t.rank<=3 and t.claimed and t.expires>H.serverNow()
end
function H.equipped(h)
 h=h or H.honor
 local key=h and h.equipped and h.equipped.title
 local title=key and h.titles and h.titles[key]
 if H.available(title) then return title,key end
end
function H.titleName(t)return t.name or getText('IGUI_WH_title_'..t.board..t.rank)end
function H.titleMenu(button)
 local menu=ISContextMenu.get(0,button:getAbsoluteX(),button:getAbsoluteY()+button:getHeight())
 local keys={}
 for key,t in pairs(H.honor and H.honor.titles or {}) do if H.available(t) then keys[#keys+1]=key end end
 table.sort(keys)
 for _,key in ipairs(keys) do
  local t=H.honor.titles[key]
  local option=menu:addOption(H.titleName(t),nil,function()H.send('equip',{key=key})end)
  option.notAvailable=H.honor.equipped.title==key
 end
 if #keys==0 then local o=menu:addOption(getText('IGUI_WH_noOwnedTitles'),nil,nil);o.notAvailable=true end
end
function H.isTitleAdmin()
 local p=getSpecificPlayer(0)
 return p and p.getAccessLevel and tostring(p:getAccessLevel()):lower()=='admin' or false
end
function H.adminTitleMenu(button,username)
 if not H.isTitleAdmin() then return end
 H.adminAnchor=button;H.adminTarget=username
 H.send('adminTitles',{username=username})
end
local function adminMessage(code)
 local key='IGUI_WH_result_'..tostring(code)
 return getText(key)
end
local function showAdminTitles(args)
 if not H.isTitleAdmin() or args.username~=H.adminTarget then return end
 local button=H.adminAnchor
 if not button or not button:getIsVisible() then return end
 local menu=ISContextMenu.get(0,button:getAbsoluteX(),button:getAbsoluteY()+button:getHeight())
 if not args.ok then
  local o=menu:addOption(adminMessage(args.code),nil,nil);o.notAvailable=true;return
 end
 local username=args.username
 local addParent=menu:addOption(getText('IGUI_WH_addTitle'),nil,nil)
 local addMenu=ISContextMenu:getNew(menu);menu:addSubMenu(addParent,addMenu)
 for _,board in ipairs({'kills','survival','guild'}) do
  local boardParent=addMenu:addOption(getText('IGUI_WH_titleBoard_'..board),nil,nil)
  local boardMenu=ISContextMenu:getNew(addMenu);addMenu:addSubMenu(boardParent,boardMenu)
  local found=false
  for _,t in ipairs(args.catalog or {}) do if t.board==board then
   found=true;local grantBoard,grantRank,name=t.board,t.rank,H.titleName(t)
   boardMenu:addOption(name,nil,function()
    if not H.isTitleAdmin() then return end
    require 'ISUI/ISModalDialog'
    local dialog=ISModalDialog:new(0,0,400,160,getText('IGUI_WH_confirmAddTitle',username,name),true,nil,function(_,clicked)
     if clicked.internal=='YES' and H.isTitleAdmin() then H.send('addTitle',{username=username,board=grantBoard,rank=grantRank}) end
    end)
    dialog:initialise();dialog:addToUIManager()
   end)
  end end
  boardParent.notAvailable=not found
 end
 local removeParent=menu:addOption(getText('IGUI_WH_removeTitle'),nil,nil)
 local removeMenu=ISContextMenu:getNew(menu);menu:addSubMenu(removeParent,removeMenu)
 if #(args.titles or {})==0 then
  removeParent.notAvailable=true
  local o=removeMenu:addOption(getText('IGUI_WH_noOwnedTitles'),nil,nil);o.notAvailable=true
 else
  for _,t in ipairs(args.titles) do
   local key,name=t.key,H.titleName(t)
   removeMenu:addOption(name,nil,function()
    if not H.isTitleAdmin() then return end
    require 'ISUI/ISModalDialog'
    local dialog=ISModalDialog:new(0,0,400,160,getText('IGUI_WH_confirmRemoveTitle',username,name),true,nil,function(_,clicked)
     if clicked.internal=='YES' and H.isTitleAdmin() then H.send('removeTitle',{username=username,key=key}) end
    end)
    dialog:initialise();dialog:addToUIManager()
   end)
  end
 end
end
function H.claimable()
 local n=0
 for _,t in pairs(H.honor and H.honor.titles or {}) do
  if t.expires>H.serverNow() and (not t.claimed or t.currencyUnconfigured) and not t.pending then n=n+1 end
 end
 return n
end
function H.receive(module,command,args)
 if type(args)~='table' then return end
 if module=='WinterHomeProgress' and command=='adminTitles' then showAdminTitles(args);return end
 if module=='WinterHomeProgress' and (command=='adminTitleAdded' or command=='adminTitleRemoved') then
  if not H.isTitleAdmin() then return end
  local panel=MewrenCharacterPanel and MewrenCharacterPanel.window
  if args.ok and panel and panel.readOnly and panel.targetName==args.username then MewrenCharacterPanel.requestProfile(args.username) end
  H.adminNotice=adminMessage(args.code)
  if H.adminAnchor then H.adminAnchor.tooltip=H.adminNotice end
  return
 end
 if module=='WinterHomeProgress' and command=='displays' then
  if H.displays and H.displays.session==args.session and args.sequence<=H.displays.sequence then return end
  H.displays=args;H.displaysAt=getTimestampMs()
  if args.honor and (not H.honor.revision or not args.honor.revision or args.honor.revision>=H.honor.revision) then H.honor=args.honor end
  if args.serverTime then H.serverTime=args.serverTime;H.receivedAt=getTimestampMs() end
  return
 end
 if module=='WinterHomeProgress' and command=='honor' or module=='MewrenServerLeaderboard' and command=='snapshot' then
  local h=args.honor
  if h and (not H.honor.revision or not h.revision or h.revision>=H.honor.revision) then H.honor=h end
  if args.packs then H.packs=args.packs end
  if args.serverTime then H.serverTime=args.serverTime;H.receivedAt=getTimestampMs() end
  if args.code then
   H.lastCode=args.code;H.results=args.results
   if H.packPending and MewrenGuildClient then
    local text=getText('IGUI_WH_result_'..args.code)
    MewrenGuildClient.notice=text~='IGUI_WH_result_'..args.code and text or getText('IGUI_WH_result_claim_complete')
   end
  end
  if command=='honor' then H.claimPending=false;H.packPending=false end
  if MewrenLeaderboard and MewrenLeaderboard.Window and MewrenLeaderboard.Window.updateClaim then MewrenLeaderboard.Window:updateClaim() end
  if MewrenGuildClient and MewrenGuildClient.window then MewrenGuildClient.window:visibleChildren() end
 end
end
Transport.registerClient('WinterHomeProgress',H.receive)
Events.OnServerCommand.Add(H.receive)
local lastStatus,lastDisplay=-10000,-10000
Events.OnTick.Add(function()
 if not getSpecificPlayer(0) then return end
 local at=getTimestampMs()
 local panel=MewrenCharacterPanel and MewrenCharacterPanel.window
 local guild=MewrenGuildClient and MewrenGuildClient.window
 local board=MewrenLeaderboard and MewrenLeaderboard.Window
 local visible=panel and panel:getIsVisible() or guild and guild:getIsVisible() or board and board:getIsVisible()
 if visible and at-lastStatus>=3000 then lastStatus=at;H.send('status') end
 if at-lastDisplay>=2500 then lastDisplay=at;H.send('displays') end
end)
local function reset()
 H.honor={badges={},titles={},equipped={}};H.packs={};H.displays=nil;H.serverTime=nil;H.lastCode=nil
 H.claimPending=false;H.packPending=false;H.adminAnchor=nil;H.adminTarget=nil;H.adminNotice=nil;lastStatus=-10000;lastDisplay=-10000
end
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index)if index==0 then reset();H.send('status') end end)end
Events.OnGameStart.Add(function()H.send('status')end)
return H
