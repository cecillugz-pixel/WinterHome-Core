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

-- Keep raw UTF-8, but escape every JSON control code (including legacy keys).
local CTRL = {}
for i = 0, 31 do
    local c = string.char(i)
    local hex = string.format("%04x", i)
    CTRL[hex] = c
    ENCODE_ESCAPES[c] = ENCODE_ESCAPES[c] or ("\\u" .. hex)
end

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
                local mapped = DECODE_ESCAPES[esc]
                if esc == "u" then
                    mapped = CTRL[string.lower(string.sub(source, index + 2, index + 5))]
                    if not mapped then fail("use raw UTF-8 instead of unicode escape") end
                    index = index + 4
                end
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
            local position = 0
            while true do
                local key
                if isObj then
                    key = parseString()
                    skipWs()
                    if string.sub(source, index, index) ~= ":" then fail("expected colon") end
                    index = index + 1
                else
                    position = position + 1
                    key = position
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
        -- Avoid copying the entire remaining shard for every scalar.
        local rest = string.sub(source, index, index + 63)
        if string.sub(rest, 1, 4) == "null" then
            index = index + 4
            if nullAsFalse then return false end
            return nil
        end
        if string.sub(rest, 1, 4) == "true" then index = index + 4; return true end
        if string.sub(rest, 1, 5) == "false" then index = index + 5; return false end
        local token = string.match(rest, "^-?%d+%.?%d*[eE]?[+%-]?%d*")
        if token and #token == 64 then
            token = string.match(string.sub(source, index), "^-?%d+%.?%d*[eE]?[+%-]?%d*")
        end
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
    if not string.find(s, '[\\"%z\1-\31]') then
        return '"' .. s .. '"'
    end
    return '"' .. string.gsub(s, '[\\"%z\1-\31]', ENCODE_ESCAPES) .. '"'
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
    -- Ledger buckets use up to 100 slots. Bound null padding for sparse keys.
    return count == maxIdx or maxIdx <= 100, maxIdx
end

-- Dense-array iterative merge sort: Kahlua's recursive table.sort can exhaust
-- the Lua stack on large/adversarial historical maps. Keep the caller's ordering.
function J.sortInPlace(values, less)
    local n = #values
    if n < 2 then return end
    less = less or function(a, b) return a < b end
    local scratch = {}
    local source, target = values, scratch
    local width = 1
    while width < n do
        local first = 1
        while first <= n do
            local mid = math.min(first + width, n + 1)
            local last = math.min(first + 2 * width, n + 1)
            local left, right = first, mid
            for dest = first, last - 1 do
                if left < mid and (right >= last or not less(source[right], source[left])) then
                    target[dest] = source[left]
                    left = left + 1
                else
                    target[dest] = source[right]
                    right = right + 1
                end
            end
            first = last
        end
        source, target = target, source
        width = width * 2
    end
    if source ~= values then
        for i = 1, n do values[i] = source[i] end
    end
end

local function encodeInto(v, depth, buf, n)
    if depth > MAX_DEPTH then error("WH_Json: nesting too deep") end
    local t = type(v)
    if t == "nil" then
        n = n + 1; buf[n] = "null"
        return n
    elseif t == "string" then
        n = n + 1; buf[n] = quote(v)
        return n
    elseif t == "number" then
        if v ~= v or math.abs(v) == math.huge then error("WH_Json: invalid number") end
        local token = tostring(v)
        if tonumber(token) ~= v then
            token = string.format("%.17g", v)
            if tonumber(token) ~= v then error("WH_Json: numeric precision loss") end
        end
        n = n + 1; buf[n] = token
        return n
    elseif t == "boolean" then
        n = n + 1; buf[n] = v and "true" or "false"
        return n
    elseif t ~= "table" then
        error("WH_Json: unsupported type " .. t)
    end

    local isArr, arrLen = isArrayTable(v)
    if isArr then
        n = n + 1; buf[n] = "["
        for i = 1, arrLen do
            if i > 1 then n = n + 1; buf[n] = "," end
            n = encodeInto(v[i], depth + 1, buf, n)
        end
        n = n + 1; buf[n] = "]"
        return n
    end

    n = n + 1; buf[n] = "{"
    local first = true
    for k, val in pairs(v) do
        if type(k) ~= "string" then error("WH_Json: object keys must be strings") end
        if not first then n = n + 1; buf[n] = "," end
        first = false
        n = n + 1; buf[n] = quote(k)
        n = n + 1; buf[n] = ":"
        n = encodeInto(val, depth + 1, buf, n)
    end
    n = n + 1; buf[n] = "}"
    return n
end

function J.encode(value)
    local buf = {}
    local n = encodeInto(value, 0, buf, 0)
    return table.concat(buf, "", 1, n)
end

return J
