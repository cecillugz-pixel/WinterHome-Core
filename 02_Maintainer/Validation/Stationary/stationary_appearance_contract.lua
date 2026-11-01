-- Actual descriptor builder and original NativeAppearance.LoadDescriptor;
-- native rendering, assets and character creation APIs remain mocked.
local root=assert(arg[1]);local base=root.."/mod_source/42/media/lua/shared/"
local probe=io.open(base.."MewrenBandit/API.lua","r")
if probe then probe:close() else base=root.."/01_Workshop_Upload_Mewren_ActivityCenter/Contents/mods/Mewren_ActivityCenter/42/media/lua/shared/" end
package.path=base.."?.lua;"..package.path
local count=0
local function check(ok,label)assert(ok,label);count=count+1;print("PASS "..label)end
local N={Localize=function(s)return s end};MewrenNPC=N;package.loaded["MewrenBandit/API"]=N
ImmutableColor={new=function(r,g,b,a)return {r=r,g=g,b=b,a=a}end}
local descriptors=0
SurvivorFactory={CreateSurvivor=function()
    descriptors=descriptors+1
    local hv={blood=true,dirt=true};local worn={}
    function hv:removeBlood()self.blood=false end
    function hv:removeDirt()self.dirt=false end
    for _,name in ipairs({"SkinTextureName","SkinTextureIndex","BodyHairIndex","HairModel","BeardModel",
        "HairColor","BeardColor","NaturalHairColor","NaturalBeardColor"})do
        hv["set"..name]=function(self,value)self[name]=value end
    end
    function hv:removeBodyVisualFromItemType()end
    function hv:addBodyVisualFromItemType()end
    local d={hv=hv,worn=worn}
    function d:getHumanVisual()return self.hv end
    function d:getWornItems()return {clear=function()for k in pairs(worn)do worn[k]=nil end end}end
    function d:setWornItem(loc,item)self.worn[loc]=item end
    for _,name in ipairs({"Female","Forename","Surname","VoicePrefix","VoiceType","VoicePitch"})do
        d["set"..name]=function(self,value)self[name]=value end
    end
    return d
end}
local missing=false
function instanceItem(kind)
    if missing then return end
    local v={blood=true,dirt=true}
    for _,name in ipairs({"Tint","Hue","BaseTexture","TextureChoice","Decal"})do
        v["set"..name]=function(self,value)self[name]=value end
    end
    function v:removeBlood()self.blood=false end
    function v:removeDirt()self.dirt=false end
    return {kind=kind,getClothingItem=function()return true end,getVisual=function()return v end,
        getBodyLocation=function()return "Shirt"end,canBeEquipped=function()end}
end
local A=require "MewrenBandit/StationaryAppearance"
local color={r=.1,g=.2,b=.3}
local outfit={schema=2,female=true,forename="old",surname="old",skinIndex=2,bodyHair=-1,
    hairModel="SavedHair",beardModel="",hairColor=color,beardColor=color,bodyVisuals={},
    voice={prefix="SavedVoice",type=2,pitch=7},items={{item="Base.Shirt_FormalWhite",location="Shirt",
        tint=color,hue=.1,baseTexture=0,textureChoice=0,decal=""}}}
local desc=A.Build({name="Saved NPC",appearance=outfit})
check(desc.Female==true and desc.hv.HairModel=="SavedHair" and desc.hv.SkinTextureIndex==2,
    "original schema-2 descriptor preserves saved gender, hair and skin")
check(desc.Forename=="Saved NPC" and desc.Surname=="" and desc.VoicePrefix=="SavedVoice",
    "authoritative service name and saved voice are retained")
check(not desc.hv.blood and not desc.hv.dirt and not desc.worn.Shirt:getVisual().blood,
    "isolated model descriptor and clothing start clean without health or stain repair loops")
check(outfit.forename=="old" and outfit.items[1].item=="Base.Shirt_FormalWhite",
    "building a display never edits persisted appearance data")
local legacy=A.Build({name="Legacy",female=true,appearance={clothing={Shirt="Base.Shirt_FormalWhite"},tint={Shirt=1}}})
check(legacy.Female==true and legacy.worn.Shirt~=nil and legacy.hv.SkinTextureName==nil,
    "legacy clothing format still produces a female human descriptor")
check(descriptors==2 and desc~=legacy,"each view owns its descriptor; no player descriptor is borrowed")
missing=true
check(not pcall(A.Build,{name="Missing",appearance=outfit}),
    "missing clothing is a visible initialization failure rather than successful naked presentation")
print("PASS total="..count.." (descriptor API mocks; no asset/render acceptance)")
