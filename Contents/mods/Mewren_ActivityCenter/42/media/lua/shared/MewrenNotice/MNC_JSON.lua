-- Compatibility entry: all four consumers use the same JSON decoder.
local Base=require "MewrenActivity/MAC_JSON"
MNC_JSON=MNC_JSON or {}
MNC_JSON.decode=Base.decode
return MNC_JSON
