-- Second currency. Native world buckets keep balances and both ledger indexes
-- in the same world save. History is immutable and split into 100-row buckets.
if isClient and isClient() then return end
require "MewrenTrading/server_runtime"
require "MewrenTrading/state_sync"
local WH_Currency = require "Core/WH_Currency"
local S = YeseMarketServer
if S.MewCurrencyLoaded then return end
S.MewCurrencyLoaded = true
local C = YeseMarket.Const
local MAX = S.MAX_ACCOUNT_BALANCE or 2147483647
local CHUNK = 100
local PAGE = 20

local function integer(value, low, high)
    return type(value) == "number" and value == value and value % 1 == 0
        and value >= low and value <= high
end
local function clean(value, maximum)
    if type(value) ~= "string" or #value > maximum then return nil end
    return value:gsub("%c", " "):match("^%s*(.-)%s*$")
end
local function meta()
    local data = S.DataBucket(C.MEW_LEDGER_KEY)
    data.count = S.SafeInt(data.count, 0, 0, MAX)
    data.nextAccount = S.SafeInt(data.nextAccount, 1, 1, MAX)
    return data
end
local function accountName(key)
    return string.sub(key, #C.PLAYER_KEY_PREFIX + 1)
end
local function streamKey(scope, number)
    return C.MEW_FLOW_PREFIX .. scope .. "_" .. math.floor((number - 1) / CHUNK + 1)
end
local function slot(number) return (number - 1) % CHUNK + 1 end
local function timestamp()
    if S.RealTimeSeconds then return math.floor(S.RealTimeSeconds() or 0) end
    return getTimestamp and math.floor(getTimestamp()) or 0
end
local function dateText(now)
    if os and os.date then
        local ok, value = pcall(os.date, "!%Y-%m-%d %H:%M:%S", now + 28800)
        if ok and value then return tostring(value) end
    end
    return tostring(now)
end

function S.MarketExtensionCanManage(player)
    -- A host in singleplayer is allowed; MP clients must hold full admin.
    if not (isClient and isClient()) and not (isServer and isServer()) then return true end
    return S.IsFullAdmin(player) == true
end

function S.ValidMarketMutationToken(token)
    return type(token) == "string" and #token >= 8 and #token <= 96
        and token:match("^[%w_%.:%-]+$") ~= nil
end
function S.HasMarketMutationToken(player, operation, token)
    local data = S.PlayerData(player)
    for _, receipt in ipairs(data.marketMutationTokens or {}) do
        if receipt == operation .. ":" .. token then return true end
    end
    return false
end
function S.RememberMarketMutationToken(player, operation, token)
    local data = S.PlayerData(player)
    data.marketMutationTokens = type(data.marketMutationTokens) == "table" and data.marketMutationTokens or {}
    table.insert(data.marketMutationTokens, operation .. ":" .. token)
    if #data.marketMutationTokens > 64 then table.remove(data.marketMutationTokens, 1) end
    S.Transmit(S.PlayerKey(player))
end

function S.GetMewCoins(player)
    if not S.IsPlayerObject(player) then return 0 end
    return S.ClampCoins(WH_Currency.getBalance(player, "mew_coins") or 0)
end
function S.GetMewCoinsByKey(key)
    if not S.HasExistingPlayerAccount(key) then return 0 end
    local accKey = S.AccountNameFromKey and S.AccountNameFromKey(key) or key
    return S.ClampCoins(WH_Currency.getBalance(accKey, "mew_coins") or 0)
end

-- Server-only integration API. Every successful change appends a ledger row.
-- Returns ok, newBalance, errorKey. No transfer or spending rule is installed.
function S.PrepareMewCoinChange(key, delta, reason, operator)
    if not S.HasExistingPlayerAccount(key) then return nil, "AdminAccountMissing" end
    local accKey = S.AccountNameFromKey and S.AccountNameFromKey(key) or key
    local data = S.PlayerDataByKey(key)
    local old = S.GetMewCoinsByKey(key)
    reason = clean(reason, 480)
    if not integer(delta, -MAX, MAX) or delta == 0 or not reason or reason == "" then
        return nil, "MewInvalid"
    end
    if delta > MAX - old then return nil, "MewOverflow" end
    if delta < -old then return nil, "MewInsufficient" end
    local index = meta()
    local personalCount = S.SafeInt(data.mewFlowCount, 0, 0, MAX)
    if index.count >= MAX or personalCount >= MAX then return nil, "MewOverflow" end
    local accountId = data.mewLedgerId
    if not integer(accountId, 1, MAX) then
        if index.nextAccount >= MAX then return nil, "MewOverflow" end
        accountId = index.nextAccount
    end
    local globalNumber, personalNumber = index.count + 1, personalCount + 1
    -- Resolve both native buckets before changing any balance or counters.
    local globalKey = streamKey("global", globalNumber)
    local personalKey = streamKey("account" .. accountId, personalNumber)
    local global = S.DataBucket(globalKey)
    local personal = S.DataBucket(personalKey)
    global.rows = type(global.rows) == "table" and global.rows or {}
    personal.rows = type(personal.rows) == "table" and personal.rows or {}
    local now = timestamp()
    local row = { id = globalNumber, timestamp = now, time = dateText(now), accountKey = key,
        playerName = accountName(key), delta = delta, oldBalance = old, balance = old + delta,
        reason = reason, operator = clean(tostring(operator or "server"), 128) or "server" }
    return {data=data,index=index,global=global,personal=personal,row=row,
        globalSlot=slot(globalNumber),personalSlot=slot(personalNumber),
        accountId=accountId,personalNumber=personalNumber,globalNumber=globalNumber,
        globalKey=globalKey,personalKey=personalKey,key=key}
end
-- Commit persists authoritative mew_coins to Core/WH_Currency first (zero dual ledger),
-- then records immutable ledger metadata in ModData.
function S.CommitMewCoinChange(plan)
    local data,index,row=plan.data,plan.index,plan.row
    local ok, err, status
    local accKey = S.AccountNameFromKey and S.AccountNameFromKey(plan.key) or plan.key
    if row.delta > 0 then
        ok, err, status = WH_Currency.credit(accKey, "mew_coins", row.delta, row.reason or "mew_credit", plan.receiptId)
    else
        ok, err, status = WH_Currency.debit(accKey, "mew_coins", -row.delta, row.reason or "mew_debit", plan.receiptId)
    end
    if not ok then
        return false, err or "MewInvalid", status or "failed"
    end
    if err == "duplicate_receipt" then
        return true, "duplicate_receipt", "ok"
    end
    plan.global.rows[plan.globalSlot]=row
    plan.personal.rows[plan.personalSlot]=row
    if data.mewLedgerId~=plan.accountId then index.nextAccount=plan.accountId+1 end
    data.mewLedgerId=plan.accountId
    data.mewFlowCount=plan.personalNumber
    index.count=plan.globalNumber
    return true, nil, "ok"
end
function S.PublishMewCoinChange(plan)
    local row=plan.row
    for _, key in ipairs({plan.globalKey,plan.personalKey,C.MEW_LEDGER_KEY,plan.key}) do
        S.Transmit(key)
    end
    if writeLog then
        pcall(writeLog, "mewren-market-mewcoins", string.format(
            'id=%d account="%s" delta=%d old=%d balance=%d operator="%s" reason="%s"',
            row.id, row.playerName:gsub('"', "'"), row.delta, row.oldBalance, row.balance,
            row.operator:gsub('"', "'"), row.reason:gsub('"', "'")))
    end
end
function S.AddMewCoinsByKey(key, delta, reason, operator)
    local plan, why=S.PrepareMewCoinChange(key,delta,reason,operator)
    if not plan then return false,S.GetMewCoinsByKey(key),why end
    local ok, err = S.CommitMewCoinChange(plan)
    if not ok then
        local mapped = err == "balance_full" and "MewOverflow" or (err == "insufficient_balance" and "MewInsufficient" or "MewInvalid")
        return false, S.GetMewCoinsByKey(key), mapped
    end
    S.PublishMewCoinChange(plan)
    return true, S.GetMewCoinsByKey(key)
end
function S.AddMewCoins(player, delta, reason, operator)
    if not S.IsPlayerObject(player) then return false, 0, "MewInvalid" end
    local ok, balance, errorKey = S.AddMewCoinsByKey(S.PlayerKey(player), delta, reason, operator)
    if ok then S.SendPlayerState(player) end
    return ok, balance, errorKey
end

local function sendResult(player, token, ok, key, balance)
    S.SendToPlayer(player, "MewCurrencyResult", { token = S.ValidMarketMutationToken(token) and token or nil, ok = ok, key = key, balance = balance })
    S.StateSentInCommand = true
end
function S.AdjustAdminMewCoins(player, args)
    args = S.CommandArgs(args)
    if not S.MarketExtensionCanManage(player) then
        sendResult(player, args.token, false, "AdminOnly"); return
    end
    if not S.ValidMarketMutationToken(args.token) then
        sendResult(player, args.token, false, "MewInvalid"); return
    end
    if S.HasMarketMutationToken(player, "mew", args.token) then
        sendResult(player, args.token, true, "MewAlreadyApplied"); return
    end
    local key = clean(args.accountKey, 128)
    if not key or not S.HasExistingPlayerAccount(key) then
        sendResult(player, args.token, false, "AdminAccountMissing"); return
    end
    local old = S.GetMewCoinsByKey(key)
    if not integer(args.expectedBalance, 0, MAX) or args.expectedBalance ~= old then
        sendResult(player, args.token, false, "MewChanged", old); return
    end
    if not integer(args.amount, 1, MAX) or (args.operation ~= "add" and args.operation ~= "subtract") then
        sendResult(player, args.token, false, "MewInvalid", old); return
    end
    local delta = args.operation == "add" and args.amount or -args.amount
    local reason=args.reason
    if reason==nil or (type(reason)=="string" and reason:match("^%s*$")) then
        reason=args.operation=="add" and getText("IGUI_YeseMarket_MewAccount_IndexFlow_admin_balance_add_in") or getText("IGUI_YeseMarket_MewAccount_IndexFlow_admin_balance_subtract_out")
    end
    local ok, balance, errorKey = S.AddMewCoinsByKey(key, delta, reason, S.PlayerName(player))
    if ok then
        S.RememberMarketMutationToken(player, "mew", args.token)
        S.SendPlayerStateByPlayerKey(key)
        S.RequestAdminAccounts(player, {})
    end
    sendResult(player, args.token, ok, ok and "MewAdjusted" or errorKey, balance)
end

function S.RequestMewLedgerPage(player, args)
    args = S.CommandArgs(args)
    if not S.MarketExtensionCanManage(player) then
        sendResult(player, nil, false, "AdminOnly"); return
    end
    local scope = args.scope == "account" and "account" or "global"
    local key, name, count, stream = "", "", 0, "global"
    if scope == "account" then
        key = clean(args.accountKey, 128)
        if not key or not S.HasExistingPlayerAccount(key) then
            sendResult(player, nil, false, "AdminAccountMissing"); return
        end
        local data = S.PlayerDataByKey(key)
        count = S.SafeInt(data.mewFlowCount, 0, 0, MAX)
        stream = "account" .. tostring(data.mewLedgerId or 0)
        name = accountName(key)
    else count = meta().count end
    local totalPages = math.max(1, math.ceil(count / PAGE))
    local page = math.min(S.SafeInt(args.page, 1, 1, MAX), totalPages)
    local rows = {}
    local last = math.max(1, count - page * PAGE + 1)
    for number = count - (page - 1) * PAGE, last, -1 do
        local bucket = S.DataBucket(streamKey(stream, number))
        local row = bucket.rows and bucket.rows[slot(number)]
        if type(row) == "table" then rows[#rows + 1] = row end
    end
    S.SendToPlayer(player, "MewLedgerPage", { scope = scope, accountKey = key, playerName = name,
        page = page, totalPages = totalPages, total = count, rows = rows,
        requestTag = S.SafeString(args.requestTag, 96) })
    S.StateSentInCommand = true
end
