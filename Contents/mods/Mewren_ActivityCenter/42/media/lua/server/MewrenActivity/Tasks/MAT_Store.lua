require "MewrenActivity/Tasks/MAT_Config"
MAT_Store=MAT_Store or {}
local D=MAT_Store
local function path(id,day,slot)
    if not id:match("^[%w_]+$") or not day:match("^%d+$") then error("invalid state key") end
    return "MewrenActivityCenter/tasks/daily/state/"..id.."_"..day.."_"..slot..".json"
end
function D.load(id,day)
    local newest
    for slot=0,1 do
        local text=MAT_Config.read(path(id,day,slot),false)
        if text then
            -- Any damaged existing slot blocks settlement. Never roll back to an
            -- earlier 'unpaid' slot after a possibly successful external payment.
            local row=MAT_JSON.decode(text)
            if row.account~=id or row.day~=day or type(row.seq)~="number" or row.seq<1 or row.seq%2~=slot
                or type(row.tasks)~="table" or (#row.tasks~=5 and #row.tasks~=7) or type(row.claims)~="number"
                or row.claims<0 or row.claims>3 or type(row.rules)~="table" then error("invalid task state "..id) end
            if (row.rules.maxRewardClaims~=2 and row.rules.maxRewardClaims~=3) or not row.rules.reward or row.rules.reward.amount~=50 then error("invalid settlement rules") end
            local ids,claimed={},0
            for _,task in ipairs(row.tasks) do
                local d=task.definition;local o=d and d.objective
                if not d or type(d.id)~="string" or ids[d.id] or type(d.body)~="string" or type(d.title)~="string"
                    or not o or type(o.target)~="number" or o.target<1
                    or type(task.claimed)~="boolean" or type(task.progress)~="number" or task.progress<0
                    or task.progress~=math.floor(task.progress) or task.progress>o.target then error("invalid saved task") end
                ids[d.id]=true;if task.claimed then claimed=claimed+1 end
            end
            if claimed~=row.claims then error("invalid saved quota") end
            if row.pending and (type(row.pending)~="table" or not ids[row.pending.task]
                or (row.pending.kind~="CLAIM" and row.pending.kind~="SUBMIT")) then error("invalid pending settlement") end
            if not newest or row.seq>newest.seq then newest=row end
        end
    end
    return newest
end
function D.save(row)
    if row.broken then error("task state locked") end
    row.seq=(row.seq or 0)+1
    local ok,err=pcall(MAT_Config.write,path(row.account,row.day,row.seq%2),MAT_JSON.encode(row))
    if not ok then row.broken=true;error(err) end
end
return D
