-- Identity adapter for The Boss Zombie (Mod ID: bossZombie).
-- This reads identity only; it never changes combat, health or loot.
MACE_Boss = MACE_Boss or {}
local M = MACE_Boss

local function read(object, method)
    if not object or not object[method] then return nil end
    local ok, value = pcall(function() return object[method](object) end)
    if ok then return value end
end

function M.isBoss(zombie)
    local md = read(zombie, "getModData")
    if not md or md.ProjectALifeOwned == true then return false end

    local identity = BossZombie and BossZombie.Internal
    if identity and type(identity.isBossZombie) == "function" then
        local ok, result = pcall(identity.isBossZombie, zombie)
        -- A negative result from the source mod must not be overridden by an
        -- old tag or outfit. Its own recycled-object checks remain authoritative.
        if ok and type(result) == "boolean" then return result end
    end

    -- The source mod also supports an explicit tag while dressing is pending.
    local outfit
    if read(zombie, "shouldDressInRandomOutfit") ~= true then
        outfit = read(zombie, "getOutfitName")
    end
    if type(outfit) == "string" and outfit ~= "" then
        return outfit == "BossZombie" or outfit:sub(1, 11) == "BossZombie_"
    end
    if type(md.bossIs) == "boolean" then return md.bossIs end
    return md.bossZombie == true
end

return M
