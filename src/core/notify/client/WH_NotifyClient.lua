-- WinterHome Core: client-side passive reward & notification banner overlay.
-- Zero-idle: dynamically attaches to OnTick only while banners are active or queued.
require "ISUI/ISUIElement"
local Notify = require "Core/WH_Notify"
local StyleOk, Style = pcall(require, "MewrenActivity/Mainline/MML_JournalStyle")
if not StyleOk then Style = nil end

WH_NotifyClient = WH_NotifyClient or {}
local C = WH_NotifyClient
C.queue = C.queue or {}

local Panel = ISUIElement:derive("WH_NotifyBanner")
local tickAttached = false

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return 0
end

local function measure(text)
    return getTextManager():MeasureStringX(UIFont.Medium, tostring(text or ""))
end

local function fitText(text, maxW)
    if Style and type(Style.fit) == "function" then
        return Style.fit(text, UIFont.Medium, getTextManager():getFontHeight(UIFont.Medium), maxW)
    end
    return tostring(text or "")
end

local function viewport()
    local p = getSpecificPlayer and getSpecificPlayer(0)
    local i = p and p:getPlayerNum() or 0
    return (getPlayerScreenLeft and getPlayerScreenLeft(i) or 0),
        (getPlayerScreenTop and getPlayerScreenTop(i) or 0),
        (getPlayerScreenWidth and getPlayerScreenWidth(i) or getCore():getScreenWidth()),
        (getPlayerScreenHeight and getPlayerScreenHeight(i) or getCore():getScreenHeight())
end

function Panel:prerender()
    local item = C.current
    if not item then return end
    if not item.at then
        item.at = nowMs()
        C.play(item)
    end
    local a = Notify.alpha(nowMs() - item.at, item.hold)
    self:drawRect(0, 0, self.width, self.height, a * 0.92, 31 / 255, 30 / 255, 28 / 255)
    if Style and type(Style.skin) == "function" then
        Style.skin(self, "JournalQuiet", 0, 0, self.width, self.height, 7, a * 0.86)
        Style.skin(self, "JournalFrame", 0, 0, self.width, self.height, 8, a)
    else
        self:drawRectBorder(0, 0, self.width, self.height, a * 0.85, 0.72, 0.62, 0.36)
    end
    local fontH = getTextManager():getFontHeight(UIFont.Medium)
    local iconTex = item.icon and getTexture and getTexture(item.icon) or nil
    local text = fitText(item.text, self.width - (iconTex and 68 or 40))
    local textW = measure(text)
    if iconTex then
        local iconSize = 24
        local totalW = iconSize + 8 + textW
        local startX = math.floor((self.width - totalW) / 2)
        self:drawTextureScaled(iconTex, startX, math.floor((self.height - iconSize) / 2), iconSize, iconSize, a, 1, 1, 1)
        self:drawText(text, startX + iconSize + 8, (self.height - fontH) / 2, 225 / 255, 222 / 255, 213 / 255, a, UIFont.Medium)
    else
        self:drawTextCentre(text, self.width / 2, (self.height - fontH) / 2, 225 / 255, 222 / 255, 213 / 255, a, UIFont.Medium)
    end
end

function Panel:onMouseDown() return false end
function Panel:onMouseUp() return false end
function Panel:onMouseMove() return false end
function Panel:onMouseWheel() return false end

local function buildEntries(data, width)
    if data.kind ~= "reward" then
        local text = fitText(Notify.prefix(data.kind) .. Notify.clean(data.title), width)
        return { { text = text, icon = nil } }
    end
    local result, part, firstIcon = {}, {}, nil
    for _, r in ipairs(data.rewards or {}) do
        if not firstIcon and r.icon then firstIcon = r.icon end
        local suffix = " x" .. tostring(r.amount)
        local entry = {
            currency = r.currency,
            label = fitText(Notify.label(r), math.max(1, width - measure(Notify.prefix("reward") .. suffix))),
            amount = r.amount,
            icon = r.icon,
        }
        local candidate = {}
        for i, v in ipairs(part) do candidate[i] = v end
        candidate[#candidate + 1] = entry
        if #part > 0 and measure(Notify.rewardText(candidate)) > width then
            result[#result + 1] = { text = fitText(Notify.rewardText(part), width), icon = firstIcon }
            part = {}
            firstIcon = r.icon
        end
        part[#part + 1] = entry
    end
    if #part > 0 then
        result[#result + 1] = { text = fitText(Notify.rewardText(part), width), icon = firstIcon }
    end
    return result
end

local function detachTickIfIdle()
    if not C.current and #C.queue == 0 and tickAttached then
        local ev = Events and (Events.OnTickEvenPaused or Events.OnTick)
        if ev then ev.Remove(C.tick) end
        tickAttached = false
    end
end

local function ensureTickAttached()
    if tickAttached then return end
    local ev = Events and (Events.OnTickEvenPaused or Events.OnTick)
    if ev then
        ev.Add(C.tick)
        tickAttached = true
    end
end

function C.show(data)
    if type(data) ~= "table" or type(data.id) ~= "string" or #data.id > 1024 then return false end
    if data.kind ~= "new" and data.kind ~= "complete" and data.kind ~= "reward" and data.kind ~= "info" then
        return false
    end
    local _, _, w = viewport()
    local width = math.min(1040, w - 40) - 56
    for _, row in ipairs(buildEntries(data, width)) do
        C.queue[#C.queue + 1] = {
            kind = data.kind,
            key = data.key,
            text = row.text,
            icon = row.icon,
            hold = data.kind == "reward" and Notify.REWARD_HOLD or Notify.HOLD,
        }
    end
    if #C.queue > 0 then ensureTickAttached() end
    return true
end

function C.reset()
    if C.panel then C.panel:removeFromUIManager() end
    if C.soundRef and getSoundManager then
        pcall(function() getSoundManager():stopUISound(C.soundRef) end)
    end
    C.soundRef = nil
    C.panel = nil
    C.current = nil
    C.queue = {}
    detachTickIfIdle()
end

function C.preload()
    if C.preloaded or not getSoundManager then return end
    local manager = getSoundManager()
    if manager and manager.CacheSound then
        local ok = pcall(function() manager:CacheSound(Notify.SOUND_FILE) end)
        if ok then C.preloaded = true end
    end
end

function C.play(item)
    if not getSoundManager then return end
    local ok, ref = pcall(function() return getSoundManager():playUISound(Notify.SOUND) end)
    if ok and ref and ref ~= 0 then C.soundRef = ref end
end

function C.tick()
    if not getSpecificPlayer or not getSpecificPlayer(0) then return end
    local clock = nowMs()
    local active = C.current
    if active and active.at and (clock < active.at or clock - active.at >= Notify.FADE_IN + active.hold + Notify.FADE_OUT) then
        if C.panel then C.panel:removeFromUIManager() end
        C.panel = nil
        C.current = nil
    end
    if not C.current and #C.queue > 0 then
        local item = table.remove(C.queue, 1)
        local x, y, w, h = viewport()
        local width = math.min(w - 40, math.max(760, math.min(1040, measure(item.text) + 84)))
        local height = math.max(60, getTextManager():getFontHeight(UIFont.Medium) + 30)
        local panel = Panel:new(x + (w - width) / 2, y + Notify.top(h), width, height)
        panel:initialise()
        panel:instantiate()
        panel:setWantMouseEvents(false)
        panel.javaObject:setConsumeMouseEvents(false)
        panel.javaObject:setAlwaysOnTop(true)
        panel:addToUIManager()
        C.current = item
        C.panel = panel
    end
    if C.panel then
        local x, y, w, h = viewport()
        C.panel:setWidth(math.min(C.panel.width, w - 40))
        C.panel:setX(x + (w - C.panel.width) / 2)
        C.panel:setY(y + Notify.top(h))
    end
    detachTickIfIdle()
end

local function receive(moduleName, command, data)
    if moduleName == Notify.MODULE and command == "show" then
        C.show(data)
    end
end

if Events and not C._attached then
    C._attached = true
    if Events.OnServerCommand then Events.OnServerCommand.Add(receive) end
    if Events.OnDisconnect then Events.OnDisconnect.Add(C.reset) end
    if Events.OnGameStart then Events.OnGameStart.Add(C.preload) end
    if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(C.reset) end
    if Events.OnCreatePlayer then
        Events.OnCreatePlayer.Add(function(i)
            if i == 0 then C.reset() end
        end)
    end
end

return C
