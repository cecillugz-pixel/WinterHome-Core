-- Server-authoritative redeem codes. Native world data; no external service.
if isClient and isClient() then return end
require "MewrenTrading/server_runtime"
require "MewrenTrading/state_sync"
require "MewrenTrading/trade_service"
require "MewrenTrading/mew_currency_service"
require "MewrenTrading/redeem_rules"
local S,C=YeseMarketServer,YeseMarketServer.Const
if S.RedeemServiceLoaded then return end
S.RedeemServiceLoaded=true
local R=YeseMarket.RedeemRules
local P=YeseMarket.Protocol.S2C
local MAX=S.MAX_ACCOUNT_BALANCE or 2147483647
local MAX_CODES,MAX_TEMPLATES,MAX_HISTORY=3000,80,2500
local attempts,busy={},{}
local alphabet="ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
local function now() return math.floor((S.RealTimeSeconds and S.RealTimeSeconds()) or (getTimestamp and getTimestamp()) or 0) end
local function clean(v,n)
    if type(v)~="string" or #v>n or v:find("%c") then return nil end
    return v:match("^%s*(.-)%s*$")
end
local function database()
    local d=S.DataBucket(C.REDEEM_CODE_KEY)
    for _,k in ipairs({"codes","templates","history"}) do if type(d[k])~="table" then d[k]={} end end
    d.nextId=S.SafeInt(d.nextId,1,1,MAX);d.nextTemplateId=S.SafeInt(d.nextTemplateId,1,1,MAX)
    return d
end
local function notify(player,token,ok,key,extra)
    local payload={token=token,ok=ok==true,key=key}
    for k,v in pairs(extra or {}) do payload[k]=v end
    S.StateSentInCommand=true
    S.SendToPlayer(player,P.RedeemResult,payload)
end
local function admin(player) return S.MarketExtensionCanManage(player)==true end
local function safePublish(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then print("[MewrenMarket][Redeem] post-commit notification error: "..tostring(err)) end
end
local function validRows(rows,draws)
    if type(rows)~="table" or not R.Integer(draws,0,5) then return nil end
    local length=#rows
    if length<1 or length>24 then return nil end
    for k in pairs(rows) do if not R.Integer(k,1,length) then return nil end end
    local output,fixedItems,maxRandom,randomCount,coins,mew={},0,0,0,0,0
    for _,r in ipairs(rows) do
        if type(r)~="table" or (r.pool~="fixed" and r.pool~="random") then return nil end
        local kind=r.kind;local id=clean(r.item or "",128);local qty=r.amount;local weight=r.weight or 1
        if not R.Integer(qty,1,200000000) or not R.Integer(weight,1,10000) then return nil end
        if kind=="coins" or kind=="mew" then
            if r.pool~="fixed" then return nil end
            if kind=="coins" then coins=coins+qty else mew=mew+qty end
            id=""
        elseif kind=="item" then
            if not id or not id:match("^[%w_]+%.[%w_]+$") or qty>100 or not S.GetScriptItem(id) then return nil end
            if r.pool=="fixed" then fixedItems=fixedItems+qty else maxRandom=math.max(maxRandom,qty) end
        else return nil end
        if r.pool=="random" then randomCount=randomCount+1 end
        output[#output+1]={kind=kind,item=id,amount=qty,pool=r.pool,weight=weight}
    end
    if coins>MAX or mew>MAX or fixedItems+maxRandom*draws>200
        or (randomCount>0 and draws==0) or (randomCount==0 and draws~=0) then return nil end
    return output
end
local function matches(r,q)
    if q=="" then return true end
    return (tostring(r.code or "").." "..tostring(r.key or R.CodeKey(r.code or "") or "").." "..tostring(r.name or "").." "..tostring(r.targetAccount or "").." "..tostring(r.player or "")):lower():find(q,1,true)~=nil
end
local function pageRows(rows,page)
    local pages=math.max(1,math.ceil(#rows/25));page=math.min(S.SafeInt(page,1,1,100000),pages)
    local slice={};for i=(page-1)*25+1,math.min(page*25,#rows) do slice[#slice+1]=rows[i] end
    return slice,page,pages
end
local function sendAdmin(player,args)
    if not admin(player) then return end
    args=args or {};local d=database();local q=(clean(args.query or "",96) or ""):lower()
    local codes,records={},{}
    for i=#d.codes,1,-1 do
        local c=d.codes[i]
        if matches(c,q) then codes[#codes+1]={id=c.id,code=c.code,name=c.name,enabled=c.enabled,used=c.used,
            maxUses=c.maxUses,perAccount=c.perAccount,starts=c.starts,expires=c.expires,rewards=c.rewards,
            randomDraws=c.randomDraws,mode=c.mode,targetAccount=c.targetAccount,identityPolicy=c.identityPolicy,
            templateName=c.templateName,createdAt=c.createdAt,createdBy=c.createdBy,batchId=c.batchId,revoked=c.revoked==true} end
    end
    for i=#d.history,1,-1 do if matches(d.history[i],q) then records[#records+1]=d.history[i] end end
    local list,page,pages=pageRows(codes,args.page)
    local rec,rpage,rpages=pageRows(records,args.recordPage)
    S.StateSentInCommand=true
    S.SendToPlayer(player,P.RedeemAdminState,{page=page,pages=pages,total=#codes,codes=list,templates=d.templates,
        records=rec,recordPage=rpage,recordPages=rpages,recordTotal=#records,serverNow=now(),query=q})
end
local function authorize(player,args,op)
    if not admin(player) then notify(player,args.token,false,"AdminOnly");return false end
    if not S.ValidMarketMutationToken(args.token) then notify(player,args.token,false,"RedeemInvalid");return false end
    if S.HasMarketMutationToken(player,op,args.token) then
        local found
        for _,receipt in ipairs(S.PlayerData(player).redeemAdminReceipts or {}) do
            if receipt.token==args.token and receipt.op==op then found=receipt;break end
        end
        notify(player,args.token,true,found and "RedeemBatchCreated" or "RedeemAlreadyProcessed",found and {codes=found.codes,count=#found.codes} or nil)
        sendAdmin(player,args);return false
    end
    return true
end
function S.RequestRedeemAdmin(player,args)
    args=S.CommandArgs(args)
    if not admin(player) then notify(player,args.token,false,"AdminOnly");return end
    sendAdmin(player,args)
end
function S.SaveRedeemTemplate(player,args)
    args=S.CommandArgs(args);if not authorize(player,args,"redeemTpl") then return end
    local name=clean(args.name,64);local draws=args.randomDraws or 0;local rewards=validRows(args.rewards,draws)
    if not name or name=="" then notify(player,args.token,false,"RedeemInvalidName");return end
    if not rewards then notify(player,args.token,false,"RedeemInvalidRewards");return end
    local d=database()
    if #d.templates>=MAX_TEMPLATES or d.nextTemplateId>=MAX then notify(player,args.token,false,"RedeemFull");return end
    for _,r in ipairs(d.templates) do if r.name==name then notify(player,args.token,false,"RedeemDuplicate");return end end
    d.templates[#d.templates+1]={id=d.nextTemplateId,name=name,rewards=rewards,randomDraws=draws}
    d.nextTemplateId=d.nextTemplateId+1
    S.RememberMarketMutationToken(player,"redeemTpl",args.token);S.Transmit(C.REDEEM_CODE_KEY)
    notify(player,args.token,true,"RedeemTemplateSaved");sendAdmin(player,args)
end
local function randomKey()
    local parts={};for i=1,20 do local j=(ZombRand and (ZombRand(#alphabet)+1)) or math.random(#alphabet);parts[i]=alphabet:sub(j,j) end
    return table.concat(parts)
end
function S.CreateRedeemBatch(player,args)
    args=S.CommandArgs(args);if not authorize(player,args,"redeemBatch") then return end
    local name=clean(args.name,64);local mode=args.mode;local count=args.count
    local target=clean(args.targetAccount or "",64)
    local maxUses,perAccount=args.maxUses,args.perAccount
    local starts,expires=R.ParseCST(args.starts or ""),R.ParseCST(args.expires or "")
    local draws=args.randomDraws or 0;local rewards=validRows(args.rewards,draws)
    local manualText=clean(args.manual or "",48);local manual=manualText and manualText~="" and R.CodeKey(manualText) or nil
    if not name or name=="" then notify(player,args.token,false,"RedeemInvalidName");return end
    if mode~="shared" and mode~="bound" and mode~="unique" then notify(player,args.token,false,"RedeemInvalidMode");return end
    if mode=="bound" and (not target or target=="") then notify(player,args.token,false,"RedeemInvalidTarget");return end
    if mode~="bound" and (not target or target~="") then notify(player,args.token,false,"RedeemInvalidTarget");return end
    if not R.Integer(count,1,50) or not R.Integer(maxUses,0,1000000) or not R.Integer(perAccount,1,100)
        or (mode~="shared" and (maxUses~=1 or perAccount~=1)) or (mode~="unique" and count~=1)
        or not manualText or (manualText~="" and (not manual or count~=1)) then
        notify(player,args.token,false,"RedeemInvalidLimits");return
    end
    if starts==nil or expires==nil or (expires>0 and (expires<=now() or (starts>0 and starts>=expires))) then
        notify(player,args.token,false,"RedeemInvalidTime");return
    end
    if not rewards then notify(player,args.token,false,"RedeemInvalidRewards");return end
    local d=database()
    if #d.codes+count>MAX_CODES or d.nextId+count>=MAX then notify(player,args.token,false,"RedeemFull");return end
    local existing={};for _,c in ipairs(d.codes) do existing[c.key]=true end
    local batch={}
    for i=1,count do
        local key=manual
        if not key then for _=1,15 do key=randomKey();if not existing[key] then break end end end
        if not key or existing[key] then notify(player,args.token,false,"RedeemDuplicate");return end
        existing[key]=true
        batch[#batch+1]={id=d.nextId+i-1,key=key,code=R.FormattedCode(key),name=name,mode=mode,
            targetAccount=mode=="bound" and target or "",identityPolicy="account",enabled=true,used=0,
            maxUses=maxUses,perAccount=perAccount,starts=starts,expires=expires,rewards=rewards,randomDraws=draws,
            redeemedBy={},createdAt=now(),createdBy=S.PlayerName(player),batchId=d.nextId,
            templateName=clean(args.templateName or "",64) or ""}
    end
    local codes={};for _,c in ipairs(batch) do d.codes[#d.codes+1]=c;codes[#codes+1]=c.code end
    d.nextId=d.nextId+count
    local owner=S.PlayerData(player)
    owner.redeemAdminReceipts=type(owner.redeemAdminReceipts)=="table" and owner.redeemAdminReceipts or {}
    owner.redeemAdminReceipts[#owner.redeemAdminReceipts+1]={token=args.token,op="redeemBatch",codes=codes}
    if #owner.redeemAdminReceipts>16 then table.remove(owner.redeemAdminReceipts,1) end
    S.RememberMarketMutationToken(player,"redeemBatch",args.token);S.Transmit(C.REDEEM_CODE_KEY)
    notify(player,args.token,true,"RedeemBatchCreated",{count=count,codes=codes});sendAdmin(player,args)
end
function S.SetRedeemStatus(player,args)
    args=S.CommandArgs(args);if not authorize(player,args,"redeemStatus") then return end
    if not R.Integer(args.id,1,MAX) or type(args.enabled)~="boolean" then notify(player,args.token,false,"RedeemInvalid");return end
    for _,c in ipairs(database().codes) do if c.id==args.id then
        if c.revoked then notify(player,args.token,false,"RedeemRevoked");return end
        if args.revoke==true then c.revoked=true;c.enabled=false else c.enabled=args.enabled end
        S.RememberMarketMutationToken(player,"redeemStatus",args.token);S.Transmit(C.REDEEM_CODE_KEY)
        notify(player,args.token,true,"RedeemStatusSaved");sendAdmin(player,args);return
    end end
    notify(player,args.token,false,"RedeemMissing")
end
local function steamIdentity(player)
    if not player or not player.getSteamID then return "" end
    local ok,id=pcall(function() return player:getSteamID() end)
    return ok and id and tostring(id)~="0" and tostring(id)~="" and ("steam:"..tostring(id)) or ""
end
local function selectedRewards(c)
    local result,pool,sum={},{},0
    for _,r in ipairs(c.rewards or {}) do
        if r.pool=="random" then pool[#pool+1]=r;sum=sum+r.weight else result[#result+1]=r end
    end
    for _=1,(c.randomDraws or 0) do
        if sum<=0 then return nil end
        local roll=(ZombRand and ZombRand(sum)) or math.random(0,sum-1);local accum=0
        for _,r in ipairs(pool) do accum=accum+r.weight;if roll<accum then result[#result+1]=r;break end end
    end
    return result
end
local function prepareRewards(c,data,playerKey)
    if not validRows(c.rewards,c.randomDraws or 0) then return nil,"RedeemInvalidRewards" end
    local selected=selectedRewards(c);if not selected then return nil,"RedeemInvalidRewards" end
    local reward={coins=0,mew=0,items={},queues={}}
    local piles={}
    for _,r in ipairs(selected) do
        if r.kind=="coins" then reward.coins=reward.coins+r.amount
        elseif r.kind=="mew" then reward.mew=reward.mew+r.amount
        else
            local pile=piles[r.item] or {};piles[r.item]=pile
            for _=1,r.amount do
                local it=instanceItem(r.item)
                local snapshot=it and S.CaptureListingItemData(it) or nil
                if type(snapshot)~="table" then return nil,"RedeemDeliveryFailed" end
                pile[#pile+1]=snapshot
            end
        end
    end
    if S.GetCoinsByKey(playerKey)+reward.coins>MAX or S.GetMewCoinsByKey(playerKey)+reward.mew>MAX then return nil,"RedeemOverflow" end
    local types={};for id in pairs(piles) do types[#types+1]=id end;table.sort(types)
    for _,id in ipairs(types) do
        local pile=piles[id]
        reward.items[#reward.items+1]={item=id,amount=#pile}
        reward.queues[#reward.queues+1]={item=id,amount=#pile,source="redeem_code",snapshots=pile}
    end
    if (data.returns and #data.returns or 0)+#reward.queues>2000 then return nil,"RedeemQueueFull" end
    if reward.mew>0 then
        local plan,why=S.PrepareMewCoinChange(playerKey,reward.mew,getText("IGUI_WinterHome0844_7680534d4a6c")..c.name,"RedeemCode")
        if not plan then return nil,why=="MewOverflow" and "RedeemOverflow" or "RedeemDeliveryFailed" end
        reward.mewPlan=plan
    end
    return reward
end
function S.RedeemCode(player,args)
    args=S.CommandArgs(args)
    if not S.ValidMarketMutationToken(args.token) then notify(player,args.token,false,"RedeemInvalid");return end
    local key=R.CodeKey(args.code or "");local playerKey=S.PlayerKey(player);local t=now()
    local data=S.PlayerData(player)
    -- Replay the committed receipt before rate limits/time/status checks. Same token never grants twice.
    for _,receipt in ipairs(data.redeemReceipts or {}) do if receipt.token==args.token then
        if receipt.codeKey~=key then notify(player,args.token,false,"RedeemInvalid");return end
        notify(player,args.token,true,"RedeemSuccess",receipt.result);safePublish(S.SendPlayerState,player);return
    end end
    local a=attempts[playerKey] or {start=t,count=0}
    if t-a.start>=60 then a={start=t,count=0} end;attempts[playerKey]=a
    if busy[playerKey] or a.count>=6 then notify(player,args.token,false,"RedeemRateLimit");return end
    a.count=a.count+1
    if not key then notify(player,args.token,false,"RedeemInvalidCode");return end
    local d=database();local c
    for _,row in ipairs(d.codes) do if row.key==key then c=row;break end end
    if not c then notify(player,args.token,false,"RedeemInvalidCode");return end
    if c.revoked then notify(player,args.token,false,"RedeemRevoked");return end
    if not c.enabled then notify(player,args.token,false,"RedeemInactive");return end
    if c.mode=="bound" and (type(c.targetAccount)~="string" or c.targetAccount=="" or S.PlayerName(player)~=c.targetAccount) then
        notify(player,args.token,false,"RedeemWrongAccount");return
    end
    if (c.starts or 0)>t then notify(player,args.token,false,"RedeemNotStarted");return end
    if (c.expires or 0)>0 and t>=c.expires then notify(player,args.token,false,"RedeemExpired");return end
    local redeemed=type(c.redeemedBy)=="table" and c.redeemedBy or {}
    local steam=steamIdentity(player)
    local used=tonumber(redeemed[playerKey]) or 0
    -- Preserve old v1.3.2 Steam limits; new codes explicitly count server login accounts.
    if c.identityPolicy~="account" and steam~="" then used=math.max(used,tonumber(redeemed[steam]) or 0) end
    if used>=(c.perAccount or 1) then notify(player,args.token,false,"RedeemAlreadyUsed");return end
    if (c.maxUses or 0)>0 and (c.used or 0)>=c.maxUses then notify(player,args.token,false,"RedeemExhausted");return end
    busy[playerKey]=true
    local ok,reward,why=pcall(prepareRewards,c,data,playerKey)
    if not ok or not reward then
        busy[playerKey]=nil;notify(player,args.token,false,ok and (why or "RedeemDeliveryFailed") or "RedeemInternalError");return
    end
    -- Prepare all table objects before a non-yielding commit; no engine API calls in this section.
    local result={name=c.name,coins=reward.coins,mew=reward.mew,items=reward.items}
    local history={code=c.code,name=c.name,player=S.PlayerName(player),steamId=steam,timestamp=t,
        coins=reward.coins,mew=reward.mew,items=reward.items,mode=c.mode,targetAccount=c.targetAccount}
    local receipt={token=args.token,codeKey=key,result=result}
    data.returns=type(data.returns)=="table" and data.returns or {}
    data.redeemReceipts=type(data.redeemReceipts)=="table" and data.redeemReceipts or {}
    local WH_Currency = require "Core/WH_Currency"
    local WH_Storage = require "Core/WH_Storage"
    local needTx = true
    local accKey = S.PlayerName(player)
    local txTag = "redeem_" .. tostring(key)
    local baseReceipt = "redeem_" .. tostring(accKey) .. "_" .. tostring(key) .. "_" .. tostring(used + 1)
    local settleState, settledRec = WH_Storage.lookupBusinessSettlement("redeem", baseReceipt)
    if settleState == "settled" then
        -- P1-03 (R5): ModStorage already settled this redemption, yet ModData 'used' count did not advance
        -- (pre-save crash). Because queued items/counts may be missing, lock for manual review instead of
        -- silently dropping rewards!
        if type(settledRec) ~= "table" or settledRec.account ~= accKey or settledRec.code ~= key then
            busy[playerKey] = nil
            notify(player, args.token, false, "RedeemDeliveryFailed")
            return
        end
        print("[YeseMarket] WARN: redeem already settled in ModStorage: " .. tostring(baseReceipt))
        busy[playerKey] = nil
        notify(player, args.token, false, "RedeemDeliveryFailed")
        return
    elseif settleState == "review" then
        busy[playerKey] = nil
        notify(player, args.token, false, "RedeemDeliveryFailed")
        return
    end
    if needTx then
        -- P0-05 (R9): Lock both player account AND code key in .biztx so a REDEEM_CODE_KEY persist
        -- failure in review keeps the code locked across restarts and prevents other players exceeding maxUses.
        local txOk = WH_Storage.runBusinessTx({ accKey, "resource:redeem_code:" .. tostring(key) }, txTag, function()
            if reward.mewPlan then
                reward.mewPlan.receiptId = baseReceipt .. ":mew"
                local okMew, _, mewStatus = S.CommitMewCoinChange(reward.mewPlan)
                if not okMew then
                    return mewStatus == "review" and "review" or "failed"
                end
            end
            if reward.coins > 0 then
                local _, okCoins, _, coinStatus = S.AddCoinsByKey(playerKey, reward.coins, "redeem_code", { receiptId = baseReceipt .. ":coins" })
                if not okCoins then
                    if coinStatus == "review" or reward.mewPlan ~= nil then
                        return "review"
                    end
                    return "failed"
                end
            end
            for _,row in ipairs(reward.queues) do data.returns[#data.returns+1]=row end
            c.redeemedBy=redeemed;redeemed[playerKey]=used+1
            if c.identityPolicy~="account" and steam~="" then redeemed[steam]=used+1 end
            c.used=(c.used or 0)+1
            d.history[#d.history+1]=history;if #d.history>MAX_HISTORY then table.remove(d.history,1) end
            data.redeemReceipts[#data.redeemReceipts+1]=receipt
            if #data.redeemReceipts>32 then table.remove(data.redeemReceipts,1) end
            -- P1-04: Persist durable settlement record to ModStorage BEFORE closing .biztx.
            local okSettle = WH_Storage.recordBusinessSettlement("redeem", baseReceipt, {
                account = accKey, code = key, used = used + 1, coins = reward.coins, mew = reward.mew,
            })
            if not okSettle then return "review" end
            if #reward.queues > 0 and S.PersistBucket then
                local okP = S.PersistBucket(playerKey)
                if not okP then return "review" end
            end
            if S.PersistBucket then
                local okDb = S.PersistBucket(C.REDEEM_CODE_KEY)
                if not okDb then return "review" end
            end
            return "ok"
        end)
        if not txOk then
            busy[playerKey] = nil
            notify(player, args.token, false, "RedeemDeliveryFailed")
            return
        end
    else
        local prevRetCount = #data.returns
        local prevUsedPlayer = redeemed[playerKey]
        local prevUsedSteam = (c.identityPolicy~="account" and steam~="") and redeemed[steam] or nil
        local prevCodeUsed = c.used
        local prevHistCount = #d.history
        local prevRecCount = #data.redeemReceipts
        for _,row in ipairs(reward.queues) do data.returns[#data.returns+1]=row end
        c.redeemedBy=redeemed;redeemed[playerKey]=used+1
        if c.identityPolicy~="account" and steam~="" then redeemed[steam]=used+1 end
        c.used=(c.used or 0)+1
        d.history[#d.history+1]=history;if #d.history>MAX_HISTORY then table.remove(d.history,1) end
        data.redeemReceipts[#data.redeemReceipts+1]=receipt
        if #data.redeemReceipts>32 then table.remove(data.redeemReceipts,1) end
        if #reward.queues > 0 and S.PersistBucket then
            local okP = S.PersistBucket(playerKey)
            if not okP then
                while #data.returns > prevRetCount do table.remove(data.returns) end
                redeemed[playerKey] = prevUsedPlayer
                if c.identityPolicy~="account" and steam~="" then redeemed[steam] = prevUsedSteam end
                c.used = prevCodeUsed
                while #d.history > prevHistCount do table.remove(d.history) end
                while #data.redeemReceipts > prevRecCount do table.remove(data.redeemReceipts) end
                busy[playerKey] = nil
                notify(player, args.token, false, "RedeemDeliveryFailed")
                return
            end
        end
    end
    busy[playerKey]=nil
    safePublish(S.Transmit,playerKey);safePublish(S.Transmit,C.REDEEM_CODE_KEY)
    if reward.mewPlan then safePublish(S.PublishMewCoinChange,reward.mewPlan) end
    if reward.coins>0 and S.RecordPlayerFlow then safePublish(S.RecordPlayerFlow,player,"in","redeem_code","",0,reward.coins) end
    safePublish(S.SendPlayerState,player)
    notify(player,args.token,true,"RedeemSuccess",result)
end
