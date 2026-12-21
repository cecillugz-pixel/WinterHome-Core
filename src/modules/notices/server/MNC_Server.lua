if isClient and isClient() then return end
require "MewrenNotice/MNC_Core"
require "MewrenNotice/MNC_JSON"
MNC_Server=MNC_Server or {}
local S=MNC_Server;local K=MNC_Core
local Assets=require "MewrenAssets/AssetServer"
local AssetCore=require "MewrenAssets/AssetCore"
local WH_Storage=require "Core/WH_Storage"
if S.loaded then return end
S.loaded=true;S.clients={};S.cursor=0;S.lastPoll=0;S.serial=0
local finishRefreshes
local function canonNoticePath(path)
    return "notices/"..tostring(path or ""):gsub("\\", "/"):gsub("^/+", "")
end
local function legacyNoticePaths(path)
    local rel=tostring(path or ""):gsub("\\", "/"):gsub("^/+", "")
    return {
        K.nativePath("MewrenActivityCenter/notices/"..rel),
        K.nativePath("MewrenNotice/"..rel),
    }
end
local function read(path,limit,bundled)
    local reader, srcTag
    local ok,value=pcall(function()
        if bundled then
            reader=getModFileReader("Mewren_ActivityCenter",K.nativePath("media/MewrenNotice/defaults/"..path),false)
        else
            reader, srcTag = WH_Storage.openTextReader(canonNoticePath(path), legacyNoticePaths(path))
            if srcTag ~= "modstorage" and srcTag ~= "legacy_lua" and srcTag ~= "missing" then
                error("Notice storage read error ("..tostring(srcTag).."): "..tostring(path))
            end
        end
        if not reader then return nil end
        local lines,size={},0
        while true do
            local line=reader:readLine();if line==nil then break end
            size=size+#line+1;if size>limit then error("File too large: "..path) end
            lines[#lines+1]=line
        end
        return table.concat(lines,"\n")
    end)
    if reader then pcall(function()reader:close()end) end
    if not ok then error(value) end
    return value, srcTag
end
local function write(path,text)
    local ok, err = WH_Storage.writeText(canonNoticePath(path), text)
    if not ok then return false, "Notice ModStorage write failed ("..tostring(err).."): "..tostring(path) end
    return true
end
local function log(message)
    if message~=S.lastError then print("[MewrenNotice] "..tostring(message));S.lastError=message end
end
function S.bootstrap()
    if S.started then return true end
    if S.bootstrapAttempt and K.now()-S.bootstrapAttempt<10000 then return false,S.bootstrapError end
    S.bootstrapAttempt=K.now()
    local function seed(name,text)
        if not text then S.bootstrapError="Missing bundled notice: "..name;return false end
        local ok,err=write(name,text)
        if not ok then S.bootstrapError=err;log(err);return false end
        return true
    end
    -- A missing index needs a usable navigation skeleton, but public-facing
    -- announcement articles must be created/managed by the server owner.
    -- Legacy MewrenActivityCenter/notices and MewrenNotice are read-only imported into ModStorage notices/.
    local idxContent, idxSrc = read("index.json",65536)
    if not idxContent then
        if not seed("index.json",read("index.json",65536,true)) then return false,S.bootstrapError end
    elseif idxSrc == "legacy_lua" then
        if not seed("index.json", idxContent) then return false, S.bootstrapError end
        print("[MewrenNotice] Imported legacy index.json into ModStorage notices/index.json")
    end
    local id=read("server_id.txt",100)
    if not id or not id:match("^[%w_%-]+$") then
        -- PZ removes math.random; use its native RNG, with a timestamp fallback.
        local salt=ZombRand and ZombRand(16777216) or 0
        id="mnc_"..string.format("%x",K.now()).."_"..string.format("%x",salt)
        if not seed("server_id.txt",id) then return false,S.bootstrapError end
    end
    S.sid=id;S.started=true;S.bootstrapError=nil;S.bootstrapAttempt=nil;return true
end
local function validate(index)
    assert(type(index)=="table" and index.version==1,"Invalid index.json version")
    assert(type(index.categories)=="table" and #index.categories>0 and #index.categories<=32,"Invalid notice categories")
    local ids,folders={},{}
    for _,c in ipairs(index.categories) do
        assert(type(c)=="table" and K.validName(c.id) and K.validName(c.folder),"Invalid category id or folder")
        assert(type(c.title)=="string" and #c.title>0 and #c.title<=100,"Invalid category title")
        assert(not ids[c.id] and not folders[c.folder],"Duplicate category")
        assert(c.description==nil or (type(c.description)=="string" and #c.description<=200),"Invalid category description")
        ids[c.id]=true;folders[c.folder]=true
    end
    local r=index.recent or {}
    assert(type(r)=="table" and (r.summary==nil or (type(r.summary)=="string" and #r.summary<=1500)),"Invalid update summary")
    assert(r.date==nil or (type(r.date)=="string" and #r.date<=40),"Invalid update date")
    assert(r.article==nil or (type(r.article)=="string" and #r.article<=210),"Invalid update article id")
    index.recent=r;return index
end
local function list(folder)
    local files, seen = {}, {}
    local function addName(name)
        if type(name)~="string" then return end
        local base = name:gsub("\\", "/"):match("([^/]+)$")
        if base and base~="_directory.txt" and K.validName(base) and (base:lower():match("%.md$") or base:lower():match("%.txt$")) and not seen[base] then
            seen[base] = true
            files[#files+1] = base
        end
    end
    if WH_Storage and type(WH_Storage.listFiles)=="function" then
        local msList, listErr = WH_Storage.listFiles("notices/"..folder)
        if listErr then error("cannot list ModStorage notices/" .. tostring(folder) .. ": " .. tostring(listErr)) end
        for _, name in ipairs(msList) do addName(name) end
    end
    if type(listFilesInZomboidLuaDirectory)=="function" then
        for _, root in ipairs({ K.ROOT, "MewrenActivityCenter/notices", "MewrenNotice" }) do
            local java = listFilesInZomboidLuaDirectory(K.nativePath(root.."/"..folder))
            if java then
                for i=0,java:size()-1 do addName(java:get(i)) end
            end
        end
    end
    K.sort(files,K.numericLess);return files
end
function S.startScan()
    if S._wakeFast then S._wakeFast() end
    if S.scan then return true end
    if not S.bootstrap() then return false,"storage_unavailable" end
    local ok,result=pcall(function()
        local text=assert(read("index.json",65536),"Missing index.json")
        return {index=validate(MNC_JSON.decode(text)),signature=K.hash(text)}
    end)
    S.lastPoll=K.now()
    if not ok then log(result);return false,"config_error" end
    local categories,categoryIDs=K.noticeNavigation(result.index.categories)
    S.scan={index=result.index,categories=categories,categoryIDs=categoryIDs,docs={},imageNames={},imageSeen={},docCursor=1,
        categoryCursor=1,fileCursor=1,textBytes=0,signature={result.signature}}
    return true
end
local function reply(player,command,args)
    if isServer and isServer() then sendServerCommand(player,K.MODULE,command,args)
    elseif MewrenNoticeClient and MewrenNoticeClient.receive then MewrenNoticeClient.receive(command,args) end
end
local function username(player)
    return player and player.getUsername and player:getUsername() or "singleplayer"
end
function S.queueSnapshot(state,refreshId)
    if not S.snapshot then return end
    refreshId=refreshId or (state.text and state.text.refreshId)
    S.serial=S.serial+1
    state.text={snapshot=S.snapshot,token=S.sid.."_"..S.serial,sequence=S.serial,phase="begin",doc=1,part=1,refreshId=refreshId}
end
finishRefreshes=function(code)
    for _,state in pairs(S.clients) do
        local pending=state.refresh
        if pending then
            state.refresh=nil
            if code then reply(state.player,"refreshResult",{requestId=pending.id,code=code})
            else S.queueSnapshot(state,pending.id) end
        end
    end
end
local function publish(scan)
    local revision=K.hash(table.concat(scan.signature,"|"))
    if S.snapshot and S.snapshot.rev==revision then return end
    local snap={sid=S.sid,rev=revision,categories=scan.categories,recent=scan.index.recent,docs=scan.docs}
    snap.descriptors={};snap.byId={}
    for _,doc in ipairs(snap.docs) do
        snap.byId[doc.id]=doc
        snap.descriptors[#snap.descriptors+1]={id=doc.id,title=doc.title,category=doc.category,hash=doc.hash,parts=#doc.chunks}
    end
    S.snapshot=snap;S.index=scan.index;S.lastError=nil
    for _,state in pairs(S.clients) do S.queueSnapshot(state) end
    print("[MewrenNotice] Notices updated: "..tostring(#snap.docs).." documents")
end
local function appendImageName(scan,name)
    if not scan.imageSeen[name] then scan.imageSeen[name]=true;scan.imageNames[#scan.imageNames+1]=name end
end
local function stepScan()
    local scan=S.scan;if not scan then return end
    local c=scan.index.categories[scan.categoryCursor]
    if c then
        if not scan.files then
            scan.files=list(c.folder);scan.fileCursor=1;return
        end
        local name=scan.files[scan.fileCursor]
        if not name then scan.categoryCursor=scan.categoryCursor+1;scan.files=nil;return end
        assert(#scan.docs<200,"More than 200 notice documents")
        local id=c.folder.."/"..name
        local text=assert(read(id,K.MAX_DOCUMENT),"Failed to read notice: "..id)
        scan.textBytes=scan.textBytes+#text;assert(scan.textBytes<=K.MAX_TOTAL_TEXT,"Notice text size limit exceeded")
        local doc={id=id,title=K.title(text,name),category=scan.categoryIDs[c.id],text=text,hash=K.hash(text),chunks=K.split(text,K.TEXT_CHUNK)}
        scan.docs[#scan.docs+1]=doc;scan.signature[#scan.signature+1]=id..":"..doc.hash
        for _,image in ipairs(K.imageNames(text)) do appendImageName(scan,image) end
        scan.fileCursor=scan.fileCursor+1;return
    end
    Assets.setReferences("notices","notice",scan.imageNames)
    if MAT_Server and MAT_Server.refreshImageReferences then MAT_Server.refreshImageReferences() end
    publish(scan)
    S.scan=nil
    if S.refreshAgain then
        S.refreshAgain=nil
        local ok,started,reason=pcall(S.startScan)
        if not ok or not started then finishRefreshes(ok and reason or "config_error") end
    else finishRefreshes() end
end
local function nextText(state)
    local job=state.text;if not job then return false end
    local snap=job.snapshot
    if job.phase=="begin" then
        reply(state.player,"begin",{token=job.token,sequence=job.sequence,sid=snap.sid,rev=snap.rev,categories=snap.categories,
            recent=snap.recent,docs=snap.descriptors,refreshId=job.refreshId})
        job.phase="docs";return true
    end
    local doc=snap.docs[job.doc]
    if doc then
        reply(state.player,"text",{token=job.token,id=doc.id,part=job.part,text=doc.chunks[job.part]})
        job.part=job.part+1
        if job.part>#doc.chunks then job.doc=job.doc+1;job.part=1 end
        return true
    end
    reply(state.player,"end",{token=job.token});state.text=nil;return true
end
function S.request(player,command,args)
    if S._wakeFast then S._wakeFast() end
    args=type(args)=="table" and args or {}
    local user=username(player);local state=S.clients[user]
    if not state then state={player=player};S.clients[user]=state end
    state.player=player
    if command=="get" then
        if state.lastGet and K.now()-state.lastGet<1000 then return end
        state.lastGet=K.now()
        if not S.bootstrap() then reply(player,"error",{code="storage_unavailable"});return end
        if S.snapshot then
            if args.rev~=S.snapshot.rev then S.queueSnapshot(state)
            else reply(player,"current",{sid=S.sid,rev=S.snapshot.rev}) end
        elseif not S.scan then S.startScan() end
    elseif command=="refresh" then
        if type(args.requestId)~="number" or args.requestId~=math.floor(args.requestId)
            or args.requestId<1 or args.requestId>2147483647 then return end
        if state.lastRefresh and K.now()>=state.lastRefresh and K.now()-state.lastRefresh<1000 then
            reply(player,"refreshResult",{requestId=args.requestId,code="busy"});return
        end
        state.lastRefresh=K.now()
        state.refresh={id=args.requestId,rev=type(args.rev)=="string" and args.rev or ""}
        -- Any reader may request a bounded read-only rescan. If a scan has
        -- already read some files, coalesce requests into one fresh follow-up.
        if S.scan then S.refreshAgain=true
        else
            S.bootstrapAttempt=nil
            local ok,started,reason=pcall(S.startScan)
            if not ok or not started then finishRefreshes(ok and reason or "config_error") end
        end
    elseif command=="reload" then
        local access=player and player.getAccessLevel and player:getAccessLevel() or ""
        if (isServer and isServer()) and tostring(access):lower()~="admin" then return end
        if not state.lastReload or K.now()-state.lastReload>=10000 then
            state.lastReload=K.now();S.bootstrapAttempt=nil
            if not S.bootstrap() then reply(player,"error",{code="storage_unavailable"});return end
            if Assets and Assets.invalidateScope then Assets.invalidateScope("notice") end
            S.startScan()
        end
    end
end

function S.tick()
    if not S.started then return end
    -- Incremental scan execution stays here; the common scheduler starts scans.
    if S.scan then
        local began=K.now()
        for step=1,8 do
            local ok,err=pcall(stepScan)
            if not ok then
                S.scan=nil;S.refreshAgain=nil;log(err);finishRefreshes("config_error");break
            end
            if not S.scan or K.now()-began>=2 then break end
        end
    end
    if isServer and isServer() and getOnlinePlayers and (not S.lastCleanup or K.now()-S.lastCleanup>=10000) then
        S.lastCleanup=K.now()
        local players=getOnlinePlayers();local online={}
        if players then for i=0,players:size()-1 do online[username(players:get(i))]=true end end
        for user in pairs(S.clients) do if not online[user] then S.clients[user]=nil end end
    end
    local users={};for user,state in pairs(S.clients) do if state.text then users[#users+1]=user end end
    -- No sorting when there are zero/one pending clients; preserve the exact
    -- alphabetical round-robin order for 2+ active transfers.
    if #users==0 then return end
    if #users>1 then K.sort(users) end
    local budget=8
    for i=1,math.min(4,#users) do
        if budget<=0 then break end
        S.cursor=S.cursor%#users+1;local state=S.clients[users[S.cursor]]
        for packet=1,math.min(4,budget) do
            budget=budget-1
            local refreshId=state.text and state.text.refreshId
            local ok,sent=pcall(nextText,state)
            if not ok then
                state.text=nil
                if refreshId then reply(state.player,"refreshResult",{requestId=refreshId,code="sync_failed"}) end
                break
            end
            if not sent then break end
        end
    end
end
local function start()
    if not S.bootstrap() then return end
    S.startScan()
end
if Events.OnServerStarted then Events.OnServerStarted.Add(start) end
if Events.OnGameStart then Events.OnGameStart.Add(start) end
local Scheduler=require "MewrenActivity/MAC_ConfigScheduler"
Scheduler.register("notice",function() return K.Settings.refreshIntervalMinutes()*60000 end,2/3,
    function() if S.started and K.Settings.autoRefresh() and not S.scan then S.startScan() end end,
    function() return S.scan~=nil end)
local _mncFastActive = false
local _mncIdleScheduled = false
local _mncLastFastFrame = nil
local function _mncHasActiveWork()
    if S.scan ~= nil then return true end
    for _, st in pairs(S.clients) do if st.text ~= nil then return true end end
    return false
end
local function _mncFastTick(frameNow)
    _mncLastFastFrame = frameNow
    S.tick()
    if not _mncHasActiveWork() then
        _mncFastActive = false
        return false
    end
end
local function _mncEnsureIdle()
    if _mncIdleScheduled then return true end
    local okRt, rt = pcall(require, "Core/WH_Runtime")
    if okRt and type(rt) == "table" and type(rt.registerPausedTask) == "function" then
        if rt.registerPausedTask("mnc_server_idle", 1000, function(frameNow)
            if _mncFastActive or (frameNow ~= nil and _mncLastFastFrame == frameNow) then return end
            S.tick()
            if _mncHasActiveWork() then S._wakeFast() end
        end) == true then
            _mncIdleScheduled = true
            return true
        end
        return false
    end
    local configTickEvent = Events and (Events.OnTickEvenPaused or Events.OnTick)
    if configTickEvent and type(configTickEvent.Add) == "function" then
        configTickEvent.Add(S.tick)
        _mncIdleScheduled = true
        return true
    end
    return false
end
function S._wakeFast()
    _mncEnsureIdle()
    local okRt, rt = pcall(require, "Core/WH_Runtime")
    if okRt and type(rt) == "table" and type(rt.wakePausedTask) == "function" then
        if rt.wakePausedTask("mnc_server_fast", 0, _mncFastTick) == true then
            _mncFastActive = true
            return true
        end
    end
    return false
end
local okRtInit, rtInit = pcall(require, "Core/WH_Runtime")
if okRtInit and type(rtInit) == "table" and type(rtInit.onStartupRetry) == "function" then
    rtInit.onStartupRetry(_mncEnsureIdle)
else
    _mncEnsureIdle()
end
Events.OnClientCommand.Add(function(module,command,player,args)
    if module==K.MODULE then S.request(player,command,args) end
end)
return S
