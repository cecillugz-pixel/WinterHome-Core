require "MewrenActivity/Events/MACE_JSON"
require "MewrenNotice/MNC_Core"
MACE_ConfigFiles = MACE_ConfigFiles or {}
local F = MACE_ConfigFiles
local sep = getFileSeparator()
-- A single texts/ folder is authoritative for all activities. JSON is optional.
-- Do not delete or overwrite legacy data while moving from events/.
local newBase = "MewrenActivityCenter" .. sep .. "activities" .. sep
local legacyBase = "MewrenActivityCenter" .. sep .. "events" .. sep
local resources = "media" .. sep .. "MewrenActivity" .. sep .. "events" .. sep
local base, folder, textFolder
local function layout(new)
    base = new and newBase or legacyBase
    folder = base .. (new and "definitions" or "activities") .. sep
    textFolder = base .. "texts" .. sep
end
layout(true)

local function read(path, bundled)
    -- Directory scans use forward slashes, while legacy readers use the OS separator.
    -- Both spellings refer to the same captured file; never reread live disk here.
    if not bundled and F.snapshot then return F.snapshot[path] or F.snapshot[(path:gsub("\\", "/"))] or nil end
    local reader
    local ok, result = pcall(function()
        reader = bundled and getModFileReader("Mewren_ActivityCenter", path, false)
            or (not bundled and getFileReader(path, false))
        if not reader then return nil end
        local lines, size = {}, 0
        while true do
            local line = reader:readLine()
            if line == nil then break end
            size = size + #line + 1
            if size > 131072 or #lines >= 4096 then error(path .. ": file too large") end
            lines[#lines + 1] = line
        end
        return table.concat(lines, "\n")
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then error(result) end
    return result
end

local function chooseLayout()
    if F.snapshot then return end -- Layout was frozen at scan start.
    -- Choose the new tree if configured; otherwise continue using existing data.
    -- On a fresh installation create the new tree. An administrator can copy
    -- legacy files to new folders and switch without deleting any old files.
    local newConfig=read(newBase.."config.json",false)
    layout(newConfig~=nil or read(legacyBase.."config.json",false)==nil)
end
local function listNames(path,suffix)
    local dir=path:gsub("\\", "/"):gsub("/$", "")
    local entries=listFilesInZomboidLuaDirectory(dir)
    if not entries then return {} end
    if entries:size()>4096 then error("too many files: "..path) end
    local result,seen={},{}
    for i=0,entries:size()-1 do
        local name=tostring(entries:get(i)):gsub("\\", "/"):match("([^/]+)$")
        if name and name~="_directory.txt" and #name<=180 and not name:find("[%c/\\]")
                and not name:find("..",1,true) and name:lower():sub(-#suffix)==suffix then
            if not seen[name] then result[#result+1]=name;seen[name]=true end
        end
    end
    table.sort(result)
    return result
end

local function seed(path, resource)
    if read(path, false) ~= nil then return end
    local content = read(resources .. resource, true)
    if not content then error("missing bundled resource: " .. resource) end
    local writer
    local ok, err = pcall(function()
        writer = getFileWriter(path, true, false)
        if not writer then error("cannot create " .. path) end
        writer:write(content)
        writer:close()
        writer = nil
    end)
    if writer then pcall(function() writer:close() end) end
    if not ok then error(err) end
    if read(path, false) ~= content then error("cannot verify " .. path) end
end

-- Runtime descriptions use the writable .txt extension. Keep old .md JSON
-- references valid by resolving them to the matching .txt file first.
local function textStem(name)
    if type(name)~="string" or #name==0 or #name>180
        or name:find("[%c/\\]") or name:find("..",1,true) then return nil end
    return name:match("^(.+)%.txt$") or name:match("^(.+)%.md$")
end
-- Optional first-line persistent binding. It is never rendered to players:
-- [[activity_id:stable_json_id]]
-- The filename is intentionally NOT used as the persistent ID.
local function splitBinding(body)
    if type(body)~="string" then return nil,body end
    local id=body:match("^%s*%[%[activity_id:([%w_%-]+)%]%]")
    if not id then return nil,body end
    if #id>48 then error("TXT activity_id too long: "..id) end
    local clean=body:gsub("^%s*%[%[activity_id:[%w_%-]+%]%][ \t]*\r?\n?", "", 1)
    return id,clean
end
function F.readDescription(name)
    local stem=textStem(name)
    if not stem then return nil end
    local path=textFolder..stem
    local body=read(path..".txt",false)
    if body==nil then body=read(path..".md",false) end
    if body==nil then return nil end
    local _,clean=splitBinding(body)
    return clean
end

local function decode(content, path)
    local ok, value = pcall(MACE_JSON.decode, content)
    if not ok then error(path .. ": " .. tostring(value)) end
    if type(value) ~= "table" then error(path .. ": JSON object required") end
    return value
end
local function signature(parts, path, content)
    parts[#parts + 1] = tostring(#path) .. ":" .. path .. tostring(#content) .. ":" .. content
end

-- One flat directory, one definition per file. No filename list or game-specific
-- event definitions live in Lua. All files are read before the server commits.
function F.load(bootstrap)
    chooseLayout()
    -- Only initialize the required activity index/config. Actual activity
    -- definitions and TXT articles are maintained by the server owner.
    if bootstrap then seed(base .. "config.json", "config.json") end
    local configText = read(base .. "config.json", false)
    if not configText then error(base .. "config.json is missing") end
    local config = decode(configText, base .. "config.json")
    local source = config.source or "FILES"
    if source ~= "FILES" and source ~= "LEGACY" then error("config.json.source: FILES or LEGACY required") end
    local parts = {}
    signature(parts, "config.json", configText)
    -- Optional hot-loaded lobby slides. Bad metadata may not disable rewards.
    local bannerText=read(base.."banners.json",false)
    local banners
    if bannerText~=nil then
        signature(parts,"banners.json",bannerText)
        local ok,value=pcall(decode,bannerText,base.."banners.json")
        if ok then banners=value
        else banners=false;print("[MewrenActivityEvents] Banner JSON rejected: "..tostring(value)) end
    end
    if source == "LEGACY" then
        local body = read(base .. "activities.json", false)
        if not body then error("LEGACY: activities.json is missing") end
        local parsed = decode(body, base .. "activities.json")
        signature(parts, "activities.json", body)
        parsed.banners=banners
        return parsed, table.concat(parts), source
    end
    -- Every visible entry begins with a TXT, including empty files. The numeric
    -- prefix controls ALL display ordering (including campaign/effect/notes).
    local namesTxt=listNames(textFolder,".txt")
    if #namesTxt>256 then error("at most 256 activity TXT files allowed") end
    local groups,byFile,byBinding={}, {}, {}
    local parts={}
    signature(parts,"config.json",configText)
    if bannerText~=nil then signature(parts,"banners.json",bannerText) end
    local total=#configText
    for _,name in ipairs(namesTxt) do
        local stem=textStem(name)
        if stem and not stem:match("%.EN$") then
            local ok,raw=pcall(read,textFolder..name,false)
            if not ok then
                print("[MewrenActivityEvents] Ignored unreadable TXT "..name..": "..tostring(raw))
            elseif raw~=nil then
                if #raw>49152 then
                    print("[MewrenActivityEvents] Ignored oversized TXT: "..name)
                else
                    signature(parts,"texts/"..name,raw)
                    total=total+#raw
                    local key=stem:match("^(.-)%.CN$") or stem
                    local binding,clean=splitBinding(raw)
                    local entry=groups[key]
                    -- Prefer .CN.txt if both variants exist, retaining one article.
                    if not entry or name:match("%.CN%.txt$") then
                        groups[key]={key=key,file=name,raw=raw,body=clean,binding=binding,
                            prefix=tonumber(name:match("^(%d+)"))}
                    end
                end
            end
        end
    end
    if total>1048576 then error("activity TXT files exceed 1 MiB") end
    local ordered={}
    for _,row in pairs(groups) do ordered[#ordered+1]=row end
    table.sort(ordered,function(a,b)
        if a.prefix~=b.prefix then
            if a.prefix==nil then return false end
            if b.prefix==nil then return true end
            return a.prefix<b.prefix
        end
        return a.file<b.file
    end)
    for index,row in ipairs(ordered) do
        row.sort=index
        byFile[row.file]=row
        if row.binding then
            if byBinding[row.binding] and byBinding[row.binding]~=row then
                error("duplicate TXT activity_id: "..row.binding)
            end
            byBinding[row.binding]=row
        end
    end
    local names=listNames(folder,".json")
    if #names>80 then error("at most 80 activity definition files allowed") end
    local parsed={activities={},campaigns={},effects={},notes={},plainTexts={},uiText=config.uiText,banners=banners,_origins={}}
    local ids,bound={},{}
    for _,name in ipairs(names) do
        local path=folder..name
        -- The optional .campaign/.effect/.activity/.note suffix is understood,
        -- but arbitrary *.json names are valid if kind can be inferred.
        local suffix=name:match("%.(activity)%.json$") or name:match("%.(campaign)%.json$")
            or name:match("%.(effect)%.json$") or name:match("%.(note)%.json$")
        local ok,definition,body,row,kind=pcall(function()
            local raw=read(path,false)
            if raw==nil then error(path..": file not readable") end
            if #raw>1048576 then error(path..": oversized definition") end
            local def=decode(raw,path)
            if def.draft==true then return nil,raw,nil,nil end
            local id=def.id
            if type(id)~="string" or #id<1 or #id>48 or not id:match("^[%w_%-]+$") then
                error(path..": invalid stable id")
            end
            local detected=def.kind or suffix
            if not detected then
                if type(def.stages)=="table" then detected="campaign"
                elseif def.type=="ZOMBIE_KILL_MONEY_MULTIPLIER" then detected="effect"
                elseif def.condition~=nil or def.rewards~=nil or def.exchanges~=nil then detected="activity"
                else detected="note" end
            end
            if detected~="activity" and detected~="campaign" and detected~="effect" and detected~="note" then
                error(path..": invalid kind")
            end
            if def.kind~=nil and suffix~=nil and def.kind~=suffix then
                error(path..": kind conflicts with extension")
            end
            def.kind=nil -- metadata, not part of gameplay definition
            local boundRow=byBinding[id]
            local ref=type(def.content)=="table" and def.content.CN
            if not boundRow and type(ref)=="string" then
                boundRow=byFile[ref]
                -- Compatibility with old .md references; current files are .txt.
                if not boundRow then boundRow=byFile[ref:gsub("%.md$",".txt")] end
            end
            -- TXT controls visibility. A definition with no corresponding TXT
            -- cannot create a new visible activity or affect its ordering.
            if not boundRow then return nil,raw,nil,detected end
            if boundRow.binding and boundRow.binding~=id then
                error(path..": TXT activity_id does not match definition id")
            end
            def.content={CN=boundRow.file}
            def.sort=boundRow.sort -- ignore user JSON sort, including stale values
            return def,raw,boundRow,detected
        end)
        if not ok then
            print("[MewrenActivityEvents] Ignored invalid definition "..name..": "..tostring(definition))
        elseif not definition then
            print("[MewrenActivityEvents] Definition not bound to TXT or draft: "..name)
        elseif ids[definition.id] then
            print("[MewrenActivityEvents] Duplicate definition id ignored: "..name)
        elseif bound[row] then
            print("[MewrenActivityEvents] Duplicate TXT binding ignored: "..name)
        else
            ids[definition.id]=true;bound[row]=true
            parsed._origins[definition.id]=path
            local dest=(kind=="activity" and parsed.activities)
                or (kind=="campaign" and parsed.campaigns)
                or (kind=="effect" and parsed.effects) or parsed.notes
            dest[#dest+1]=definition
            signature(parts,path,body)
        end
    end
    for _,row in ipairs(ordered) do
        if not bound[row] then
            -- The filename controls display only. Explicit metadata is the
            -- stable ID; plain text without metadata has no persisted rewards.
            local id=row.binding or "text_"..MNC_Core.hash(row.key)
            if ids[id] then error("duplicate TXT activity ID: "..id) end
            ids[id]=true
            local title=MNC_Core.title(row.body,row.key)
            if row.body=="" then
                title=row.key:gsub("^%d+[%s%._%-]*","")
                if title=="" then title=row.key end
            end
            parsed.plainTexts[#parsed.plainTexts+1]={id=id,sort=row.sort,
                title={CN=title},body={CN=row.body}}
        end
    end
    return parsed,table.concat(parts),source
end

function F.scan(commit)
    local Scan=require "MewrenActivity/MAC_ConfigScan"
    chooseLayout()
    local definitionFolder=folder:gsub("\\", "/"):gsub("/$", "")
    local txtFolder=textFolder:gsub("\\", "/"):gsub("/$", "")
    local function allFiles()
        local result={}
        for _,name in ipairs(listNames(folder,".json")) do result[#result+1]=definitionFolder.."/"..name end
        for _,name in ipairs(listNames(textFolder,".txt")) do
            if not name:match("%.EN%.txt$") then result[#result+1]=txtFolder.."/"..name end
        end
        table.sort(result)
        return result
    end
    local paths=allFiles()
    local listed=table.concat(paths,"|")
    paths[#paths+1]=base.."config.json"
    paths[#paths+1]=base.."banners.json"
    return Scan.start(paths,function(path)
            local ok,value=pcall(read,path,false)
            if not ok and (path:match("%.txt$") or path:match("%.md$")) then
                print("[MewrenActivityEvents] Skipped invalid text during scan: "..tostring(value))
                return nil
            end
            if not ok then error(value) end
            return value
        end,
        function(path,text,add)
            if path:match("%.json$") and text then
                local name=path:gsub("\\", "/"):match("([^/]+)$") or ""
                if path==base.."config.json" or name:lower():match("%.json$") then
                local ok,d=pcall(decode,text,path)
                if not ok then
                    print("[MewrenActivityEvents] Invalid JSON during scan: "..tostring(d))
                else
                if path==base.."config.json" and d.source=="LEGACY" then add(base.."activities.json") end
                if type(d.content)=="table" then
                    local stem=textStem(d.content.CN)
                    if stem then
                        add(textFolder..stem..".txt")
                        add(textFolder..stem..".md")
                    end
                end
                end -- JSON decoded
                end
            end
        end,
        function(values)
            if listed~=table.concat(allFiles(),"|") then error("activity directory changed during scan") end
            F.snapshot=values
            local ok,err=pcall(commit)
            F.snapshot=nil
            if not ok then error(err) end
        end,
        function(err) print("[MewrenActivityEvents] Activity scan retry: "..tostring(err)) end)
end
return F
