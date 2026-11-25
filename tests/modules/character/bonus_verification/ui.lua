local registry=assert(io.popen("find . -path '*/shared/MewrenCharacterPanel/MCP_Bonuses.lua' -print")):read('*l')
local root=registry:gsub('/shared/MewrenCharacterPanel/MCP_Bonuses.lua','')
package.path=root..'/client/?.lua;'..root..'/shared/?.lua;'..root..'/server/?.lua;'..package.path
local screenW,screenH,fontSize,ms=1920,1080,20,10000
function isClient()return true end
function isServer()return false end
function getTimestamp()return 1000 end
function getTimestampMs()return ms end
function getCore()return {getScreenWidth=function()return screenW end,getScreenHeight=function()return screenH end}end
function getText(k,...)return ({UI_MCP_Bonuses='Bonuses',UI_MCP_BonusXP='Skill experience',UI_MCP_BonusHint='Hover for sources'})[k]or k end
function getTexture()return nil end
function getMouseX()return 0 end
function getMouseY()return 0 end
UIFont={Small='Small',Medium='Medium',Large='Large'}
CharacterStat={ENDURANCE='endurance'}
local handlers={};Events=setmetatable({},{__index=function(t,k)local e={Add=function(fn)handlers[k]=handlers[k]or{};table.insert(handlers[k],fn)end};rawset(t,k,e);return e end})
local requests={}
function sendClientCommand(module,action,args)requests[#requests+1]={module=module,action=action,args=args}end
local function serverEvent(module,action,args)for _,fn in ipairs(handlers.OnServerCommand or {})do fn(module,action,args)end end
local player={getUsername=function()return 'owner' end,getHoursSurvived=function()return 369 end,getZombieKills=function()return 118 end,getModData=function()return {}end,
 getBodyDamage=function()return {getHealth=function()return 100 end}end,
 getStats=function()return {get=function()return 1 end}end,getNutrition=function()return {getWeight=function()return 80 end}end}
function getPlayer()return player end
local UI={}
function UI:derive()local c={};c.__index=c;return setmetatable(c,{__index=self})end
function UI:new(x,y,w,h)local o={x=x,y=y,width=w,height=h,children={},visible=true};return setmetatable(o,{__index=self})end
function UI:initialise()end
function UI:instantiate()if self.createChildren and not self.created then self.created=true;self:createChildren()end end
function UI:createChildren()end
function UI:addChild(c)c.parent=self;table.insert(self.children,c)end
function UI:setVisible(v)self.visible=v end
function UI:getIsVisible()return self.visible end
function UI:setEnable(v)self.enable=v end
function UI:setX(v)self.x=v end
function UI:setY(v)self.y=v end
function UI:setWidth(v)self.width=v end
function UI:setHeight(v)self.height=v end
function UI:setCapture()end
function UI:addToUIManager()end
function UI:removeFromUIManager()end
function UI:bringToTop()end
function UI:update()end
function UI:setStencilRect()end
function UI:clearStencilRect()end
function UI:drawTextureScaled()end
function UI:isMouseOver()return false end
function UI:getMouseX()return -1 end
function UI:getMouseY()return -1 end
ISPanel=UI:derive();ISButton=UI:derive()
package.loaded['ISUI/ISPanel']={};package.loaded['ISUI/ISButton']={}
local core={now=function()return ms end,safe=function(f,default)local ok,v=pcall(f);return ok and v or default end}
core.text=function(key,fallback)return fallback or key end
MewrenCharacterPanel=core;package.loaded['MewrenCharacterPanel/MCP_Core']=core
local Native={hideTooltip=function(p)if p then p.tip=nil end end,showTooltip=function(p,title,detail)p.tip={title,detail}end}
package.loaded['MewrenCharacterPanel/MCP_NativeUI']=Native
package.loaded['WinterHome/WH_HonorClient']={send=function()end,equipped=function()return nil end,isTitleAdmin=function()return false end,honor={badges={}}}
local Profile={skills=function()return {},207 end,totalLevel=function()return 207 end,traitCount=function()return 0 end,traits=function()return {}end,profession=function()return 'veteran' end,skillId=tostring}
package.loaded['MewrenCharacterPanel/MCP_Profile']=Profile
local Page=UI:derive();function Page:refresh()end;function Page:refreshChanged()end
package.loaded['MewrenCharacterPanel/MCP_ProfilePages']={Skills=Page,Traits=Page}
local Equipment=UI:derive();function Equipment:refreshNow()self.scans=(self.scans or 0)+1 end;function Equipment:deactivate()end;function Equipment:dispose()end
local oldNew=Equipment.new
function Equipment:new(x,y,w,h,owner)local o=oldNew(self,x,y,w,h);o.owner=owner;o.avatar=UI:new(0,0,1,1);return o end
core.EquipmentPanel=Equipment;package.loaded['MewrenCharacterPanel/MCP_EquipmentPanel']=Equipment
package.loaded['MewrenCharacterPanel/MCP_ProfileData']={MODULE='MewrenCharacterPanel',validName=function(n)return type(n)=='string'and n~=''end,favouriteWeapon=function()return 'M16' end,preview=function(data)local p={_mcpProfile=data};setmetatable(p,{__index=player});return p end}
package.loaded['MewrenCharacterPanel/MCP_ChatBridge']={};package.loaded['MewrenCharacterPanel/MCP_HUDEntry']={}
local draw={}
local Theme={colors={text={},muted={},action={},health={},endurance={},border={},shell={}}}
function Theme.measure(t,font,size)return #t*(size or 20)*.45 end
function Theme.fit(t,w,font,size)t=tostring(t or '');while #t>0 and Theme.measure(t,font,size)>w do t=t:sub(1,-2)end;return t end
function Theme.write(p,t,x,y,size,c,align,font)draw[#draw+1]={panel=p,text=t,x=x,y=y,size=size,align=align}end
function Theme.rect()end
function Theme.panel()end
function Theme.frame()end
function Theme.header()end
function Theme.wrap(t)return {t}end
function Theme.button(b,t)b.mcpLabel=t end
function Theme.closeButton()end
package.loaded['MewrenCharacterPanel/MCP_Theme']=Theme
require 'MewrenCharacterPanel/MCP_Main'
local MCP=MewrenCharacterPanel;local B=require 'MewrenCharacterPanel/MCP_Bonuses'
local signatures={};local count=0
for _,res in ipairs({{1280,720},{1366,768},{1600,900},{1920,1080},{2560,1440},{3840,2160}})do
 for _,font in ipairs({14,20,28,36})do
  screenW,screenH,fontSize=res[1],res[2],font
  MCP.window=nil;MCP.BonusClient.invalidate();MCP.open();local w=MCP.window
  assert(w.width<=screenW-36 and w.height<=screenH-36)
  assert(w.bonusPane.x>=w.profilePane.x+w.profilePane.width)
  assert(w.profilePane.x>=w.equipment.x+w.equipment.width)
  assert(w.bonusPane.x+w.bonusPane.width<=w.width-18)
  assert(w.profilePane.height==w.bonusPane.height and w.equipment.height==w.bonusPane.height)
  assert(w.profilePane.width>=300,'badge/title panel squeezed')
  local signature=table.concat({w.width,w.height,w.equipment.width,w.profilePane.x,w.profilePane.width,w.bonusPane.x,w.bonusPane.width},',')
  local key=screenW..'x'..screenH;if signatures[key]then assert(signatures[key]==signature,'native font setting changes layout')else signatures[key]=signature end
  w.bonusSnapshot={capturedAt=1000,contributions={B.normalize({stat='xp',value=.13,sourceName='guild'},'guild')},unavailable={}}
  w.bonusReceivedAt=ms
  w:renderOverview(w.profilePane);draw={};w.bonusPane:prerender()
  assert(draw[1].text=='Bonuses');assert(draw[2].text:match('^Skill'));assert(draw[3].text=='+13%')
  for _,record in ipairs(draw)do assert(record.y>=0 and record.y+record.size<=w.bonusPane.height)end
  w:selectPageById('skills');assert(not w.bonusPane.visible)
  w:selectPageById('traits');assert(not w.bonusPane.visible)
  w:selectPageById('overview');assert(w.bonusPane.visible)
  count=count+1
 end
end
print('PASS '..count..' production window/pane layouts across resolutions/font options; no overlap; badge space preserved; plain header and rows; existing pages preserved')
-- Real client handlers: correlation, own character, stale targets, offline views.
local w=MCP.window;local C=MCP.BonusClient
local function response(id,name,value)
 serverEvent(B.MODULE,'bonuses',{requestId=id,username=name,data={schemaVersion=1,capturedAt=1000,contributions={B.normalize({stat='xp',value=value},'guild')}}})
end
response(C.requestId-1,'owner',.9);assert(w.bonusSnapshot.contributions[1].value==.13)
response(C.requestId,'other',.9);assert(w.bonusSnapshot.contributions[1].value==.13)
response(C.requestId,'owner',.2);assert(w.bonusSnapshot.contributions[1].value==.2)
local before=#requests;w:close();ms=ms+6000;w:update();assert(#requests==before,'hidden window polls')
MCP.openProfile('other');local id=MCP.profileRequestId
response(C.requestId,'owner',.8);assert(w.bonusSnapshot==nil,'own bonuses leak into remote profile')
serverEvent(B.MODULE,'profile',{requestId=id,username='other',online=false,status='ready',data={username='other',bonuses={schemaVersion=1,capturedAt=1000,contributions={B.normalize({stat='xp',value=.4},'guild')}}}})
assert(w.bonusOffline==true and w.bonusSnapshot.contributions[1].value==.4)
MCP.open();assert(not w.readOnly and not w.bonusSnapshot,'remote data leaks into own profile')
ms=ms+2500;w:update()
response(C.requestId,'owner',.3);assert(w.bonusSnapshot.contributions[1].value==.3)
ms=ms+6000;before=#requests;w:update();assert(#requests==before,'idle overview must not poll')
C.request();assert(#requests==before+1,'explicit invalidation must request once')
C.request(true);C.request(true);w:update();assert(#requests==before+1,'rate-limited changes must coalesce')
ms=ms+2500;w:update();assert(#requests==before+2,'pending change must flush once')
w:update();assert(#requests==before+2,'no periodic retry after flush')
local scans=w.equipment.scans;w:close();MCP.open()
assert(w.equipment.scans==scans+1,'open must refresh equipment synchronously')
-- Scroll a future system's long list inside the bonus panel only.
w.bonusSnapshot.contributions={}
for i=1,40 do w.bonusSnapshot.contributions[i]=B.normalize({stat='future_'..i,value=i,unit='flat'},'specialization')end
w.bonusPane:prerender();assert(w.bonusPane.maxScroll>0);w.bonusPane:onMouseWheel(-3);assert(w.bonusPane.scrollY==96)
assert((w.profilePane.scrollY or 0)==0,'bonus scrolling moves badge panel')
print('PASS client correlation/target isolation, offline snapshot labeling, hidden-window polling suppression, event-driven request and independent scrolling')
-- Single-player runs the real server reader and the same response handler
-- through the existing synchronous event bridge, without a network server.
function isClient()return false end
function triggerEvent(name,...)
 for _,fn in ipairs(handlers[name]or{})do fn(...)end
end
MewrenGuildServer={characterBonus=function()return {name='guild',bonus=.09}end}
WinterHomeTitleEffects={forPlayer=function()return {xp=.04}end}
WinterHomeProgress={honor=function()return {equipped={title='custom'},titles={custom={claimed=true,expires=2000,name='custom'}}}end}
C.invalidate();ms=ms+6000;C.request()
local total=B.aggregate(w.bonusSnapshot.contributions,1000)
assert(math.abs(total[1].value-.13)<.00000001,'single-player bridge differs from MP')
local countHandlers=#handlers.OnClientCommand
assert(dofile(root..'/server/MewrenCharacterPanel/MCP_BonusServer.lua')==MewrenCharacterBonusServer)
assert(#handlers.OnClientCommand==countHandlers,'duplicate server registration')
local clientHandlers=#handlers.OnServerCommand
assert(dofile(root..'/client/MewrenCharacterPanel/MCP_BonusClient.lua')==C)
assert(#handlers.OnServerCommand==clientHandlers,'duplicate client registration')
print('PASS single-player real server/client bridge and duplicate-load guards')
