-- Generic NPC service contract. Historical entity and protocol keys stay unchanged.
MewrenNPC=MewrenNPC or {}
local N=MewrenNPC
N.MODULE="MewrenBanditService"
N.VERSION="0.9.46-world-mannequin"
N.Stationary=require "MewrenBandit/StationaryMode"
N.Services=N.Services or {}
N.Views=N.Views or {}
-- Older casino adapters check this table before registering services.
-- It remains empty: named NPC templates are no longer stored or applied.
N.Presets={}
N.Actions=N.Actions or {}
N.Config={interactRadius=3,interestRadius=64,maxNPCs=32,ticketMS=120000}
function N.Text(key) return "{MN:"..key.."}" end
function N.Localize(s)
    if type(s)~="string" then return s end
    return (s:gsub("{MN:([%w_]+)}",function(k) return getText(k) end))
end
-- Keep the existing definition's `name` as the sole saved name.
-- For a loaded character, the game's SurvivorDesc mirrors this value.
-- N.Localize also resolves historical saved name tokens; no name migration.
function N.Copy(v)
    if type(v)~="table" then return v end
    local out={};for k,x in pairs(v) do out[k]=N.Copy(x) end;return out
end
function N.Near(player,pos,radius)
    return player and pos and not player:isDead() and math.floor(player:getZ())==math.floor(pos.z)
        and (player:getX()-pos.x)^2+(player:getY()-pos.y)^2<=radius^2
end
function N.Admin(player)
    if not player then return false end
    if not isClient() and not isServer() then return true end
    local role=player:getRole()
    return role~=nil and role:hasCapability(Capability.ToggleGodModHimself)
end
function N.Position(pos)
    if type(pos)~="table" then return nil end
    for _,k in ipairs({"x","y","z"}) do
        local n=pos[k];if type(n)~="number" or n~=n or math.abs(n)>100000 then return nil end
    end
    if pos.z~=math.floor(pos.z) or pos.z < -32 or pos.z>32 then return nil end
    return {x=pos.x,y=pos.y,z=pos.z}
end
-- Compatibility for deployed business adapters. Import individual actions
-- only; discard the role name, ordering and template entirely.
function N.RegisterPreset(key,spec)
    for _,a in ipairs(spec.actions or {}) do
        if not N.Actions[a.id] then N.Actions[a.id]=N.Copy(a) end
    end
end
function N.RegisterService(key,spec) N.Services[key]=spec end
function N.ActionCatalog()
    local out,seen,keys={},{},{}
    for id in pairs(N.Actions) do keys[#keys+1]=id end
    table.sort(keys)
    for _,id in ipairs(keys) do
        local a=N.Actions[id]
        seen[id]=true
        out[#out+1]={id=id,label=a.label,service=a.service,ready=N.Services[a.service]~=nil}
    end
    local services={};for key,spec in pairs(N.Services) do if spec.label then services[#services+1]=key end end
    table.sort(services)
    for _,key in ipairs(services) do
        local spec=N.Services[key];local id=spec.actionID or key
        if not seen[id] then seen[id]=true;out[#out+1]={id=id,label=spec.label,service=key,ready=true} end
    end
    return out
end
function N.ValidName(value)
    if type(value)~="string" or #value>128 then return nil end
    value=value:match("^%s*(.-)%s*$")
    if value=="" or value:find("[%c<>{}%[%]]") then return nil end
    local count=0
    for i=1,#value do local b=value:byte(i);if b<128 or b>=192 then count=count+1 end end
    if count>32 then return nil end
    return value
end
function N.RegisterView(key,view) N.Views[key]=view end
function N.Binding(body)
    local e=type(body)=="table" and body.stationaryAnchor and body.definition
    return e and N.Client and N.Client.entries[e.id]==e and e or nil
end
function N.Brain(body)
    if type(body)~="table" or not body.stationaryAnchor then return nil end
    local d=body.definition
    if d.brain then return d.brain end
    return N.Server and N.Server.FindBrain(d.id) or nil
end
return N
