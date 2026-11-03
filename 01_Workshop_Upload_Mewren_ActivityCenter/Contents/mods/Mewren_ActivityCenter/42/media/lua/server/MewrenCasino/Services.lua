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
local function dirty(p,inv)
    if inv and inv.setDrawDirty then pcall(function()inv:setDrawDirty(true)end) end
    if isServer() and p and sendServerCommand then pcall(function()sendServerCommand(p,"ui","DirtyUI",{})end) end
end
local function removeLocal(inv,item)
    return pcall(function()
        if inv.DoRemoveItem then inv:DoRemoveItem(item) else inv:Remove(item) end
    end)
end
function V.remove(item,p)
    local inv=item and item:getContainer();if not inv or not removeLocal(inv,item) then return false end
    if isServer() and sendRemoveItemFromContainer then pcall(function()sendRemoveItemFromContainer(inv,item)end) end
    dirty(p,inv);return true
end
-- B42 has reliable remove/add container replication, but no portable replace helper.
-- Keeping both packets explicit prevents the client retaining the old ticket as a ghost item.
function V.replace(p,item,fresh)
    local inv=item and item:getContainer();if not inv or not fresh or not removeLocal(inv,item) then return false end
    local added=pcall(function()inv:AddItem(fresh)end)
    if not added then
        pcall(function()inv:AddItem(item)end)
        if isServer() and sendAddItemToContainer then pcall(function()sendAddItemToContainer(inv,item)end) end
        dirty(p,inv);return false
    end
    if isServer() then
        if sendRemoveItemFromContainer then pcall(function()sendRemoveItemFromContainer(inv,item)end) end
        if sendAddItemToContainer then pcall(function()sendAddItemToContainer(inv,fresh)end) end
    end
    dirty(p,inv);return true
end
function V.find(p,id) return p:getInventory():getItemWithIDRecursiv(tonumber(id) or -1) end
function V.market(p)
    local S=YeseMarketServer
    if not S or type(S.PlayerData)~="function" or type(S.PlayerKey)~="function"
        or type(S.Transmit)~="function" or type(S.SendPlayerStateByPlayerKey)~="function"
        or type(S.RecordPlayerFlowByKey)~="function" then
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
    if a.exchangeConflict then V.reconcile(p) end
    if a.exchangeConflict then return false,C.text("IGUI_MewrenCasino_Local_0057") end
    if direction~="in" and direction~="out" then return false,C.text("IGUI_MewrenCasino_Local_0058") end
    m.mcCasinoTransfers=m.mcCasinoTransfers or {}
    if m.mcCasinoTransfers[ref] then return true,C.text("IGUI_MewrenCasino_Local_0059") end
    if direction=="in" and m.coins<n then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    if direction=="out" and a.r<n then return false,C.text("IGUI_MewrenCasino_Local_0061") end
    local delta=direction=="in" and n or -n
    if E.total(a)+delta>C.Config.maxBalance or m.coins-delta>C.Config.maxBalance then return false,C.text("IGUI_MewrenCasino_Local_0062") end
    m.mcCasinoTransfers=m.mcCasinoTransfers or {}
    if m.mcCasinoTransfers[ref] then return true,C.text("IGUI_MewrenCasino_Local_0059") end
    local row={sid=a.sid,marketKey=key,delta=delta,beforeMarket=m.coins,afterMarket=m.coins-delta,beforeCasino=a.r,afterCasino=a.r+delta,ref=ref}
    a.exchangeJournal=a.exchangeJournal or {};a.exchangeJournal[ref]=row
    m.coins=row.afterMarket;a.r=row.afterCasino
    m.mcCasinoTransfers[ref]=row;row.committed=true
    E.log(a,"exchange",delta,0,ref)
    -- Casino escrow is authoritative here; market balance and client view are updated together.
    local okRecord,errRecord=pcall(function()
        YeseMarketServer.RecordPlayerFlowByKey(key,direction=="in" and "out" or "in","casino_exchange","",1,n,{label=getText("IGUI_MewrenCasino_Local_0063"),peer=ref})
    end)
    if not okRecord then print("[MewrenCasino] market flow record failed: "..tostring(errRecord)) end
    local okSync,errSync=pcall(function()
        YeseMarketServer.Transmit(key)
        YeseMarketServer.SendPlayerStateByPlayerKey(key)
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
    local m,key
    if not reissue then
        m,key=V.market(p)
        if not m then return false,key end
        if m.coins<C.Config.cardPrice then return false,C.text("IGUI_MewrenCasino_Local_0060") end
    end
    local serial=E.uid("card")
    -- Production purchases are bound on issue; old blank cards can still be bound separately.
    local item=V.give(p,"KnoxGamble.RewardsCard",function(md)
        md.mcSerial=serial;md.mcOwner=a.sid;md.kgOwner=a.sid;md.kgOwnerName=p:getUsername()
    end)
    if not item then return false,C.text("IGUI_MewrenCasino_Local_0068") end
    E.db().cards=E.db().cards or {};E.db().cards[serial]=a.sid;a.member=true
    if not reissue then
        m.coins=m.coins-C.Config.cardPrice
        local okRecord,errRecord=pcall(function()
            YeseMarketServer.RecordPlayerFlowByKey(key,"out","casino_card","",1,C.Config.cardPrice,{label=getText("IGUI_MewrenCasino_Local_0069")})
        end)
        if not okRecord then print("[MewrenCasino] card flow record failed: "..tostring(errRecord)) end
        local okSync,errSync=pcall(function()
            YeseMarketServer.Transmit(key)
            YeseMarketServer.SendPlayerStateByPlayerKey(key)
        end)
        if not okSync then print("[MewrenCasino] card market sync error: "..tostring(errSync)) end
    end
    V.sync(p,item)
    return true,reissue and C.text("IGUI_MewrenCasino_Local_0070") or C.text("IGUI_MewrenCasino_Local_0119")
end
function V.ticketDB()
    local d=E.db();d.tickets=d.tickets or {};return d.tickets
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
    local a=E.account(p);local total,failed=0,false
    for _,item in ipairs(E.scan(p:getInventory(),function(i) return TK.kindOf(i:getFullType())~=nil end)) do
        local rec,id=V.ticket(p,item)
        if rec and rec.status=="scratched" and rec.prize>0 then
            -- Commit the durable paid state only after the physical ticket was removed.
            if V.remove(item,p) then
                rec.status="paid";rec.paidTo=a.sid;total=total+rec.prize;Quest.ticketChanged(p,id,rec)
            else failed=true end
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
    local redemption=E.uid("redeem")
    E.log(a,"ticket_prize",total,0,redemption)
    if total>0 then Banner.reward(p,{{currency="CasinoChips",amount=total}},"casino:ticket:"..a.sid..":"..redemption) end
    if failed then return false,C.text("IGUI_MewrenCasino_Local_0044") end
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
    for i=1,need do losers[i].rec.status="traded";V.remove(losers[i].item,p);Quest.ticketChanged(p,losers[i].id,losers[i].rec) end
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
function V.reconcile(p)
    local a=E.account(p);local m,marketKey=V.market(p);if not a or not m then return end
    a.exchangeJournal=a.exchangeJournal or {};m.mcCasinoTransfers=m.mcCasinoTransfers or {}
    -- A native save can capture one bucket before another. Complete only an exact known snapshot;
    -- later conflicting account activity is frozen for manual review rather than guessed away.
    local priorConflict=a.exchangeConflict
    local conflict=nil
    local refs={};for ref in pairs(a.exchangeJournal) do refs[ref]=true end
    for ref,row in pairs(m.mcCasinoTransfers) do if type(row)=="table" and row.sid==a.sid then refs[ref]=true end end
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
            print("[MewrenCasino] transfer journal conflict sid="..a.sid.." ref="..tostring(ref))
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
    if conflict then a.exchangeConflict=conflict
    elseif priorConflict and a.exchangeJournal[priorConflict] and m.mcCasinoTransfers[priorConflict] then
        a.exchangeConflict=nil
    end
end

function V.handshake(p)
    E.recover(p);V.reconcile(p);Quest.restore(p);local a=E.account(p);if not a then return end
    if a.pendingTickets then
        local waiting={}
        for _,kind in ipairs(a.pendingTickets) do if not V.issue(p,kind) then waiting[#waiting+1]=kind end end
        a.pendingTickets=#waiting>0 and waiting or nil
    end
    a.serviceNonce=a.serviceNonce or E.uid("service");E.push(p)
    C.emit(p,"Mewren_Casino","ServiceToken",{nonce=a.serviceNonce})
end
function V.call(p,cmd,args)
    local a=E.account(p);if not a then return false,C.text("IGUI_MewrenCasino_Local_0085") end
    args=args or {}
    if cmd=="state" then V.handshake(p);return true end
    if cmd~="reissueCard" and cmd~="registerCard" and not V.near(p,cmd,args) then return false,C.text("IGUI_MewrenCasino_Local_0086") end
    if args.nonce~=a.serviceNonce or not args.nonce then
        if a.lastService and args.nonce==a.lastService.nonce and cmd==a.lastService.command then return a.lastService.ok,a.lastService.message end
        return false,C.text("IGUI_MewrenCasino_Local_0087")
    end
    local ref=a.serviceNonce;a.serviceNonce=E.uid("service")
    local ok,message
    if cmd=="exchange" then ok,message=V.exchange(p,tonumber(args.amount),args.direction,ref)
    elseif cmd=="buyCard" then ok,message=V.card(p)
    elseif cmd=="bindCard" or cmd=="registerCard" then
        if args.itemId then ok,message=V.card(p,args.itemId) else ok,message=false,C.text("IGUI_MewrenCasino_Local_0065") end
    elseif cmd=="reissueCard" then if V.admin(p) then local target=args.username and E.player(tostring(args.username)) or p;if target then ok,message=V.card(target,nil,true);E.push(target) else ok,message=false,C.text("IGUI_MewrenCasino_Local_0088") end else ok,message=false,C.text("IGUI_MewrenCasino_Local_0089") end
    elseif cmd=="ticket" then ok,message=V.redeemPoints(p,args.kind)
    elseif cmd=="cashTickets" then ok,message=V.cashTickets(p)
    elseif cmd=="tradeLosers" then ok,message=V.tradeLosers(p)
    elseif cmd=="gift" then ok,message=V.gift(p,args.sku)
    else ok,message=false,C.text("IGUI_MewrenCasino_Local_0090") end
    a.lastService={nonce=ref,command=cmd,ok=ok,message=message}
    E.push(p);C.emit(p,"Mewren_Casino","ServiceToken",{nonce=a.serviceNonce})
    return ok,message
end
return V
