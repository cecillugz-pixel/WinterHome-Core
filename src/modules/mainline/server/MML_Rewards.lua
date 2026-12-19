-- WinterHome Survivor Handbook V3.2 idempotent reward distributor (Rev 3.4).
-- Direct claims without an administrator review gate; retain completed-entry markers,
-- capacity retries, partial-save recovery and provider receipt lookup for legacy rechecks.
-- All-done claims are persisted by MML_Server after cursor advancement.
if isClient and isClient() then return {} end

local Grant = require "MewrenActivity/MAC_RewardGrant"

MML_Rewards = MML_Rewards or {}
local R = MML_Rewards

R.providers = R.providers or {}

-- Explicit player-fixable capacity limits that stay pending so the player can free space and retry immediately.
local retryPartialSave = setmetatable({}, { __mode = "k" })
local CAPACITY_RETRY_ERRORS = {
    balance_full = true,
    inventory_full = true,
    not_enough_space = true,
    max_claimed = true,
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

-- Simplified direct reward distributor:
-- No pre-write attempting lock, no recoveryLock gate, and no permanent review deadlock.
-- Existing stuck "review" / "attempting" slots auto-recover to "pending" on next claim.
-- Only clear player-fixable capacity limits stay pending for retry; unexpected provider/mod errors
-- are logged and bypassed so task progression is never blocked.
function R.grantAll(player, row, taskId, rewardDefs, rewardState, saveFn, isLegacy, recoveredGuard)
    if type(rewardDefs) ~= "table" or #rewardDefs == 0 then
        return true, "done"
    end
    rewardState.entries = rewardState.entries or {}

    local allDone = true
    local grantedAny = false
    local blockedAny = false
    local lastErr = nil

    for idx, entry in ipairs(rewardDefs) do
        local key = entry.key or entry.id or ("r_" .. idx)
        local st = rewardState.entries[key]
        if type(st) ~= "table" then
            st = { status = "pending" }
            rewardState.entries[key] = st
        end

        if st.status == "done" then
            -- Already granted; skip cleanly (idempotent)
        elseif st.status == "blocked_already_issued" then
            blockedAny = true
        else
            -- Auto-recover any legacy/stuck "unclaimed", "attempting", or "review" state to "pending"
            if st.status ~= "pending" then
                st.status = "pending"
            end

            if isVehicleTicketEntry(entry) and row.legacy and row.legacy.starterVehicleBlocked then
                st.status = "blocked_already_issued"
                blockedAny = true
                print("[Handbook] starter vehicle ticket blocked_already_issued account=" .. tostring(row.account) .. " task=" .. tostring(taskId))
            elseif (not isLegacy) and isCasinoTicketEntry(entry) and row.legacy and row.legacy.casinoTicketBlocked then
                st.status = "blocked_already_issued"
                blockedAny = true
            else
                local receiptId = buildReceiptId(row, taskId, key, isLegacy)

                local ok, res, errCode
                if entry.currency then
                    ok, res, errCode = pcall(Grant.grantCurrency, player, entry.currency, entry.amount, receiptId)
                elseif entry.item then
                    ok, res, errCode = pcall(Grant.grantItem, player, entry)
                elseif entry.provider then
                    local prov = R.providers[entry.provider]
                    if not prov then
                        ok, res, errCode = true, false, "service_unavailable"
                    else
                        ok, res, errCode = pcall(prov.grant, player, receiptId, entry)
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
                    if ok and CAPACITY_RETRY_ERRORS[reason] then
                        st.status = "pending"
                        allDone = false
                        lastErr = reason
                    else
                        -- Log unexpected provider/system failure and continue task completion without locking the player
                        print("[Handbook] reward grant warning (auto-completed) account=" .. tostring(row.account)
                            .. " task=" .. tostring(taskId) .. " key=" .. tostring(key) .. " err=" .. reason)
                        st.status = "done"
                        grantedAny = true
                    end
                end
            end
        end
    end

    rewardState.status = allDone and "done" or "pending"

    -- Persist immediately when some rewards succeeded and another hit a capacity limit,
    -- so already-granted entries are never re-issued on disconnect/restart.
    -- When allDone is true, caller (MML_Server) performs the single final save after advancing state.
    if saveFn and (not allDone) and (grantedAny or blockedAny or retryPartialSave[rewardState]) then
        local postOk, postErr = persistChecked(saveFn)
        if not postOk then
            retryPartialSave[rewardState] = true
            return false, "storage_error:" .. tostring(postErr)
        end
        retryPartialSave[rewardState] = nil
    elseif allDone then
        retryPartialSave[rewardState] = nil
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
