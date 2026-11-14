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
    self.maxScroll=math.max(0,count*112-460)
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
    if logicalX<22 or logicalX>1188 or logicalY<75 or logicalY>535 then return true end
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
    local px=function(v) return self:px(v) end
    local function rect(x,y,w,h,a,r,g,b)
        self:drawRect(px(x),px(y),px(w),px(h),a,r,g,b)
    end
    local function word(s,x,y,font,col,scale,width)
        s=tostring(s or "")
        if width then s=Style.fit(s,font,scale*u,px(width)) end
        Style.text(self,s,px(x),px(y),font,col,scale*u,true)
    end
    rect(0,0,1208,559,.97,.077,.073,.071)
    Style.frame(self,0,0,px(1208),px(559),u)
    word(tx("AllEvents","All Activities"),210,17,UIFont.Large,C.Action,31,520)
    local rows=self:rows()
    word(tx("CatalogCount","Total").." "..tostring(#rows),1020,30,UIFont.Small,C.TextMuted,16,165)
    Style.rule(self,px(26),px(65),px(1150),.70)
    self.maxScroll=math.max(0,#rows*112-460)
    self.scroll=math.max(0,math.min(self.scroll,self.maxScroll))
    self.hits={}
    if #rows==0 then word(tx("CatalogEmpty","No activities available"),394,263,UIFont.Medium,C.TextMuted,22,540) end
    self:setStencilRect(px(19),px(77),px(1168),px(462))
    for i,row in ipairs(rows) do
        local y=80+(i-1)*112-self.scroll
        if y+103>=75 and y<=541 then
            self.hits[#self.hits+1]={id=row.id,y=y,h=102}
            Style.quietButton(self,px(26),px(y),px(1150),px(103),false,false)
            rect(36,y+9,229,84,1,.15,.15,.15)
            local imageName=thumb(row)
            local img=imageName and Images.imageTexture(imageName)
            if img then
                self:drawTextureScaled(img,px(36),px(y+9),px(229),px(84),1,1,1,1)
            else
                Theme.DrawTexture(self,"Mainline_Scene",px(36),px(y+9),px(229),px(84),.82)
            end
            rect(36,y+72,229,21,.78,.045,.043,.041)
            word(category(row),45,y+73,UIFont.Small,C.Action,14,210)
            word(V.label(row.title),285,y+14,UIFont.Medium,C.Text,22,614)
            local timeText=V.time(row)
            if type(timeText)~="string" then timeText="" end
            word(timeText:gsub("\n.*",""),286,y+62,UIFont.Small,C.TextMuted,16,655)
            local status=V.status(V.code(row),V.effect(row.id) or row)
            local phaseValue=phase(row)
            local tone=phaseValue=="active" and C.Success or (phaseValue=="upcoming" and C.Action or C.TextWeak)
            rect(1003,y+34,124,34,.88,.11,.12,.105)
            word(status,1016,y+41,UIFont.Small,tone,16,104)
            word(">",1145,y+36,UIFont.Large,C.Action,25,23)
            if V.unread(row) then
                Theme.DrawNotificationDot(self,px(1119),px(y+12),px(10))
            end
        end
    end
    self:clearStencilRect()
    if self.maxScroll>0 then
        local height=math.max(30,455*455/(455+self.maxScroll))
        local y=80+self.scroll/self.maxScroll*(455-height)
        rect(1182,80,4,455,.72,.13,.12,.11)
        rect(1182,y,4,height,.93,.77,.67,.51)
    end
end
return Page
