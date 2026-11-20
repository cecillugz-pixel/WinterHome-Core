if isClient() and not isServer() then
	return
end

-- Merge ordinary wear into the next position or parking update.

if not VCM.oLowerCondition then
    VCM.oLowerCondition = Vehicles.LowerCondition
end

function Vehicles.LowerCondition(vehicle, part, elapsedMinutes)
	local before = part and part:getCondition()
	local result = VCM.oLowerCondition(vehicle, part, elapsedMinutes)
	if part and part:getCondition() ~= before then VCM.markVehicleWear(vehicle) end
	return result
end
