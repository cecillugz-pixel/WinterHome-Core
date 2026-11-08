VCM = VCM or {}

if not VCM.oISInventoryTransferActionValid then
    VCM.oISInventoryTransferActionValid = ISInventoryTransferAction.isValid
end

local function getVehiclePartFromContainer(container)
    local currentContainer = container
    for _ = 1, 16 do
        if not currentContainer then return nil end
        local part = currentContainer:getVehiclePart()
        if part then return part end
        local containingItem = currentContainer:getContainingItem()
        if not containingItem then return nil end
        currentContainer = containingItem:getContainer()
    end
    return nil
end

function ISInventoryTransferAction:isValid()
    -- Both directions, including bags stored inside a vehicle. Validate again
    -- at execution time so changing shares cannot leave an old action valid.
    for _, container in pairs({ source = self.srcContainer, destination = self.destContainer }) do
        local part = getVehiclePartFromContainer(container)
        if part and not VCM.canUseVehicleStorage(self.character, part:getVehicle()) then
            return false
        end
    end
    return VCM.oISInventoryTransferActionValid(self)
end
