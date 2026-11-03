require "ISUI/ISPanel"

YeseMarket = YeseMarket or {}

local Dialog = {}
YeseMarket.DialogMysteryBoxRoll = Dialog

-- 轮盘卡片与节奏常量（序列 = 12 诱饵 + 赢家 + 8 诱饵，与结果无关，纯展示）
local CARD_SIZE = 56
local CARD_GAP = 8
local CARD_STRIDE = CARD_SIZE + CARD_GAP
local REEL_DECOYS_BEFORE = 12
local REEL_DECOYS_AFTER = 8
local REEL_HEIGHT = 80
local MAX_ANIMATED = 12
-- 逐次提速：第一件 1800ms，每件递减 300ms、下限 900ms，最后一件 1300ms 收尾；
-- 落定停顿 500ms。5 件总长约 8.7 秒（1800/1500/1200/900/1300 + 4 次停顿）
local FIRST_DURATION_MS = 1800
local DURATION_STEP_MS = 300
local MIN_DURATION_MS = 900
local FINAL_DURATION_MS = 1300
local LANDED_PAUSE_MS = 500
-- 落定爆点：赢家卡 pop 时长；摘要图标递进 pop 时长
local WINNER_POP_MS = 180
local SUMMARY_POP_MS = 80
local SUMMARY_ICON = 32
local SUMMARY_ICON_GAP = 6
local SUMMARY_MAX_ROWS = 4
local CONTENT_WIDTH = 520
local CONTENT_PAD = 20

-- easeOutBack：冲过 1 再弹回，赢家卡过线再回中心
local EASE_C1 = 1.70158
local EASE_C3 = EASE_C1 + 1

-- 中心聚焦带（半透 Action 色，宽度递减叠出渐变）与落定光晕（Success 三层递减描边）
local FOCUS_BAND_LAYERS = {
    { width = 60, alpha = 0.05 },
    { width = 44, alpha = 0.09 },
    { width = 28, alpha = 0.13 },
}
local WINNER_GLOW_LAYERS = {
    { pad = 2, alpha = 0.90 },
    { pad = 5, alpha = 0.45 },
    { pad = 8, alpha = 0.22 },
}
-- 指针实心三角：逐行 2px 高堆叠，宽度递减（尖端朝卡片）
local POINTER_ROWS = { 13, 11, 9, 7, 5, 3 }
local POINTER_ROW_HEIGHT = 2

local function isResolvedTranslation(value, key)
    value = tostring(value or "")
    key = tostring(key or "")
    return value ~= "" and value ~= key and value ~= "IGUI_YeseMarket_" .. key
end

local function tx(context, key, ...)
    if context ~= nil and context.text ~= nil then
        local ok, value = pcall(context.text, key, ...)
        if ok and isResolvedTranslation(value, key) then
            return tostring(value)
        end
        if key ~= "State_ContentUnavailable" then
            local fallbackOk, fallback = pcall(context.text, "State_ContentUnavailable")
            if fallbackOk and isResolvedTranslation(fallback, "State_ContentUnavailable") then
                return tostring(fallback)
            end
        end
    end
    return ""
end

local function randInt(minValue, maxValue)
    if maxValue < minValue then
        maxValue = minValue
    end
    if ZombRand then
        return minValue + ZombRand(maxValue - minValue + 1)
    end
    return minValue + math.floor(math.random() * (maxValue - minValue + 1))
end

local function nowMs()
    if getTimestampMs then
        return getTimestampMs()
    end
    return 0
end

-- 工程无音效先例，playUISound 一律 pcall 包裹，音效缺失不影响动画
local function playUISound(name)
    if getSoundManager == nil then
        return
    end
    pcall(function()
        local manager = getSoundManager()
        if manager ~= nil then
            manager:playUISound(name)
        end
    end)
end

-- 物品定义缓存：miss 也缓存（false），避免每帧重试引擎调用
local itemDefinitionCache = {}
local function itemDefinition(fullType)
    fullType = tostring(fullType or "")
    if fullType == "" then
        return nil
    end
    local cached = itemDefinitionCache[fullType]
    if cached ~= nil then
        if cached == false then
            return nil
        end
        return cached
    end
    local definition = nil
    local manager = getScriptManager and getScriptManager() or nil
    if manager ~= nil then
        local ok, value = pcall(function()
            return manager:getItem(fullType)
        end)
        if ok then
            definition = value
        end
    end
    itemDefinitionCache[fullType] = definition or false
    return definition
end

-- drawScriptItemIcon(scriptItem, x, y, a, w, h)：第 4 参是 alpha（ISUIElement.lua:1184）
local function drawItemIcon(ui, fullType, x, y, size, alpha)
    local definition = itemDefinition(fullType)
    if definition == nil then
        return false
    end
    local ok = pcall(function()
        ui:drawScriptItemIcon(definition, x, y, alpha or 1, size, size)
    end)
    return ok == true
end

-- 序列：12 诱饵 + 赢家（0-based 索引 REEL_DECOYS_BEFORE）+ 8 诱饵；
-- 相邻卡片尽量不同（含赢家两侧），奖池只有一个条目时自然重复
local function buildReelSequence(winner, decoys)
    local sequence = {}
    local decoyCount = type(decoys) == "table" and #decoys or 0
    local function pickDecoy(avoid)
        if decoyCount <= 0 then
            return winner
        end
        local picked = tostring(decoys[randInt(1, decoyCount)] or winner)
        if picked == avoid and decoyCount > 1 then
            picked = tostring(decoys[randInt(1, decoyCount)] or winner)
        end
        return picked
    end
    local previous = nil
    for index = 1, REEL_DECOYS_BEFORE do
        local avoid = previous
        if index == REEL_DECOYS_BEFORE then
            avoid = winner
        end
        previous = pickDecoy(avoid)
        table.insert(sequence, previous)
    end
    table.insert(sequence, winner)
    previous = winner
    for _ = 1, REEL_DECOYS_AFTER do
        previous = pickDecoy(previous)
        table.insert(sequence, previous)
    end
    return sequence
end

-- 逐次提速：最后一件回到 FINAL_DURATION_MS 做收尾悬念
local function spinDurationMs(index, total)
    if total > 1 and index == total then
        return FINAL_DURATION_MS
    end
    return math.max(MIN_DURATION_MS, FIRST_DURATION_MS - (index - 1) * DURATION_STEP_MS)
end

-------------------------------------------------------------------------------
-- 单条轮盘：一个实例串行复用，每转一件由 modal reset 成下一个赢家重洗序列
-- 状态机：idle → spinning → landed（modal 停顿后 collect 并 reset 回 spinning）
-------------------------------------------------------------------------------
local MysteryBoxReel = ISPanel:derive("YeseMarketMysteryBoxReel")

function MysteryBoxReel:new(x, y, width, theme)
    local o = ISPanel.new(self, x, y, width, REEL_HEIGHT)
    o.theme = theme
    o.winner = ""
    o.sequence = {}
    o.winIndex = REEL_DECOYS_BEFORE
    o.durationMs = FIRST_DURATION_MS
    o.startAtMs = 0
    o.landedAtMs = 0
    o.progress = 0
    o.state = "idle"
    o.lastTickIndex = -1
    o.background = false
    o.border = false
    return o
end

function MysteryBoxReel:reset(winner, decoys, durationMs)
    self.winner = tostring(winner or "")
    self.sequence = buildReelSequence(self.winner, decoys)
    self.durationMs = math.max(200, math.floor(tonumber(durationMs) or FIRST_DURATION_MS))
    self.progress = 0
    self.lastTickIndex = -1
    self.landedAtMs = 0
    self.state = "idle"
end

function MysteryBoxReel:start(startAtMs)
    self.startAtMs = tonumber(startAtMs) or nowMs()
    self.state = "spinning"
end

function MysteryBoxReel:forceLand()
    self.progress = 1
    self.landedAtMs = nowMs()
    self.state = "landed"
end

function MysteryBoxReel:prerender()
    ISPanel.prerender(self)
    -- 状态推进只在这里做，render 纯绘制；绝对墙钟驱动，掉帧不减速
    if self.state == "spinning" then
        local elapsed = nowMs() - self.startAtMs
        if elapsed >= 0 then
            local t = math.min(1, elapsed / self.durationMs)
            local inv = t - 1
            self.progress = 1 + EASE_C3 * inv * inv * inv + EASE_C1 * inv * inv
            -- tick 音：由 progress 反推当前居中卡片索引；回弹过冲段 progress>1 要 clamp，避免误播
            local clamped = self.progress
            if clamped > 1 then
                clamped = 1
            elseif clamped < 0 then
                clamped = 0
            end
            local index = math.floor(clamped * self.winIndex + 0.5)
            if index ~= self.lastTickIndex then
                self.lastTickIndex = index
                playUISound("UISelectListItem")
            end
            if t >= 1 then
                self.progress = 1
                self.landedAtMs = nowMs()
                self.state = "landed"
                playUISound("UIActivateButton")
            end
        end
    end
    if self.theme ~= nil and self.theme.DrawRoundedSurface ~= nil then
        local colors = self.theme.Colors or {}
        self.theme.DrawRoundedSurface(self, 0, 0, self.width, self.height, {
            fill = colors.Black,
            alpha = 0.72,
            border = colors.BorderSoft,
            radius = 8,
        })
    end
end

function MysteryBoxReel:render()
    local colors = self.theme ~= nil and self.theme.Colors or {}
    local borderColor = colors.BorderSoft or { r = 88/255, g = 101/255, b = 104/255, a = 0.68 }
    local fillColor = colors.PanelRaised or { r = 61/255, g = 69/255, b = 70/255, a = 0.98 }
    local actionColor = colors.Action or { r = 190/255, g = 165/255, b = 120/255, a = 1 }
    local successColor = colors.Success or { r = 169/255, g = 191/255, b = 174/255, a = 1 }
    local centerX = math.floor(self.width / 2)
    local centerY = math.floor(self.height / 2)
    local cardTop = centerY - math.floor(CARD_SIZE / 2)
    -- 中心聚焦带：画在卡片之下，半透 Action 色宽度递减叠出渐变
    for _, layer in ipairs(FOCUS_BAND_LAYERS) do
        self:drawRect(centerX - math.floor(layer.width / 2), 4, layer.width, self.height - 8,
            layer.alpha, actionColor.r, actionColor.g, actionColor.b)
    end
    local scroll = self.progress * (self.winIndex * CARD_STRIDE)
    local firstX = centerX - math.floor(CARD_SIZE / 2) - scroll
    local now = nowMs()
    -- 视口裁剪 + AABB 剔除，21 张卡只画可见的几张
    self:setStencilRect(2, 2, math.max(0, self.width - 4), math.max(0, self.height - 4))
    for index, fullType in ipairs(self.sequence) do
        local cardX = math.floor(firstX + (index - 1) * CARD_STRIDE)
        if cardX + CARD_SIZE >= 0 and cardX <= self.width then
            local cardCenterX = cardX + math.floor(CARD_SIZE / 2)
            -- 中心聚焦：卡片亮度/透明度按离中心距离衰减（中心 1.0，视口边缘 ~0.45）
            local distance = math.abs(cardCenterX - centerX) / math.max(1, self.width / 2)
            local fade = 1 - 0.55 * math.min(1, distance)
            local isWinner = index == self.winIndex + 1
            local landed = isWinner and self.state == "landed"
            -- 落定爆点：赢家卡 180ms 内 scale 1.0→1.3→1.0
            local popScale = 1
            if landed then
                local popT = (now - self.landedAtMs) / WINNER_POP_MS
                if popT >= 0 and popT < 1 then
                    popScale = 1 + 0.3 * math.sin(popT * math.pi)
                end
            end
            if self.theme ~= nil and self.theme.DrawRoundedSurface ~= nil then
                self.theme.DrawRoundedSurface(self, cardX, cardTop, CARD_SIZE, CARD_SIZE, {
                    fill = fillColor,
                    alpha = (tonumber(fillColor.a) or 0.98) * fade,
                    border = borderColor,
                    borderAlpha = (tonumber(borderColor.a) or 0.68) * fade,
                    radius = 6,
                })
            end
            -- 落定光晕：Success 三层 alpha 递减描边
            if landed and self.theme ~= nil and self.theme.DrawRoundedBorder ~= nil then
                for _, layer in ipairs(WINNER_GLOW_LAYERS) do
                    self.theme.DrawRoundedBorder(self, cardX - layer.pad, cardTop - layer.pad,
                        CARD_SIZE + layer.pad * 2, CARD_SIZE + layer.pad * 2, 8,
                        successColor, layer.alpha * fade)
                end
            end
            local iconSize = math.floor((CARD_SIZE - 14) * popScale)
            local iconX = cardCenterX - math.floor(iconSize / 2)
            local iconY = centerY - math.floor(iconSize / 2)
            if not drawItemIcon(self, fullType, iconX, iconY, iconSize, fade) then
                local textColor = colors.TextMuted or { r = 173/255, g = 179/255, b = 174/255, a = 1 }
                self:drawTextCentre("?", cardCenterX, centerY - 8,
                    textColor.r, textColor.g, textColor.b, fade, UIFont.Medium)
            end
        end
    end
    self:clearStencilRect()
    -- 中央指针：实心三角（2px 行逐行堆叠，尖端朝卡片），Action 色
    local pointerAlpha = tonumber(actionColor.a) or 1
    for row, rowWidth in ipairs(POINTER_ROWS) do
        local rowX = centerX - math.floor(rowWidth / 2)
        local topY = cardTop - #POINTER_ROWS * POINTER_ROW_HEIGHT + (row - 1) * POINTER_ROW_HEIGHT
        local bottomY = cardTop + CARD_SIZE + #POINTER_ROWS * POINTER_ROW_HEIGHT - row * POINTER_ROW_HEIGHT
        self:drawRect(rowX, topY, rowWidth, POINTER_ROW_HEIGHT, pointerAlpha, actionColor.r, actionColor.g, actionColor.b)
        self:drawRect(rowX, bottomY, rowWidth, POINTER_ROW_HEIGHT, pointerAlpha, actionColor.r, actionColor.g, actionColor.b)
    end
end

-------------------------------------------------------------------------------
-- 模态本体：全屏面板自带暗化遮罩，内容用 CreateModal 外壳居中；
-- 抽几件就依次转几次，落定一件立即递进摘要，全部落定后出"收下"
-------------------------------------------------------------------------------
local MysteryBoxRollModal = ISPanel:derive("YeseMarketDialogMysteryBoxRoll")

function MysteryBoxRollModal:new(context, ownerPage, payload)
    local core = getCore and getCore() or nil
    local screenWidth = core ~= nil and math.max(1, math.floor(core:getScreenWidth())) or 1280
    local screenHeight = core ~= nil and math.max(1, math.floor(core:getScreenHeight())) or 720
    local o = ISPanel.new(self, 0, 0, screenWidth, screenHeight)
    o.context = context
    o.ownerPage = ownerPage
    o.background = false
    o.border = false
    -- 结果清洗：只保留非空字符串
    o.results = {}
    local rawResults = type(payload) == "table" and payload.results or nil
    if type(rawResults) == "table" then
        for _, fullType in ipairs(rawResults) do
            fullType = tostring(fullType or "")
            if fullType ~= "" then
                table.insert(o.results, fullType)
            end
        end
    end
    o.decoys = type(payload) == "table" and type(payload.decoys) == "table" and payload.decoys or {}
    -- 动画上限 MAX_ANIMATED 件，超出的结果全部落定后一次性补进摘要
    o.animatedCount = math.min(#o.results, MAX_ANIMATED)
    -- 摘要网格尺寸（位置预留，逐件递进填入）
    local summaryPerRow = math.max(1, math.floor((CONTENT_WIDTH - CONTENT_PAD * 2) / (SUMMARY_ICON + SUMMARY_ICON_GAP)))
    local summaryRows = math.max(1, math.min(SUMMARY_MAX_ROWS, math.ceil(#o.results / summaryPerRow)))
    o.summaryPerRow = summaryPerRow
    o.summaryRows = summaryRows
    local metrics = context.theme.Metrics
    o.summaryLineHeight = math.max(22, metrics.SmallFontHeight + 4)
    o.summaryTop = metrics.ModalHeaderHeight + REEL_HEIGHT + 10
    local contentHeight = o.summaryTop + o.summaryLineHeight
        + summaryRows * (SUMMARY_ICON + SUMMARY_ICON_GAP) + 10 + metrics.ControlHeight + 34
    if contentHeight > screenHeight - 40 then
        contentHeight = math.max(200, screenHeight - 40)
    end
    o.contentWidth = CONTENT_WIDTH
    o.contentHeight = contentHeight
    o.contentX = math.max(0, math.floor((screenWidth - CONTENT_WIDTH) / 2))
    o.contentY = math.max(0, math.floor((screenHeight - contentHeight) / 2))
    o.controls = {}
    o.reel = nil
    o.spinIndex = 0
    o.summaryItems = {}
    o.done = false
    o.closed = false
    return o
end

function MysteryBoxRollModal:initialise()
    ISPanel.initialise(self)
    self:instantiate()
    local primitives = self.context and self.context.primitives
    if primitives == nil then
        return
    end
    self.controls.shell = primitives.CreateModal(self.contentX, self.contentY, self.contentWidth, self.contentHeight, {
        title = tx(self.context, "MysteryBoxRollTitle"),
    })
    self.controls.shell:initialise()
    self:addChild(self.controls.shell)
    local theme = self.context and self.context.theme or nil
    local metrics = theme.Metrics
    self.reel = MysteryBoxReel:new(CONTENT_PAD, metrics.ModalHeaderHeight, self.contentWidth - CONTENT_PAD * 2, theme)
    self.reel:initialise()
    self.controls.shell:addChild(self.reel)
    local buttonY = self.contentHeight - metrics.ControlHeight - 20
    self.controls.skip = primitives.CreateButton(self.contentWidth - CONTENT_PAD - 118, buttonY, 118, metrics.ControlHeight,
        tx(self.context, "MysteryBoxRollSkip"), self, self.skip, "muted")
    self.controls.skip:initialise()
    self.controls.shell:addChild(self.controls.skip)
    self.controls.claim = primitives.CreateButton(self.contentWidth - CONTENT_PAD - 118, buttonY, 118, metrics.ControlHeight,
        tx(self.context, "MysteryBoxRollClaim"), self, self.claim, "success")
    self.controls.claim:initialise()
    self.controls.shell:addChild(self.controls.claim)
    self.controls.claim:setVisible(false)
    self:startSpin(1)
end

function MysteryBoxRollModal:startSpin(index)
    self.spinIndex = index
    self.reel:reset(self.results[index], self.decoys, spinDurationMs(index, self.animatedCount))
    self.reel:start(nowMs())
end

-- 落定停顿结束：该件 pop 进摘要网格（带 tick 音），然后转下一件或收尾
function MysteryBoxRollModal:collectCurrent()
    local fullType = self.results[self.spinIndex]
    if fullType ~= nil then
        table.insert(self.summaryItems, { fullType = fullType, addedAtMs = nowMs() })
        playUISound("UISelectListItem")
    end
    if self.spinIndex >= self.animatedCount then
        self:showSummary()
    else
        self:startSpin(self.spinIndex + 1)
    end
end

function MysteryBoxRollModal:showSummary()
    if self.done == true then
        return
    end
    self.done = true
    if self.controls.skip ~= nil then
        self.controls.skip:setVisible(false)
    end
    if self.controls.claim ~= nil then
        self.controls.claim:setVisible(true)
    end
end

function MysteryBoxRollModal:prerender()
    -- 全屏暗化遮罩（画在内容外壳之下）
    local theme = self.context and self.context.theme or nil
    local overlay = theme ~= nil and theme.Colors ~= nil and theme.Colors.Overlay
        or { r = 23/255, g = 26/255, b = 26/255, a = 0.82 }
    self:drawRect(0, 0, self.width, self.height, tonumber(overlay.a) or 0.82, overlay.r, overlay.g, overlay.b)
    -- 串行编排：落定后停顿 LANDED_PAUSE_MS 再收进摘要并启动下一件
    if self.done ~= true and self.reel ~= nil and self.reel.state == "landed" then
        if nowMs() - self.reel.landedAtMs >= LANDED_PAUSE_MS then
            self:collectCurrent()
        end
    end
    ISPanel.prerender(self)
end

function MysteryBoxRollModal:render()
    ISPanel.render(self)
    local theme = self.context and self.context.theme or nil
    local colors = theme ~= nil and theme.Colors or {}
    local textColor = colors.Text or { r = 216/255, g = 217/255, b = 210/255, a = 1 }
    local mutedColor = colors.TextMuted or { r = 173/255, g = 179/255, b = 174/255, a = 1 }
    local baseX = self.contentX + CONTENT_PAD
    local baseY = self.contentY + self.summaryTop
    -- "共获得 N 件物品"文本等全部落定后才出（位置始终预留）
    if self.done == true then
        self:drawText(tx(self.context, "MysteryBoxRollSummary", tostring(#self.results)),
            baseX, baseY, textColor.r, textColor.g, textColor.b, 1, UIFont.Small)
    end
    -- 递进摘要：已落定的件逐个 pop 进网格；全部结束后未动画的结果一次性补齐
    local gridTop = baseY + (self.summaryLineHeight or 22)
    local cap = self.summaryPerRow * self.summaryRows
    local total = self.done == true and #self.results or #self.summaryItems
    local shown = math.min(total, cap)
    local now = nowMs()
    for index = 1, shown do
        local entry = self.summaryItems[index]
        local fullType = entry ~= nil and entry.fullType or self.results[index]
        -- 80ms 小缩放 pop（skip 补进的项 addedAtMs=0，直接全尺寸）
        local scale = 1
        if entry ~= nil and tonumber(entry.addedAtMs) ~= nil and entry.addedAtMs > 0 then
            local popT = (now - entry.addedAtMs) / SUMMARY_POP_MS
            if popT >= 0 and popT < 1 then
                scale = 0.6 + 0.4 * popT
            end
        end
        local col = (index - 1) % self.summaryPerRow
        local row = math.floor((index - 1) / self.summaryPerRow)
        local iconSize = math.floor(SUMMARY_ICON * scale)
        local iconX = baseX + col * (SUMMARY_ICON + SUMMARY_ICON_GAP) + math.floor((SUMMARY_ICON - iconSize) / 2)
        local iconY = gridTop + row * (SUMMARY_ICON + SUMMARY_ICON_GAP) + math.floor((SUMMARY_ICON - iconSize) / 2)
        if not drawItemIcon(self, fullType, iconX, iconY, iconSize, 1) then
            self:drawTextCentre("?", iconX + math.floor(iconSize / 2), iconY + math.floor(iconSize / 2) - 8,
                mutedColor.r, mutedColor.g, mutedColor.b, 1, UIFont.Small)
        end
    end
    if total > shown then
        self:drawText("+" .. tostring(total - shown), baseX + 4,
            gridTop + self.summaryRows * (SUMMARY_ICON + SUMMARY_ICON_GAP) - 20,
            mutedColor.r, mutedColor.g, mutedColor.b, 1, UIFont.Small)
    end
end

-- 跳过（幂等）：当前轮立即落地，剩余件全部直接进摘要，出收下
function MysteryBoxRollModal:skip()
    if self.done == true or self.closed == true then
        return
    end
    if self.reel ~= nil then
        self.reel:forceLand()
    end
    for index = self.spinIndex, self.animatedCount do
        local fullType = self.results[index]
        if fullType ~= nil then
            table.insert(self.summaryItems, { fullType = fullType, addedAtMs = 0 })
        end
    end
    self:showSummary()
end

function MysteryBoxRollModal:claim()
    self:close()
end

function MysteryBoxRollModal:close()
    if self.closed == true then
        return
    end
    self.closed = true
    local owner = self.ownerPage
    if owner ~= nil and owner.onMysteryBoxRollClosed ~= nil then
        pcall(function()
            owner:onMysteryBoxRollClosed()
        end)
    end
    if self.context ~= nil and self.context.modalLayer ~= nil then
        self.context.modalLayer.Close(self)
    end
end

function MysteryBoxRollModal:onMouseDownOutside(x, y)
    return true
end

function Dialog.Create(context, ownerPage, payload)
    -- 防御：结果为空/非法时不弹窗（此时服务端走的是失败 Reply 路径，互不影响）
    if type(payload) ~= "table" or type(payload.results) ~= "table" or #payload.results <= 0 then
        return nil
    end
    local modal = MysteryBoxRollModal:new(context, ownerPage, payload)
    modal:initialise()
    return modal
end

function YeseMarket.HandleMysteryBoxRollResult(player, payload)
    local page = YeseMarket.ActiveGoodsPage
    if page ~= nil and page.openMysteryBoxRoll ~= nil then
        page:openMysteryBoxRoll(payload or {})
    end
end

return Dialog
