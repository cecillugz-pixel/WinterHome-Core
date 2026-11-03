-- Observe real execution, preserving the original functions and return values.
require "MewrenActivity/Events/MACE_Behavior"
MACE_BehaviorHooks = MACE_BehaviorHooks or {}
local H = MACE_BehaviorHooks
local B = MACE_Behavior
local unpackArgs = unpack or table.unpack
local wrapped = setmetatable({},{__mode="k"})
local active = setmetatable({},{__mode="k"})
local repairActive = setmetatable({},{__mode="k"})
local craftingActive = setmetatable({},{__mode="k"})
local warnings = {}
local pendingRebuild = {}
local pendingOrder,pendingCursor={},1
local rebuildSequence = 0
local function pack(...) return {n=select("#",...),...} end
local function warn(key,message)
    if warnings[key] then return end
    warnings[key]=true
    print("[MewrenActivityEvents] Behavior hook: "..message)
end
local function authority() return not (isClient and isClient()) end
local function interested(kind,identifier)
    if not authority() then return false end
    -- The bus is loaded by authoritative server modules. Standalone test
    -- harnesses still support the historical direct-module fallback.
    if MAC_ActionCore then return MAC_ActionCore.hasInterest(kind,identifier) end
    return (MACE_Server and MACE_Server.hasBehaviorInterest(kind,identifier))
        or (MAT_Server and MAT_Server.hasBehaviorInterest(kind,identifier))
end
local function emit(player,kind,id,amount)
    if not authority() or amount<=0 then return end
    if MAC_ActionCore then return MAC_ActionCore.recordBehavior(player,kind,id,amount) end
    -- Fallback only before the authoritative action bus has loaded.
    for _,server in ipairs({MACE_Server or false,MAT_Server or false}) do
        if server then
            local ok,err=pcall(server.recordBehavior,player,kind,id,amount)
            if not ok then warn(kind,"count failed: "..tostring(err)) end
        end
    end
end
local function replace(class,name,factory)
    if not class or not class[name] or wrapped[class[name]] then return end
    local replacement=factory(class[name])
    wrapped[replacement]=true
    class[name]=replacement
end
local function repairCall(player,part,fn,...)
    if not part or repairActive[part] or not interested("VEHICLE_REPAIR") then return fn(...) end
    repairActive[part]=true
    local before=part:getCondition()
    local installed=part:getInventoryItem()
    local result=pack(pcall(fn,...))
    repairActive[part]=nil
    if not result[1] then error(result[2]) end
    -- An installation/replacement is not restoration of the same part item.
    if installed==part:getInventoryItem() then
        emit(player,"VEHICLE_REPAIR",part:getId(),math.max(0,part:getCondition()-before))
    end
    return unpackArgs(result,2,result.n)
end
H.observeRepair = repairCall

local function craftMethod(original)
    return function(self,...)
        if active[self] or not self.logic or not interested("CRAFT_RECIPE") then return original(self,...) end
        local id=B.recipeId(self.craftRecipe)
        if not id or not interested("CRAFT_RECIPE",id) then return original(self,...) end
        local logic=self.logic
        local successes=0
        -- Scoped forwarding proxy observes the boolean returned by the Java operation.
        -- It is removed immediately; outputs, callbacks and material handling remain in original().
        local proxy=setmetatable({},{__index=function(_,key)
            if key=="performCurrentRecipe" then return function(_, ...)
                local result=pack(logic:performCurrentRecipe(...))
                if result[1]==true then successes=successes+1 end
                return unpackArgs(result,1,result.n)
            end end
            -- Kahlua exposes Java methods as callable values. Do not decide whether
            -- to bind the Java receiver using host Lua's type(value)=="function".
            -- This proxy covers logic METHOD access in performRecipe; all calls
            -- continue to use the original Java logic as their receiver.
            local method=function(_,...) return logic[key](logic,...) end
            rawset(_,key,method)
            return method
        end})
        active[self]=true
        craftingActive[self.character]=true
        self.logic=proxy
        local result=pack(pcall(original,self,...))
        self.logic=logic
        active[self]=nil
        craftingActive[self.character]=nil
        if not result[1] then error(result[2]) end
        if successes>0 then emit(self.character,"CRAFT_RECIPE",id,successes) end
        return unpackArgs(result,2,result.n)
    end
end
local function magazineMethod(original)
    return function(self,event,...)
        if event~="InsertBullet" or active[self] or not self.magazine or not interested("MAGAZINE_LOAD") then
            return original(self,event,...)
        end
        local magazine=self.magazine
        local before=magazine:getCurrentAmmoCount()
        active[self]=true
        local result=pack(pcall(original,self,event,...))
        active[self]=nil
        if not result[1] then error(result[2]) end
        if magazine==self.magazine then
            emit(self.character,"MAGAZINE_LOAD",magazine:getFullType(),
                math.max(0,magazine:getCurrentAmmoCount()-before))
        end
        return unpackArgs(result,2,result.n)
    end
end
local function repairMethod(field)
    return function(original)
        return function(self,...) return repairCall(self.character,self[field],original,self,...) end
    end
end
local function installMethod(class,name,factory)
    -- B42 uses the declared parameter names of .new to serialize action fields.
    -- A generic (self, ...) constructor wrapper loses that network contract even
    -- when it forwards all arguments locally. Never replace action constructors.
    -- Startup lifecycle events rebind execution methods after normal mod loading.
    replace(class,name,factory)
end
local function installLegacy()
    if not RecipeManager or not RecipeManager.PerformMakeItem then return end
    replace(RecipeManager,"PerformMakeItem",function(original)
        return function(recipe,item,player,...)
            if craftingActive[player] or not interested("CRAFT_RECIPE") then return original(recipe,item,player,...) end
            local result=pack(original(recipe,item,player,...))
            if result[1]~=nil and result[1]~=false then
                emit(player,"CRAFT_RECIPE",B.recipeId(recipe),1)
            end
            return unpackArgs(result,1,result.n)
        end
    end)
end
local function rebuildMethod(original)
    return function(self,...)
        if not sendClientCommand or active[self] then return original(self,...) end
        rebuildSequence=rebuildSequence+1
        local token=tostring(getTimestampMs())..":"..tostring(rebuildSequence)
        local send=sendClientCommand
        active[self]=true
        -- Add correlation metadata to the two original requests; never send a claimed amount.
        sendClientCommand=function(player,module,command,args,...)
            if player==self.character and type(args)=="table" and
                ((module=="vehicle" and command=="repairPart") or (module=="EER_vehicle" and command=="rebuildEngine")) then
                args.nbaRebuildToken=token
            end
            return send(player,module,command,args,...)
        end
        local result=pack(pcall(original,self,...))
        sendClientCommand=send
        active[self]=nil
        if not result[1] then error(result[2]) end
        return unpackArgs(result,2,result.n)
    end
end
function H.installActions()
    -- Counting is authoritative: leave all native CLIENT action methods alone.
    -- Let the game load its action files normally; requiring them during boot
    -- unnecessarily changes their initialization order.
    if not authority() then
        -- VRO's two existing engine commands need only correlation metadata.
        installMethod(ISRebuildEngine,"perform",rebuildMethod)
        return
    end
    installMethod(ISHandcraftAction,"performRecipe",craftMethod)
    installMethod(ISLoadBulletsInMagazine,"animEvent",magazineMethod)
    installMethod(ISFixVehiclePartAction,"complete",repairMethod("vehiclePart"))
    installMethod(ISRepairEngine,"complete",repairMethod("part"))
    installLegacy()
end
function H.reportRuntime()
    if H.runtimeReported then return end
    H.runtimeReported=true
    local side=authority() and ((isServer and isServer()) and "SERVER" or "SINGLEPLAYER") or "CLIENT"
    local craft=ISHandcraftAction and wrapped[ISHandcraftAction.performRecipe] or false
    local magazine=ISLoadBulletsInMagazine and wrapped[ISLoadBulletsInMagazine.animEvent] or false
    local repair=ISFixVehiclePartAction and wrapped[ISFixVehiclePartAction.complete] or false
    print("[MewrenActivityEvents] Behavior hooks v0.7.0-beta9 side="..side..
        " craftObserver="..tostring(craft).." magazineObserver="..tostring(magazine)..
        " repairObserver="..tostring(repair)..
        " vroBeforeObserver="..tostring(H.vroBeforeRegistered==true)..
        " vroAfterObserver="..tostring(H.vroAfterRegistered==true).." constructors=untouched")
end

local function token(args)
    return type(args.nbaRebuildToken)=="string" and #args.nbaRebuildToken<=80 and args.nbaRebuildToken or nil
end
-- Shared Lua loads before server Lua in B42. Register a read-only "before"
-- listener here; register "after" only once the server handlers have loaded.
-- Event.trigger invokes callbacks in registration order. Never require VRO's
-- server files from shared Lua or replace Events.OnClientCommand.Add/Remove.
local commandRoutes = {
    VRO_vehicle={doFix={vehicle="vehicleId"}},
    EER_vehicle={rebuildEngine={vehicle="vehicleId",part="Engine",rebuild=true}},
    ELR_vehicle={repairLightbar={vehicle="vehicle",part="lightbar"}},
    EHR_vehicle={repairHeater={vehicle="vehicle",part="Heater"}},
    vehicle={repairPart={vehicle="vehicle",part="Engine",sync=true}},
}
local commandSamples = setmetatable({},{__mode="k"})
local function routeFor(module,command)
    local routes=commandRoutes[module]
    return routes and routes[command]
end
local function beforeCommand(module,command,player,args)
    local route=routeFor(module,command)
    if not route or not player or type(args)~="table" or not interested("VEHICLE_REPAIR") then return end
    if route.sync and (not token(args) or args.part~="Engine") then return end
    if type(args[route.vehicle])~="number" then return end
    local vehicle=getVehicleById(args[route.vehicle])
    local part=vehicle and vehicle:getPartById(route.part or args.partId or args.part)
    if not part then return end
    local stack=commandSamples[args] or {}
    commandSamples[args]=stack
    stack[#stack+1]={route=route,player=player,part=part,item=part:getInventoryItem(),
        before=part:getCondition()}
end
local function afterCommand(module,command,player,args)
    if type(args)~="table" then return end
    local stack=commandSamples[args]
    if not stack then return end
    local sample=stack[#stack]
    if not sample or sample.route~=routeFor(module,command) or sample.player~=player then return end
    stack[#stack]=nil
    if #stack==0 then commandSamples[args]=nil end
    local part=sample.part
    if sample.item~=part:getInventoryItem() then return end
    local gain=math.max(0,part:getCondition()-sample.before)
    if sample.route.sync then
        -- Defer the tagged native sync half until VRO's rebuild request arrives.
        if gain>0 then
            local key=player:getUsername()
            local prior=pendingOrder[pendingCursor]
            if prior and pendingRebuild[prior.key]==prior.value then pendingRebuild[prior.key]=nil end
            local value={part=part,token=token(args),gain=gain,at=getTimestampMs(),item=sample.item}
            pendingRebuild[key]=value
            pendingOrder[pendingCursor]={key=key,value=value}
            pendingCursor=pendingCursor%128+1
        end
        return
    end
    if sample.route.rebuild then
        -- Resolve exactly once per event, after ALL original handlers. Unrelated
        -- handlers must not consume the pending first half of an engine repair.
        local key=player:getUsername()
        local prior=pendingRebuild[key]
        pendingRebuild[key]=nil
        if prior and prior.part==part and prior.token==token(args) and prior.item==sample.item
            and getTimestampMs()>=prior.at and getTimestampMs()-prior.at<=10000 then
            gain=gain+prior.gain
        end
    end
    emit(player,"VEHICLE_REPAIR",part:getId(),gain)
end
local function observer(fn)
    return function(...)
        local ok,err=pcall(fn,...)
        if not ok then warn("vro-observer","VRO observation failed: "..tostring(err)) end
    end
end
local beforeObserver=observer(beforeCommand)
local afterObserver=observer(afterCommand)
local function vroEnabled()
    local mods=getActivatedMods and getActivatedMods()
    return mods and (mods:contains("VehicleRepairOverhaul") or mods:contains("\\VehicleRepairOverhaul"))
end
function H.armVROCommandObserver()
    if not authority() or H.vroBeforeRegistered or not vroEnabled() then return end
    Events.OnClientCommand.Add(beforeObserver)
    H.vroBeforeRegistered=true
end
local function finishVRO()
    if not authority() or not vroEnabled() then return end
    if not H.vroBeforeRegistered then
        warn("vro-before-missing","VRO observer unavailable: shared before-listener was not registered")
        return
    end
    local event=Events.OnClientCommand
    -- A later startup event may have registered more handlers. Move only our
    -- after-listener to the end; every original callback keeps its identity/order.
    if H.vroAfterRegistered then event.Remove(afterObserver) end
    event.Add(afterObserver)
    H.vroAfterRegistered=true
    H.vroInstalled=true
end
function H.installVRO()
    if not authority() or H.vroLifecycleRegistered or not vroEnabled() then return end
    -- Scheduling is not a claim of success. The two registration flags above
    -- become true only after their respective event registration succeeds.
    Events.OnGameBoot.Add(finishVRO)
    Events.OnServerStarted.Add(finishVRO)
    Events.OnGameStart.Add(finishVRO)
    H.vroLifecycleRegistered=true
end
return H
