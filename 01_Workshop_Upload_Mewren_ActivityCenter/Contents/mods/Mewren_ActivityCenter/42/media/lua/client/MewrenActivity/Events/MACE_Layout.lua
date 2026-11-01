-- Native event rows, painted in the Activity Center palette.
require "MewrenActivity/MAC_UITheme"
MACE_Layout=MACE_Layout or {}
local U=MACE_Layout
if U.loaded then return U end
U.loaded=true
local colors=MewrenActivityClient.UITheme.Colors
local function c(v) return {v.r,v.g,v.b,v.a or 1} end
local palette={background=c(colors.Shell),odd=c(colors.RowDark),even=c(colors.RowLight),
 heading=c(colors.Panel),footer=c(colors.Panel),rule=c(colors.Border),text=c(colors.Text),
 muted=c(colors.TextMuted),title=c(colors.Text),done=c(colors.Success),reward=c(colors.Action),
 button=c(colors.Selection),hover=c(colors.PanelRaised),buttonBorder=c(colors.Action),
 disabledButton=c(colors.ControlFillDisabled),disabledBorder=c(colors.BorderSoft),disabledText=c(colors.ControlTextDisabled)}
local function measure(font,text)
    return getTextManager():MeasureStringX(font,tostring(text or ""))
end
local function charEnd(text,at)
    local b=string.byte(text,at) or 0
    local nextCode=string.byte(text,at+1)
    if b>=55296 and b<=56319 and nextCode and nextCode>=56320 and nextCode<=57343 then
        return at+1
    end
    local n=b>=194 and b<=223 and 2 or b>=224 and b<=239 and 3
        or b>=240 and b<=244 and 4 or 1
    -- Lua test hosts use UTF-8; Kahlua reader strings use Java code units.
    for i=1,n-1 do
        local c=string.byte(text,at+i)
        if not c or c<128 or c>191 then return at end
    end
    return math.min(#text,at+n-1)
end
local function wrap(font,text,width)
    text=tostring(text or "")
    width=math.max(8,width)
    if measure(font,text)<=width then return {text} end
    local lines,line={},""
    local at=1
    while at<=#text do
        local last=charEnd(text,at)
        local character=string.sub(text,at,last)
        if line~="" and measure(font,line..character)>width then
            lines[#lines+1]=line;line=""
        end
        line=line..character;at=last+1
    end
    lines[#lines+1]=line
    return lines
end

function U.compact(rows)
    local result={}
    local i=1
    while i<=#rows do
        local row=rows[i]
        local nextRow=rows[i+1]
        if row.kind=="progress" and row.role=="global" and nextRow
            and nextRow.role=="personal" and row.goalKey==nextRow.goalKey then
            row={kind="goal",label=row.goalLabel,global=row.countValue,
                personal=nextRow.countValue,globalDone=row.done,personalDone=nextRow.done,
                headers=row.headers,goalKey=row.goalKey}
            i=i+1
        end
        local action=rows[i+1]
        if action and action.kind=="submit" and row.goalKey==action.goalKey then
            row.action={text=action.text,url=action.url};i=i+1
        end
        result[#result+1]=row;i=i+1
    end
    return result
end

-- Geometry is built on paginate, never measured every render frame.
function U.layout(rows,width,font)
    local fontHeight=getTextManager():getFontHeight(font)
    local lineStep=fontHeight+3
    local padding=12
    local inner=math.max(30,width-padding*2)
    local y=0
    local draws,hits={},{}
    local stripe=0
    local tableOpen=false
    local groupHasAction=false
    local function rectangle(x,top,w,h,color,border)
        draws[#draws+1]={kind=border and "border" or "rect",x=x,y=top,w=w,h=h,color=color}
    end
    local function text(lines,x,top,w,color,align)
        for index,value in ipairs(lines) do
            local tw=measure(font,value)
            local left=align=="right" and (x+w-tw)
                or align=="centre" and (x+(w-tw)/2) or x
            draws[#draws+1]={kind="text",text=value,x=left,y=top+(index-1)*lineStep,
                h=fontHeight,color=color,font=font}
        end
    end
    local function button(action,left,top,w,h)
        local disabled=action.disabled==true or not action.url
        local lines=wrap(font,action.text,w-16)
        local spans={}
        for i,value in ipairs(lines) do
            spans[#spans+1]={text=value,x=(w-measure(font,value))/2,y=6+(i-1)*lineStep}
        end
        draws[#draws+1]={kind="button",x=left,y=top,w=w,h=h,spans=spans,font=font,
            disabled=disabled or nil,url=not disabled and action.url or nil}
        if not disabled then hits[#hits+1]={url=action.url,x1=left,x2=left+w,y1=top,y2=top+h} end
    end
    local function columns(hasAction)
        local actionWidth=hasAction and math.min(inner,math.max(72,inner*0.24)) or 0
        local stacked=hasAction and inner<370
        local available=(not hasAction or stacked) and inner or inner-actionWidth-12
        local labelWidth=available*0.44
        local personalWidth=available*0.25
        local globalWidth=available-labelWidth-personalWidth-16
        return labelWidth,personalWidth,globalWidth,actionWidth,stacked
    end
    for rowIndex,row in ipairs(rows) do
        if row.kind=="heading" then
            tableOpen=false;stripe=0
            local rightWidth=math.min(inner*0.49,measure(font,row.status))
            local leftWidth=math.max(8,inner-rightWidth-16)
            local left=wrap(font,row.label,leftWidth)
            local right=wrap(font,row.status,rightWidth)
            local height=math.max(#left,#right)*lineStep+24
            rectangle(0,y,width,height,palette.heading)
            text(left,padding,y+12,leftWidth,palette.title)
            text(right,padding+inner-rightWidth,y+12,rightWidth,
                row.muted and palette.muted or palette.done,"right")
            y=y+height
        elseif row.kind=="goal" then
            if not tableOpen then
                groupHasAction=false
                for candidate=rowIndex,#rows do
                    if rows[candidate].kind~="goal" then break end
                    if rows[candidate].action then groupHasAction=true end
                end
            end
            local lw,pw,gw,aw,stacked=columns(groupHasAction)
            local px=padding+lw+8
            local gx=px+pw+8
            if not tableOpen then
                local headings=row.headers or {"","",""}
                local hl=wrap(font,headings[1],lw)
                local hp=wrap(font,headings[2],pw)
                local hg=wrap(font,headings[3],gw)
                local hh=math.max(#hl,#hp,#hg)*lineStep+20
                rectangle(0,y,width,hh,palette.background)
                text(hl,padding,y+10,lw,palette.muted)
                text(hp,px,y+10,pw,palette.muted,"centre")
                text(hg,gx,y+10,gw,palette.muted,"centre")
                y=y+hh;tableOpen=true
            end
            local label=wrap(font,row.label,lw)
            local personal=wrap(font,row.personal,pw)
            local global=wrap(font,row.global,gw)
            local actionLines=row.action and wrap(font,row.action.text,aw-16) or {}
            local bh=math.max(1,#actionLines)*lineStep+12
            local height=math.max(#label,#personal,#global)*lineStep+24
            if row.action then height=stacked and (height+bh+8) or math.max(height,bh+16) end
            stripe=stripe+1
            rectangle(0,y,width,height,stripe%2==1 and palette.odd or palette.even)
            text(label,padding,y+12,lw,palette.text)
            text(personal,px,y+12,pw,row.personalDone and palette.done or palette.text,"centre")
            text(global,gx,y+12,gw,row.globalDone and palette.done or palette.text,"centre")
            if row.action then
                local by=stacked and (y+height-bh-8) or (y+(height-bh)/2)
                button(row.action,width-padding-aw,by,aw,bh)
            end
            y=y+height
        elseif row.kind=="progress" then
            tableOpen=false;stripe=stripe+1
            local valueWidth=math.min(inner*0.47,math.max(measure(font,row.value),70))
            local labelWidth=math.max(8,inner-valueWidth-16)
            local label=wrap(font,row.label,labelWidth)
            local value=wrap(font,row.value,valueWidth)
            local height=math.max(#label,#value)*lineStep+24
            local aw,bh
            if row.action then
                aw=math.min(inner,measure(font,row.action.text)+24)
                bh=#wrap(font,row.action.text,aw-16)*lineStep+12
                height=height+bh+8
            end
            rectangle(0,y,width,height,stripe%2==1 and palette.odd or palette.even)
            text(label,padding,y+12,labelWidth,palette.text)
            text(value,padding+inner-valueWidth,y+12,valueWidth,row.done and palette.done or palette.text,"right")
            if row.action then button(row.action,width-padding-aw,y+height-bh-8,aw,bh) end
            y=y+height
        elseif row.kind=="reward" then
            tableOpen=false
            local lines=wrap(font,row.text,inner-((row.url or row.button) and 16 or 0))
            local height=#lines*lineStep+28
            rectangle(0,y,width,height,row.code=="incomplete" and palette.background or palette.footer)
            rectangle(0,y,width,1,palette.rule)
            if row.url or row.button then
                local aw=math.min(inner,measure(font,row.text)+28)
                local bh=#wrap(font,row.text,aw-16)*lineStep+12
                height=math.max(height,bh+16)
                button({text=row.text,url=row.url,disabled=row.disabled},padding,y+8,aw,bh)
            else
                local color=row.code=="claimed" and palette.done
                    or row.code=="incomplete" and palette.muted or palette.reward
                text(lines,padding,y+14,inner,color)
            end
            y=y+height
        end
    end
    return {draws=draws,hits=hits,height=y+10,width=width}
end


U.wrap=wrap
U.palette=palette
return U
