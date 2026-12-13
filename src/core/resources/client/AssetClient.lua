local A=require "MewrenAssets/AssetCore"
local Image=require "MewrenNotice/Legacy/MNC_LegacyImage"
local C={version=0,refs={},ready={},paths={},textures={},pending={},queue={},disk={}}
WinterHomeAssetClient=C
local DESCRIBE_TIMEOUT_MS=12000
local PART_TIMEOUT_MS=15000
local ERROR_RETRY_MS=30000
local TRANSIENT_RETRY_MS=5000
local SEND_INTERVAL_MS=50
local WRITE_BUDGET_MS=3
local function send(cmd,args)
    local p=getSpecificPlayer and getSpecificPlayer(0);if not p then return false end
    if isClient and isClient() then sendClientCommand(p,A.MODULE,cmd,args)
    else local s=require "MewrenAssets/AssetServer";s.request(p,cmd,args) end
    return true
end
local function read(path)
    local r=getFileReader(A.native(path),false);if not r then return nil end
    local ok,line=pcall(function()return r:readLine()end);pcall(function()r:close()end)
    return ok and line or nil
end
local function marker(path,value)
    local w=assert(getFileWriter(A.native(path),true,false),"cache marker unavailable")
    w:write(value);w:close()
end
local function base(hash) return A.CACHE.."/"..hash end
function C.path(hash)
    if not A.validHash(hash) or not C.ready[hash] then return nil end
    local cached=C.paths[hash]
    if cached then return cached end
    local sep=getFileSeparator()
    local resolved=getMyDocumentFolder()..sep.."Lua"..sep..A.native(base(hash)..".png")
    C.paths[hash]=resolved
    return resolved
end
local function remember(hash,bytes)
    C.disk[hash]={bytes=bytes,used=A.now()}
    C.diskDirty=true
end
local function safeStr(fn)
    if type(fn)~="function" then return "" end
    local ok,v=pcall(fn)
    if ok and v~=nil then return tostring(v) end
    return ""
end
local function refFilePath()
    if C.refFile then return C.refFile end
    local scope="local"
    if isClient and isClient() then
        local parts={
            safeStr(getServerIP),
            safeStr(getServerPort),
            safeStr(getServerName),
            safeStr(function() local w=getWorld and getWorld(); return w and w.getWorld and w:getWorld() or "" end),
            safeStr(function() local o=getServerOptions and getServerOptions(); return o and o.getOption and o:getOption("PublicName") or "" end),
        }
        local raw=table.concat(parts,"|")
        if raw~="||||" then
            scope=Image.hashHex(Image.hashUpdate(Image.hashInit(),raw))
        else
            scope="mp"
        end
    end
    C.refFile=A.CACHE.."/refs_"..scope..".txt"
    return C.refFile
end
local function loadDisk()
    if C.diskLoaded then return end;C.diskLoaded=true
    local r=getFileReader(A.native(A.CACHE.."/index.txt"),false)
    if r then
        pcall(function()
            for i=1,10000 do
                local line=r:readLine();if not line then break end
                local h,b,t=line:match("^(%x+) (%d+) (%d+)$")
                if A.validHash(h) and A.integer(tonumber(b),24,A.MAX_IMAGE) then C.disk[h]={bytes=tonumber(b),used=tonumber(t)} end
            end
        end);pcall(function()r:close()end)
    end
    local rr=getFileReader(A.native(refFilePath()),false)
    if rr then
        pcall(function()
            for i=1,1000 do
                local line=rr:readLine();if not line then break end
                local k,h,b=line:match("^([^\t]+)\t(%x+)\t(%d+)$")
                if k and A.validHash(h) and A.integer(tonumber(b),24,A.MAX_IMAGE) and not C.refs[k] then
                    local bytes=tonumber(b)
                    C.refs[k]={hash=h,bytes=bytes,displayHash=h,displayBytes=bytes,used=0}
                end
            end
        end);pcall(function()rr:close()end)
    end
end
local function saveDisk()
    local w=getFileWriter(A.native(A.CACHE.."/index.txt"),true,false);if not w then return end
    for h,e in pairs(C.disk) do w:write(h.." "..tostring(e.bytes).." "..string.format("%.0f",e.used).."\n") end
    w:close()
    local rw=getFileWriter(A.native(refFilePath()),true,false)
    if rw then
        for k,r in pairs(C.refs) do
            if type(k)=="string" then
                local ph,pb
                if A.validHash(r.hash) and A.integer(r.bytes,24,A.MAX_IMAGE) and (C.ready[r.hash] or C.disk[r.hash]) then
                    ph,pb=r.hash,r.bytes
                elseif A.validHash(r.displayHash) and A.integer(r.displayBytes,24,A.MAX_IMAGE) and (C.ready[r.displayHash] or C.disk[r.displayHash]) then
                    ph,pb=r.displayHash,r.displayBytes
                end
                if ph then rw:write(k.."\t"..ph.."\t"..tostring(pb).."\n") end
            end
        end
        rw:close()
    end
    C.diskDirty=false
end
local function cleanDisk(now)
    loadDisk()
    local active={}
    for _,r in pairs(C.refs) do
        if r.hash then active[r.hash]=true end
        if r.displayHash then active[r.displayHash]=true end
    end
    local total,rows=0,{}
    for h,e in pairs(C.disk) do total=total+e.bytes;rows[#rows+1]={h=h,e=e} end
    table.sort(rows,function(a,b)return a.e.used<b.e.used end)
    local n=0
    for _,row in ipairs(rows) do
        if n>=4 then break end
        local h,e=row.h,row.e
        if not active[h] and not C.pending[h] and now-e.used>60000 and (total>128*1024*1024 or now-e.used>30*86400000) then
            local ok=pcall(function()
                marker(base(h)..".txt","")
                local w=assert(getFileOutput(A.native(base(h)..".png")));w:close()
            end)
            if ok then
                C.disk[h]=nil;C.ready[h]=nil;C.paths[h]=nil;C.textures[h]=nil
                total=total-e.bytes;C.diskDirty=true;n=n+1
            end
        end
    end
    if C.diskDirty then pcall(saveDisk) end
end
local function hit(h,bytes)
    if C.ready[h] then local e=C.disk[h];if not e or A.now()-e.used>60000 then remember(h,bytes) end;return true end
    if read(base(h)..".txt")~=h then return false end
    local input=getFileInput(A.native(base(h)..".png"));if not input then return false end
    local size=input:available();input:close()
    if size~=bytes then return false end
    C.ready[h]=true;remember(h,bytes);C.version=C.version+1;return true
end
local function textureForHash(h)
    if not h then return nil end
    local cached=C.textures[h]
    if cached then return cached end
    local path=C.path(h)
    local tex=path and getTexture(path) or nil
    if tex then C.textures[h]=tex end
    return tex
end
function C.prefetch(scope,name)
    if type(name)~="string" or name=="" then return end
    local key=A.key(scope,name);if not key then return end
    loadDisk()
    local now=A.now();local ref=C.refs[key]
    if not ref then ref={used=now,prefetch=true,prefetchTries=0};C.refs[key]=ref
    else ref.used=now;ref.prefetch=true;ref.prefetchTries=0 end
end
function C.pruneScope(scope,activeNames)
    if type(scope)~="string" or not A.ROOT[scope] or type(activeNames)~="table" then return end
    loadDisk()
    local keep={}
    for _,name in ipairs(activeNames) do
        local key=A.key(scope,name)
        if key then keep[key]=true end
    end
    local prefix=scope.."/"
    local changed=false
    for key in pairs(C.refs) do
        if key:sub(1,#prefix)==prefix and not keep[key] then
            for h,p in pairs(C.pending) do if p.key==key then C.pending[h]=nil end end
            for i=#C.queue,1,-1 do
                local j=C.queue[i]
                if j.key==key then
                    if j.writer then pcall(function()j.writer:close()end) end
                    table.remove(C.queue,i)
                end
            end
            C.refs[key]=nil;changed=true
        end
    end
    if changed then C.diskDirty=true;C.version=C.version+1 end
end
function C.lookup(scope,name)
    local key=A.key(scope,name);if not key then return nil end
    loadDisk()
    local now=A.now();local ref=C.refs[key]
    if not ref then ref={used=now};C.refs[key]=ref end
    ref.used=now
    if ref.hash and hit(ref.hash,ref.bytes) then
        if not ref.displayHash then ref.displayHash=ref.hash;ref.displayBytes=ref.bytes end
        return ref.hash
    end
    if ref.displayHash and hit(ref.displayHash,ref.displayBytes) then
        return ref.displayHash
    end
end
function C.texture(scope,name)
    local key=A.key(scope,name);if not key then return nil end
    local h=C.lookup(scope,name)
    local ref=C.refs[key]
    if h then
        local tex=textureForHash(h)
        if tex then
            if ref and h==ref.hash then
                ref.displayHash=h;ref.displayBytes=ref.bytes;ref.displayTexture=tex
            elseif ref and not ref.displayTexture then
                ref.displayTexture=tex
            end
            return tex
        end
    end
    if ref and ref.displayHash and hit(ref.displayHash,ref.displayBytes) then
        local fallback=textureForHash(ref.displayHash) or ref.displayTexture
        if fallback then return fallback end
    end
    return ref and ref.displayTexture or nil
end
local function receive(cmd,a)
    if type(a)~="table" then return end
    if cmd=="invalidate" then
        local scope=a.scope
        if type(scope)~="string" or not A.ROOT[scope] then return end
        local prefix=scope.."/"
        for h,p in pairs(C.pending) do
            if type(p.key)=="string" and p.key:sub(1,#prefix)==prefix then
                C.pending[h]=nil
            end
        end
        for i=#C.queue,1,-1 do
            local j=C.queue[i]
            if type(j.key)=="string" and j.key:sub(1,#prefix)==prefix then
                if j.writer then pcall(function()j.writer:close()end) end
                table.remove(C.queue,i)
            end
        end
        for key,r in pairs(C.refs) do
            if key:sub(1,#prefix)==prefix then
                r.checked=nil;r.asked=nil;r.retry=nil;r.hash=nil;r.bytes=nil
            end
        end
        return
    elseif cmd=="reloadResult" then
        C.reloadSeq=(C.reloadSeq or 0)+1
        C.lastReloadOk=a.ok==true
        C.lastReloadAt=A.now()
        C.lastReloadScope=a.scope
        C.lastReloadReason=a.reason
        C.version=C.version+1
        return
    end
    if type(a.key)~="string" then return end
    local r=C.refs[a.key];if not r then return end
    local now=A.now()
    if cmd=="info" then
        r.asked=nil;r.checked=now
        if a.error then
            r.hash=nil
            if a.removed==true then
                for h,p in pairs(C.pending) do
                    if p.key==a.key then C.pending[h]=nil end
                end
                for i=#C.queue,1,-1 do
                    local j=C.queue[i]
                    if j.key==a.key then
                        if j.writer then pcall(function()j.writer:close()end) end
                        table.remove(C.queue,i)
                    end
                end
                r.checked=nil;r.displayHash=nil;r.displayBytes=nil;r.displayTexture=nil;r.retry=now+ERROR_RETRY_MS;r.prefetch=nil;C.diskDirty=true
            else
                -- Keep previous displayTexture visible during transient server read failures and retry quickly.
                r.checked=nil;r.retry=now+TRANSIENT_RETRY_MS
                if r.prefetch then
                    r.prefetchTries=(r.prefetchTries or 0)+1
                    if r.prefetchTries>=3 then r.prefetch=nil end
                end
            end
            C.version=C.version+1
            return
        end
        assert(A.validHash(a.hash) and A.integer(a.bytes,24,A.MAX_IMAGE)
            and A.integer(a.width,1,4096) and A.integer(a.height,1,4096))
        if r.hash~=a.hash or r.bytes~=a.bytes then C.version=C.version+1;C.diskDirty=true end
        r.hash=a.hash;r.bytes=a.bytes;r.retry=nil
        if hit(r.hash,r.bytes) then
            r.displayHash=r.hash;r.displayBytes=r.bytes
            r.prefetch=nil;r.prefetchTries=0
        end
    elseif cmd=="stale" then
        if r.hash==a.hash then
            r.checked=nil;r.hash=nil;r.asked=nil
            local p=C.pending[a.hash]
            if p and p.key==a.key then C.pending[a.hash]=nil end
            C.version=C.version+1
        end
    else
        local h=a.hash;local p=A.validHash(h) and C.pending[h]
        if not p or p.key~=a.key or p.queued then return end
        if cmd=="begin" then
            assert(a.bytes==p.bytes and a.parts==p.count)
            p.last=now
        elseif cmd=="part" then
            assert(A.integer(a.part,1,p.count))
            local expected=math.min(A.CHUNK,Image.encodedLength(p.bytes)-(a.part-1)*A.CHUNK)
            assert(type(a.data)=="string" and #a.data==expected and a.data:match("^[%w+/=]+$"))
            p.parts[a.part]=a.data;p.last=now
        elseif cmd=="end" then
            for i=1,p.count do if not p.parts[i] then return end end
            p.queued=true;p.part=1;p.read=0;p.hash=Image.hashInit();p.raw=Image.hashInit()
            C.queue[#C.queue+1]=p
        end
    end
end
function C.receive(cmd,a)
    local ok,err=pcall(receive,cmd,a);if not ok then print("[WinterHomeAssets] Invalid packet: "..tostring(err)) end
end
local function writeStep()
    local start=A.now()
    for step=1,3 do
        local j=C.queue[1];if not j then return end
        local ok,err=pcall(function()
            if not j.writer then
                marker(base(j.id)..".txt","")
                j.writer=assert(getFileOutput(A.native(base(j.id)..".png")),"image cache unavailable")
            end
            local part=j.parts[j.part]
            local bytes=Image.decodeToByteString(part,1,#part)
            j.hash=Image.hashUpdate(j.hash,part)
            for i=1,#bytes do j.raw=(j.raw*33+string.byte(bytes,i))%4294967296 end
            if j.writer.writeBytes then j.writer:writeBytes(bytes)
            else for i=1,#bytes do j.writer:write(string.byte(bytes,i)) end end
            j.read=j.read+#bytes;j.part=j.part+1
            if j.part>j.count then
                assert(j.read==j.bytes and Image.hashHex(j.hash)..Image.hashHex(j.raw)==j.id,"checksum mismatch")
                j.writer:close();j.writer=nil
                local input=assert(getFileInput(A.native(base(j.id)..".png")))
                local size=input:available();input:close();assert(size==j.bytes,"cache readback mismatch")
                marker(base(j.id)..".txt",j.id)
                C.ready[j.id]=true;remember(j.id,j.bytes);C.version=C.version+1
                local r=C.refs[j.key]
                if r and r.hash==j.id then
                    r.displayHash=j.id;r.displayBytes=j.bytes
                    r.prefetch=nil;r.prefetchTries=0
                end
                C.pending[j.id]=nil;table.remove(C.queue,1)
            end
        end)
        if not ok then
            if j.writer then pcall(function()j.writer:close()end) end
            C.pending[j.id]=nil;table.remove(C.queue,1)
            local r=C.refs[j.key]
            if r then
                r.retry=A.now()+ERROR_RETRY_MS
                if r.prefetch then
                    r.prefetchTries=(r.prefetchTries or 0)+1
                    if r.prefetchTries>=3 then r.prefetch=nil end
                end
            end
            print("[WinterHomeAssets] Cache failed: "..tostring(err))
            return
        end
        if A.now()-start>=WRITE_BUDGET_MS then return end
    end
end
function C.tick()
    local player=getSpecificPlayer and getSpecificPlayer(0);if not player then return end
    local now=A.now()
    writeStep()
    if not C.cleaned or now-C.cleaned>=10000 then C.cleaned=now;pcall(cleanDisk,now) end
    if C.lastSend and now>=C.lastSend and now-C.lastSend<SEND_INTERVAL_MS then return end
    local n,asked=0,0
    for h,p in pairs(C.pending) do
        n=n+1
        if not p.queued and now-p.last>PART_TIMEOUT_MS then
            if p.retries>=3 then
                C.pending[h]=nil
                local r=C.refs[p.key]
                if r then
                    r.retry=now+ERROR_RETRY_MS
                    if r.prefetch then
                        r.prefetchTries=(r.prefetchTries or 0)+1
                        if r.prefetchTries>=3 then r.prefetch=nil end
                    end
                end
            else
                local from=1;while from<=p.count and p.parts[from] do from=from+1 end
                if from>p.count then C.receive("end",{key=p.key,hash=h})
                else p.retries=p.retries+1;p.last=now;send("get",{key=p.key,hash=h,from=from});C.lastSend=now;return end
            end
        end
    end
    for key,r in pairs(C.refs) do
        if r.asked and now-r.asked<DESCRIBE_TIMEOUT_MS then asked=asked+1 end
    end
    local ordered={}
    for key,r in pairs(C.refs) do
        if now-r.used<15000 or r.prefetch then ordered[#ordered+1]={key=key,r=r} end
    end
    table.sort(ordered,function(a,b)return a.r.used>b.r.used end)
    for _,v in ipairs(ordered) do
        local key,r=v.key,v.r
        if (not r.retry or now>=r.retry) then
            if not r.checked and (not r.asked or now-r.asked>=DESCRIBE_TIMEOUT_MS) and asked<6 then
                if r.asked and now-r.asked>=DESCRIBE_TIMEOUT_MS and r.prefetch then
                    r.prefetchTries=(r.prefetchTries or 0)+1
                    if r.prefetchTries>=3 then r.prefetch=nil;r.asked=nil end
                end
                if now-r.used<15000 or r.prefetch then
                    r.asked=now;send("describe",{key=key});C.lastSend=now;return
                end
            elseif r.hash and not C.ready[r.hash] and not C.pending[r.hash] and n<3 and not hit(r.hash,r.bytes) then
                local h=r.hash;C.pending[h]={id=h,key=key,bytes=r.bytes,count=math.ceil(Image.encodedLength(r.bytes)/A.CHUNK),parts={},last=now,retries=0}
                send("get",{key=key,hash=h,from=1});C.lastSend=now;return
            elseif r.prefetch and r.checked and (not r.hash or C.ready[r.hash]) then
                r.prefetch=nil
            end
        end
    end
end
function C.requestReload(scope)
    return send("reload",{scope=type(scope)=="string" and scope or "all"})
end
function C.reset()
    for _,j in ipairs(C.queue) do if j.writer then pcall(function()j.writer:close()end) end end
    if C.diskDirty then pcall(saveDisk) end
    C.refs={};C.ready={};C.paths={};C.textures={};C.pending={};C.queue={};C.diskLoaded=nil;C.refFile=nil;C.lastSend=nil;C.version=C.version+1
end
Events.OnServerCommand.Add(function(module,cmd,args)if module==A.MODULE then C.receive(cmd,args) end end)
local tick=Events.OnTickEvenPaused or Events.OnTick;tick.Add(C.tick)
if Events.OnDisconnect then Events.OnDisconnect.Add(C.reset) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(C.reset) end
return C
