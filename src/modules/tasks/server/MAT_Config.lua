-- Shared file I/O utility retained for Core configs (Mainline, WinterHome, ConfigDefaults).
-- P0-6: Removed retired daily-task MAT_Draw dependency and daily pool loader/scanner.
MAT_Config = MAT_Config or {}
local F = MAT_Config
local MAX_FILE_SIZE = 1048576

function F.read(path, resource, live)
    if not resource and F.snapshot and not live then return F.snapshot[path] or nil end
    local reader
    local ok, result = pcall(function()
        reader = resource and getModFileReader("Mewren_ActivityCenter", path, false) or getFileReader(path, false)
        if not reader then return nil end
        local lines, size = {}, 0
        while true do
            local line = reader:readLine()
            if line == nil then break end
            size = size + #line + 1
            if size > MAX_FILE_SIZE then error("file too large: " .. path) end
            lines[#lines + 1] = line
        end
        return table.concat(lines, "\n")
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then error(result) end
    return result
end

function F.write(path, text)
    if #text + 1 > MAX_FILE_SIZE then error("file too large: " .. path) end
    local w
    local ok, err = pcall(function()
        w = getFileWriter(path, true, false)
        if not w then error("writer unavailable: " .. path) end
        w:write(text)
        w:close()
        w = nil
        if F.read(path, false, true) ~= text then error("write verification failed: " .. path) end
    end)
    if w then pcall(function() w:close() end) end
    if not ok then error(err) end
end

-- Retired daily-task pool stubs (kept as safe no-ops for backwards compatibility).
function F.load() return nil end
function F.scan() return false end

return F
