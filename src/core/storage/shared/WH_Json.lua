-- WinterHome Core: single Kahlua-safe JSON codec.
-- Strictly avoids unsupported Kahlua APIs (no next(), no os.clock(), no dynamic code execution).
WH_Json = WH_Json or {}
local J = WH_Json

local MAX_DEPTH = 16

local DECODE_ESCAPES = {
    ['"'] = '"',
    ["\\"] = "\\",
    ["/"] = "/",
    b = string.char(8),
    f = string.char(12),
    n = "\n",
    r = "\r",
    t = "\t",
}

local ENCODE_ESCAPES = {
    ["\\"] = "\\\\",
    ['"'] = '\\"',
    ["\r"] = "\\r",
    ["\n"] = "\\n",
    ["\t"] = "\\t",
}

function J.decode(source, nullAsFalse)
    if type(source) ~= "string" then error("WH_Json: input must be string") end
    local index, length = 1, string.len(source)

    local function fail(msg)
        error("WH_Json pos " .. tostring(index) .. ": " .. msg)
    end

    local function skipWs()
        while index <= length do
            local c = string.sub(source, index, index)
            if c ~= " " and c ~= "\n" and c ~= "\r" and c ~= "\t" then return end
            index = index + 1
        end
    end

    local function parseString()
        if string.sub(source, index, index) ~= '"' then fail("expected string") end
        index = index + 1
        local parts, start = {}, index
        while index <= length do
            local c = string.sub(source, index, index)
            if c == '"' then
                parts[#parts + 1] = string.sub(source, start, index - 1)
                index = index + 1
                return table.concat(parts)
            elseif c == "\\" then
                parts[#parts + 1] = string.sub(source, start, index - 1)
                local esc = string.sub(source, index + 1, index + 1)
                if esc == "u" then fail("use raw UTF-8 instead of unicode escape") end
                local mapped = DECODE_ESCAPES[esc]
                if not mapped then fail("invalid escape") end
                parts[#parts + 1] = mapped
                index = index + 2
                start = index
            else
                if c == "\n" or c == "\r" or c == "\t" then
                    fail("raw control character in string")
                end
                index = index + 1
            end
        end
        fail("unterminated string")
    end

    local parseValue
    parseValue = function(depth)
        if depth > MAX_DEPTH then fail("nesting too deep") end
        skipWs()
        local c = string.sub(source, index, index)
        if c == '"' then return parseString() end
        if c == "{" or c == "[" then
            local isObj = (c == "{")
            local closeChar = isObj and "}" or "]"
            local out = {}
            index = index + 1
            skipWs()
            if string.sub(source, index, index) == closeChar then
                index = index + 1
                return out
            end
            while true do
                local key
                if isObj then
                    key = parseString()
                    skipWs()
                    if string.sub(source, index, index) ~= ":" then fail("expected colon") end
                    index = index + 1
                else
                    key = #out + 1
                end
                out[key] = parseValue(depth + 1)
                skipWs()
                local sep = string.sub(source, index, index)
                if sep == closeChar then
                    index = index + 1
                    return out
                end
                if sep ~= "," then fail("expected comma or closing bracket") end
                index = index + 1
                skipWs()
            end
        end
        local rest = string.sub(source, index)
        if string.sub(rest, 1, 4) == "null" then
            index = index + 4
            if nullAsFalse then return false end
            return nil
        end
        if string.sub(rest, 1, 4) == "true" then index = index + 4; return true end
        if string.sub(rest, 1, 5) == "false" then index = index + 5; return false end
        local token = string.match(rest, "^-?%d+%.?%d*[eE]?[+%-]?%d*")
        if token and token ~= "" then
            local num = tonumber(token)
            if num then
                index = index + #token
                return num
            end
        end
        fail("expected value")
    end

    local val = parseValue(0)
    skipWs()
    if index <= length then fail("trailing characters") end
    return val
end

local function quote(s)
    return '"' .. string.gsub(s, '[\\"\r\n\t]', ENCODE_ESCAPES) .. '"'
end

local function isArrayTable(t)
    local count = 0
    local maxIdx = 0
    for k in pairs(t) do
        if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then
            return false, 0
        end
        count = count + 1
        if k > maxIdx then maxIdx = k end
    end
    if count == 0 then return false, 0 end
    return count == maxIdx, maxIdx
end

local function encodeInto(v, depth, buf)
    if depth > MAX_DEPTH then error("WH_Json: nesting too deep") end
    local t = type(v)
    if t == "nil" then
        buf[#buf + 1] = "null"
        return
    elseif t == "string" then
        buf[#buf + 1] = quote(v)
        return
    elseif t == "number" then
        if v ~= v or math.abs(v) == math.huge then error("WH_Json: invalid number") end
        buf[#buf + 1] = tostring(v)
        return
    elseif t == "boolean" then
        buf[#buf + 1] = v and "true" or "false"
        return
    elseif t ~= "table" then
        error("WH_Json: unsupported type " .. t)
    end

    local isArr, arrLen = isArrayTable(v)
    if isArr then
        buf[#buf + 1] = "["
        for i = 1, arrLen do
            if i > 1 then buf[#buf + 1] = "," end
            encodeInto(v[i], depth + 1, buf)
        end
        buf[#buf + 1] = "]"
        return
    end

    local keys = {}
    for k in pairs(v) do
        if type(k) ~= "string" then error("WH_Json: object keys must be strings") end
        keys[#keys + 1] = k
    end
    table.sort(keys)
    buf[#buf + 1] = "{"
    for i = 1, #keys do
        if i > 1 then buf[#buf + 1] = "," end
        local k = keys[i]
        buf[#buf + 1] = quote(k)
        buf[#buf + 1] = ":"
        encodeInto(v[k], depth + 1, buf)
    end
    buf[#buf + 1] = "}"
end

function J.encode(value)
    local buf = {}
    encodeInto(value, 0, buf)
    return table.concat(buf)
end

return J
