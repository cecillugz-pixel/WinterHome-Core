-- Real (original preset #2) is now VCM's only vehicle collection/summon effect.
-- All seven-capsule game item systems remain omitted; style index 1 is Real.
VCMStorage = VCMStorage or {}
local M = VCMStorage
M.MODULE = "VCM"
M.LOG_PREFIX = "[VCMStorage] "
M.PACK_RANGE = 8
M.TYPES = {
    { id = "Real", smoke = "smoke_S1_", frames = 16, frameMs = 90, px = 576,
        anchor = 0.66, flash = { 0.85, 0.85, 0.82 },
        pop = "PackThrowPopReal", pack = "PackThrowPackReal", index = 1 },
}
function M.log(msg) print(M.LOG_PREFIX .. tostring(msg)) end
M.Rules = { sandbox = function() return {} end } -- Vehicle FX do not attract zombies.
return M
