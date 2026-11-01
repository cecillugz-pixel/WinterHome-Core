-- Base window for the second-generation journal shell.
-- Activity and notice reuse the exact frame, tabs, close control and metrics of
-- the task journal, so all three windows stay pixel-identical.
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "MewrenActivity/Journal/MAC_JournalKit"
if MAC_JournalWindow~=nil then return MAC_JournalWindow end
local Kit=MAC_JournalKit
local Theme=Kit.Theme
local Style=Kit.Style
local colors=Kit.colors
MAC_JournalWindow=ISPanel:derive("MAC_JournalWindow")
local W=MAC_JournalWindow

-- Same body geometry as the task journal: 1240x710 at 100%, body from 135.
function W:new(options)
    local core=getCore();local sw,sh=core:getScreenWidth(),core:getScreenHeight()
    local scale=math.min(1,math.max(1,sw-24)/1240,math.max(1,sh-24)/710)
    local width=math.floor(1240*scale);local height=math.floor(710*scale)
    local o=ISPanel.new(self,math.floor((sw-width)/2),math.floor((sh-height)/2),width,height)
    options=options or {}
    o.scale=scale;o.dx=0;o.dy=0;o.bodyOffset=(135-181)*scale
    o.shellMetrics=Style.shellMetrics(scale)
    o.moveWithMouse=true;o.background=false;o.border=false;o.fontHeights={}
    o.windowTitle=options.title;o.windowByline=options.byline
    o.chromeKind=options.chromeKind or "task"
    o.tabs=options.tabs or {}
    o.section=options.section or (o.tabs[1] and o.tabs[1].id)
    o.tabWidth=options.tabWidth
    o.pages={};o.tabIds={};o.feedback=""
    for _,tab in ipairs(o.tabs) do o.tabIds[#o.tabIds+1]=tab.id end
    return o
end
function W:px(value) return math.floor((self.dx or 0)+(value or 0)*(self.scale or 1)+.5) end
function W:py(value)
    return math.floor((self.dy or 0)+(value or 0)*(self.scale or 1)+.5)
end
function W:contentY(value) return math.floor((self.bodyOffset or 0)+(value or 0)*(self.scale or 1)+.5) end
function W:sz(value) return math.max(1,math.floor((value or 0)*(self.scale or 1)+.5)) end

function W:createChildren()
    if self.macChildrenCreated then return end
    self.macChildrenCreated=true
    ISPanel.createChildren(self)
    local metric=self.shellMetrics or Style.shellMetrics(self.scale or 1)
    self.closeButton=ISButton:new(self.width-metric.CloseMargin-metric.CloseSize,
        metric.CloseMargin,metric.CloseSize,metric.CloseSize,"",self,W.close)
    self.closeButton:initialise();self.closeButton:setDisplayBackground(false)
    self.closeButton.prerender=function(button) if button.updateTooltip then button:updateTooltip() end end
    self.closeButton.render=function() end
    self:addChild(self.closeButton)
    -- Optional header action (the notice board keeps its refresh control here).
    if self.createHeaderActions then self:createHeaderActions(metric) end
    if #self.tabs>0 then self:buildTabStrip() end
    if self.createPages then self:createPages() end
    self:applySection()
end
-- Tab strip: optional tabWidth may be a number or a function of the scale.
function W:buildTabStrip()
    Theme.CreateNavigation(self,self.tabs)
    local width=self.tabWidth
    if type(width)=="function" then width=width(self.scale or 1) end
    Style.styleNav(self,self.tabIds,width)
    for _,tab in ipairs(self.tabs) do
        local b=self.navButtons and self.navButtons[tab.id]
        if b then
            b.macLabel=tab.label
            b.macHasNotification=tab.hasNotification
        end
    end
end
-- Header action in the journal button style, placed left of the close control.
function W:addHeaderButton(metric,leftOffset,glyph,onClick,tip)
    local x=self.width-metric.CloseMargin-metric.CloseSize-leftOffset
    local button=ISButton:new(x,metric.CloseMargin,metric.CloseSize,metric.CloseSize,"",self,onClick)
    button:initialise();button:setDisplayBackground(false)
    if tip then button:setTooltip(tip) end
    button.prerender=function(b)
        if b.updateTooltip then b:updateTooltip() end
        local hovered=b.mouseOver==true and b:isMouseOver()
        Style.quietButton(b,0,0,b.width,b.height,hovered,b.pressed)
    end
    button.render=function(b)
        local hovered=b.mouseOver==true and b:isMouseOver()
        local g=metric.CloseGlyphSize
        Theme.DrawTexture(b,glyph,(b.width-g)/2,(b.height-g)/2,g,g,hovered and 1 or .82,
            hovered and colors.Action or colors.TextMuted)
    end
    self:addChild(button)
    return button
end
function W:applySection()
    for id,page in pairs(self.pages or {}) do
        local active=id==self.section
        if page.setVisible then page:setVisible(active) end
        if not active and page.stopDrag then page:stopDrag() end
    end
    for id,button in pairs(self.navButtons or {}) do button.ymNavActive=id==self.section end
    local page=self.pages and self.pages[self.section]
    if page and page.request then page:request() end
    if self.onSection then self:onSection(self.section) end
end
function W:selectSection(section)
    if not section or (self.pages and not self.pages[section]) then return end
    self.section=section
    self:applySection()
end
function W:prerender()
    ISPanel.prerender(self)
    Style.shell(self,self.windowTitle,self.windowByline)
    if self.feedback and self.feedback~="" then
        local u=self.scale or 1
        Style.text(self,self.feedback,self:px(28),self.height-self:px(20),UIFont.Small,colors.Action,15*u,true)
    end
    if self.drawBodyChrome then self:drawBodyChrome() end
end
function W:rebuildPages()
    for _,page in pairs(self.pages or {}) do if page.rebuild then page:rebuild() end end
end
function W:stopDrag()
    for _,page in pairs(self.pages or {}) do if page.stopDrag then page:stopDrag() end end
end
function W:close()
    for _,page in pairs(self.pages or {}) do
        if page.clear then page:clear() end
        if page.stopDrag then page:stopDrag() end
    end
    self:setVisible(false);self:removeFromUIManager()
    if self.onClose then self:onClose() end
end
function W:setFeedback(message)
    self.feedback=message or ""
end
return MAC_JournalWindow
