-- Journal-only painting. Activity / notice windows retain their shared theme.
local Theme=require "MewrenActivity/MAC_UITheme"
local S={}
local function rgb(r,g,b,a)return {r=r/255,g=g/255,b=b/255,a=a or 1}end
-- The three Activity Center pages share one compact header (80 logical px).
-- Its panorama is cropped, never vertically stretched or re-positioned per page.
S.ACTIVITY_HEADER_HEIGHT=80
S.CATALOG_OVERLAY_TOP=S.ACTIVITY_HEADER_HEIGHT
S.colors={
    Text=rgb(225,222,213),TextMuted=rgb(172,169,159),TextWeak=rgb(129,126,119),
    Action=rgb(217,187,132),Success=rgb(154,202,157),Black=rgb(39,32,23),
    Danger=rgb(204,132,113),BorderSoft=rgb(116,108,91),
}
function S.unit(owner)return owner.scale or owner.width/1240 end
function S.px(value,scale)return math.max(1,math.floor(value*(scale or 1)+.5))end
-- Geometry measured from the supplied 1591 x 910 reference window.
function S.shellMetrics(scale)
    local function px(v)return S.px(v,scale)end
    return {MenuX=px(26),MenuY=px(77),MenuWidth=px(204),MenuHeight=px(45),MenuGap=px(10),
        HeaderBottom=px(122),BodyTop=px(135),TitleX=px(112),TitleY=px(11),TitleWidth=px(245),TitleHeight=px(33),
        BylineX=px(112),BylineY=px(49),BylineWidth=px(145),BylineHeight=px(21),
        CloseSize=px(35),CloseMargin=px(10),CloseGlyphSize=px(20)}
end
function S.activityShellMetrics(scale)
    -- Do not change the journal, notice or daily-sign-in shell metrics.
    local m=S.shellMetrics(scale)
    m.HeaderBottom=S.px(S.ACTIVITY_HEADER_HEIGHT,scale)
    m.BodyTop=m.HeaderBottom
    return m
end
function S.layout(width,height,scale)
    local function px(v)return S.px(v,scale)end
    local m={pad=px(28),topPad=px(12),listPad=px(10),panelGap=px(8),sectionGap=px(12),scrollGutter=px(14),
        footerHeight=px(120),footerContentY=px(43),rewardHeight=px(64),actionWidth=px(207)}
    m.rail=px(407);m.rightX=m.rail+m.panelGap;m.rightWidth=width-m.rightX
    m.footerY=height-m.footerHeight
    return m
end
function S.width(text,font,size)
    return getTextManager():MeasureStringX(font,tostring(text or ""))*size/Theme.FontHeight(font,18)
end
-- Standard Lua uses UTF-8 bytes; PZ/Kahlua strings use UTF-16 indices.
-- Probe with ASCII only: non-ASCII Lua literals can be truncated by Kahlua.
local wideCharacters=pcall(string.char,256)
local stringsUseUTF8=not wideCharacters
local function characters(text)
    local chars={};local i=1
    while i<=#text do
        local byte=text:byte(i);local n=1
        if stringsUseUTF8 and byte>=192 and byte<=247 then
            n=byte<224 and 2 or (byte<240 and 3 or 4)
        end
        chars[#chars+1]=text:sub(i,i+n-1);i=i+n
    end
    return chars
end
function S.fit(text,font,size,width)
    text=tostring(text or "")
    if S.width(text,font,size)<=width then return text end
    local chars=characters(text)
    while #chars>0 and S.width(table.concat(chars).."...",font,size)>width do table.remove(chars) end
    return table.concat(chars).."..."
end
function S.wrap(text,font,size,width)
    local lines={};local line=""
    for _,c in ipairs(characters(tostring(text or "")))do
        if c=="\n" then lines[#lines+1]=line;line=""
        else
            if line~="" and S.width(line..c,font,size)>width then lines[#lines+1]=line;line="" end
            line=line..c
        end
    end
    if line~="" then lines[#lines+1]=line end
    return lines
end
function S.text(ui,text,x,y,font,color,size,shadow)
    color=color or S.colors.Text;size=size or 18;font=font or UIFont.Small
    if shadow then Theme.Write(ui,text,x+1,y+1,font,{r=0,g=0,b=0,a=.88},size) end
    Theme.Write(ui,text,x,y,font,color,size)
end
function S.fade(ui,x,y,w,h,color,first,last,horizontal)
    local steps=24
    for i=0,steps-1 do
        local a=first+(last-first)*(i+.5)/steps
        if horizontal then ui:drawRect(x+w*i/steps,y,w/steps+1,h,a,color.r,color.g,color.b)
        else ui:drawRect(x,y+h*i/steps,w,h/steps+1,a,color.r,color.g,color.b) end
    end
end
function S.rule(ui,x,y,w,alpha)
    Theme.DrawTexture(ui,"Mainline_Divider",x,y,w,3,alpha or .72)
end
-- Each piece is an independent PNG, loaded like any other game UI texture.
-- Never use Texture.split or inherit a subtexture's original offsets.
function S.skin(ui,prefix,x,y,w,h,inset,alpha,tint)
    local c=math.max(1,math.min(math.floor(inset+.5),math.floor(w/3),math.floor(h/3)))
    local innerW,innerH=w-c*2,h-c*2
    local boxes={
        {"C",x+c,y+c,innerW,innerH},{"TL",x,y,c,c},{"T",x+c,y,innerW,c},{"TR",x+w-c,y,c,c},
        {"L",x,y+c,c,innerH},{"R",x+w-c,y+c,c,innerH},
        {"BL",x,y+h-c,c,c},{"B",x+c,y+h-c,innerW,c},{"BR",x+w-c,y+h-c,c,c},
    }
    for _,box in ipairs(boxes)do
        if box[4]>0 and box[5]>0 and (box[1]~="C" or prefix~="JournalFrame") then Theme.DrawTexture(ui,prefix.."_"..box[1],box[2],box[3],box[4],box[5],alpha or 1,tint) end
    end
end
-- Preserve the original aspect ratio when showing posters in differently
-- shaped panels. Disabling ownClip allows an outer viewport to do clipping.
function S.cover(ui,texture,x,y,w,h,alpha,ownClip)
    if not texture or w<=0 or h<=0 then return false end
    local tw,th=texture:getWidth(),texture:getHeight()
    if not tw or not th or tw<=0 or th<=0 then return false end
    local factor=math.max(w/tw,h/th)
    local dw,dh=math.ceil(tw*factor),math.ceil(th*factor)
    if ownClip~=false then ui:setStencilRect(x,y,w,h) end
    ui:drawTextureScaled(texture,math.floor(x+(w-dw)/2),math.floor(y+(h-dh)/2),
        dw,dh,alpha or 1,1,1,1)
    if ownClip~=false then ui:clearStencilRect() end
    return true
end

function S.frame(ui,x,y,w,h,scale)
    S.skin(ui,"JournalFrame",x,y,w,h,S.px(11,scale),1)
end
-- The same textured edges and corner geometry in every control state.
function S.quietButton(ui,x,y,w,h,hover,pressed)
    S.skin(ui,"JournalQuiet",x,y,w,h,math.max(5,h*.15),hover and .96 or .82)
    if pressed then ui:drawRect(x+2,y+2,w-4,h-4,.16,0,0,0) end
end
function S.button(ui,x,y,w,h,hover,pressed,disabled,selected)
    if disabled then
        S.quietButton(ui,x,y,w,h,false,false)
        return
    end
    S.skin(ui,selected and "JournalSelect" or "JournalAction",x,y,w,h,math.max(5,h*.15),hover and 1 or .94)
    if pressed then ui:drawRect(x+2,y+2,w-4,h-4,.16,0,0,0) end
end
function S.nav(ui,d,y,hover,pressed)
    if d.selected then S.skin(ui,"JournalSelect",d.x,y,d.w,d.h,6,hover and 1 or .94)
    elseif d.active then
        S.skin(ui,"JournalSelect",d.x,y,d.w,d.h,6,.45)
    elseif hover then ui:drawRect(d.x+2,y+1,d.w-4,d.h-2,.07,.88,.76,.50) end
    if pressed then ui:drawRect(d.x+2,y+2,d.w-4,d.h-4,.14,0,0,0) end
end
function S.icon(ui,name,x,y,size,alpha)
    Theme.DrawTexture(ui,name,x,y,size,size,alpha or 1)
end
local itemTextures={}
local itemRetryAt={}
function S.itemTexture(item)
    if not item or not getScriptManager then return nil end
    if itemTextures[item]~=nil then return itemTextures[item] or nil end
    local now=getTimestampMs()
    if itemRetryAt[item] and now<itemRetryAt[item] then return nil end
    local ok,texture=pcall(function()
        local script=getScriptManager():FindItem(item)
        return script and script:getNormalTexture()
    end)
    -- Do not cache failures: a dependent mod can register its item later.
    if ok and texture then itemTextures[item]=texture;itemRetryAt[item]=nil;return texture end
    itemRetryAt[item]=now+2000
end
function S.rewardIcon(ui,d,y)
    if d.provider=='guildReputation' then
        local texture=getTexture('media/textures/MewrenGuild/Presentation/shield.png')
        if texture then ui:drawTextureScaled(texture,d.x,y,d.w,d.h,1,.84,.70,.42) end
        return
    end
    local texture=S.itemTexture(d.item)
    if texture then
        local tw,th=texture:getWidth(),texture:getHeight()
        local factor=math.min(d.w/math.max(1,tw),d.h/math.max(1,th))
        ui:drawTextureScaled(texture,d.x+(d.w-tw*factor)/2,y+(d.h-th*factor)/2,tw*factor,th*factor,1,1,1,1)
    else
        local icon=d.currency and "Journal_Coin" or (d.item=="Base.HuntingKnife" and "Journal_Knife"
            or (d.provider=="blueprint" and "Journal_Scroll" or "Journal_Gift"))
        S.icon(ui,icon,d.x,y,math.min(d.w,d.h),1)
    end
end
function S.arrow(ui,x,y,size,expanded,locked)
    local c=locked and S.colors.TextWeak or S.colors.Action
    for i=0,size-1 do
        if expanded then
            local width=size-i
            ui:drawRect(x+i/2,y+i,width,1,.9,c.r,c.g,c.b)
        else
            local half=(size-1)/2
            local width=math.max(1,half-math.abs(i-half))
            ui:drawRect(x,y+i,width,1,.9,c.r,c.g,c.b)
        end
    end
end
function S.scrollbar(ui,hover)
    local top,h=ui:thumb();if not top then return end
    local u=ui.unit or 1;local w=S.px(5,u);local x=ui.width-S.px(7,u)
    ui:drawRect(x,0,w,ui.height,.65,.095,.091,.083)
    ui:drawRect(x,top,w,h,.95,.50,.48,.43)
    ui:drawRect(x,top,w,1,.74,.70,.67,.58)
    ui:drawRect(x,top,1,h,.40,.76,.69,.54)
    if hover or ui.dragging then ui:drawRect(x,top,w,h,.18,1,.84,.57) end
end
-- Shared header painter; existing journal shells and compatibility windows
-- use this same texture lookup, geometry, fade and cache.
function S.header(ui,u,m,kind)
    local domain=kind or ui.chromeKind or "task"
    -- All three windows use the same photographic task header artwork.
    -- Notice alone reads a vertically cropped copy, preserving the mountain
    -- panorama without squashing the source to fit its shorter title bar.
    local banner=domain=="notice" and "Journal_Header_Notice_Crop" or "Journal_Header"
    local forest=Theme.Texture(banner)
    if forest then
        -- Draw the original 122px panorama at its original size. The common
        -- 80px header stencil below hides its lower part; no aspect distortion.
        local sourceBottom=(domain=="activity" and ui.kind=="events")
            and S.px(122,u) or m.HeaderBottom
        ui:drawTextureScaled(forest,S.px(4,u),S.px(4,u),ui.width-S.px(8,u),sourceBottom-S.px(4,u),.94,1,1,1)
        S.fade(ui,S.px(4,u),S.px(4,u),ui.width-S.px(8,u),sourceBottom-S.px(4,u),{r=.060,g=.058,b=.054},0,.24,true)
    end
    -- The lobby alone blends the *bottom* of the same shared panorama into
    -- its black canvas. Do not resize/reposition the header artwork, and do
    -- not apply this blend to catalog/detail: catalog retains its gold rule.
    if domain=="activity" and ui.kind=="events" and ui.section=="lobby" then
        local top=S.px(43,u)
        local bottom=m.HeaderBottom
        if bottom>top then
            local canvas={r=.012,g=.012,b=.012}
            S.fade(ui,0,top,ui.width,bottom-top,canvas,0,1,false)
            -- Terminate at the exact canvas color, so no one-pixel seam or
            -- strip of the panorama survives below the header stencil.
            local seal=S.px(2,u)
            ui:drawRect(0,bottom-seal,ui.width,seal,1,canvas.r,canvas.g,canvas.b)
        end
    end
end
-- title/byline are optional so every journal window shares one shell painter.
function S.shell(ui,title,byline)
    local u=ui.scale or 1;local m=ui.shellMetrics or S.shellMetrics(u)
    local eventChrome=ui.chromeKind=="activity" and ui.kind=="events"
    ui:drawRect(0,0,ui.width,ui.height,1,.123,.120,.112)
    -- One 80px header and one identical panoramic crop for lobby, catalog and
    -- detail. No page-dependent resizing, positioning or partial overlays.
    if eventChrome then ui:setStencilRect(0,0,ui.width,m.HeaderBottom) end
    S.header(ui,u,m)
    if eventChrome then
        -- End the shared header sharply at its 80px boundary. Do not fade the
        -- panorama into the body; the catalog draws its own textured gold rule.
        ui:clearStencilRect()
    end
    -- These title/byline coordinates and font sizes never vary by page.
    S.text(ui,title or getText("IGUI_MewrenJournal_WindowTitle"),m.TitleX,m.TitleY,UIFont.Large,S.colors.Action,30*u,true)
    S.text(ui,byline or getText("IGUI_MewrenJournal_Byline"),m.BylineX,m.BylineY,UIFont.Small,S.colors.Text,18*u,true)
    if not eventChrome then
        ui:drawRect(S.px(3,u),m.HeaderBottom,ui.width-S.px(6,u),1,.65,.43,.40,.33)
    end
    local close=ui.closeButton;local hover=close.mouseOver==true and close:isMouseOver()
    S.quietButton(ui,close.x,close.y,close.width,close.height,hover,close.pressed)
    local g=m.CloseGlyphSize
    Theme.DrawTexture(ui,"UI_Close",close.x+(close.width-g)/2,close.y+(close.height-g)/2,g,g,hover and 1 or .8,
        hover and S.colors.Action or S.colors.TextMuted)
    S.frame(ui,0,0,ui.width,ui.height,u)
end
-- One tab painter for every journal window; ids keep the caller's section order.
function S.styleNav(ui,ids,width)
    local u=ui.scale or 1;local m=ui.shellMetrics or S.shellMetrics(u)
    local tabWidth=width or m.MenuWidth
    for index,id in ipairs(ids or {})do
        local b=ui.navButtons and ui.navButtons[id]
        if b then
            b:setWidth(tabWidth);b:setHeight(m.MenuHeight)
            b:setX(m.MenuX+(index-1)*(tabWidth+m.MenuGap));b:setY(m.MenuY)
            b.prerender=function(button)
                local hovered=button.mouseOver==true and button:isMouseOver()
                if button.ymNavActive then S.button(button,0,0,button.width,button.height,hovered,button.pressed,false,true)
                else S.quietButton(button,0,0,button.width,button.height,hovered,button.pressed) end
            end
            b.render=function(button)
                local size=19*u
                local label=S.fit(button.macLabel,UIFont.Medium,size,button.width-8*u)
                S.text(button,label,(button.width-S.width(label,UIFont.Medium,size))/2,
                    (button.height-size)/2,UIFont.Medium,button.ymNavActive and S.colors.Action or S.colors.Text,size,true)
                if button.macHasNotification and button.macHasNotification() then Theme.DrawNotificationDot(button,button.width-S.px(15,u),S.px(5,u),S.px(10,u)) end
            end
        end
    end
end
function S.navigation(ui)
    S.styleNav(ui,{"daily","main","guild"})
end

-- Compatibility facade for NPC controls. Colors and resource lookup are the
-- existing Activity theme itself; no NPC-owned palette or image cache exists.
S.Colors=Theme.Colors
S.Texture=Theme.Texture
S.DrawSurface=Theme.DrawSurface
S.DrawShellHeader=Theme.DrawShellHeader
S.DrawRoundedBorder=Theme.DrawRoundedBorder
function S.Action(ui,x,y,w,h,hover,disabled)
    S.button(ui,x,y,w,h,hover,false,disabled,false)
end
function S.DrawButton(ui)
    local enabled=ui.enable~=false
    local hover=enabled and ui.mouseOver==true and ui:isMouseOver()
    if ui.ymNavId and not ui.ymNavActive then
        S.quietButton(ui,0,0,ui.width,ui.height,hover,enabled and ui.pressed)
    else
        S.button(ui,0,0,ui.width,ui.height,hover,enabled and ui.pressed,not enabled,ui.ymNavActive==true)
    end
end
function S.ButtonTextColor(ui)
    if ui.enable==false then return S.colors.TextWeak end
    if ui.ymNavId then return ui.ymNavActive and S.colors.Action or S.colors.TextMuted end
    return S.colors.Black
end
function S.Frame(ui)
    ui:drawRect(0,0,ui.width,ui.height,1,.123,.120,.112)
    S.frame(ui,0,0,ui.width,ui.height,math.min(1,ui.width/1240))
end
function S.Header(ui,bottom)
    S.header(ui,1,{HeaderBottom=bottom},"notice")
    ui:drawRect(3,bottom,ui.width-6,1,.65,.43,.40,.33)
    S.frame(ui,0,0,ui.width,ui.height,math.min(1,ui.width/1240))
end
function S.CloseButton(button)
    button:setDisplayBackground(false)
    button.prerender=function(b)
        local hover=b.mouseOver==true and b:isMouseOver()
        S.quietButton(b,0,0,b.width,b.height,hover,b.pressed)
    end
    button.render=function(b)
        local hover=b.mouseOver==true and b:isMouseOver()
        local size=math.min(26,b.width-8,b.height-8)
        Theme.DrawTexture(b,"UI_Close",(b.width-size)/2,(b.height-size)/2,size,size,1,
            hover and S.colors.Action or S.colors.TextMuted)
    end
end
return S
