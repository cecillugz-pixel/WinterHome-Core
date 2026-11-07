-- VCM: original Minidoracat 10-second vehicle work animation and server timed-action boundary.
require "TimedActions/ISBaseTimedAction"
require "VCMStorage/Core"
require "VCMStorage/Eligibility"
ISVCMStoragePackAction = ISBaseTimedAction:derive("ISVCMStoragePackAction")
function ISVCMStoragePackAction:isValid()
    return self.vehicle ~= nil and self.vehicle:getSquare() ~= nil
        and VCMStorage.Eligibility.vehicleWhyNot(self.character, self.vehicle) == nil
end
function ISVCMStoragePackAction:waitToStart()
    self.character:faceThisObject(self.vehicle)
    return self.character:shouldBeTurning()
end
function ISVCMStoragePackAction:update()
    self.character:faceThisObject(self.vehicle)
    self.character:setMetabolicTarget(Metabolics.LightWork)
end
function ISVCMStoragePackAction:start()
    self:setActionAnim("VehicleWorkOnMid")
end
function ISVCMStoragePackAction:complete()
    return VCMStorage.Play.pack(self.character, self.vehicle)
end
function ISVCMStoragePackAction:getDuration()
    return self.character:isTimedActionInstant() and 1 or (VCMStorage.Eligibility.PACK_SECONDS * 50)
end
function ISVCMStoragePackAction:new(character, vehicle)
    local o = ISBaseTimedAction.new(self, character)
    o.vehicle = vehicle
    o.maxTime = o:getDuration()
    return o
end
