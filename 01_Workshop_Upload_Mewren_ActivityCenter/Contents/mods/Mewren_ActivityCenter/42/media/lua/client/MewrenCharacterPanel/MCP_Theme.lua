-- 个人面板第二代绘制适配层。复用整合包现有素材与九宫格函数，
-- 仅替换颜色和绘制；窗口、页面、装备格的几何与操作由原模块管理。
local MCP = require "MewrenCharacterPanel/MCP_Core"
local Journal = require "MewrenActivity/Mainline/MML_JournalStyle"
local Shared = require "MewrenActivity/MAC_UITheme"
local T = {}
MCP.Theme = T
local function color(hex, a)
    return {r=tonumber(hex:sub(1,2),16)/255,g=tonumber(hex:sub(3,4),16)/255,
        b=tonumber(hex:sub(5,6),16)/255,a=a or 1}
end
local Ink=Journal.colors
T.colors = {
    shell=color("1F1F1D"), panel=color("22211E"), raised=color("35322C"),
    selection=color("484037"), action=Ink.Action, border=Ink.BorderSoft,
    text=Ink.Text, muted=Ink.TextMuted, weak=Ink.TextWeak,
    health=Ink.Danger, endurance=Ink.Success, black=color("11100E"),
}
local textures = {}
function T.texture(name)
    if textures[name] == nil then
        textures[name] = getTexture("media/textures/MewrenCharacterPanel/"..name..".png") or false
    end
    return textures[name] or nil
end
function T.rect(ui,x,y,w,h,c,a)
    if w>0 and h>0 then ui:drawRect(x,y,w,h,a or c.a,c.r,c.g,c.b) end
end
function T.border(ui,x,y,w,h,c,a)
    if w>0 and h>0 then ui:drawRectBorder(x,y,w,h,a or c.a,c.r,c.g,c.b) end
end
function T.fontHeight(font)
    return MCP.safe(function() return getTextManager():getFontHeight(font or UIFont.Small) end,16)
end
function T.measure(text,font,size)
    return getTextManager():MeasureStringX(font or UIFont.Small,tostring(text or ""))
        * (size or 16)/math.max(1,T.fontHeight(font))
end
function T.fit(value,width,font,size)
    local text=tostring(value or "")
    if width<=0 then return "" end
    if T.measure(text,font,size)<=width then return text end
    local suffix="..."
    if T.measure(suffix,font,size)>width then return "" end
    local used,index="",1
    while index<=#text do
        local char,nextIndex=MCP.nextCharacter(text,index)
        if T.measure(used..char..suffix,font,size)>width then break end
        used=used..char;index=nextIndex
    end
    return used..suffix
end
function T.write(ui,text,x,y,size,c,align,font)
    font=font or UIFont.Small;c=c or T.colors.text;text=tostring(text or "")
    local zoom=(size or 16)/math.max(1,T.fontHeight(font))
    local w=T.measure(text,font,size)
    if align=="right" then x=x-w elseif align=="center" then x=x-w/2 end
    -- Same Java zoom overload as the supplied Activity Center; respects UTF-8.
    if ui.javaObject then
        ui.javaObject:DrawText(font,text,math.floor(x+.5),math.floor(y+.5),zoom,c.r,c.g,c.b,c.a)
    else ui:drawText(text,x,y,c.r,c.g,c.b,c.a,font) end
end
-- 文字、数字素材和原字号接口保持不变。
function T.outlinedWrite(ui,text,x,y,size,c,align,font)
    -- Outline the glyphs only; the equipped item underneath stays visible.
    for _,offset in ipairs({{-1,0},{1,0},{0,-1},{0,1}}) do
        T.write(ui,text,x+offset[1],y+offset[2],size,T.colors.black,align,font)
    end
    T.write(ui,text,x,y,size,c,align,font)
end
-- F「霜火刻印」: custom numeral artwork; Chinese labels retain the native font.
local levelDigits=require "MewrenCharacterPanel/MCP_LevelDigits"
function T.levelNumber(ui,value,x,y,height,maxWidth)
    local text=tostring(math.max(0,math.floor(tonumber(value) or 0)))
    local rawWidth=0
    for i=1,#text do rawWidth=rawWidth+levelDigits.widths[tonumber(text:sub(i,i))+1] end
    rawWidth=rawWidth+levelDigits.spacing*(#text-1)
    local scale=height/levelDigits.height
    if maxWidth and rawWidth*scale>maxWidth then scale=maxWidth/rawWidth end
    local drawHeight=levelDigits.height*scale
    local drawY=math.floor(y+(height-drawHeight)/2+.5)
    local startX=x
    for i=1,#text do
        local digit=tonumber(text:sub(i,i))
        local width=levelDigits.widths[digit+1]*scale
        local tex=T.texture("LevelF_"..digit)
        if tex then
            local drawX=math.floor(x+.5)
            local drawWidth=math.max(1,math.floor(x+width+.5)-drawX)
            ui:drawTextureScaled(tex,drawX+1,drawY+1,drawWidth,drawHeight,.55,0,0,0)
            -- Each file contains one glyph, including its ivory-gold bevel.
            ui:drawTextureScaled(tex,drawX,drawY,drawWidth,drawHeight,1,1,1,1)
        end
        x=x+width
        if i<#text then x=x+levelDigits.spacing*scale end
    end
    return x-startX
end
function T.frame(ui,x,y,w,h)
    T.rect(ui,x,y,w,h,T.colors.shell)
    Journal.frame(ui,x,y,w,h,math.min(1,w/1240))
end
function T.panel(ui,x,y,w,h)
    T.rect(ui,x,y,w,h,T.colors.shell)
    T.border(ui,x,y,w,h,T.colors.border,.45)
end
function T.header(ui)
    -- 与交易站0.8.2一致：整条标题区只使用一张森林山脉素材。
    -- 保留个人面板原来的标题区高度及菜单位置。
    local x,y,w,h=6,6,ui.width-13,ui.headerBottom-6
    Shared.DrawTexture(ui,"Journal_Header",x,y,w,h,.94)
    Journal.fade(ui,x,y,w,h,{r=.060,g=.058,b=.054},0,.24,true)
    T.rect(ui,4,ui.headerBottom,ui.width-8,1,T.colors.border,.65)
    -- 标题图在外框之后绘制，补绘原区域边缘，避免图像遮住九宫格。
    Journal.frame(ui,0,0,ui.width,ui.height,math.min(1,ui.width/1240))
end
function T.wrap(value,width,size,font)
    local text=tostring(value or ""):gsub("<LINE>","\n"):gsub("<BR>","\n"):gsub("<[^>]*>","")
    local lines,line,index={},"",1
    while index<=#text do
        local ch,nextIndex=MCP.nextCharacter(text,index)
        if ch=="\n" then lines[#lines+1]=line;line=""
        elseif line~="" and T.measure(line..ch,font,size)>width then
            lines[#lines+1]=line;line=ch
        else line=line..ch end
        index=nextIndex
    end
    if line~="" then lines[#lines+1]=line end
    return lines
end
function T.button(button,label,active,small)
    local c=T.colors
    button.mcpLabel=label;button.mcpActive=active or false
    button.background=false
    button.prerender=function(b)
        local enabled=b.enable~=false
        local over=enabled and b.mouseOver==true and b:isMouseOver()
        if b.mcpActive and enabled then
            Journal.button(b,0,0,b.width,b.height,over,b.pressed,false,true)
        else Journal.quietButton(b,0,0,b.width,b.height,over,enabled and b.pressed) end
    end
    button.render=function(b)
        local size=small and 18 or 22
        T.write(b,T.fit(b.mcpLabel,b.width-12,UIFont.Medium,size),b.width/2,
            (b.height-size)/2,size,b.mcpTextColor or (b.mcpActive and c.action or c.muted),"center",UIFont.Medium)
    end
end
function T.closeButton(button)
    local c=T.colors
    button.background=false
    button.prerender=function(b)
        local over=b.mouseOver==true and b:isMouseOver()
        local tint=over and c.action or c.text
        Journal.quietButton(b,0,0,b.width,b.height,over,b.pressed)
        local tex=Shared.Texture("UI_Close")
        if tex then
            local s=math.min(20,b.width-6)
            b:drawTextureScaled(tex,(b.width-s)/2,(b.height-s)/2,s,s,1,tint.r,tint.g,tint.b)
        else T.write(b,getText("IGUI_MewrenGuild_V021_8db71ed28b0f"),b.width/2,(b.height-20)/2,20,tint,"center") end
    end
    button.render=function() end
end
return T
