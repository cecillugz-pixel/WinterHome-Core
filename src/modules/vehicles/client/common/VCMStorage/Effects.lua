-- Pack & Throw vehicle FX adapted from original Minidoracat/Effects.lua.
-- Original FX path: Fx.broadcast -> Effects.play -> PlayWorldSoundImpl.
-- Removed only capsule flights, admin preview and unused visual variants.
require "VCMStorage/Core"
local M = VCMStorage
local Effects = { active = {}, played = 0 }
local _drawAttached = false
local _drawActive
local function _attachDraw()
    if _drawAttached then return end
    if Events and Events.OnPreUIDraw and type(Events.OnPreUIDraw.Add) == "function" then
        if pcall(Events.OnPreUIDraw.Add, _drawActive) then _drawAttached = true end
    end
end
local function _detachDraw()
    if not _drawAttached then return end
    if Events and Events.OnPreUIDraw and type(Events.OnPreUIDraw.Remove) == "function" then
        pcall(Events.OnPreUIDraw.Remove, _drawActive)
    end
    _drawAttached = false
end
local function _resetEffects()
    Effects.active = {}
    _detachDraw()
end
M.Effects = Effects
local DIR = "media/textures/MinidoracatPackThrow/"
local SOUND = { pack = "pack", unpack = "pop" }

local function frames(st)
    if not st.tex then
        st.tex = {}
        for i = 1, st.frames do st.tex[i] = getTexture(DIR .. st.smoke .. i .. ".png") end
    end
    return st.tex
end

function Effects.play(args)
    if not args or not args.id or Effects.active[args.id] then return end
    if args.kind ~= "pack" and args.kind ~= "unpack" then return end
    local st = M.TYPES[tonumber(args.style)] or M.TYPES[1]
    local fx = { kind = args.kind, st = st, tex = frames(st), t0 = getTimestampMs(),
        x = args.x, y = args.y, z = args.z }
    Effects.played = Effects.played + 1
    local sound = st[SOUND[fx.kind] or "pop"]
    local x, y, z = math.floor(fx.x), math.floor(fx.y), math.floor(fx.z)
    local c = st.flash
    getCell():addLamppost(IsoLightSource.new(x, y, z, c[1], c[2], c[3], 8, 6))
    getSoundManager():PlayWorldSoundImpl(sound, false, x, y, z, 0, 20, 1, false)
    Effects.active[args.id] = fx
    _attachDraw()
end

function Effects.lifetime(fx)
    return fx.st.frameMs * fx.st.frames
end

local function drawSmoke(p, fx, age)
    local st = fx.st
    local tex = fx.tex[math.floor(age / st.frameMs) + 1]
    if not tex then return end
    local w = st.px / getCore():getZoom(p)
    local sx, sy = isoToScreenX(p, fx.x, fx.y, fx.z), isoToScreenY(p, fx.x, fx.y, fx.z)
    UIManager.DrawTexture(tex, sx - w / 2, sy - w * st.anchor, w, w, 1)
end

_drawActive = function()
    local now, done, remaining = getTimestampMs(), nil, 0
    for id, fx in pairs(Effects.active) do
        local age = now - fx.t0
        if age < 0 then fx.t0 = now; age = 0 end
        if age >= Effects.lifetime(fx) then
            done = done or {}
            done[#done + 1] = id
        else
            remaining = remaining + 1
            for p = 0, getNumActivePlayers() - 1 do
                if getSpecificPlayer(p) then drawSmoke(p, fx, age) end
            end
        end
    end
    if done then
        for _, id in ipairs(done) do Effects.active[id] = nil end
    end
    if remaining == 0 then _detachDraw() end
end
if Events.OnGameStart then Events.OnGameStart.Add(_resetEffects) end
if Events.OnDisconnect then Events.OnDisconnect.Add(_resetEffects) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(_resetEffects) end
return Effects
