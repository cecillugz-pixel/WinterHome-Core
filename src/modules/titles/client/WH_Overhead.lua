-- WinterHome B42 overhead honors: cached black-gold plaque in one UI render pass.
-- Player-visible titles only; server honor/reward data and personal panel untouched.
-- Projection follows the B42 camera/viewport convention used for native overhead
-- labels. No interpolation, correction timer or player-position polling.
if isServer() and not isClient() then return end
require 'ISUI/ISUIElement'

local Honor = require 'WinterHome/WH_HonorClient'
local FONT = UIFont.Small
local PLATE_PAD_X, PLATE_PAD_Y = 14, 5
-- The same bright MMORPG rarity palette can be reused for later titles.
-- 1 gold / 2 lilac / 3 ice blue; white, mint and warm red remain future options.
local TITLE_RANK_COLORS = {
    [1] = { r = 1.00, g = 0.84, b = 0.42 }, -- #FFD66B gold
    [2] = { r = 0.90, g = 0.73, b = 1.00 }, -- #E6BAFF lilac
    [3] = { r = 0.72, g = 0.86, b = 1.00 }, -- #B8DBFF ice blue
}
local RANK_GLOW = { [1] = 0.08, [2] = 0.055, [3] = 0.045 }
local PLAQUE_INK = { r = 0.045, g = 0.038, b = 0.044 }
local FAMILIES = {
    kills    = { r = 0.83, g = 0.31, b = 0.28 },
    survival = { r = 0.33, g = 0.71, b = 0.63 },
    guild    = { r = 0.65, g = 0.48, b = 0.88 },
}

local records, lastPacket = {}, nil
local lastStatus = nil
local paintFailed = false
local firstDrawLogged = false
local lastFontHeight = nil
local frameSeen, frameSerial = setmetatable({}, {__mode='k'}), 0
local layer = nil

local function status(code)
    if code ~= lastStatus then
        lastStatus = code
        print('[WinterHomeTitle] ' .. code)
    end
end

local function reset()
    records, lastPacket, lastStatus = {}, nil, nil
    paintFailed, firstDrawLogged, lastFontHeight = false, false, nil
    frameSeen, frameSerial = setmetatable({}, {__mode='k'}), 0
    if layer and layer.removeFromUIManager then layer:removeFromUIManager() end
    layer = nil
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

local function visible(viewer, target, view)
    if target:isDead() then return false end
    if target == viewer then return true end
    if (target.isInvisible and target:isInvisible()) or
       (target.isDisguised and target:isDisguised()) then return false end
    local dx, dy = target:getX() - viewer:getX(), target:getY() - viewer:getY()
    if dx * dx + dy * dy > 400 or math.abs(target:getZ() - viewer:getZ()) > 1 then return false end
    local square = target:getCurrentSquare()
    if not square or not square.getCanSee or not square:getCanSee(view.playerIndex) then return false end
    return true
end

-- Recompute ONLY the camera projection each UI frame.  Native names are
-- projected from world coordinates plus their sprite offsets into final UI
-- pixels. Camera offsets, zoom and viewport origin must come from one frame.
-- The exact camera convention is cross-checked with the supplied B42 Arcadia
-- and RoleDisplay references; unlike getNameCoords this is phase-local.
local function cameraFrame(viewer)
    if not (IsoUtils and IsoUtils.XToScreen and IsoUtils.YToScreen and IsoCamera
        and IsoCamera.getOffX and IsoCamera.getOffY) then
        status('WAIT_CAMERA_API')
        return nil
    end
    local playerIndex = viewer.getPlayerNum and viewer:getPlayerNum() or 0
    local core = getCore()
    local zoom = core and core:getZoom(playerIndex) or 1
    if type(zoom)~='number' or zoom<=0 then zoom=1 end
    local tileScale = Core and Core.getTileScale and Core.getTileScale() or 2
    local left = getPlayerScreenLeft and getPlayerScreenLeft(playerIndex) or 0
    local top = getPlayerScreenTop and getPlayerScreenTop(playerIndex) or 0
    -- B42's rendered world uses IsoCamera.frameState, a frame-specific
    -- snapshot. In a UI render callback the live IsoCamera.getOffX/Y may
    -- already reflect the *next* camera update while the visible world still
    -- uses the last rendered frame. This creates the observed snap/jitter.
    -- Keep both axes from ONE snapshot; never mix snapshot and live offsets.
    local offX,offY,source
    local frameState=IsoCamera.frameState
    if frameState then
        local ok,idx,x,y=pcall(function()
            return tonumber(frameState.playerIndex),
                tonumber(frameState.OffX),tonumber(frameState.OffY)
        end)
        if ok and idx==playerIndex and x and y then
            offX,offY,source=x,y,'frameState'
        end
    end
    if not source then
        -- Compatibility fallback for builds where public Java fields are
        -- unavailable to Lua. Do not guess an earlier/later frame offset.
        offX,offY=IsoCamera.getOffX(playerIndex),IsoCamera.getOffY(playerIndex)
        source='live'
    end
    return {
        playerIndex=playerIndex, zoom=zoom,
        offX=offX,offY=offY,source=source,
        tileScale=tileScale,left=left,top=top,
    }
end

local function getNameAnchor(player, view)
    local worldX,worldY,worldZ=player:getX(),player:getY(),player:getZ()
    local offX=player.getOffsetX and player:getOffsetX() or 0
    local offY=player.getOffsetY and player:getOffsetY() or 0
    local x=(IsoUtils.XToScreen(worldX,worldY,worldZ,0)-view.offX-offX)/view.zoom+view.left
    local y=(IsoUtils.YToScreen(worldX,worldY,worldZ,0)-view.offY-offY
        -64*view.tileScale)/view.zoom+view.top
    return x,y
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

local function drawOne(target, rec, view, nowMs)
    local x, y = getNameAnchor(target, view)
    if not x or not y then return end
    local tm = getTextManager()
    local nameHeight = target.getUserNameHeight and target:getUserNameHeight() or rec.height

    -- Title and frame use the exact same *unrounded* screen anchor.
    -- Do not quantize the camera position independently of the native name.
    local textTop = y - math.max(rec.height, nameHeight) - rec.height - 6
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
    tm:DrawStringCentre(FONT, x + 1, textTop + 1, rec.label, 0, 0, 0, 0.82)
    -- Soft one-pixel color fringe, not large offset shadows or flashing text.
    tm:DrawStringCentre(FONT, x - 1, textTop, rec.label, c.r, c.g, c.b, 0.15)
    tm:DrawStringCentre(FONT, x + 1, textTop, rec.label, c.r, c.g, c.b, 0.15)
    tm:DrawStringCentre(FONT, x, textTop, rec.label, c.r, c.g, c.b, 1)
    if not firstDrawLogged then
        firstDrawLogged = true
        status('DRAW_OK phase=UIElement.render anchor=cameraFrame plaque=' ..
            tostring(not paintFailed and r ~= nil))
    end
end

-- Pure render: never network-request, read mod config, parse text or create
-- TextDrawObjects here.  Only visible characters with a cached equipped title
-- enter the projection and plaque draw path.
local function drawFrame()
    rebuild()
    local viewer = getSpecificPlayer(0)
    local packet = Honor.displays
    if not viewer or type(packet)~='table' or type(packet.entries)~='table' or
        not Honor.displaysAt or getTimestampMs()-Honor.displaysAt>7500 then return end
    local nowMs=getTimestampMs()
    local serverNow=(packet.serverTime or 0)+math.max(0,(nowMs-Honor.displaysAt)/1000)
    local view=cameraFrame(viewer)
    if not view then return end
    if not firstDrawLogged and view.source=='live' then
        status('FRAME_SNAPSHOT_UNAVAILABLE_USE_LIVE_FALLBACK')
    end
    frameSerial=frameSerial+1
    local frame=frameSerial
    local function consider(p)
        if not p or not p.getOnlineID then return end
        local id=tostring(p:getOnlineID())
        if frameSeen[p]==frame then return end
        frameSeen[p]=frame
        local rec=records[id]
        if rec and rec.expiresAt>serverNow and visible(viewer,p,view) then
            drawOne(p,rec,view,nowMs)
        end
    end
    local online=getOnlinePlayers and getOnlinePlayers()
    if online then for i=0,online:size()-1 do consider(online:get(i)) end end
    consider(viewer)
end

-- Use a normal game UI element like the B42 Satou overhead renderer, rather
-- than submitting UI-pixel glyphs/rectangles into a zoomed world framebuffer.
-- This owns no focus, no keyboard handling, and no position correction timer.
local PlateLayer=ISUIElement:derive('WinterHomeTitlePlateLayer')
function PlateLayer:render()
    ISUIElement.render(self)
    drawFrame()
end
local function ensureLayer()
    if layer then return end
    layer=PlateLayer:new(0,0,1,1)
    layer:initialise()
    layer:addToUIManager()
    layer:setVisible(true)
end

if Events.OnGameStart then Events.OnGameStart.Add(ensureLayer) end
if Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(index)
        if index==0 then reset();ensureLayer() end
    end)
end
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
