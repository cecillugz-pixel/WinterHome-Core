require "MewrenHUD/MewrenHUD_StandaloneEntry"
if VCM == nil or VCM.HUDEntryLoaded then return end
VCM.HUDEntryLoaded = true

local function vehicleManagerText()
    local key = "IGUI_MewrenHUD_Vehicle"
    local ok, value = pcall(function()
        return getText(key)
    end)
    if ok and value and value ~= "" and value ~= key then
        return value
    end
    return "Vehicles"
end

local function isVehicleManagerOpen()
    local window = VCM and VCM.UI and VCM.UI.UserInstance
    return window ~= nil and window.getIsVisible ~= nil and window:getIsVisible()
end

local function onVehicleManagerHudButton(panel)
    if isVehicleManagerOpen() then
        VCM.UI.UserInstance:close()
        return
    end
    if VCM and VCM.openClientUserManager then
        VCM.openClientUserManager()
    end
end

MewrenStandaloneEntries.register("VehicleManager", {
    order=140, defaultSlot=7, title=vehicleManagerText,
    icon="media/textures/MewrenHUD/Vehicle_Ivory.png",
    iconActive="media/textures/MewrenHUD/Vehicle_Warm.png",
    appearance={normal="media/textures/MewrenHUD/Vehicle_Ivory.png",
        warm="media/textures/MewrenHUD/Vehicle_Warm.png"},
    isActive=isVehicleManagerOpen,
    onClick=function(playerNum)
        onVehicleManagerHudButton({chr=getSpecificPlayer(playerNum)})
    end,
})
