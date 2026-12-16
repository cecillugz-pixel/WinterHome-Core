-- Survivor Handbook V3.2 window: direct journal shell with no legacy daily/tab navigation.
require "MewrenActivity/MAC_Client"
local C=MewrenActivityClient
if C.tasksLoaded then return end
C.tasksLoaded=true
local Mainline=require "MewrenActivity/Mainline/MML_Client"
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Theme=require "MewrenActivity/MAC_UITheme"

MAC_TasksWindow=ISPanel:derive("MAC_TasksWindow")
for _,name in ipairs({"px","py","contentY","sz","drawBox","drawLine","tex","fontZoom","write","right","center"}) do
    MAC_TasksWindow[name]=MAC_ActivityWindow[name]
end

function MAC_TasksWindow:new()
    local core=getCore();local sw,sh=core:getScreenWidth(),core:getScreenHeight()
    local scale=require("MewrenUI/ResolutionScale").fit(1240,710,sw,sh)
    local width=math.floor(1240*scale);local height=math.floor(710*scale)
    local o=ISPanel.new(self,math.floor((sw-width)/2),math.floor((sh-height)/2),width,height)
    o.scale=scale;o.dx=0;o.dy=0;o.bodyOffset=(86-181)*scale
    o.shellMetrics=Style.shellMetrics(scale)
    o.moveWithMouse=true;o.background=false;o.border=false;o.fontHeights={}
    return o
end

function MAC_TasksWindow:createChildren()
    if self.macChildrenCreated then return end
    self.macChildrenCreated=true;ISPanel.createChildren(self)
    local metric=self.shellMetrics or Style.shellMetrics(self.scale or 1)
    self.closeButton=ISButton:new(self.width-metric.CloseMargin-metric.CloseSize,
        metric.CloseMargin,metric.CloseSize,metric.CloseSize,"",self,MAC_TasksWindow.close)
    self.closeButton:initialise();self.closeButton:setDisplayBackground(false)
    self.closeButton.prerender=function(button) if button.updateTooltip then button:updateTooltip() end end
    self.closeButton.render=function() end;self:addChild(self.closeButton)
    Mainline.attach(self)
end

function MAC_TasksWindow:close()
    Mainline.detach(self)
    self:setVisible(false);self:removeFromUIManager();C.tasksWindow=nil
end

function MAC_TasksWindow:prerender()
    ISPanel.prerender(self)
    local u=self.scale or 1
    local function px(v) return Style.px(v,u) end
    local colors=Style.colors
    self:drawRect(0,0,self.width,self.height,1,.071,.075,.076)
    Style.cover(self,Theme.Texture("Journal_Header"),0,0,self.width,px(76),.72)
    self:drawRect(0,0,self.width,px(76),.35,.04,.045,.045)
    Style.text(self,getText("IGUI_MewrenHUD_Tasks"),px(22),px(10),UIFont.Large,colors.Action,30*u,true)
    Style.text(self,getText("IGUI_MewrenJournal_Byline"),px(23),px(45),UIFont.Small,colors.TextMuted,15*u,true)
    local v=self.mainlineView
    if v and v.totalTasks and v.totalTasks>0 then
        local x=self.width-px(375)
        Style.text(self,getText("IGUI_MewrenJournal_Progress"),x,px(13),UIFont.Small,colors.Text,15*u,true)
        Style.text(self,v.totalLabel,self.width-px(62)-v.totalLabelWidth,px(13),UIFont.Medium,colors.Action,18*u,true)
        self:drawRect(x,px(40),px(310),px(5),1,.25,.26,.26)
        if v.totalDone>0 then self:drawRect(x,px(40),px(310)*v.totalDone/v.totalTasks,px(5),1,.83,.69,.45) end
    end
    self:drawRect(0,px(76),self.width,1,.8,.31,.32,.31)
    local close=self.closeButton
    local hover=close.mouseOver==true and close:isMouseOver()
    self:drawRect(close.x,close.y,close.width,close.height,.85,.16,.17,.17)
    self:drawRectBorder(close.x,close.y,close.width,close.height,.7,.42,.43,.42)
    Theme.DrawTexture(self,"UI_Close",close.x+px(7),close.y+px(7),close.width-px(14),close.height-px(14),hover and 1 or .75)
    self:drawRectBorder(0,0,self.width,self.height,.8,.34,.35,.34)
end

function C.openTasks()
    if C.isTasksOpen() then C.tasksWindow:close();return end
    local window=MAC_TasksWindow:new()
    window:initialise();window:instantiate();window:createChildren();window:addToUIManager()
    C.tasksWindow=window
    Mainline.request(true)
end

function C.isTasksOpen()
    return C.tasksWindow~=nil and C.tasksWindow:getIsVisible()
end
