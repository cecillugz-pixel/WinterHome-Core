-- Startup scaffolding only. Never seed task configs, definitions, or text.
if isClient and isClient() then return end
local marker="_directory.txt"
local root="MewrenActivityCenter/"
local directories={
    "activities", "activities/definitions", "activities/texts",
    "tasks", "tasks/daily", "tasks/daily/definitions", "tasks/daily/texts", "tasks/daily/state",
    "tasks/mainline", "tasks/mainline/chapters", "tasks/mainline/branches",
    "tasks/mainline/definitions", "tasks/mainline/texts", "tasks/mainline/stories", "tasks/mainline/state",
    "notices", "notices/images", "notices/10_settings", "notices/20_guide",
    "notices/30_rules", "notices/50_updates",
}
local separator=getFileSeparator and getFileSeparator() or "/"
for _,directory in ipairs(directories) do
    local relative=root..directory
    local native=relative:gsub("/",function()return separator end)
    local path=(relative.."/"..marker):gsub("/",function()return separator end)
    local reader,writer
    local ok,err=pcall(function()
        -- Positive existence checks only; do not interpret an empty listing as
        -- proof that a missing directory exists on every B42 revision.
        if fileExists then
            local found,exists=pcall(fileExists,native)
            if found and exists then return end
        end
        if listFilesInZomboidLuaDirectory then
            local listed,entries=pcall(listFilesInZomboidLuaDirectory,relative)
            if listed and entries and entries:size()>0 then return end
        end
        reader=getFileReader(path,false)
        if reader then reader:close();reader=nil;return end
        -- The existing B42 writer creates missing parent directories. This empty
        -- directory marker is infrastructure, never a task or activation file.
        writer=getFileWriter(path,true,false)
        if not writer then error("directory not writable") end
        writer:write("");writer:close();writer=nil
    end)
    if reader then pcall(function()reader:close()end) end
    if writer then pcall(function()writer:close()end) end
    if not ok then print("[MewrenActivity] DIRECTORY CREATE FAILED "..path..": "..tostring(err)) end
end
