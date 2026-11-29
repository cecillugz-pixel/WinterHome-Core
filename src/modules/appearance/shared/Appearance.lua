-- WinterHome Appearance Design Center: shared data contract, dynamic catalog,
-- diff-based pricing, validation, and isolated preview applier.
-- Kahlua-safe (no global next, no os.date).
local M = {
    MODULE = "WinterHomeAppearance",
    SERVICE = "appearance.design",
    VIEW = "appearance.design",
    ACTION = "appearance_design",
    MAX_PRICE = 1000000,
    MIN_SKIN_INDEX = 0,
    MAX_SKIN_INDEX = 4,
    MIN_VOICE_PITCH = -1.0,
    MAX_VOICE_PITCH = 1.0,
    HARD_MIN_VOICE_PITCH = -100.0,
    HARD_MAX_VOICE_PITCH = 100.0,
}

M.STUBBLE_ITEMS = {
    maleHair = "Base.M_Hair_Stubble",
    femaleHair = "Base.F_Hair_Stubble",
    maleBeard = "Base.M_Beard_Stubble",
}

-- Ordered fields supported on live B42.22.2 multiplayer characters.
-- Gender is intentionally excluded (bytecode-verified: IsoGameCharacter.setFemale
-- does not rebuild live skeletons/worn meshes and is absent from HumanVisualPacket).
M.fields = {
    "hairModel",
    "hairColor",
    "beardModel",
    "beardColor",
    "skinIndex",
    "bodyHair",
    "hairStubble",
    "beardStubble",
    "voiceStyle",
    "voicePitch",
}

M.allowed = {}
for _, k in ipairs(M.fields) do
    M.allowed[k] = true
end

M.maleOnly = {
    beardModel = true,
    beardColor = true,
    bodyHair = true,
    beardStubble = true,
}

-- Vanilla CharacterCreationMain 5 standard skin tone preview swatches (index 0..4).
M.SKIN_SWATCHES = {
    [0] = { r = 0.99, g = 0.87, b = 0.77 },
    [1] = { r = 0.91, g = 0.74, b = 0.59 },
    [2] = { r = 0.78, g = 0.58, b = 0.43 },
    [3] = { r = 0.57, g = 0.39, b = 0.27 },
    [4] = { r = 0.36, g = 0.23, b = 0.16 },
}

local function finite(n, lo, hi)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge and n >= lo and n <= hi
end

local function integer(n, lo, hi)
    return finite(n, lo, hi) and n == math.floor(n)
end

local function channel(n)
    return math.floor(n * 255 + 0.5)
end

local function roundPitch(n)
    return math.floor(n * 100 + 0.5) / 100
end

-- Returns true if `name` is empty or matches vanilla PopTemplateManager skin texture names
-- (e.g. "MaleBody01", "MaleBody01a", "FemaleBody03"). Used to distinguish genuine third-party
-- custom skinTextureName overrides from computed vanilla names returned by getSkinTexture().
function M.isStandardSkinTexture(name)
    if type(name) ~= "string" or name == "" then return true end
    return name:match("^MaleBody%d%da?$") ~= nil or name:match("^FemaleBody%d%d$") ~= nil
end

function M.color(c)
    if type(c) ~= "table" then return nil end
    for k in pairs(c) do
        if k ~= "r" and k ~= "g" and k ~= "b" then return nil end
    end
    if not finite(c.r, 0, 1) or not finite(c.g, 0, 1) or not finite(c.b, 0, 1) then return nil end
    return { r = channel(c.r) / 255, g = channel(c.g) / 255, b = channel(c.b) / 255 }
end

function M.rgb(c)
    if not c then return { r = 0, g = 0, b = 0 } end
    return M.color({ r = c:getRedFloat(), g = c:getGreenFloat(), b = c:getBlueFloat() })
end

function M.voiceStyle(v)
    if type(v) ~= "table" then return nil end
    for k in pairs(v) do
        if k ~= "prefix" and k ~= "type" then return nil end
    end
    if type(v.prefix) ~= "string" or #v.prefix == 0 or #v.prefix > 80 then return nil end
    if not integer(v.type, 0, 3) then return nil end
    return { prefix = v.prefix, type = v.type }
end

function M.pitch(v)
    if not finite(v, M.HARD_MIN_VOICE_PITCH, M.HARD_MAX_VOICE_PITCH) then return nil end
    return roundPitch(v)
end

function M.same(a, b)
    if type(a) == "table" and type(b) == "table" then
        if a.r ~= nil or b.r ~= nil then
            return a.r == b.r and a.g == b.g and a.b == b.b
        end
        if a.prefix ~= nil or b.prefix ~= nil then
            return a.prefix == b.prefix and a.type == b.type
        end
    end
    return a == b
end

function M.copy(a)
    if type(a) ~= "table" then return nil end
    local out = { female = a.female == true }
    for _, k in ipairs(M.fields) do
        local v = a[k]
        if k == "hairColor" or k == "beardColor" then
            out[k] = M.color(v)
        elseif k == "voiceStyle" then
            out[k] = M.voiceStyle(v)
        else
            out[k] = v
        end
    end
    return out
end

function M.equal(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or a.female ~= b.female then return false end
    for _, k in ipairs(M.fields) do
        if not M.same(a[k], b[k]) then return false end
    end
    return true
end

function M.hasChanges(changes)
    if type(changes) ~= "table" then return false end
    for _ in pairs(changes) do
        return true
    end
    return false
end

local function catalogStrings(list)
    local out, seen = {}, {}
    if not list then return out end
    for i = 0, list:size() - 1 do
        local s = list:get(i)
        if type(s) == "string" and not seen[s] then
            seen[s] = true
            out[#out + 1] = s
        end
    end
    return out
end

local function voiceMatchesGender(style, female)
    if not style then return false end
    local prefix = tostring(style:getPrefix() or "")
    local lower = string.lower(prefix)
    if female then
        if string.find(lower, "female", 1, true) then return true end
        if string.find(lower, "male", 1, true) then return false end
        return style:getBodyTypeDefault() == 1
    else
        if string.find(lower, "female", 1, true) then return false end
        if string.find(lower, "male", 1, true) then return true end
        return style:getBodyTypeDefault() ~= 1
    end
end

function M.voiceCatalog(female)
    local out, seen = {}, {}
    if not getAllVoiceStyles then return out end
    local ok, styles = pcall(getAllVoiceStyles)
    if not ok or not styles then return out end
    for i = 0, styles:size() - 1 do
        local style = styles:get(i)
        if style and voiceMatchesGender(style, female) then
            local prefix = style:getPrefix()
            local vtype = style:getVoiceType()
            local name = style.getName and style:getName() or (tostring(prefix) .. "_" .. tostring(vtype))
            local key = tostring(prefix) .. ":" .. tostring(vtype)
            if type(prefix) == "string" and prefix ~= "" and integer(vtype, 0, 3) and not seen[key] then
                seen[key] = true
                out[#out + 1] = {
                    name = tostring(name or key),
                    prefix = prefix,
                    type = vtype,
                }
            end
        end
    end
    return out
end

-- Dynamic catalog from currently loaded vanilla + third-party mod resources.
function M.catalog(female, desc)
    female = female == true
    local hair = getAllHairStyles and catalogStrings(getAllHairStyles(female)) or {}
    local beard = female and {} or (getAllBeardStyles and catalogStrings(getAllBeardStyles()) or {})
    if not female then
        local found = false
        for _, s in ipairs(beard) do
            if s == "" then found = true; break end
        end
        if not found then table.insert(beard, 1, "") end
    end

    local colors = {}
    if desc and desc.getCommonHairColor then
        local values = desc:getCommonHairColor()
        if values then
            for i = 0, values:size() - 1 do
                local c = M.rgb(values:get(i))
                if c then colors[#colors + 1] = c end
            end
        end
    end

    local skins = {}
    for idx = M.MIN_SKIN_INDEX, M.MAX_SKIN_INDEX do
        skins[#skins + 1] = idx
    end

    return {
        hairModel = hair,
        beardModel = beard,
        colors = colors,
        skinIndex = skins,
        voiceStyle = M.voiceCatalog(female),
    }
end

function M.hairStubbleItem(female)
    return female and M.STUBBLE_ITEMS.femaleHair or M.STUBBLE_ITEMS.maleHair
end

-- Read current live appearance from an IsoPlayer (read-only).
function M.read(player)
    local v = player:getHumanVisual()
    local desc = player:getDescriptor()
    local female = player:isFemale() == true
    local hairStubbleId = M.hairStubbleItem(female)
    local hasHairStubble = v.hasBodyVisualFromItemType and (v:hasBodyVisualFromItemType(hairStubbleId) == true) or false
    local hasBeardStubble = (not female) and v.hasBodyVisualFromItemType
        and (v:hasBodyVisualFromItemType(M.STUBBLE_ITEMS.maleBeard) == true) or false

    local skinIdx = v.getSkinTextureIndex and v:getSkinTextureIndex() or 0
    if type(skinIdx) ~= "number" then skinIdx = 0 end
    local bodyHair = (not female) and (v.getBodyHairIndex and v:getBodyHairIndex() or -1) or -1
    if bodyHair >= 0 then bodyHair = 0 else bodyHair = -1 end

    local voicePrefix = desc and desc.getVoicePrefix and desc:getVoicePrefix() or (female and "VoiceFemale" or "VoiceMale")
    local voiceType = desc and desc.getVoiceType and desc:getVoiceType() or 0
    local voicePitch = desc and desc.getVoicePitch and desc:getVoicePitch() or 0
    voicePitch = M.pitch(voicePitch) or 0

    return {
        female = female,
        hairModel = v:getHairModel() or "",
        hairColor = M.rgb(v:getHairColor()),
        beardModel = female and "" or (v:getBeardModel() or ""),
        beardColor = M.rgb(v:getBeardColor()),
        skinIndex = skinIdx,
        bodyHair = bodyHair,
        hairStubble = hasHairStubble,
        beardStubble = hasBeardStubble,
        voiceStyle = { prefix = tostring(voicePrefix), type = math.floor(tonumber(voiceType) or 0) },
        voicePitch = voicePitch,
    }
end

local function member(list, val)
    for _, item in ipairs(list or {}) do
        if M.same(item, val) then return true end
    end
    return false
end

local function memberVoice(list, val)
    for _, item in ipairs(list or {}) do
        if item.prefix == val.prefix and item.type == val.type then return true end
    end
    return false
end

-- Strict server-authoritative diff & pricing calculation.
-- Only actual differences between `base` and `raw` are validated and priced.
-- Unknown keys, out-of-catalog items, cross-sex fields, and invalid prices fail closed.
function M.quote(base, raw, catalog, prices)
    if type(base) ~= "table" or type(raw) ~= "table" or type(catalog) ~= "table" or type(prices) ~= "table" then
        return nil, "invalid"
    end
    local target = M.copy(base)
    if not target then return nil, "invalid" end
    local changes = {}
    local total = 0

    for k, val in pairs(raw) do
        if not M.allowed[k] then
            return nil, "invalid_field"
        end
        local normalized = val
        if k == "hairColor" or k == "beardColor" then
            normalized = M.color(val)
            if not normalized then return nil, "invalid_color" end
        elseif k == "hairModel" or k == "beardModel" then
            if type(val) ~= "string" or #val > 160 then return nil, "invalid_style" end
        elseif k == "skinIndex" then
            if not integer(val, M.MIN_SKIN_INDEX, M.MAX_SKIN_INDEX) then return nil, "invalid_skin" end
        elseif k == "bodyHair" then
            if val ~= -1 and val ~= 0 then return nil, "invalid_body_hair" end
        elseif k == "hairStubble" or k == "beardStubble" then
            if type(val) ~= "boolean" then return nil, "invalid_stubble" end
        elseif k == "voiceStyle" then
            normalized = M.voiceStyle(val)
            if not normalized then return nil, "invalid_voice" end
        elseif k == "voicePitch" then
            if not finite(val, M.MIN_VOICE_PITCH, M.MAX_VOICE_PITCH) then return nil, "invalid_pitch" end
            normalized = roundPitch(val)
        end

        if not M.same(normalized, base[k]) then
            if base.female and M.maleOnly[k] then
                return nil, "unavailable"
            end
            if k == "hairColor" or k == "beardColor" then
                if not member(catalog.colors, normalized) then return nil, "unavailable" end
            elseif k == "hairModel" or k == "beardModel" then
                if not member(catalog[k], normalized) then return nil, "unavailable" end
            elseif k == "skinIndex" then
                if not member(catalog.skinIndex, normalized) then return nil, "unavailable" end
            elseif k == "voiceStyle" then
                if not memberVoice(catalog.voiceStyle, normalized) then return nil, "unavailable" end
            end

            local cost = prices[k]
            if not finite(cost, 0, M.MAX_PRICE) or cost ~= math.floor(cost) then
                return nil, "invalid_price"
            end
            target[k] = normalized
            changes[k] = cost
            total = total + cost
        end
    end

    if target.beardModel == "" and changes.beardColor ~= nil then
        return nil, "no_beard"
    end

    return { target = target, changes = changes, total = total }
end

function M.delta(base, target)
    local d = {}
    for _, k in ipairs(M.fields) do
        if not M.same(base[k], target[k]) then
            d[k] = target[k]
        end
    end
    return d
end

-- Preview ONLY: mutates a detached preview SurvivorDesc, NEVER the live player.
-- `customSkinTextureName` should be non-nil ONLY when the player uses a genuine
-- third-party non-standard skin texture (never a computed vanilla "MaleBody01" name).
function M.preview(desc, target, base, customSkinTextureName)
    local v = desc:getHumanVisual()
    v:setHairModel(target.hairModel)
    v:setBeardModel(target.female and "" or target.beardModel)
    v:setHairColor(ImmutableColor.new(target.hairColor.r, target.hairColor.g, target.hairColor.b, 1))
    v:setBeardColor(ImmutableColor.new(target.beardColor.r, target.beardColor.g, target.beardColor.b, 1))

    local skinChanged = (not base) or target.skinIndex ~= base.skinIndex

    if not skinChanged and type(customSkinTextureName) == "string" and customSkinTextureName ~= "" then
        -- Preserve genuine third-party custom skin when user did not change skin tone.
        if v.setSkinTextureName then v:setSkinTextureName(customSkinTextureName) end
        if v.setSkinTextureIndex then v:setSkinTextureIndex(target.skinIndex) end
    else
        -- Standard vanilla skin (customSkinTextureName == nil) or explicit skin tone change:
        -- clear skinTextureName so skinIndex and male bodyHair ("a" suffix) resolve natively.
        if v.setSkinTextureName then v:setSkinTextureName(nil) end
        if v.setSkinTextureIndex then v:setSkinTextureIndex(target.skinIndex) end
    end

    if not target.female and v.setBodyHairIndex then
        v:setBodyHairIndex(target.bodyHair == 0 and 0 or -1)
    end

    if v.removeBodyVisualFromItemType and v.addBodyVisualFromItemType then
        local hairStubbleId = M.hairStubbleItem(target.female)
        v:removeBodyVisualFromItemType(hairStubbleId)
        if target.hairStubble then
            v:addBodyVisualFromItemType(hairStubbleId)
        end
        if not target.female then
            v:removeBodyVisualFromItemType(M.STUBBLE_ITEMS.maleBeard)
            if target.beardStubble then
                v:addBodyVisualFromItemType(M.STUBBLE_ITEMS.maleBeard)
            end
        end
    end
end

return M
