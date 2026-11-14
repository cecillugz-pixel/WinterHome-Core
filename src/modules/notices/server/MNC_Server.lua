if isClient and isClient() then return end
require "MewrenNotice/MNC_Core"
require "MewrenNotice/MNC_JSON"
MNC_Server=MNC_Server or {}
local S=MNC_Server;local K=MNC_Core
local Image=require "MewrenNotice/Legacy/MNC_LegacyImage"
if S.loaded then return end
S.loaded=true;S.imageEntries={};S.clients={};S.cursor=0;S.lastPoll=0;S.serial=0
local finishRefreshes
local function read(path,limit,bundled)
    local reader
    local ok,value=pcall(function()
        if bundled then reader=getModFileReader("Mewren_ActivityCenter",K.nativePath("media/MewrenNotice/defaults/"..path),false)
        else reader=getFileReader(K.nativePath(K.ROOT.."/"..path),false) end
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
    return value
end
local function write(path,text)
    local writer
    local ok,written=pcall(function()
        writer=getFileWriter(K.nativePath(K.ROOT.."/"..path),true,false)
        if not writer then return false end
        writer:write(text)
        return true
    end)
    local closed=true
    if writer then closed=pcall(function()writer:close()end) end
    if not ok or not written or not closed then return false,"File not writable: "..path end
    if read(path,K.MAX_DOCUMENT)~=text then return false,"File write verification failed: "..path end
    return true
end
local function log(message)
    if message~=S.lastError then print("[MewrenNotice] "..tostring(message));S.lastError=message end
end
function S.bootstrap()
    if S.started then return true end
    -- Never seed defaults on top of the owner's old announcement collection.
    -- Moving the whole old directory to MewrenActivityCenter/notices is safe:
    -- on next restart the new tree takes precedence; old files stay intact.
    if not read("index.json",65536) then
        local legacy=getFileReader(K.nativePath("MewrenNotice/index.json"),false)
        if legacy then
            pcall(function()legacy:close()end)
            K.ROOT="MewrenNotice"
            print("[MewrenNotice] Using legacy data in MewrenNotice; copy it to MewrenActivityCenter/notices to migrate")
        end
    end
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
    if not read("index.json",65536) then
        if not seed("index.json",read("index.json",65536,true)) then return false,S.bootstrapError end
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
    local java=listFilesInZomboidLuaDirectory(K.nativePath(K.ROOT.."/"..folder))
    local files={}
    if java then for i=0,java:size()-1 do
        local name=java:get(i)
        if name~="_directory.txt" and K.validName(name) and (name:lower():match("%.md$") or name:lower():match("%.txt$")) then files[#files+1]=name end
    end end
    K.sort(files,K.numericLess);return files
end
function S.startScan()
    if S.scan then return true end
    if not S.bootstrap() then return false,"storage_unavailable" end
    local ok,result=pcall(function()
        local text=assert(read("index.json",65536),"Missing index.json")
        return {index=validate(MNC_JSON.decode(text)),signature=K.hash(text)}
    end)
    S.lastPoll=K.now()
    if not ok then log(result);return false,"config_error" end
    local categories,categoryIDs=K.noticeNavigation(result.index.categories)
    S.scan={index=result.index,categories=categories,categoryIDs=categoryIDs,docs={},images={},imageNames={},imageSeen={},docCursor=1,
        categoryCursor=1,fileCursor=1,textBytes=0,imageBytes=0,imageCursor=1,signature={result.signature}}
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
local function imageDescriptors(images)
    local result={}
    for _,img in ipairs(images) do result[#result+1]={name=img.name,hash=img.hash,bytes=img.bytes,width=img.width,height=img.height} end
    return result
end
local function availableImages(scan)
    local result={}
    for _,name in ipairs(scan.imageNames) do
        local image=S.imageEntries[name]
        if image then result[#result+1]=image end
    end
    return result
end
local function publish(scan,images,imagesOnly)
    local signature={}
    for _,part in ipairs(scan.signature) do signature[#signature+1]=part end
    local textRev=K.hash(table.concat(signature,"|"))
    for _,img in ipairs(images) do signature[#signature+1]=img.name..":"..img.hash end
    local revision=K.hash(table.concat(signature,"|"))
    if S.snapshot and S.snapshot.rev==revision then return end
    S.imageSeq=(S.imageSeq or 0)+1
    local snap={sid=S.sid,rev=revision,imageSeq=S.imageSeq,textRev=textRev,categories=scan.categories,recent=scan.index.recent,
        docs=scan.docs,images=images}
    snap.descriptors={};snap.byId={};snap.imageByHash={}
    for _,doc in ipairs(snap.docs) do
        snap.byId[doc.id]=doc
        snap.descriptors[#snap.descriptors+1]={id=doc.id,title=doc.title,category=doc.category,hash=doc.hash,parts=#doc.chunks}
    end
    for _,img in ipairs(snap.images) do snap.imageByHash[img.hash]=img end
    S.snapshot=snap;S.index=scan.index;S.lastError=nil
    for _,state in pairs(S.clients) do
        if imagesOnly then
            -- Original NBServer.publishImageManifest rule: an image update
            -- must never replace a full text job that is still in flight.
            state.manifest={sid=snap.sid,rev=snap.rev,imageSeq=snap.imageSeq,textRev=snap.textRev,images=imageDescriptors(images)}
        else state.manifest=nil;S.queueSnapshot(state) end
    end
    if not imagesOnly then print("[MewrenNotice] Notices updated: "..tostring(#snap.docs).." documents") end
end
local function appendImageName(scan,name)
    if scan.imageSeen[name] then return end
    scan.imageSeen[name]=true
    if #scan.imageNames<20 then scan.imageNames[#scan.imageNames+1]=name
    else log("Notice image count exceeded; image skipped: "..name) end
end
local function appendEventImages(scan)
    for _,row in ipairs(MACE_Content and MACE_Content.get and MACE_Content.get() or {}) do
        if row.visible~=false then
            local body=type(row.body)=="table" and row.body.CN or row.body
            for _,name in ipairs(K.imageNames(body or "")) do appendImageName(scan,name) end
        end
    end
    if MAT_Server and MAT_Server.imageBodies then
        for _,body in ipairs(MAT_Server.imageBodies()) do
            for _,name in ipairs(K.imageNames(body)) do appendImageName(scan,name) end
        end
    end
    -- Preserve the priority of pre-existing articles and tasks when close to
    -- the 20-image shared cap; posters are additional image consumers.
    if MACE_Server and MACE_Server.bannerImageNames then
        for _,name in ipairs(MACE_Server.bannerImageNames()) do appendImageName(scan,name) end
    end
end
function S.eventImagesChanged()
    if not S.textScan then return end
    local prior=S.textScan
    local scan={index=prior.index,categories=prior.categories,docs=prior.docs,signature=prior.signature,
        noticeImageNames=prior.noticeImageNames,imageNames={},imageSeen={},imageCursor=1,imageBytes=0}
    for _,name in ipairs(prior.noticeImageNames or {}) do appendImageName(scan,name) end
    appendEventImages(scan)
    S.textScan=scan
    publish(scan,availableImages(scan),true)
    if not S.imageScan then S.imageScan=scan else S.nextImageScan=scan end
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
    -- Original refreshSnapshot publishes text independently of image encoding.
    -- The current index/four-card navigation is the adapter around that flow.
    scan.noticeImageNames={}
    for _,name in ipairs(scan.imageNames) do scan.noticeImageNames[#scan.noticeImageNames+1]=name end
    appendEventImages(scan)
    S.textScan=scan
    publish(scan,availableImages(scan),false)
    S.scan=nil
    if not S.imageScan then S.imageScan=scan else S.nextImageScan=scan end
    if S.refreshAgain then
        S.refreshAgain=nil
        local ok,started,reason=pcall(S.startScan)
        if not ok or not started then finishRefreshes(ok and reason or "config_error") end
    else finishRefreshes() end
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

    local state = MNC_Server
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


-- DJB2 over raw PNG bytes, used only for detecting whether a file changed.
-- Existing image.hash remains the hash of Base64 (wire compatibility).
local function rawHashUpdate(hash,bytes)
    for i=1,#bytes do hash=(hash*33+bytes[i])%4294967296 end
    return hash
end
local function finishImage(scan)
    local job=scan.imageJob
    if job.input then job.input:close();job.input=nil end
    Image.flushChunks(job.pending,job.chunks)
    local head=job.header
    local function number(at) return ((head[at]*256+head[at+1])*256+head[at+2])*256+head[at+3] end
    local png={137,80,78,71,13,10,26,10}
    local valid=#head>=24
    for i=1,8 do if head[i]~=png[i] then valid=false end end
    if valid then
        local width,height=number(17),number(21)
        if width>0 and height>0 and width<=4096 and height<=4096 then
            S.imageEntries[job.name]={name=job.name,hash=Image.hashHex(job.hash),bytes=job.read,
                width=width,height=height,chunks=job.chunks,
                rawHash=Image.hashHex(job.rawHash)}
        else valid=false end
    end
    if not valid then S.imageEntries[job.name]=nil;log("Invalid PNG: "..job.name) end
    scan.imageJob=nil;scan.imageCursor=scan.imageCursor+1
end
local function openImageJob(scan,name,mode,previous)
    local input=getFileInput(K.nativePath(K.ROOT.."/images/"..name))
    if not input then S.imageEntries[name]=nil;scan.imageCursor=scan.imageCursor+1;log("Missing image: "..name);return nil end
    local size=input:available()
    if size<=0 or size>K.MAX_IMAGE or scan.imageBytes+size>K.MAX_TOTAL_IMAGES then
        input:close();S.imageEntries[name]=nil;scan.imageCursor=scan.imageCursor+1;log("Image size limit exceeded: "..name);return nil
    end
    scan.imageBytes=scan.imageBytes+size
    -- Reuse cached base64 only after reading the actual bytes. Same filename
    -- and same byte count are NOT sufficient to determine cache validity.
    local job={input=input,name=name,size=size,read=0,rawHash=Image.hashInit(),
        mode=mode or "encode",previous=previous}
    if job.mode=="encode" then
        job.hash=Image.hashInit();job.pending="";job.chunks={};job.header={}
    end
    scan.imageJob=job
    return job
end
local function pumpImageEncode()
    local scan=S.imageScan;if not scan then return end
    local name=scan.imageNames[scan.imageCursor]
    if not name then
        if S.textScan then publish(S.textScan,availableImages(S.textScan),true) end
        S.imageScan=S.nextImageScan;S.nextImageScan=nil;return
    end
    local job=scan.imageJob
    if not job then
        local previous=S.imageEntries[name]
        local shouldVerify=previous and previous.rawHash~=nil
        job=openImageJob(scan,name,shouldVerify and "verify" or "encode",previous)
        if not job then return end
        -- If the image size changed, there is no use in verifying an old hash.
        if shouldVerify and job.size~=previous.bytes then
            job.mode="encode";job.hash=Image.hashInit();job.pending="";job.chunks={};job.header={}
        end
    end
    local count=math.min(1536,job.size-job.read)
    local bytes={}
    local got=readImageBatch(job,bytes,count)
    assert(got==count,"Image read interrupted: "..job.name)
    job.rawHash=rawHashUpdate(job.rawHash,bytes)
    if job.mode=="encode" then
        for i=1,math.min(got,24-#job.header) do job.header[#job.header+1]=bytes[i] end
        local produced=Image.encodeBytes(bytes,1,got,job.read==job.size)
        job.hash=Image.hashUpdate(job.hash,produced)
        job.pending=Image.pushChunks(job.pending,produced,job.chunks,K.IMAGE_CHUNK)
        if job.read==job.size then finishImage(scan) end
    elseif job.read==job.size then
        local previous=job.previous
        local same=previous and previous.bytes==job.size
            and previous.rawHash==Image.hashHex(job.rawHash)
        job.input:close();job.input=nil
        if same then
            -- Content unchanged: zero base64 re-encode and zero manifest churn.
            scan.imageJob=nil;scan.imageCursor=scan.imageCursor+1
        else
            -- Changed PNG: a second pass encodes the verified new content. This
            -- is intentionally done only on changed/new pictures.
            scan.imageBytes=scan.imageBytes-job.size
            scan.imageJob=nil
            openImageJob(scan,job.name,"encode",nil)
        end
    end
end
local function nextText(state)
    local job=state.text;if not job then return false end
    local snap=job.snapshot
    if job.phase=="begin" then
        local images={}
        for _,img in ipairs(snap.images) do images[#images+1]={name=img.name,hash=img.hash,bytes=img.bytes,width=img.width,height=img.height} end
        reply(state.player,"begin",{token=job.token,sequence=job.sequence,sid=snap.sid,rev=snap.rev,imageSeq=snap.imageSeq,textRev=snap.textRev,categories=snap.categories,
            recent=snap.recent,docs=snap.descriptors,images=images,refreshId=job.refreshId})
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
local function nextImage(state)
    if state.manifest then reply(state.player,"images",state.manifest);state.manifest=nil;return true end
    local jobs=state.images or {};local job=jobs[1];if not job then return false end
    local img=job.image
    if not job.began then
        reply(state.player,"imageBegin",{sid=S.sid,hash=img.hash,bytes=img.bytes,parts=#img.chunks,codec="base64"})
        job.began=true;return true
    end
    if job.part<=#img.chunks then
        reply(state.player,"imagePart",{sid=S.sid,hash=img.hash,part=job.part,data=img.chunks[job.part]})
        job.part=job.part+1
    else reply(state.player,"imageEnd",{sid=S.sid,hash=img.hash});table.remove(jobs,1) end
    return true
end
function S.request(player,command,args)
    args=type(args)=="table" and args or {}
    local user=username(player);local state=S.clients[user]
    if not state then state={player=player,images={}};S.clients[user]=state end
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
            S.startScan()
        end
    elseif command=="image" and S.snapshot and type(args.hash)=="string" then
        local img=S.snapshot.imageByHash[args.hash];if not img or #state.images>=4 then return end
        for _,job in ipairs(state.images) do if job.image.hash==img.hash then return end end
        local from=tonumber(args.from) or 1
        if from~=math.floor(from) or from<1 or from>#img.chunks then return end
        state.images[#state.images+1]={image=img,part=from}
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
                if S.scan and S.scan.imageJob and S.scan.imageJob.input then pcall(function()S.scan.imageJob.input:close()end) end
                S.scan=nil;S.refreshAgain=nil;log(err);finishRefreshes("config_error");break
            end
            if not S.scan or K.now()-began>=2 then break end
        end
    end
    if S.imageScan then
        local ok,err=pcall(pumpImageEncode)
        if not ok then
            local job=S.imageScan and S.imageScan.imageJob
            if job and job.input then pcall(function()job.input:close()end) end
            if job then S.imageEntries[job.name]=nil;S.imageScan.imageCursor=S.imageScan.imageCursor+1;S.imageScan.imageJob=nil end
            log(err)
        end
    end
    if isServer and isServer() and getOnlinePlayers and (not S.lastCleanup or K.now()-S.lastCleanup>=10000) then
        S.lastCleanup=K.now()
        local players=getOnlinePlayers();local online={}
        if players then for i=0,players:size()-1 do online[username(players:get(i))]=true end end
        for user in pairs(S.clients) do if not online[user] then S.clients[user]=nil end end
    end
    local users={};for user,state in pairs(S.clients) do if state.text or state.manifest or #state.images>0 then users[#users+1]=user end end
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
            local ok,sent=pcall(function()if nextText(state) then return true end;return nextImage(state) end)
            if not ok then
                state.text=nil;state.images={}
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
local configTickEvent=Events.OnTickEvenPaused or Events.OnTick
configTickEvent.Add(S.tick)
Events.OnClientCommand.Add(function(module,command,player,args)
    if module==K.MODULE then S.request(player,command,args) end
end)
return S
