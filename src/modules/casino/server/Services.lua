if isClient() then return end
local C=require "MewrenCasino/Config"
local E=require "MewrenCasino/Accounts"
require "KnoxGamble/KG_Core"
require "KnoxGamble/KG_Tickets"
require "KnoxGamble/KG_Rewards"
local V={};C.Services=V
local TK=KnoxGamble.Tickets
local Quest=require "MewrenCasino/QuestBridge"
local Banner=require "MewrenUI/BannerServer"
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
    if isServer() then
        pcall(function() syncItemModData(p,item) end)
        -- Client mirror is cosmetic only; every action checks authoritative inventory/registry.
        C.emit(p,"Mewren_Casino","ItemMetadata",{itemId=item:getID(),md=item:getModData()})
    end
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
        or type(S.Transmit)~="function" then
        return nil,C.text("IGUI_MewrenCasino_Local_0055")
    end
    local ok,bucket,key=pcall(function()return S.PlayerData(p),S.PlayerKey(p)end)
    if not ok or type(bucket)~="table" or type(key)~="string"
        or type(bucket.coins)~="number" or bucket.coins<0 or bucket.coins~=bucket.coins then
        return nil,C.text("IGUI_MewrenCasino_Local_0055")
    end
    return bucket,key
end
-- Mutations run without yielding. The market persists its authoritative bucket on Transmit.
-- Marker stored on both sides permits restart reconciliation; conflicting snapshots are retained for review.
function V.exchange(p,n,direction,ref)
    if not E.integer(n,1,C.Config.maxTransaction) then return false,C.text("IGUI_MewrenCasino_Local_0056") end
    local a=E.account(p);local m,key=V.market(p);if not m then return false,key end
    -- Both characters share a Steam casino ledger but have different market wallets.
    -- Never replay a completed exchange against the other character wallet.
    if a.exchangeJournal and a.exchangeJournal[ref] then
        return true,C.text("IGUI_MewrenCasino_Local_0059")
    end
    -- Historical mismatch is retained in the journal for later examination.
    -- It does not prohibit an independent, new transfer between valid current wallets.
    if direction~="in" and direction~="out" then return false,C.text("IGUI_MewrenCasino_Local_0058") end
    m.mcCasinoTransfers=m.mcCasinoTransfers or {}
    if m.mcCasinoTransfers[ref] then return true,C.text("IGUI_MewrenCasino_Local_0059") end
    if direction=="in" and m.coins<n then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    if direction=="out" and a.r<n then return false,C.text("IGUI_MewrenCasino_Local_0061") end
    local delta=direction=="in" and n or -n
    if E.total(a)+delta>C.Config.maxBalance or m.coins-delta>C.Config.maxBalance then return false,C.text("IGUI_MewrenCasino_Local_0062") end
    local row={sid=a.sid,marketKey=key,delta=delta,beforeMarket=m.coins,afterMarket=m.coins-delta,beforeCasino=a.r,afterCasino=a.r+delta,ref=ref}
    a.exchangeJournal=a.exchangeJournal or {};a.exchangeJournal[ref]=row
    m.coins=row.afterMarket;a.r=row.afterCasino
    m.mcCasinoTransfers[ref]=row;row.committed=true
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
    if m.coins<price then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    local serial=E.uid("card")
    -- Production purchases are bound on issue; old blank cards can still be bound separately.
    local item=V.give(p,"KnoxGamble.RewardsCard",function(md)
        md.mcSerial=serial;md.mcOwner=a.sid;md.kgOwner=a.sid;md.kgOwnerName=p:getUsername()
    end)
    if not item then return false,C.text("IGUI_MewrenCasino_Local_0068") end
    E.db().cards=E.db().cards or {};E.db().cards[serial]=a.sid;a.member=true
    m.coins=m.coins-price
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
    V.sync(p,item)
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
function V.ticket(p,item)
    if not item then return nil end
    local md=item:getModData();local id=md.mcTicket or md.kgTicket
    Quest.restore(p)
    local rec=id and V.ticketDB()[id]
    if rec and rec.questOwner and rec.questOwner~=E.id(p) then return nil end
    -- Original server registry is trusted only for its recorded winners; fake item moddata is not imported.
    if not rec and id and C.usesSteamIdentity() then
        local old=ModData.getOrCreate("KnoxGamble_Tickets");local v=old.open and old.open[id]
        if v and TK.INFO[v.type] then
            rec={kind=v.type,prize=v.prize,grid=md.kgGrid,top=TK.topPrize(v.type),status="scratched",legacy=true}
            V.ticketDB()[id]=rec;old.open[id]=nil
        end
    end
    local info=rec and TK.INFO[rec.kind]
    if not info or (item:getFullType()~=info.item and item:getFullType()~=info.scratched) then return nil end
    return rec,id
end
function V.redeemPoints(p,kind)
    if TK.enabled==false then return false,MewrenCasino.text("IGUI_WinterHome0844_8573b709825c") end
    local a=E.account(p);local price=C.Config.ticketPrices[kind]
    if not E.card(p) then return false,C.text("IGUI_MewrenCasino_Local_0045") end
    if not price then return false,C.text("IGUI_MewrenCasino_Local_0072") end
    local units=price*C.Config.pointScale;if a.points<units then return false,C.text("IGUI_MewrenCasino_Local_0073") end
    local ticket=V.issue(p,kind);if not ticket then return false,C.text("IGUI_MewrenCasino_Local_0074") end
    a.points=a.points-units;return true,C.text("IGUI_MewrenCasino_Local_0075")
end
function V.cashTickets(p)
    if not E.card(p) then return false,C.text("IGUI_MewrenCasino_Local_0045") end
    local a=E.account(p);local total=0;local settled={}
    for _,item in ipairs(E.scan(p:getInventory(),function(i) return TK.kindOf(i:getFullType())~=nil end)) do
        local rec,id=V.ticket(p,item)
        if rec and rec.status=="scratched" and rec.prize>0 then
            rec.status="paid";rec.paidTo=a.sid;total=total+rec.prize;V.remove(item);Quest.ticketChanged(p,id,rec)
            settled[#settled+1]={id=id,rec=rec}
        end
    end
    -- Old legal delayed records are paid immediately once on migration, with no new waiting/receipt command.
    if C.usesSteamIdentity() then
        local old=ModData.getOrCreate("KnoxGamble_Claims");local list=old[p:getUsername()]
        if list then for _,claim in ipairs(list) do
            if type(claim.amount)=="number" and claim.amount>0 and not claim.mcMigrated then
                total=total+claim.amount;claim.mcMigrated=a.sid
            end
        end;old[p:getUsername()]=nil end
    end
    a.r=a.r+total
    local tdb=V.ticketDB()
    for i=1,#settled do finalizeTerminalTicket(tdb,settled[i].id,settled[i].rec) end
    local redemption=E.uid("redeem")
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
    return true,C.text("IGUI_MewrenCasino_Local_0080")
end
function V.gift(p,sku)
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
    local a=E.account(p);local m,marketKey=V.market(p);if not a or not m then return end
    local sessionKey=tostring(a.sid)..":"..tostring(marketKey)
    local now=getTimestampMs and getTimestampMs() or 0
    local byWallet=reconciledSession[p]
    local prevRec=byWallet and byWallet[sessionKey] or nil
    if prevRec then
        if not prevRec.conflict then return end
        if now>=prevRec.at and now-prevRec.at<60000 then return end
    end
    a.exchangeJournal=a.exchangeJournal or {};m.mcCasinoTransfers=m.mcCasinoTransfers or {}
    -- A native save can capture one bucket before another. Complete only an exact known snapshot;
    -- later conflicting account activity is frozen for manual review rather than guessed away.
    local priorConflict=a.exchangeConflict
    local conflict=nil
    local refs={}
    for ref,row in pairs(a.exchangeJournal) do if type(row)=="table" and row.marketKey==marketKey then refs[ref]=true end end
    for ref,row in pairs(m.mcCasinoTransfers) do if type(row)=="table" and row.sid==a.sid and row.marketKey==marketKey then refs[ref]=true end end
    for ref in pairs(refs) do
        local left=a.exchangeJournal[ref];local right=m.mcCasinoTransfers[ref];local row=left or right
        local function valid(v)
            return type(v)=="table" and v.sid==a.sid and v.ref==ref
                and v.marketKey==marketKey
                and E.integer(v.delta,-C.Config.maxTransaction,C.Config.maxTransaction) and v.delta~=0
                and E.integer(v.beforeCasino,0,C.Config.maxBalance) and E.integer(v.afterCasino,0,C.Config.maxBalance)
                and E.integer(v.beforeMarket,0,C.Config.maxBalance) and E.integer(v.afterMarket,0,C.Config.maxBalance)
                and v.afterCasino==v.beforeCasino+v.delta and v.afterMarket==v.beforeMarket-v.delta
        end
        local consistent=valid(row) and (not left or valid(left)) and (not right or valid(right))
        if left and right and consistent then
            for _,field in ipairs({"delta","beforeCasino","afterCasino","beforeMarket","afterMarket"}) do
                if left[field]~=right[field] then consistent=false end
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
            if m.coins==row.beforeMarket then m.coins=row.afterMarket;m.mcCasinoTransfers[ref]=row
            elseif m.coins==row.afterMarket then m.mcCasinoTransfers[ref]=row
            else conflict=ref end
        end
    end
    byWallet=byWallet or {};reconciledSession[p]=byWallet
    if conflict then
        a.exchangeConflict=conflict
        byWallet[sessionKey]={at=now,conflict=true}
    else
        if priorConflict and a.exchangeJournal[priorConflict] and m.mcCasinoTransfers[priorConflict] then
            a.exchangeConflict=nil
        end
        byWallet[sessionKey]={at=now,conflict=false}
    end
end

function V.handshake(p)
    E.recover(p);V.reconcile(p);Quest.restore(p);local a=E.account(p);if not a then return end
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
