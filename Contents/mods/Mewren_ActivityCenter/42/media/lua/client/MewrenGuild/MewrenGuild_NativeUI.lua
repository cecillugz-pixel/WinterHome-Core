if isServer() and not isClient() then return end
require 'MewrenGuild_Client'
local C,G=MewrenGuildClient,MewrenGuild
local openingAdminFaction=false
local function showGuild()
 if not C.window or not C.window:getIsVisible() then C.open() end
end
local function applicationsOnly()
 C.notice=G.tr('IGUI_MewrenGuild_ApplicationsOnly')
end
local function closeNativeDialog(dialog)
 if not dialog then return end
 if dialog.javaObject then dialog:setVisible(false);dialog:removeFromUIManager() end
end
local function removeFactionEntry(panel)
 if not panel or not panel.factionBtn then return end
 local button=panel.factionBtn
 button:setEnable(false);button:setVisible(false)
 if panel._mewrenRemovedFactionButton==button then return end
 local nextY=nil
 for _,child in pairs(panel:getChildren()) do
  if child~=button and child.y>button.y and (not nextY or child.y<nextY) then nextY=child.y end
 end
 local shift=nextY and nextY-button.y or button.height+10
 panel:removeChild(button)
 for _,child in pairs(panel:getChildren()) do
  if child.y>button.y then child:setY(child.y-shift) end
 end
 panel:setHeight(panel.height-shift)
 -- Vanilla updateButtons() still accesses this reference. Keep the detached
 -- object for compatibility; it is absent from the Lua/Java child trees.
 panel._mewrenRemovedFactionButton=button
end
local function replaceNativeWindow(class)
 if not class then return end
 local existing=class.instance
 if existing then
  closeNativeDialog(existing)
  class.instance=nil
 end
 local originalAdd=class.addToUIManager
 function class:addToUIManager()
  -- Client's player entry is removed. Preserve the separate privileged
  -- administrator list until the guild mod has its own server-wide admin UI.
  local adminContext=class~=ISCreateFactionUI and
   (openingAdminFaction or (class~=ISFactionUI and ISFactionUI and ISFactionUI.instance and ISFactionUI.instance._mewrenAdminFactionWindow))
  if adminContext and Capability and Capability.FactionCheat then
   local player=self.player or getSpecificPlayer(0)
   local ok,allowed=pcall(function()return player:getRole():hasCapability(Capability.FactionCheat)end)
   if ok and allowed then self._mewrenAdminFactionWindow=true;return originalAdd(self) end
  end
  closeNativeDialog(self)
  if class.instance==self then class.instance=nil end
  showGuild()
 end
end
local function install()
 if C._nativeUIInstalled then return end
 C._nativeUIInstalled=true
 pcall(require,'ISUI/UserPanel/ISFactionUI')
 pcall(require,'ISUI/UserPanel/ISCreateFactionUI')
 pcall(require,'ISUI/UserPanel/ISUserPanelUI')
 pcall(require,'ISUI/UserPanel/ISCreateFactionTagUI')
 pcall(require,'ISUI/UserPanel/ISFactionAddPlayerUI')
 pcall(require,'ISUI/AdminPanel/ISFactionsList')
 if ISFactionsList then
  local originalClick=ISFactionsList.onClick
  function ISFactionsList:onClick(button)
   if button.internal~='VIEW' then return originalClick(self,button) end
   openingAdminFaction=true
   local ok,result=pcall(originalClick,self,button)
   openingAdminFaction=false
   if not ok then error(result) end
   return result
  end
 end
 if ISUserPanelUI then
  local originalCreate=ISUserPanelUI.create
  function ISUserPanelUI:create()
   originalCreate(self)
   removeFactionEntry(self)
  end
  local originalUpdate=ISUserPanelUI.updateButtons
  function ISUserPanelUI:updateButtons()
   originalUpdate(self)
   removeFactionEntry(self)
  end
  local originalClick=ISUserPanelUI.onOptionMouseDown
  function ISUserPanelUI:onOptionMouseDown(button,x,y)
   if button.internal=='FACTIONPANEL' then self:close();showGuild();return end
   return originalClick(self,button,x,y)
  end
  removeFactionEntry(ISUserPanelUI.instance)
 end
 -- Only faction invitations are disabled. Safehouse invitation APIs remain separate.
 sendFactionInvite=applicationsOnly
 acceptFactionInvite=applicationsOnly
 if ISFactionUI then
  -- An invitation may already be on screen when this mod is loaded/reloaded.
  -- Remove those dialogs as well as the handler for future invitations.
  for host,dialog in pairs(ISFactionUI.inviteDialogs or {}) do
   closeNativeDialog(dialog)
   ISFactionUI.inviteDialogs[host]=nil
  end
  local originalClick=ISFactionUI.onClick
  function ISFactionUI:onClick(button)
   if not self._mewrenAdminFactionWindow then
    applicationsOnly();closeNativeDialog(self)
    if ISFactionUI.instance==self then ISFactionUI.instance=nil end
    showGuild();return
   end
   if button.internal=='ADDPLAYER' then
    applicationsOnly();showGuild()
    if C.window and C.data.mine and C.data.mine.canManage then C.window:manage('applications') end
    return
   end
   return originalClick(self,button)
  end
  local originalUpdate=ISFactionUI.updateButtons
  function ISFactionUI:updateButtons()
   originalUpdate(self)
   if self.addPlayer then self.addPlayer:setEnable(false);self.addPlayer:setVisible(false) end
  end
  if Events.ReceiveFactionInvite then
   Events.ReceiveFactionInvite.Remove(ISFactionUI.ReceiveFactionInvite)
   ISFactionUI.ReceiveFactionInvite=applicationsOnly
   Events.ReceiveFactionInvite.Add(ISFactionUI.ReceiveFactionInvite)
  end
 end
 -- Native creation and member-management windows are never presented to
 -- players. Their old button callbacks must not provide another create path.
 if ISCreateFactionUI then
  function ISCreateFactionUI:onClick()
   closeNativeDialog(self)
   if ISCreateFactionUI.instance==self then ISCreateFactionUI.instance=nil end
   showGuild()
  end
 end
 if sendFactionCreate then
  local nativeCreate=sendFactionCreate
  sendFactionCreate=function(name,owner)
   local pending=C.nativeCreation
   local player=getSpecificPlayer(0)
   if pending and pending.name==name and player and owner==player:getUsername() then
    return nativeCreate(name,owner)
   end
   showGuild();C.notice=G.tr('IGUI_MewrenGuild_CreateNeedsTag')
  end
 end
 -- Legacy callers may still construct an old faction dialog. They use the
 -- guild window instead of exposing a second set of player-facing controls.
 for _,class in pairs({ISFactionUI,ISCreateFactionUI,ISCreateFactionTagUI,ISFactionAddPlayerUI}) do
  replaceNativeWindow(class)
 end
end
Events.OnGameStart.Add(install)
