require "MewrenActivity/Tasks/MAT_Core"
local Draw=require "MewrenActivity/Tasks/MAT_Draw"
local Behavior=require "MewrenActivity/Events/MACE_Behavior"
MAT_Config=MAT_Config or {}
local F=MAT_Config
local base="MewrenActivityCenter/tasks/daily/"
local MAX_FILE_SIZE=1048576
function F.read(path,resource,live)
    if not resource and F.snapshot and not live then return F.snapshot[path] or nil end
    local reader
    local ok,result=pcall(function()
        reader=resource and getModFileReader("Mewren_ActivityCenter",path,false) or getFileReader(path,false)
        if not reader then return nil end
        local lines,size={},0
        while true do local line=reader:readLine();if line==nil then break end
            size=size+#line+1;if size>MAX_FILE_SIZE then error("file too large: "..path) end
            lines[#lines+1]=line
        end
        return table.concat(lines,"\n")
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then error(result) end
    return result
end
function F.write(path,text)
    if #text+1>MAX_FILE_SIZE then error("file too large: "..path) end
    local w
    local ok,err=pcall(function()
        w=getFileWriter(path,true,false);if not w then error("writer unavailable: "..path) end
        w:write(text);w:close();w=nil
        if F.read(path,false,true)~=text then error("write verification failed: "..path) end
    end)
    if w then pcall(function() w:close() end) end
    if not ok then error(err) end
end
local function integer(v,min,max,label)
    if type(v)~="number" or v~=math.floor(v) or v<min or v>max then error("invalid "..label) end
end
function F.load()
    -- Daily content is installed by the server owner, never seeded by the mod.
    local raw=F.read(base.."config.json",false)
    if not raw then return nil end
    local cfg=MAT_JSON.decode(raw)
    if cfg.schemaVersion~=1 or type(cfg.enabled)~="boolean" or type(cfg.daily)~="table" then error("invalid task configuration") end
    local rules=cfg.daily
    integer(rules.taskCount,7,7,"taskCount")
    -- Ignore retired fields in old external configs; they no longer affect draws.
    rules.minimumHomeTasks=nil
    integer(rules.maxRewardClaims,3,3,"maxRewardClaims");integer(rules.reward.amount,50,50,"reward.amount")
    if rules.reward.currency~="YeseMarket" or rules.utcOffsetMinutes~=480 or rules.resetTime~="00:00" then error("unsupported daily settlement/reset rule") end
    local files=listFilesInZomboidLuaDirectory("MewrenActivityCenter/tasks/daily/definitions")
    if not files or files:size()>256 then error("invalid task directory") end
    local names,seen={},{}
    for i=0,files:size()-1 do
        local name=tostring(files:get(i)):gsub("\\","/"):match("([^/]+)$")
        if name and name:match("%.json$") then
            if not name:match("^[%w_%-]+%.task%.json$") then error("invalid task filename: "..name) end
            if seen[name] then error("duplicate task file") end
            names[#names+1]=name;seen[name]=true
        end
    end
    table.sort(names)
    local tasks,parts={}, {raw}
    local total=#raw
    for _,name in ipairs(names) do
        local text=F.read(base.."definitions/"..name,false)
        if not text then error("task disappeared: "..name) end
        local d=MAT_JSON.decode(text);parts[#parts+1]=text;total=total+#text
        if d.id~=name:match("^(.-)%.task%.json$") or #d.id>64 or d.schemaVersion~=1 or type(d.enabled)~="boolean" then error("invalid task: "..name) end
        if not d.content or type(d.content.CN)~="string" or not d.content.CN:match("^[%w_%-]+%.CN%.txt$") then error("invalid TXT reference: "..name) end
        local body=F.read(base.."texts/"..d.content.CN,false)
        if not body then error("missing TXT: "..d.content.CN) end
        if #body>16384 then error("task TXT exceeds 16 KiB") end
        parts[#parts+1]=body;total=total+#body
        if total>2097152 then error("task pool exceeds 2MB") end
        if d.enabled then
            if d.section~="daily" or type(d.title)~="string" or #d.title>180  then error("invalid task labels") end
            local categories={COMBAT=true,DELIVERY=true,CRAFT=true}
            if not categories[d.category] then error("invalid gameplay category") end
            integer(d.weight,1,1000,"task weight")
            if d.exclusiveGroup~=nil and (type(d.exclusiveGroup)~="string" or not d.exclusiveGroup:match("^[%w_%-]+$")) then error("invalid exclusiveGroup") end
            d.homeEligible=nil
            local o=d.objective;if type(o)~="table" then error("missing objective") end
            local expected={KILL_ZOMBIE="COMBAT",TURN_IN_ITEM="DELIVERY",CRAFT_RECIPE="CRAFT",VEHICLE_REPAIR="CRAFT"}
            if expected[o.type]~=d.category then error("objective does not match task category") end
            integer(o.target,1,100000,"target")
            if o.type=="TURN_IN_ITEM" then
                if type(o.items)~="table" or #o.items<1 or #o.items>20 or o.consume~=true or o.submitMode~="PARTIAL_UP_TO_TARGET" or o.acceptStock~=true or o.acceptPurchased~=true then error("invalid item submission") end
                for _,id in ipairs(o.items) do if type(id)~="string" or not id:match("^[%w_]+%.[%w_]+$") then error("invalid item ID") end end
                if o.itemRules and (type(o.itemRules)~="table" or type(o.itemRules.requireFull)~="boolean") then error("invalid itemRules") end
            elseif o.type=="KILL_ZOMBIE" then
                if o.spawnExtraZombies~=false then error("invalid kill objective") end
                if o.area then
                    if not Behavior.areaValid(o.area) or type(o.area.name)~="string" or #o.area.name==0 or #o.area.name>120
                        or o.source~="PERSONAL_KILL_EVENT" then error("invalid regional kill objective") end
                elseif o.source~="PERSONAL_DAY_DELTA" then error("invalid kill source") end
            elseif o.type=="CRAFT_RECIPE" then
                if type(o.recipes)~="table" or #o.recipes==0 or o.countUnit~="SUCCESSFUL_ACTION" then error("craft recipe bindings required") end
                for _,id in ipairs(o.recipes) do if type(id)~="string" or #id==0 or #id>160 then error("invalid recipe ID") end end
            elseif o.type=="VEHICLE_REPAIR" then
                if o.countUnit~="CONDITION_GAIN" then error("invalid repair count unit") end
                if o.parts~=nil then
                    if type(o.parts)~="table" or #o.parts<1 or #o.parts>100 then error("invalid repair parts") end
                    for _,id in ipairs(o.parts) do
                        if type(id)~="string" or #id==0 or #id>120 or id:find("[%c]") then error("invalid repair part ID") end
                    end
                end
            else error("unsupported enabled objective: "..tostring(o.type)) end
            if type(d.rewards)~="table" then error("task rewards required") end
            integer(d.rewards.guildReputation,d.category=="COMBAT" and 20 or 0,d.category=="COMBAT" and 20 or 0,"guildReputation")
            d.body=body;tasks[#tasks+1]=d
        end
    end
    if cfg.enabled then
        local valid,reason=Draw.valid(tasks,rules.taskCount)
        if not valid then error("all three task categories and seven distinct groups required: "
            ..tostring(reason).."; directory="..base.."definitions/") end
    end
    return {enabled=cfg.enabled,rules=rules,tasks=tasks},table.concat(parts,"\n")
end
function F.scan(commit,fail)
    local Scan=require "MewrenActivity/MAC_ConfigScan"
    local configPath=base.."config.json"
    local listed
    return Scan.start({configPath},function(path) return F.read(path,false) end,
        function(path,text,add)
            if text and path==configPath then
                local paths=Scan.list(base.."definitions")
                listed=table.concat(paths,"|")
                for _,name in ipairs(paths) do add(name) end
            elseif text and path:match("%.task%.json$") then
                local d=MAT_JSON.decode(text)
                local name=d.content and d.content.CN
                if type(name)=="string" and name:match("^[%w_%-]+%.CN%.txt$") then add(base.."texts/"..name) end
            end
        end,
        function(values)
            if listed and listed~=table.concat(Scan.list(base.."definitions"),"|") then error("task list changed during scan") end
            F.snapshot=values
            local ok,err=pcall(commit)
            F.snapshot=nil;if not ok then error(err) end
        end,fail)
end
return F
