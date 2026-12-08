-- Exercise the actual panel and unchanged dispatch with mocked ISUI controls.
local panelPath=ROOT..'/src/modules/activity/client/Journal/MAC_NPCDialogue.lua'
local noop=function()end
local sw,sh,left,top=1920,1080,0,0
function isServer()return false end
function getPlayerScreenWidth()return sw end
function getPlayerScreenHeight()return sh end
function getPlayerScreenLeft()return left end
function getPlayerScreenTop()return top end
local now=100
function getTimestampMs()return now end
UIFont={Small='small',Medium='medium'}
Keyboard={KEY_ESCAPE=1}
function getTextManager()return {getFontHeight=function(_,f)return f=='medium' and 20 or 14 end,MeasureStringX=function(_,_,s)return #s*7 end}end
local base={}
function base:derive()return setmetatable({},{__index=self})end
function base:new(x,y,w,h)return setmetatable({x=x,y=y,width=w,height=h,visible=true,items={},children={}},{__index=self})end
for _,k in ipairs({'X','Y','Width','Height','Visible'})do local field=k:sub(1,1):lower()..k:sub(2);base['set'..k]=function(self,v)self[field]=v end end
function base:addChild(c)self.children[#self.children+1]=c end
function base:isVisible()return self.visible end
function base:isMouseOver()return true end
function base:instantiate()if self.createChildren then self:createChildren()end end
function base:clear()self.items={}end
function base:addItem(_,v)self.items[#self.items+1]={index=#self.items+1,item=v}end
function base:setOnMouseDownFunction(owner,fn)self.owner=owner;self.callback=fn end
function base:setYScroll(v)self.scroll=v end
local paints={}
function base:drawRect(x,y,w,h,...)assert(w>=0 and h>=0);paints[#paints+1]={'rect',x,y,w,h}end
function base:drawRectBorder(x,y,w,h,...)assert(w>=0 and h>=0);paints[#paints+1]={'border',x,y,w,h}end
function base:drawTextureScaled(_,x,y,w,h,...)assert(w>=0 and h>=0);paints[#paints+1]={'image',x,y,w,h}end
function base:drawText(v,...)assert(type(v)=='string');paints[#paints+1]={'text',v}end
base.drawTextCentre=base.drawText
for _,k in ipairs({'initialise','addToUIManager','removeFromUIManager','createChildren','setDisplayBackground','render'})do base[k]=noop end
ISPanel=base;ISButton=base;ISScrollingListBox=base
Events={OnGameStart={Add=noop}}
local c={r=1,g=1,b=1,a=1};local colors={Text=c,TextWeak=c,TextMuted=c,Action=c}
local nearby={{id='npc',lease=1,actions={{id='shop',ready=true}}}}
local sent={};local N={Localize=function(v)return v end,Client={Nearby=function()return nearby end,Send=function(_,cmd,args)sent[#sent+1]={cmd,args}end,RequestOpen=function(_,id,a)sent[#sent+1]={'open',id,a}end,FinishInteraction=noop}}
local U={Text=function(k)return k end,Clip=function(v,w)return v:sub(1,math.max(1,math.floor(w/7)))end}
function U.Wrap(v,w,font)local rows={};local limit=math.max(1,math.floor(w/7));for line in (v..'\n'):gmatch('(.-)\n')do repeat rows[#rows+1]=line:sub(1,limit);line=line:sub(limit+1)until #line==0 end;return rows end
function U.List(owner,x,y,w,h)local l=base:new(x,y,w,h);owner:addChild(l);return l end
local P={aspect=16/9,default='p',Get=function()return {texture='portrait'}end,DefaultText=function()return 'hello'end}
local Style={colors=colors,header=noop,fade=noop}
local Shared={Texture=function()return {}end,DrawTexture=noop}
local mods={['MewrenBandit/API']=N,['MewrenIntegrated/NPC/UI']=U,['MewrenBandit/Presentation']=P,['MewrenActivity/Mainline/MML_JournalStyle']=Style,['MewrenActivity/MAC_UITheme']=Shared}
function require(k)return assert(mods[k],k)end
function getTexture()return {}end
local I=dofile(panelPath)
local function data(n,story)
 local a={};for i=1,n do a[i]={id=i==1 and 'shop' or 'a'..i,label=i==2 and string.rep('long label ',18) or 'service '..i,ready=i~=3}end
 return {id='npc',lease=1,name='123',dialogue=string.rep('dialogue ',60),actions=a,story=story}
end
local function check(p)
 assert(p.x>=left and p.y>=top and p.x+p.width<=left+sw and p.y+p.height<=top+sh)
 assert(p.portraitX>=0 and p.portraitX+p.portraitW<=p.width)
 assert(math.abs(p.portraitW-p.portraitH*16/9)<1)
 assert(p.text.x>=p.textX and p.text.y+p.text.height<=p.textY+p.textH)
 if p.actions.visible then assert(p.actions.y+p.actions.height<=p.height and p.actions.y>=p.textY+p.textH)end
 if not p.stacked then assert(p.textY==p.contentTop and (p.actions.visible and p.actions.y+p.actions.height or p.textY+p.textH)==p.contentTop+p.portraitH)end
 p:render();for _,it in ipairs(p.actions.items)do p.actions.doDrawItem(p.actions,0,it)end
end
for _,size in ipairs({{1920,1080},{1366,768},{1024,768},{960,540},{640,480},{640,360},{480,360}})do
 sw,sh=size[1],size[2];left,top=12,14
 for _,n in ipairs({0,1,4,20})do
  local p=I.Show({},0,data(n));check(p)
  assert(#p.actions.items==n);if sw==1920 then assert(p.portraitW>=700 and p.actions.width<560 and p.height<500)end
  p.status='error message';p:LayoutStatus();assert(#p.statusLines>0);check(p)
  p.status='';p:LayoutStatus();assert(#p.statusLines==0);check(p)
  p:Close()
 end
end
sw,sh,left,top=1920,1080,0,0
local story={session='s',revision=1,page=1,pages=2,canContinue=true,options={{id='choice',label='choose',ready=true},{id='blocked',label='blocked',ready=false,reason='unavailable'}}}
local p=I.Show({},0,data(1,story));assert(#p.actions.items==4)
assert(p.actions.items[1].item.kind=='choice' and p.actions.items[2].item.id=='blocked' and p.actions.items[3].item.kind=='continue' and p.actions.items[4].item.kind=='service')
-- Idle ten minutes: no story packets.
for i=1,400 do now=now+1500;p:prerender() end
assert(#sent==0 and not p.busy)
p:OnAction(p.actions.items[2].item);assert(p.status~='' and #sent==0)
p:OnAction(p.actions.items[1].item);assert(sent[1][2].operation=='choose' and sent[1][2].option=='choice')
p:OnAction(p.actions.items[3].item);assert(#sent==1)
local push={session='s',revision=3,page=1,pages=2,canContinue=true,options=story.options,push=true}
p:ApplyData(data(1,push));assert(p.busy and p.pendingRequest==sent[1][2].request)
local ack={session='s',revision=2,page=1,pages=2,canContinue=true,options=story.options,ack=sent[1][2].request}
p:ApplyData(data(1,ack));assert(not p.busy and p.data.story.revision==3)
p:OnAction(p.actions.items[3].item);assert(sent[2][2].operation=='continue')
p.busy=false;p:OnAction(p.actions.items[4].item);assert(sent[3][2].operation=='end' and sent[4][1]=='open' and sent[4][3]=='shop')
print('NPC dialogue layout, scrolling geometry, state, existing dispatch: passed')
