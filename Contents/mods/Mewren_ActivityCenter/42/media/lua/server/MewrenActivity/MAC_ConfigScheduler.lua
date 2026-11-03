if isClient and isClient() then return end
MAC_ConfigScheduler=MAC_ConfigScheduler or {}
local S=MAC_ConfigScheduler
if S.loaded then return S end
S.loaded=true
local jobs,order={},{}
local anchor,nextWork=nil,0
function S.minutes(key,notice)
    local vars=SandboxVars and SandboxVars[notice and "MewrenNotice" or "MewrenActivityCenter"] or {}
    local n=tonumber(vars[key]) or 1
    if n~=n then n=1 end
    return math.max(1,math.min(60,math.floor(n)))*60000
end
function S.register(id,interval,phase,run,busy)
    if not jobs[id] then order[#order+1]=id end
    jobs[id]={interval=interval,phase=phase,run=run,busy=busy}
end
function S.tick()
    local now=getTimestampMs()
    if not anchor or now<anchor then anchor=now;nextWork=now;for _,j in pairs(jobs) do j.due=nil end end
    local busy=MAC_ConfigScan and MAC_ConfigScan.busy() or false
    for _,id in ipairs(order) do
        local j=jobs[id];local period=j.interval()
        if not j.due then j.due=anchor+period+j.phase*period;j.period=period
        elseif period~=j.period then j.due=now+period+j.phase*period;j.period=period end
        if j.busy and j.busy() then busy=true end
    end
    if busy or now<nextWork then return end
    local chosen
    for _,id in ipairs(order) do
        local j=jobs[id]
        if now>=j.due and (not chosen or j.due<chosen.due) then chosen=j end
    end
    if chosen then
        -- At most one scan per wall-clock second, including after long pauses.
        chosen.due=now+chosen.period;nextWork=now+1000
        local ok,err=pcall(chosen.run)
        if not ok then print("[MewrenActivity] "..getText("IGUI_MewrenTasks_ConfigCheckErrorLog")..tostring(err)) end
    end
end
local configTickEvent=Events.OnTickEvenPaused or Events.OnTick
configTickEvent.Add(S.tick)
return S
