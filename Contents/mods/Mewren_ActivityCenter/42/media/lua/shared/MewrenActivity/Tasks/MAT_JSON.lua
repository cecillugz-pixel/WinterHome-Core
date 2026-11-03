-- Compatibility entry: daily task state additionally supports null=>false
-- as the historical MAT decoder did. Encoding remains byte-for-byte stable.
local Base=require "MewrenActivity/MAC_JSON"
MAT_JSON=MAT_JSON or {}
function MAT_JSON.decode(text) return Base.decode(text,true) end
MAT_JSON.encode=Base.encode
return MAT_JSON
