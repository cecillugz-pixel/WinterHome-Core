-- Multiplayer clients must not initialize authoritative server services.
if isClient and isClient() then return end
local Transport=require "MewrenActivity/MAC_Transport"
require "MewrenActivity/MAC_Config"
require "MewrenActivity/MAC_Journal"
if MewrenActivityServer and MewrenActivityServer.loaded then return end
MewrenActivityServer = MewrenActivityServer or {}
local S=MewrenActivityServer
S.loaded=true
local MODULE="MewrenActivityCenter"
local DATA_KEY="MewrenActivityCenter_v1"
local db=nil
local session={}
local killRowCache=setmetatable({},{__mode="k"})
local KillRouter=require "MewrenActivity/MAC_KillRouter"
local Actions=require "MewrenActivity/MAC_ActionCore"
local nextTick=0
local Scheduler=require "MewrenActivity/MAC_ConfigScheduler"
local rate={}
local attentionRate={}
local attentionSent={}

local function log(message) print("[MewrenActivity] "..tostring(message)) end
local function clock() return getTimestamp() end
local function config() return MAC_Config.get() end
local function hasOnlineAction()
    local cfg=config()
    if not cfg or type(cfg.actions)~="table" then return false end
    for _,a in ipairs(cfg.actions) do if a.type=="ONLINE_MINUTES" then return true end end
    return false
end
local WH_Storage=require "Core/WH_Storage"
local dirty=false
local dualInitialized=false
local lastSaveAt=0
local SAVE_INTERVAL_SECONDS=60
local SERVER_ACTION_FIELDS={
    GUILD_CONTRIBUTION="guildContributions",
    WORLD_BOSS="worldBoss",
    AIRDROP="airdrop",
    FISHING_CONTEST="fishingContest",
}
local function saveBucket(force)
    if not db then return true end
    if not dirty and not force then return true end
    local initBoth=(not dualInitialized) or ((tonumber(db._seq) or 0)==0)
    local ok,err=WH_Storage.saveDualSlot("activity", "accounts", db, initBoth)
    if ok then
        dirty=false
        dualInitialized=true
        lastSaveAt=clock()
    else
        dirty=true
        log("ERROR: saveBucket failed: "..tostring(err))
    end
    return ok,err
end
S.saveDb = function() return saveBucket(true) end
S.flushDirty = function() return saveBucket(false) end
S.resetCache = function(discardUnsaved)
    if dirty and db and not discardUnsaved then
        local ok,err=saveBucket(false)
        if not ok then
            log("ERROR: resetCache aborted due to save failure: "..tostring(err))
            return false,err
        end
    end
    db = nil; dirty = false; dualInitialized = false; lastSaveAt = 0
    killRowCache = setmetatable({}, {__mode="k"})
    session = {}; attentionSent = {}; attentionRate = {}
    return true
end
local bucket
function S.getUsernameSteam(lowerName)
    if type(lowerName) ~= "string" or lowerName == "" then return nil end
    local okB, data = pcall(bucket)
    if not okB or type(data) ~= "table" then return nil end
    local mappings = data.usernameSteam
    return type(mappings) == "table" and mappings[lowerName] or nil
end
bucket = function()
    if not db then
        local loaded, err, meta = WH_Storage.loadDualSlot("activity", "accounts")
        if err then
            local incompleteFirst = (err == "corrupt_save") and type(meta) == "table"
                and meta.source == "modstorage" and meta.migrated == false
            if not incompleteFirst then
                error("activity_storage_load_failed: " .. tostring(err))
            end
            local legacyLoaded, srcTag, legacyErr = WH_Storage.loadDomainTable("activity", "accounts", DATA_KEY, nil)
            if legacyErr or type(legacyLoaded) ~= "table" or (srcTag ~= "modstorage" and srcTag ~= "legacy_gmd") then
                error("activity_storage_load_failed: " .. tostring(err))
            end
            log("WARN: incomplete first dual-slot migration detected; recovering from legacy source=" .. tostring(srcTag))
            db = legacyLoaded
            dualInitialized = false
            if type(db.accounts) ~= "table" then db.accounts = {} end
            dirty = true
            saveBucket(true)
            return db
        end
        if type(loaded) == "table" then
            db = loaded
            dualInitialized = type(meta) == "table" and meta.source == "modstorage" and meta.migrated == true
            if type(db.accounts) ~= "table" then db.accounts = {}; dirty = true end
            if not dualInitialized then dirty = true; saveBucket(true) end
        else
            local legacyLoaded, srcTag, legacyErr = WH_Storage.loadDomainTable("activity", "accounts", DATA_KEY, function()
                return { accounts = {} }
            end)
            if legacyErr or type(legacyLoaded) ~= "table" then
                error("activity_storage_load_failed: " .. tostring(legacyErr))
            end
            db = legacyLoaded
            dualInitialized = false
            if type(db.accounts) ~= "table" then db.accounts = {} end
            if srcTag == "modstorage" or srcTag == "legacy_gmd" then
                dirty = true; saveBucket(true)
            end
        end
    end
    return db
end
if Events then
    if Events.OnSave then Events.OnSave.Add(function() saveBucket(false) end) end
    if Events.OnServerFinishSaving then Events.OnServerFinishSaving.Add(function() saveBucket(false) end) end
    if Events.OnPlayerDisconnect then Events.OnPlayerDisconnect.Add(function() saveBucket(false) end) end
end
local today
local legacyConflictLogged={}
local function addClaimTokens(destination,source)
    for key,token in pairs(source or {}) do
        local old=destination[key]
        local function priority(t)
            if type(t)~="table" then return 0 end
            if t.status=="done" then return 3 end
            if t.status=="review" or t.currencyState=="attempting" or t.itemState=="attempting" then return 2 end
            return 1
        end
        if priority(token)>priority(old) then destination[key]=token end
    end
end
-- Validate and copy only when an old username first joins its Steam account.
-- The live row must not change until every legacy field and journal reconciles.
local migrationFailures={}
local function migrationCopy(value,seen,depth,budget)
    if type(value)~="table" then
        if value~=nil and type(value)~="number" and type(value)~="string" and type(value)~="boolean" then
            error("unsupported account value")
        end
        return value
    end
    seen,depth,budget=seen or {},depth or 0,budget or {left=8192}
    if depth>16 or seen[value] then error("invalid account nesting") end
    seen[value]=true
    local result={}
    for key,item in pairs(value) do
        budget.left=budget.left-1
        if budget.left<0 or (type(key)~="string" and type(key)~="number") then error("invalid account size/key") end
        result[key]=migrationCopy(item,seen,depth+1,budget)
    end
    seen[value]=nil
    return result
end
local function migrationNumber(value,maximum,label)
    if value==nil then return 0 end
    local n=tonumber(value)
    if not n or n~=n or n<0 or n>maximum or n~=math.floor(n) then error("invalid "..label) end
    return n
end
local function validateClaims(claims)
    if claims==nil then return end
    if type(claims)~="table" then error("invalid claims") end
    for key,token in pairs(claims) do
        if type(key)~="string" or type(token)~="table"
            or (token.status~="pending" and token.status~="done" and token.status~="review") then
            error("invalid claim token")
        end
        for _,field in ipairs({"currencyState","itemState"}) do
            local state=token[field]
            if state~=nil and state~="attempting" and state~="done" then error("invalid claim component") end
        end
    end
end
local function validateMigrationRow(row,monthKey,dayKey)
    if type(row)~="table" then error("invalid account row") end
    if row.month~=nil then
        local m=row.month
        if type(m)~="table" or type(m.key)~="string" or not m.key:match("^%d%d%d%d%d%d$") then error("invalid month") end
        if m.key==monthKey then
            migrationNumber(m.count,28,"sign count")
            if m.lastDay~=nil and (type(m.lastDay)~="string"
                or (m.lastDay~="" and not m.lastDay:match("^%d%d%d%d%d%d%d%d$"))) then error("invalid sign date") end
            validateClaims(m.claims)
        end
    end
    if row.day~=nil then
        local d=row.day
        if type(d)~="table" or type(d.key)~="string" or not d.key:match("^%d%d%d%d%d%d%d%d$") then error("invalid day") end
        if d.key==dayKey then
            migrationNumber(d.onlineSeconds,86400,"online seconds")
            migrationNumber(d.kills,100000,"daily kills")
            migrationNumber(d.marketTransactions,100000000,"market transactions")
            for _,field in pairs(SERVER_ACTION_FIELDS) do migrationNumber(d[field],100000,field) end
            if d.samples~=nil then
                if type(d.samples)~="table" then error("invalid kill samples") end
                for id,value in pairs(d.samples) do
                    if type(id)~="string" then error("invalid kill sample key") end
                    migrationNumber(value,100000000,"kill sample")
                end
            end
            validateClaims(d.claims)
        end
    end
end
local function migrateLegacyAccount(player,account)
    if type(account)~="string" or account:sub(1,6)~="steam:" then return true end
    local username=Transport.accountId(player)
    if not username or username:sub(1,9)~="username:" then return false end
    local store=bucket()
    store.legacyMigration=store.legacyMigration or {}
    store.usernameSteam=store.usernameSteam or {}
    local name=username:sub(10)
    local prior=store.legacyMigration[username]
    if prior and prior~=account then
        if legacyConflictLogged[username]~=account then
            legacyConflictLogged[username]=account
            log("LEGACY IDENTITY CONFLICT "..username.." already migrated to "..prior)
        end
        return false
    end
    if prior==account then
        if store.usernameSteam[name]~=account then
            store.usernameSteam[name]=account
            dirty=true
        end
        return true
    end
    local now=clock()
    local failure=migrationFailures[username]
    -- Only failed attempts are throttled. Successful users take the fast path above.
    if failure and now>=failure.at and now-failure.at<10 then return false end
    local dayKey,monthKey=today(now)
    local ok,candidate=pcall(function()
        MAC_Journal.init()
        if MAC_Journal.broken then error("journal unavailable") end
        local live=store.accounts[account] or {}
        local legacy=store.accounts[username]
        validateMigrationRow(live,monthKey,dayKey)
        if legacy~=nil then validateMigrationRow(legacy,monthKey,dayKey) end
        local target=migrationCopy(live)
        if not target.month or target.month.key<monthKey then
            target.month={key=monthKey,count=0,lastDay="",claims={}}
        end
        if not target.day or target.day.key<dayKey then
            target.day={key=dayKey,onlineSeconds=0,kills=0,marketTransactions=0,samples={},claims={}}
        end
        if target.month.key~=monthKey or target.day.key~=dayKey
            or (legacy and legacy.month and legacy.month.key>monthKey)
            or (legacy and legacy.day and legacy.day.key>dayKey) then error("clock rollback") end
        local m,d=target.month,target.day
        m.count=migrationNumber(m.count,28,"sign count");m.lastDay=m.lastDay or "";m.claims=m.claims or {}
        d.onlineSeconds=migrationNumber(d.onlineSeconds,86400,"online seconds")
        d.kills=migrationNumber(d.kills,100000,"daily kills")
        d.marketTransactions=migrationNumber(d.marketTransactions,100000000,"market transactions")
        for _,field in pairs(SERVER_ACTION_FIELDS) do d[field]=migrationNumber(d[field],100000,field) end
        d.samples=d.samples or {};d.claims=d.claims or {}
        for id,value in pairs(d.samples) do d.samples[id]=migrationNumber(value,100000000,"kill sample") end
        if legacy then
            -- Detach copied claim tokens too; journal reconciliation cannot touch the source.
            legacy=migrationCopy(legacy)
            local oldMonth,oldDay=legacy.month,legacy.day
            if oldMonth and oldMonth.key==monthKey then
                m.count=math.max(m.count,migrationNumber(oldMonth.count,28,"sign count"))
                if (oldMonth.lastDay or "")>m.lastDay then m.lastDay=oldMonth.lastDay end
                addClaimTokens(m.claims,oldMonth.claims)
            end
            if oldDay and oldDay.key==dayKey then
                d.onlineSeconds=math.min(86400,d.onlineSeconds+migrationNumber(oldDay.onlineSeconds,86400,"online seconds"))
                d.kills=math.min(100000,d.kills+migrationNumber(oldDay.kills,100000,"daily kills"))
                d.marketTransactions=math.max(d.marketTransactions,migrationNumber(oldDay.marketTransactions,100000000,"market transactions"))
                for _,field in pairs(SERVER_ACTION_FIELDS) do
                    d[field]=math.min(100000,(d[field] or 0)+migrationNumber(oldDay[field],100000,field))
                end
                for id,value in pairs(oldDay.samples or {}) do
                    d.samples[id]=math.max(tonumber(d.samples[id]) or 0,tonumber(value) or 0)
                end
                addClaimTokens(d.claims,oldDay.claims)
            end
        end
        MAC_Journal.reconcile(username,monthKey,dayKey,target)
        MAC_Journal.reconcile(account,monthKey,dayKey,target)
        if MAC_Journal.broken then error("journal unavailable") end
        return target
    end)
    if not ok then
        local reason=tostring(candidate)
        if not failure or failure.reason~=reason then log("MIGRATION BLOCKED "..username..": "..reason) end
        migrationFailures[username]={at=now,reason=reason}
        return false
    end
    -- Keep the existing row object: confirmed-kill caches may already reference it.
    local target=store.accounts[account]
    if target then target.month,target.day=candidate.month,candidate.day
    else store.accounts[account]=candidate end
    store.accounts[username]=nil
    store.legacyMigration[username]=account
    store.usernameSteam[name]=account
    migrationFailures[username]=nil
    dirty=true
    log("MIGRATED "..username.." -> "..account.." for "..monthKey.."/"..dayKey)
    return true
end
local function accountId(player)
    local account=Transport.rewardAccountId(player)
    if account and not migrateLegacyAccount(player,account) then return nil end
    return account
end
today=function(now)
    local cfg=config()
    local off=cfg and cfg.options.utc_offset_minutes or 480
    local date=os.date("!*t",now+off*60)
    local d=string.format("%04d%02d%02d",date.year,date.month,date.day)
    return d,string.format("%04d%02d",date.year,date.month)
end
local function entry(account)
    local all=bucket().accounts
    if not all[account] then all[account]={} end
    return all[account]
end
local function periodsByAccount(a,now)
    if not a then return nil end
    local row=entry(a)
    local dayKey,monthKey=today(now)
    if not row.month or tostring(row.month.key)<monthKey then
        row.month={key=monthKey,count=0,lastDay="",claims={}}
        dirty=true
    end
    if not row.day or tostring(row.day.key)<dayKey then
        row.day={key=dayKey,onlineSeconds=0,kills=0,marketTransactions=0,samples={},claims={}}
        session[a]=nil
        dirty=true
    end
    if row.month.key~=monthKey or row.day.key~=dayKey then
        -- A wall-clock rollback is not allowed to resurrect old rewards.
        return nil
    end
    if MAC_Journal.reconcile(a,monthKey,dayKey,row) then dirty=true end
    return row,a,dayKey
end
local function periods(player,now)
    return periodsByAccount(accountId(player),now)
end
-- Observe the market's successful server-side settlement ledger, never a
-- client Buy/Sell command or a wallet balance change. Keep the integration in
-- this mod; the market's original function and return value are preserved.
local tradeKinds={goods="out",black="out",recycle="in",trade="both",
    buy_order="both",player_trade="in",furniture="out",animal="out",
    fuel="out",vehicle="out"}
local marketHookOwner,marketHook=nil,nil
local marketHookError=nil
local function validTrade(direction,kind,amount,coins)
    local allowed=tradeKinds[kind]
    if not allowed or (direction~="in" and direction~="out")
        or (allowed~="both" and allowed~=direction) then return false end
    amount,coins=tonumber(amount),tonumber(coins)
    if not amount or amount~=amount or amount<0 or amount>100000000
        or not coins or coins~=coins or coins<0 or coins>1000000000 then return false end
    return amount>0 or (kind=="fuel" and coins>0)
end
local function marketAccount(key)
    local market=YeseMarketServer
    local prefix=market and market.Const and market.Const.PLAYER_KEY_PREFIX or "YeseMarketPlayer_"
    if type(key)~="string" or type(prefix)~="string" or prefix==""
        or key:sub(1,#prefix)~=prefix then return nil end
    local name=key:sub(#prefix+1)
    if #name<1 or #name>100 then return nil end
    return Transport.rewardAccountFromUsername(name)
end
function S.recordMarketTransactionKey(key,direction,kind,amount,coins,timestamp)
    if not config() or not validTrade(direction,kind,amount,coins) then return false end
    local now=clock()
    local stamp=tonumber(timestamp) or now
    if stamp~=stamp or stamp<0 or stamp>now or today(stamp)~=today(now) then return false end
    local row=periodsByAccount(marketAccount(key),now)
    if not row then return false end
    if (row.day.marketTransactions or 0)<1 then
        row.day.marketTransactions=1 -- Only one completed transaction is needed each day.
        dirty=true
    end
    return true
end
local function installMarketHook()
    local market=YeseMarketServer
    if not market or type(market.RecordPlayerFlowByKey)~="function" then return false end
    if marketHookOwner==market and market.RecordPlayerFlowByKey==marketHook then return true end
    local original=market.RecordPlayerFlowByKey
    marketHook=function(key,direction,kind,item,amount,coins,extra)
        local result=original(key,direction,kind,item,amount,coins,extra)
        if type(result)=="table" then
            local ok,err=pcall(S.recordMarketTransactionKey,key,result.direction,result.kind,
                result.amount,result.coins)
            if not ok and marketHookError~=tostring(err) then
                marketHookError=tostring(err)
                log("Market activity observer: "..marketHookError)
            end
        end
        return result
    end
    marketHookOwner=market
    market.RecordPlayerFlowByKey=marketHook
    log("market settlement ledger connected")
    return true
end
local function recoverMarketTrade(player,row,state,now)
    if (row.day.marketTransactions or 0)>=1 then return end
    local username=Transport.accountId(player) or "unknown"
    state.marketRecoveredByUsername=state.marketRecoveredByUsername or {}
    local market=YeseMarketServer
    if not market or marketHookOwner~=market or type(market.PlayerData)~="function"
        or type(market.PlayerKey)~="function"
        or state.marketRecoveredByUsername[username]==row.day.key then return end
    local ok=pcall(function()
        local key=market.PlayerKey(player)
        local data=type(market.DataBucket)=="function" and market.DataBucket(key) or market.PlayerData(player)
        local ledger=data and data.accountFlowLedger
        if type(ledger)~="table" then return end
        -- Native records are newest first. Bound recovery work to the latest
        -- 512 rows; normal new transactions are captured directly by the hook.
        for i=1,math.min(#ledger,512) do
            local record=ledger[i]
            if type(record)=="table" and type(record.timestamp)=="number"
                and S.recordMarketTransactionKey(key,record.direction,record.kind,
                    record.amount,record.coins,record.timestamp) then return end
        end
    end)
    if ok then state.marketRecoveredByUsername[username]=row.day.key end
    return ok
end
local function identity(player)
    local ok,id=pcall(function()
        local d=player:getDescriptor()
        return d and d:getID() or nil
    end)
    return (ok and type(id)=="number" and id>0) and ("character:"..tostring(id)) or nil
end
local function kills(player)
    local ok,val=pcall(function() return player:getZombieKills() end)
    if not ok then return nil end
    val=tonumber(val)
    if not val or val<0 or val>100000000 then return nil end
    return math.floor(val)
end
local function sampleOnline(player,now)
    local row,a=periods(player,now)
    if not row then return end
    local day=row.day
    local state=session[a]
    if not state or state.day~=day.key or state.player~=player then
        state={day=day.key,last=now,player=player}
        session[a]=state
    else
        if now>state.last then
            -- Server wall-clock seconds only. Ignore a long disconnect or clock jump.
            local elapsed=math.min(120,now-state.last)
            local updated=math.min(86400,day.onlineSeconds+elapsed)
            if updated~=day.onlineSeconds then day.onlineSeconds=updated; dirty=true end
        end
        state.last=now
    end
    return row,state
end
local lastTrackOnline=nil
local function syncOnlineTrackState(now)
    local trackOnline=hasOnlineAction()
    if lastTrackOnline==false and trackOnline==true then
        -- Re-establish online sampling baseline when ONLINE_MINUTES is re-enabled.
        for _,st in pairs(session) do if type(st)=="table" then st.last=now end end
    end
    lastTrackOnline=trackOnline
    return trackOnline
end
local function sample(player,now)
    local row,state
    if syncOnlineTrackState(now) then
        row,state=sampleOnline(player,now)
    else
        local a
        row,a=periods(player,now)
        if row and a then
            state=session[a] or {day=row.day.key,last=now,player=player}
            session[a]=state
        end
    end
    if not row then return end
    local day=row.day
    recoverMarketTrade(player,row,state,now)
    local current
    local ident
    if KillRouter.marketEnabled() then
        -- Confirmed kills update day.kills synchronously; do not sample native
        -- lifetime counters as that would double-count or miss kills.
        if day.killSource~="market" then day.killSource="market"; dirty=true end
    else
        if day.killSource=="market" then
            day.samples={}
            day.killSource="native"
            dirty=true
        end
        current=kills(player)
        ident=identity(player)
    end
    if current and ident then
        local prior=day.samples[ident]
        if prior==nil then
            -- First server sample is a baseline; never credit pre-existing lifetime kills.
            day.samples[ident]=current; dirty=true
        elseif current>prior then
            local delta=current-prior
            if delta<=5000 then day.kills=math.min(100000,day.kills+delta) end
            day.samples[ident]=current; dirty=true
        elseif current<prior then
            -- Character kill counter reset: rebase rather than treating it as fresh kills.
            day.samples[ident]=current; dirty=true
        end
    end
    return row
end
function S.recordConfirmedKill(player,zombie)
    if not KillRouter.marketEnabled() then return end
    local now=clock()
    local dayKey=today(now)
    local cached=killRowCache[player]
    local row
    if cached and cached.day==dayKey and cached.row
        and cached.row.day and cached.row.day.key==dayKey then
        row=cached.row
    else
        row=periods(player,now)
        if row then killRowCache[player]={day=dayKey,row=row} end
    end
    if not row then return end
    row.day.kills=math.min(100000,math.max(0,tonumber(row.day.kills) or 0)+1)
    row.day.killSource="market"
    dirty=true
end

local function currentCount(row,kind,cfg)
    local day=row.day
    if kind=="ZOMBIE_KILLS" then return day.kills or 0 end
    if kind=="ONLINE_MINUTES" then return math.floor((day.onlineSeconds or 0)/60) end
    if kind=="SIGN_IN" and cfg.options.sign_in_enabled then
        -- A completed 28-sign-in month also satisfies this daily activity
        -- condition, so the remaining calendar dates do not block 100 points.
        return (row.month.lastDay==day.key or row.month.count>=28) and 1 or 0
    end
    if kind=="MARKET_TRANSACTION" then return day.marketTransactions or 0 end
    local field=SERVER_ACTION_FIELDS[kind]
    if field then return day[field] or 0 end
    return 0
end
local function score(row,cfg)
    local total=0
    local actions={}
    for i,a in ipairs(cfg.actions) do
        local raw=currentCount(row,a.type,cfg)
        local progressed=math.min(a.target,raw)
        local done=raw>=a.target
        if done then total=total+a.points end
        actions[#actions+1]={id=a.id,label=a.label,
            current=progressed,target=a.target,points=a.points,done=done,type=a.type}
    end
    return math.min(cfg.options.target_activity,total),actions
end
local function hasClaimable(row,cfg,activity,player)
    if not cfg.options.enabled then return false end
    local sign=row.month
    if cfg.options.sign_in_enabled and sign.count<28 and sign.lastDay~=row.day.key then
        return true
    end
    if not cfg.options.activity_enabled then return false end
    activity=activity or score(row,cfg,player)
    for _,reward in ipairs(cfg.milestones) do
        local token=(row.day.claims or {})[tostring(reward.points)]
        if activity>=reward.points and (not token or token.status~="done") then return true end
    end
    return false
end
local function sendAttention(player,row,cfg,force)
    local account=accountId(player)
    if not account then return end
    local pending=hasClaimable(row,cfg,nil,player)
    if force or attentionSent[account]~=pending then
        attentionSent[account]=pending
        Transport.reply(player,MODULE,"attention",{hasClaimable=pending,dayKey=row.day.key})
    end
end
local function attention(player)
    local cfg=config()
    if not cfg then
        Transport.reply(player,MODULE,"attention",{error="config_unavailable"})
        return
    end
    local row=sample(player,clock())
    if not row then
        Transport.reply(player,MODULE,"attention",{error="account_unavailable"})
        return
    end
    sendAttention(player,row,cfg,true)
end
local function status(player)
    local cfg=config()
    if not cfg then
        Transport.reply(player,MODULE,"status",{error="config_unavailable"})
        return
    end
    local now=clock()
    sample(player,now)
    local row,a,dayKey=periods(player,now)
    if not row then Transport.reply(player,MODULE,"status",{error="account_unavailable"}); return end
    local scoreValue,actions=score(row,cfg,player)
    local sign=row.month
    local signClaimed={}
    for i=1,sign.count do signClaimed[i]=true end
    local milestoneClaims={}
    for k,v in pairs(row.day.claims or {}) do if v.status=="done" then milestoneClaims[k]=true end end
    local pending=hasClaimable(row,cfg,scoreValue,player)
    attentionSent[a]=pending
    Transport.reply(player,MODULE,"status",{
        enabled=cfg.options.enabled,signEnabled=cfg.options.sign_in_enabled,
        activityEnabled=cfg.options.activity_enabled,
        now=now,dayKey=dayKey,monthKey=sign.key,days=sign.count,
        lastSignDay=sign.lastDay,signClaimed=signClaimed,signRewards=cfg.sign,
        activity=scoreValue,activityTarget=cfg.options.target_activity,
        milestones=cfg.milestones,milestoneClaims=milestoneClaims,actions=actions,
        hasClaimable=pending,
    })
end
S.status=status

local function currencyBalance(market,player,kind)
    if kind=="MewCoins" then return tonumber(market.GetMewCoins(player)) end
    return tonumber(market.GetCoins(player))
end
local function preflight(player,reward,token)
    local market=YeseMarketServer
    if reward.currency and (not token or token.currencyState~="done") then
        local isMew=reward.currency.type=="MewCoins"
        if not market then return false,"market_unavailable" end
        local ok,room
        if isMew then
            if type(market.AddMewCoins)~="function" or type(market.GetMewCoins)~="function"
                or type(market.MAX_ACCOUNT_BALANCE)~="number" then return false,"market_unavailable" end
            ok,room=pcall(function()
                local balance=currencyBalance(market,player,"MewCoins")
                if not balance or balance<0 or balance~=math.floor(balance) then error("invalid Mew Coin balance") end
                return market.MAX_ACCOUNT_BALANCE-balance
            end)
        else
            if type(market.AddCoins)~="function" or type(market.GetCoins)~="function"
                or type(market.CoinRoom)~="function" then return false,"market_unavailable" end
            ok,room=pcall(market.CoinRoom,player)
        end
        if not ok then return false,"market_unavailable" end
        if type(room)~="number" or room<reward.currency.amount then
            return false,isMew and "mew_wallet_full" or "wallet_full" end
    end
    if reward.items and (not token or token.itemState~="done") then
        if not player:getInventory() then return false,"inventory_unavailable" end
        for _,item in ipairs(reward.items) do
            local ok,def=pcall(function()
                return ScriptManager.instance:getItem(item.item) or ScriptManager.instance:getSpecificItem(item.item)
            end)
            if not ok or not def then return false,"invalid_item:"..item.item end
        end
    end
    return true
end
-- Conservative reservation ledger: if server crashes while paying, do not assume the
-- previous external market mutation failed. A pending attempt requires admin review.
local activeClaims={}
local Banner=require "Core/WH_NotifyServer"
local function fulfill(player,token,reward,account,claimKind,period,num,day)
    if token.status=="done" then return true,"already_claimed" end
    if token.status=="review" or token.currencyState=="attempting" or token.itemState=="attempting" then
        if token.status~="review" then token.status="review"; dirty=true; saveBucket(false) end
        return false,"review_required"
    end
    local ready,why=preflight(player,reward,token)
    if not ready then return false,why end
    local claimId=table.concat({account,claimKind,tostring(period),tostring(num)},"|")
    if not activeClaims[claimId] then
        local journalOK,journalCode=MAC_Journal.begin(account,claimKind,period,num,day)
        if not journalOK then return false,journalCode end
        activeClaims[claimId]=true
    end
    if reward.currency and token.currencyState~="done" then
        local market=YeseMarketServer
        local isMew=reward.currency.type=="MewCoins"
        local before=currencyBalance(market,player,reward.currency.type)
        if not before then return false,"market_unavailable" end
        local amount=reward.currency.amount
        token.currencyState="attempting"; dirty=true
        local ok,result,paid,err,status
        if isMew then
            -- The market's native API writes both its balance and Mew Coin ledger.
            ok,result=pcall(market.AddMewCoins,player,amount,
                getText("IGUI_WinterHome0844_56330bd5ff71")..tostring(reward.id or "daily"),MODULE)
        else
            ok,result,paid,err,status=pcall(market.AddCoins,player,amount)
        end
        local readOk,after
        if isMew then readOk,after=pcall(currencyBalance,market,player,reward.currency.type) end
        local success=(isMew and readOk and after==before+amount) or (not isMew and ok and paid==true and status=="ok")
        local failed=(isMew and readOk and after==before and (not ok or result==false)) or (not isMew and ok and paid==false and status=="failed")
        if success then
            token.currencyState="done"; dirty=true
            if not isMew and type(market.RecordPlayerFlow)=="function" then
                pcall(market.RecordPlayerFlow,player,"in","activity_center",reward.id or "daily",1,amount,
                    {label="Activity Center reward"})
            end
            if not isMew and type(market.SendPlayerState)=="function" then pcall(market.SendPlayerState,player) end
        elseif failed then
            token.currencyState=nil; dirty=true; saveBucket(false)
            return false,"market_unavailable"
        else
            token.status="review"; dirty=true; saveBucket(false)
            log("REVIEW REQUIRED account reward="..tostring(reward.id).." before="..tostring(before).." after="..tostring(after).." result="..tostring(result))
            return false,"review_required"
        end
    end
    if reward.items and token.itemState~="done" then
        local inventory=player:getInventory()
        local added={}
        token.itemState="attempting"; dirty=true
        local ok,err=pcall(function()
            for _,item in ipairs(reward.items) do
                for _=1,item.amount do
                    local obj=inventory:AddItem(item.item)
                    if not obj then error("AddItem nil: "..item.item) end
                    added[#added+1]=obj
                end
            end
            if sendAddItemToContainer then
                for _,obj in ipairs(added) do sendAddItemToContainer(inventory,obj) end
            end
        end)
        if not ok then
            local rollback=true
            for _,obj in ipairs(added) do
                local rok=pcall(function()
                    if sendRemoveItemFromContainer then sendRemoveItemFromContainer(inventory,obj) end
                    inventory:Remove(obj)
                end)
                if not rok then rollback=false end
            end
            if rollback then token.itemState=nil else token.itemState="attempting" end
            if not rollback then token.status="review" end
            dirty=true; saveBucket(false)
            log("Item grant failed: "..tostring(err))
            return false,rollback and "inventory_error" or "review_required"
        end
        token.itemState="done"; dirty=true
    end
    if not MAC_Journal.complete(account,claimKind,period,num,day) then
        token.status="review"; dirty=true; saveBucket(false)
        log("CRITICAL: reward paid but journal COMPLETE failed for "..claimId)
        return false,"review_required"
    end
    activeClaims[claimId]=nil
    token.status="done"; dirty=true
    Banner.reward(player,reward,"activity:"..claimId)
    return true,"claimed"
end
local function claim(player,kind,value)
    local cfg=config()
    if not cfg or not cfg.options.enabled then return false,"disabled" end
    local now=clock()
    sample(player,now)
    local row,account,dayKey=periods(player,now)
    if not row then return false,"account_unavailable" end
    if kind=="sign" then
        if not cfg.options.sign_in_enabled then return false,"disabled" end
        local m=row.month
        if m.count>=28 or m.lastDay==dayKey then return false,"already_claimed" end
        local num=m.count+1
        local id="sign:"..m.key..":"..num
        local r=cfg.sign[num]
        -- All claims are keyed by account & month. Never use client-provided reward.
        local token=m.claims[id]
        if not token then
            token={status="pending",reward={currency=r.currency,items=r.items,id=id}}
            m.claims[id]=token; dirty=true
        elseif token.status=="pending" and not token.currencyState and not token.itemState then
            token.reward={currency=r.currency,items=r.items,id=id}; dirty=true
        end
        local ok,code=fulfill(player,token,token.reward,account,"S",m.key,num,dayKey)
        if not ok then return false,code end
        m.count=num;m.lastDay=dayKey
        dirty=true;saveBucket(false)
        log("CLAIM "..id.." "..account)
        return true,"claimed"
    end
    if kind=="activity" then
        if not cfg.options.activity_enabled then return false,"disabled" end
        local goal=tonumber(value)
        local reward
        for _,m in ipairs(cfg.milestones) do if m.points==goal then reward=m;break end end
        if not reward then return false,"invalid_milestone" end
        local reached=score(row,cfg,player)
        if reached<goal then return false,"not_reached" end
        local id=tostring(goal)
        local token=row.day.claims[id]
        if token and token.status=="done" then return false,"already_claimed" end
        if not token then
            token={status="pending",reward={currency=reward.currency,items=reward.items,id="activity:"..dayKey..":"..id}}
            row.day.claims[id]=token; dirty=true
        elseif token.status=="pending" and not token.currencyState and not token.itemState then
            token.reward={currency=reward.currency,items=reward.items,id="activity:"..dayKey..":"..id}; dirty=true
        end
        local ok,code=fulfill(player,token,token.reward,account,"A",dayKey,goal,dayKey)
        if not ok then return false,code end
        dirty=true;saveBucket(false)
        log("CLAIM activity:"..dayKey..":"..id.." "..account)
        return true,"claimed"
    end
    return false,"invalid_request"
end
local function onClientCommand(module,command,player,args)
    if module~=MODULE or not player then return end
    if command~="get" and command~="claim" and command~="getAttention" then return end
    local now=clock()
    local account,reason=Transport.rewardAccountId(player)
    if not account then
        Transport.reply(player,MODULE,command=="getAttention" and "attention" or "status",
            {error=reason or "steam_pending"})
        return
    end
    if not migrateLegacyAccount(player,account) then
        Transport.reply(player,MODULE,command=="getAttention" and "attention" or "status",
            {error="account_unavailable"})
        return
    end
    -- Background badge queries must not consume a foreground claim's rate slot.
    local rateTable=command=="getAttention" and attentionRate or rate
    local interval=command=="getAttention" and 5 or 1
    local prev=rateTable[account] or 0
    if now>=prev and now-prev<interval then return end
    rateTable[account]=now
    if not config() then MAC_Config.load(true) end
    if command=="getAttention" then attention(player);return end
    if command=="claim" then
        if type(args)~="table" then return end
        local kind=args.kind
        if kind~="sign" and kind~="activity" then return end
        local ok,success,code=pcall(claim,player,kind,args.points)
        if not ok then
            log("Claim error "..account..": "..tostring(success))
            success,code=false,"server_error"
        end
        Transport.reply(player,MODULE,"result",{success=success,code=code})
    end
    status(player)
end
local nextAttentionTick=0
local function actionCap(kind)
    local cfg=config()
    if not cfg or type(cfg.actions)~="table" then return 100000 end
    local cap=0
    for _,a in ipairs(cfg.actions) do
        if a.type==kind then
            local t=tonumber(a.target) or 0
            if t>cap then cap=t end
        end
    end
    return cap>0 and math.min(100000,math.floor(cap)) or 100000
end
local function flushDirtyIfDue()
    if not dirty or not db then return end
    local now=clock()
    if now-lastSaveAt>=SAVE_INTERVAL_SECONDS or now<lastSaveAt then
        saveBucket(false)
    end
end
local function poll()
    local now=clock()
    local trackOnline=syncOnlineTrackState(now)
    local okPoll,pollErr=pcall(function()
        installMarketHook()
        local doFull=(now>=nextAttentionTick or now<nextAttentionTick-60)
        if not trackOnline and not doFull then return end
        if trackOnline and now<nextTick and not doFull then return end
        nextTick=now+10
        if doFull then nextAttentionTick=now+60 end
        local seen={}
        local players=Transport.players()
        if players then
            for i=0,players:size()-1 do
                local p=players:get(i)
                local a=accountId(p)
                if a then
                    seen[a]=true
                    if doFull then
                        local row=sample(p,now)
                        if row and config() then sendAttention(p,row,config(),false) end
                    elseif trackOnline then
                        sampleOnline(p,now)
                    end
                end
            end
        end
        for a in pairs(session) do if not seen[a] then session[a]=nil end end
        for a in pairs(attentionSent) do
            if not seen[a] then attentionSent[a]=nil;attentionRate[a]=nil end
        end
    end)
    if not okPoll then log("ERROR: poll failed: "..tostring(pollErr)) end
    flushDirtyIfDue()
end
function S.currentDayKey()
    local dayKey=today(clock())
    return dayKey
end
function S.recordServerAction(player,kind,amount,expectedDayKey,opts)
    -- Trusted server adapters only. Client commands cannot invoke this API.
    if not player then return false,"invalid_player" end
    local field=SERVER_ACTION_FIELDS[kind]
    if not field then return false,"unsupported_action" end
    local delta=amount==nil and 1 or tonumber(amount)
    if not delta or delta~=delta or delta<1 or delta>100000 or delta~=math.floor(delta) then
        return false,"invalid_amount"
    end
    local row,_,dayKey=periods(player,clock())
    if not row then return false,"account_unavailable" end
    if expectedDayKey~=nil and tostring(expectedDayKey)~=dayKey then
        return false,"day_mismatch"
    end
    local deferSave=type(opts)=="table" and opts.deferSave==true
    local cap=actionCap(kind)
    local cur=tonumber(row.day[field]) or 0
    if cur>=cap then
        if not deferSave and dirty and not saveBucket(false) then return false,"save_failed" end
        return true,"already_completed"
    end
    local nextVal=math.min(cap,cur+delta)
    if nextVal==cur then return true,"already_completed" end
    row.day[field]=nextVal
    dirty=true
    if config() then pcall(sendAttention,player,row,config(),false) end
    if not deferSave then
        local saved=saveBucket(false)
        if not saved then return false,"save_failed" end
    end
    return true,"recorded"
end
local function initialize()
    if S.initialized then return end
    local okMig, migMod = pcall(require, "Core/WH_StorageMigration")
    if okMig and type(migMod) == "table" and type(migMod.ensureStartupMigration) == "function" then
        local okCall, migOk, migErr = pcall(migMod.ensureStartupMigration)
        if not okCall or not migOk then
            error("[MAC_Server] startup migration failed; aborting initialization: " .. tostring(okCall and migErr or migOk))
        end
    end
    bucket()
    MAC_Journal.init()
    MAC_Config.load(true)
    installMarketHook()
    S.initialized=true
    log("server active v0.6.5; optional test identity + SteamID ledger")
end
Actions.subscribe("activity_base",{onKill=S.recordConfirmedKill})
Scheduler.register("activity_base",function() return Scheduler.minutes("ActivityConfigCheckMinutes") end,0,function() MAC_Config.scan() end)
Transport.registerServer(MODULE,onClientCommand,initialize)
if Events.OnGameStart then Events.OnGameStart.Add(initialize) end
if Events.OnInitGlobalModData then Events.OnInitGlobalModData.Add(initialize)
elseif Events.OnServerStarted then Events.OnServerStarted.Add(initialize) end
Events.OnClientCommand.Add(onClientCommand)
if Events.EveryOneMinute then Events.EveryOneMinute.Add(poll) end
local okRt, rt = pcall(require, "Core/WH_Runtime")
if okRt and type(rt) == "table" and type(rt.registerPausedTask) == "function" then
    local function registerSaveTask() return rt.registerPausedTask("mac_server_save", 15000, flushDirtyIfDue) end
    if type(rt.onStartupRetry) == "function" then rt.onStartupRetry(registerSaveTask) else registerSaveTask() end
end
if Events.OnPlayerLogin then Events.OnPlayerLogin.Add(function(player)
    if not config() then MAC_Config.load(true) end
    if player then local a=accountId(player);if a then session[a]=nil end;status(player) end
end) end
