-- Event descriptions and execution definitions share a validated revision.
MACE_Content=MACE_Content or {}
local C=MACE_Content
local Intro=require "MewrenActivity/Events/MACE_Intro"
local Core=require "MewrenActivity/Events/MACE_Core"
local MNC_Core=require "MewrenNotice/MNC_Core"
if C.loaded then return C end
C.loaded=true
local catalog={}
local serial=0
local revision=""
local function check(ok,path,reason) if not ok then error(path..": "..reason,0) end end
local function label(value,fallback)
    if value==nil then return {CN=fallback} end
    if type(value)=="string" then
        check(#value>0 and #value<=240,"title","1..240 bytes required")
        return {CN=value}
    end
    check(type(value)=="table" and type(value.CN)=="string"
        and #value.CN>0 and #value.CN<=240,"title",getText("IGUI_WinterHome0844_9c2a4c416b2a"))
    return {CN=value.CN}
end
local function leap(y) return y%4==0 and (y%100~=0 or y%400==0) end
-- Gregorian civil time to UTC without os.time / host timezone dependence.
function C.parseTime(text,offset)
    if type(text)~="string" then return nil end
    local y,m,d,h,n=text:match("^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d)$")
    y,m,d,h,n=tonumber(y),tonumber(m),tonumber(d),tonumber(h),tonumber(n)
    if not y or y<2020 or y>2099 or m<1 or m>12 or h>23 or n>59 then return nil end
    local lengths={31,leap(y) and 29 or 28,31,30,31,30,31,31,30,31,30,31}
    if d<1 or d>lengths[m] then return nil end
    local days=0
    for year=1970,y-1 do days=days+(leap(year) and 366 or 365) end
    for month=1,m-1 do days=days+lengths[month] end
    return (days+d-1)*86400+h*3600+n*60-offset*60
end
local function readText(name)
    local files=require "MewrenActivity/Events/MACE_ConfigFiles"
    local text=files.readDescription(name)
    check(type(text)=="string", "content", getText("IGUI_WinterHome0844_77cbbbddf80c"))
    check(#text<=49152, "content", "description exceeds 48 KiB")
    return text
end
-- Stable exact comparison, independent of JSON whitespace / object key order.
-- Only one source string per event is stored, never one body per player.
local function canonical(value)
    if type(value)~="table" then
        local text=tostring(value)
        return type(value)..":"..tostring(#text)..":"..text
    end
    local keys,parts={},{}
    for key in pairs(value) do keys[#keys+1]=key end
    table.sort(keys,function(a,b)
        if type(a)==type(b) then return a<b end
        return type(a)<type(b)
    end)
    for _,key in ipairs(keys) do parts[#parts+1]=canonical(key).."="..canonical(value[key]) end
    return "{"..table.concat(parts,",").."}"
end
function C.prepare(parsed)
    local result,seen,total={}, {},0
    for _,kind in ipairs({"activity","campaign","effect","note"}) do
        local list=parsed[kind=="activity" and "activities" or kind=="campaign" and "campaigns"
            or kind=="effect" and "effects" or "notes"] or {}
        for _,e in ipairs(list) do
            check(type(e.id)=="string" and #e.id>0 and #e.id<=48 and e.id:match("^[%w_%-]+$"),"event","invalid ID")
            check(not seen[e.id],tostring(e.id),"duplicate event ID")
            seen[e.id]=true
            check(e.sort==nil or (type(e.sort)=="number" and e.sort==math.floor(e.sort)
                and e.sort>=-10000 and e.sort<=10000),e.id,"sort must be -10000..10000")
            check(e.visible==nil or type(e.visible)=="boolean",e.id,"visible must be boolean")
            local function optionalDisplayText(raw,field)
                if raw==nil then return nil end
                local v=type(raw)=="table" and raw.CN or raw
                if type(v)~="string" then
                    print("[MewrenActivityEvents] Invalid "..field..": "..e.id)
                    return nil
                end
                v=v:gsub("^%s+",""):gsub("%s+$","")
                if v=="" or #v>120 then
                    print("[MewrenActivityEvents] Invalid "..field.." length: "..e.id)
                    return nil
                end
                return v
            end
            local displayCategory=optionalDisplayText(e.categoryLabel,"categoryLabel")
            local timeText=optionalDisplayText(e.timeText,"timeText")
            local source=e.statusSource
            if type(source)~="string" or #source>100 or not source:match("^[%w_%-]+[%.][%w_%.%-]+$") then
                if source~=nil then print("[MewrenActivityEvents] Invalid status source: "..e.id) end
                source=nil
            end
            local carousel=type(e.carousel)=="table" and e.carousel or {}
            local priority=tonumber(carousel.priority) or 0
            if priority~=priority or priority==math.huge or priority==-math.huge then priority=0 end
            if kind=="effect" then
                check(type(e.enabled)=="boolean",e.id,"enabled must be boolean")
                check(e.type=="ZOMBIE_KILL_MONEY_MULTIPLIER",e.id,"unsupported effect")
                check(type(e.multiplier)=="number" and e.multiplier==math.floor(e.multiplier)
                    and e.multiplier>=1 and e.multiplier<=10,e.id,"multiplier must be integer 1..10")
                local offset=e.utcOffsetMinutes or 480
                check(type(offset)=="number" and offset==math.floor(offset) and offset>=-720 and offset<=840,
                    e.id,"invalid utcOffsetMinutes")
                e.utcOffsetMinutes=offset
                local a,b=e.startTime,e.endTime
                if a~=nil or b~=nil then
                    check(e.startAt==nil and e.endAt==nil,e.id,"choose startTime/endTime or startAt/endAt")
                    if a=="" and b=="" and not e.enabled then e.startAt,e.endAt=nil,nil
                    else
                        e.startAt=C.parseTime(a,offset);e.endAt=C.parseTime(b,offset)
                        check(e.startAt and e.endAt,e.id,"use YYYY-MM-DD HH:MM for both times")
                    end
                end
                if e.enabled or e.startAt or e.endAt then
                    check(type(e.startAt)=="number" and type(e.endAt)=="number"
                        and e.startAt==math.floor(e.startAt) and e.endAt==math.floor(e.endAt)
                        and e.startAt>=0 and e.endAt<=4102444800 and e.startAt<e.endAt,
                        e.id,"start must precede end")
                end
                if e.dailyHours~=nil then
                    local h=e.dailyHours
                    check(type(h)=="table" and type(h.startMinute)=="number" and type(h.endMinute)=="number"
                        and h.startMinute==math.floor(h.startMinute) and h.endMinute==math.floor(h.endMinute)
                        and h.startMinute>=0 and h.startMinute<=1439 and h.endMinute>=0 and h.endMinute<=1440
                        and h.startMinute~=h.endMinute and not (h.endMinute==0 and h.startMinute==0),
                        e.id,"dailyHours requires valid startMinute (0..1439) and endMinute (0..1440), start ~= end")
                end
                check(e.condition==nil and e.claim==nil and e.rewards==nil,e.id,
                    "automatic effects do not use conditions or claims")
            end
            if kind=="note" then
                -- A note is display-only; execution belongs to its registered
                -- provider or to a separate native activity definition.
                check(e.condition==nil and e.claim==nil and e.rewards==nil and e.exchanges==nil,
                    e.id,"display-only note cannot execute rewards or claims")
                local offset=e.utcOffsetMinutes or 480
                check(type(offset)=="number" and offset==math.floor(offset)
                    and offset>=-720 and offset<=840,e.id,"invalid utcOffsetMinutes")
                e.utcOffsetMinutes=offset
                if e.startTime~=nil or e.endTime~=nil then
                    check(e.startAt==nil and e.endAt==nil,e.id,
                        "choose startTime/endTime or startAt/endAt")
                    e.startAt=C.parseTime(e.startTime,offset)
                    e.endAt=C.parseTime(e.endTime,offset)
                    check(e.startAt and e.endAt,e.id,"use YYYY-MM-DD HH:MM for both times")
                end
                -- Time text is independent from runtime status. A pure article
                -- needs no invented dates or schedule. Local schedules may have
                -- an optional duration; actual external state always wins.
                if e.schedule~=nil then
                    local s=e.schedule
                    check(type(s)=="table",e.id..".schedule","object required")
                    check(s.type=="HOURLY" or s.type=="DAILY" or s.type=="WEEKLY" or s.type=="ALWAYS",
                        e.id..".schedule.type","unsupported recurrence")
                    check(e.startAt==nil and e.endAt==nil,e.id,"display schedule cannot use fixed dates")
                    if s.type~="ALWAYS" then
                        check(Core.integer(s.minute,0,59),e.id..".schedule.minute","minute 0..59 required")
                        if s.type~="HOURLY" then
                            check(Core.integer(s.hour,0,23),e.id..".schedule.hour","hour 0..23 required")
                        end
                        if s.type=="WEEKLY" then
                            check(Core.integer(s.weekday,1,7),e.id..".schedule.weekday","Monday=1..Sunday=7")
                        end
                        local period=s.type=="HOURLY" and 3600 or s.type=="DAILY" and 86400 or 604800
                        check(s.durationSeconds==nil or Core.integer(s.durationSeconds,1,period),
                            e.id..".schedule.durationSeconds","invalid duration")
                        check(s.utcOffsetMinutes==nil or Core.integer(s.utcOffsetMinutes,-720,840),
                            e.id..".schedule.utcOffsetMinutes","invalid UTC offset")
                    end
                elseif e.startAt~=nil or e.endAt~=nil then
                    check(Core.integer(e.startAt,0,4102444800) and Core.integer(e.endAt,0,4102444800)
                        and e.startAt<e.endAt,e.id,"start must precede end")
                end
                check(type(e.content)=="table" and type(e.content.CN)=="string",
                    e.id,getText("IGUI_WinterHome0844_e914410700b8"))
            end
            if (kind=="activity" or kind=="campaign") and (e.startTime~=nil or e.endTime~=nil) then
                check(e.startAt==nil and e.endAt==nil,e.id,
                    "choose startTime/endTime or startAt/endAt")
                local offset=e.utcOffsetMinutes or 480
                check(type(offset)=="number" and offset==math.floor(offset)
                    and offset>=-720 and offset<=840,e.id,"invalid utcOffsetMinutes")
                e.startAt=C.parseTime(e.startTime,offset)
                e.endAt=C.parseTime(e.endTime,offset)
                check(e.startAt and e.endAt,e.id,"use YYYY-MM-DD HH:MM for both times")
            end
            -- Each slot is optional and independent of carousel selection.
            -- Bad or missing artwork never disables execution or other slots.
            local displayImages
            if type(e.images)=="table" then
                displayImages={artOnly=e.images.artOnly==true}
                for _,key in ipairs({"image","listImage","detailImage"}) do
                    local value=e.images[key]
                    if value~=nil then
                        if MNC_Core.validImage(value) then displayImages[key]=value
                        else print("[MewrenActivityEvents] Invalid image "..e.id.."."..key) end
                    end
                end
            end
            local text={}
            if e.content~=nil then
                check(type(e.content)=="table" and type(e.content.CN)=="string",
                    e.id,getText("IGUI_WinterHome0844_fbb88a4d49f5"))
                text.CN=readText(e.content.CN)
            else
                local marker=kind=="effect" and "[[event_status]]"
                    or "[["..kind..":"..e.id.."]]"
                text.CN=marker
            end
            total=total+#text.CN
            check(total<=524288,"descriptions","combined descriptions exceed 512 KiB")
            local displayTitle=e.title
            if kind=="note" and displayTitle==nil then
                -- Preserve the original TXT heading if no title is supplied.
                displayTitle={CN=MNC_Core.title(text.CN,e.id)}
            end
            local intro,rules
            if kind~="note" then intro,rules=Intro.split(text.CN) end
            result[#result+1]={id=e.id,kind=kind,title=label(displayTitle,e.id),sort=e.sort or 100,
                visible=e.visible~=false,enabled=kind=="note" or e.enabled,body=text,
                categoryLabel=displayCategory and {CN=displayCategory} or nil,
                timeText=timeText,images=displayImages,carousel={enabled=carousel.enabled==true,priority=priority},
                intro=intro and {CN=intro} or nil,rules=rules and {CN=rules} or nil,
                _noticeSource=canonical({kind=kind,definition=e,body=text}),
                startAt=e.startAt,endAt=e.endAt,schedule=e.schedule,statusSource=source,
                utcOffsetMinutes=e.utcOffsetMinutes or 480}
        end
    end
    for _,entry in ipairs(parsed.plainTexts or {}) do
        check(type(entry.id)=="string" and entry.id:match("^[%w_%-]+$")
            and not seen[entry.id], "TXT", "duplicate/invalid text ID")
        seen[entry.id]=true
        check(type(entry.body)=="table" and type(entry.body.CN)=="string",
            entry.id,getText("IGUI_WinterHome0844_f5a12cc12722"))
        total=total+#entry.body.CN
        check(total<=524288,"descriptions","combined descriptions exceed 512 KiB")
        result[#result+1]={id=entry.id,kind="note",title=label(entry.title,entry.id),
            sort=entry.sort or 100,visible=true,enabled=true,body=entry.body,
            _noticeSource=canonical({kind="note",body=entry.body})}
    end
    table.sort(result,function(a,b) return a.sort==b.sort and a.id<b.id or a.sort<b.sort end)
    return result
end
-- Best-effort article recovery is strictly read-only. Invalid dates, rewards
-- or labels may disable execution but must not hide an available TXT body.
function C.readOnly(parsed)
    local result,seen,total={}, {},0
    for _,group in ipairs({{"activities","activity"},{"campaigns","campaign"},
        {"effects","effect"},{"notes","note"},{"plainTexts","note"}}) do
        local rows=type(parsed)=="table" and parsed[group[1]] or nil
        for _,e in ipairs(type(rows)=="table" and rows or {}) do
            if type(e)=="table" and type(e.id)=="string" and #e.id<=48
                and e.id:match("^[%w_%-]+$") and not seen[e.id] then
                local text=type(e.body)=="table" and e.body.CN or nil
                if type(e.content)=="table" and type(e.content.CN)=="string" then
                    local ok,value=pcall(readText,e.content.CN)
                    if ok then text=value end
                end
                if type(text)~="string" then
                    text="[["..(group[2]=="campaign" and "campaign" or "activity")..":"..e.id.."]]"
                end
                if #text<=49152 and total+#text<=524288 then
                    local ok,title=pcall(label,e.title,e.id)
                    local sort=type(e.sort)=="number" and e.sort or 100
                    if sort~=math.floor(sort) or sort < -10000 or sort > 10000 then sort=100 end
                    result[#result+1]={id=e.id,kind=group[2],title=ok and title or {CN=e.id},
                        sort=sort,visible=e.visible~=false,enabled=false,body={CN=text},
                        categoryLabel=type(e.categoryLabel)=="string" and {CN=e.categoryLabel}
                            or (type(e.categoryLabel)=="table" and e.categoryLabel or nil),
                        timeText=type(e.timeText)=="string" and e.timeText or nil,
                        _noticeSource=canonical({readOnly=true,id=e.id,body=text})}
                    total=total+#text;seen[e.id]=true
                end
            end
        end
    end
    table.sort(result,function(a,b) return a.sort==b.sort and a.id<b.id or a.sort<b.sort end)
    return result
end
function C.commit(value,notices)
    catalog=value or {};serial=serial+1
    for _,row in ipairs(catalog) do
        if notices then
            local record=notices[row.id]
            if type(record)~="table" then record={version=0};notices[row.id]=record end
            if record.source~=row._noticeSource then
                record.version=(tonumber(record.version) or 0)+1
                record.source=row._noticeSource
            end
            row.noticeVersion=record.version
        end
        -- Never send the private comparison source over the network.
        row._noticeSource=nil
    end
    revision=tostring(getTimestampMs())..":"..tostring(serial)
    local names={}
    for _,row in ipairs(catalog) do
        if row.visible~=false then
            local body=type(row.body)=="table" and row.body.CN or row.body
            for _,name in ipairs(MNC_Core.imageNames(body or "")) do names[#names+1]=name end
            for _,slot in ipairs({"image","listImage","detailImage"}) do
                if row.images and row.images[slot] then names[#names+1]=row.images[slot] end
            end
        end
    end
    local assets=require("MewrenAssets/AssetServer")
    assets.setReferences("activities","activity",names)
    if assets.invalidateScope then assets.invalidateScope("activity") end
end
function C.revision() return revision end
function C.get() return catalog end
return C
