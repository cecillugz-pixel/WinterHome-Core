-- Workshop-first installation: supply external editable defaults for non-handbook configs.
-- Handbook (MewrenActivityCenter/tasks/mainline/) configs are bundled read-only inside the mod;
-- external handbook config seeding and migration have been retired.
if isClient and isClient() then return end
local F = require 'MewrenActivity/Tasks/MAT_Config'
local J = require 'MewrenActivity/Tasks/MAT_JSON'
local B = {}

local MAINLINE_PREFIX = 'MewrenActivityCenter/tasks/mainline/'

local function isAllowedPath(path)
    return not path:find('..', 1, true)
        and (path:sub(1, 11) == 'WinterHome/'
            or path == 'Titles/titles.json')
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

    for _, path in ipairs(files) do
        if path:sub(1, #MAINLINE_PREFIX) ~= MAINLINE_PREFIX then
            assert(isAllowedPath(path), 'invalid default path: ' .. tostring(path))
            if not F.read(path, false, true) then
                local content = assert(F.read('media/WinterHomeDefaults/' .. path, true), 'missing bundled default ' .. path)
                F.write(path, content)
            end
        end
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
