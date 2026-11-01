require "ISUI/ISPanel"
require "MewrenTrading/ui/page_registry"
require "MewrenTrading/ui/components/batch_select"

YeseMarket = YeseMarket or {}

local BatchSelect = YeseMarket.UIBatchSelect

local LIST_COLUMN_SPECS = {
    { key = "check", minWidth = 24, weight = 8 },
    { key = "name", minWidth = 180, weight = 46 },
    { key = "status", minWidth = 84, weight = 20 },
    { key = "price", minWidth = 88, weight = 26 },
}

local BATCH_CHUNK_SIZE = 50
local BATCH_TIMEOUT_MS = 15000

local function nowMilliseconds()
    if getTimestampMs ~= nil then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) ~= nil then
            return tonumber(value)
        end
    end
    return 0
end

local function prepare(control)
    control:initialise()
    control:instantiate()
    return control
end

local function selectedData(combo, fallback)
    local selected = combo and combo.selected or 1
    local option = combo and combo.options and combo.options[selected] or nil
    if option ~= nil and option.data ~= nil then return option.data end
    return fallback
end

-- 家具显示名：脚本物品走物品翻译；"Moveables.<sprite>" 类（纯 tile 可搬家具）
-- 走 shared 目录模块的 Moveables 翻译规则；都找不到回退 id 原文
local function furnitureDisplayName(fullType)
    local value = tostring(fullType or "")
    if value == "" then
        return ""
    end
    local F = YeseMarket.FurnitureCatalog
    if F ~= nil and F.DisplayNameForId ~= nil then
        local ok, name = pcall(F.DisplayNameForId, value)
        if ok and name ~= nil and tostring(name) ~= "" then
            return tostring(name)
        end
    end
    if Translator ~= nil and Translator.getItemNameFromFullType ~= nil then
        local ok, name = pcall(function()
            return Translator.getItemNameFromFullType(value)
        end)
        if ok and name ~= nil and tostring(name) ~= "" then
            return tostring(name)
        end
    end
    return value
end

local function itemTexture(fullType)
    local value = tostring(fullType or "")
    local F = YeseMarket.FurnitureCatalog
    if F ~= nil and F.IsSpriteCatalogId ~= nil and F.IsSpriteCatalogId(value) then
        -- sprite 类家具无脚本物品：优先直接取 tile 贴图（原版物品图标同一来源），
        -- instanceItem 兜底
        if F.TileTexture ~= nil then
            local direct = F.TileTexture(F.SpriteNameFromCatalogId(value))
            if direct ~= nil then
                return direct
            end
        end
        local ok, texture = pcall(function()
            local item = instanceItem(value)
            if item == nil then return nil end
            if item.getTexture ~= nil then
                local tex = item:getTexture()
                if tex ~= nil then return tex end
            end
            if item.getNormalTexture ~= nil then
                return item:getNormalTexture()
            end
            return nil
        end)
        if ok then return texture end
        return nil
    end
    local manager = getScriptManager and getScriptManager() or nil
    if manager == nil or manager.getItem == nil then return nil end
    local ok, item = pcall(function() return manager:getItem(value) end)
    if not ok or item == nil or item.getNormalTexture == nil then return nil end
    ok, item = pcall(function() return item:getNormalTexture() end)
    if ok then return item end
    return nil
end

local Header = ISPanel:derive("YeseMarketFurnitureManageHeader")

function Header:new(x, y, width, height, page)
    local o = ISPanel.new(self, x, y, width, height)
    o.page = page
    o.background = false
    o.border = false
    return o
end

function Header:prerender()
    local colors = self.page.context.theme.Colors
    self.page.context.theme.DrawRoundedSurface(self, 0, 0, self.width, self.height, {
        fill = colors.PanelRaised,
        border = colors.BorderSoft,
        borderAlpha = 0.42,
        radius = 6,
    })
end

function Header:render()
    local page = self.page
    local colors = page.context.theme.Colors
    local primitives = page.context.primitives
    local layout = page.listColumnLayout
    if layout == nil then return end
    if not layout.valid then return end
    local font = UIFont.Small
    local manager = getTextManager()
    local textY = primitives.TableContentY(0, self.height, manager:getFontHeight(font))
    local headers = {
        { key = "name", text = page:text("FurnitureManage_ListItem"), align = "left" },
        { key = "status", text = page:text("FurnitureManage_ListStatus"), align = "center" },
        { key = "price", text = page:text("FurnitureManage_ListPrice"), align = "center" },
    }
    for _, header in ipairs(headers) do
        local cell = layout.byKey[header.key]
        local text = primitives.FitText(header.text, font, cell.contentRight - cell.contentLeft)
        local textWidth = manager:MeasureStringX(font, text)
        local textX = primitives.TableContentX(cell, textWidth, header.align)
        self:drawText(text, textX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, font)
    end
end

local Editor = ISPanel:derive("YeseMarketFurnitureManageEditor")

function Editor:new(x, y, width, height, page)
    local o = ISPanel.new(self, x, y, width, height)
    o.page = page
    o.background = false
    o.border = false
    return o
end

function Editor:initialise()
    ISPanel.initialise(self)
    local page = self.page
    self.priceEntry = prepare(page.context.primitives.CreateTextEntry(16, 116, 160, "", {}))
    self.priceEntry.target = page
    self.priceEntry.onTextChangeFunction = function(target) target:updateEditorState() end
    self:addChild(self.priceEntry)
    self.enabledToggle = prepare(page.context.primitives.CreateToggle(16, 160, 64, page, function(target, button, value)
        target.editEnabled = value == true
        target:updateEditorState()
    end, {}))
    self:addChild(self.enabledToggle)
    self.saveButton = prepare(page.context.primitives.CreateButton(16, 200, 160, 34, page:text("FurnitureManage_Save"), page, function(target) target:onSave() end, "action"))
    self:addChild(self.saveButton)
    self.deleteButton = prepare(page.context.primitives.CreateButton(16, 200, 160, 34, page:text("FurnitureManage_Delete"), page, function(target) target:onDelete() end, "muted"))
    self:addChild(self.deleteButton)
end

function Editor:prerender()
    local colors = self.page.context.theme.Colors
    self.page.context.theme.DrawRoundedSurface(self, 0, 0, self.width, self.height, {
        fill = colors.Panel,
        border = colors.Border,
        radius = self.page.context.theme.Metrics.Radius,
    })
end

function Editor:render()
    local page = self.page
    local row = page.selectedRow
    local colors = page.context.theme.Colors
    self:drawText(page:text("FurnitureManage_Editor"), 16, 16, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
    if row == nil then
        self:drawText(page:text("FurnitureManage_SelectFirst"), 16,
            page.context.theme.Metrics.ModalHeaderHeight,
            colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        return
    end
    local textX = 16
    local rowTexture = page.resolveRowTexture and page:resolveRowTexture(row) or nil
    if rowTexture ~= nil then
        self:drawTextureScaledAspect(rowTexture, 16, self.infoY, 72, 72, 1, 1, 1, 1)
        textX = 100
    end
    local textWidth = math.max(1, self.width - textX - 16)
    self:drawText(page.context.primitives.FitText(row.displayName, UIFont.Small, textWidth), textX, self.infoY + 4, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
    self:drawText(page.context.primitives.FitText(row.fullType, UIFont.Small, textWidth), textX,
        self.infoY + page.context.theme.Metrics.SmallFontHeight + 4,
        colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
    self:drawText(page:text("FurnitureManage_PriceLabel"), 16, self.priceLabelY, colors.Currency.r, colors.Currency.g, colors.Currency.b, 1, UIFont.Small)
    self:drawText(page:text("FurnitureManage_EnabledLabel"), 92,
        page.context.theme.CenterTextY(self.toggleY, page.context.theme.Metrics.FormControlHeight, UIFont.Small),
        colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
end

function Editor:relayout()
    local Metrics = self.page.context.theme.Metrics
    local innerWidth = math.max(1, self.width - 32)
    local buttonHeight = math.min(Metrics.ControlHeight, math.max(1, self.height - 1))
    local buttonY = math.max(0, self.height - buttonHeight - 16)
    self.toggleY = math.max(1, buttonY - Metrics.FormControlHeight - 12)
    local entryHeight = Metrics.FormControlHeight
    local priceY = math.max(1, self.toggleY - entryHeight - 12)
    self.priceLabelY = math.max(1, priceY - Metrics.SmallFontHeight - 4)
    self.infoY = Metrics.ModalHeaderHeight
    self.priceEntry:setX(16)
    self.priceEntry:setY(priceY)
    self.priceEntry:setWidth(innerWidth)
    self.priceEntry:setHeight(entryHeight)
    self.enabledToggle:setX(16)
    self.enabledToggle:setY(self.toggleY)
    -- 底行：保存（左半）+ 删除（右半）
    local halfWidth = math.max(1, math.floor((innerWidth - 8) / 2))
    self.saveButton:setX(16)
    self.saveButton:setY(buttonY)
    self.saveButton:setWidth(halfWidth)
    self.saveButton:setHeight(buttonHeight)
    self.deleteButton:setX(16 + halfWidth + 8)
    self.deleteButton:setY(buttonY)
    self.deleteButton:setWidth(innerWidth - halfWidth - 8)
    self.deleteButton:setHeight(buttonHeight)
end

local Page = ISPanel:derive("YeseMarketPageFurnitureManagement")

function Page:new(context)
    local o = ISPanel.new(self, 0, 0, 1, 1)
    o.context = context
    o.root = nil
    o.snapshot = {}
    o.configured = {}
    o.sourceRows = {}
    o.filteredRows = {}
    o.rowsByFullType = {}
    o.selectedRow = nil
    o.editEnabled = false
    o.statusFilter = "all"
    -- 列表只来自服务端已配置目录（上架入口 = 管理员右键世界家具），无全量扫描
    -- 已配置目录的指纹：refresh 时指纹不变则跳过全量重建。
    -- 字段名不能与方法 configuredFingerprint 同名（会遮蔽方法）
    o.lastConfiguredFingerprint = nil
    -- 批量选择状态：按 fullType 记录，过滤/重建列表不清选择
    o.batchSelection = BatchSelect.New()
    o.batchBarVisible = false
    o.batchStatusText = ""
    o.batchPending = false
    o.batchChunks = nil
    o.batchChunkIndex = 0
    o.batchTotal = 0
    o.batchDone = 0
    o.batchSaved = 0
    o.batchFailedCount = 0
    o.batchStartedAt = nil
    o.background = false
    o.border = false
    return o
end

function Page:text(key, ...)
    return self.context.text(key, ...)
end

function Page:configuredMap()
    local result = {}
    for _, row in ipairs(self.snapshot.furnitureCatalog or {}) do
        local fullType = tostring(row and row.fullType or "")
        if fullType ~= "" then
            result[fullType] = row
        end
    end
    return result
end

-- 多格家具（spriteGrid）整组售卖，显示 "×N" 件数后缀
local function furniturePieceSuffix(fullType)
    local F = YeseMarket.FurnitureCatalog
    if F == nil or F.DeliveryPieceCount == nil then
        return ""
    end
    local ok, count = pcall(F.DeliveryPieceCount, fullType)
    if ok and tonumber(count) ~= nil and count > 1 then
        return getText("IGUI_WinterHome0844_4d4655d116f7") .. tostring(count)
    end
    return ""
end

function Page:makeRow(fullType, configured, displayNameOverride)
    local hasConfig = type(configured) == "table"
    local displayName = (displayNameOverride or furnitureDisplayName(fullType)) .. furniturePieceSuffix(fullType)
    return {
        fullType = fullType,
        displayName = displayName,
        -- 排序键预计算：比较器里不做 string.lower（1.6 万行排序时省几十万次字符串分配）
        sortKey = string.lower(tostring(displayName or "")),
        price = hasConfig and math.max(0, math.floor(tonumber(configured.price) or 0)) or 0,
        enabled = hasConfig and configured.enabled == true or false,
        configured = hasConfig,
        -- 贴图惰性解析：sprite 阶段会产出几千行，扫描期 instanceItem 太贵，
        -- 只在行可见/被选中时解析并缓存（false = 已解析但无贴图）
        texture = nil,
    }
end

function Page:resolveRowTexture(row)
    if row == nil then
        return nil
    end
    if row.texture == nil then
        row.texture = itemTexture(row.fullType) or false
    end
    if row.texture == false then
        return nil
    end
    return row.texture
end

function Page:applyConfigured(row, configured)
    if type(configured) ~= "table" then
        return
    end
    row.price = math.max(0, math.floor(tonumber(configured.price) or 0))
    row.enabled = configured.enabled == true
    row.configured = true
end

-- Kahlua 的 table.sort 为递归快排；导入后的目录可能已按同一键有序，
-- 大列表会耗尽 Lua 栈。这里保留排序规则，改用迭代归并排序。
local function sortFurnitureRows(rows)
    YeseMarket.SortRowsByTextKey(rows, function(row)
        return tostring(row.sortKey or "") .. "\t" .. tostring(row.fullType or "")
    end)
end

function Page:sortRows()
    sortFurnitureRows(self.sourceRows)
end

-- 服务端目录是列表的唯一数据源：先剔除已被删除（不在目录中）的行，
-- 再对已有行更新价格/上架状态、为新条目建行
function Page:mergeConfigured()
    local keptRows = {}
    local keptKeys = {}
    for _, row in ipairs(self.sourceRows) do
        local configured = self.configured[row.fullType]
        if configured ~= nil then
            self:applyConfigured(row, configured)
            table.insert(keptRows, row)
            keptKeys[row.fullType] = true
        else
            self.rowsByFullType[row.fullType] = nil
        end
    end
    self.sourceRows = keptRows
    for fullType, configured in pairs(self.configured) do
        if keptKeys[fullType] == nil then
            local row = self:makeRow(fullType, configured)
            self.rowsByFullType[fullType] = row
            table.insert(self.sourceRows, row)
        end
    end
end


function Page:updateListColumnLayout(width)
    width = math.max(1, math.floor(tonumber(width) or 1))
    if self.listColumnLayout ~= nil and self.listColumnWidth == width then return end
    local scrollBarWidth = tonumber(self.context.theme.Metrics.ScrollBarWidth) or 0
    self.listColumnLayout = self.context.primitives.ResolveTableColumns(width, LIST_COLUMN_SPECS, {
        leftInset = 6,
        rightInset = scrollBarWidth + 8,
        gap = 4,
        cellPadding = 6,
    })
    self.listColumnWidth = width
end

function Page:matches(row, query)
    if self.statusFilter == "listed" and row.enabled ~= true then return false end
    if self.statusFilter == "unlisted" and row.enabled == true then return false end
    if query == "" then return true end
    if string.find(string.lower(tostring(row.displayName or "")), query, 1, true) ~= nil then return true end
    return string.find(string.lower(tostring(row.fullType or "")), query, 1, true) ~= nil
end

function Page:currentQuery()
    if self.searchEntry ~= nil and self.searchEntry.getText ~= nil then
        return string.lower(tostring(self.searchEntry:getText() or ""))
    end
    return ""
end

function Page:filterRows()
    local query = self:currentQuery()
    self.filteredRows = {}
    self.list:clear()
    self.list.smoothScrollTargetY = 0
    self.list.smoothScrollY = 0
    self.list:setYScroll(0)
    for _, row in ipairs(self.sourceRows) do
        if self:matches(row, query) then
            table.insert(self.filteredRows, row)
            self.list:addItem(row.displayName, row)
        end
    end
    self:clearSelection()
end

function Page:clearSelection()
    self.selectedRow = nil
    self.editEnabled = false
    if self.list ~= nil then self.list.selected = 0 end
    if self.editor ~= nil then
        self.editor.priceEntry:setText("")
        self.editor.enabledToggle:setValue(false, false)
        self:updateEditorState()
    end
end

function Page:updateEditorState()
    if self.editor == nil then return end
    local row = self.selectedRow
    local price = math.floor(tonumber(self.editor.priceEntry:getText()) or 0)
    self.editor.priceEntry:setEditable(row ~= nil)
    self.editor.enabledToggle:setEnable(row ~= nil)
    -- 服务端要求显式 price + boolean enabled，价格必须为正整数才允许保存
    self.editor.saveButton:setEnable(row ~= nil and price > 0)
    -- 只有已配置（在目录里）的条目能删除
    self.editor.deleteButton:setEnable(row ~= nil and row.configured == true)
end

function Page:onFiltersChanged()
    self.statusFilter = selectedData(self.statusCombo, "all")
    self:filterRows()
end

function Page:onListSelected(row)
    if type(row) ~= "table" then return end
    local mouseX = tonumber(self.list:getMouseX()) or -1
    local mouseY = tonumber(self.list:getMouseY()) or -1
    if BatchSelect.HitTest(row, mouseX, mouseY) then
        -- 点复选框只切换勾选，不打开编辑器；新勾选清掉上一批的汇总文字
        BatchSelect.Toggle(self.batchSelection, tostring(row.fullType or ""))
        self.batchStatusText = nil
        self:updateBatchBar()
        return
    end
    self.selectedRow = row
    self.editEnabled = row.enabled == true
    self.editor.enabledToggle:setValue(self.editEnabled, false)
    self.editor.priceEntry:setText(row.price > 0 and tostring(row.price) or "")
    self:updateEditorState()
    self.editor:relayout()
end

function Page:onSave()
    local row = self.selectedRow
    local price = math.floor(tonumber(self.editor.priceEntry:getText()) or 0)
    if row == nil or price <= 0 then return end
    self.context.actions.Send("SaveFurnitureCatalogEntry", {
        fullType = row.fullType,
        price = price,
        enabled = self.editEnabled == true,
    })
    self:clearSelection()
end

function Page:onDelete()
    local row = self.selectedRow
    if row == nil or row.configured ~= true then return end
    self.context.actions.Send("RemoveFurnitureCatalogEntry", {
        fullType = row.fullType,
    })
    self:clearSelection()
end

-- 批量操作条：有勾选时显示，布局随之下移；触发整体重排
function Page:updateBatchBar()
    if self.batchSelectAllButton == nil then return end
    local count = BatchSelect.Count(self.batchSelection)
    self.batchBarVisible = count > 0
    local pending = self.batchPending == true
    local controls = {
        self.batchSelectAllButton, self.batchClearButton, self.batchApplyButton,
        self.batchPriceEntry, self.batchEnableCombo,
    }
    for _, control in ipairs(controls) do
        if control ~= nil then control:setVisible(self.batchBarVisible) end
    end
    self.batchSelectAllButton:setEnable(not pending)
    self.batchClearButton:setEnable(not pending)
    self.batchApplyButton:setEnable(not pending and count > 0)
    self:relayout({ x = self.x, y = self.y, w = self.width, h = self.height })
end

function Page:batchSelectedRows()
    local rows = {}
    for _, row in ipairs(self.sourceRows or {}) do
        local fullType = tostring(row.fullType or "")
        if fullType ~= "" and BatchSelect.IsChecked(self.batchSelection, fullType) then
            table.insert(rows, row)
        end
    end
    return rows
end

function Page:batchSelectAllVisible()
    BatchSelect.SelectAllFromList(self.batchSelection, self.filteredRows, function(row)
        return tostring(row.fullType or "")
    end)
    self:updateBatchBar()
end

function Page:batchApply()
    if self.batchPending == true then return end
    self.batchPriceEntry:setError(false)
    local patch = {}
    local enabledOption = selectedData(self.batchEnableCombo, "keep")
    local isRemove = enabledOption == "remove"
    local rawPrice = tostring(self.batchPriceEntry:getText() or "")
    if not isRemove and rawPrice ~= "" then
        local maximumPrice = (YeseMarket.Const and YeseMarket.Const.MAX_ADMIN_MARKET_PRICE) or 999999
        local price = tonumber(rawPrice)
        if price == nil or price ~= math.floor(price) or price < 1 or price > maximumPrice then
            self.batchPriceEntry:setError(true)
            return
        end
        patch.price = math.floor(price)
    end
    if enabledOption == "on" or enabledOption == "off" then
        patch.enabled = enabledOption == "on"
    end
    if not isRemove and patch.price == nil and patch.enabled == nil then
        -- 全部"保持不变"时不发送
        self.batchStatusText = self:text("FurnitureManage_BatchNoChanges")
        return
    end
    local entries = {}
    for _, row in ipairs(self:batchSelectedRows()) do
        -- 价格不下发时服务端沿用现状；删除优先于改价/上下架
        local entry = { fullType = row.fullType }
        if isRemove then
            entry.remove = true
        else
            if patch.price ~= nil then entry.price = patch.price end
            if patch.enabled ~= nil then entry.enabled = patch.enabled end
        end
        table.insert(entries, entry)
    end
    if #entries <= 0 then return end
    self:batchSendChunks(entries)
end

-- 每条命令最多 50 条分片发送，回包驱动下一片
function Page:batchSendChunks(entries)
    local chunks = {}
    for index = 1, #entries, BATCH_CHUNK_SIZE do
        local chunk = {}
        for cursor = index, math.min(index + BATCH_CHUNK_SIZE - 1, #entries) do
            table.insert(chunk, entries[cursor])
        end
        table.insert(chunks, chunk)
    end
    self.batchPending = true
    self.batchChunks = chunks
    self.batchChunkIndex = 0
    self.batchTotal = #entries
    self.batchDone = 0
    self.batchSaved = 0
    self.batchFailedCount = 0
    self:batchSendNextChunk()
end

function Page:batchSendNextChunk()
    self.batchChunkIndex = self.batchChunkIndex + 1
    local chunk = self.batchChunks and self.batchChunks[self.batchChunkIndex] or nil
    if chunk == nil then
        self:batchFinish()
        return
    end
    self.batchStartedAt = nowMilliseconds()
    local sent = self.context.actions.Send("BatchSaveFurnitureCatalogEntries", { entries = chunk })
    if sent ~= true then
        -- 发送失败：整片记为失败并直接收尾
        self.batchFailedCount = self.batchFailedCount + #chunk
        self:batchFinish()
        return
    end
    self.batchStatusText = self:text("FurnitureManage_BatchApplying", tostring(self.batchDone), tostring(self.batchTotal))
    self:updateBatchBar()
end

function Page:onBatchChunkResult(args)
    if self.batchPending ~= true then return end
    local params = type(args) == "table" and type(args.params) == "table" and args.params or {}
    local chunk = self.batchChunks and self.batchChunks[self.batchChunkIndex] or {}
    self.batchDone = math.min(self.batchTotal, self.batchDone + #chunk)
    self.batchSaved = self.batchSaved + math.max(0, math.floor(tonumber(params[1]) or 0))
    self.batchFailedCount = self.batchFailedCount + math.max(0, math.floor(tonumber(params[2]) or 0))
    if self.batchChunks ~= nil and self.batchChunkIndex < #self.batchChunks then
        self:batchSendNextChunk()
    else
        self:batchFinish()
    end
end

-- 批量收尾清理：重置批量字段并清空勾选（正常完成与超时共用）
function Page:batchResetControls()
    self.batchPending = false
    self.batchChunks = nil
    self.batchStartedAt = nil
    self.batchPriceEntry:setText("")
    self.batchPriceEntry:setError(false)
    self.batchEnableCombo:selectData("keep")
    BatchSelect.Clear(self.batchSelection)
end

function Page:batchFinish()
    self.batchStatusText = self:text("FurnitureManage_BatchSummary",
        tostring(self.batchSaved), tostring(self.batchFailedCount))
    -- 服务端每片回执已入静默名单，这里统一发一条汇总电台通知（与车辆管理页一致）
    if YeseMarket.ShowRadioNotice then
        YeseMarket.ShowRadioNotice(self.context.player, self.batchStatusText)
    end
    self:batchResetControls()
    self:updateBatchBar()
end

-- 批量回包观察：注册到全局分发表（event_handlers 收到 Message 时转发），
-- 不再包装 HandleServerCommand，避免链式 wrapper 失效导致回执丢失。页面失活时注销。
function Page:installBatchResponseObserver()
    YeseMarket.BatchResultObservers = YeseMarket.BatchResultObservers or {}
    local owner = self
    YeseMarket.BatchResultObservers["FurnitureCatalogBatchResult"] = function(args)
        if owner.active == true then
            owner:onBatchChunkResult(args)
        end
    end
end

function Page:removeBatchResponseObserver()
    if YeseMarket.BatchResultObservers then
        YeseMarket.BatchResultObservers["FurnitureCatalogBatchResult"] = nil
    end
end

function Page:drawRow(y, entry, alt)
    local row = entry.item
    local colors = self.context.theme.Colors
    local primitives = self.context.primitives
    local selected = self.list.selected == entry.index
    self.context.theme.DrawRoundedSurface(self.list, 2, y + 2, math.max(1, self.list.width - 4), entry.height - 4, {
        fill = selected and colors.Selection or (alt and colors.PanelRaised or colors.Panel),
        border = selected and colors.Action or colors.BorderSoft,
        borderAlpha = selected and 0.78 or 0.2,
        radius = 6,
    })
    local layout = self.listColumnLayout
    if layout == nil then return y + entry.height end
    if not layout.valid then return y + entry.height end
    -- 复选框列：命中矩形记录在行上，点击只切换勾选、不打开编辑器
    local checkCell = layout.byKey.check
    if checkCell ~= nil then
        local checkBoxSize = 18
        local checkBoxX = primitives.TableContentX(checkCell, checkBoxSize, "center")
        local checkBoxY = primitives.TableContentY(y, entry.height, checkBoxSize)
        BatchSelect.DrawCheckbox(self.list, checkBoxX, checkBoxY, checkBoxSize,
            BatchSelect.IsChecked(self.batchSelection, tostring(row.fullType or "")), true)
        BatchSelect.RecordHitRect(row, checkBoxX, checkBoxY, checkBoxSize)
    end
    local font = UIFont.Small
    local manager = getTextManager()
    local textHeight = manager:getFontHeight(font)
    local textY = primitives.TableContentY(y, entry.height, textHeight)
    local nameCell = layout.byKey.name
    local nameX = nameCell.contentLeft
    local rowTexture = self:resolveRowTexture(row)
    if rowTexture ~= nil then
        local iconSize = 30
        self.list:drawTextureScaledAspect(rowTexture, nameX, primitives.TableContentY(y, entry.height, iconSize), iconSize, iconSize, 1, 1, 1, 1)
        nameX = nameX + iconSize + 8
    end
    local nameWidth = math.max(0, nameCell.contentRight - nameX)
    local fittedName = primitives.FitText(row.displayName, font, nameWidth)
    primitives.SetRowTooltip(entry, row.displayName, fittedName)
    self.list:drawText(fittedName, nameX, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, font)

    local statusKey = row.enabled == true and "FurnitureManage_StatusListed" or "FurnitureManage_StatusUnlisted"
    local statusColor = row.enabled == true and colors.Success or colors.TextMuted
    local statusCell = layout.byKey.status
    local statusText = primitives.FitText(self:text(statusKey), font, statusCell.contentRight - statusCell.contentLeft)
    local statusX = primitives.TableContentX(statusCell, manager:MeasureStringX(font, statusText), "center")
    self.list:drawText(statusText, statusX, textY, statusColor.r, statusColor.g, statusColor.b, 1, font)

    local priceCell = layout.byKey.price
    if row.price > 0 then
        local iconSize = 18
        local iconGap = 4
        local priceText = primitives.FitText(row.price, font, math.max(0, priceCell.contentRight - priceCell.contentLeft - iconSize - iconGap))
        local priceWidth = iconSize + iconGap + manager:MeasureStringX(font, priceText)
        local priceX = primitives.TableContentX(priceCell, priceWidth, "center")
        primitives.DrawCurrencyValue(self.list, priceText, priceX, textY, { align = "left", color = colors.Currency, font = font, iconSize = iconSize, gap = iconGap })
    else
        local emptyText = "-"
        local emptyX = primitives.TableContentX(priceCell, manager:MeasureStringX(font, emptyText), "center")
        self.list:drawText(emptyText, emptyX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, font)
    end
    return y + entry.height
end

function Page:initialise()
    ISPanel.initialise(self)
    self.root = prepare(self.context.primitives.CreateCard(0, 0, 1, 1, { raised = false }))
    local page = self
    self.root.render = function(panel)
        local colors = page.context.theme.Colors
        page.context.theme.DrawPageHeading(panel,page:text("FurnitureManage_Title"))
        page.context.theme.DrawPageNote(panel,page:text("FurnitureManage_SearchHint"))
        local total = page:text("FurnitureManage_Total", #page.sourceRows)
        panel:drawTextRight(total, panel.width - 12, 14, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        -- 批量操作条：已选 N + 进度/汇总文字（控件本体在 relayout 布局）
        if page.batchBarVisible == true and page.batchBarRect ~= nil then
            page.context.theme.DrawRoundedSurface(panel, page.batchBarRect.x, page.batchBarRect.y,
                page.batchBarRect.w, page.batchBarRect.h, {
                    fill = colors.Panel,
                    alpha = 0.72,
                    border = colors.BorderSoft,
                    borderAlpha = 0.62,
                    radius = 6,
                })
            local countText = page:text("FurnitureManage_BatchSelected", tostring(BatchSelect.Count(page.batchSelection)))
            panel:drawText(countText, page.batchBarRect.x + 8, page.batchBarRect.y + 9,
                colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
            if page.batchStatusRect ~= nil and tostring(page.batchStatusText or "") ~= "" then
                local fitted = page.context.primitives.FitText(page.batchStatusText, UIFont.Small, math.max(0, page.batchStatusRect.w))
                panel:drawText(fitted, page.batchStatusRect.x, page.batchStatusRect.y,
                    colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
    end
    self:addChild(self.root)
    local filters = function(target) target:onFiltersChanged() end
    self.searchEntry = prepare(self.context.primitives.CreateTextEntry(0, 0, 1, "", {}))
    self.searchEntry:setClearButton(true)
    self.searchEntry:setTooltip(self:text("FurnitureManage_SearchHint"))
    self.searchEntry.target = self
    self.searchEntry.onTextChangeFunction = filters
    self.root:addChild(self.searchEntry)
    self.statusCombo = prepare(self.context.primitives.CreateComboBox(0, 0, 1, self, filters, {}))
    self.statusCombo:addOptionWithData(self:text("FurnitureManage_StatusAll"), "all")
    self.statusCombo:addOptionWithData(self:text("FurnitureManage_StatusListed"), "listed")
    self.statusCombo:addOptionWithData(self:text("FurnitureManage_StatusUnlisted"), "unlisted")
    self.root:addChild(self.statusCombo)
    self.exportButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 32, self:text("FurnitureManage_Export"), self, function(target)
        target.context.actions.Send("ExportFurnitureCatalog", {})
    end, "muted"))
    self.exportButton:setTooltip(self:text("FurnitureManage_ExportTip"))
    self.root:addChild(self.exportButton)
    self.importButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 32, self:text("FurnitureManage_Import"), self, function(target)
        target.context.actions.Send("ImportFurnitureCatalog", { mode = "merge" })
    end, "muted"))
    self.importButton:setTooltip(self:text("FurnitureManage_ImportTip"))
    self.root:addChild(self.importButton)
    -- 批量操作条控件：布局在 relayout 里按 batchBarVisible 决定位置与可见性
    self.batchSelectAllButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 34, self:text("FurnitureManage_BatchSelectAll"), self, function(target) target:batchSelectAllVisible() end, "muted"))
    self.batchSelectAllButton:setVisible(false)
    self.root:addChild(self.batchSelectAllButton)
    self.batchClearButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 34, self:text("FurnitureManage_BatchClear"), self, function(target)
        BatchSelect.Clear(target.batchSelection)
        target:updateBatchBar()
    end, "muted"))
    self.batchClearButton:setVisible(false)
    self.root:addChild(self.batchClearButton)
    self.batchApplyButton = prepare(self.context.primitives.CreateButton(0, 0, 1, 34, self:text("FurnitureManage_BatchApply"), self, function(target) target:batchApply() end, "primary"))
    self.batchApplyButton:setVisible(false)
    self.root:addChild(self.batchApplyButton)
    self.batchPriceEntry = prepare(self.context.primitives.CreateTextEntry(0, 0, 1, "", {}))
    self.batchPriceEntry:setOnlyNumbers(true)
    self.batchPriceEntry:setTooltip(self:text("FurnitureManage_PriceLabel"))
    self.batchPriceEntry:setVisible(false)
    self.root:addChild(self.batchPriceEntry)
    local function onBatchFieldChanged() end
    self.batchEnableCombo = prepare(self.context.primitives.CreateComboBox(0, 0, 1, self, onBatchFieldChanged, {}))
    self.batchEnableCombo:addOptionWithData(self:text("FurnitureManage_BatchKeep"), "keep")
    self.batchEnableCombo:addOptionWithData(self:text("FurnitureManage_BatchList"), "on")
    self.batchEnableCombo:addOptionWithData(self:text("FurnitureManage_BatchDelist"), "off")
    self.batchEnableCombo:addOptionWithData(self:text("FurnitureManage_BatchRemove"), "remove")
    -- 悬停提示走 ThemedComboBox 自带的 ISToolTip（ISComboBox 无 setTooltip，直接赋 tooltip 字段）
    self.batchEnableCombo.tooltip = self:text("FurnitureManage_BatchEnableTip")
    self.batchEnableCombo:setVisible(false)
    self.root:addChild(self.batchEnableCombo)
    self.header = prepare(Header:new(0, 0, 1, self.context.theme.Metrics.TableHeaderHeight, self))
    self.root:addChild(self.header)
    self.list = prepare(self.context.primitives.CreateList(0, 0, 1, 1))
    self.list.itemheight = self.context.theme.Metrics.InteractiveRowHeight
    self.list.doDrawItem = function(list, y, entry, alt) return page:drawRow(y, entry, alt) end
    self.list:setOnMouseDownFunction(self, Page.onListSelected)
    self.context.primitives.AttachVerticalScroll(self.list, {})
    local originalListRender = self.list.render
    self.list.render = function(list)
        originalListRender(list)
        if #page.filteredRows == 0 then
            local colors = page.context.theme.Colors
            local emptyText = page:text("FurnitureManage_Empty")
            list:drawTextCentre(emptyText, math.floor(list.width / 2), 24, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
    end
    self.root:addChild(self.list)
    self.editor = Editor:new(0, 0, 1, 1, self)
    self.editor:initialise()
    self.root:addChild(self.editor)
    self:updateEditorState()
end

function Page:activate()
    self.active = true
    self:setVisible(true)
    self.root:setVisible(true)
    self:installBatchResponseObserver()
    self:updateBatchBar()
    self:refresh({ full = true })
end

function Page:deactivate()
    self.active = false
    self:removeBatchResponseObserver()
    self.batchPending = false
    self.batchChunks = nil
    self.batchStartedAt = nil
    self:clearSelection()
    self.root:setVisible(false)
    self:setVisible(false)
end

function Page:prerender()
    ISPanel.prerender(self)
    -- 批量分片超时：终止本次批量并提示，收尾清理与正常完成一致
    if self.batchPending == true and self.batchStartedAt ~= nil
            and nowMilliseconds() - self.batchStartedAt >= BATCH_TIMEOUT_MS then
        self.batchStatusText = self:text("FurnitureManage_RequestTimeout")
        self:batchResetControls()
        self:updateBatchBar()
    end
end

function Page:configuredFingerprint()
    local parts = {}
    for _, row in ipairs(self.snapshot.furnitureCatalog or {}) do
        parts[#parts + 1] = tostring(row and row.fullType) .. "=" .. tostring(row and row.price) .. ":" .. tostring(row and row.enabled)
    end
    return table.concat(parts, ";")
end

function Page:refresh(domains)
    domains = domains or { full = true }
    if domains.full == true or domains.shared == true then
        self.snapshot = self.context.store.Snapshot(self.context.player)
        -- 目录没变就跳过全量合并/排序/重建（几千行的列表，SharedState 每次推送
        -- 或切页回来都重建会把 UI 卡死）。
        -- 注意：实例字段名绝不能与方法同名——self.configuredFingerprint 赋值后
        -- 会把 Page:configuredFingerprint 方法遮蔽成字符串，下次冒号调用直接炸
        local fingerprint = self:configuredFingerprint()
        if fingerprint == self.lastConfiguredFingerprint then
            return
        end
        self.lastConfiguredFingerprint = fingerprint
        self.configured = self:configuredMap()
        self:mergeConfigured()
        self:sortRows()
        self:filterRows()
    end
end

function Page:relayout(rect)
    rect = rect or { x = 0, y = 0, w = 1, h = 1 }
    self:setX(math.floor(tonumber(rect.x) or 0))
    self:setY(math.floor(tonumber(rect.y) or 0))
    self:setWidth(math.max(1, math.floor(tonumber(rect.w or rect.width) or 1)))
    self:setHeight(math.max(1, math.floor(tonumber(rect.h or rect.height) or 1)))
    self.root:setX(0)
    self.root:setY(0)
    self.root:setWidth(self.width)
    self.root:setHeight(self.height)
    local gap = 10
    local Metrics = self.context.theme.Metrics
    local titleHeight = Metrics.PageTitleHeight
    local toolbarHeight = Metrics.FormControlHeight
    local editorWidth = math.min(340, math.max(220, math.floor(self.width * 0.34)))
    editorWidth = math.min(editorWidth, math.max(1, self.width - 280))
    local listWidth = math.max(1, self.width - editorWidth - gap * 3)
    local editorX = gap * 2 + listWidth
    local toolbarAvailable = math.max(3, listWidth - gap * 3)
    local ioButtonWidth = 64
    local ioWidth = ioButtonWidth * 2 + gap
    local searchWidth = math.max(1, math.floor((toolbarAvailable - ioWidth - gap) * 0.58))
    local statusWidth = math.max(1, toolbarAvailable - ioWidth - gap - searchWidth)
    self.searchEntry:setX(gap)
    self.searchEntry:setY(titleHeight + gap)
    self.searchEntry:setWidth(searchWidth)
    self.statusCombo:setX(gap + searchWidth + gap)
    self.statusCombo:setY(titleHeight + gap)
    self.statusCombo:setWidth(statusWidth)
    self.exportButton:setX(gap + searchWidth + gap + statusWidth + gap)
    self.exportButton:setY(titleHeight + gap)
    self.exportButton:setWidth(ioButtonWidth)
    self.exportButton:setHeight(toolbarHeight)
    self.importButton:setX(gap + searchWidth + gap + statusWidth + gap + ioButtonWidth + gap)
    self.importButton:setY(titleHeight + gap)
    self.importButton:setWidth(ioButtonWidth)
    self.importButton:setHeight(toolbarHeight)
    -- 批量操作条（有勾选时显示）把表头与列表整体下移
    local batchBarHeight = self.batchBarVisible == true and (toolbarHeight + 8) or 0
    local headerY = titleHeight + gap + toolbarHeight + gap + batchBarHeight
    local batchBarTop = titleHeight + gap + toolbarHeight + gap
    self.batchBarRect = { x = gap, y = batchBarTop, w = listWidth, h = toolbarHeight }
    self.batchStatusRect = nil
    if self.batchBarVisible == true and self.batchSelectAllButton ~= nil then
        local countTextWidth = 68
        local selectAllWidth = 118
        local clearWidth = 96
        local priceWidth = 120
        local applyWidth = 90
        local selectAllX = gap + countTextWidth + 8
        local clearX = selectAllX + selectAllWidth + 8
        local priceX = clearX + clearWidth + 8
        local enableX = priceX + priceWidth + 8
        local applyX = gap + math.max(0, listWidth - applyWidth)
        -- 宽度不足时压缩启用下拉框，保证右侧应用按钮不被遮挡
        local enableWidth = math.max(64, applyX - 8 - enableX)
        self.batchSelectAllButton:setX(selectAllX); self.batchSelectAllButton:setY(batchBarTop); self.batchSelectAllButton:setWidth(selectAllWidth); self.batchSelectAllButton:setHeight(toolbarHeight)
        self.batchClearButton:setX(clearX); self.batchClearButton:setY(batchBarTop); self.batchClearButton:setWidth(clearWidth); self.batchClearButton:setHeight(toolbarHeight)
        self.batchPriceEntry:setX(priceX); self.batchPriceEntry:setY(batchBarTop); self.batchPriceEntry:setWidth(priceWidth); self.batchPriceEntry:setHeight(toolbarHeight)
        self.batchEnableCombo:setX(enableX); self.batchEnableCombo:setY(batchBarTop); self.batchEnableCombo:setWidth(enableWidth); self.batchEnableCombo:setHeight(toolbarHeight)
        self.batchApplyButton:setX(applyX); self.batchApplyButton:setY(batchBarTop); self.batchApplyButton:setWidth(applyWidth); self.batchApplyButton:setHeight(toolbarHeight)
        self.batchStatusRect = {
            x = enableX + enableWidth + 12,
            y = self.context.theme.CenterTextY(batchBarTop, toolbarHeight, UIFont.Small),
            w = math.max(0, applyX - (enableX + enableWidth + 12) - 8),
        }
    end
    self.header:setHeight(Metrics.TableHeaderHeight)
    local listTop = headerY + Metrics.TableHeaderHeight + 4
    local listBottom = self.height - gap
    local showList = listBottom > listTop
    self.header:setVisible(showList)
    self.list:setVisible(showList)
    self.header:setX(gap)
    self.header:setY(headerY)
    self.header:setWidth(listWidth)
    self.list:setX(gap)
    self.list:setY(listTop)
    self.list:setWidth(listWidth)
    self.list:setHeight(math.max(1, listBottom - listTop))
    self:updateListColumnLayout(listWidth)
    self.editor:setX(editorX)
    self.editor:setY(titleHeight + gap)
    self.editor:setWidth(editorWidth)
    self.editor:setHeight(math.max(1, self.height - titleHeight - gap * 2))
    self.editor:relayout()
end

function Page:destroy()
    if self.root ~= nil then self.root:setVisible(false) end
    self.sourceRows = {}
    self.filteredRows = {}
    self.rowsByFullType = {}
    self:clearSelection()
end

local function createPage(context)
    local page = Page:new(context)
    page:initialise()
    return page
end

YeseMarket.UIPageRegistry.Register("furnitureManage", createPage)

return Page
