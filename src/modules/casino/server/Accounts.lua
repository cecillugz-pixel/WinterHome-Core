if isClient() then return end
local C = require "MewrenCasino/Config"
local E = {}; C.Accounts=E
local ActivityIdentity = require "MewrenActivity/Tasks/MAT_Core"
local WH_Storage = require "Core/WH_Storage"
local function fresh() return {r=0,b=0} end
local _dbCache = {}
local _accountCache = {}
local _dirtyAccounts = {}
local _dirtyMeta = {}
local AUDIT_MAX_ROWS = 100

local function currentStoreKey()
    return C.usesSteamIdentity() and "accounts" or "accounts_character_test"
end

local function accountShardKey(storeKey, id)
    if storeKey == "accounts" then
        return "acc-" .. tostring(id)
    end
    return "acc-ctest-" .. tostring(id)
end

local function normalizeAccountRecord(a, id)
    a.sid = a.sid or id
    a.holds = a.holds or {}
    a.stacks = a.stacks or {}
    a.stats = a.stats or {}
    a.r = a.r or 0
    a.b = a.b or 0
    a.growth = a.growth or 0
    a.points = a.points or 0
    a.remainder = a.remainder or 0
    -- Retire legacy exchange verification/lock fields automatically on load/migration.
    a.exchangeConflict = nil
    a.exchangeJournal = nil
    return a
end

local function trimAudit(audit)
    if type(audit) ~= "table" then return end
    local len = #audit
    if len <= AUDIT_MAX_ROWS then return end
    local drop = len - AUDIT_MAX_ROWS
    for i = 1, AUDIT_MAX_ROWS do
        audit[i] = audit[i + drop]
    end
    for i = AUDIT_MAX_ROWS + 1, len do
        audit[i] = nil
    end
end

local function loadAccountShard(storeKey, id)
    if type(id) ~= "string" or id == "" then return nil end
    local cache = _accountCache[storeKey]
    if not cache then
        cache = {}
        _accountCache[storeKey] = cache
    end
    if cache[id] ~= nil then
        return cache[id]
    end
    local row, abErr = WH_Storage.loadDualSlot("casino", accountShardKey(storeKey, id))
    if abErr then
        error("casino_account_load_failed:" .. tostring(id) .. ":" .. tostring(abErr))
    end
    if type(row) ~= "table" then
        return nil
    end
    normalizeAccountRecord(row, id)
    cache[id] = row
    return row
end

local function attachAccountsProxy(storeKey, d)
    _accountCache[storeKey] = _accountCache[storeKey] or {}
    _dirtyAccounts[storeKey] = _dirtyAccounts[storeKey] or {}
    local proxy = {}
    setmetatable(proxy, {
        __index = function(_, id)
            return loadAccountShard(storeKey, id)
        end,
        __newindex = function(_, id, val)
            if type(id) ~= "string" or id == "" then return end
            local cache = _accountCache[storeKey]
            if not cache then
                cache = {}
                _accountCache[storeKey] = cache
            end
            if val == nil then
                cache[id] = nil
                if _dirtyAccounts[storeKey] then _dirtyAccounts[storeKey][id] = nil end
            else
                normalizeAccountRecord(val, id)
                cache[id] = val
                _dirtyAccounts[storeKey] = _dirtyAccounts[storeKey] or {}
                _dirtyAccounts[storeKey][id] = true
            end
        end,
    })
    d.accounts = proxy
end

local function migrateMonolithicAccounts(storeKey, d)
    local legacyAccounts = type(d.accounts) == "table" and d.accounts or {}
    local migratedCount = 0
    local skippedCount = 0
    for sid, acc in pairs(legacyAccounts) do
        if type(sid) == "string" and sid ~= "" and type(acc) == "table" then
            local shardKey = accountShardKey(storeKey, sid)
            local existing, loadErr = WH_Storage.loadDualSlot("casino", shardKey)
            if loadErr then
                error("casino_account_migrate_check_failed:" .. tostring(sid) .. ":" .. tostring(loadErr))
            end
            if type(existing) == "table" then
                skippedCount = skippedCount + 1
            else
                normalizeAccountRecord(acc, sid)
                acc._key = nil
                acc._seq = nil
                local okS, sErr = WH_Storage.saveDualSlot("casino", shardKey, acc, true, { skipReadBack = true })
                if not okS then
                    error("casino_account_migrate_save_failed:" .. tostring(sid) .. ":" .. tostring(sErr))
                end
                migratedCount = migratedCount + 1
            end
        end
    end
    d.shardedAccounts = true
    trimAudit(d.audit)
    attachAccountsProxy(storeKey, d)
    local initBoth = (tonumber(d._seq) or 0) == 0
    local okMeta, metaErr = WH_Storage.saveDualSlot("casino", storeKey, d, initBoth)
    if not okMeta then
        print("[MewrenCasino] WARN: shared metadata compact save failed after account sharding: " .. tostring(metaErr))
        _dirtyMeta[storeKey] = true
    else
        _dirtyMeta[storeKey] = nil
    end
    if migratedCount > 0 or skippedCount > 0 then
        print(string.format(
            "[MewrenCasino] migrated monolithic casino accounts to per-player A/B dual-slot: migrated=%d existing=%d",
            migratedCount, skippedCount
        ))
    end
end

function E.resetCache()
    _dbCache = {}
    _accountCache = {}
    _dirtyAccounts = {}
    _dirtyMeta = {}
end

function E.markAccountDirty(aOrSid)
    local sid = type(aOrSid) == "table" and aOrSid.sid or aOrSid
    if type(sid) ~= "string" or sid == "" then return end
    local storeKey = currentStoreKey()
    _dirtyAccounts[storeKey] = _dirtyAccounts[storeKey] or {}
    _dirtyAccounts[storeKey][sid] = true
end

function E.markMetaDirty()
    _dirtyMeta[currentStoreKey()] = true
end

function E.db()
    local isSteam = C.usesSteamIdentity()
    local legacyKey = isSteam and "MewrenCasino_V2" or "MewrenCasino_CharacterTest_V1"
    local storeKey = isSteam and "accounts" or "accounts_character_test"
    local d = _dbCache[storeKey]
    if not d then
        local row, abErr = WH_Storage.loadDualSlot("casino", storeKey)
        if abErr then
            error("casino_storage_load_failed: " .. tostring(abErr))
        end
        if type(row) == "table" then
            d = row
        else
            local loaded, srcTag, err = WH_Storage.loadDomainTable("casino", storeKey, legacyKey, function()
                return { accounts = {}, seq = 0, aliases = {}, audit = {}, shardedAccounts = true }
            end)
            if err or type(loaded) ~= "table" then
                error("casino_storage_load_failed: " .. tostring(err))
            end
            d = loaded
            d.accounts = d.accounts or {}; d.seq = d.seq or 0; d.aliases = d.aliases or {}; d.audit = d.audit or {}
            if srcTag == "fresh" then
                d.shardedAccounts = true
            end
            if srcTag == "legacy_gmd" or srcTag == "modstorage" then
                local okS, sErr = WH_Storage.saveDualSlot("casino", storeKey, d, true)
                if not okS then
                    error("casino_storage_migrate_failed: " .. tostring(sErr))
                end
            end
        end
        d.accounts = d.accounts or {}; d.seq = d.seq or 0; d.aliases = d.aliases or {}; d.audit = d.audit or {}
        trimAudit(d.audit)
        if d.shardedAccounts ~= true then
            migrateMonolithicAccounts(storeKey, d)
        else
            attachAccountsProxy(storeKey, d)
        end
        _dbCache[storeKey] = d
    end
    return d
end

function E.saveAccount(aOrSid, opts)
    local storeKey = currentStoreKey()
    local sid = type(aOrSid) == "table" and aOrSid.sid or aOrSid
    if type(sid) ~= "string" or sid == "" then return false, "invalid_account_id" end
    local cache = _accountCache[storeKey]
    local acc = (type(aOrSid) == "table") and aOrSid or (cache and cache[sid] or nil)
    if type(acc) ~= "table" then return true, nil end
    normalizeAccountRecord(acc, sid)
    local initBoth = (tonumber(acc._seq) or 0) == 0
    local ok, err = WH_Storage.saveDualSlot("casino", accountShardKey(storeKey, sid), acc, initBoth, opts)
    if not ok then
        _dirtyAccounts[storeKey] = _dirtyAccounts[storeKey] or {}
        _dirtyAccounts[storeKey][sid] = true
        print("[MewrenCasino] ERROR: saveAccount failed sid=" .. tostring(sid) .. " err=" .. tostring(err))
        return false, err
    end
    if _dirtyAccounts[storeKey] then
        _dirtyAccounts[storeKey][sid] = nil
    end
    return true, nil
end

function E.saveMeta(opts)
    local storeKey = currentStoreKey()
    local d = _dbCache[storeKey]
    if not d then return true, nil end
    local force = type(opts) == "table" and opts.force == true
    if not force and not _dirtyMeta[storeKey] then return true, nil end
    trimAudit(d.audit)
    local initBoth = (tonumber(d._seq) or 0) == 0
    local saveOpts = opts
    if saveOpts == nil and not initBoth then
        saveOpts = { skipReadBack = true }
    end
    local ok, err = WH_Storage.saveDualSlot("casino", storeKey, d, initBoth, saveOpts)
    if not ok then
        _dirtyMeta[storeKey] = true
        print("[MewrenCasino] ERROR: saveMeta failed key=" .. tostring(storeKey) .. " err=" .. tostring(err))
        return false, err
    end
    _dirtyMeta[storeKey] = nil
    return true, nil
end

function E.saveDb(opts)
    local storeKey = currentStoreKey()
    local d = _dbCache[storeKey]
    if not d then return true, nil end
    local allOk = true
    local firstErr = nil
    local dirtyMap = _dirtyAccounts[storeKey]
    if dirtyMap then
        local dirtyIds = {}
        for sid in pairs(dirtyMap) do
            dirtyIds[#dirtyIds + 1] = sid
        end
        for i = 1, #dirtyIds do
            local okA, errA = E.saveAccount(dirtyIds[i], opts)
            if not okA and allOk then
                allOk = false
                firstErr = errA
            end
        end
    end
    local okM, errM = E.saveMeta(opts)
    if not okM and allOk then
        allOk = false
        firstErr = errM
    end
    return allOk, firstErr
end

function E.flushAccount(playerOrSid)
    local storeKey = currentStoreKey()
    local sid = type(playerOrSid) == "string" and playerOrSid or E.id(playerOrSid)
    if type(sid) ~= "string" or sid == "" then return true, nil end
    local dirtyMap = _dirtyAccounts[storeKey]
    if dirtyMap and dirtyMap[sid] then
        return E.saveAccount(sid)
    end
    return true, nil
end

local function flushOnWorldSave(tag)
    local ok, err = E.saveDb()
    if not ok then
        print("[MewrenCasino] ERROR: " .. tostring(tag) .. " saveDb failed: " .. tostring(err))
    end
end

if Events and not E._saveEventsAttached then
    E._saveEventsAttached = true
    if Events.OnSave then
        Events.OnSave.Add(function() flushOnWorldSave("OnSave") end)
    end
    if Events.OnServerFinishSaving then
        Events.OnServerFinishSaving.Add(function() flushOnWorldSave("OnServerFinishSaving") end)
    end
    if Events.OnPlayerDisconnect then
        Events.OnPlayerDisconnect.Add(function(p) E.flushAccount(p) end)
    end
end

function E.integer(n,lo,hi) return type(n)=="number" and n==n and n==math.floor(n) and n>=lo and n<=hi end
-- Match Activity Center MAT_Core.identity: dedicated and hosted servers must
-- expose the exact Agent protocol before accepting any account identity.
function E.bridgeReady()
    if not C.usesSteamIdentity() or not isServer() then return true end
    local ok,protocol=pcall(function() return getSteamIDFromUsername(nil) end)
    return ok and protocol=="mewren-steam-identity-v1"
end
function E.id(p)
    if not p then return nil end
    if not C.usesSteamIdentity() then
        -- The same vanilla descriptor ID used by Activity Center character
        -- statistics, scoped by the authenticated player name. No Agent calls.
        local ok,name,id=pcall(function()
            local descriptor=p:getDescriptor()
            return p:getUsername(),descriptor and descriptor:getID()
        end)
        if ok and type(name)=="string" and name~="" and E.integer(id,0,2147483647) then
            return "character:"..name..":"..string.format("%.0f",id)
        end
        return nil
    end
    -- This is the same authenticated Steam account key as the Activity Center.
    -- Its identity resolver caches a stable result per player/login name.
    if ActivityIdentity.useSteamID() and (isServer() or isClient()) then
        local id=ActivityIdentity.identity(p)
        if type(id)=="string" and id:match("^7656119%d%d%d%d%d%d%d%d%d%d$") then return id end
        return nil
    end
    -- Rare mixed sandbox configuration, or standalone single-player: preserve
    -- the original direct Steam lookup, never substitute a character wallet key.
    if isServer() and not E.bridgeReady() then return nil end
    if getSteamIDFromUsername then
        local ok,id=pcall(getSteamIDFromUsername,p:getUsername())
        if ok and type(id)=="string" and id:match("^7656119%d%d%d%d%d%d%d%d%d%d$") then return id end
    end
    return nil
end
function E.uid(prefix)
    local d=E.db();d.seq=d.seq+1
    E.markMetaDirty()
    return (prefix or "tx")..":"..tostring(d.seq)..":"..tostring(ZombRand(1000000000))
end
local function nowEpochSec()
    if getTimestamp then
        local ok, v = pcall(getTimestamp)
        if ok and tonumber(v) then return math.floor(tonumber(v)) end
    end
    if getTimestampMs then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return math.floor(tonumber(v) / 1000) end
    end
    return 0
end
function E.log(a,kind,r,b,ref)
    local d=E.db();local row={kind=kind,sid=a.sid,r=r or 0,b=b or 0,ref=ref,time=nowEpochSec()}
    d.audit[#d.audit+1]=row
    E.markAccountDirty(a)
    E.markMetaDirty()
end
function E.account(p)
    local id=E.id(p);if not id then return nil end
    local d=E.db();local a=d.accounts[id]
    local created = false
    if not a then
        a={sid=id,r=0,b=0,growth=0,points=0,remainder=0,holds={},stacks={},stats={},requests={},requestOrder={}}
        -- Legacy v0.1 SteamID import
        if C.usesSteamIdentity() and type(ModData) == "table" and type(ModData.exists) == "function" then
            local okEx, hasV1 = pcall(ModData.exists, "MewrenCasino_V1")
            if not okEx then
                error("casino_v1_legacy_exists_error")
            end
            if hasV1 == true then
                local okGet, old = pcall(ModData.get, "MewrenCasino_V1")
                if not okGet or type(old) ~= "table" then
                    error("casino_v1_legacy_read_error")
                end
                local rec = old.accounts and old.accounts["steam:"..id]
                if rec then a.r=math.max(0,tonumber(rec.balance) or 0);a.importedV1=true end
            end
        end
        d.accounts[id]=a
        created = true
    end
    normalizeAccountRecord(a, id)
    local uname = p:getUsername()
    if a.name ~= uname then
        a.name = uname
        E.markAccountDirty(a)
    end
    if d.aliases[uname] ~= id then
        d.aliases[uname] = id
        E.markMetaDirty()
    end
    if created then
        E.markAccountDirty(a)
    end
    return a
end
function E.player(name)
    if not name then return nil end
    if isServer() then
        if getOnlinePlayers then
            local list=getOnlinePlayers()
            if list then for i=0,list:size()-1 do
                local p=list:get(i)
                if p and tostring(p:getUsername())==tostring(name) then return p end
            end end
        end
        return nil
    end
    if getNumActivePlayers and getSpecificPlayer then
        for i=0,getNumActivePlayers()-1 do
            local p=getSpecificPlayer(i)
            if p and tostring(p:getUsername())==tostring(name) then return p end
        end
    end
    return nil
end

function E.byName(name)
    local d=E.db()
    -- Live seats pin their original account, including character-test mode.
    -- Recreating a character with the same display/login name cannot redirect a payout.
    local id=C.Rooms and C.Rooms.owner(name) or nil
    id=id or d.aliases[name];return id and d.accounts[id] or nil
end
function E.total(v) return (v.r or 0)+(v.b or 0) end
function E.add(dst,src) dst.r=dst.r+src.r;dst.b=dst.b+src.b end
function E.split(dst,n)
    assert(E.integer(n,0,C.Config.maxBalance) and E.total(dst)>=n,C.text("IGUI_MewrenCasino_Local_0049"))
    local b=math.min(dst.b,n);dst.b=dst.b-b;dst.r=dst.r-(n-b)
    return {b=b,r=n-b}
end
-- Keep this player's returned bonus principal; all actual winnings are redeemable.
-- A loss consumes redeemable principal first. Refunds use E.refund, not this path.
function E.classify(stake,returned)
    local b=math.min(stake.b or 0,returned)
    return {b=b,r=returned-b}
end
local function scan(container,predicate,found,depth)
    found=found or {};depth=depth or 0;if depth>16 then return found end
    local items=container:getItems()
    for i=0,items:size()-1 do
        local item=items:get(i)
        if predicate(item) then found[#found+1]=item end
        if instanceof(item,"InventoryContainer") then scan(item:getInventory(),predicate,found,depth+1) end
    end
    return found
end
E.scan=scan
function E.card(p)
    local id=E.id(p);if not id then return nil end
    local cards=scan(p:getInventory(),function(i)
        local md=i:getModData()
        return i:getFullType()=="KnoxGamble.RewardsCard" and md.mcOwner==id and md.mcSerial
            and E.db().cards and E.db().cards[md.mcSerial]==id
    end)
    return cards[1]
end
function E.snapshot(p,n) return E.card(p) and n or 0 end
function E.points(a,eligible,game,ref)
    if eligible<=0 then return end
    local numerator=eligible*C.Config.pointScale+(a.remainder or 0)
    local inc=math.floor(numerator/C.Config.pointsPer)
    a.remainder=numerator-inc*C.Config.pointsPer
    a.growth=a.growth+inc;a.points=a.points+inc
    E.log(a,"points",inc,inc,ref)
end
function E.stat(a,game,stake,returned)
    local s=a.stats[game] or {bet=0,returned=0,plays=0};a.stats[game]=s
    s.bet=s.bet+stake;s.returned=s.returned+returned;s.plays=s.plays+1;s.best=math.max(s.best or 0,returned)
    E.markAccountDirty(a)
end
function E.push(p)
    if not p then return end
    local a=E.account(p);if not a then return end
    -- A failed client notification must never interrupt a committed debit,
    -- payout, or the remaining participants' settlement.
    local ok,err=pcall(function()C.emit(p,"Mewren_Casino","State",E.state(p))end)
    if not ok then print("[MewrenCasino] account notification failed: "..tostring(err)) end
end
function E.state(p)
    local a=E.account(p);if not a then return {error=C.text(C.usesSteamIdentity() and "IGUI_MewrenCasino_Local_0050" or "IGUI_MewrenCasino_CharacterIdentityPending")} end
    local tier=C.tier(a.growth/C.Config.pointScale)
    local nextTier
    for _,t in ipairs(C.Config.tiers) do if t.at>a.growth/C.Config.pointScale then nextTier={id=t.id,name=t.name,at=t.at};break end end
    local gifts={}
    for sku,g in pairs(C.Services and C.Services.Gifts or {}) do gifts[#gifts+1]={sku=sku,label=g.label,price=g.price,item=g.item} end
    table.sort(gifts,function(x,y)return x.sku<y.sku end)
    local market=C.Services and C.Services.market(p)
    return {sid=a.sid,identityMode=C.usesSteamIdentity() and "steam" or "character",member=a.member==true,cardPrice=C.Config.cardPrice,reissuePrice=C.Config.reissuePrice,ticketPrices=C.Config.ticketPrices,
        marketReady=market~=nil,marketCoins=(market and YeseMarketServer and type(YeseMarketServer.GetCoins)=="function") and YeseMarketServer.GetCoins(p) or nil,gifts=gifts,nextTier=nextTier,pointsPer=C.Config.pointsPer,total=E.total(a),redeemable=a.r,reward=a.b,growth=a.growth/C.Config.pointScale,
        points=a.points/C.Config.pointScale,tier=tier.id,tierName=C.text("IGUI_MewrenCasino_Local_0051")..tier.name..C.text("IGUI_MewrenCasino_Local_0052"),
        hasCard=E.card(p)~=nil,losersNeed=tier.second,zones=C.Config.zones,servicePoints=C.Config.servicePoints}
end
function E.hold(p,n,game,key)
    local a=E.account(p)
    if not a or not E.integer(n,1,C.Config.maxTransaction) or E.total(a)<n then return false end
    local hkey=game..":"..(key or "main")
    local h=a.holds[hkey] or {r=0,b=0,eligible=0,game=game,id=E.uid(game)}
    local eligible=E.snapshot(p,n)
    local part=E.split(a,n);E.add(h,part);h.eligible=h.eligible+eligible;a.holds[hkey]=h
    E.log(a,"hold",-part.r,-part.b,h.id);E.push(p);return true,hkey
end
function E.refund(a,key,n)
    local h=a.holds[key];if not h then return end
    n=n or E.total(h);local before=E.total(h)
    local part=E.split(h,n);h.eligible=math.max(0,h.eligible-math.min(h.eligible,n))
    E.add(a,part);if n==before then a.holds[key]=nil end
    E.log(a,"refund",part.r,part.b,h.id)
end
function E.houseAccount(a,key,returned,stays)
    assert(type(returned)=="number" and returned==returned and returned>=0
        and returned<math.huge and returned==math.floor(returned),"invalid house settlement amount")
    local h=a.holds[key];if not h then error(C.text("IGUI_MewrenCasino_Local_0053")..tostring(key)) end
    local out=E.classify(stays and fresh() or h,returned);E.add(a,out)
    E.points(a,h.eligible,h.game,h.id);E.stat(a,h.game,E.total(h),returned)
    if stays then h.eligible=0 else a.holds[key]=nil end
    E.log(a,"house",out.r,out.b,h.id)
end
function E.house(p,game,returned,key)
    local a=assert(E.account(p));E.houseAccount(a,game..":"..(key or "main"),returned);pcall(E.push,p);return 0
end
function E.refundPlayer(p,game,n,key)
    local a=E.account(p);if a then E.refund(a,game..":"..(key or "main"),n);E.push(p) end
    return 0
end
function E.groupFinish(m,winner,game,draw)
    if m.mcSettled then return end;m.mcSettled=true
    if m.mode=="fun" then
        for _,s in ipairs(m.seats) do s.staked=0 end
        return
    end
    local contributions={};local total=0
    for i,s in ipairs(m.seats) do
        if s.user then
            local a=E.byName(s.user);local key=game..":main";local h=a and a.holds[key]
            if h then contributions[i]={a=a,h=h};total=total+E.total(h) end
        end
    end
    for i,c in pairs(contributions) do
        local a,h=c.a,c.h
        if draw then E.add(a,h) else E.points(a,h.eligible,game,h.id) end
        a.holds[game..":main"]=nil
        E.markAccountDirty(a)
    end
    if not draw and contributions[winner] then
        local c=contributions[winner];local otherHuman=false
        for i,_ in pairs(contributions) do if i~=winner then otherHuman=true end end
        local returned=otherHuman and total or E.total(c.h)*2
        -- Opponents' losses are winnings. Only the winner's own bonus principal
        -- returns as bonus; draws above return every player's original funds.
        local out=E.classify(c.h,returned)
        E.add(c.a,out);E.stat(c.a,game,E.total(c.h),returned);E.log(c.a,"match",out.r,out.b,c.h.id)
    end
    for _,s in ipairs(m.seats) do
        if s.user then local p=E.player(s.user);if p then E.push(p) end end
        s.staked=0
    end
end
function E.buyIn(p,n,game)
    local a=E.account(p);if not a or E.total(a)<n or not E.integer(n,1,C.Config.maxTransaction) then return nil end
    if game=="poker" and a.holds["poker:hand"] then return nil end
    local stack=a.stacks[game] or {r=0,b=0,eligible=0};E.add(stack,E.split(a,n));a.stacks[game]=stack
    E.markAccountDirty(a)
    E.push(p);return n
end
function E.stack(name,game) local a=E.byName(name);return a and a.stacks[game],a end
function E.cashOut(name,game)
    local st,a=E.stack(name,game);if not st then return 0 end
    E.add(a,st)
    if game=="poker" and a.holds["poker:hand"] then a.stacks[game]={r=0,b=0,eligible=0}
    else a.stacks[game]=nil end
    E.markAccountDirty(a)
    local p=E.player(name);if p then E.push(p) end
    return 0
end
function E.pokerPay(s,n)
    if not s.username or s.mcPractice then return end
    local st,a=E.stack(s.username,"poker");assert(st,C.text("IGUI_MewrenCasino_Local_0054"))
    local p=E.player(s.username);local eligible=p and E.snapshot(p,n) or 0
    local part=E.split(st,n);local h=a.holds["poker:hand"]
    if not h then h={r=0,b=0,eligible=0,game="poker",id=E.uid("poker"),segments={}};a.holds["poker:hand"]=h end
    E.add(h,part)
    part.eligible=eligible
    h.eligible=h.eligible+part.eligible;h.segments[#h.segments+1]=part
    E.markAccountDirty(a)
end
local function slice(h,offset,n)
    local out={b=0,r=0,eligible=0}
    for _,v in ipairs(h.segments or {}) do
        local size=E.total(v);local take=math.max(0,math.min(size,offset+n)-math.max(0,offset))
        if take>0 then
            local start=math.max(0,offset);local b=math.max(0,math.min(v.b,start+take)-start)
            out.b=out.b+b;out.r=out.r+take-b
            if v.eligible>0 then out.eligible=out.eligible+take end
        end
        offset=offset-size
    end
    return out
end
function E.pokerLayer(t,previous,level,winners)
    if isClient() or t.mcPractice then return end
    local pot,contrib,humans=0,{},{}
    for i,s in ipairs(t.seats) do
        local amount=math.max(0,math.min(s.total,level)-math.min(s.total,previous));pot=pot+amount
        if amount>0 then
            if s.username then
                local st,a=E.stack(s.username,"poker");local h=a.holds["poker:hand"]
                local part=slice(h,previous,amount);contrib[i]=part;humans[i]=true
            else contrib[i]={r=amount,b=0,eligible=0} end
        end
    end
    local count=0;for _ in pairs(contrib) do count=count+1 end
    if count>1 then for i,v in pairs(contrib) do
        if humans[i] then local _,a=E.stack(t.seats[i].username,"poker");E.points(a,v.eligible,"poker","layer");E.stat(a,"poker",E.total(v),0) end
    end end
    local share=math.floor(pot/#winners);local odd=pot-share*#winners
    for n,i in ipairs(winners) do
        local s=t.seats[i];local out=share+(n==1 and odd or 0)
        if s.username then
            local st,a=E.stack(s.username,"poker");local own=contrib[i] or fresh()
            local credit
            -- Each side pot has its own principal slice. Uncalled funds keep
            -- their source; contested winnings become redeemable, including
            -- chips lost by an opponent who used bonus funds.
            if count==1 then credit=own else credit=E.classify(own,out) end
            E.add(st,credit);a.stats.poker=a.stats.poker or {bet=0,returned=0,plays=0};a.stats.poker.returned=a.stats.poker.returned+out
            E.markAccountDirty(a)
        end
    end
end
function E.pokerAbandon(t)
    if t.mcPractice then return end
    for _,s in ipairs(t.seats) do if s.username then
        local st,a=E.stack(s.username,"poker");local h=a and a.holds["poker:hand"]
        if h then
            local matched=0
            for _,other in ipairs(t.seats) do if other~=s then matched=math.max(matched,other.total or 0) end end
            matched=math.min(s.total or 0,matched)
            local used=slice(h,0,matched);local back=slice(h,matched,E.total(h)-matched)
            E.add(a,back);E.points(a,used.eligible,"poker",h.id);E.stat(a,"poker",matched,0)
            a.holds["poker:hand"]=nil
            E.markAccountDirty(a)
        end
        E.cashOut(s.username,"poker")
    end end
end

function E.pokerDone(t)
    if isClient() or t.mcPractice then return end
    for _,s in ipairs(t.seats) do if s.username then
        local _,a=E.stack(s.username,"poker");if a then
            a.holds["poker:hand"]=nil
            E.markAccountDirty(a)
            if s.mcDeparted then E.cashOut(s.username,"poker") else local p=E.player(s.username);if p then E.push(p) end end
        end
    end end
end
function E.mahjongPayments(t,winner,payments)
    if isClient() or t.mcPractice then return end
    local win=t.seats[winner];local wst,wa
    if win.owner then wst,wa=E.stack(win.owner,"mahjong") end
    for i,n in pairs(payments) do
        local s=t.seats[i]
        if s.owner then
            local st,a=E.stack(s.owner,"mahjong");E.split(st,n)
            E.markAccountDirty(a)
            if wst then E.add(wst,{r=n,b=0}); E.markAccountDirty(wa) end
        elseif wst then
            -- Payments are profit; the winner's own principal stayed in its stack.
            E.add(wst,{r=n,b=0}); E.markAccountDirty(wa)
        end
    end
end
function E.recover(p)
    local a=E.account(p);if not a then return end
    local crapsLocked = type(WH_Storage.getPersistentLock) == "function"
        and WH_Storage.getPersistentLock("casino", "craps") == true
    if a.recoveredBoot==E.boot then
        if a.crapsRecoveryDeferredBoot == E.boot and not crapsLocked then
            local changed = false
            for key,h in pairs(a.holds) do
                if type(key) == "string" and key:sub(1, 6) == "craps:" then
                    E.add(a,h);a.holds[key]=nil;changed=true
                end
            end
            if a.stacks and a.stacks["craps"] then
                E.add(a,a.stacks["craps"]);a.stacks["craps"]=nil;changed=true
            end
            a.crapsRecoveryDeferredBoot = nil
            if changed then E.markAccountDirty(a) end
        end
        return
    end
    a.recoveredBoot=E.boot
    local skippedCraps = false
    local recoveredAny = false
    for key,h in pairs(a.holds) do
        if crapsLocked and type(key) == "string" and key:sub(1, 6) == "craps:" then
            skippedCraps = true
        else
            E.add(a,h);a.holds[key]=nil;recoveredAny=true
        end
    end
    for game,st in pairs(a.stacks) do
        if crapsLocked and game == "craps" then
            skippedCraps = true
        else
            E.add(a,st);a.stacks[game]=nil;recoveredAny=true
        end
    end
    a.crapsRecoveryDeferredBoot = skippedCraps and E.boot or nil
    if recoveredAny then E.markAccountDirty(a) end
end
E.boot=tostring(getTimestampMs())..":"..tostring(ZombRand(1000000000))
function E.mergeHolds(name,game,keep,drop)
    if not keep or not drop or keep==drop then return end
    local a=E.byName(name);local dst=a and a.holds[game..":"..keep];local src=a and a.holds[game..":"..drop]
    if not src then return end
    if dst then E.add(dst,src);dst.eligible=dst.eligible+src.eligible else a.holds[game..":"..keep]=src end
    a.holds[game..":"..drop]=nil
    E.markAccountDirty(a)
end
function E.crapsResult(name,result,point,deferPush)
    if result.outcome=="move" then return end
    local a=E.byName(name);if not a then return end
    local bet=result.bet;local flat=bet.mcKey and ("craps:"..bet.mcKey);local odds=bet.mcOdds and ("craps:"..bet.mcOdds)
    if not flat or not a.holds[flat] then return end
    local h=a.holds[flat];local oh=odds and a.holds[odds];local back=result.back or 0
    -- Come odds are off on the come-out and are a source-preserving refund.
    local refundOdds=bet.kind=="come" and point==nil and (bet.odds or 0)>0
    if result.outcome=="push" then
        E.refund(a,flat);if oh then E.refund(a,odds) end
    elseif result.stays then
        -- Place/Hardways principal stays locked; this payment is entirely profit.
        local out={r=back,b=0}
        E.add(a,out);E.points(a,h.eligible,"craps",h.id);h.eligible=0
        E.stat(a,"craps",E.total(h),back)
    else
        if oh and not refundOdds then E.add(h,oh);h.eligible=h.eligible+oh.eligible;a.holds[odds]=nil end
        if oh and refundOdds then local amount=E.total(oh);E.refund(a,odds);back=back-amount end
        E.houseAccount(a,flat,math.max(0,back))
    end
    E.markAccountDirty(a)
    if not deferPush then local p=E.player(name);if p then E.push(p) end end
end

function E.mahjongStart(t)
    if isClient() or t.mcPractice then return end
    -- Mahjong declares the base stake at the start of each hand, not when buying the table stack.
    -- Fan changes the final payment, not the already-placed base wager or membership eligibility.
    for _,s in ipairs(t.seats) do
        if s.owner then
            local st,a=E.stack(s.owner,"mahjong");local p=E.player(s.owner)
            s.mcCardAtStart=p and E.card(p)~=nil or false
            s.mcSourceAtStart={r=st.r,b=st.b}
            local amount=math.min(t.stake,E.total(st))
            E.points(a,s.mcCardAtStart and amount or 0,"mahjong",E.uid("mj_hand"));E.stat(a,"mahjong",amount,0)
            if p then E.push(p) end
        end
    end
end

return E
