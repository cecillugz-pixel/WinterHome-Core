require "ISUI/ISPanel"
require "MewrenNotice/MNC_Client"
require "MewrenNotice/MNC_Theme"
require "MewrenNotice/MNC_Markdown"
local RichDocument=require "MewrenNotice/MNC_RichDocument"
local ImageAdapter=require "MewrenNotice/MNC_ImageAdapter"
local C=MewrenNoticeClient;local K=MNC_Core;local T=C.UITheme;local colors=T.Colors
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
MNC_Viewport=ISPanel:derive("MNC_Viewport")
function MNC_Viewport:new(owner,x,y,width,height)
    local o=ISPanel.new(self,owner:px(x),owner:bodyY(y),owner:sz(width),owner:sz(height))
    o.owner=owner;o.scale=owner.scale;o.unit=owner.scale;o.background=false;o.border=false
    o.moveWithMouse=false;o.moveParent=false;o.scroll=0;o.contentHeight=0;o.dragging=false
    return o
end
function MNC_Viewport:scrollMax() return math.max(0,self.contentHeight-self.height) end
function MNC_Viewport:thumb()
    local height=math.min(self.height,math.max(28,self.height*self.height/math.max(1,self.contentHeight)))
    local travel=self.height-height
    return self:scrollMax()>0 and self.scroll/self:scrollMax()*travel or 0,height,travel
end
function MNC_Viewport:onMouseWheel(delta)
    if self:scrollMax()==0 then return false end
    self.scroll=math.max(0,math.min(self:scrollMax(),self.scroll+delta*44*self.scale));return true
end
function MNC_Viewport:stopDrag()self.dragging=false;self.downX=nil;self.downY=nil;self:setCapture(false) end
function MNC_Viewport:onMouseDown(x,y)
    if x<0 or y<0 or x>=self.width or y>=self.height then return false end
    self.downX=x;self.downY=y
    self:setCapture(true)
    if self:scrollMax()>0 and x>=self.width-14 then
        local top,height,travel=self:thumb()
        if y<top or y>top+height then self.scroll=math.max(0,math.min(self:scrollMax(),(y-height/2)/math.max(1,travel)*self:scrollMax())) end
        self.dragging=true;self:setCapture(true)
    end
    return true
end
function MNC_Viewport:onMouseMove(dx,dy)
    if self.dragging then local _,_,travel=self:thumb();self.scroll=math.max(0,math.min(self:scrollMax(),self.scroll+dy/math.max(1,travel)*self:scrollMax())) end
    return true
end
function MNC_Viewport:onMouseMoveOutside(dx,dy)if self.dragging then return self:onMouseMove(dx,dy) end end
function MNC_Viewport:onMouseUpOutside() self:stopDrag();return true end
function MNC_Viewport:onMouseUp(x,y)
    local dragged,downX,downY=self.dragging,self.downX,self.downY
    self:stopDrag()
    if not dragged and downX and x>=0 and y>=0 and x<self.width and y<self.height and math.abs(x-downX)+math.abs(y-downY)<6 then self:click(x,y+self.scroll) end
    return true
end
function MNC_Viewport:click()end
function MNC_Viewport:drawScroll()
    if self:scrollMax()<=0 then return end
    local top,height=self:thumb()
    Style.scrollbar(self,self.mouseOver==true)
end

MNC_Document= MNC_Viewport:derive("MNC_Document")
local function measure(font,text,size)
    return getTextManager():MeasureStringX(font,text)*T.TextZoom(font,size)
end
function MNC_Document:new(owner,x,y,w,h)
    local o=MNC_Viewport.new(self,owner,x,y,w,h);o.text="";o.dirty=true;return o
end
function MNC_Document:setText(text)
    if self.text~=text then self.text=text;self:invalidate() end
end
function MNC_Document:invalidate() self.dirty=true end
function MNC_Document:layout()
    if not self.reader then
        self.reader=RichDocument:new(self,0,0,self.width-14,self.height,{
            inset=self.contentInset,topMargin=self.contentInset==0 and 0 or 10,
            feedback=function(message) self.owner.feedback=message end})
    end
    self.reader.richText:setWidth(self.width-14)
    self.contentHeight=self.reader:setText(self.text)
    self.scroll=math.min(self.scroll,self:scrollMax())
    self.dirty=false;self.imageVersion=ImageAdapter.version()
    self.reader:place(0,self.height,-self.scroll)
end
function MNC_Document:click(x,y)
    if self.reader then self.reader:onRichTextMouseUp(x,y) end
end
function MNC_Document:prerender()
    ISPanel.prerender(self)
    if self.dirty or self.imageVersion~=ImageAdapter.version() then self:layout() end
    if self.reader then self.reader:place(0,self.height,-self.scroll) end
    self:drawScroll()
end

MNC_ArticleList=MNC_Viewport:derive("MNC_ArticleList")
function MNC_ArticleList:new(owner,x,y,w,h)
    local o=MNC_Viewport.new(self,owner,x,y,w,h);o.rows={};return o
end
function MNC_ArticleList:rebuild()
    self.rows={};local y=10*self.scale
    for _,doc in ipairs(C.articles(self.owner.selectedCategory)) do
        self.rows[#self.rows+1]={id=doc.id,title=doc.title,y=y,h=54*self.scale};y=y+54*self.scale
    end
    self.emptyText=C.snapshot and K.text("NoArticle") or C.error or K.text("ListLoading")
    self.contentHeight=y;self.scroll=math.min(self.scroll,self:scrollMax())
end
function MNC_ArticleList:reveal(id)
    for _,row in ipairs(self.rows) do if row.id==id then
        if row.y<self.scroll then self.scroll=row.y
        elseif row.y+row.h>self.scroll+self.height then self.scroll=row.y+row.h-self.height end
        return
    end end
end
function MNC_ArticleList:click(x,y)
    if x<0 or x>=self.width-14 then return end
    for _,row in ipairs(self.rows) do if y>=row.y and y<row.y+row.h then
        local doc=C.article(row.id)
        if doc and doc.category==self.owner.selectedCategory then self.owner:selectArticle(row.id) end
        return
    end end
end
function MNC_ArticleList:prerender()
    ISPanel.prerender(self);self:setStencilRect(0,0,self.width-14,self.height)
    if #self.rows==0 then T.Write(self,self.emptyText,15*self.scale,20*self.scale,UIFont.Small,colors.TextWeak,16*self.scale) end
    for _,row in ipairs(self.rows) do
        local y=row.y-self.scroll
        if y+row.h>0 and y<self.height then
            if not row.id then T.Write(self,row.title,15*self.scale,y+10*self.scale,UIFont.Medium,colors.Text,18*self.scale)
            else
                local active=self.owner.selected==row.id
                local hovered=self.mouseOver and self:isMouseOver()
                    and self:getMouseY()>=y and self:getMouseY()<=y+row.h
                Style.nav(self,{x=8*self.scale,w=self.width-26*self.scale,h=row.h,selected=active},y,hovered,false)
                Style.rule(self,10*self.scale,y+row.h-2*self.scale,self.width-31*self.scale,.5)
                local size=17*self.scale;local available=self.width-52*self.scale;local text=row.title
                local line1="";local at=1
                while at<=#text do
                    local e=K.charEnd(text,at);local part=text:sub(at,e)
                    if measure(UIFont.Small,line1..part,size)>available then break end
                    line1=line1..part;at=e+1
                end
                local line2
                if at<=#text then
                    line2="";local limit=#text
                    while at<=limit do local e=K.charEnd(text,at);local p=text:sub(at,e);if measure(UIFont.Small,line2..p..K.text("Ellipsis"),size)>available then line2=line2..K.text("Ellipsis");break end;line2=line2..p;at=e+1 end
                end
                local gap=4*self.scale
                local textHeight=line2 and size*2+gap or size
                local textY=y+(row.h-textHeight)/2
                T.Write(self,line1,23*self.scale,textY,UIFont.Small,active and colors.Action or colors.TextMuted,size)
                if line2 then T.Write(self,line2,23*self.scale,textY+size+gap,UIFont.Small,colors.TextMuted,size) end
                if C.showUnread(row.id) then T.DrawNotificationDot(self,self.width-30*self.scale,y+(row.h-8*self.scale)/2,8*self.scale) end
            end
        end
    end
    self:clearStencilRect();self:drawScroll()
end
