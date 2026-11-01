if isServer() then return end
local N=require "MewrenBandit/API"
local Appearance=require "MewrenBandit/StationaryAppearance"
local Mode=N.Stationary
local R={views={},posts={}}
N.StationaryRenderer=R

local function token(e)
    return table.concat({tostring(e.appearanceRevision or 0),tostring(e.female),tostring(e.name)},":")
end
local function postKey(p)
    return math.floor(p.x)..":"..math.floor(p.y)..":"..math.floor(p.z)
end
local function displays(square)
    return square and square:getLocalTemporaryObjects() or nil
end
local function detach(state)
    local list=displays(state.square)
    if list and state.model and list:contains(state.model) then list:remove(state.model) end
    if state.model then state.model:setDoRender(false);state.model:setSquare(nil) end
    state.square=nil;state.visible={};state.atlasReady=false
end
local function dispose(state)
    detach(state)
    -- LocalTemporaryObjects are deliberately not world objects. Calling
    -- removeFromWorld() here would touch global object processing for an object
    -- that was never registered there.
    state.model=nil;state.configured=false
end
function R.Reset()
    for _,state in pairs(R.views) do dispose(state) end
    R.views={};R.posts={}
end
local function attached(s)
    local list=displays(s and s.square)
    return list and s.model and list:contains(s.model) or false
end
local function atlasReady(s)
    if not attached(s) then return false end
    local ok,atlas=pcall(function()return s.model:getAtlasTexture()end)
    return ok and atlas~=nil
end
function R.IsReady(i,id)
    local s=R.views[id]
    return s and s.configured and s.visible[i]==true and atlasReady(s) or false
end
local function facing(e)
    local t,p=e.facing,e.position
    if not t or math.abs(t.x-p.x)+math.abs(t.y-p.y)<0.0001 then return math.pi/2 end
    return math.atan2(t.y-p.y,t.x-p.x)
end
-- A mannequin has eight native world directions. Interpolate the angle first,
-- then advance through those directions so interaction never causes one large
-- instantaneous flip.
function R.Turn(current,target,dt)
    local delta=(target-current+math.pi)%(2*math.pi)-math.pi
    local step=Mode.turnRadiansPerSecond*math.max(0,math.min(dt,0.1))
    if math.abs(delta)<=step then return target,false end
    return current+(delta<0 and -step or step),true
end
local function direction(angle)
    return IsoDirections.fromAngle(math.cos(angle),math.sin(angle))
end
local function bindPosition(s,e,square)
    local p=e.position
    if s.square~=square then
        local old=displays(s.square)
        if old and old:contains(s.model) then old:remove(s.model) end
        s.model:setSquare(square);s.square=square
    end
    local list=displays(square)
    if not list:contains(s.model) then list:add(s.model) end
    s.x=p.x;s.y=p.y;s.z=p.z
end
local function configure(s,e,square)
    local desc=Appearance.Build(e)
    local model=s.model
    if not model then
        if s.constructorAttempted then error("native static model constructor failed; restart required before another allocation") end
        s.constructorAttempted=true
        local spriteName=desc:isFemale() and "location_shop_mall_01_65" or "location_shop_mall_01_68"
        local sprite=getSprite(spriteName)
        if not sprite then error("native mannequin sprite unavailable: "..spriteName) end
        -- IsoMannequin is a non-character IsoObject. It has no health, AI,
        -- player slot, network ID, input update or combat hooks.
        model=IsoMannequin.new(getCell(),square,sprite);s.model=model;s.square=square
        local apiOK,apiWhy=pcall(function()return model:getAtlasTexture()end)
        if not apiOK then error("native mannequin atlas API unavailable: "..tostring(apiWhy)) end
    end
    -- Reset the SAME model to a known human base, then copy the saved native
    -- HumanVisual and clothing visuals used by the existing appearance editor.
    model:setMannequinScriptName(desc:isFemale() and "FemaleWhite01" or "MaleWhite01")
    model:getHumanVisual():copyFrom(desc:getHumanVisual())
    local itemVisuals=ItemVisuals.new();desc:getItemVisuals(itemVisuals)
    model:getWornItems():setFromItemVisuals(itemVisuals)
    s.angle=s.angle or facing(e);s.direction=direction(s.angle)
    model:rotate(s.direction)
    model:setDoRender(true)
    s.token=token(e);s.configured=true;s.lastFrame=getTimestampMs();s.atlasReady=false;s.atlasWaitingSince=nil
end
local function failure(s,why)
    detach(s);s.configured=false;s.nextAttempt=getTimestampMs()+Mode.retryMS
    print("[WinterHomeNPC] WORLD_PROP_RETRY service="..s.id.." delayMs="..Mode.retryMS.." reason="..tostring(why))
end
local function ensure(e)
    if not isIngameState() or not getSpecificPlayer(0) or not e.logicalReady then return end
    local p=e.position
    local square=getCell():getGridSquare(math.floor(p.x),math.floor(p.y),p.z)
    if not square then return end
    local s=R.views[e.id]
    if not s then s={id=e.id,visible={}};R.views[e.id]=s end
    if s.configured and s.token==token(e) then
        local ok,why=pcall(function()bindPosition(s,e,square)end)
        if not ok then failure(s,why) end
        return
    end
    if getTimestampMs()<(s.nextAttempt or 0) then return end
    local ok,why=pcall(function()configure(s,e,square);bindPosition(s,e,square)end)
    if not ok then failure(s,why);return end
    print("[WinterHomeNPC] WORLD_PROP_SUBMITTED service="..e.id.." renderer=mannequin temporary=true character=false (native acceptance pending)")
end
function R.Reconcile(entries)
    R.posts={}
    for id,s in pairs(R.views) do if not entries[id] then dispose(s);R.views[id]=nil end end
    for id,e in pairs(entries) do
        local k=postKey(e.position);R.posts[k]=R.posts[k] or {};R.posts[k][id]=true
        ensure(e)
    end
end
function R.Recover()
    if not N.Client then return end
    local now=getTimestampMs()
    for id,e in pairs(N.Client.entries) do
        local s=R.views[id]
        if s and s.configured and s.atlasWaitingSince
            and now-s.atlasWaitingSince>=Mode.retryMS then
            -- Rebuild the SAME prop once per minute if the native body atlas
            -- never completes. Do not create another model to hide the failure.
            s.configured=false;s.nextAttempt=0
            print("[WinterHomeNPC] WORLD_PROP_REPAIR service="..id.." reason=atlasPending sameObject=true")
        end
        ensure(e)
    end
end
function R.OnSquare(square)
    local ids=R.posts[postKey({x=square:getX(),y=square:getY(),z=square:getZ()})]
    if ids and N.Client then for id in pairs(ids) do local e=N.Client.entries[id];if e then ensure(e) end end end
end
function R.Draw()
    if not isIngameState() or not N.Client then return end
    local now=getTimestampMs()
    for id,s in pairs(R.views) do
        local e=N.Client.entries[id]
        if e and s.configured then
            local ok,why=pcall(function()
                local p=e.position
                local square=e.logicalReady and getCell():getGridSquare(math.floor(p.x),math.floor(p.y),p.z)
                if not square then detach(s);s.lastFrame=now;return end
                if s.square~=square or s.x~=p.x or s.y~=p.y or s.z~=p.z then bindPosition(s,e,square) end
                local model=s.model;local visible=false
                for i=0,getNumActivePlayers()-1 do
                    local player=getSpecificPlayer(i)
                    local show=player and not player:isDead() and square:isCanSee(i) and N.Near(player,p,Mode.radius) or false
                    s.visible[i]=show;visible=visible or show
                    model:setAlpha(i,show and 1 or 0);model:setTargetAlpha(i,show and 1 or 0)
                end
                model:setDoRender(visible)
                local dt=(now-(s.lastFrame or now))/1000;s.lastFrame=now
                if visible and not isGamePaused() then
                    s.angle=R.Turn(s.angle,facing(e),dt)
                    local nextDirection=direction(s.angle)
                    if nextDirection~=s.direction then
                        s.direction=nextDirection;model:rotate(nextDirection);s.atlasReady=false
                    end
                end
                s.atlasReady=visible and atlasReady(s) or false
                if s.atlasReady or not visible then
                    s.atlasWaitingSince=nil
                elseif not s.atlasWaitingSince then
                    s.atlasWaitingSince=now
                end
            end)
            if not ok then failure(s,why) end
        end
    end
end

-- A single native map prop per service, shared by all split-screen cameras.
-- LocalTemporaryObjects are rendered with map depth/lighting but are neither
-- persisted nor registered as characters. Recovery only reattaches this object.
Events.OnTick.Add(R.Draw)
Events.LoadGridsquare.Add(R.OnSquare)
Events.EveryOneMinute.Add(R.Recover)
Events.OnDisconnect.Add(R.Reset)
Events.OnMainMenuEnter.Add(R.Reset)
return R
