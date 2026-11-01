-- Optional entry registry. Functional mods may ship this IDENTICAL file at
-- the same require path. It has no UI/Java dependencies and is safe without HUD.
MewrenHUDRegistry = MewrenHUDRegistry or {}
local R = MewrenHUDRegistry
if R.API_VERSION then return end
R.API_VERSION = 1
R.entries = {}
R.revision = 0
R.errors = {}

function R.warn(key, message)
    if R.errors[key] then return end
    R.errors[key] = true
    print("[MewrenHUD] " .. tostring(message))
end

local function notify(entry, managed, playerNum)
    if not entry.spec.onManagedChanged then return true end
    local ok, err = pcall(entry.spec.onManagedChanged, managed, playerNum)
    if not ok then R.warn(entry.id .. ":ownership", err) end
    return ok
end

function R.register(id, spec)
    if type(id) ~= "string" or id == "" or type(spec) ~= "table"
            or type(spec.onClick) ~= "function" then return false end
    local old = R.entries[id]
    if old and old.spec ~= spec then
        for playerNum in pairs(old.owners) do
            old.owners[playerNum]=nil;notify(old, false, playerNum)
        end
    end
    if old and old.spec == spec then
        R.revision = R.revision + 1
        return true
    end
    R.entries[id] = { id = id, spec = spec, owners = {} }
    R.revision = R.revision + 1
    return true
end

function R.unregister(id, expectedSpec)
    local entry = R.entries[id]
    if not entry or (expectedSpec and expectedSpec ~= entry.spec) then return false end
    for playerNum in pairs(entry.owners) do
        entry.owners[playerNum]=nil;notify(entry, false, playerNum)
    end
    R.entries[id] = nil
    R.revision = R.revision + 1
    return true
end

function R.acquire(id, playerNum, owner)
    local entry = R.entries[id]
    if not entry then return false end
    local current = entry.owners[playerNum]
    if current == owner then return true end
    if current ~= nil then return false end
    -- Expose ownership during callback so standalone layout can suspend itself.
    entry.owners[playerNum] = owner
    if not notify(entry, true, playerNum) then
        entry.owners[playerNum] = nil
        notify(entry, false, playerNum)
        return false
    end
    return true
end

function R.release(id, playerNum, owner)
    local entry = R.entries[id]
    if not entry or entry.owners[playerNum] ~= owner then return false end
    entry.owners[playerNum] = nil
    notify(entry, false, playerNum)
    return true
end

function R.releaseOwner(playerNum, owner)
    for id in pairs(R.entries) do R.release(id, playerNum, owner) end
end

function R.isManaged(id, playerNum)
    local entry = R.entries[id]
    return entry ~= nil and entry.owners[playerNum or 0] ~= nil
end

-- Explicit aliases for integrators; do not require the HUD mod itself.
R.Register = R.register
R.Unregister = R.unregister
R.IsManaged = R.isManaged
