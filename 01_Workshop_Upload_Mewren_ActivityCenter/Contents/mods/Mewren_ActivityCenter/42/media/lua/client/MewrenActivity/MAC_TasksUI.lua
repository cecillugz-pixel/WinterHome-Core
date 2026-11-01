-- Independent task window: shared shell, native daily/guild view, RPG mainline journal.
require "MewrenActivity/MAC_Client"
local C=MewrenActivityClient
if C.tasksLoaded then return end
C.tasksLoaded=true
local Theme=C.UITheme
local Tasks=require "MewrenActivity/Tasks/MAT_Client"
local Mainline=require "MewrenActivity/Mainline/MML_Client"
local Journal=require "MewrenActivity/Mainline/MML_JournalStyle"
local Shell=Theme.ShellMetrics
local colors=Theme.Colors
local selectionFile="MewrenActivityCenter/client/task-tab.txt"
local function validSection(section)
    return section=="daily" or section=="main"
end
local function savedSection()
    if validSection(C.lastTaskSection) then return C.lastTaskSection end
    local reader
    local ok,section=pcall(function()
        reader=getFileReader(selectionFile,false)
        return reader and reader:readLine()
    end)
    if reader then pcall(function()reader:close()end) end
    if ok and validSection(section) then
        C.lastTaskSection=section;C.savedTaskSection=section
    else C.lastTaskSection="daily" end
    return C.lastTaskSection
end
local function saveSection(section)
    if not validSection(section) then return end
    C.lastTaskSection=section
    if C.savedTaskSection==section then return end
    local writer
    local ok,err=pcall(function()
        writer=assert(getFileWriter(selectionFile,true,false),"task tab writer unavailable")
        writer:write(section);writer:close();writer=nil
    end)
    if writer then pcall(function()writer:close()end) end
    if ok then C.savedTaskSection=section
    elseif not C.warnedTaskSelection then
        C.warnedTaskSelection=true;print("[MewrenTasks] task tab preference: "..tostring(err))
    end
end
local function tx(key,fallback)
    local id="IGUI_MewrenTasks_"..key
    local value=getText and getText(id) or id
    return value~=id and value or fallback
end
MAC_TasksWindow=ISPanel:derive("MAC_TasksWindow")
for _,name in ipairs({"px","py","contentY","sz","drawBox","drawLine","tex","fontZoom","write","right","center"}) do
    MAC_TasksWindow[name]=MAC_ActivityWindow[name]
end
function MAC_TasksWindow:new()
    local core=getCore();local sw,sh=core:getScreenWidth(),core:getScreenHeight()
    local scale=math.min(1,math.max(1,sw-24)/1240,math.max(1,sh-24)/710)
    local width=math.floor(1240*scale);local height=math.floor(710*scale)
    local o=ISPanel.new(self,math.floor((sw-width)/2),math.floor((sh-height)/2),width,height)
    o.scale=scale;o.dx=0;o.dy=0;o.bodyOffset=(135-181)*scale
    o.shellMetrics=Journal.shellMetrics(scale)
    o.moveWithMouse=true;o.background=false;o.border=false;o.fontHeights={}
    o.section=savedSection()
    return o
end
function MAC_TasksWindow:createChildren()
    if self.macChildrenCreated then return end
    self.macChildrenCreated=true;ISPanel.createChildren(self)
    local metric=self.shellMetrics or Journal.shellMetrics(self.scale or 1)
    self.closeButton=ISButton:new(self.width-metric.CloseMargin-metric.CloseSize,
        metric.CloseMargin,metric.CloseSize,metric.CloseSize,"",self,MAC_TasksWindow.close)
    self.closeButton:initialise();self.closeButton:setDisplayBackground(false)
    self.closeButton.prerender=function(button) if button.updateTooltip then button:updateTooltip() end end
    self.closeButton.render=function() end;self:addChild(self.closeButton)
    Tasks.attach(self)
    Mainline.attach(self)
    Theme.CreateNavigation(self,{{id="daily",label=tx("Daily",getText("IGUI_MewrenTasks_Daily"))},
        {id="main",label=tx("Main",getText("IGUI_MewrenTasks_Main"))}})
    Journal.navigation(self)
    self.navButtons.daily.macHasNotification=Tasks.hasClaimableRewards
    self.navButtons.main.macHasNotification=Mainline.hasClaimableRewards
end
function MAC_TasksWindow:selectSection(section,restoreOnly)
    if section~="daily" and section~="main" then return end
    self.section=section;saveSection(section);Theme.SelectNavigation(self,section)
    if self.tasksView then self.tasksView:clearFeedback();self.tasksView.selected=nil;self.tasksView.document.offset=0;self.tasksView:rebuild() end
    if self.tasksView then self.tasksView:setVisible(section~="main") end
    if self.mainlineView then self.mainlineView:setVisible(section=="main");self.mainlineView:stopDrag() end
    if not restoreOnly then
        if section=="main" then Mainline.request(true) else Tasks.request() end
    end
end
function MAC_TasksWindow:close()
    saveSection(self.section)
    if self.tasksView then self.tasksView:clearFeedback();self.tasksView:stopDrag();self.tasksView.document:clearRichText() end
    if self.mainlineView then self.mainlineView:stopDrag();self.mainlineView.document:clearRichText();self.mainlineView.list:clearRichText() end
    self:setVisible(false);self:removeFromUIManager();C.tasksWindow=nil
end
function MAC_TasksWindow:prerender()
    ISPanel.prerender(self);self.macBodyDrawing=false
    Journal.shell(self)
    self.macBodyDrawing=true
    -- Child views render the selected section.
    self.macBodyDrawing=false
end
function C.openTasks()
    if C.isTasksOpen() then C.tasksWindow:close();return end
    local window=MAC_TasksWindow:new()
    window:initialise();window:instantiate();window:createChildren();window:addToUIManager()
    C.tasksWindow=window
    window:selectSection(window.section,true)
    Tasks.request();Mainline.request()
end
function C.isTasksOpen()
    return C.tasksWindow~=nil and C.tasksWindow:getIsVisible()
end
