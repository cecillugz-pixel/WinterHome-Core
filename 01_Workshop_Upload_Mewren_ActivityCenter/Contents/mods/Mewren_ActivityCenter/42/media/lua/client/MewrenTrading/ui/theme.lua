YeseMarket = YeseMarket or {}

local JournalStyle = require "MewrenActivity/Mainline/MML_JournalStyle"
local JournalTheme = require "MewrenActivity/MAC_UITheme"
local Theme = {}
Theme.JournalStyle = JournalStyle
YeseMarket.UITheme = Theme

-- 与活动、任务、公告共用第二代日志配色；仅保留交易语义所需的色彩别名。
local function swatch(hex, alpha)
    return {r=tonumber(hex:sub(1,2),16)/255,g=tonumber(hex:sub(3,4),16)/255,
        b=tonumber(hex:sub(5,6),16)/255,a=alpha or 1}
end
local Ink=JournalStyle.colors
Theme.Colors = {
    Shell=swatch("1F1F1D"),Header=swatch("1F1F1D"),Rail=swatch("1B1A18"),
    Panel=swatch("22211E"),PanelRaised=swatch("35322C"),Selection=swatch("484037"),
    Action=Ink.Action,Currency=Ink.Action,MewCurrency=swatch("C7B3F0"),
    Success=Ink.Success,Danger=Ink.Danger,Border=Ink.BorderSoft,BorderSoft=Ink.BorderSoft,
    Text=Ink.Text,TextMuted=Ink.TextMuted,TextWeak=Ink.TextWeak,White=Ink.Text,
    ScrollTrack=swatch("181715"),ScrollThumb=swatch("807A6E"),
    ScrollThumbHover=Ink.Action,ScrollThumbActive=Ink.Action,
    ControlFill=swatch("1B1A18"),ControlFillHover=swatch("302D27"),
    ControlFillDisabled=swatch("1B1A18",.76),ControlBorderFocus=Ink.Action,
    ControlBorderError=Ink.Danger,ControlTextDisabled=Ink.TextWeak,
    ToggleTrackOff=swatch("35322C"),ToggleThumbOff=Ink.TextMuted,
    Overlay=swatch("12110F",.82),Black=swatch("11100E"),Sky=Ink.TextMuted,
    TradeSell=Ink.Action,TradeBuy=Ink.Success,TradeSellFill=swatch("484037"),
    TradeBuyFill=swatch("39463B"),RowDark=swatch("1B1A18"),RowLight=swatch("282620"),
}

Theme.BaseMetrics = {
    TargetWidth = 1240,
    TargetHeight = 710,
    TopBarHeight = 70,
    NavigationWidth = 168,
    CompactNavigationWidth = 132,
    Gap = 12,
    CompactGap = 8,
    Padding = 12,
    CompactPadding = 8,
    ControlHeight = 32,
    FormControlHeight = 34,
    FormControlRadius = 0,
    ToggleTrackWidth = 40,
    ToggleTrackHeight = 20,
    ToggleThumbSize = 16,
    RowHeight = 36,
    Radius = 0,
    ScrollBarWidth = 9,
    ScrollTrackWidth = 2,
    ScrollThumbMinHeight = 18,
}

-- Keep this table identity stable.  UI modules cache Theme.Metrics when they
-- are required, so refreshing must mutate the table instead of replacing it.
Theme.Metrics = {}

local metricsFontKey = nil

local function finitePositive(value, fallback)
    local number = tonumber(value)
    if number == nil or number ~= number or number <= 0
            or number == math.huge or number == -math.huge then
        number = tonumber(fallback) or 1
    end
    return math.max(1, math.floor(number))
end

local function rounded(value)
    return math.floor((tonumber(value) or 0) + 0.5)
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


function Theme.TextHeight(font, verticalPadding)
    return Theme.FontHeight(font, 16) + math.max(0, math.floor(tonumber(verticalPadding) or 0))
end


function Theme.CenterTextY(y, height, font)
    local top = tonumber(y) or 0
    local containerHeight = math.max(0, tonumber(height) or 0)
    return math.floor(top + math.max(0, (containerHeight - Theme.FontHeight(font, 16)) / 2))
end


function Theme.RefreshMetrics()
    local smallHeight = Theme.FontHeight(UIFont.Small, 16)
    local mediumHeight = Theme.FontHeight(UIFont.Medium, 23)
    local largeHeight = Theme.FontHeight(UIFont.Large, 26)
    local key = tostring(smallHeight) .. ":" .. tostring(mediumHeight) .. ":" .. tostring(largeHeight)
    if metricsFontKey == key then
        return Theme.Metrics
    end

    for name, value in pairs(Theme.BaseMetrics) do
        Theme.Metrics[name] = value
    end

    local density = math.max(
        1,
        smallHeight / 16,
        mediumHeight / 23,
        largeHeight / 26
    )
    density = math.min(2.5, density)
    local widthDensity = math.min(1.8, density)

    Theme.Metrics.SmallFontHeight = smallHeight
    Theme.Metrics.MediumFontHeight = mediumHeight
    Theme.Metrics.LargeFontHeight = largeHeight
    Theme.Metrics.Density = density
    Theme.Metrics.ControlHeight = math.max(Theme.BaseMetrics.ControlHeight, smallHeight + 12)
    Theme.Metrics.FormControlHeight = math.max(Theme.BaseMetrics.FormControlHeight, smallHeight + 14)
    Theme.Metrics.RowHeight = math.max(Theme.BaseMetrics.RowHeight, smallHeight + 10)
    Theme.Metrics.InteractiveRowHeight = math.max(Theme.Metrics.RowHeight, Theme.Metrics.ControlHeight + 4)
    Theme.Metrics.TableHeaderHeight = math.max(28, smallHeight + 8)
    Theme.Metrics.PageHeadingSize = 22
    Theme.Metrics.PageHeadingY = 8
    Theme.Metrics.PageNoteY = 38
    Theme.Metrics.PageTitleHeight = math.max(68, 48 + smallHeight + 6)
    Theme.Metrics.ModalHeaderHeight = math.max(50, mediumHeight + 20)
    Theme.Metrics.NavigationButtonHeight = math.max(36, smallHeight + 12)
    Theme.Metrics.NavigationGroupHeight = math.max(17, smallHeight + 2)
    Theme.Metrics.TopBarHeight = math.max(
        Theme.BaseMetrics.TopBarHeight,
        mediumHeight + smallHeight + 14
    )
    Theme.Metrics.NavigationWidth = math.max(
        Theme.BaseMetrics.NavigationWidth,
        rounded(Theme.BaseMetrics.NavigationWidth * widthDensity)
    )
    Theme.Metrics.CompactNavigationWidth = math.max(
        Theme.BaseMetrics.CompactNavigationWidth,
        rounded(Theme.BaseMetrics.CompactNavigationWidth * widthDensity)
    )

    metricsFontKey = key
    return Theme.Metrics
end

Theme.RefreshMetrics()

function Theme.CopyColor(color, alpha)
    color = color or Theme.Colors.Text
    return {
        r = tonumber(color.r) or 0,
        g = tonumber(color.g) or 0,
        b = tonumber(color.b) or 0,
        a = alpha ~= nil and alpha or tonumber(color.a) or 1,
    }
end

function Theme.ResolveColor(variant)
    if variant == "currency" or variant == "purchase" then
        return Theme.Colors.Currency
    end
    if variant == "success" or variant == "positive" then
        return Theme.Colors.Success
    end
    if variant == "danger" then
        return Theme.Colors.Danger
    end
    if variant == "mewMarket" then
        return Theme.Colors.MewCurrency
    end
    if variant == "muted" or variant == "neutral" then
        return Theme.Colors.TextMuted
    end
    return Theme.Colors.Action
end


-- 复用活动中心第二代 PNG 和九宫格绘制，不复制或改色原素材。
local textures = {}
function Theme.Texture(name)
    if name=="UI_Close" or name=="UI_Coin" then return JournalTheme.Texture(name) end
    if textures[name] ~= nil then return textures[name] end
    local value=getTexture and getTexture("media/textures/MewrenMarket/"..name..".png") or nil
    if value then textures[name]=value end
    return value
end
local SURFACE_FILLS={Surface_Frame="Shell",Surface_Header="Header",Surface_Panel="Shell",
    Surface_Row="ControlFill",Surface_Cell="Panel",Surface_Prize="Panel",
    Surface_Button="Selection",Surface_Tab="Selection"}
function Theme.DrawShellHeader(ui,x,y,width,artHeight,fullHeight)
    JournalTheme.DrawTexture(ui,"Journal_Header",x,y,width,fullHeight,.94)
    JournalStyle.fade(ui,x,y,width,fullHeight,{r=.060,g=.058,b=.054},0,.24,true)
end
function Theme.DrawBody(ui,x,y,width,height)
    if width<=0 or height<=0 then return end
    ui:drawRect(x,y,width,height,1,.067,.065,.059)
end
function Theme.DrawCatalogueCard(ui,hovered)
    local w,h=ui.width,ui.height
    local fill=hovered and {r=.165,g=.151,b=.116} or {r=.107,g=.104,b=.094}
    ui:drawRect(0,0,w,h,.98,fill.r,fill.g,fill.b)
    local edge=hovered and Theme.Colors.Action or Theme.Colors.BorderSoft
    ui:drawRectBorder(0,0,w,h,hovered and .75 or .37,edge.r,edge.g,edge.b)
    ui:drawRect(1,1,w-2,1,hovered and .18 or .035,1,.94,.79)
end
local navArt={goods="goods",animals="animals",furniture="furniture",vehicles="vehicles",mew="mew",
    traits="traits",skillRestore="skillRestore",safehouse="safehouse",
    marketManage="goods",animalManage="animals",vehicleManage="vehicles",furnitureManage="furniture",
    accountManage="account",redeemManage="lottery",mewManage="mew",trade="trade",auction="trade",
    recycle="recycle",pending="goods",redeem="lottery",myListings="trade",myBuyOrders="trade",history="account",guide="guide"}
function Theme.NavigationTexture(id)
    local key=navArt[id]
    return key and Theme.Texture("Nav_"..key) or nil
end
function Theme.DrawSurface(ui,name,x,y,width,height,alpha,fill)
    local token=SURFACE_FILLS[name]
    if not token or not ui or width<=0 or height<=0 then return false end
    fill=fill or Theme.Colors[token];alpha=alpha or fill.a or 1
    ui:drawRect(x,y,width,height,alpha,fill.r,fill.g,fill.b)
    if name=="Surface_Frame" then
        JournalStyle.frame(ui,x,y,width,height,math.min(1,width/1240))
    elseif name=="Surface_Header" then
        JournalTheme.DrawTexture(ui,"Journal_Header_Notice_Crop",x,y,width,height,.94*alpha)
        JournalStyle.fade(ui,x,y,width,height,{r=.060,g=.058,b=.054},0,.24,true)
    elseif name=="Surface_Panel" then
        local c=Theme.Colors.BorderSoft
        ui:drawRectBorder(x,y,width,height,.45*alpha,c.r,c.g,c.b)
    elseif name=="Surface_Button" or name=="Surface_Tab" then
        JournalStyle.skin(ui,name=="Surface_Tab" and "JournalSelect" or "JournalAction",
            x,y,width,height,math.max(5,height*.15),alpha)
    end
    return true
end
function Theme.DrawTexture(ui,name,x,y,width,height,alpha,color)
    if Theme.DrawSurface(ui,name,x,y,width,height,alpha) then return true end
    local texture=Theme.Texture(name)
    if not texture or width<=0 or height<=0 then return false end
    color=color or {r=1,g=1,b=1}
    ui:drawTextureScaled(texture,x,y,width,height,alpha or 1,color.r,color.g,color.b)
    return true
end
function Theme.DrawRoundedBorder(ui,x,y,width,height,radius,color,alpha)
    if not ui or width<=0 or height<=0 then return end
    color=color or Theme.Colors.Border
    ui:drawRectBorder(x,y,width,height,alpha or color.a or 1,color.r,color.g,color.b)
end
function Theme.DrawRoundedSurface(ui,x,y,width,height,options)
    if not ui or width<=0 or height<=0 then return end
    options=options or {}
    local fill=options.fill or Theme.Colors.Panel
    local name=options.surface or (height<=60 and "Surface_Row" or "Surface_Prize")
    Theme.DrawSurface(ui,name,x,y,width,height,options.alpha or fill.a or 1,fill)
    if options.borderVisible~=false and name~="Surface_Frame" then
        local c=options.border or Theme.Colors.BorderSoft
        Theme.DrawRoundedBorder(ui,x,y,width,height,0,c,options.borderAlpha or .45)
    end
end
function Theme.DrawButton(ui,variant)
    local enabled=ui.enable~=false
    local hovered=enabled and ui.mouseOver==true and ui:isMouseOver()
    if ui.ymSidebar then
        if ui.ymNavActive==true then
            JournalStyle.skin(ui,"JournalSelect",0,0,ui.width,ui.height,5,hovered and .95 or .78)
        elseif hovered then
            ui:drawRect(1,1,ui.width-2,ui.height-2,.055,Theme.Colors.Action.r,Theme.Colors.Action.g,Theme.Colors.Action.b)
        end
        return
    end
    if ui.ymCataloguePurchase then
        if hovered then JournalStyle.button(ui,0,0,ui.width,ui.height,true,ui.pressed,false,false)
        else JournalStyle.quietButton(ui,0,0,ui.width,ui.height,false,enabled and ui.pressed) end
        return
    end
    if (ui.ymNavId and ui.ymNavActive~=true)
        or ((variant=="tradeSell" or variant=="tradeBuy") and ui.ymTradeActive==false) then
        JournalStyle.quietButton(ui,0,0,ui.width,ui.height,hovered,enabled and ui.pressed)
    elseif variant=="muted" or variant=="neutral" or variant=="danger" then
        if ui.ymNavId and ui.ymNavActive==true then
            JournalStyle.button(ui,0,0,ui.width,ui.height,hovered,ui.pressed,not enabled,true)
        else JournalStyle.quietButton(ui,0,0,ui.width,ui.height,hovered,enabled and ui.pressed) end
    else
        JournalStyle.button(ui,0,0,ui.width,ui.height,hovered,ui.pressed,not enabled,
            ui.ymNavActive==true or ui.ymTradeActive==true)
    end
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

-- Every page heading uses the same font, size and inset, independent of the
-- native UIFont.Large option. The shell additionally pads the whole page root.
function Theme.DrawPageHeading(ui, value, options)
    options = options or {}
    local x = options.x or 8
    local y = options.y or Theme.Metrics.PageHeadingY
    local size = Theme.Metrics.PageHeadingSize
    local width = math.max(0, options.width or (ui.width-x-8))
    local font = UIFont.Medium
    local text = tostring(value or "")
    if YeseMarket.UIPrimitives then
        text = YeseMarket.UIPrimitives.FitText(text, font, width/Theme.TextZoom(font,size))
    end
    Theme.Write(ui,text,x,y,font,options.color or Theme.Colors.Action,size)
    return y+size
end

function Theme.DrawPageNote(ui, value, options)
    options = options or {}
    local x = options.x or 8
    local y = options.y or Theme.Metrics.PageNoteY
    local size = 18
    local width = math.max(0, options.width or (ui.width-x-8))
    local text = tostring(value or "")
    if YeseMarket.UIPrimitives then
        text = YeseMarket.UIPrimitives.FitText(text,UIFont.Small,width/Theme.TextZoom(UIFont.Small,size))
    end
    Theme.Write(ui,text,x,y,UIFont.Small,options.color or Theme.Colors.TextMuted,size)
end

return Theme
