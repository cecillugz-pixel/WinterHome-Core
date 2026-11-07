-- Use the same native translation path as the existing market UI.
-- B42 converts %1 to Java formatter tokens while loading translations.
-- Pass arguments directly to getText; never substitute a second time in Lua.
local L={}
local prefix="IGUI_MewrenSafehouse_"
function L.text(key,...)
    local full=prefix..tostring(key)
    local lookup=getTextOrNull or getText
    local value=lookup(full,...)
    if value and value~=full then return value end
    local shared="IGUI_YeseMarket_"..tostring(key)
    value=lookup(shared,...)
    return value and value~=shared and value or tostring(key)
end
return L
