-- WinterHome title rendering (B42 world-render / native name-coordinate edition).
-- The previous setTagPrefix/setShowTag implementation used a FACTION-tag field,
-- not the admin role's visible "admin" nameplate.  Do not mutate a player's
-- tag prefix, display name, access level, faction, or their tag colour here.
--
-- Display data still comes from WH_Display / WH_HonorClient, unchanged.
-- Render in the WORLD frame (OnPostRender), not UI redraw (OnPreUIDraw).
-- B42 native username is rendered in the game-world character render path;
-- UI callbacks can sample a differently-interpolated camera during pan/zoom.
-- Use the engine name-coordinate helper and the same 128px model-head lift
-- used by the original working head-placement expression, passed in its
-- visual offset argument so the engine owns zoom conversion.
-- This remains a Lua-overlay experiment, not a hook into the Java nametag's
-- internal render queue. It needs an actual B42.21.x camera-pan validation.
if isServer() and not isClient() then return end

local Honor = require 'WinterHome/WH_HonorClient'
-- Compact symbols to distinguish the three independent leaderboard families.
-- Uses ordinary font glyphs rather than additional icon textures.
local prefixForBoard = {kills = '▲', survival = '★', guild = '◆'}
local BG_PAD_X = 3
local BG_PAD_TOP = 2
local BG_PAD_BOTTOM = 1
local bgProbeFailed = false
local records = {}
local lastPacket = nil
local lastStatus = nil
local nativeCoord = nil
local nativeCoordDisabled = false
local coordProbeFailed = false
local objectProbeFailed = false
local drawProbeFailed = false
local firstDrawLogged = false

local function status(code)
    -- Only on transitions. In particular, never spam per-player or per-frame.
    if code ~= lastStatus then
        lastStatus = code
        print('[WinterHomeTitle] ' .. code)
    end
end

local function reset()
    records = {}
    lastPacket = nil
    lastStatus = nil
    nativeCoord = nil
    nativeCoordDisabled = false
    coordProbeFailed = false
    objectProbeFailed = false
    drawProbeFailed = false
    firstDrawLogged = false
    bgProbeFailed = false
end

local function cleanLabel(t)
    local label = t.name or (t.labelKey and getText(t.labelKey))
    if label == nil then return nil end
    label = tostring(label):gsub('[%c]', ' ')
    if label == '' then return nil end
    -- 0.9.12 display snapshots may omit the explicit board field. Recover
    -- it from the stable translated label key to avoid silently losing icons.
    local board = t.board
    if not board and type(t.labelKey) == 'string' then
        board = t.labelKey:match('IGUI_WH_title_(%a+)%d+$')
    end
    return (prefixForBoard[board] or '★') .. ' ' .. label
end

local function makeTextObject(label, color)
    if not TextDrawObject or not TextDrawObject.new then
        if not objectProbeFailed then
            objectProbeFailed = true
            print('[WinterHomeTitle] Native TextDrawObject unavailable; using TextManager fallback')
        end
        return nil
    end
    local ok, obj = pcall(function()
        local o = TextDrawObject.new()
        o:setDefaultFont(UIFont.Small)
        o:setDefaultColors(color.r, color.g, color.b, 1)
        o:setOutlineColors(0, 0, 0, 0.94)
        -- Explicitly center the entire line on the native username anchor.
        -- We draw our own symmetric rectangle instead of the built-in box.
        o:setHorizontalAlign('center')
        o:setDrawBackground(false)
        o:ReadString(label)
        return o
    end)
    if ok then return obj end
    if not objectProbeFailed then
        objectProbeFailed = true
        print('[WinterHomeTitle] Native text creation failed; using TextManager fallback: ' .. tostring(obj))
    end
    return nil
end

local function rebuild()
    local packet = Honor.displays
    if packet == lastPacket then return end
    lastPacket = packet
    local previous = records
    records = {}
    if type(packet) ~= 'table' or type(packet.entries) ~= 'table' then
        status('WAIT_DISPLAY_PACKET')
        return
    end
    for id, e in pairs(packet.entries) do
        local t = e and e.lines and e.lines[1]
        if t and type(t.expiresAt) == 'number' then
            local label = cleanLabel(t)
            if label then
                local c = t.color or {}
                local color = {
                    r = type(c.r) == 'number' and c.r or 0.88,
                    g = type(c.g) == 'number' and c.g or 0.74,
                    b = type(c.b) == 'number' and c.b or 0.46,
                }
                local key = label .. ':' .. tostring(color.r) .. ':' .. tostring(color.g) .. ':' .. tostring(color.b)
                local old = previous[tostring(id)]
                local rec = old and old.key == key and old or {
                    label = label, key = key, color = color,
                    text = makeTextObject(label, color),
                }
                rec.expiresAt = t.expiresAt
                records[tostring(id)] = rec
            end
        end
    end
    local selfPlayer = getSpecificPlayer(0)
    local selfID = selfPlayer and selfPlayer.getOnlineID and tostring(selfPlayer:getOnlineID())
    if selfID and records[selfID] then
        status('OWN_EQUIPPED_TITLE_IN_DISPLAY_PACKET')
    elseif Honor.honor and Honor.honor.titles then
        local owned = false
        for _, t in pairs(Honor.honor.titles) do
            if t and t.claimed and not t.revoked then owned = true; break end
        end
        if owned then
            status('TITLE_CLAIMED_BUT_NOT_IN_DISPLAY_PACKET_CHECK_EQUIPPED_SLOT')
        else
            status('NO_EQUIPPED_TITLE_IN_DISPLAY_PACKET')
        end
    else
        status('NO_EQUIPPED_TITLE_IN_DISPLAY_PACKET')
    end
end

local function visible(viewer, target)
    if target:isDead() then return false end
    if target == viewer then return true end
    if (target.isInvisible and target:isInvisible()) or
        (target.isDisguised and target:isDisguised()) then return false end
    local dx, dy = target:getX() - viewer:getX(), target:getY() - viewer:getY()
    if dx * dx + dy * dy > 400 or math.abs(target:getZ() - viewer:getZ()) > 1 then return false end
    local square = target:getCurrentSquare()
    if not square or not square.getCanSee or not square:getCanSee(0) then return false end
    return true
end

local function getNameAnchor(player, zoom)
    if not nativeCoord and not nativeCoordDisabled then
        if not (Vector2 and Vector2.new and IsoGameCharacter and IsoGameCharacter.getNameCoords) then
            if not coordProbeFailed then
                coordProbeFailed = true
                print('[WinterHomeTitle] B42 name-coordinate helper unavailable; native overlay disabled')
            end
            nativeCoordDisabled = true
        else
            local ok, coord = pcall(function() return Vector2.new() end)
            if ok then nativeCoord = coord else nativeCoordDisabled = true end
        end
    end
    if nativeCoord and IsoGameCharacter and IsoGameCharacter.getNameCoords then
        local ok, x, y = pcall(function()
            IsoGameCharacter.getNameCoords(
                player:getX(), player:getY(), player:getZ(),
                player.getOffsetX and player:getOffsetX() or 0,
                (player.getOffsetY and player:getOffsetY() or 0) + 128,
                zoom, nativeCoord)
            -- B42 restricts direct instance-field reflection; call getters.
            return nativeCoord:getX(), nativeCoord:getY()
        end)
        if ok and type(x) == 'number' and type(y) == 'number' then return x, y end
        if not coordProbeFailed then
            coordProbeFailed = true
            print('[WinterHomeTitle] Name-coordinate invocation failed; native overlay disabled: ' .. tostring(x))
        end
        -- Avoid repeated failing calls every frame on incompatible versions.
        nativeCoord = nil
        nativeCoordDisabled = true
    end
    -- Do not silently revive the known-jittering projection fallback. With
    -- an unsupported native signature, skip and emit one diagnostic instead.
    return nil, nil
end

-- Both the badge background and the text use exactly the same native
-- username center each world-render frame.  A single, symmetric rectangle
-- avoids TextDrawObject's asymmetric-looking internal background padding.
local function drawTitleBackground(centerX, topY, width, height)
    local renderer = SpriteRenderer and SpriteRenderer.instance
    if not renderer or not renderer.renderRect then
        if not bgProbeFailed then
            bgProbeFailed = true
            print('[WinterHomeTitle] SpriteRenderer.renderRect unavailable; title drawn without background')
        end
        return
    end
    local w = math.max(1, math.ceil(width))
    local h = math.max(1, math.ceil(height))
    local left = math.floor(centerX - (w + 2 * BG_PAD_X) / 2 + 0.5)
    local top = math.floor(topY - BG_PAD_TOP + 0.5)
    local ok, err = pcall(function()
        renderer:renderRect(left, top, w + 2 * BG_PAD_X,
            h + BG_PAD_TOP + BG_PAD_BOTTOM, 0, 0, 0, 0.62)
    end)
    if not ok and not bgProbeFailed then
        bgProbeFailed = true
        print('[WinterHomeTitle] Native background rectangle failed: ' .. tostring(err))
    end
end

local function drawOne(target, rec, zoom)
    local x, y = getNameAnchor(target, zoom)
    if not x or not y then return end
    local tm = getTextManager()
    local fontHeight = tm:getFontHeight(UIFont.Small)
    local nameHeight = target.getUserNameHeight and target:getUserNameHeight() or fontHeight
    local w = rec.text and rec.text:getWidth() or tm:MeasureStringX(UIFont.Small, rec.label)
    local h = rec.text and rec.text:getHeight() or fontHeight
    -- Keep the original, user-verified head lift and camera phase untouched.
    y = y - math.max(fontHeight, nameHeight) - h - 6
    -- Pixel-snap both layers to one shared center, avoiding half-pixel drift.
    x = math.floor(x + 0.5)
    y = math.floor(y + 0.5)
    drawTitleBackground(x, y, w, h)
    if rec.text then
        local ok, err = pcall(function()
            -- The previous x - getWidth()/2 caused the visible left shift:
            -- TextDrawObject has its own horizontal alignment setting.
            rec.text:Draw(x, y, true)
        end)
        if ok then
            if not firstDrawLogged then
                firstDrawLogged = true
                print('[WinterHomeTitle] DRAW_OK phase=OnPostRender center=nativeNameCoords bg=symmetric')
            end
            return
        end
        rec.text = nil
        if not drawProbeFailed then
            drawProbeFailed = true
            print('[WinterHomeTitle] Native text draw failed; using TextManager fallback: ' .. tostring(err))
        end
    end
    local c = rec.color
    tm:DrawStringCentre(UIFont.Small, x, y, rec.label, c.r, c.g, c.b, 1)
    if not firstDrawLogged then
        firstDrawLogged = true
        print('[WinterHomeTitle] DRAW_OK renderer=TextManager fallback=true')
    end
end

local function draw()
    rebuild()
    local viewer = getSpecificPlayer(0)
    local packet = Honor.displays
    if not viewer or type(packet) ~= 'table' or type(packet.entries) ~= 'table' or
        not Honor.displaysAt or getTimestampMs() - Honor.displaysAt > 7500 then return end
    local serverNow = (packet.serverTime or 0) + math.max(0, (getTimestampMs() - Honor.displaysAt) / 1000)
    local zoom = getCore():getZoom(0)
    if not zoom or zoom <= 0 then zoom = 1 end
    local drawn = {}
    local function consider(p)
        if not p or not p.getOnlineID then return end
        local id = tostring(p:getOnlineID())
        if drawn[id] then return end
        drawn[id] = true
        local rec = records[id]
        if rec and rec.expiresAt > serverNow and visible(viewer, p) then
            drawOne(p, rec, zoom)
        end
    end
    local online = getOnlinePlayers and getOnlinePlayers()
    if online then
        for i = 0, online:size() - 1 do consider(online:get(i)) end
    end
    consider(viewer)
end

-- World-render callback: avoid UI redraw/FBO camera-phase drift.
-- Uses the game's latest render-camera phase rather than a separate HUD layer.
Events.OnPostRender.Add(draw)
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(index) if index == 0 then reset() end end)
end
if Events.OnGameStart then Events.OnGameStart.Add(reset) end
