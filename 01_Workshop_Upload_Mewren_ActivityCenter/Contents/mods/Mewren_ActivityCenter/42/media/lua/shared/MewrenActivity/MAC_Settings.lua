MAC_Settings=MAC_Settings or {}
local S=MAC_Settings
function S.eventRefreshMilliseconds()
    local settings=SandboxVars and SandboxVars.MewrenActivityCenter
    local value=tonumber(settings and settings.EventRefreshMinutes)
    if not value or value~=value or value==math.huge or value==-math.huge then value=1 end
    return math.max(1,math.min(60,math.floor(value)))*60000
end
return S
