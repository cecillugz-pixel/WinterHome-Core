# Stage 5 M1–M4 R4 regression suite

The four scripts come from the audited R4 overlay. Run against both current source checkouts, with a Lua interpreter available:

`python tests/stage5/run.py --weapons ../WinterHome-Weapons --lua lua`

The runner materializes the mapped runtime subset into a temporary directory. It does not write into either repository or a game save. The standalone tests simulate missing Kahlua `next` and mocked engine/ModStorage behavior; a pass does not replace real B42.23.0 dedicated-server, client, migration, JFR or complete build validation.
