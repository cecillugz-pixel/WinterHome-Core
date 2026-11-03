require "MewrenNotice/MNC_Text"
require "MewrenNotice/MNC_Settings"
MNC_Core=MNC_Core or {}
local K=MNC_Core
local Legacy=require "MewrenNotice/Legacy/MNC_LegacyCore"
local Reader=require "MewrenNotice/Legacy/MNC_LegacyReaderHelpers"
K.Settings=MNC_Settings
K.MODULE="MewrenNoticeCenter"
K.ROOT="MewrenActivityCenter/notices"
K.TEXT_CHUNK=1500
K.IMAGE_CHUNK=2048
K.MAX_DOCUMENT=200*1024
K.MAX_TOTAL_TEXT=2*1024*1024
K.MAX_IMAGE=512*1024
K.MAX_TOTAL_IMAGES=4*1024*1024
-- Standard Lua uses UTF-8 bytes; Kahlua uses UTF-16 code units.
-- This probe is ASCII-only so source compilation cannot corrupt it.
local wideChar=pcall(string.char,256)
K.UTF8=not wideChar
K.text=MNC_Text.get
-- Keep document identifiers and URLs portable; only disk paths use native separators.
function K.nativePath(relative)
    local separator=getFileSeparator and getFileSeparator() or "/"
    return (relative:gsub("/",function()return separator end))
end
function K.now() return getTimestampMs and getTimestampMs() or getTimeInMillis() end
function K.trim(s) return (tostring(s or ""):gsub("^%s+",""):gsub("%s+$","")) end
function K.charEnd(text,at)
    local first=string.byte(text,at)
    if K.UTF8 then
        if first and first>=240 then return math.min(#text,at+3)
        elseif first and first>=224 then return math.min(#text,at+2)
        elseif first and first>=192 then return math.min(#text,at+1) end
    elseif first and first>=55296 and first<=56319 then return math.min(#text,at+1) end
    return at
end
-- Original notice board algorithms: preserve UTF-16 pairs and avoid recursive sort.
K.split=Legacy.chunkText
K.hash=Legacy.djb2Hex
K.sort=Legacy.sortSafe
K.textLength=Legacy.utf16Length
function K.validName(s)
    return type(s)=="string" and #s>0 and #s<=100 and s:match("^[%w_%-%.]+$")~=nil and not s:find("..",1,true)
end
function K.validImage(s)
    return K.validName(s) and s:lower():match("%.png$")~=nil
end
function K.validURL(s)
    return type(s)=="string" and #s<=2048 and not s:find("[%c%s]") and s:match("^https?://[^/]+")~=nil
end
-- Present the four agreed sections, while keeping older live folders readable.
-- An old public category is merged into rules without moving or renaming its files.
function K.noticeNavigation(source)
    local hasRules=false
    for _,cat in ipairs(source) do if cat.id=="rules" then hasRules=true end end
    local categories,ids,byId={},{},{}
    for _,cat in ipairs(source) do
        if cat.id=="public" and hasRules then ids[cat.id]="rules"
        else
            local copy={id=cat.id,title=cat.title,description=cat.description or "",folder=cat.folder,home=cat.home~=false}
            if cat.id=="updates" then
                copy.home=true
                if copy.title==K.text("LegacyUpdatesTitle") then copy.title=K.text("UpdatesTitle") end
            elseif cat.id=="rules" and copy.description==K.text("LegacyRulesDescription") then
                copy.description=K.text("RulesDescription")
            end
            byId[copy.id]=copy;ids[cat.id]=cat.id
        end
    end
    for _,id in ipairs({"settings","guide","rules","updates"}) do
        if byId[id] then categories[#categories+1]=byId[id];byId[id]=nil end
    end
    for _,cat in ipairs(source) do if byId[cat.id] then categories[#categories+1]=byId[cat.id];byId[cat.id]=nil end end
    return categories,ids
end
K.numericLess=Reader.less
function K.imageNames(text)
    local names,seen={},{}
    for name in text:gmatch("images/([%w_%-%.]+)") do
        if K.validImage(name) and not seen[name] then seen[name]=true;names[#names+1]=name end
    end
    return names
end
function K.title(text,fallback)
    local title=Reader.title(text,fallback)
    if title~=fallback then return title end
    return fallback:gsub("^%d+[_%- ]*",""):gsub("%.[^.]+$","")
end
return K
