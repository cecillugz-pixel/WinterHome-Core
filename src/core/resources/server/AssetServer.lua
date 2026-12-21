if isClient and isClient() then return end
local A=require "MewrenAssets/AssetCore"
local Image=require "MewrenNotice/Legacy/MNC_LegacyImage"
local S={sources={},entries={},clients={},cursor=0,cacheBytes=0}
WinterHomeAssetServer=S
local ENCODE_BATCH_BYTES=6144 -- multiple of 3 (6144 bytes -> 8192 base64 chars), bounded by time slice below
local ENCODE_BUDGET_MS=2
local CACHE_BUDGET_BYTES=32*1024*1024
local CMD_RATE_MS=50
local ERROR_TTL_MS=5000
local RELOAD_COOLDOWN_MS=5000
local function user(p) return p and p.getUsername and p:getUsername() or "local" end
local function reply(p,cmd,args)
    if isServer and isServer() then sendServerCommand(p,A.MODULE,cmd,args)
    elseif WinterHomeAssetClient then WinterHomeAssetClient.receive(cmd,args) end
end
function S.setReferences(owner,scope,names)
    local refs={}
    for _,name in ipairs(names or {}) do local key=A.key(scope,name);if key then refs[key]=true end end
    S.sources[owner]=refs
end
local function allowed(key)
    for _,refs in pairs(S.sources) do if refs[key] then return true end end
    return false
end
local function inActiveTransfer(key)
    for _,s in pairs(S.clients) do
        for _,t in ipairs(s.transfers) do
            if t.e and t.e.key==key then return true end
        end
    end
    return false
end
local function drop(key)
    local e=S.entries[key];if not e then return end
    S.cacheBytes=S.cacheBytes-(e.cost or 0);S.entries[key]=nil
end
-- Invalidate cached metadata/chunks for a scope after hot-reload so replaced
-- same-name PNGs are re-read immediately without waiting for TTL expiry.
local function broadcast(cmd,args)
    if isServer and isServer() then
        local players=getOnlinePlayers and getOnlinePlayers() or nil
        if players then
            for i=0,players:size()-1 do
                local p=players:get(i)
                if p then sendServerCommand(p,A.MODULE,cmd,args) end
            end
        end
    elseif WinterHomeAssetClient then
        WinterHomeAssetClient.receive(cmd,args)
    end
end
local function isAdminPlayer(p)
    if not (isServer and isServer()) then return true end
    if not p or not p.getAccessLevel then return false end
    local ok,access=pcall(function() return p:getAccessLevel() end)
    return ok and type(access)=="string" and string.lower(access)=="admin"
end
function S.invalidateScope(scope)
    if type(scope)~="string" or not A.ROOT[scope] then return end
    local prefix=scope.."/"
    for key in pairs(S.entries) do
        if key:sub(1,#prefix)==prefix then drop(key) end
    end
    if S.job and S.job.key:sub(1,#prefix)==prefix then
        if S.job.input then pcall(function() S.job.input:close() end) end
        S.job=nil
    end
    for _,s in pairs(S.clients) do
        for i=#s.transfers,1,-1 do
            local t=s.transfers[i]
            if t and t.e and type(t.e.key)=="string" and t.e.key:sub(1,#prefix)==prefix then
                table.remove(s.transfers,i)
            end
        end
    end
    broadcast("invalidate",{scope=scope})
end
function S.invalidateAll()
    for scope in pairs(A.ROOT) do
        S.invalidateScope(scope)
    end
end
local function evict()
    while S.cacheBytes>CACHE_BUDGET_BYTES do
        local oldest,at
        for key,e in pairs(S.entries) do
            if e.cost and not inActiveTransfer(key) and (not at or e.used<at) then oldest,at=key,e.used end
        end
        if not oldest then break end
        drop(oldest)
    end
end
local function callReadInt(input)
    return input:readInt()
end

-- Batch read: prefer readInt() (4 bytes per JNI/Kahlua call), fallback to read().
local function readImageBatch(job, target, maxBytes)
    local remaining = job.size - job.read
    if maxBytes < remaining then
        remaining = maxBytes
    end
    if remaining <= 0 then
        return 0
    end

    local state = S
    local input = job.input
    local produced = #target
    local got = 0

    if job.method == nil then
        if state.readIntUsable == false or job.size < 4 then
            job.method = "read"
        else
            local ok, value = pcall(callReadInt, input)
            if ok and type(value) == "number" then
                state.readIntUsable = true
                job.method = "readInt"
                if value < 0 then
                    value = value + 4294967296
                end
                target[produced + 1] = math.floor(value / 16777216)
                target[produced + 2] = math.floor(value / 65536) % 256
                target[produced + 3] = math.floor(value / 256) % 256
                target[produced + 4] = value % 256
                produced = produced + 4
                got = 4
            else
                state.readIntUsable = false
                job.method = "read"
            end
        end
    end

    if job.method == "readInt" then
        while remaining - got >= 4 do
            local value = input:readInt()
            if value < 0 then
                value = value + 4294967296
            end
            target[produced + 1] = math.floor(value / 16777216)
            target[produced + 2] = math.floor(value / 65536) % 256
            target[produced + 3] = math.floor(value / 256) % 256
            target[produced + 4] = value % 256
            produced = produced + 4
            got = got + 4
        end
    end

    while got < remaining do
        local value = input:read()
        if type(value) ~= "number" then
            error("read returned " .. tostring(value) .. " at byte "
                .. tostring(job.read + got + 1))
        end
        if value < 0 then
            break
        end
        produced = produced + 1
        target[produced] = value % 256
        got = got + 1
    end

    job.read = job.read + got
    return got
end

local function failJob(key,why)
    drop(key)
    S.entries[key]={error=why,checked=A.now(),used=A.now()}
    print("[WinterHomeAssets] "..tostring(key)..": "..tostring(why))
end
local function open(key)
    local path=A.path(key)
    local input=path and getFileInput(path)
    if not input then
        local legPath = A.legacyPath and A.legacyPath(key)
        if legPath then
            input = getFileInput(legPath)
            if input then
                print("[WinterHomeAssets] legacy PNG fallback: "..tostring(legPath).." -> "..tostring(path))
            end
        end
    end
    if not input then failJob(key,"missing file "..tostring(path));return end
    local size=input:available()
    if not A.integer(size,24,A.MAX_IMAGE) then input:close();failJob(key,"invalid file size");return end
    S.job={key=key,input=input,size=size,read=0,header={},tail={},chunks={},pending="",hash=Image.hashInit(),rawHash=Image.hashInit()}
end
local function pumpOnce()
    local j=S.job;if not j then return false end
    local bytes={};local count=math.min(ENCODE_BATCH_BYTES,j.size-j.read)
    assert(readImageBatch(j,bytes,count)==count,"short read")
    for i=1,#bytes do j.rawHash=(j.rawHash*33+bytes[i])%4294967296 end
    for i=1,math.min(#bytes,24-#j.header) do j.header[#j.header+1]=bytes[i] end
    if #bytes>=12 then
        j.tail={}
        for i=#bytes-11,#bytes do j.tail[#j.tail+1]=bytes[i] end
    else
        for i=1,#bytes do j.tail[#j.tail+1]=bytes[i] end
        while #j.tail>12 do table.remove(j.tail,1) end
    end
    local encoded=Image.encodeBytes(bytes,1,count,j.read==j.size)
    j.hash=Image.hashUpdate(j.hash,encoded)
    j.pending=Image.pushChunks(j.pending,encoded,j.chunks,A.CHUNK)
    if j.read~=j.size then return true end
    j.input:close();j.input=nil
    Image.flushChunks(j.pending,j.chunks)
    local h=j.header
    local sig={137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82}
    for i=1,#sig do assert(h[i]==sig[i],"invalid PNG header") end
    local iend={0,0,0,0,73,69,78,68,174,66,96,130}
    for i=1,#iend do assert(j.tail[i]==iend[i],"incomplete PNG trailer") end
    local function u(i) return ((h[i]*256+h[i+1])*256+h[i+2])*256+h[i+3] end
    assert(A.integer(u(17),1,4096) and A.integer(u(21),1,4096),"invalid PNG dimensions")
    drop(j.key)
    local cost=Image.encodedLength(j.size)
    S.entries[j.key]={key=j.key,hash=Image.hashHex(j.hash)..Image.hashHex(j.rawHash),bytes=j.size,
        width=u(17),height=u(21),chunks=j.chunks,checked=A.now(),used=A.now(),cost=cost}
    S.cacheBytes=S.cacheBytes+cost;S.job=nil;evict()
    return false
end
local function stateFor(p)
    local id=user(p);local s=S.clients[id]
    if not s then s={player=p,requests={},transfers={},lastCmd={}};S.clients[id]=s end
    s.player=p;s.used=A.now();return s
end
function S.request(p,cmd,args)
    if S._wakeFast then S._wakeFast() end
    if cmd=="reload" then
        if not isAdminPlayer(p) then return end
        local s=stateFor(p);local now=A.now()
        local last=s.lastCmd.reload or 0
        if last>0 and now>=last and now-last<RELOAD_COOLDOWN_MS then
            reply(p,"reloadResult",{ok=false,reason="cooldown"})
            return
        end
        s.lastCmd.reload=now
        local scope=type(args)=="table" and type(args.scope)=="string" and args.scope or "all"
        if A.ROOT[scope] then
            S.invalidateScope(scope)
            print("[WinterHomeAssets] admin reload user="..tostring(user(p)).." scope="..scope)
            reply(p,"reloadResult",{ok=true,scope=scope})
        else
            S.invalidateAll()
            print("[WinterHomeAssets] admin reload user="..tostring(user(p)).." scope=all")
            reply(p,"reloadResult",{ok=true,scope="all"})
        end
        return
    end
    if type(args)~="table" or not A.path(args.key) then return end
    if cmd~="describe" and cmd~="get" then return end
    local s=stateFor(p);local now=A.now()
    local last=s.lastCmd[cmd] or 0
    if now>=last and now-last<CMD_RATE_MS then return end
    s.lastCmd[cmd]=now
    if not allowed(args.key) then
        if cmd=="describe" then
            reply(p,"info",{key=args.key,error="unavailable",removed=true})
        elseif cmd=="get" then
            reply(p,"stale",{key=args.key,hash=args.hash})
        end
        return
    end
    if cmd=="describe" then
        for _,key in ipairs(s.requests) do if key==args.key then return end end
        if #s.requests<16 then s.requests[#s.requests+1]=args.key end
    elseif cmd=="get" then
        local e=S.entries[args.key]
        if not e or e.hash~=args.hash then reply(p,"stale",{key=args.key,hash=args.hash});return end
        for _,t in ipairs(s.transfers) do if t.e.key==args.key then return end end
        if #s.transfers>=3 or not A.integer(args.from,1,#e.chunks) then return end
        e.used=now;s.transfers[#s.transfers+1]={e=e,part=args.from}
    end
end
local function serve(s,now)
    local key=s.requests[1]
    if key then
        if not allowed(key) then
            table.remove(s.requests,1)
            reply(s.player,"info",{key=key,error="unavailable",removed=true})
            return true
        end
        local e=S.entries[key]
        if e and (not e.error or now-e.checked<ERROR_TTL_MS) then
            table.remove(s.requests,1);e.used=now
            reply(s.player,"info",{key=key,hash=e.hash,bytes=e.bytes,width=e.width,height=e.height,error=e.error})
            return true
        elseif not S.job then open(key) end
    end
    local t=s.transfers[1];if not t then return false end
    local e=t.e
    if not allowed(e.key) then table.remove(s.transfers,1);return true end
    e.used=now
    if not t.began then
        t.began=true;reply(s.player,"begin",{key=e.key,hash=e.hash,bytes=e.bytes,parts=#e.chunks})
    elseif t.part<=#e.chunks then
        reply(s.player,"part",{key=e.key,hash=e.hash,part=t.part,data=e.chunks[t.part]});t.part=t.part+1
    else
        reply(s.player,"end",{key=e.key,hash=e.hash});table.remove(s.transfers,1)
    end
    return true
end
function S.tick()
    local now=A.now()
    if S.job then
        local began=now
        for _=1,4 do
            local ok,more=pcall(pumpOnce)
            if not ok then
                local j=S.job
                if j then
                    if j.input then pcall(function()j.input:close()end) end
                    S.job=nil;failJob(j.key,more)
                end
                break
            end
            if not more or A.now()-began>=ENCODE_BUDGET_MS then break end
        end
    end
    if not S.lastCleanup or now-S.lastCleanup>=10000 then
        S.lastCleanup=now
        for key,e in pairs(S.entries) do
            if not allowed(key) then drop(key) end
        end
        for id,s in pairs(S.clients) do if now-s.used>180000 then S.clients[id]=nil end end
        if isServer and isServer() and getOnlinePlayers then
            local players=getOnlinePlayers();local online={}
            if players then for i=0,players:size()-1 do online[user(players:get(i))]=true end end
            for id in pairs(S.clients) do if not online[id] then S.clients[id]=nil end end
        end
    end
    local ids={}
    for id,s in pairs(S.clients) do if #s.requests>0 or #s.transfers>0 then ids[#ids+1]=id end end
    if #ids==0 then return end
    if #ids>1 then table.sort(ids) end
    local budget=16
    local sliceClients=math.min(8,#ids)
    local perClient=math.min(8,math.max(2,math.floor(budget/sliceClients)))
    for i=1,sliceClients do
        S.cursor=S.cursor%#ids+1;local s=S.clients[ids[S.cursor]]
        for n=1,math.min(perClient,budget) do
            budget=budget-1;local ok,sent=pcall(serve,s,now)
            if not ok then print("[WinterHomeAssets] "..tostring(sent));s.requests={};s.transfers={};break end
            if not sent then break end
        end
        if budget<=0 then break end
    end
end
Events.OnClientCommand.Add(function(module,cmd,p,args)if module==A.MODULE then S.request(p,cmd,args) end end)
local _assetFastActive = false
local _assetIdleScheduled = false
local _assetLastFastFrame = nil
local function _assetHasActiveWork()
    if S.job ~= nil then return true end
    for _, s in pairs(S.clients) do if #s.requests > 0 or #s.transfers > 0 then return true end end
    return false
end
local function _assetFastTick(frameNow)
    _assetLastFastFrame = frameNow
    S.tick()
    if not _assetHasActiveWork() then
        _assetFastActive = false
        return false
    end
end
local function _assetEnsureIdle()
    if _assetIdleScheduled then return true end
    local okRt, rt = pcall(require, "Core/WH_Runtime")
    if okRt and type(rt) == "table" and type(rt.registerTask) == "function" then
        if rt.registerTask("mewren_assets_idle", 1000, function(frameNow)
            if _assetFastActive or (frameNow ~= nil and _assetLastFastFrame == frameNow) then return end
            S.tick()
            if _assetHasActiveWork() then S._wakeFast() end
        end) == true then
            _assetIdleScheduled = true
            return true
        end
        return false
    end
    if Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(S.tick)
        _assetIdleScheduled = true
        return true
    end
    return false
end
function S._wakeFast()
    _assetEnsureIdle()
    local okRt, rt = pcall(require, "Core/WH_Runtime")
    if okRt and type(rt) == "table" and type(rt.wakeTask) == "function" then
        if rt.wakeTask("mewren_assets_fast", 0, _assetFastTick) == true then
            _assetFastActive = true
            return true
        end
    end
    return false
end
local okRtInit, rtInit = pcall(require, "Core/WH_Runtime")
if okRtInit and type(rtInit) == "table" and type(rtInit.onStartupRetry) == "function" then
    rtInit.onStartupRetry(_assetEnsureIdle)
else
    _assetEnsureIdle()
end
return S
