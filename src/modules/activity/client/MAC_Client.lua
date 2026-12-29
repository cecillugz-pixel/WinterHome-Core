local Transport=require "MewrenActivity/MAC_Transport"
local NoticeImages=require "MewrenAssets/AssetClient"
-- Mewren's Activity Center: real, data-driven Lua UI.
-- Surfaces contain only decoration. Rewards and states always come from the server.
require "ISUI/ISPanel"
require "ISUI/ISButton"
MewrenActivityClient = MewrenActivityClient or {}
local C = MewrenActivityClient
if C.loaded then return end
C.loaded = true
local MODULE = "MewrenActivityCenter"
require "MewrenActivity/MAC_UITheme"
local Theme = C.UITheme
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Shell = Style.shellMetrics(1)
-- v0.7.18: restore classic activity layouts using v0.7.17 charcoal theme.

local translations={}
local widths={};local widthCount=0
local function resetDisplayCache() translations={};widths={};widthCount=0 end
local function tx(key, fallback)
    if translations[key] then return translations[key] end
    local id = "IGUI_MewrenActivity_"..key
    local s = getText and getText(id) or id
    s=s ~= id and s or fallback
    translations[key]=s
    return s
end
local function localized(row)
    if type(row) ~= "table" then return "" end
    return row.label or ""
end
local function send(command,args)
    local player = getSpecificPlayer and getSpecificPlayer(0)
    if player and (Transport.isLocal() or sendClientCommand) then
        Transport.send(player,MODULE,command,args or {})
    end
end
local function color(r,g,b,a) return {r=r,g=g,b=b,a=a or 1} end
local C0 = {
    white=Theme.Colors.White, text=Theme.Colors.Text, soft=Theme.Colors.TextMuted,
    dim=Theme.Colors.TextWeak, gold=Theme.Colors.Action, yellow=Theme.Colors.Action,
    green=Theme.Colors.Success, sky=Theme.Colors.Sky,
    line=Theme.Colors.Border, dark=Theme.Colors.Shell,
    slate=Theme.Colors.Panel, ready=Theme.Colors.Selection, pure=color(1,1,1),
}

local function textWidth(font,text)
    text=tostring(text or "")
    local key=tostring(font).."|"..text
    if widths[key] then return widths[key] end
    if getTextManager then
        local ok,v=pcall(function() return getTextManager():MeasureStringX(font,tostring(text or "")) end)
        if ok and type(v)=="number" and v>=0 then
            if widthCount>=512 then widths={};widthCount=0 end
            widths[key]=v;widthCount=widthCount+1
            return v
        end
    end
    return #tostring(text or "")*8
end
local function fitText(font,str,maxWidth)
    str=tostring(str or "")
    if maxWidth<4 then return "" end
    if textWidth(font,str)<=maxWidth then return str end
    local ell=tx("Ellipsis","...")
    -- Native Kahlua strings use Java characters; desktop Lua uses UTF-8 bytes.
    -- The translated single-character ellipsis distinguishes those string models.
    local utf8Bytes=ell~="..." and #ell>1
    while #str>0 and textWidth(font,str..ell)>maxWidth do
        local last=#str
        if utf8Bytes then
            while last>1 and string.byte(str,last)>=128 and string.byte(str,last)<192 do last=last-1 end
        end
        str=string.sub(str,1,last-1)
    end
    return str..ell
end
local function makeTexture(name)
    return getTexture and getTexture("media/textures/MewrenActivity/"..name..".png") or nil
end
local texture={}
local textureKeys={}
for _,name in ipairs({"Header_CN","Byline_CN",
    "Label_Sign_CN","Label_Activity_CN",
    "Label_Tasks_CN","UI_Calendar","UI_Star","UI_List",
    "UI_Home","UI_Close","UI_Gift","UI_Coin","UI_Kills","UI_Online","UI_Lock","UI_Check",
    "Surface_Frame","Surface_Header","Surface_Panel","Surface_Cell","Surface_CellGold",
    "Surface_Row","Surface_Prize","Surface_Button","Surface_Tab","Surface_GiftRing",
    "Surface_GiftRingGold","Surface_Node","Surface_NodeGold","Surface_RailGlow"}) do
    texture[name]=makeTexture(name)
    if texture[name] then textureKeys[texture[name]]=name end
end
texture.digits={}
for i=0,9 do texture.digits[i]=makeTexture("Digit_"..i) end
local actionTexture={ONLINE_MINUTES=texture.UI_Online,ZOMBIE_KILLS=texture.UI_Kills,
    SIGN_IN=texture.UI_Calendar,MARKET_TRANSACTION=texture.UI_Coin,
    GUILD_CONTRIBUTION=texture.UI_Coin,WORLD_BOSS=texture.UI_Kills,
    AIRDROP=texture.UI_Gift,FISHING_CONTEST=texture.UI_Star}

local W=1240
-- The lobby poster fills the body to a uniform 20px inset on the left,
-- right and bottom at 1240x710 design resolution. The "All Activities"
-- action retains its original coordinates and floats OVER the artwork.
-- Drawing, frame, navigation and hit targets share these coordinates.
local LOBBY={x=20,y=194,w=1200,h=597,footerX=1023,footerY=733,footerW=181,footerH=45}
-- All carousel controls share the real "All Activities" button's quiet nine-slice
-- texture and hover/press finish. Geometry is in 1240-wide design coordinates.
local CAROUSEL_BUTTON={w=54,h=66,inset=14}
local CAROUSEL_INDICATOR={step=34,hitW=30,barH=7,platePadding=16}
local function carouselButtonX(right)
    if right then return LOBBY.x+LOBBY.w-CAROUSEL_BUTTON.inset-CAROUSEL_BUTTON.w end
    return LOBBY.x+CAROUSEL_BUTTON.inset
end
local function carouselButtonY()
    return LOBBY.y+(LOBBY.h-CAROUSEL_BUTTON.h)/2
end
local function drawActivityButtonSurface(ui,x,y,w,h,hovered,pressed)
    Style.quietButton(ui,x,y,w,h,hovered,pressed)
    if hovered then ui:drawRect(x+2,y+2,w-4,h-4,.09,1,.82,.47) end
end
-- One rendering contract for all three Activity Center navigation buttons.
-- The lobby paints on the owning panel; catalog/detail paint on their ISButton.
-- Both call this exact function with the same textures, hover overlay, icon
-- geometry, font, color and centering rules (only label/icon and width differ).
local function drawActivityNavButton(ui,x,y,w,h,unit,hovered,label,iconKind)
    Style.quietButton(ui,x,y,w,h,hovered,false)
    if hovered then ui:drawRect(x+2,y+2,w-4,h-4,.09,1,.82,.47) end
    local function dp(n) return math.max(1,math.floor(n*unit+.5)) end
    local gold=C0.gold
    local iconX=x+dp(25)
    local iconY=y+math.floor((h-dp(45))/2+.5)
    if iconKind=="back" then
        -- A drawn chevron/shaft rather than a font-dependent '<' glyph.
        local bx,by=iconX+dp(2),iconY+dp(21)
        ui:drawRect(bx,by,dp(20),dp(2),1,gold.r,gold.g,gold.b)
        for i=0,7 do
            ui:drawRect(bx+dp(i),by-dp(i),dp(2),dp(2),1,gold.r,gold.g,gold.b)
            ui:drawRect(bx+dp(i),by+dp(i),dp(2),dp(2),1,gold.r,gold.g,gold.b)
        end
    else
        -- Keep the homepage's original three-line menu icon.
        for i=0,2 do
            ui:drawRect(iconX,iconY+dp(13+i*7),dp(20),dp(2),1,gold.r,gold.g,gold.b)
        end
    end
    local fontSize=dp(20)
    local textX=x+dp(56)
    local textW=math.max(dp(1),w-dp(64))
    local fitted=Style.fit(label,UIFont.Medium,fontSize,textW)
    local textWidth=Style.width(fitted,UIFont.Medium,fontSize)
    Style.text(ui,fitted,textX+(textW-textWidth)/2,
        y+math.floor((h-fontSize)/2),UIFont.Medium,gold,fontSize,true)
end
-- High-resolution transparent PNG chevrons replace the old block-by-block
-- rectangle glyph. The existing quiet nine-slice plate and hover stay intact.
local function drawCarouselArrow(ui,x,y,w,h,unit,hovered,pressed,right)
    drawActivityButtonSurface(ui,x,y,w,h,hovered,pressed)
    local glyphW=math.min(w,math.max(1,math.floor(36*unit+.5)))
    local glyphH=math.min(h,math.max(1,math.floor(40*unit+.5)))
    local glyphX=x+math.floor((w-glyphW)/2+.5)
    local glyphY=y+math.floor((h-glyphH)/2+.5)
    local texture=right and "CarouselChevron_Right" or "CarouselChevron_Left"
    Theme.DrawTexture(ui,texture,glyphX,glyphY,glyphW,glyphH,hovered and 1 or .92)
end
local function bannerDotX(count,index)
    return LOBBY.x+LOBBY.w/2+(index-(count+1)/2)*CAROUSEL_INDICATOR.step
end
local function bannerIndicatorRect(count)
    local w=(count-1)*CAROUSEL_INDICATOR.step
        +CAROUSEL_INDICATOR.hitW+CAROUSEL_INDICATOR.platePadding*2
    return LOBBY.x+(LOBBY.w-w)/2,LOBBY.footerY,w,LOBBY.footerH
end
-- Both active and idle markers are anti-aliased RGBA capsules, never
-- assembled from pixel-sized rectangles at game-render resolution.
local function drawIndicatorBar(ui,x,y,w,h,active,hovered)
    local texture=active and "CarouselIndicator_Active" or "CarouselIndicator_Idle"
    Theme.DrawTexture(ui,texture,x,y,w,h,hovered and 1 or .94)
end
local BODY_BASE_Y,BODY_HEIGHT=181,567
local LEFT={x=22,y=181,w=593,h=546}
local RIGHT={x=628,y=181,w=593,h=546}
local CAL={x=39,y=264,w=71,h=72,dx=9,dy=10}
local PR={x=646,y=331,w=525}
local ITEMS={x=644,y=465,w=561,h=57,dy=7,viewH=249,barW=18}
local SYNC_INTERVAL=8000
local STALE_AFTER=16000
local lastRefresh=0
local lastRequestAt=0
local lastAttentionRefresh=nil
local ATTENTION_INTERVAL=30000
C.pendingRewards=false
local function clockMs()
    if getTimestampMs then return getTimestampMs() end
    if getTimeInMillis then return getTimeInMillis() end
    return 0
end
local function rewardParts(row)
    if type(row)~="table" then return "" end
    local parts={}
    if row.currency then
        local name=row.currency.type=="MewCoins" and tx("MewCoins","Mew Coins") or tx("WinterCoins","Winter Coins")
        parts[#parts+1]=name..tx("RewardAmount"," x ")..tostring(row.currency.amount or 0)
    end
    for _,i in ipairs(row.items or {}) do
        local itemName=i.item or ""
        if getItemNameFromFullType then
            local ok,name=pcall(getItemNameFromFullType,itemName)
            if ok and type(name)=="string" and name~="" then itemName=name end
        end
        parts[#parts+1]=itemName..tx("RewardAmount"," x ")..tostring(i.amount or 1)
    end
    return table.concat(parts,tx("RewardSeparator"," / "))
end
local function previewTexture(row)
    if type(row)~="table" then return texture.UI_Gift end
    if row.items and row.items[1] and ScriptManager and ScriptManager.instance then
        -- Read the item definition, never instantiate an inventory item in the UI.
        local ok,icon=pcall(function()
            local script=ScriptManager.instance:getItem(row.items[1].item)
            return script and script:getIcon() or nil
        end)
        if ok and type(icon)=="string" and icon~="" and getTexture then
            local tex=getTexture("Item_"..icon) or getTexture("media/ui/Item_"..icon..".png")
            if tex then return tex end
        end
    end
    return row.currency and texture.UI_Coin or texture.UI_Gift
end
local function titleImage(prefix) return texture[prefix.."CN"] end
local function isReady(d,count,day)
    return d and not d.error and d.enabled and d.signEnabled
      and day==count+1 and count<28 and d.lastSignDay~=d.dayKey
end
-- Today's claimed reward stays visible until the server day changes.
local function signPreviewDay(d)
    local count=math.max(0,math.min(28,tonumber(d and d.days) or 0))
    if d and d.lastSignDay==d.dayKey and count>0 then return count end
    return math.min(28,count+1)
end
local function rewardEntries(row)
    local entries={}
    if type(row)~="table" then return entries end
    if row.currency then entries[#entries+1]={currency=row.currency} end
    for _,item in ipairs(row.items or {}) do entries[#entries+1]={items={item}} end
    return entries
end
local function rewardColor(entry)
    if entry.currency then
        return entry.currency.type=="MewCoins" and Theme.Colors.MewCurrency or C0.gold
    end
    return C0.white
end
local function milestoneX(d,index)
    local goal=d and (tonumber(d.activityTarget) or 100) or 100
    local m=d and d.milestones and d.milestones[index]
    local points=m and tonumber(m.points) or index*goal/5
    return PR.x+PR.w*math.max(0,math.min(1,points/math.max(1,goal)))
end

MAC_ActivityWindow=ISPanel:derive("MAC_ActivityWindow")
function MAC_ActivityWindow:new(mode)
    local core=getCore()
    local sw,sh=core:getScreenWidth(),core:getScreenHeight()
    -- Only the functional canvas fits the available space. The shell retains
    -- the exact pixels of the approved 1550x935 Trading Station window.
    local scale=require("MewrenUI/ResolutionScale").fit(W,710,sw,sh)
    local width=math.floor(W*scale)
    local height=math.floor(710*scale)
    local o=ISPanel.new(self,math.floor((sw-width)/2),math.floor((sh-height)/2),width,height)
    o.moveWithMouse=true
    o.background=false;o.border=false
    o.scale=scale;o.dx=0;o.dy=0
    o.kind=mode or "daily"
    -- Only the Activity Center's three event pages use the compact shell.
    -- Daily sign-in and other journal windows keep their existing geometry.
    o.shellMetrics=o.kind=="events" and Style.activityShellMetrics(scale)
        or Style.shellMetrics(scale)
    o.bodyOffset=o.shellMetrics.BodyTop-BODY_BASE_Y*scale
    o.chromeKind="activity"
    o.data=C.data
    o.section=o.kind=="daily" and "home" or "lobby"
    o.bannerIndex=1
    o.bannerAt=clockMs()
    o.currentDay=signPreviewDay(C.data)
    o.feedback="";o.fontHeights={}
    o.openAt=clockMs();o.lastRequestAt=o.openAt
    return o
end
function MAC_ActivityWindow:px(x) return math.floor(self.dx+x*self.scale+.5) end
function MAC_ActivityWindow:py(y)
    return math.floor(self.dy+y*self.scale+(self.macBodyDrawing and self.bodyOffset or 0)+.5)
end
function MAC_ActivityWindow:contentY(y)
    return math.floor(self.bodyOffset+y*self.scale+.5)
end
function MAC_ActivityWindow:sz(x) return math.max(1,math.floor(x*self.scale+.5)) end
function MAC_ActivityWindow:drawBox(x,y,w,h,c,border)
    self:drawRect(self:px(x),self:py(y),self:sz(w),self:sz(h),c.a,c.r,c.g,c.b)
    if border then self:drawRectBorder(self:px(x),self:py(y),self:sz(w),self:sz(h),border.a,border.r,border.g,border.b) end
end
function MAC_ActivityWindow:drawLine(x,y,w,c) self:drawBox(x,y,w,1,c) end
function MAC_ActivityWindow:tex(img,x,y,w,h,tint)
    if not img then return end
    local name=textureKeys[img]
    local sx,sy,sw,sh=self:px(x),self:py(y),self:sz(w),self:sz(h)
    if name=="Surface_CellGold" then name="Surface_Cell" end
    if name and Theme.DrawSurface(self,name,sx,sy,sw,sh) then
        if name=="Surface_Cell" or name=="Surface_Row" or name=="Surface_Prize" then
            Theme.DrawRoundedBorder(self,sx,sy,sw,sh,0,C0.line)
        elseif name=="Surface_Button" then
            Theme.DrawRoundedBorder(self,sx,sy,sw,sh,0,C0.gold,.85)
        end
        return
    end
    local a=tint or C0.pure
    if not tint and name and string.sub(name,1,6)=="Label_" then
        a={r=216/240,g=217/237,b=210/222,a=1}
    elseif not tint and name and string.sub(name,1,8)=="Surface_" then
        -- Neutralize blue decoration without replacing established glyphs.
        a=string.find(name,"Gold") and color(190/245,165/202,120/122)
            or color(1,.684,.570)
    end
    self:drawTextureScaled(img,sx,sy,sw,sh,a.a,a.r,a.g,a.b)
end
function MAC_ActivityWindow:fontZoom(font,height)
    local base=self.fontHeights[font]
    if not base then
        local ok,value=pcall(function() return getTextManager():getFontHeight(font) end)
        base=ok and tonumber(value) or 0
        if base<=0 then base=font==UIFont.Medium and 24 or font==UIFont.Large and 30 or 18 end
        self.fontHeights[font]=base
    end
    local target=height or (font==UIFont.Medium and 22 or font==UIFont.Large and 28 or 18)
    return target/base*self.scale
end
function MAC_ActivityWindow:write(s,x,y,font,c,maxW,height)
    s=tostring(s or "")
    local zoom=self:fontZoom(font,height)
    -- UIElement.DrawText's documented zoom overload scales native dynamic text
    -- with the same geometry as the decorative textures and click areas.
    local scaled=self.javaObject and self.javaObject.DrawText and self.textZoomSupported~=false
    if maxW then s=fitText(font,s,maxW*self.scale/(scaled and zoom or 1)) end
    if scaled then
        if self.textZoomSupported==true then
            self.javaObject:DrawText(font,s,self:px(x),self:py(y),zoom,c.r,c.g,c.b,c.a)
            return
        end
        local ok=pcall(function()
            self.javaObject:DrawText(font,s,self:px(x),self:py(y),zoom,c.r,c.g,c.b,c.a)
        end)
        self.textZoomSupported=ok
        if ok then return end
        if maxW then s=fitText(font,s,maxW*self.scale) end
    end
    self:drawText(s,self:px(x),self:py(y),c.r,c.g,c.b,c.a,font)
end
function MAC_ActivityWindow:right(s,rightX,y,font,c,maxW,height)
    s=tostring(s or "")
    local zoom=(self.javaObject and self.javaObject.DrawText and self.textZoomSupported~=false) and self:fontZoom(font,height) or 1
    if maxW then s=fitText(font,s,maxW*self.scale/zoom) end
    self:write(s,rightX-textWidth(font,s)*zoom/self.scale,y,font,c,nil,height)
end
function MAC_ActivityWindow:center(s,cx,y,font,c,maxW,height)
    s=tostring(s or "")
    local zoom=(self.javaObject and self.javaObject.DrawText and self.textZoomSupported~=false) and self:fontZoom(font,height) or 1
    if maxW then s=fitText(font,s,maxW*self.scale/zoom) end
    self:write(s,cx-textWidth(font,s)*zoom/(2*self.scale),y,font,c,nil,height)
end
function MAC_ActivityWindow:number(s,x,y,h,c)
    s=tostring(s)
    local w=h*42/64
    local advance=w*.80
    for i=1,#s do
        local n=tonumber(s:sub(i,i))
        if n and texture.digits[n] then self:tex(texture.digits[n],x+(i-1)*advance,y,w,h,c)
        else self:write(s:sub(i,i),x+(i-1)*advance,y,UIFont.Small,c,nil,h) end
    end
    return math.max(0,#s-1)*advance+w
end

-- A clipped child owns mouse input and a continuous pixel scroll offset.
-- Headers and reward controls remain outside this viewport.
MAC_ActivityTaskList=ISPanel:derive("MAC_ActivityTaskList")
for _,name in ipairs({"px","py","sz","drawBox","tex","fontZoom","write","right"}) do
    MAC_ActivityTaskList[name]=MAC_ActivityWindow[name]
end
function MAC_ActivityTaskList:new(owner)
    local o=ISPanel.new(self,owner:px(ITEMS.x),owner:contentY(ITEMS.y),owner:sz(ITEMS.w),owner:sz(ITEMS.viewH))
    o.owner=owner;o.scale=owner.scale;o.dx=0;o.dy=0;o.fontHeights=owner.fontHeights
    o.background=false;o.border=false;o.moveWithMouse=false;o.moveParent=false
    o.actions={};o.scrollOffset=0;o.scrollMax=0;o.dragging=false
    return o
end
function MAC_ActivityTaskList:stopDrag()
    self.dragging=false
    self:setCapture(false)
end
function MAC_ActivityTaskList:setActions(actions)
    self.actions=actions or {}
    self.contentHeight=math.max(0,#self.actions*(ITEMS.h+ITEMS.dy)-ITEMS.dy)
    self.scrollMax=math.max(0,self.contentHeight-ITEMS.viewH)
    self.scrollOffset=math.max(0,math.min(self.scrollOffset,self.scrollMax))
    if self.scrollMax==0 and self.dragging then self:stopDrag() end
end
function MAC_ActivityTaskList:thumbGeometry()
    local height=math.min(ITEMS.viewH,math.max(28,ITEMS.viewH*ITEMS.viewH/math.max(1,self.contentHeight)))
    local travel=ITEMS.viewH-height
    local top=self.scrollMax>0 and travel*self.scrollOffset/self.scrollMax or 0
    return top,height,travel
end
function MAC_ActivityTaskList:onMouseWheel(delta)
    if self.scrollMax<=0 then return false end
    self.scrollOffset=math.max(0,math.min(self.scrollMax,self.scrollOffset+delta*32))
    return true
end
function MAC_ActivityTaskList:onMouseDown(x,y)
    if self.scrollMax>0 and x/self.scale>=ITEMS.w-ITEMS.barW then
        local top,height,travel=self:thumbGeometry()
        local logicalY=y/self.scale
        if logicalY<top or logicalY>top+height then
            self.scrollOffset=math.max(0,math.min(self.scrollMax,(logicalY-height/2)/math.max(1,travel)*self.scrollMax))
        end
        self.dragging=true;self:setCapture(true)
    end
    return true
end
function MAC_ActivityTaskList:onMouseMove(dx,dy)
    if self.dragging then
        local _,_,travel=self:thumbGeometry()
        self.scrollOffset=math.max(0,math.min(self.scrollMax,self.scrollOffset+dy/self.scale/math.max(1,travel)*self.scrollMax))
    end
    return true
end
function MAC_ActivityTaskList:onMouseMoveOutside(dx,dy)
    if self.dragging then return self:onMouseMove(dx,dy) end
end
function MAC_ActivityTaskList:onMouseUp(x,y) self:stopDrag();return true end
function MAC_ActivityTaskList:onMouseUpOutside(x,y) self:stopDrag();return true end
function MAC_ActivityTaskList:prerender()
    ISPanel.prerender(self)
    local gutter=self.scrollMax>0 and ITEMS.barW or 0
    local rowWidth=ITEMS.w-gutter
    self:setStencilRect(0,0,self.width,self.height)
    local first=math.floor(self.scrollOffset/(ITEMS.h+ITEMS.dy))+1
    for i=first,#self.actions do
        local y=(i-1)*(ITEMS.h+ITEMS.dy)-self.scrollOffset
        if y>=ITEMS.viewH then break end
        if y+ITEMS.h>0 then
            local a=self.actions[i]
            local finished=a.done==true
            Style.quietButton(self,0,self:sz(y),self:sz(rowWidth),self:sz(ITEMS.h),false,false)
            self:tex(actionTexture[a.type] or texture.UI_List,14,y+13,31,31,C0.white)
            self:write(localized(a),70,y+18,UIFont.Medium,C0.text,242,20)
            local target=math.max(1,tonumber(a.target) or 1)
            local current=math.min(target,math.max(0,tonumber(a.current) or 0))
            self:right(tostring(current).." / "..tostring(target),420,y+19,UIFont.Small,finished and C0.gold or C0.soft,94,19)
            if finished then self:tex(texture.UI_Check,427,y+20,20,20,C0.gold) end
            self:right("+"..tostring(a.points or 0),516-gutter,y+19,UIFont.Small,C0.gold,67,19)
            self:tex(texture.UI_Star,532-gutter,y+18,22,22,C0.gold)
        end
    end
    self:clearStencilRect()
    if gutter>0 then
        local top,height=self:thumbGeometry()
        self:drawBox(ITEMS.w-11,0,7,ITEMS.viewH,C0.dark)
        self:drawBox(ITEMS.w-10,top,5,height,self.dragging and C0.gold or C0.soft)
    end
end
function MAC_ActivityWindow:hotspot(x,y,w,h,kind,key)
    local sx,sy,sw,sh
    if kind=="close" or kind=="home" then
        sx,sy,sw,sh=x,y,w,h
    else
        sx,sy,sw,sh=self:px(x),self:contentY(y),self:sz(w),self:sz(h)
    end
    local b=ISButton:new(sx,sy,sw,sh,"",self,self.onHotspot)
    b:initialise();b:setDisplayBackground(false)
    b.macKind=kind;b.macKey=key
    self:addChild(b)
    return b
end
function MAC_ActivityWindow:createChildren()
    if self.macChildrenCreated then return end
    self.macChildrenCreated=true
    ISPanel.createChildren(self)
    local metrics=self.shellMetrics
    self.closeButton=self:hotspot(self.width-metrics.CloseMargin-metrics.CloseSize,
        metrics.CloseMargin,metrics.CloseSize,metrics.CloseSize,"close")
    self.closeButton.prerender=function(button)
        if button.updateTooltip then button:updateTooltip() end
    end
    self.closeButton.render=function() end
    if self.kind=="daily" then
        self.dayButtons={};self.milestoneButtons={}
        for i=1,28 do
            local row=math.floor((i-1)/7);local col=(i-1)%7
            self.dayButtons[i]=self:hotspot(CAL.x+col*(CAL.w+CAL.dx),CAL.y+row*(CAL.h+CAL.dy),CAL.w,CAL.h,"day",i)
        end
        self.signButton=self:hotspot(417,636,158,53,"sign")
        for i=1,5 do self.milestoneButtons[i]=self:hotspot(milestoneX(self.data,i)-26,267,52,109,"milestone",i) end
        self.taskList=MAC_ActivityTaskList:new(self)
        self.taskList:initialise();self.taskList:instantiate();self.taskList:setWantMouseEvents(true)
        self:addChild(self.taskList)
        self.retryButton=self:hotspot(1035,657,150,40,"retry")
    else
        if MACE_Client then MACE_Client.attach(self) end
        self.bannerClick=self:hotspot(LOBBY.x,LOBBY.y,LOBBY.w,LOBBY.h,"banner_open")
        self.bannerLeft=self:hotspot(carouselButtonX(false),carouselButtonY(),
            CAROUSEL_BUTTON.w,CAROUSEL_BUTTON.h,"banner_prev")
        self.bannerRight=self:hotspot(carouselButtonX(true),carouselButtonY(),
            CAROUSEL_BUTTON.w,CAROUSEL_BUTTON.h,"banner_next")
        self.allButton=self:hotspot(LOBBY.footerX,LOBBY.footerY,LOBBY.footerW,LOBBY.footerH,"all_events")
        self.bannerDots={}
        self.backButton=self:hotspot(28,192,160,45,"back")
        self.backButton.prerender=function(b)
            local hovered=b.mouseOver and b:isMouseOver()
            local catalog=self.section=="catalog"
            local detail=self.section=="detail"
            local label=catalog and tx("BackToLobby","Back to Lobby")
                or detail and tx("BackToEvents","Back to Events") or tx("Back","Back")
            drawActivityNavButton(b,0,0,b.width,b.height,self.scale,hovered,label,"back")
        end
        self.backButton.render=function() end
    end
    self:refreshHotspots()
end
function MAC_ActivityWindow:refreshHotspots()
    if not self.macChildrenCreated then return end
    if self.kind=="events" then
        local lobby=self.section=="lobby"
        local catalog=self.section=="catalog"
        local detail=self.section=="detail"
        local slides=self:bannerSlides()
        -- The live banner list can change after the window opens; create a
        -- clickable indicator for each actual slide, never a decorative dummy.
        while #self.bannerDots<#slides do
            local index=#self.bannerDots+1
            self.bannerDots[index]=self:hotspot(0,0,CAROUSEL_INDICATOR.hitW,
                LOBBY.footerH,"banner_dot",index)
        end
        for index,button in ipairs(self.bannerDots) do
            local visible=lobby and #slides>1 and index<=#slides
            button:setVisible(visible)
            if visible then
                button:setX(self:px(bannerDotX(#slides,index)-CAROUSEL_INDICATOR.hitW/2))
                button:setY(self:contentY(LOBBY.footerY))
            end
        end
        if self.eventsView then
            if not detail then self.eventsView:stopDrag() end
            self.eventsView:setVisible(detail)
        end
        if self.catalogView then
            if not catalog and self.catalogView.stopDrag then self.catalogView:stopDrag() end
            self.catalogView:setVisible(catalog)
        end
        self.bannerClick:setVisible(lobby and #slides>0)
        self.bannerLeft:setVisible(lobby and #slides>1)
        self.bannerRight:setVisible(lobby and #slides>1)
        self.allButton:setVisible(lobby)
        self.backButton:setVisible(not lobby)
        -- Catalog and detail now use the identical 62px second-level
        -- navigation row. The button has matching geometry and hitbox.
        if catalog or detail then
            self.backButton:setX(self:px(28))
            self.backButton:setY(self:sz(Style.CATALOG_OVERLAY_TOP+9))
            self.backButton:setWidth(self:sz(188))
            self.backButton:setHeight(self:sz(45))
        else
            self.backButton:setX(self:px(28))
            self.backButton:setY(self:contentY(192))
            self.backButton:setWidth(self:sz(160))
            self.backButton:setHeight(self:sz(45))
        end
        return
    end
    local d=self.data
    local home=self.section=="home"
    if self.eventsView then
        if home then self.eventsView:stopDrag() end
        self.eventsView:setVisible(not home)
    end
    for i,b in ipairs(self.milestoneButtons) do
        b:setVisible(home)
        b:setX(self:px(milestoneX(d,i)-26))
        local m=d and d.milestones and d.milestones[i]
        b.tooltip=m and rewardParts(m) or nil
    end
    for i,b in ipairs(self.dayButtons) do
        b:setVisible(home)
        local r=d and d.signRewards and d.signRewards[i]
        b.tooltip=r and rewardParts(r) or nil
    end
    self.taskList:setActions(d and not d.error and d.actions or {})
    self.taskList:setVisible(home and #self.taskList.actions>0)
    self.retryButton:setVisible(home and (not d or d.error~=nil))
    self.signButton:setVisible(home)
    self.currentDay=signPreviewDay(d)
    local reward=d and d.signRewards and d.signRewards[self.currentDay]
    self.signButton.tooltip=reward and rewardParts(reward) or nil
    self.signEntries=rewardEntries(reward)
    for _,entry in ipairs(self.signEntries) do
        entry.text=rewardParts(entry);entry.icon=previewTexture(entry)
    end
end
function MAC_ActivityWindow:bannerSlides()
    local source=MACE_Client and MACE_Client.view and MACE_Client.view.banners()
    return source and source.slides or {}
end
function MAC_ActivityWindow:bannerInterval()
    local source=MACE_Client and MACE_Client.view and MACE_Client.view.banners()
    return source and source.intervalMs or 7000
end
function MAC_ActivityWindow:bannerStep(offset)
    local slides=self:bannerSlides()
    if #slides==0 then self.bannerIndex=1;return end
    self.bannerIndex=(self.bannerIndex-1+offset)%#slides+1
    self.bannerAt=clockMs()
end
function MAC_ActivityWindow:selectSection(section,id)
    if self.kind~="events" or (section~="lobby" and section~="catalog" and section~="detail") then return end
    if section=="detail" then
        self.detailReturn=self.section=="catalog" and "catalog" or "lobby"
        self.pendingEventId=id
        if self.eventsView then
            self.eventsView.selected=id
            self.eventsView.document.offset=0
            self.eventsView:rebuild()
        end
    elseif section=="catalog" then
        if self.catalogView and self.catalogView.rebuild then self.catalogView:rebuild() end
    elseif section=="lobby" then
        self.bannerAt=clockMs()
    end
    self.section=section
    self:refreshHotspots()
    if section~="lobby" and MACE_Client then MACE_Client.request(true) end
end
function MAC_ActivityWindow:goBack()
    if self.section=="detail" then
        self:selectSection(self.detailReturn=="catalog" and "catalog" or "lobby")
    elseif self.section=="catalog" then self:selectSection("lobby") end
end
function MAC_ActivityWindow:onHotspot(button)
    local kind,key=button.macKind,button.macKey
    if kind=="close" then self:close();return end
    if self.kind=="events" then
        if kind=="back" then self:goBack();return end
        if kind=="all_events" then self:selectSection("catalog");return end
        if kind=="banner_prev" then self:bannerStep(-1);return end
        if kind=="banner_next" then self:bannerStep(1);return end
        if kind=="banner_dot" then
            local slides=self:bannerSlides()
            if key and key>=1 and key<=#slides then
                self.bannerIndex=key;self.bannerAt=clockMs()
            end
            return
        end
        if kind=="banner_open" then
            local slides=self:bannerSlides()
            local selected=slides[self.bannerIndex]
            if selected then self:selectSection("detail",selected.eventId) end
            return
        end
        return
    end
    if kind=="day" then return end -- Hover previews only; never select a calendar day.
    if kind=="retry" then
        if not self.data or self.data.error then
            self.lastRequestAt=clockMs();lastRefresh=self.lastRequestAt
            send("get",{})
        end
        return
    end
    if kind=="sign" then
        local d=self.data;local count=tonumber(d and d.days) or 0
        if isReady(d,count,signPreviewDay(d)) then
            send("claim",{kind="sign"});self.feedback=tx("Processing","Processing...")
        end
        return
    end
    if kind=="milestone" then
        local d=self.data;local m=d and d.milestones and d.milestones[key]
        if not m then return end
        if not d.error and d.enabled and d.activityEnabled and (tonumber(d.activity) or 0)>=m.points
          and not (d.milestoneClaims or {})[tostring(m.points)] then
            send("claim",{kind="activity",points=m.points});self.feedback=tx("Processing","Processing...")
        end
    end
end
function MAC_ActivityWindow:close()
    if self.eventsView then self.eventsView:stopDrag() end
    if self.catalogView and self.catalogView.stopDrag then self.catalogView:stopDrag() end
    if self.taskList then self.taskList:stopDrag() end
    self:setVisible(false);self:removeFromUIManager()
    if self.kind=="daily" then C.dailyWindow=nil else C.window=nil end
end
-- The classic columns remain intact, but now share task-style landscape, textured
-- frame corners, title hierarchy, dividers and warm-gold control surfaces.
function MAC_ActivityWindow:journalFrame(x,y,w,h,art)
    local px,py,pw,ph=self:px(x),self:contentY(y),self:sz(w),self:sz(h)
    self:drawRect(px,py,pw,ph,1,.102,.098,.092)
    -- Classic event/home panels deliberately have no enlarged illustration;
    -- matte body matches the quiet task list pane, without background glyphs.
    Style.frame(self,px,py,pw,ph,self.scale)
end
function MAC_ActivityWindow:journalHeading(text,x,y,width)
    local px,py=self:px(x),self:py(y)
    Style.text(self,text,px,py,UIFont.Large,Style.colors.Action,25*self.scale,true)
    Theme.DrawTexture(self,"Mainline_TitleBrush",px,py+self:sz(30),self:sz(math.min(245,width)),self:sz(14),.84)
end
function MAC_ActivityWindow:drawHeader()
    Style.shell(self,self.kind=="daily" and tx("ScheduleTitle","Winter Home Schedule")
        or tx("FullTitle","Activity Center"),getText("IGUI_MewrenJournal_Byline"))
    if self.section=="home" then
        self:journalFrame(LEFT.x,LEFT.y,LEFT.w,LEFT.h)
        self:journalFrame(RIGHT.x,RIGHT.y,RIGHT.w,RIGHT.h)
    end
end
function MAC_ActivityWindow:drawEvents()
    -- The existing journal owns its scrolling and mechanics.
end
function MAC_ActivityWindow:drawLobby()
    local slides=self:bannerSlides()
    if self.bannerIndex>#slides then self.bannerIndex=1 end
    local slide=slides[self.bannerIndex]
    local source=MACE_Client and MACE_Client.view
    local row=nil
    if slide and source then
        for _,entry in ipairs(source.catalog() or {}) do
            if entry.id==slide.eventId then row=entry;break end
        end
    end
    -- This page alone has a black underlying canvas, matching the lower edge
    -- of its header blend. Paint within the outer metal frame, preserving that
    -- shared window rim and without changing catalog/detail backgrounds.
    local inset=self:sz(5)
    local top=self.shellMetrics.HeaderBottom
    self:drawRect(inset,top,self.width-inset*2,self.height-top-inset,1,.012,.012,.012)
    local x,y,w,h=LOBBY.x,LOBBY.y,LOBBY.w,LOBBY.h
    local sx,sy,sw,sh=self:px(x),self:py(y),self:sz(w),self:sz(h)
    -- No second body panel or arbitrary default scene. A missing/download-pending
    -- poster stays solid black, and every real poster is aspect-cover cropped.
    self:drawRect(sx,sy,sw,sh,1,.012,.012,.012)
    local img=slide and slide.image and NoticeImages.texture("activity",slide.image)
    if img then Style.cover(self,img,sx,sy,sw,sh,1) end
    if img and slide and not slide.artOnly then
        -- Legacy slides keep their text overlays. artOnly slides include
        -- authored text in the image and use the entire poster as a button.
        Style.fade(self,sx,sy,self:sz(665),sh,
            {r=.016,g=.016,b=.021},.89,.0,true)
        Style.fade(self,sx,sy+self:sz(h-98),sw,self:sz(98),
            {r=.014,g=.013,b=.014},.0,.42,false)
        local title=row and source.label(row.title) or tx("LobbyTitle","Winter Home Activities")
        local when=row and source.time(row) or ""
        if type(when)~="string" then when="" end
        local category=row and source.label(row.categoryLabel) or ""
        if category~="" then
            self:drawBox(x+92,y+52,122,30,color(.47,.20,.15,.94))
            self:center(category,x+153,y+59,UIFont.Small,C0.white,118,18)
        end
        self:write(title,x+94,y+112,UIFont.Large,C0.white,540,46)
        self:write(when:gsub("\n.*",""),x+94,y+197,UIFont.Small,C0.white,530,19)
        local detailX,detailY,detailW,detailH=x+94,y+290,252,55
        local px,py=self:px(detailX),self:py(detailY)
        Style.quietButton(self,px,py,self:sz(detailW),self:sz(detailH),
            self.bannerClick and self.bannerClick.mouseOver,false)
        self:drawRectBorder(px,py,self:sz(detailW),self:sz(detailH),.84,.85,.67,.36)
        self:center(tx("ViewEvent","View Activity").."  >>",detailX+detailW/2,detailY+15,
            UIFont.Medium,C0.gold,238,22)
    elseif not img then
        self:center(tx("BannersEmpty","No activity banners"),x+w/2,y+h/2-13,
            UIFont.Medium,C0.soft,620,26)
    end
    if #slides>1 then
        -- The arrows use the same quiet button skin/hover as "All Activities".
        -- Painter and hitboxes share one symmetric set of design coordinates.
        local navY=carouselButtonY()
        local navW,navH=self:sz(CAROUSEL_BUTTON.w),self:sz(CAROUSEL_BUTTON.h)
        local left=self.bannerLeft
        local right=self.bannerRight
        drawCarouselArrow(self,self:px(carouselButtonX(false)),self:py(navY),
            navW,navH,self.scale,left and left.mouseOver and left:isMouseOver(),
            left and left.pressed,false)
        drawCarouselArrow(self,self:px(carouselButtonX(true)),self:py(navY),
            navW,navH,self.scale,right and right.mouseOver and right:isMouseOver(),
            right and right.pressed,true)
        -- Position indicator: compact matching button plate, aligned to the
        -- bottom-right action's vertical baseline and centered on the poster.
        local ix,iy,iw,ih=bannerIndicatorRect(#slides)
        local anyHover=false
        for i=1,#slides do
            local dot=self.bannerDots[i]
            if dot and dot.mouseOver and dot:isMouseOver() then anyHover=true;break end
        end
        drawActivityButtonSurface(self,self:px(ix),self:py(iy),
            self:sz(iw),self:sz(ih),anyHover,false)
        local barH=self:sz(CAROUSEL_INDICATOR.barH)
        local barY=self:py(iy)+math.floor((self:sz(ih)-barH)/2+.5)
        for i=1,#slides do
            local active=i==self.bannerIndex
            local dot=self.bannerDots[i]
            local hovered=dot and dot.mouseOver and dot:isMouseOver()
            local length=self:sz(active and 22 or 12)
            local center=self:px(bannerDotX(#slides,i))
            drawIndicatorBar(self,math.floor(center-length/2+.5),barY,
                length,barH,active,hovered)
        end
    end
    -- Dedicated slim nine-slice poster rim: subtle patina and fine rounded corners.
    -- Unlike the heavy journal frame, this uses a 1-2 pixel metallic stroke
    -- and a transparent center. The real poster still fills the whole viewport.
    -- Paint over the poster last. Corner tiles contain antialiased opaque
    -- cutouts, hiding artwork beyond their round outline. The center stays
    -- fully transparent and no fallback/default image is introduced.
    Style.skin(self,"PosterFrame",sx,sy,sw,sh,self:sz(25),1)
    -- The existing action button stays at its original coordinates and is
    -- painted over the extended poster, not in a separate black footer strip.
    local fx,fy,fw,fh=LOBBY.footerX,LOBBY.footerY,LOBBY.footerW,LOBBY.footerH
    local hovered=self.allButton and self.allButton.mouseOver and self.allButton:isMouseOver()
    local bx,by,bw,bh=self:px(fx),self:py(fy),self:sz(fw),self:sz(fh)
    -- The same complete painter is called by the catalog/detail return buttons.
    drawActivityNavButton(self,bx,by,bw,bh,self.scale,hovered,
        tx("AllEvents","All Activities"),"menu")
end
function MAC_ActivityWindow:drawCalendar(d)
    self:tex(texture.UI_Calendar,44,203,29,29,Style.colors.Action)
    self:journalHeading(tx("SignCalendar","Daily Sign-in"),96,201,250)
    local count=tonumber(d and d.days) or 0
    self.currentDay=signPreviewDay(d)
    local heading
    if not d then heading=tx("Loading","Syncing with server...")
    elseif d.error then heading=tx("ServerError","Server unavailable")
    else heading=tx("MonthSign","Monthly Sign-Ins").."  "..tostring(count).." / 28" end
    self:right(heading,590,210,UIFont.Small,d and d.error and C0.yellow or C0.soft,265,18)
    Style.rule(self,self:px(39),self:py(250),self:sz(551),.74)
    for day=1,28 do
        local row=math.floor((day-1)/7);local col=(day-1)%7
        local x=CAL.x+col*(CAL.w+CAL.dx);local y=CAL.y+row*(CAL.h+CAL.dy)
        local got=day<=count;local ready=isReady(d,count,day)
        local selected=self.currentDay==day;local special=day%7==0
        local btn=self.dayButtons and self.dayButtons[day]
        local hovered=btn and btn.mouseOver and btn:isMouseOver()
        local px,py,pw,ph=self:px(x),self:py(y),self:sz(CAL.w),self:sz(CAL.h)
        if selected then Style.button(self,px,py,pw,ph,hovered,false,false,true)
        else Style.quietButton(self,px,py,pw,ph,hovered,false) end
        if special and not selected then
            self:drawBox(x+7,y+2,CAL.w-14,2,color(C0.gold.r,C0.gold.g,C0.gold.b,.68))
        end
        self:number(string.format("%02d",day),x+9,y+9,20,(selected or special) and C0.gold or C0.soft)
        local img=got and texture.UI_Check or (special or ready) and texture.UI_Gift or texture.UI_Lock
        local tint=got and C0.gold or (special or ready) and C0.gold or C0.dim
        self:tex(img,x+23,y+36,25,25,tint)
    end
    local selected=math.max(1,math.min(28,self.currentDay))
    local reward=d and d.signRewards and d.signRewards[selected]
    Style.quietButton(self,self:px(39),self:py(602),self:sz(551),self:sz(113),false,false)
    local entries=self.signEntries or {}
    if #entries==1 then
        self:tex(entries[1].icon,57,623,77,77,entries[1].currency and rewardColor(entries[1]) or nil)
        self:write(entries[1].text,156,648,UIFont.Medium,rewardColor(entries[1]),245,22)
    elseif #entries>1 then
        -- Up to three compact rows; full contents remain in the day's tooltip.
        local visible=math.min(3,#entries)
        local height=visible==2 and 44 or 32
        local top=602+(113-visible*height)/2
        for i=1,visible do
            local y=top+(i-1)*height
            self:tex(entries[i].icon,57,y+2,height-4,height-4,entries[i].currency and rewardColor(entries[i]) or nil)
            self:write(entries[i].text,108,y+(height-20)/2,UIFont.Small,rewardColor(entries[i]),293,20)
        end
        if #entries>3 then self:write(tx("Ellipsis","..."),387,695,UIFont.Small,C0.soft,18,16) end
    else
        self:tex(texture.UI_Gift,57,623,77,77,C0.dim)
        self:write(d and d.error and tx("ServerError","Server unavailable") or tx("Loading","Syncing with server..."),156,647,UIFont.Small,C0.soft,245,20)
    end
    local ready=isReady(d,count,selected)
    local state=selected<=count and tx("Claimed","Claimed") or ready and tx("ClaimSign","Claim Sign-In") or tx("NotAvailable","Locked")
    local hovered=ready and self.signButton.mouseOver and self.signButton:isMouseOver()
    Style.button(self,self:px(417),self:py(636),self:sz(158),self:sz(53),hovered,false,not ready,false)
    self:center(state,496,651,UIFont.Medium,ready and Style.colors.Black or C0.soft,147,22)
    if ready then Theme.DrawNotificationDot(self,self:px(562),self:py(640),self:sz(10)) end
end
function MAC_ActivityWindow:drawActivity(d)
    self:tex(texture.UI_Star,650,203,29,29,Style.colors.Action)
    self:journalHeading(tx("DailyActivity","Daily Activity"),698,201,260)
    local activity=tonumber(d and d.activity) or 0
    local goal=tonumber(d and d.activityTarget) or 100
    local digits=tostring(math.floor(activity));local glyphH=57;local glyphW=glyphH*42/64
    self:number(digits,1110-(math.max(0,#digits-1)*glyphW*.80+glyphW),192,glyphH,C0.gold)
    self:write("/ "..tostring(goal),1121,215,UIFont.Medium,C0.soft,84,27)
    Style.rule(self,self:px(644),self:py(253),self:sz(561),.74)
    local ratio=math.max(0,math.min(1,activity/math.max(1,goal)))
    self:drawBox(PR.x,PR.y-3,PR.w,8,Theme.Colors.Panel)
    if ratio>0 then
        self:tex(texture.Surface_RailGlow,PR.x,PR.y-20,PR.w*ratio,40)
        self:drawBox(PR.x,PR.y-3,PR.w*ratio,8,C0.gold)
        self:drawBox(PR.x,PR.y-2,PR.w*ratio,1,color(C0.gold.r,C0.gold.g,C0.gold.b,.8))
    end
    local milestones=d and d.milestones or {}
    for index=1,5 do
        local m=milestones[index]
        local points=m and tonumber(m.points) or index*goal/5
        local cx=milestoneX(d,index)
        local got=m and d.milestoneClaims and d.milestoneClaims[tostring(m.points)]
        local reached=m and not d.error and d.enabled and d.activityEnabled and activity>=points
        local bright=got or reached
        local activeBtn=self.milestoneButtons and self.milestoneButtons[index]
        local hovered=activeBtn and activeBtn.mouseOver and activeBtn:isMouseOver()
        local gx,gy=self:px(cx-22),self:py(268)
        Style.quietButton(self,gx,gy,self:sz(44),self:sz(44),hovered,false)
        self:tex(texture.UI_Gift,cx-13,277,26,26,bright and C0.gold or C0.dim)
        if reached and not got then
            Theme.DrawNotificationDot(self,self:px(cx+13),self:py(269),self:sz(10))
        end
        self:drawBox(cx-1,310,2,12,bright and C0.yellow or C0.line)
        Theme.DrawTexture(self,got and "Journal_Done" or (reached and "Journal_Current" or "Journal_Idle"),
            self:px(cx-12),self:py(PR.y-12),self:sz(24),self:sz(24),1)
        self:center(tostring(points),cx,353,UIFont.Medium,bright and C0.white or C0.soft,68,21)
    end
    Style.rule(self,self:px(644),self:py(402),self:sz(561),.74)
end
function MAC_ActivityWindow:drawTasks(d)
    self:tex(texture.UI_List,649,421,26,26,Style.colors.Action)
    self:journalHeading(tx("Actions","Daily Actions"),693,416,260)
    self:right(tx("ProgressLabel","Progress"),1075,427,UIFont.Small,C0.soft,114,17)
    local gutter=self.taskList and self.taskList.scrollMax>0 and ITEMS.barW or 0
    self:right(tx("ActivityLabel","Activity"),1198-gutter,427,UIFont.Small,C0.soft,108,17)
    local actions=d and d.actions or {}
    if #actions==0 or (d and d.error) then
        local msg
        if d and d.error then msg=tx("ServerError","Server unavailable")
        elseif not d then
            local wait=clockMs()-self.openAt
            msg=wait>=STALE_AFTER and tx("SyncMissing","No server reply. Check whether the server mod is enabled.") or tx("Loading","Syncing with server...")
        else msg=tx("NoActions","No actions available today") end
        self:center(msg,924,544,UIFont.Medium,C0.soft,535,22)
        if not d or d.error then
            Style.quietButton(self,self:px(1035),self:py(657),self:sz(150),self:sz(40),
                self.retryButton and self.retryButton.mouseOver,false)
            self:center(tx("Retry","Sync again"),1110,667,UIFont.Small,C0.gold,135,18)
        end
        return
    end
end
function MAC_ActivityWindow:prerender()
    ISPanel.prerender(self)
    self.macBodyDrawing=false
    self:drawHeader()
    self.macBodyDrawing=true
    if self.section=="home" then
        self:drawCalendar(self.data);self:drawActivity(self.data);self:drawTasks(self.data)
        self:write(tx("Footer","Activity resets daily; sign-in resets monthly / Beijing time"),28,730,UIFont.Small,C0.dim,853,14)
        if self.feedback~="" then self:right(self.feedback,1210,730,UIFont.Small,C0.gold,315,14) end
    elseif self.section=="lobby" then
        self:drawLobby()
    else
        -- Catalog and detail are native child pages; back is a child control.
        self:drawEvents()
    end
    self.macBodyDrawing=false
end

function MAC_ActivityWindow:setFeedback(message) self.feedback=message or "" end


-- Local display state. It never changes a claim rule; it only remembers which
-- calendar plate or milestone the player is reading.
C.selectedDay=nil
C.selectedMilestone=nil
function C.signDay()
    local day=tonumber(C.selectedDay) or signPreviewDay(C.data)
    return math.max(1,math.min(28,math.floor(day)))
end
function C.signReady(d,day)
    d=d or C.data
    local count=math.max(0,math.min(28,tonumber(d and d.days) or 0))
    return isReady(d,count,day or C.signDay()) and true or false
end
function C.milestoneClaimed(points)
    local claims=C.data and C.data.milestoneClaims or {}
    return claims[tostring(points)]==true
end
function C.milestoneReady(d,row)
    d=d or C.data
    if not d or d.error or not d.enabled or not d.activityEnabled or not row then return false end
    local points=tonumber(row.points) or 0
    return (tonumber(d.activity) or 0)>=points and not C.milestoneClaimed(points)
end
function C.setFeedback(message)
    if C.dailyWindow then C.dailyWindow:setFeedback(message) end
end
function C.claimSign()
    local d=C.data
    if not d then return end
    if isReady(d,tonumber(d.days) or 0,signPreviewDay(d)) then
        send("claim",{kind="sign"});C.setFeedback(tx("Processing","Processing..."))
    end
end
function C.claimMilestone(points)
    local d=C.data
    if not d or not points then return end
    local row
    for _,item in ipairs(d.milestones or {}) do
        if tonumber(item.points)==tonumber(points) then row=item end
    end
    if C.milestoneReady(d,row) then
        send("claim",{kind="activity",points=row.points});C.setFeedback(tx("Processing","Processing..."))
    end
end
function C.request()
    local now=clockMs()
    if now>=lastRequestAt and now-lastRequestAt<500 then return end
    lastRequestAt=now
    send("get",{})
end
function C.retry()
    if C.data and not C.data.error then return end
    lastRefresh=clockMs();lastRequestAt=lastRefresh;send("get",{})
end
-- The window says "syncing" first and only warns after a real timeout.
function C.loadingText()
    local openedAt=tonumber(C.openedAt) or 0
    if clockMs()-openedAt>=STALE_AFTER then return tx("SyncMissing","No server reply. Check whether the server mod is enabled.") end
    return tx("Loading","Syncing with server...")
end

-- Schedule and Event Lobby share the approved chrome but keep distinct entry state.
function C.open()
    if C.window and C.window:getIsVisible() then C.window:close();return end
    resetDisplayCache()
    local win=MAC_ActivityWindow:new("events")
    win:initialise();win:instantiate();win:createChildren();win:addToUIManager()
    C.window=win
    if MACE_Client then MACE_Client.request(true) end
end
function C.isOpen() return C.window~=nil and C.window.getIsVisible and C.window:getIsVisible() end
function C.openDaily()
    if C.dailyWindow and C.dailyWindow:getIsVisible() then C.dailyWindow:close();return end
    resetDisplayCache()
    C.openedAt=clockMs()
    local win=MAC_ActivityWindow:new("daily")
    win:initialise();win:instantiate();win:createChildren();win:addToUIManager()
    C.dailyWindow=win;lastRefresh=clockMs();C.request()
end
function C.isDailyOpen()
    return C.dailyWindow~=nil and C.dailyWindow.getIsVisible and C.dailyWindow:getIsVisible()
end
function C.hasClaimableRewards() return C.pendingRewards==true end
function C.hasNotifications()
    return (MACE_Client and MACE_Client.hasUnreadEvents()) or false
end
local function updateAttention(args)
    -- Keep the last known notification during a failed sync or claim request.
    -- Opening the window is not an acknowledgement of any reward.
    if args.error or type(args.hasClaimable)~="boolean" then return end
    C.pendingRewards=args.hasClaimable
    lastAttentionRefresh=clockMs()
end
local function receiveServerCommand(module,command,args)
    if module~=MODULE then return end
    if command=="status" then
        if type(args)~="table" then return end
        resetDisplayCache()
        local previousDay=C.data and C.data.dayKey
        C.data=args
        if previousDay and args.dayKey and previousDay~=args.dayKey then
            C.selectedDay=nil;C.selectedMilestone=nil
        end
        updateAttention(args)
        local win=C.dailyWindow
        if win then
            win.data=args
            win:refreshHotspots()
            if args.error then
                local reason=({steam_pending=tx("SteamPending","Checking Steam identity..."),
                    steam_bridge_missing=tx("SteamBridgeMissing","Steam identity service is unavailable")})[args.error]
                win:setFeedback(reason or (tx("ServerError","Server unavailable").." ("..tostring(args.error)..")"))
            end
        end
    elseif command=="attention" then
        if type(args)=="table" then updateAttention(args) end
    elseif command=="result" then
        local messages={claimed=tx("ClaimSuccess","Reward claimed"),already_claimed=tx("Claimed","Claimed"),
            not_reached=tx("NotReached","Activity target not reached"),market_unavailable=tx("MarketMissing","Market account unavailable"),
            wallet_full=tx("WalletFull","Wallet balance full"),inventory_error=tx("InventoryError","Inventory reward failed"),
            mew_wallet_full=tx("MewWalletFull","Mew Coin wallet balance full"),
            review_required=tx("Review","Reward needs admin review; do not retry"),
            journal_unavailable=tx("JournalUnavailable","Reward record unavailable; please contact an admin"),
            server_error=tx("ServerError","Server unavailable"),
            steam_pending=tx("SteamPending","Checking Steam identity..."),
            steam_bridge_missing=tx("SteamBridgeMissing","Steam identity service is unavailable")}
        C.setFeedback(messages[args and args.code] or tostring(args and args.code or ""))
    end
end
Transport.registerClient("MewrenActivityCenter",receiveServerCommand)
Events.OnServerCommand.Add(receiveServerCommand)
Events.OnTick.Add(function()
    local now=clockMs()
    if now<=0 then return end
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if not player or (player.isDead and player:isDead()) then return end
    if not C.isDailyOpen() then
        if not lastAttentionRefresh then
            lastAttentionRefresh=now
            send("getAttention",{})
        end
    else
        local daily=C.dailyWindow
        local interval=daily.data and not daily.data.error and 15000 or SYNC_INTERVAL
        if now-lastRefresh>=interval or now<lastRefresh then
            lastRefresh=now;C.request()
        end
    end
    local win=C.window
    if win and win:getIsVisible() and win.section=="lobby" then
        local count=#win:bannerSlides()
        local bVer=MACE_Client and MACE_Client.view and MACE_Client.view.bannersVersion and MACE_Client.view.bannersVersion() or count
        if win._bannerSyncVersion~=bVer or win._bannerSyncCount~=count then
            win._bannerSyncVersion=bVer;win._bannerSyncCount=count
            win:refreshHotspots()
        end
        if count>1 and (now<win.bannerAt or now-win.bannerAt>=win:bannerInterval()) then
            win:bannerStep(1)
        elseif count<=1 then
            win.bannerAt=now
        end
    end
end)
local function resetSession()
    if C.window then C.window:close() end
    if C.dailyWindow then C.dailyWindow:close() end
    if C.tasksWindow then C.tasksWindow:close() end
    C.data=nil;C.pendingRewards=false;lastAttentionRefresh=nil;lastRefresh=0;lastRequestAt=0
    C.selectedDay=nil;C.selectedMilestone=nil
end
if Events.OnGameStart then Events.OnGameStart.Add(function() lastAttentionRefresh=nil end) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index)
    if index==0 then resetSession() end
end) end
if Events.OnDisconnect then Events.OnDisconnect.Add(resetSession) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(resetSession) end

require "MewrenActivity/Events/MACE_Client"
