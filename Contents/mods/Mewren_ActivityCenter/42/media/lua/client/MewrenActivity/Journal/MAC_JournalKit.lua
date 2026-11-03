-- Second-generation journal widgets shared by the activity and notice windows.
-- All artwork comes from the same MewrenActivity texture folder as the task
-- journal: nine-slice frames, action/quiet buttons, gift/done/lock glyphs.
require "MewrenActivity/MAC_UITheme"
MAC_JournalKit=MAC_JournalKit or {}
local K=MAC_JournalKit
if K.ready then return K end
K.ready=true
local Theme=MewrenActivityClient.UITheme
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Journal=require "MewrenActivity/MAC_TaskJournal"
local colors=Style.colors
local art,ink,caption,rich,hit,rule,button,section=Journal.art,Journal.ink,Journal.caption,
    Journal.rich,Journal.hit,Journal.rule,Journal.button,Journal.section
K.Theme=Theme;K.Style=Style;K.Journal=Journal;K.colors=colors

-- JournalScroll reads draw colours positionally as {r,g,b,a}.
function K.rgba(color)
    return {color.r,color.g,color.b,color.a or 1}
end
function K.px(unit,value)
    return math.max(1,math.floor(value*(unit or 1)+.5))
end
function K.wrap(pane,value,x,y,size,color,width,font)
    return Journal.lines(pane,value,x,y,size,color,width,font)
end
function K.caption(pane,value,x,y,size,color,width,font)
    caption(pane,value,x,y,size,color,width,font)
end
-- Section band ("任务目标" style) reused for every inner heading.
function K.section(pane,y,label,progress,icon)
    return section(pane,y,label,progress,icon)
end
function K.text(label) return getText("IGUI_MewrenActivity_"..label) end

-- Flat journal surfaces; the nine-slice art is reserved for frames and buttons.
function K.fill(pane,x,y,w,h,color,alpha)
    if w<=0 or h<=0 then return end
    pane.draws[#pane.draws+1]={kind="rect",x=x,y=y,w=w,h=h,color=K.rgba({r=color.r,g=color.g,b=color.b,a=alpha or color.a or 1})}
end
function K.edge(pane,x,y,w,h,color,alpha)
    if w<=0 or h<=0 then return end
    pane.draws[#pane.draws+1]={kind="border",x=x,y=y,w=w,h=h,color=K.rgba({r=color.r,g=color.g,b=color.b,a=alpha or color.a or 1})}
end

-- Resource bar used by the sign-in and activity pages.
function K.meter(pane,x,y,w,h,ratio,unit)
    unit=unit or 1
    w=math.max(2,w)
    K.fill(pane,x,y,w,h,{r=.13,g=.12,b=.105,a=1},1)
    K.edge(pane,x,y,w,h,colors.BorderSoft,.55)
    local value=math.max(0,math.min(1,tonumber(ratio) or 0))
    if value<=0 then return y end
    local innerW=math.max(1,math.floor((w-2)*value))
    K.fill(pane,x+1,y+1,innerW,math.max(1,h-2),{r=.76,g=.65,b=.46,a=.82},1)
    K.fill(pane,x+1,y+1,innerW,math.max(1,math.floor((h-2)/3)),{r=.94,g=.85,b=.68,a=.34},1)
    return y
end

function K.itemName(fullType)
    if getItemNameFromFullType and fullType then
        local ok,name=pcall(getItemNameFromFullType,fullType)
        if ok and type(name)=="string" and name~="" then return name end
    end
    return tostring(fullType or "")
end
function K.currencyName(kind)
    return kind=="MewCoins" and getText("IGUI_MewrenActivity_MewCoins")
        or getText("IGUI_MewrenActivity_WinterCoins")
end
-- Server reward rows keep their protocol shape; only the card text changes.
function K.rewardCards(row)
    local cards={}
    if type(row)~="table" then return cards end
    local total=(row.currency and 1 or 0)+(row.items and #row.items or 0)
    if row.currency then
        cards[#cards+1]={label=(total==1 and row.label) or row.label or K.currencyName(row.currency.type),
            amount=tonumber(row.currency.amount) or 0,currency=row.currency.type}
    end
    for _,entry in ipairs(row.items or {}) do
        local name=(total==1 and row.label) or K.itemName(entry.item)
        cards[#cards+1]={label=name,amount=tonumber(entry.amount) or 1,item=entry.item}
    end
    return cards
end

local function valueWidth(value,unit)
    return Style.width(value,UIFont.Small,15*unit)
end
local function progressRow(pane,row,y,width,unit)
    local px=function(v)return K.px(unit,v) end
    local done=row.done==true
    local value=row.value or (tostring(row.current or 0).." / "..tostring(row.target or 0))
    local valueW=valueWidth(value,unit)
    local labelW=math.max(px(40),width-valueW-px(52))
    art(pane,done and "Journal_Done" or "Journal_Idle",px(8),y+px(3),px(20),px(20),done and 1 or .9)
    local endY=Journal.lines(pane,row.label,px(36),y,18,done and colors.TextMuted or colors.Text,labelW)
    caption(pane,value,width-valueW,y+px(1),15,done and colors.Success or colors.Action)
    return math.max(endY-y,px(26))
end
local function goalRow(pane,row,y,width,unit)
    local px=function(v)return K.px(unit,v) end
    local global=row.global or ""
    local personal=row.personal or ""
    local headers=row.headers or {}
    local lines={}
    if global~="" then lines[#lines+1]={(headers[3] or "")..global,row.globalDone} end
    lines[#lines+1]={(headers[2] or "")..personal,row.personalDone}
    local valueW=0
    for _,line in ipairs(lines) do valueW=math.max(valueW,valueWidth(line[1],unit)) end
    local labelW=math.max(px(40),width-valueW-px(52))
    art(pane,(row.personalDone and row.globalDone) and "Journal_Done" or "Journal_Target",px(8),y+px(3),px(20),px(20),1)
    local endY=Journal.lines(pane,row.label,px(36),y,18,colors.Text,labelW)
    for index,line in ipairs(lines) do
        caption(pane,line[1],width-valueW,y+px(1)+(index-1)*px(19),15,
            line[2] and colors.Success or colors.Action)
    end
    local height=math.max(endY-y,#lines*px(19))
    if row.action and row.action.url then
        local label=Style.fit(row.action.text or "",UIFont.Medium,16*unit,width-px(80))
        local w=math.min(width,Style.width(label,UIFont.Medium,16*unit)+px(46))
        button(pane,row.action.url,width-w,y+height+px(6),w,px(34),label,false,false)
        height=height+px(44)
    end
    return math.max(height,px(26))
end
local function rewardRow(pane,row,y,width,unit)
    local px=function(v)return K.px(unit,v) end
    if row.url then
        local label=Style.fit(row.text or "",UIFont.Medium,17*unit,width-px(70))
        local w=math.min(width,Style.width(label,UIFont.Medium,17*unit)+px(62))
        button(pane,row.url,width-w,y,w,px(40),label,row.disabled==true,false)
        return px(48)
    end
    local icon=row.code=="claimed" and "Journal_Done"
        or row.code=="incomplete" and "Journal_Lock" or "Journal_Gift"
    local color=row.code=="claimed" and colors.Success
        or row.code=="incomplete" and colors.TextWeak or colors.Action
    art(pane,icon,px(8),y+px(6),px(22),px(22),row.code=="incomplete" and .72 or 1)
    local endY=Journal.lines(pane,row.text,px(36),y+px(6),17,color,width-px(48))
    return math.max(endY-y,px(32))
end

-- Live activity/campaign rows inside an event description. The rows keep the
-- server-provided URLs, so claim and delivery behaviour is unchanged.
function K.liveRows(pane,rows,y,width,unit)
    local px=function(v)return K.px(unit,v) end
    for _,row in ipairs(rows or {}) do
        if type(row)=="table" then
            local height=0
            if row.kind=="heading" then
                y=y+px(6)
                rule(pane,y,width-px(10))
                y=y+px(9)
                art(pane,"Mainline_Chapter",0,y,px(18),px(18),row.muted and .6 or 1)
                caption(pane,row.label,px(24),y-px(2),19,row.muted and colors.TextWeak or colors.Action,width-px(26))
                height=px(24)
                if row.status and row.status~="" then
                    caption(pane,row.status,px(24),y-px(2)+height,14,row.muted and colors.TextWeak or colors.TextMuted,width-px(26))
                    height=height+px(18)
                end
                y=y+height+px(2)
            elseif row.kind=="progress" then
                height=progressRow(pane,row,y,width,unit)
                y=y+height+px(2)
            elseif row.kind=="goal" then
                height=goalRow(pane,row,y,width,unit)
                y=y+height+px(2)
            elseif row.kind=="reward" then
                height=rewardRow(pane,row,y,width,unit)
                y=y+height+px(2)
            elseif row.kind=="submit" and row.url then
                local label=Style.fit(row.text or "",UIFont.Medium,16*unit,width-px(80))
                local w=math.min(width,Style.width(label,UIFont.Medium,16*unit)+px(46))
                button(pane,row.url,width-w,y,w,px(34),label,false,false)
                y=y+px(42)
            end
        end
    end
    return y
end
function K.progressText(current,target)
    return tostring(current or 0).."/"..tostring(target or 0)
end
function K.text(label) return getText("IGUI_MewrenActivity_"..label) end
return K
