local N=require "MewrenBandit/API"
local P={default="portrait01",aspect=16/9,portraits={}}
for i=1,42 do
 local id=string.format("portrait%02d",i)
 P.portraits[#P.portraits+1]={id=id,label="IGUI_MewrenBandit_Portrait"..i,texture="media/textures/MewrenNPC/Portraits/"..id..".png"}
end
function P.Get(id)for _,p in ipairs(P.portraits)do if p.id==id then return p end end end
function P.Text(value)
 if type(value)~="string" or #value>2048 or value:find("[%z\1-\8\11\12\14-\31]") then return nil end
 return value
end
function P.DefaultText()return N.Text("IGUI_MewrenBandit_DefaultDialogue")end
return P
