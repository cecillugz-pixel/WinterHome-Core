-- Guild UI generation 2: shared journal artwork, original metrics and text helpers retained.
local Journal = require "MewrenActivity/Mainline/MML_JournalStyle"
local SharedTheme = require "MewrenActivity/MAC_UITheme"
MewrenGuild = MewrenGuild or {}

local Theme = {}
MewrenGuild.UITheme = Theme

-- Keep the guild's helpers and metrics local; generation-2 palette is below.
local function swatch(hex, alpha)
    return { r = tonumber(string.sub(hex, 1, 2), 16) / 255,
        g = tonumber(string.sub(hex, 3, 4), 16) / 255,
        b = tonumber(string.sub(hex, 5, 6), 16) / 255, a = alpha or 1 }
end

-- Local table: changing guild colors never mutates another module's theme.
Theme.Colors = {}
for name, value in pairs(SharedTheme.Colors) do Theme.Colors[name] = value end
local Ink = Journal.colors
Theme.Colors.Shell = swatch("1F1F1D")
Theme.Colors.Header = Theme.Colors.Shell
Theme.Colors.Rail = Theme.Colors.Shell
Theme.Colors.Panel = swatch("22211E")
Theme.Colors.PanelRaised = swatch("35322C")
Theme.Colors.Selection = swatch("484037")
Theme.Colors.Action = Ink.Action
Theme.Colors.Currency = Ink.Action
Theme.Colors.Text = Ink.Text
Theme.Colors.TextMuted = Ink.TextMuted
Theme.Colors.TextWeak = Ink.TextWeak
Theme.Colors.Success = Ink.Success
Theme.Colors.Danger = Ink.Danger
Theme.Colors.Border = {r=Ink.BorderSoft.r,g=Ink.BorderSoft.g,b=Ink.BorderSoft.b,a=.85}
Theme.Colors.BorderSoft = {r=Ink.BorderSoft.r,g=Ink.BorderSoft.g,b=Ink.BorderSoft.b,a=.65}
Theme.Colors.ControlFill = swatch("1F1F1D")
Theme.Colors.ControlFillHover = swatch("35322C")
Theme.Colors.ControlBorderFocus = Ink.Action
Theme.Colors.RowDark = swatch("292723")
Theme.Colors.RowLight = swatch("302D28")
Theme.Colors.White = Ink.Text

Theme.BaseMetrics = {
    TargetWidth = 1550,
    TargetHeight = 935,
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
    if variant == "blackMarket" then
        return Theme.Colors.BlackMarket
    end
    if variant == "muted" or variant == "neutral" then
        return Theme.Colors.TextMuted
    end
    return Theme.Colors.Action
end


-- The original artwork and glyphs stay local; flat UI surfaces use the palette
-- directly, so a baked blue texture cannot override a control's state colors.
local textures = {}
function Theme.Texture(name)
    if textures[name] ~= nil then return textures[name] end
    local value = getTexture and getTexture("media/textures/MewrenGuild/Template/" .. name .. ".png") or nil
    if value ~= nil then textures[name] = value end
    return value
end

local SURFACE_FILLS = {
    Surface_Frame = "Shell", Surface_Header = "Header", Surface_Panel = "Shell",
    Surface_Row = "ControlFill", Surface_Cell = "Panel", Surface_Prize = "Panel",
    Surface_Button = "Selection", Surface_Tab = "Selection",
}
local HEADER_ART_TINT = { r = 1, g = .684, b = .570 }
local TITLE_TINT = { r = 216/240, g = 217/237, b = 210/222 }
local BYLINE_TINT = { r = 1, g = 179/193, b = 174/208 }

-- Preserve the original header rectangle, including the menu row. One full
-- panorama is used across it, just like the integrated profile/market shell.
function Theme.DrawShellHeader(ui, x, y, width, artHeight, fullHeight)
    SharedTheme.DrawTexture(ui,"Journal_Header",x,y,width,fullHeight,.94)
    Journal.fade(ui,x,y,width,fullHeight,{r=.060,g=.058,b=.054},0,.24,true)
    -- The header is drawn after the frame; restore its original edge area.
    Journal.frame(ui,0,0,ui.width,ui.height,math.min(1,ui.width/1240))
end

function Theme.DrawSurface(ui, name, x, y, width, height, alpha, fill)
    local token = SURFACE_FILLS[name]
    if token == nil or not ui or width <= 0 or height <= 0 then return false end
    fill = fill or Theme.Colors[token]
    alpha = alpha or fill.a or 1
    ui:drawRect(x,y,width,height,alpha,fill.r,fill.g,fill.b)
    if name == "Surface_Frame" then
        Journal.frame(ui,x,y,width,height,math.min(1,width/1240))
    elseif name == "Surface_Header" then
        SharedTheme.DrawTexture(ui,"Journal_Header",x,y,width,height,alpha*.94)
        Journal.fade(ui,x,y,width,height,{r=.060,g=.058,b=.054},0,.24,true)
    elseif name == "Surface_Panel" then
        local border=Theme.Colors.Border
        ui:drawRectBorder(x,y,width,height,alpha*border.a,border.r,border.g,border.b)
    end
    return true
end

function Theme.DrawTexture(ui, name, x, y, width, height, alpha, color)
    if Theme.DrawSurface(ui,name,x,y,width,height,alpha) then return true end
    local texture = name == "UI_Close" and SharedTheme.Texture("UI_Close") or Theme.Texture(name)
    if not texture or width <= 0 or height <= 0 then return false end
    if color == nil then
        if name == "Header_CN" or name == "Header_EN" then color = Theme.Colors.Action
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

function Theme.DrawRoundedSurface(ui, x, y, width, height, options)
    if not ui or width <= 0 or height <= 0 then return end
    options = options or {}
    local fill = options.fill or Theme.Colors.Panel
    local border = options.border or Theme.Colors.Border
    local alpha = options.alpha or fill.a or 1
    local name = options.surface or (height <= 60 and "Surface_Row" or
        (width >= 400 and height >= 180 and "Surface_Panel" or "Surface_Prize"))
    if not Theme.DrawSurface(ui, name, x, y, width, height, alpha, fill) then
        ui:drawRect(x, y, width, height, alpha, fill.r, fill.g, fill.b)
    end
    if options.borderVisible ~= false then
        Theme.DrawRoundedBorder(ui, x, y, width, height, 0, border, options.borderAlpha or border.a)
    end
end

function Theme.DrawButton(ui, variant)
    local enabled = ui.enable ~= false
    local active = ui.ymNavId and ui.ymNavActive == true
    local hovered = enabled and ui.mouseOver == true and ui:isMouseOver()
    if not enabled or (ui.ymNavId and not active) then
        Journal.quietButton(ui,0,0,ui.width,ui.height,hovered,enabled and ui.pressed)
    else
        Journal.button(ui,0,0,ui.width,ui.height,hovered,ui.pressed,false,active)
    end
end

function Theme.ButtonTextColor(ui)
    if ui.ymNavId then
        return ui.ymNavActive and Theme.Colors.Action or Theme.Colors.TextMuted
    end
    return ui.enable ~= false and Journal.colors.Black or Theme.Colors.Text
end

function Theme.DrawCloseButton(ui, button)
    local hovered = button.mouseOver == true and button:isMouseOver()
    Journal.quietButton(ui,button.x,button.y,button.width,button.height,hovered,button.pressed)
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
    if MewrenGuild.UIPrimitives then
        text = MewrenGuild.UIPrimitives.FitText(text, font, width/Theme.TextZoom(font,size))
    end
    Theme.Write(ui,text,x,y,font,options.color or Theme.Colors.Text,size)
    return y+size
end

function Theme.DrawPageNote(ui, value, options)
    options = options or {}
    local x = options.x or 8
    local y = options.y or Theme.Metrics.PageNoteY
    local size = 18
    local width = math.max(0, options.width or (ui.width-x-8))
    local text = tostring(value or "")
    if MewrenGuild.UIPrimitives then
        text = MewrenGuild.UIPrimitives.FitText(text,UIFont.Small,width/Theme.TextZoom(UIFont.Small,size))
    end
    Theme.Write(ui,text,x,y,UIFont.Small,options.color or Theme.Colors.TextMuted,size)
end

return Theme
