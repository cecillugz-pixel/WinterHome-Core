-- VehicleClaimManager presentation only; the existing VCM protocol and persistence remain unchanged.
-- All chrome, buttons and ornamentation reuse the installed WinterHome third-generation journal assets.
require "ISUI/ISPanel"
require "ISUI/ISButton"
local Theme = require "MewrenActivity/MAC_UITheme"
local Journal = require "MewrenActivity/Mainline/MML_JournalStyle"
VCMWinterHomeSkin = VCMWinterHomeSkin or {}
local S = VCMWinterHomeSkin
S.Theme = Theme
S.Journal = Journal
S.C = Theme.Colors
S.Ink = Journal.colors

function S.uiScale(baseWidth,baseHeight)
    return require("MewrenUI/ResolutionScale").fit(baseWidth or 1400,baseHeight or 930,nil,nil,30)
end
local function fontScale() return S.uiScale() end
-- Use the owning window's own 2K baseline for hitboxes and title inset.
function S.windowScale(ui)
    if ui and ui.whScale then return ui.whScale end
    if ui and ui.vehicleID then return S.uiScale(960,844) end
    if ui and ui.varData then return S.uiScale(1280,864) end
    return S.uiScale(1400,930)
end

function S.headerInset(scale)
    -- Compact like the notice/task header; independent of native collapsable-window title height.
    return math.max(44, math.floor(92 * (scale or fontScale()) + .5))
end

function S.chrome(ui)
    local h = S.headerInset(S.windowScale(ui))
    local ink = S.Ink
    local edge = math.max(3, math.floor(h * .055))
    local bannerHeight = h - edge * 2
    local dark = { r = .070, g = .069, b = .066 }

    ui:drawRect(0, 0, ui.width, ui.height, 1, .123, .120, .112)
    ui:drawRect(edge, edge, ui.width - edge * 2, h - edge, 1, dark.r, dark.g, dark.b)

    if ui.whHideHeaderArt ~= true then
        local panorama = Theme.Texture("Journal_Header")
        if panorama then
            local artW = math.min(ui.width * .70, bannerHeight * (2155 / 238))
            ui:drawTextureScaled(panorama, edge, edge, artW, bannerHeight, .92, 1, 1, 1)
            local fadeW = math.min(110, artW * .25)
            local steps = 20
            for i = 0, steps - 1 do
                ui:drawRect(edge + artW - fadeW + fadeW * i / steps, edge,
                    fadeW / steps + 1, bannerHeight, (i + 1) / steps,
                    dark.r, dark.g, dark.b)
            end
        end
    end

    local scale = S.windowScale(ui)
    local title = ui.whTitle or getText("IGUI_VCM_WindowTitle")
    local byline = ui.whByline
    if byline == nil then byline = getText("IGUI_MewrenJournal_Byline") end

    if ui.whCenterTitleOnly then
        local size = math.max(20, math.floor(28 * scale + .5))
        local fitted = Journal.fit(title, UIFont.Large, size, math.max(120, ui.width - 96))
        local textWidth = Journal.width(fitted, UIFont.Large, size)
        Journal.text(ui, fitted, math.max(10, (ui.width - textWidth) / 2), math.max(6, edge + math.floor((bannerHeight - size) / 2) - 1),
            UIFont.Large, ink.Action, size, true)
    else
        -- Header coordinates use the same scale as its reserved height.
        local titleX = math.floor(112 * scale + .5)
        local titleY = math.floor(12 * scale + .5)
        local titleSize = math.max(18, math.floor(34 * scale + .5))
        local bylineSize = math.max(12, math.floor(21 * scale + .5))
        local bylineY = titleY + titleSize + math.floor(8 * scale + .5)
        local closeX = ui.whCloseButton and ui.whCloseButton.x or ui.width - 50 * scale
        local textWidth = math.max(60, closeX - titleX - 16 * scale)
        Journal.text(ui, Journal.fit(title, UIFont.Large, titleSize, textWidth),
            titleX, titleY, UIFont.Large, ink.Action, titleSize, true)
        if byline ~= false and tostring(byline) ~= "" then
            Journal.text(ui, Journal.fit(byline, UIFont.Small, bylineSize, textWidth),
                titleX, bylineY, UIFont.Small, ink.Text, bylineSize, true)
        end
    end

    Journal.rule(ui, math.floor(8 * scale), h - 5, ui.width - math.floor(16 * scale), .72)
    Journal.frame(ui, 0, 0, ui.width, ui.height, S.windowScale(ui))
end

-- A textured inset card: original JournalFrame nine-slice edges, muted panel fill.
function S.surface(ui,x,y,w,h,variant)
    if not ui or w<=0 or h<=0 then return end
    local strong = variant=="raised"
    ui:drawRect(x+1,y+1,w-2,h-2,1,
        strong and .174 or .137, strong and .163 or .132, strong and .143 or .120)
    -- Lower band is a subtle existing journal-ink overlay; unlike the old flat border,
    -- the nine-slice edges and decorated corners come from the task/notice textures.
    if h>24 then ui:drawRect(x+3,y+h-8,w-6,5,.12,.53,.45,.31) end
    Journal.frame(ui,x,y,w,h,S.windowScale(ui))
end

function S.segment(ui,x,y,w,h,selected)
    if selected then Journal.button(ui,x,y,w,h,false,false,false,true)
    else Journal.quietButton(ui,x,y,w,h,false,false) end
end

function S.button(b,variant)
    if not b then return end
    b:setDisplayBackground(false)
    b.whButtonVariant = variant or "action"
    b.prerender = function(self)
        if self.updateTooltip then self:updateTooltip() end
        local hover = self.enable ~= false and self.mouseOver == true and self:isMouseOver()
        if self.whButtonVariant == "muted" or self.whButtonVariant == "danger" then
            Journal.quietButton(self, 0, 0, self.width, self.height, hover, self.pressed == true)
        else
            Journal.button(self, 0, 0, self.width, self.height, hover, self.pressed == true, self.enable == false, false)
        end
    end
    b.render = function(self)
        local title = tostring(self.title or "")
        if title == "" then return end
        local font = UIFont.Small
        local base = S.windowScale(self.parent)
        local size = math.max(13, math.min(34, math.floor(24 * base + .5)))
        if self.height >= 34 then
            size = math.max(size, math.min(34, math.floor(self.height * 0.46)))
        end
        size = math.min(size, self.height - 5)
        local maxWidth = math.max(5, self.width - 14)
        local fitted = Journal.fit(title, font, size, maxWidth)
        local color
        if self.enable == false then color = S.Ink.TextWeak
        elseif self.whButtonVariant == "danger" then color = S.Ink.Danger
        elseif self.whButtonVariant == "muted" then color = S.Ink.Text
        else color = S.Ink.Black end
        local textWidth = Journal.width(fitted, font, size)
        Journal.text(self, fitted, math.max(3, (self.width - textWidth) / 2),
            math.max(1, (self.height - size) / 2 - 1), font, color, size, false)
    end
end

function S.list(box)
    if not box then return end
    box.backgroundColor={r=.12,g=.115,b=.10,a=.98}
    box.borderColor=S.C.Border
    box.drawBorder=false -- outer frame comes from the journal surface, not a native 1px frame
end

function S.field(box)
    if not box then return end
    box.backgroundColor={r=.12,g=.115,b=.10,a=.98}
    box.borderColor=S.C.Border
    box.textColor=S.C.Text
end

function S.check(box,label)
    if not box then return end
    box.whCheckLabel = label or ""
    box.prerender = function(b)
        if b.updateTooltip then b:updateTooltip() end
        Journal.quietButton(b, 0, 0, b.width, b.height, b.enable ~= false and b.mouseOver == true and b:isMouseOver(), false)
    end
    box.render = function(b)
        local parentScale = S.windowScale(b.parent)
        local size = math.max(16, math.min(b.height - 4, math.floor(32 * parentScale + .5)))
        local y = (b.height - size) / 2
        local selected = b:isSelected(1) == true
        Theme.DrawTexture(b, selected and "Journal_Done" or "Journal_Idle", 6, y, size, size, b.enable == false and .55 or 1)
        local textSize = math.max(12, math.min(math.floor(24 * parentScale + .5), b.height - 10))
        local color = b.enable == false and S.Ink.TextWeak or S.Ink.Text
        Journal.text(b, Journal.fit(b.whCheckLabel, UIFont.Small, textSize, b.width - size - 22),
            size + 13, (b.height - textSize) / 2, UIFont.Small, color, textSize, false)
    end
end

function S.attachWindow(window)
    window.backgroundColor=S.C.Shell
    window.borderColor=S.C.Border
    local nativeClose=window.closeButton
    if nativeClose and nativeClose.setVisible then nativeClose:setVisible(false) end
    local nativeCollapse=window.collapseButton
    if nativeCollapse and nativeCollapse.setVisible then nativeCollapse:setVisible(false) end
    if window.whCloseButton then return end
    local windowScale = S.windowScale(window)
    local edge=math.max(26,math.floor(40*windowScale+.5))
    local close=ISButton:new(window.width-edge-10,math.max(6,math.floor((S.headerInset(windowScale)-edge)/2)),
        edge,edge,"",window,function(target) target:close() end)
    close:initialise()
    Journal.CloseButton(close)
    window:addChild(close)
    window.whCloseButton=close
end

-- Existing vanilla modal business callbacks remain untouched; replace only its
-- outer chrome and the two native button appearances after creation.
function S.modal(dialog)
    if not dialog or dialog.whJournalModal then return end
    dialog.whJournalModal=true
    dialog.backgroundColor={r=.123,g=.120,b=.112,a=1}
    local function decorate(btn)
        if btn and not btn.whButtonVariant then S.button(btn,"muted") end
    end
    local oldPrerender=dialog.prerender
    dialog.prerender=function(self)
        if oldPrerender then oldPrerender(self) end
        -- The native dialog can create its buttons after initialise; style lazily.
        decorate(self.yes)
        decorate(self.no)
        decorate(self.yesButton)
        decorate(self.noButton)
        -- Keep the vanilla confirmation text and callbacks visible.
        Journal.frame(self,0,0,self.width,self.height,fontScale())
    end
    decorate(dialog.yes)
    decorate(dialog.no)
    decorate(dialog.yesButton)
    decorate(dialog.noButton)
end
return S
