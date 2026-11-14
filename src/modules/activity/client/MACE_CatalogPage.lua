-- Activity catalog: full-width second level. No category tabs or
-- duplicate activity definitions. All cards come from the server catalog.
require "ISUI/ISPanel"
require "MewrenActivity/Events/MACE_Client"
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Theme=require "MewrenActivity/MAC_UITheme"
local Images=require "MewrenNotice/MNC_Client"
local V=MACE_Client.view
MACE_CatalogPage=ISPanel:derive("MACE_CatalogPage")
local Page=MACE_CatalogPage
local C=Style.colors
local function tx(key,fallback)
    local name="IGUI_MewrenActivity_"..key
    local value=getText(name)
    return value==name and fallback or value
end
local function phase(row)
    local data=V.data()
    local now=data and data.now
    if type(now)=="number" then
        if type(row.startAt)=="number" and now<row.startAt then return "upcoming" end
        if type(row.endAt)=="number" and now>=row.endAt then return "ended" end
    end
    local code=V.code(row)
    if code=="not_started" then return "upcoming" end
    if code=="ended" or code=="disabled" then return "ended" end
    return "active"
end
local function category(row)
    local keys={campaign="CatalogCampaign",effect="CatalogEffect",note="CatalogNotice",activity="CatalogActivity"}
    return tx(keys[row.kind] or "CatalogActivity","Activity")
end
local function thumb(row)
    local banners=V.banners() or {}
    for _,item in ipairs(banners.slides or {}) do
        if item.eventId==row.id then return item.image end
    end
    return nil
end
function Page:new(owner)
    local o=ISPanel.new(self,owner:px(16),owner:contentY(181),owner:sz(1208),owner:sz(559))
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
    self.maxScroll=math.max(0,count*106-426)
    self.scroll=math.max(0,math.min(self.scroll or 0,self.maxScroll))
end
function Page:onMouseWheel(delta)
    self:rebuild()
    self.scroll=math.max(0,math.min(self.maxScroll,self.scroll+delta*58))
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
    local logicalX,logicalY=x/self.unit,y/self.unit
    if logicalX<22 or logicalX>1188 or logicalY<106 or logicalY>538 then return true end
    for _,hit in ipairs(self.hits or {}) do
        if logicalY>=hit.y and logicalY<hit.y+hit.h then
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
        self:drawRect(px(x),px(y),px(w),px(h),a,r,g,b)
    end
    local function word(s,x,y,font,col,size,width)
        s=tostring(s or "")
        if width then s=Style.fit(s,font,size*u,px(width)) end
        Style.text(self,s,px(x),px(y),font,col,size*u,true)
    end
    local rows=self:rows()
    rect(0,0,1208,559,.99,.070,.068,.066)
    local head=Theme.Texture("Journal_Header_Activity") or Theme.Texture("Journal_Header")
    if head then Style.cover(self,head,0,0,px(1208),px(100),.88) end
    Style.fade(self,0,0,px(690),px(100),{r=.048,g=.045,b=.045},.90,.08,true)
    word(tx("AllEvents","All Activities"),214,22,UIFont.Large,C.Action,31,660)
    word(tx("CatalogCount","Activities").." "..tostring(#rows),
        1020,34,UIFont.Small,C.TextMuted,15,160)
    Style.rule(self,px(26),px(100),px(1150),.75)
    self.maxScroll=math.max(0,#rows*106-426)
    self.scroll=math.max(0,math.min(self.scroll or 0,self.maxScroll))
    self.hits={}
    if #rows==0 then
        word(tx("CatalogEmpty","No activities available"),390,260,
            UIFont.Medium,C.TextMuted,22,530)
    end
    -- Every row is clipped to the viewport. Image clipping is additionally
    -- limited to its thumbnail, so a center-cropped photo cannot bleed into
    -- the title or neighboring cards.
    local function clipped(x,y,w,h,action)
        local left=math.max(x,20);local top=math.max(y,107)
        local right=math.min(x+w,1187);local bottom=math.min(y+h,538)
        if right<=left or bottom<=top then return end
        self:setStencilRect(px(left),px(top),px(right-left),px(bottom-top))
        action()
        self:clearStencilRect()
    end
    for i,row in ipairs(rows) do
        local y=111+(i-1)*106-self.scroll
        if y+97>=107 and y<=538 then
            self.hits[#self.hits+1]={id=row.id,y=y,h=97}
            clipped(26,y,1150,97,function()
                Style.quietButton(self,px(26),px(y),px(1150),px(97),false,false)
                rect(38,y+7,236,83,1,.13,.12,.12)
            end)
            local imageName=thumb(row)
            local img=imageName and Images.imageTexture(imageName)
            if not img then
                img=Theme.Texture("Journal_Scene_Activity") or Theme.Texture("Mainline_Scene")
            end
            if img then
                clipped(38,y+7,236,83,function()
                    Style.cover(self,img,px(38),px(y+7),px(236),px(83),.96,false)
                end)
            end
            clipped(26,y,1150,97,function()
                rect(38,y+66,236,24,.80,.045,.042,.040)
                word(category(row),48,y+69,UIFont.Small,C.Action,14,214)
                word(V.label(row.title),301,y+13,UIFont.Medium,C.Text,24,628)
                local timeText=V.time(row)
                if type(timeText)~="string" then timeText="" end
                word(timeText:gsub("\n.*",""),302,y+58,UIFont.Small,C.TextMuted,16,650)
                local state=phase(row)
                local tone=state=="active" and C.Success
                    or (state=="upcoming" and {r=.66,g=.80,b=.95,a=1} or C.TextWeak)
                if state=="active" then
                    rect(1003,y+31,125,38,.82,.105,.24,.15)
                elseif state=="upcoming" then
                    rect(1003,y+31,125,38,.85,.12,.20,.26)
                else
                    rect(1003,y+31,125,38,.86,.13,.13,.13)
                end
                word(V.status(V.code(row),V.effect(row.id) or row),1013,y+39,
                    UIFont.Small,tone,17,108)
                word(">",1145,y+31,UIFont.Large,C.Action,30,20)
                if V.unread(row) then
                    Theme.DrawNotificationDot(self,px(1130),px(y+11),px(10))
                end
            end)
        end
    end
    if self.maxScroll>0 then
        local height=math.max(32,425*425/(425+self.maxScroll))
        local y=108+self.scroll/self.maxScroll*(425-height)
        rect(1183,108,4,425,.71,.12,.11,.10)
        rect(1183,y,4,height,.95,.78,.66,.43)
    end
    Style.frame(self,0,0,px(1208),px(559),u)
end
return Page
