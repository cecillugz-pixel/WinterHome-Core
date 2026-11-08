-- WinterHome B42 overhead honors: quiet world-space plaque.
-- Built on the 0.9.12 user-verified OnPostRender + getNameCoords camera sync.
-- Visual-only change: no data, combat, ranking, nameplate or server mutation.
if isServer() and not isClient() then return end

local Honor = require 'WinterHome/WH_HonorClient'
local FONT = UIFont.Small
local PLATE_PAD_X, PLATE_PAD_Y = 12, 4
local RANK_GLOW = { [1] = 0.11, [2] = 0.06, [3] = 0.035 }
local FAMILIES = {
    kills    = { r = 0.83, g = 0.31, b = 0.28 },
    survival = { r = 0.33, g = 0.71, b = 0.63 },
    guild    = { r = 0.65, g = 0.48, b = 0.88 },
}

local records, lastPacket = {}, nil
local lastStatus = nil
local nativeCoord = nil
local nativeCoordDisabled = false
local coordProbeFailed = false
local paintFailed = false
local firstDrawLogged = false
local lastFontHeight = nil

-- Geometric icons do not depend on whether the game's font contains ▲ / ★ / ◆.
-- The five-point star's vertices are precomputed, never allocated per frame.
local STAR = {}
for i = 0, 4 do
    local angle = -math.pi / 2 + i * (2 * math.pi / 5)
    local before = angle - math.pi / 5
    local after = angle + math.pi / 5
    STAR[i + 1] = {
        ax = math.cos(before) * 2.4, ay = math.sin(before) * 2.4,
        bx = math.cos(angle) * 5.5,  by = math.sin(angle) * 5.5,
        cx = math.cos(after) * 2.4, cy = math.sin(after) * 2.4,
    }
end

local function status(code)
    if code ~= lastStatus then
        lastStatus = code
        print('[WinterHomeTitle] ' .. code)
    end
end

local function reset()
    records, lastPacket, lastStatus = {}, nil, nil
    nativeCoord, nativeCoordDisabled, coordProbeFailed = nil, false, false
    paintFailed, firstDrawLogged, lastFontHeight = false, false, nil
end

local function parseBoardAndRank(t)
    local board, rank = t.board, t.rank
    if type(t.labelKey) == 'string' then
        local b, n = t.labelKey:match('IGUI_WH_title_(%a+)(%d+)$')
        board = board or b
        rank = rank or tonumber(n)
    end
    if not FAMILIES[board] then board = 'survival' end
    rank = tonumber(rank) or 3
    rank = math.max(1, math.min(3, math.floor(rank)))
    return board, rank
end

local function rebuild()
    local packet = Honor.displays
    local tm = getTextManager()
    local fontHeight = tm:getFontHeight(FONT)
    if packet == lastPacket and lastFontHeight == fontHeight then return end
    lastPacket, lastFontHeight = packet, fontHeight
    local previous = records
    records = {}
    if type(packet) ~= 'table' or type(packet.entries) ~= 'table' then
        status('WAIT_DISPLAY_PACKET')
        return
    end
    for id, e in pairs(packet.entries) do
        local t = e and e.lines and e.lines[1]
        if t and type(t.expiresAt) == 'number' then
            local label = t.name or (t.labelKey and getText(t.labelKey))
            if label ~= nil then
                label = tostring(label):gsub('[%c]', ' ')
                if label ~= '' then
                    local board, rank = parseBoardAndRank(t)
                    local c = t.color or {}
                    local color = {
                        r = type(c.r) == 'number' and c.r or 0.90,
                        g = type(c.g) == 'number' and c.g or 0.75,
                        b = type(c.b) == 'number' and c.b or 0.47,
                    }
                    local key = table.concat({
                        label, board, rank, color.r, color.g, color.b, fontHeight
                    }, ':')
                    local old = previous[tostring(id)]
                    local rec = old and old.key == key and old or {
                        key = key, label = label, board = board, rank = rank,
                        color = color, width = math.max(1, tm:MeasureStringX(FONT, label)),
                        height = fontHeight,
                    }
                    rec.expiresAt = t.expiresAt
                    records[tostring(id)] = rec
                end
            end
        end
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

-- Do not replace with isoToScreenXY, OnPreUIDraw or a camera-smoothing lerp:
-- those alternatives regressed during the already-verified 0.9.12 test.
local function getNameAnchor(player, zoom)
    if not nativeCoord and not nativeCoordDisabled then
        if not (Vector2 and Vector2.new and IsoGameCharacter and IsoGameCharacter.getNameCoords) then
            if not coordProbeFailed then
                coordProbeFailed = true
                print('[WinterHomeTitle] Name-coordinate helper unavailable; title skipped')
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
            return nativeCoord:getX(), nativeCoord:getY()
        end)
        if ok and type(x) == 'number' and type(y) == 'number' then return x, y end
        if not coordProbeFailed then
            coordProbeFailed = true
            print('[WinterHomeTitle] Name-coordinate invocation failed: ' .. tostring(x))
        end
        nativeCoord, nativeCoordDisabled = nil, true
    end
    return nil, nil
end

local function poly(r, x1, y1, x2, y2, x3, y3, x4, y4, c, alpha)
    r:renderPoly(x1, y1, x2, y2, x3, y3, x4, y4, c.r, c.g, c.b, alpha)
end

local function emblem(r, board, cx, cy, c)
    if board == 'kills' then
        -- Spearhead / hunter emblem.
        poly(r, cx, cy - 6, cx + 5, cy + 3, cx, cy + 1,
             cx - 5, cy + 3, c, 0.96)
        r:renderRect(cx - 1, cy + 1, 2, 4, c.r, c.g, c.b, 0.85)
    elseif board == 'guild' then
        -- Linked diamond / fellowship emblem.
        poly(r, cx, cy - 6, cx + 5, cy, cx, cy + 6,
             cx - 5, cy, c, 0.96)
        r:renderRect(cx - 1, cy - 2, 2, 4, 0.04, 0.04, 0.06, 0.48)
    else
        -- True five-point star, constructed from geometry instead of a glyph.
        for i = 1, 5 do
            local v = STAR[i]
            poly(r, cx, cy, cx + v.ax, cy + v.ay, cx + v.bx,
                 cy + v.by, cx + v.cx, cy + v.cy, c, 0.96)
        end
    end
end

local function plaque(r, centerX, top, rec, nowMs)
    local w = math.ceil(rec.width) + PLATE_PAD_X * 2
    local h = rec.height + PLATE_PAD_Y * 2
    local left = math.floor(centerX - w / 2 + 0.5)
    local right, bottom = left + w, top + h
    local middle = math.floor(top + h / 2)
    local accent = FAMILIES[rec.board]
    local metallic = rec.color

    -- Three quiet alpha layers soften the shadow; no opaque square frame.
    r:renderRect(left - 6, top + 4, w + 12, h - 8, 0, 0, 0, 0.06)
    r:renderRect(left - 4, top + 2, w + 8, h - 4, 0, 0, 0, 0.12)
    r:renderRect(left - 2, top + 1, w + 4, h - 2, 0, 0, 0, 0.15)

    local ink = { r = 0.035, g = 0.043, b = 0.056 }
    poly(r, left + 6, top, right - 6, top, right, middle,
         left, middle, ink, 0.74)
    poly(r, left, middle, right, middle, right - 6, bottom,
         left + 6, bottom, ink, 0.74)

    -- Low-frequency rank-1 halo: alpha only, never moves a single pixel.
    local aura = RANK_GLOW[rec.rank]
    if rec.rank == 1 then aura = aura + 0.025 * (1 + math.sin(nowMs / 1100)) end
    r:renderRect(left + 9, top + 2, w - 18, h - 4,
        accent.r, accent.g, accent.b, aura)

    -- Thin metallic double-end details, not a thick picture-frame border.
    r:renderRect(left + 10, top, w - 20, 1,
        metallic.r, metallic.g, metallic.b, rec.rank == 1 and 0.56 or 0.32)
    r:renderRect(left + 10, bottom - 1, w - 20, 1,
        metallic.r, metallic.g, metallic.b, 0.32)
    r:renderRect(left + 7, top + 5, 1, h - 10,
        accent.r, accent.g, accent.b, 0.58)
    r:renderRect(right - 8, top + 5, 1, h - 10,
        accent.r, accent.g, accent.b, 0.58)

    -- Bilaterally balanced emblems keep the TEXT and the WHOLE plate centered.
    local lc, rc = left - 13, right + 13
    r:renderRect(left - 8, middle, 5, 1, accent.r, accent.g, accent.b, 0.46)
    r:renderRect(right + 3, middle, 5, 1, accent.r, accent.g, accent.b, 0.46)
    emblem(r, rec.board, lc, middle, accent)
    emblem(r, rec.board, rc, middle, accent)

    -- Three / two / one very small rank marks, integrated into the lower edge.
    local marks = 4 - rec.rank
    for i = 1, marks do
        local sx = centerX - (marks - 1) * 3 + (i - 1) * 6
        r:renderRect(math.floor(sx), bottom - 2, 2, 1,
            metallic.r, metallic.g, metallic.b, 0.82)
    end
end

local function drawOne(target, rec, zoom, nowMs)
    local x, y = getNameAnchor(target, zoom)
    if not x or not y then return end
    local tm = getTextManager()
    local nameHeight = target.getUserNameHeight and target:getUserNameHeight() or rec.height

    -- Preserve 0.9.12's known-good head-to-username distance.
    local textTop = y - math.max(rec.height, nameHeight) - rec.height - 6
    x, textTop = math.floor(x + 0.5), math.floor(textTop + 0.5)
    local plateTop = textTop - PLATE_PAD_Y
    local r = SpriteRenderer and SpriteRenderer.instance

    if r and r.renderRect and r.renderPoly and not paintFailed then
        local ok, err = pcall(plaque, r, x, plateTop, rec, nowMs)
        if not ok then
            paintFailed = true
            print('[WinterHomeTitle] Plaque painter unavailable; text-only fallback: ' .. tostring(err))
        end
    end

    -- DrawStringCentre owns horizontal alignment. Never subtract half-width
    -- again and never mix TextDrawObject's align flag with rectangle coords.
    local c = rec.color
    tm:DrawStringCentre(FONT, x + 1, textTop + 1, rec.label, 0, 0, 0, 0.88)
    tm:DrawStringCentre(FONT, x - 1, textTop, rec.label, 0, 0, 0, 0.82)
    tm:DrawStringCentre(FONT, x, textTop, rec.label, c.r, c.g, c.b, 1)
    if not firstDrawLogged then
        firstDrawLogged = true
        status('DRAW_OK phase=OnPostRender anchor=getNameCoords plaque=' ..
            tostring(not paintFailed and r ~= nil))
    end
end

local function draw()
    rebuild()
    local viewer = getSpecificPlayer(0)
    local packet = Honor.displays
    if not viewer or type(packet) ~= 'table' or type(packet.entries) ~= 'table' or
       not Honor.displaysAt or getTimestampMs() - Honor.displaysAt > 7500 then return end
    local nowMs = getTimestampMs()
    local serverNow = (packet.serverTime or 0) +
        math.max(0, (nowMs - Honor.displaysAt) / 1000)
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
            drawOne(p, rec, zoom, nowMs)
        end
    end
    local online = getOnlinePlayers and getOnlinePlayers()
    if online then
        for i = 0, online:size() - 1 do consider(online:get(i)) end
    end
    consider(viewer)
end

Events.OnPostRender.Add(draw)
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(index) if index == 0 then reset() end end)
end
if Events.OnGameStart then Events.OnGameStart.Add(reset) end
