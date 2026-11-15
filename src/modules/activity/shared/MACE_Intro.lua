-- Pure display-only projection of existing TXT into a short introduction and
-- optional legacy rules. The original article stays untouched for compatibility.
-- No tasks, deadlines or rewards are interpreted from headings or marker positions.
MACE_Intro=MACE_Intro or {}
local M=MACE_Intro
local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end
local rulesHeadings={
    ["活动规则"]=true,["参与规则"]=true,["活动须知"]=true,
    ["注意事项"]=true,["参与条件"]=true,["玩法规则"]=true,
    ["兑换规则"]=true,["活动说明"]=true,
}
local function compact(lines)
    local result=table.concat(lines,"\n")
    return trim(result:gsub("\n%s*\n%s*\n+", "\n\n"))
end
function M.split(body)
    local intro,rules={},{}
    local section="intro"
    local hasText=false
    body=tostring(body or ""):gsub("\r\n","\n"):gsub("\r","\n")
    for line in (body.."\n"):gmatch("([^\n]*)\n") do
        local clean=trim(line)
        local heading=clean:match("^#+%s+(.+)$")
        if heading then
            heading=trim(heading:gsub("%s*#+%s*$",""))
            if not hasText and clean:match("^#%s+") then
                -- Legacy article H1 duplicates the event title in the hero.
                section="intro"
            else
                section=rulesHeadings[heading] and "rules" or "skip"
            end
        elseif clean:match("^%[%[activity_id:[%w_%-]+%]%]$") then
            -- The TXT-to-JSON binding is metadata, not visible copy.
        elseif clean:match("^%[%[[%w_%-]+:[%w_%-]+%]%]$")
            or clean=="[[event_time]]" or clean=="[[event_status]]" then
            -- Legacy insertion directives are handled by the authoritative
            -- event ID and must never appear inside descriptive prose.
        elseif section=="intro" then
            intro[#intro+1]=line
            if clean~="" then hasText=true end
        elseif section=="rules" then
            rules[#rules+1]=line
        end
    end
    return compact(intro),compact(rules)
end
return M
