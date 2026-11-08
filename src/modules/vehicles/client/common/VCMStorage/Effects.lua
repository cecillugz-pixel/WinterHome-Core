-- Pack & Throw vehicle FX adapted from original Minidoracat/Effects.lua.
-- Original FX path: Fx.broadcast -> Effects.play -> PlayWorldSoundImpl.
-- Removed only capsule flights, admin preview and unused visual variants.
require "VCMStorage/Core"
local M = VCMStorage
local Effects = { active = {}, played = 0 }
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

Events.OnPreUIDraw.Add(function()
    local now, done = getTimestampMs(), nil
    for id, fx in pairs(Effects.active) do
        local age = now - fx.t0
        if age >= Effects.lifetime(fx) then
            done = done or {}
            done[#done + 1] = id
        else
            for p = 0, getNumActivePlayers() - 1 do
                if getSpecificPlayer(p) then drawSmoke(p, fx, age) end
            end
        end
    end
    if done then
        for _, id in ipairs(done) do Effects.active[id] = nil end
    end
end)
return Effects
