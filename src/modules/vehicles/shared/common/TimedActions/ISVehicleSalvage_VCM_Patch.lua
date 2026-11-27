require "VCMShared"

-- Support both VehicleSalvageOverhaulB42 and VehicleRepairOverhaul, including
-- Build 42's leading-backslash mod ID format in getActivatedMods().
local function hasSalvageMod()
    local mods = getActivatedMods and getActivatedMods() or nil
    if not mods or type(mods.contains) ~= "function" then
        return false
    end
    local ids = {
        "VehicleSalvageOverhaulB42", "\\VehicleSalvageOverhaulB42",
        "VehicleRepairOverhaul", "\\VehicleRepairOverhaul",
    }
    for _, id in ipairs(ids) do
        if mods:contains(id) then
            return true
        end
    end
    return false
end

if not hasSalvageMod() then
    return
end

VCM.Compatibility = VCM.Compatibility or {}

local function logSalvage(message)
    print("[VCM] " .. tostring(message))
    if type(writeLog) == "function" then
        writeLog("VCM", tostring(message))
    end
end

local function resolveClaimID(vehicle)
    local md = vehicle and vehicle:getModData()
    local id = md and md.VCMVehicleID
    if type(id) == "number" then return id end
    local storage = VCMStorage and VCMStorage.Play
    if storage and type(storage.resolveClaimID) == "function" then
        return storage.resolveClaimID(vehicle)
    end
    return nil
end

local function canSalvageVehicle(player, vehicle)
    if not player or not vehicle then return false end
    local claimID = resolveClaimID(vehicle)
    local claim = claimID and VCM.dbByVehicleID and VCM.dbByVehicleID[claimID]
    if claim then
        -- Whole-vehicle dismantling is an ownership mutation, not shared use.
        return VCM.canManageVehiclePermissions
            and VCM.canManageVehiclePermissions(player, claimID) == true
    end
    if type(VCM.checkPermission) == "function" and type(VCM.getSimpleBooleanPermission) == "function" then
        return VCM.getSimpleBooleanPermission(VCM.checkPermission(player, vehicle)) == true
    end
    return true
end

local function closeEnough(player, vehicle)
    local px, py = player:getX(), player:getY()
    local vx, vy = vehicle:getX(), vehicle:getY()
    if type(px) ~= "number" or type(py) ~= "number"
        or type(vx) ~= "number" or type(vy) ~= "number" then
        return false
    end
    -- Match VRO's own server-side guard (10 tiles); do not narrow its
    -- interaction range or add a z-level restriction.
    local dx, dy = px - vx, py - vy
    return dx * dx + dy * dy <= 100
end

local function snapshotVehicleIdentity(vehicle)
    local md = vehicle and vehicle:getModData()
    return {
        wasPresent = vehicle ~= nil and not vehicle:isRemovedFromWorld(),
        runtimeId = vehicle and vehicle.getId and vehicle:getId() or nil,
        claimId = resolveClaimID(vehicle),
        generation = tonumber(md and md.VCMRecoveryGeneration) or 0,
        revision = tonumber(md and md.VCMArchiveRevision) or 0,
        entitySql = vehicle and vehicle.getSqlId and vehicle:getSqlId() or nil,
    }
end

-- Weak-keyed transient tables so standalone calls or dropped references never leak.
local activeRemovals = setmetatable({}, { __mode = "k" })
local pendingCommandRemovals = setmetatable({}, { __mode = "k" })
local blockedCommandArgs = setmetatable({}, { __mode = "k" })
local handledByStandaloneWrapper = setmetatable({}, { __mode = "k" })

local function authorizeServerSalvage(player, vehicle)
    local storage = VCMStorage and VCMStorage.Play
    if storage and type(storage.hasOriginConflict) == "function" and storage.hasOriginConflict(vehicle) then
        logSalvage("VRO salvage rejected: origin identity conflict player="
            .. tostring(player and player:getUsername() or "-"))
        return false, nil
    end
    local claimID = resolveClaimID(vehicle)
    local claim = claimID and VCM.dbByVehicleID and VCM.dbByVehicleID[claimID]

    if storage and not storage.canInteract(vehicle) then
        return false, claimID
    end
    if claim then
        -- Only the actual owner or an administrator may destroy a claimed car.
        -- Faction/safehouse sharing is deliberately not destructive authority.
        if not storage or not VCM.canManageVehiclePermissions
            or not VCM.canManageVehiclePermissions(player, claimID) then
            logSalvage("VRO salvage rejected: ownership check failed vehicle=" .. tostring(claimID)
                .. " player=" .. tostring(player and player:getUsername() or "-"))
            return false, claimID
        end
    end
    return true, claimID
end

-- Release mutationPending only when live state can be freshly captured, or on a
-- clean non-exception cancellation of a no-snapshot legacy vehicle. If the
-- handler threw an exception AND live capture fails, keep mutationPending armed
-- so an uncertain partial asset transfer cannot be exploited via snapshot restore.
local function releaseFailedMutation(storage, vehicle, hadError)
    local refreshed = false
    if type(VCM.refreshVehicleState) == "function" then
        refreshed = VCM.refreshVehicleState(vehicle, true) == true
    end
    if not refreshed then
        if hadError then
            logSalvage("VRO salvage failed with error and refresh failed; keeping mutationPending vehicle="
                .. tostring(resolveClaimID(vehicle)))
        elseif storage and type(storage.abortMutation) == "function" then
            storage.abortMutation(vehicle)
        end
    end
end

local function runAuthoritativeSalvage(player, vehicle, invokeOriginal, commandArgs)
    local allowed, claimID = authorizeServerSalvage(player, vehicle)
    if not allowed then return false end

    local storage = VCMStorage and VCMStorage.Play
    local ownedByCommandObserver = commandArgs ~= nil and pendingCommandRemovals[commandArgs] ~= nil
    local preIdentity = snapshotVehicleIdentity(vehicle)

    local acquiredMutation = false
    if storage and not activeRemovals[vehicle] then
        if not storage.beginMutation(vehicle, true) then return false end
        acquiredMutation = true
    end

    local wasPresent = preIdentity.wasPresent
    local prevActive = activeRemovals[vehicle]
    activeRemovals[vehicle] = true
    local ok, result = pcall(invokeOriginal)
    activeRemovals[vehicle] = prevActive

    if ownedByCommandObserver then
        if not ok then
            pendingCommandRemovals[commandArgs].hadError = true
        end
    else
        -- Standalone calls (not dispatched through beforeVROClientCommand)
        -- finalize immediately based on the resulting entity state.
        if storage and wasPresent and vehicle:isRemovedFromWorld() then
            if not storage.retireSalvagedClaim(vehicle, player, preIdentity) then
                logSalvage("VRO salvage detached archive write failed vehicle=" .. tostring(claimID))
            end
        elseif storage and wasPresent and acquiredMutation then
            releaseFailedMutation(storage, vehicle, not ok)
        end
    end

    if not ok then
        logSalvage("VRO salvage execution failed: " .. tostring(result))
        return false
    end
    return result
end

local function installTimedActionHook()
    pcall(require, "TimedActions/ISVehicleSalvage")
    if not ISVehicleSalvage then return end

    if type(ISVehicleSalvage.new) == "function"
        and ISVehicleSalvage.new ~= VCM.Compatibility.wrappedISVehicleSalvageNew then
        local originalNew = ISVehicleSalvage.new
        VCM.Compatibility.originalISVehicleSalvageNew = originalNew
        local function wrappedNew(self, character, vehicle)
            if not character or not vehicle then
                return originalNew(self, character, vehicle)
            end
            if canSalvageVehicle(character, vehicle) then
                return originalNew(self, character, vehicle)
            end
            if character.setHaloNote then
                character:setHaloNote(getText("IGUI_VCM_Vehicle_No_Permission"), 250, 250, 250, 300)
            end
            return { ignoreAction = true }
        end
        VCM.Compatibility.wrappedISVehicleSalvageNew = wrappedNew
        ISVehicleSalvage.new = wrappedNew
    end

    -- Cover Build 42 server-side TimedAction complete() if VRO removes the
    -- vehicle directly inside ISVehicleSalvage:complete() instead of via RPC.
    if not isClient() and type(ISVehicleSalvage.complete) == "function"
        and ISVehicleSalvage.complete ~= VCM.Compatibility.wrappedISVehicleSalvageComplete then
        local originalComplete = ISVehicleSalvage.complete
        VCM.Compatibility.originalISVehicleSalvageComplete = originalComplete
        local function wrappedComplete(self, ...)
            local vehicle = self and self.vehicle
            local player = self and self.character
            if not vehicle or vehicle:isRemovedFromWorld() then
                return originalComplete(self, ...)
            end
            local args = { ... }
            return runAuthoritativeSalvage(player, vehicle, function()
                return originalComplete(self, unpack(args))
            end)
        end
        VCM.Compatibility.wrappedISVehicleSalvageComplete = wrappedComplete
        ISVehicleSalvage.complete = wrappedComplete
    end
end

local function beforeVROClientCommand(moduleName, command, player, args)
    if moduleName ~= "vro_salvage" or command ~= "removeVehicle" then return end
    if type(args) ~= "table" or type(getVehicleById) ~= "function" then return end
    if handledByStandaloneWrapper[args] then return end

    local id = tonumber(args.vehicle)
    if not player or type(id) ~= "number" or id ~= math.floor(id) then
        args.vehicle = nil
        blockedCommandArgs[args] = true
        return
    end
    local vehicle = getVehicleById(id)
    if not vehicle or vehicle:getId() ~= id or not closeEnough(player, vehicle) then
        args.vehicle = nil
        blockedCommandArgs[args] = true
        return
    end

    if vehicle:isRemovedFromWorld() then
        -- Never auto-scrap without a trusted pre-removal observation.
        -- Ignore stale previous-generation incarnations; for a matching active
        -- incarnation, log for operator reconciliation while preserving claim & snapshot.
        local storage = VCMStorage and VCMStorage.Play
        local claimID = resolveClaimID(vehicle)
        local claim = claimID and VCM.dbByVehicleID and VCM.dbByVehicleID[claimID]
        if storage and claim and not storage.isStaleVehicle(vehicle) then
            local md = vehicle:getModData()
            logSalvage("VRO_UNVERIFIED_PRE_REMOVED_ENTITY reconcile required vehicle="
                .. tostring(claimID) .. " player=" .. tostring(player:getUsername())
                .. " gen=" .. tostring(tonumber(md and md.VCMRecoveryGeneration) or 0)
                .. " sql=" .. tostring(vehicle.getSqlId and vehicle:getSqlId() or "-"))
        end
        args.vehicle = nil
        blockedCommandArgs[args] = true
        return
    end

    -- Enforce owner/admin authorization BEFORE any downstream VRO handler
    -- (whether global VRO_SalvageCommands or a local OnClientCommand closure)
    -- can remove the vehicle entity.
    local allowed = authorizeServerSalvage(player, vehicle)
    if not allowed then
        args.vehicle = nil
        blockedCommandArgs[args] = true
        return
    end

    -- Capture verified pre-removal identity and persist mutationPending BEFORE
    -- any downstream handler runs. Downstream wrappers see activeRemovals[vehicle]
    -- and defer finalization to afterVROClientCommand.
    local preIdentity = snapshotVehicleIdentity(vehicle)
    local storage = VCMStorage and VCMStorage.Play
    local acquiredMutation = false
    if storage and not activeRemovals[vehicle] then
        if not storage.beginMutation(vehicle, true) then
            args.vehicle = nil
            blockedCommandArgs[args] = true
            return
        end
        acquiredMutation = true
        activeRemovals[vehicle] = true
    end

    pendingCommandRemovals[args] = {
        vehicle = vehicle,
        player = player,
        preIdentity = preIdentity,
        acquiredMutation = acquiredMutation,
        hadError = false,
    }
end

local function afterVROClientCommand(moduleName, command, player, args)
    if moduleName ~= "vro_salvage" or command ~= "removeVehicle" then return end
    if type(args) ~= "table" then return end
    if handledByStandaloneWrapper[args] then
        handledByStandaloneWrapper[args] = nil
        blockedCommandArgs[args] = nil
        pendingCommandRemovals[args] = nil
        return
    end
    if blockedCommandArgs[args] then
        blockedCommandArgs[args] = nil
        pendingCommandRemovals[args] = nil
        return
    end
    local sample = pendingCommandRemovals[args]
    pendingCommandRemovals[args] = nil

    if sample and sample.vehicle and sample.acquiredMutation then
        activeRemovals[sample.vehicle] = nil
    end

    local storage = VCMStorage and VCMStorage.Play
    if storage and sample and sample.vehicle then
        if sample.vehicle:isRemovedFromWorld() then
            if not storage.retireSalvagedClaim(sample.vehicle, sample.player or player, sample.preIdentity) then
                logSalvage("VRO command finalization archive detach failed vehicle="
                    .. tostring(sample.preIdentity and sample.preIdentity.claimId))
            end
        elseif sample.acquiredMutation then
            releaseFailedMutation(storage, sample.vehicle, sample.hadError == true)
        end
    end
end

local function installBeforeCommandObserver()
    if isClient() or not Events or not Events.OnClientCommand then return end
    if not VCM.Compatibility.vroBeforeObserverInstalled then
        Events.OnClientCommand.Add(beforeVROClientCommand)
        VCM.Compatibility.vroBeforeObserverInstalled = true
    end
end

local function installAfterCommandObserver()
    if isClient() or not Events or not Events.OnClientCommand then return end
    if VCM.Compatibility.vroAfterObserverInstalled then
        Events.OnClientCommand.Remove(afterVROClientCommand)
    end
    Events.OnClientCommand.Add(afterVROClientCommand)
    VCM.Compatibility.vroAfterObserverInstalled = true
end

local function installServerCommandHook()
    if isClient() then return end

    local serverLoaded, serverResult = pcall(require, "VRO_SalvageCommands")
    local commands = VRO_SalvageCommands
        or (serverLoaded and type(serverResult) == "table" and serverResult or nil)
    if not commands or type(commands.removeVehicle) ~= "function" then
        if not VCM.Compatibility.vroMissingLogged then
            VCM.Compatibility.vroMissingLogged = true
            logSalvage("VRO salvage command table not ready yet: "
                .. tostring((not serverLoaded and serverResult) or "removeVehicle missing"))
        end
        return
    end

    if commands.removeVehicle == VCM.Compatibility.wrappedVROVehicleRemoval then
        return
    end

    local removeVehicle = commands.removeVehicle
    VCM.Compatibility.originalVROVehicleRemoval = removeVehicle
    local function wrappedRemoveVehicle(player, args)
        if type(args) == "table" and blockedCommandArgs[args] then
            return false
        end
        local ownedByCommandObserver = type(args) == "table" and pendingCommandRemovals[args] ~= nil
        if type(args) == "table" and not ownedByCommandObserver then
            handledByStandaloneWrapper[args] = true
        end
        local id = type(args) == "table" and tonumber(args.vehicle) or nil
        if not player or type(id) ~= "number" or id ~= math.floor(id)
            or type(getVehicleById) ~= "function" then
            return false
        end

        local vehicle = getVehicleById(id)
        if not vehicle or vehicle:getId() ~= id or vehicle:isRemovedFromWorld()
            or not closeEnough(player, vehicle) then
            return false
        end

        return runAuthoritativeSalvage(player, vehicle, function()
            return removeVehicle(player, args)
        end, args)
    end
    VCM.Compatibility.wrappedVROVehicleRemoval = wrappedRemoveVehicle
    commands.removeVehicle = wrappedRemoveVehicle
    logSalvage("VRO server salvage ownership hook installed")
end

local function installAllHooks()
    -- CRITICAL ORDER: register beforeVROClientCommand BEFORE require("VRO_SalvageCommands")
    -- so any local OnClientCommand listener registered during VRO's require() runs
    -- AFTER beforeVROClientCommand and BEFORE afterVROClientCommand.
    installBeforeCommandObserver()
    installTimedActionHook()
    installServerCommandHook()
    installAfterCommandObserver()
end

installAllHooks()

if Events and not VCM.Compatibility.vroLifecycleRegistered then
    VCM.Compatibility.vroLifecycleRegistered = true
    if Events.OnGameBoot then Events.OnGameBoot.Add(installAllHooks) end
    if Events.OnServerStarted then Events.OnServerStarted.Add(installAllHooks) end
    if Events.OnGameStart then Events.OnGameStart.Add(installAllHooks) end
end
