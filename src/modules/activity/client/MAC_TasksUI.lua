-- Survivor Handbook V3.2 window: direct journal shell with no legacy daily/tab navigation.
require "MewrenActivity/MAC_Client"
local C=MewrenActivityClient
if C.tasksLoaded then return end
C.tasksLoaded=true
local Mainline=require "MewrenActivity/Mainline/MML_Client"
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"

MAC_TasksWindow=ISPanel:derive("MAC_TasksWindow")
for _,name in ipairs({"px","py","contentY","sz","drawBox","drawLine","tex","fontZoom","write","right","center"}) do
    MAC_TasksWindow[name]=MAC_ActivityWindow[name]
end

function MAC_TasksWindow:new()
    local core=getCore();local sw,sh=core:getScreenWidth(),core:getScreenHeight()
    local scale=require("MewrenUI/ResolutionScale").fit(1240,710,sw,sh)
    local width=math.floor(1240*scale);local height=math.floor(710*scale)
    local o=ISPanel.new(self,math.floor((sw-width)/2),math.floor((sh-height)/2),width,height)
    o.scale=scale;o.dx=0;o.dy=0;o.bodyOffset=(135-181)*scale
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
    ISPanel.prerender(self);self.macBodyDrawing=false
    Style.shell(self,getText("IGUI_MewrenHUD_Tasks"))
    self.macBodyDrawing=true
    self.macBodyDrawing=false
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
