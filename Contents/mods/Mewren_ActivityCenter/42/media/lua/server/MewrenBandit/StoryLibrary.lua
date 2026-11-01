-- NPC story configuration ships with this mod. Reload on server/game restart.
-- Fixed server-owned paths; clients cannot submit filenames or select arbitrary files.
if isClient() then return end
local JSON=require "MewrenActivity/MAC_JSON"
local D=require "MewrenBandit/Story"
local L={stories={},catalog={},errors={}}
local BASE="media/MewrenNPC/Stories/"
local function validKey(v)
    return type(v)=="string" and #v>0 and #v<=64 and v:match("^[%w_%-]+$")~=nil
end
L.ValidKey=validKey
local function read(path)
    local reader
    local ok,body=pcall(function()
        reader=getModFileReader("Mewren_ActivityCenter",path,false)
        if not reader then error("missing file: "..path) end
        local lines={};local size=0
        while true do
            local line=reader:readLine()
            if line==nil then break end
            size=size+#line+1
            if size>D.MAX_LENGTH+4096 then error("file too large: "..path) end
            lines[#lines+1]=line
        end
        return table.concat(lines,"\n")
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then return nil,tostring(body) end
    return body
end
function L.Load()
    local stories,catalog,errors={},{},{}
    local function issue(s)
        errors[#errors+1]=s
        print("[MewrenNPC/StoryLibrary] "..s)
    end
    local source,readError=read(BASE.."index.json")
    if not source then issue(readError);L.stories=stories;L.catalog=catalog;L.errors=errors;return false end
    local ok,manifest=pcall(JSON.decode,source)
    if not ok or type(manifest)~="table" or manifest.schemaVersion~=1 or type(manifest.stories)~="table"
        or #manifest.stories>128 then
        issue("invalid index.json (schemaVersion=1 and stories array required)")
        L.stories=stories;L.catalog=catalog;L.errors=errors;return false
    end
    local size=0
    for k in pairs(manifest.stories) do
        size=size+1
        if type(k)~="number" or k~=math.floor(k) or k<1 or k>#manifest.stories then
            issue("index.json stories must be a dense array")
            L.stories=stories;L.catalog=catalog;L.errors=errors;return false
        end
    end
    if size~=#manifest.stories then
        issue("index.json stories contains holes")
        L.stories=stories;L.catalog=catalog;L.errors=errors;return false
    end
    local seen={}
    for _,item in ipairs(manifest.stories) do
        if type(item)~="table" or not validKey(item.id) or seen[item.id] then
            issue("invalid/duplicate story ID in index.json")
        else
            seen[item.id]=true
            local raw,err=read(BASE..item.id..".json")
            local story,why
            if raw then story,why=D.Parse(raw) end
            if story then
                stories[item.id]=story
                catalog[#catalog+1]={id=item.id,title=story.title,nodes=#story.nodes}
            else issue("story "..item.id..": "..tostring(err or why)) end
        end
    end
    table.sort(catalog,function(a,b)return a.id<b.id end)
    L.stories=stories;L.catalog=catalog;L.errors=errors
    print("[MewrenNPC/StoryLibrary] loaded "..#catalog.." stories; errors="..#errors)
    return #errors==0
end
function L.Get(key) return L.stories[key] end
function L.Catalog() return L.catalog end
return L
