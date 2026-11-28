-- Rich document bridge to the shared resource client.
local C=require "MewrenAssets/AssetClient"
local Legacy=require "MewrenNotice/Legacy/MNC_LegacyCore"
local A={TOKEN_PREFIX="MNCCACHE_"}
function A.version() return C.version end
function A.hashForPath(path,scope)
    local name=type(path)=="string" and path:match("^images/(.+)$")
    if not name then return nil end
    return C.lookup(scope or "notice",name) or "00000000"
end
function A.pathForHash(hash)
    local path=C.path(hash)
    if path and not Legacy.findCommandHazard(path) then return path end
end
return A
