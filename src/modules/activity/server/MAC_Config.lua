require "MewrenActivity/MAC_JSON"
MAC_Config = MAC_Config or {}
local C = MAC_Config
local sep = getFileSeparator and getFileSeparator() or "/"
local dir = "MewrenActivityCenter" .. sep
local bundled = "media" .. sep .. "MewrenActivity" .. sep
local names = {"config.json", "sign_in.json", "activity.json"}
local valid = nil
local errorLast = nil

local function fail(msg) error("[MewrenActivity] invalid JSON config: " .. tostring(msg), 0) end
local function check(value, reason) if not value then fail(reason) end end
local function int(value, low, high)
    return type(value)=="number" and value==math.floor(value) and value>=low and value<=high
end
local function str(s, limit)
    return type(s)=="string" and #s>0 and #s<=limit and not s:find("[%c]")
end
local WH_Storage = require "Core/WH_Storage"
local function canonPath(file) return "activity/" .. tostring(file) end
local function read(file, internal)
    if not internal and C.snapshot then return C.snapshot[file] or nil end
    local reader
    local ok, result=pcall(function()
        if internal then
            reader=getModFileReader("Mewren_ActivityCenter", bundled..file, false)
        else
            local srcTag
            reader, srcTag = WH_Storage.openTextReader(canonPath(file), { dir..file })
            if srcTag ~= "modstorage" and srcTag ~= "legacy_lua" and srcTag ~= "missing" then
                error("cannot open "..canonPath(file)..": "..tostring(srcTag))
            end
        end
        if not reader then return nil end
        local data, size={},0
        while true do
            local line=reader:readLine()
            if line==nil then break end
            size=size+#line+1
            if size>100000 then error("too long "..file) end
            data[#data+1]=line
        end
        return table.concat(data,"\n")
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then error(result) end
    return result
end
local function seed(file)
    local existing = read(file, false)
    if existing ~= nil then
        -- If loaded from legacy Lua on first boot, mirror once into flat ModStorage activity/<file>.
        local rawMs, rErr = WH_Storage.readText(canonPath(file))
        if rErr == "missing" then
            local okM, mErr = WH_Storage.writeText(canonPath(file), existing)
            if not okM then error("cannot migrate "..canonPath(file)..": "..tostring(mErr)) end
        elseif rErr ~= nil then
            error("cannot verify "..canonPath(file)..": "..tostring(rErr))
        end
        return
    end
    local contents=read(file,true)
    check(type(contents)=="string", "missing bundled "..file)
    local ok, err = WH_Storage.writeText(canonPath(file), contents)
    if not ok then error("cannot write "..canonPath(file)..": "..tostring(err)) end
    check(read(file,false)==contents, "cannot verify seeded "..file)
end
local function reward(rew, path)
    check(type(rew)=="table",path.." reward must be object")
    local got=false
    if rew.currency~=nil then
        check(type(rew.currency)=="table" and
            (rew.currency.type=="YeseMarket" or rew.currency.type=="MewCoins") and
            int(rew.currency.amount,1,1000000),path.." invalid currency")
        got=true
    end
    if rew.items~=nil then
        check(type(rew.items)=="table" and #rew.items>=1 and #rew.items<=5,path.." invalid items")
        for index,row in ipairs(rew.items) do
            check(type(row)=="table" and str(row.item,120) and row.item:match("^[%w_]+%.[%w_]+$")
                and int(row.amount,1,20),path.." invalid items["..index.."]")
        end
        got=true
    end
    check(got,path.." must specify currency or items")
end
local function validate(root)
    local conf,sign,act=root[1],root[2],root[3]
    check(type(conf)=="table" and conf.version==1,"config.json version=1 required")
    for _,key in ipairs({"enabled","sign_in_enabled","activity_enabled"}) do
        check(type(conf[key])=="boolean", "config.json."..key.." must be boolean")
    end
    check(int(conf.utc_offset_minutes,-720,840),"config.json utc_offset_minutes must be integer")
    check(int(conf.target_activity,1,10000),"config.json target_activity invalid")
    check(conf.monthly_sign_in_days==28,"config.json: 28-day calendar required")
    check(int(conf.max_activity_actions,1,30),"config.json max_activity_actions invalid")
    check(type(sign)=="table" and sign.version==1 and type(sign.rewards)=="table" and #sign.rewards==28,
        "sign_in.json requires exactly 28 reward objects")
    for i,r in ipairs(sign.rewards) do
        check(r.day==i,"sign_in.json rewards must list days 1..28")
        check(str(r.label,150),getText("IGUI_WinterHome0844_c34f20efe4dc")..i..getText("IGUI_WinterHome0844_ac2c1bd93bf4"))
        reward(r,"sign_in.json day "..i)
    end
    check(type(act)=="table" and act.version==1,"activity.json version=1 required")
    check(type(act.milestones)=="table" and #act.milestones==5,
        "activity.json requires exactly five milestones")
    local last=0
    for i,r in ipairs(act.milestones) do
        check(int(r.points,1,conf.target_activity) and r.points>last,
            "activity.json milestones must be ascending and within target")
        last=r.points
        check(str(r.label,150),getText("IGUI_WinterHome0844_e7279f0e7a29"))
        reward(r,"activity.json milestone "..i)
    end
    check(last==conf.target_activity,"last milestone must equal activity target")
    check(type(act.actions)=="table" and #act.actions>=1 and #act.actions<=conf.max_activity_actions,
        "activity.json action count exceeds limit")
    local ids={}
    local dailyTasks=false
    for i,a in ipairs(act.actions) do
        check(str(a.id,64) and a.id:match("^[%w_]+$") and not ids[a.id],
            "activity.json invalid/duplicate action id "..i)
        ids[a.id]=true
        check(a.type=="ZOMBIE_KILLS" or a.type=="ONLINE_MINUTES" or a.type=="SIGN_IN"
            or a.type=="MARKET_TRANSACTION" or a.type=="DAILY_TASKS_COMPLETED", "activity.json unsupported action type")
        check(int(a.target,1,100000) and int(a.points,1,conf.target_activity),
            "activity.json invalid target or points")
        if a.type=="SIGN_IN" or a.type=="MARKET_TRANSACTION" then
            check(a.target==1,"activity.json sign-in and market actions require target=1")
        end
        if a.type=="DAILY_TASKS_COMPLETED" then
            check(a.target==2 and not dailyTasks,"activity.json allows at most one daily-task action with target=2")
            dailyTasks=true
        end
        check(str(a.label,180),getText("IGUI_WinterHome0844_929ef1ff19c2"))
    end
    return {options=conf,sign=sign.rewards,milestones=act.milestones,actions=act.actions}
end
function C.readAndValidate(firstRun)
    if firstRun then for _,file in ipairs(names) do seed(file) end end
    local root={}
    for i,file in ipairs(names) do
        local s=read(file,false)
        check(s~=nil,dir..file.." is missing")
        local result=MAC_JSON.decode(s)
        check(type(result)=="table",file.." requires a JSON object")
        root[i]=result
    end
    return validate(root)
end
function C.load(firstRun)
    local ok,result=pcall(C.readAndValidate,firstRun)
    if ok then
        valid=result
        if errorLast then print("[MewrenActivity] valid JSON configuration restored") end
        errorLast=nil
        return true
    end
    if errorLast~=tostring(result) then
        print("[MewrenActivity] "..tostring(result))
        errorLast=tostring(result)
    end
    return false
end
function C.get() return valid end
function C.lastError() return errorLast end
function C.scan()
    local Scan=require "MewrenActivity/MAC_ConfigScan"
    Scan.start(names,function(file) return read(file,false) end,nil,function(values)
        C.snapshot=values;local ok,err=pcall(C.load,false);C.snapshot=nil;if not ok then error(err) end
    end)
end
return C
