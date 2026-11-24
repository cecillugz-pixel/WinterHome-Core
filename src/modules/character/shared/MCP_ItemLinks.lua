local L = {MODULE = "WinterHomeItemLinks", MAX_LINKS = 4, TTL = 600}
L.channels = {world = "general", nearby = "say", private = "whisper"}

-- A suffix survives the vanilla chat pipeline without adding visible text to
-- speech bubbles, Discord or old chat clients. It carries only a correlation ID.
local separator = "⁣"
local digits = "0123456789abcdef"
local selectors = {
    "︀", "︁", "︂", "︃", "︄", "︅", "︆", "︇",
    "︈", "︉", "︊", "︋", "︌", "︍", "︎", "️",
}
local encoded, decoded = {}, {}
for i, selector in ipairs(selectors) do
    local digit = digits:sub(i, i)
    encoded[digit], decoded[selector] = selector, digit
end
local width = #selectors[1]
L.wireLength = 32 * width + 2 * #separator

function L.validToken(token)
    return type(token) == "string" and #token == 32 and token:match("^[0-9a-f]+$") ~= nil
end

function L.suffix(token)
    return separator .. token:gsub(".", encoded) .. separator
end

function L.splitWire(text)
    if #text <= L.wireLength or text:sub(-#separator) ~= separator then return text end
    local first = #text - L.wireLength + 1
    if text:sub(first, first + #separator - 1) ~= separator then return text end
    local token = {}
    for i = first + #separator, #text - #separator, width do
        local digit = decoded[text:sub(i, i + width - 1)]
        if not digit then return text end
        token[#token + 1] = digit
    end
    return text:sub(1, first - 1), table.concat(token)
end

function L.trim(text)
    return text:match("^%s*(.-)%s*$")
end

function L.splitDraft(mode, text)
    if mode ~= "private" then return text, "" end
    local prefix, user, body = text:match("^((%S+)%s+)(.*)$")
    if not prefix then return nil end
    -- MMORPGChat supports a single-word recipient. Vanilla also strips quotes.
    return body, prefix, (user:gsub('"', ""))
end

function L.brackets(text)
    local spans, pos = {}, 1
    while pos <= #text do
        local first, last = text:find("%[[^%[%]\r\n]+%]", pos)
        if not first then break end
        spans[#spans + 1] = {first = first, last = last}
        pos = last + 1
    end
    return spans
end

-- HandWeapon.save already includes damage, range, detachable parts, ammo count,
-- chamber and clip presence. Only capture runtime properties omitted by save
-- that the existing weapon Tooltip reads; script defaults cannot replace them.
local weaponFields = {
    {"getCriticalChance", "setCriticalChance"},
    {"getCriticalDamageMultiplier", "setCriticalDamageMultiplier"},
    {"getSoundRadius", "setSoundRadius"},
    {"getProjectileCount", "setProjectileCount"},
    {"getMaxAmmo", "setMaxAmmo"},
    {"getMagazineType", "setMagazineType"},
}

function L.weaponState(item)
    if not item:IsWeapon() or not item:isRanged() then return nil end
    local state = {}
    for i, field in ipairs(weaponFields) do state[i] = item[field[1]](item) end
    state.ammo = tostring(item:getAmmoType() or "")
    return state
end

function L.restoreWeaponState(item, state)
    if not state then return not (item:IsWeapon() and item:isRanged()) end
    if not item:IsWeapon() or not item:isRanged() then return false end
    -- AmmoType is a registry object, so resolve the sender's registered ID.
    if type(state.ammo) ~= "string" then return false end
    if tostring(item:getAmmoType() or "") ~= state.ammo then
        local ammo
        if state.ammo ~= "" then
            ammo = AmmoType.get(ResourceLocation.of(state.ammo))
            if not ammo or tostring(ammo) ~= state.ammo then return false end
        end
        item:setAmmoType(ammo)
    end
    for i, field in ipairs(weaponFields) do
        if i < #weaponFields and type(state[i]) ~= "number" then return false end
        item[field[2]](item, state[i])
    end
    return true
end

return L
