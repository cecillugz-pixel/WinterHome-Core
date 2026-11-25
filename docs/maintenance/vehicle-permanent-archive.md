# Vehicle archive migration and recovery
- The existing Lua/VCMVehicleStorage/MP_<sanitized server name>/ MVC1 A/B buckets remain the durable authority. Keep this directory outside routine world rollbacks and back it up separately.
- A new claim is acknowledged only after the full archive has been written. The world VCMByVehicleID is a projection rebuilt once at startup. Ordinary driving reuses the existing position sample; only changed data is written. The existing chunk-triggered loaded-vehicle pass handles old entities and legacy snapshots.
- Force restore is independent of PACKED/UNPACKED/RECOVERING. A durable next-generation reservation precedes deletion and creation. Occupied/towed vehicles, invalid placement, corrupt/absent archives and interrupted asset transfers are not safe to bypass.
- Old claims without snapshots are sampled when the original is loaded. Orphans from older versions appear in server VCMStorage logs as LEGACY_ORPHAN (claim ID, packedBy). packedBy can be an administrator, so do not treat it as owner evidence. Verify against the old claim logs/save before using the full-admin-only Lua client command:
```lua
sendClientCommand(getPlayer(), "VCM", "storageAdoptLegacy", { VehicleID = 123, OwnerPlayerID = "verified_username" })
```
- If a crash interrupted a part/fuel extraction, the log reports MUTATION_RECONCILE_REQUIRED. A full admin must reconcile vehicle/player inventories and then use storageResolveMutation with VehicleID and Resolution = "captureLive", "useArchive" or "scrapped". Do not resolve without evidence; player/world/database saves are not one atomic transaction.
- Cargo is intentionally not recreated. Release/scrap retain small non-restorable tombstones so rolled-back claims cannot revive.
- Run the repository's vehicle storage contract and the full local build/check gates before deploying; test the B42 dedicated-server crash and rollback paths on a backup. Pure Lua tests cannot prove the Java vehicle database or third-party salvage reward atomicity.
