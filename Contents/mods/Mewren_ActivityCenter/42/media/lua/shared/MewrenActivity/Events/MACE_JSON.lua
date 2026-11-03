-- Compatibility entry: all four consumers use the same JSON decoder.
local Base=require "MewrenActivity/MAC_JSON"
MACE_JSON=MACE_JSON or {}
MACE_JSON.decode=Base.decode
return MACE_JSON
