-- Optional bridge: existing casino business stays usable without Activity Center.
-- Only quest receipts live here; no alternate wallet, task graph or client completion command.
if isClient() then return end
local C=require "MewrenCasino/Config"
local Q={};C.Quest=Q
local books,reported={},{}
local Main,Actions,F,JSON,Identity
local proof
local function warn(key,err)
    if reported[key] then return end;reported[key]=true
    print("[MewrenCasino/Quest] "..key..": "..tostring(err))
end
local function copy(v) return JSON.decode(JSON.encode(v)) end
local function save(book)
    assert(not book.broken,"quest receipt storage locked")
    book.seq=book.seq+1
    local ok,err=pcall(F.write,"MewrenActivityCenter/tasks/casino/"..(book.storageKey or book.sid).."_"..(book.seq%2)..".json",JSON.encode(book),4194304)
    if not ok then book.broken=true;error(err) end
end
local function bookFor(p)
    if not Q.install() then return nil end
    local E=C.Accounts;local sid=E and E.id(p);local identity=Identity.identity(p)
    if not sid or not identity then return nil end
    local localTest=not C.usesSteamIdentity() and not Identity.useSteamID()
    if not localTest and sid~=identity then return nil end
    local storageKey=localTest and Identity.testIdentity(sid) or sid
    if not storageKey or not storageKey:match("^[%w_]+$") then return nil end
    if books[sid]==false then error("quest receipt storage unavailable") end
    if books[sid] then assert(not books[sid].broken,"quest receipt storage locked");return books[sid] end
    local newest
    local ok,err=pcall(function()
        for slot=0,1 do
            local raw=F.read("MewrenActivityCenter/tasks/casino/"..storageKey.."_"..slot..".json",4194304)
            if raw then
                local row=JSON.decode(raw)
                assert(row.schemaVersion==1 and row.sid==sid and (not row.taskAccount or row.taskAccount==identity) and type(row.seq)=="number" and row.seq%2==slot
                    and type(row.grants)=="table" and type(row.events)=="table","invalid casino quest receipts")
                if not newest or row.seq>newest.seq then newest=row end
            end
        end
    end)
    if not ok then books[sid]=false;error(err) end
    newest=newest or {schemaVersion=1,sid=sid,seq=0,grants={},events={}}
    newest.storageKey=storageKey;newest.taskAccount=identity
    books[sid]=newest;return newest
end
local function receipt(key,g)
    return {grantKey=key,ticketId=g.ticketId,ownerId=g.owner,amount=g.amount}
end
local function findTicket(p,id)
    local items=C.Accounts.scan(p:getInventory(),function(item)
        local md=item:getModData();return md.mcTicket==id or md.kgTicket==id
    end)
    return items[1]
end
local function reconcileBonus(p,key,g)
    local a=C.Accounts.account(p);a.questGrants=a.questGrants or {}
    if a.questGrants[key] then return true end
    -- Native ModData and the external task ledger can be saved at different times.
    -- Reconcile only exact known snapshots; never guess after conflicting activity.
    if a.b==g.before then a.b=g.after
    elseif a.b~=g.after then return false end
    a.questGrants[key]=true;return true
end
local function lookup(p,key)
    local book=bookFor(p);if not book then return "review" end
    local g=book.grants[key];if not g then return "unpaid" end
    if g.kind=="bonus" then
        if g.status=="done" then
            if not reconcileBonus(p,key,g) then return "review" end
            return "done",receipt(key,g)
        end
        local a=C.Accounts.account(p)
        if (a.questGrants and a.questGrants[key]) or a.b==g.after then
            a.questGrants=a.questGrants or {};a.questGrants[key]=true;g.status="done";save(book)
            return "done",receipt(key,g)
        end
        return a.b==g.before and "unpaid" or "review"
    end
    if g.kind=="ticket" then
        if g.status=="done" then return "done",receipt(key,g) end
        local native=C.Services.ticketDB()[g.ticketId]
        if native and native.grantKey==key and findTicket(p,g.ticketId) then
            g.record=copy(native);g.status="done";save(book);return "done",receipt(key,g)
        end
        if not native and not findTicket(p,g.ticketId) then return "unpaid" end
    end
    return "review"
end
local function bonus(p,key,reward)
    local status,r=lookup(p,key);if status=="done" then return true,r end
    if status~="unpaid" then return false end
    local E=C.Accounts;local a=E.account(p);local book=bookFor(p)
    if not E.integer(reward.amount,1,10000000) or E.total(a)+reward.amount>C.Config.maxBalance then return false end
    local g=book.grants[key]
    if not g then
        g={kind="bonus",owner=book.sid,amount=reward.amount,before=a.b,after=a.b+reward.amount,status="prepared"}
        book.grants[key]=g;save(book)
    end
    if g.amount~=reward.amount or not reconcileBonus(p,key,g) then return false end
    g.status="done";save(book);E.log(a,"task_bonus",0,g.amount,key);pcall(E.push,p)
    return true,receipt(key,g)
end
local function ticket(p,key,reward)
    local status,r=lookup(p,key);if status=="done" then return true,r end
    if status~="unpaid" or reward.amount~=1 or KnoxGamble.Tickets.enabled==false then return false end
    local ticketType=reward.ticketType or "lucky"
    if not KnoxGamble.Tickets.INFO[ticketType] then return false end
    local book=bookFor(p);local g=book.grants[key]
    if not g then
        local result=KnoxGamble.Tickets.newTicket(ticketType,function(n)return ZombRand(n)+1 end)
        g={kind="ticket",owner=book.sid,amount=1,ticketId=C.Accounts.uid("quest_ticket"),
            record={kind=ticketType,grid=result.grid,prize=result.prize,top=KnoxGamble.Tickets.topPrize(ticketType),
                status="issued",questOwner=book.sid,grantKey=key},status="prepared"}
        book.grants[key]=g;save(book)
    end
    -- Reuse the persisted ticket's type on retries, even if configuration changed.
    local item=C.Services.issue(p,g.record.kind,{ticketId=g.ticketId,record=g.record,owner=g.owner,grantKey=key})
    if not item then return false end
    g.status="done";save(book);return true,receipt(key,g)
end
function Q.install()
    if Main then return true end
    local m=MML_Server
    if not m or not m.captureEvent or not m.registerRewardProvider then return false end
    local ok,a,f,j,i=pcall(function()
        return require("MewrenActivity/MAC_ActionCore"),require("MewrenActivity/Mainline/MML_Config"),
            require("MewrenActivity/MAC_JSON"),require("MewrenActivity/Tasks/MAT_Core")
    end)
    if not ok then return false end
    Actions,F,JSON,Identity=a,f,j,i;Main=m
    Actions.registerEventSource("casino",{"CASINO_EXCHANGE_SETTLED","CASINO_ROUND_SETTLED","CASINO_TICKET_SCRATCHED"},function(p,event)
        return proof~=nil and proof.player==p and proof.event==event and proof.sid==C.Accounts.id(p)
            and proof.book.events[event.receiptId]==event and not proof.book.broken
    end)
    Main.registerRewardProvider("casino_bonus",{grant=bonus,lookup=lookup})
    Main.registerRewardProvider("casino_ticket",{grant=ticket,lookup=lookup})
    return true
end
local function flush(p,book)
    if not Main.canConsumeEvents(p) then return end
    local keys={};for key,e in pairs(book.events) do if not e.sent then keys[#keys+1]=key end end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local e=book.events[key];save(book)
        proof={player=p,event=e,sid=book.sid,book=book}
        local ok,accepted=pcall(Actions.publishEvent,"casino",p,e);proof=nil
        if ok and accepted then e.sent=true;save(book) else break end
    end
    if #keys>0 then Main.syncNPC(p) end
end
function Q.record(p,kind,data,amount,businessId)
    local ok,err=pcall(function()
        if not Q.install() then return end
        local targets=Main.captureEvent(p,kind,"casino");if #targets==0 then return end
        local book=bookFor(p);assert(book,"casino/task identity mismatch")
        for _,target in ipairs(targets) do
            local id=kind..":"..businessId..":"..target.taskId
            assert(#id<=128,"quest receipt id too long")
            if not book.events[id] then
                local payload=copy(data);payload.taskId=target.taskId
                book.events[id]={receiptId=id,type=kind,occurredAt=getTimestamp(),committed=true,amount=amount,data=payload}
            end
        end
        save(book);flush(p,book)
    end)
    if not ok then warn("record:"..kind,err) end
    return ok
end
function Q.ticketChanged(p,id,rec)
    if not rec.grantKey then return end
    local ok,err=pcall(function()
        local book=bookFor(p);local g=book and book.grants[rec.grantKey]
        assert(g and g.ticketId==id and rec.questOwner==book.sid,"unknown task ticket")
        g.record=copy(rec);save(book)
    end)
    if not ok then warn("ticket:"..id,err) end
end
function Q.restore(p)
    local ok,err=pcall(function()
        local book=bookFor(p);if not book then return end
        local native=C.Services.ticketDB();local rank={issued=1,scratched=2,paid=3,traded=3}
        for key,g in pairs(book.grants) do
            if g.kind=="bonus" and g.status=="done" then
                assert(reconcileBonus(p,key,g),"bonus reconciliation requires review: "..key)
            elseif g.kind=="ticket" and g.status=="done" then
                local current=native[g.ticketId]
                if not current or (rank[current.status] or 0)<(rank[g.record.status] or 0) then native[g.ticketId]=copy(g.record) end
            end
        end
        flush(p,book)
    end)
    if not ok then warn("restore:"..tostring(p and p:getUsername()),err) end
    return ok
end
function Q.atTable(p)
    if p:isDead() then return false end
    local n=MewrenNPC and MewrenNPC.Server
    if not n or not n.db then return false end
    local nearCounter=false
    for _,d in pairs(n.db.entries) do
        local pos=d.position
        if d.storyKey=="wh4_mia" and pos and math.floor(p:getZ())==pos.z
            and (p:getX()-pos.x)^2+(p:getY()-pos.y)^2<=1600 then nearCounter=true end
    end
    if not nearCounter then return false end
    local cell=getCell();if not cell then return false end
    local x,y,z=math.floor(p:getX()),math.floor(p:getY()),math.floor(p:getZ())
    for dx=-2,2 do for dy=-2,2 do
        local square=cell:getGridSquare(x+dx,y+dy,z)
        if square then
            local objects=square:getObjects()
            for i=0,objects:size()-1 do
                local object=objects:get(i);local sprite=object:getSprite();local name=sprite and sprite:getName()
                local index=name and tonumber(name:match("^knoxgamble_casino_01_(%d+)$"))
                if index and (index<=7 or (index>=16 and index<=39) or (index>=48 and index<=71)) then return true end
            end
        end
    end end
    return false
end
local nextTick=0
Events.OnTick.Add(function()
    local now=getTimestampMs();if now<nextTick then return end;nextTick=now+5000
    if not Q.install() then return end
    if isServer() then
        local players=getOnlinePlayers();for i=0,players:size()-1 do Q.restore(players:get(i)) end
    elseif getSpecificPlayer then local p=getSpecificPlayer(0);if p then Q.restore(p) end end
end)
return Q
