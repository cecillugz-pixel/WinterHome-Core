"""Exercise the real public chat + real vanilla paginator with native scroll semantics.

Usage: verify_mmorpgchat_scroll.py /path/MMORPGChat.lua /path/ISRichTextPanel.lua
The drawing stub applies yScroll exactly as UIElement.DrawText does in the
inspected B42 JAR. This is not an in-game multiplayer acceptance test.
"""
import sys
from pathlib import Path
from test_title_align import run_lua

ROOT=Path(__file__).resolve().parents[3]
def loaded(path):
    return 'assert(load('+repr(Path(path).read_text())+'))()\n'

run_lua(r'''
string.trim=function(s)return s:match('^%s*(.-)%s*$')end
string.contains=function(s,p)return s:find(p,1,true)~=nil end
string.split=function(s,sep)
 local r,pos={},1
 while true do
  local a,b=s:find(sep,pos,true)
  if not a then r[#r+1]=s:sub(pos);return r end
  r[#r+1]=s:sub(pos,a-1);pos=b+1
 end
end
local function ev()return {Add=function()end,Remove=function()end}end
Events={OnTick=ev(),OnGameStart=ev(),OnKeyPressed=ev(),SwitchChatStream=ev()}
isServer=function()return false end;isClient=function()return true end
UIFont={Small='small',NewSmall='small',Medium='medium',Large='large'}
getText=function(k)return k end
getTimestampMs=function()return 100000 end
getMouseX=function()return 0 end;getMouseY=function()return 0 end
getPlayer=function()return nil end
ISPanel={derive=function(self)return setmetatable({},{__index=self})end};ISChat={}
MMORPGChat={options={created=true}}
local nativeRequire=require
require=function(n)
 if n=='PZAPI/ModOptions' or n=='Chat/ISChat' or n:sub(1,5)=='ISUI/' then return {} end
 return nativeRequire(n)
end
local H={chatTitles={Alice={board='kills',rank=1,expiresAt=200},Bob={board='kills',rank=2,expiresAt=200}},
 chatDefinitions={kills={{name='ALPHA_TITLE',enabled=true},{name='BETA_TITLE',enabled=true}}},
 serverNow=function()return 100 end,titleColor=function()return {r=1,g=.84,b=.42}end}
package.preload['WinterHome/WH_HonorClient']=function()return H end
local MCP={};MewrenCharacterPanel=MCP
package.preload['MewrenCharacterPanel/MCP_Core']=function()return MCP end
package.preload['MewrenCharacterPanel/MCP_ProfileData']=function()return {validName=function(n)return n~='' end}end
local heights={small=14,medium=18,large=26}
getTextManager=function()return {
 MeasureStringX=function(_,f,s)return (utf8.len(s) or #s)*heights[f]/2 end,
 getFontHeight=function(_,f)return heights[f]end,
 getFontFromEnum=function(_,f)return {getLineHeight=function()return heights[f]end}end
}end
''' + loaded(sys.argv[2]) + loaded(sys.argv[1]) + loaded(ROOT/'src/modules/titles/client/WH_ChatTitles.lua') + loaded(ROOT/'src/modules/character/client/MCP_ChatBridge.lua') + r'''
local mmo=MMORPGChat
local scenarios=0
for _,width in ipairs({280,450,800}) do for _,font in ipairs({'small','medium','large'}) do
 local texts={}
 local panel=setmetatable({defaultFont=font,width=width,height=240,
 marginLeft=2,marginRight=2,marginTop=2,marginBottom=2,maxLines=1000,
 contentTransparency=1,scroll=0,scrollHeight=0,autosetheight=false,
 getWidth=function(s)return s.width end,getHeight=function(s)return s.height end,
 getScrollHeight=function(s)return s.scrollHeight end,getYScroll=function(s)return s.scroll end,
 setScrollHeight=function(s,h)s.scrollHeight=h end,
 setYScroll=function(s,y)s.scroll=math.max(-math.max(0,s.scrollHeight-s.height),math.min(0,y))end,
 getIsVisible=function()return true end,isMouseOver=function()return false end,
 getAbsoluteX=function()return 0 end,getAbsoluteY=function()return 0 end,
 drawRect=function()end,
 drawText=function(s,label,x,y,r,g,b,a,f)
  texts[#texts+1]={label=label,x=x,y=y+s.scroll,font=f}
 end,
 setStencilRect=function()end,clearStencilRect=function()end,
 },{__index=ISRichTextPanel})
 mmo.installInlineRendering(panel)
 mmo.window={messagePanel=panel,getIsVisible=function()return true end,
 updateMouseEvents=function()end,setCapture=function()end}
 MCP.ChatBridge.tick()
 mmo.messages={}
 for i=1,80 do
  mmo.messages[i]={author=i%2==1 and 'Alice' or 'Bob',body='中文 message '..i..' '..string.rep('wrapped content ',i%4+1),
   chatType='general',category='world',timestamp='08:02',isServer=false}
 end
 mmo.rebuild()
 assert(#panel._mmoInlineDraws==80,'all authors must have exactly one inline widget')
 assert(#panel._mcpLinks>=80,'native paginator + character bridge must retain author links')
 local bottom=-math.max(0,panel.scrollHeight-panel.height)
 for _,scroll in ipairs({0,-20,-60,-120,bottom})do
  panel:setYScroll(scroll);texts={};panel:render()
  local cards={}
  for _,t in ipairs(texts)do if t.label=='ALPHA_TITLE' or t.label=='BETA_TITLE' then cards[#cards+1]=t end end
  local expected=0
  for index,entry in ipairs(panel._mmoInlineDraws)do
   local screenTop=entry.y+panel.marginTop+panel.scroll
   if screenTop+entry.item.height>=0 and screenTop<panel.height then
    expected=expected+1
    local card=assert(cards[expected],'visible card disappeared')
    assert(card.label==(index%2==1 and 'ALPHA_TITLE' or 'BETA_TITLE'),'card borrowed another author')
    assert(math.abs(card.y-(screenTop+2))<.001,
     'inline scroll applied twice: width='..width..' font='..font..' scroll='..scroll..' got='..card.y..' expected='..(screenTop+2))
   end
  end
  assert(#cards==expected,'clipping drew another message card')
  scenarios=scenarios+1
 end
 -- Equipment and revocation must keep both authors independent after reflow.
 H.chatTitles.Bob=false;H.chatTitles.Bob=nil;WinterHomeChatTitles.refresh();mmo.rebuild()
 assert(#panel._mmoInlineDraws==40,'revoking Bob must leave every Alice card')
 H.chatTitles.Bob={board='kills',rank=2,expiresAt=200};WinterHomeChatTitles.refresh()
end end
print('real vanilla pagination + native-scroll drawing model: '..scenarios..' width/font/scroll cases and two-author revocation passed')
''')
