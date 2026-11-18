"""Use the supplied public chat source, unmodified, with Core's real bridges.

Panel geometry is simulated; this does not replace B42 engine/UI acceptance.
Usage: python .../verify_mmorpgchat_integration.py /path/to/MMORPGChat.lua
"""
import sys
from pathlib import Path
from test_title_align import run_lua

ROOT = Path(__file__).resolve().parents[3]

def loaded(path):
    return 'assert(load(' + repr(Path(path).read_text()) + '))()\n'

run_lua(r'''
local function ev()return {Add=function()end,Remove=function()end}end
Events={OnTick=ev(),OnGameStart=ev(),OnKeyPressed=ev(),SwitchChatStream=ev()}
isServer=function()return false end;isClient=function()return true end
UIFont={Small='small',Medium='medium',Large='large'}
getText=function(k)return k end
getTimestampMs=function()return 100000 end
getMouseX=function()return 0 end;getMouseY=function()return 0 end
getPlayer=function()return nil end
ISPanel={derive=function()return {}end};ISChat={}
MMORPGChat={options={created=true}}
local nativeRequire=require
require=function(name)
 if name=='PZAPI/ModOptions' or name=='Chat/ISChat' or name:sub(1,5)=='ISUI/' then return {} end
 return nativeRequire(name)
end
local H={chatTitles={Bob={name='Title',board='kills',rank=1,expiresAt=200}},chatDefinitions={},
 serverNow=function()return 100 end,titleColor=function()return {r=1,g=0.84,b=0.42}end}
package.preload['WinterHome/WH_HonorClient']=function()return H end
local MCP={};MewrenCharacterPanel=MCP
package.preload['MewrenCharacterPanel/MCP_Core']=function()return MCP end
package.preload['MewrenCharacterPanel/MCP_ProfileData']=function()return {validName=function(n)return n~='' end}end
getTextManager=function()return {MeasureStringX=function(_,_,s)return #s*8 end,
 getFontHeight=function()return 16 end}end
''' + loaded(sys.argv[1]) + loaded(ROOT/'src/modules/titles/client/WH_ChatTitles.lua') + loaded(ROOT/'src/modules/character/client/MCP_ChatBridge.lua') + r'''
local mmo=MMORPGChat
local widths={}
for _,width in ipairs({180,320,600}) do
 local panel={defaultFont='medium',marginLeft=2,marginRight=2,marginTop=2,
 getWidth=function()return width end,getHeight=function()return 500 end,
 getScrollHeight=function()return 100 end,getYScroll=function()return 0 end,setYScroll=function()end,
 getIsVisible=function()return true end,isMouseOver=function()return false end,
 getAbsoluteX=function()return 0 end,getAbsoluteY=function()return 0 end,
 render=function()end,drawRect=function()end,drawText=function()end,
 setStencilRect=function()end,clearStencilRect=function()end,
 processCommand=function(self,cmd,x,y,imageHeight)
  if cmd=='LINE' then return 0,y+24,0 end
  return x,y,imageHeight
 end}
 panel.paginate=function(self)
  self.lines,self.fonts,self.orient,self.lineX,self.lineY={},{},{},{},{}
  self.currentLine=1
  local x,y,h,at=0,0,0,1
  while at<=#self.text do
   local a,b,cmd=self.text:find('<([^>]+)>',at)
   local text=self.text:sub(at,a and a-1 or #self.text):match('^%s*(.-)%s*$')
   if text~='' then
    local n=self.currentLine
    self.lines[n]=text;self.lineX[n]=x;self.lineY[n]=y
    x=x+#text*8;self.currentLine=n+1
   end
   if not a then break end
   x,y,h=self:processCommand(cmd,x,y,h,16);at=b+1
  end
 end
 mmo.installInlineRendering(panel)
 local window={messagePanel=panel,getIsVisible=function()return true end,
 updateMouseEvents=function()end,setCapture=function()end}
 mmo.window=window
 MCP.ChatBridge.tick()
 mmo.messages={{author='Bob',body='Hello world',chatType='general',category='world',timestamp='',isServer=false}}
 assert(mmo.rebuild())
 local item,key
 for k,v in pairs(panel._mmoInlinePending)do key=k;item=v end
 assert(item and #panel._mmoInlineDraws==1,'real v1.2.7 creates and lays out Core provider')
 assert(panel.text:find('<'..key..'>',1,true)<panel.text:find('Bob:',1,true),'card precedes nickname')
 assert(#panel._mcpLinks>0 and panel._mcpLinks[1].username=='Bob','real CharacterPanel bridge retains nickname link')
 local draw=panel._mmoInlineDraws[1]
 for _,link in ipairs(panel._mcpLinks)do
  if link.y==draw.y+panel.marginTop then
   assert(link.x>=draw.x+panel.marginLeft+item.width,'nickname hit box excludes card')
  end
 end
 H.chatTitles={};WinterHomeChatTitles.refresh();mmo.rebuild()
 assert(next(panel._mmoInlinePending)==nil,'revocation removes widget in actual chat rebuild')
 H.chatTitles={Bob={name='Title',board='kills',rank=1,expiresAt=200}};WinterHomeChatTitles.refresh()
 widths[#widths+1]=width
end
print('MMORPGChat '..mmo.VERSION..' + both Core bridges: widget/name order and nickname links at '..table.concat(widths,', ')..'px passed (simulated panel)')
''')
