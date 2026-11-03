-- Bridge the reused rich text image tokens to the current server namespace/cache.
require "MewrenNotice/MNC_Core"
MNC_ImageAdapter=MNC_ImageAdapter or {}
local A=MNC_ImageAdapter
A.TOKEN_PREFIX="MNCCACHE_"
function A.version()
    return MewrenNoticeClient and MewrenNoticeClient.imageVersion or 0
end
function A.hashForPath(path)
    local name=type(path)=="string" and path:match("^images/(.+)$")
    if not name then return nil end
    local C=MewrenNoticeClient
    if not C or not C.loaded then
        require "MewrenNotice/MNC_Client"
        C=MewrenNoticeClient
    end
    if not C.snapshot then C.request() end
    local image=C and C.snapshot and C.snapshot.imagesByName[name]
    if C and C.imageTexture then C.imageTexture(name) end
    -- A synchronized path never goes directly into Texture's negative cache.
    return image and image.hash or "00000000"
end
function A.pathForHash(hash)
    local C=MewrenNoticeClient
    return C and C.imageReady[hash] and C.imagePath and C.imagePath(hash) or nil
end
return A
