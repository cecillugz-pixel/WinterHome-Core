# v0.9.51 NPC management permission

Use the engine's Role.hasCapability(Capability.ToggleGodModHimself) in the shared N.Admin predicate on both client and server. Do not inspect the role name or whether God Mode is currently enabled. Preserve single-player access. Existing NPC management, appearance, placement, relocation and server command gates all use this predicate; no other module's administrator policy changes. Permission denial translations updated. Focused mocked predicate checks passed under Lua 5.4; full repository gate and native multiplayer testing not run.
