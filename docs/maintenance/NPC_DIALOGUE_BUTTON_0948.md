# v0.9.48 NPC dialogue button rendering

The 99×40 Armory Control texture from v0.9.47 was stretched to a roughly 530×38 list row. This distorted the end caps and border. Reuse the native action-button palette from WinterHome-Weapons WHG_R1Theme.lua instead: solid charcoal fill, one-pixel muted bronze frame, subdued gold hover, gray disabled/busy/polling. Exactly one fill and one border per row; no texture stretch or new assets. Delete only the unused NPC-specific imported Control texture and its mapping. The list geometry, labels, clipping, scroll, callbacks and dialogue lifecycle are unchanged.

Verified the exact new Lua source syntax and 120 combinations of width, row height, state and scrollbar in Lua 5.4 with mocked drawing methods. No game-render or full repository gate run. The new manifest also records the pre-existing character-panel changes already on main (parent d14a4d8f1adb6a595f38a6cbbe03c9eb2d581e1d); no edits to those modules in this change.
