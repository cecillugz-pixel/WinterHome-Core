local Support=require "MewrenBandit/AppearanceSupport"
local A={}
function A.Copy(t)
    local out={};for k,v in pairs(t or {}) do out[k]=v end;return out
end
function A.Default()
    return {clothing={Shirt="Base.Shirt_FormalWhite",Pants="Base.Trousers_Suit",Shoes="Base.Shoes_Black"},tint={}}
end
function A.Capture(player)
    local allowed={}
    for _,loc in ipairs(Support.BodyLocations()) do
        allowed[loc:lower():gsub("[^%w]","")]=loc
    end
    local out={clothing={},tint={}}
    local count=0
    local worn=player:getWornItems()
    for i=0,worn:size()-1 do
        local row=worn:get(i);local item=row:getItem();local location=row:getLocation()
        local function lookup(value)
            local key=tostring(value):gsub("^.*[:%.]",""):lower():gsub("[^%w]","")
            return allowed[key]
        end
        local loc=lookup(location)
        if not loc and type(location)~="string" and location and location.getTranslationName then
            loc=lookup(location:getTranslationName())
        end
        if item and loc and item:getClothingItem() then
            local kind=item:getFullType()
            if type(kind)=="string" and #kind<=160 then
                out.clothing[loc]=kind
                out.tint[loc]=Support.RGBToInteger(item:getColorRed(),item:getColorGreen(),item:getColorBlue())
                count=count+1
            end
        end
        if count>=64 then break end
    end
    if count==0 then return nil end
    return out
end
return A
