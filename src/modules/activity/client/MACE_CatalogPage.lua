-- Winter Home activity catalog: second layer between poster lobby and
-- a single event's existing server-authoritative details.
-- No local activity definitions, reward rules or fake activity records.
require "ISUI/ISPanel"
require "MewrenActivity/Events/MACE_Client"
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Theme=require "MewrenActivity/MAC_UITheme"
local NoticeImages=require "MewrenNotice/MNC_Client"
MACE_CatalogPage=ISPanel:derive("MACE_CatalogPage")
local Page=MACE_CatalogPage
local V=MACE_Client.view
local colors=Style.colors
local filters={{id="all",key="CatalogAll"},{id="active",key="CatalogActive"},
    {id="upcoming",key="CatalogUpcoming"},{id="ended",key="CatalogEnded"}}
local function tr(key,fallback)
    local id="IGUI_MewrenActivity_"..key
    local value=getText(id)
    return value==id and fallback or value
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
local function label(row)
    return V.label(row.title) or row.id
end
local function category(row)
    if row.kind=="campaign" then return tr("CatalogCampaign","阶段活动") end
    if row.kind=="effect" then return tr("CatalogEffect","限时加成") end
    if row.kind=="note" then return tr("CatalogNotice","活动公告") end
    return tr("CatalogActivity","限时活动")
end
local function poster(row)
    local data=V.banners() or {}
    for _,slide in ipairs(data.slides or {}) do
        if slide.eventId==row.id then return slide.image end
    end
    local body=type(row.body)=="table" and (row.body.CN or row.body.EN) or row.body
    if type(body)=="string" then
        local name=body:match("images/([%w_%-%.]+%.png)")
        if name and not name:find("..",1,true) and #name<=100 then return name end
    end
    return nil
end
function Page:new(owner)
    local o=ISPanel.new(self,owner:px(16),owner:contentY(181),owner:sz(1208),owner:sz(559))
    o.owner=owner;o.scale=owner.scale;o.background=false;o.border=false
    o.filter="all";o.scroll=0;o.cards={};o.listVersion=0
    return o
end
function Page:sz(v) return math.floor(v*self.scale+.5) end
function Page:rows()
    local result={}
    for _,row in ipairs(V.catalog() or {}) do
        if row.visible~=false and (self.filter=="all" or phase(row)==self.filter) then
            result[#result+1]=row
        end
    end
    return result
end
function Page:rebuild()
    self.listVersion=self.listVersion+1
    local count=#self:rows()
    self.maxScroll=math.max(0,count*111-8-454)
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
    local dx,dy=math.abs(x-self.pressedX),math.abs(y-self.pressedY)
    self.pressedX=nil;self.pressedY=nil
    if dx>self:sz(10) or dy>self:sz(10) then return true end
    local lx,ly=x/self.scale,y/self.scale
    for index,filter in ipairs(filters) do
        local top=107+(index-1)*62
        if lx>=14 and lx<=208 and ly>=top and ly<=top+54 then
            if self.filter~=filter.id then self.filter=filter.id;self.scroll=0;self:rebuild() end
            return true
        end
    end
    if lx>=231 and lx<=1190 and ly>=73 and ly<=535 then
        for _,card in ipairs(self.cards) do
            if ly>=card.y and ly<=card.y+card.h and card.y+card.h>=73 and card.y<=535 then
                self.owner:selectSection("detail",card.id)
                return true
            end
        end
    end
    return true
end
function Page:prerender()
    ISPanel.prerender(self)
    local unit=self.scale
    local px=function(v)return self:sz(v) end
    local function rect(x,y,w,h,a,r,g,b)
        self:drawRect(px(x),px(y),px(w),px(h),a,r,g,b)
    end
    local function word(str,x,y,font,c,size,maxWidth)
        local text=tostring(str or "")
        if maxWidth then text=Style.fit(text,font,size*unit,px(maxWidth)) end
        Style.text(self,text,px(x),px(y),font,c,size*unit,true)
    end
    rect(0,0,1208,559,.98,.078,.076,.074)
    rect(0,0,216,559,.94,.085,.083,.081)
    Style.frame(self,0,0,px(216),px(559),unit)
    Style.frame(self,px(224),0,px(984),px(559),unit)
    word(tr("CatalogAll","全部活动"),252,15,UIFont.Large,colors.Action,27,500)
    local entries=V.catalog() or {}
    local total=0
    for _,row in ipairs(entries) do if row.visible~=false then total=total+1 end end
    word(tr("CatalogCount","活动数量")..": "..tostring(total),1060,26,UIFont.Small,colors.TextMuted,15,125)
    word(tr("CatalogFilters","活动筛选"),25,48,UIFont.Medium,colors.Action,20,175)
    Style.rule(self,px(25),px(84),px(159),.65)
    for index,filter in ipairs(filters) do
        local y=107+(index-1)*62
        local selected=self.filter==filter.id
        if selected then
            Style.button(self,px(14),px(y),px(188),px(54),false,false,false,true)
        else
            Style.quietButton(self,px(14),px(y),px(188),px(54),false,false)
        end
        local text=tr(filter.key,filter.id)
        word(text,37,y+15,UIFont.Medium,selected and colors.Black or colors.Text,19,154)
    end
    local rows=self:rows()
    self.maxScroll=math.max(0,#rows*111-8-454)
    self.scroll=math.max(0,math.min(self.scroll,self.maxScroll))
    if #rows==0 then
        word(tr("CatalogEmpty","这个分类暂无活动"),490,269,UIFont.Medium,colors.TextMuted,23,490)
    end
    self.cards={}
    self:setStencilRect(px(229),px(72),px(956),px(466))
    for index,row in ipairs(rows) do
        local y=76+(index-1)*111-self.scroll
        if y+102>=70 and y<=543 then
            local id=row.id
            self.cards[#self.cards+1]={id=id,y=y,h=102}
            Style.quietButton(self,px(239),px(y),px(937),px(101),false,false)
            local im=poster(row)
            local tex=im and NoticeImages.imageTexture(im) or nil
            rect(248,y+7,222,87,.98,.15,.15,.15)
            if tex then self:drawTextureScaled(tex,px(248),px(y+7),px(222),px(87),1,1,1,1)
            else Theme.DrawTexture(self,"Mainline_Scene",px(248),px(y+7),px(222),px(87),.75) end
            rect(248,y+68,222,26,.72,.04,.04,.045)
            word(category(row),263,y+72,UIFont.Small,colors.Action,15,192)
            word(label(row),487,y+13,UIFont.Medium,colors.Text,22,465)
            local time=V.time(row) or ""
            time=time:gsub("\n.*","")
            word(time,489,y+60,UIFont.Small,colors.TextMuted,15,450)
            local code=V.code(row)
            local status=V.status(code,row) or ""
            if type(status)~="string" then status="" end
            local phaseId=phase(row)
            local statusColor=phaseId=="active" and colors.Success or phaseId=="upcoming" and colors.Action or colors.TextWeak
            rect(1016,y+31,118,34,.78,.09,.10,.10)
            word(status,1026,y+38,UIFont.Small,statusColor,15,98)
            word(">",1142,y+37,UIFont.Large,colors.Action,27,23)
            if V.unread(row) then
                Theme.DrawNotificationDot(self,px(1115),px(y+14),px(10))
            end
        end
    end
    self:clearStencilRect()
    if self.maxScroll>0 then
        local h=math.max(38,454*454/(454+self.maxScroll))
        local travel=454-h
        local top=78+(self.scroll/self.maxScroll)*travel
        rect(1181,78,4,454,.85,.10,.10,.10)
        rect(1181,top,4,h,.95,.73,.61,.40)
    end
end
return Page
