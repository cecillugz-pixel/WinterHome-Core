-- WinterHome Survivor Handbook V3.2 idempotent legacy v1 -> v2 save migrator.
-- Pure, deterministic, account-scoped migration; preserves unclaimed legacy rewards,
-- enforces hard vehicle-ticket anti-reissue constraint, and strips legacy snapshot bloat.
if isClient and isClient() then return {} end

local Core = require "MewrenActivity/Mainline/MML_Core"

MML_Migration = MML_Migration or {}
local M = MML_Migration

-- Fallback legacy reward definitions (used only if a completed-but-unclaimed v1 task lacks definition.rewards).
-- Uses IGUI_ localization keys so no hardcoded player-facing Chinese exists in Lua;
-- historical v1 saves that already carry definition.rewards keep their saved labels verbatim.
local LEGACY_REWARDS = {
    main_01_01 = { { key = "starter_knife", label = "IGUI_MewrenMainline_LegacyLabel_Knife", item = "Base.HuntingKnife", amount = 1 } },
    main_01_02 = { { key = "starter_cans", label = "IGUI_MewrenMainline_LegacyLabel_Beans", item = "Base.TinnedBeans", amount = 2 } },
    main_01_03 = { { key = "winter_coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 80 } },
    main_02_01 = { { key = "starter_vehicle", label = "IGUI_MewrenMainline_LegacyLabel_VehicleTicket", item = "YeseMarket.VehicleTicket", vehicleScript = "Base.SmallCar", bindingKey = "mainline_starter_vehicle", amount = 1 } },
    main_02_02 = { { key = "winter_coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 30 } },
    main_02_03 = { { key = "winter_coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 40 }, { key = "corned_beef", label = "IGUI_MewrenMainline_LegacyLabel_CornedBeef", item = "Base.CannedCornedBeef", amount = 1 } },
    main_02_04 = { { key = "winter_coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 30 } },
    main_02_05 = { { key = "winter_coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 30 } },
    main_03_01 = { { key = "winter_coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 90 } },
    main_03_02 = { { key = "winter_coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 100 } },
    main_03_03 = { { key = "winter_coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 110 } },
    wh4_casino_01 = { { key = "coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 200 }, { key = "bonus", label = "IGUI_MewrenMainline_LegacyLabel_BonusChips", provider = "casino_bonus", amount = 20 } },
    wh4_casino_02 = { { key = "bonus", label = "IGUI_MewrenMainline_LegacyLabel_BonusChips", provider = "casino_bonus", amount = 40 } },
    wh4_casino_03 = { { key = "coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 50 } },
    wh4_casino_04 = { { key = "bonus", label = "IGUI_MewrenMainline_LegacyLabel_BonusChips", provider = "casino_bonus", amount = 40 } },
    wh4_casino_05 = { { key = "bonus", label = "IGUI_MewrenMainline_LegacyLabel_BonusChips", provider = "casino_bonus", amount = 50 } },
    wh4_casino_06 = { { key = "ticket", label = "IGUI_MewrenMainline_LegacyLabel_LuckyTicket", provider = "casino_ticket", amount = 1 } },
    wh4_casino_07 = { { key = "coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 50 } },
    wh4_casino_08 = { { key = "bonus", label = "IGUI_MewrenMainline_LegacyLabel_BonusChips", provider = "casino_bonus", amount = 50 } },
    wh4_casino_09 = { { key = "coins", label = "IGUI_MewrenMainline_LegacyLabel_WinterCoins", currency = "YeseMarket", amount = 100 }, { key = "bonus", label = "IGUI_MewrenMainline_LegacyLabel_BonusChips", provider = "casino_bonus", amount = 250 } },
}

local function normalizeLegacyRewards(legacyId, task)
    local src = (type(task) == "table" and type(task.definition) == "table" and type(task.definition.rewards) == "table" and #task.definition.rewards > 0)
        and task.definition.rewards or LEGACY_REWARDS[legacyId]
    if not src then return nil end
    local out = {}
    for _, r in ipairs(src) do
        local entry = Core.copy(r)
        entry.key = entry.key or entry.id
        if entry.key == "starter_vehicle" or entry.item == "YeseMarket.VehicleTicket" then
            entry.bindingKey = entry.bindingKey or "mainline_starter_vehicle"
        end
        out[#out + 1] = entry
    end
    return out
end

local function isTaskCompleted(task)
    if type(task) ~= "table" then return false end
    if task.completedAt ~= nil then return true end
    if task.reward and (task.reward.status == "done" or task.reward.status == "claimed") then return true end
    if type(task.definition) == "table" and type(task.definition.objective) == "table" then
        local obj = task.definition.objective
        if type(obj.goals) == "table" and #obj.goals > 0 and type(task.progress) == "table" then
            local allDone = true
            for _, g in ipairs(obj.goals) do
                local need = tonumber(g.amount) or 1
                local got = tonumber(task.progress[g.key]) or 0
                if got < need then allDone = false; break end
            end
            if allDone then return true end
        elseif obj.target and type(task.progress) == "table" then
            for _, v in pairs(task.progress) do
                if (tonumber(v) or 0) >= tonumber(obj.target) then return true end
            end
        end
    end
    return false
end

local function hasReceiptType(v1, evType)
    if type(v1.receipts) ~= "table" then return false end
    for _, rec in pairs(v1.receipts) do
        if type(rec) == "table" and rec.type == evType then return true end
    end
    return false
end

local function hasUnclaimedLegacyEntitlement(task)
    if not isTaskCompleted(task) then return false end
    local rw = type(task.reward) == "table" and task.reward or nil
    if not rw then return false end
    local st = rw.status or "unclaimed"
    if st == "done" or st == "claimed" then return false end
    return true
end

function M.newFresh(account, cfg)
    return {
        schemaVersion = Core.SCHEMA_VERSION,
        targetRevision = 2,
        releaseId = cfg and cfg.releaseId or Core.RELEASE_ID,
        account = tostring(account),
        seq = 0,
        started = false,
        chapterIdx = 1,
        taskIdx = 1,
        activeProgress = 0,
        ch8 = { done = {}, claimed = {}, flags = {} },
        reward = { status = "unclaimed", entries = {} },
        skippedChapters = {},
        skippedTasks = {},
        legacy = nil,
        receipts = {},
    }
end

-- Pure idempotent migration: returns (v2Row, migratedBoolean, errString)
function M.migrate(row, cfg, nowTs)
    if type(row) ~= "table" then return nil, false, "invalid_row" end
    if row.schemaVersion == Core.SCHEMA_VERSION then
        return row, false, nil
    end
    if row.schemaVersion ~= 1 then
        return nil, false, "unsupported_schema_" .. tostring(row.schemaVersion)
    end
    if type(cfg) ~= "table" or type(cfg.chapterOrder) ~= "table" then
        return nil, false, "invalid_config"
    end

    local tasks = type(row.tasks) == "table" and row.tasks or {}
    local chapters = type(row.chapters) == "table" and row.chapters or {}
    local branches = type(row.branches) == "table" and row.branches or {}
    local bindings = type(row.bindings) == "table" and row.bindings or {}

    local v2 = M.newFresh(row.account, cfg)
    v2.seq = tonumber(row.seq) or 0
    v2.started = row.started == true

    -- Hard Vehicle Ticket Constraint:
    -- Authoritative check on main_02_01.reward.entries.starter_vehicle.status == "done"
    -- or main_02_01.reward.status == "done" or existing vehicle binding.
    local m0201 = tasks.main_02_01
    local svEntry = m0201 and m0201.reward and m0201.reward.entries and m0201.reward.entries.starter_vehicle
    local vehicleDone = (svEntry and svEntry.status == "done")
        or (m0201 and m0201.reward and m0201.reward.status == "done")
        or (bindings.mainline_starter_vehicle ~= nil and tostring(bindings.mainline_starter_vehicle) ~= "")
    local m0201RwStatus = m0201 and m0201.reward and m0201.reward.status or nil
    local svStatus = svEntry and svEntry.status or nil
    local vehicleUncertain = (not vehicleDone) and (
        m0201RwStatus == "review" or m0201RwStatus == "attempting"
        or svStatus == "review" or svStatus == "attempting"
    )
    local vehicleUnclaimed = isTaskCompleted(m0201) and (not vehicleDone) and (not vehicleUncertain)

    local c06 = tasks.wh4_casino_06
    local ctEntry = c06 and c06.reward and c06.reward.entries and c06.reward.entries.ticket
    local ticketDone = (ctEntry and ctEntry.status == "done")
        or (c06 and c06.reward and c06.reward.status == "done")
        or (bindings.wh4_casino_ticket ~= nil and tostring(bindings.wh4_casino_ticket) ~= "")

    -- Preserve any completed-but-unclaimed / attempting / review legacy reward entitlements
    local pendingLegacy = {}
    for legacyId, task in pairs(tasks) do
        if hasUnclaimedLegacyEntitlement(task) then
            local rwDefs = normalizeLegacyRewards(legacyId, task)
            if rwDefs and #rwDefs > 0 then
                local existingEntries = {}
                if task.reward and type(task.reward.entries) == "table" then
                    for ek, ev in pairs(task.reward.entries) do
                        local cp = Core.copy(ev)
                        if type(cp) == "table" then
                            -- P0-2: Normalize legacy "unclaimed" -> "pending"; preserve done/attempting/review semantics
                            if cp.status == nil or cp.status == "unclaimed" then
                                cp.status = "pending"
                            end
                        end
                        existingEntries[ek] = cp
                    end
                end
                -- Keep review/attempting status intact so uncertain historical transactions are never auto-duplicated
                local rwStatus = (task.reward and task.reward.status) or "pending"
                if rwStatus == "unclaimed" then rwStatus = "pending" end
                if rwStatus == "attempting" or rwStatus == "review" then
                    for rIdx, rDef in ipairs(rwDefs) do
                        local rk = rDef.key or rDef.id or ("r_" .. rIdx)
                        if type(existingEntries[rk]) ~= "table" then
                            existingEntries[rk] = { status = rwStatus }
                        end
                    end
                end
                pendingLegacy[legacyId] = {
                    legacyId = legacyId,
                    title = (task.definition and task.definition.title) or legacyId,
                    status = rwStatus,
                    rewards = rwDefs,
                    entries = existingEntries,
                }
            end
        end
    end

    v2.legacy = {
        migratedFrom = row.releaseId or "winterhome_mainline_20261025_v3",
        migratedAt = nowTs or 0,
        starterVehicleBlocked = vehicleDone == true,
        casinoTicketBlocked = ticketDone == true,
        pendingRewards = pendingLegacy,
    }
    if bindings.mainline_starter_vehicle then
        v2.legacy.starterVehicleBinding = tostring(bindings.mainline_starter_vehicle)
    end
    if bindings.wh4_casino_ticket then
        v2.legacy.casinoTicketBinding = tostring(bindings.wh4_casino_ticket)
    end
    -- If v1 save proves the one-per-account starter vehicle ticket was already issued,
    -- mark hb_03_01 settled on migration so the player never sees a misleading claim button
    -- that would silently skip issuance. (Unclaimed v1 main_02_01 has vehicleDone == false
    -- and retains its full reward entitlement in v2.legacy.pendingRewards.)
    if vehicleDone == true or vehicleUncertain == true then
        v2.skippedTasks["hb_03_01"] = true
    end

    -- Helper to mark an entire V3.2 chapter as historically settled
    local function skipChapter(chNum)
        local chId = cfg.chapterOrder[chNum]
        if not chId then return end
        local already = false
        for _, id in ipairs(v2.skippedChapters) do
            if id == chId then already = true; break end
        end
        if not already then
            v2.skippedChapters[#v2.skippedChapters + 1] = chId
        end
        local ch = cfg.chapters[chId]
        if ch then
            for _, tid in ipairs(ch.tasks) do
                v2.skippedTasks[tid] = true
            end
        end
    end

    -- Determine legacy milestone progress
    local ch1Done = (chapters.chapter_01 and chapters.chapter_01.completedAt ~= nil)
        or (isTaskCompleted(tasks.main_01_01) and isTaskCompleted(tasks.main_01_02) and isTaskCompleted(tasks.main_01_03))
    local ch2Done = (chapters.chapter_02 and chapters.chapter_02.completedAt ~= nil)
        or (chapters.chapter_03 ~= nil) or (chapters.chapter_04 ~= nil)
    local ch3Done = (chapters.chapter_03 and chapters.chapter_03.completedAt ~= nil)
        or (chapters.chapter_04 ~= nil)
    local casinoBranch = branches.wh4_casino
    local casinoDone = (casinoBranch and casinoBranch.completedAt ~= nil)
        or isTaskCompleted(tasks.wh4_casino_09)

    if casinoDone then
        -- Approved rule: legacy casino branch complete -> skip V3.2 Chapters 1-5, start at Chapter 6 (06-01).
        for c = 1, 5 do skipChapter(c) end
        v2.chapterIdx = 6
        v2.taskIdx = 1
        v2.activeProgress = 0
        return v2, true, nil
    end

    if ch3Done then
        -- Legacy Ch 1-3 completed (including old 2-task Ch 3): skip V3.2 Chapters 1-3, no fuel backfill.
        for c = 1, 3 do skipChapter(c) end

        -- Check partial Ch 4 / wh4_casino progress
        local hasCasinoProgress = isTaskCompleted(tasks.wh4_casino_02)
            or isTaskCompleted(tasks.wh4_casino_03)
            or isTaskCompleted(tasks.wh4_casino_05)
            or isTaskCompleted(tasks.wh4_casino_07)

        -- Entering legacy Ch 4 means player already arrived at Outpost (04-01), NOT haircut (04-02).
        v2.skippedTasks["hb_04_01"] = true

        if hasCasinoProgress then
            -- Player already progressed into casino tasks: map verified casino tasks only (never NPC dialogues 01/04/06/08/09)
            if isTaskCompleted(tasks.wh4_casino_02) then v2.skippedTasks["hb_05_01"] = true end
            if isTaskCompleted(tasks.wh4_casino_03) then v2.skippedTasks["hb_05_02"] = true end
            if isTaskCompleted(tasks.wh4_casino_05) then v2.skippedTasks["hb_05_03"] = true end
            if isTaskCompleted(tasks.wh4_casino_07) then v2.skippedTasks["hb_05_04"] = true end
            -- Continue from Ch 4 haircut (04-02) if not yet skipped, so player can experience 04-02 then resume Ch 5 at first unskipped node
            v2.chapterIdx = 4
            v2.taskIdx = 2
            v2.activeProgress = 0
        else
            v2.chapterIdx = 4
            v2.taskIdx = 2
            v2.activeProgress = 0
        end
        return v2, true, nil
    end

    if ch2Done then
        -- Legacy Ch 1 & Ch 2 (Trade) done; currently in legacy Ch 3 (Safehouse & Vehicles)
        skipChapter(1)
        skipChapter(2)
        if vehicleDone or vehicleUncertain then
            v2.skippedTasks["hb_03_01"] = true
        elseif vehicleUnclaimed then
            -- Case 1: main_02_01 completed with unclaimed vehicle ticket -> single claim entry via normal hb_03_01.
            v2.skippedTasks["hb_03_01"] = nil
            if v2.legacy and v2.legacy.pendingRewards then
                v2.legacy.pendingRewards["main_02_01"] = nil
            end
        end
        if isTaskCompleted(tasks.main_02_02) then
            v2.skippedTasks["hb_03_02"] = true
            local p = tasks.main_02_02.progress
            if type(p) == "table" and (tonumber(p.claim_starter_vehicle) or 0) >= 1 then
                v2.skippedTasks["hb_03_03"] = true
            end
        end
        if isTaskCompleted(tasks.main_02_03) then v2.skippedTasks["hb_03_03"] = true end
        if isTaskCompleted(tasks.main_02_04) then v2.skippedTasks["hb_03_05"] = true end
        if isTaskCompleted(tasks.main_02_05) then v2.skippedTasks["hb_03_06"] = true end

        -- Find first unskipped task in Ch 3
        v2.chapterIdx = 3
        v2.taskIdx = 1
        local ch3 = cfg.chapters[cfg.chapterOrder[3]]
        for idx, tid in ipairs(ch3.tasks) do
            if not v2.skippedTasks[tid] then
                v2.taskIdx = idx
                break
            end
        end
        v2.activeProgress = (v2.taskIdx == 1 and vehicleUnclaimed) and 1 or 0
        return v2, true, nil
    end

    if ch1Done then
        -- Legacy Ch 1 done; currently in legacy Ch 2 (Trade: main_03_01, main_03_02, main_03_03)
        skipChapter(1)
        if isTaskCompleted(tasks.main_03_01) then v2.skippedTasks["hb_02_01"] = true end
        -- main_03_03 was sell OR buy order: only credit the proven order type from receipts!
        if isTaskCompleted(tasks.main_03_03) then
            if hasReceiptType(row, "MARKET_SELL_ORDER_PUBLISHED") then
                v2.skippedTasks["hb_02_02"] = true
            end
            if hasReceiptType(row, "MARKET_BUY_ORDER_PUBLISHED") then
                v2.skippedTasks["hb_02_03"] = true
            end
        end
        if isTaskCompleted(tasks.main_03_02) then v2.skippedTasks["hb_02_04"] = true end

        v2.chapterIdx = 2
        v2.taskIdx = 1
        local ch2 = cfg.chapters[cfg.chapterOrder[2]]
        for idx, tid in ipairs(ch2.tasks) do
            if not v2.skippedTasks[tid] then
                v2.taskIdx = idx
                break
            end
        end
        v2.activeProgress = 0
        return v2, true, nil
    end

    -- Still in Chapter 1
    if isTaskCompleted(tasks.main_01_01) then v2.skippedTasks["hb_01_01"] = true end
    if isTaskCompleted(tasks.main_01_02) then v2.skippedTasks["hb_01_02"] = true end
    if isTaskCompleted(tasks.main_01_03) then v2.skippedTasks["hb_01_03"] = true end

    v2.chapterIdx = 1
    v2.taskIdx = 1
    local ch1 = cfg.chapters[cfg.chapterOrder[1]]
    for idx, tid in ipairs(ch1.tasks) do
        if not v2.skippedTasks[tid] then
            v2.taskIdx = idx
            break
        end
    end

    -- Preserve partial kill progress on hb_01_02 if active
    if v2.chapterIdx == 1 and v2.taskIdx == 2 and tasks.main_01_02 and type(tasks.main_01_02.progress) == "table" then
        local kills = 0
        for _, v in pairs(tasks.main_01_02.progress) do
            if tonumber(v) and tonumber(v) > kills then kills = math.floor(tonumber(v)) end
        end
        local t0102 = cfg.tasks and cfg.tasks.hb_01_02 and cfg.tasks.hb_01_02.objective and tonumber(cfg.tasks.hb_01_02.objective.target) or 30
        v2.activeProgress = math.min(t0102, math.max(0, kills))
    end

    return v2, true, nil
end

return M
