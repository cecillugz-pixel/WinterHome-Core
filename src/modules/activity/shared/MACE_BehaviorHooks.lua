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
-- Survivor Handbook V3.2 minimal server-side action hooks (zero polling; verified commit results only).
-- Routed through MAC_HandbookBridge -> real MAC_ActionCore.publishEvent.
local function installHandbookServerHooks()
    if not authority() or H.handbookHooksInstalled then return end
    H.handbookHooksInstalled = true

    local function push(source, player, evType, extra)
        if not player then return end
        local ok, bridge = pcall(require, "MewrenActivity/MAC_HandbookBridge")
        if ok and bridge and type(bridge.emit) == "function" then
            pcall(bridge.emit, source, player, evType, extra)
        end
    end

    local function squareObjectCount(sq)
        if not sq or not sq.getObjects then return 0 end
        local objs = sq:getObjects()
        return (objs and objs.size and objs:size()) or 0
    end

    -- 1. B42 Building (Ch 7 wooden wall / crate, Ch 10 gunsmith bench): verify square object actually added
    if ISBuildIsoEntity and type(ISBuildIsoEntity.create) == "function" and not ISBuildIsoEntity._whHbWrapped then
        local origCreate = ISBuildIsoEntity.create
        ISBuildIsoEntity._whHbWrapped = true
        function ISBuildIsoEntity:create(x, y, z, north, sprite)
            local cell = getCell and getCell() or nil
            local sq = cell and cell.getGridSquare and cell:getGridSquare(x, y, z) or nil
            local beforeCount = squareObjectCount(sq)
            local res = origCreate(self, x, y, z, north, sprite)
            local afterSq = (cell and cell.getGridSquare and cell:getGridSquare(x, y, z)) or self.sq or sq
            local afterCount = squareObjectCount(afterSq)
            local ch = self.character
            if ch and afterSq and afterCount > beforeCount then
                local entityName = (self.objectInfo and self.objectInfo.getName and self.objectInfo:getName()) or ""
                local recipeName = (self.craftRecipe and self.craftRecipe.getName and self.craftRecipe:getName()) or ""
                push("building", ch, "BUILD_ENTITY", { entity = entityName, recipe = recipeName })
            end
            return res
        end
    end

    -- 2. Vanilla Vehicle Refueling (Ch 3-04): require explicit complete() == true and fuel increase when readable
    for _, clsName in ipairs({ "ISAddGasolineToVehicle", "ISRefuelFromGasPump" }) do
        local cls = _G[clsName]
        if cls and type(cls.complete) == "function" and not cls._whHbWrapped then
            local origComplete = cls.complete
            cls._whHbWrapped = true
            function cls:complete()
                local part = self.part
                local beforeAmt = part and part.getContainerContentAmount and tonumber(part:getContainerContentAmount()) or nil
                local ok = origComplete(self)
                local afterAmt = part and part.getContainerContentAmount and tonumber(part:getContainerContentAmount()) or nil
                local fuelIncreased = (beforeAmt == nil or afterAmt == nil) or (afterAmt > beforeAmt)
                if ok == true and fuelIncreased and self.character then
                    push("fuel", self.character, "VEHICLE_REFUELED", { method = clsName })
                end
                return ok
            end
        end
    end

    -- 3. Vanilla B42 Farming seed & harvest (Ch 8-01, 8-06)
    -- Prefer B42 ISSeedActionNew / ISHarvestPlantAction when present; guard SFarmingSystem fallback with state change.
    local hookedSeedAction = false
    if ISSeedActionNew and type(ISSeedActionNew.complete) == "function" and not ISSeedActionNew._whHbWrapped then
        local origSeedComplete = ISSeedActionNew.complete
        ISSeedActionNew._whHbWrapped = true
        hookedSeedAction = true
        function ISSeedActionNew:complete()
            local ok = origSeedComplete(self)
            if ok == true and self.character then
                push("farming", self.character, "CROP_PLANTED", { seed = tostring(self.typeOfSeed or "") })
            end
            return ok
        end
    end
    local hookedHarvestAction = false
    if ISHarvestPlantAction and type(ISHarvestPlantAction.complete) == "function" and not ISHarvestPlantAction._whHbWrapped then
        local origHarvestComplete = ISHarvestPlantAction.complete
        ISHarvestPlantAction._whHbWrapped = true
        hookedHarvestAction = true
        function ISHarvestPlantAction:complete()
            local ok = origHarvestComplete(self)
            if ok == true and self.character then
                push("farming", self.character, "CROP_HARVESTED", {})
            end
            return ok
        end
    end
    if not hookedSeedAction and SFarmingSystem and type(SFarmingSystem.seed) == "function" and not SFarmingSystem._whHbSeedWrapped then
        local origSeed = SFarmingSystem.seed
        SFarmingSystem._whHbSeedWrapped = true
        function SFarmingSystem:seed(luaObject, typeOfSeed, skill, player)
            local beforeState = luaObject and luaObject.state or nil
            local res = origSeed(self, luaObject, typeOfSeed, skill, player)
            local afterState = luaObject and luaObject.state or nil
            if player and afterState == "seeded" and beforeState ~= "seeded" then
                push("farming", player, "CROP_PLANTED", { seed = tostring(typeOfSeed or "") })
            end
            return res
        end
    end
    if not hookedHarvestAction and SFarmingSystem and type(SFarmingSystem.harvest) == "function" and not SFarmingSystem._whHbHarvestWrapped then
        local origHarvest = SFarmingSystem.harvest
        SFarmingSystem._whHbHarvestWrapped = true
        function SFarmingSystem:harvest(luaObject, player)
            local hadVeg = luaObject and (luaObject.hasVegetable == true or (tonumber(luaObject.nbOfVeg) or 0) > 0) or false
            local res = origHarvest(self, luaObject, player)
            local nowEmpty = luaObject and (luaObject.hasVegetable ~= true or (tonumber(luaObject.nbOfVeg) or 0) == 0) or false
            if player and hadVeg and nowEmpty then
                push("farming", player, "CROP_HARVESTED", {})
            end
            return res
        end
    end

    -- 4. Animal butcher (Ch 8-06): ISButcherAnimal:complete explicitly returns true on success
    if ISButcherAnimal and type(ISButcherAnimal.complete) == "function" and not ISButcherAnimal._whHbWrapped then
        local origButcher = ISButcherAnimal.complete
        ISButcherAnimal._whHbWrapped = true
        function ISButcherAnimal:complete()
            local ok = origButcher(self)
            if ok == true and self.character then
                push("animal", self.character, "ANIMAL_BUTCHERED", {})
            end
            return ok
        end
    end

    -- 5. Firearm Reload & Attachment Install (Ch 9-02, 9-04): verify actual ammo count increase / complete == true
    if ISReloadWeaponAction and type(ISReloadWeaponAction.loadAmmo) == "function" and not ISReloadWeaponAction._whHbWrapped then
        local origLoad = ISReloadWeaponAction.loadAmmo
        ISReloadWeaponAction._whHbWrapped = true
        function ISReloadWeaponAction:loadAmmo()
            local gun = self.gun
            local beforeAmmo = gun and gun.getCurrentAmmoCount and tonumber(gun:getCurrentAmmoCount()) or nil
            local res = origLoad(self)
            local afterAmmo = gun and gun.getCurrentAmmoCount and tonumber(gun:getCurrentAmmoCount()) or nil
            if self.character and beforeAmmo ~= nil and afterAmmo ~= nil and afterAmmo > beforeAmmo then
                push("firearm", self.character, "FIREARM_RELOADED", { delta = afterAmmo - beforeAmmo })
            end
            return res
        end
    end
    if ISUpgradeWeapon and type(ISUpgradeWeapon.complete) == "function" and not ISUpgradeWeapon._whHbWrapped then
        local origUp = ISUpgradeWeapon.complete
        ISUpgradeWeapon._whHbWrapped = true
        function ISUpgradeWeapon:complete()
            local ok = origUp(self)
            if ok == true and self.character then
                push("firearm", self.character, "FIREARM_ATTACHMENT_INSTALLED", {})
            end
            return ok
        end
    end
end
if Events and Events.OnServerStarted then Events.OnServerStarted.Add(installHandbookServerHooks) end
if Events and Events.OnGameStart then Events.OnGameStart.Add(installHandbookServerHooks) end
H.installHandbookServerHooks = installHandbookServerHooks
return H

