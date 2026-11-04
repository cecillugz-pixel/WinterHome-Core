-- Instantiate and render the real three Lua windows against a bounded UI API.
-- This validates controls, geometry and protocol wiring; it is not a PZ render.
local root=assert(arg[1]);local base=root..'/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/'
package.path=base..'client/?.lua;'..base..'shared/?.lua;'..package.path
local J=require 'MewrenActivity/Tasks/MAT_JSON'
local f=assert(io.open(base..'shared/Translate/CN/IG_UI.json'));local strings=J.decode(f:read('*a'));f:close()
local invalidTranslationCalls=0
function getText(key,...)
 if type(key)~="string" or key=="" then invalidTranslationCalls=invalidTranslationCalls+1;error("nil translation key")end
 local s=strings[key] or key
 for i,v in ipairs({...})do s=s:gsub('%%'..i,function()return tostring(v)end)end
 return s
end
local at=1793650000
function getTimestamp()return at end
function getTimestampMs()return at*1000 end
function isClient()return true end
function isServer()return false end
UIFont={Small=1,Medium=2,Large=3};CharacterStat={ENDURANCE='endurance'};Perks={Strength='strength',Fitness='fitness'}
local screen={w=1920,h=1080}
function getCore()return {getScreenWidth=function()return screen.w end,getScreenHeight=function()return screen.h end,getZoom=function()return 1 end}end
function getMouseX()return 10 end
function getMouseY()return 10 end
function getTexture(path)return {path=path,getWidth=function()return 256 end,getHeight=function()return 256 end}end
local function width(s,size)return utf8.len(tostring(s))*size*.8 end
function getTextManager()return {MeasureStringX=function(_,font,s)return width(s,16)end,getFontHeight=function()return 18 end}end
Events=setmetatable({},{__index=function(t,k)local e={Add=function()end};rawset(t,k,e);return e end})
local U={};U.__index=U
function U:derive(name)local c={Type=name};c.__index=c;return setmetatable(c,{__index=self})end
function U:new(x,y,w,h)return setmetatable({x=x,y=y,width=w,height=h,children={},visible=true,enable=true,text='',draws={}},self)end
function U:initialise()end
function U:instantiate()if not self.created then self.created=true;self:createChildren()end end
function U:createChildren()end
function U:addChild(c)self.children[#self.children+1]=c;c.parent=self end
function U:removeChild(c)for i=#self.children,1,-1 do if self.children[i]==c then table.remove(self.children,i)end end;c.parent=nil end
function U:setVisible(v)self.visible=v end
function U:getIsVisible()return self.visible end
function U:setEnable(v)self.enable=v end
function U:setTitle(v)self.title=v end
function U:getHeight()return self.height end
function U:getWidth()return self.width end
function U:getAbsoluteX()return self.x+(self.parent and self.parent:getAbsoluteX() or 0)end
function U:getAbsoluteY()return self.y+(self.parent and self.parent:getAbsoluteY() or 0)end
function U:setX(n)self.x=n end;function U:setY(n)self.y=n end
function U:setWidth(n)self.width=n end;function U:setHeight(n)self.height=n end
function U:getInternalText()return self.text end
function U:setText(v)self.text=v end
function U:clear()self.items={}end
function U:addItem(name,item)self.items[#self.items+1]={item=item,height=self.itemheight}end
function U:rowAt()return 1 end
function U:setYScroll()end
function U:isMouseOverScrollBar()return false end
function U:getMouseX()return -1 end;function U:getMouseY()return -1 end
function U:isMouseOver()return false end
function U:setStencilRect(x,y,w,h)assert(w>0 and h>0);self.stencil={x=x,y=y,w=w,h=h}end
function U:clearStencilRect()self.stencil=nil end
function U:drawRect(x,y,w,h)assert(w>=0 and h>=0,'negative rectangle')end
function U:drawRectBorder(x,y,w,h)assert(w>=0 and h>=0,'negative border')end
function U:drawTextureScaled(texture,x,y,w,h)assert(w>0 and h>0);self.draws[#self.draws+1]={kind='texture',path=texture.path,x=x,y=y,w=w,h=h}end
function U:drawText(s,x,y)self.draws[#self.draws+1]={kind='text',text=s,x=x,y=y}end
U.drawTextCentre=U.drawText
for _,name in ipairs({'setWantMouseEvents','setCapture','bringToTop','addToUIManager','removeFromUIManager','setMultipleLine','setEditable','setDisplayBackground','setAnchorRight','setAnchorBottom','update','prerender','render'})do U[name]=function()end end
ISPanel=U;ISUIElement=U
ISButton=U:derive('ISButton')
function ISButton:new(x,y,w,h,title,target,callback)local o=U.new(self,x,y,w,h);o.title=title;o.target=target;o.callback=callback;return o end
ISTextEntryBox=U:derive('ISTextEntryBox')
function ISTextEntryBox:new(text,x,y,w,h)local o=U.new(self,x,y,w,h);o.text=text;return o end
ISScrollingListBox=U:derive('ISScrollingListBox')
for _,name in ipairs({'ISPanel','ISButton','ISTextEntryBox','ISScrollingListBox','ISUIElement'})do package.loaded['ISUI/'..name]=true end
local menu
ISContextMenu={get=function()
 menu={options={},addOption=function(self,label,target,callback)local opt={label=label,callback=callback,target=target};self.options[#self.options+1]=opt;return opt end};return menu
end};package.loaded['ISUI/ISContextMenu']=true
local sent={}
package.loaded['MewrenActivity/MAC_Transport']={send=function(_,module,cmd,args)sent[#sent+1]={module=module,cmd=cmd,args=args}end,registerClient=function()end}
local H=require 'WinterHome/WH_HonorClient'
H.serverTime=at;H.receivedAt=at*1000
H.honor={revision=1,badges={personalTop3=5,personalTop10=10,guildTop3=3},titles={a={board='kills',rank=1,claimed=true,expires=at+1000},b={board='survival',rank=2,claimed=true,expires=at+1000},c={board='kills',rank=4,claimed=true,expires=at+1000},d={board='guild',rank=1,claimed=false,expires=at+1000}},equipped={title='a'}}
H.packs={{threshold=1000,items={},configured=false,unlocked=false},{threshold=2500,items={},configured=false,unlocked=false},{threshold=5000,items={},configured=false,unlocked=false}}
local c={r=.7,g=.6,b=.4,a=1};local colors=setmetatable({},{__index=function()return c end})
local T={colors=colors,measure=function(s,_,size)return width(s,size or 18)end,fit=function(s)return tostring(s)end,wrap=function(s)return {s}end}
function T.write(ui,s,x,y,...)ui:drawText(s,x,y)end
function T.rect(ui,x,y,w,h)ui:drawRect(x,y,w,h)end
T.border=T.rect;T.panel=T.rect;T.frame=T.rect
function T.button(b,label)b.mcpLabel=label end
function T.header()end;function T.closeButton()end
package.loaded['MewrenCharacterPanel/MCP_Theme']=T
package.loaded['MewrenCharacterPanel/MCP_NativeUI']={hideTooltip=function()end,showTooltip=function()end}
local MCP=require 'MewrenCharacterPanel/MCP_Core'
local P={skills=function()return {},207 end,traits=function()return {}end,profession=function()return 'Veteran' end}
package.loaded['MewrenCharacterPanel/MCP_Profile']=P
local Page=U:derive('ProfilePage');function Page:refresh()end
package.loaded['MewrenCharacterPanel/MCP_ProfilePages']={Skills=Page,Traits=Page}
local Equip=U:derive('Equip');Equip.preferredWidth=function()return 480 end
function Equip:new(x,y,w,h,owner)local o=U.new(self,x,y,w,h);o.owner=owner;o.avatar=U:new(0,0,1,1);return o end
function Equip:deactivate()end
MCP.EquipmentPanel=Equip
package.loaded['MewrenCharacterPanel/MCP_EquipmentPanel']=true
for _,n in ipairs({'MCP_ChatBridge','MCP_HUDEntry','MCP_ProfileClient'})do package.loaded['MewrenCharacterPanel/'..n]=true end
local descriptor={getForename=function()return 'Alice'end,getSurname=function()return 'Test'end}
local subject={getUsername=function()return 'alice'end,getDescriptor=function()return descriptor end,getModData=function()return {['Fav:Baseball Bat']=40,['Fav:Axe']=8}end,getHoursSurvived=function()return 312 end,getZombieKills=function()return 48 end,getStats=function()return {get=function()return 1 end}end,getBodyDamage=function()return {getHealth=function()return 100 end}end,getNutrition=function()return {getWeight=function()return 80 end}end,getInventory=function()return {getCapacityWeight=function()return 5 end}end,getMaxWeight=function()return 12 end,getPerkLevel=function()return 10 end}
function getPlayer()return subject end
function getSpecificPlayer()return subject end
Faction={getPlayerFaction=function()return {getName=function()return 'Guild'end}end}
require 'MewrenCharacterPanel/MCP_Main'
local D=require 'MewrenCharacterPanel/MCP_ProfileData'
assert(D.favouriteWeapon(subject)=='Baseball Bat')
for _,size in ipairs({{1920,1080},{1366,768},{1024,720}})do
 screen.w,screen.h=size[1],size[2];MCP.window=nil;MCP.open();local win=MCP.window
 assert(#win.tabs==3 and win.tabs[1].internal=='overview' and win.tabs[2].internal=='skills' and win.tabs[3].internal=='traits')
 win:prerender();win.profilePane:prerender()
 local seen={};local lastBadgeY=0
 for _,draw in ipairs(win.profilePane.draws)do
  if draw.kind=='texture' then seen[draw.path]=draw.w;lastBadgeY=math.max(lastBadgeY,draw.y+draw.h+28)end
 end
 local count,diameter=0
 for _,d in pairs(seen)do count=count+1;assert(not diameter or diameter==d);diameter=d end
 assert(count==3 and lastBadgeY<=math.max(win.profilePane.height,664),'medals must fit the scrollable content')
 local forbidden={[getText('IGUI_WH_characterName')]=true,[getText('IGUI_WinterHome0844_26594e5a6385')]=true,[getText('IGUI_WinterHome0844_16b7568de479')]=true,[getText('IGUI_WinterHome0844_3dc7ac2ded05')]=true,[getText('IGUI_WH_personalTop3')]=true,[getText('IGUI_WH_personalTop10')]=true,[getText('IGUI_WH_guildTop3')]=true}
 for _,draw in ipairs(win.profilePane.draws)do if draw.kind=='text' then assert(not forbidden[draw.text],'removed profile row or medal caption still rendered')end end
 assert(win.titleSelect.enable and win.titleSelect.mcpLabel:find(getText('IGUI_WH_title_kills1'),1,true))
 H.titleMenu(win.titleSelect);assert(#menu.options==2,'only claimed, active top-three titles appear')
 win.readOnly=true;win.viewPlayer=subject;win:selectPageById('overview');win.profilePane:prerender();assert(not win.titleSelect.enable and not win.titleSelect.visible)
 subject._mcpProfile={honor={titles={other={board='guild',rank=2,claimed=true,expires=at+1000}},equipped={title='other'},badges={}}}
 win.profilePane.draws={};win.profilePane:prerender();assert(not win.titleSelect.visible)
 local plain=false;for _,draw in ipairs(win.profilePane.draws)do if draw.text==getText('IGUI_WH_title_guild2')then plain=true end end;assert(plain,'other player equipped title must render as plain text')
 for _,draw in ipairs(win.profilePane.draws)do
  assert(draw.kind~='texture','unearned profile medals must be hidden')
  assert(draw.text~='×0','zero badge counts must be hidden')
 end
 subject._mcpProfile=nil
 win.readOnly=false;win:selectPageById('overview')
 local savedBadges=H.honor.badges
 H.honor.badges={personalTop3=0,personalTop10=2}
 win.profilePane.draws={};win.profilePane:prerender()
 local earned=0;local shownCount=false
 for _,draw in ipairs(win.profilePane.draws)do
  if draw.kind=='texture' then earned=earned+1;assert(draw.path:find('silver_wolf',1,true)) end
  assert(draw.text~='×0');if draw.text=='×2' then shownCount=true end
 end
 assert(earned==1 and shownCount,'only an earned medal and its positive count should render')
 H.honor.badges=savedBadges
 win:selectPageById('traits');assert(win.traits.visible and not win.profilePane.visible and not win.equipment.visible)
end
print('PASS real profile window: three tabs, one owned-title selector, original favourite-weapon field, equal medal sizes, bounded/scrollable layout and read-only controls at three resolutions')
-- Actual admin control, request menu and confirmation callback.
screen.w,screen.h=1920,1080;MCP.window=nil;MCP.open();local adminWindow=MCP.window
adminWindow.profilePane:prerender();assert(not adminWindow.removeTitle.visible and not adminWindow.addTitle.visible)
subject.getAccessLevel=function()return 'moderator'end
adminWindow.profilePane:prerender();assert(not adminWindow.removeTitle.visible and not adminWindow.addTitle.visible)
subject.getAccessLevel=function()return 'admin'end
adminWindow.profilePane:prerender();assert(adminWindow.removeTitle.visible and adminWindow.addTitle.visible)
adminWindow.removeTitle.callback(adminWindow)
assert(sent[#sent].cmd=='adminTitles' and sent[#sent].args.username=='alice')
local modal
ISModalDialog=U:derive('ISModalDialog')
function ISModalDialog:new(x,y,w,h,text,yesno,target,callback)
 local o=U.new(self,x,y,w,h);o.callback=callback;modal=o;return o
end
package.loaded['ISUI/ISModalDialog']=true
H.receive('WinterHomeProgress','adminTitles',{ok=true,username='alice',titles={{key='test:kills',board='kills',rank=1}}})
assert(#menu.options==1);menu.options[1].callback();assert(modal)
local beforeRemove=#sent;modal.callback(nil,{internal='NO'});assert(#sent==beforeRemove)
modal.callback(nil,{internal='YES'})
assert(sent[#sent].cmd=='removeTitle' and sent[#sent].args.username=='alice' and sent[#sent].args.key=='test:kills')
assert(adminWindow.addTitle.x+adminWindow.addTitle.width<adminWindow.removeTitle.x)
adminWindow.readOnly=true;adminWindow.targetName='bob';adminWindow.addTitle.callback(adminWindow)
assert(sent[#sent].cmd=='adminTitles' and sent[#sent].args.username=='bob' and sent[#sent].args.action=='add')
H.receive('WinterHomeProgress','adminTitles',{ok=true,username='bob',action='add',catalog={{board='guild',rank=2,name='configured title',enabled=true}}})
assert(#menu.options==1);menu.options[1].callback();modal.callback(nil,{internal='YES'})
assert(sent[#sent].cmd=='grantTitle' and sent[#sent].args.username=='bob' and sent[#sent].args.board=='guild' and sent[#sent].args.rank==2)
adminWindow.readOnly=false;adminWindow.targetName=nil
H.honor.titles.a.revoked={by='admin'};H.titleMenu(adminWindow.titleSelect);assert(#menu.options==1)
H.honor.titles.a.revoked=nil;subject.getAccessLevel=nil
print('PASS actual admin UI: hidden from ordinary/moderator roles, separate add/remove buttons, other-profile target, catalog and confirmation requests, revoked titles excluded')
-- Real leaderboard window and claim callback.
package.loaded.MewrenLeaderboard_Shared=require 'MewrenLeaderboard/MewrenLeaderboard_Shared'
local LT={TitleBar={contentTop=64,closeRight=8,closeSize=40,closeY=10,dragBottom=60},Colors=setmetatable({},{__index=function()return c end})}
for _,name in ipairs({'StyleClose','StyleTab','Shell','Frame','Row'})do LT[name]=function()end end
LT.TextColor=function()return .8,.8,.8 end;LT.RankColor=LT.TextColor
package.loaded['MewrenLeaderboard/MewrenLeaderboard_UITheme']=LT
local Board=require 'MewrenLeaderboard/MewrenLeaderboard_Window'
for _,size in ipairs({{920,660},{760,560}})do
 local b=Board:new(0,0,size[1],size[2]);b:initialise();b:instantiate()
 assert(b.modeButtons.total.x+b.modeButtons.total.width==b.width/2 and b.modeButtons.weekly.x==b.width/2)
 b:setSnapshot({metrics=MewrenLeaderboard.Metrics,boards={},weeklyBoards={}});assert(#b.metricDefs==7)
 b:onMode(b.modeButtons.weekly);assert(#b.metricDefs==3 and b.claimButton.x==b.sidebarX and b.claimButton.y>b.tabButtons[3].y+b.tabButtons[3].height)
 b:onTab({internal='weeklyGuild'});b:prerender()
 b.snapshot.weeklyBoards.weeklyGuild={rows={{rank=1,guildName='Guild',owner='owner',memberCount=5,level=2,value=2000}},selfRow={rank=1,guildName='Guild',owner='owner',memberCount=5,level=2,value=2000},status='ready'}
 b:refreshList();b:prerender();b.list:doDrawItem(0,b.list.items[1],false)
 assert(MewrenLeaderboard.SafeText(nil,'Guild')=='Guild' and MewrenLeaderboard.SafeText('','Guild')=='Guild' and invalidTranslationCalls==0)
 b:prerender();assert(b.claimButton.enable);b:onClaimAll();assert(sent[#sent].cmd=='claimAll')
 H.claimPending=false;b:onMode(b.modeButtons.total);assert(not b.claimButton.visible)
end
print('PASS real leaderboard: outer-window centered seam, original seven total metrics, three weekly metrics, sidebar one-key claim and mode visibility')
-- Instantiate and paint the real guild homepage, including clipped small-screen viewport.
require 'MewrenGuild/MewrenGuild_Shared';package.loaded.MewrenGuild_Shared=true
local G=MewrenGuild
local GT={Colors=colors,TextZoom=function()return 1 end,CopyColor=function(col)return col end}
for _,name in ipairs({'DrawTexture','DrawRoundedSurface','DrawButton','DrawShellHeader','DrawCloseButton'})do GT[name]=function()end end
GT.Write=function(ui,s,x,y,...)ui:drawText(s,x,y)end;GT.ButtonTextColor=function()return c end
G.UITheme=GT;package.loaded.MewrenGuild_UITheme=GT
local Client={data={wallet=116,config={cost=100,contribution=10,reputation=100},guilds={},shop={},weeklyActivity=0,mine={name='Guild',tag='WH',owner='alice',rank='owner',canManage=true,permissions={approve=true,kick=true,manifesto=true},reputation=0,cap=5,members={{name='alice',rank='owner'}},me={total=10,weekly=10,available=7},roles={},applications={}}}}
local guildSent={}
MewrenGuildClient=Client;Client.send=function(command,args)guildSent[#guildSent+1]={command=command,args=args}end
package.loaded.MewrenGuild_Client=Client;package.loaded.MewrenGuild_UILayout=require 'MewrenGuild/MewrenGuild_UILayout'
require 'MewrenGuild/MewrenGuild_Window'
for _,size in ipairs({{1280,840},{1280,744},{1000,696}})do
 local win=MewrenGuildWindow:new(0,0,size[1],size[2]);win:initialise();win:instantiate();win.homePane:prerender();win.homePane:render()
 assert(win.homePane.stencil==nil)
 assert(not win.recoveryButton.visible)
 subject.getAccessLevel=function()return 'admin'end;win:visibleChildren()
 assert(win.recoveryButton.visible and win.recoveryButton.x+win.recoveryButton.width<win.width)
 win.recoveryButton.callback(win);assert(#menu.options==2)
 menu.options[1].callback();assert(guildSent[#guildSent].command=='recoveryExport')
 local recoverySent=#guildSent
 menu.options[2].callback();assert(modal and #guildSent==recoverySent)
 modal.callback(nil,{internal='NO'});assert(#guildSent==recoverySent)
 modal.callback(nil,{internal='YES'})
 assert(guildSent[#guildSent].command=='recoveryRun' and guildSent[#guildSent].args.confirmed==true)
 subject.getAccessLevel=nil;win:visibleChildren();assert(not win.recoveryButton.visible)

 local foundBonus,foundRule=false,false
 for _,draw in ipairs(win.homePane.draws)do
  if draw.text==getText('IGUI_MewrenGuild_CurrentBonus') then foundBonus=draw.y<win.layout.homeHero.h end
  if draw.text==getText('IGUI_WH_activityRule') then foundRule=true end
 end
 assert(foundBonus and foundRule)
 for i,b in ipairs(win.packButtons)do assert(b.parent==win.homePane and not b.enable)end
 if size[2]<840 then win.homePane:onMouseWheel(-10);assert(win.homeScroll>0);win.homePane:prerender();win.homePane:render()end
 H.packs[1].configured=true;H.packs[1].unlocked=true;win:visibleChildren();assert(win.packButtons[1].enable)
 H.packs[1].claimed=true;win:visibleChildren();assert(not win.packButtons[1].enable and win.packButtons[1].title==getText('IGUI_WH_packClaimed'))
 H.packs[1].claimed=false;H.packs[1].configured=false;H.packs[1].unlocked=false
end
print('PASS real guild window: bonus inside identity, dedicated weekly activity explanation, tier states and scroll viewport at three resolutions')
print('ALL UI CONTRACTS PASSED (stubbed native UI; real game rendering still required)')
-- The real daily view displays only the assigned task's saved reward snapshot.
local clientReceivers={}
package.loaded['MewrenActivity/MAC_Transport'].registerClient=function(module,fn)clientReceivers[module]=fn end
local Notifications={register=function()end,update=function()end,hasRewards=function()return false end}
package.loaded['MewrenActivity/MAC_TaskNotifications']=Notifications
local RewardState={daily=function()return false end,dailyIcon=function()return ''end,dailyInactive=function()return false end}
package.loaded['MewrenActivity/MAC_TaskRewardState']=RewardState
MewrenActivityClient={UITheme={}};MACE_Client={UI={appendText=function(_,_,_,_,_,y)return y+20 end}}
package.loaded['MewrenActivity/Events/MACE_Client']=true
package.loaded['MewrenActivity/Mainline/MML_JournalStyle']={colors=colors}
package.loaded['MewrenNotice/MNC_ImageAdapter']={version=function()return 1 end}
local DailyBase=U:derive('DailyBase')
function DailyBase:new(owner)local o=U.new(self,0,0,1100,550);o.owner=owner;o.unit=1;return o end
function DailyBase:createChildren()
 for _,key in ipairs({'list','heading','document','reward','controls'})do
  local p=U:new(0,0,380,520);p.contentWidth=360;p.offset=0;p.clearRichText=function()end;p.limit=function()return 0 end;p.positionRichText=function()end
  self[key]=p
 end
end
function DailyBase:px(n)return n end
function DailyBase:navRow(p,opts)p.nav=p.nav or {};p.nav[#p.nav+1]=opts;return opts.y+42 end
function DailyBase:drawHeader()end
function DailyBase:drawGoal(_,_,y)return y+30 end
function DailyBase:drawRewards(rows)self.lastRewards=rows end
function DailyBase:drawPrimary(label,url,disabled)self.primary={label=label,url=url,disabled=disabled}end
local Journal={Base=DailyBase,story=function(t)return t.body end,rich=function()return 20 end,section=function(_,y)return y+28 end,caption=function()end,button=function(p,url,x,y,w,h,label,disabled)p.lastButton={url=url,label=label,disabled=disabled} end}
package.loaded['MewrenActivity/MAC_TaskJournal']=Journal
local Daily=require 'MewrenActivity/Tasks/MAT_Client'
local owner=U:new(0,0,1100,550);owner.section='daily';Daily.attach(owner)
local view=owner.tasksView;local receive=clientReceivers.MewrenTaskCenter
assert(receive,'real daily transport registration')
receive('MewrenTaskCenter','status',{error='storage_error',tasks={},claims=0})
local tasks={}
for i=1,7 do tasks[i]={id='task'..i,title='task '..i,body='body',category=i==1 and 'COMBAT' or 'CRAFT',objective={type='KILL_ZOMBIE',target=10},progress=0,rewards={guildReputation=i==1 and 20 or 0}}end
receive('MewrenTaskCenter','status',{day=100,seq=1,tasks=tasks,claims=0,maxClaims=3,rerolls=0,reward=50})
assert(view.list.lastButton.label=='随机每日任务' and not view.list.lastButton.disabled and view.list.lastButton.url=='daily://reroll')
assert(#view.lastRewards==2 and view.lastRewards[1].amount==50 and view.lastRewards[2].amount==20)
view:action('daily://select/task2');assert(#view.lastRewards==1 and view.lastRewards[1].amount==50)
view:action('daily://reroll');assert(sent[#sent].cmd=='reroll')
receive('MewrenTaskCenter','status',{day=100,seq=2,tasks=tasks,claims=0,maxClaims=3,rerolls=1,reward=50})
assert(view.list.lastButton.label=='今日不可用' and view.list.lastButton.disabled and view.list.lastButton.url==nil)
local before=#sent;view:action('daily://reroll');assert(#sent==before)
print('PASS real daily client: seven-task status, saved combat 50+20 reward cards, non-combat currency only, disabled second reroll and missing-config/storage-error snapshot does not crash')
-- Actual overhead renderer: cache online lookup per packet, show both players,
-- never render concealed/expired names and never scan all players per frame.
local onlineScans=0
local function headPlayer(id)
 return {getOnlineID=function()return id end,isDead=function()return false end,getX=function()return 1 end,getY=function()return 1 end,getZ=function()return 0 end,getCurrentSquare=function()return {getCanSee=function()return true end}end}
end
local own,other=headPlayer(1),headPlayer(2)
function getSpecificPlayer()return own end
function getOnlinePlayers()onlineScans=onlineScans+1;return {size=function()return 2 end,get=function(_,i)return i==0 and own or other end}end
function isoToScreenX()return 100 end
function isoToScreenY()return 200 end
local layer
function U:addToUIManager()if self.Type=='WinterHomeTitleLayer' then layer=self end end
local start
Events.OnGameStart.Add=function(fn)start=fn end
require 'WinterHome/WH_Overhead';assert(start);start();assert(layer)
H.displays={session='a',sequence=1,serverTime=at,entries={['1']={lines={{labelKey='IGUI_WH_title_kills1',expiresAt=at+100}}},['2']={lines={{labelKey='IGUI_WH_title_guild2',expiresAt=at+100}}}}};H.displaysAt=at*1000
layer:render();assert(onlineScans==1 and #layer.draws==4)
layer:render();assert(onlineScans==1 and #layer.draws==8)
other.isInvisible=function()return true end
layer.draws={};layer:render();assert(#layer.draws==2)
at=at+101;H.displays.serverTime=at;H.displaysAt=at*1000;layer.draws={};layer:render();assert(#layer.draws==0)
print('PASS real overhead client: self and other players display, invisible/expired targets filtered and online list cached per server packet rather than per frame')
