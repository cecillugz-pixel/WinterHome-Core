-- Preview configuration. Replace the coordinates before enabling automatic events.
WHWE_Config = WHWE_Config or {
    enabled = true,
    module = "MewrenWorldEvents",
    saveKey = "MewrenWorldEvents_v1",
    points = {
        -- { x = 0, y = 0, z = 0, name = "SiteA" },
    },
    airdrop = {
        enabled = true,
        intervalMinutes = 120,
        lifetimeMinutes = 30,
        containerType = "Base.Bag_DuffelBag",
        loot = {
            { item = "Base.Bandage", count = 3 },
            { item = "Base.Hammer", count = 1 },
        },
    },
    boss = {
        enabled = false,
        intervalMinutes = 1440,
        lifetimeMinutes = 15,
    },
}
return WHWE_Config
