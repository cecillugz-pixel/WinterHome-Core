-- Casino supplies service handlers and view adapters only. NPC definitions are player-authored.
-- Kept as a compatibility module for existing dependent builds.
local R={}
function R.Register(N) return type(N)=="table" end
return R
