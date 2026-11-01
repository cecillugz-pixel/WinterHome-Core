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
local function detach(state)
    local a=state.actor
    if a then
        a:setDoRender(false);a:setSceneCulled(true);a:removeFromSquare()
    end
    state.square=nil;state.culled=true;state.visible={}
end
local function dispose(state)
    detach(state)
    if state.actor then state.actor:removeFromWorld() end
    state.actor=nil;state.configured=false
end
function R.Reset()
    for _,state in pairs(R.views) do dispose(state) end
    R.views={};R.posts={}
end
local function attached(s)
    return s and s.actor and s.square
        and s.square:getStaticMovingObjects():contains(s.actor)
end
function R.IsReady(i,id)
    local s=R.views[id]
    return s and s.configured and s.visible[i]==true and attached(s)
        and s.actor:hasActiveModel() or false
end
local function facing(e)
    local t,p=e.facing,e.position
    if not t or math.abs(t.x-p.x)+math.abs(t.y-p.y)<0.0001 then return math.pi/2 end
    return math.atan2(t.y-p.y,t.x-p.x)
end
-- This is animation work on our own small display registry, never AI/recovery
-- polling. Wrap at +/-pi so turning across north takes the shortest path.
function R.Turn(current,target,dt)
    local delta=(target-current+math.pi)%(2*math.pi)-math.pi
    local step=Mode.turnRadiansPerSecond*math.max(0,math.min(dt,0.1))
    if math.abs(delta)<=step then return target,false end
    return current+(delta<0 and -step or step),true
end
local function bindPosition(s,e,square)
    local a,p=s.actor,e.position
    if s.square~=square or s.x~=p.x or s.y~=p.y or s.z~=p.z then
        a:removeFromSquare()
        a:setX(p.x);a:setY(p.y);a:setZ(p.z)
        a:setLastX(p.x);a:setLastY(p.y);a:setLastZ(p.z)
        a:setNextX(p.x);a:setNextY(p.y)
        a:setCurrent(square);a:setSquare(square)
        s.square=square;s.x=p.x;s.y=p.y;s.z=p.z
    end
    -- Keep this carrier in the square's native character render pass without
    -- registering it in IsoCell's simulated/networked moving-object scheduler.
    local displays=square:getStaticMovingObjects()
    if not displays:contains(a) then displays:add(a) end
end
local function configure(s,e)
    local desc=Appearance.Build(e)
    local a=s.actor
    if not a then
        if s.constructorAttempted then error("native constructor failed; restart required before another allocation") end
        -- B42 IsoGameCharacter's (0,0,0) constructor deliberately does NOT add
        -- the object to IsoCell's simulation/scheduler. Never construct at the
        -- saved position: a normal IsoPlayer update includes input/network AI.
        s.constructorAttempted=true
        a=IsoPlayer.new(getCell(),desc,0,0,0);s.actor=a
        if a:isLocalPlayer() or getCell():getObjectList():contains(a)
            or getCell():getAddList():contains(a) then
            s.unsupported=true;a:removeFromWorld()
            error("native display constructor registered a simulated/local player")
        end
        a:removeFromSquare()
        a:getHumanVisual():copyFrom(desc:getHumanVisual())
    else
        -- Initialization failures and appearance edits repair the SAME display.
        a:getInventory():clear();a:setDescriptor(desc);a:setFemale(desc:isFemale())
        a:getHumanVisual():copyFrom(desc:getHumanVisual());a:Dressup(desc)
        a:resetModelNextFrame()
    end
    -- Re-apply the complete display contract even after a partial failure.
    -- Do not attach AIComponent with setNpc(): this object is a render carrier,
    -- not a simulated NPC. It never joins player slots, network maps or updates.
    a:setBlockMovement(true);a:setIgnoreMovement(true)
    a:setSolid(false);a:setCollidable(false);a:setShootable(false)
    -- Only this freshly allocated display has these flags. There are no
    -- hit hooks, world scans, health writes or changes to an existing actor.
    a:setNoDamage(true);a:setInvulnerable(true)
    s.angle=s.angle or facing(e)
    a:setTargetAndCurrentDirection(math.cos(s.angle),math.sin(s.angle))
    s.token=token(e);s.configured=true;s.lastFrame=getTimestampMs()
end
local function failure(s,why)
    detach(s);s.configured=false;s.nextAttempt=getTimestampMs()+Mode.retryMS
    print("[WinterHomeNPC] WORLD_DISPLAY_RETRY service="..s.id.." delayMs="..Mode.retryMS.." reason="..tostring(why))
end
local function ensure(e)
    if not isIngameState() or not getSpecificPlayer(0) or not e.logicalReady then return end
    local p=e.position
    local square=getCell():getGridSquare(math.floor(p.x),math.floor(p.y),p.z)
    if not square then return end
    local s=R.views[e.id]
    if not s then s={id=e.id,visible={},culled=true};R.views[e.id]=s end
    if s.configured and s.token==token(e) then
        local ok,why=pcall(function()bindPosition(s,e,square)end)
        if not ok then failure(s,why) end
        return
    end
    if s.unsupported then return end
    if getTimestampMs()<(s.nextAttempt or 0) then return end
    local ok,why=pcall(function()configure(s,e);bindPosition(s,e,square)end)
    if not ok then failure(s,why);return end
    print("[WinterHomeNPC] WORLD_DISPLAY_SUBMITTED service="..e.id.." renderer=world playerSlot=false networkRegistered=false (native acceptance pending)")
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
    if N.Client then for _,e in pairs(N.Client.entries) do ensure(e) end end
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
                if s.square~=square or s.x~=p.x or s.y~=p.y or s.z~=p.z then
                    bindPosition(s,e,square)
                end
                local a=s.actor;local visible=false
                for i=0,getNumActivePlayers()-1 do
                    local player=getSpecificPlayer(i)
                    local show=player and not player:isDead() and square:isCanSee(i) and N.Near(player,p,Mode.radius) or false
                    s.visible[i]=show;visible=visible or show
                    a:setAlpha(i,show and 1 or 0);a:setTargetAlpha(i,show and 1 or 0)
                end
                a:setDoRender(visible)
                if s.culled==visible then a:setSceneCulled(not visible);s.culled=not visible end
                local dt=(now-(s.lastFrame or now))/1000;s.lastFrame=now
                if visible and a:hasActiveModel() and not isGamePaused() then
                    local turning
                    s.angle,turning=R.Turn(s.angle,facing(e),dt)
                    a:setTargetAndCurrentDirection(math.cos(s.angle),math.sin(s.angle))
                    a:setVariable("isTurning",turning)
                    -- Actual B42 implementation updates animator/model/light
                    -- only. Do NOT call update/preupdate/postupdate: those run
                    -- player, network, movement and combat simulation.
                    a:updateForServerGui()
                end
            end)
            if not ok then failure(s,why) end
        end
    end
end
-- A single WORLD display per service, shared by all split-screen cameras.
-- No UI model, pixel projection, custom scale or camera-position smoothing.
Events.OnTick.Add(R.Draw)
-- Project Zomboid exposes this legacy event name exactly as LoadGridsquare
-- (lowercase "s", without an "On" prefix). Registering OnLoadGridSquare aborts
-- the whole renderer during client startup.
Events.LoadGridsquare.Add(R.OnSquare)
Events.EveryOneMinute.Add(R.Recover)
Events.OnDisconnect.Add(R.Reset)
Events.OnMainMenuEnter.Add(R.Reset)
return R
