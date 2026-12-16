-- Decoupled from legacy handbook casino story in Survivor Handbook V3.2.
-- Independent per-player story flags remain active; all casino NPC services are freely accessible.
if isClient and isClient() then return {} end
local N = require "MewrenBandit/API"
local Identity = require "MewrenActivity/Tasks/MAT_Core"
local A = {}
local function bundled(d)
    return d and (d.storyKey == "wh4_mia" or d.storyKey == "wh4_gustav")
end
function A.flags(player, d, create)
    local id, err = Identity.identity(player)
    if not id then return nil, err end
    local db = N.Server and N.Server.db
    if not db then return nil, "storage_unavailable" end
    if create then
        db.storyFlags = db.storyFlags or {}
        db.storyFlags[id] = db.storyFlags[id] or {}
    end
    local account = db.storyFlags and db.storyFlags[id]
    local scope = bundled(d) and "casinoStory" or (d and d.id or "default")
    if create and account then account[scope] = account[scope] or {} end
    return account and account[scope] or nil
end
function A.allowed() return true end
function A.visible() return true end
function A.opened() end
return A
