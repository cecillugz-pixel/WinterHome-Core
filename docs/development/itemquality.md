# ItemQuality public API

Core owns the single runtime palette. Grade 1 is recognized but has no color override; unregistered items also remain native. Grades 2–6 use original gunsmith RGB values. Static PNG artwork, gameplay stats, affix generation, persistence and networking are not Core's responsibilities.

`require "WinterHomeItemQuality/ItemQuality"` in shared Lua. Register fixed fullTypes using `registerItem(fullType, tier)` or register a named resolver with `registerResolver(id, fn)`. A resolver receives (item, fullType) and returns integer 1–6 or nil. Fixed entries win; resolver IDs are ordered lexicographically. Register only your own item types. Query with `getTier(item)`, `hasTier(item)`, `getColor(tier)`, `getItemColor(item)`. Colors are fresh RGB triples; nil means preserve native presentation. Do not write a second quality field.

The client hook uses the native row, not global item names. Mixed-quality grouped headers remain native; no item grouping or data is mutated. It does not tint detail/category labels, icons or drag overlays. Requires B42.22.2 in-game validation before release.

## Localized quality names

`getTierId(tier)` returns the stable English identifier (Normal, Good, Excellent, Epic, Legendary, Mythic). `getTierName(tier)` and `getItemTierName(item)` return localized display names. Grade 1 still returns no color override. Business modules must map their own identifiers to numeric grades and use this API for displayed names. No name prefixes or extra item fields are written.
