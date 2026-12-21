-- Shared resource address and protocol; no dependency on article snapshots.
local A={MODULE="WinterHomeAssets",MAX_IMAGE=2*1024*1024,CHUNK=2048,TTL=60000,
    ROOT={activity="activity",notice="notices"},
    LEGACY_ROOT={activity="MewrenActivityCenter/activities/images",notice="MewrenActivityCenter/notices/images"},
    CACHE="activity/cache/images"}
function A.now() return getTimestampMs() end
function A.native(path)
    local sep=getFileSeparator and getFileSeparator() or "/"
    return (path:gsub("/",function()return sep end))
end
function A.validName(name)
    return type(name)=="string" and #name<=100 and name:match("^[%w_%-%.]+$")~=nil
        and not name:find("..",1,true) and name:lower():match("%.png$")~=nil
end
function A.key(scope,name)
    if A.ROOT[scope] and A.validName(name) then return scope.."/"..name end
end
function A.path(key)
    if type(key)~="string" then return nil end
    local scope,name=key:match("^([^/]+)/([^/]+)$")
    if A.key(scope,name) then return A.native(A.ROOT[scope].."/"..name) end
end
function A.legacyPath(key)
    if type(key)~="string" then return nil end
    local scope,name=key:match("^([^/]+)/([^/]+)$")
    if A.key(scope,name) and A.LEGACY_ROOT[scope] then return A.native(A.LEGACY_ROOT[scope].."/"..name) end
end
function A.validHash(h) return type(h)=="string" and #h==16 and h:match("^[0-9a-f]+$")~=nil end
function A.integer(n,lo,hi) return type(n)=="number" and n==math.floor(n) and n>=lo and n<=hi end
return A
