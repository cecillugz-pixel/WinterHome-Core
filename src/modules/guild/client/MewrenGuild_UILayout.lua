-- Freeze shell parts at the supplied Trading Station's 1550 x 935 default.
-- Only content rectangles and table capacity depend on window dimensions.
require 'MewrenGuild_Shared'
local L = {}
MewrenGuild.UILayout = L
L.TemplateScale = 1.25
L.DefaultWidth, L.DefaultHeight = 1280, 840
L.HeaderHeight, L.MenuY, L.MenuHeight = 88, 88, 46
L.MenuX, L.MenuWidth, L.MenuGap = 30, 208, 11
L.CloseSize, L.CloseMargin, L.CloseGlyph = 40, 13, 30
L.BodyY, L.SidebarWidth = 153, 225
L.ControlHeight, L.RowHeight = 34, 44
function L.WindowSize(screenW, screenH)
    return math.min(L.DefaultWidth, math.max(1, screenW-24)),
        math.min(L.DefaultHeight, math.max(1, screenH-24))
end
function L.Compute(w, h)
    local body = {x=28, y=L.BodyY, w=w-52, h=h-L.BodyY-94}
    local leftW = math.floor((body.w-16)*.58)
    local browseH = h-L.BodyY-24
    local manageX = body.x+L.SidebarWidth+16
    local homeH=math.max(h,840)-L.BodyY-44
    local compactHome=homeH<560
    local statsH=math.max(72,math.min(90,math.floor(homeH*.14)))
    local growthH=math.max(210,math.min(244,math.floor(homeH*.38)))
    local heroH=homeH-statsH-growthH-24
    local statsY=body.y+heroH+12
    local bottomY=statsY+statsH+12
    local bottomH=body.y+homeH-bottomY
    return {body=body, rows=math.max(1,math.min(12,math.floor((browseH-197)/L.RowHeight))),
        compactHome=compactHome,
        homeHero={x=body.x,y=body.y,w=leftW,h=heroH},
        homeDonate={x=body.x+leftW+16,y=body.y,w=body.w-leftW-16,h=heroH},
        homeStats={x=body.x,y=statsY,w=body.w,h=statsH},
        homeGrowth={x=body.x,y=bottomY,w=body.w,h=bottomH},
        homeLeft={x=body.x,y=body.y,w=leftW,h=body.h},
        homeRight={x=body.x+leftW+16,y=body.y,w=body.w-leftW-16,h=body.h},
        browseLeft={x=body.x,y=body.y,w=leftW,h=browseH},
        browseRight={x=body.x+leftW+16,y=body.y,w=body.w-leftW-16,h=browseH},
        browsePaymentY=h-24-240,
        rail={x=body.x,y=body.y,w=L.SidebarWidth,h=body.h},
        manage={x=manageX,y=body.y,w=w-manageX-24,h=body.h}}
end
function L.HomeDonation(r,solo)
    local metaY=r.y+r.h-36-(solo and 44 or 0)
    local stateY=metaY-30
    local buttonY=stateY-46
    return {buttonY=buttonY,stateY=stateY,metaY=metaY,
        ruleY=r.y+50+math.max(0,(buttonY-r.y-78-130)*.46),
        topupY=r.y+r.h-48}
end
function L.RoleCards(r)
    local compact=r.h<500
    return {top=r.y+(compact and 102 or 110),height=compact and 72 or 84,
        stride=compact and 88 or 100,dividerY=r.y+(compact and 366 or 426)}
end
function L.Settings(r)
    local textY=r.y+276
    local textH=math.min(180,math.max(80,r.h-372))
    return {fieldX=r.x+212,fieldW=r.w-386,textY=textY,textH=textH,buttonY=textY+textH+14}
end
return L
