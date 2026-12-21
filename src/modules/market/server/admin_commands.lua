require "MewrenTrading/server_runtime"
require "MewrenTrading/protocol"

if YeseMarketServer.AdminLoaded then
    return
end
YeseMarketServer.AdminLoaded = true

local C = YeseMarketServer.Const
local P = (YeseMarket and YeseMarket.Protocol) or { Module = "YeseMarket", S2C = {} }
local S2C = P.S2C or {}
local MAX_BALANCE = YeseMarketServer.MAX_ACCOUNT_BALANCE or 2147483647
local ACCOUNT_BALANCE_EXPORT_FILE = "YeseMarket_AccountBalances.json"
local ACCOUNT_FLOW_PAGE_SIZE = 20
local ACCOUNT_FLOW_PAGE_SIZE_MAX = 50
local ACCOUNT_FLOW_ITEM_DETAIL_MAX_ENTRIES = 100
local GROWTH_CURRENCY = {recipePages=true,researchData=true}
local GROWTH_FLOW = "admin_gunsmith_balance"

local function wholeBalance(value)
    if type(value)=="number" and value>=0 and value<=MAX_BALANCE and value==math.floor(value) then
        return value
    end
end

local function growthAccount(playerName)
    if not WH_Currency or type(WH_Currency.getAllBalances)~="function" then return nil,nil end
    local balances,err,revision=WH_Currency.getAllBalances(playerName)
    if err or not balances then return nil,nil end
    return balances,wholeBalance(revision)
end

local function growthBalance(account,currency)
    if not account then return nil end
    return wholeBalance(account[currency=="recipePages" and "recipe_pages" or "research_data"])
end

local function includeAccountFlow(row,currency)
    if type(row)~="table" then return false end
    if GROWTH_CURRENCY[currency] then
        return row.kind==GROWTH_FLOW and row.item==currency
    end
    return row.kind~=GROWTH_FLOW
end

local function accountFlowItemRows(source)
    if type(source) ~= "table" then
        return nil
    end
    local rows = {}
    for _, sourceRow in ipairs(source) do
        if #rows >= ACCOUNT_FLOW_ITEM_DETAIL_MAX_ENTRIES then
            break
        end
        local item = YeseMarketServer.SafeString(sourceRow and sourceRow.item, 128)
        local amount = math.max(0, math.floor(tonumber(sourceRow and sourceRow.amount) or 0))
        if item ~= "" and amount > 0 then
            table.insert(rows, { item = item, amount = amount })
        end
    end
    return #rows > 0 and rows or nil
end

local function isExistingMarketAccountKey(accountKey)
    if YeseMarketServer.HasExistingPlayerAccount then
        return YeseMarketServer.HasExistingPlayerAccount(accountKey)
    end
    return false
end

local function playerNameFromKey(accountKey)
    local prefix = tostring(C.PLAYER_KEY_PREFIX or "YeseMarketPlayer_")
    return string.sub(tostring(accountKey or ""), string.len(prefix) + 1)
end

local function currencyEngine()
    if WH_Currency then return WH_Currency end
    local ok, mod = pcall(require, "Core/WH_Currency")
    if ok and type(mod) == "table" then return mod end
    return WH_Currency
end

local function adminAccountRows()
    local rows = {}
    local prefix = tostring(C.PLAYER_KEY_PREFIX or "YeseMarketPlayer_")
    local currencyApi = currencyEngine()
    local canPeek = currencyApi and type(currencyApi.peekCachedBalances) == "function"
    for accountKey, data in pairs(YeseMarketServer.AuthoritativeBuckets or {}) do
        if type(accountKey) == "string"
                and string.sub(accountKey, 1, string.len(prefix)) == prefix
                and type(data) == "table" then
            local playerName = playerNameFromKey(accountKey)
            if playerName ~= "" then
                local balances, status, revision
                if canPeek then
                    balances, status, revision = currencyApi.peekCachedBalances(playerName)
                else
                    status = "unloaded"
                end
                local isAuthoritative = (status == "authoritative" and type(balances) == "table")
                local cleanRevision = isAuthoritative and wholeBalance(revision) or nil
                table.insert(rows, {
                    accountKey = accountKey,
                    playerName = YeseMarketServer.SafeString(playerName, 64),
                    balance = isAuthoritative and YeseMarketServer.ClampCoins(balances.coins or 0) or nil,
                    mewCoins = isAuthoritative and YeseMarketServer.ClampCoins(balances.mew_coins or 0) or nil,
                    recipePages = cleanRevision and growthBalance(balances, "recipePages") or nil,
                    researchData = cleanRevision and growthBalance(balances, "researchData") or nil,
                    gunsmithRevision = cleanRevision,
                    balanceStatus = status or "unloaded",
                    authoritative = isAuthoritative,
                    needsReview = (status == "pending_review"),
                })
            end
        end
    end
    table.sort(rows, function(a, b)
        return string.lower(tostring(a.playerName or "")) < string.lower(tostring(b.playerName or ""))
    end)
    return rows
end

local function jsonString(value)
    local text = YeseMarketServer.SafeString(value, 64)
    text = string.gsub(text, "\\", "\\\\")
    text = string.gsub(text, "\"", "\\\"")
    text = string.gsub(text, "\b", "\\b")
    text = string.gsub(text, "\f", "\\f")
    text = string.gsub(text, "\n", "\\n")
    text = string.gsub(text, "\r", "\\r")
    text = string.gsub(text, "\t", "\\t")
    return "\"" .. text .. "\""
end

local function jsonNullableCoins(value, isAuthoritative)
    if not isAuthoritative or value == nil then
        return "null"
    end
    return tostring(YeseMarketServer.ClampCoins(value))
end

local function writeAccountBalanceLedger(rows, filename, currency)
    local WH_Storage = require "Core/WH_Storage"
    local cleanName = tostring(filename or ACCOUNT_BALANCE_EXPORT_FILE):gsub("^YeseMarket_", ""):gsub("^MewrenMarket_", "")
    local writer = nil
    local closed = false
    local ok, err = pcall(function()
        writer = WH_Storage.openTextWriter("market/tables/" .. cleanName)
        if writer == nil then
            error("could not open export file")
        end
        local authoritativeCount, unloadedCount, pendingReviewCount = 0, 0, 0
        for _, row in ipairs(rows or {}) do
            local st = row.balanceStatus or (row.authoritative and "authoritative" or "unloaded")
            if st == "authoritative" then
                authoritativeCount = authoritativeCount + 1
            elseif st == "pending_review" then
                pendingReviewCount = pendingReviewCount + 1
            else
                unloadedCount = unloadedCount + 1
            end
        end
        writer:write("{\r\n  \"snapshotMode\": \"in_memory_cache_only\",\r\n  \"authoritativeCount\": "
            .. tostring(authoritativeCount) .. ",\r\n  \"unloadedCount\": "
            .. tostring(unloadedCount) .. ",\r\n  \"pendingReviewCount\": "
            .. tostring(pendingReviewCount) .. ",\r\n  \"accounts\": [\r\n")
        for index, row in ipairs(rows or {}) do
            local suffix = index < #rows and "," or ""
            local playerName = jsonString(row.playerName)
            local isAuth = (row.authoritative == true)
            local statusStr = jsonString(row.balanceStatus or (isAuth and "authoritative" or "unloaded"))
            if GROWTH_CURRENCY[currency] then
                local value = (isAuth and row[currency] ~= nil) and tostring(row[currency]) or "null"
                writer:write("    {\"playerName\": " .. playerName .. ", \"" .. currency .. "\": " .. value .. ", \"status\": " .. statusStr .. "}" .. suffix .. "\r\n")
            elseif currency == "mew" then
                local mewVal = jsonNullableCoins(row.mewCoins, isAuth)
                writer:write("    {\"playerName\": " .. playerName .. ", \"mewCoins\": " .. mewVal .. ", \"status\": " .. statusStr .. "}" .. suffix .. "\r\n")
            else
                local balanceVal = jsonNullableCoins(row.balance, isAuth)
                local mewVal = jsonNullableCoins(row.mewCoins, isAuth)
                writer:write("    {\"playerName\": " .. playerName .. ", \"balance\": " .. balanceVal .. ", \"mewCoins\": " .. mewVal .. ", \"status\": " .. statusStr .. "}" .. suffix .. "\r\n")
            end
        end
        writer:write("  ]\r\n}\r\n")
        writer:close()
        closed = true
    end)
    if writer ~= nil and not closed then
        pcall(function()
            writer:close()
        end)
    end
    return ok, err
end

local function adminAccountFlowRow(row)
    row = type(row) == "table" and row or {}
    return {
        time = YeseMarketServer.SafeString(row.time, 16),
        kind = YeseMarketServer.SafeString(row.kind, 48),
        direction = tostring(row.direction or "out") == "in" and "in" or "out",
        item = YeseMarketServer.SafeString(row.item, 128),
        amount = math.max(0, math.floor(tonumber(row.amount) or 0)),
        coins = math.max(0, math.floor(tonumber(row.coins) or 0)),
        peer = row.peer and YeseMarketServer.SafeString(row.peer, 64) or nil,
        label = row.label and YeseMarketServer.SafeString(row.label, 480) or nil,
        labelKey = row.labelKey and YeseMarketServer.SafeString(row.labelKey, 128) or nil,
        cash = row.cash ~= nil and math.max(0, math.floor(tonumber(row.cash) or 0)) or nil,
        items = accountFlowItemRows(row.items),
    }
end

local function sendAdminAccountState(player)
    YeseMarketServer.SendToPlayer(player, S2C.AdminAccountState or "AdminAccountState", {
        accounts = adminAccountRows(),
    })
    YeseMarketServer.StateSentInCommand = true
end

local function sendBalanceResult(player, payload)
    payload = type(payload) == "table" and payload or {}
    YeseMarketServer.SendToPlayer(player, S2C.AdminBalanceResult or "AdminBalanceResult", payload)
    if YeseMarketServer.SendNotice and payload.messageKey and payload.messageKey ~= "" then
        local noticeParams = {}
        if payload.messageKey == "AdminBalanceAdded" or payload.messageKey == "AdminBalanceSubtracted" then
            noticeParams = { payload.playerName or "", payload.amount or 0, payload.newBalance or 0 }
        elseif payload.messageKey == "AdminBalanceChanged"
                or payload.messageKey == "AdminBalanceOverflow"
                or payload.messageKey == "AdminBalanceInsufficient" then
            noticeParams = { payload.playerName or "", payload.newBalance or payload.oldBalance or 0 }
        end
        if GROWTH_CURRENCY[payload.currency] then
            if payload.ok then
                noticeParams={payload.playerName or "",payload.amount or 0,payload.newBalance or 0}
            else
                noticeParams={payload.playerName or ""}
            end
        end
        YeseMarketServer.SendNotice(player, payload.messageKey, noticeParams, YeseMarketServer.NOTICE_COLOR_RADIO)
    end
    YeseMarketServer.StateSentInCommand = true
end

local function rejectBalance(player, messageKey, accountKey, playerName, currentBalance)
    sendBalanceResult(player, {
        ok = false,
        accountKey = accountKey,
        playerName = playerName,
        oldBalance = currentBalance,
        newBalance = currentBalance,
        messageKey = messageKey,
    })
end

function YeseMarketServer.RequestAdminAccounts(player, args)
    if not YeseMarketServer.IsFullAdmin(player) then
        YeseMarketServer.Reply(player, "AdminOnly")
        YeseMarketServer.StateSentInCommand = true
        return
    end
    sendAdminAccountState(player)
end

function YeseMarketServer.ExportAdminAccounts(player, args)
    if not YeseMarketServer.IsFullAdmin(player) then
        YeseMarketServer.Reply(player, "AdminOnly")
        YeseMarketServer.StateSentInCommand = true
        return
    end

    args=YeseMarketServer.CommandArgs(args)
    local currency=args.currency or "winter"
    local isMew=currency=="mew"
    local filename=isMew and "MewrenMarket_MewCoinAccounts.json" or ACCOUNT_BALANCE_EXPORT_FILE
    if GROWTH_CURRENCY[currency] then filename="YeseMarket_"..currency.."_Accounts.json" end
    local rows = adminAccountRows()
    local cleanName = tostring(filename or ACCOUNT_BALANCE_EXPORT_FILE):gsub("^YeseMarket_", ""):gsub("^MewrenMarket_", "")
    local ok, err = writeAccountBalanceLedger(rows,filename,currency)
    if not ok then
        print("[YeseMarket] account balance export failed: " .. tostring(err))
        YeseMarketServer.Reply(player, isMew and "MewExportFailed" or "AdminAccountExportFailed", { cleanName }, { player = true })
        return
    end
    YeseMarketServer.Reply(player, isMew and "MewExported" or "AdminAccountExported", { cleanName, tostring(#rows) }, { player = true })
end

function YeseMarketServer.RequestAdminAccountFlowPage(player, args)
    if not YeseMarketServer.IsFullAdmin(player) then
        YeseMarketServer.Reply(player, "AdminOnly")
        YeseMarketServer.StateSentInCommand = true
        return
    end

    args = YeseMarketServer.CommandArgs(args)
    if args.scope=="market" then
        local entries={}
        local prefix=C.PLAYER_KEY_PREFIX
        for key,data in pairs(YeseMarketServer.AuthoritativeBuckets or {}) do
            if type(key)=="string" and key:sub(1,#prefix)==prefix and type(data)=="table" then
                if YeseMarketServer.RollAccountFlowLedger then YeseMarketServer.RollAccountFlowLedger(data) end
                for index,row in ipairs(data.accountFlowLedger or {}) do
                    if includeAccountFlow(row,args.currency) then
                        entries[#entries+1]={row=row,playerName=playerNameFromKey(key),day=data.accountFlowLedgerDay,index=index}
                    end
                end
            end
        end
        table.sort(entries,function(a,b)
            local at,bt=tostring(a.row.time or ""),tostring(b.row.time or "")
            if at~=bt then return at>bt end
            if a.playerName~=b.playerName then return a.playerName<b.playerName end
            return a.index<b.index
        end)
        local size=YeseMarketServer.SafeInt(args.pageSize,ACCOUNT_FLOW_PAGE_SIZE,1,ACCOUNT_FLOW_PAGE_SIZE_MAX)
        local total=#entries
        local pages=math.max(1,math.ceil(total/size))
        local page=math.min(YeseMarketServer.SafeInt(args.page,1,1,100000),pages)
        local rows={}
        for index=(page-1)*size+1,math.min(total,page*size) do
            local entry=entries[index]
            local row=adminAccountFlowRow(entry.row)
            row.playerName=entry.playerName
            if GROWTH_CURRENCY[args.currency] then row.coins=row.amount end
            rows[#rows+1]=row
        end
        YeseMarketServer.SendToPlayer(player,S2C.AdminAccountFlowPage or "AdminAccountFlowPage",{
            scope="market",accountKey="*",currency=args.currency,day=entries[1] and entries[1].day or 0,
            page=page,pageSize=size,total=total,totalPages=pages,rows=rows})
        YeseMarketServer.StateSentInCommand=true
        return
    end
    local accountKey = YeseMarketServer.SafeTrimmedString(args.accountKey, 128)
    if not isExistingMarketAccountKey(accountKey) then
        YeseMarketServer.Reply(player, "AdminAccountMissing", nil, { player = true })
        YeseMarketServer.StateSentInCommand = true
        return
    end
    local requestedPage = YeseMarketServer.SafeInt(args.page, 1, 1, 100000)
    local pageSize = YeseMarketServer.SafeInt(args.pageSize, ACCOUNT_FLOW_PAGE_SIZE, 1, ACCOUNT_FLOW_PAGE_SIZE_MAX)
    local data = YeseMarketServer.PlayerDataByKey(accountKey)
    if YeseMarketServer.RollAccountFlowLedger then
        YeseMarketServer.RollAccountFlowLedger(data)
    end
    local source = {}
    for _,row in ipairs(data.accountFlowLedger or {}) do
        if includeAccountFlow(row,args.currency) then source[#source+1]=row end
    end
    local total = #source
    local totalPages = math.max(1, math.floor((total + pageSize - 1) / pageSize))
    local page = math.min(requestedPage, totalPages)
    local startIndex = (page - 1) * pageSize + 1
    local endIndex = math.min(total, startIndex + pageSize - 1)
    local rows = {}
    for index = startIndex, endIndex do
        local row=adminAccountFlowRow(source[index])
        if GROWTH_CURRENCY[args.currency] then row.coins=row.amount end
        table.insert(rows,row)
    end
    YeseMarketServer.SendToPlayer(player, S2C.AdminAccountFlowPage or "AdminAccountFlowPage", {
        scope = "account",
        currency = args.currency,
        accountKey = accountKey,
        playerName = playerNameFromKey(accountKey),
        day = math.max(0, math.floor(tonumber(data.accountFlowLedgerDay) or 0)),
        page = page,
        pageSize = pageSize,
        total = total,
        totalPages = totalPages,
        rows = rows,
    })
    YeseMarketServer.StateSentInCommand = true
end

local function adjustGrowthBalance(player,args,accountKey)
    local currency=args.currency
    local playerName=playerNameFromKey(accountKey)
    local growth,revision=growthAccount(playerName)
    local current=revision and growthBalance(growth,currency) or nil
    local operation=args.operation
    local amount=wholeBalance(args.amount)
    local reason=YeseMarketServer.SafeString(args.reason,480):gsub("%c"," ")
    local result={ok=false,currency=currency,accountKey=accountKey,playerName=playerName,
        oldBalance=current,newBalance=current,gunsmithRevision=revision}
    local function reply(key)
        result.messageKey=key
        sendBalanceResult(player,result)
    end
    if current==nil or revision>=MAX_BALANCE then return reply("GrowthBalanceUnavailable") end
    if not amount or amount==0 or (operation~="add" and operation~="subtract") then
        return reply("AdminBalanceInvalid")
    end
    if args.expectedBalance~=current or args.expectedRevision~=revision then
        return reply("GrowthBalanceChanged")
    end
    if operation=="add" and amount>MAX_BALANCE-current then return reply("GrowthBalanceOverflow") end
    if operation=="subtract" and amount>current then return reply("GrowthBalanceInsufficient") end

    local newBalance=current+(operation=="add" and amount or -amount)
    local currencyId=currency=="recipePages" and "recipe_pages" or "research_data"
    local mutate=operation=="add" and WH_Currency.credit or WH_Currency.debit
    local paid,err,status=mutate(playerName,currencyId,amount,"admin_gunsmith_balance")
    if paid~=true or status~="ok" then
        print("[YeseMarket] growth currency adjustment failed: "..tostring(err).." status="..tostring(status))
        return reply("GrowthBalanceUnavailable")
    end
    local updated,updatedRevision=growthAccount(playerName)
    newBalance=growthBalance(updated,currency) or newBalance

    local operator=YeseMarketServer.PlayerName(player)
    local direction=operation=="add" and "in" or "out"
    -- Keep winter-coin totals intact. The currency amount lives in the quantity field.
    local logged,err=pcall(YeseMarketServer.RecordPlayerFlowByKey,
        accountKey,direction,GROWTH_FLOW,currency,amount,0,{peer=operator,label=reason})
    YeseMarketServer.Transmit(accountKey)
    print(string.format("[YeseMarket] admin growth balance currency=%s operation=%s admin=%s target=%s amount=%d old=%d new=%d reason=%s",
        currency,operation,operator,playerName,amount,current,newBalance,reason))
    if not logged then print("[YeseMarket] growth audit detail unavailable: "..tostring(err)) end

    local online=YeseMarketServer.GetOnlinePlayerByKey(accountKey)
    if online and WHG_R1Service and WHG_R1Service.send then
        local ok,syncError=pcall(WHG_R1Service.send,online)
        if not ok then print("[YeseMarket] growth balance sync failed: "..tostring(syncError)) end
    end
    result.ok=true
    result.newBalance=newBalance
    result.gunsmithRevision=updatedRevision
    result.amount=amount
    result.operation=operation
    reply(operation=="add" and "GrowthBalanceAdded" or "GrowthBalanceSubtracted")
end

function YeseMarketServer.AdjustAdminBalance(player, args)
    if not YeseMarketServer.IsFullAdmin(player) then
        YeseMarketServer.Reply(player, "AdminOnly")
        YeseMarketServer.StateSentInCommand = true
        return
    end

    args = YeseMarketServer.CommandArgs(args)
    local accountKey = YeseMarketServer.SafeTrimmedString(args.accountKey, 128)
    if GROWTH_CURRENCY[args.currency] then
        if not isExistingMarketAccountKey(accountKey) then
            sendBalanceResult(player,{ok=false,currency=args.currency,accountKey=accountKey,messageKey="AdminAccountMissing"})
            return
        end
        return adjustGrowthBalance(player,args,accountKey)
    end
    if args.currency~=nil and args.currency~="winter" then
        YeseMarketServer.Reply(player,"AdminBalanceInvalid")
        YeseMarketServer.StateSentInCommand=true
        return
    end
    if not isExistingMarketAccountKey(accountKey) then
        rejectBalance(player, "AdminAccountMissing", accountKey, "", 0)
        return
    end

    local playerName = playerNameFromKey(accountKey)
    local currentBalance = YeseMarketServer.GetCoinsByKey(accountKey)
    local operation = YeseMarketServer.SafeTrimmedString(args.operation, 16)
    local amountNumber = tonumber(args.amount)
    local expectedNumber = tonumber(args.expectedBalance)
    if operation ~= "add" and operation ~= "subtract" then
        rejectBalance(player, "AdminBalanceInvalid", accountKey, playerName, currentBalance)
        return
    end
    if amountNumber == nil or amountNumber ~= amountNumber or amountNumber ~= math.floor(amountNumber)
            or amountNumber < 1 or amountNumber > MAX_BALANCE then
        rejectBalance(player, "AdminBalanceInvalid", accountKey, playerName, currentBalance)
        return
    end
    if expectedNumber == nil or expectedNumber ~= math.floor(expectedNumber)
            or expectedNumber < 0 or expectedNumber > MAX_BALANCE
            or expectedNumber ~= currentBalance then
        rejectBalance(player, "AdminBalanceChanged", accountKey, playerName, currentBalance)
        return
    end

    local newBalance = currentBalance
    if operation == "add" then
        if amountNumber > MAX_BALANCE - currentBalance then
            rejectBalance(player, "AdminBalanceOverflow", accountKey, playerName, currentBalance)
            return
        end
        newBalance = currentBalance + amountNumber
    else
        if amountNumber > currentBalance then
            rejectBalance(player, "AdminBalanceInsufficient", accountKey, playerName, currentBalance)
            return
        end
        newBalance = currentBalance - amountNumber
    end

    local delta = operation == "add" and amountNumber or -amountNumber
    local updatedBal, okAdj, adjErr = YeseMarketServer.AddCoinsByKey(
        accountKey,
        delta,
        operation == "add" and "admin_balance_add" or "admin_balance_subtract"
    )
    if not okAdj then
        local errKey = adjErr == "balance_full" and "AdminBalanceOverflow"
            or (adjErr == "insufficient_balance" and "AdminBalanceInsufficient" or "AdminBalanceInvalid")
        rejectBalance(player, errKey, accountKey, playerName, updatedBal)
        return
    end
    newBalance = updatedBal
    if YeseMarketServer.RecordPlayerFlowByKey then
        YeseMarketServer.RecordPlayerFlowByKey(
            accountKey,
            operation == "add" and "in" or "out",
            operation == "add" and "admin_balance_add" or "admin_balance_subtract",
            "",
            1,
            amountNumber,
            { peer = YeseMarketServer.PlayerName(player), label = YeseMarketServer.SafeString(args.reason,480) }
        )
    end
    YeseMarketServer.Transmit(accountKey)
    YeseMarketServer.SendPlayerStateByPlayerKey(accountKey)

    print(string.format(
        "[YeseMarket] admin balance %s admin=%s target=%s amount=%d old=%d new=%d",
        operation,
        tostring(YeseMarketServer.PlayerName(player)),
        tostring(playerName),
        amountNumber,
        currentBalance,
        newBalance
    ))

    sendBalanceResult(player, {
        ok = true,
        accountKey = accountKey,
        playerName = playerName,
        oldBalance = currentBalance,
        newBalance = newBalance,
        amount = amountNumber,
        operation = operation,
        messageKey = operation == "add" and "AdminBalanceAdded" or "AdminBalanceSubtracted",
    })
end
