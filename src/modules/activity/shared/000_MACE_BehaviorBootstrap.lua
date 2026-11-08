require "MewrenActivity/Events/MACE_BehaviorHooks"
MACE_BehaviorHooks.armVROCommandObserver()
MACE_BehaviorHooks.installVRO()
Events.OnGameBoot.Add(MACE_BehaviorHooks.installActions)
local function installAndReport()
    MACE_BehaviorHooks.installActions()
    MACE_BehaviorHooks.reportRuntime()
end
Events.OnGameStart.Add(installAndReport)
Events.OnServerStarted.Add(installAndReport)
