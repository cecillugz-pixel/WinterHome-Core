# WinterHome World Events — standalone preview v0.1.0

**Test only. Do not upload to the production Steam Workshop before multiplayer validation.**

A lightweight independent mod package belonging to the `WinterHome-Core` world-events project. This preview deliberately does **not** change Core's frozen v0.9.12 path mapping, release manifest, deployed ModID or workshop build. It is intended to be merged into `src/modules/world-events/` only after validation.

## Implemented

- Authoritative server schedule using real wall-clock time and PZ `Events.EveryOneMinute`.
- One active instance per event **type**, with stable instance IDs, fixed-coordinate pool random selection, and avoidance of the previous point when possible.
- Broadcast to all online clients, late-join state request, map marker through game Markers API, direction arrow, UI notice.
- Global ModData save of next trigger, instance state, deferred cleanup; pending entity generation only after chunk/grid square is loaded, never force-loads the map.
- Native **inventory container item** on the ground (currently a duffel bag placeholder, not an animated crate or vehicle). Independent configured loot list. Expiry cleans only the tagged world object when the chunk next loads; contents taken by a player remain theirs.
- Boss adapter registration and completion callback, but **no boss implementation** and **no damage accounting**.
- Admin-only right-click smoke-test options: spawn a drop at your current position, end active airdrop. Authorization checked again by server.

## Before enabling automatic events

Edit `Contents/mods/Mewren_WorldEvents/42/media/lua/shared/WHWE_Config.lua`:

1. Populate `points` with verified outdoor locations, e.g. `{x=..., y=..., z=0, name="SiteA"}`. The default is empty and no scheduled event will create automatically.
2. Configure `airdrop.containerType` as a **native inventory container item** supported by the exact B42 game build, plus `airdrop.loot` using real `Base.*` item IDs; invalid loot IDs are skipped and logged.
3. Choose `airdrop.intervalMinutes`, `airdrop.lifetimeMinutes`. Defaults: 120/30 real minutes. No separate timer for an empty zone.
4. `boss.enabled=false` until the zombie/infection mod installs an adapter. Never enable Boss auto-spawn before integration.

Server-side integration interface:

```lua
local events = require "WHWE_Server"
events.registerBossAdapter(function(event, loadedSquare)
    -- Spawn exactly one boss using the infection mod's authoritative API.
    -- Return true, optionalBossInstanceId on success; false otherwise.
end, function(event, optionalBossInstanceId)
    -- Remove ONLY the event-specific boss, if the zombie mod supports it.
end)
-- On confirmed event boss death:
events.bossDefeated(eventId)
```

All Lua is intentionally ASCII-only; display strings live in CN/EN translations. The timer is not a combat clock and does not change zombie health. It does not scan zombies, alter attack hooks, use map render overrides, or require original AirdropMod / ChopperDrop / JeevesDrops at runtime.

## Smoke test

1. Backup the test server world; install this as an **independent** B42 mod; enable `Mewren_WorldEvents` on server and client.
2. Login with admin access, right click an outdoor tile, select **Test: spawn public airdrop here**. A world bag, map mark and arrows should appear when the relevant chunk is loaded.
3. A second client joins late: it should receive the same current event automatically. Disconnect and rejoin; verify identical event instance and no duplicated bag.
4. End the event through the right-click option; verify marker removal and cleanup, including when the chunk is unloaded.
5. Restart the test server during a pending and spawned event; verify recovery and no duplication.
6. Leave two simultaneous players around the site; open/loot the bag and ensure no extra contents spawn.
7. Only after these tests, fill the coordinate pool and test automatic events. Keep Boss disabled until its external API exists.

**Limitations:** Container uses a plain world bag placeholder; admin menus and map APIs require B42.22.2 multiplayer smoke testing; cleanup behavior of dropped world inventory items should be verified. No tests against a running PZ game have been conducted. If a zombie Boss adapter is absent, Boss is deliberately inert.
