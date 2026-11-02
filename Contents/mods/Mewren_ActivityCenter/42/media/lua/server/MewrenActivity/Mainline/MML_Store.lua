if isClient and isClient() then return end
local C=require "MewrenActivity/Mainline/MML_Core"
local F=require "MewrenActivity/Mainline/MML_Config"
local JSON=require "MewrenActivity/MAC_JSON"
local D={}
local function path(account,slot)
    assert(type(account)=="string" and account:match("^[%w_]+$"),"invalid account")
    return F.base.."state/"..account.."_"..slot..".json"
end
function D.validate(row,account,slot)
    assert(row.schemaVersion==1 and row.account==account and C.integer(row.seq,1,2147483647)
        and row.seq%2==slot and type(row.started)=="boolean","invalid permanent state")
    for _,key in ipairs({"tasks","chapters","branches","receipts","read","unread"}) do assert(type(row[key])=="table","invalid state "..key) end
    for id,task in pairs(row.tasks) do
        assert(C.id(id) and task.definition and task.definition.id==id and type(task.progress)=="table"
            and type(task.acceptedAt)=="number" and type(task.reward)=="table","invalid saved task")
        require("MewrenActivity/Mainline/MML_Objectives").validate(task.definition.objective,id)
        C.leaves(task.definition.objective,function(c)
            local value=task.progress[c.key]
            assert(value==nil or C.integer(value,0,c.amount or 1),"invalid saved objective progress")
        end)
        assert(task.reward.status=="unclaimed" or task.reward.status=="done" or task.reward.status=="pending" or task.reward.status=="review","invalid reward status")
        if task.completedAt then assert(C.satisfied(task.definition.objective,task.progress),"incomplete saved task") end
    end
    for _,name in ipairs({"chapters","branches"}) do
        for id,value in pairs(row[name]) do assert(C.id(id) and type(value.definition)=="table" and value.definition.id==id,"invalid graph snapshot") end
    end
    return row
end
function D.load(account)
    local newest
    for slot=0,1 do
        local value=F.read(path(account,slot),16777216)
        if value then
            -- A damaged slot could contain a paid reward. Do not silently reopen it.
            local row=D.validate(JSON.decode(value),account,slot)
            if not newest or row.seq>newest.seq then newest=row end
        end
    end
    return newest
end
function D.save(row)
    assert(not row.broken,"permanent state locked")
    row.seq=row.seq+1
    local ok,err=pcall(function()
        local data=JSON.encode(row);assert(#data<=16777216,"permanent state exceeds 16 MiB")
        F.write(path(row.account,row.seq%2),data,16777216)
    end)
    if not ok then row.broken=true;error(err) end
end
-- Preserve validated content across a restart, including the revision needed by
-- archived tasks. Never execute unvalidated edited files as a recovery fallback.
-- A published archive is immutable. Check both directions, including removals.
function D.archiveStatus(id,files)
    local raw=F.read(F.base.."state/config_"..id..".json",16777216)
    if not raw then return "new" end
    local previous=JSON.decode(raw)
    assert(previous.schemaVersion==1 and previous.releaseId==id
        and type(previous.files)=="table","invalid prior release archive")
    for path,value in pairs(previous.files) do if files[path]~=value then return "different" end end
    for path,value in pairs(files) do if previous.files[path]~=value then return "different" end end
    return "same"
end
function D.saveConfig(cfg,files)
    local status=D.archiveStatus(cfg.releaseId,files)
    assert(status~="different","releaseId already used for different content")
    local archivePath=F.base.."state/config_"..cfg.releaseId..".json"
    local data=JSON.encode({schemaVersion=1,releaseId=cfg.releaseId,files=files})
    assert(#data<=16777216,"configuration archive too large")
    if status=="new" then F.write(archivePath,data,16777216) end
    F.write(F.base.."state/current.json",JSON.encode({releaseId=cfg.releaseId}))
end
function D.loadConfig()
    local value=F.read(F.base.."state/current.json")
    if not value then return nil end
    local pointer=JSON.decode(value);assert(C.id(pointer.releaseId),"invalid release pointer")
    local archive=F.read(F.base.."state/config_"..pointer.releaseId..".json",16777216)
    assert(archive,"missing saved configuration")
    local saved=JSON.decode(archive)
    assert(saved.schemaVersion==1 and saved.releaseId==pointer.releaseId and type(saved.files)=="table","invalid configuration archive")
    local config=F.parse(saved.files)
    assert(config,"missing saved root configuration")
    -- Legacy archives use the external ID. Auto-revisions use its fingerprint.
    assert(pointer.releaseId==config.releaseId or
        pointer.releaseId==F.revisionId(config.releaseId,saved.files),"invalid revision pointer")
    config.releaseId=pointer.releaseId
    return config,saved.files
end
return D
