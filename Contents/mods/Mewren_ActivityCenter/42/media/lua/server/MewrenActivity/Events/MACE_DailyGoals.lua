local D={}
function D.day(now,offset) return tostring(math.floor((now+offset*60)/86400)) end
local function validSpecialType(value)
    return type(value)=="string" and value~="" and #value<=80
        and value:match("^[%w_.%-]+$")~=nil
end
local function validateSpecialFilter(r,path,check)
    local forms=(r.specialType~=nil and 1 or 0)+(r.specialTypes~=nil and 1 or 0)
    check(forms==1,path,"exactly one of specialType/specialTypes required")
    if r.specialType~=nil then
        check(validSpecialType(r.specialType),path..".specialType","invalid special type")
    else
        check(type(r.specialTypes)=="table" and #r.specialTypes>=1 and #r.specialTypes<=16,
            path..".specialTypes","1..16 special types required")
        local seen={}
        for i,value in ipairs(r.specialTypes) do
            check(validSpecialType(value) and not seen[value],path..".specialTypes["..i.."]",
                "invalid or duplicate special type")
            seen[value]=true
        end
    end
end
local function isRequestedSpecial(r,specialType)
    if r.type=="KILL_BOSS_ZOMBIE" then return specialType=="BossZombie" end
    if r.type~="KILL_SPECIAL_ZOMBIE" or not specialType then return false end
    if r.specialType~=nil then return specialType==r.specialType end
    for _,value in ipairs(r.specialTypes or {}) do if value==specialType then return true end end
    return false
end
function D.validate(goal,path,check,C,B)
    check(C.integer(goal.utcOffsetMinutes,-720,840),path..".utcOffsetMinutes","explicit UTC offset required")
    check(type(goal.requirements)=="table" and #goal.requirements>=1 and #goal.requirements<=8,
        path..".requirements","1..8 daily requirements required")
    local ids={}
    for i,r in ipairs(goal.requirements) do
        local rp=path..".requirements["..i.."]"
        check(type(r)=="table" and C.validId(r.id) and not ids[r.id],rp,"unique requirement ID required")
        ids[r.id]=true
        check(type(r.label)=="string" and #r.label>0 and #r.label<=120,rp..".label","label required")
        check(r.type=="KILL_ZOMBIE" or r.type=="KILL_BOSS_ZOMBIE"
            or r.type=="KILL_SPECIAL_ZOMBIE" or r.type=="PRIZE_WHEEL_SPIN",
            rp..".type","unsupported daily requirement")
        check(C.integer(r.amount,1,10000000),rp..".amount","positive integer required")
        check(r.excludeBoss==nil or type(r.excludeBoss)=="boolean",rp..".excludeBoss","boolean required")
        check(r.excludeSpecial==nil or type(r.excludeSpecial)=="boolean",rp..".excludeSpecial","boolean required")
        if r.type=="KILL_SPECIAL_ZOMBIE" then validateSpecialFilter(r,rp,check) end
    end
end
function D.add(row,goal,account,kind,specialType,now,amount)
    row.dailyPlayers=row.dailyPlayers or {}
    local days=row.dailyPlayers[account] or {};row.dailyPlayers[account]=days
    local day=D.day(now,goal.utcOffsetMinutes)
    local today=days[day] or {counts={}};days[day]=today
    if today.done then return false end
    local changed=false
    for _,r in ipairs(goal.requirements) do
        local ordinary=r.type=="KILL_ZOMBIE" and not (r.excludeSpecial and specialType~=nil)
            and not (r.excludeBoss and specialType=="BossZombie")
        local matches=kind=="KILL" and (ordinary or isRequestedSpecial(r,specialType)) or r.type==kind
        if matches then
            today.counts[r.id]=math.min(r.amount,(today.counts[r.id] or 0)+amount);changed=true
        end
    end
    if not changed then return false end
    for _,r in ipairs(goal.requirements) do
        if (today.counts[r.id] or 0)<r.amount then return true end
    end
    today.done=true
    row.players[account]=math.min(goal.personalTarget,(row.players[account] or 0)+1)
    row.global=(row.global or 0)+1
    return true
end
function D.today(row,goal,account,now)
    local days=row and row.dailyPlayers and row.dailyPlayers[account]
    local today=days and days[D.day(now,goal.utcOffsetMinutes)]
    return today and today.counts or {}
end
return D
