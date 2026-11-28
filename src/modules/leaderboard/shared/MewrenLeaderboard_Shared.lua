MewrenLeaderboard = MewrenLeaderboard or {}
local LB = MewrenLeaderboard

LB.VERSION = "0.8.57"
LB.MODULE = "MewrenServerLeaderboard"
LB.TOP_LIMIT = 20
-- Total-board sub-tabs only; never register these as weekly reward metrics.
LB.FishingMetrics = {
    {key="fishWeight",labelKey="IGUI_WH_Fish_MaxWeight",valueKey="IGUI_WH_Fish_MaxWeight",format="kilograms",field="fishMaxGrams",extra=true},
    {key="fishing",labelKey="IGUI_WH_Fish_MaxLength",valueKey="IGUI_WH_Fish_MaxLength",format="centimeters",field="bestFishCm"},
    {key="fishCount",labelKey="IGUI_WH_Fish_TotalCount",valueKey="IGUI_WH_Fish_TotalCount",format="integer",field="fishTotalCount",extra=true},
    {key="fishTotalWeight",labelKey="IGUI_WH_Fish_TotalWeight",valueKey="IGUI_WH_Fish_TotalWeight",format="kilograms",field="fishTotalGrams",extra=true},
    {key="fishSpecies",labelKey="IGUI_WH_Fish_Species",valueKey="IGUI_WH_Fish_MaxWeight",format="kilograms",entity="fishSpecies"},
}
LB.FishingMetricByKey = {}
for _, def in ipairs(LB.FishingMetrics) do LB.FishingMetricByKey[def.key]=def end

-- Client-only presentation registration; Core never requires a fishing mod.
function LB.RegisterFishingJournal(opener)
    if type(opener) ~= "function" then return false end
    LB.FishingJournalOpener = opener
    return true
end

-- The UI is metric-driven. Adding another leaderboard should normally mean
-- registering one metric here and teaching the server how that value is fed.
LB.Metrics = LB.Metrics or {}
LB.MetricByKey = LB.MetricByKey or {}

function LB.RegisterMetric(def)
    if type(def) ~= "table" then return false end
    local key = tostring(def.key or "")
    if key == "" or LB.MetricByKey[key] then return false end
    def.key = key
    def.labelKey = tostring(def.labelKey or ("IGUI_MewrenLeaderboard_Tab_" .. key))
    def.valueKey = tostring(def.valueKey or "IGUI_MewrenLeaderboard_Column_Value")
    def.format = tostring(def.format or "integer")
    def.field = tostring(def.field or key)
    def.sandboxOption = def.sandboxOption or ("Enable" .. key:sub(1, 1):upper() .. key:sub(2))
    LB.MetricByKey[key] = def
    table.insert(LB.Metrics, def)
    return true
end

local builtins = {
    { key = "playerLevel", labelKey = "IGUI_MewrenLeaderboard_Tab_PlayerLevel", valueKey = "IGUI_MewrenLeaderboard_Value_PlayerLevel", format = "integer", field = "playerLevel" },
    { key = "totalKills", labelKey = "IGUI_MewrenLeaderboard_Tab_TotalKills", valueKey = "IGUI_MewrenLeaderboard_Value_Kills", format = "integer", field = "totalKills" },
    { key = "bestSurvival", labelKey = "IGUI_MewrenLeaderboard_Tab_BestSurvival", valueKey = "IGUI_MewrenLeaderboard_Value_Time", format = "hours", field = "bestHours" },
    { key = "guild", labelKey = "IGUI_MewrenLeaderboard_Tab_Guild", format = "integer", entity = "guild", nameKey = "IGUI_MewrenLeaderboard_Column_Guild", sandboxOption = "EnableGuild" },
    { key = "deaths", labelKey = "IGUI_MewrenLeaderboard_Tab_Deaths", valueKey = "IGUI_MewrenLeaderboard_Value_Deaths", format = "integer", field = "deaths" },
    { key = "balance", labelKey = "IGUI_MewrenLeaderboard_Tab_Balance", valueKey = "IGUI_MewrenLeaderboard_Value_Balance", format = "integer", field = "balance" },
    { key = "fishing", labelKey = "IGUI_MewrenLeaderboard_Tab_Fishing", valueKey = "IGUI_MewrenLeaderboard_Value_Fishing", format = "centimeters", field = "bestFishCm" },
}

if #LB.Metrics == 0 then
    for _, def in ipairs(builtins) do LB.RegisterMetric(def) end
end

-- Game strings use UTF-16 code units; offline tooling may use UTF-8 bytes.
-- Return complete code points in both runtimes, including surrogate pairs.
function LB.NextCharacter(text,index)
    local first=text:byte(index)
    if not first then return nil,index end
    local length=1
    if first>=55296 and first<=56319 then
        local second=text:byte(index+1)
        if second and second>=56320 and second<=57343 then length=2 end
    elseif first>=194 and first<=244 then
        local candidate=first<224 and 2 or (first<240 and 3 or 4)
        local valid=true
        for i=1,candidate-1 do
            local value=text:byte(index+i)
            if not value or value<128 or value>191 then valid=false;break end
        end
        if valid then length=candidate end
    end
    return text:sub(index,index+length-1),index+length
end

function LB.SafeText(key, fallback)
    if type(key)~="string" or key=="" then return fallback or "" end
    local value = nil
    if getText then
        local ok, result = pcall(getText, key)
        if ok then value = result end
    end
    if type(value) == "string" and value ~= "" and value ~= key then return value end
    return fallback or key
end

return LB
