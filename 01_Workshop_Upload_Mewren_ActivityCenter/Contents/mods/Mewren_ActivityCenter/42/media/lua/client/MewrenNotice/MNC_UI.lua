require "ISUI/ISPanel"
require "ISUI/ISButton"
require "MewrenNotice/MNC_ReaderUI"
local C=MewrenNoticeClient;local K=MNC_Core;local T=C.UITheme;local S=T.NoticeShellMetrics;local colors=T.Colors
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
if C.uiLoaded then return end
C.uiLoaded=true
local function measure(text,size,font)
    font=font or UIFont.Small
    return getTextManager():MeasureStringX(font,text)*T.TextZoom(font,size)
end
local function fit(text,width,size,font)
    text=tostring(text or "")
    if measure(text,size,font)<=width then return text end
    local result="";local at=1
    while at<=#text do
        local stop=K.charEnd(text,at);local nextText=result..text:sub(at,stop)
        if measure(nextText..K.text("Ellipsis"),size,font)>width then break end
        result=nextText;at=stop+1
    end
    return result..K.text("Ellipsis")
end
MNC_Window=ISPanel:derive("MNC_Window")
function MNC_Window:new()
    local core=getCore();local sw,sh=core:getScreenWidth(),core:getScreenHeight()
    local scale=math.min(1,math.max(1,sw-24)/1240,math.max(1,sh-24)/660)
    local w,h=math.floor(1240*scale),math.floor(660*scale)
    local o=ISPanel.new(self,math.floor((sw-w)/2),math.floor((sh-h)/2),w,h)
    local metrics=Style.shellMetrics(scale)
    -- No navigation tabs in the notice board: only a compact cropped header.
    metrics.HeaderBottom=Style.px(99,scale)
    metrics.BodyTop=Style.px(111,scale)
    -- Center the two-line title/byline group within the compact 99px header.
    -- Both rows move together; this does not change navigation/content positions.
    metrics.TitleY=Style.px(21,scale)
    metrics.BylineY=Style.px(59,scale)
    o.shellMetrics=metrics;o.scale=scale;o.chromeKind="notice"
    o.background=false;o.border=false;o.moveWithMouse=true;o.page="home";o.feedback="";o.openedAt=K.now()
    return o
end
function MNC_Window:px(x)return math.floor(x*self.scale+.5) end
function MNC_Window:sz(x)return math.max(1,math.floor(x*self.scale+.5)) end
function MNC_Window:bodyY(y)return self.shellMetrics.BodyTop+math.floor(y*self.scale+.5) end
function MNC_Window:box(x,y,w,h,color,border)
    self:drawRect(self:px(x),self:bodyY(y),self:sz(w),self:sz(h),color.a or 1,color.r,color.g,color.b)
    if border then self:drawRectBorder(self:px(x),self:bodyY(y),self:sz(w),self:sz(h),border.a or 1,border.r,border.g,border.b) end
end
function MNC_Window:write(text,x,y,size,color,font,maxWidth,align)
    local font=font or UIFont.Small;local size=size*self.scale
    if maxWidth then text=fit(text,self:sz(maxWidth),size,font) end
    T.Write(self,text,self:px(x),self:bodyY(y),font,color or colors.Text,size,align)
end
function MNC_Window:button(x,y,w,h,label,action,plain)
    local button=ISButton:new(self:px(x),self:bodyY(y),self:sz(w),self:sz(h),"",self,action)
    button:initialise();button:setDisplayBackground(false)
    button.prerender=function(b)
        if not plain then Style.button(b,0,0,b.width,b.height,b.mouseOver and b:isMouseOver(),b.pressed,false,false) end
        -- Classic home cards paint their own shared journal skin below the text.
    end
    button.render=function(b)
        if label~="" then T.Write(b,label,b.width/2,(b.height-17*self.scale)/2,UIFont.Small,colors.Action,17*self.scale,"center") end
    end
    self:addChild(button);return button
end
function MNC_Window:createChildren()
    if self.created then return end
    self.created=true;ISPanel.createChildren(self)
    local m=self.shellMetrics
    self.closeButton=ISButton:new(self.width-m.CloseMargin-m.CloseSize,m.CloseMargin,m.CloseSize,m.CloseSize,"",self,MNC_Window.close)
    self.closeButton:initialise();self.closeButton:setDisplayBackground(false)
    self.closeButton.prerender=function(button)if button.updateTooltip then button:updateTooltip() end end
    self.closeButton.render=function()end;self:addChild(self.closeButton)
    self.refreshButton=ISButton:new(self.closeButton.x-m.CloseSize-8,m.CloseMargin,m.CloseSize,m.CloseSize,"",self,MNC_Window.refresh)
    self.refreshButton:initialise();self.refreshButton:setDisplayBackground(false)
    self.refreshButton:setTooltip(K.text("Refresh"))
    self.refreshButton.prerender=function(b)if b.updateTooltip then b:updateTooltip() end end
    self.refreshButton.render=function(b)
        local hovered=b.mouseOver==true and b:isMouseOver()
        Style.quietButton(b,0,0,b.width,b.height,hovered,b.pressed)
        local glyph=self.shellMetrics.CloseGlyphSize
        T.DrawTexture(b,"UI_Refresh",(b.width-glyph)/2,(b.height-glyph)/2,glyph,glyph,1,hovered and colors.Action or colors.White)
    end
    self:addChild(self.refreshButton)
    -- The return action belongs to the content area, inside the article rail.
    self.backButton=ISButton:new(self:px(34),self:bodyY(14),self:sz(34),self:sz(34),"",self,MNC_Window.home)
    self.backButton:initialise();self.backButton:setDisplayBackground(false)
    self.backButton:setTooltip(K.text("BackHome"))
    self.backButton.prerender=function(b)if b.updateTooltip then b:updateTooltip() end end
    self.backButton.render=function(b)
        local hovered=b.mouseOver==true and b:isMouseOver()
        local ink=hovered and colors.Action or colors.White
        Style.quietButton(b,0,0,b.width,b.height,hovered,b.pressed)
        -- A geometric chevron avoids font-dependent arrow characters.
        local cx,cy=math.floor(b.width/2),math.floor(b.height/2)
        local half=math.max(4,math.floor(b.width*.2))
        for row=-half,half do
            local x=cx-3+math.abs(row)
            b:drawRect(x,cy+row,2,1,1,ink.r,ink.g,ink.b)
        end
    end
    self:addChild(self.backButton)
    -- The overview is transparent text, with scrolling for long updates.
    -- It is not a card, frame or navigation button.
    self.recentContent=MNC_Document:new(self,31,8,1178,227)
    self.recentContent.contentInset=0
    self.recentContent:initialise();self.recentContent:instantiate();self.recentContent:setWantMouseEvents(true);self:addChild(self.recentContent)
    self.cards={}
    self.articleList=MNC_ArticleList:new(self,28,56,289,462)
    self.articleList:initialise();self.articleList:instantiate();self.articleList:setWantMouseEvents(true);self:addChild(self.articleList)
    self.document=MNC_Document:new(self,341,10,870,508)
    self.document:initialise();self.document:instantiate();self.document:setWantMouseEvents(true);self:addChild(self.document)
    self:refreshSnapshot()
end
function MNC_Window:syncVisibility()
    local home=self.page=="home"
    self.backButton:setVisible(not home);self.articleList:setVisible(not home);self.document:setVisible(not home)
    self.recentContent:setVisible(home)
    for _,card in ipairs(self.cards) do card:setVisible(home) end
end
function MNC_Window:refreshSnapshot()
    if not self.created then return end
    for _,button in ipairs(self.cards) do self:removeChild(button) end
    self.cards={};self.homeCategories={}
    for _,cat in ipairs(C.uiCategories()) do
        if cat.home~=false and #self.homeCategories<4 then self.homeCategories[#self.homeCategories+1]=cat end
    end
    for index,category in ipairs(self.homeCategories) do
        local col=(index-1)%2;local row=math.floor((index-1)/2)
        local button=self:button(22+col*610,245+row*151,589,132,"",MNC_Window.openCard,true)
        button.category=category;self.cards[#self.cards+1]=button
    end
    self.latestOverview=C.recentOverview()
    self.recentContent:setText((self.latestOverview.title and ("**"..self.latestOverview.title.."**\n\n") or "")..self.latestOverview.text)
    self:updateSectionTitle()
    self.articleList:rebuild()
    if self.selected then
        local doc=C.resolveArticle(self.selected)
        if doc and doc.category==self.selectedCategory then
            self.selected=doc.id;self.document:setText(doc.text);self.document:invalidate()
            if self.page=="reader" and self:getIsVisible() then C.markRead(doc.id) end
        else self.selected=nil end
    end
    if self.page=="reader" and not self.selected then
        self:openCategory(self.selectedCategory)
    end
    self:syncVisibility()
end
function MNC_Window:home()
    self.page="home";self.feedback="";self.articleList:stopDrag();self.document:stopDrag();self:syncVisibility()
end
function MNC_Window:refresh()
    C.refresh()
end
function MNC_Window:openCard(button)
    if not button or not button.category then return end
    if button.category.id=="updates" then self:openRecent() else self:openCategory(button.category.id) end
end
function MNC_Window:updateSectionTitle()
    self.sectionTitle=K.text("ReaderTitle")
    for _,cat in ipairs(C.uiCategories()) do
        if cat.id==self.selectedCategory then self.sectionTitle=cat.title;return end
    end
end
function MNC_Window:selectArticle(id)
    local doc=C.resolveArticle(id);if not doc then return end
    id=doc.id
    if self.selectedCategory~=doc.category then
        self.selectedCategory=doc.category;self:updateSectionTitle();self.articleList:stopDrag();self.articleList.scroll=0;self.articleList:rebuild()
    end
    if self.selected~=id then self.document.scroll=0 end
    self.selected=id;self.page="reader";self.feedback=""
    self.document:setText(doc.text);self.document:layout();C.markRead(id)
    self.articleList:reveal(id);self:syncVisibility()
end
function MNC_Window:openCategory(id)
    self.page="reader";self.selected=nil;self.selectedCategory=id
    self:updateSectionTitle();self.articleList:stopDrag();self.articleList.scroll=0;self.articleList:rebuild()
    if C.snapshot then for _,doc in ipairs(C.articles()) do
        if doc.category==id then self:selectArticle(doc.id);return end
    end end
    self.document:setText(C.snapshot and K.text("EmptyCategory") or C.error or K.text("Loading"));self:syncVisibility()
end
function MNC_Window:openRecent()
    local recent=C.recentOverview()
    local article=recent.article and C.resolveArticle(recent.article)
    if article then self:openCategory(article.category);self:selectArticle(article.id);return end
    self:openCategory("updates")
end
function MNC_Window:close()
    if self.recentContent then self.recentContent:stopDrag() end
    if self.articleList then self.articleList:stopDrag() end
    if self.document then self.document:stopDrag() end
    self:setCapture(false);self:setVisible(false);self:removeFromUIManager();C.window=nil
end
function MNC_Window:drawHome()
    -- A document header with the very same etched frame as the task journal.
    local rx,ry,rw,rh=self:px(22),self:bodyY(4),self:sz(1199),self:sz(226)
    self:drawRect(rx,ry,rw,rh,1,.102,.098,.092)
    -- Recent announcements use the same quiet matte body as the task journal.
    Style.frame(self,rx,ry,rw,rh,self.scale)
    if not C.snapshot then
        local pending=K.now()-self.openedAt>=15000 and K.text("SyncMissing") or K.text("Loading")
        self.recentContent:setText(C.error or pending)
    end
    for index,cat in ipairs(self.homeCategories or {}) do
        local col=(index-1)%2;local row=math.floor((index-1)/2);local x,y=22+col*610,245+row*151
        local card=self.cards and self.cards[index]
        local hot=card~=nil and card.mouseOver==true and card:isMouseOver()
        -- One continuous hover glow: the shared task tab selection artwork
        -- blends over all nine sections of the card, not a hard left rail.
        local px,py,pw,ph=self:px(x),self:bodyY(y),self:sz(589),self:sz(132)
        Style.quietButton(self,px,py,pw,ph,false,false)
        if hot then
            Style.skin(self,"JournalSelect",px,py,pw,ph,math.max(5,ph*.15),.53)
        end
        local icons={settings="Journal_Sigil",guide="Journal_Scroll",rules="Journal_Target",updates="Journal_NoticeMark"}
        local icon=T.Texture(icons[cat.id] or "Journal_NoticeMark")
        if icon then self:drawTextureScaled(icon,self:px(x+22),self:bodyY(y+24),self:sz(28),self:sz(28),1,1,1,1) end
        self:write(cat.title,x+60,y+25,22,colors.Action,UIFont.Medium,490)
        T.DrawTexture(self,"Mainline_TitleBrush",self:px(x+58),self:bodyY(y+55),self:sz(204),self:sz(12),.76)
        self:write(cat.description or "",x+24,y+77,18,colors.TextMuted,UIFont.Small,415)
        self:write(K.text("ViewCategory"),x+559,y+77,17,colors.Action,UIFont.Small,100,"right")
        local unread=false
        for _,doc in ipairs(C.articles()) do if doc.category==cat.id and C.showUnread(doc.id) then unread=true;break end end
        if unread then T.DrawNotificationDot(self,self:px(x+548),self:bodyY(y+32),self:sz(9)) end
    end
end
function MNC_Window:drawReader()
    local y=self:bodyY(4)
    self:drawRect(self:px(22),y,self:sz(301),self:sz(520),1,.102,.098,.092)
    self:drawRect(self:px(335),y,self:sz(886),self:sz(520),1,.102,.098,.092)
    -- Reader foreground is unpatterned so article text stays fully legible.
    Style.frame(self,self:px(22),y,self:sz(301),self:sz(520),self.scale)
    Style.frame(self,self:px(335),y,self:sz(886),self:sz(520),self.scale)
    local button=self.backButton;local size=18*self.scale
    local x=button.x+button.width+12*self.scale
    local title=fit(self.sectionTitle,self:px(310)-x,size,UIFont.Small)
    T.Write(self,title,x,button.y+(button.height-size)/2,UIFont.Small,colors.Text,size)
end
function MNC_Window:prerender()
    ISPanel.prerender(self)
    Style.shell(self,K.text("JournalTitle"),K.text("JournalByline"))
    self:syncVisibility()
    if self.page=="home" then self:drawHome() else self:drawReader() end
    local feedback=C.refreshing and K.text("RefreshRequested") or self.feedback
    if feedback~="" then self:write(feedback,1210,532,14,colors.TextWeak,UIFont.Small,900,"right") end
end
function MNC_Window:render()
    local pane=self.page=="home" and self.recentContent or self.document
    if pane and pane.reader then pane.reader:renderLinkTooltip(self) end
end
function C.open()
    if C.isOpen() then C.window:close();return end
    local leaderboard=MewrenLeaderboard and MewrenLeaderboard.Window
    if leaderboard and leaderboard.finishDrag then leaderboard:finishDrag() end
    local window=MNC_Window:new();window:initialise();window:instantiate();window:createChildren();window:addToUIManager()
    -- The leaderboard may already be on screen. New panels must explicitly
    -- take focus, as the other integrated panels do.
    window:bringToTop()
    C.window=window;C.request()
end
function C.isOpen()return C.window~=nil and C.window:getIsVisible() end
