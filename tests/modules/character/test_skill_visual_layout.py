"""B42 skill-page UI regression: widths, RGBA, native tooltip, level highlight."""
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/"tests/modules/titles"))
from test_title_align import run_lua

CLIENT=ROOT/"src/modules/character/client/MCP_ProfilePages.lua"

STUBS=r"""
isServer=function() return false end
isClient=function() return true end
getTimestampMs=function()return 5000 end
getText=function(s)return s end
getTexture=function()return nil end
UIFont={Small="Small",Medium="Medium"}
ISPanel={}
function ISPanel:derive(name)
 local o={};o.__index=o
 return setmetatable(o,{__index=self})
end
function ISPanel.new(cls,x,y,w,h)
 return setmetatable({x=x,y=y,width=w,height=h},cls)
end
function ISPanel:isMouseOver()return false end
function ISPanel:setStencilRect(x,y,w,h)
 assert(x>=0 and y>=0 and w>0 and h>0)
end
function ISPanel:clearStencilRect()end
ISButton={}
package.preload['ISUI/ISPanel']=function()return ISPanel end
package.preload['ISUI/ISButton']=function()return ISButton end
local Native={hideTooltip=function()end,openLiterature=function()end}
package.preload['MewrenCharacterPanel/MCP_NativeUI']=function()return Native end
local MCP={text=function(k,default)return default end}
package.preload['MewrenCharacterPanel/MCP_Core']=function()return MCP end
local function col(r,g,b)return {r=r,g=g,b=b,a=1}end
local C={shell=col(.1,.1,.1),panel=col(.2,.2,.2),raised=col(.2,.2,.2),
 action=col(.8,.65,.4),border=col(.5,.5,.5),text=col(1,1,1),
 muted=col(.7,.7,.7),weak=col(.6,.6,.6),endurance=col(.6,.8,.6)}
local writes, rects, outlines=0,0,0
local T={colors=C}
function T.rect(ui,x,y,w,h,c,a)
 assert(type(x)=="number" and type(y)=="number")
 assert(type(w)=="number" and w>0 and type(h)=="number" and h>0)
 assert(c and type(c.r)=="number" and type(c.a)=="number")
 assert(type(a or c.a)=="number")
 rects=rects+1
end
function T.border(ui,x,y,w,h,c,a)
 T.rect(ui,x,y,w,h,c,a);outlines=outlines+1
end
function T.write(ui,value,x,y,size,c,align,font)
 assert(type(x)=="number" and type(y)=="number")
 assert(type(size)=="number")
 assert(c and type(c.r)=="number" and type(c.a)=="number",
  "every title/skill color must carry numeric alpha")
 writes=writes+1
end
function T.measure(text,font,size)return #tostring(text or "")*8 end
function T.fit(text,width,font,size)return text end
function T.button()end
package.preload['MewrenCharacterPanel/MCP_Theme']=function()return T end
local currentLevel=4
local perk={getType=function()return "Axe" end}
local P={}
local screenshotFixture=false
local function makeRows(prefix,number)
 local list={}
 for i=1,number do
  list[#list+1]={id=prefix..i,name=prefix..i,perk=perk,level=3,progress=.25}
 end
 return list
end
function P.skills(player)
 if screenshotFixture then
  return {
    {id="combat",name="Melee",rows=makeRows("m",7)},
    {id="firearm",name="Firearm",rows=makeRows("g",2)},
    {id="crafting",name="Crafting",rows=makeRows("c",12)},
    {id="physicalcategory",name="Physical",rows=makeRows("p",6)},
    {id="survivalist",name="Survival",rows=makeRows("s",5)},
    {id="farmingcategory",name="Farming",rows=makeRows("f",1)},
  },207
 end
 return {{
  id="combat",name="Combat",rows={{
    id="axe",name="Axes",perk=perk,level=currentLevel,progress=.62
  }}
 },{
  id="firearm",name="Guns",rows={{
    id="aim",name="Aiming",perk=perk,level=2,progress=.50
  }}
 },{
  id="crafting",name="Crafting",rows={{
    id="wood",name="Carpentry",perk=perk,level=5,progress=.25
  }}
 },{
  id="physicalcategory",name="Fitness",rows={{
    id="fit",name="Fitness",perk=perk,level=3,progress=.10
  }}
 }},100
end
package.preload['MewrenCharacterPanel/MCP_Profile']=function()return P end
local player={getXp=function()return {
 getMultiplier=function(self,category)return 2 end
}end}
"""

TESTS=r"""
local skills=assert(MCP.ProfilePages.Skills)
for _,width in ipairs({850,1119,1120,1360,1510}) do
 local page=skills:new(0,0,width,780)
 page:refresh(player)
 local expectedColumns=width>=1120 and 3 or 2
 local cw=math.floor((width-14*(expectedColumns-1))/expectedColumns)
 assert(#page.cards==4)
 assert(page.listBottom==780, "full viewport reserved for skill categories")
 for _,card in ipairs(page.cards) do
  local m=card.metrics
  assert(card.w==cw, "card column width")
  assert(m.barX>m.badgeX+m.badgeW, "distinct study badge slot")
  assert(m.barX+m.barW+m.digitW+10<=m.levelRight+1, "right edge overlap")
  assert(m.cellW>=5 and m.barW==10*m.cellW+18, "all ten cells fit")
  assert(m.levelRight==card.w-13)
  assert(card.x>=0 and card.x+card.w<=page.width)
 end
 page:prerender()
 assert(writes>0 and rects>0 and outlines>0)
 -- 1st refresh is initial state, not a false level-up.
 assert(page.recentLevels["combat:axe"]==nil)
 currentLevel=5
 page:refresh(player)
 assert(page.recentLevels["combat:axe"]>5000, "live level-up should tint row")
 page:prerender()
 currentLevel=4
end
screenshotFixture=true
for _,height in ipairs({700,740,780,820}) do
 local page=skills:new(0,0,1360,height)
 page:refresh(player)
 assert(#page.cards==6, "all screenshot skill groups present")
 assert(page.maxScroll==0, "standard screenshot must fit without scrolling")
 assert(page.maxBottom<=page.height-8, "no cut-off groups")
 local craft,farm=nil,nil
 for _,card in ipairs(page.cards) do
  if card.group.id=="crafting" then craft=card end
  if card.group.id=="farmingcategory" then farm=card end
 end
 assert(craft and farm and farm.x==craft.x
   and farm.y>=craft.y+craft.h, "agriculture directly below crafting")
 page:prerender()
end
assert(not tostring(CLIENT_SOURCE):find("drawTextureScaled%(%s*self.bookMultiplierArrow"),
 "unsupported 8x12 native triangle must be removed")
print("Skill UI: five widths and full-page screenshot layout, no legend, farming lane 2 and 23px names passed")
"""

if __name__=="__main__":
    source=CLIENT.read_text(encoding="utf-8")
    assert "local Traits=ISPanel:derive" in source
    assert "Native.skillMessage(self.subject,hover.row.perk,hover.index)" in source
    assert "Native.openLiterature(page)" in source
    assert "function Skills:onMouseWheel" in source
    assert "SKILL_NAME_SIZE=23" in source
    assert "skillLegend" not in source and "LEGEND_H" not in source
    assert "farmingcategory={2,2}" in source
    assert "已掌握" not in source and "阅读加成" not in source
    run_lua(STUBS+"\nCLIENT_SOURCE=[[skills module]]\n"+
            "assert(load([==["+source+"]==]))()\n"+TESTS)
