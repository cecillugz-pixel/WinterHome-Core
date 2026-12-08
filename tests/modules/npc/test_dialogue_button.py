"""Check the actual NPC list-row drawing callback using Lua, no engine textures."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'tests/modules/titles'))
from test_title_align import run_lua
source=(ROOT/'src/modules/activity/client/Journal/MAC_NPCDialogue.lua').read_text(encoding='utf-8')
start=source.index(' self.actions.doDrawItem=function')
end=source.index(' self.closeButton=',start)
run_lua(r'''
local self={actions={}}
local Gold={r=.88,g=.70,b=.36}
local C={Text={r=.92,g=.90,b=.83},TextWeak={r=.59,g=.61,b=.59}}
local N={Localize=function(s)return s end}
function getTextManager()return {getFontHeight=function()return 20 end}end
'''+source[start:end]+r'''
local draw=self.actions.doDrawItem
local checks=0
for _,w in ipairs({100,220,536,900}) do
 for _,h in ipairs({44,68,104}) do
  for _,mode in ipairs({'normal','hover','disabled','busy','polling'}) do
   for _,scroll in ipairs({false,true}) do
    local calls={}; local owner={actionFont='medium',busy=mode=='busy',polling=mode=='polling'}
    local list={width=w,height=scroll and h or h*2,itemheight=h,items={{},{}},owner=owner,mouseoverselected=1,isMouseOver=function()return mode=='hover' or mode=='disabled' or mode=='busy' or mode=='polling' end}
    function list:drawRect(...)calls[#calls+1]={'fill',...}end
    function list:drawRectBorder(...)calls[#calls+1]={'border',...}end
    function list:drawTextCentre(...)calls[#calls+1]={'text',...}end
    function list:drawTextureScaled()error('must not stretch a texture')end
    local row={index=1,item={ready=mode~='disabled',lines={'option'}}}
    assert(draw(list,0,row)==h)
    assert(#calls==3 and calls[1][1]=='fill' and calls[2][1]=='border' and calls[3][1]=='text')
    assert(calls[1][4]==w-4-(scroll and 13 or 0) and calls[1][5]==h-6)
    for i=2,5 do assert(calls[1][i]==calls[2][i])end
    local red=(mode=='hover' or mode=='polling') and .27 or (mode=='normal' and .16 or .13)
    assert(calls[1][7]==red)
    checks=checks+1
   end
  end
 end
end
print('Native button render regression: '..checks..' combinations passed')
''')
