-- Activity catalog: one full-width screen, no nested frame or false artwork.
-- Server catalog data, phase decisions, navigation and notices remain authoritative.
require "ISUI/ISPanel"
require "MewrenActivity/Events/MACE_Client"
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Theme=require "MewrenActivity/MAC_UITheme"
local Images=require "MewrenAssets/AssetClient"
local V=MACE_Client.view
MACE_CatalogPage=ISPanel:derive("MACE_CatalogPage")
local Page=MACE_CatalogPage
local C=Style.colors

-- All positions use the same 1240-wide design coordinates as the lobby.
-- The header and cards are native children of the common outer shell.
local CARD_X,CARD_W,CARD_H,CARD_STEP=24,1152,96,109
local FIRST_Y,VIEW_TOP,VIEW_BOTTOM=78,72,591
local VIEW_H=VIEW_BOTTOM-VIEW_TOP
local PHOTO_W=324
local PHOTO_FADE_W=112
local RELOAD_BTN={x=1044,y=15,w=132,h=32}
local function isAdminUser()
    if not (isClient and isClient()) then return true end
    local p=getSpecificPlayer and getSpecificPlayer(0) or nil
    if p and p.getAccessLevel then
        local ok,access=pcall(function() return p:getAccessLevel() end)
        if ok and type(access)=="string" then
            return string.lower(access)=="admin"
        end
    end
    return (isAdmin and isAdmin())==true
end
local function tx(key,fallback)
    local name="IGUI_MewrenActivity_"..key
    local value=getText(name)
    return value==name and fallback or value
end
local function phase(row)
    -- Recurring effects and world events must use their live codes, never the
    -- multi-day technical startAt/endAt validity window.
    local code=V.code(row)
    if code=="not_started" or code=="outside_hours" or code=="notice"
        or code=="unknown" or code=="market_unavailable" then return "upcoming" end
    if code=="ended" or code=="disabled" then return "ended" end
    return "active"
end
local function category(row)
    -- Activity type is explicitly authored in each JSON definition.
    -- Never infer it from schedule, kind, time or server state.
    local configured=row and row.categoryLabel
    if type(configured)~="table" then return "" end
    local value=V.label(configured)
    return type(value)=="string" and value or ""
end
local function thumb(row)
    return row.images and row.images.listImage
end
function Page:new(owner)
    -- The catalog begins exactly below the SAME 80px header as lobby/detail.
    -- It owns no alternate header art and no separate painted backing.
    local top=Style.CATALOG_OVERLAY_TOP
    local o=ISPanel.new(self,owner:px(16),owner:sz(top),owner:sz(1208),owner:sz(694-top))
    o.owner=owner;o.unit=owner.scale;o.background=false;o.border=false
    o.scroll=0;o.maxScroll=0;o.hits={}
    return o
end
function Page:px(value) return math.floor(value*self.unit+.5) end
function Page:rows()
    local rows={}
    for _,row in ipairs(V.catalog() or {}) do
        if row.visible~=false then rows[#rows+1]=row end
    end
    return rows
end
function Page:rebuild()
    local count=#self:rows()
    local length=count>0 and (count-1)*CARD_STEP+CARD_H or 0
    self.maxScroll=math.max(0,length-VIEW_H)
    self.scroll=math.max(0,math.min(self.scroll or 0,self.maxScroll))
end
function Page:onMouseWheel(delta)
    self:rebuild()
    self.scroll=math.max(0,math.min(self.maxScroll,self.scroll+delta*56))
    return true
end
function Page:onMouseDown(x,y)
    self.pressedX=x;self.pressedY=y
    return true
end
function Page:onMouseUp(x,y)
    if not self.pressedX then return true end
    local dx=math.abs(x-self.pressedX);local dy=math.abs(y-self.pressedY)
    self.pressedX=nil;self.pressedY=nil
    if dx>self:px(12) or dy>self:px(12) then return true end
    local lx,ly=x/self.unit,y/self.unit
    if isAdminUser() and lx>=RELOAD_BTN.x and lx<=RELOAD_BTN.x+RELOAD_BTN.w
        and ly>=RELOAD_BTN.y and ly<=RELOAD_BTN.y+RELOAD_BTN.h then
        local nowMs=getTimestampMs and getTimestampMs() or 0
        self.reloadPendingSeq=Images and (Images.reloadSeq or 0) or 0
        if Images and Images.requestReload and Images.requestReload("all") then
            self.reloadState="pending"
            self.reloadFeedbackUntil=nowMs+5000
        else
            self.reloadState="failed"
            self.reloadFeedbackUntil=nowMs+3000
        end
        return true
    end
    if lx<CARD_X or lx>CARD_X+CARD_W or ly<VIEW_TOP or ly>=VIEW_BOTTOM then return true end
    for _,hit in ipairs(self.hits or {}) do
        if ly>=hit.y and ly<hit.y+hit.h then
            self.owner:selectSection("detail",hit.id)
            return true
        end
    end
    return true
end
function Page:stopDrag() self.pressedX=nil;self.pressedY=nil end
function Page:prerender()
    ISPanel.prerender(self)
    local u=self.unit
    local px=function(v)return self:px(v) end
    local function rect(x,y,w,h,a,r,g,b)
        if w>0 and h>0 then self:drawRect(px(x),px(y),px(w),px(h),a,r,g,b) end
    end
    local function word(s,x,y,font,col,size,width)
        s=tostring(s or "")
        if width then s=Style.fit(s,font,size*u,px(width)) end
        Style.text(self,s,px(x),px(y),font,col,size*u,true)
    end
    local function softPill(x,y,w,h,fill)
        -- Antialiased round quarters are authored as transparent PNGs, not
        -- stepped drawRect approximations. Only the shape has rounded corners;
        -- three interior strips retain the requested tint for each status.
        local r=10
        rect(x+r,y,w-2*r,h,fill.a,fill.r,fill.g,fill.b)
        rect(x,y+r,r,h-2*r,fill.a,fill.r,fill.g,fill.b)
        rect(x+w-r,y+r,r,h-2*r,fill.a,fill.r,fill.g,fill.b)
        local tint={r=fill.r,g=fill.g,b=fill.b}
        Theme.DrawTexture(self,"CatalogRound_TL",px(x),px(y),px(r),px(r),fill.a,tint)
        Theme.DrawTexture(self,"CatalogRound_TR",px(x+w-r),px(y),px(r),px(r),fill.a,tint)
        Theme.DrawTexture(self,"CatalogRound_BL",px(x),px(y+h-r),px(r),px(r),fill.a,tint)
        Theme.DrawTexture(self,"CatalogRound_BR",px(x+w-r),px(y+h-r),px(r),px(r),fill.a,tint)
    end
    local function clip(x,y,w,h,draw)
        local left=math.max(x,CARD_X);local top=math.max(y,VIEW_TOP)
        local right=math.min(x+w,CARD_X+CARD_W);local bottom=math.min(y+h,VIEW_BOTTOM)
        if right<=left or bottom<=top then return end
        self:setStencilRect(px(left),px(top),px(right-left),px(bottom-top))
        draw()
        self:clearStencilRect()
    end
    local rows=self:rows()
    -- Do not draw a second page background or a title-strip background:
    -- both show the shared shell's one continuous surface unchanged.
    -- The task-center photo is a transparent decorative overlay only.
    -- Only the right-hand decorative picture; transparent at BOTH edges.
    -- Shift the image and its left fade together. Never repaint the strip.
    Theme.DrawTexture(self,"Catalog_Header_TaskScene",px(700),px(0),px(468),px(62),.86)
    -- Actual shared header boundary: the existing textured gold divider,
    -- drawn after the decorative image so no background fade obscures it.
    Style.rule(self,px(0),px(0),px(1208),.88)
    rect(221,14,1,34,.65,.70,.54,.34)
    word(tx("AllEvents","All Activities"),246,12,UIFont.Large,C.Action,32,790)
    if isAdminUser() then
        local nowMs=getTimestampMs and getTimestampMs() or 0
        if self.reloadState=="pending" and Images and (Images.reloadSeq or 0)>(self.reloadPendingSeq or 0) then
            if Images.lastReloadOk then
                self.reloadState="done"
            elseif Images.lastReloadReason=="cooldown" then
                self.reloadState="cooldown"
            else
                self.reloadState="failed"
            end
            self.reloadFeedbackUntil=nowMs+3000
        elseif self.reloadState and (not self.reloadFeedbackUntil or nowMs>=self.reloadFeedbackUntil) then
            self.reloadState=nil
        end
        local hoverReload=self:isMouseOver() and self:getMouseX()>=px(RELOAD_BTN.x)
            and self:getMouseX()<=px(RELOAD_BTN.x+RELOAD_BTN.w)
            and self:getMouseY()>=px(RELOAD_BTN.y)
            and self:getMouseY()<=px(RELOAD_BTN.y+RELOAD_BTN.h)
        local st=self.reloadState
        local btnFill=st=="done" and {a=.95,r=.13,g=.29,b=.19}
            or ((st=="failed" or st=="cooldown") and {a=.95,r=.37,g=.19,b=.14}
            or (hoverReload and {a=.95,r=.28,g=.22,b=.14} or {a=.92,r=.18,g=.16,b=.13}))
        softPill(RELOAD_BTN.x,RELOAD_BTN.y,RELOAD_BTN.w,RELOAD_BTN.h,btnFill)
        local btnLabel=st=="done" and tx("ReloadImagesDone","Cache Cleared")
            or (st=="pending" and tx("ReloadImagesPending","Reloading...")
            or (st=="cooldown" and tx("ReloadImagesCooldown","Wait 5s")
            or (st=="failed" and tx("ReloadImagesFailed","Reload Failed")
            or tx("ReloadImages","Reload Images"))))
        local btnTone=st=="done" and {r=.89,g=.96,b=.86,a=1}
            or ((st=="failed" or st=="cooldown") and {r=.96,g=.82,b=.70,a=1} or C.Action)
        local btnFont=16*u
        local fittedBtn=Style.fit(btnLabel,UIFont.Small,btnFont,px(RELOAD_BTN.w-16))
        local btnW=Style.width(fittedBtn,UIFont.Small,btnFont)/u
        word(fittedBtn,RELOAD_BTN.x+(RELOAD_BTN.w-btnW)/2,RELOAD_BTN.y+7,UIFont.Small,btnTone,16)
    end
    -- One subtle textured divider, not an extra header frame or solid rule.
    Style.rule(self,px(24),px(60),px(1152),.74)

    self:rebuild()
    self.hits={}
    if #rows==0 then
        word(tx("CatalogEmpty","No activities available"),405,265,UIFont.Medium,C.TextMuted,22,470)
    end
    for i,row in ipairs(rows) do
        local y=FIRST_Y+(i-1)*CARD_STEP-self.scroll
        if y+CARD_H>=VIEW_TOP and y<=VIEW_BOTTOM then
            self.hits[#self.hits+1]={id=row.id,y=y,h=CARD_H}
            local hovering=self:isMouseOver() and self:getMouseX()>=px(CARD_X)
                and self:getMouseX()<=px(CARD_X+CARD_W)
                and self:getMouseY()>=px(math.max(y,VIEW_TOP))
                and self:getMouseY()<px(math.min(y+CARD_H,VIEW_BOTTOM))
            clip(CARD_X,y,CARD_W,CARD_H,function()
                rect(CARD_X,y,CARD_W,CARD_H,1,.094,.091,.084)
                rect(CARD_X+PHOTO_W,y+2,CARD_W-PHOTO_W-3,CARD_H-4,1,.105,.102,.097)
                -- A reserved photo slot, not a second framed picture panel.
                rect(CARD_X+1,y+1,PHOTO_W-1,CARD_H-2,1,.065,.065,.064)
                local name=thumb(row)
                local img=name and Images.texture("activity",name)
                if img then
                    -- The photo is cropped flush to the card's own edges.
                    Style.cover(self,img,px(CARD_X+1),px(y+1),px(PHOTO_W-1),px(CARD_H-2),1,false)
                end
                -- Pixel-wide alpha blending avoids 24 visible gradient bands.
                local fadeLeft=px(CARD_X+PHOTO_W-PHOTO_FADE_W)
                local fadeRight=px(CARD_X+PHOTO_W+1)
                local fadePixels=math.max(1,fadeRight-fadeLeft)
                for step=0,fadePixels-1 do
                    local progress=(step+.5)/fadePixels
                    self:drawRect(fadeLeft+step,px(y+1),1,px(CARD_H-2),
                        progress,.105,.102,.097)
                end
                -- Hover tint must cover both the rendered photo and card body.
                if hovering then rect(CARD_X+1,y+1,CARD_W-2,CARD_H-2,.08,1,.94,.82) end
                local titleX=CARD_X+PHOTO_W+19
                local cat=category(row)
                local hasTag=cat~=""
                local tagW=hasTag and math.min(178,math.max(92,Style.width(cat,UIFont.Small,15*u)/u+28)) or 0
                local titleMax=math.max(155,876-titleX-tagW-(hasTag and 17 or 0))
                local title=Style.fit(V.label(row.title),UIFont.Medium,25*u,px(titleMax))
                word(title,titleX,y+14,UIFont.Medium,C.Text,25)
                if hasTag then
                    local tagX=titleX+Style.width(title,UIFont.Medium,25*u)/u+17
                    local tagFill={a=.94,r=.37,g=.19,b=.14}
                    softPill(tagX,y+15,tagW,28,tagFill)
                    -- Center the actual rendered text horizontally and vertically;
                    -- a fixed left/top offset misaligned four-character labels.
                    local tagFont=15*u
                    local tagPixelX,tagPixelY=px(tagX),px(y+15)
                    local tagPixelW,tagPixelH=px(tagW),px(28)
                    local fitted=Style.fit(cat,UIFont.Small,tagFont,tagPixelW-px(20))
                    local textW=Style.width(fitted,UIFont.Small,tagFont)
                    Style.text(self,fitted,
                        math.floor(tagPixelX+(tagPixelW-textW)/2+.5),
                        math.floor(tagPixelY+(tagPixelH-tagFont)/2+.5),
                        UIFont.Small,{r=.96,g=.82,b=.70,a=1},tagFont,true)
                end
                Theme.DrawTexture(self,"UI_Calendar",px(titleX),px(y+59),px(22),px(22),.90,C.TextMuted)
                local when=V.time(row)
                if type(when)~="string" then when="" end
                -- Clear, larger schedule line: frequency | exact local time.
                word(when:gsub("\n.*",""),titleX+33,y+60,UIFont.Small,C.TextMuted,20,565)
                local state=phase(row)
                local label=V.status(V.code(row),V.effect(row.id) or row)
                local bg,textTone
                if state=="active" then
                    bg={a=.95,r=.13,g=.29,b=.19}
                    textTone={r=.89,g=.96,b=.86,a=1}
                elseif state=="upcoming" then
                    bg={a=.94,r=.19,g=.19,b=.19}
                    textTone={r=.83,g=.82,b=.79,a=1}
                else
                    bg={a=.92,r=.14,g=.14,b=.14}
                    textTone=C.TextMuted
                end
                softPill(1008,y+30,118,36,bg)
                local labelText=Style.fit(label,UIFont.Small,17*u,px(101))
                local labelW=Style.width(labelText,UIFont.Small,17*u)/u
                word(labelText,1008+(118-labelW)/2,y+39,UIFont.Small,textTone,17)
                -- Crisp 2px chevron, not a font-dependent '>' character.
                local a=C.Action
                for n=0,10 do
                    rect(1144+math.floor(n/2),y+34+n,2,2,.95,a.r,a.g,a.b)
                    rect(1144+math.floor(n/2),y+54-n,2,2,.95,a.r,a.g,a.b)
                end
                if V.unread(row) then Theme.DrawNotificationDot(self,px(1135),px(y+10),px(10)) end
                -- The only card border. No JournalQuiet or nested image frame.
                Style.skin(self,"PosterFrame",px(CARD_X),px(y),px(CARD_W),px(CARD_H),px(11),hovering and .92 or .63)
            end)
        end
    end
    if self.maxScroll>0 then
        local height=math.max(36,VIEW_H*VIEW_H/(VIEW_H+self.maxScroll))
        local y=VIEW_TOP+self.scroll/self.maxScroll*(VIEW_H-height)
        rect(1185,VIEW_TOP,3,VIEW_H,.56,.14,.13,.12)
        rect(1185,y,3,height,.91,.75,.60,.39)
    end
end
return Page
