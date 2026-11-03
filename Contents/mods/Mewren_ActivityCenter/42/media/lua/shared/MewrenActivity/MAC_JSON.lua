-- Small data-only JSON parser for the administrator's UTF-8 config file.
-- No dynamic code execution, filesystem paths or third-party libraries.
MAC_JSON = MAC_JSON or {}

function MAC_JSON.decode(source, nullAsFalse)
    if type(source) ~= "string" then error("JSON input must be text") end
    local index, length = 1, string.len(source)
    local function fail(message)
        error("JSON character " .. tostring(index) .. ": " .. message)
    end
    local function whitespace()
        while index <= length do
            local c = string.sub(source, index, index)
            if c ~= " " and c ~= "\n" and c ~= "\r" and c ~= "\t" then return end
            index = index + 1
        end
    end
    local function quoted()
        if string.sub(source, index, index) ~= '"' then fail("expected string") end
        index = index + 1
        local parts, start = {}, index
        while index <= length do
            local c = string.sub(source, index, index)
            if c == '"' then
                parts[#parts + 1] = string.sub(source, start, index - 1)
                index = index + 1
                return table.concat(parts)
            end
            if c == "\\" then
                parts[#parts + 1] = string.sub(source, start, index - 1)
                local escape = string.sub(source, index + 1, index + 1)
                local escaped = {
                    ['"'] = '"', ["\\"] = "\\", ["/"] = "/",
                    b = string.char(8), f = string.char(12),
                    n = "\n", r = "\r", t = "\t",
                }
                if escape == "u" then fail("use raw UTF-8 text, not Unicode escapes") end
                if not escaped[escape] then fail("invalid string escape") end
                parts[#parts + 1] = escaped[escape]
                index = index + 2
                start = index
            else
                -- Kahlua's string.byte truncates non-ASCII code units to one byte.
                -- Checking byte < 32 would reject valid Chinese characters.
                if c == "\n" or c == "\r" or c == "\t" then
                    fail("raw newline in string")
                end
                index = index + 1
            end
        end
        fail("unterminated string")
    end
    local parseValue
    parseValue = function(depth)
        if depth > 12 then fail("nesting too deep") end
        whitespace()
        local c = string.sub(source, index, index)
        if c == '"' then return quoted() end
        if c == "{" or c == "[" then
            local object = c == "{"
            local close = object and "}" or "]"
            local result = {}
            index = index + 1
            whitespace()
            if string.sub(source, index, index) == close then
                index = index + 1
                return result
            end
            while true do
                local key
                if object then
                    key = quoted()
                    whitespace()
                    if string.sub(source, index, index) ~= ":" then fail("expected colon") end
                    index = index + 1
                else
                    key = #result + 1
                end
                if result[key] ~= nil then fail("duplicate key") end
                result[key] = parseValue(depth + 1)
                whitespace()
                local separator = string.sub(source, index, index)
                if separator == close then
                    index = index + 1
                    return result
                end
                if separator ~= "," then fail("expected comma or closing bracket") end
                index = index + 1
                whitespace()
            end
        end
        local rest = string.sub(source, index)
        if nullAsFalse and string.sub(rest,1,4)=="null" then index=index+4;return false end
        if string.sub(rest, 1, 4) == "true" then index = index + 4; return true end
        if string.sub(rest, 1, 5) == "false" then index = index + 5; return false end
        local token = string.match(rest, "^-?%d+%.?%d*[eE]?[+%-]?%d*")
        if token and token ~= "" then
            local number = tonumber(token)
            if number then index = index + #token; return number end
        end
        fail("expected value")
    end
    local value = parseValue(0)
    whitespace()
    if index <= length then fail("unexpected text after JSON") end
    return value
end

function MAC_JSON.encode(value)
    local function quote(s)
        return '"'..s:gsub('\\','\\\\'):gsub('"','\\"'):gsub("\r","\\r"):gsub("\n","\\n"):gsub("\t","\\t")..'"'
    end
    local function encode(v,depth)
        if depth>12 then error("JSON nesting too deep") end
        local t=type(v)
        if t=="string" then return quote(v) end
        if t=="number" and v==v and math.abs(v)<1e100 then return tostring(v) end
        if t=="boolean" then return v and "true" or "false" end
        if t~="table" then error("unsupported JSON value: "..t) end
        local out={}
        if #v>0 then
            for i=1,#v do out[#out+1]=encode(v[i],depth+1) end
            return "["..table.concat(out,",").."]"
        end
        local keys={};for k in pairs(v) do if type(k)~="string" then error("JSON key") end;keys[#keys+1]=k end
        table.sort(keys)
        for _,k in ipairs(keys) do out[#out+1]=quote(k)..":"..encode(v[k],depth+1) end
        return "{"..table.concat(out,",").."}"
    end
    return encode(value,0)
end
return MAC_JSON
