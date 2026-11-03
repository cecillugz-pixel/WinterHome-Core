require "ISUI/ISPanel"
require "MewrenTrading/ui/page_registry"
require "MewrenTrading/ui/components/batch_select"

YeseMarket = YeseMarket or {}
local Registry = YeseMarket.UIPageRegistry
local BatchSelect = YeseMarket.UIBatchSelect

local COLUMNS = {
    { key = "check", minWidth = 24, weight = 7, leftPadding = 4, rightPadding = 2 },
    { key = "animal", minWidth = 120, weight = 25, leftPadding = 8, rightPadding = 4 },
    { key = "sex", minWidth = 45, weight = 10, leftPadding = 3, rightPadding = 3 },
    { key = "breed", minWidth = 60, weight = 15, leftPadding = 3, rightPadding = 3 },
    { key = "price", minWidth = 65, weight = 15, leftPadding = 3, rightPadding = 3 },
    { key = "status", minWidth = 60, weight = 15, leftPadding = 3, rightPadding = 3 },
    { key = "action", minWidth = 65, weight = 15, leftPadding = 3, rightPadding = 3 },
}
local ROW_HEIGHT = 48
local BATCH_CHUNK_SIZE = 50
local BATCH_TIMEOUT_MS = 15000
local ICON_SIZE = 32
local ICON_GAP = 7
local CURRENCY_SIZE = 16
local CURRENCY_GAP = 4
local iconNameCache = {}
local textureCache = {}

local function prepare(control)
    control:initialise(); control:instantiate(); return control
end

local function measure(font, value)
    local manager = getTextManager and getTextManager() or nil
    return manager and manager:MeasureStringX(font or UIFont.Small, tostring(value or "")) or string.len(tostring(value or "")) * 7
end

local function fontHeight(font)
    local theme = YeseMarket.UITheme
    return theme and theme.FontHeight and theme.FontHeight(font or UIFont.Small, 16) or 16
end

local function translated(text, key, fallback)
    local raw = tostring(key or "")
    local value = text(raw)
    if value ~= "" and value ~= "IGUI_YeseMarket_" .. raw then return value end
    return fallback or "--"
end

local function rowName(text, row)
    return translated(text, row and row.name, "--")
end

local function rowSex(text, row)
    return row and tostring(row.sex or "") ~= "" and translated(text, "AnimalSex_" .. tostring(row.sex), "--") or "--"
end

local function rowBreed(row)
    if row == nil or tostring(row.breed or "") == "" then return "--" end
    if getTextOrNull then
        local ok, value = pcall(function() return getTextOrNull("IGUI_Breed_" .. tostring(row.breed)) end)
        if ok and value ~= nil and tostring(value) ~= "" then return tostring(value) end
    end
    return tostring(row.breed)
end

local function animalIcon(row)
    if type(row) ~= "table" then return nil end
    local identity = table.concat({ tostring(row.species or ""), tostring(row.breed or ""), tostring(row.sex or "") }, "|")
    if iconNameCache[identity] == nil then
        local species = AnimalDefinitions and AnimalDefinitions.breeds and AnimalDefinitions.breeds[tostring(row.species or "")] or nil
        local breed = species and species.breeds and species.breeds[tostring(row.breed or "")] or nil
        local iconName = false
        if breed ~= nil and row.sex == "female" then iconName = breed.invIconFemale or false end
        if breed ~= nil and row.sex == "male" then iconName = breed.invIconMale or false end
        iconNameCache[identity] = iconName
    end
    local name = iconNameCache[identity]
    if name == nil or name == false or not getTexture then return nil end
    if textureCache[name] == nil then
        local ok, texture = pcall(getTexture, name)
        textureCache[name] = ok and texture or false
    end
    return textureCache[name] ~= false and textureCache[name] or nil
end

local function resolveColumns(context, width)
    return context.primitives.ResolveTableColumns(width, COLUMNS, {
        leftInset = 0,
        rightInset = (tonumber(context.theme.Metrics.ScrollBarWidth) or 0) + 8,
        gap = 4,
        cellPadding = 0,
    })
end

local function parsePrice(raw)
    raw = tostring(raw or "")
    if string.match(raw, "^%d+$") == nil then return nil end
    local value = tonumber(raw)
    local maximum = tonumber((YeseMarket.Const or {}).MAX_ADMIN_MARKET_PRICE) or 999999
    if value == nil or value < 1 or value > maximum or value ~= math.floor(value) then return nil end
    return value
end

local function nowMilliseconds()
    if getTimestampMs ~= nil then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) ~= nil then return tonumber(value) end
    end
    return 0
end

Registry.Register("animalManage", function(context)
    local Metrics = context.theme.Metrics
    local root = ISPanel:new(0, 0, 1, 1)
    root:initialise(); root:instantiate()
    root.background = false; root.border = false
    root.context = context; root.store = context.store; root.text = context.text
    root.actions = context.actions
    root.active = false; root.rows = {}; root.editModal = nil; root.confirmModal = nil
    root.rowsVersion = -1; root.transferVersion = -1
    -- 批量选择状态：按行 id 记录，过滤/重建列表不清选择
    root.batchSelection = BatchSelect.New()
    root.batchBarVisible = false
    root.batchStatusText = ""
    root.batchPending = false
    root.batchChunks = nil
    root.batchChunkIndex = 0
    root.batchTotal = 0
    root.batchDone = 0
    root.batchSaved = 0
    root.batchFailedCount = 0
    root.batchStartedAt = nil
    root.batchObserverInstalled = false
    root.batchObserverOriginal = nil

    local function add(control)
        root:addChild(prepare(control)); return control
    end

    root.refreshButton = add(context.primitives.CreateButton(0, 0, 1, 1, context.text("AnimalCatalog_Refresh"), root, function(target)
        target.store.RequestAnimalCatalog(true)
        target:updateButtons()
    end, "action"))
    root.exportButton = add(context.primitives.CreateButton(0, 0, 1, 1, context.text("AnimalCatalog_Export"), root, function(target)
        target:closeConfirm(); target.store.RequestAnimalCatalogExport(); target:updateButtons()
    end, "muted"))
    root.importButton = add(context.primitives.CreateButton(0, 0, 1, 1, context.text("AnimalCatalog_Import"), root, function(target)
        target:closeConfirm(); target.store.RequestAnimalCatalogImportPreview(); target:updateButtons()
    end, "muted"))

    -- 批量操作条控件：布局在 relayout 里按 batchBarVisible 决定位置与可见性
    root.batchSelectAllButton = add(context.primitives.CreateButton(0, 0, 1, 1, context.text("AnimalManage_BatchSelectAll"), root, function(target)
        target:batchSelectAllVisible()
    end, "muted"))
    root.batchClearButton = add(context.primitives.CreateButton(0, 0, 1, 1, context.text("AnimalManage_BatchClear"), root, function(target)
        BatchSelect.Clear(target.batchSelection)
        target:updateBatchBar()
    end, "muted"))
    root.batchApplyButton = add(context.primitives.CreateButton(0, 0, 1, 1, context.text("AnimalManage_BatchApply"), root, function(target)
        target:batchApply()
    end, "primary"))
    root.batchPriceEntry = add(context.primitives.CreateTextEntry(0, 0, 1, "", {}))
    root.batchPriceEntry:setOnlyNumbers(true)
    root.batchPriceEntry:setTooltip(context.text("AnimalCatalog_BasePrice"))
    local function onBatchFieldChanged() end
    root.batchEnableCombo = add(context.primitives.CreateComboBox(0, 0, 1, root, onBatchFieldChanged, {}))
    root.batchEnableCombo:addOptionWithData(context.text("AnimalManage_BatchKeep"), "keep")
    root.batchEnableCombo:addOptionWithData(context.text("AnimalCatalog_Enabled"), "on")
    root.batchEnableCombo:addOptionWithData(context.text("AnimalCatalog_Disabled"), "off")
    -- 悬停提示走 ThemedComboBox 自带的 ISToolTip（ISComboBox 无 setTooltip，直接赋 tooltip 字段）
    root.batchEnableCombo.tooltip = context.text("AnimalCatalog_SaleStatus")

    root.list = add(context.primitives.CreateList(0, 0, 1, 1))
    root.list.itemheight = Metrics.InteractiveRowHeight
    root.list.doDrawItem = function(list, y, item, alternate)
        local rowHeight = tonumber(item and item.height) or tonumber(list.itemheight) or 0
        local yScroll = tonumber(list:getYScroll()) or 0
        if rowHeight <= 0 or y + yScroll + rowHeight < 0 or y + yScroll >= list.height then return y + rowHeight end
        local row = item and item.item or nil
        if row == nil then return y + rowHeight end
        local colors = context.theme.Colors
        if alternate then
            context.theme.DrawRoundedSurface(list, 4, y + 3, math.max(0, list.width - 8), math.max(0, rowHeight - 6), {
                fill = colors.PanelRaised, alpha = 0.16, borderVisible = false, radius = 6,
            })
        end
        local layout = root.tableLayout
        if layout == nil or layout.width ~= math.floor(tonumber(list.width) or 0) then layout = resolveColumns(context, list.width); root.tableLayout = layout end
        local cells = layout and layout.byKey or {}
        if cells.animal == nil or cells.sex == nil or cells.breed == nil or cells.price == nil or cells.status == nil or cells.action == nil then return y + rowHeight end
        -- 复选框列：命中矩形记录在行上，点击只切换勾选、不触发行内编辑按钮
        if cells.check ~= nil then
            local checkBoxSize = 18
            local checkBoxX = context.primitives.TableContentX(cells.check, checkBoxSize, "center")
            local checkBoxY = context.primitives.TableContentY(y, rowHeight, checkBoxSize)
            BatchSelect.DrawCheckbox(list, checkBoxX, checkBoxY, checkBoxSize,
                BatchSelect.IsChecked(root.batchSelection, tostring(row.id or "")), true)
            BatchSelect.RecordHitRect(row, checkBoxX, checkBoxY, checkBoxSize)
        end
        local font = UIFont.Small
        local textY = context.primitives.TableContentY(y, rowHeight, fontHeight(font))
        local nameX = cells.animal.contentLeft
        if row.iconTexture ~= nil then
            list:drawTextureScaledAspect(row.iconTexture, nameX, context.primitives.TableContentY(y, rowHeight, ICON_SIZE), ICON_SIZE, ICON_SIZE, 1, 1, 1, 1)
            nameX = nameX + ICON_SIZE + ICON_GAP
        end
        local fullName = rowName(root.text, row)
        local name = context.primitives.FitText(fullName, font, math.max(0, cells.animal.contentRight - nameX))
        context.primitives.SetRowTooltip(item, fullName, name)
        list:drawText(name, nameX, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, font)
        local function center(cell, value, color)
            value = context.primitives.FitText(value, font, math.max(0, cell.contentRight - cell.contentLeft))
            list:drawText(value, context.primitives.TableContentX(cell, measure(font, value), "center"), textY, color.r, color.g, color.b, 1, font)
        end
        center(cells.sex, rowSex(root.text, row), colors.TextMuted)
        center(cells.breed, rowBreed(row), colors.TextMuted)
        local price = context.primitives.FitText(tostring(row.basePrice or "--"), font,
            math.max(0, cells.price.contentRight - cells.price.contentLeft - CURRENCY_SIZE - CURRENCY_GAP))
        local priceWidth = CURRENCY_SIZE + CURRENCY_GAP + measure(font, price)
        context.primitives.DrawCurrencyValue(list, price, context.primitives.TableContentX(cells.price, priceWidth, "center"), textY, {
            color = colors.Currency, font = font, iconSize = CURRENCY_SIZE, gap = CURRENCY_GAP,
        })
        center(cells.status, root.text(row.enabled == true and "AnimalCatalog_Enabled" or "AnimalCatalog_Disabled"),
            row.enabled == true and colors.Success or colors.TextMuted)
        local availableActionWidth = math.max(0, cells.action.contentRight - cells.action.contentLeft)
        local editLabel = root.text("AnimalCatalog_Edit")
        local buttonWidth = math.max(42, math.min(math.max(68, measure(font, editLabel) + 16), availableActionWidth))
        local buttonHeight = Metrics.ControlHeight
        local buttonX = context.primitives.TableContentX(cells.action, buttonWidth, "center")
        local buttonY = context.primitives.TableContentY(y, rowHeight, buttonHeight)
        local enabled = root.active and root:requestLocked() ~= true
        context.theme.DrawRoundedSurface(list, buttonX, buttonY, buttonWidth, buttonHeight, {
            fill = enabled and colors.Action or colors.PanelRaised, alpha = enabled and 0.82 or 0.45,
            border = enabled and colors.Action or colors.BorderSoft, borderAlpha = 0.6, radius = 6,
        })
        local label = context.primitives.FitText(editLabel, font, buttonWidth - 8)
        list:drawText(label, buttonX + math.floor((buttonWidth - measure(font, label)) / 2),
            context.theme.CenterTextY(buttonY, buttonHeight, font),
            enabled and colors.Text.r or colors.TextMuted.r, enabled and colors.Text.g or colors.TextMuted.g,
            enabled and colors.Text.b or colors.TextMuted.b, 1, font)
        row._actionLeft = buttonX; row._actionRight = buttonX + buttonWidth
        row._actionTop = buttonY; row._actionBottom = buttonY + buttonHeight
        return y + rowHeight
    end
    root.list:setOnMouseDownFunction(root, function(target, row)
        target.list.selected = 0
        if target.active ~= true or type(row) ~= "table" then return end
        local mouseX = tonumber(target.list:getMouseX()) or -1
        local mouseY = tonumber(target.list:getMouseY()) or -1
        if BatchSelect.HitTest(row, mouseX, mouseY) then
            -- 点复选框只切换勾选，不触发行内编辑按钮；新勾选清掉上一批的汇总文字
            BatchSelect.Toggle(target.batchSelection, tostring(row.id or ""))
            target.batchStatusText = nil
            target:updateBatchBar()
            return
        end
        if target:requestLocked() == true then return end
        if mouseX >= tonumber(row._actionLeft or math.huge) and mouseX < tonumber(row._actionRight or -1)
                and mouseY >= tonumber(row._actionTop or math.huge) and mouseY < tonumber(row._actionBottom or -1) then target:openEditor(row) end
    end)

    function root:requestLocked()
        local view = self.store.AnimalCatalogView()
        return view.requestPending == true or (view.transfer and view.transfer.pending == true)
    end

    function root:updateButtons()
        local unlocked = self.active and self:requestLocked() ~= true
        self.refreshButton:setEnable(unlocked); self.exportButton:setEnable(unlocked); self.importButton:setEnable(unlocked)
    end

    -- 批量操作条：有勾选时显示，布局随之下移；触发整体重排
    function root:updateBatchBar()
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
        self.batchApplyButton:setEnable(not pending and count > 0 and self:requestLocked() ~= true)
        self:relayout({ x = self.x, y = self.y, w = self.width, h = self.height })
    end

    function root:batchSelectedRows()
        local rows = {}
        for _, row in ipairs(self.rows or {}) do
            local id = tostring(row and row.id or "")
            if id ~= "" and BatchSelect.IsChecked(self.batchSelection, id) then
                table.insert(rows, row)
            end
        end
        return rows
    end

    function root:batchSelectAllVisible()
        BatchSelect.SelectAllFromList(self.batchSelection, self.rows, function(row)
            return tostring(row and row.id or "")
        end)
        self:updateBatchBar()
    end

    function root:batchApply()
        if self.batchPending == true or self:requestLocked() == true then return end
        self.batchPriceEntry:setError(false)
        local patch = {}
        local rawPrice = tostring(self.batchPriceEntry:getText() or "")
        if rawPrice ~= "" then
            local price = parsePrice(rawPrice)
            if price == nil then
                self.batchPriceEntry:setError(true)
                return
            end
            patch.basePrice = price
        end
        local enabledOption = "keep"
        if self.batchEnableCombo ~= nil and self.batchEnableCombo.getOptionData ~= nil then
            enabledOption = tostring(self.batchEnableCombo:getOptionData(self.batchEnableCombo.selected) or "keep")
        end
        if enabledOption == "on" or enabledOption == "off" then
            patch.enabled = enabledOption == "on"
        end
        if patch.basePrice == nil and patch.enabled == nil then
            -- 全部"保持不变"时不发送
            self.batchStatusText = self.text("AnimalManage_BatchNoChanges")
            return
        end
        local entries = {}
        for _, row in ipairs(self:batchSelectedRows()) do
            local entry = { id = tostring(row.id or "") }
            if patch.basePrice ~= nil then entry.basePrice = patch.basePrice end
            if patch.enabled ~= nil then entry.enabled = patch.enabled end
            table.insert(entries, entry)
        end
        if #entries <= 0 then return end
        -- 单次批量上限 50 条，超出提示减少选择，不发送
        if #entries > BATCH_CHUNK_SIZE then
            self.batchStatusText = self.text("AnimalManage_BatchTooMany", tostring(BATCH_CHUNK_SIZE))
            self:updateBatchBar()
            return
        end
        self:batchSendChunks(entries)
    end

    -- 每条命令最多 50 条分片发送，回包驱动下一片
    function root:batchSendChunks(entries)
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

    function root:batchSendNextChunk()
        self.batchChunkIndex = self.batchChunkIndex + 1
        local chunk = self.batchChunks and self.batchChunks[self.batchChunkIndex] or nil
        if chunk == nil then
            self:batchFinish()
            return
        end
        self.batchStartedAt = nowMilliseconds()
        local sent = self.actions.Send("BatchSaveAnimalCatalogEntries", { entries = chunk })
        if sent ~= true then
            -- 发送失败：整片记为失败并直接收尾
            self.batchFailedCount = self.batchFailedCount + #chunk
            self:batchFinish()
            return
        end
        self.batchStatusText = self.text("AnimalManage_BatchApplying", tostring(self.batchDone), tostring(self.batchTotal))
        self:updateBatchBar()
    end

    function root:onBatchChunkResult(args)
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
    function root:batchResetControls()
        self.batchPending = false
        self.batchChunks = nil
        self.batchStartedAt = nil
        self.batchPriceEntry:setText("")
        self.batchPriceEntry:setError(false)
        self.batchEnableCombo:selectData("keep")
        BatchSelect.Clear(self.batchSelection)
    end

    function root:batchFinish()
        self.batchStatusText = self.text("AnimalManage_BatchSummary",
            tostring(self.batchSaved), tostring(self.batchFailedCount))
        -- 与导入导出一致：批量结果通过电台频道通知本人（状态栏文字可能被截断）
        if YeseMarket.ShowRadioNotice then
            YeseMarket.ShowRadioNotice(context.player, self.batchStatusText)
        end
        self:batchResetControls()
        self:updateBatchBar()
    end

    -- 批量回包观察：注册到全局分发表（event_handlers 收到 Message 时转发），
    -- 不再包装 HandleServerCommand，避免链式 wrapper 失效导致回执丢失。页面失活时注销。
    function root:installBatchResponseObserver()
        YeseMarket.BatchResultObservers = YeseMarket.BatchResultObservers or {}
        local owner = self
        YeseMarket.BatchResultObservers["AnimalCatalogBatchResult"] = function(args)
            if owner.active == true then
                owner:onBatchChunkResult(args)
            end
        end
    end

    function root:removeBatchResponseObserver()
        if YeseMarket.BatchResultObservers then
            YeseMarket.BatchResultObservers["AnimalCatalogBatchResult"] = nil
        end
    end

    function root:closeEditor()
        if self.editModal ~= nil then context.modalLayer.Close(self.editModal); self.editModal = nil end
    end

    function root:closeConfirm()
        if self.confirmModal ~= nil then context.modalLayer.Close(self.confirmModal); self.confirmModal = nil end
    end

    function root:openEditor(row)
        self:closeEditor()
        local core = getCore and getCore() or nil
        local sw = core and core:getScreenWidth() or 1100; local sh = core and core:getScreenHeight() or 720
        local width = math.max(360, math.min(math.floor(480 * math.min(Metrics.Density, 1.5)), sw - 40))
        local identityY = Metrics.ModalHeaderHeight + 8
        local identityLineY = identityY + Metrics.MediumFontHeight + 6
        local priceLabelY = identityLineY + Metrics.SmallFontHeight + 16
        local priceEntryY = priceLabelY + Metrics.SmallFontHeight + 6
        local errorY = priceEntryY + Metrics.FormControlHeight + 4
        local toggleY = errorY + Metrics.SmallFontHeight + 8
        local buttonY = toggleY + Metrics.FormControlHeight + 16
        local height = math.min(sh - 40, buttonY + Metrics.ControlHeight + 18)
        local modal = prepare(context.primitives.CreateModal(math.floor((sw - width) / 2), math.floor((sh - height) / 2), width, height, {
            title = self.text("AnimalCatalog_EditTitle"),
        }))
        modal.row = row; modal.ownerPage = self
        modal.identityY = identityY; modal.identityLineY = identityLineY; modal.priceLabelY = priceLabelY
        modal.errorY = errorY; modal.statusLabelY = context.theme.CenterTextY(toggleY, Metrics.FormControlHeight, UIFont.Small)
        modal.priceEntry = prepare(context.primitives.CreateTextEntry(24, priceEntryY, width - 48, tostring(row.basePrice or ""), {}))
        modal:addChild(modal.priceEntry)
        modal.enabledToggle = prepare(context.primitives.CreateToggle(24, toggleY, 64, modal, function(target, button, value) target.editEnabled = value == true end, {}))
        modal.enabledToggle:setValue(row.enabled == true, false); modal.editEnabled = row.enabled == true
        modal:addChild(modal.enabledToggle)
        modal.saveButton = prepare(context.primitives.CreateButton(24, buttonY, math.floor((width - 72) / 2), Metrics.ControlHeight, self.text("AnimalCatalog_Save"), self, function(target)
            local active = target.editModal
            if active == nil or target:requestLocked() then return end
            local price = parsePrice(active.priceEntry:getText())
            if price == nil then active.invalidPrice = true; return end
            active.invalidPrice = false
            if target.store.SaveAnimalCatalogEntry(active.row.id, price, active.editEnabled) then target:closeEditor(); target:updateButtons() end
        end, "action"))
        modal:addChild(modal.saveButton)
        modal.cancelButton = prepare(context.primitives.CreateButton(48 + math.floor((width - 72) / 2), buttonY, math.floor((width - 72) / 2), Metrics.ControlHeight, self.text("AnimalCatalog_Cancel"), self, function(target) target:closeEditor() end, "muted"))
        modal:addChild(modal.cancelButton)
        local originalRender = modal.render
        function modal:render()
            if originalRender then originalRender(self) end
            local colors = context.theme.Colors
            local identity = context.primitives.FitText(rowName(root.text, self.row), UIFont.Medium, self.width - 48)
            self:drawText(identity, 24, self.identityY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
            local identityLine = table.concat({ rowSex(root.text, self.row), rowBreed(self.row), tostring(self.row.id or "") }, " / ")
            identityLine = context.primitives.FitText(identityLine, UIFont.Small, self.width - 48)
            self:drawText(identityLine, 24, self.identityLineY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            self:drawText(root.text("AnimalCatalog_BasePrice"), 24, self.priceLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            self:drawText(root.text("AnimalCatalog_SaleStatus"), 96, self.statusLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            if self.invalidPrice then self:drawText(root.text("AnimalCatalog_InvalidPrice"), 24, self.errorY, colors.Danger.r, colors.Danger.g, colors.Danger.b, 1, UIFont.Small) end
        end
        self.editModal = modal; context.modalLayer.Open(modal, self)
    end

    function root:openConfirm()
        self:closeConfirm()
        local view = self.store.AnimalCatalogView(); local transfer = view.transfer or {}
        if tostring(transfer.previewToken or "") == "" then return end
        local core = getCore and getCore() or nil
        local sw = core and core:getScreenWidth() or 1100; local sh = core and core:getScreenHeight() or 720
        local width = math.max(340, math.min(math.floor(460 * math.min(Metrics.Density, 1.5)), sw - 40))
        local bodyY = Metrics.ModalHeaderHeight + 14
        local buttonY = bodyY + Metrics.SmallFontHeight + 28
        local height = math.min(sh - 40, buttonY + Metrics.ControlHeight + 18)
        local modal = prepare(context.primitives.CreateModal(math.floor((sw - width) / 2), math.floor((sh - height) / 2), width, height, { title = self.text("AnimalCatalog_ConfirmImportTitle") }))
        modal.bodyY = bodyY
        local confirmWidth = math.floor((width - 72) / 2)
        modal.confirmButton = prepare(context.primitives.CreateButton(24, buttonY, confirmWidth, Metrics.ControlHeight, self.text("AnimalCatalog_ConfirmImport"), self, function(target)
            target:closeConfirm(); target.store.ConfirmAnimalCatalogImport(); target:updateButtons()
        end, "danger")); modal:addChild(modal.confirmButton)
        modal.cancelButton = prepare(context.primitives.CreateButton(48 + confirmWidth, buttonY, confirmWidth, Metrics.ControlHeight, self.text("AnimalCatalog_Cancel"), self, function(target)
            target:closeConfirm(); target.store.EndAnimalCatalogTransferSession(); target:updateButtons()
        end, "muted")); modal:addChild(modal.cancelButton)
        local originalRender = modal.render
        function modal:render()
            if originalRender then originalRender(self) end
            local colors = context.theme.Colors
            local body = context.primitives.FitText(root.text("AnimalCatalog_ConfirmImportBody"), UIFont.Small, self.width - 48)
            self:drawText(body, 24, self.bodyY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
        self.confirmModal = modal; context.modalLayer.Open(modal, self)
    end

    function root:rebuild(rows)
        self.rows = rows or {}; self.list:clear(); self.list.selected = 0
        self.list.smoothScrollTargetY = nil; self.list.smoothScrollY = nil; self.list:setYScroll(0)
        for _, row in ipairs(self.rows) do row.iconTexture = animalIcon(row); self.list:addItem(rowName(self.text, row), row) end
    end

    function root:activate(params)
        self.active = true; self:setVisible(true); self.store.BeginAnimalCatalogTransferSession(); self.store.RequestAnimalCatalog(false); self:installBatchResponseObserver(); self:updateBatchBar(); self:refresh({ full = true })
    end

    function root:deactivate()
        self.active = false; self:closeEditor(); self:closeConfirm(); self.store.EndAnimalCatalogTransferSession(); self.list.selected = 0
        self:removeBatchResponseObserver()
        self.batchPending = false; self.batchChunks = nil; self.batchStartedAt = nil
        self:setVisible(false)
    end

    function root:refresh(domains)
        domains = domains or { full = true }
        if not (domains.full or domains.animalCatalog or domains.animalCatalogTransfer or domains.shared) then return end
        local view = self.store.AnimalCatalogView()
        if tonumber(view.rowsVersion) ~= self.rowsVersion then self.rowsVersion = tonumber(view.rowsVersion) or 0; self:rebuild(view.rows) end
        local transfer = view.transfer or {}
        if tonumber(transfer.version) ~= self.transferVersion then
            self.transferVersion = tonumber(transfer.version) or 0
            if transfer.pending ~= true and transfer.ok == true and transfer.operation == "preview" then self:openConfirm() end
            if transfer.pending ~= true and transfer.ok == true and transfer.operation == "import" then self.store.RequestAnimalCatalog(true) end
        end
        self:updateButtons()
    end

    function root:relayout(rect)
        if rect == nil then return end
        self:setX(rect.x); self:setY(rect.y); self:setWidth(rect.w); self:setHeight(rect.h)
        local gap = 8
        local toolbarHeight = Metrics.ControlHeight
        local top = toolbarHeight + 6
        local buttonWidth = math.max(72, math.min(120, math.floor((rect.w - gap * 2) / 3)))
        self.refreshButton:setX(0); self.refreshButton:setY(0); self.refreshButton:setWidth(buttonWidth); self.refreshButton:setHeight(toolbarHeight)
        self.exportButton:setX(buttonWidth + gap); self.exportButton:setY(0); self.exportButton:setWidth(buttonWidth); self.exportButton:setHeight(toolbarHeight)
        self.importButton:setX((buttonWidth + gap) * 2); self.importButton:setY(0); self.importButton:setWidth(buttonWidth); self.importButton:setHeight(toolbarHeight)
        -- 批量操作条（有勾选时显示）把表头与列表整体下移
        local batchControlHeight = Metrics.FormControlHeight
        local batchBarHeight = self.batchBarVisible == true and (batchControlHeight + 8) or 0
        self.batchBarRect = { x = 0, y = top, w = rect.w, h = batchControlHeight }
        self.batchStatusRect = nil
        if self.batchBarVisible == true and self.batchSelectAllButton ~= nil then
            local countTextWidth = 68
            local selectAllWidth = 118
            local clearWidth = 96
            local priceWidth = 120
            local applyWidth = 90
            local selectAllX = countTextWidth + 8
            local clearX = selectAllX + selectAllWidth + 8
            local priceX = clearX + clearWidth + 8
            local enableX = priceX + priceWidth + 8
            local applyX = math.max(0, rect.w - applyWidth)
            -- 宽度不足时压缩启用下拉框，保证右侧应用按钮不被遮挡
            local enableWidth = math.max(64, applyX - 8 - enableX)
            self.batchSelectAllButton:setX(selectAllX); self.batchSelectAllButton:setY(top); self.batchSelectAllButton:setWidth(selectAllWidth); self.batchSelectAllButton:setHeight(batchControlHeight)
            self.batchClearButton:setX(clearX); self.batchClearButton:setY(top); self.batchClearButton:setWidth(clearWidth); self.batchClearButton:setHeight(batchControlHeight)
            self.batchPriceEntry:setX(priceX); self.batchPriceEntry:setY(top); self.batchPriceEntry:setWidth(priceWidth); self.batchPriceEntry:setHeight(batchControlHeight)
            self.batchEnableCombo:setX(enableX); self.batchEnableCombo:setY(top); self.batchEnableCombo:setWidth(enableWidth); self.batchEnableCombo:setHeight(batchControlHeight)
            self.batchApplyButton:setX(applyX); self.batchApplyButton:setY(top); self.batchApplyButton:setWidth(applyWidth); self.batchApplyButton:setHeight(batchControlHeight)
            self.batchStatusRect = {
                x = enableX + enableWidth + 12,
                y = context.theme.CenterTextY(top, batchControlHeight, UIFont.Small),
                w = math.max(0, applyX - (enableX + enableWidth + 12) - 8),
            }
        end
        self.headerY = top + batchBarHeight; self.headerHeight = Metrics.TableHeaderHeight
        self.list:setX(0); self.list:setY(self.headerY + self.headerHeight + 4); self.list:setWidth(rect.w); self.list:setHeight(math.max(1, rect.h - self.list.y))
        self.tableLayout = resolveColumns(context, rect.w)
    end

    function root:destroy()
        self.active = false; self:closeEditor(); self:closeConfirm(); self.rows = {}; self.list:clear(); self:setVisible(false)
    end

    function root:prerender()
        ISPanel.prerender(self)
        -- 批量分片超时：终止本次批量并提示，收尾清理与正常完成一致
        if self.batchPending == true and self.batchStartedAt ~= nil
                and nowMilliseconds() - self.batchStartedAt >= BATCH_TIMEOUT_MS then
            self.batchStatusText = self.text("AnimalCatalog_RequestTimeout")
            if YeseMarket.ShowRadioNotice then
                YeseMarket.ShowRadioNotice(context.player, self.batchStatusText)
            end
            self:batchResetControls()
            self:updateBatchBar()
        end
    end

    function root:render()
        ISPanel.render(self)
        if self.headerY == nil then return end
        local colors = context.theme.Colors
        -- 批量操作条：已选 N + 进度/汇总文字（控件本体在 relayout 布局）
        if self.batchBarVisible == true and self.batchBarRect ~= nil then
            context.theme.DrawRoundedSurface(self, self.batchBarRect.x, self.batchBarRect.y,
                self.batchBarRect.w, self.batchBarRect.h, {
                    fill = colors.Panel, alpha = 0.72, border = colors.BorderSoft, borderAlpha = 0.62, radius = 6,
                })
            local countText = self.text("AnimalManage_BatchSelected", tostring(BatchSelect.Count(self.batchSelection)))
            self:drawText(countText, self.batchBarRect.x + 8,
                context.theme.CenterTextY(self.batchBarRect.y, self.batchBarRect.h, UIFont.Small),
                colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
            if self.batchStatusRect ~= nil and tostring(self.batchStatusText or "") ~= "" then
                local fitted = context.primitives.FitText(self.batchStatusText, UIFont.Small, math.max(0, self.batchStatusRect.w))
                self:drawText(fitted, self.batchStatusRect.x, self.batchStatusRect.y,
                    colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
        context.theme.DrawRoundedSurface(self, 0, self.headerY, self.list.width, self.headerHeight, { fill = colors.PanelRaised, alpha = 0.92, border = colors.BorderSoft, borderAlpha = 0.52, radius = 6 })
        local cells = self.tableLayout and self.tableLayout.byKey or {}
        local labels = { animal = self.text("Animals_ListItem"), sex = self.text("Animals_ListSex"), breed = self.text("Animals_ListBreed"), price = self.text("Animals_ListPrice"), status = self.text("AnimalCatalog_ListStatus"), action = self.text("Animals_ListAction") }
        local y = context.primitives.TableContentY(self.headerY, self.headerHeight, fontHeight(UIFont.Small))
        for _, key in ipairs({ "animal", "sex", "breed", "price", "status", "action" }) do
            local cell = cells[key]
            if cell ~= nil then
                local label = context.primitives.FitText(labels[key], UIFont.Small, cell.contentRight - cell.contentLeft)
                local x = key == "animal" and cell.contentLeft or context.primitives.TableContentX(cell, measure(UIFont.Small, label), "center")
                self:drawText(label, x, y, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
        if #self.rows == 0 then self:drawText(self.text("AnimalCatalog_Empty"), 12, self.list.y + 16, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small) end
    end

    return root
end)

return true
