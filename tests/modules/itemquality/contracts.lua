-- Run from repository root with Lua 5.1.
package.preload["ISUI/ISInventoryPane"] = function() return {} end
local Q = dofile("src/modules/itemquality/shared/ItemQuality.lua")
package.loaded["WinterHomeItemQuality/ItemQuality"] = Q
local T = dofile("src/modules/itemquality/client/InventoryNameTint.lua")
getSpecificPlayer = function() return {} end
local function item(ft, tier)
    return {getFullType=function() return ft end, getName=function() return "Same" end, tier=tier}
end
Q.registerItem("Test.Material", 3)
Q.registerItem("Test.White", 1)
Q.registerResolver("test.dynamic", function(it, ft) if ft == "Test.Dynamic" then return it.tier end end)
local a,b,c,d,e = item("Test.Material"),item("Test.Dynamic",5),item("Test.White"),item("Base.Other"),item("Test.Dynamic",2)
assert(Q.getTier(a)==3 and Q.getTier(b)==5 and Q.getTier(c)==1 and Q.getTier(d)==nil)
assert(Q.getColor(1)==nil and Q.getItemColor(d)==nil and Q.getColor(0)==nil)
assert(Q.getTierId(4)=="Epic" and Q.getTierId(5)=="Legendary" and Q.getTierId(6)=="Mythic")
assert(Q.getTierName(1)=="Normal" and Q.getTierName(7)==nil)
getText=function(key) if key=="IGUI_WH_ItemQuality_Excellent" then return "Localized Excellent" end return key end
assert(Q.getItemTierName(a)=="Localized Excellent" and Q.getItemTierName(d)==nil)
getText=nil
assert(Q.getTier(42)==nil and Q.getTier("not an item")==nil)
local copy=Q.getColor(2);copy[1]=0;assert(Q.getColor(2)[1]==0.58)
assert(Q.getColor(2)[2]==0.76 and Q.getColor(6)[1]==0.90)
local p={column2=100,itemHgt=20,headerHgt=24,fontHgt=12,player=0,items={
    {items={a},count=2},{items={b},count=2},{items={c},count=2},
    {items={d},count=2},{items={b,e},count=3},{items={e,e},count=3},e}}
local function color(row,shown,x) return T.colorForRow(p,shown or "Same",x or 108,28+(row-1)*20) end
assert(color(1)[3]==0.89 and color(2)[1]==0.91)
assert(color(3)==nil and color(4)==nil and color(5,"Same (2)")==nil)
assert(color(6,"Same (2)")[1]==0.58 and color(7)[1]==0.58)
assert(color(1,"Same",200)==nil and color(1,"Different")==nil)
b.tier=6
assert(color(2)[1]==0.90)
local captured={}
local old=function(self,shown,x,y,r,g,b,a) captured[#captured+1]={r,g,b,a} end
p.drawText=old
local fail=false
ISInventoryPane={renderdetails=function(self,dragged)
    if fail then error("native test error") end
    for i=1,4 do self:drawText("Same",108,28+(i-1)*20,0.25,0.26,0.27,0.8) end
end}
T.install()
ISInventoryPane.renderdetails(p,false)
assert(captured[1][3]==0.89 and captured[2][1]==0.90)
assert(captured[3][1]==0.25 and captured[4][1]==0.25 and captured[1][4]==0.8)
assert(p.drawText==old)
captured={};ISInventoryPane.renderdetails(p,true);assert(captured[1][1]==0.25)
fail=true;assert(not pcall(ISInventoryPane.renderdetails,p,false));assert(p.drawText==old)
print("itemquality contracts passed")
