-- Append-only write-ahead record. Used in addition to GlobalModData so a sudden
-- world-save crash cannot silently reopen an externally paid Market claim.
MAC_Journal=MAC_Journal or {}
local J=MAC_Journal
local SEP=getFileSeparator and getFileSeparator() or "/"
-- B42 getFileWriter permits .log, not the old custom .journal extension.
local FILE="MewrenActivityCenter"..SEP.."claims.log"
local LEGACY="MewrenActivityCenter"..SEP.."claims.journal"
local entries={}
local byAccount={}
local initialized=false
local function id(account,kind,period,num)
    return tostring(account).."|"..tostring(kind).."|"..tostring(period).."|"..tostring(num)
end
local function index(row)
    local list=byAccount[row.account] or {}
    byAccount[row.account]=list
    list[id(row.account,row.kind,row.period,row.num)]=row
end
local function write(code,entry)
    local writer
    local ok,err=pcall(function()
        writer=getFileWriter(FILE,true,true)
        if not writer then error("journal writer unavailable") end
        writer:write(table.concat({code,entry.account,entry.kind,entry.period,tostring(entry.num),entry.day},"\t").."\n")
    end)
    if writer then
        local closeOk,closeErr=pcall(function() writer:close() end)
        if not closeOk then ok,err=false,closeErr end
    end
    if not ok then print("[MewrenActivity] JOURNAL WRITE ERROR: "..tostring(err)) end
    return ok
end
function J.init()
    if initialized then return end
    initialized=true
    local reader
    local ok,err=pcall(function()
        -- Read both ledgers without deleting or rewriting either. Completed
        -- legacy claims still prevent duplicates; all new writes use .log.
        local lines=0
        for _,file in ipairs({LEGACY,FILE}) do
        reader=getFileReader(file,false)
        if reader then
        while true do
            local line=reader:readLine()
            if not line then break end
            lines=lines+1
            if lines>1000000 then error("claim journal too long; must be archived by administrator") end
            local code,account,kind,period,num,day=line:match("^([BD])\t([^\t]+)\t([SA])\t([0-9]+)\t([0-9]+)\t([0-9]+)$")
            if code then
                local key=id(account,kind,period,num)
                local prior=entries[key]
                if not prior or prior.state~="D" then
                    entries[key]={account=account,kind=kind,period=period,num=tonumber(num),day=day,state=code}
                    index(entries[key])
                end
            else error("corrupt journal "..file.." line "..lines) end
        end
        reader:close();reader=nil
        end
        end
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then
        -- Fail CLOSED: do not issue a single claim when ledger cannot be read.
        J.broken=tostring(err)
        print("[MewrenActivity] CRITICAL JOURNAL READ ERROR: "..tostring(err))
    end
end
function J.state(account,kind,period,num)
    local found=entries[id(account,kind,period,num)]
    return found and found.state or nil
end
function J.begin(account,kind,period,num,day)
    J.init()
    if J.broken then return false,"journal_unavailable" end
    local key=id(account,kind,period,num)
    if entries[key] then return false,entries[key].state=="D" and "already_claimed" or "review_required" end
    local row={account=account,kind=kind,period=tostring(period),num=num,day=tostring(day),state="B"}
    if not write("B",row) then return false,"journal_unavailable" end
    entries[key]=row
    index(row)
    return true
end
function J.complete(account,kind,period,num,completedDay)
    J.init()
    if J.broken then return false end
    local key=id(account,kind,period,num)
    local row=entries[key]
    if not row then return false end
    if row.state=="D" then return true end
    if completedDay then row.day=tostring(completedDay) end
    if not write("D",row) then return false end
    row.state="D"
    return true
end
function J.reconcile(account,month,day,row)
    J.init()
    if J.broken then return end
    for _,claim in pairs(byAccount[account] or {}) do
        if claim.account==account then
            if claim.kind=="S" and claim.period==month then
                local key="sign:"..month..":"..tostring(claim.num)
                local token=row.month.claims[key] or {}
                row.month.claims[key]=token
                if claim.state=="D" then
                    token.status="done"
                    row.month.count=math.max(row.month.count or 0,claim.num)
                    if claim.day>(row.month.lastDay or "") then row.month.lastDay=claim.day end
                elseif token.status~="done" then
                    -- An interrupted old payout might already have reached the market.
                    token.status="review"
                end
            elseif claim.kind=="A" and claim.period==day then
                local key=tostring(claim.num)
                local token=row.day.claims[key] or {}
                row.day.claims[key]=token
                if claim.state=="D" then token.status="done"
                elseif token.status~="done" then token.status="review" end
            end
        end
    end
end
return J
