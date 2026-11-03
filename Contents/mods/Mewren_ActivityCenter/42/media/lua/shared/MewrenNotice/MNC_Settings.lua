-- Read live sandbox values; defaults also apply to old saves without these keys.
MNC_Settings=MNC_Settings or {}
local O=MNC_Settings
local function values()
    if type(SandboxVars)=="table" and type(SandboxVars.MewrenNotice)=="table" then return SandboxVars.MewrenNotice end
    return {}
end
function O.autoRefresh()
    return values().AutoRefresh~=false
end
function O.refreshIntervalMinutes()
    local minutes=tonumber(values().RefreshIntervalMinutes)
    if not minutes or minutes~=minutes then return 1 end
    return math.max(1,math.min(60,math.floor(minutes)))
end
function O.showUnreadIndicators()
    return values().ShowUnreadIndicators~=false
end
return O
