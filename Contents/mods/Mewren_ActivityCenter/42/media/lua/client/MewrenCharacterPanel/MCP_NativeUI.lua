-- Reuse the running game's native descriptions and literature window.
-- Never copy skill effects/XP percentages or replace health/protection/temperature.
if isServer() and not isClient() then return end
require 'ISUI/ISToolTip'
require 'XpSystem/ISUI/ISSkillProgressBar'
require 'XpSystem/ISUI/ISCharacterScreen'
require 'XpSystem/ISUI/ISCharacterInfoWindow'
if not ISLiteratureUI then pcall(require,'ISUI/ISLiteratureUI') end
local N={}
local function ready()
 return ISLiteratureUI and ISLiteratureUI.new and ISSkillProgressBar and ISSkillProgressBar.updateTooltip and ISSkillProgressBar.getPerkXp
  and ISSkillProgressBar.getXpForLvl and ISCharacterScreen and ISCharacterScreen.onShowLiterature
end
function N.hideTooltip(owner)
 if owner.mcpNativeTooltip then
  owner.mcpNativeTooltip:setVisible(false);owner.mcpNativeTooltip:removeFromUIManager();owner.mcpNativeTooltip=nil
 end
end
function N.showTooltip(owner,title,description,x,y)
 local tooltip=owner.mcpNativeTooltip
 if not tooltip then
  tooltip=ISToolTip:new();tooltip:initialise();tooltip:instantiate();tooltip:setOwner(owner)
  owner.mcpNativeTooltip=tooltip;tooltip:addToUIManager()
 end
 tooltip:setName(title);tooltip.description=description
 tooltip:setVisible(true);tooltip:setDesiredPosition(x,y)
 return tooltip
end
function N.skillMessage(subject,perk,selected)
 if not subject or not perk or not ready() then return nil end
 local state={char=subject,perk=perk,level=subject:getPerkLevel(perk:getType())}
 state.xpForLvl=ISSkillProgressBar.getXpForLvl(perk,state.level)
 state.xp=math.min(ISSkillProgressBar.getPerkXp(state),state.xpForLvl)
 ISSkillProgressBar.updateTooltip(state,math.max(0,math.min(9,selected)))
 return state.message
end
function N.openLiterature(page)
 local player=page.subject
 if not player or player._mcpProfile or not ready() then return false end
 local num=player:getPlayerNum()
 local window=getPlayerInfoPanel(num)
 local screen=window and window.charScreen
 if not screen then return false end
 -- This is the original button's callback on the original screen instance.
 ISCharacterScreen.onShowLiterature(screen)
 return true
end
local function canReplace()
 local m=MewrenCharacterPanel
 return ready() and m and type(m.open)=='function' and m.ProfilePages and m.ProfilePages.Skills
end
local function blocked(name)
 return xpSystemText and (name==xpSystemText.info or name==xpSystemText.skills)
end
function N.apply(window)
 if not canReplace() or not window or not window.panel then return end
 local panel=window.panel
 local active=panel:getActiveView()
 local floating={}
 for _,view in ipairs({window.charScreen,window.characterView}) do
  if view then
   if view.removeTooltip then view:removeTooltip() end
   view:setVisible(false)
   local parent=view.parent
   if parent and parent~=panel then
    parent:removeChild(view);parent:setVisible(false);parent:removeFromUIManager();floating[parent]=true
   end
   panel:removeView(view)
  end
 end
 for i=#(ISCharacterInfoWindow.view or {}),1,-1 do
  if floating[ISCharacterInfoWindow.view[i]] then table.remove(ISCharacterInfoWindow.view,i) end
 end
 -- removeView selects another record but does not make its view visible.
 if active==window.charScreen or active==window.characterView or not active then
  if window.healthView then panel:activateView(xpSystemText.health) end
 end
end
local function install()
 if N.installed or not ISCharacterInfoWindow then return end
 N.installed=true
 local create=ISCharacterInfoWindow.createChildren
 function ISCharacterInfoWindow:createChildren(...)
  create(self,...);N.apply(self)
 end
 local restore=ISCharacterInfoWindow.RestoreLayout
 if restore then
  function ISCharacterInfoWindow:RestoreLayout(...)
   restore(self,...);N.apply(self)
  end
 end
 local toggle=ISCharacterInfoWindow.toggleView
 function ISCharacterInfoWindow:toggleView(name,...)
  if canReplace() then
   N.apply(self)
   if blocked(name) then
    MewrenCharacterPanel.open()
    local page=name==xpSystemText.skills and 'skills' or 'overview'
    MewrenCharacterPanel.window:selectPageById(page)
    return
   end
  end
  return toggle(self,name,...)
 end
end
local function existing()
 install()
 for num=0,3 do
  if getSpecificPlayer(num) and getPlayerInfoPanel then N.apply(getPlayerInfoPanel(num)) end
 end
end
install()
Events.OnGameStart.Add(existing)
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function()existing()end)end
return N
