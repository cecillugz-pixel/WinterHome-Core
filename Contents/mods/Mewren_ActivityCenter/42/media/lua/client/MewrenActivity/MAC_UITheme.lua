-- Drawing standard copied from the approved Trading Station v1.3.1.
-- Shared namespace for activity, task and announcement windows.
MewrenActivityClient=MewrenActivityClient or {}
if MewrenActivityClient.UITheme then return MewrenActivityClient.UITheme end
local Theme={}
MewrenActivityClient.UITheme=Theme

local function swatch(hex, alpha)
    return { r = tonumber(string.sub(hex, 1, 2), 16) / 255,
        g = tonumber(string.sub(hex, 3, 4), 16) / 255,
        b = tonumber(string.sub(hex, 5, 6), 16) / 255, a = alpha or 1 }
end

Theme.Colors = {
    Shell = swatch("242321", 1),
    Header = swatch("242321", 1),
    Rail = swatch("242321", 1),
    Panel = swatch("32312E", 1),
    PanelRaised = swatch("403F3B", 1),
    Selection = swatch("49463E", 1),
    Action = swatch("BCA576", 1),
    Currency = swatch("BCA576", 1),
    MewCurrency = swatch("CDBCA9", 1),
    Success = swatch("ACC3A8", 1),
    StatusActive = swatch("32F05A", 1),
    Danger = swatch("C18A7D", 1),
    BlackMarket = swatch("BCA576", 1),
    Border = swatch("605B51", 0.85),
    BorderSoft = swatch("605B51", 0.65),
    Text = swatch("E0DED6", 1),
    TextMuted = swatch("B8B5AC", 1),
    TextWeak = swatch("938F86", 1),
    ScrollTrack = swatch("242321", 1),
    ScrollThumb = swatch("938F86", 1),
    ScrollThumbHover = swatch("BCA576", 1),
    ScrollThumbActive = swatch("BCA576", 1),
    ControlFill = swatch("242321", 1),
    ControlFillHover = swatch("32312E", 1),
    ControlFillDisabled = swatch("242321", 0.76),
    ControlBorderFocus = swatch("BCA576", 1),
    ControlBorderError = swatch("C18A7D", 1),
    ControlTextDisabled = swatch("938F86", 0.72),
    ToggleTrackOff = swatch("403F3B", 1),
    ToggleThumbOff = swatch("B8B5AC", 1),
    Overlay = swatch("191817", 0.82),
    Black = swatch("201F1D", 1),
    White = swatch("E0DED6", 1),
    Sky = swatch("B8B5AC", 1),
    TradeSell = swatch("BCA576", 1),
    TradeBuy = swatch("ACC3A8", 1),
    TradeSellFill = swatch("484037", 1),
    TradeBuyFill = swatch("39463B", 1),
    RowDark = swatch("2B2A27", 1),
    RowLight = swatch("383632", 1),
}

local function finitePositive(value, fallback)
    local number = tonumber(value)
    if number == nil or number ~= number or number <= 0
            or number == math.huge or number == -math.huge then
        number = tonumber(fallback) or 1
    end
    return math.max(1, math.floor(number))
end

function Theme.FontHeight(font, fallback)
    local manager = getTextManager and getTextManager() or nil
    local value = nil
    if manager ~= nil and manager.getFontHeight ~= nil then
        local ok, measured = pcall(function()
            return manager:getFontHeight(font or UIFont.Small)
        end)
        if ok then
            value = measured
        end
    end
    return finitePositive(value, fallback or 16)
end


local textures = {}
function Theme.Texture(name)
    if textures[name] ~= nil then return textures[name] end
    local value = getTexture and getTexture("media/textures/MewrenActivity/" .. name .. ".png") or nil
    if value ~= nil then textures[name] = value end
    return value
end

local SURFACE_FILLS = {
    Surface_Frame = "Shell", Surface_Header = "Header", Surface_Panel = "Shell",
    Surface_Row = "ControlFill", Surface_Cell = "Panel", Surface_Prize = "Panel",
    Surface_Button = "Selection", Surface_Tab = "Selection",
}
local HEADER_ART_TINT = { r = 1, g = 1, b = 1 }
local TITLE_TINT = { r = 216/240, g = 217/237, b = 210/222 }
local BYLINE_TINT = { r = 1, g = 179/193, b = 174/208 }

-- Main-window-only continuation. Artwork dimensions, tint and opacity are
-- frozen; the landscape's edge colors extend into solid ground. Dialogs keep
-- their existing Surface_Header painter.
function Theme.DrawShellHeader(ui, x, y, width, artHeight, fullHeight)
    local fill = Theme.Colors.Header
    ui:drawRect(x,y,width,fullHeight,1,fill.r,fill.g,fill.b)
    local art = Theme.Texture("Surface_Header")
    if not art then return end
    local artWidth = math.min(width,artHeight*1230/155)
    ui:drawTextureScaled(art,x,y,artWidth,artHeight,.88,
        HEADER_ART_TINT.r,HEADER_ART_TINT.g,HEADER_ART_TINT.b)
    local function edge(r,g,b)
        return {r=r/255*.88+fill.r*.12,
            g=g/255*HEADER_ART_TINT.g*.88+fill.g*.12,
            b=b/255*HEADER_ART_TINT.b*.88+fill.b*.12}
    end
    local ground, mountain, sky = edge(22,21,19),edge(31,30,27),edge(42,40,36)
    local rightWidth = math.max(0,width-artWidth)
    if rightWidth>0 then
        ui:drawRect(x+artWidth,y,rightWidth,fullHeight,1,ground.r,ground.g,ground.b)
        -- Continue the two existing mountain edges upward into a solid color;
        -- these are silhouette steps, not a quantized opacity gradient.
        local riseWidth = math.min(rightWidth,artHeight*.9)
        local steps = math.max(1,math.min(24,math.ceil(riseWidth/3)))
        for step=0,steps-1 do
            local columnX = x+artWidth+riseWidth*step/steps
            local columnW = riseWidth/steps
            local rise = 1-step/steps
            ui:drawRect(columnX,y,columnW,artHeight*25/155*rise,1,
                mountain.r,mountain.g,mountain.b)
            ui:drawRect(columnX,y,columnW,artHeight*8/155*rise,1,
                sky.r,sky.g,sky.b)
        end
    end
    -- The existing tree/ground detail settles to the sampled foreground over
    -- only the last few pixels; the same ground then fills the menu-row area.
    local blendHeight = math.max(1,math.floor(artHeight*.06))
    for row=0,blendHeight-1 do
        ui:drawRect(x,y+artHeight-blendHeight+row,artWidth,1,(row+1)/blendHeight,
            ground.r,ground.g,ground.b)
    end
    if fullHeight>artHeight then
        ui:drawRect(x,y+artHeight,artWidth,fullHeight-artHeight,1,
            ground.r,ground.g,ground.b)
    end
end

function Theme.DrawSurface(ui, name, x, y, width, height, alpha, fill)
    local token = SURFACE_FILLS[name]
    if token == nil or not ui or width <= 0 or height <= 0 then return false end
    local colors = Theme.Colors
    fill = fill or colors[token]
    alpha = alpha or fill.a or 1
    ui:drawRect(x, y, width, height, alpha, fill.r, fill.g, fill.b)
    if name == "Surface_Panel" then
        local border = colors.Border
        ui:drawRectBorder(x,y,width,height,alpha*border.a,border.r,border.g,border.b)
    end
    if name == "Surface_Header" then
        local art = Theme.Texture(name)
        if art then
            local artWidth = math.min(width, height * 1230/155)
            ui:drawTextureScaled(art, x, y, artWidth, height, alpha * .88,
                HEADER_ART_TINT.r, HEADER_ART_TINT.g, HEADER_ART_TINT.b)
            -- Blend the smaller landscape into the rest of the title bar.
            local fadeWidth = math.min(100,artWidth*.18)
            for step=0,11 do
                local fadeX = x+artWidth-fadeWidth+fadeWidth*step/12
                ui:drawRect(fadeX,y,fadeWidth/12+1,height,alpha*(step+1)/12,
                    fill.r,fill.g,fill.b)
            end
        end
    elseif name == "Surface_Frame" then
        local border = colors.Border
        local ornament = colors.TextMuted
        ui:drawRectBorder(x+1, y+1, math.max(0,width-2), math.max(0,height-2), alpha*.85, border.r,border.g,border.b)
        ui:drawRectBorder(x+3, y+3, math.max(0,width-6), math.max(0,height-6), alpha*.45, border.r,border.g,border.b)
        local size = math.max(1, math.min(12, math.floor(math.min(width,height)/8)))
        -- Four existing square/cropped-corner motifs, in neutral grey.
        for _, corner in ipairs({{x+2,y+2,1,1},{x+width-3,y+2,-1,1},
                {x+2,y+height-3,1,-1},{x+width-3,y+height-3,-1,-1}}) do
            local cx,cy,dx,dy = corner[1],corner[2],corner[3],corner[4]
            ui:drawRect(dx>0 and cx or cx-size+1, cy, size, 1, alpha*.85, ornament.r,ornament.g,ornament.b)
            ui:drawRect(cx, dy>0 and cy or cy-size+1, 1, size, alpha*.85, ornament.r,ornament.g,ornament.b)
            ui:drawRectBorder(dx>0 and cx+2 or cx-5, dy>0 and cy+2 or cy-5, 4, 4,
                alpha*.70, ornament.r,ornament.g,ornament.b)
        end
    end
    return true
end

function Theme.DrawTexture(ui, name, x, y, width, height, alpha, color)
    if Theme.DrawSurface(ui,name,x,y,width,height,alpha) then return true end
    local texture = Theme.Texture(name)
    if not texture or width <= 0 or height <= 0 then return false end
    if color == nil then
        if name == "Header_CN" or name == "Header_EN" or name == "Header_Notice_CN" then color = TITLE_TINT
        elseif name == "Byline_CN" or name == "Byline_EN" then color = BYLINE_TINT
        else color = { r = 1, g = 1, b = 1 } end
    end
    ui:drawTextureScaled(texture,x,y,width,height,alpha or 1,color.r,color.g,color.b)
    return true
end

function Theme.DrawRoundedBorder(ui, x, y, width, height, radius, color, alpha)
    if not ui or width <= 0 or height <= 0 then return end
    color = color or Theme.Colors.Border
    ui:drawRectBorder(x, y, width, height, alpha or color.a or 1, color.r, color.g, color.b)
end

function Theme.DrawButton(ui, variant)
    local colors = Theme.Colors
    local enabled = ui.enable ~= false
    local active = ui.ymNavId and ui.ymNavActive == true
    local hovered = enabled and ui.mouseOver == true and ui:isMouseOver()
    local emphasized = active or (enabled and not ui.ymNavId)
    local fill = emphasized and colors.Selection or colors.ControlFill
    local border = emphasized and colors.Action or colors.BorderSoft
    if variant == "tradeSell" then
        fill = ui.ymTradeActive~=false and colors.TradeSellFill or colors.ControlFill
        border = colors.TradeSell
    elseif variant == "tradeBuy" then
        fill = ui.ymTradeActive~=false and colors.TradeBuyFill or colors.ControlFill
        border = colors.TradeBuy
    end
    ui:drawRect(0,0,ui.width,ui.height,1,fill.r,fill.g,fill.b)
    if hovered then
        ui:drawRect(0,0,ui.width,ui.height,.12,colors.Action.r,colors.Action.g,colors.Action.b)
        border = colors.Action
    end
    if ui.pressed == true and enabled then
        ui:drawRect(1,1,math.max(0,ui.width-2),math.max(0,ui.height-2),.20,0,0,0)
    end
    Theme.DrawRoundedBorder(ui,0,0,ui.width,ui.height,0,border,enabled and .85 or .36)
end

-- Same UIElement.DrawText zoom overload used by the uploaded activity window.
-- Sizes are bounded independently of the user's large native font option.
function Theme.TextZoom(font, size)
    return (tonumber(size) or 18) / Theme.FontHeight(font, 16)
end
function Theme.Write(ui, text, x, y, font, color, size, align)
    font = font or UIFont.Small; color = color or Theme.Colors.Text
    local zoom = Theme.TextZoom(font, size)
    local manager = getTextManager and getTextManager() or nil
    local width = manager and manager:MeasureStringX(font, tostring(text)) * zoom or 0
    if align == "center" then x = x - width / 2
    elseif align == "right" then x = x - width end
    if ui.javaObject then
        ui.javaObject:DrawText(font, tostring(text), math.floor(x+.5), math.floor(y+.5), zoom,
            color.r, color.g, color.b, color.a or 1)
    else
        ui:drawText(tostring(text), x, y, color.r, color.g, color.b, color.a or 1, font)
    end
end

-- Fixed pixel snapshot of the approved Trading Station v1.3.1 shell at
-- 1550x935. Body dimensions and fitting never modify these values.
Theme.ShellMetrics = {
    HeaderInset=6,HeaderRightInset=13,HeaderArtHeight=81,HeaderBottom=134,
    DividerInset=4,DividerRightInset=8,BodyTop=153,
    TitleX=105,TitleY=15,TitleHeight=28,TitleCNWidth=206,TitleENWidth=293,
    BylineX=109,BylineY=54,BylineHeight=16,BylineCNWidth=101,BylineENWidth=64,
    MenuX=30,MenuY=88,MenuWidth=208,MenuHeight=46,MenuGap=11,MenuFontSize=23,
    CloseSize=40,CloseGlyphSize=30,CloseMargin=13,
}

-- Both independent windows use the same fixed-size shell and navigation.
local notificationDot
function Theme.DrawNotificationDot(ui,x,y,size)
    if notificationDot==nil then
        notificationDot=(getTexture and getTexture("media/textures/MewrenActivity/UI_NotificationDot.png")) or false
    end
    size=math.max(4,math.floor(size or 10))
    if notificationDot then
        ui:drawTextureScaled(notificationDot,math.floor(x),math.floor(y),size,size,1,1,1,1)
    else
        -- Keep the indicator visible even when a texture is unavailable.
        local radius=size/2
        for line=0,size-1 do
            local dy=line+.5-radius
            local half=math.sqrt(math.max(0,radius*radius-dy*dy))
            ui:drawRect(math.floor(x+radius-half),math.floor(y+line),math.max(1,math.floor(half*2)),1,1,.92,.16,.14)
        end
    end
end

function Theme.CreateNavigation(ui, sections)
    local s=Theme.ShellMetrics
    ui.navButtons={}
    for index,section in ipairs(sections) do
        local button=ISButton:new(s.MenuX+(index-1)*(s.MenuWidth+s.MenuGap),
            s.MenuY,s.MenuWidth,s.MenuHeight,"",ui,function(target,clicked)
                target:selectSection(clicked.macSection)
            end)
        button:initialise();button:setDisplayBackground(false)
        button.macSection=section.id;button.macLabel=section.label
        button.ymNavId="section_"..section.id
        button.ymNavActive=ui.section==section.id
        button.prerender=function(b) Theme.DrawButton(b,"muted") end
        button.render=function(b)
            local font=UIFont.Medium
            local size=math.min(s.MenuFontSize,Theme.FontHeight(font,16))
            Theme.Write(b,b.macLabel,b.width/2,(b.height-size)/2,font,
                b.ymNavActive and Theme.Colors.Action or Theme.Colors.TextMuted,size,"center")
            if b.macHasNotification and b.macHasNotification() then
                Theme.DrawNotificationDot(b,b.width-15,5,10)
            end
        end
        ui:addChild(button);ui.navButtons[section.id]=button
    end
end

function Theme.SelectNavigation(ui, section)
    for id,button in pairs(ui.navButtons or {}) do button.ymNavActive=id==section end
end

function Theme.DrawWindowShell(ui, titleName)
    local s=ui.shellMetrics or Theme.ShellMetrics;local colors=Theme.Colors
    Theme.DrawTexture(ui,"Surface_Frame",0,0,ui.width,ui.height)
    Theme.DrawShellHeader(ui,s.HeaderInset,s.HeaderInset,ui.width-s.HeaderRightInset,
        s.HeaderArtHeight,s.HeaderBottom-s.HeaderInset)
    Theme.DrawTexture(ui,titleName or "Header_CN",s.TitleX,s.TitleY,
        titleName=="Header_EN" and s.TitleENWidth or s.TitleCNWidth,s.TitleHeight)
    Theme.DrawTexture(ui,titleName=="Header_EN" and "Byline_EN" or "Byline_CN",s.BylineX,s.BylineY,
        titleName=="Header_EN" and s.BylineENWidth or s.BylineCNWidth,s.BylineHeight)
    ui:drawRect(s.DividerInset,s.HeaderBottom,ui.width-s.DividerRightInset,1,.85,
        colors.Border.r,colors.Border.g,colors.Border.b)
    local close=ui.closeButton
    local hovered=close.mouseOver==true and close:isMouseOver()
    local border=hovered and colors.Action or colors.Border
    ui:drawRect(close.x,close.y,close.width,close.height,1,
        colors.Shell.r,colors.Shell.g,colors.Shell.b)
    if hovered then ui:drawRect(close.x,close.y,close.width,close.height,.16,
        border.r,border.g,border.b) end
    ui:drawRectBorder(close.x,close.y,close.width,close.height,border.a,border.r,border.g,border.b)
    local glyph=s.CloseGlyphSize
    Theme.DrawTexture(ui,"UI_Close",close.x+(close.width-glyph)/2,
        close.y+(close.height-glyph)/2,glyph,glyph,1,hovered and colors.Action or colors.White)
end

return Theme
