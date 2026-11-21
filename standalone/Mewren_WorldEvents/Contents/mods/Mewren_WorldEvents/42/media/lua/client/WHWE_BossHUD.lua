require "ISUI/ISPanel"
local C = require "WHWE_Config"
local HUD = {}
local Panel = ISPanel:derive("WHWE_BossHUD")
local snapshot, reward, panel, clockOffset, lastServerNow

local function tr(key, ...)
    return getText("IGUI_WHWE_" .. key, ...)
end

local function fit(text, font, width)
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= width then return text end
    while #text > 0 and tm:MeasureStringX(font, text .. "...") > width do
        local last = #text
        while last > 1 and text:byte(last) >= 128 and text:byte(last) <= 191 do
            last = last - 1
        end
        text = text:sub(1, last - 1)
    end
    return text .. "..."
end

local function damageText(amount)
    -- Server ranks in true HP; the Tyrant health HUD displays true HP x 50.
    amount = (tonumber(amount) or 0) * 50
    local whole, fraction = string.format("%.3f", amount):match("^(%d+)(%.%d+)$")
    local grouped = whole:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return grouped .. fraction:gsub("0+$", ""):gsub("%.$", "")
end

local function scheduledTime(ms)
    local second = math.floor(((ms + 28800000) % 86400000) / 1000)
    local hhmm = string.format("%02d:%02d", math.floor(second / 3600), math.floor(second / 60) % 60)
    if second % 60 == 0 then return hhmm end
    return hhmm .. string.format(":%02d", second % 60)
end

local function border(self, x, y, w, h)
    self:drawRect(x, y, w, h, 0.82, 0.075, 0.075, 0.075)
    self:drawRectBorder(x, y, w, h, 0.70, 0.56, 0.55, 0.52)
end

function Panel:prerender()
    local w, y = self.width, 0
    local line, font = self.lineHeight, UIFont.Small
    if self.toast then
        border(self, 0, 0, w, line + 10)
        self:drawText(fit(tr(self.toast.dryRun and "BossHUD_TestSettlement" or "BossHUD_Reward",
            self.toast.detail), font, w - 20),
            10, 5, 0.95, 0.93, 0.88, 1, font)
        y = line + 16
    end
    local data = self.board
    if not data then return end
    border(self, 0, y, w, self.height - y)
    y = y + 7
    local function left(text, x, shade)
        self:drawText(text, x, y, shade, shade, shade, 1, font)
    end
    local function right(text, shade)
        self:drawTextRight(text, w - 10, y, shade, shade, shade, 1, font)
    end
    local function separator()
        self:drawRect(10, y - 2, w - 20, 1, 0.55, 0.43, 0.42, 0.40)
    end
    left(tr(data.privateTest and "BossHUD_TestTitle" or "BossHUD_Title"), 10, 0.95)
    right(tr(data.finished and "BossHUD_Defeated" or
        (data.phase=="pending" and "BossHUD_Pending" or "BossHUD_Running")), 0.90)
    y = y + line + 2
    left(tr("BossHUD_HideAt", scheduledTime(data.expires)), 10, 0.75)
    if not data.finished then
        local sec = math.max(0, math.ceil((data.expires - self.serverNow) / 1000))
        right(string.format("%02d:%02d", math.floor(sec / 60), sec % 60), 0.90)
    end
    y = y + line + 2
    left(tr("BossHUD_Ranking"), 10, 0.95)
    y = y + line + 2
    separator()
    if data.hasScores then
        for i, row in ipairs(data.rows or {}) do
            if i > 10 then break end
            local damage = damageText(row.damage)
            left(tostring(row.rank), 10, 0.92)
            local width = w - 53 - getTextManager():MeasureStringX(font, damage)
            left(fit(row.name, font, width), 34, 0.92)
            right(damage, 0.92)
            y = y + line
        end
    else
        left(fit(tr(data.phase=="pending" and "BossHUD_AwaitingArrival" or "BossHUD_Waiting"),
            font, w-20), 10, 0.75)
        y = y + line
    end
    y = y + 3
    separator()
    self:drawRect(6, y, w - 12, line + 2, 0.38, 0.40, 0.34, 0.21)
    local own = data.selfScore
    self:drawText(tr("BossHUD_Mine", own and damageText(own.damage) or "-"), 10, y,
        0.98, 0.91, 0.76, 1, font)
    self:drawTextRight(own and tr("BossHUD_Rank", tostring(own.rank)) or "-", w - 10, y,
        0.98, 0.91, 0.76, 1, font)
    if not data.privateTest then
        y = y + line + 2
        left(tr("BossHUD_MinRewardDamage", damageText(data.minRewardDamage or 20)), 10, 0.75)
    end
end

function HUD.receive(data)
    local serverNow = data.serverNow
    if type(serverNow) ~= "number" or (lastServerNow and serverNow < lastServerNow) then return end
    lastServerNow = serverNow
    clockOffset = serverNow - getTimestampMs()
    snapshot = data.id and data or nil
end

function HUD.testSettlement(data)
    if data.dryRun~=true or data.paid~=false then return end
    local rank=tonumber(data.rank) or 0
    local damage=tonumber(data.damage) or 0
    local detail=tr("BossHUD_TestSettlementDetail",rank,string.format("%.0f",damage * 50))
    reward={detail=detail,dryRun=true,expires=getTimestampMs()+12000}
end
function HUD.testPayout(data)
    if data.paid~=true or tonumber(data.amount)~=1 then return end
    reward={detail=tr("BossHUD_PrivatePaidDetail"),dryRun=false,
        expires=getTimestampMs()+12000}
end
function HUD.move(data)
    if snapshot and not snapshot.finished and snapshot.id == data.id then
        snapshot.x, snapshot.y = data.x, data.y
    end
end

function HUD.reward(data)
    local detail=data.detail
    if (type(detail)~="string" or detail=="")
        and tonumber(data.coins) and tonumber(data.materials) then
        detail=tr("BossHUD_PublicRewardDetail", tostring(data.coins), tostring(data.materials))
    end
    if type(detail) == "string" and detail ~= "" then
        reward = {detail=detail, expires=getTimestampMs()+8000}
    end
end

local function removePanel()
    if panel then panel:removeFromUIManager(); panel = nil end
end

function HUD.reset()
    snapshot, reward, clockOffset, lastServerNow = nil, nil, nil, nil
    removePanel()
end

function HUD.tick()
    if not snapshot and not reward and not panel then return end
    local now = getTimestampMs()
    local serverNow = now + (clockOffset or 0)
    if snapshot and serverNow >= snapshot.expires then snapshot = nil end
    if reward and now >= reward.expires then reward = nil end
    local player = getSpecificPlayer and getSpecificPlayer(0)
    local board
    if snapshot and player then
        local dx, dy = player:getX() - snapshot.x, player:getY() - snapshot.y
        local radius = snapshot.hudRadius or C.boss.hudRadius or 200
        if dx * dx + dy * dy <= radius * radius then board = snapshot end
    end
    if not player or (not board and not reward) then removePanel(); return end

    local core = getCore()
    local sw, sh = core:getScreenWidth(), core:getScreenHeight()
    local w = math.min(300, math.floor(sw * 0.30))
    local line = getTextManager():getFontHeight(UIFont.Small) + 2
    local rows = board and math.max(1, math.min(10, #(board.rows or {}))) or 0
    local boardHeight = board and ((rows + 4) * line + 19 + (board.privateTest and 0 or line + 2)) or 0
    local toastHeight = reward and (line + (board and 16 or 10)) or 0
    local h = boardHeight + toastHeight
    local x = sw - w - 16
    local y = math.max(12, math.floor(sh * 0.44 - boardHeight / 2 - toastHeight))
    if not panel then
        panel = Panel:new(x, y, w, h)
        panel:initialise()
        panel:instantiate()
        panel:setWantMouseEvents(false)
        panel.javaObject:setConsumeMouseEvents(false)
        panel:addToUIManager()
    end
    if panel.x ~= x then panel:setX(x) end
    if panel.y ~= y then panel:setY(y) end
    if panel.width ~= w then panel:setWidth(w) end
    if panel.height ~= h then panel:setHeight(h) end
    panel.board, panel.toast, panel.lineHeight, panel.serverNow = board, reward, line, serverNow
end

local tickEvent = Events.OnTickEvenPaused or Events.OnTick
if tickEvent then tickEvent.Add(HUD.tick) end
if Events.OnDisconnect then Events.OnDisconnect.Add(HUD.reset) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(HUD.reset) end
return HUD
