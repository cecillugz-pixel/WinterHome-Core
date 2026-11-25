-- Shared display/request state. Rewards are claimed in the weekly board only.
if isServer() and not isClient() then return end
require 'ISUI/ISContextMenu'
local Transport=require 'MewrenActivity/MAC_Transport'
local H={packs={},honor={badges={},titles={},equipped={}},receivedAt=0,chatTitles={},chatDefinitions={}}
local titleAttempts,nextTitleRequest,receivedTitles=0,0,false
WinterHomeHonorClient=H
function H.send(command,args)
 local p=getSpecificPlayer(0)
 if p then Transport.send(p,'WinterHomeProgress',command,args or {}) end
end
function H.titlesChanged()
 H.titleRevision=(H.titleRevision or 0)+1
 if WinterHomeChatTitles then WinterHomeChatTitles.refresh() end
end
function H.serverNow()
 return H.serverTime and H.serverTime+math.max(0,(getTimestampMs()-H.receivedAt)/1000) or getTimestamp()
end
function H.available(t)
 return t and not t.revoked and t.enabled~=false and (t.board=='special' or t.rank<=3) and t.claimed and t.expires>H.serverNow()
end
function H.equipped(h)
 h=h or H.honor
 local key=h and h.equipped and h.equipped.title
 local title=key and h.titles and h.titles[key]
 if H.available(title) then return title,key end
end
function H.titleName(t)return t.name or getText('IGUI_WH_title_'..t.board..t.rank)end
-- Same RGB triplets as the overhead plaque; display only.
local rankTextColors={
 [1]={r=1.00,g=0.84,b=0.42,a=1},
 [2]={r=0.90,g=0.73,b=1.00,a=1},
 [3]={r=0.72,g=0.86,b=1.00,a=1},
}
function H.titleColor(t)
 if not t then return nil end
 if t.board=='special' then
  local defs=H.chatDefinitions.special
  local item=defs and defs[t.rank]
  return t.color or (item and item.color) or {r=1,g=1,b=1,a=1}
 end
 local rank=tonumber(t.rank)
 if not rank and type(t.labelKey)=='string' then
  rank=tonumber(t.labelKey:match('(%d+)$'))
 end
 return rankTextColors[rank] or t.color
end
-- Context-menu option.color controls the icon, not its label. Scope the
-- tint to this menu and restore inherited drawing on its next clear().
local function tintTitleMenu(menu,colors)
 local originalDraw=menu.drawText
 local originalClear=menu.clear
 menu.drawText=function(self,value,x,y,r,g,b,a,font)
  local tint=colors[value]
  if tint then return originalDraw(self,value,x,y,tint.r,tint.g,tint.b,a,font) end
  return originalDraw(self,value,x,y,r,g,b,a,font)
 end
 menu.clear=function(self,...)
  self.drawText=originalDraw
  self.clear=originalClear
  return originalClear(self,...)
 end
end
function H.titleMenu(button)
 local menu=ISContextMenu.get(0,button:getAbsoluteX(),button:getAbsoluteY()+button:getHeight())
 local keys={}
 local colors={}
 for key,t in pairs(H.honor and H.honor.titles or {}) do if H.available(t) then keys[#keys+1]=key end end
 table.sort(keys)
 for _,key in ipairs(keys) do
  local t=H.honor.titles[key]
  local name=H.titleName(t)
  local option=menu:addOption(name,nil,function()H.send('equip',{key=key})end)
  option.notAvailable=H.honor.equipped.title==key
  colors[name]=H.titleColor(t)
 end
 if #keys==0 then local o=menu:addOption(getText('IGUI_WH_noOwnedTitles'),nil,nil);o.notAvailable=true end
 if #keys>0 then tintTitleMenu(menu,colors) end
end
function H.isTitleAdmin()
 local p=getSpecificPlayer(0)
 return p and p.getAccessLevel and tostring(p:getAccessLevel()):lower()=='admin' or false
end
function H.adminTitleMenu(button,username,action)
 if not H.isTitleAdmin() then return end
 H.adminAnchor=button;H.adminTarget=username;H.adminAction=action=='add' and 'add' or 'remove'
 H.send('adminTitles',{username=username,action=H.adminAction})
end
local function adminMessage(code)
 local key='IGUI_WH_result_'..tostring(code)
 return getText(key)
end
local function showAdminTitles(args)
 if not H.isTitleAdmin() or args.username~=H.adminTarget or (args.action or 'remove')~=H.adminAction then return end
 local button=H.adminAnchor
 if not button or not button:getIsVisible() then return end
 local menu=ISContextMenu.get(0,button:getAbsoluteX(),button:getAbsoluteY()+button:getHeight())
 if args.ok and H.adminAction=='add' then
  local catalog=args.catalog or {}
  for _,t in ipairs(catalog)do
   local board,rank,name,username=t.board,t.rank,H.titleName(t),args.username
   local option=menu:addOption(name,nil,function()
    if not H.isTitleAdmin() then return end
    require 'ISUI/ISModalDialog'
    local dialog=ISModalDialog:new(0,0,440,180,getText('IGUI_WH_confirmAddTitle',username,name),true,nil,function(_,clicked)
     if clicked.internal=='YES' and H.isTitleAdmin() then H.send('grantTitle',{username=username,board=board,rank=rank}) end
    end)
    dialog:initialise();dialog:addToUIManager()
   end)
   option.notAvailable=t.owned or t.enabled==false
  end
  if #catalog==0 then local o=menu:addOption(getText('IGUI_WH_noOwnedTitles'),nil,nil);o.notAvailable=true end
  return
 end
 if not args.ok or #args.titles==0 then
  local o=menu:addOption(args.ok and getText('IGUI_WH_noOwnedTitles') or adminMessage(args.code),nil,nil);o.notAvailable=true;return
 end
 for _,t in ipairs(args.titles) do
  local key,name,username=t.key,H.titleName(t),args.username
  menu:addOption(name,nil,function()
   if not H.isTitleAdmin() then return end
   require 'ISUI/ISModalDialog'
   local dialog=ISModalDialog:new(0,0,400,160,getText('IGUI_WH_confirmRemoveTitle',username,name),true,nil,function(_,clicked)
    if clicked.internal=='YES' and H.isTitleAdmin() then H.send('removeTitle',{username=username,key=key}) end
   end)
   dialog:initialise();dialog:addToUIManager()
  end)
 end
end
function H.claimable()
 local n=0
 for _,t in pairs(H.honor and H.honor.titles or {}) do
  if t.expires>H.serverNow() and (not t.claimed or t.currencyUnconfigured) and not t.pending then n=n+1 end
 end
 return n
end
local function receiveHonor(h)
 if not h or H.honor.revision and h.revision and h.revision<H.honor.revision then return false end
 if h.week and H.honor.week and h.week~=H.honor.week then H.claimCode=nil;H.results=nil end
 H.honor=h
 return true
end
local function refreshOwnTitle()
 local player=getSpecificPlayer(0)
 local title=H.equipped()
 if not player or not title then return end
 local username=player:getUsername()
 local cached=H.chatTitles[username]
 if cached and cached.board==title.board and cached.rank==title.rank and cached.expiresAt==title.expires then return end
 H.chatTitles[username]={board=title.board,rank=title.rank,expiresAt=title.expires}
 H.titlesChanged()
end
function H.receive(module,command,args)
 if type(args)~='table' then return end
 if module=='WinterHomeProgress' and command=='chatTitles' then
  for name,title in pairs(args.entries or {}) do H.chatTitles[name]=title or nil end
  if args.definitions then H.chatDefinitions=args.definitions end
  if args.serverTime then H.serverTime=args.serverTime;H.receivedAt=getTimestampMs() end
  H.titlesChanged()
  local p=getSpecificPlayer(0)
  local bonus=MewrenCharacterPanel and MewrenCharacterPanel.BonusClient
  if bonus and p and (args.definitions or (args.entries and args.entries[p:getUsername()]~=nil)) then bonus.request(true) end
  return
 end
 if module=='WinterHomeProgress' and command=='adminTitles' then showAdminTitles(args);return end
 if module=='WinterHomeProgress' and (command=='adminTitleRemoved' or command=='adminTitleGranted') then
  if not H.isTitleAdmin() then return end
  local panel=MewrenCharacterPanel and MewrenCharacterPanel.window
  if args.ok and panel and panel.readOnly and panel.targetName==args.username then MewrenCharacterPanel.requestProfile(args.username) end
  H.adminNotice=adminMessage(args.code)
  if H.adminAnchor then H.adminAnchor.tooltip=H.adminNotice end
  return
 end
 if module=='WinterHomeProgress' and command=='titles' then
  if receivedTitles or type(args.chatTitles)~='table' or type(args.chatTitles.entries)~='table' then return end
  receivedTitles=true
  H.chatTitles=args.chatTitles.entries;H.chatDefinitions=args.chatTitles.definitions or {}
  receiveHonor(args.honor)
  if args.serverTime then H.serverTime=args.serverTime;H.receivedAt=getTimestampMs() end
  H.titlesChanged()
  return
 end
 if module=='WinterHomeProgress' and command=='honor' or module=='MewrenServerLeaderboard' and command=='snapshot' then
  local updated=receiveHonor(args.honor)
  if args.packs then H.packs=args.packs end
  if args.serverTime then H.serverTime=args.serverTime;H.receivedAt=getTimestampMs() end
  if updated and command=='honor' and args.request=='equip' and args.ok==true then refreshOwnTitle() end
  if args.code then
   H.lastCode=args.code
   if args.request=='claimAll' or args.request=='claim' or not args.request and H.claimPending then H.claimCode=args.code;H.results=args.results end
   if (args.request=='pack' or not args.request and H.packPending) and MewrenGuildClient then
    local text=getText('IGUI_WH_result_'..args.code)
    MewrenGuildClient.notice=text~='IGUI_WH_result_'..args.code and text or getText('IGUI_WH_result_claim_complete')
   end
  end
  if command=='honor' then
   if not args.request or args.request=='claimAll' or args.request=='claim' then H.claimPending=false end
   if not args.request or args.request=='pack' then H.packPending=false end
  end
  if MewrenLeaderboard and MewrenLeaderboard.Window and MewrenLeaderboard.Window.updateClaim then MewrenLeaderboard.Window:updateClaim() end
  if MewrenGuildClient and MewrenGuildClient.window then MewrenGuildClient.window:visibleChildren() end
 end
end
Transport.registerClient('WinterHomeProgress',H.receive)
Events.OnServerCommand.Add(H.receive)
local lastStatus=-10000
Events.OnTick.Add(function()
 local player=getSpecificPlayer(0)
 if not player then return end
 local at=getTimestampMs()
 -- Both startup events can fire before the server registers the local player.
 -- Wait for the assigned online ID and stop retrying once the snapshot arrives.
 if player==H.initialPlayer and not receivedTitles and titleAttempts<3 and at>=nextTitleRequest
    and (not isClient() or player:getOnlineID()~=-1) then
  titleAttempts=titleAttempts+1
  nextTitleRequest=at+2000
  H.send('titles')
 end
 local guild=MewrenGuildClient and MewrenGuildClient.window
 if guild and guild:getIsVisible() and at-lastStatus>=3000 then lastStatus=at;H.send('guildStatus') end
end)
local function reset()
 H.honor={badges={},titles={},equipped={}};H.packs={};H.serverTime=nil;H.lastCode=nil;H.claimCode=nil;H.results=nil
 H.claimPending=false;H.packPending=false;H.adminAnchor=nil;H.adminTarget=nil;H.adminAction=nil;H.adminNotice=nil;lastStatus=-10000
 H.chatTitles={};H.chatDefinitions={};H.initialPlayer=nil
 titleAttempts,nextTitleRequest,receivedTitles=0,0,false
 H.titlesChanged()
end
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
local function start()
 local p=getSpecificPlayer(0)
 if not p or H.initialPlayer==p then return end
 reset();H.initialPlayer=p
end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index)if index==0 then start() end end)end
Events.OnGameStart.Add(start)
return H
