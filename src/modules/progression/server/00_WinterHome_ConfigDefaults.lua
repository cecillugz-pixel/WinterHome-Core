-- Workshop-first installation: supply external editable defaults in flat ModStorage.
-- Handbook (MewrenActivityCenter/tasks/mainline/) configs are bundled read-only inside the mod;
-- external handbook config seeding and migration have been retired.
if isClient and isClient() then return end
local F = require 'MewrenActivity/Tasks/MAT_Config'
local J = require 'MewrenActivity/Tasks/MAT_JSON'
local WH_Storage = require 'Core/WH_Storage'
local B = {}

local MAINLINE_PREFIX = 'MewrenActivityCenter/tasks/mainline/'

local function isAllowedPath(path)
    return not path:find('..', 1, true)
        and (path:sub(1, 11) == 'WinterHome/'
            or path == 'Titles/titles.json')
end

local function toCanonicalPath(path)
    if path == 'Titles/titles.json' then return 'progression/titles.json' end
    if path:sub(1, 11) == 'WinterHome/' then
        return 'progression/' .. path:sub(12)
    end
    return nil
end

local function readOrFallback(canon, legacyPaths)
    local raw, err = WH_Storage.readText(canon)
    if err and err ~= 'missing' then error('ModStorage read failed (' .. canon .. '): ' .. tostring(err)) end
    if raw ~= nil then return raw, 'modstorage' end
    for _, lp in ipairs(legacyPaths or {}) do
        local leg = F.read(lp, false, true)
        if leg then return leg, 'legacy_lua' end
    end
    return nil, 'missing'
end

local function writeCanon(canon, content)
    local ok, err = WH_Storage.writeText(canon, content)
    if not ok then error('ModStorage write failed (' .. canon .. '): ' .. tostring(err)) end
end

function B.install()
    -- Preserve an operator's existing title definitions before installing defaults.
    local titleRaw, titleSrc = readOrFallback('progression/titles.json', { 'Titles/titles.json', 'WinterHome/titles.json' })
    if titleRaw and titleSrc == 'legacy_lua' then
        writeCanon('progression/titles.json', titleRaw)
    end

    local manifestRaw = assert(F.read('media/WinterHomeDefaults/manifest.json', true), 'missing bundled configuration manifest')
    local manifest = J.decode(manifestRaw)
    local files = type(manifest) == 'table' and manifest.files or {}

    for _, path in ipairs(files) do
        if path:sub(1, #MAINLINE_PREFIX) ~= MAINLINE_PREFIX then
            assert(isAllowedPath(path), 'invalid default path: ' .. tostring(path))
            local canon = assert(toCanonicalPath(path), 'unmapped default path: ' .. tostring(path))
            local existing, srcTag = readOrFallback(canon, { path })
            if not existing then
                local content = assert(F.read('media/WinterHomeDefaults/' .. path, true), 'missing bundled default ' .. path)
                writeCanon(canon, content)
            elseif srcTag == 'legacy_lua' then
                writeCanon(canon, existing)
            end
        end
    end

    -- Preserve existing weekly rewards r7 migration strictly inside flat ModStorage progression/.
    local migration = 'progression/weekly-rewards-r7.json'
    local migRaw = readOrFallback(migration, { 'WinterHome/weekly-rewards-r7.json' })
    if not migRaw then
        local raw = readOrFallback('progression/config.json', { 'WinterHome/config.json' })
        if raw then
            local cfg = J.decode(raw)
            local bundled = J.decode(assert(F.read('media/WinterHomeDefaults/WinterHome/config.json', true)))
            writeCanon('backup/weekly-rewards-pre-r7.json', raw)
            cfg.weeklyRewards = bundled.weeklyRewards
            cfg.weeklyCurrencies = bundled.weeklyCurrencies
            writeCanon('progression/config.json', J.encode(cfg))
            writeCanon(migration, J.encode({ version = 7 }))
        end
    end

    return true
end

local ok, err = pcall(B.install)
if not ok then print('[WinterHome] configuration installation incomplete; restart resumes safely: ' .. tostring(err)) end
return B
