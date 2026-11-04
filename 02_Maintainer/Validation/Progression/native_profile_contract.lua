-- Test native delegation, lifecycle and retained tabs. Optional vanilla sources
-- are read from work only, never copied into the Workshop distribution.
local root=assert(arg[1]);local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'client/?.lua;'..base..'shared/?.lua;'..package.path
function isClient()return true end;function isServer()return false end
UIFont={Small=1,Medium=2,Large=3}
local U={};U.__index=U
function U:derive(name)local c={Type=name};c.__index=c;return setmetatable(c,{__index=self})end
function U:new(x,y,w,h)return setmetatable({x=x or 0,y=y or 0,width=w or 0,height=h or 0,children={},visible=true},self)end
function getTexture(path)return {path=path}end
function U:drawTextureScaled(texture,x,y,w,h)
 assert(texture.path=='media/ui/ArrowUp.png' and w==8 and h==12)
 self.bookArrows=(self.bookArrows or 0)+1
end
function U:initialise()end;function U:instantiate()end;function U:createChildren()end
function U:addChild(c)self.children[#self.children+1]=c;c.parent=self end
function U:removeChild(c)for i=#self.children,1,-1 do if self.children[i]==c then table.remove(self.children,i)end end;c.parent=nil end
function U:setVisible(v)self.visible=v end
function U:setX(v)self.x=v end;function U:setY(v)self.y=v end
function U:getAbsoluteX()return self.x end;function U:getAbsoluteY()return self.y end
function U:addToUIManager()self.added=(self.added or 0)+1 end
function U:removeFromUIManager()self.removed=true end
ISPanel=U;ISPanelJoypad=U;ISUI3DModel=U
ISButton=U:derive('ISButton')
function ISButton:new(x,y,w,h,title,target,callback)local o=U.new(self,x,y,w,h);o.title=title;o.target=target;o.callback=callback;return o end
for _,p in ipairs({'ISPanel','ISPanelJoypad','ISUI3DModel','ISButton','ISToolTip'})do package.loaded['ISUI/'..p]=true end
local color={getR=function()return 1 end,getG=function()return 1 end,getB=function()return 1 end}
function getCore()return {getOptionFontSizeReal=function()return 1 end,getGoodHighlitedColor=function()return color end}end
function getTextManager()return {getFontHeight=function()return 18 end}end
function getText(key,...)
 local text=({IGUI_LiteratureUI_Title='培训教材',IGUI_XP_tooltipxpboost='经验加成 %1',IGUI_XP_tooltipxp='经验 %1 / %2',IGUI_skills_Multiplier='倍率 %1',IGUI_perks_Lightfoot_Description='减少走路跑步蹲行脚步声',IGUI_perks_Lightfoot_Description9='脚步声减少79%'})[key] or key
 for i,value in ipairs({...})do text=text:gsub('%%'..i,function()return tostring(value)end)end
 return text
end
function getTextOrNull(key)if key=='IGUI_perks_Lightfoot_Description9' then return getText(key) end end
function round(v)return v end
xpSystemText={lvl='等级',unlocked='已解锁',locked='未解锁',info='信息',skills='技能',health='健康',protection='防护',clothingIns='温度'}
local perk={getId=function()return 'Lightfoot'end,getType=function(self)return self end,getName=function()return '轻巧'end,getXpForLevel=function()return 100 end,getParent=function()return {getId=function()return 'Physical'end}end}
for i=1,10 do perk['getXp'..i]=function()return 100 end end
local xp={getXP=function()return 910 end,getMultiplier=function()return 3 end,getPerkBoost=function()return 1 end}
local player={getUsername=function()return 'native-test'end,getPlayerNum=function()return 0 end,getXp=function()return xp end,getPerkLevel=function()return 9 end,getJoypadBind=function()return -1 end}
function getSpecificPlayer(num)if num==0 then return player end end
local fixture=root..'/work/vanilla-profile/'
local function exists(path)local f=io.open(path);if f then f:close();return true end end
local realSource=exists(fixture..'ISSkillProgressBar.lua') and exists(fixture..'ISCharacterScreen.lua')
if realSource then
 assert(loadfile(fixture..'ISSkillProgressBar.lua'))()
 assert(loadfile(fixture..'ISCharacterScreen.lua'))()
else
 ISSkillProgressBar={getXpForLvl=function()return 100 end,getPerkXp=function()return 10 end,updateTooltip=function(state,index)state.message='native-sentinel:'..index..':'..state.level end}
 ISCharacterScreen={onShowLiterature=function(screen)screen.literatureUI=screen.literatureUI or ISLiteratureUI:new();screen.literatureUI:addToUIManager()end}
end
package.loaded['XpSystem/ISUI/ISSkillProgressBar']=true;package.loaded['XpSystem/ISUI/ISCharacterScreen']=true
local literatureCreated=0
ISLiteratureUI={new=function()literatureCreated=literatureCreated+1;return U:new(0,0,475,600)end}
ISLayoutManager={RegisterWindow=function()end}
function getPlayerScreenLeft()return 0 end;function getPlayerScreenTop()return 0 end;function getPlayerScreenHeight()return 720 end
ISToolTip={new=function()local o=U:new();o.setName=function(self,v)self.name=v end;o.setOwner=function(self,v)self.owner=v end;o.setDesiredPosition=function(self,x,y)self.x=x;self.y=y end;return o end}
local callbacks={}
Events=setmetatable({},{__index=function(t,k)local e={Add=function(fn)callbacks[k]=fn end};rawset(t,k,e);return e end})
local function makePanel(window)
 local panel={viewList={},getActiveView=function(self)return self.active end,activateView=function(self,name)
  for _,entry in ipairs(self.viewList)do if entry.name==name then self.active=entry.view;entry.view:setVisible(true);return true end end
 end,removeView=function(self,view)
  for i=#self.viewList,1,-1 do if self.viewList[i].view==view then table.remove(self.viewList,i)end end
  if self.active==view then self.active=self.viewList[1] and self.viewList[1].view end
  view.parent=nil
 end}
 for _,spec in ipairs({{'charScreen','info'},{'characterView','skills'},{'healthView','health'},{'protectionView','protection'},{'clothingView','clothingIns'}})do
  local v=U:new();v.char=player;v.playerNum=0;v.parent=panel;window[spec[1]]=v;panel.viewList[#panel.viewList+1]={name=xpSystemText[spec[2]],view=v}
 end
 panel.active=window.charScreen;return panel
end
ISCharacterInfoWindow={view={}}
function ISCharacterInfoWindow:createChildren()self.panel=makePanel(self)end
function ISCharacterInfoWindow:toggleView(name)self.nativeToggle=name end
function ISCharacterInfoWindow:RestoreLayout()
 local floating=U:new();floating:addChild(self.charScreen);self.charScreen:setVisible(true)
 ISCharacterInfoWindow.view[#ISCharacterInfoWindow.view+1]=floating;self.floating=floating
end
package.loaded['XpSystem/ISUI/ISCharacterInfoWindow']=true
local MCP=require 'MewrenCharacterPanel/MCP_Core'
MCP.open=function()MCP.window={selectPageById=function(self,id)self.selected=id end}end
local N=require 'MewrenCharacterPanel/MCP_NativeUI'
local theme={colors={},button=function()end}
package.loaded['MewrenCharacterPanel/MCP_Theme']=theme
package.loaded['MewrenCharacterPanel/MCP_Profile']={skills=function()return {},0 end}
local Pages=require 'MewrenCharacterPanel/MCP_ProfilePages'
local window=setmetatable({},{__index=ISCharacterInfoWindow});window:createChildren()
function getPlayerInfoPanel()return window end
assert(#window.panel.viewList==3 and window.panel.viewList[1].view==window.healthView and window.panel.viewList[2].view==window.protectionView and window.panel.viewList[3].view==window.clothingView)
assert(not window.charScreen.visible and not window.characterView.visible and window.healthView.visible)
local originalHealth=window.healthView;N.apply(window);assert(window.healthView==originalHealth and #window.panel.viewList==3)
window:toggleView(xpSystemText.skills);assert(MCP.window.selected=='skills' and not window.nativeToggle)
window:toggleView(xpSystemText.info);assert(MCP.window.selected=='overview')
window:toggleView(xpSystemText.health);assert(window.nativeToggle==xpSystemText.health)
window:RestoreLayout();assert(#window.panel.viewList==3 and window.floating.removed and not window.floating.visible and #ISCharacterInfoWindow.view==0)
print('PASS native tab replacement: only original health/protection/temperature views retained, old info/skills hotkeys route correctly, restored floating info window is blocked, repeated application preserves view instances')
local page=Pages.Skills:new(0,0,1000,700);page:createChildren();page:refresh(player)
assert(page.training.title=='培训教材' and page.training.visible)
page.training.callback(page);page.training.callback(page)
assert(literatureCreated==1 and window.charScreen.literatureUI.added==2)
page:refresh({_mcpProfile={}});assert(not page.training.visible and not N.openLiterature(page))
print('PASS native literature: original callback and original screen instance, repeated opens reuse original window, other-player profile cannot open its training records')
for index=0,9 do
 local state={char=player,perk=perk,level=9,xpForLvl=ISSkillProgressBar.getXpForLvl(perk,9)}
 state.xp=math.min(ISSkillProgressBar.getPerkXp(state),state.xpForLvl)
 ISSkillProgressBar.updateTooltip(state,index)
 assert(N.skillMessage(player,perk,index)==state.message)
end
if realSource then
 local description=N.skillMessage(player,perk,8)
 assert(description:find('已解锁',1,true) and description:find('脚步声减少79%',1,true) and description:find('75%',1,true))
 print('PASS full skill tooltip exact text equals the downloaded native function at all ten hovered cells (unlock, use, level effects, XP/multiplier/boost)')
else print('PASS skill tooltip delegates all ten cells to native updateTooltip without substituting custom descriptions')end
-- Actual card hit geometry forwards the hovered cell, including the ninth cell.
function U:setStencilRect()end;function U:clearStencilRect()end
function U:getMouseX()return self.mouseX or -1 end;function U:getMouseY()return self.mouseY or -1 end
function U:isMouseOver()return self.mouseOver==true end
local neutral={r=1,g=1,b=1};setmetatable(theme.colors,{__index=function()return neutral end})
for _,name in ipairs({'write','panel','rect','border'})do theme[name]=function()end end
theme.measure=function(s)return #s*8 end;theme.fit=function(s)return s end
page:refresh(player);page.groups={{id='physicalcategory',name='体能',rows={{id='Lightfoot',name='轻巧',perk=perk,level=9,progress=.1}}}};page:layoutCards()
local card=page.cards[1];page.mouseOver=true;page.mouseY=card.y+52
for index=0,9 do
 page.mouseX=card.x+card.metrics.barX+index*(card.metrics.cellW+2)+card.metrics.cellW/2
 page:prerender();page:render();assert(page.hoverSkill.index==index)
 assert(page.mcpNativeTooltip.description==N.skillMessage(player,perk,index))
end
assert(page.bookArrows==10)
local originalMultiplier=xp.getMultiplier
xp.getMultiplier=function()return 0 end
page:prerender();assert(page.bookArrows==10)
xp.getMultiplier=originalMultiplier
page.groups[1].rows[1].level=10
page:prerender();assert(page.bookArrows==10)
page.groups[1].rows[1].level=9
print('PASS book multiplier arrow appears for active bonus, hides without bonus and at level ten')
assert(page.training.x==math.floor((page.width-page.training.width)/2))
page:setVisible(false);assert(not page.mcpNativeTooltip)
print('PASS actual skill card hover hitboxes forward all ten cells and native tooltip closes when switching pages')
local tooltip=N.showTooltip(page,'个人前三','累计获得：5 次',20,30)
assert(tooltip.owner==page and tooltip.name=='个人前三' and tooltip.description=='累计获得：5 次' and tooltip.x==20 and tooltip.y==30)
N.hideTooltip(page);assert(tooltip.removed and not tooltip.visible and not page.mcpNativeTooltip)
print('PASS medals use native ISToolTip and remove it when hover/page ends')
-- Other-player skill snapshot contains native boost and book multiplier too.
Perks={None='None'};PerkFactory={PerkList={size=function()return 1 end,get=function()return perk end}}
function getTimestamp()return 1 end
local D=require 'MewrenCharacterPanel/MCP_ProfileData';local captured=D.capture(player)
assert(captured.skills.Lightfoot.multiplier==3)
local proxy=D.preview(captured);assert(proxy:getXp():getMultiplier(perk)==3 and proxy:getXp():getPerkBoost(perk)==1)
print('PASS server snapshot/readonly proxy forwards skill XP boost and multiplier required by native tooltips')
