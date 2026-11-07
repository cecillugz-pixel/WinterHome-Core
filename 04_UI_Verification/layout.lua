local base=assert(io.popen("find work -path '*/common/media/lua/client/VCMClient.lua' -print")):read('*l'):gsub('/common/media/lua/client/VCMClient.lua','')
package.path=base..'/common/media/lua/client/?.lua;'..base..'/42/media/lua/client/?.lua;'..base..'/common/media/lua/shared/?.lua;'..package.path
UIFont={Small='Small',NewSmall='NewSmall',Large='Large'}
SandboxVars={VCM={EnableAutodriveNavigation=true}}
local screenW,screenH,fontHeight=1935,888,20
function getCore() return {getScreenWidth=function()return screenW end,getScreenHeight=function()return screenH end} end
function getTextManager()return {getFontHeight=function()return fontHeight end,MeasureStringX=function(_,font,t)return (function()local n=0;for _,cp in utf8.codes(t)do n=n+(cp<128 and .52 or 1)end;return n*fontHeight end)() end}end
local tr=dofile("checks/translations.lua");tr.UI_Cancel="取消";tr.UI_Ok="确认"
local translation=base..'/common/media/lua/shared/Translate/CN/IG_UI_CN.txt'
-- Load the package's actual Chinese labels, wherever installed.
local pipe=io.popen("find work -path '*/Translate/CN/*' -type f")
for file in pipe:lines() do for line in io.lines(file) do local k,v=line:match('([%w_]+)%s*=%s*"(.-)"');if k then tr[k]=v end end end
pipe:close()
function getText(k,...)
 local t=tr[k] or k
 for i,v in ipairs({...})do t=t:gsub('%%'..i,function()return tostring(v)end)end
 return t
end
function getTextOrNull(k)return tr[k]end
function getTexture(path)if path:match('vcm_')then return path end;return nil end
function getTimestamp()return 100 end
function isClient()return false end
function isServer()return false end
local p={getUsername=function()return 'RayBartlett' end}
function getPlayer()return p end
local UI={}
function UI:derive()local o={};o.__index=o;setmetatable(o,{__index=self});return o end
function UI:new(x,y,w,h,title,target,callback) local o=setmetatable({x=x,y=y,width=w,height=h,title=title,children={},items={},options={},enable=true,target=target,callback=callback},{__index=self});return o end
function UI:initialise()end
function UI:instantiate()end
function UI:createChildren()end
function UI:prerender()end
function UI:render()end
function UI:addChild(o)o.parent=self;table.insert(self.children,o)end
function UI:setHeight(h)self.height=h end
function UI:setEnable(v)self.enable=v end
function UI:setVisible(v)self.visible=v end
function UI:setTooltip(v)self.tooltip=v end
function UI:setFont()self.itemheight=fontHeight+2 end
function UI:setResizable()end
function UI:setDrawFrame()end
function UI:setDisplayBackground()end
function UI:isMouseOver()return false end
function UI:addOption(v)table.insert(self.options,v);self.height=fontHeight+2;self.itemHgt=fontHeight+2 end
function UI:setSelected(i,v)self.selectedValue=v end
function UI:isSelected(i)return self.selectedValue end
function UI:drawRect()end
function UI:drawTextureScaled()end
function UI:drawRectBorder()end
function UI:drawText()end
ISCollapsableWindow=UI:derive();ISButton=UI:derive();ISTickBox=UI:derive();ISScrollingListBox=UI:derive()
package.loaded['ISUI/ISPanel']={};package.loaded['ISUI/ISButton']={};package.loaded['VCMVehiclePreview']={};package.loaded['VCMStorage/Cursor']={}
VCM={UI={},dbByVehicleID={[1]={CarModel='3N卫星广播车',OwnerPlayerID='RayBartlett',AllowDrive=true}},canManageVehiclePermissions=function()return true end,isFullAdmin=function()return true end,getOwnClaimCount=function()return 1 end}
function VCM.createVehiclePreview(parent,x,y,w,h)local o=UI:new(x,y,w,h);parent:addChild(o);return o end
require 'VCMShared'
VCM.dbByVehicleID={[1]={CarModel='3N卫星广播车',OwnerPlayerID='RayBartlett',AllowDrive=true}}
require 'UI/VCMUserPermissionPanel';require 'UI/VCMUserManagerMain'
VCM.UI.UserManagerMain.updateListVehicles=function()end
local Skin=require 'VCM/VCM_WinterHomeSkin'
-- Run the production Journal text fitting; collect final scaled text rectangles.
local theme=Skin.Theme
local textRects={}
theme.Write=function(ui,t,x,y,font,c,size)
    local w=Skin.Journal.width(t,font,size)
    table.insert(textRects,{ui=ui,t=t,x=x,y=y,w=w,h=size})
end
local function inside(c,w,h,name)
    assert(c.width>0 and c.height>0,name..' nonpositive')
    assert(c.x>=0 and c.y>=0 and c.x+c.width<=w+.5 and c.y+c.height<=h+.5,name..' outside window')
end
local function overlap(a,b)
 return a.x < b.x+b.width-.1 and b.x<a.x+a.width-.1 and a.y<b.y+b.height-.1 and b.y<a.y+a.height-.1
end
local function checkText(ui)
 for _,r in ipairs(textRects)do
  if r.ui==ui then assert(r.y+r.h<=Skin.headerInset(Skin.windowScale(ui))+1 or r.y>=Skin.headerInset(Skin.windowScale(ui)), 'text crosses header: '..r.t) end
 end
end
local cases=0
local signatures={}
for _,res in ipairs({{1280,720},{1366,768},{1600,900},{1935,888},{1920,1080},{2560,1440},{3840,2160}}) do
 for _,font in ipairs({14,20,28,36})do
  screenW,screenH,fontHeight=res[1],res[2],font
  local w,h=VCM.UI.getUserPermissionPanelSize()
  local permission=VCM.UI.UserPermissionPanel:new(0,0,w,h,1)
  permission:createChildren()
  assert(w<=screenW-24 and h<=screenH-24,'permission exceeds screen')
  for _,c in ipairs(permission.children)do inside(c,w,h,'permission child')end
  for i,a in ipairs(permission.children)do for j,b in ipairs(permission.children)do if i<j then assert(not overlap(a,b),'permission controls overlap')end end end
  assert(permission.layout.towingY+permission.layout.towingHeight+permission.layout.gap<=permission.btnCancel.y-40*permission.whScale+2,'hint clearance')
  for _,box in pairs(permission.permissionBoxes)do assert(box.itemHgt==box.height,'tick hitbox mismatch') end
  textRects={};permission:prerender();permission:render();checkText(permission)
  for _,c in ipairs(permission.children)do if c.render then c:render()end end
  for _,r in ipairs(textRects)do if r.ui~=permission then assert(r.x+r.w<=r.ui.width+1 and r.y+r.h<=r.ui.height+1,'control text outside')end end
  local mw,mh=require('MewrenUI/ResolutionScale').window(1400,930,screenW,screenH,30)
  local main=VCM.UI.UserManagerMain:new(0,0,mw,mh-Skin.headerInset(mw/1400))
  main:createChildren()
  for _,c in ipairs(main.children)do inside(c,main.width,main.height,'main child')end
  for i,a in ipairs(main.children)do for j,b in ipairs(main.children)do if i<j then assert(not overlap(a,b),'main controls overlap')end end end
  assert(main.layout.bodyY+main.layout.bodyHeight<main.btnModify.y-36*main.whScale,'footer clearance')
  local ml=main.layout
  local expiryBottom=ml.infoY+ml.detailTopPad+3*ml.infoLineHeight+25*main.whScale
  local barsTop=ml.infoY+ml.infoHeight-ml.detailBottomPad-ml.detailBarHeight-ml.detailBarGap-25*main.whScale
  assert(expiryBottom+10*main.whScale<=barsTop,'detail rows overlap status bars')
  assert(ml.detailTopPad>=24*main.whScale-1 and ml.detailBottomPad>=24*main.whScale-1,'detail padding')
  textRects={};Skin.chrome(main);checkText(main)
  local bylineBottom=0
  for _,r in ipairs(textRects)do bylineBottom=math.max(bylineBottom,r.y+r.h)end
  assert(bylineBottom<Skin.headerInset(main.whScale)-5,'byline outside header')
  local signature={}
  for _,window in ipairs({permission,main})do
    for _,c in ipairs(window.children)do
      signature[#signature+1]=table.concat({c.x,c.y,c.width,c.height},',')
    end
  end
  local key=screenW..'x'..screenH
  local value=table.concat(signature,';')
  if signatures[key]then assert(signatures[key]==value,'font option changed geometry')else signatures[key]=value end
  cases=cases+1
  if font==20 then print(string.format('%dx%d | main %dx%d button %d close %d | permission %dx%d row %d',screenW,screenH,mw,main.height,main.btnModify.height,main.whCloseButton.width,w,h,permission.layout.tickSize))end
 end
end
print('PASS '..cases..' resolution/font cases; production createChildren/render, containment, pairwise overlap, header text, tick hitboxes, font-independent geometry')
-- Offline visual capture: production geometry and drawing calls; no game engine.
screenW,screenH,fontHeight=1935,888,20
local out=assert(io.open('checks/draw.tsv','w'))
local ox,oy=20,50
local function pos(ui,x,y)
 while ui.parent do x=x+ui.x;y=y+ui.y;ui=ui.parent end
 return x+ox,y+oy
end
local function emit(kind,ui,x,y,w,h,value,r,g,b,a)
 x,y=pos(ui,x,y)
 out:write(table.concat({kind,x,y,w,h,tostring(value or ''):gsub('[\t\n]',' '),r or 1,g or 1,b or 1,a or 1},'\t')..'\n')
end
function UI:drawRect(x,y,w,h,a,r,g,b)emit('rect',self,x,y,w,h,'',r,g,b,a)end
function UI:drawRectBorder(x,y,w,h,a,r,g,b)emit('border',self,x,y,w,h,'',r,g,b,a)end
function UI:drawText(t,x,y,r,g,b,a,font)emit('text',self,x,y,0,fontHeight,t,r,g,b,a)end
function UI:getMouseX()return -1 end
function UI:getMouseY()return -1 end
theme.Write=function(ui,t,x,y,font,c,size)emit('text',ui,x,y,0,size,t,c.r,c.g,c.b,c.a)end
theme.Texture=function(name)return name end
function UI:drawTextureScaled(tex,x,y,w,h,a,r,g,b)emit('texture',self,x,y,w,h,tex,r,g,b,a)end
theme.DrawTexture=function(ui,name,x,y,w,h,a,c)emit('texture',ui,x,y,w,h,name,c and c.r,c and c.g,c and c.b,a)end
local w,h=VCM.UI.getUserPermissionPanelSize()
local permission=VCM.UI.UserPermissionPanel:new(0,0,w,h,1);permission:createChildren()
permission:prerender();permission:render()
for _,c in ipairs(permission.children)do if c.prerender then c:prerender()end;if c.render then c:render()end end
ox,oy=1010,50
local main=VCM.UI.UserManagerMain:new(0,0,1400,930-Skin.headerInset(1));main:createChildren()
main.getSelectedVehicleID=function()return nil end
main.detailRecord={OwnerPlayerID='RayBartlett',LastLocationX=2143,LastLocationY=6096,LastLocationZ=0,LastLocationUpdateDateTime=1794041580,LastStatusUpdateDateTime=1794041580,ClaimExpiresAt=1795251180,LastConditionPercent=93.7,LastFuelAmount=0,LastFuelCapacity=53,LastFuelPercent=0}
function UI:getYScroll()return 0 end
main.listVehicles.selected=1
main.selectedVehicleID=17940560288;main.canManageSelected=true;main.conditionPercent=93.7;main.fuelPercent=0
main:prerender();main:render()
VCM.UI.UserManagerMain.drawVehicleRow(main.listVehicles,0,{index=1,text="3N卫星广播车",access={personal=true}},false)
for _,c in ipairs(main.children)do if c~=main.vehiclePreview and c~=main.listVehicles then if c.prerender then c:prerender()end;if c.render then c:render()end end end
out:close()
