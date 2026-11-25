-- Lua/Kahlua vehicle IDs are exact doubles. Its % operator narrows the quotient
-- to a Java int; the old formula escaped the 256-bucket range on large IDs.
local Compat = {}
local BUCKETS = 256
local OLD_LIMIT = 2147483647 * BUCKETS
function Compat.bucket(id)
    id = math.floor(id)
    return id - math.floor(id / BUCKETS) * BUCKETS
end
function Compat.legacyBucket(id)
    id = math.floor(id)
    if id >= OLD_LIMIT + BUCKETS then return id - OLD_LIMIT end
    return Compat.bucket(id)
end

-- Only undo the specific faulty migration that wrote a claim-only placeholder.
-- A released/scrapped record, interrupted mutation or complete newer record
-- must NEVER be replaced with an older snapshot.
function Compat.recoverPlaceholder(id, newer, older, missing, copy)
    if type(newer) ~= "table" or type(older) ~= "table" then return newer, false end
    if newer.archiveVersion ~= 1 or newer.legacyNeedsSample ~= true
        or newer.state ~= "UNPACKED" or newer.scrapped or newer.released or newer.mutationPending
        or (tonumber(newer.recoveryGeneration) or 0) ~= 0 or (tonumber(newer.revision) or 0) ~= 0
        or newer.script ~= nil or newer.parts ~= nil or type(newer.claim) ~= "table" then return newer, false end
    if older.scrapped or older.released or older.mutationPending or missing(older)
        or (older.state ~= "PACKED" and older.state ~= "UNPACKED" and older.state ~= "RECOVERING")
        or type(older.modData) ~= "table" or tonumber(older.modData.VCMVehicleID) ~= id
        or older.script ~= newer.claim.CarModel then return newer, false end
    if older.claim and older.claim.OwnerPlayerID ~= newer.claim.OwnerPlayerID then return newer, false end
    local claimed = tonumber(newer.claim.ClaimDateTime)
    local eventTime = 0
    for _, event in pairs(older.history or {}) do
        local t = type(event) == "table" and tonumber(event.t) or nil
        if t and t > eventTime then eventTime = t end
    end
    -- A snapshot older than the current claim may belong to a previous owner.
    if claimed and eventTime < claimed * 1000 then return newer, false end
    local restored = copy(older)
    restored.claim = copy(newer.claim)
    -- Keep the actual state/identity/recovery generation of the body, not the
    -- artificial UNPACKED state of the placeholder. Controller normalizes it.
    restored.archiveVersion = nil
    return restored, true
end
if VCMStorage then VCMStorage.ArchiveCompat = Compat end
return Compat
