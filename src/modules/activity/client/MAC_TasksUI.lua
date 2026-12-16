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
    -- One scale for the entire handbook. Above 1440p only the shared
    -- high-resolution curve continues growing (1.30x at 2160p).
    local fit=require("MewrenUI/ResolutionScale").fit(1672,941,sw,sh)
    local relative=math.min(sw/1920,sh/1080)
    local scale=.85*fit*math.max(1,math.min(4/3,relative))
    local width=math.floor(1672*scale+.5);local height=math.floor(941*scale+.5)
    local o=ISPanel.new(self,math.floor((sw-width)/2),math.floor((sh-height)/2),width,height)
    o.scale=scale;o.dx=0;o.dy=0;o.bodyOffset=(141-181)*scale
    o.shellMetrics={CloseMargin=Style.px(19,scale),CloseSize=Style.px(50,scale)}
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
    local function image(name,x,y,w,h,a)
        Theme.DrawTexture(self,"UI2/"..name,math.floor(x*u+.5),math.floor(y*u+.5),px(w),px(h),a or 1)
    end
    local function label(key,x,y,maxWidth,size,font,c)
        local text=getText("IGUI_WH_Book"..key)
        local height=size*u
        height=height*math.min(1,px(maxWidth)/math.max(1,Style.width(text,font,height)))
        Style.text(self,text,px(x),px(y)+(size*u-height)/2,font,c,height,true)
    end
    self:drawRect(0,0,self.width,self.height,1,.061,.065,.072)
    Theme.DrawTexture(self,"Journal_Header",0,0,self.width,px(124),.93,{r=.89,g=.94,b=1})
    image("Mist",0,0,1672,124)
    image("Body",19,123,1634,793)
    image("Book",47,32,64,64)
    label("Title",133,23,240,47,UIFont.Large,colors.Action)
    label("Kicker",135,74,226,19,UIFont.Small,colors.Text)
    self:drawRect(px(382),px(42),px(1),px(45),.58,.67,.65,.60)
    image("Peak",407,41,45,45,.83)
    label("World",461,36,360,28,UIFont.Medium,colors.Text)
    label("Brand",462,68,360,20,UIFont.Small,colors.Text)
    local v=self.mainlineView
    if v and v.totalTasks and v.totalTasks>0 then
        label("Total",1133,41,350,23,UIFont.Medium,colors.Text)
        Style.text(self,v.totalLabel,px(1506),px(61),UIFont.Medium,colors.Action,23*u,true)
        image("Track",1133,73,353,11)
        if v.totalDone>0 then image("Fill",1133,73,353*v.totalDone/v.totalTasks,11) end
    end
    local close=self.closeButton
    local hover=close.mouseOver==true and close:isMouseOver()
    Theme.DrawTexture(self,"UI2/Close",close.x,close.y,close.width,close.height,hover and 1 or .85)
    image("X",1615,31,26,26,hover and 1 or .76)
    self:drawRectBorder(0,0,self.width,self.height,.7,.20,.21,.22)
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
