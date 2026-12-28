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
local WH_Storage=require "Core/WH_Storage"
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

local function recordServiceReceipt(a, ref, entry)
    if type(ref) ~= "string" or ref == "" then return end
    a.serviceReceipts = a.serviceReceipts or {}
    a.serviceOrder = a.serviceOrder or {}
    local isNew = (a.serviceReceipts[ref] == nil)
    a.serviceReceipts[ref] = entry
    if isNew then
        a.serviceOrder[#a.serviceOrder + 1] = ref
        if #a.serviceOrder > 64 then
            local oldest = table.remove(a.serviceOrder, 1)
            if oldest ~= ref then
                a.serviceReceipts[oldest] = nil
            end
        end
    end
end

local function removeServiceReceipt(a, ref)
    if type(ref) ~= "string" or ref == "" then return end
    if type(a.serviceReceipts) == "table" then
        a.serviceReceipts[ref] = nil
    end
    if type(a.serviceOrder) == "table" then
        for i = #a.serviceOrder, 1, -1 do
            if a.serviceOrder[i] == ref then
                table.remove(a.serviceOrder, i)
                break
            end
        end
    end
end

local function getCurrencyModule()
    local ok, mod = pcall(require, "Core/WH_Currency")
    return (ok and type(mod) == "table" and type(mod.lookupReceipt) == "function") and mod or nil
end

-- Exception-path only: verify authoritative currency receipt directly on disk so stale RAM cache after uncertain_write never misleads recovery.
local function lookupCurrencyReceiptFromDisk(accKey, receiptId)
    if type(accKey) ~= "string" or accKey == "" or type(receiptId) ~= "string" or receiptId == "" then
        return "review"
    end
    local row, err = WH_Storage.loadDualSlot("currency", accKey)
    if err then return "review" end
    if type(row) == "table" and type(row.receipts) == "table" and row.receipts[receiptId] == true then
        return "done"
    end
    if row == nil then
        local cur = getCurrencyModule()
        if cur then return cur.lookupReceipt(accKey, receiptId) end
    end
    return "unpaid"
end

local function syncMarketPlayer(key)
    local okSync, errSync = pcall(function()
        if YeseMarketServer and type(YeseMarketServer.Transmit) == "function" then YeseMarketServer.Transmit(key) end
        if YeseMarketServer and type(YeseMarketServer.SendPlayerStateByPlayerKey) == "function" then YeseMarketServer.SendPlayerStateByPlayerKey(key) end
    end)
    if not okSync then print("[MewrenCasino] market sync error: " .. tostring(errSync)) end
end

local function settlePendingExchange(p, a)
    if type(a) ~= "table" or type(a.pendingExchange) ~= "table" then return true end
    local pe = a.pendingExchange
    local ref, dir, amount = pe.ref, pe.dir, pe.amount
    if type(ref) ~= "string" or ref == "" or (dir ~= "in" and dir ~= "out") or not E.integer(amount, 1, C.Config.maxTransaction) then
        a.pendingExchange = nil; E.saveAccount(a); return true
    end
    local okMsg, dupMsg = C.text("IGUI_MewrenCasino_Local_0064"), C.text("IGUI_MewrenCasino_Local_0059")
    local fp = pe.fp or ("exchange|" .. dir .. "|" .. tostring(amount))
    local receiptId, rbReceiptId = "casino_ex:" .. ref, "casino_ex_rb:" .. ref

    local targetKey = pe.key
    local accKey = pe.accKey
    if type(accKey) ~= "string" or accKey == "" then
        if type(targetKey) ~= "string" or targetKey == "" then
            local _, key = V.market(p); if not key then return false end
            targetKey = key
        end
        accKey = (YeseMarketServer and YeseMarketServer.AccountNameFromKey and YeseMarketServer.AccountNameFromKey(targetKey)) or p:getUsername()
    end

    if dir == "in" then
        local rbState = lookupCurrencyReceiptFromDisk(accKey, rbReceiptId)
        if rbState == "review" then return false end
        local exState = (rbState == "done") and "refunded" or lookupCurrencyReceiptFromDisk(accKey, receiptId)
        if exState == "review" then return false end
        if exState == "refunded" or exState == "unpaid" then
            a.pendingExchange = nil
            if not E.saveAccount(a) then a.pendingExchange = pe; return false end
            return true
        end
        local prevR = a.r
        local credited = (type(a.serviceReceipts) == "table" and type(a.serviceReceipts[ref]) == "table" and a.serviceReceipts[ref].ok == true)
        if not credited then
            a.r = prevR + amount
            recordServiceReceipt(a, ref, { fingerprint = fp, ok = true, message = okMsg })
        end
        a.pendingExchange = nil
        if not E.saveAccount(a) then
            a.r = prevR; if not credited then removeServiceReceipt(a, ref) end; a.pendingExchange = pe; return false
        end
        if not credited then
            E.log(a, "exchange", amount, 0, ref)
            Quest.record(p, "CASINO_EXCHANGE_SETTLED", { direction = "in", value = amount }, amount, ref)
        end
        return true
    end

    -- dir == "out": ensure chip deduction + pendingExchange are durably on disk BEFORE crediting coins.
    if pe.needsChipSave then
        pe.needsChipSave = nil
        if not E.saveAccount(a) then
            pe.needsChipSave = true
            return false
        end
    end
    -- Verify real disk receipt first so stale currency RAM cache after uncertain_write never double-credits coins.
    local diskExState = lookupCurrencyReceiptFromDisk(accKey, receiptId)
    if diskExState == "review" then return false end
    local coinErr = nil
    if diskExState == "done" then
        coinErr = "duplicate_receipt"
    else
        if type(targetKey) ~= "string" or targetKey == "" then
            local _, key = V.market(p); if not key then return false end
            targetKey = key
        end
        if not YeseMarketServer or type(YeseMarketServer.AddCoinsByKey) ~= "function" then return false end
        local _, okCoin, cErr = YeseMarketServer.AddCoinsByKey(targetKey, amount, "casino_exchange", { receiptId = receiptId })
        if not okCoin then return false end
        coinErr = cErr
    end
    a.pendingExchange = nil
    recordServiceReceipt(a, ref, { fingerprint = fp, ok = true, message = (coinErr == "duplicate_receipt") and dupMsg or okMsg })
    if not E.saveAccount(a) then a.pendingExchange = pe; return false end
    if coinErr ~= "duplicate_receipt" then
        E.log(a, "exchange", -amount, 0, ref)
        syncMarketPlayer(targetKey)
        Quest.record(p, "CASINO_EXCHANGE_SETTLED", { direction = "out", value = amount }, amount, ref)
    end
    return true
end

function V.exchange(p,n,direction,ref,receiptFingerprint)
    if not E.integer(n,1,C.Config.maxTransaction) then return false,C.text("IGUI_MewrenCasino_Local_0056") end
    if direction~="in" and direction~="out" then return false,C.text("IGUI_MewrenCasino_Local_0058") end
    local a=E.account(p); if not a then return false,C.text("IGUI_MewrenCasino_Local_0085") end
    local m,key=V.market(p); if not m then return false,key end

    if a.pendingExchange and not settlePendingExchange(p, a) then
        return false,C.text("IGUI_MewrenCasino_Local_0060")
    end

    local fp = receiptFingerprint or ("exchange|" .. tostring(direction) .. "|" .. tostring(n))
    local okMsg, dupMsg = C.text("IGUI_MewrenCasino_Local_0064"), C.text("IGUI_MewrenCasino_Local_0059")
    local hasRef = (type(ref) == "string" and ref ~= "")
    local prior = (hasRef and type(a.serviceReceipts) == "table") and a.serviceReceipts[ref] or nil
    if prior then return prior.ok == true, prior.message or dupMsg end

    local accKey = YeseMarketServer.AccountNameFromKey and YeseMarketServer.AccountNameFromKey(key) or p:getUsername()
    local receiptId, rbReceiptId = "casino_ex:" .. tostring(ref), "casino_ex_rb:" .. tostring(ref)
    -- Check authoritative currency receipt BEFORE staging pendingExchange so completed refs can never re-enter in-flight recovery.
    local cur = getCurrencyModule()
    if cur and hasRef then
        local existingState = cur.lookupReceipt(accKey, receiptId)
        if existingState == "done" then return true, dupMsg end
        if existingState == "review" then return false, C.text("IGUI_MewrenCasino_Local_0060") end
    end

    local curCoins=YeseMarketServer.GetCoinsByKey(key)
    if direction=="in" and curCoins<n then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    if direction=="out" and a.r<n then return false,C.text("IGUI_MewrenCasino_Local_0061") end
    local delta=direction=="in" and n or -n
    if (direction=="in" and E.total(a)+n>C.Config.maxBalance) or (direction=="out" and curCoins+n>C.Config.maxBalance) then
        return false,C.text("IGUI_MewrenCasino_Local_0062")
    end

    local isDuplicate = false
    local txOk = WH_Storage.runBusinessTx(accKey, "casino_ex_" .. tostring(ref), function()
        local prevR = a.r
        local pe = { ref = ref, dir = direction, amount = n, key = key, accKey = accKey, fp = fp }
        if direction == "out" then
            a.r = prevR - n; a.pendingExchange = pe
            local okSave, saveErr = E.saveAccount(a)
            if not okSave then
                if saveErr == "uncertain_write" then
                    pe.needsChipSave = true
                else
                    a.r = prevR; a.pendingExchange = nil
                end
                print("[MewrenCasino] exchange(out) chip save failed sid=" .. tostring(a.sid) .. " err=" .. tostring(saveErr))
                return "failed"
            end
            local _, okCoin, coinErr = YeseMarketServer.AddCoinsByKey(key, n, "casino_exchange", { receiptId = receiptId })
            if okCoin and coinErr == "duplicate_receipt" then
                a.r = prevR; a.pendingExchange = nil; E.saveAccount(a); isDuplicate = true; return "ok"
            end
            if not okCoin then
                -- Never roll back chips or clear pendingExchange on currency uncertain_write; coins may already be on disk.
                if coinErr ~= "uncertain_write" then
                    a.r = prevR; a.pendingExchange = nil
                    if not E.saveAccount(a) then a.r = prevR - n; a.pendingExchange = pe end
                end
                print("[MewrenCasino] exchange(out) coin credit failed sid=" .. tostring(a.sid) .. " err=" .. tostring(coinErr))
                return "failed"
            end
            a.pendingExchange = nil
            recordServiceReceipt(a, ref, { fingerprint = fp, ok = true, message = okMsg })
            E.markAccountDirty(a)
            return "ok"
        else
            a.pendingExchange = pe
            local okPre, preErr = E.saveAccount(a)
            if not okPre then
                if preErr ~= "uncertain_write" then a.pendingExchange = nil end
                print("[MewrenCasino] exchange(in) pending save failed sid=" .. tostring(a.sid) .. " err=" .. tostring(preErr))
                return "failed"
            end
            local _, okCoin, coinErr = YeseMarketServer.AddCoinsByKey(key, -n, "casino_exchange", { receiptId = receiptId })
            if okCoin and coinErr == "duplicate_receipt" then
                a.pendingExchange = nil; E.saveAccount(a); isDuplicate = true; return "ok"
            end
            if not okCoin then
                -- Never clear pendingExchange on currency uncertain_write; coins may already be debited on disk.
                if coinErr ~= "uncertain_write" then
                    a.pendingExchange = nil; E.saveAccount(a)
                end
                print("[MewrenCasino] exchange(in) coin debit failed sid=" .. tostring(a.sid) .. " err=" .. tostring(coinErr))
                return "failed"
            end
            a.r = prevR + n; a.pendingExchange = nil
            recordServiceReceipt(a, ref, { fingerprint = fp, ok = true, message = okMsg })
            local okSave, saveErr = E.saveAccount(a)
            if not okSave then
                a.r = prevR; removeServiceReceipt(a, ref)
                -- Never refund coins on uncertain_write because chips may already be on disk; let settlePendingExchange converge.
                if saveErr ~= "uncertain_write" then
                    local _, okRb = YeseMarketServer.AddCoinsByKey(key, n, "casino_exchange_rollback", { receiptId = rbReceiptId })
                    if okRb then
                        a.pendingExchange = nil; E.saveAccount(a)
                        print("[MewrenCasino] exchange(in) chip save failed; coins rolled back sid=" .. tostring(a.sid) .. " err=" .. tostring(saveErr))
                        return "failed"
                    end
                end
                a.pendingExchange = pe
                print("[MewrenCasino] exchange(in) chip save unresolved sid=" .. tostring(a.sid) .. " err=" .. tostring(saveErr))
                return "failed"
            end
            return "ok"
        end
    end)

    if not txOk then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    if isDuplicate then return true,dupMsg end

    E.log(a,"exchange",delta,0,ref)
    pcall(function()
        if type(YeseMarketServer.RecordPlayerFlowByKey)=="function" then
            YeseMarketServer.RecordPlayerFlowByKey(key,direction=="in" and "out" or "in","casino_exchange","",1,n,{label=getText("IGUI_MewrenCasino_Local_0063"),peer=ref})
        end
    end)
    syncMarketPlayer(key)
    Quest.record(p,"CASINO_EXCHANGE_SETTLED",{direction=direction,value=n},n,ref)
    return true,okMsg
end
function V.card(p,bindId,reissue)
    local a=E.account(p)
    if not a then return false,C.text("IGUI_MewrenCasino_Local_0085") end
    if bindId then
        local item=V.find(p,bindId);local md=item and item:getModData()
        local serial=md and md.mcSerial;local record=serial and E.db().cards and E.db().cards[serial]
        if item and item:getFullType()=="KnoxGamble.RewardsCard" and record==a.sid and md.mcOwner==a.sid then
            a.member=true
            E.saveAccount(a)
            return true,C.text("IGUI_MewrenCasino_Local_0066")
        end
        if not item or item:getFullType()~="KnoxGamble.RewardsCard" or record~="blank:"..a.sid then
            return false,C.text("IGUI_MewrenCasino_Local_0065")
        end
        md.mcOwner=a.sid;md.kgOwner=a.sid;md.kgOwnerName=p:getUsername()
        E.db().cards[serial]=a.sid;a.member=true;V.sync(p,item)
        E.markMetaDirty()
        E.saveAccount(a)
        E.saveMeta()
        return true,C.text("IGUI_MewrenCasino_Local_0066")
    end
    if reissue and not a.member then return false,C.text("IGUI_MewrenCasino_Local_0067") end
    if not reissue and a.member then return false,C.text("IGUI_MewrenCasino_Local_0118") end
    local m,key=V.market(p)
    if not m then return false,key end
    local price=reissue and C.Config.reissuePrice or C.Config.cardPrice
    if YeseMarketServer.GetCoinsByKey(key)<price then return false,C.text("IGUI_MewrenCasino_Local_0060") end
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
        E.markMetaDirty()
        E.saveAccount(a)
        E.saveMeta()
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
        E.markMetaDirty()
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
    E.markMetaDirty()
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
                    E.markMetaDirty()
                    importedLegacy = true
                    if not deferSave then
                        local okSave = E.saveMeta()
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
    if TK.enabled==false then return false,MewrenCasino.text("IGUI_WinterHome0844_8573b709825c") end
    local a=E.account(p);local price=C.Config.ticketPrices[kind]
    if not E.card(p) then return false,C.text("IGUI_MewrenCasino_Local_0045") end
    if not price then return false,C.text("IGUI_MewrenCasino_Local_0072") end
    local units=price*C.Config.pointScale;if a.points<units then return false,C.text("IGUI_MewrenCasino_Local_0073") end
    local ticket=V.issue(p,kind);if not ticket then return false,C.text("IGUI_MewrenCasino_Local_0074") end
    a.points=a.points-units
    E.saveAccount(a)
    E.saveMeta()
    return true,C.text("IGUI_MewrenCasino_Local_0075")
end
local function removeInventoryTicketById(p, ticketId)
    if not p or not ticketId then return end
    local items = E.scan(p:getInventory(), function(i) return TK.kindOf(i:getFullType()) ~= nil end)
    for i = 1, #items do
        local md = items[i]:getModData()
        if md and (md.mcTicket == ticketId or md.kgTicket == ticketId) then V.remove(items[i]) end
    end
end

-- O(1) per-player lookup via d.payingBySid[a.sid] (never scans d.tickets) + non-evictable a.ticketPaidRef.
local function settlePendingTicketPayouts(p, a)
    if not p or type(a) ~= "table" then return true end
    local d = E.db()
    local pending = type(d.payingBySid) == "table" and d.payingBySid[a.sid] or nil
    if type(pending) ~= "table" then return true end
    local total = tonumber(pending.total) or 0
    if a.ticketPaidRef ~= pending.ref and total > 0 then
        local prevR, prevPaidRef = a.r, a.ticketPaidRef
        a.r = prevR + total
        a.ticketPaidRef = pending.ref
        if not E.saveAccount(a) then
            a.r = prevR; a.ticketPaidRef = prevPaidRef; return false
        end
        E.log(a, "ticket_prize", total, 0, pending.ref)
    end
    local tdb = V.ticketDB()
    local ids = pending.ids or {}
    for i = 1, #ids do
        local id = ids[i]
        local rec = tdb[id]
        if type(rec) == "table" then
            rec.status = "paid"
            removeInventoryTicketById(p, id)
            Quest.ticketChanged(p, id, rec)
            finalizeTerminalTicket(tdb, id, rec)
        end
    end
    if pending.claimUser then
        if type(d.pendingLegacyClaims) == "table" then d.pendingLegacyClaims[pending.claimUser] = nil end
        d.migratedLegacyClaims = d.migratedLegacyClaims or {}
        d.migratedLegacyClaims[pending.claimUser] = a.sid
    end
    d.payingBySid[a.sid] = nil
    E.markMetaDirty()
    return E.saveMeta() == true
end

function V.cashTickets(p)
    if not E.card(p) then return false,C.text("IGUI_MewrenCasino_Local_0045") end
    local a=E.account(p); if not a then return false,C.text("IGUI_MewrenCasino_Local_0085") end
    if not settlePendingTicketPayouts(p, a) then return false, "casino_save_failed:pending_ticket_resume" end
    local total=0;local settled={};local ticketIds={};local importedLegacyIds={};local candidates={}
    local d = E.db()
    local seenTicketIds = {}
    for _,item in ipairs(E.scan(p:getInventory(),function(i) return TK.kindOf(i:getFullType())~=nil end)) do
        local rec,id,imported=V.ticket(p,item,true)
        if imported and id then importedLegacyIds[#importedLegacyIds+1]=id end
        if rec and id and not seenTicketIds[id] and rec.status=="scratched" and rec.prize>0 then
            seenTicketIds[id] = true
            candidates[#candidates+1]={id=id,rec=rec,item=item}
        end
    end
    local redemption = E.uid("redeem")
    local payoutRef = "ticket_payout:" .. redemption
    for i=1,#candidates do
        local c = candidates[i]
        settled[#settled+1]={id=c.id,rec=c.rec,item=c.item,prevStatus=c.rec.status,prevPaidTo=c.rec.paidTo}
        ticketIds[#ticketIds+1]=c.id
        c.rec.status="paying";c.rec.paidTo=a.sid;total=total+c.rec.prize
    end
    local migratedClaimUser, prevPendingClaim = nil, nil
    d.migratedLegacyClaims = d.migratedLegacyClaims or {}
    if C.usesSteamIdentity() then
        local uname = p:getUsername()
        if uname and not d.migratedLegacyClaims[uname] then
            if type(d.pendingLegacyClaims)=="table" and d.pendingLegacyClaims[uname] ~= nil then
                local pend = d.pendingLegacyClaims[uname]
                local pendAmt = type(pend)=="number" and pend or (type(pend)=="table" and tonumber(pend.amount) or 0)
                if pendAmt > 0 then total = total + pendAmt end
                prevPendingClaim = pend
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
    local hasWork = (#settled > 0 or migratedClaimUser ~= nil or #importedLegacyIds > 0)
    local function rollbackTicketMeta()
        if type(d.payingBySid) == "table" then d.payingBySid[a.sid] = nil end
        if migratedClaimUser and type(d.pendingLegacyClaims)=="table" then
            d.pendingLegacyClaims[migratedClaimUser] = prevPendingClaim
        end
        for i=1,#settled do
            settled[i].rec.status = settled[i].prevStatus
            settled[i].rec.paidTo = settled[i].prevPaidTo
        end
        local tdb = V.ticketDB()
        for i=1,#importedLegacyIds do
            local tid = importedLegacyIds[i]; tdb[tid] = nil
            if d.migratedLegacyTickets then d.migratedLegacyTickets[tid] = nil end
        end
    end
    -- Pass 3a: Persist transitional "paying" status + O(1) d.payingBySid[sid] entry FIRST.
    if hasWork then
        d.payingBySid = d.payingBySid or {}
        d.payingBySid[a.sid] = { ref = payoutRef, total = total, ids = ticketIds, claimUser = migratedClaimUser }
        E.markMetaDirty()
        local okMeta, metaErr = E.saveMeta()
        if not okMeta then
            rollbackTicketMeta()
            return false, "casino_save_failed:" .. tostring(metaErr)
        end
    end
    -- Pass 3b: Credit chips + persist non-evictable a.ticketPaidRef in one player shard write.
    if total > 0 then
        local prevR, prevPaidRef = a.r, a.ticketPaidRef
        a.r = prevR + total
        a.ticketPaidRef = payoutRef
        local okAcc, accErr = E.saveAccount(a)
        if not okAcc then
            a.r = prevR; a.ticketPaidRef = prevPaidRef
            if accErr ~= "uncertain_write" then
                rollbackTicketMeta()
                E.markMetaDirty(); E.saveMeta()
            end
            return false, "casino_save_failed:" .. tostring(accErr)
        end
    end
    -- Pass 3c: Finalize tickets to "paid", clear d.payingBySid[sid], and persist meta.
    local tdb=V.ticketDB()
    for i=1,#settled do
        settled[i].rec.status="paid"
        V.remove(settled[i].item)
        Quest.ticketChanged(p,settled[i].id,settled[i].rec)
        finalizeTerminalTicket(tdb,settled[i].id,settled[i].rec)
    end
    if migratedClaimUser then
        if type(d.pendingLegacyClaims)=="table" then d.pendingLegacyClaims[migratedClaimUser] = nil end
        d.migratedLegacyClaims[migratedClaimUser] = a.sid
    end
    if hasWork then
        if type(d.payingBySid) == "table" then d.payingBySid[a.sid] = nil end
        E.markMetaDirty()
        E.saveMeta()
    end
    E.log(a,"ticket_prize",total,0,redemption)
    if total>0 then Banner.reward(p,{{currency="CasinoChips",amount=total}},"casino:ticket:"..a.sid..":"..redemption) end
    return true,C.text("IGUI_MewrenCasino_Local_0076")..KnoxGamble.money(total)
end
function V.tradeLosers(p)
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
    E.markMetaDirty()
    E.saveMeta()
    return true,C.text("IGUI_MewrenCasino_Local_0080")
end
function V.gift(p,sku)
    local a=E.account(p);local goods=V.Gifts and V.Gifts[sku]
    if not goods or not E.integer(goods.price,1,C.Config.maxTransaction) then return false,C.text("IGUI_MewrenCasino_Local_0081") end
    if a.r<goods.price then return false,C.text("IGUI_MewrenCasino_Local_0082") end
    local item=V.give(p,goods.item);if not item then return false,C.text("IGUI_MewrenCasino_Local_0083") end
    a.r=a.r-goods.price
    E.saveAccount(a)
    return true,C.text("IGUI_MewrenCasino_Local_0084")
end
function V.export(sid)
    local a=E.db().accounts[sid];if not a then return nil end
    return {steamID=sid,total=E.total(a),redeemable=a.r,reward=a.b,membershipPoints=a.growth/C.Config.pointScale,
        availablePoints=a.points/C.Config.pointScale,tier=C.tier(a.growth/C.Config.pointScale).id,stats=a.stats}
end
function V.handshake(p)
    E.recover(p);Quest.restore(p);local a=E.account(p);if not a then return end
    settlePendingExchange(p, a)
    settlePendingTicketPayouts(p, a)
    if a.pendingTickets then
        local waiting={}
        for _,kind in ipairs(a.pendingTickets) do if not V.issue(p,kind) then waiting[#waiting+1]=kind end end
        a.pendingTickets=#waiting>0 and waiting or nil
        E.markAccountDirty(a)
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
    if cmd=="exchange" then ok,message=V.exchange(p,tonumber(args.amount),args.direction,ref,fingerprint)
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
    if cmd ~= "exchange" then
        recordServiceReceipt(a, ref, {fingerprint=fingerprint,ok=ok,message=message})
        E.markAccountDirty(a)
    end
    E.push(p)
    return ok,message
end
return V
