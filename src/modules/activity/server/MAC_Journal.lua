-- Per-account A/B dual-slot claim ledger (anti-duplicate).
-- Shards new writes to activity/claims_<account>_0/1.json so write size is O(1) per player
-- and never triggers whole-server ledger rewrites or hits the 1 MB file cap.
-- Replays legacy Lua claims.journal/claims.log and legacy monolithic activity/claims_ledger read-only.
MAC_Journal=MAC_Journal or {}
local J=MAC_Journal
local WH_Storage=require "Core/WH_Storage"
local SEP=getFileSeparator and getFileSeparator() or "/"
local LEDGER_DOMAIN="activity"
local LEGACY_MONOLITH_KEY="claims_ledger"
local LEGACY_LOG="MewrenActivityCenter"..SEP.."claims.log"
local LEGACY="MewrenActivityCenter"..SEP.."claims.journal"
local entries={}
local byAccount={}
local accountDocs={}
local accountLoaded={}
local initialized=false

function J.resetForTest()
    entries={}; byAccount={}; accountDocs={}; accountLoaded={}; initialized=false; J.broken=nil
end

local function id(account,kind,period,num)
    return tostring(account).."|"..tostring(kind).."|"..tostring(period).."|"..tostring(num)
end

local function accountShardKey(account)
    return "claims_"..tostring(account)
end

local function index(row)
    local list=byAccount[row.account] or {}
    byAccount[row.account]=list
    list[id(row.account,row.kind,row.period,row.num)]=row
end

local function ingestRecord(key, rec)
    if type(rec)~="table" or (rec.s~="B" and rec.s~="D") then
        error("corrupt modstorage journal entry: "..tostring(key))
    end
    local prior=entries[key]
    if not prior or prior.state~="D" then
        entries[key]={account=rec.a,kind=rec.k,period=rec.p,num=tonumber(rec.n),day=rec.d,state=rec.s}
        index(entries[key])
    end
end

local function ensureAccountLoaded(account)
    local acct=tostring(account or "")
    if acct=="" then return false,"invalid_account" end
    if accountLoaded[acct] then return true,nil end
    local shardKey=accountShardKey(acct)
    local row, lErr, meta = WH_Storage.loadDualSlot(LEDGER_DOMAIN, shardKey)
    if lErr then
        J.broken="modstorage account journal read failed ("..acct.."): "..tostring(lErr)
        print("[MewrenActivity] CRITICAL JOURNAL READ ERROR: "..tostring(J.broken))
        return false, J.broken
    end
    if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
        J.broken="modstorage account journal locked ("..acct.."): "..tostring(meta.lockReason or "ab_slot_corrupt")
        print("[MewrenActivity] CRITICAL JOURNAL LOCK ERROR: "..tostring(J.broken))
        return false, J.broken
    end
    if type(row)=="table" then
        if type(row.entries)~="table" then
            J.broken="corrupt modstorage account journal ("..acct.."): missing entries"
            print("[MewrenActivity] CRITICAL JOURNAL CORRUPT: "..tostring(J.broken))
            return false, J.broken
        end
        local okIngest, ingErr = pcall(function()
            for key, rec in pairs(row.entries) do
                ingestRecord(key, rec)
            end
        end)
        if not okIngest then
            J.broken=tostring(ingErr)
            print("[MewrenActivity] CRITICAL JOURNAL CORRUPT: "..tostring(J.broken))
            return false, J.broken
        end
        accountDocs[acct]=row
    else
        accountDocs[acct]={ schema=2, account=acct, entries={} }
    end
    -- P1-05: Migrate any historical legacy Lua / monolithic records for this account into its shard.
    local doc = accountDocs[acct]
    doc.entries = doc.entries or {}
    local needsPersist = false
    for key, e in pairs(entries) do
        if tostring(e.account) == acct and doc.entries[key] == nil then
            doc.entries[key] = { a=e.account, k=e.kind, p=e.period, n=tonumber(e.num), d=e.day, s=e.state }
            needsPersist = true
        end
    end
    if needsPersist then
        local initBoth = (tonumber(doc._seq) or 0) == 0
        local okS, sErr = WH_Storage.saveDualSlot(LEDGER_DOMAIN, accountShardKey(acct), doc, initBoth)
        if not okS then
            J.broken = "account_journal_migrate_failed:" .. tostring(sErr)
            print("[MewrenActivity] CRITICAL JOURNAL MIGRATE ERROR: "..tostring(J.broken))
            return false, J.broken
        end
    end
    accountLoaded[acct]=true
    return true, nil
end

-- Offline migration helper: flush ALL historical legacy Lua & monolithic records into per-account A/B shards.
function J.migrateAllLegacyToShards()
    J.init()
    if J.broken then return false, J.broken, 0 end
    local accounts = {}
    for _, e in pairs(entries) do
        if e.account then accounts[tostring(e.account)] = true end
    end
    local migratedAccounts = 0
    for acct in pairs(accounts) do
        local okL, lErr = ensureAccountLoaded(acct)
        if not okL then return false, lErr, migratedAccounts end
        migratedAccounts = migratedAccounts + 1
    end
    return true, nil, migratedAccounts
end

local function write(code,entry)
    local acct=tostring(entry.account)
    local okL = ensureAccountLoaded(acct)
    if not okL then return false end
    local doc=accountDocs[acct]
    doc.entries=doc.entries or {}
    local key=id(entry.account,entry.kind,entry.period,entry.num)
    local prev=doc.entries[key]
    doc.entries[key]={
        a=entry.account, k=entry.kind, p=entry.period,
        n=tonumber(entry.num), d=entry.day, s=code
    }
    local initBoth=(tonumber(doc._seq) or 0)==0
    local ok,err=WH_Storage.saveDualSlot(LEDGER_DOMAIN,accountShardKey(acct),doc,initBoth)
    if not ok then
        doc.entries[key]=prev
        print("[MewrenActivity] JOURNAL WRITE ERROR: "..tostring(err))
        return false
    end
    return true
end

function J.init()
    if initialized then return end
    initialized=true
    local reader
    local ok,err=pcall(function()
        -- Replay legacy Lua ledgers read-only without modifying them.
        local lines=0
        local function ingestLine(line,srcName)
            if line == "" then return end
            lines=lines+1
            if lines>1000000 then error("claim journal too long; must be archived by administrator") end
            local code,account,kind,period,num,day=line:match("^([BD])\t([^\t]+)\t([SA])\t([0-9]+)\t([0-9]+)\t([0-9]+)$")
            if code then
                local key=id(account,kind,period,num)
                local prior=entries[key]
                if not prior or prior.state~="D" then
                    entries[key]={account=account,kind=kind,period=period,num=tonumber(num),day=day,state=code}
                    index(entries[key])
                end
            else error("corrupt journal "..srcName.." line "..lines) end
        end
        if type(getFileReader)=="function" then
            for _,file in ipairs({LEGACY,LEGACY_LOG}) do
                reader=getFileReader(file,false)
                if reader then
                    while true do
                        local line=reader:readLine()
                        if not line then break end
                        ingestLine(line,file)
                    end
                    reader:close();reader=nil
                end
            end
        end
        -- Read-only replay of legacy monolithic A/B ledger if present (still fails closed on corrupt/locked slot).
        local row, lErr, meta = WH_Storage.loadDualSlot(LEDGER_DOMAIN, LEGACY_MONOLITH_KEY)
        if lErr then
            error("modstorage journal read failed: "..tostring(lErr))
        end
        if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
            error("modstorage journal locked: "..tostring(meta.lockReason or "ab_slot_corrupt"))
        end
        if type(row)=="table" then
            if type(row.entries)~="table" then
                error("corrupt modstorage journal: missing entries table")
            end
            for key, rec in pairs(row.entries) do
                ingestRecord(key, rec)
            end
        end
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then
        -- Fail CLOSED: do not issue a single claim when ledger cannot be read.
        J.broken=tostring(err)
        print("[MewrenActivity] CRITICAL JOURNAL READ ERROR: "..tostring(err))
    end
end

function J.state(account,kind,period,num)
    J.init()
    if not J.broken then ensureAccountLoaded(account) end
    local found=entries[id(account,kind,period,num)]
    return found and found.state or nil
end

function J.begin(account,kind,period,num,day)
    J.init()
    if J.broken then return false,"journal_unavailable" end
    if not ensureAccountLoaded(account) then return false,"journal_unavailable" end
    local key=id(account,kind,period,num)
    if entries[key] then return false,entries[key].state=="D" and "already_claimed" or "review_required" end
    local row={account=account,kind=kind,period=tostring(period),num=num,day=tostring(day),state="B"}
    if not write("B",row) then return false,"journal_unavailable" end
    entries[key]=row
    index(row)
    return true
end

function J.complete(account,kind,period,num,completedDay)
    J.init()
    if J.broken then return false end
    if not ensureAccountLoaded(account) then return false end
    local key=id(account,kind,period,num)
    local row=entries[key]
    if not row then return false end
    if row.state=="D" then return true end
    if completedDay then row.day=tostring(completedDay) end
    if not write("D",row) then return false end
    row.state="D"
    return true
end

function J.reconcile(account,month,day,row)
    J.init()
    if J.broken then return end
    if not ensureAccountLoaded(account) then return end
    for _,claim in pairs(byAccount[account] or {}) do
        if claim.account==account then
            if claim.kind=="S" and claim.period==month then
                local key="sign:"..month..":"..tostring(claim.num)
                local token=row.month.claims[key] or {}
                row.month.claims[key]=token
                if claim.state=="D" then
                    token.status="done"
                    row.month.count=math.max(row.month.count or 0,claim.num)
                    if claim.day>(row.month.lastDay or "") then row.month.lastDay=claim.day end
                elseif token.status~="done" then
                    -- An interrupted old payout might already have reached the market.
                    token.status="review"
                end
            elseif claim.kind=="A" and claim.period==day then
                local key=tostring(claim.num)
                local token=row.day.claims[key] or {}
                row.day.claims[key]=token
                if claim.state=="D" then token.status="done"
                elseif token.status~="done" then token.status="review" end
            end
        end
    end
end
return J
