-- Workshop-first installation: supply external editable defaults automatically.
-- P0-5: One-time idempotent backup + upgrade of legacy external mainline config (schemaVersion ~= 2)
-- without touching unrelated business configs or scanning player saves.
-- P0-6: Retired daily-task seeding and daily config/definition patching removed.
if isClient and isClient() then return end
local F = require 'MewrenActivity/Tasks/MAT_Config'
local J = require 'MewrenActivity/Tasks/MAT_JSON'
local B = {}

local MAINLINE_PREFIX = 'MewrenActivityCenter/tasks/mainline/'
local MAINLINE_CONFIG = MAINLINE_PREFIX .. 'config.json'
local MAINLINE_BACKUP = 'WinterHome/migration-backups/mainline-config-v1.json'
local MAINLINE_MARKER = 'WinterHome/mainline-v32-config-migrated.json'

local function isAllowedPath(path)
    return not path:find('..', 1, true)
        and (path:sub(1, #MAINLINE_PREFIX) == MAINLINE_PREFIX
            or path:sub(1, 11) == 'WinterHome/'
            or path == 'Titles/titles.json')
end

local function needsMainlineUpgrade()
    local raw = F.read(MAINLINE_CONFIG, false, true)
    if not raw then return false, nil end
    local ok, decoded = pcall(J.decode, raw)
    if not ok or type(decoded) ~= 'table' or decoded.schemaVersion ~= 2 then
        return true, raw
    end
    return false, nil
end

function B.install()
    -- Preserve an operator's existing title definitions before installing defaults.
    if not F.read('Titles/titles.json', false, true) then
        local legacy = F.read('WinterHome/titles.json', false, true)
        if legacy then F.write('Titles/titles.json', legacy) end
    end

    local manifestRaw = assert(F.read('media/WinterHomeDefaults/manifest.json', true), 'missing bundled configuration manifest')
    local manifest = J.decode(manifestRaw)
    local files = type(manifest) == 'table' and manifest.files or {}

    -- P0-5: If external mainline config exists with legacy schemaVersion ~= 2, back up once and upgrade mainline files.
    local upgradeMainline, legacyRaw = needsMainlineUpgrade()
    if upgradeMainline then
        if legacyRaw and not F.read(MAINLINE_BACKUP, false, true) then
            F.write(MAINLINE_BACKUP, legacyRaw)
        end
    end

    for _, path in ipairs(files) do
        assert(isAllowedPath(path), 'invalid default path: ' .. tostring(path))
        local isMainline = (path:sub(1, #MAINLINE_PREFIX) == MAINLINE_PREFIX)
        local shouldWrite = (upgradeMainline and isMainline) or (not F.read(path, false, true))
        if shouldWrite then
            local content = assert(F.read('media/WinterHomeDefaults/' .. path, true), 'missing bundled default ' .. path)
            F.write(path, content)
        end
    end

    if upgradeMainline then
        F.write(MAINLINE_MARKER, J.encode({ schemaVersion = 2, releaseId = 'winterhome-handbook-v3.2', upgraded = true }))
    end

    -- Preserve existing weekly rewards r7 migration (unrelated business config stays intact).
    local migration = 'WinterHome/weekly-rewards-r7.json'
    if not F.read(migration, false, true) then
        local raw = F.read('WinterHome/config.json', false, true)
        if raw then
            local cfg = J.decode(raw)
            local bundled = J.decode(assert(F.read('media/WinterHomeDefaults/WinterHome/config.json', true)))
            F.write('WinterHome/migration-backups/weekly-rewards-pre-r7.json', raw)
            cfg.weeklyRewards = bundled.weeklyRewards
            cfg.weeklyCurrencies = bundled.weeklyCurrencies
            F.write('WinterHome/config.json', J.encode(cfg))
            F.write(migration, J.encode({ version = 7 }))
        end
    end

    return true
end

local ok, err = pcall(B.install)
if not ok then print('[WinterHome] configuration installation incomplete; restart resumes safely: ' .. tostring(err)) end
return B
