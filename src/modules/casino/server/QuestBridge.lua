-- Optional bridge: existing casino business stays usable without Activity Center.
-- Only quest receipts live here; no alternate wallet, task graph or client completion command.
-- Rev 3.4: B42.23.0 ModStorage A/B dual-slot with collision-free hex-escaped namespace,
-- dual-slot initialization on creation/migration, persistent book.recoveryLock across restarts,
-- post-migration missing-slot detection, and rollback-safe lookup.
if isClient() then return end
local C=require "MewrenCasino/Config"
local Q={};C.Quest=Q
local books,reported={},{}
local Main,Actions,F,JSON,Identity
local proof
local MAX_FILE_SIZE=4194304
local LEGACY_DIR="MewrenActivityCenter/tasks/casino/"

local function warn(key,err)
    if reported[key] then return end;reported[key]=true
    print("[MewrenCasino/Quest] "..key..": "..tostring(err))
end
local function copy(v) return JSON.decode(JSON.encode(v)) end

local Paths = require "Core/WH_StoragePaths"
local function worldNamespace()
    return Paths.legacyNamespace(false)
end
local function msSlotPath(storageKey,slot)
    return "casino/quest_"..tostring(storageKey).."_"..tostring(slot)..".json"
end
local function msMarkerPath(storageKey)
    return "casino/quest_"..tostring(storageKey)..".migrated"
end
local function legacyMsSlotPath(storageKey,slot)
    local ns = worldNamespace()
    if not ns then return nil end
    return "worlds/"..ns.."/handbook/casino/"..tostring(storageKey).."_"..tostring(slot)..".json"
end
local function legacyMsMarkerPath(storageKey)
    local ns = worldNamespace()
    if not ns then return nil end
    return "worlds/"..ns.."/handbook/casino/"..tostring(storageKey)..".migrated"
end
local function openStorage()
    if type(getModStorage)~="function" then return nil,"modstorage_unavailable" end
    local ok,storage=pcall(getModStorage)
    if not ok or not storage then return nil,"modstorage_unavailable" end
    return storage,nil
end
local function msExists(storage,path)
    local ok,res=pcall(function() return storage:exists(path) end)
    if not ok then return nil,"storage_io_error" end
    return res==true,nil
end
local function msRead(storage,path)
    local ex,exErr=msExists(storage,path)
    if exErr then return nil,"io_error" end
    if not ex then return nil,"missing" end
    local reader
    local ok,text=pcall(function()
        reader=storage:reader(path)
        if not reader then error("reader_nil") end
        local lines,size={},0
        while true do
            local line=reader:readLine()
            if line==nil then break end
            size=size+#line+1
            if size>MAX_FILE_SIZE then error("file_too_large") end
            lines[#lines+1]=line
        end
        return table.concat(lines,"\n")
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then return nil,"io_error" end
    if type(text)~="string" or #text==0 then return nil,"empty" end
    return text,nil
end
local function msWriteVerified(storage,path,payload)
    if #payload+1>MAX_FILE_SIZE then return false,"file_too_large" end
    local writer
    local ok,err=pcall(function()
        writer=storage:writer(path)
        if not writer then error("writer_unavailable") end
        writer:write(payload)
        writer:close()
        writer=nil
    end)
    if writer then pcall(function() writer:close() end) end
    if not ok then return false,"storage_io_error" end
    local verify,vErr=msRead(storage,path)
    if vErr or verify~=payload then return false,"verify_failed" end
    return true,nil
end

local function save(book,markMigrated)
    assert(not book.broken,"quest receipt storage locked")
    local storage,sErr=openStorage()
    if not storage then book.broken=true;error(sErr) end
    local prevSeq=book.seq
    book.seq=prevSeq+1
    local encoded=JSON.encode(book)
    local path=msSlotPath(book.storageKey or book.sid,book.seq%2)
    local ok,err=msWriteVerified(storage,path,encoded)
    if not ok then
        book.seq=prevSeq
        book.broken=true
        error(err)
    end
    if markMigrated then
        -- Establish partner slot AND .migrated marker before allowing normal quest receipt use.
        book.seq=book.seq+1
        local encoded2=JSON.encode(book)
        local path2=msSlotPath(book.storageKey or book.sid,book.seq%2)
        local ok2,err2=msWriteVerified(storage,path2,encoded2)
        if not ok2 then
            book.seq=book.seq-1
            book.broken=true
            error(err2 or "migration_partner_write_failed")
        end
        local mOk,mErr=msWriteVerified(storage,msMarkerPath(book.storageKey or book.sid),"1")
        if not mOk then
            book.broken=true
            error(mErr or "migration_marker_write_failed")
        end
    end
end

local function readBookSlots(readFn,pathFn,sid,identity)
    local newest=nil
    local missingCount,ioErrCount,damageCount=0,0,0
    for slot=0,1 do
        local raw,rState=readFn(pathFn(slot))
        if rState=="missing" then
            missingCount=missingCount+1
        elseif rState=="io_error" then
            ioErrCount=ioErrCount+1;damageCount=damageCount+1
        elseif rState=="empty" then
            damageCount=damageCount+1
        elseif raw then
            local ok,row=pcall(JSON.decode,raw)
            local valid=ok and type(row)=="table" and row.schemaVersion==1 and row.sid==sid
                and (not row.taskAccount or row.taskAccount==identity)
                and type(row.seq)=="number" and row.seq%2==slot
                and type(row.grants)=="table" and type(row.events)=="table"
            if valid then
                if not newest or row.seq>newest.seq then newest=row end
            else
                damageCount=damageCount+1
            end
        else
            damageCount=damageCount+1
        end
    end
    local err=nil
    if not newest and missingCount<2 then
        err=ioErrCount>0 and "quest_storage_io_error" or "invalid_casino_quest_receipts"
    end
    return newest,missingCount,(missingCount==2),(newest~=nil and damageCount>0),err
end

local function legacyRead(path)
    local ok,raw=pcall(F.read,path,MAX_FILE_SIZE)
    if not ok then return nil,"io_error" end
    if raw==nil then return nil,"missing" end
    if #raw==0 then return nil,"empty" end
    return raw,nil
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

    local storage,sErr=openStorage()
    if not storage then books[sid]=false;error(sErr) end
    local marker=msMarkerPath(storageKey)
    local migrated,mErr=msExists(storage,marker)
    if mErr then books[sid]=false;error(mErr) end

    local newest,missingCount,allMissing,hadDamage,rErr=readBookSlots(
        function(path) return msRead(storage,path) end,
        function(slot) return msSlotPath(storageKey,slot) end,
        sid,identity
    )

    if newest then
        newest.storageKey=storageKey;newest.taskAccount=identity
        local missingEstablished=(migrated==true and missingCount>0)
        if not migrated then
            -- Complete unfinished initial creation/migration before caching usable book; retryable on next access.
            if missingCount>0 then
                newest.seq=newest.seq+1
                local pOk,pErr=msWriteVerified(storage,msSlotPath(storageKey,newest.seq%2),JSON.encode(newest))
                if not pOk then
                    newest.seq=newest.seq-1
                    error(pErr or "migration_incomplete")
                end
            end
            local mOk,mErr=msWriteVerified(storage,marker,"1")
            if not mOk then
                error(mErr or "migration_marker_write_failed")
            end
        end
        if hadDamage or missingEstablished then
            -- Persist recoveryLock inside the book JSON so it survives future saves & server restarts!
            newest.recoveryLock=true
            local lOk,lErr=pcall(save,newest)
            if not lOk then error(lErr) end
        end
        books[sid]=newest;return newest
    end

    if migrated or not allMissing then
        books[sid]=false;error(rErr or "invalid_casino_quest_receipts")
    end

    -- First check pre-normalization ModStorage (worlds/<ns>/handbook/casino/...) BEFORE legacy Lua.
    local oldMsMarker = legacyMsMarkerPath(storageKey)
    if oldMsMarker then
    local oldMsMigrated,oldMsMErr=msExists(storage,oldMsMarker)
    if oldMsMErr then books[sid]=false;error(oldMsMErr) end
    local oldBook,oldMissingCount,oldAllMissing,oldDamage,oldErr=readBookSlots(
        function(path) return msRead(storage,path) end,
        function(slot) return legacyMsSlotPath(storageKey,slot) end,
        sid,identity
    )
    if oldBook then
        oldBook.storageKey=storageKey;oldBook.taskAccount=identity
        if oldDamage or (oldMsMigrated==true and oldMissingCount>0) then
            oldBook.recoveryLock=true
        end
        local mOk,mErr=pcall(save,oldBook,true)
        if not mOk then books[sid]=false;error(mErr) end
        books[sid]=oldBook;return oldBook
    end
    if oldMsMigrated or not oldAllMissing then
        books[sid]=false;error(oldErr or "invalid_casino_quest_receipts")
    end

    end

    -- Fallback: one-time lazy read from legacy MewrenActivityCenter/tasks/casino/
    local legBook,legMissingCount,legMissing,legDamage,legErr=readBookSlots(
        legacyRead,
        function(slot) return LEGACY_DIR..storageKey.."_"..slot..".json" end,
        sid,identity
    )
    if not legBook and not legMissing then
        books[sid]=false;error(legErr or "invalid_casino_quest_receipts")
    end

    if legBook then
        legBook.storageKey=storageKey;legBook.taskAccount=identity
        if legDamage or (legBook.recoveryLock==true) then
            legBook.recoveryLock=true
        end
        local sOk,saveErr=pcall(save,legBook,true)
        if not sOk then
            -- Leave books[sid] uncached so next access reuses any valid ModStorage slot to finish migration.
            error(saveErr)
        end
        books[sid]=legBook;return legBook
    end

    -- Brand-new casino quest ledger
    local fresh={schemaVersion=1,sid=sid,seq=0,grants={},events={},storageKey=storageKey,taskAccount=identity}
    local sOk,saveErr=pcall(save,fresh,true)
    if not sOk then error(saveErr) end
    books[sid]=fresh;return fresh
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
    a.questGrants[key]=true;if C.Accounts.markAccountDirty then C.Accounts.markAccountDirty(a) end;return true
end
local function lookup(p,key)
    local okB,book=pcall(bookFor,p)
    if not okB or not book then return "review" end
    local g=book.grants[key]
    if not g then
        -- Rev 3.4 persistent rollback guard: survives saves & server restarts until explicitly audited!
        if book.recoveryLock then
            local a=C.Accounts.account(p)
            if a and a.questGrants and a.questGrants[key] then
                return "done",{grantKey=key,ownerId=book.sid}
            end
            return "review"
        end
        return "unpaid"
    end
    if g.kind=="bonus" then
        if g.status=="done" then
            if not reconcileBonus(p,key,g) then return "review" end
            return "done",receipt(key,g)
        end
        local a=C.Accounts.account(p)
        if (a.questGrants and a.questGrants[key]) or a.b==g.after then
            a.questGrants=a.questGrants or {};a.questGrants[key]=true;if C.Accounts.markAccountDirty then C.Accounts.markAccountDirty(a) end;g.status="done";save(book)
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
function Q.clearRecoveryLock(p,reference)
    assert(type(reference)=="string" and #reference>=3 and #reference<=240,"audit reference required")
    local book=assert(bookFor(p),"quest book unavailable")
    local prev=book.recoveryLock
    book.recoveryLock=nil
    local ok,err=pcall(save,book)
    if not ok then
        book.recoveryLock=prev
        book.broken=nil
        error(err)
    end
    print("[MewrenCasino/Quest] clearRecoveryLock "..tostring(book.sid).." ref="..reference)
    return true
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
        local native=C.Services.ticketDB();local rank={issued=1,scratched=2,paying=2.5,paid=3,traded=3}
        for key,g in pairs(book.grants) do
            if g.kind=="bonus" and g.status=="done" then
                assert(reconcileBonus(p,key,g),"bonus reconciliation requires review: "..key)
            elseif g.kind=="ticket" and g.status=="done" then
                local current=native[g.ticketId]
                if not current or (rank[current.status] or 0)<(rank[g.record.status] or 0) then native[g.ticketId]=copy(g.record);if C.Accounts.markMetaDirty then C.Accounts.markMetaDirty() end end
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
function Q._resetForTests()
    books={}
    reported={}
end
-- P0-4: Removed 5-second OnTick polling loop (Services.handshake & Services.ticket already call Q.restore(p)).
if Events and Events.OnServerStarted then Events.OnServerStarted.Add(function() pcall(Q.install) end) end
if Events and Events.OnGameStart then Events.OnGameStart.Add(function() pcall(Q.install) end) end
pcall(Q.install)
return Q
