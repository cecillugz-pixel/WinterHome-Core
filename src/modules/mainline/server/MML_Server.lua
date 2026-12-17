-- WinterHome Survivor Handbook V3.2 server engine (Rev 3.4).
-- ZERO polling loops; real MAC_ActionCore/MAC_Conditions/MAC_ActionInventory/QuestBridge integration;
-- strict lethal-weapon firearm kill attribution (P1-1); lean delta progress sync (P1-7);
-- offline player cleanup (P1-8); checked ModStorage A/B saves everywhere;
-- persistent row.recoveryLock across saves & restarts (Rev 3.4);
-- safe recheck_legacy separation & admin recovery memory rollback.
if isClient and isClient() then return {} end

local Core = require "MewrenActivity/Mainline/MML_Core"
local Obj = require "MewrenActivity/Mainline/MML_Objectives"
local Config = require "MewrenActivity/Mainline/MML_Config"
local Store = require "MewrenActivity/Mainline/MML_Store"
local Migration = require "MewrenActivity/Mainline/MML_Migration"
local Rewards = require "MewrenActivity/Mainline/MML_Rewards"
local Identity = require "MewrenActivity/Tasks/MAT_Core"
local Actions = require "MewrenActivity/MAC_ActionCore"
local KillRouter = require "MewrenActivity/MAC_KillRouter"
local VehicleClaim = require "MewrenActivity/Mainline/MML_VehicleClaim"
local Bridge = require "MewrenActivity/MAC_HandbookBridge"
local Conditions = require "MewrenActivity/MAC_Conditions"
local Transport = require "MewrenActivity/MAC_Transport"

MML_Server = MML_Server or {}
local S = MML_Server

S.cfg = nil
S.configError = nil
local cache = {}
local dirty = {}
local locks = {}
local rates = {} -- keyed by string accountId (never retains offline IsoPlayer objects)
local saveErrLogAt = {}
local saveRetryAt = {} -- nil = normal delayed dirty; >=0 = disconnect-save-failed recovery (next allowed retry sec)

local function clearDirty(id)
    dirty[id] = nil
    saveRetryAt[id] = nil
    saveErrLogAt[id] = nil
end

-- P1-1: Track actual lethal weapon per zombie using weak keys (auto-GC, O(1), zero polling).
-- Prevents melee-kill -> switch-to-gun spoofing on 09-03.
local lastWeaponByZombie = setmetatable({}, { __mode = "k" })
local countedKills = setmetatable({}, { __mode = "k" })

local function nowSec()
    if getTimestamp then return getTimestamp() end
    return os.time()
end

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return os.time() * 1000
end

local function sendToPlayer(player, command, payload)
    if not player then return end
    if Transport and type(Transport.reply) == "function" then
        Transport.reply(player, Core.MODULE, command, payload)
    elseif sendServerCommand then
        sendServerCommand(player, Core.MODULE, command, payload)
    end
end

local function isReceiptSeen(row, receiptId)
    if type(receiptId) ~= "string" or #receiptId == 0 then return false end
    return row.receipts and row.receipts[receiptId] ~= nil
end

local function recordReceipt(row, receiptId)
    if type(receiptId) ~= "string" or #receiptId == 0 then return end
    row.receipts = row.receipts or {}
    row.receipts[receiptId] = nowSec()
    local count, oldestKey, oldestTs = 0, nil, nil
    for k, ts in pairs(row.receipts) do
        count = count + 1
        if not oldestTs or ts < oldestTs then
            oldestTs = ts
            oldestKey = k
        end
    end
    if count > Core.MAX_RECEIPTS and oldestKey then
        row.receipts[oldestKey] = nil
    end
end

local function confirmedVehicleClaim(player)
    if not player then return end
    S.initialize()
    Bridge.emit("vehicle", player, "VEHICLE_CLAIM_CONFIRMED", {})
end

-- P0-1: Restore mature VCMStorage/Controller.lua server callbacks (zero polling).
function S.confirmedVehicleStorage(player)
    if not player then return end
    S.initialize()
    Bridge.emit("vehicle", player, "VEHICLE_STORAGE_CONFIRMED", {})
end

function S.confirmedVehicleSummon(player)
    if not player then return end
    S.initialize()
    Bridge.emit("vehicle", player, "VEHICLE_SUMMON_CONFIRMED", {})
end

function S.initialize()
    VehicleClaim.install(confirmedVehicleClaim)
    if S.cfg then return true end
    local cfg, err = Config.load()
    if not cfg then
        S.configError = tostring(err)
        print("[Handbook] config load failed: " .. S.configError)
        return false
    end
    S.cfg = cfg
    S.configError = nil
    return true
end

local function currentChapter(row, cfg)
    local chId = cfg.chapterOrder[row.chapterIdx]
    return chId and cfg.chapters[chId] or nil
end

local function advanceCursor(row, cfg)
    local changed = false
    while true do
        local ch = currentChapter(row, cfg)
        if not ch then break end
        if not ch.available then
            row.taskIdx = 1
            row.activeProgress = 0
            break
        end
        if ch.parallelMode == "chapter_parallel" then
            local allClaimed = true
            row.ch8 = row.ch8 or { done = {}, claimed = {}, flags = {} }
            for _, tid in ipairs(ch.tasks) do
                if not row.skippedTasks[tid] and not row.ch8.claimed[tid] then
                    allClaimed = false
                    break
                end
            end
            if allClaimed then
                row.chapterIdx = row.chapterIdx + 1
                row.taskIdx = 1
                row.activeProgress = 0
                row.reward = { status = "unclaimed", entries = {} }
                changed = true
            else
                break
            end
        else
            local tid = ch.tasks[row.taskIdx]
            if not tid then
                row.chapterIdx = row.chapterIdx + 1
                row.taskIdx = 1
                row.activeProgress = 0
                row.reward = { status = "unclaimed", entries = {} }
                changed = true
            elseif row.skippedTasks[tid] then
                row.taskIdx = row.taskIdx + 1
                row.activeProgress = 0
                row.reward = { status = "unclaimed", entries = {} }
                changed = true
            else
                break
            end
        end
    end
    return changed
end

function S.activeTasks(row, cfg)
    local ch = currentChapter(row, cfg)
    if not ch or not ch.available then return {} end
    if ch.parallelMode == "chapter_parallel" then
        row.ch8 = row.ch8 or { done = {}, claimed = {}, flags = {} }
        local out = {}
        for _, tid in ipairs(ch.tasks) do
            if not row.skippedTasks[tid] and not row.ch8.claimed[tid] then
                out[#out + 1] = cfg.tasks[tid]
            end
        end
        return out
    end
    local tid = ch.tasks[row.taskIdx]
    if not tid or row.skippedTasks[tid] then return {} end
    return { cfg.tasks[tid] }
end

local function checkActiveState(player, row, cfg)
    local active = S.activeTasks(row, cfg)
    local changed = false
    for _, def in ipairs(active) do
        if Obj.isStateObjective(def) then
            local target = Obj.target(def)
            if (row.activeProgress or 0) < target and Obj.checkState(def, player, Conditions) then
                row.activeProgress = target
                changed = true
            end
        end
    end
    return changed
end

-- P0-02: Idempotent single-account reconciliation for already-migrated schemaVersion 2 rows.
local function isPendingUncertain(pending)
    if type(pending) ~= "table" then return false end
    if pending.status == "review" or pending.status == "attempting" then return true end
    if type(pending.entries) == "table" then
        for _, ev in pairs(pending.entries) do
            local est = type(ev) == "table" and ev.status or nil
            if est == "review" or est == "attempting" then return true end
        end
    end
    return false
end

local function hasUncertainVehicleEntitlement(row)
    local pending = type(row) == "table" and type(row.legacy) == "table"
        and type(row.legacy.pendingRewards) == "table"
        and row.legacy.pendingRewards["main_02_01"] or nil
    return isPendingUncertain(pending)
end

local function isClearlyUnclaimedPending(pending)
    if type(pending) ~= "table" then return false end
    local st = pending.status
    if st ~= nil and st ~= "pending" and st ~= "unclaimed" then return false end
    if type(pending.entries) == "table" then
        for _, ev in pairs(pending.entries) do
            local est = type(ev) == "table" and ev.status or nil
            if est == "done" or est == "attempting" or est == "review" or est == "blocked_already_issued" then
                return false
            end
        end
    end
    return true
end

local function reconcileMigratedVehicleEntitlement(row, cfg)
    if type(row) ~= "table" or type(row.legacy) ~= "table" or row.legacy.migratedFrom == nil then return false end
    if row.recoveryLock == true then return false end
    row.skippedTasks = row.skippedTasks or {}
    local pendingMap = type(row.legacy.pendingRewards) == "table" and row.legacy.pendingRewards or nil
    local pending = pendingMap and pendingMap["main_02_01"] or nil
    local chIdx = tonumber(row.chapterIdx) or 1
    local tIdx = tonumber(row.taskIdx) or 1
    local changed = false

    if row.legacy.starterVehicleBlocked == true then
        if (chIdx < 3 or (chIdx == 3 and tIdx == 1)) and not row.skippedTasks["hb_03_01"] then
            row.skippedTasks["hb_03_01"] = true
            changed = true
        end
        if pending and isClearlyUnclaimedPending(pending) then
            pendingMap["main_02_01"] = nil
            changed = true
        end
        return changed
    end

    if not pending or not isClearlyUnclaimedPending(pending) then
        return false
    end

    if chIdx < 3 then
        -- Player has not yet reached 03-01: keep pendingRewards["main_02_01"] intact until actually reaching 03-01,
        -- only ensure hb_03_01 is not pre-skipped so advancing into Ch 3 stops at 03-01 and converts it cleanly.
        if row.skippedTasks["hb_03_01"] then row.skippedTasks["hb_03_01"] = nil; changed = true end
    elseif chIdx == 3 and tIdx == 1 then
        -- Player is currently at 03-01: restore completed & claimable state (no safehouse re-join needed).
        if row.skippedTasks["hb_03_01"] then row.skippedTasks["hb_03_01"] = nil; changed = true end
        if (tonumber(row.activeProgress) or 0) < 1 then row.activeProgress = 1; changed = true end
        pendingMap["main_02_01"] = nil
        changed = true
    else
        -- Player already moved past 03-01: do NOT roll back cursor; keep pendingRewards["main_02_01"] as single entry.
        if not row.skippedTasks["hb_03_01"] then
            row.skippedTasks["hb_03_01"] = true
            changed = true
        end
    end
    return changed
end

-- P2-02: Preserve pre-update completed-but-unclaimed serial tasks when targets increased.
local PREV_SERIAL_TARGETS = {
    hb_01_02 = 10,
    hb_01_03 = 1,
    hb_02_01 = 1,
    hb_05_03 = 1,
    hb_05_05 = 1,
    hb_06_02 = 1,
    hb_07_01 = 1,
    hb_07_02 = 1,
    hb_09_03 = 10,
}

local function reconcileTargetRevision(row, cfg)
    if not row or (tonumber(row.targetRevision) or 0) >= 2 then return false end
    local ch = currentChapter(row, cfg)
    if ch and ch.available and ch.parallelMode ~= "chapter_parallel" then
        local tid = ch.tasks[row.taskIdx]
        local oldTarget = tid and PREV_SERIAL_TARGETS[tid] or nil
        if oldTarget then
            local def = cfg.tasks[tid]
            local newTarget = def and Obj.target(def) or oldTarget
            local prog = tonumber(row.activeProgress) or 0
            if prog >= oldTarget and prog < newTarget then
                row.activeProgress = newTarget
            end
        end
    end
    row.targetRevision = 2
    return true
end

function S.account(player)
    if not S.initialize() then return nil, "config_unavailable" end
    local id, err = Identity.identity(player)
    if not id then return nil, err or "identity_unavailable" end
    if cache[id] then
        local retryAt = saveRetryAt[id]
        if dirty[id] and retryAt ~= nil then
            local now = nowSec()
            if now >= retryAt then
                local okS, savedS, errS = pcall(Store.save, cache[id])
                if okS and savedS then
                    clearDirty(id)
                else
                    saveRetryAt[id] = now + 60
                    if not saveErrLogAt[id] or (now - saveErrLogAt[id]) >= 60 then
                        saveErrLogAt[id] = now
                        print("[Handbook] reconnect flush failed, next retry in 60s account=" .. tostring(id)
                            .. " err=" .. tostring(okS and errS or savedS))
                    end
                end
            end
        end
        return cache[id], nil
    end

    local loaded, _, loadErr, meta = Store.load(id)
    if loadErr then return nil, loadErr end

    local recovered = (meta and meta.recoveredFromOlderSlot == true) or false
    local row
    if not loaded then
        row = Migration.newFresh(id, S.cfg)
        local ok, serr = Store.save(row, true)
        if not ok then return nil, serr or "storage_error" end
    elseif loaded.schemaVersion == 1 then
        local migrated, _, mErr = Migration.migrate(loaded, S.cfg, nowSec())
        if not migrated then return nil, mErr or "migration_failed" end
        if recovered then migrated.recoveryLock = true end
        advanceCursor(migrated, S.cfg)
        reconcileMigratedVehicleEntitlement(migrated, S.cfg)
        local sOk, sErr = Store.save(migrated, true)
        if not sOk then return nil, sErr or "storage_error" end
        row = migrated
    elseif loaded.schemaVersion == Core.SCHEMA_VERSION then
        row = loaded
        local needsMigration = meta and meta.needsMigration == true
        local lockAdded = false
        if recovered and not row.recoveryLock then
            row.recoveryLock = true
            lockAdded = true
        end
        local reconciled = reconcileMigratedVehicleEntitlement(row, S.cfg)
        local cursorChanged = advanceCursor(row, S.cfg)
        if cursorChanged and reconcileMigratedVehicleEntitlement(row, S.cfg) then
            reconciled = true
        end
        local targetReconciled = reconcileTargetRevision(row, S.cfg)
        -- Persist row.recoveryLock / reconciliation immediately so state survives future saves & restarts.
        if needsMigration or reconciled or cursorChanged or lockAdded or targetReconciled then
            local sOk, sErr = Store.save(row, needsMigration)
            if not sOk then return nil, sErr or "storage_error" end
        end
    else
        return nil, "unsupported_schema"
    end

    cache[id] = row
    return row, nil
end

function S.buildView(row, cfg, messageCode)
    local chaptersView = {}
    local skippedChSet = {}
    for _, chId in ipairs(row.skippedChapters or {}) do skippedChSet[chId] = true end

    for idx, chId in ipairs(cfg.chapterOrder) do
        local ch = cfg.chapters[chId]
        local chStatus
        if not ch.available then
            chStatus = "unopened"
        elseif idx < row.chapterIdx or skippedChSet[chId] then
            chStatus = "completed"
        elseif idx == row.chapterIdx then
            chStatus = "active"
        else
            chStatus = "locked"
        end

        local tasksView = {}
        for tIdx, tid in ipairs(ch.tasks) do
            local def = cfg.tasks[tid]
            local target = Obj.target(def)
            local tStatus, progress = "locked", 0
            local claimable = false

            if not ch.available then
                tStatus = "unopened"
            elseif row.skippedTasks[tid] then
                tStatus = "completed"
                progress = target
                claimable = false
            elseif idx < row.chapterIdx then
                tStatus = "claimed"
                progress = target
            elseif idx == row.chapterIdx then
                if ch.parallelMode == "chapter_parallel" then
                    row.ch8 = row.ch8 or { done = {}, claimed = {}, flags = {} }
                    if row.ch8.claimed[tid] then
                        tStatus = "claimed"
                        progress = target
                    elseif row.ch8.done[tid] then
                        tStatus = "completed"
                        progress = target
                        claimable = true
                    else
                        tStatus = "active"
                        progress = math.min(target, tonumber(row.ch8.progress and row.ch8.progress[tid]) or 0)
                    end
                else
                    if tIdx < row.taskIdx then
                        tStatus = "claimed"
                        progress = target
                    elseif tIdx == row.taskIdx then
                        progress = math.min(target, row.activeProgress or 0)
                        if Obj.isStart(def) or progress >= target then
                            tStatus = "completed"
                            progress = target
                            claimable = not (tid == "hb_03_01" and hasUncertainVehicleEntitlement(row))
                        else
                            tStatus = "active"
                        end
                    end
                end
            end

            tasksView[#tasksView + 1] = {
                id = def.id,
                designId = def.designId,
                title = def.title,
                conditionText = def.conditionText,
                guideText = def.guideText,
                status = tStatus,
                progress = progress,
                target = target,
                claimable = claimable,
                canSubmit = (tStatus == "active") and Obj.isTurnIn(def),
                canConfirm = (tStatus == "active") and Obj.isStateObjective(def),
                rewards = def.rewards,
            }
        end

        chaptersView[#chaptersView + 1] = {
            id = ch.id,
            order = ch.order,
            title = ch.title,
            shortName = ch.shortName,
            available = ch.available,
            status = chStatus,
            parallelMode = ch.parallelMode,
            tasks = tasksView,
        }
    end

    local pendingLegacyView = {}
    if row.legacy and type(row.legacy.pendingRewards) == "table" then
        for legacyId, entry in pairs(row.legacy.pendingRewards) do
            pendingLegacyView[#pendingLegacyView + 1] = {
                legacyId = legacyId,
                title = entry.title or legacyId,
                status = entry.status or "unclaimed",
                rewards = entry.rewards,
            }
        end
    end

    local claimableCount = 0
    for _, chv in ipairs(chaptersView) do
        if chv.available then
            for _, tv in ipairs(chv.tasks) do
                if tv.claimable then claimableCount = claimableCount + 1 end
            end
        end
    end
    for _, lv in ipairs(pendingLegacyView) do
        if lv.status ~= "review" and lv.status ~= "attempting" then claimableCount = claimableCount + 1 end
    end

    return {
        schemaVersion = Core.SCHEMA_VERSION,
        releaseId = cfg.releaseId,
        title = cfg.title,
        configured = true,
        enabled = cfg.enabled == true,
        claimableCount = claimableCount,
        currentChapterIdx = row.chapterIdx,
        chapters = chaptersView,
        pendingLegacy = pendingLegacyView,
        message = messageCode,
    }
end

local function pushStatus(player, row, code)
    if not player or not row or not S.cfg then return end
    sendToPlayer(player, "status", S.buildView(row, S.cfg, code))
end

-- P1-7: Lightweight progress delta sync (avoids rebuilding/sending all 60 tasks on intermediate counts).
local function pushProgressDelta(player, taskId, progress, target, completed)
    if not player then return end
    sendToPlayer(player, "progress", {
        taskId = taskId,
        progress = progress,
        target = target,
        completed = completed == true,
    })
end

-- Server-side event handler called by MAC_ActionCore.publishEvent.
-- P0-3 CRITICAL CONTRACT: Return true when cleanly handled OR ignored (unrelated/inactive/duplicate);
-- return false ONLY when genuinely blocked by lock or storage failure so other consumers are not aborted!
function S.onEvent(player, event)
    if not player or type(event) ~= "table" or event.committed == false then return true end
    if not S.cfg and not S.initialize() then return false end
    if not S.cfg.enabled then return true end
    if not Core.EVENTS[event.type] then return true end

    local row = S.account(player)
    if not row then return false end
    if locks[row.account] then return false end
    if event.receiptId and isReceiptSeen(row, event.receiptId) then return true end

    local ch = currentChapter(row, S.cfg)
    if not ch or not ch.available then return true end

    -- P1-3: Late events carrying an explicit target taskId (e.g. QuestBridge) may only match that task.
    local targetTaskId = (type(event.data) == "table" and type(event.data.taskId) == "string" and #event.data.taskId > 0) and event.data.taskId or nil

    -- P1-4 & P2-03: Lazily snapshot pre-mutation state ONLY when an event actually matches,
    -- avoiding unconditional deep copies on non-matching parallel chapter events.
    local prevProgress = row.activeProgress or 0
    local prevCh8 = nil
    local prevReceipts = nil

    local changed, completedTaskId, deltaTaskId, deltaProg, deltaTarget = false, nil, nil, 0, 1
    if ch.parallelMode == "chapter_parallel" then
        row.ch8 = row.ch8 or { done = {}, claimed = {}, flags = {} }
        local function snapshotCh8()
            if not prevCh8 then prevCh8 = Core.copy(row.ch8) end
        end
        if event.type == "ANIMAL_STOWED" and not row.ch8.flags.animal_stowed then
            snapshotCh8()
            row.ch8.flags.animal_stowed = true
            changed = true
        end
        if (event.type == "CROP_HARVESTED" or event.type == "ANIMAL_PRODUCE_COLLECTED" or event.type == "ANIMAL_BUTCHERED")
            and not row.ch8.flags.ch8_production then
            snapshotCh8()
            row.ch8.flags.ch8_production = true
            changed = true
        end

        for _, tid in ipairs(ch.tasks) do
            if (not targetTaskId or targetTaskId == tid) and not row.skippedTasks[tid] and not row.ch8.claimed[tid] and not row.ch8.done[tid] then
                local def = S.cfg.tasks[tid]
                local delta = Obj.matchEvent(def, event)
                if delta > 0 then
                    snapshotCh8()
                    row.ch8.progress = row.ch8.progress or {}
                    local target = Obj.target(def)
                    local cur = tonumber(row.ch8.progress[tid]) or 0
                    local nextProg = math.min(target, cur + delta)
                    row.ch8.progress[tid] = nextProg
                    changed = true
                    deltaTaskId, deltaProg, deltaTarget = tid, nextProg, target
                    if nextProg >= target then
                        row.ch8.done[tid] = true
                        completedTaskId = tid
                    end
                end
            end
        end
    else
        local tid = ch.tasks[row.taskIdx]
        local def = tid and S.cfg.tasks[tid] or nil
        if def and (not targetTaskId or targetTaskId == tid) and not row.skippedTasks[tid] then
            local target = Obj.target(def)
            if (row.activeProgress or 0) < target then
                local delta = Obj.matchEvent(def, event)
                if delta > 0 then
                    row.activeProgress = math.min(target, (row.activeProgress or 0) + delta)
                    changed = true
                    deltaTaskId, deltaProg, deltaTarget = tid, row.activeProgress, target
                    if row.activeProgress >= target then completedTaskId = tid end
                end
            end
        end
    end

    if changed then
        if event.receiptId then
            prevReceipts = Core.copy(row.receipts or {})
            recordReceipt(row, event.receiptId)
        end
        -- Persist synchronously on event progress so receipt deduplication is durable
        local saved = Store.save(row)
        if not saved then
            -- P1-4: Roll back in-memory progress & receipt so unpersisted receipt is never treated as settled!
            row.activeProgress = prevProgress
            if prevCh8 then row.ch8 = prevCh8 end
            if prevReceipts then row.receipts = prevReceipts end
            return false
        end
        clearDirty(row.account)
        if completedTaskId or not deltaTaskId then
            pushStatus(player, row, "progress_updated")
        else
            pushProgressDelta(player, deltaTaskId, deltaProg, deltaTarget, false)
        end
    end
    return true
end

-- Confirmed server kill handler (P1-1: uses recorded lethal weapon from OnWeaponHitCharacter, NEVER current hand).
function S.onKill(player, zombie)
    if not player then return false end
    if not S.cfg and not S.initialize() then return false end
    if not S.cfg.enabled then return false end
    if zombie then
        if countedKills[zombie] then return false end
        countedKills[zombie] = true
    end
    local row = S.account(player)
    if not row then return false end
    local ch = currentChapter(row, S.cfg)
    if not ch or not ch.available or ch.parallelMode == "chapter_parallel" then return false end

    local tid = ch.tasks[row.taskIdx]
    local def = tid and S.cfg.tasks[tid] or nil
    if not def then return false end
    local target = Obj.target(def)
    if (row.activeProgress or 0) >= target then return false end

    local lethal = zombie and lastWeaponByZombie[zombie] or nil
    if zombie then lastWeaponByZombie[zombie] = nil end
    local isFirearm = (lethal ~= nil and lethal.player == player and lethal.ranged == true)

    local delta = Obj.matchKill(def, isFirearm)
    if delta <= 0 then return false end

    row.activeProgress = math.min(target, (row.activeProgress or 0) + delta)
    local reached = row.activeProgress >= target
    if reached then
        local saved = Store.save(row)
        if saved then clearDirty(row.account) else dirty[row.account] = true end
        pushStatus(player, row, "progress_updated")
    else
        -- P1-7: Intermediate kill count: mark dirty (flushed on completion/disconnect) + send tiny delta
        dirty[row.account] = true
        pushProgressDelta(player, tid, row.activeProgress, target, false)
    end
    return true
end

-- Claim reward for an active completed task (Rev 3.4: persistent row.recoveryLock guard).
function S.claimTask(player, taskId)
    local row, err = S.account(player)
    if not row then return false, err end
    if locks[row.account] then return false, "busy" end
    locks[row.account] = true

    local recoveredGuard = (row.recoveryLock == true)
    local ok, code = pcall(function()
        local ch = currentChapter(row, S.cfg)
        if not ch or not ch.available then return "chapter_unopened" end

        local def = S.cfg.tasks[taskId]
        if not def or def.chapterId ~= ch.id then return "task_not_active" end
        if row.skippedTasks[taskId] then return "already_skipped" end
        if taskId == "hb_03_01" and hasUncertainVehicleEntitlement(row) then return "review_required" end

        local target = Obj.target(def)
        if ch.parallelMode == "chapter_parallel" then
            row.ch8 = row.ch8 or { done = {}, claimed = {}, flags = {} }
            if row.ch8.claimed[taskId] then return "already_claimed" end
            if def.objective.chapterFlag and row.ch8.flags[def.objective.chapterFlag] then
                row.ch8.done[taskId] = true
            end
            if not row.ch8.done[taskId] then return "not_completed" end

            row.ch8.rewards = row.ch8.rewards or {}
            row.ch8.rewards[taskId] = row.ch8.rewards[taskId] or { status = "unclaimed", entries = {} }
            local gOk, gCode = Rewards.grantAll(player, row, taskId, def.rewards, row.ch8.rewards[taskId], function() return Store.save(row) end, false, recoveredGuard)
            if not gOk then return gCode end

            local prevChIdx, prevTaskIdx, prevProg, prevReward = row.chapterIdx, row.taskIdx, row.activeProgress, row.reward
            local prevCh8Reward = row.ch8.rewards[taskId]
            row.ch8.claimed[taskId] = true
            row.ch8.rewards[taskId] = nil
            advanceCursor(row, S.cfg)
            local saved, sErr = Store.save(row)
            if not saved then
                row.ch8.claimed[taskId] = nil
                row.ch8.rewards[taskId] = prevCh8Reward
                row.chapterIdx = prevChIdx
                row.taskIdx = prevTaskIdx
                row.activeProgress = prevProg
                row.reward = prevReward
                return "storage_error:" .. tostring(sErr)
            end
            dirty[row.account] = nil
            return gCode == "already_issued" and "already_claimed" or "claimed"
        else
            local activeTid = ch.tasks[row.taskIdx]
            if activeTid ~= taskId then return "task_not_active" end
            if Obj.isStart(def) then
                row.started = true
                row.activeProgress = target
            elseif Obj.isStateObjective(def) and (row.activeProgress or 0) < target then
                checkActiveState(player, row, S.cfg)
            end
            if (row.activeProgress or 0) < target then return "not_completed" end

            row.reward = row.reward or { status = "unclaimed", entries = {} }
            local gOk, gCode = Rewards.grantAll(player, row, taskId, def.rewards, row.reward, function() return Store.save(row) end, false, recoveredGuard)
            if not gOk then return gCode end

            local prevChIdx, prevTaskIdx, prevProg, prevReward = row.chapterIdx, row.taskIdx, row.activeProgress, row.reward
            local prevSkipped0301 = row.skippedTasks and row.skippedTasks["hb_03_01"] or nil
            local prevLegacyVehicle = (row.legacy and row.legacy.pendingRewards) and row.legacy.pendingRewards["main_02_01"] or nil
            if taskId == "hb_03_01" and prevLegacyVehicle then row.legacy.pendingRewards["main_02_01"] = nil end
            row.taskIdx = row.taskIdx + 1
            row.activeProgress = 0
            row.reward = { status = "unclaimed", entries = {} }
            advanceCursor(row, S.cfg)
            reconcileMigratedVehicleEntitlement(row, S.cfg)
            checkActiveState(player, row, S.cfg)
            local saved, sErr = Store.save(row)
            if not saved then
                row.chapterIdx = prevChIdx
                row.taskIdx = prevTaskIdx
                row.activeProgress = prevProg
                row.reward = prevReward
                if row.skippedTasks then row.skippedTasks["hb_03_01"] = prevSkipped0301 end
                if prevLegacyVehicle then row.legacy.pendingRewards["main_02_01"] = prevLegacyVehicle end
                return "storage_error:" .. tostring(sErr)
            end
            dirty[row.account] = nil
            return gCode == "already_issued" and "already_claimed" or "claimed"
        end
    end)

    locks[row.account] = nil
    if not ok then
        print("[Handbook] claim error: " .. tostring(code))
        return false, "internal_error"
    end
    pushStatus(player, row, code)
    return code == "claimed", code
end

-- Claim a preserved legacy unclaimed reward entitlement (Rev 3.4: persistent row.recoveryLock guard).
function S.claimLegacy(player, legacyId)
    local row, err = S.account(player)
    if not row then return false, err end
    if locks[row.account] then return false, "busy" end
    locks[row.account] = true

    local recoveredGuard = (row.recoveryLock == true)
    local ok, code = pcall(function()
        local pending = row.legacy and row.legacy.pendingRewards and row.legacy.pendingRewards[legacyId]
        if not pending then return "legacy_not_found" end

        if isPendingUncertain(pending) then
            local containerUncertain = (pending.status == "attempting" or pending.status == "review")
            local mutated = false
            pending.entries = pending.entries or {}
            for idx, entry in ipairs(pending.rewards or {}) do
                local key = entry.key or entry.id or ("r_" .. idx)
                local st = pending.entries[key]
                if type(st) ~= "table" then
                    pending.entries[key] = { status = "review" }
                    mutated = true
                elseif st.status == "attempting" or (containerUncertain and (st.status == nil or st.status == "pending" or st.status == "unclaimed") and not st.resolution) then
                    st.status = "review"
                    mutated = true
                end
            end
            if pending.status ~= "review" then
                pending.status = "review"
                mutated = true
            end
            if mutated then
                local saved, sErr = Store.save(row)
                if not saved then return "storage_error:" .. tostring(sErr) end
            end
            return "review_required"
        end

        -- P0-3: Pass original legacyId (no "legacy_" prefix) so historical receipts (account:taskId:rewardId) match!
        local gOk, gCode = Rewards.grantAll(player, row, legacyId, pending.rewards, pending, function() return Store.save(row) end, true, recoveredGuard)
        if not gOk then return gCode end

        local prevSkipped0301 = row.skippedTasks and row.skippedTasks["hb_03_01"] or nil
        local prevChIdx, prevTaskIdx, prevProg = row.chapterIdx, row.taskIdx, row.activeProgress
        row.legacy.pendingRewards[legacyId] = nil
        if legacyId == "main_02_01" then
            row.skippedTasks = row.skippedTasks or {}
            row.skippedTasks["hb_03_01"] = true
            advanceCursor(row, S.cfg)
        end
        local saved, sErr = Store.save(row)
        if not saved then
            row.legacy.pendingRewards[legacyId] = pending
            if legacyId == "main_02_01" then
                row.skippedTasks["hb_03_01"] = prevSkipped0301
                row.chapterIdx = prevChIdx
                row.taskIdx = prevTaskIdx
                row.activeProgress = prevProg
            end
            return "storage_error:" .. tostring(sErr)
        end
        dirty[row.account] = nil
        return gCode == "already_issued" and "already_claimed" or "legacy_claimed"
    end)

    locks[row.account] = nil
    if not ok then
        print("[Handbook] claimLegacy error: " .. tostring(code))
        return false, "internal_error"
    end
    pushStatus(player, row, code)
    return code == "legacy_claimed", code
end

-- Rev 3.3: Safe receipt-only verification for legacy review rewards (NEVER grants pending items).
function S.recheckLegacy(player, legacyId)
    local row, err = S.account(player)
    if not row then return false, err end
    if locks[row.account] then return false, "busy" end
    locks[row.account] = true

    local ok, code = pcall(function()
        local pending = row.legacy and row.legacy.pendingRewards and row.legacy.pendingRewards[legacyId]
        if not pending then return "legacy_not_found" end

        local rOk, rCode = Rewards.recheckOnly(player, row, legacyId, pending.rewards, pending, function() return Store.save(row) end, true)
        if not rOk then return rCode end

        if rCode == "legacy_rechecked_settled" then
            row.legacy.pendingRewards[legacyId] = nil
            local saved, sErr = Store.save(row)
            if not saved then
                row.legacy.pendingRewards[legacyId] = pending
                return "storage_error:" .. tostring(sErr)
            end
        end
        dirty[row.account] = nil
        return rCode
    end)

    locks[row.account] = nil
    if not ok then
        print("[Handbook] recheckLegacy error: " .. tostring(code))
        return false, "internal_error"
    end
    pushStatus(player, row, code)
    return (code == "legacy_rechecked_settled" or code == "legacy_rechecked_ready"), code
end

-- P0-1: Submit turn-in item reusing REAL Actions.inventory.collectPlayer + Conditions.itemsMatch + Actions.inventory.consume!
function S.submitTurnIn(player, taskId)
    local row, err = S.account(player)
    if not row then return false, err end
    if locks[row.account] then return false, "busy" end
    locks[row.account] = true

    local ok, code = pcall(function()
        -- P0-4 & Rev 3.4: Never consume player items while pendingSubmit or persistent recoveryLock is active!
        if row.pendingSubmit ~= nil or row.recoveryLock == true then return "review_required" end

        local ch = currentChapter(row, S.cfg)
        if not ch or not ch.available then return "chapter_unopened" end
        local activeTid = ch.tasks[row.taskIdx]
        if activeTid ~= taskId then return "task_not_active" end
        local def = S.cfg.tasks[taskId]
        if not def or not Obj.isTurnIn(def) then return "invalid_submit" end
        local target = Obj.target(def)
        local needed = target - (row.activeProgress or 0)
        if needed <= 0 then return "already_completed" end

        local inv = Actions and Actions.inventory
        if not inv or type(inv.collectPlayer) ~= "function" or type(inv.consume) ~= "function" then
            return "inventory_helper_unavailable"
        end

        local matchSpec = { category = def.objective.itemCategory }
        local selected = inv.collectPlayer(player, function(item)
            return Conditions.itemsMatch(matchSpec, item)
        end, { limit = needed })
        if #selected < needed then return "missing_items" end

        local consumed, why = inv.consume(selected, function()
            local ids = {}
            for _, entry in ipairs(selected) do
                ids[#ids + 1] = tostring(entry.item and entry.item.getID and entry.item:getID() or "")
            end
            row.pendingSubmit = { taskId = taskId, before = row.activeProgress or 0, items = ids, amount = #selected, at = nowSec() }
            local preOk, preErr = Store.save(row)
            if not preOk then
                row.pendingSubmit = nil
                error("storage_error:" .. tostring(preErr))
            end
        end, function()
            local prevProgress = row.activeProgress
            local prevPending = row.pendingSubmit
            row.activeProgress = math.min(target, (prevProgress or 0) + #selected)
            row.pendingSubmit = nil
            local postOk, postErr = Store.save(row)
            if not postOk then
                row.activeProgress = prevProgress
                row.pendingSubmit = prevPending
                error("storage_error:" .. tostring(postErr))
            end
            dirty[row.account] = nil
        end)

        if not consumed then return why or "review_required" end
        return "submitted"
    end)

    locks[row.account] = nil
    if not ok then
        print("[Handbook] submit error: " .. tostring(code))
        return false, "internal_error"
    end
    pushStatus(player, row, code)
    return code == "submitted", code
end

-- P0-4 & P1-6 & Rev 3.4: Minimal server-only admin recovery interfaces with save-failure memory rollback.
function S.resolveSubmission(player, credited, reference)
    assert(type(reference) == "string" and #reference >= 3 and #reference <= 240, "audit reference required")
    assert(type(credited) == "boolean", "credited boolean required")
    local row = assert(S.account(player))
    assert(not locks[row.account], "busy")
    local pending = assert(row.pendingSubmit, "no pending delivery")

    local prevProgress = row.activeProgress
    local prevPending = row.pendingSubmit
    local ch = currentChapter(row, S.cfg)
    local activeTid = ch and ch.tasks and ch.tasks[row.taskIdx] or nil
    if activeTid == pending.taskId then
        local def = S.cfg.tasks[activeTid]
        local target = def and Obj.target(def) or 1
        local base = tonumber(pending.before) or 0
        row.activeProgress = math.min(target, base + (credited and (tonumber(pending.amount) or 1) or 0))
    end
    row.pendingSubmit = nil

    local saved, sErr = Store.save(row)
    if not saved then
        row.activeProgress = prevProgress
        row.pendingSubmit = prevPending
        error("storage_error:" .. tostring(sErr))
    end
    dirty[row.account] = nil
    pushStatus(player, row, "submission_resolved")
    print("[Handbook] resolveSubmission " .. tostring(row.account) .. "/" .. tostring(pending.taskId) .. " credited=" .. tostring(credited) .. " ref=" .. reference)
    return true
end

function S.resolveReward(player, taskId, slotId, paid, reference)
    assert(type(reference) == "string" and #reference >= 3 and #reference <= 240, "audit reference required")
    assert(type(paid) == "boolean", "paid boolean required")
    local row = assert(S.account(player))
    assert(not locks[row.account], "busy")

    local container = nil
    local isLegacy = false
    if row.legacy and row.legacy.pendingRewards and row.legacy.pendingRewards[taskId] then
        container = row.legacy.pendingRewards[taskId]
        isLegacy = true
    elseif row.ch8 and type(row.ch8.rewards) == "table" and row.ch8.rewards[taskId] then
        container = row.ch8.rewards[taskId]
    else
        local ch = currentChapter(row, S.cfg)
        local activeTid = ch and ch.parallelMode ~= "chapter_parallel" and ch.tasks and ch.tasks[row.taskIdx] or nil
        if activeTid == taskId and row.reward and type(row.reward.entries) == "table" and row.reward.entries[slotId] then
            container = row.reward
        end
    end
    assert(container, "no matching reward slot")
    container.entries = container.entries or {}
    local isVehicleLegacySlot = (isLegacy and taskId == "main_02_01" and slotId == "starter_vehicle")
    local wasContainerUncertain = (container.status == "review" or container.status == "attempting")
    local createdEntry = false
    if isVehicleLegacySlot and container.entries[slotId] == nil and wasContainerUncertain then
        for idx, rDef in ipairs(container.rewards or {}) do
            local rk = rDef.key or rDef.id or ("r_" .. idx)
            if rk == slotId then
                container.entries[slotId] = { status = container.status }
                createdEntry = true
                break
            end
        end
    end
    local entry = container.entries[slotId]
    assert(entry, "no matching reward slot")
    assert(entry.status ~= "done" and entry.status ~= "blocked_already_issued", "reward slot already settled")
    local entryUncertain = (entry.status == "review" or entry.status == "attempting")
        or (isVehicleLegacySlot and wasContainerUncertain and (entry.status == nil or entry.status == "pending" or entry.status == "unclaimed") and not entry.resolution)
    assert(entryUncertain, "no uncertain reward")

    local prevEntryStatus = entry.status
    local prevResolution = entry.resolution
    local prevContainerStatus = container.status
    local prevPendingEntry = isLegacy and row.legacy and row.legacy.pendingRewards and row.legacy.pendingRewards[taskId] or nil
    local prevVehicleBlocked = row.legacy and row.legacy.starterVehicleBlocked or nil
    local prevSkipped0301 = row.skippedTasks and row.skippedTasks["hb_03_01"] or nil
    local prevChIdx, prevTaskIdx, prevProg, prevReward = row.chapterIdx, row.taskIdx, row.activeProgress, row.reward
    local lockedOtherCreated = {}
    local lockedOtherPrevStatus = {}

    entry.status = paid and "done" or "pending"
    entry.resolution = reference

    -- When the container itself was uncertain, keep any other missing or unresolved reward slots locked in review
    -- so resolving one slot never silently unlocks unverified sibling slots.
    if wasContainerUncertain then
        local rwDefs = isLegacy and container.rewards or (S.cfg and S.cfg.tasks and S.cfg.tasks[taskId] and S.cfg.tasks[taskId].rewards) or nil
        if type(rwDefs) == "table" then
            for idx, rDef in ipairs(rwDefs) do
                local rk = rDef.key or rDef.id or ("r_" .. idx)
                if rk ~= slotId then
                    local st = container.entries[rk]
                    if type(st) ~= "table" then
                        container.entries[rk] = { status = "review" }
                        lockedOtherCreated[#lockedOtherCreated + 1] = rk
                    elseif (st.status == nil or st.status == "pending" or st.status == "unclaimed") and not st.resolution then
                        lockedOtherPrevStatus[rk] = st.status
                        st.status = "review"
                    end
                end
            end
        end
    end

    local anyUncertain = false
    for _, ev in pairs(container.entries) do
        if type(ev) == "table" and (ev.status == "review" or ev.status == "attempting") then
            anyUncertain = true
            break
        end
    end
    container.status = anyUncertain and "review" or "pending"

    if isVehicleLegacySlot then
        if paid then
            row.legacy = row.legacy or {}
            row.legacy.starterVehicleBlocked = true
            row.skippedTasks = row.skippedTasks or {}
            local chIdx = tonumber(row.chapterIdx) or 1
            local tIdx = tonumber(row.taskIdx) or 1
            if chIdx < 3 or (chIdx == 3 and tIdx == 1) then
                row.skippedTasks["hb_03_01"] = true
            end
            local allSettled = true
            for idx, rDef in ipairs(container.rewards or {}) do
                local rk = rDef.key or rDef.id or ("r_" .. idx)
                local st = container.entries[rk]
                if not st or (st.status ~= "done" and st.status ~= "blocked_already_issued") then
                    allSettled = false
                    break
                end
            end
            if allSettled then
                row.legacy.pendingRewards[taskId] = nil
                advanceCursor(row, S.cfg)
            end
        elseif not anyUncertain then
            reconcileMigratedVehicleEntitlement(row, S.cfg)
            advanceCursor(row, S.cfg)
        end
    end

    local saved, sErr = Store.save(row)
    if not saved then
        if createdEntry then
            container.entries[slotId] = nil
        else
            entry.status = prevEntryStatus
            entry.resolution = prevResolution
        end
        for _, rk in ipairs(lockedOtherCreated) do
            container.entries[rk] = nil
        end
        for rk, stVal in pairs(lockedOtherPrevStatus) do
            if type(container.entries[rk]) == "table" then
                container.entries[rk].status = stVal
            end
        end
        container.status = prevContainerStatus
        if isLegacy and row.legacy and row.legacy.pendingRewards then
            row.legacy.pendingRewards[taskId] = prevPendingEntry
            row.legacy.starterVehicleBlocked = prevVehicleBlocked
        end
        if row.skippedTasks then row.skippedTasks["hb_03_01"] = prevSkipped0301 end
        row.chapterIdx = prevChIdx
        row.taskIdx = prevTaskIdx
        row.activeProgress = prevProg
        row.reward = prevReward
        error("storage_error:" .. tostring(sErr))
    end
    -- Rev 3.4: Do NOT clear account-wide row.recoveryLock here; single-slot resolution only covers this slot.
    dirty[row.account] = nil
    pushStatus(player, row, "reward_resolved")
    print("[Handbook] resolveReward " .. tostring(row.account) .. "/" .. tostring(taskId) .. "/" .. tostring(slotId) .. " paid=" .. tostring(paid) .. " legacy=" .. tostring(isLegacy) .. " ref=" .. reference)
    return true
end

-- Rev 3.4: Explicit server-only admin interface to lift account-wide recoveryLock after full audit.
function S.clearRecoveryLock(player, reference)
    assert(type(reference) == "string" and #reference >= 3 and #reference <= 240, "audit reference required")
    local row = assert(S.account(player))
    assert(not locks[row.account], "busy")

    local prevLock = row.recoveryLock
    row.recoveryLock = nil

    local saved, sErr = Store.save(row)
    if not saved then
        row.recoveryLock = prevLock
        error("storage_error:" .. tostring(sErr))
    end
    dirty[row.account] = nil
    pushStatus(player, row, "reward_resolved")
    print("[Handbook] clearRecoveryLock " .. tostring(row.account) .. " ref=" .. reference)
    return true
end


-- P0-4: QuestBridge compatibility surface (minimal, zero polling)
function S.registerRewardProvider(name, handler)
    return Rewards.registerProvider(name, handler)
end

function S.captureEvent(player, kind, source)
    if not player or not S.cfg or not S.cfg.enabled then return {} end
    local row = S.account(player)
    if not row then return {} end
    local active = S.activeTasks(row, S.cfg)
    local out = {}
    for _, def in ipairs(active) do
        local obj = def.objective
        if obj and type(obj.events) == "table" and Core.inList(obj.events, kind) then
            out[#out + 1] = { taskId = def.id }
        end
    end
    return out
end

function S.canConsumeEvents(player)
    if not player or not S.cfg or not S.cfg.enabled then return false end
    local id = Identity.identity(player)
    if not id or locks[id] then return false end
    return true
end


-- P1-8 & P1-01: Flush dirty progress on disconnect; preserve dirty cache on save failure so progress is never lost.
function S.onPlayerDisconnect(player)
    if not player then return end
    local id = Identity.identity(player)
    if not id then return end
    locks[id] = nil
    rates[id] = nil
    if dirty[id] and cache[id] then
        local ok, saved, err = pcall(Store.save, cache[id])
        if not (ok and saved) then
            -- Mark disconnect-save-failed so first valid reconnect access retries immediately.
            saveRetryAt[id] = 0
            local now = nowSec()
            if not saveErrLogAt[id] or (now - saveErrLogAt[id]) >= 60 then
                saveErrLogAt[id] = now
                print("[Handbook] disconnect save failed, preserving dirty cache account=" .. tostring(id)
                    .. " err=" .. tostring(ok and err or saved))
            end
            return
        end
    end
    clearDirty(id)
    cache[id] = nil
end

local function onClientCommand(module, command, player, args)
    if module ~= Core.MODULE or not player then return end
    local id = Identity.identity(player)
    if not id then
        return sendToPlayer(player, "status", { error = "identity_unavailable" })
    end
    local now = nowMs()
    local rate = rates[id] or {}; rates[id] = rate
    local rKey = (command == "status") and "status" or "action"
    if rate[rKey] and now >= rate[rKey] and (now - rate[rKey]) < 250 then return end
    rate[rKey] = now

    local row, err = S.account(player)
    if not row then
        return sendToPlayer(player, "status", { error = err or "unavailable" })
    end

    if command == "attention" then
        if checkActiveState(player, row, S.cfg) then
            local saved = Store.save(row)
            if saved then clearDirty(row.account) else dirty[row.account] = true end
        end
        local view = S.buildView(row, S.cfg)
        return sendToPlayer(player, "attention", {
            configured = true,
            enabled = S.cfg.enabled == true,
            claimableCount = view.claimableCount or 0,
        })
    elseif command == "status" or command == "confirm" then
        if checkActiveState(player, row, S.cfg) then
            local saved = Store.save(row)
            if saved then clearDirty(row.account) else dirty[row.account] = true end
        end
        return pushStatus(player, row, command == "confirm" and "confirmed" or nil)
    elseif command == "claim" or command == "start" then
        local tid = type(args) == "table" and args.taskId or nil
        if not tid and command == "start" then tid = "hb_01_01" end
        return S.claimTask(player, tid)
    elseif command == "claim_legacy" then
        local lid = type(args) == "table" and args.legacyId or nil
        return S.claimLegacy(player, lid)
    elseif command == "recheck_legacy" then
        local lid = type(args) == "table" and args.legacyId or nil
        return S.recheckLegacy(player, lid)
    elseif command == "submit" then
        local tid = type(args) == "table" and args.taskId or nil
        return S.submitTurnIn(player, tid)
    end
end

-- Subscribe to REAL MAC_ActionCore with exact (kind, id) hasInterest signature (P0-3)
if Actions and type(Actions.subscribe) == "function" then
    Actions.subscribe("mainline", {
        hasInterest = function(kind, id)
            if not S.cfg or not S.cfg.enabled then return false end
            if kind == "CRAFT_RECIPE" then
                return id == nil or id == "Base.MakeAutomaticDoorController" or id == "MakeAutomaticDoorController"
            end
            return false
        end,
        onEvent = function(player, event)
            return S.onEvent(player, event)
        end,
        onBehavior = function(player, kind, id, amount)
            if kind == "CRAFT_RECIPE" then
                S.onEvent(player, {
                    type = "CRAFT_RECIPE",
                    amount = amount or 1,
                    data = { recipe = tostring(id or "") },
                    committed = true,
                })
            end
        end,
        onKill = function(player, zombie)
            S.onKill(player, zombie)
        end,
    })
end

-- Subscribe to KillRouter for lethal weapon tracking (P1-1) and standalone fallback
if KillRouter and type(KillRouter.subscribe) == "function" then
    KillRouter.subscribe("mainline_legacy", {
        onCreate = function(zombie)
            if zombie then lastWeaponByZombie[zombie] = nil; countedKills[zombie] = nil end
        end,
        onWeaponHit = function(attacker, target, weapon)
            if not target then return end
            if type(instanceof) == "function" then
                if not instanceof(target, "IsoZombie") then return end
            end
            -- P1-02: Always clear prior weapon attribution for this zombie BEFORE checking
            -- attacker, weapon, or task state (nil weapon / melee / non-09-03 never leave stale records).
            lastWeaponByZombie[target] = nil
            if not attacker or not weapon then return end
            if not S.cfg and not S.initialize() then return end
            if not S.cfg.enabled then return end
            local row = S.account(attacker)
            if not row then return end
            local ch = currentChapter(row, S.cfg)
            if not ch or not ch.available or ch.parallelMode == "chapter_parallel" then return end
            local tid = ch.tasks[row.taskIdx]
            local def = tid and S.cfg.tasks[tid] or nil
            if not def or not def.objective or def.objective.type ~= "KILL_ZOMBIE_FIREARM" then return end
            local okR, ranged = pcall(function() return weapon.isRanged and weapon:isRanged() == true end)
            lastWeaponByZombie[target] = { player = attacker, ranged = (okR and ranged == true) }
        end,
        onDead = function(zombie)
            if not zombie then return end
            local lethal = lastWeaponByZombie[zombie]
            if lethal and lethal.player then
                S.onKill(lethal.player, zombie)
            end
            lastWeaponByZombie[zombie] = nil
        end,
    })
end

VehicleClaim.install(confirmedVehicleClaim)
if Transport and type(Transport.registerServer) == "function" then Transport.registerServer(Core.MODULE, onClientCommand, S.initialize) end
if Events and Events.OnClientCommand then Events.OnClientCommand.Add(onClientCommand) end
if Events and Events.OnServerStarted then Events.OnServerStarted.Add(S.initialize) end
if Events and Events.OnGameStart then Events.OnGameStart.Add(S.initialize) end
if Events and Events.OnPlayerDisconnect then Events.OnPlayerDisconnect.Add(S.onPlayerDisconnect) end

function S._resetForTests()
    cache = {}
    dirty = {}
    locks = {}
    rates = {}
    saveErrLogAt = {}
    saveRetryAt = {}
    lastWeaponByZombie = setmetatable({}, { __mode = "k" })
    countedKills = setmetatable({}, { __mode = "k" })
    S.cfg = nil
    S.configError = nil
end

return S
