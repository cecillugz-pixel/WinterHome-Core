MewrenCharacterPanel = MewrenCharacterPanel or {}
local MCP = MewrenCharacterPanel
MCP.MOD_ID = "Mewren_CharacterPanel"
MCP.VERSION = "0.8.57"
MCP._warnings = MCP._warnings or {}

function MCP.safe(fn, fallback)
    local ok, value = pcall(fn)
    if ok and value ~= nil then return value end
    return fallback
end

function MCP.warnOnce(key, message)
    if MCP._warnings[key] then return end
    MCP._warnings[key] = true
    print("[MewrenCharacterPanel " .. MCP.VERSION .. "] " .. tostring(message))
end

function MCP.text(key, fallback, ...)
    local id = "UI_MCP_" .. key
    local value = getText and getText(id, ...)
    if value and value ~= id then return value end
    return fallback or key
end

function MCP.now()
    if getTimestampMs then return getTimestampMs() end
    if getTimestamp then return getTimestamp() * 1000 end
    return os.clock() * 1000
end

-- Game strings use UTF-16 code units; offline tooling may use UTF-8 bytes.
-- Return complete code points in both runtimes, including surrogate pairs.
function MCP.nextCharacter(text,index)
    local first=text:byte(index)
    if not first then return nil,index end
    local length=1
    if first>=55296 and first<=56319 then
        local second=text:byte(index+1)
        if second and second>=56320 and second<=57343 then length=2 end
    elseif first>=194 and first<=244 then
        local candidate=first<224 and 2 or (first<240 and 3 or 4)
        local valid=true
        for i=1,candidate-1 do
            local value=text:byte(index+i)
            if not value or value<128 or value>191 then valid=false;break end
        end
        if valid then length=candidate end
    end
    return text:sub(index,index+length-1),index+length
end

function MCP.fit(value, width)
    local s = tostring(value or "")
    local tm = getTextManager()
    if tm:MeasureStringX(UIFont.Small, s) <= width then return s end
    local used, index = "", 1
    local room = math.max(0, width - tm:MeasureStringX(UIFont.Small, "..."))
    while index <= #s do
        local part,nextIndex=MCP.nextCharacter(s,index)
        if tm:MeasureStringX(UIFont.Small, used .. part) > room then break end
        used, index = used .. part, nextIndex
    end
    return used .. "..."
end

return MCP
