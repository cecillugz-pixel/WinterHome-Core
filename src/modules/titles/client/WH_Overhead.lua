-- WinterHome B42 overhead honors: fixed-size plaque in native camera-synced OnPostRender.
-- BASE: the 0.9.12 user-verified jitter-free OnPostRender + getNameCoords combination.
-- Only the world-FBO inverse-zoom compensation below is new; no new UI events,
-- game-native tag overrides, camera-frame Java access, or server/reward changes.
if isServer() and not isClient() then return end

local Honor = require 'WinterHome/WH_HonorClient'
local FONT = UIFont.Small
local PLATE_PAD_X, PLATE_PAD_Y = 14, 5
local PLAQUE_INK = { r = 0.045, g = 0.038, b = 0.044 }
-- The same bright MMORPG rarity palette can be reused for later titles.
-- 1 gold / 2 lilac / 3 ice blue; white, mint and warm red remain future options.
local TITLE_RANK_COLORS = {
    [1] = { r = 1.00, g = 0.84, b = 0.42 }, -- #FFD66B gold
    [2] = { r = 0.90, g = 0.73, b = 1.00 }, -- #E6BAFF lilac
    [3] = { r = 0.72, g = 0.86, b = 1.00 }, -- #B8DBFF ice blue
}
local RANK_GLOW = { [1] = 0.08, [2] = 0.055, [3] = 0.045 }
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

-- OnPostRender is the phase that stayed *jitter-free* in real B42 tests,
-- but its drawing goes into the zoomed world buffer before final compositing.
-- Existing calls placed final-screen coordinates & unscaled glyphs straight
-- into that buffer, making BOTH location and visual size drift with map zoom.
-- Work in final-screen logical pixels in plaque()/drawOne(), then map every
-- emitted vertex to the world framebuffer using the current camera zoom.
-- DrawString's 9-arg overload likewise scales the glyph rasterization, unlike
-- DrawStringCentre. The framebuffer zoom then cancels this transform.
-- All of this happens within the same original camera-synchronous phase.
local worldPaint = {
    zoom = 1,
    base = nil,
}
function worldPaint:renderPoly(x1,y1,x2,y2,x3,y3,x4,y4,r,g,b,a)
    local z=self.zoom
    self.base:renderPoly(x1*z,y1*z,x2*z,y2*z,x3*z,y3*z,x4*z,y4*z,r,g,b,a)
end
function worldPaint:renderRect(x,y,w,h,r,g,b,a)
    local z=self.zoom
    if z==1 then
        -- At 100% preserve exactly the original, player-approved renderer.
        self.base:renderRect(x,y,w,h,r,g,b,a)
        return
    end
    -- SpriteRenderer:renderRect takes integers. For fractional zoom use a
    -- float quad rather than rounding away inverse-zoom compensation.
    local left,top,right,bottom=x*z,y*z,(x+w)*z,(y+h)*z
    self.base:renderPoly(left,top,right,top,right,bottom,left,bottom,r,g,b,a)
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
                    -- Visual rarity only; honor calculation and server payload stay untouched.
                    local c = t.color or {}
                    local color = TITLE_RANK_COLORS[rank] or {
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

-- Two beveled halves share one center and do not introduce a square frame.
-- Border and insets use 2px bands, which survive real-game zoom better than
-- low-alpha 1px marks. All geometry remains fixed in the native render frame.
local function fillBevel(r, left, top, right, bottom, cut, color, alpha)
    local mid = math.floor((top + bottom) / 2)
    poly(r, left + cut, top, right - cut, top, right, mid,
         left, mid, color, alpha)
    poly(r, left, mid, right, mid, right - cut, bottom,
         left + cut, bottom, color, alpha)
end

local function plaque(r, centerX, top, rec, nowMs)
    local w = math.ceil(rec.width) + PLATE_PAD_X * 2
    local h = rec.height + PLATE_PAD_Y * 2
    -- An even width guarantees the title and frame share the same integer x.
    if w % 2 ~= 0 then w = w + 1 end
    local left = centerX - w / 2
    local right, bottom = left + w, top + h
    local c = rec.color
    local ink = PLAQUE_INK

    -- Real beveled silhouettes, not a rectangle overpainted at the corners.
    fillBevel(r, left - 4, top + 3, right + 4, bottom + 4,
              8, ink, 0.16)
    fillBevel(r, left - 2, top + 2, right + 2, bottom + 3,
              8, ink, 0.28)
    fillBevel(r, left, top, right, bottom, 7,
              c, rec.rank == 1 and 0.58 or 0.48)
    fillBevel(r, left + 2, top + 2, right - 2, bottom - 2,
              5, ink, 0.96)

    -- Soft inner tint: brighter on the high rank but never moves any points.
    local aura = RANK_GLOW[rec.rank] or 0.045
    if rec.rank == 1 then
        aura = aura + 0.016 * (1 + math.sin(nowMs / 1200))
    end
    fillBevel(r, left + 5, top + 4, right - 5, bottom - 4,
              3, c, aura)

    -- Crisp and restrained upper/lower glints inside the border.
    r:renderRect(left + 11, top + 2, w - 22, 2,
                 c.r, c.g, c.b, 0.33)
    r:renderRect(left + 11, bottom - 4, w - 22, 2,
                 c.r, c.g, c.b, 0.25)
    r:renderRect(left + 12, top + 4, w - 24, 2,
                 1, 1, 1, 0.045)

    -- Rank pips stay at the central lower edge: 3 / 2 / 1.
    -- No crests, side icons, ticks or floating lines outside the plate.
    local marks = 4 - rec.rank
    for i = 1, marks do
        local mx = centerX - (marks - 1) * 4 + (i - 1) * 8
        r:renderRect(mx - 2, bottom - 5, 5, 4, 0, 0, 0, 0.34)
        r:renderRect(mx - 1, bottom - 4, 3, 3, c.r, c.g, c.b, 0.86)
        r:renderRect(mx, bottom - 4, 1, 1, 1, 1, 1, 0.42)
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
    local renderer = SpriteRenderer and SpriteRenderer.instance
    if renderer and renderer.renderPoly then
        worldPaint.base = renderer
        worldPaint.zoom = zoom
    end

    if renderer and renderer.renderPoly and not paintFailed then
        local ok, err = pcall(plaque, worldPaint, x, plateTop, rec, nowMs)
        if not ok then
            paintFailed = true
            print('[WinterHomeTitle] Plaque painter unavailable; text-only fallback: ' .. tostring(err))
        end
    end

    -- The original DrawStringCentre overload cannot scale glyph pixels.
    -- The engine's DrawString(UIFont,x,y,zoom,text,r,g,b,a) overload can.
    -- Scale glyphs and their position into the zoomed world framebuffer,
    -- leaving the original final-screen width and title spacing unchanged.
    local c = rec.color
    local left = x - rec.width / 2
    local function drawCentered(dx,dy,r,g,b,a)
        if zoom==1 then
            -- Preserve original font centering in the previously stable view.
            tm:DrawStringCentre(FONT, x+dx, textTop+dy,
                                rec.label, r,g,b,a)
        else
            tm:DrawString(FONT, (left+dx)*zoom, (textTop+dy)*zoom,
                          zoom, rec.label, r,g,b,a)
        end
    end
    drawCentered(1,1,0,0,0,0.82)
    drawCentered(-1,0,c.r,c.g,c.b,0.15)
    drawCentered(1,0,c.r,c.g,c.b,0.15)
    drawCentered(0,0,c.r,c.g,c.b,1)
    if not firstDrawLogged then
        firstDrawLogged = true
        status('DRAW_OK phase=OnPostRender anchor=getNameCoords inverseZoom=on plaque=' ..
            tostring(not paintFailed and renderer ~= nil))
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
