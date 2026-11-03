-- The implementation needs server-only ledgers. Shared loading must not
-- require server files: B42 has not registered that search path yet.
if isClient() then return end
local function ensure()
 if not (MewrenGuildServer and MewrenGuildServer._booted) then require 'MewrenGuild/MewrenGuild_Backend' end
end
Events.OnServerStarted.Add(ensure)
Events.OnGameStart.Add(ensure)
return {ensure=ensure}
