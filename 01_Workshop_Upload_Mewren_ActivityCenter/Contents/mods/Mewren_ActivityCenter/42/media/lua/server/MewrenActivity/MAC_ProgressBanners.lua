if isClient and isClient() then return end
local Banner=require "MewrenUI/BannerServer"
local P={states=setmetatable({},{__mode="k"})}
local function snapshot(domain,row)
    local out={}
    for id,t in pairs(row.tasks or {}) do
        local d=t.definition
        local key=domain=="main" and id or d.id
        out[key]={accepted=t.acceptedAt,done=domain=="main" and t.completedAt~=nil or
            (domain=="daily" and t.progress>=d.objective.target),
            claimed=domain=="main" and t.completedAt~=nil and t.reward.status=="done" or (domain=="daily" and t.claimed==true)}
    end
    return out
end
local function state(player,domain,row)
    local all=P.states[player]
    if not all then all={};P.states[player]=all end
    local key=tostring(row.account)..":"..tostring(row.day or "main")
    local saved=all[domain]
    if not saved or saved.key~=key then
        saved={key=key,tasks=snapshot(domain,row),sampled={}};all[domain]=saved
    end
    return saved
end
function P.prime(player,domain,row)
    if player and row then pcall(state,player,domain,row) end
end
function P.sampled(player,row,id)
    pcall(function()state(player,"main",row).sampled[id]=row.tasks[id].acceptedAt end)
end
local function observe(player,domain,row,cfg)
    local saved=state(player,domain,row)
    local after=snapshot(domain,row);local ordered={}
    for id,t in pairs(row.tasks or {}) do ordered[#ordered+1]={id=domain=="main" and id or t.definition.id,t=t} end
    table.sort(ordered,function(a,b)
        local x,y=a.t.acceptedAt or 0,b.t.acceptedAt or 0
        return x==y and a.id<b.id or x<y
    end)
    -- A task can produce all three transitions in one observation. Emit every
    -- transition in order; the client presents them one by one with one sound.
    for _,pair in ipairs(ordered) do
        local t,id=pair.t,pair.id;local prior=saved.tasks[id];local current=after[id]
        local fresh=not prior or prior.accepted~=current.accepted
        local key=domain..":"..saved.key..":"..id..":"..tostring(current.accepted or "daily")
        local definition=cfg and cfg.tasks[id] or t.definition
        if domain=="main" and fresh then
            Banner.show(player,"new",definition.title,key)
        end
        if current.done and (fresh or not prior.done) then
            Banner.show(player,"complete",definition.title,key)
        end
        if current.claimed and (not prior or not prior.claimed or prior.accepted~=current.accepted) then
            local rewardKey=saved.key..":"..id..":"..tostring(current.accepted or "daily")
            local rewards=domain=="main" and t.definition.rewards or {row.rules.reward}
            Banner.reward(player,rewards,domain..":reward:"..rewardKey)
        end
    end
    saved.tasks=after
end
function P.observe(player,domain,row,cfg)
    if not player or not row then return end
    local ok,err=pcall(observe,player,domain,row,cfg)
    if not ok and not P.warned then P.warned=true;print("[MewrenBanner] progress feedback: "..tostring(err)) end
end
return P
