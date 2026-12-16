local N=require "MewrenBandit/API"
local P={default="jack",aspect=16/9,portraits={}}
local ids={"jack","nun","gustav_p1","gustav_p2","jila","tony","helen","aunt_wang","mio_p1","mio_p2","mia_p1","mia_p2","sophia","big_joe","monica","raymond_p1","raymond_p2"}
local byID={}
for _,id in ipairs(ids) do
 local preset={id=id,label="IGUI_MewrenBandit_Portrait_"..id,texture="media/textures/MewrenNPC/Portraits/"..id..".png"}
 P.portraits[#P.portraits+1]=preset
 byID[id]=preset
end
-- Saved NPCs may still reference a portrait from the previous set.
local legacy={
 portrait01="jack",
 portrait21="mia_p1",
 portrait24="gustav_p1",
 portrait35="mia_p1",
 portrait36="mia_p1",
 portrait37="mia_p1",
 portrait38="mia_p1",
 portrait39="raymond_p1",
 portrait40="raymond_p1",
 portrait41="raymond_p1",
 portrait42="raymond_p1",
}
function P.Get(id)return byID[legacy[id] or id]end
function P.Text(value)
 if type(value)~="string" or #value>2048 or value:find("[%z\1-\8\11\12\14-\31]") then return nil end
 return value
end
function P.DefaultText()return N.Text("IGUI_MewrenBandit_DefaultDialogue")end
return P
