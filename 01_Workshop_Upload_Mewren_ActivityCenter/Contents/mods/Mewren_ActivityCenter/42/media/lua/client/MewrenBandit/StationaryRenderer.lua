if isServer() then return end
require "ISUI/ISUI3DModel"
local N=require "MewrenBandit/API"
local Appearance=require "MewrenBandit/StationaryAppearance"
local Mode=N.Stationary
local R={views={}}
N.StationaryRenderer=R
local function key(i,id)return tostring(i)..":"..id end
local function token(e)
    return table.concat({tostring(e.appearanceRevision or 0),tostring(e.female),tostring(e.name)},":")
end
local function dispose(state)
    if state.widget and state.widget.javaObject then
        state.widget:setVisible(false)
        if state.added then state.widget:removeFromUIManager() end
    end
    state.widget=nil;state.descriptor=nil;state.configured=false;state.visible=false
    state.added=false
end
function R.Reset()
    for _,state in pairs(R.views) do dispose(state) end
    R.views={}
end
function R.Reconcile(entries)
    for id,state in pairs(R.views) do
        local e=entries[state.id]
        if not e or state.token~=token(e) then dispose(state);R.views[id]=nil end
    end
end
function R.IsReady(i,id)
    local state=R.views[key(i,id)]
    return state and state.configured==true and state.visible==true or false
end
local function noMouse()return false end
local function create(state,e,now)
    if now<(state.nextAttempt or 0) then return false end
    state.nextAttempt=now+Mode.retryMS
    local ok,why=pcall(function()
        local desc=Appearance.Build(e)
        local w=ISUI3DModel:new(0,0,Mode.modelWidth,Mode.modelHeight)
        state.widget=w;state.descriptor=desc
        w:initialise();w:instantiate()
        -- These are the vanilla CharacterCreationAvatar/ISUI3DModel interfaces.
        w:setSurvivorDesc(desc);w:setState("idle");w:setDirection(IsoDirections.S)
        w:setIsometric(true);w:setDoRandomExtAnimations(false)
        w:setZoom(Mode.modelZoom);w:setYOffset(0)
        w:setWantMouseEvents(false);w:setAlwaysOnTop(false)
        w.onMouseDown=noMouse;w.onMouseUp=noMouse;w.onMouseMove=noMouse
        w.onMouseMoveOutside=noMouse;w.onMouseUpOutside=noMouse;w.onMouseWheel=noMouse
        w:setVisible(false);w:addToUIManager();state.added=true;w:backMost()
        state.direction=IsoDirections.S;state.configured=true
    end)
    if not ok then
        dispose(state)
        print("[WinterHomeNPC] STATIONARY_MODEL_RETRY service="..e.id
            .." delayMs="..Mode.retryMS.." reason="..tostring(why))
        return false
    end
    print("[WinterHomeNPC] STATIONARY_MODEL_SUBMITTED service="..e.id
        .." humanDescriptor=true carrier=none (native rendering still requires ingame acceptance)")
    return true
end
local function facing(e)
    local p=e.position;local target=e.facing
    if not target then return IsoDirections.S end
    local dx,dy=target.x-p.x,target.y-p.y
    local ax,ay=math.abs(dx),math.abs(dy)
    if ax+ay<0.0001 then return IsoDirections.S end
    if ax>ay*2.414214 then return dx>0 and IsoDirections.E or IsoDirections.W end
    if ay>ax*2.414214 then return dy>0 and IsoDirections.S or IsoDirections.N end
    if dx>0 then return dy>0 and IsoDirections.SE or IsoDirections.NE end
    return dy>0 and IsoDirections.SW or IsoDirections.NW
end
function R.Draw()
    -- Per-frame work is camera projection/drawing, not AI, health, or recovery.
    -- Iterate only the small service snapshot; never fetch a zombie/world list.
    for _,state in pairs(R.views) do
        state.visible=false
        if state.widget then state.widget:setVisible(false) end
    end
    if not isIngameState() or not N.Client then return end
    local now=getTimestampMs()
    for i=0,getNumActivePlayers()-1 do
        local player=getSpecificPlayer(i)
        if player and not player:isDead() then
            local zoom=math.max(0.1,getCore():getZoom(i))
            local left,top=getPlayerScreenLeft(i),getPlayerScreenTop(i)
            local right,bottom=left+getPlayerScreenWidth(i),top+getPlayerScreenHeight(i)
            for id,e in pairs(N.Client.entries) do
                local body=N.Client.Body(e);local square=body and body:getSquare()
                if e.logicalReady and square and square:isCanSee(i) and N.Near(player,e.position,Mode.radius) then
                    local p=e.position
                    local width,height=Mode.modelWidth/zoom,Mode.modelHeight/zoom
                    local x=isoToScreenX(i,p.x,p.y,p.z)-width/2
                    local y=isoToScreenY(i,p.x,p.y,p.z)-height*Mode.footFraction
                    -- Keep a split-screen model wholly inside its own viewport.
                    if x>=left and y>=top and x+width<=right and y+height<=bottom then
                        local k=key(i,id);local state=R.views[k]
                        if not state then state={id=id,token=token(e)};R.views[k]=state end
                        if state.configured or create(state,e,now) then
                            local w=state.widget
                            w:setX(x);w:setY(y);w:setWidth(width);w:setHeight(height)
                            local dir=facing(e)
                            if dir~=state.direction then w:setDirection(dir);state.direction=dir end
                            w:setVisible(true);state.visible=true
                        end
                    end
                end
            end
        end
    end
end
Events.OnPreUIDraw.Add(R.Draw)
return R
