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

    -- Fix hb_02_04: allow recycling ANY item (including RecycleAllToday batch recycle) instead of restricting to Base.SilverBar.
    local hb0204Path = MAINLINE_PREFIX .. 'definitions/hb_02_04.main.json'
    local hb0204Raw = F.read(hb0204Path, false, true)
    if hb0204Raw then
        local ok0204, def0204 = pcall(J.decode, hb0204Raw)
        if ok0204 and type(def0204) == 'table' and def0204.id == 'hb_02_04'
            and type(def0204.objective) == 'table' and type(def0204.objective.filter) == 'table'
            and def0204.objective.filter.item == 'Base.SilverBar' then
            def0204.objective.filter.item = nil
            local bundledRaw = F.read('media/WinterHomeDefaults/' .. hb0204Path, true)
            local okB, bundledDef = pcall(J.decode, bundledRaw or '')
            if okB and type(bundledDef) == 'table' then
                if type(def0204.conditionText) == 'string' and def0204.conditionText:find('银锭', 1, true) then
                    def0204.conditionText = bundledDef.conditionText
                end
                if type(def0204.guideText) == 'string' and def0204.guideText:find('成功回收 1 个银锭', 1, true) then
                    def0204.guideText = bundledDef.guideText
                end
            end
            F.write(hb0204Path, J.encode(def0204))
        end
    end

    -- P0-03: Surgically upgrade existing external hb_08_06.main.json (schemaVersion == 2 prod servers)
    -- to include ANIMAL_PRODUCE_COLLECTED without touching other tasks, custom admin edits, or player saves.
    local hb0806Path = MAINLINE_PREFIX .. 'definitions/hb_08_06.main.json'
    local hb0806Raw = F.read(hb0806Path, false, true)
    if hb0806Raw then
        local okExt, extDef = pcall(J.decode, hb0806Raw)
        if okExt and type(extDef) == 'table' and extDef.id == 'hb_08_06'
            and type(extDef.objective) == 'table' and type(extDef.objective.events) == 'table' then
            local hasProduce = false
            for _, ev in ipairs(extDef.objective.events) do
                if ev == 'ANIMAL_PRODUCE_COLLECTED' then hasProduce = true; break end
            end
            local hasReserved = extDef.objective.reservedEvents ~= nil
            if not hasProduce or hasReserved then
                local bundledRaw = F.read('media/WinterHomeDefaults/' .. hb0806Path, true)
                local okB, bundledDef = pcall(J.decode, bundledRaw or '')
                if not hasProduce then
                    table.insert(extDef.objective.events, 'ANIMAL_PRODUCE_COLLECTED')
                end
                extDef.objective.reservedEvents = nil
                if okB and type(bundledDef) == 'table' then
                    if type(extDef.guideText) == 'string' and extDef.guideText:find('暂留待接入', 1, true) then
                        extDef.guideText = bundledDef.guideText
                    end
                    if type(extDef.conditionText) == 'string' and extDef.conditionText == '收获一次成熟农作物、收取一次动物产物或屠宰一只动物' then
                        extDef.conditionText = bundledDef.conditionText
                    end
                end
                F.write(hb0806Path, J.encode(extDef))
            end
        end
    end

    -- P1-01: Clean player-visible dev placeholder notes on existing production external chapter/task JSONs.
    for chIdx = 11, 15 do
        local chPath = string.format('%schapters/ch_%02d.chapter.json', MAINLINE_PREFIX, chIdx)
        local chRaw = F.read(chPath, false, true)
        if chRaw then
            local okCh, chDef = pcall(J.decode, chRaw)
            if okCh and type(chDef) == 'table' and chDef.dependencyNote ~= nil then
                chDef.dependencyNote = nil
                F.write(chPath, J.encode(chDef))
            end
        end
    end
    local hb1001Path = MAINLINE_PREFIX .. 'definitions/hb_10_01.main.json'
    local hb1001Raw = F.read(hb1001Path, false, true)
    if hb1001Raw then
        local ok10, def10 = pcall(J.decode, hb1001Raw)
        if ok10 and type(def10) == 'table' and type(def10.guideText) == 'string' and def10.guideText:find('WHG_GunsmithBench', 1, true) then
            def10.guideText = def10.guideText:gsub('（WHG_GunsmithBench）', '')
            F.write(hb1001Path, J.encode(def10))
        end
    end
    local unopenedIds = {
        'hb_11_01', 'hb_11_02', 'hb_11_03',
        'hb_12_01', 'hb_12_02',
        'hb_13_01', 'hb_13_02', 'hb_13_03', 'hb_13_04',
        'hb_14_01', 'hb_14_02', 'hb_14_03', 'hb_14_04',
        'hb_15_01', 'hb_15_02', 'hb_15_03',
    }
    for _, tid in ipairs(unopenedIds) do
        local tPath = MAINLINE_PREFIX .. 'definitions/' .. tid .. '.main.json'
        local tRaw = F.read(tPath, false, true)
        if tRaw then
            local okT, tDef = pcall(J.decode, tRaw)
            if okT and type(tDef) == 'table' and type(tDef.guideText) == 'string'
                and (tDef.guideText:find('V6.1', 1, true) or tDef.guideText:find('SurvivorPDA', 1, true) or tDef.guideText:find('待接入', 1, true)
                    or tDef.guideText:find('敬请期待', 1, true) or tDef.guideText:find('尚未开放', 1, true) or tDef.guideText:find('暂未开放', 1, true)) then
                tDef.guideText = ''
                F.write(tPath, J.encode(tDef))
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
