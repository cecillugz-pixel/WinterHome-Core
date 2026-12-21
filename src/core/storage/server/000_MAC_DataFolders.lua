-- WinterHome Core: Initialize only the 2 B42 engine-required external PNG media folders
-- under Zomboid/Lua/ (activity/ and notices/). All 21 legacy MewrenActivityCenter/ folders are retired.
if isClient and isClient() then return end

local MEDIA_DIRS = {
    "activity",
    "notices",
}

local function ensureDir(rel)
    if type(getFileWriter) ~= "function" then return end
    if type(listFilesInZomboidLuaDirectory) == "function" then
        local ok, entries = pcall(listFilesInZomboidLuaDirectory, rel)
        if ok and entries ~= nil then return end
    end
    local marker = rel .. "/.keep"
    local okW, writer = pcall(getFileWriter, marker, true, false)
    if okW and writer then
        pcall(function() writer:close() end)
    end
end

for _, dir in ipairs(MEDIA_DIRS) do
    ensureDir(dir)
end
