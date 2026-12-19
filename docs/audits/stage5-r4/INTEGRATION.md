# Stage 5 M1–M4 R4 integration — 2026-12-19

- Runtime source scope: Core 74 files (15 additions, 59 replacements); Weapons 8 replacements. The R4 overlay contains the cumulative M1, M2, M3 and M4 output, not merely R4 changes.
- Core removes 67 retired runtime mappings and 66 source blobs; the shared casino fingerprint retains its other mapped output. Weapons removes 3 old currency-art files and declares these in its existing retirement list.
- Core manifest is refreshed using the audited file hashes and the verified unchanged Git blob identities from its previous frozen manifest; the intervening MCP_ItemLinksServer.lua change from current main is included. No existing main changes are discarded.
- Source-level checks: all 82 overlay hashes verified; 76 Lua syntax checks and 46 standalone simulated regressions passed. Complete original repository build and B42.23.0 native game/MP/JFR checks were not executed (no authenticated full checkout); do not treat this as Steam or production deployment approval.
- Existing three unmapped source ZIP archives under src/modules (casino.zip, guild.zip, market.zip) predate Stage 5 and are left intact. The full repository gate may report these. Additional historical test compatibility needs the complete repository check.
- Review the original overlay checklist and retirement list here, plus tests/stage5. No old workshop identity or production save is modified.
