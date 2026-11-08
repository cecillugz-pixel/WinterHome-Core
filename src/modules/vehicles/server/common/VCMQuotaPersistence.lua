-- Purchased capacity stays under the original save key. Sandbox options only
-- determine new offers; they never initialize, clamp or reset saved purchases.
if isClient() and not isServer() then return end
require "VCMShared"
local KEY = "VCMClaimQuota"
local BACKUP_KEY = "VCMClaimQuotaBackup"
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
local function validEntry(entry)
    return type(entry) == "table" and type(entry.extra) == "number"
        and entry.extra >= 0 and entry.extra == math.floor(entry.extra)
end
function VCM.backupClaimQuota()
    local ok, err = pcall(function()
        ModData.add(BACKUP_KEY, copy(VCM.dbQuota or {}))
    end)
    if not ok then pcall(writeLog, "VCM", "Quota backup failed: " .. tostring(err)) end
    return ok
end
function VCM.persistClaimQuota()
    -- Primary failure propagates to the existing payment rollback path.
    ModData.add(KEY, VCM.dbQuota)
    VCM.backupClaimQuota()
end
function VCM.loadClaimQuota()
    VCM.dbQuota = ModData.getOrCreate(KEY)
    local backup = ModData.getOrCreate(BACKUP_KEY)
    local restored, count, extras = 0, 0, 0
    for username, entry in pairs(backup) do
        -- Never replace a present account or infer capacity from vehicle counts.
        if VCM.dbQuota[username] == nil and validEntry(entry) then
            VCM.dbQuota[username] = copy(entry)
            restored = restored + 1
        end
    end
    for _, entry in pairs(VCM.dbQuota) do
        if validEntry(entry) then count = count + 1; extras = extras + entry.extra end
    end
    if restored > 0 then ModData.add(KEY, VCM.dbQuota) end
    VCM.backupClaimQuota()
    writeLog("VCM", "Quota loaded accounts=" .. tostring(count) .. " purchased=" .. tostring(extras)
        .. " restored=" .. tostring(restored))
end
