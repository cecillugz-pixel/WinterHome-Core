require "TimedActions/ISBaseTimedAction"

-- Claiming uses the same progress duration and work animation as unclaiming.
-- Item, hand-model, and sound requirements remain removed.
ISVCMVehicleClaimAction = ISBaseTimedAction:derive("ISVCMVehicleClaimAction")

function ISVCMVehicleClaimAction:isValid()
    return self.vehicle and not self.vehicle:isRemovedFromWorld()
end

function ISVCMVehicleClaimAction:waitToStart()
    self.character:faceThisObject(self.vehicle)
    return self.character:shouldBeTurning()
end

function ISVCMVehicleClaimAction:update()
    self.character:faceThisObject(self.vehicle)
    self.character:setMetabolicTarget(Metabolics.LightDomestic)
end

function ISVCMVehicleClaimAction:start()
    self:setActionAnim("VehicleWorkOnMid")
end

function ISVCMVehicleClaimAction:stop()
    ISBaseTimedAction.stop(self)
end

function ISVCMVehicleClaimAction:perform()
    ISBaseTimedAction.perform(self)
end

function ISVCMVehicleClaimAction:complete()
    -- This completes on the authoritative action path. VCM.claimVehicle still
    -- revalidates the player, runtime ID, distance, limit, wreck, towing, and
    -- ownership state immediately before persisting the claim.
    VCM.claimVehicle(self.character, { vehicle = self.vehicle:getId() })
    return true
end

function ISVCMVehicleClaimAction:getDuration()
    if self.character:isTimedActionInstant() then
        return 1
    end
    return 125
end

function ISVCMVehicleClaimAction:new(character, vehicle)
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
