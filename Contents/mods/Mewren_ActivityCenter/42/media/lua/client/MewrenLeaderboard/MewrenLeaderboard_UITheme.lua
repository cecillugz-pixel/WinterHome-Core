-- Leaderboard-only paint adapter. Geometry, callbacks and business stay in Window.
local Shared = require "MewrenActivity/MAC_UITheme"
local Journal = require "MewrenActivity/Mainline/MML_JournalStyle"
local LB = require "MewrenLeaderboard_Shared"
local Theme = {}
LB.UITheme = Theme
-- Title-bar geometry is shared by its painter, children and mouse-drag region.
-- The former painted area was only 26px; the new artwork is 52px high.
Theme.TitleBar = {
    x = 4, y = 4, artHeight = 52, contentTop = 64, dragBottom = 60,
    closeSize = 40, closeRight = 8, closeY = 10,
}
local C = Journal.colors
local headerTexture = nil
Theme.Colors = {
    Shell = {r=31/255,g=31/255,b=29/255,a=1},
    Panel = {r=34/255,g=33/255,b=30/255,a=1},
    Row = {r=48/255,g=45/255,b=40/255,a=1},
    Text = C.Text, Muted = C.TextMuted, Weak = C.TextWeak,
    Action = C.Action, Border = C.BorderSoft,
}
function Theme.Frame(ui)
    Journal.frame(ui,0,0,ui.width,ui.height,math.min(1,ui.width/1240))
end
function Theme.Shell(ui)
    local c=Theme.Colors.Shell
    ui:drawRect(0,0,ui.width,ui.height,1,c.r,c.g,c.b)
    local bar = Theme.TitleBar
    local artW = ui.width - bar.x * 2
    -- Leaderboard-specific pre-cropped panoramic asset (not squeezed vertically).
    if not headerTexture and getTexture then
        headerTexture = getTexture("media/textures/MewrenLeaderboard/Leaderboard_Header_Wide.png")
    end
    if headerTexture then
        ui:drawTextureScaled(headerTexture,bar.x,bar.y,artW,bar.artHeight,.94,1,1,1)
    else
        -- Safe fallback for an incomplete installation.
        Shared.DrawTexture(ui,"Journal_Header_Notice_Crop",bar.x,bar.y,artW,bar.artHeight,.94)
    end
    Journal.fade(ui,bar.x,bar.y,artW,bar.artHeight,{r=.060,g=.058,b=.054},0,.24,true)
    local fontHeight=Shared.FontHeight(UIFont.Medium,20)
    ui:drawTextCentre(ui.title,ui.width/2,bar.y+math.floor((bar.artHeight-fontHeight)/2),
        C.Action.r,C.Action.g,C.Action.b,1,UIFont.Medium)
    local panel=Theme.Colors.Panel
    ui:drawRect(ui.mainX,ui.headerY+ui.headerH,ui.mainW,ui.list.height,1,panel.r,panel.g,panel.b)
    local border=Theme.Colors.Border
    ui:drawRect(10,bar.dragBottom,ui.width-20,1,.65,border.r,border.g,border.b)
end
function Theme.StyleClose(button)
    button:setDisplayBackground(false)
    button.prerender=function(b)
        local hover=b.mouseOver==true and b:isMouseOver()
        Journal.quietButton(b,0,0,b.width,b.height,hover,b.pressed)
    end
    button.render=function(b)
        local size=math.min(26,b.width-8,b.height-8)
        Shared.DrawTexture(b,"UI_Close",(b.width-size)/2,(b.height-size)/2,size,size,1,C.TextMuted)
    end
end
function Theme.StyleTab(button)
    button:setDisplayBackground(false)
    button.prerender=function(b)
        local hover=b.enable~=false and b.mouseOver==true and b:isMouseOver()
        if b.lbActive then Journal.button(b,0,0,b.width,b.height,hover,b.pressed,false,true)
        else Journal.quietButton(b,0,0,b.width,b.height,hover,b.pressed) end
    end
    button.render=function(b)
        local c=b.enable==false and C.TextWeak or (b.lbActive and C.Action or C.TextMuted)
        local font=UIFont.Small
        local height=Shared.FontHeight(font,16)
        local label=Journal.fit(b.title or "",font,height,b.width-16)
        b:drawTextCentre(label,b.width/2,math.floor((b.height-height)/2),c.r,c.g,c.b,1,font)
    end
end
function Theme.Row(list,y,height,isSelf,alternate)
    local c=isSelf and Theme.Colors.Action or (alternate and Theme.Colors.Row or Theme.Colors.Panel)
    list:drawRect(0,y,list.width-14,height,isSelf and .16 or 1,c.r,c.g,c.b)
    local border=Theme.Colors.Border
    list:drawRect(0,y+height-1,list.width-14,1,.28,border.r,border.g,border.b)
    if isSelf then
        list:drawRectBorder(0,y,list.width-14,height,.65,c.r,c.g,c.b)
    end
end
function Theme.RankColor(rank)
    if rank==1 then return C.Action.r,C.Action.g,C.Action.b end
    if rank==2 then return .78,.80,.79 end
    if rank==3 then return .76,.57,.40 end
    return C.TextMuted.r,C.TextMuted.g,C.TextMuted.b
end
function Theme.TextColor(isSelf)
    local c=isSelf and C.Action or C.Text
    return c.r,c.g,c.b
end
return Theme
