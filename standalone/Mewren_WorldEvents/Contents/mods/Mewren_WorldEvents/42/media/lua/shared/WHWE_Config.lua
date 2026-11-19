-- Defaults only. The admin panel saves live settings in the server's Global ModData.
-- No world coordinates are fabricated: add tested locations from the admin panel.
WHWE_Config = WHWE_Config or {
    enabled = true,
    module = "MewrenWorldEvents",
    saveKey = "MewrenWorldEvents_v2",
    points = {},
    airdrop = {
        enabled = false,
        intervalMinutes = 120,
        lifetimeMinutes = 30,
        bagItem = "Base.Bag_DuffelBag", -- replace with a verified rare backpack ID if desired
        -- Each event chooses one preset uniformly; each preset has fixed counts.
        presets = {
            {id = "preset_1", name = "Default", loot = {
                {item = "Base.Bandage", count = 3},
                {item = "Base.Hammer", count = 1},
            }},
        },
    },
    boss = {
        enabled = false,
        hudRadius = 100,
        points = {}, -- Boss arenas only; choose a clear spawn tile.
        lifetimeMinutes = 15, -- Beijing time: 20:20 notice, 20:30 start.
    },
}
return WHWE_Config
