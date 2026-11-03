require "MewrenNotice/MNC_Core"
MNC_Markdown=MNC_Markdown or {}
local P=MNC_Markdown;local K=MNC_Core
local Legacy=require "MewrenNotice/Legacy/MNC_LegacyParser"
P.parse=Legacy.parse
P.safeParse=Legacy.safeParse
P.visibleText=Legacy.visibleText
function P.clean(text)
    return tostring(text or ""):gsub("\r\n","\n"):gsub("\r","\n")
end
-- Split the existing full update log for display; never rewrite server files.
function P.updateDate(line)
    local title=K.trim(line):gsub("^#+%s*",""):gsub("%s+#+%s*$","")
    title=title:gsub("^%*%*(.-)%*%*$","%1")
    local suffix=K.text("UpdateSuffix")
    if suffix~="" and title:sub(-#suffix)==suffix then title=K.trim(title:sub(1,-#suffix-1)) end
    local year,ys,month,ms,day,ds=title:match("^(%d%d%d%d)([^%d]+)(%d%d?)([^%d]+)(%d%d?)([^%d]*)$")
    if not year then return nil end
    local native=ys==K.text("DateYear") and ms==K.text("DateMonth") and ds==K.text("DateDay")
    local numeric=(ys=="-" or ys=="/" or ys==".") and ms==ys and ds==""
    year,month,day=tonumber(year),tonumber(month),tonumber(day)
    local leap=year%4==0 and (year%100~=0 or year%400==0)
    local lengths={31,leap and 29 or 28,31,30,31,30,31,31,30,31,30,31}
    if (native or numeric) and month>=1 and month<=12 and day>=1 and day<=lengths[month] then
        local date=tostring(year)..K.text("DateYear")..tostring(month)..K.text("DateMonth")..tostring(day)..K.text("DateDay")
        return year*10000+month*100+day,date
    end
end
function P.splitUpdates(text)
    text=P.clean(text)
    local days,byDate,current={},{},nil
    local fenceCharacter,fenceCount
    for line in (text.."\n"):gmatch("([^\n]*)\n") do
        local character,count,_,info=Legacy.fenceInfo(line)
        local order,date
        if not fenceCharacter and not character then order,date=P.updateDate(line) end
        if order then
            current=byDate[order]
            if not current then
                current={order=order,date=date,title=date..K.text("UpdateSuffix"),lines={}}
                days[#days+1]=current;byDate[order]=current
            else current.lines[#current.lines+1]="" end
        elseif current then current.lines[#current.lines+1]=line end
        if character then
            if not fenceCharacter then fenceCharacter=character;fenceCount=count
            elseif character==fenceCharacter and count>=fenceCount and info:match("^%s*$") then fenceCharacter=nil end
        end
    end
    for _,day in ipairs(days) do day.text=K.trim(table.concat(day.lines,"\n"));day.lines=nil end
    K.sort(days,function(a,b)return a.order>b.order end)
    return days
end
function P.latestUpdate(text)
    local days=P.splitUpdates(text)
    if days[1] then return days[1].date,days[1].text end
    return "",K.trim(P.clean(text))
end
-- Only standalone ATX H1 lines delimit settings/guide articles. Other heading
-- levels, gold emphasis, quoted text and fenced examples stay in their article.
function P.splitHeadings(text)
    text=P.clean(text)
    local bom=K.UTF8 and string.char(239,187,191) or string.char(65279)
    if text:sub(1,#bom)==bom then text=text:sub(#bom+1) end
    local chapters,preamble,seen={},{},{}
    local current,fenceCharacter,fenceCount
    local Reader=require "MewrenNotice/Legacy/MNC_LegacyReaderHelpers"
    for line in (text.."\n"):gmatch("([^\n]*)\n") do
        local character,count,_,info=Legacy.fenceInfo(line)
        local title
        if not fenceCharacter and not character then
            local indent,heading=line:match("^( *)#[ \t]+(.-)[ \t]*$")
            if indent and #indent<=3 then
                heading=K.trim(heading:gsub("[ \t]+#+[ \t]*$",""))
                if heading:match("^#+$") then heading="" end
                if heading~="" then title=heading end
            end
        end
        if title then
            local key=K.hash(title)
            seen[key]=(seen[key] or 0)+1
            current={key=key.."_"..tostring(seen[key]),title=Reader.title("# "..title,""),lines={}}
            chapters[#chapters+1]=current
            if #chapters==1 and #preamble>0 then
                current.lines[#current.lines+1]=table.concat(preamble,"\n")
                current.lines[#current.lines+1]=""
            end
            current.lines[#current.lines+1]=line
        elseif current then current.lines[#current.lines+1]=line
        else preamble[#preamble+1]=line end
        if character then
            if not fenceCharacter then fenceCharacter=character;fenceCount=count
            elseif character==fenceCharacter and count>=fenceCount and info:match("^%s*$") then fenceCharacter=nil end
        end
    end
    for _,chapter in ipairs(chapters) do
        chapter.text=K.trim(table.concat(chapter.lines,"\n"));chapter.lines=nil
    end
    return chapters
end
return P
