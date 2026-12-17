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
local seedActionActive = setmetatable({}, { __mode = "k" })
local harvestActionActive = setmetatable({}, { __mode = "k" })

local function resolveGlobalClass(name, modulePath)
    local cls = rawget(_G, name)
    if not cls and modulePath then
        pcall(require, modulePath)
        cls = rawget(_G, name)
    end
    return cls
end

local function installHandbookServerHooks()
    if not authority() then return end

    local function push(source, player, evType, extra)
        if not player then return end
        local ok, bridge = pcall(require, "MewrenActivity/MAC_HandbookBridge")
        if ok and bridge and type(bridge.emit) == "function" then
            pcall(bridge.emit, source, player, evType, extra)
        end
    end

    local function readAnimalDataNum(animal, getter)
        if not animal then return nil end
        local data = animal.getData and animal:getData() or nil
        if data and data[getter] then
            return tonumber(data[getter](data))
        end
        if animal[getter] then
            return tonumber(animal[getter](animal))
        end
        return nil
    end

    local function readFluidAmount(containerItem)
        if not containerItem then return nil end
        local fc = containerItem.getFluidContainer and containerItem:getFluidContainer() or nil
        if fc and fc.getAmount then return tonumber(fc:getAmount()) end
        if containerItem.getUsedDelta then return tonumber(containerItem:getUsedDelta()) end
        return nil
    end

    local function readInvItemCount(player)
        local inv = player and player.getInventory and player:getInventory() or nil
        local items = inv and inv.getItems and inv:getItems() or nil
        return (items and items.size and tonumber(items:size())) or nil
    end

    local function readWeaponPartCount(weapon)
        if not weapon then return nil end
        if weapon.getAllWeaponParts then
            local parts = weapon:getAllWeaponParts()
            if parts and parts.size then return tonumber(parts:size()) end
        end
        return nil
    end

    -- 1. B42 Building (Ch 7-01 broad walls, Ch 7-02 broad containers, Ch 10-01 gunsmith bench):
    -- Detects both newly placed objects AND in-place wall-frame upgrades; classifies broad wall/container tags.
    local function snapshotSquareObjects(sq)
        local snap = {}
        local objs = sq and sq.getObjects and sq:getObjects() or nil
        if not objs or not objs.size then return snap, 0 end
        local n = tonumber(objs:size()) or 0
        for i = 0, n - 1 do
            local o = objs:get(i)
            if o then
                local sp = o.getSprite and o:getSprite() or nil
                local spName = (sp and sp.getName and sp:getName()) or ""
                snap[o] = spName
            end
        end
        return snap, n
    end

    local function classifyBuiltObject(obj, entityName, recipeName)
        local isWall, isContainer = false, false
        local lowerEnt = string.lower(tostring(entityName or ""))
        local lowerRec = string.lower(tostring(recipeName or ""))

        if obj then
            local okW, resW = pcall(function()
                if obj.isWall and obj:isWall() then return true end
                local sp = obj.getSprite and obj:getSprite() or nil
                local props = sp and sp.getProperties and sp:getProperties() or nil
                if props and props.Is then
                    if IsoFlagType then
                        if (IsoFlagType.WallN and props:Is(IsoFlagType.WallN))
                            or (IsoFlagType.WallW and props:Is(IsoFlagType.WallW))
                            or (IsoFlagType.WallNW and props:Is(IsoFlagType.WallNW))
                            or (IsoFlagType.WallSE and props:Is(IsoFlagType.WallSE))
                            or (IsoFlagType.WallNTrans and props:Is(IsoFlagType.WallNTrans))
                            or (IsoFlagType.WallWTrans and props:Is(IsoFlagType.WallWTrans)) then
                            return true
                        end
                    end
                    if props:Is("WallN") or props:Is("WallW") or props:Is("WallNW") or props:Is("WallSE") then
                        return true
                    end
                end
                return false
            end)
            if okW and resW == true then isWall = true end

            local okC, resC = pcall(function()
                if obj.getContainer and obj:getContainer() ~= nil then return true end
                if obj.getContainerCount and (tonumber(obj:getContainerCount()) or 0) > 0 then return true end
                return false
            end)
            if okC and resC == true then isContainer = true end
        end

        if not isContainer and not isWall then
            for _, kw in ipairs({ "crate", "shelf", "shelves", "cabinet", "locker", "counter", "bookcase", "wardrobe", "chest", "storage", "container" }) do
                if lowerEnt:find(kw, 1, true) or lowerRec:find(kw, 1, true) then
                    isContainer = true
                    break
                end
            end
        end
        if not isWall and not isContainer then
            local function isWallName(s)
                if not s or #s == 0 or not s:find("wall", 1, true) then return false end
                for _, excl in ipairs({
                    "shelf", "shelves", "lamp", "light", "sconce", "sign", "clock",
                    "mirror", "painting", "poster", "rack", "mount", "hook", "decor",
                    "trophy", "flag", "cabinet", "locker", "counter", "panel", "switch",
                }) do
                    if s:find(excl, 1, true) then return false end
                end
                return s:match("wall$") ~= nil
                    or s:match("wall[%s_%-]?frame") ~= nil
                    or s:match("wall[%s_%-]?lvl") ~= nil
                    or s:match("wall[%s_%-]?level") ~= nil
                    or s:match("wall[%s_%-]?corner") ~= nil
                    or s:match("wall[%s_%-]?door") ~= nil
                    or s:match("wall[%s_%-]?window") ~= nil
                    or s:match("wall[%s_%-]?pillar") ~= nil
                    or s:match("wall[%s_%-]?plaster") ~= nil
            end
            if isWallName(lowerEnt) or isWallName(lowerRec) then
                isWall = true
            end
        end
        return isWall, isContainer
    end
    H._classifyBuiltObject = classifyBuiltObject

    local buildCls = resolveGlobalClass("ISBuildIsoEntity", "Entity/TimedActions/ISBuildIsoEntity")
    if buildCls and type(buildCls.create) == "function" and not buildCls._whHbWrapped then
        local origCreate = buildCls.create
        buildCls._whHbWrapped = true
        function buildCls:create(x, y, z, north, sprite, ...)
            local cell = getCell and getCell() or nil
            local sq = cell and cell.getGridSquare and cell:getGridSquare(x, y, z) or nil
            local beforeSnap, beforeCount = snapshotSquareObjects(sq)
            local result = pack(pcall(origCreate, self, x, y, z, north, sprite, ...))
            if not result[1] then error(result[2]) end
            local afterSq = (cell and cell.getGridSquare and cell:getGridSquare(x, y, z)) or self.sq or sq
            local afterObjs = afterSq and afterSq.getObjects and afterSq:getObjects() or nil
            local afterCount = (afterObjs and afterObjs.size and tonumber(afterObjs:size())) or 0
            local builtObj = nil
            if afterObjs and afterCount > 0 then
                for i = afterCount - 1, 0, -1 do
                    local o = afterObjs:get(i)
                    if o then
                        local sp = o.getSprite and o:getSprite() or nil
                        local spName = (sp and sp.getName and sp:getName()) or ""
                        if beforeSnap[o] == nil or beforeSnap[o] ~= spName then
                            builtObj = o
                            break
                        end
                    end
                end
            end
            local ch = self.character
            if ch and afterSq and (builtObj ~= nil or afterCount > beforeCount) then
                local entityName = (self.objectInfo and self.objectInfo.getName and self.objectInfo:getName()) or ""
                local recipeName = (self.craftRecipe and self.craftRecipe.getName and self.craftRecipe:getName()) or ""
                local isWall, isContainer = classifyBuiltObject(builtObj, entityName, recipeName)
                push("building", ch, "BUILD_ENTITY", {
                    entity = entityName,
                    recipe = recipeName,
                    isWall = isWall,
                    isContainer = isContainer,
                })
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    -- 2. Vanilla Vehicle Refueling (Ch 3-04): require complete() == true AND verified positive fuel delta (never nil-as-increase)
    local refuelSpecs = {
        { name = "ISAddGasolineToVehicle", path = "TimedActions/Vehicles/ISAddGasolineToVehicle" },
        { name = "ISRefuelFromGasPump",    path = "TimedActions/Vehicles/ISRefuelFromGasPump" },
    }
    for _, spec in ipairs(refuelSpecs) do
        local cls = resolveGlobalClass(spec.name, spec.path)
        if cls and type(cls.complete) == "function" and not cls._whHbWrapped then
            local origComplete = cls.complete
            local clsName = spec.name
            cls._whHbWrapped = true
            function cls:complete(...)
                local part = self.part
                if not part and self.vehicle and self.vehicle.getPartById then
                    part = self.vehicle:getPartById("GasTank")
                end
                local beforeAmt = part and part.getContainerContentAmount and tonumber(part:getContainerContentAmount()) or nil
                local result = pack(pcall(origComplete, self, ...))
                if not result[1] then error(result[2]) end
                local afterAmt = part and part.getContainerContentAmount and tonumber(part:getContainerContentAmount()) or nil
                local fuelIncreased = (beforeAmt ~= nil and afterAmt ~= nil and afterAmt > beforeAmt)
                if result[2] == true and fuelIncreased and self.character then
                    push("fuel", self.character, "VEHICLE_REFUELED", { method = clsName, delta = afterAmt - beforeAmt })
                end
                return unpackArgs(result, 2, result.n)
            end
        end
    end

    -- 3. Vanilla B42 Farming seed & harvest (Ch 8-01, 8-06): hook both timed actions and SFarmingSystem with reentrancy guards
    local seedCls = resolveGlobalClass("ISSeedActionNew", "Farming/TimedActions/ISSeedActionNew")
    if seedCls and type(seedCls.complete) == "function" and not seedCls._whHbWrapped then
        local origSeedComplete = seedCls.complete
        seedCls._whHbWrapped = true
        function seedCls:complete(...)
            local ch = self.character
            if ch then seedActionActive[ch] = true end
            local result = pack(pcall(origSeedComplete, self, ...))
            if ch then seedActionActive[ch] = nil end
            if not result[1] then error(result[2]) end
            if result[2] == true and ch then
                push("farming", ch, "CROP_PLANTED", { seed = tostring(self.typeOfSeed or "") })
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    local harvestCls = resolveGlobalClass("ISHarvestPlantAction", "Farming/TimedActions/ISHarvestPlantAction")
    if harvestCls and type(harvestCls.complete) == "function" and not harvestCls._whHbWrapped then
        local origHarvestComplete = harvestCls.complete
        harvestCls._whHbWrapped = true
        function harvestCls:complete(...)
            local ch = self.character
            if ch then harvestActionActive[ch] = true end
            local result = pack(pcall(origHarvestComplete, self, ...))
            if ch then harvestActionActive[ch] = nil end
            if not result[1] then error(result[2]) end
            if result[2] == true and ch then
                push("farming", ch, "CROP_HARVESTED", {})
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    local farmSys = rawget(_G, "SFarmingSystem")
    if farmSys and type(farmSys.seed) == "function" and not farmSys._whHbSeedWrapped then
        local origSeed = farmSys.seed
        farmSys._whHbSeedWrapped = true
        function farmSys:seed(luaObject, typeOfSeed, skill, player, ...)
            local beforeState = luaObject and luaObject.state or nil
            local result = pack(pcall(origSeed, self, luaObject, typeOfSeed, skill, player, ...))
            if not result[1] then error(result[2]) end
            local afterState = luaObject and luaObject.state or nil
            if player and not seedActionActive[player] and afterState == "seeded" and beforeState ~= "seeded" then
                push("farming", player, "CROP_PLANTED", { seed = tostring(typeOfSeed or "") })
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    if farmSys and type(farmSys.harvest) == "function" and not farmSys._whHbHarvestWrapped then
        local origHarvest = farmSys.harvest
        farmSys._whHbHarvestWrapped = true
        function farmSys:harvest(luaObject, player, ...)
            local hadVeg = luaObject and (luaObject.hasVegetable == true or (tonumber(luaObject.nbOfVeg) or 0) > 0) or false
            local result = pack(pcall(origHarvest, self, luaObject, player, ...))
            if not result[1] then error(result[2]) end
            local nowEmpty = luaObject and (luaObject.hasVegetable ~= true or (tonumber(luaObject.nbOfVeg) or 0) == 0) or false
            if player and not harvestActionActive[player] and hadVeg and nowEmpty then
                push("farming", player, "CROP_HARVESTED", {})
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    -- 4. Animal butcher & animal produce collection (Ch 8-06)
    local butcherCls = resolveGlobalClass("ISButcherAnimal", "TimedActions/Animals/ISButcherAnimal")
    if butcherCls and type(butcherCls.complete) == "function" and not butcherCls._whHbWrapped then
        local origButcher = butcherCls.complete
        butcherCls._whHbWrapped = true
        function butcherCls:complete(...)
            local result = pack(pcall(origButcher, self, ...))
            if not result[1] then error(result[2]) end
            if result[2] == true and self.character then
                push("animal", self.character, "ANIMAL_BUTCHERED", {})
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    -- 4b. Milking (confirmed B42 path: TimedActions/Animals/ISMilkAnimal)
    local milkCls = resolveGlobalClass("ISMilkAnimal", "TimedActions/Animals/ISMilkAnimal")
    if milkCls and type(milkCls.complete) == "function" and not milkCls._whHbWrapped then
        local origMilk = milkCls.complete
        milkCls._whHbWrapped = true
        function milkCls:complete(...)
            local beforeMilk = readAnimalDataNum(self.animal, "getMilkQuantity")
            local bucket = self.bucket
            local beforeFluid = readFluidAmount(bucket)
            local result = pack(pcall(origMilk, self, ...))
            if not result[1] then error(result[2]) end
            local afterMilk = readAnimalDataNum(self.animal, "getMilkQuantity")
            local afterFluid = readFluidAmount(bucket)
            local milkCollected = (beforeMilk ~= nil and afterMilk ~= nil and afterMilk < beforeMilk)
                or (beforeFluid ~= nil and afterFluid ~= nil and afterFluid > beforeFluid)
            if result[2] == true and milkCollected and self.character then
                push("animal", self.character, "ANIMAL_PRODUCE_COLLECTED", { produce = "milk" })
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    -- 4c. Shearing (confirmed B42 path: TimedActions/Animals/ISShearAnimal)
    local shearCls = resolveGlobalClass("ISShearAnimal", "TimedActions/Animals/ISShearAnimal")
    if shearCls and type(shearCls.complete) == "function" and not shearCls._whHbWrapped then
        local origShear = shearCls.complete
        shearCls._whHbWrapped = true
        function shearCls:complete(...)
            local beforeWool = readAnimalDataNum(self.animal, "getWoolQuantity")
            local beforeInv = readInvItemCount(self.character)
            local result = pack(pcall(origShear, self, ...))
            if not result[1] then error(result[2]) end
            local afterWool = readAnimalDataNum(self.animal, "getWoolQuantity")
            local afterInv = readInvItemCount(self.character)
            local woolCollected = (beforeWool ~= nil and afterWool ~= nil and afterWool < beforeWool)
                or (beforeInv ~= nil and afterInv ~= nil and afterInv > beforeInv)
            if result[2] == true and woolCollected and self.character then
                push("animal", self.character, "ANIMAL_PRODUCE_COLLECTED", { produce = "wool" })
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    -- 4d. Gathering eggs from hutch (B42 ISGatherEggFromHutch; verify egg/inventory delta)
    local eggCls = resolveGlobalClass("ISGatherEggFromHutch", "TimedActions/Animals/ISGatherEggFromHutch")
    if eggCls and type(eggCls.complete) == "function" and not eggCls._whHbWrapped then
        local origEgg = eggCls.complete
        eggCls._whHbWrapped = true
        function eggCls:complete(...)
            local hutch = self.hutch
            local beforeEggs = hutch and hutch.getEggCount and tonumber(hutch:getEggCount()) or nil
            local beforeInv = readInvItemCount(self.character)
            local result = pack(pcall(origEgg, self, ...))
            if not result[1] then error(result[2]) end
            local afterEggs = hutch and hutch.getEggCount and tonumber(hutch:getEggCount()) or nil
            local afterInv = readInvItemCount(self.character)
            local eggCollected = (beforeEggs ~= nil and afterEggs ~= nil and afterEggs < beforeEggs)
                or (beforeInv ~= nil and afterInv ~= nil and afterInv > beforeInv)
            if result[2] == true and eggCollected and self.character then
                push("animal", self.character, "ANIMAL_PRODUCE_COLLECTED", { produce = "egg" })
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    -- 5. Firearm Reload (internal + detachable magazine) & Attachment Install (Ch 9-02, 9-04)
    local reloadCls = resolveGlobalClass("ISReloadWeaponAction", "TimedActions/ISReloadWeaponAction")
    if reloadCls and type(reloadCls.loadAmmo) == "function" and not reloadCls._whHbWrapped then
        local origLoad = reloadCls.loadAmmo
        reloadCls._whHbWrapped = true
        function reloadCls:loadAmmo(...)
            local gun = self.gun
            local beforeAmmo = gun and gun.getCurrentAmmoCount and tonumber(gun:getCurrentAmmoCount()) or nil
            local result = pack(pcall(origLoad, self, ...))
            if not result[1] then error(result[2]) end
            local afterAmmo = gun and gun.getCurrentAmmoCount and tonumber(gun:getCurrentAmmoCount()) or nil
            if self.character and beforeAmmo ~= nil and afterAmmo ~= nil and afterAmmo > beforeAmmo then
                push("firearm", self.character, "FIREARM_RELOADED", { delta = afterAmmo - beforeAmmo, mode = "internal" })
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    local insertMagCls = resolveGlobalClass("ISInsertMagazine", "TimedActions/ISInsertMagazine")
    if insertMagCls and type(insertMagCls.complete) == "function" and not insertMagCls._whHbWrapped then
        local origInsert = insertMagCls.complete
        insertMagCls._whHbWrapped = true
        function insertMagCls:complete(...)
            local gun = self.gun
            local mag = self.magazine
            local hadClip = gun and gun.isContainsClip and gun:isContainsClip() == true or false
            local magAmmo = mag and mag.getCurrentAmmoCount and tonumber(mag:getCurrentAmmoCount()) or nil
            local result = pack(pcall(origInsert, self, ...))
            if not result[1] then error(result[2]) end
            local hasClip = gun and gun.isContainsClip and gun:isContainsClip() == true or false
            local afterAmmo = gun and gun.getCurrentAmmoCount and tonumber(gun:getCurrentAmmoCount()) or nil
            local loadedInserted = (not hadClip and hasClip)
                and ((magAmmo ~= nil and magAmmo > 0) or (afterAmmo ~= nil and afterAmmo > 0))
            if result[2] == true and loadedInserted and self.character then
                push("firearm", self.character, "FIREARM_RELOADED", {
                    delta = afterAmmo or magAmmo or 1,
                    mode = "magazine",
                })
            end
            return unpackArgs(result, 2, result.n)
        end
    end

    local upgradeCls = resolveGlobalClass("ISUpgradeWeapon", "TimedActions/ISUpgradeWeapon")
    if upgradeCls and type(upgradeCls.complete) == "function" and not upgradeCls._whHbWrapped then
        local origUp = upgradeCls.complete
        upgradeCls._whHbWrapped = true
        function upgradeCls:complete(...)
            local weapon = self.weapon
            local part = self.part
            local partType = part and part.getPartType and part:getPartType() or nil
            local beforeSlot = (weapon and partType and weapon.getWeaponPart) and weapon:getWeaponPart(partType) or nil
            local beforeCount = readWeaponPartCount(weapon)
            local result = pack(pcall(origUp, self, ...))
            if not result[1] then error(result[2]) end
            local afterSlot = (weapon and partType and weapon.getWeaponPart) and weapon:getWeaponPart(partType) or nil
            local afterCount = readWeaponPartCount(weapon)
            local installed = (part ~= nil and afterSlot == part and beforeSlot ~= part)
                or (beforeCount ~= nil and afterCount ~= nil and afterCount > beforeCount)
            if result[2] == true and installed and self.character then
                push("firearm", self.character, "FIREARM_ATTACHMENT_INSTALLED", {
                    partType = tostring(partType or ""),
                })
            end
            return unpackArgs(result, 2, result.n)
        end
    end
end
if Events and Events.OnGameBoot then Events.OnGameBoot.Add(installHandbookServerHooks) end
if Events and Events.OnServerStarted then Events.OnServerStarted.Add(installHandbookServerHooks) end
if Events and Events.OnGameStart then Events.OnGameStart.Add(installHandbookServerHooks) end
H.installHandbookServerHooks = installHandbookServerHooks
return H
