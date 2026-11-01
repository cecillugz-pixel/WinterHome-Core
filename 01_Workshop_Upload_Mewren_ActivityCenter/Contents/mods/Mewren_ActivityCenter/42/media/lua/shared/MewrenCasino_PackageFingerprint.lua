if MewrenCasinoPackageFingerprint == "0.8.57-integrated" then return end
MewrenCasinoPackageFingerprint = "0.8.57-integrated"
-- Build 42 package identity marker (client and host/server).
-- This file only prints once at Lua load and does not touch saves/gameplay.
local role = "singleplayer"
if type(isServer) == "function" and isServer() then
    role = "server"
elseif type(isClient) == "function" and isClient() then
    role = "client"
end
print("[MewrenCasino] PACKAGE=v0.8.57-integrated ROLE=" .. role .. " COMMON_REGISTRY=1")
