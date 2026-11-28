if isClient and isClient() then return end
local A=require "MewrenAssets/AssetCore"
local Image=require "MewrenNotice/Legacy/MNC_LegacyImage"
local S={sources={},entries={},clients={},cursor=0,cacheBytes=0}
WinterHomeAssetServer=S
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
local function drop(key)
    local e=S.entries[key];if not e then return end
    S.cacheBytes=S.cacheBytes-(e.cost or 0);S.entries[key]=nil
end
local function evict()
    while S.cacheBytes>32*1024*1024 do
        local oldest,at
        for key,e in pairs(S.entries) do if e.cost and (not at or e.used<at) then oldest,at=key,e.used end end
        if not oldest then break end
        drop(oldest)
    end
end
local function callReadInt(input)
    return input:readInt()
end

-- 一批讀取：優先用 readInt()（一次呼叫吃 4 bytes，反射呼叫數少 4 倍），
-- 不可用時退回 read()（回傳 0..255，EOF 為 -1，是安全的逐位元組原語）。
-- 探測只做一次（第一次呼叫、且尚未消耗任何位元組時），之後迴圈內不再 pcall——
-- 錯誤直接往上拋給 pumpImageEncode 的 pcall 收。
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
                -- method 不存在時 Kahlua 在讀取前就拋錯，串流位置未動，可安全降級。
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
    if not input then failJob(key,"missing file "..tostring(path));return end
    local size=input:available()
    if not A.integer(size,24,A.MAX_IMAGE) then input:close();failJob(key,"invalid file size");return end
    S.job={key=key,input=input,size=size,read=0,header={},chunks={},pending="",hash=Image.hashInit(),rawHash=Image.hashInit()}
end
local function pump()
    local j=S.job;if not j then return end
    local bytes={};local count=math.min(1536,j.size-j.read)
    assert(readImageBatch(j,bytes,count)==count,"short read")
    for i=1,#bytes do j.rawHash=(j.rawHash*33+bytes[i])%4294967296 end
    for i=1,math.min(#bytes,24-#j.header) do j.header[#j.header+1]=bytes[i] end
    local encoded=Image.encodeBytes(bytes,1,count,j.read==j.size)
    j.hash=Image.hashUpdate(j.hash,encoded)
    j.pending=Image.pushChunks(j.pending,encoded,j.chunks,A.CHUNK)
    if j.read~=j.size then return end
    j.input:close();j.input=nil
    Image.flushChunks(j.pending,j.chunks)
    local h=j.header
    local sig={137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82}
    for i=1,#sig do assert(h[i]==sig[i],"invalid PNG header") end
    local function u(i) return ((h[i]*256+h[i+1])*256+h[i+2])*256+h[i+3] end
    assert(A.integer(u(17),1,4096) and A.integer(u(21),1,4096),"invalid PNG dimensions")
    drop(j.key)
    local cost=Image.encodedLength(j.size)
    S.entries[j.key]={key=j.key,hash=Image.hashHex(j.hash)..Image.hashHex(j.rawHash),bytes=j.size,
        width=u(17),height=u(21),chunks=j.chunks,checked=A.now(),used=A.now(),cost=cost}
    S.cacheBytes=S.cacheBytes+cost;S.job=nil;evict()
end
local function stateFor(p)
    local id=user(p);local s=S.clients[id]
    if not s then s={player=p,requests={},transfers={},last=0};S.clients[id]=s end
    s.player=p;s.used=A.now();return s
end
function S.request(p,cmd,args)
    if type(args)~="table" or not A.path(args.key) or not allowed(args.key) then return end
    local s=stateFor(p);local now=A.now()
    if now-s.last<100 then return end;s.last=now
    if cmd=="describe" then
        for _,key in ipairs(s.requests) do if key==args.key then return end end
        if #s.requests<4 then s.requests[#s.requests+1]=args.key end
    elseif cmd=="get" then
        local e=S.entries[args.key]
        if not e or e.hash~=args.hash then reply(p,"stale",{key=args.key,hash=args.hash});return end
        for _,t in ipairs(s.transfers) do if t.e.key==args.key then return end end
        if #s.transfers>=2 or not A.integer(args.from,1,#e.chunks) then return end
        e.used=now;s.transfers[#s.transfers+1]={e=e,part=args.from}
    end
end
local function serve(s,now)
    local key=s.requests[1]
    if key then
        if not allowed(key) then table.remove(s.requests,1);return true end
        local e=S.entries[key]
        if e and now-e.checked<A.TTL then
            table.remove(s.requests,1);e.used=now
            reply(s.player,"info",{key=key,hash=e.hash,bytes=e.bytes,width=e.width,height=e.height,error=e.error})
            return true
        elseif not S.job then open(key) end
    end
    local t=s.transfers[1];if not t then return false end
    local e=t.e
    if not allowed(e.key) then table.remove(s.transfers,1);return true end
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
        local ok,err=pcall(pump)
        if not ok then local j=S.job;if j then if j.input then pcall(function()j.input:close()end) end;S.job=nil;failJob(j.key,err) end end
    end
    if not S.lastCleanup or now-S.lastCleanup>=10000 then
        S.lastCleanup=now
        for key,e in pairs(S.entries) do if not allowed(key) or now-e.used>300000 then drop(key) end end
        for id,s in pairs(S.clients) do if now-s.used>180000 then S.clients[id]=nil end end
        if isServer and isServer() and getOnlinePlayers then
            local players=getOnlinePlayers();local online={}
            if players then for i=0,players:size()-1 do online[user(players:get(i))]=true end end
            for id in pairs(S.clients) do if not online[id] then S.clients[id]=nil end end
        end
    end
    local ids={}
    for id,s in pairs(S.clients) do if #s.requests>0 or #s.transfers>0 then ids[#ids+1]=id end end
    table.sort(ids)
    if #ids==0 then return end
    local budget=8
    for i=1,math.min(4,#ids) do
        S.cursor=S.cursor%#ids+1;local s=S.clients[ids[S.cursor]]
        for n=1,math.min(2,budget) do
            budget=budget-1;local ok,sent=pcall(serve,s,now)
            if not ok then print("[WinterHomeAssets] "..tostring(sent));s.requests={};s.transfers={};break end
            if not sent then break end
        end
        if budget<=0 then break end
    end
end
Events.OnClientCommand.Add(function(module,cmd,p,args)if module==A.MODULE then S.request(p,cmd,args) end end)
Events.OnTick.Add(S.tick)
return S
