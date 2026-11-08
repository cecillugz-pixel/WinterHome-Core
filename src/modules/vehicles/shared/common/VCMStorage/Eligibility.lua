-- Vehicle-only part of the original MinidoracatPackThrow/Rules.lua.
-- All ownership tests are deliberately delegated to VCM; no capsule or safehouse tests.
require "VCMStorage/Core"
local M = VCMStorage
local E = {}
M.Eligibility = E
E.PACK_SECONDS = 10
function E.vehicleWhyNot(player, vehicle)
    if not vehicle or not vehicle:getSquare() or vehicle:isRemovedFromWorld() then return "NO_VEHICLE" end
    local dx, dy = player:getX() - vehicle:getX(), player:getY() - vehicle:getY()
    if math.floor(vehicle:getZ()) ~= math.floor(player:getZ()) or dx * dx + dy * dy > M.PACK_RANGE * M.PACK_RANGE then
        return "TOO_FAR"
    end
    -- Reuse the original occupied/towing/animals/engine rules.
    for seat = 0, vehicle:getMaxPassengers() - 1 do
        if vehicle:getCharacter(seat) then return "OCCUPIED" end
    end
    if vehicle:getVehicleTowing() or vehicle:getVehicleTowedBy() then return "TOWING" end
    local animals = vehicle:getAnimals()
    if animals and animals:size() > 0 then return "ANIMALS" end
    if vehicle:isEngineRunning() then return "ENGINE_RUNNING" end
    -- Only the new empty-cargo rule. Installed parts, battery, tires, fuel and
    -- modData are not cargo and are serialized by Snapshot.capture.
    for i = 0, vehicle:getPartCount() - 1 do
        local inv = vehicle:getPartByIndex(i):getItemContainer()
        if inv and inv:getItems():size() > 0 then return "CARGO_NOT_EMPTY" end
    end
    return nil
end
return E
