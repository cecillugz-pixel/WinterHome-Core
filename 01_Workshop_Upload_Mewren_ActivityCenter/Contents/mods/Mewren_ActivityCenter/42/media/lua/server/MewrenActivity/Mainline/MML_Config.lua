if isClient and isClient() then return end
local C=require "MewrenActivity/Mainline/MML_Core"
local O=require "MewrenActivity/Mainline/MML_Objectives"
local JSON=require "MewrenActivity/MAC_JSON"
local Scan=require "MewrenActivity/MAC_ConfigScan"
local F={base="MewrenActivityCenter/tasks/mainline/"}
local function check(ok,p,why) if not ok then error(p..": "..why,0) end end
local function text(v) return type(v)=="string" and #v>0 and #v<=240 end
function F.read(path,limit)
    local reader;local ok,value=pcall(function()
        reader=getFileReader(path,false);if not reader then return nil end
        local lines,size={},0
        while true do local line=reader:readLine();if line==nil then break end
            size=size+#line+1;if size>(limit or 262144) then error("file too large: "..path) end
            lines[#lines+1]=line
        end
        return table.concat(lines,"\n")
    end)
    if reader then pcall(function()reader:close()end) end
    if not ok then error(value) end
    return value
end
function F.write(path,value,limit)
    local writer;local ok,err=pcall(function()
        writer=getFileWriter(path,true,false);assert(writer,"writer unavailable")
        writer:write(value);writer:close();writer=nil
        assert(F.read(path,limit)==value,"write verification failed: "..path)
    end)
    if writer then pcall(function()writer:close()end) end
    if not ok then error(err) end
end
function F.parse(files)
    local raw=files[F.base.."config.json"]
    if not raw then return nil end
    local cfg=JSON.decode(raw)
    check(cfg.schemaVersion==1 and type(cfg.enabled)=="boolean" and text(cfg.title),"config","invalid schema/enabled/title")
    check(C.id(cfg.releaseId),"config.releaseId","stable release required")
    check(type(cfg.chapters)=="table" and #cfg.chapters>0 and #cfg.chapters<=64,"config.chapters","1..64 chapter IDs required")
    check(cfg.autoStart==nil or type(cfg.autoStart)=="boolean","config.autoStart","boolean required")
    check(cfg.quickClaimTest==nil or type(cfg.quickClaimTest)=="boolean","config.quickClaimTest","boolean required")
    local result={quickClaimTest=cfg.quickClaimTest==true,autoStart=cfg.autoStart==true,enabled=cfg.enabled,title=cfg.title,releaseId=cfg.releaseId,tasks={},chapters={},branches={},chapterOrder={},branchOrder={}}
    local function body(d,kind)
        check(d.schemaVersion==1 and C.id(d.id) and text(d.title) and C.integer(d.contentVersion,1,2147483647),kind,"invalid identity/version/title")
        check(type(d.content)=="table" and type(d.content.CN)=="string" and d.content.CN:match("^[%w_%-]+%.CN%.txt$"),d.id,"CN TXT reference required")
        local value=files[F.base.."texts/"..d.content.CN]
        check(type(value)=="string" and #value<=49152,d.id,"missing/oversized CN TXT")
        d.body=value
        if d.story then
            check(type(d.story)=="string" and d.story:match("^[%w_%-]+%.CN%.txt$"),d.id,"invalid story filename")
            local story=files[F.base.."stories/"..d.story]
            check(type(story)=="string" and #story<=262144,d.id,"missing/oversized story")
            d.storyBody=story
        end
        return d
    end
    for path,value in pairs(files) do
        if value and path:match("%.main%.json$") then
            local d=body(JSON.decode(value),path)
            check(path==F.base.."definitions/"..d.id..".main.json" and not result.tasks[d.id],path,"ID/filename mismatch")
            check(type(d.enabled)=="boolean",d.id,"enabled required")
            O.validate(d.objective,d.id..".objective")
            check(d.advanceAfterReward==nil or type(d.advanceAfterReward)=="boolean",d.id,"invalid advanceAfterReward")
            d.rewards=d.rewards or {}
            check(type(d.rewards)=="table" and #d.rewards<=8,d.id,"max 8 rewards")
            local rewardIds={}
            for _,r in ipairs(d.rewards) do
                r.description=nil
                check(C.id(r.id) and not rewardIds[r.id] and text(r.label),d.id,"unique reward id and Chinese label required");rewardIds[r.id]=true
                check(C.integer(r.amount,1,10000000),d.id,"invalid reward amount")
                check((r.item~=nil and 1 or 0)+(r.currency~=nil and 1 or 0)+(r.provider~=nil and 1 or 0)==1,d.id,"one reward kind required")
                if r.item then
                    check(type(r.item)=="string" and r.item:match("^[%w_]+%.[%w_]+$") and r.amount<=100,d.id,"invalid item reward")
                    if r.item=="YeseMarket.VehicleTicket" then
                        check(r.amount==1 and type(r.vehicleScript)=="string" and r.vehicleScript:match("^[%w_]+%.[%w_]+$"),d.id,"one ticket with a real vehicleScript required")
                    else check(r.vehicleScript==nil and r.vehicleScripts==nil,d.id,"vehicle fields on ordinary item") end
                elseif r.currency then check(r.currency=="YeseMarket",d.id,"unsupported currency")
                else check(C.id(r.provider),d.id,"invalid provider") end
                if r.bind then
                    check(r.provider and type(r.bind)=="table",d.id,"binding requires provider")
                    local n=0;for field,key in pairs(r.bind) do n=n+1;check(n<=8 and C.id(field) and C.id(key),d.id,"invalid reward binding") end
                    check(n>0,d.id,"empty reward binding")
                end
            end
            result.tasks[d.id]=d
        end
    end
    local used={}
    local function sequence(d)
        check(type(d.tasks)=="table" and #d.tasks>0 and #d.tasks<=256,d.id,"1..256 sequential task IDs required")
        for _,id in ipairs(d.tasks) do
            check(C.id(id) and result.tasks[id] and result.tasks[id].enabled and not used[id],d.id,"missing/disabled/reused task: "..tostring(id));used[id]=true
        end
    end
    for _,id in ipairs(cfg.chapters) do
        check(C.id(id) and not result.chapters[id],"config.chapters","invalid/duplicate chapter ID")
        local value=files[F.base.."chapters/"..id..".chapter.json"]
        check(type(value)=="string",id,"missing chapter")
        local d=JSON.decode(value)
        check(d.schemaVersion==1 and d.id==id and text(d.title),id,"invalid chapter identity/title")
        -- Chapter descriptions are retired; tolerate old keys without reading TXT.
        d.content=nil;d.completion=nil;d.body=nil;d.completionBody=nil
        d.story=nil;d.storyBody=nil;d.contentVersion=nil
        if d.guide~=nil then
            check(d.mode=="EXPLORATION" and type(d.guide)=="table" and text(d.guide.title)
                and text(d.guide.goal) and type(d.guide.body)=="string" and #d.guide.body<=49152,id,"invalid exploration guide")
        end
        check(d.mode=="SEQUENTIAL" or d.mode=="EXPLORATION",id,"invalid chapter mode")
        if d.mode=="SEQUENTIAL" then sequence(d)
        else check(#result.chapterOrder==#cfg.chapters-1,id,"exploration chapter must currently be last") end
        result.chapters[id]=d;result.chapterOrder[#result.chapterOrder+1]=id
    end
    check(type(cfg.branches or {})=="table" and #(cfg.branches or {})<=128,"config.branches","max 128 branches")
    for _,id in ipairs(cfg.branches or {}) do
        check(C.id(id) and not result.branches[id],"config.branches","invalid/duplicate branch")
        local value=files[F.base.."branches/"..id..".branch.json"]
        check(type(value)=="string",id,"missing branch")
        local d=body(JSON.decode(value),id)
        check(d.id==id and type(d.enabled)=="boolean" and result.chapters[d.chapterId]
            and result.chapters[d.chapterId].mode=="EXPLORATION",id,"invalid exploration branch")
        O.validate(d.trigger,id..".trigger")
        check(d.trigger.type=="NPC_DIALOGUE_CONFIRMED" or d.trigger.type=="NPC_INTERACTION_STARTED",id,"NPC interaction trigger required")
        check(d.hiddenUntilStarted==nil or type(d.hiddenUntilStarted)=="boolean",id,"invalid hiddenUntilStarted")
        if d.enabled then sequence(d) end
        result.branches[id]=d;result.branchOrder[#result.branchOrder+1]=id
    end
    local first=result.chapters[result.chapterOrder[1]]
    check(first.mode=="SEQUENTIAL" and result.tasks[first.tasks[1]].objective.type=="MAINLINE_START","config","first task must be MAINLINE_START")
    for id in pairs(used) do
        C.leaves(result.tasks[id].objective,function(c)
            check(c.type~="MAINLINE_START" or id==first.tasks[1],id,"MAINLINE_START is only allowed in the first task")
            if c.rewardTaskId then
                local issuer=result.tasks[c.rewardTaskId];local found=false
                for _,reward in ipairs(issuer and issuer.rewards or {}) do if reward.id==c.rewardSlotId then found=true end end
                check(found,id,"missing referenced reward slot")
            end
        end)
    end
    return result
end
-- A deterministic internal revision for an unchanged external releaseId.
-- Only calculated when content actually changes or a published ID conflicts.
-- Sorted file names, lengths and raw values make reload/restart results stable.
-- Archive byte comparison remains authoritative (hash collisions never overwrite).
function F.revisionId(releaseId,files)
    check(C.id(releaseId),"config.releaseId","invalid release ID")
    local paths={}
    for path in pairs(files) do paths[#paths+1]=path end
    table.sort(paths)
    local a,b=1,7
    local function feed(s)
        for i=1,#s do
            local n=s:byte(i)+1
            a=(a*131+n)%2147483647
            b=(b*137+n)%2147483629
        end
    end
    for _,path in ipairs(paths) do
        local value=files[path]
        check(type(value)=="string",path,"invalid scanned content")
        feed(tostring(#path)..":"..path..tostring(#value)..":"..value)
    end
    return releaseId:sub(1,40).."__r"..string.format("%08x%08x",a,b)
end
function F.scan(commit,fail)
    local root=F.base.."config.json";local total=0
    return Scan.start({root},F.read,function(path,value,add)
        if not value then return end
        total=total+#value;check(total<=4194304,path,"mainline config exceeds 4 MiB")
        if path:match("%.json$") then
            local d=JSON.decode(value)
            if path==root then
                for _,id in ipairs(d.chapters or {}) do check(C.id(id),path,"invalid chapter ID");add(F.base.."chapters/"..id..".chapter.json") end
                for _,id in ipairs(d.branches or {}) do check(C.id(id),path,"invalid branch ID");add(F.base.."branches/"..id..".branch.json") end
            else
                for _,id in ipairs(d.tasks or {}) do check(C.id(id),path,"invalid task ID");add(F.base.."definitions/"..id..".main.json") end
                if not path:match("%.chapter%.json$") and d.content and type(d.content.CN)=="string" and d.content.CN:match("^[%w_%-]+%.CN%.txt$") then add(F.base.."texts/"..d.content.CN) end
                if not path:match("%.chapter%.json$") and type(d.story)=="string" and d.story:match("^[%w_%-]+%.CN%.txt$") then add(F.base.."stories/"..d.story) end
            end
        end
    end,function(values)
        values=require("MewrenActivity/Mainline/MML_CasinoContent").merge(values,F.base)
        local candidate=F.parse(values)
        commit(candidate,values)
    end,fail)
end
return F
