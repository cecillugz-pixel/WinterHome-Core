-- Only the live-control boundaries are new. Markdown is parsed/rendered by
-- the original notice board code, shared with the announcement reader.
MACE_TextLayout=MACE_TextLayout or {}
local T=MACE_TextLayout
local Parser=require "MewrenNotice/Legacy/MNC_LegacyParser"
function T.segments(body)
    local result,lines={},{}
    local fenceCharacter,fenceCount
    local function flush()
        if #lines>0 then result[#result+1]={kind="markdown",text=table.concat(lines,"\n")};lines={} end
    end
    body=tostring(body or ""):gsub("\r\n","\n"):gsub("\r","\n")
    for line in (body.."\n"):gmatch("([^\n]*)\n") do
        local trim=line:match("^%s*(.-)%s*$")
        local character,count,_,info=Parser.fenceInfo(line)
        local fenced=fenceCharacter~=nil
        if character then
            if not fenced then fenceCharacter=character;fenceCount=count
            elseif character==fenceCharacter and count>=fenceCount and info:match("^%s*$") then fenceCharacter=nil end
        end
        local kind,id
        if not fenced and not character then
            kind,id=trim:match("^%[%[(activity):([%w_%-]+)%]%]$")
            if not kind then kind,id=trim:match("^%[%[(campaign):([%w_%-]+)%]%]$") end
            if trim=="[[event_time]]" then kind="event_time"
            elseif trim=="[[event_status]]" then kind="event_status" end
        end
        if kind then flush();result[#result+1]={kind=kind,id=id}
        else lines[#lines+1]=line end
    end
    flush();return result
end
return T
