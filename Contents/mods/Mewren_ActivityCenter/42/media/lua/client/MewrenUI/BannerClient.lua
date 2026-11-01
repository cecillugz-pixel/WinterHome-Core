require "ISUI/ISUIElement"
local Core=require "MewrenUI/BannerCore"
local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local T=require "MewrenActivity/MAC_Transport"
MewrenUI=MewrenUI or {}
if MewrenUI.BannerClient then return MewrenUI.BannerClient end
local C={queue={}}
MewrenUI.BannerClient=C
local Panel=ISUIElement:derive("MewrenBanner")
local function now() return getTimestampMs() end
local function measure(text) return getTextManager():MeasureStringX(UIFont.Medium,text) end
local function viewport()
    local p=getSpecificPlayer and getSpecificPlayer(0)
    local i=p and p:getPlayerNum() or 0
    return getPlayerScreenLeft and getPlayerScreenLeft(i) or 0,
        getPlayerScreenTop and getPlayerScreenTop(i) or 0,
        getPlayerScreenWidth and getPlayerScreenWidth(i) or getCore():getScreenWidth(),
        getPlayerScreenHeight and getPlayerScreenHeight(i) or getCore():getScreenHeight()
end
function Panel:prerender()
    local item=C.current;if not item then return end
    -- Sound and visible lifetime begin on the same first rendered frame.
    if not item.at then item.at=now();C.play(item) end
    local a=Core.alpha(now()-item.at,item.hold)
    self:drawRect(0,0,self.width,self.height,a,31/255,30/255,28/255)
    Style.skin(self,"JournalQuiet",0,0,self.width,self.height,7,a*.86)
    Style.skin(self,"JournalFrame",0,0,self.width,self.height,8,a)
    local text=Style.fit(item.text,UIFont.Medium,getTextManager():getFontHeight(UIFont.Medium),self.width-40)
    self:drawTextCentre(text,self.width/2,(self.height-getTextManager():getFontHeight(UIFont.Medium))/2,
        225/255,222/255,213/255,a,UIFont.Medium)
end
-- Passive overlay: neither buttons nor a hidden click target.
function Panel:onMouseDown() return false end
function Panel:onMouseUp() return false end
function Panel:onMouseMove() return false end
function Panel:onMouseWheel() return false end
local function lines(data,width)
    if data.kind~="reward" then
        local prefix=Core.prefix(data.kind)
        return {Style.fit(prefix..Core.clean(data.title),UIFont.Medium,getTextManager():getFontHeight(UIFont.Medium),width)}
    end
    local result,part={},{}
    for _,r in ipairs(data.rewards or {}) do
        local suffix="x"..tostring(r.amount)
        r={label=Style.fit(Core.label(r),UIFont.Medium,getTextManager():getFontHeight(UIFont.Medium),
            math.max(1,width-measure(Core.prefix("reward")..suffix))),amount=r.amount}
        local candidate={};for i,v in ipairs(part) do candidate[i]=v end;candidate[#candidate+1]=r
        if #part>0 and measure(Core.rewardText(candidate))>width then result[#result+1]=Core.rewardText(part);part={} end
        part[#part+1]=r
    end
    if #part>0 then result[#result+1]=Core.rewardText(part) end
    for i,text in ipairs(result) do result[i]=Style.fit(text,UIFont.Medium,getTextManager():getFontHeight(UIFont.Medium),width) end
    return result
end
function C.show(data)
    if type(data)~="table" or type(data.id)~="string" or #data.id>1024
        or (data.kind~="new" and data.kind~="complete" and data.kind~="reward" and data.kind~="info") then return false end
    -- Every received notice joins the FIFO; no coalescing or queue-size drop.
    local _,_,w=viewport();local width=math.min(1040,w-40)-56
    for _,text in ipairs(lines(data,width)) do
        C.queue[#C.queue+1]={kind=data.kind,key=data.key,text=text,hold=Core.HOLD}
    end
    return true
end
function C.reset()
    if C.panel then C.panel:removeFromUIManager() end
    if C.soundRef and getSoundManager then pcall(function()getSoundManager():stopUISound(C.soundRef)end) end
    C.soundRef=nil
    C.panel=nil;C.current=nil;C.queue={}
end
function C.preload()
    if C.preloaded or not getSoundManager then return end
    local manager=getSoundManager();if not manager then return end
    if manager.CacheSound then
        local ok=pcall(function()manager:CacheSound(Core.SOUND_FILE)end)
        if ok then C.preloaded=true end
    end
end
function C.play(item)
    if not Core.sound(item.kind) then return end
    local ok,ref=pcall(function()return getSoundManager():playUISound(Core.SOUND)end)
    if ok and ref and ref~=0 then C.soundRef=ref
    elseif not C.warnedSound then C.warnedSound=true;print("[MewrenBanner] UI sound did not start: "..Core.SOUND.." ("..tostring(ref)..")") end
end
function C.tick()
    if not getSpecificPlayer or not getSpecificPlayer(0) then return end
    local clock=now();local active=C.current
    C.preload()
    if active and active.at and (clock<active.at or clock-active.at>=Core.FADE_IN+active.hold+Core.FADE_OUT) then
        C.panel:removeFromUIManager();C.panel=nil;C.current=nil
    end
    if not C.current and #C.queue>0 then
        local item=table.remove(C.queue,1);local x,y,w,h=viewport()
        local width=math.min(w-40,math.max(760,math.min(1040,measure(item.text)+56)))
        local height=math.max(60,getTextManager():getFontHeight(UIFont.Medium)+30)
        local panel=Panel:new(x+(w-width)/2,y+Core.top(h),width,height)
        panel:initialise();panel:instantiate();panel:setWantMouseEvents(false)
        panel.javaObject:setConsumeMouseEvents(false)
        panel.javaObject:setAlwaysOnTop(true)
        panel:addToUIManager()
        C.current=item;C.panel=panel
    end
    if C.panel then
        local x,y,w,h=viewport();C.panel:setWidth(math.min(C.panel.width,w-40))
        C.panel:setX(x+(w-C.panel.width)/2);C.panel:setY(y+Core.top(h))
    end
end
local function receive(module,command,data)
    if module==Core.MODULE and command=="show" then C.show(data) end
end
T.registerClient(Core.MODULE,receive)
Events.OnServerCommand.Add(receive)
local tickEvent=Events.OnTickEvenPaused or Events.OnTick
tickEvent.Add(C.tick)
if Events.OnDisconnect then Events.OnDisconnect.Add(C.reset) end
if Events.OnGameStart then Events.OnGameStart.Add(C.preload) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(C.reset) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(i)if i==0 then C.reset() end end) end
return C
