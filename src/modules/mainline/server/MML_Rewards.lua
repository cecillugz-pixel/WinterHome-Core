-- WinterHome Survivor Handbook V3.2 idempotent reward distributor (Rev 3.4).
-- Enforces strict pre-save and post-save persistence safety (P0-7),
-- preserves full error codes from MAC_RewardGrant (P1-1),
-- supports QuestBridge (p, key, reward) grant/lookup semantics (P0-4),
-- resolves AnimalHusbandry via global MewrenAH.Assets (P0-8),
-- separates safe recheckOnly from grantAll, and enforces persistent recoveryLock guard
-- without allowing single-slot resolution to unlock unaudited rewards.
if isClient and isClient() then return {} end

local Grant = require "MewrenActivity/MAC_RewardGrant"

MML_Rewards = MML_Rewards or {}
local R = MML_Rewards

R.providers = R.providers or {}

-- Explicit preflight / no-mutation failure reasons that are safe to retry (never enter review).
local RETRYABLE_ERRORS = {
    bank_unavailable = true,
    balance_full = true,
    inventory_error = true,
    inventory_full = true,
    not_enough_space = true,
    item_error = true,
    item_unavailable = true,
    service_unavailable = true,
    max_claimed = true,
    fluid_fill_failed = true,
    archive_write_failed = true,
}

function R.registerProvider(name, handler)
    assert(type(name) == "string" and #name > 0 and type(handler) == "table" and type(handler.grant) == "function",
        "invalid reward provider")
    R.providers[name] = handler
end

-- M1-R2: Shared lookup via Core/WH_Currency authoritative receipt store (returns "done" | "unpaid" | "review").
local function lookupWhgReceipt(player, key)
    local ok, cur = pcall(require, "Core/WH_Currency")
    if not ok or type(cur) ~= "table" or type(cur.lookupReceipt) ~= "function" then
        return "review"
    end
    local okL, status, receipt = pcall(cur.lookupReceipt, player, key)
    if not okL then return "review" end
    if status == "done" then return "done", receipt or key end
    if status == "unpaid" then return "unpaid" end
    return "review"
end

-- Built-in provider: WeaponsGrowth Recipe Pages (idempotent account currency + receipt lookup)
R.registerProvider("whg_recipe_pages", {
    lookup = lookupWhgReceipt,
    grant = function(player, key, entry)
        local ok, svc = pcall(require, "WHG_R1Service")
        if not ok or type(svc) ~= "table" or type(svc.grantRecipePages) ~= "function" then
            return false, "service_unavailable"
        end
        local granted, err = svc.grantRecipePages(player, entry.amount, key)
        if not granted then return false, err or "grant_failed" end
        return true, key
    end,
})

-- Built-in provider: WeaponsGrowth Research Data (idempotent account currency + receipt lookup)
R.registerProvider("whg_research_data", {
    lookup = lookupWhgReceipt,
    grant = function(player, key, entry)
        local ok, svc = pcall(require, "WHG_R1Service")
        if not ok or type(svc) ~= "table" or type(svc.grantResearch) ~= "function" then
            return false, "service_unavailable"
        end
        local granted, err = svc.grantResearch(player, entry.amount, key)
        if not granted then return false, err or "grant_failed" end
        return true, key
    end,
})

-- Built-in provider: Permanent Special Title (bonus = 0, no combat stats)
R.registerProvider("wh_title", {
    grant = function(player, key, entry)
        local ok, prog = pcall(require, "WinterHome/WH_Progress")
        if not ok or type(prog) ~= "table" or type(prog.grantSystemTitle) ~= "function" then
            return false, "service_unavailable"
        end
        local p = entry.params or {}
        local granted, code = prog.grantSystemTitle(player, p.board or "special", p.rank or 7, key)
        if not granted then return false, code or "grant_failed" end
        return true, code
    end,
})

-- Built-in provider: Claimed Chicken via global MewrenAH.Assets (P0-8 fix: never assumes require() returns table)
local function resolveAnimalAssets()
    if MewrenAH and type(MewrenAH.Assets) == "table" then return MewrenAH.Assets end
    pcall(require, "MewrenAH_AnimalAssetsServer")
    if MewrenAH and type(MewrenAH.Assets) == "table" then return MewrenAH.Assets end
    return nil
end

R.registerProvider("animal_chicken", {
    lookup = function(player, key)
        local ah = resolveAnimalAssets()
        if not ah or type(ah.lookupGrantedAnimal) ~= "function" then return "review" end
        return ah.lookupGrantedAnimal(player, key)
    end,
    grant = function(player, key, entry)
        local ah = resolveAnimalAssets()
        if not ah or type(ah.grantClaimedAnimal) ~= "function" then
            return false, "service_unavailable"
        end
        local p = entry.params or {}
        local granted, res = ah.grantClaimedAnimal(player, p.animalType or "hen", p.breed or "rhodeisland", key)
        if not granted then return false, res or "grant_failed" end
        return true, res
    end,
})

local function isVehicleTicketEntry(entry)
    return entry and (entry.key == "starter_vehicle" or entry.item == "YeseMarket.VehicleTicket")
end

local function isUncertainLegacyVehicle(row)
    local p = type(row) == "table" and type(row.legacy) == "table"
        and type(row.legacy.pendingRewards) == "table"
        and row.legacy.pendingRewards["main_02_01"] or nil
    if type(p) ~= "table" then return false end
    if p.status == "review" or p.status == "attempting" then return true end
    if type(p.entries) == "table" then
        for _, ev in pairs(p.entries) do
            local est = type(ev) == "table" and ev.status or nil
            if est == "review" or est == "attempting" then return true end
        end
    end
    return false
end

local function isCasinoTicketEntry(entry)
    return entry and (entry.provider == "casino_ticket" or entry.key == "casino_ticket" or entry.key == "ticket")
end

local function buildReceiptId(row, taskId, key, isLegacy)
    if isLegacy then
        return string.format("%s:%s:%s", tostring(row.account), tostring(taskId), tostring(key))
    end
    return string.format("hb:%s:%s:%s", tostring(row.account), tostring(taskId), tostring(key))
end

local function persistChecked(saveFn)
    if not saveFn then return true, nil end
    local ok, saved, err = pcall(saveFn)
    if not ok then return false, tostring(saved) end
    if saved ~= true then return false, tostring(err or "storage_error") end
    return true, nil
end

-- Rev 3.3: Safe receipt-only recheck for legacy review rewards.
-- Checks ONLY review/attempting slots via provider lookup; NEVER grants any pending slots.
function R.recheckOnly(player, row, taskId, rewardDefs, rewardState, saveFn, isLegacy)
    if type(rewardDefs) ~= "table" or #rewardDefs == 0 then
        return true, "legacy_rechecked_settled"
    end
    rewardState.entries = rewardState.entries or {}

    local prevStatus = rewardState.status
    local prevEntries = {}
    for k, v in pairs(rewardState.entries) do
        if type(v) == "table" then
            prevEntries[k] = { status = v.status, resolution = v.resolution }
        end
    end
    local prevCasinoBlocked = row.legacy and row.legacy.casinoTicketBlocked or nil

    local changed = false
    local hasReview = false
    local hasPending = false
    local containerUncertain = (rewardState.status == "attempting" or rewardState.status == "review")

    for idx, entry in ipairs(rewardDefs) do
        local key = entry.key or entry.id or ("r_" .. idx)
        local st = rewardState.entries[key]
        if type(st) ~= "table" then
            st = { status = containerUncertain and rewardState.status or "pending" }
            rewardState.entries[key] = st
            if containerUncertain then changed = true end
        elseif containerUncertain and (st.status == nil or st.status == "pending" or st.status == "unclaimed") and not st.resolution then
            st.status = rewardState.status
            changed = true
        end

        if st.status == "done" or st.status == "blocked_already_issued" then
            -- Already settled
        elseif st.status == "review" or st.status == "attempting" then
            local receiptId = buildReceiptId(row, taskId, key, isLegacy)
            local prov = entry.provider and R.providers[entry.provider] or nil
            if prov and type(prov.lookup) == "function" then
                local okL, lStatus = pcall(prov.lookup, player, receiptId, entry)
                if okL and (lStatus == "done" or lStatus == true) then
                    st.status = "done"
                    changed = true
                    if isCasinoTicketEntry(entry) then
                        row.legacy = row.legacy or {}
                        row.legacy.casinoTicketBlocked = true
                    end
                else
                    st.status = "review"
                    hasReview = true
                end
            else
                st.status = "review"
                hasReview = true
            end
        else
            -- pending / unclaimed: NEVER grant during recheckOnly!
            hasPending = true
        end
    end

    local nextStatus
    if hasReview then
        nextStatus = "review"
    elseif hasPending then
        nextStatus = "pending"
    else
        nextStatus = "done"
    end
    if rewardState.status ~= nextStatus then
        rewardState.status = nextStatus
        changed = true
    end

    if changed then
        local postOk, postErr = persistChecked(saveFn)
        if not postOk then
            rewardState.status = prevStatus
            for k, v in pairs(rewardState.entries) do
                local old = prevEntries[k]
                if old then
                    v.status = old.status
                    v.resolution = old.resolution
                else
                    rewardState.entries[k] = nil
                end
            end
            if row.legacy then row.legacy.casinoTicketBlocked = prevCasinoBlocked end
            return false, "storage_error:" .. tostring(postErr)
        end
    end

    if hasReview then
        return false, "review_required"
    elseif hasPending then
        return true, "legacy_rechecked_ready"
    end
    return true, "legacy_rechecked_settled"
end

-- Grants all entries in `rewardDefs` into `rewardState` ({status, entries}) with strict durability.
-- Rev 3.4: When recoveredGuard is true (persistent row.recoveryLock), unaudited pending entries
-- are never blindly granted without authoritative lookup confirmation (single-slot admin resolution
-- only unblocks that audited slot via st.resolution, never the rest of the account).
function R.grantAll(player, row, taskId, rewardDefs, rewardState, saveFn, isLegacy, recoveredGuard)
    if type(rewardDefs) ~= "table" or #rewardDefs == 0 then
        return true, "done"
    end
    rewardState.entries = rewardState.entries or {}

    local allDone = true
    local hasReview = false
    local grantedAny = false
    local blockedAny = false
    local lastErr = nil
    local containerUncertain = (rewardState.status == "attempting" or rewardState.status == "review")

    for idx, entry in ipairs(rewardDefs) do
        local key = entry.key or entry.id or ("r_" .. idx)
        local st = rewardState.entries[key]
        if type(st) ~= "table" then
            st = { status = containerUncertain and rewardState.status or "pending" }
            rewardState.entries[key] = st
        elseif containerUncertain and (st.status == nil or st.status == "pending" or st.status == "unclaimed") and not st.resolution then
            st.status = rewardState.status
        end

        if st.status == "done" then
            -- Already granted; skip cleanly (idempotent)
        elseif st.status == "blocked_already_issued" then
            -- Preserve already_issued return semantics across repeat calls
            blockedAny = true
        else
            -- P0-2 defensive normalization: legacy "unclaimed" is always grantable as "pending"
            if st.status == "unclaimed" then st.status = "pending" end

            if (not isLegacy) and isVehicleTicketEntry(entry) and isUncertainLegacyVehicle(row) then
                hasReview = true
                allDone = false
                lastErr = "review_required"
            elseif isVehicleTicketEntry(entry) and row.legacy and row.legacy.starterVehicleBlocked then
                st.status = "blocked_already_issued"
                blockedAny = true
                print("[Handbook] starter vehicle ticket blocked_already_issued account=" .. tostring(row.account) .. " task=" .. tostring(taskId))
            elseif (not isLegacy) and isCasinoTicketEntry(entry) and row.legacy and row.legacy.casinoTicketBlocked then
                st.status = "blocked_already_issued"
                blockedAny = true
            else
                local receiptId = buildReceiptId(row, taskId, key, isLegacy)

                -- Rev 3.4 persistent rollback guard: unless this specific slot carries an admin resolution,
                -- require authoritative lookup confirmation or hold in review.
                if recoveredGuard and st.status == "pending" and not st.resolution then
                    local prov = entry.provider and R.providers[entry.provider] or nil
                    if prov and type(prov.lookup) == "function" then
                        local okL, lStatus = pcall(prov.lookup, player, receiptId, entry)
                        if okL and (lStatus == "done" or lStatus == true) then
                            st.status = "done"
                            if isCasinoTicketEntry(entry) then
                                row.legacy = row.legacy or {}
                                row.legacy.casinoTicketBlocked = true
                            end
                        elseif okL and lStatus == "unpaid" then
                            -- Authoritative provider explicitly confirmed unpaid; safe to proceed
                        else
                            st.status = "review"
                            hasReview = true
                            allDone = false
                            lastErr = "review_required"
                        end
                    else
                        st.status = "review"
                        hasReview = true
                        allDone = false
                        lastErr = "review_required"
                    end
                end

                if st.status == "attempting" or st.status == "review" then
                    local wasReview = (st.status == "review")
                    local prov = entry.provider and R.providers[entry.provider] or nil
                    if prov and type(prov.lookup) == "function" then
                        local okL, lStatus = pcall(prov.lookup, player, receiptId, entry)
                        if okL and (lStatus == "done" or lStatus == true) then
                            st.status = "done"
                            if isCasinoTicketEntry(entry) then
                                row.legacy = row.legacy or {}
                                row.legacy.casinoTicketBlocked = true
                            end
                        elseif (not wasReview) and okL and lStatus == "unpaid" then
                            st.status = "pending"
                        else
                            st.status = "review"
                            hasReview = true
                            allDone = false
                            lastErr = "review_required"
                        end
                    else
                        st.status = "review"
                        hasReview = true
                        allDone = false
                        lastErr = "review_required"
                    end
                end

                if st.status == "pending" then
                    -- P0-7: Durable pre-write BEFORE mutating any currency/item/provider!
                    st.status = "attempting"
                    local preOk, preErr = persistChecked(saveFn)
                    if not preOk then
                        st.status = "pending"
                        return false, "storage_error:" .. tostring(preErr)
                    end

                    -- P1-1: Capture ALL return values (ok, res, errCode, uncertain)
                    local ok, res, errCode, uncertain
                    if entry.currency then
                        ok, res, errCode, uncertain = pcall(Grant.grantCurrency, player, entry.currency, entry.amount, receiptId)
                    elseif entry.item then
                        ok, res, errCode, uncertain = pcall(Grant.grantItem, player, entry)
                    elseif entry.provider then
                        local prov = R.providers[entry.provider]
                        if not prov then
                            ok, res, errCode = true, false, "service_unavailable"
                        else
                            ok, res, errCode, uncertain = pcall(prov.grant, player, receiptId, entry)
                        end
                    else
                        ok, res, errCode = true, false, "invalid_reward_entry"
                    end

                    if ok and res == true then
                        st.status = "done"
                        grantedAny = true
                        if isVehicleTicketEntry(entry) then
                            row.legacy = row.legacy or {}
                            row.legacy.starterVehicleBlocked = true
                        elseif isCasinoTicketEntry(entry) then
                            row.legacy = row.legacy or {}
                            row.legacy.casinoTicketBlocked = true
                        end
                    else
                        local reason = (not ok and tostring(res)) or tostring(errCode or "grant_failed")
                        if ok and not uncertain and RETRYABLE_ERRORS[reason] then
                            st.status = "pending"
                        else
                            st.status = "review"
                            hasReview = true
                        end
                        allDone = false
                        lastErr = reason
                    end
                end
            end
        end
    end

    if allDone then
        rewardState.status = "done"
    else
        rewardState.status = hasReview and "review" or "pending"
    end

    -- P0-7: Post-write durability check - NEVER report success if save fails!
    local postOk, postErr = persistChecked(saveFn)
    if not postOk then
        return false, "storage_error:" .. tostring(postErr)
    end

    if allDone then
        if blockedAny and not grantedAny then
            return true, "already_issued"
        end
        return true, "done"
    end
    return false, lastErr or "reward_pending"
end

return R
