-- Shared optional entry layer. Ship this file unchanged in each functional mod.
-- It owns only the launcher UI; gameplay, windows and permissions stay in the caller.
require "ISUI/ISButton"
require "MewrenHUD/MewrenHUD_EntryStyle"
require "MewrenHUD/MewrenHUD_EntryBridge"
MewrenStandaloneEntries = MewrenStandaloneEntries or {}
local E=MewrenStandaloneEntries
if E.API_VERSION then return end
E.API_VERSION=1
E.states={}
local R=MewrenHUDRegistry
local D=MewrenHUDEntryStyle
local function clamp(v,lo,hi) return math.max(lo,math.min(v,hi)) end
local function now() return getTimeInMillis and getTimeInMillis() or getTimestampMs() end
local function screen(p)
    return {w=getPlayerScreenWidth(p),h=getPlayerScreenHeight(p),
        x=getPlayerScreenLeft(p),y=getPlayerScreenTop(p)}
end
local function evaluate(state,key,default)
    local value=state.definition[key]
    if value==nil then return default end
    if type(value)~="function" then return value end
    local ok,result=pcall(value,state.playerNum)
    if not ok then R.warn(state.id..":standalone:"..key,result);return default end
    if result==nil then return default end
    return result
end
local function texture(value) return type(value)=="string" and getTexture(value) or value end
local function alive(state)
    local p=getSpecificPlayer(state.playerNum)
    return p and not p:isDead()
end
local function available(state)
    return alive(state) and evaluate(state,"isVisible",true)~=false
        and (not state.equipped or state.equipped:getIsVisible())
end
local function loadPosition(state)
    if state.positionLoaded then return end
    state.positionLoaded=true;state.position={}
    local reader=getFileReader and getFileReader(state.file,true)
    if not reader then return end
    local line=reader:readLine()
    while line do
        local key,value=line:match("^([%w]+)=(.*)$")
        if key=="x" or key=="y" or key=="screenW" or key=="screenH" then
            local v=tonumber(value)
            if v and v==v and math.abs(v)<100000 then state.position[key]=v end
        end
        line=reader:readLine()
    end
    reader:close()
end
local function place(state,s)
    local pos=state.position
    local x=pos.x or (s.x+s.w-60)
    local y=pos.y or (s.y+s.h-330+56*((state.definition.defaultSlot or 1)-1))
    if pos.screenW and pos.screenH then
        if x+24>pos.screenW/2 then x=x+s.w-pos.screenW end
        if y+24>pos.screenH/2 then y=y+s.h-pos.screenH end
    end
    local button=state.button
    x=clamp(x,s.x,s.x+math.max(0,s.w-button.width))
    y=clamp(y,s.y,s.y+math.max(0,s.h-button.height))
    if button.x~=x then button:setX(x) end
    if button.y~=y then button:setY(y) end
    -- Keep the current geometry in memory; write only after a user drag.
    pos.x,pos.y,pos.screenW,pos.screenH=x,y,s.w,s.h
    state.screen=s
end
local function remember(state)
    local b=state.button;local s=state.screen
    if not b or not s then return end
    local pos=state.position
    pos.x,pos.y,pos.screenW,pos.screenH=b.x,b.y,s.w,s.h
    if not getFileWriter then return end
    local ok,err=pcall(function()
        local writer=getFileWriter(state.file,true,false)
        if not writer then error("entry position writer unavailable") end
        for _,key in ipairs({"x","y","screenW","screenH"}) do
            writer:write(key.."="..tostring(math.floor(pos[key])).."\n")
        end
        writer:close()
    end)
    if not ok then R.warn(state.id..":position",err) end
end
local function action(state,key)
    if not available(state) or evaluate(state,"isEnabled",true)==false then return end
    local fn=state.definition[key]
    if not fn then return end
    local ok,err=pcall(fn,state.playerNum)
    if not ok then R.warn(state.id..":"..key,err) end
end

MewrenStandaloneEntryButton=ISButton:derive("MewrenStandaloneEntryButton")
local B=MewrenStandaloneEntryButton
function B:new(state)
    local button=ISButton.new(self,0,0,48,48,"",nil,nil)
    button.entryState=state;button.moveWithMouse=false
    button:setDisplayBackground(false)
    return button
end
function B:cancelDrag()
    self.downX=nil;self.downY=nil;self.dragMoved=false;self.pressed=false
    self:setCapture(false)
end
function B:onMouseDown(x,y)
    if not self.enable then return true end
    self.downX,self.downY=getMouseX(),getMouseY()
    self.startX,self.startY=self.x,self.y;self.dragMoved=false;self.pressed=true
    self:setCapture(true);return true
end
function B:onMouseMove(dx,dy)
    if not self.downX then return ISButton.onMouseMove(self,dx,dy) end
    local mx,my=getMouseX()-self.downX,getMouseY()-self.downY
    if math.abs(mx)+math.abs(my)>4 then self.dragMoved=true end
    if self.dragMoved then
        local s=self.entryState.screen or screen(self.entryState.playerNum)
        self:setX(clamp(self.startX+mx,s.x,s.x+math.max(0,s.w-self.width)))
        self:setY(clamp(self.startY+my,s.y,s.y+math.max(0,s.h-self.height)))
    end
    return true
end
function B:onMouseMoveOutside(dx,dy)
    if self.downX then return self:onMouseMove(dx,dy) end
    return ISButton.onMouseMoveOutside(self,dx,dy)
end
function B:onMouseUp(x,y)
    if not self.downX then return true end
    local moved=self.dragMoved
    if moved then remember(self.entryState) end
    self:cancelDrag()
    if not moved and x>=0 and y>=0 and x<self.width and y<self.height then
        action(self.entryState,"onClick")
    end
    return true
end
function B:onMouseUpOutside(x,y)
    if self.downX and self.dragMoved then remember(self.entryState) end
    self:cancelDrag();return true
end
function B:onRightMouseUp(x,y)
    action(self.entryState,"onRightClick");return true
end
local function create(state)
    loadPosition(state)
    local b=B:new(state);b:initialise();b:instantiate();b:forceImageSize(36,36)
    state.button=b;place(state,screen(state.playerNum))
    b:setVisible(false);b:addToUIManager()
end
local function remove(state)
    local b=state.button
    if not b then return end
    b:cancelDrag()
    D.forget(b)
    if b.tooltipUI then b.tooltipUI:removeFromUIManager() end
    b:removeFromUIManager();state.button=nil
end
function E.register(id,definition)
    if type(id)~="string" or not id:match("^[%w_]+$") or type(definition)~="table"
            or type(definition.onClick)~="function" then return false end
    local state=E.states[id]
    if state then return state.definition==definition end
    state={id=id,definition=definition,playerNum=definition.playerNum or 0,nextGeometry=0}
    state.file="MewrenHUD_Entry_"..id..".ini"
    state.spec={order=definition.order,playerNum=state.playerNum,
        title=function() return evaluate(state,"title",id) end,
        icon=definition.icon,iconActive=definition.iconActive,
        getIcon=definition.getIcon,appearance=definition.appearance,
        isActive=function() return evaluate(state,"isActive",false) end,
        isEnabled=function() return evaluate(state,"isEnabled",true) end,
        isVisible=function() return available(state) end,
        onClick=function() action(state,"onClick") end,
        onRightClick=definition.onRightClick and function() action(state,"onRightClick") end or nil,
        onManagedChanged=function(managed)
            state.managed=managed
            if state.button then
                state.button:cancelDrag()
                if managed then D.forget(state.button) end
                if managed and state.button.tooltipUI then state.button.tooltipUI:removeFromUIManager() end
                state.button:setVisible(not managed and available(state) or false)
            end
        end}
    E.states[id]=state
    return R.register(id,state.spec)
end
function E.update(time)
    for _,state in pairs(E.states) do
        if alive(state) then
            if not state.button then create(state) end
            if time>=state.nextGeometry then
                local data=getPlayerData(state.playerNum);state.equipped=data and data.equipped
                local s=screen(state.playerNum);local last=state.screen
                if not last or last.x~=s.x or last.y~=s.y or last.w~=s.w or last.h~=s.h then place(state,s) end
                state.nextGeometry=time+250
            end
            local b=state.button
            local visible=not state.managed and available(state) or false
            if b:getIsVisible()~=visible then b:setVisible(visible) end
            if visible then
                local enabled=evaluate(state,"isEnabled",true)~=false
                if b.enable~=enabled then b:setEnable(enabled) end
                local title=evaluate(state,"title",state.id)
                if not state.definition.appearance and b.tooltip~=title then b:setTooltip(title) end
                local active=evaluate(state,"isActive",false)==true
                local icon=evaluate(state,"getIcon",nil)
                if icon==nil then icon=active and state.definition.iconActive or state.definition.icon end
                D.sync(b,state.definition,active,title,state.playerNum)
                if icon~=b.entryIcon then
                    b.entryIcon=icon;b:setImage(texture(icon));b:setTitle(b.image and "" or "?")
                end
            end
        else remove(state) end
    end
end
function E.stop()
    for _,state in pairs(E.states) do
        if state.button and state.button.downX and state.button.dragMoved then remember(state) end
        remove(state);state.equipped=nil;state.nextGeometry=0
    end
end
local nextUpdate=0
Events.OnTick.Add(function()
    local time=now()
    if time>=nextUpdate then nextUpdate=time+100;E.update(time) end
end)
Events.OnGameStart.Add(function() nextUpdate=0 end)
Events.OnCreatePlayer.Add(function(index) if index==0 then nextUpdate=0 end end)
if Events.OnDisconnect then Events.OnDisconnect.Add(E.stop) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(E.stop) end
