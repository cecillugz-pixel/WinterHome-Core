require "MewrenHUD/MewrenHUD_StandaloneEntry"
require "WinterHome/WH_CoreHUD"
require "MewrenActivity/MAC_Client"
require "MewrenActivity/MAC_TasksUI"
if MewrenActivityClient.entryRegistered then return end
MewrenActivityClient.entryRegistered=true
MewrenStandaloneEntries.register("MewrenActivityCenter",{
    order=120,defaultSlot=4,
    title=function() return getText("IGUI_MewrenHUD_Activity") end,
    icon="media/textures/MewrenActivity/ActivityGift_Ivory.png",
    iconActive="media/textures/MewrenActivity/ActivityGift_Warm.png",
    appearance={
        normal="media/textures/MewrenActivity/ActivityGift_Ivory.png",
        warm="media/textures/MewrenActivity/ActivityGift_Warm.png",
    },
    isActive=function() return MewrenActivityClient.isOpen() end,
    onClick=function() MewrenActivityClient.open() end,
})
MewrenStandaloneEntries.register("MewrenSchedule",{
    order=115,defaultSlot=3,
    title=function() return getText("IGUI_MewrenHUD_Schedule") end,
    icon="media/textures/MewrenActivity/Activity_Ivory.png",
    iconActive="media/textures/MewrenActivity/Activity_Warm.png",
    appearance={
        normal="media/textures/MewrenActivity/Activity_Ivory.png",
        warm="media/textures/MewrenActivity/Activity_Warm.png",
    },
    isActive=function() return MewrenActivityClient.isDailyOpen() end,
    onClick=function() MewrenActivityClient.openDaily() end,
})
MewrenStandaloneEntries.register("MewrenTaskCenter",{
    order=125,defaultSlot=5,
    title=function() return getText("IGUI_MewrenHUD_Tasks") end,
    icon="media/textures/MewrenActivity/Tasks_Ivory.png",
    iconActive="media/textures/MewrenActivity/Tasks_Warm.png",
    appearance={
        normal="media/textures/MewrenActivity/Tasks_Ivory.png",
        warm="media/textures/MewrenActivity/Tasks_Warm.png",
    },
    isActive=function() return MewrenActivityClient.isTasksOpen() end,
    onClick=function() MewrenActivityClient.openTasks() end,
})
require "MewrenActivity/MAC_EntryAttention"
