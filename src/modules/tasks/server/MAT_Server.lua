-- Daily tasks deprecated in Survivor Handbook V3.2 (to be replaced by SurvivorPDA events).
-- Keeps minimal read-only stubs so MAC_Server and MNC_Server never error; zero OnTick/Scheduler/event overhead.
if isClient and isClient() then return {} end

MAT_Server = MAT_Server or {}
local S = MAT_Server

S.disabled = true
S.configError = nil

function S.completedDailyCount() return 0 end
function S.hasBehaviorInterest() return false end
function S.recordBehavior() return false end
function S.recoverPending() return false end
function S.refreshImageReferences() end

return S
