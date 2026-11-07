require "TimedActions/ISBaseTimedAction"

-- By adding this action, we can utilize the base game log system
ISVCMVehicleUnclaimAction = ISBaseTimedAction:derive("ISVCMVehicleUnclaimAction")

function ISVCMVehicleUnclaimAction:isValid()
    return self.vehicle and not self.vehicle:isRemovedFromWorld()
end

function ISVCMVehicleUnclaimAction:waitToStart()
    self.character:faceThisObject(self.vehicle)
    return self.character:shouldBeTurning()
end

function ISVCMVehicleUnclaimAction:update()
    self.character:faceThisObject(self.vehicle)
    self.character:setMetabolicTarget(Metabolics.LightDomestic)
end

function ISVCMVehicleUnclaimAction:start()
    self:setActionAnim("VehicleWorkOnMid")
end

function ISVCMVehicleUnclaimAction:stop()
    ISBaseTimedAction.stop(self)
end

function ISVCMVehicleUnclaimAction:perform()
    ISBaseTimedAction.perform(self)
end

function ISVCMVehicleUnclaimAction:complete()
    local vehicleID = VCM.getVehicleID(self.vehicle)
    if not VCM.canUnclaimVehicle(self.character, vehicleID) then
        writeLog("VCM", "[" .. getTimestamp() .. "] Warning: Attempting to unclaim without ownership-management permission [" .. self.character:getUsername() .. "]")
        sendServerCommand(self.character, "VCM", "forcesyncClientGlobalModData", {})
        return true
    end

    VCM.unclaimVehicle(self.character, vehicleID)

    return true
end

function ISVCMVehicleUnclaimAction:getDuration()
    if self.character:isTimedActionInstant() then
        return 1
    end
    return 125
end

function ISVCMVehicleUnclaimAction:new(character, vehicle)
    local o = {}
    setmetatable(o, self)
    self.__index = self
    o.stopOnWalk = true
    o.stopOnRun = true
    o.character = character
    o.vehicle = vehicle
    o.maxTime = o:getDuration()

    return o
end
