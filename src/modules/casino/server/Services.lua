if isClient() then return end
local C=require "MewrenCasino/Config"
local E=require "MewrenCasino/Accounts"
require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tickets"
require "KnoxGamble/KG_Rewards"
local V={};C.Services=V
local TK=KnoxGamble.Tickets
local Quest=require "MewrenCasino/QuestBridge"
local Banner=require "Core/WH_NotifyServer"
function V.admin(p)
    if not p then return false end
    if not isServer() and not isClient() then return true end
    if YeseMarketServer and YeseMarketServer.IsFullAdmin then return YeseMarketServer.IsFullAdmin(p) end
    -- Same legacy permission compatibility branch as the supplied market; never trust client args.
    local ok,v=pcall(function() return p:getAccessLevel() end)
    return ok and v=="admin"
end
function V.near(p,service,args)
    if not p or p:isDead() or p:getVehicle() then return false end
    -- NPC tickets are an explicit entry type, never a prerequisite for other service points.
    -- A forged or expired ticket must not fall through to another entry's authorisation.
    if type(args)=="table" and (args.npcID~=nil or args.npcAction~=nil or args.npcTicket~=nil) then
        return type(V.NPCGuard)=="function" and V.NPCGuard(p,service,args)==true
    end
    -- Server-configured points allow future building/coordinate adapters to use the same business services.
    for _,point in ipairs(C.Config.servicePoints or {}) do
        if type(point)=="table" and type(point.x)=="number" and type(point.y)=="number"
            and type(point.z)=="number" and (not point.services or point.services[service])
            and math.floor(p:getZ())==point.z
            and (p:getX()-point.x)^2+(p:getY()-point.y)^2<=(point.radius or 2)^2 then return true end
    end
    return false
end
function V.give(p,fullType,configure)
    local item=instanceItem(fullType);if not item then return nil end
    if configure then configure(item:getModData(),item) end
    local inv=p:getInventory();inv:AddItem(item)
    if isServer() then pcall(function() sendAddItemToContainer(inv,item) end) end
    return item
end
function V.sync(p,item)
    if not p or not item then return false end
    if isServer() then
        local okNative, errNative = pcall(function()
            if type(item.getContainer)=="function" and item:getContainer()~=nil then
                syncItemModData(p,item)
            end
        end)
        if not okNative then
            print("[MewrenCasino] native item modData sync failed: " .. tostring(errNative))
        end
        -- Client mirror is cosmetic only; every action checks authoritative inventory/registry.
        -- Decoupled best-effort emit: must never throw after a committed transaction.
        local okEmit, errEmit = pcall(function()
            C.emit(p,"Mewren_Casino","ItemMetadata",{itemId=item:getID(),md=item:getModData()})
        end)
        if not okEmit then
            print("[MewrenCasino] item metadata emit failed: " .. tostring(errEmit))
            return false
        end
        return okNative
    end
    return true
end
function V.remove(item)
    local inv=item:getContainer();if not inv then return false end
    inv:Remove(item);if isServer() then pcall(function() sendRemoveItemFromContainer(inv,item) end) end
    return true
end
function V.find(p,id) return p:getInventory():getItemWithIDRecursiv(tonumber(id) or -1) end
function V.market(p)
    local S=YeseMarketServer
    if not S or type(S.PlayerData)~="function" or type(S.PlayerKey)~="function"
        or type(S.GetCoinsByKey)~="function" or type(S.AddCoinsByKey)~="function"
        or type(S.Transmit)~="function" then
        return nil,C.text("IGUI_MewrenCasino_Local_0055")
    end
    local ok,bucket,key=pcall(function()return S.PlayerData(p),S.PlayerKey(p)end)
    if not ok or type(bucket)~="table" or type(key)~="string" then
        return nil,C.text("IGUI_MewrenCasino_Local_0055")
    end
    local okBal,bal=pcall(S.GetCoinsByKey,key)
    if not okBal or type(bal)~="number" or bal<0 or bal~=bal then
        return nil,C.text("IGUI_MewrenCasino_Local_0055")
    end
    return bucket,key
end
-- Mutations run without yielding. The market persists its authoritative bucket on Transmit.
-- Marker stored on both sides permits restart reconciliation; conflicting snapshots are retained for review.
local CASINO_IDX_DOMAIN = "casino_ex_idx"
local casinoWorldSaveSeq = 0
local casinoSessionRefs = {}

if Events and Events.OnSave and Events.OnSave.Add then
    Events.OnSave.Add(function()
        casinoWorldSaveSeq = casinoWorldSaveSeq + 1
        -- P2-02 (R9): ModData is now persisted on disk; immediately clear in-memory session refs in O(1).
        casinoSessionRefs = {}
    end)
end

-- P1-01 (R9): Fail-closed recovery lock gate for ALL direct casino asset operations.
local function isCasinoAccountLocked(p, explicitAccKey)
    local okSt, WH_Storage = pcall(require, "Core/WH_Storage")
    if not okSt or type(WH_Storage) ~= "table" or type(WH_Storage.isAccountRecoveryLocked) ~= "function" then
        return true
    end
    local accKey = explicitAccKey
    if not accKey or accKey == "" then
        if p and YeseMarketServer and type(YeseMarketServer.PlayerKey) == "function"
                and type(YeseMarketServer.AccountNameFromKey) == "function" then
            local okK, mk = pcall(YeseMarketServer.PlayerKey, p)
            if okK and mk then
                local okA, ak = pcall(YeseMarketServer.AccountNameFromKey, mk)
                if okA and ak and ak ~= "" then accKey = ak end
            end
        end
        if (not accKey or accKey == "") and p and type(p.getUsername) == "function" then
            accKey = tostring(p:getUsername() or "")
        end
    end
    if not accKey or accKey == "" then return true end
    return WH_Storage.isAccountRecoveryLocked(accKey) == true
end

local function isRefCommittedInModData(a, m, r)
    local jRow = a and a.exchangeJournal and a.exchangeJournal[r] or nil
    local mRow = m and m.mcCasinoTransfers and m.mcCasinoTransfers[r] or nil
    return type(jRow) == "table"
        and jRow.committed == true
        and jRow.reviewPending ~= true
        and type(mRow) == "table"
        and mRow.committed == true
        and mRow.reviewPending ~= true
end

-- P1-02 & P2-01 (R8): Prune ONLY refs confirmed persisted in ModData (from prior session
-- WITHOUT needing recovery, or before last Events.OnSave), and simultaneously clean up
-- in-memory casinoSessionRefs so neither disk index nor memory grows unboundedly.
local function prunePersistedIndexRefs(idx, a, m, accKey, allowCrossSessionPrune, justRecoveredMap)
    if type(idx) ~= "table" or type(idx.refs) ~= "table" then return false, false end
    local pruned = false
    local hasRemaining = false
    local sessMap = casinoSessionRefs[accKey]
    for r, tag in pairs(idx.refs) do
        local isCurrentSession = (sessMap and sessMap[r] ~= nil) or (justRecoveredMap and justRecoveredMap[r] == true)
        local savedByWorldSave = (type(tag) == "number" and tag < casinoWorldSaveSeq and not (justRecoveredMap and justRecoveredMap[r] == true))
        local persistedBeforeRestart = (allowCrossSessionPrune and not isCurrentSession)
        if (savedByWorldSave or persistedBeforeRestart) and isRefCommittedInModData(a, m, r) then
            idx.refs[r] = nil
            if sessMap then sessMap[r] = nil end
            pruned = true
        else
            hasRemaining = true
        end
    end
    if sessMap then
        local hasSess = false
        for r in pairs(sessMap) do
            if idx.refs[r] == nil then sessMap[r] = nil else hasSess = true end
        end
        if not hasSess then
            casinoSessionRefs[accKey] = nil
        end
    end
    return pruned, hasRemaining
end

local function recordCasinoSettlementIndex(accKey, ref, a, m)
    local WH_Storage = require "Core/WH_Storage"
    local rec, err = WH_Storage.loadSingle(CASINO_IDX_DOMAIN, accKey)
    if err then return false, err end
    if rec ~= nil and (type(rec) ~= "table" or type(rec.refs) ~= "table") then
        return false, "corrupt_index"
    end
    local idx = rec or { refs = {} }
    prunePersistedIndexRefs(idx, a, m, accKey, false, nil)
    idx.refs[ref] = casinoWorldSaveSeq
    casinoSessionRefs[accKey] = casinoSessionRefs[accKey] or {}
    casinoSessionRefs[accKey][ref] = true
    local ok, sErr = WH_Storage.saveSingle(CASINO_IDX_DOMAIN, accKey, idx)
    return ok == true, sErr
end

-- M2-R8 (P1-02 & P2-01): Strict two-phase proactive recovery from durable ModStorage index.
-- 1) Checks account recovery lock & existing conflict first.
-- 2) Rejects malformed index files (never treats corrupt index as empty).
-- 3) Validates ALL pending indexed refs, sums net totalDelta (order-independent), commits atomically.
-- 4) NEVER prunes refs that were just recovered into memory (only refs already persisted on disk).
local function logExchangeReject(p, a, direction, n, ref, reason, curCoins)
    local uname = (p and type(p.getUsername) == "function") and tostring(p:getUsername() or "?") or "?"
    print(string.format(
        "[MewrenCasino] exchange_reject user=%s sid=%s dir=%s amount=%s ref=%s reason=%s conflict=%s coins=%s chips=%s",
        uname,
        tostring(a and a.sid or "?"),
        tostring(direction),
        tostring(n),
        tostring(ref),
        tostring(reason),
        tostring(a and a.exchangeConflict or "nil"),
        tostring(curCoins ~= nil and curCoins or "?"),
        tostring(a and a.r or "?")
    ))
end

local function isValidTransferRow(v, sid, marketKey, ref)
    return type(v)=="table" and v.sid==sid and v.ref==ref
        and v.marketKey==marketKey
        and E.integer(v.delta,-C.Config.maxTransaction,C.Config.maxTransaction) and v.delta~=0
        and E.integer(v.beforeCasino,0,C.Config.maxBalance) and E.integer(v.afterCasino,0,C.Config.maxBalance)
        and E.integer(v.beforeMarket,0,C.Config.maxBalance) and E.integer(v.afterMarket,0,C.Config.maxBalance)
        and v.afterCasino==v.beforeCasino+v.delta and v.afterMarket==v.beforeMarket-v.delta
end

local function isConsistentTransferPair(left, right, sid, marketKey, ref)
    if not isValidTransferRow(left, sid, marketKey, ref) or not isValidTransferRow(right, sid, marketKey, ref) then
        return false
    end
    for _, field in ipairs({"delta","beforeCasino","afterCasino","beforeMarket","afterMarket"}) do
        if left[field] ~= right[field] then return false end
    end
    return true
end

local function findExistingJournalConflict(a, m, marketKey)
    local refs = {}
    for ref, row in pairs(a.exchangeJournal) do
        if type(row) == "table" and row.marketKey == marketKey then refs[ref] = true end
    end
    for ref, row in pairs(m.mcCasinoTransfers) do
        if type(row) == "table" and row.sid == a.sid and row.marketKey == marketKey then refs[ref] = true end
    end
    for ref in pairs(refs) do
        local left = a.exchangeJournal[ref]
        local right = m.mcCasinoTransfers[ref]
        if left ~= nil and (left.reviewPending == true or not isValidTransferRow(left, a.sid, marketKey, ref)) then
            return ref
        end
        if right ~= nil and (right.reviewPending == true or not isValidTransferRow(right, a.sid, marketKey, ref)) then
            return ref
        end
        if left ~= nil and right ~= nil and not isConsistentTransferPair(left, right, a.sid, marketKey, ref) then
            return ref
        end
    end
    return nil
end

local function recoverPendingCasinoSettlements(p, a, m, marketKey, accKey, allowCrossSessionPrune)
    local WH_Storage = require "Core/WH_Storage"
    local WH_Currency = require "Core/WH_Currency"
    if isCasinoAccountLocked(p, accKey) then
        return false, "recovery_locked"
    end
    if a.exchangeConflict ~= nil then
        return false, "exchange_conflict:" .. tostring(a.exchangeConflict)
    end
    local idx, idxErr = WH_Storage.loadSingle(CASINO_IDX_DOMAIN, accKey)
    if idxErr then
        a.exchangeConflict = "idx_read_error"
        pcall(WH_Currency.lockForRecovery, accKey, "casino_idx_read_error")
        return false, "review"
    end
    if idx == nil then
        return true, nil
    end
    if type(idx) ~= "table" or type(idx.refs) ~= "table" then
        a.exchangeConflict = "corrupt_idx"
        pcall(WH_Currency.lockForRecovery, accKey, "casino_corrupt_index")
        return false, "review"
    end
    a.exchangeJournal = a.exchangeJournal or {}
    m.mcCasinoTransfers = m.mcCasinoTransfers or {}

    local pending = {}
    local totalDelta = 0
    for r in pairs(idx.refs) do
        if type(r) ~= "string" or r == "" then
            a.exchangeConflict = "invalid_idx_ref"
            pcall(WH_Currency.lockForRecovery, accKey, "casino_invalid_idx_ref")
            return false, "review"
        end
        if not isRefCommittedInModData(a, m, r) then
            local st, sRec = WH_Storage.lookupBusinessSettlement("casino_ex", r)
            if st ~= "settled" or type(sRec) ~= "table" then
                a.exchangeConflict = r
                pcall(WH_Currency.lockForRecovery, accKey, "casino_missing_or_corrupt_settlement:" .. r)
                return false, "review"
            end
            if not isValidTransferRow(sRec, a.sid, marketKey, r) then
                a.exchangeConflict = r
                pcall(WH_Currency.lockForRecovery, accKey, "casino_settlement_mismatch:" .. r)
                return false, "review"
            end
            local jRow = a.exchangeJournal[r]
            local mRow = m.mcCasinoTransfers[r]
            if (jRow ~= nil and (type(jRow) ~= "table" or jRow.reviewPending == true or not isConsistentTransferPair(jRow, sRec, a.sid, marketKey, r)))
                    or (mRow ~= nil and (type(mRow) ~= "table" or mRow.reviewPending == true or not isConsistentTransferPair(mRow, sRec, a.sid, marketKey, r))) then
                a.exchangeConflict = r
                pcall(WH_Currency.lockForRecovery, accKey, "casino_journal_settlement_conflict:" .. r)
                return false, "review"
            end
            local needChips = (type(jRow) ~= "table" or jRow.committed ~= true)
            if needChips then
                totalDelta = totalDelta + sRec.delta
            end
            pending[#pending + 1] = { ref = r, rec = sRec }
        elseif not isConsistentTransferPair(a.exchangeJournal[r], m.mcCasinoTransfers[r], a.sid, marketKey, r) then
            a.exchangeConflict = r
            pcall(WH_Currency.lockForRecovery, accKey, "casino_committed_journal_conflict:" .. r)
            return false, "review"
        end
    end

    local justRecovered = nil
    local needIdxSave = false
    if #pending > 0 then
        local finalChips = (a.r or 0) + totalDelta
        if finalChips < 0 or (E.total(a) + totalDelta) > C.Config.maxBalance then
            a.exchangeConflict = pending[1].ref
            pcall(WH_Currency.lockForRecovery, accKey, "casino_balance_bounds_conflict:" .. tostring(pending[1].ref))
            return false, "review"
        end
        a.r = finalChips
        justRecovered = {}
        casinoSessionRefs[accKey] = casinoSessionRefs[accKey] or {}
        for i = 1, #pending do
            local entry = pending[i]
            a.exchangeJournal[entry.ref] = entry.rec
            m.mcCasinoTransfers[entry.ref] = entry.rec
            justRecovered[entry.ref] = true
            casinoSessionRefs[accKey][entry.ref] = true
            if idx.refs[entry.ref] ~= casinoWorldSaveSeq then
                idx.refs[entry.ref] = casinoWorldSaveSeq
                needIdxSave = true
            end
        end
        pcall(YeseMarketServer.Transmit, marketKey)
    end

    local pruned = prunePersistedIndexRefs(idx, a, m, accKey, allowCrossSessionPrune == true, justRecovered)
    if pruned or needIdxSave then
        pcall(WH_Storage.saveSingle, CASINO_IDX_DOMAIN, accKey, idx)
    end
    return true, nil
end

function V.exchange(p,n,direction,ref)
    if not E.integer(n,1,C.Config.maxTransaction) then
        logExchangeReject(p, nil, direction, n, ref, "invalid_amount")
        return false,C.text("IGUI_MewrenCasino_Local_0056")
    end
    local a=E.account(p);local m,key=V.market(p)
    if not m then
        logExchangeReject(p, a, direction, n, ref, "market_unavailable")
        return false,key
    end
    local accKeyEarly = YeseMarketServer.AccountNameFromKey and YeseMarketServer.AccountNameFromKey(key) or p:getUsername()
    if a.exchangeConflict ~= nil and not isCasinoAccountLocked(p, accKeyEarly) and type(V.reconcile) == "function" then
        V.reconcile(p)
    end
    local okRecov, recovReason = recoverPendingCasinoSettlements(p, a, m, key, accKeyEarly, false)
    if not okRecov then
        logExchangeReject(p, a, direction, n, ref, "recov:" .. tostring(recovReason))
        return false,C.text("IGUI_MewrenCasino_Local_0060")
    end
    -- P1-05: Distinguish committed exchange journal entries from pending review entries.
    if a.exchangeJournal and a.exchangeJournal[ref] then
        local jRow = a.exchangeJournal[ref]
        if jRow.committed == true and jRow.reviewPending ~= true then
            return true,C.text("IGUI_MewrenCasino_Local_0059")
        end
        logExchangeReject(p, a, direction, n, ref, "journal_review_pending")
        return false,C.text("IGUI_MewrenCasino_Local_0060")
    end
    if direction~="in" and direction~="out" then
        logExchangeReject(p, a, direction, n, ref, "invalid_direction")
        return false,C.text("IGUI_MewrenCasino_Local_0058")
    end
    m.mcCasinoTransfers=m.mcCasinoTransfers or {}
    if m.mcCasinoTransfers[ref] then return true,C.text("IGUI_MewrenCasino_Local_0059") end

    -- P1-02 + P1-03: Query durable ModStorage settlement proof (tri-state) BEFORE mutating coins/chips.
    -- If ModData rolled back on crash before world save while ModStorage already settled, recover ModData
    -- state idempotently without re-debiting coins!
    local WH_Storage = require "Core/WH_Storage"
    local settleState, settledRec = WH_Storage.lookupBusinessSettlement("casino_ex", ref)
    if settleState == "review" then
        logExchangeReject(p, a, direction, n, ref, "settlement_review")
        return false,C.text("IGUI_MewrenCasino_Local_0060")
    elseif settleState == "settled" and type(settledRec) == "table" then
        -- P1-05 (R5): Strict ownership & integrity verification; mismatch NEVER returns true!
        if settledRec.sid ~= a.sid or settledRec.marketKey ~= key
                or settledRec.ref ~= ref or type(settledRec.delta) ~= "number" then
            logExchangeReject(p, a, direction, n, ref, "settlement_mismatch")
            return false,C.text("IGUI_MewrenCasino_Local_0060")
        end
        -- P1-03 (R5): Order-independent delta recovery so multiple exchanges retried in ANY order
        -- restore exact chip totals (a.r + delta), or enter conflict review if bounds fail.
        local nextChips = (a.r or 0) + settledRec.delta
        if nextChips < 0 or (E.total(a) + settledRec.delta) > C.Config.maxBalance then
            a.exchangeConflict = ref
            logExchangeReject(p, a, direction, n, ref, "settlement_bounds")
            return false,C.text("IGUI_MewrenCasino_Local_0060")
        end
        a.r = nextChips
        a.exchangeJournal = a.exchangeJournal or {}
        a.exchangeJournal[ref] = settledRec
        m.mcCasinoTransfers[ref] = settledRec
        pcall(YeseMarketServer.Transmit, key)
        return true,C.text("IGUI_MewrenCasino_Local_0059")
    end

    local curCoins=YeseMarketServer.GetCoinsByKey(key)
    if direction=="in" and curCoins<n then
        logExchangeReject(p, a, direction, n, ref, "insufficient_coins", curCoins)
        return false,C.text("IGUI_MewrenCasino_Local_0060")
    end
    if direction=="out" and a.r<n then
        logExchangeReject(p, a, direction, n, ref, "insufficient_chips", curCoins)
        return false,C.text("IGUI_MewrenCasino_Local_0061")
    end
    local delta=direction=="in" and n or -n
    if E.total(a)+delta>C.Config.maxBalance or curCoins-delta>C.Config.maxBalance then
        logExchangeReject(p, a, direction, n, ref, "max_balance_exceeded", curCoins)
        return false,C.text("IGUI_MewrenCasino_Local_0062")
    end
    local accKey = YeseMarketServer.AccountNameFromKey and YeseMarketServer.AccountNameFromKey(key) or p:getUsername()
    local row={sid=a.sid,marketKey=key,delta=delta,beforeMarket=curCoins,afterMarket=curCoins-delta,beforeCasino=a.r,afterCasino=a.r+delta,ref=ref}
    local txDetail = "runBusinessTx_rejected"
    local txOk = WH_Storage.runBusinessTx(accKey, "casino_ex_" .. tostring(ref), function()
        local _,okCoin,_,coinStatus=YeseMarketServer.AddCoinsByKey(key,-delta,"casino_exchange",{ receiptId = "casino_ex:" .. tostring(ref) })
        if not okCoin then
            txDetail = "add_coins_failed:" .. tostring(coinStatus)
            if coinStatus=="review" then
                row.reviewPending=true
                a.exchangeJournal=a.exchangeJournal or {};a.exchangeJournal[ref]=row
                a.exchangeConflict=ref
                return "review"
            end
            return "failed"
        end
        a.exchangeJournal=a.exchangeJournal or {};a.exchangeJournal[ref]=row
        a.r=row.afterCasino
        m.mcCasinoTransfers[ref]=row;row.committed=true
        local okSettle = WH_Storage.recordBusinessSettlement("casino_ex", ref, row)
        if not okSettle then txDetail = "record_settlement_failed"; return "review" end
        local okIdx, idxErr = recordCasinoSettlementIndex(accKey, ref, a, m)
        if not okIdx then txDetail = "record_index_failed:" .. tostring(idxErr); return "review" end
        return "ok"
    end)
    if not txOk then
        logExchangeReject(p, a, direction, n, ref, "tx_failed:" .. tostring(txDetail), curCoins)
        return false,C.text("IGUI_MewrenCasino_Local_0060")
    end
    E.log(a,"exchange",delta,0,ref)
    -- Casino escrow is authoritative here; market balance and client view are updated together.
    local okRecord,errRecord=pcall(function()
        if type(YeseMarketServer.RecordPlayerFlowByKey)=="function" then
            YeseMarketServer.RecordPlayerFlowByKey(key,direction=="in" and "out" or "in","casino_exchange","",1,n,{label=getText("IGUI_MewrenCasino_Local_0063"),peer=ref})
        end
    end)
    if not okRecord then print("[MewrenCasino] market flow record failed: "..tostring(errRecord)) end
    local okSync,errSync=pcall(function()
        YeseMarketServer.Transmit(key)
        if type(YeseMarketServer.SendPlayerStateByPlayerKey)=="function" then
            YeseMarketServer.SendPlayerStateByPlayerKey(key)
        end
    end)
    if not okSync then print("[MewrenCasino] market sync error: "..tostring(errSync)) end
    Quest.record(p,"CASINO_EXCHANGE_SETTLED",{direction=direction,value=n},n,ref)
    return true,C.text("IGUI_MewrenCasino_Local_0064")
end
function V.card(p,bindId,reissue)
    if isCasinoAccountLocked(p) then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    local a=E.account(p)
    if not a then return false,C.text("IGUI_MewrenCasino_Local_0085") end
    if bindId then
        local item=V.find(p,bindId);local md=item and item:getModData()
        local serial=md and md.mcSerial;local record=serial and E.db().cards and E.db().cards[serial]
        if item and item:getFullType()=="KnoxGamble.RewardsCard" and record==a.sid and md.mcOwner==a.sid then
            a.member=true
            return true,C.text("IGUI_MewrenCasino_Local_0066")
        end
        if not item or item:getFullType()~="KnoxGamble.RewardsCard" or record~="blank:"..a.sid then
            return false,C.text("IGUI_MewrenCasino_Local_0065")
        end
        md.mcOwner=a.sid;md.kgOwner=a.sid;md.kgOwnerName=p:getUsername()
        E.db().cards[serial]=a.sid;a.member=true;V.sync(p,item)
        return true,C.text("IGUI_MewrenCasino_Local_0066")
    end
    if reissue and not a.member then return false,C.text("IGUI_MewrenCasino_Local_0067") end
    if not reissue and a.member then return false,C.text("IGUI_MewrenCasino_Local_0118") end
    local m,key=V.market(p)
    if not m then return false,key end
    local price=reissue and C.Config.reissuePrice or C.Config.cardPrice
    if YeseMarketServer.GetCoinsByKey(key)<price then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    local WH_Storage = require "Core/WH_Storage"
    local accKey = YeseMarketServer.AccountNameFromKey and YeseMarketServer.AccountNameFromKey(key) or p:getUsername()
    local txTag = reissue and "casino_card_reissue" or "casino_card"
    local cardErr = C.text("IGUI_MewrenCasino_Local_0060")
    local issuedItem = nil
    local txOk = WH_Storage.runBusinessTx(accKey, txTag, function()
        local okPay,_,payStatus=YeseMarketServer.PayByKey(key,price,txTag)
        if not okPay then
            cardErr = C.text("IGUI_MewrenCasino_Local_0060")
            return payStatus == "review" and "review" or "failed"
        end
        local serial=E.uid("card")
        local item=V.give(p,"KnoxGamble.RewardsCard",function(md)
            md.mcSerial=serial;md.mcOwner=a.sid;md.kgOwner=a.sid;md.kgOwnerName=p:getUsername()
        end)
        if not item then
            cardErr = C.text("IGUI_MewrenCasino_Local_0068")
            local _,okRef,_,refStatus=YeseMarketServer.AddCoinsByKey(key,price,"casino_card_rollback")
            if not okRef or refStatus == "review" then return "review" end
            return "failed"
        end
        issuedItem = item
        E.db().cards=E.db().cards or {};E.db().cards[serial]=a.sid;a.member=true
        local okSettle = WH_Storage.recordBusinessSettlement("casino_card", serial, {
            account = accKey, sid = a.sid, serial = serial, price = price, reissue = reissue == true,
        })
        if not okSettle then return "review" end
        return "ok"
    end)
    if not txOk then
        return false, cardErr
    end
    local okRecord,errRecord=pcall(function()
        if type(YeseMarketServer.RecordPlayerFlowByKey)=="function" then
            YeseMarketServer.RecordPlayerFlowByKey(key,"out",reissue and "casino_card_reissue" or "casino_card","",1,price,
                {label=getText(reissue and "IGUI_MewrenCasino_UI_043" or "IGUI_MewrenCasino_Local_0069")})
        end
    end)
    if not okRecord then print("[MewrenCasino] card flow record failed: "..tostring(errRecord)) end
    local okSync,errSync=pcall(function()
        YeseMarketServer.Transmit(key)
        if type(YeseMarketServer.SendPlayerStateByPlayerKey)=="function" then
            YeseMarketServer.SendPlayerStateByPlayerKey(key)
        end
    end)
    if not okSync then print("[MewrenCasino] card market sync error: "..tostring(errSync)) end
    V.sync(p,issuedItem)
    return true,reissue and C.text("IGUI_MewrenCasino_Local_0070") or C.text("IGUI_MewrenCasino_Local_0119")
end
function V.ticketDB()
    local d=E.db();d.tickets=d.tickets or {};return d.tickets
end
local function finalizeTerminalTicket(tickets,id,rec,keepPaidStub)
    if type(rec)~="table" then return false,false end
    if rec.status~="paid" and rec.status~="traded" then return false,false end
    if rec.grantKey~=nil or (keepPaidStub and rec.status=="paid") then
        if rec.grid~=nil then rec.grid=nil;return false,true end
        return false,false
    end
    tickets[id]=nil
    return true,false
end
function V.pruneTerminalTickets()
    local tickets=V.ticketDB()
    local deleted,stripped,remaining=0,0,0
    local ids={}
    for id in pairs(tickets) do ids[#ids+1]=id end
    for i=1,#ids do
        local id=ids[i];local rec=tickets[id]
        local del,str=finalizeTerminalTicket(tickets,id,rec,true)
        if del then deleted=deleted+1
        else
            if str then stripped=stripped+1 end
            remaining=remaining+1
        end
    end
    if deleted>0 or stripped>0 then
        print(string.format("[MewrenCasino] pruned terminal tickets: deleted=%d strippedGrid=%d remaining=%d",deleted,stripped,remaining))
    end
    return deleted,stripped,remaining
end
function V.issue(p,kind,quest)
    if not TK.INFO[kind] then return nil end
    local result=quest and quest.record or TK.newTicket(kind,function(n) return ZombRand(n)+1 end)
    local id=quest and quest.ticketId or E.uid("ticket")
    local rec={kind=kind,grid=result.grid,prize=result.prize,top=TK.topPrize(kind),status="issued",
        questOwner=quest and quest.owner,grantKey=quest and quest.grantKey}
    if V.ticketDB()[id] then return nil end
    local item=V.give(p,TK.INFO[kind].item,function(md)
        md.mcTicket=id;md.kgTicket=id;md.kgType=kind;md.kgGrid=result.grid;md.kgPrize=result.prize;md.kgTop=rec.top
    end);if not item then return nil end
    V.ticketDB()[id]=rec
    V.sync(p,item);return item
end
function V.ticket(p,item,deferSave)
    if not item then return nil end
    local md=item:getModData();local id=md.mcTicket or md.kgTicket
    Quest.restore(p)
    local rec=id and V.ticketDB()[id]
    local importedLegacy = false
    if rec and rec.questOwner and rec.questOwner~=E.id(p) then return nil end
    -- Original server registry is trusted only for its recorded winners; fake item moddata is not imported.
    if not rec and id and C.usesSteamIdentity() and type(ModData)=="table" and type(ModData.exists)=="function" then
        local d = E.db()
        d.migratedLegacyTickets = d.migratedLegacyTickets or {}
        if not d.migratedLegacyTickets[id] then
            local okEx, hasOld = pcall(ModData.exists, "KnoxGamble_Tickets")
            if okEx and hasOld == true then
                local okGet, old = pcall(ModData.get, "KnoxGamble_Tickets")
                local v = okGet and type(old)=="table" and old.open and old.open[id]
                if v and TK.INFO[v.type] then
                    rec={kind=v.type,prize=v.prize,grid=md.kgGrid,top=TK.topPrize(v.type),status="scratched",legacy=true}
                    V.ticketDB()[id]=rec
                    d.migratedLegacyTickets[id]=true
                    importedLegacy = true
                    if not deferSave then
                        local okSave = E.saveDb()
                        if not okSave then
                            V.ticketDB()[id]=nil
                            d.migratedLegacyTickets[id]=nil
                            return nil
                        end
                    end
                end
            end
        end
    end
    local info=rec and TK.INFO[rec.kind]
    if not info or (item:getFullType()~=info.item and item:getFullType()~=info.scratched) then
        if importedLegacy then
            V.ticketDB()[id]=nil
            local d = E.db()
            if d.migratedLegacyTickets then d.migratedLegacyTickets[id]=nil end
        end
        return nil
    end
    return rec,id,importedLegacy
end
function V.redeemPoints(p,kind)
    if isCasinoAccountLocked(p) then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    if TK.enabled==false then return false,MewrenCasino.text("IGUI_WinterHome0844_8573b709825c") end
    local a=E.account(p);local price=C.Config.ticketPrices[kind]
    if not E.card(p) then return false,C.text("IGUI_MewrenCasino_Local_0045") end
    if not price then return false,C.text("IGUI_MewrenCasino_Local_0072") end
    local units=price*C.Config.pointScale;if a.points<units then return false,C.text("IGUI_MewrenCasino_Local_0073") end
    local ticket=V.issue(p,kind);if not ticket then return false,C.text("IGUI_MewrenCasino_Local_0074") end
    a.points=a.points-units;return true,C.text("IGUI_MewrenCasino_Local_0075")
end
function V.cashTickets(p)
    if isCasinoAccountLocked(p) then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    if not E.card(p) then return false,C.text("IGUI_MewrenCasino_Local_0045") end
    local a=E.account(p);local total=0;local settled={};local importedLegacyIds={};local candidates={}
    local d = E.db()
    -- P0-07 (R4): Pass 1 completes ALL ticket reads & legacy imports in memory (deferSave=true)
    -- with strict unique ticket-ID deduplication so duplicate items can never double-pay or break rollback.
    local seenTicketIds = {}
    for _,item in ipairs(E.scan(p:getInventory(),function(i) return TK.kindOf(i:getFullType())~=nil end)) do
        local rec,id,imported=V.ticket(p,item,true)
        if imported and id then importedLegacyIds[#importedLegacyIds+1]=id end
        if rec and id and not seenTicketIds[id] and rec.status=="scratched" and rec.prize>0 then
            seenTicketIds[id] = true
            candidates[#candidates+1]={id=id,rec=rec,item=item}
        end
    end
    -- Pass 2: Stage all ticket state transitions in memory.
    for i=1,#candidates do
        local c = candidates[i]
        settled[#settled+1]={id=c.id,rec=c.rec,item=c.item,prevStatus=c.rec.status,prevPaidTo=c.rec.paidTo}
        c.rec.status="paid";c.rec.paidTo=a.sid;total=total+c.rec.prize
    end
    -- P0-01 (R3): Pay out offline-migrated pendingLegacyClaims first, or read-only KnoxGamble_Claims if not yet migrated.
    local migratedClaimUser = nil
    local prevPendingClaim = nil
    d.migratedLegacyClaims = d.migratedLegacyClaims or {}
    if C.usesSteamIdentity() then
        local uname = p:getUsername()
        if uname and not d.migratedLegacyClaims[uname] then
            if type(d.pendingLegacyClaims)=="table" and d.pendingLegacyClaims[uname] ~= nil then
                local pend = d.pendingLegacyClaims[uname]
                local pendAmt = type(pend)=="number" and pend or (type(pend)=="table" and tonumber(pend.amount) or 0)
                if pendAmt > 0 then
                    total = total + pendAmt
                end
                prevPendingClaim = pend
                d.pendingLegacyClaims[uname] = nil
                migratedClaimUser = uname
            elseif type(ModData)=="table" and type(ModData.exists)=="function" then
                local okEx, hasOld = pcall(ModData.exists, "KnoxGamble_Claims")
                if okEx and hasOld == true then
                    local okGet, old = pcall(ModData.get, "KnoxGamble_Claims")
                    local list = okGet and type(old)=="table" and old[uname]
                    if type(list)=="table" then
                        for _,claim in ipairs(list) do
                            if type(claim)=="table" and type(claim.amount)=="number" and claim.amount>0 and not claim.mcMigrated then
                                total=total+claim.amount
                            end
                        end
                        migratedClaimUser = uname
                    end
                end
            end
        end
    end
    local prevR = a.r
    a.r=a.r+total
    if migratedClaimUser then d.migratedLegacyClaims[migratedClaimUser] = a.sid end
    -- Pass 3: Single atomic A/B dual-slot commit; full rollback on failure.
    local okSave, saveErr = E.saveDb()
    if not okSave then
        a.r = prevR
        if migratedClaimUser then
            d.migratedLegacyClaims[migratedClaimUser] = nil
            if prevPendingClaim ~= nil and type(d.pendingLegacyClaims)=="table" then
                d.pendingLegacyClaims[migratedClaimUser] = prevPendingClaim
            end
        end
        for i=1,#settled do
            settled[i].rec.status = settled[i].prevStatus
            settled[i].rec.paidTo = settled[i].prevPaidTo
        end
        local tdb = V.ticketDB()
        for i=1,#importedLegacyIds do
            local tid = importedLegacyIds[i]
            tdb[tid] = nil
            if d.migratedLegacyTickets then d.migratedLegacyTickets[tid] = nil end
        end
        return false, "casino_save_failed:" .. tostring(saveErr)
    end
    local tdb=V.ticketDB()
    for i=1,#settled do
        V.remove(settled[i].item)
        Quest.ticketChanged(p,settled[i].id,settled[i].rec)
        finalizeTerminalTicket(tdb,settled[i].id,settled[i].rec)
    end
    local redemption=E.uid("redeem")
    E.log(a,"ticket_prize",total,0,redemption)
    if total>0 then Banner.reward(p,{{currency="CasinoChips",amount=total}},"casino:ticket:"..a.sid..":"..redemption) end
    return true,C.text("IGUI_MewrenCasino_Local_0076")..KnoxGamble.money(total)
end
function V.tradeLosers(p)
    if isCasinoAccountLocked(p) then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    if TK.enabled==false then return false,MewrenCasino.text("IGUI_WinterHome0844_8573b709825c") end
    if not E.card(p) then return false,C.text("IGUI_MewrenCasino_Local_0045") end
    local a=E.account(p);local need=C.tier(a.growth/C.Config.pointScale).second;local losers,seen={},{}
    for _,item in ipairs(E.scan(p:getInventory(),function(i) return TK.kindOf(i:getFullType())~=nil end)) do
        local rec,id=V.ticket(p,item)
        if rec and rec.status=="scratched" and rec.prize==0 and not seen[id] then losers[#losers+1]={item=item,rec=rec,id=id};seen[id]=true end
    end
    if #losers<need then return false,C.text("IGUI_MewrenCasino_Local_0077")..need..C.text("IGUI_MewrenCasino_Local_0078") end
    local ticket=V.issue(p,"lucky");if not ticket then return false,C.text("IGUI_MewrenCasino_Local_0079") end
    local tdb=V.ticketDB();for i=1,need do losers[i].rec.status="traded";V.remove(losers[i].item);Quest.ticketChanged(p,losers[i].id,losers[i].rec);finalizeTerminalTicket(tdb,losers[i].id,losers[i].rec) end
    return true,C.text("IGUI_MewrenCasino_Local_0080")
end
function V.gift(p,sku)
    if isCasinoAccountLocked(p) then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    local a=E.account(p);local goods=V.Gifts and V.Gifts[sku]
    if not goods or not E.integer(goods.price,1,C.Config.maxTransaction) then return false,C.text("IGUI_MewrenCasino_Local_0081") end
    if a.r<goods.price then return false,C.text("IGUI_MewrenCasino_Local_0082") end
    local item=V.give(p,goods.item);if not item then return false,C.text("IGUI_MewrenCasino_Local_0083") end
    a.r=a.r-goods.price;return true,C.text("IGUI_MewrenCasino_Local_0084")
end
function V.export(sid)
    local a=E.db().accounts[sid];if not a then return nil end
    return {steamID=sid,total=E.total(a),redeemable=a.r,reward=a.b,membershipPoints=a.growth/C.Config.pointScale,
        availablePoints=a.points/C.Config.pointScale,tier=C.tier(a.growth/C.Config.pointScale).id,stats=a.stats}
end
local loggedConflicts={}
local reconciledSession=setmetatable({},{__mode="k"})
function V.reconcile(p)
    local a=E.account(p);local m,marketKey=V.market(p);if not a or not m then return false end
    local sessionKey=tostring(a.sid)..":"..tostring(marketKey)
    local now=getTimestampMs and getTimestampMs() or 0
    local byWallet=reconciledSession[p]
    local prevRec=byWallet and byWallet[sessionKey] or nil
    if prevRec then
        if not prevRec.conflict then
            if isCasinoAccountLocked(p) then return false end
            if a.exchangeConflict == nil then return true end
        elseif now>=prevRec.at and now-prevRec.at<60000 then
            return false
        end
    end
    a.exchangeJournal=a.exchangeJournal or {};m.mcCasinoTransfers=m.mcCasinoTransfers or {}
    -- A native save can capture one bucket before another. Complete only an exact known snapshot;
    -- later conflicting account activity is frozen for manual review rather than guessed away.
    local priorConflict=a.exchangeConflict
    local accKeyRec = YeseMarketServer.AccountNameFromKey and YeseMarketServer.AccountNameFromKey(marketKey) or p:getUsername()
    if isCasinoAccountLocked(p, accKeyRec) then
        return false
    end
    if priorConflict ~= nil then
        local existingConflict = findExistingJournalConflict(a, m, marketKey)
        if existingConflict ~= nil then
            byWallet = byWallet or {}; reconciledSession[p] = byWallet
            byWallet[sessionKey] = { at = now, conflict = true }
            return false
        end
        local priorVerified = false
        if priorConflict == "idx_read_error" then
            local WH_Storage = require "Core/WH_Storage"
            local idxCheck, idxCheckErr = WH_Storage.loadSingle(CASINO_IDX_DOMAIN, accKeyRec)
            priorVerified = (idxCheckErr == nil) and (idxCheck == nil or (type(idxCheck) == "table" and type(idxCheck.refs) == "table"))
        else
            local priorLeft = a.exchangeJournal[priorConflict]
            local priorRight = m.mcCasinoTransfers[priorConflict]
            priorVerified = type(priorLeft) == "table" and type(priorRight) == "table"
                and priorLeft.committed == true and priorLeft.reviewPending ~= true
                and priorRight.committed == true and priorRight.reviewPending ~= true
                and isConsistentTransferPair(priorLeft, priorRight, a.sid, marketKey, priorConflict)
        end
        if not priorVerified then
            byWallet = byWallet or {}; reconciledSession[p] = byWallet
            byWallet[sessionKey] = { at = now, conflict = true }
            return false
        end
        a.exchangeConflict = nil
    end
    local conflict=nil
    local okRecov, recovReason = recoverPendingCasinoSettlements(p, a, m, marketKey, accKeyRec, true)
    if not okRecov then
        -- P1-01 (R10): Distinguish temporary account recovery lock from real data conflict.
        -- Never poison a.exchangeConflict or cache a 60s conflict cooldown for a temporary lock.
        if recovReason == "recovery_locked" then
            if priorConflict ~= nil then a.exchangeConflict = priorConflict end
            return false
        end
        -- P1-02 (R9): Immediately halt reconcile on real recovery failure; preserve balances & journals for manual audit.
        a.exchangeConflict = a.exchangeConflict or priorConflict or "idx_read_error"
        byWallet = byWallet or {}; reconciledSession[p] = byWallet
        byWallet[sessionKey] = { at = now, conflict = true }
        return false
    end
    local refs={}
    for ref,row in pairs(a.exchangeJournal) do if type(row)=="table" and row.marketKey==marketKey then refs[ref]=true end end
    for ref,row in pairs(m.mcCasinoTransfers) do if type(row)=="table" and row.sid==a.sid and row.marketKey==marketKey then refs[ref]=true end end
    for ref in pairs(refs) do
        local left=a.exchangeJournal[ref];local right=m.mcCasinoTransfers[ref];local row=left or right
        local consistent = isValidTransferRow(row, a.sid, marketKey, ref)
            and (not left or isValidTransferRow(left, a.sid, marketKey, ref))
            and (not right or isValidTransferRow(right, a.sid, marketKey, ref))
        if left and right and consistent then
            if left.reviewPending == true or right.reviewPending == true
                    or not isConsistentTransferPair(left, right, a.sid, marketKey, ref) then
                consistent = false
            end
        end
        if not consistent then
            conflict=ref
            local logKey=tostring(a.sid)..":"..tostring(marketKey)..":"..tostring(ref)
            if not loggedConflicts[logKey] then
                loggedConflicts[logKey]=true
                print("[MewrenCasino] transfer journal conflict sid="..a.sid.." ref="..tostring(ref))
            end
        elseif not left then
            if a.r==row.beforeCasino then a.r=row.afterCasino;a.exchangeJournal[ref]=row
            elseif a.r==row.afterCasino then a.exchangeJournal[ref]=row
            else conflict=ref end
        elseif not right then
            -- P1-05: NEVER auto-clear reviewPending or mismatched casino chip balance!
            local WH_Currency = require "Core/WH_Currency"
            local WH_Storage = require "Core/WH_Storage"
            local accKey = YeseMarketServer.AccountNameFromKey and YeseMarketServer.AccountNameFromKey(marketKey) or p:getUsername()
            local stSettle, sRec = WH_Storage.lookupBusinessSettlement("casino_ex", ref)
            if stSettle == "review" or row.reviewPending == true or WH_Currency.isRecoveryLocked(accKey) then
                conflict = ref
            elseif stSettle == "settled" and type(sRec) == "table" then
                if not isValidTransferRow(sRec, a.sid, marketKey, ref)
                        or not isConsistentTransferPair(row, sRec, a.sid, marketKey, ref) then
                    conflict = ref
                elseif not right then
                    -- Apply delta only if journal row was not yet committed; otherwise preserve chip balance.
                    if row.committed ~= true then
                        local nextChips = (a.r or 0) + sRec.delta
                        if nextChips < 0 or (E.total(a) + sRec.delta) > C.Config.maxBalance then
                            conflict = ref
                        else
                            a.r = nextChips
                            a.exchangeJournal[ref] = sRec
                            m.mcCasinoTransfers[ref] = sRec
                        end
                    else
                        a.exchangeJournal[ref] = sRec
                        m.mcCasinoTransfers[ref] = sRec
                    end
                end
            else
                local curCoins=YeseMarketServer.GetCoinsByKey(marketKey)
                if curCoins==row.beforeMarket and a.r==row.afterCasino then
                    local _,okAdj=YeseMarketServer.AddCoinsByKey(marketKey,-row.delta,"casino_reconcile")
                    if okAdj then m.mcCasinoTransfers[ref]=row else conflict=ref end
                elseif curCoins==row.afterMarket and a.r==row.afterCasino then
                    m.mcCasinoTransfers[ref]=row
                else
                    conflict=ref
                end
            end
        end
    end
    byWallet=byWallet or {};reconciledSession[p]=byWallet
    if conflict then
        a.exchangeConflict=conflict
        byWallet[sessionKey]={at=now,conflict=true}
        return false
    else
        if priorConflict ~= nil then
            print("[MewrenCasino] reconcile cleared verified exchangeConflict=" .. tostring(priorConflict) .. " sid=" .. tostring(a.sid))
        end
        byWallet[sessionKey]={at=now,conflict=false}
        return true
    end
end

function V.handshake(p)
    -- P1-01 (R11): Reconcile FIRST and verify both entry lock and post-reconcile status/lock.
    -- Only after reconciliation succeeds cleanly with no newly triggered lock/conflict may
    -- E.recover, Quest.restore, and pendingTickets issuance proceed.
    if isCasinoAccountLocked(p) then
        E.push(p)
        return
    end
    local okReconcile = V.reconcile(p)
    if not okReconcile or isCasinoAccountLocked(p) then
        E.push(p)
        return
    end
    E.recover(p);Quest.restore(p);local a=E.account(p);if not a then return end
    if a.pendingTickets then
        local waiting={}
        for _,kind in ipairs(a.pendingTickets) do if not V.issue(p,kind) then waiting[#waiting+1]=kind end end
        a.pendingTickets=#waiting>0 and waiting or nil
    end
    E.push(p)
end
function V.call(p,cmd,args)
    local a=E.account(p);if not a then return false,C.text("IGUI_MewrenCasino_Local_0085") end
    args=args or {}
    if cmd=="state" then V.handshake(p);return true end
    -- Existing request correlation now doubles as a small durable receipt cache.
    -- It is not an identity or permission gate; service access is checked below.
    local ref=args.mcRequestId
    if type(ref)~="string" or #ref>96 or not ref:match("^%d+%-%d+%-%d+$") then
        return false,C.text("IGUI_MewrenCasino_Local_0087")
    end
    local fingerprint=table.concat({tostring(cmd),tostring(args.direction),tostring(args.amount),
        tostring(args.kind),tostring(args.sku),tostring(args.itemId),tostring(args.username)},"|")
    a.serviceReceipts=a.serviceReceipts or {}
    a.serviceOrder=a.serviceOrder or {}
    local prior=a.serviceReceipts[ref]
    if prior then
        if prior.fingerprint~=fingerprint then return false,C.text("IGUI_MewrenCasino_Local_0087") end
        return prior.ok,prior.message
    end
    if cmd~="registerCard" and not V.near(p,cmd,args) then return false,C.text("IGUI_MewrenCasino_Local_0086") end
    local ok,message
    if cmd=="exchange" then ok,message=V.exchange(p,tonumber(args.amount),args.direction,ref)
    elseif cmd=="buyCard" then ok,message=V.card(p)
    elseif cmd=="bindCard" or cmd=="registerCard" then
        if args.itemId then ok,message=V.card(p,args.itemId) else ok,message=false,C.text("IGUI_MewrenCasino_Local_0065") end
    elseif cmd=="reissueCard" then ok,message=V.card(p,nil,true)
    elseif cmd=="ticket" then ok,message=V.redeemPoints(p,args.kind)
    elseif cmd=="cashTickets" then ok,message=V.cashTickets(p)
    elseif cmd=="tradeLosers" then ok,message=V.tradeLosers(p)
    elseif cmd=="gift" then ok,message=V.gift(p,args.sku)
    else ok,message=false,C.text("IGUI_MewrenCasino_Local_0090") end
    -- The receipt does not grant permission on its own; it only prevents the
    -- same completed request from spending twice after an ACK is lost.
    a.serviceReceipts[ref]={fingerprint=fingerprint,ok=ok,message=message}
    a.serviceOrder[#a.serviceOrder+1]=ref
    if #a.serviceOrder>64 then
        local oldest=table.remove(a.serviceOrder,1)
        a.serviceReceipts[oldest]=nil
    end
    E.push(p)
    return ok,message
end
return V
