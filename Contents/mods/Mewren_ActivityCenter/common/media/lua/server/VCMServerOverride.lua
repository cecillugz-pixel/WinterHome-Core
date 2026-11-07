if isClient() and not isServer() then
	return
end

-- Refresh the saved state after the vanilla server changes a vehicle part's
-- condition. This is event-driven and does not scan loaded or world vehicles.

if not VCM.oLowerCondition then
    VCM.oLowerCondition = Vehicles.LowerCondition
end

function Vehicles.LowerCondition(vehicle, part, elapsedMinutes)
	local result = VCM.oLowerCondition(vehicle, part, elapsedMinutes)
	VCM.refreshVehicleState(vehicle)
	return result
end
