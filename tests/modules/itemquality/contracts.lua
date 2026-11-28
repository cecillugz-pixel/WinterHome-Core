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
local old=function() end
p.drawText=old
ISInventoryPane={renderdetails=function(self) error("native test error") end}
T.install()
assert(not pcall(ISInventoryPane.renderdetails,p,false))
assert(p.drawText==old)
print("itemquality contracts passed")
