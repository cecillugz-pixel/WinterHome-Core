require "MewrenNotice/MNC_Core"
require "MewrenNotice/MNC_Markdown"
MewrenNoticeClient=MewrenNoticeClient or {}
local C=MewrenNoticeClient;local K=MNC_Core
local Image=require "MewrenNotice/Legacy/MNC_LegacyImage"
local Legacy=require "MewrenNotice/Legacy/MNC_LegacyCore"
if C.loaded then return end
C.loaded=true;C.imageVersion=0;C.imageReady={};C.imagePending={};C.imageQueue={};C.imageRequests={};C.imageRetries={};C.imageFailedUntil={}
function C.finishRefresh(id,code)
    if not C.refreshing or C.refreshing.id~=id then return end
    C.refreshing=nil
    local names={updated="RefreshUpdated",current="RefreshCurrent",busy="RefreshBusy",
        timeout="RefreshTimeout",config_error="RefreshConfigError",sync_failed="RefreshFailed",
        storage_unavailable="StorageUnavailable"}
    local message=K.text(names[code] or "RefreshFailed")
    if code~="updated" and code~="current" then C.error=message end
    if C.window then C.window.feedback=message end
end
local function readText(path)
    local reader=getFileReader(K.nativePath(path),false);if not reader then return nil end
    local lines={};local ok=pcall(function()
        while #lines<1000 do local line=reader:readLine();if not line then break end;lines[#lines+1]=line end
    end)
    pcall(function()reader:close()end);return ok and table.concat(lines,"\n") or nil
end
local function cacheBase(hash)
    return K.ROOT.."/cache/"..K.hash(C.snapshot and C.snapshot.sid or "local").."_"..hash
end
local function cachePath(hash) return cacheBase(hash)..".png" end
function C.imagePath(hash)
    local sep=getFileSeparator()
    local path=getMyDocumentFolder()..sep.."Lua"..sep..cachePath(hash):gsub("/",function()return sep end)
    -- Original NBImageCache.cacheBasePath: colors can be guarded; native
    -- command substrings that parse arguments cannot. Keep the alt text.
    local hazard=Legacy.findCommandHazard(path)
    if hazard then
        if not C.pathWarning then print("[MewrenNotice] Image path unsupported by RichText: "..hazard);C.pathWarning=true end
        return nil
    end
    return path
end
-- Navigation is local UI metadata, independent of authoritative server articles.
local reader
local ok,index=pcall(function()
    reader=getModFileReader("Mewren_ActivityCenter",K.nativePath("media/MewrenNotice/defaults/index.json"),false)
    assert(reader,"Notice navigation resource unavailable")
    local lines={}
    while true do
        local line=reader:readLine();if line==nil then break end
        lines[#lines+1]=line;assert(#lines<=1000,"Notice navigation resource too large")
    end
    return MNC_JSON.decode(table.concat(lines,"\n"))
end)
if reader then pcall(function()reader:close()end) end
C.localIndex=ok and type(index)=="table" and index or {categories={},recent={}}
function C.uiCategories()
    return (K.noticeNavigation(C.snapshot and C.snapshot.categories or C.localIndex.categories or {}))
end
function C.uiRecent()
    return C.snapshot and C.snapshot.recent or C.localIndex.recent or {}
end
-- Virtual articles keep independent IDs/hashes while source files and the
-- server's existing text protocol remain intact.
function C.rebuildArticles()
    C.viewDocs={};C.viewById={};C.daysBySource={};C.sectionsBySource={}
    local updates={}
    local function addSection(doc,row,list)
        list[#list+1]=row;C.viewById[row.id]=row
        local sections=C.sectionsBySource[doc.id]
        if not sections then sections={};C.sectionsBySource[doc.id]=sections end
        sections[#sections+1]=row
        if C.reads and not C.reads[row.id] and C.reads[doc.id]==doc.hash then
            C.reads[row.id]=row.hash;C.readSavePending=true
        end
    end
    for _,doc in ipairs(C.snapshot and C.snapshot.docs or {}) do
        local days=doc.category=="updates" and MNC_Markdown.splitUpdates(doc.text) or {}
        local chapters=(doc.category=="settings" or doc.category=="guide") and MNC_Markdown.splitHeadings(doc.text) or {}
        if #days>0 then
            local sourceDays={};C.daysBySource[doc.id]=sourceDays
            for _,day in ipairs(days) do
                local row={id=doc.id.."@"..tostring(day.order),sourceId=doc.id,category=doc.category,
                    title=day.title,date=day.date,order=day.order,body=day.text,
                    text="**"..day.title.."**\n\n"..day.text,hash=K.hash(day.text)}
                sourceDays[#sourceDays+1]=row;addSection(doc,row,updates)
            end
        elseif #chapters>0 then
            for _,chapter in ipairs(chapters) do
                addSection(doc,{id=doc.id.."@h_"..chapter.key,sourceId=doc.id,
                    category=doc.category,title=chapter.title,text=chapter.text,
                    hash=K.hash(chapter.text)},C.viewDocs)
            end
        else
            C.viewDocs[#C.viewDocs+1]=doc;C.viewById[doc.id]=doc
        end
    end
    K.sort(updates,function(a,b)return a.order==b.order and a.id<b.id or a.order>b.order end)
    for _,row in ipairs(updates) do C.viewDocs[#C.viewDocs+1]=row end
end
function C.articles(category)
    local source=C.viewDocs or (C.snapshot and C.snapshot.docs) or {}
    if not category then return source end
    local result={}
    for _,doc in ipairs(source) do if doc.category==category then result[#result+1]=doc end end
    return result
end
function C.article(id)
    return C.viewById and C.viewById[id] or C.snapshot and C.snapshot.byId[id]
end
function C.resolveArticle(id)
    return C.sectionsBySource and C.sectionsBySource[id] and C.sectionsBySource[id][1] or C.article(id)
end
function C.recentOverview()
    if not C.snapshot then return {date="",text=C.error or K.text("Loading")} end
    local latest
    for _,doc in ipairs(C.articles("updates")) do
        if doc.order and (not latest or doc.order>latest.order) then latest=doc end
    end
    if latest then return {date=latest.date,title=latest.title,text=latest.body,article=latest.id} end
    local recent=C.uiRecent()
    local doc=recent.article and C.resolveArticle(recent.article)
    if not doc then doc=C.articles("updates")[1] end
    if not doc then return {date="",text=K.text("NoPublishedUpdates")} end
    return {date="",text=doc.text,article=doc.id}
end
function C.send(command,args)
    local player=getSpecificPlayer and getSpecificPlayer(0);if not player then return false end
    if isClient and isClient() then sendClientCommand(player,K.MODULE,command,args or {});return true end
    if not MNC_Server then
        local ok,err=pcall(require,"MewrenNotice/MNC_Server")
        if not ok then print("[MewrenNotice] Local server unavailable: "..tostring(err));return false end
    end
    if MNC_Server then MNC_Server.request(player,command,args or {});return true end
    return false
end
function C.refresh()
    if C.refreshing then return false end
    C.refreshSerial=(C.refreshSerial or 0)%2147483647+1
    local id=C.refreshSerial
    C.refreshing={id=id,started=K.now(),revision=C.snapshot and C.snapshot.rev}
    C.error=nil;C.resyncCount=0;C.nextSyncRetry=nil
    if C.window then C.window.feedback=K.text("RefreshRequested") end
    if not C.send("refresh",{requestId=id,rev=C.snapshot and C.snapshot.rev or ""}) then
        C.finishRefresh(id,"sync_failed")
    end
    return true
end
function C.request(force)
    if not force and C.lastRequest and K.now()-C.lastRequest<1000 then return end
    C.lastRequest=K.now();C.send("get",{rev=(not force and not C.pending and C.snapshot) and C.snapshot.rev or ""})
end
local function loadReads(sid)
    if C.readSid==sid then return end
    C.readSid=sid;C.reads={}
    local text=readText(K.ROOT.."/read_"..sid..".txt") or ""
    for line in (text.."\n"):gmatch("([^\n]*)\n") do
        local id,hash=line:match("^([^|]+)|([%da-f]+)$")
        if id and #hash==8 then C.reads[id]=hash end
    end
end
function C.isUnread(id)
    local sections=C.sectionsBySource and C.sectionsBySource[id]
    if sections then
        for _,section in ipairs(sections) do if (C.reads or {})[section.id]~=section.hash then return true end end
        return false
    end
    local doc=C.article(id)
    return doc~=nil and (C.reads or {})[id]~=doc.hash
end
function C.hasUnread()
    for _,doc in ipairs(C.articles()) do if C.isUnread(doc.id) then return true end end
    return false
end
function C.showUnread(id)
    return K.Settings.showUnreadIndicators() and C.isUnread(id)
end
-- Adapted from NBClient.writeReadState/maintenance: failed disk writes stay
-- pending and retry, instead of reporting a successful read-state save.
local function saveReads()
    local writer
    local ok,written=pcall(function()
        writer=getFileWriter(K.nativePath(K.ROOT.."/read_"..C.readSid..".txt"),true,false)
        if not writer then return false end
        for _,doc in ipairs(C.articles()) do
            if C.reads[doc.id] then writer:write(doc.id.."|"..C.reads[doc.id].."\n") end
        end
        return true
    end)
    local closed=writer and pcall(function()writer:close()end)
    C.readSavePending=not (ok and written and closed)
    C.lastReadSave=K.now()
end
function C.markRead(id)
    if not C.isUnread(id) then return end
    local doc=C.resolveArticle(id);if not doc then return end
    C.reads[doc.id]=doc.hash
    saveReads()
end
local function applyImages(snap,images)
    snap.images=images;snap.imagesByName={};snap.imagesByHash={}
    for _,img in ipairs(images) do snap.imagesByName[img.name]=img;snap.imagesByHash[img.hash]=img end
    for hash in pairs(C.imageRequests) do
        if not snap.imagesByHash[hash] then C.imageRequests[hash]=nil;C.imagePending[hash]=nil;C.imageRetries[hash]=nil end
    end
end
local function validateImages(images)
    assert(type(images)=="table" and #images<=20)
    local seen,total={},0
    for _,img in ipairs(images) do
        assert(K.validImage(img.name) and Image.isHash(img.hash) and not seen[img.name])
        assert(type(img.bytes)=="number" and img.bytes>0 and img.bytes<=K.MAX_IMAGE and img.bytes==math.floor(img.bytes))
        assert(type(img.width)=="number" and type(img.height)=="number" and img.width>0 and img.height>0 and img.width<=4096 and img.height<=4096)
        seen[img.name]=true;total=total+img.bytes
    end
    assert(total<=K.MAX_TOTAL_IMAGES)
end
local function publish()
    local pending=C.pending;if not pending or not pending.ended then return end
    local snap=pending.snapshot;snap.byId={};local total=0
    for _,doc in ipairs(snap.docs) do
        local pieces=pending.parts[doc.id];if not pieces then return end
        local ordered={}
        for n=1,doc.parts do if type(pieces[n])~="string" then return end;ordered[n]=pieces[n] end
        local text=table.concat(ordered);assert(K.textLength(text)<=K.MAX_DOCUMENT and K.hash(text)==doc.hash,"Invalid notice body")
        total=total+K.textLength(text);assert(total<=K.MAX_TOTAL_TEXT,"Notice text size limit exceeded")
        doc.text=text;snap.byId[doc.id]=doc
    end
    if C.snapshot and C.snapshot.sid~=snap.sid then
        if C.writeJob and C.writeJob.writer then pcall(function()C.writeJob.writer:close()end) end
        C.imageReady={};C.imagePending={};C.imageQueue={};C.imageRequests={};C.imageRetries={};C.imageFailedUntil={};C.writeJob=nil
    end
    applyImages(snap,snap.images)
    C.imageVersion=C.imageVersion+1
    loadReads(snap.sid);C.snapshot=snap;C.pending=nil;C.lastResponse=K.now();C.error=nil;C.resyncCount=0;C.nextSyncRetry=nil
    C.rebuildArticles()
    if C.readSavePending then saveReads() end
    if C.window then C.window:refreshSnapshot() end
    if pending.refreshId then
        local same=C.refreshing and C.refreshing.revision==snap.rev
        C.finishRefresh(pending.refreshId,same and "current" or "updated")
    end
end
local function hashValid(hash) return type(hash)=="string" and #hash==8 and hash:match("^[%da-f]+$")~=nil end
local function begin(args)
    local sequence=tonumber(args.sequence) or (type(args.token)=="string" and tonumber(args.token:match("_(%d+)$")))
    assert(sequence and sequence>=1 and sequence==math.floor(sequence))
    if C.snapshot and C.snapshot.sid==args.sid and sequence<=(C.snapshot.sequence or 0) then return end
    if C.pending and C.pending.snapshot.sid==args.sid and sequence<(C.pending.snapshot.sequence or 0) then return end
    assert(type(args.token)=="string" and #args.token<150 and type(args.sid)=="string" and args.sid:match("^[%w_%-]+$"))
    assert(type(args.docs)=="table" and #args.docs<=200 and type(args.categories)=="table" and #args.categories<=32)
    assert(type(args.recent)=="table" and type(args.images)=="table" and #args.images<=20)
    local seen,categories,totalImages={},{},0
    for _,cat in ipairs(args.categories) do
        assert(K.validName(cat.id) and type(cat.title)=="string" and #cat.title<=100)
        assert(not categories[cat.id]);categories[cat.id]=true
    end
    for _,doc in ipairs(args.docs) do
        assert(type(doc.id)=="string" and #doc.id<=210 and not seen[doc.id] and categories[doc.category])
        assert(type(doc.title)=="string" and K.textLength(doc.title)<=150 and hashValid(doc.hash))
        assert(type(doc.parts)=="number" and doc.parts==math.floor(doc.parts) and doc.parts>=1 and doc.parts<=math.ceil(K.MAX_DOCUMENT/K.TEXT_CHUNK)+1)
        seen[doc.id]=true
    end
    validateImages(args.images)
    assert(args.recent.summary==nil or (type(args.recent.summary)=="string" and #args.recent.summary<=1500))
    C.pending={token=args.token,parts={},started=K.now(),refreshId=args.refreshId,snapshot={sid=args.sid,rev=args.rev,sequence=sequence,imageSeq=args.imageSeq or 0,textRev=args.textRev or args.rev,docs=args.docs,
        categories=args.categories,recent=args.recent,images=args.images}}
end
function C.receive(command,args)
    if type(args)~="table" then return end
    local ok,err=pcall(function()
        if command=="error" then
            C.lastResponse=K.now();C.pending=nil
            C.error=args.code=="storage_unavailable" and K.text("StorageUnavailable") or K.text("SyncFailed")
            if C.window then C.window:refreshSnapshot() end
        elseif command=="refreshResult" then C.finishRefresh(args.requestId,args.code)
        elseif command=="begin" then begin(args)
        elseif command=="text" then
            local pending=C.pending
            if not pending or args.token~=pending.token then return end
            local descriptor
            for _,doc in ipairs(pending.snapshot.docs) do if doc.id==args.id then descriptor=doc;break end end
            assert(descriptor and type(args.text)=="string" and K.textLength(args.text)<=K.TEXT_CHUNK)
            assert(type(args.part)=="number" and args.part==math.floor(args.part) and args.part>=1 and args.part<=descriptor.parts)
            pending.parts[args.id]=pending.parts[args.id] or {};pending.parts[args.id][args.part]=args.text;publish()
        elseif command=="end" then
            if C.pending and args.token==C.pending.token then C.pending.ended=true;publish() end
        elseif command=="current" then C.lastResponse=K.now();C.error=nil
        elseif command=="images" then
            if not C.snapshot or args.sid~=C.snapshot.sid or args.textRev~=C.snapshot.textRev then return end
            if type(args.imageSeq)~="number" or args.imageSeq<(C.snapshot.imageSeq or 0) then return end
            validateImages(args.images)
            applyImages(C.snapshot,args.images);C.snapshot.rev=args.rev;C.snapshot.imageSeq=args.imageSeq
            C.imageVersion=C.imageVersion+1
        elseif command=="imageBegin" then
            local img=C.snapshot and C.snapshot.imagesByHash[args.hash]
            if not img or args.sid~=C.snapshot.sid or not C.imageRequests[args.hash] then return end
            local count=math.ceil(Image.encodedLength(img.bytes)/K.IMAGE_CHUNK)
            assert(args.codec=="base64" and args.bytes==img.bytes and args.parts==count)
            local prior=C.imagePending[args.hash]
            if not prior or prior.count~=count or prior.bytes~=img.bytes then
                C.imagePending[args.hash]={parts={},count=count,bytes=img.bytes,started=K.now()}
            end
        elseif command=="imagePart" then
            local p=C.imagePending[args.hash]
            if not p or args.sid~=C.snapshot.sid or p.queued then return end
            assert(type(args.part)=="number" and args.part==math.floor(args.part) and args.part>=1 and args.part<=p.count)
            local expected=math.min(K.IMAGE_CHUNK,Image.encodedLength(p.bytes)-(args.part-1)*K.IMAGE_CHUNK)
            assert(type(args.data)=="string" and #args.data==expected and #args.data%4==0 and args.data:match("^[%w+/=]+$"))
            p.parts[args.part]=args.data
        elseif command=="imageEnd" then
            local p=C.imagePending[args.hash]
            if not p or args.sid~=C.snapshot.sid or p.queued then return end
            for i=1,p.count do if not p.parts[i] then return end end
            p.queued=true
            C.imageQueue[#C.imageQueue+1]={hash=args.hash,parts=p.parts,count=p.count,bytes=p.bytes,
                part=1,at=1,read=0,checksum=Image.hashInit(),path=cachePath(args.hash),marker=cacheBase(args.hash)..".txt"}

        end
    end)
    if not ok then
        C.error=K.text("SyncFailed");print("[MewrenNotice] Sync failed: "..tostring(err));C.pending=nil
        if C.refreshing then C.finishRefresh(C.refreshing.id,"sync_failed") end
    end
end
function C.imageTexture(name)
    local img=C.snapshot and C.snapshot.imagesByName[name];if not img then return nil end
    local hash=img.hash
    local path=C.imagePath(hash);if not path then return nil end
    if C.imageFailedUntil[hash] and K.now()<C.imageFailedUntil[hash] then return nil end
    if not C.imageReady[hash] and not C.imageRequests[hash] then
        local marker=readText(cacheBase(hash)..".txt")
        if marker==hash then
            local input=getFileInput(K.nativePath(cachePath(hash)));local size=input and input:available() or 0
            if input then input:close() end
            if size==img.bytes then C.imageReady[hash]=true end
        end
        if not C.imageReady[hash] then C.imageRetries[hash]=0;C.imageRequests[hash]=K.now();C.send("image",{hash=hash,from=1}) end
    end
    if C.imageReady[hash] then return getTexture(path) end
    return nil
end
-- NBImageCache's bounded decode/write and verified completion-marker flow,
-- adapted to this module's existing protocol and cache root.
local function pumpImages()
    if not C.writeJob and #C.imageQueue>0 then C.writeJob=table.remove(C.imageQueue,1) end
    local job=C.writeJob;if not job then return end
    local ok,err=pcall(function()
        if not job.writer then
            local marker=assert(getFileWriter(K.nativePath(job.marker),true,false),"Image marker unavailable")
            marker:close()
            job.writer=assert(getFileOutput(K.nativePath(job.path)),"Image cache unavailable")
        end
        local part=job.parts[job.part]
        local count=math.min(2048,#part-job.at+1)
        local text=Image.decodeToByteString(part,job.at,count)
        if job.read==0 then
            local png={137,80,78,71,13,10,26,10}
            for i=1,8 do assert(string.byte(text,i)==png[i],"Invalid cached PNG") end
        end
        job.checksum=Image.hashUpdate(job.checksum,part,job.at,job.at+count-1)
        if job.writer.writeBytes then job.writer:writeBytes(text)
        else for i=1,#text do job.writer:write(string.byte(text,i)) end end
        job.read=job.read+#text;job.at=job.at+count
        if job.at>#part then job.part=job.part+1;job.at=1 end
        if job.part>job.count then
            assert(job.read==job.bytes and Image.hashHex(job.checksum)==job.hash,"Image checksum mismatch")
            job.writer:close();job.writer=nil
            local input=assert(getFileInput(K.nativePath(job.path)),"Image cache readback unavailable")
            local bytes=input:available();input:close();assert(bytes==job.bytes,"Image cache size mismatch")
            local marker=assert(getFileWriter(K.nativePath(job.marker),true,false),"Image marker unavailable")
            marker:write(job.hash);marker:close()
            assert(readText(job.marker)==job.hash,"Image marker readback failed")
            C.imageReady[job.hash]=true;C.imagePending[job.hash]=nil;C.imageRequests[job.hash]=nil;C.imageRetries[job.hash]=nil
            C.imageVersion=C.imageVersion+1;C.writeJob=nil
        end
    end)
    if not ok then
        if job.writer then pcall(function()job.writer:close()end) end
        C.imageRequests[job.hash]=nil;C.imagePending[job.hash]=nil;C.writeJob=nil
        print("[MewrenNotice] Image cache failed: "..tostring(err))
    end
end
function C.reset()
    if C.window then C.window:close() end
    if C.writeJob and C.writeJob.writer then pcall(function()C.writeJob.writer:close()end) end
    C.snapshot=nil;C.viewDocs=nil;C.viewById=nil;C.daysBySource=nil;C.sectionsBySource=nil;C.pending=nil;C.lastRequest=nil;C.lastResponse=nil;C.readSid=nil;C.reads={}
    C.imageReady={};C.imagePending={};C.imageQueue={};C.imageRequests={};C.imageRetries={};C.imageFailedUntil={};C.writeJob=nil;C.error=nil
    C.refreshing=nil;C.readSavePending=nil;C.lastReadSave=nil;C.resyncCount=0;C.nextSyncRetry=nil;C.pathWarning=nil
end
Events.OnServerCommand.Add(function(module,command,args)if module==K.MODULE then C.receive(command,args) end end)
local noticeTick=Events.OnTickEvenPaused or Events.OnTick
noticeTick.Add(function()
    local player=getSpecificPlayer and getSpecificPlayer(0);if not player or (player.isDead and player:isDead()) then return end
    local now=K.now()
    if C.refreshing and now-C.refreshing.started>=30000 then C.finishRefresh(C.refreshing.id,"timeout") end
    if not C.lastRequest then C.request()
    elseif C.pending and now-C.pending.started>=20000 then
        -- NBClient resync/backoff adapted to this snapshot protocol. A retry
        -- must force the full text; an unchanged-revision reply cannot fill a gap.
        if (C.resyncCount or 0)<3 then
            C.resyncCount=(C.resyncCount or 0)+1;C.pending.started=now;C.request(true)
        else C.pending=nil;C.error=K.text("SyncFailed");C.nextSyncRetry=now+60000 end
    elseif not C.snapshot and now-C.lastRequest>=10000 and not C.nextSyncRetry then C.request(true)
    elseif C.nextSyncRetry and now>=C.nextSyncRetry then C.nextSyncRetry=nil;C.resyncCount=0;C.request(true) end
    if C.readSavePending and now-(C.lastReadSave or 0)>=30000 then saveReads() end
    -- Original cache keeps received chunks and resumes at the first missing one.
    for hash,requested in pairs(C.imageRequests) do
        local p=C.imagePending[hash]
        if not C.imageReady[hash] and not (p and p.queued) and now-requested>=12000 then
            local from=1
            while p and p.parts[from] and from<=p.count do from=from+1 end
            if p and from>p.count then
                C.receive("imageEnd",{sid=C.snapshot.sid,hash=hash})
            elseif (C.imageRetries[hash] or 0)<3 then
                C.imageRetries[hash]=(C.imageRetries[hash] or 0)+1
                C.imageRequests[hash]=now
                C.send("image",{hash=hash,from=from})
            else
                C.imageRequests[hash]=nil;C.imagePending[hash]=nil;C.imageFailedUntil[hash]=now+60000
            end
        end
    end
    for hash,untilTime in pairs(C.imageFailedUntil) do
        if now>=untilTime then C.imageFailedUntil[hash]=nil;C.imageVersion=C.imageVersion+1 end
    end
    pumpImages()
end)
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index)if index==0 then C.reset() end end) end
if Events.OnDisconnect then Events.OnDisconnect.Add(C.reset) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(C.reset) end
return C
