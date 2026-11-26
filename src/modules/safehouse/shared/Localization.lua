-- Use the same native translation path as the existing market UI.
-- B42 converts %1 to Java formatter tokens while loading translations.
-- Pass arguments directly to getText; never substitute a second time in Lua.
local L={}
local prefix="IGUI_MewrenSafehouse_"
local function translate(key,...)
    local full=prefix..tostring(key)
    local lookup=getTextOrNull or getText
    local value=lookup(full,...)
    if value and value~=full then return value end
    local shared="IGUI_YeseMarket_"..tostring(key)
    value=lookup(shared,...)
    return value and value~=shared and value or tostring(key)
end
-- The server sends the original room tag. Localize only the display argument.
-- Exact lower-case keys mirror the existing case-insensitive deny-list.
function L.text(key,...)
    if key=="SafehouseForbiddenRoom" then
        local tag=...
        if type(tag)=="string" and tag~="" then
            local roomKey=prefix.."RoomTag_"..tag:lower()
            local lookup=getTextOrNull or getText
            local label=lookup(roomKey)
            if label and label~="" and label~=roomKey then
                return translate(key,label)
            end
        end
    end
    return translate(key,...)
end
return L
