if isClient and isClient() then return end
MAC_ConfigScan=MAC_ConfigScan or {}
local S=MAC_ConfigScan
if S.loaded then return S end
S.loaded=true
local current=nil
function S.busy() return current~=nil end
function S.start(paths,read,discover,commit,fail)
    if current then return false end
    local job={paths={},seen={},values={},index=1,phase="read",read=read,discover=discover,commit=commit,fail=fail}
    function job.add(path)
        if not job.seen[path] then job.seen[path]=true;job.paths[#job.paths+1]=path end
        if #job.paths>1000 then error("configuration file limit") end
    end
    for _,path in ipairs(paths) do job.add(path) end
    current=job
    local scheduled = false
    local okRt, rt = pcall(require, "Core/WH_Runtime")
    if okRt and type(rt) == "table" and type(rt.wakePausedTask) == "function" then
        scheduled = (rt.wakePausedTask("mac_config_scan", 0, function()
            S.tick()
            if current == nil then return false end
        end) == true)
    end
    if not scheduled then
        current = nil
        if fail then pcall(fail, "scheduler unavailable") end
        return false
    end
    return true
end
function S.tick()
    local j=current;if not j then return end
    local ok,err=pcall(function()
        local path=j.paths[j.index]
        if path then
            -- Exactly one bounded file read per frame, shared by all config jobs.
            local text=j.read(path)
            if j.phase=="read" then
                j.values[path]=text or false
                if j.discover then j.discover(path,text,j.add) end
            elseif (text or false)~=j.values[path] then error("configuration changed during scan; retry next cycle") end
            j.index=j.index+1;return
        end
        if j.phase=="read" then j.phase="verify";j.index=1;return end
        j.commit(j.values);current=nil
    end)
    if not ok then current=nil;if j.fail then j.fail(tostring(err)) else print("[MewrenActivity] "..getText("IGUI_MewrenTasks_ConfigScanErrorLog")..tostring(err)) end end
end
function S.list(folder)
    local result={};local files=listFilesInZomboidLuaDirectory(folder)
    if not files or files:size()>4096 then error("cannot list config directory: "..folder) end
    for i=0,files:size()-1 do
        local name=tostring(files:get(i)):gsub("\\","/"):match("([^/]+)$")
        if name and name:match("%.json$") then result[#result+1]=folder.."/"..name end
    end
    table.sort(result);return result
end
-- M3-R1: Zero-idle dynamic wake via Core/WH_Runtime.wakePausedTask inside S.start().
return S
