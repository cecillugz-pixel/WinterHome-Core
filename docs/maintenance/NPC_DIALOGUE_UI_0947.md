# v0.9.47 NPC dialogue UI

Client presentation only. Shared activity chrome, NPC world rendering, NPC service / story actions and their existing callbacks remain unchanged. Main view 1280 px max, portrait about 707x398 at 1920x1080, native aspect, aligned right text/options, compact header, no footer/hotkey hint. Inline error status stays in the dialogue panel. Existing close button and key handler unchanged. Long text/choices continue to scroll; narrow viewport uses stacked fallback.

Imported asset: WinterHome-Weapons commit 532d801704aab1fd44384a9dbda5c667fa203df3, src/modules/gunsmith/assets/textures/WinterHomeGrowth/Gunsmith/Armory/Control.png, Git blob 2f7877e680212f25912320782ebdfde8133869e6. Copied byte-for-byte under the Core activity texture namespace, no runtime Weapons dependency. Clean surfaces and one-pixel borders are native drawing, original Core mountain banner and portraits remain.

The parent commit 706678f9399c1f807b43e03343c464d93f247222 includes the guild reputation threshold change; refresh the new manifest for that pre-existing change. No additional guild code change.

Local targeted Lua 5.4 panel mock test passed (seven viewport sizes, zero/one/four/twenty options, wrapped labels, inline errors, choice/continue/service dispatch, disabled and busy states). Native game/MP and canonical full repository build remain separate; no game launch in this session.
