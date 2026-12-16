-- Decoupled from legacy handbook casino story in Survivor Handbook V3.2.
-- All casino NPC services remain freely accessible without handbook story gates.
if isClient and isClient() then return {} end
local A = {}
function A.flags() return nil end
function A.allowed() return true end
function A.visible() return true end
function A.opened() end
return A
