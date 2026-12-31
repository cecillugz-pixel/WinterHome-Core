require "ISUI/ISPanel"
require "ISUI/ISLabel"
require "ISUI/ISRichTextPanel"
require "MewrenTrading/ui/page_registry"
require "MewrenTrading/ui/components/batch_select"
require "MewrenTrading/managed_catalog"

YeseMarket = YeseMarket or {}

local Registry = YeseMarket.UIPageRegistry
local ManagedCatalog = YeseMarket.ManagedCatalog
local BatchSelect = YeseMarket.UIBatchSelect

local TRANSLATION_KEYS = {
    Title = "CatalogAdmin_Title",
    SearchHint = "CatalogAdmin_SearchHint",
    Channel = "CatalogAdmin_Channel",
    ChannelAll = "CatalogAdmin_ChannelAll",
    ChannelNone = "CatalogAdmin_ChannelNone",
    ChannelGoods = "CatalogAdmin_ChannelGoods",
    ChannelMew = "CatalogAdmin_ChannelMew",
    Refresh = "CatalogAdmin_Refresh",
    Editor = "CatalogAdmin_Editor",
    BasePriceLabel = "CatalogAdmin_BasePriceLabel",
    BasePriceUnit = "CatalogAdmin_BasePriceUnit",
    DailyStockLabel = "CatalogAdmin_DailyStockLabel",
    DailyStockUnit = "CatalogAdmin_DailyStockUnit",
    RecycleEnabled = "CatalogAdmin_RecycleEnabled",
    BatchRecycleConflict = "ManagedCatalogRecycleConflict",
    AlwaysAvailable = "CatalogAdmin_AlwaysAvailable",
    RecyclePriceLabel = "CatalogAdmin_RecyclePriceLabel",
    RecyclePriceLabelByWeight = "CatalogAdmin_RecyclePriceLabelByWeight",
    RecyclePriceUnit = "CatalogAdmin_RecyclePriceUnit",
    RecyclePriceUnitByWeight = "CatalogAdmin_RecyclePriceUnitByWeight",
    Save = "CatalogAdmin_Save",
    Remove = "CatalogAdmin_Remove",
    Saving = "CatalogAdmin_Saving",
    Removing = "CatalogAdmin_Removing",
    RequestTimeout = "CatalogAdmin_RequestTimeout",
    ConfirmRemove = "CatalogAdmin_ConfirmRemove",
    ConfirmRemoveUnavailable = "CatalogAdmin_ConfirmRemoveUnavailable",
    UnavailableScript = "CatalogAdmin_UnavailableScript",
    UnavailableItemWithId = "CatalogAdmin_UnavailableItemWithId",
    Empty = "CatalogAdmin_Empty",
    SelectFirst = "CatalogAdmin_SelectFirst",
    SalesDisabled = "CatalogAdmin_SalesDisabled",
    RecycleDisabled = "CatalogAdmin_RecycleDisabled",
    NoEnabledPurpose = "CatalogAdmin_NoEnabledPurpose",
    ScanProgress = "CatalogAdmin_ScanProgress",
    ScanFailed = "CatalogAdmin_ScanFailed",
    RefreshFailed = "CatalogAdmin_RefreshFailed",
    Yes = "CatalogAdmin_Yes",
    No = "CatalogAdmin_No",
    ListItem = "CatalogAdmin_ListItem",
    ListPrice = "CatalogAdmin_ListPrice",
    ListStock = "CatalogAdmin_ListStock",
    ListRecyclePrice = "CatalogAdmin_ListRecyclePrice",
    ListAlwaysAvailable = "CatalogAdmin_ListAlwaysAvailable",
    ListCount = "CatalogAdmin_ListCount",
    PagePrev = "CatalogAdmin_PagePrev",
    PageNext = "CatalogAdmin_PageNext",
    PageStatus = "CatalogAdmin_PageStatus",
    CategoryAll = "CatalogAdmin_CategoryAll",
    RecycleFilter = "CatalogAdmin_RecycleFilter",
    RecycleFilterAll = "CatalogAdmin_RecycleFilterAll",
    RecycleFilterEnabled = "CatalogAdmin_RecycleFilterEnabled",
    RecycleFilterDisabled = "CatalogAdmin_RecycleFilterDisabled",
    Export = "CatalogAdmin_Export",
    ExportSuccess = "CatalogAdmin_ExportSuccess",
    Import = "CatalogAdmin_Import",
    ConfirmImportTitle = "CatalogAdmin_ConfirmImportTitle",
    ConfirmImportBody = "CatalogAdmin_ConfirmImportBody",
    ConfirmImportAction = "CatalogAdmin_ConfirmImportAction",
    ImportSuccess = "CatalogAdmin_ImportSuccess",
    ImportPrunedPreview = "CatalogAdmin_ImportPrunedPreview",
    ImportPrunedDone = "CatalogAdmin_ImportPrunedDone",
    BatchSelected = "CatalogAdmin_BatchSelected",
    BatchSelectAll = "CatalogAdmin_BatchSelectAll",
    BatchClear = "CatalogAdmin_BatchClear",
    BatchKeep = "CatalogAdmin_BatchKeep",
    BatchOn = "CatalogAdmin_BatchOn",
    BatchOff = "CatalogAdmin_BatchOff",
    BatchApply = "CatalogAdmin_BatchApply",
    BatchApplying = "CatalogAdmin_BatchApplying",
    BatchRemove = "CatalogAdmin_BatchRemove",
    BatchConfirmRemove = "CatalogAdmin_BatchConfirmRemove",
    BatchSummary = "CatalogAdmin_BatchSummary",
    BatchSummaryFailed = "CatalogAdmin_BatchSummaryFailed",
    BatchNoChanges = "CatalogAdmin_BatchNoChanges",
}

local REQUEST_TIMEOUT_MS = 15000
local BATCH_CHUNK_SIZE = 50
local LIST_PAGE_SIZE = 50
local TABLE_COLUMN_SPECS = {
    { key = "check", minWidth = 24, weight = 7, leftPadding = 4, rightPadding = 2 },
    { key = "item", minWidth = 120, weight = 25, leftPadding = 8, rightPadding = 8 },
    { key = "channel", minWidth = 65, weight = 15, leftPadding = 4, rightPadding = 4 },
    { key = "price", minWidth = 55, weight = 14, leftPadding = 4, rightPadding = 4 },
    { key = "stock", minWidth = 45, weight = 12, leftPadding = 4, rightPadding = 4 },
    { key = "recyclePrice", minWidth = 60, weight = 16, leftPadding = 4, rightPadding = 4 },
    { key = "alwaysAvailable", minWidth = 52, weight = 13, leftPadding = 4, rightPadding = 4 },
}
local TABLE_FONT = UIFont.Small
local TABLE_ICON_SIZE = 32
local TABLE_CURRENCY_ICON_SIZE = 16
local TABLE_ICON_GAP = 8
local TABLE_CURRENCY_GAP = 4
local EXTRA_LIFE_ICON_PATH = "media/textures/ui/status_extra_life.png"
local extraLifeTexture = nil

local function isExtraLifeServiceRow(row)
    return type(row) == "table"
        and row.isExtraLifeService == true
        and ManagedCatalog.IsExtraLifeServiceId(row.serviceId)
end

local function isEmoteRow(row)
    return type(row) == "table"
        and (row.isEmote == true or ManagedCatalog.IsEmoteProductId(row.emoteId or row.fullType))
end

local function isMewOnlyRow(row)
    return isExtraLifeServiceRow(row) or isEmoteRow(row)
end

local function rowIdentity(row)
    if type(row) ~= "table" then
        return ""
    end
    if ManagedCatalog.IsExtraLifeServiceId(row.serviceId) then
        return row.serviceId
    end
    return tostring(row.fullType or "")
end

local function responseIdentity(args)
    if type(args) ~= "table" then
        return ""
    end
    if ManagedCatalog.IsExtraLifeServiceId(args.serviceId) then
        return args.serviceId
    end
    return tostring(args.fullType or "")
end

local function resolveTableColumns(context, width)
    return context.primitives.ResolveTableColumns(width, TABLE_COLUMN_SPECS, {
        leftInset = 0,
        rightInset = context.theme.Metrics.ScrollBarWidth + 8,
        gap = 4,
        cellPadding = 6,
    })
end

local function measureText(value, font)
    local text = tostring(value or "")
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return #text * 7 end
    return manager:MeasureStringX(font or TABLE_FONT, text)
end

local function fontHeight(font)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return 16 end
    return manager:getFontHeight(font or TABLE_FONT)
end

local function nowMilliseconds()
    if getTimestampMs ~= nil then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) ~= nil then
            return tonumber(value)
        end
    end
    if os ~= nil and os.time ~= nil then
        local ok, value = pcall(os.time)
        if ok and tonumber(value) ~= nil then
            return tonumber(value) * 1000
        end
    end
    return 0
end

local function parseInteger(text, minimum, maximum, errorKey)
    local raw = tostring(text or "")
    if string.match(raw, "^%d+$") == nil then
        return nil, errorKey
    end
    local value = tonumber(raw)
    if value == nil then
        return nil, errorKey
    end
    if value < minimum or value > maximum or value ~= math.floor(value) then
        return nil, errorKey
    end
    return value, nil
end

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function fieldText(row, key)
    if row == nil or row[key] == nil then
        return ""
    end
    return tostring(row[key])
end

local function itemTexture(row)
    if isExtraLifeServiceRow(row) then
        if extraLifeTexture == nil and getTexture ~= nil then
            local ok, texture = pcall(getTexture, EXTRA_LIFE_ICON_PATH)
            if ok then
                extraLifeTexture = texture
            end
        end
        return extraLifeTexture
    end
    if isEmoteRow(row) then
        if ManagedCatalog ~= nil and type(ManagedCatalog.GetEmoteIcon) == "function" then
            return ManagedCatalog.GetEmoteIcon(row.emoteId or row.fullType)
        end
        return nil
    end
    local scriptItem = row and row.scriptItem or nil
    if scriptItem == nil then
        return nil
    end
    local method = scriptItem.getNormalTexture
    if method == nil then
        return nil
    end
    local ok, texture = pcall(function()
        return method(scriptItem)
    end)
    if ok then
        return texture
    end
    return nil
end

local function setBounds(control, x, y, width, height, maxWidth, maxHeight)
    local boundedX = math.max(0, math.min(tonumber(x) or 0, maxWidth))
    local boundedY = math.max(0, math.min(tonumber(y) or 0, maxHeight))
    local boundedWidth = math.max(0, math.min(tonumber(width) or 0, maxWidth - boundedX))
    local boundedHeight = math.max(0, math.min(tonumber(height) or 0, maxHeight - boundedY))
    if control.originalX ~= nil then
        control.originalX = boundedX
    end
    control.ymBoundedWidth = boundedWidth
    control:setX(boundedX)
    control:setY(boundedY)
    control:setWidth(boundedWidth)
    control:setHeight(boundedHeight)
end

local function createPage(context)
    local Metrics = context.theme.Metrics
    local root = ISPanel:new(0, 0, 1, 1)
    root.background = false
    root.border = false
    root.context = context
    root.store = context.store
    root.actions = context.actions
    root.text = context.text
    root.selected = nil
    root.query = ""
    root.channelFilter = "all"
    root.categoryFilter = "all"
    root.recycleFilter = "all"
    root.pendingRemoveIdentity = nil
    root.requestPending = false
    root.pendingCommand = nil
    root.pendingIdentity = nil
    root.serverCommandOriginal = nil
    root.serverCommandWrapper = nil
    root.active = false
    root.activeQueryKey = nil
    root.displayedGeneration = nil
    root.displayedRowsVersion = nil
    root.displayedMutationVersion = nil
    root.requiresFullRebuild = false
    root.commitQueue = nil
    root.filteredRows = {}
    root.listPage = 1
    root.listTotalPages = 1
    root.scanView = nil
    root.scanStatusText = ""
    root.searchDirty = false
    root.searchDirtyAt = 0
    root.fieldErrors = {}
    root.editorErrorKey = nil
    root.pendingStartedAt = nil
    root.quarantinedIdentity = nil
    root.transferVersion = 0
    root.importConfirmModal = nil
    root.importConfirmSubmitting = false
    -- 批量选择状态：按行标识(rowIdentity)记录，过滤/重建列表不清选择
    root.batchSelection = BatchSelect.New()
    root.batchBarVisible = false
    root.batchRemoveArmed = false
    root.batchStatusText = ""
    root.batchPending = false
    root.batchCommand = nil
    root.batchChunks = nil
    root.batchChunkIndex = 0
    root.batchTotal = 0
    root.batchDone = 0
    root.batchSaved = 0
    root.batchFailed = {}
    root.batchStartedAt = nil

    local function label(key, ...)
        return root.text(TRANSLATION_KEYS[key] or ("CatalogAdmin_" .. key), ...)
    end

    local function rowUnavailable(row)
        if isExtraLifeServiceRow(row) then
            return false
        end
        return row == nil
            or row.scriptAvailable == false
            or row.unavailable == true
    end

    local function rowName(row)
        if rowUnavailable(row) then
            return label("UnavailableItemWithId", tostring(row and row.fullType or ""))
        end
        local displayName = tostring(row and row.displayName or "")
        if displayName ~= "" then
            return displayName
        end
        return tostring(row and row.fullType or "")
    end

    local function channelLabel(value)
        local keys = {
            all = "ChannelAll",
            none = "ChannelNone",
            goods = "ChannelGoods",
            mew = "ChannelMew",
        }
        return label(keys[tostring(value or "none")] or "ChannelNone")
    end

    local function normalizedCategory(value)
        local raw = tostring(value or "")
        raw = string.gsub(raw, "^%s+", "")
        raw = string.gsub(raw, "%s+$", "")
        if raw == "" then
            return "other"
        end
        return string.lower(raw)
    end

    local function categoryLabel(rawCategory)
        local raw = tostring(rawCategory or "")
        raw = string.gsub(raw, "^%s+", "")
        raw = string.gsub(raw, "%s+$", "")
        if raw == "" then
            raw = "other"
        end
        if string.lower(raw) == "emote" then
            return root.text("CatalogAdmin_CategoryEmote")
        end
        if normalizedCategory(raw) == "service" then
            return root.text("Black_Category_service")
        end
        if getTextOrNull ~= nil then
            local normalized = normalizedCategory(raw)
            local titleCase = string.upper(string.sub(normalized, 1, 1)) .. string.sub(normalized, 2)
            local candidates = { raw, titleCase }
            for _, candidate in ipairs(candidates) do
                local ok, translated = pcall(function()
                    return getTextOrNull("IGUI_ItemCat_" .. candidate)
                end)
                if ok and translated ~= nil and tostring(translated) ~= "" then
                    return tostring(translated)
                end
            end
        end
        return raw
    end

    local function add(control)
        root:addChild(control)
        return control
    end

    local function createTextEntry(text, parent)
        local entry = context.primitives.CreateTextEntry(0, 0, 1, text, {})
        entry:initialise()
        entry:instantiate()
        local owner = parent or root
        owner:addChild(entry)
        return entry
    end

    local function createEditorLabel(key, color, parent)
        local c = color or context.theme.Colors.TextMuted
        local control = ISLabel:new(0, 0, 16, label(key), c.r, c.g, c.b, 1, UIFont.Small, true)
        control:initialise()
        control:instantiate()
        local originalPrerender = control.prerender
        function control:prerender()
            local clipWidth = math.max(0, tonumber(self.ymBoundedWidth) or self:getWidth())
            local clipHeight = math.max(0, self:getHeight())
            self:setStencilRect(0, 0, clipWidth, clipHeight)
            local ok = true
            local errorMessage = nil
            if originalPrerender ~= nil then
                ok, errorMessage = pcall(originalPrerender, self)
            end
            self:clearStencilRect()
            self:repaintStencilRect(0, 0, clipWidth, clipHeight)
            if not ok then
                error(errorMessage)
            end
        end
        local host = parent or root.editorViewport
        host:addChild(control)
        return control
    end

    local function setEditorLabelText(control, value)
        local text = tostring(value or "")
        control:setName(text)
        control.tooltip = text ~= "" and text or nil
        if control.ymBoundedWidth ~= nil then
            control:setWidth(control.ymBoundedWidth)
        end
    end

    root.searchEntry = createTextEntry("")
    root.searchEntry:setClearButton(true)
    root.searchEntry.tooltip = label("SearchHint")

    local function selectedOptionData(combo, fallback)
        if combo ~= nil and combo.getOptionData ~= nil then
            local value = combo:getOptionData(combo.selected)
            if value ~= nil then
                return tostring(value)
            end
        end
        return fallback
    end

    local function onFilterChanged(target)
        target.channelFilter = selectedOptionData(target.filterCombo, "all")
        target:cancelCommitQueue()
        target:requestCatalogPage(true)
    end

    local function onCategoryChanged(target)
        target.categoryFilter = selectedOptionData(target.categoryCombo, "all")
        target:cancelCommitQueue()
        target:requestCatalogPage(true)
    end

    local function onRecycleFilterChanged(target)
        target.recycleFilter = selectedOptionData(target.recycleFilterCombo, "all")
        target:cancelCommitQueue()
        target:requestCatalogPage(true)
    end

    root.filterCombo = context.primitives.CreateComboBox(0, 0, 1, root, onFilterChanged, {})
    root.filterCombo:initialise()
    root.filterCombo:instantiate()
    root.filterCombo:addOptionWithData(label("ChannelAll"), "all")
    root.filterCombo:addOptionWithData(label("ChannelNone"), "none")
    root.filterCombo:addOptionWithData(label("ChannelGoods"), "goods")
    root.filterCombo:addOptionWithData(label("ChannelMew"), "mew")
    root:addChild(root.filterCombo)

    root.categoryCombo = context.primitives.CreateComboBox(0, 0, 1, root, onCategoryChanged, {})
    root.categoryCombo:initialise()
    root.categoryCombo:instantiate()
    root.categoryCombo:addOptionWithData(label("CategoryAll"), "all")
    root:addChild(root.categoryCombo)

    root.recycleFilterCombo = context.primitives.CreateComboBox(0, 0, 1, root, onRecycleFilterChanged, {})
    root.recycleFilterCombo:initialise()
    root.recycleFilterCombo:instantiate()
    root.recycleFilterCombo:addOptionWithData(label("RecycleFilterAll"), "all")
    root.recycleFilterCombo:addOptionWithData(label("RecycleFilterEnabled"), "enabled")
    root.recycleFilterCombo:addOptionWithData(label("RecycleFilterDisabled"), "disabled")
    root.recycleFilterCombo.tooltip = label("RecycleFilter")
    root:addChild(root.recycleFilterCombo)
    root.refreshButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("Refresh"), root, function(target)
        target:resetTransferSession()
        if target.quarantinedIdentity == nil then
            target:clearSelection()
        end
        target:requestCatalogPage(true)
    end, "action"))
    root.exportButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("Export"), root, function(target)
        target:closeImportConfirmation()
        target.store.RequestManagedCatalogExport(target.channelFilter)
        target:handleTransferState()
    end, "muted"))
    root.importButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("Import"), root, function(target)
        local state = target.store.ManagedCatalogTransferState()
        if state.pending == true then
            return
        end
        target.importConfirmSubmitting = false
        target:closeImportConfirmation()
        target.store.RequestManagedCatalogImportPreview()
        target:handleTransferState()
    end, "muted"))

    -- 批量操作条控件：布局在 relayout 里按 batchBarVisible 决定位置与可见性
    local function onBatchFieldChanged() end
    root.batchSelectAllButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("BatchSelectAll"), root, function(target)
        target:batchSelectAllVisible()
    end, "muted"))
    root.batchClearButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("BatchClear"), root, function(target)
        BatchSelect.Clear(target.batchSelection)
        target.batchRemoveArmed = false
        target:updateBatchBar()
    end, "muted"))
    root.batchApplyButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("BatchApply"), root, function(target)
        target:batchApply()
    end, "primary"))
    root.batchRemoveButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("BatchRemove"), root, function(target)
        target:batchRemove()
    end, "danger"))

    root.batchChannelCombo = context.primitives.CreateComboBox(0, 0, 1, root, onBatchFieldChanged, {})
    root.batchChannelCombo:initialise()
    root.batchChannelCombo:instantiate()
    root.batchChannelCombo:addOptionWithData(label("BatchKeep"), "keep")
    root.batchChannelCombo:addOptionWithData(label("ChannelNone"), "none")
    root.batchChannelCombo:addOptionWithData(label("ChannelGoods"), "goods")
    root.batchChannelCombo:addOptionWithData(label("ChannelMew"), "mew")
    root.batchChannelCombo.tooltip = label("Channel")
    root:addChild(root.batchChannelCombo)

    root.batchRecycleCombo = context.primitives.CreateComboBox(0, 0, 1, root, onBatchFieldChanged, {})
    root.batchRecycleCombo:initialise()
    root.batchRecycleCombo:instantiate()
    root.batchRecycleCombo:addOptionWithData(label("BatchKeep"), "keep")
    root.batchRecycleCombo:addOptionWithData(label("BatchOn"), "on")
    root.batchRecycleCombo:addOptionWithData(label("BatchOff"), "off")
    root.batchRecycleCombo.tooltip = label("RecycleEnabled")
    root:addChild(root.batchRecycleCombo)

    root.batchAlwaysCombo = context.primitives.CreateComboBox(0, 0, 1, root, onBatchFieldChanged, {})
    root.batchAlwaysCombo:initialise()
    root.batchAlwaysCombo:instantiate()
    root.batchAlwaysCombo:addOptionWithData(label("BatchKeep"), "keep")
    root.batchAlwaysCombo:addOptionWithData(label("BatchOn"), "on")
    root.batchAlwaysCombo:addOptionWithData(label("BatchOff"), "off")
    root.batchAlwaysCombo.tooltip = label("AlwaysAvailable")
    root:addChild(root.batchAlwaysCombo)

    root.batchBasePriceEntry = createTextEntry("")
    root.batchBasePriceEntry:setOnlyNumbers(true)
    root.batchBasePriceEntry.tooltip = label("BasePriceLabel")
    root.batchDailyStockEntry = createTextEntry("")
    root.batchDailyStockEntry:setOnlyNumbers(true)
    root.batchDailyStockEntry.tooltip = label("DailyStockLabel")
    root.batchRecyclePriceEntry = createTextEntry("")
    root.batchRecyclePriceEntry:setOnlyNumbers(true)
    root.batchRecyclePriceEntry.tooltip = label("RecyclePriceLabel")

    local function pagePrev(target)
        target:goToListPage((tonumber(target.listPage) or 1) - 1)
    end
    local function pageNext(target)
        target:goToListPage((tonumber(target.listPage) or 1) + 1)
    end
    root.pagePrevButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("PagePrev"), root, pagePrev, "muted"))
    root.pageNextButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("PageNext"), root, pageNext, "muted"))

    root.list = add(context.primitives.CreateList(0, 0, 1, 1))
    root.list.doDrawItem = function(list, y, item, alternate)
        if item.height == nil then
            item.height = list.itemheight
        end
        local rowHeight = tonumber(item.height) or tonumber(list.itemheight) or 0
        if rowHeight <= 0 then
            return y + rowHeight
        end
        local yScroll = tonumber(list:getYScroll()) or 0
        if y + yScroll + rowHeight < 0 or y + yScroll >= list.height then
            return y + rowHeight
        end
        local row = item.item
        local theme = context.theme
        local colors = context.theme.Colors
        if list.selected == item.index then
            theme.DrawRoundedSurface(list, 2, y + 2, math.max(0, list.width - 4), math.max(0, rowHeight - 4), {
                fill = colors.Selection,
                border = colors.Action,
                radius = 6,
            })
        elseif alternate then
            theme.DrawRoundedSurface(list, 4, y + 3, math.max(0, list.width - 8), math.max(0, rowHeight - 6), {
                fill = colors.PanelRaised,
                alpha = 0.16,
                borderVisible = false,
                radius = 6,
            })
        end
        local tableLayout = root.listTableLayout
        if tableLayout == nil or tableLayout.valid ~= true or tableLayout.width ~= math.floor(tonumber(list.width) or 0) then
            tableLayout = resolveTableColumns(context, list.width)
            root.listTableLayout = tableLayout
        end
        local columns = tableLayout and tableLayout.byKey or {}
        local checkCell = columns.check
        local itemCell = columns.item
        local channelCell = columns.channel
        local priceCell = columns.price
        local stockCell = columns.stock
        local recyclePriceCell = columns.recyclePrice
        local alwaysAvailableCell = columns.alwaysAvailable
        if checkCell == nil or itemCell == nil or channelCell == nil or priceCell == nil or stockCell == nil
                or recyclePriceCell == nil or alwaysAvailableCell == nil then
            return y + rowHeight
        end
        -- 复选框列：命中矩形记录在行上，点击只切换勾选、不打开编辑器
        local checkBoxSize = 18
        local checkBoxX = context.primitives.TableContentX(checkCell, checkBoxSize, "center")
        local checkBoxY = context.primitives.TableContentY(y, rowHeight, checkBoxSize)
        BatchSelect.DrawCheckbox(list, checkBoxX, checkBoxY, checkBoxSize,
            BatchSelect.IsChecked(root.batchSelection, rowIdentity(row)), true)
        BatchSelect.RecordHitRect(row, checkBoxX, checkBoxY, checkBoxSize)
        local unavailable = not isExtraLifeServiceRow(row) and (row.scriptAvailable == false or row.unavailable == true)
        local color = unavailable and colors.Danger or colors.Text
        local displayName = tostring(row.displayName or "")
        if rowUnavailable(row) then
            displayName = rowName(row)
        end
        local texture = itemTexture(row)
        local iconX = itemCell.contentLeft
        local iconY = context.primitives.TableContentY(y, rowHeight, TABLE_ICON_SIZE)
        if texture ~= nil then
            list:drawTextureScaledAspect(texture, iconX, iconY, TABLE_ICON_SIZE, TABLE_ICON_SIZE, 1, 1, 1, 1)
        end
        local clipY = math.max(0, y + yScroll)
        local clipY2 = math.min(list.height, y + yScroll + rowHeight)
        local textY = context.primitives.TableContentY(y, rowHeight, fontHeight(TABLE_FONT))
        local nameX = iconX + TABLE_ICON_SIZE + TABLE_ICON_GAP
        local nameWidth = math.max(0, itemCell.contentRight - nameX)
        local fullDisplayName = displayName
        displayName = context.primitives.FitText(displayName, TABLE_FONT, nameWidth)
        context.primitives.SetRowTooltip(item, fullDisplayName, displayName)
        if clipY2 > clipY and nameWidth > 0 then
            list:setStencilRect(nameX, clipY, nameWidth, clipY2 - clipY)
            list:drawText(displayName, nameX, textY, color.r, color.g, color.b, 1, TABLE_FONT)
            list:clearStencilRect()
        end
        local source = tostring(row.marketChannel or "none")
        local price = tostring(row.marketPrice or row.basePrice or "")
        local stock = isEmoteRow(row)
            and tostring(row.rotationGroupsText or (ManagedCatalog.FormatRotationGroups and ManagedCatalog.FormatRotationGroups(row.rotationGroups)) or "")
            or (isMewOnlyRow(row) and "" or tostring(row.marketStock or row.dailyStock or ""))
        local recyclePrice = ""
        local recycleValue = tonumber(row.recyclePrice)
        if row.recycleEnabled == true and recycleValue ~= nil and recycleValue > 0 and recycleValue == math.floor(recycleValue) then
            recyclePrice = tostring(row.recyclePrice)
        end
        local channelText = context.primitives.FitText(channelLabel(source), TABLE_FONT, channelCell.contentRight - channelCell.contentLeft)
        local channelX = context.primitives.TableContentX(channelCell, measureText(channelText, TABLE_FONT), "center")
        list:drawText(channelText, channelX, textY, colors.Action.r, colors.Action.g, colors.Action.b, 1, TABLE_FONT)
        if price ~= "" then
            local priceText = context.primitives.FitText(price, TABLE_FONT, math.max(0, priceCell.contentRight - priceCell.contentLeft - TABLE_CURRENCY_ICON_SIZE - TABLE_CURRENCY_GAP))
            local priceWidth = TABLE_CURRENCY_ICON_SIZE + TABLE_CURRENCY_GAP + measureText(priceText, TABLE_FONT)
            local priceX = context.primitives.TableContentX(priceCell, priceWidth, "center")
            context.primitives.DrawCurrencyValue(list, priceText, priceX, textY, {
                align = "left",
                color = row.priceCurrency == "mew" and colors.MewCurrency or colors.Currency,
                font = TABLE_FONT,
                iconSize = TABLE_CURRENCY_ICON_SIZE,
                gap = TABLE_CURRENCY_GAP,
            })
        end
        local stockText = context.primitives.FitText(stock, TABLE_FONT, stockCell.contentRight - stockCell.contentLeft)
        local stockX = context.primitives.TableContentX(stockCell, measureText(stockText, TABLE_FONT), "center")
        list:drawText(stockText, stockX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, TABLE_FONT)
        if recyclePrice ~= "" then
            local recycleText = context.primitives.FitText(recyclePrice, TABLE_FONT, math.max(0, recyclePriceCell.contentRight - recyclePriceCell.contentLeft - TABLE_CURRENCY_ICON_SIZE - TABLE_CURRENCY_GAP))
            local recycleWidth = TABLE_CURRENCY_ICON_SIZE + TABLE_CURRENCY_GAP + measureText(recycleText, TABLE_FONT)
            local recycleX = context.primitives.TableContentX(recyclePriceCell, recycleWidth, "center")
            context.primitives.DrawCurrencyValue(list, recycleText, recycleX, textY, {
                align = "left",
                color = row.priceCurrency == "mew" and colors.MewCurrency or colors.Currency,
                font = TABLE_FONT,
                iconSize = TABLE_CURRENCY_ICON_SIZE,
                gap = TABLE_CURRENCY_GAP,
            })
        end
        local alwaysAvailable = ""
        if not isMewOnlyRow(row) then
            alwaysAvailable = row.alwaysAvailable == true and label("Yes") or label("No")
        end
        local alwaysText = context.primitives.FitText(alwaysAvailable, TABLE_FONT,
            alwaysAvailableCell.contentRight - alwaysAvailableCell.contentLeft)
        local alwaysX = context.primitives.TableContentX(alwaysAvailableCell,
            measureText(alwaysText, TABLE_FONT), "center")
        list:drawText(alwaysText, alwaysX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, TABLE_FONT)
        if clipY2 > clipY then
            list:repaintStencilRect(0, clipY, list.width, clipY2 - clipY)
        end
        return y + rowHeight
    end
    root.list.itemheight = Metrics.RowHeight
    root.list:setOnMouseDownFunction(root, function(target, row)
        if type(row) == "table" then
            local mouseX = tonumber(target.list:getMouseX()) or -1
            local mouseY = tonumber(target.list:getMouseY()) or -1
            if BatchSelect.HitTest(row, mouseX, mouseY) then
                -- 点复选框只切换勾选，不打开编辑器；新勾选清掉上一批的汇总文字
                BatchSelect.Toggle(target.batchSelection, rowIdentity(row))
                target.batchRemoveArmed = false
                target.batchStatusText = nil
                target:updateBatchBar()
                return
            end
        end
        target:setSelection(row)
    end)

    root.editorCard = add(context.primitives.CreateCard(0, 0, 1, 1, { title = label("Editor") }))
    root.editorViewport = ISPanel:new(0, 0, 1, 1)
    root.editorViewport.background = false
    root.editorViewport.border = false
    root.editorViewport:initialise()
    root.editorViewport:instantiate()
    root.editorViewport:setScrollChildren(true)
    root:addChild(root.editorViewport)
    root.editorScrollBar = context.primitives.AttachVerticalScroll(root.editorViewport, {})

    local editorViewportPrerender = root.editorViewport.prerender
    function root.editorViewport:prerender()
        self:setStencilRect(0, 0, self.width, self.height)
        if editorViewportPrerender ~= nil then
            editorViewportPrerender(self)
        end
    end

    local editorViewportRender = root.editorViewport.render
    function root.editorViewport:render()
        if editorViewportRender ~= nil then
            editorViewportRender(self)
        end
        self:clearStencilRect()
    end

    function root.editorViewport:onMouseWheel(del)
        local overflow = math.max(0, self:getScrollHeight() - self:getHeight())
        if overflow <= 0 then
            return false
        end
        local nextOffset = self:getYScroll() - (del * 40)
        self:setYScroll(math.max(-overflow, math.min(0, nextOffset)))
        if root.editorScrollBar ~= nil then
            root.editorScrollBar:refresh()
        end
        return true
    end

    local function addEditor(control)
        root.editorViewport:addChild(control)
        return control
    end

    root.nameCard = addEditor(context.primitives.CreateCard(0, 0, 1, 1, { title = label("Empty") }))

    root.basePriceLabel = createEditorLabel("BasePriceLabel")
    root.basePriceErrorLabel = createEditorLabel("Empty", context.theme.Colors.Danger)
    root.dailyStockLabel = createEditorLabel("DailyStockLabel")
    root.dailyStockErrorLabel = createEditorLabel("Empty", context.theme.Colors.Danger)
    root.rotationGroupsLabel = createEditorLabel("RotationGroupsLabel")
    root.rotationGroupsErrorLabel = createEditorLabel("Empty", context.theme.Colors.Danger)
    root.recyclePriceLabel = createEditorLabel("RecyclePriceLabel")
    root.recyclePriceErrorLabel = createEditorLabel("Empty", context.theme.Colors.Danger)
    root.recycleEnabledLabel = createEditorLabel("RecycleEnabled")
    root.alwaysAvailableLabel = createEditorLabel("AlwaysAvailable")
    root.editorStatusCard = addEditor(context.primitives.CreateCard(0, 0, 1, 1, { raised = true }))
    root.editorReasonLabel = createEditorLabel("SelectFirst", context.theme.Colors.TextWeak, root.editorStatusCard)

    root.basePriceEntry = createTextEntry("", root.editorViewport)
    root.basePriceEntry:setOnlyNumbers(true)
    root.dailyStockEntry = createTextEntry("", root.editorViewport)
    root.dailyStockEntry:setOnlyNumbers(true)
    root.rotationGroupsEntry = createTextEntry("", root.editorViewport)
    root.recyclePriceEntry = createTextEntry("", root.editorViewport)
    root.recyclePriceEntry:setOnlyNumbers(true)

    local function onEditorTextChanged(target, entry)
        if target == nil then
            return
        end
        local field = entry and entry.ymErrorField or nil
        if field ~= nil and target.fieldErrors[field] ~= nil then
            target.fieldErrors[field] = nil
            target.editorErrorKey = nil
        end
        target:updateEditorEnabledState()
    end

    for field, entry in pairs({
        basePrice = root.basePriceEntry,
        dailyStock = root.dailyStockEntry,
        rotationGroups = root.rotationGroupsEntry,
        recyclePrice = root.recyclePriceEntry,
    }) do
        entry.target = root
        entry.ymErrorField = field
        entry.onTextChangeFunction = onEditorTextChanged
    end

    local function selectedChannel(target)
        local combo = target and target.channelCombo or nil
        if combo ~= nil and combo.getOptionData ~= nil then
            local value = tostring(combo:getOptionData(combo.selected) or "none")
            if value == "goods" or value == "mew" then
                return value
            end
        end
        return "none"
    end

    local function onChannelChanged(target)
        local previous = target.editPriceCurrency or "coins"
        target.editChannel = selectedChannel(target)
        local currency = target.editChannel == "none" and previous or ManagedCatalog.ChannelCurrency(target.editChannel)
        if isMewOnlyRow(target.selected) and target.editChannel == "goods" then
            target.channelCombo:selectData("none"); target.editChannel="none"
            target.editorErrorKey="ManagedCatalogServiceMewOnly"
        end
        if currency ~= previous then target.basePriceEntry:setText("") end
        target.editPriceCurrency=currency
        target:updateEditorLabels()
    end

    root.channelCombo = context.primitives.CreateComboBox(0, 0, 1, root, onChannelChanged, {})
    root.channelCombo:initialise()
    root.channelCombo:instantiate()
    root.channelCombo:addOptionWithData(label("ChannelNone"), "none")
    root.channelCombo:addOptionWithData(label("ChannelGoods"), "goods")
    root.channelCombo:addOptionWithData(label("ChannelMew"), "mew")
    root.editorViewport:addChild(root.channelCombo)

    root.recycleToggle = context.primitives.CreateToggle(0, 0, 1, root, function(target, button, value)
        target.editRecycleEnabled = value == true
        target:updateEditorLabels()
    end, {})
    root.recycleToggle:initialise()
    root.recycleToggle:instantiate()
    root.editorViewport:addChild(root.recycleToggle)

    root.recycleToggle:setValue(false, false)

    root.alwaysAvailableToggle = context.primitives.CreateToggle(0, 0, 1, root, function(target, button, value)
        target.editAlwaysAvailable = value == true
    end, {})
    root.alwaysAvailableToggle:initialise()
    root.alwaysAvailableToggle:instantiate()
    root.editorViewport:addChild(root.alwaysAvailableToggle)
    root.alwaysAvailableToggle:setValue(false, false)

    function root:setRequestPending(value, command, identity)
        self.requestPending = value == true
        self.pendingCommand = self.requestPending and command or nil
        self.pendingIdentity = self.requestPending and tostring(identity or "") or nil
        self.pendingStartedAt = self.requestPending and nowMilliseconds() or nil
        if self.requestPending ~= true then
            self.pendingRemoveIdentity = nil
        end
        self:updateEditorLabels()
        self:updateTransferControls()
    end

    function root:sendManagedRequest(command, payload)
        local identity = rowIdentity(payload)
        if self.requestPending == true or self.commitQueue ~= nil or (identity ~= "" and self.quarantinedIdentity == identity) then
            return false
        end
        self:resetTransferSession()
        self:setRequestPending(true, command, identity)
        local sent = self.actions.Send(command, payload)
        if sent ~= true then
            self:setRequestPending(false, nil)
            return false
        end
        return true
    end

    function root:isPendingManagedMutation()
        if self.requestPending ~= true or self.pendingIdentity == nil or self.pendingIdentity == "" then
            return false
        end
        return self.pendingCommand == "SaveManagedCatalogItem" or self.pendingCommand == "RemoveManagedCatalogItem"
    end

    function root:shouldFinishPendingRequest(command, args)
        if self:isPendingManagedMutation() ~= true then
            return false
        end
        args = type(args) == "table" and args or {}
        local protocol = YeseMarket.Protocol or {}
        local S2C = protocol.S2C or {}
        if command == (S2C.Message or "Message") then
            return tostring(args.key or "") == "AdminOnly"
        end
        if command ~= (S2C.ManagedCatalogState or "ManagedCatalogState") then
            return false
        end
        return responseIdentity(args) == self.pendingIdentity
    end

    function root:installManagedCatalogResponseObserver()
        if self.serverCommandWrapper ~= nil then
            return
        end
        local original = YeseMarket.HandleServerCommand
        if type(original) ~= "function" then
            return
        end
        local owner = self
        local function wrapper(command, args, player)
            local finishes = owner.active == true and owner:shouldFinishPendingRequest(command, args) == true
            local protocol = YeseMarket.Protocol or {}
            local S2C = protocol.S2C or {}
            local isFullState = owner.active == true and command == (S2C.ManagedCatalogState or "ManagedCatalogState") and type(args) == "table" and tostring(args.fullType or "") == ""
            local ok, result = pcall(function()
                return original(command, args, player)
            end)
            if ok and owner.active == true and owner.batchPending == true
                    and command == (S2C.ManagedCatalogState or "ManagedCatalogState")
                    and type(args) == "table" and args.batch == true then
                -- 批量命令回包：累计结果并驱动下一片分片
                owner:onBatchChunkResult(args)
            end
            local stateChanged = ok
                and finishes
                and command == (S2C.ManagedCatalogState or "ManagedCatalogState")
                and type(args) == "table"
                and args.ok == true
            local firstError = nil
            if not ok then
                firstError = result
            end
            if finishes then
                owner.requestPending = false
                owner.pendingCommand = nil
                owner.pendingIdentity = nil
                owner.pendingStartedAt = nil
                owner.pendingRemoveIdentity = nil

                if stateChanged then
                    local clearOk, clearError = pcall(function()
                        owner:resetTransferSession()
                        owner:clearSelection()
                    end)
                    if not clearOk and firstError == nil then
                        firstError = clearError
                    end
                    if not clearOk then
                        local labelsOk, labelsError = pcall(function()
                            owner:updateEditorLabels()
                        end)
                        if not labelsOk and firstError == nil then
                            firstError = labelsError
                        end
                    end
                else
                    local labelsOk, labelsError = pcall(function()
                        owner:updateEditorLabels()
                    end)
                    if not labelsOk and firstError == nil then
                        firstError = labelsError
                    end
                end
            end
            if ok and isFullState and args.ok == true then
                owner.quarantinedIdentity = nil
                if owner.editorErrorKey == "CatalogAdmin_RequestTimeout" then
                    owner.editorErrorKey = nil
                end
                local labelsOk, labelsError = pcall(function()
                    owner:updateEditorLabels()
                end)
                if not labelsOk and firstError == nil then
                    firstError = labelsError
                end
            end
            if firstError ~= nil then
                error(firstError, 0)
            end
            return result
        end
        self.serverCommandOriginal = original
        self.serverCommandWrapper = wrapper
        YeseMarket.HandleServerCommand = wrapper
    end

    function root:removeManagedCatalogResponseObserver()
        if self.serverCommandWrapper ~= nil and YeseMarket.HandleServerCommand == self.serverCommandWrapper then
            YeseMarket.HandleServerCommand = self.serverCommandOriginal
        end
        self.serverCommandOriginal = nil
        self.serverCommandWrapper = nil
    end

    root.saveButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("Save"), root, function(target)
        if target.requestPending == true or target.commitQueue ~= nil or target.selected == nil or target.quarantinedIdentity == rowIdentity(target.selected) then
            return
        end
        target.pendingRemoveIdentity = nil
        local payload, errorKey = target:validateEditor()
        target:updateValidationLabels()
        target:updateEditorEnabledState()
        if payload == nil then
            return
        end
        target:sendManagedRequest("SaveManagedCatalogItem", payload)
    end, "primary"))

    root.removeButton = add(context.primitives.CreateButton(0, 0, 1, 1, label("Remove"), root, function(target)
        if target.requestPending == true or target.commitQueue ~= nil or target.selected == nil or target.quarantinedIdentity == rowIdentity(target.selected) then
            return
        end
        local selected = target.selected
        if selected == nil or selected.configured ~= true or isExtraLifeServiceRow(selected) then
            return
        end
        local identity = rowIdentity(selected)
        if target.pendingRemoveIdentity ~= identity then
            target.pendingRemoveIdentity = identity
            target:updateEditorLabels()
            return
        end
        target:sendManagedRequest("RemoveManagedCatalogItem", { fullType = selected.fullType })
    end, "danger"))

    -- 批量操作条：有勾选时显示，布局随之下移；触发整体重排
    function root:updateBatchBar()
        if self.batchSelectAllButton == nil then
            return
        end
        local count = BatchSelect.Count(self.batchSelection)
        self.batchBarVisible = count > 0
        local pending = self.batchPending == true
        local controls = {
            self.batchSelectAllButton, self.batchClearButton, self.batchApplyButton, self.batchRemoveButton,
            self.batchChannelCombo, self.batchRecycleCombo, self.batchAlwaysCombo,
            self.batchBasePriceEntry, self.batchDailyStockEntry, self.batchRecyclePriceEntry,
        }
        for _, control in ipairs(controls) do
            if control ~= nil then
                control:setVisible(self.batchBarVisible)
            end
        end
        self.batchSelectAllButton:setEnable(not pending)
        self.batchClearButton:setEnable(not pending)
        self.batchApplyButton:setEnable(not pending and count > 0)
        self.batchRemoveButton:setEnable(not pending and count > 0)
        -- 批量删除二次确认：第一次点击进入待确认态，第二次才发送
        local removeTitle = label("BatchRemove")
        if self.batchRemoveArmed == true then
            removeTitle = label("BatchConfirmRemove", tostring(count))
        end
        self.batchRemoveButton:setTitle(removeTitle)
        self:relayout({ x = self.x, y = self.y, width = self.width, height = self.height })
    end

    function root:batchSelectedRows()
        local view = self.store.ManagedCatalogView()
        local rows = {}
        local function collect(source)
            for _, row in ipairs(source or {}) do
                local identity = rowIdentity(row)
                if identity ~= "" and BatchSelect.IsChecked(self.batchSelection, identity) then
                    table.insert(rows, row)
                end
            end
        end
        collect(view.pageReady == true and view.pageRows or {})
        return rows
    end

    function root:batchSelectAllVisible()
        BatchSelect.SelectAllFromList(self.batchSelection, self.filteredRows or {}, function(row)
            return rowIdentity(row)
        end)
        self.batchRemoveArmed = false
        self:updateBatchBar()
    end

    -- 组装批量补丁：空输入/保持不变选项不下发；返回 patch 或 nil + 错误键
    function root:batchBuildPatch()
        self.batchBasePriceEntry:setError(false)
        self.batchDailyStockEntry:setError(false)
        self.batchRecyclePriceEntry:setError(false)
        local patch = {}
        local function applyNumberField(entry, field, minimum, maximum, errorKey)
            local raw = tostring(entry:getText() or "")
            if raw == "" then
                return true
            end
            local value, parseError = parseInteger(raw, minimum, maximum, errorKey)
            if parseError ~= nil then
                entry:setError(true)
                return false
            end
            patch[field] = value
            return true
        end
        local valid = applyNumberField(self.batchBasePriceEntry, "basePrice", 1, 999999, "ManagedCatalogInvalidBasePrice")
        valid = applyNumberField(self.batchDailyStockEntry, "dailyStock", 1, 100000, "ManagedCatalogInvalidDailyStock") and valid
        valid = applyNumberField(self.batchRecyclePriceEntry, "recyclePrice", 1, 999999, "ManagedCatalogInvalidRecyclePrice") and valid
        if not valid then
            return nil, nil
        end
        local channel = selectedOptionData(self.batchChannelCombo, "keep")
        if channel == "none" or channel == "goods" or channel == "mew" then
            patch.marketChannel = channel
        end
        local recycle = selectedOptionData(self.batchRecycleCombo, "keep")
        if recycle == "on" or recycle == "off" then
            patch.recycleEnabled = recycle == "on"
        end
        -- 售卖与回收互斥（服务端 NormalizeRecord 的硬性规则），客户端提前拦截。
        -- 渠道 "none" 是取消上架，可与开启回收同时下发。
        if (patch.marketChannel == "goods" or patch.marketChannel == "mew") and patch.recycleEnabled == true then
            return nil, "BatchRecycleConflict"
        end
        local always = selectedOptionData(self.batchAlwaysCombo, "keep")
        if always == "on" or always == "off" then
            patch.alwaysAvailable = always == "on"
        end
        local hasChange = false
        for _, _ in pairs(patch) do
            hasChange = true
            break
        end
        if not hasChange then
            return nil, "BatchNoChanges"
        end
        return patch, nil
    end

    function root:batchApply()
        if self.batchPending == true or self.requestPending == true then
            return
        end
        local patch, errorKey = self:batchBuildPatch()
        if patch == nil then
            if errorKey ~= nil then
                self.batchStatusText = label(errorKey)
            end
            self:updateBatchBar()
            return
        end
        local rows = {}
        if patch.basePrice ~= nil and patch.marketChannel == nil then
            local currency
            for _,selected in ipairs(self:batchSelectedRows()) do
                local nextCurrency=selected.priceCurrency or "coins"
                if currency and currency~=nextCurrency then
                    self.batchStatusText=self.text("CatalogAdmin_BatchMixedCurrency");self:updateBatchBar();return
                end
                currency=nextCurrency
            end
        end
        for _, row in ipairs(self:batchSelectedRows()) do
            if isExtraLifeServiceRow(row) then
                -- 额外生命服务只允许基础价补丁
                if patch.basePrice ~= nil or patch.marketChannel ~= nil then
                    table.insert(rows, { serviceId = row.serviceId, basePrice = patch.basePrice, marketChannel = patch.marketChannel })
                end
            elseif isEmoteRow(row) then
                if patch.basePrice ~= nil or patch.marketChannel ~= nil then
                    table.insert(rows, { fullType = row.fullType, basePrice = patch.basePrice, marketChannel = patch.marketChannel })
                end
            else
                local payload = { fullType = row.fullType }
                for key, value in pairs(patch) do
                    payload[key] = value
                end
                table.insert(rows, payload)
            end
        end
        if #rows <= 0 then
            self.batchStatusText = label("BatchNoChanges")
            self:updateBatchBar()
            return
        end
        -- 单次批量上限 50 条，超出提示减少选择，不发送
        if #rows > BATCH_CHUNK_SIZE then
            self.batchStatusText = label("BatchTooMany", tostring(BATCH_CHUNK_SIZE))
            self:updateBatchBar()
            return
        end
        self.batchRemoveArmed = false
        self:batchSendChunks("BatchSaveManagedCatalogItems", rows)
    end

    function root:batchRemove()
        if self.batchPending == true or self.requestPending == true then
            return
        end
        local rows = {}
        for _, row in ipairs(self:batchSelectedRows()) do
            -- 额外生命服务不可批量删除（客户端排除，服务端逐行拒绝兜底）
            if not isExtraLifeServiceRow(row) and tostring(row.fullType or "") ~= "" then
                table.insert(rows, { fullType = row.fullType })
            end
        end
        if #rows <= 0 then
            return
        end
        -- 单次批量上限 50 条，超出提示减少选择，不进入确认流程
        if #rows > BATCH_CHUNK_SIZE then
            self.batchStatusText = label("BatchTooMany", tostring(BATCH_CHUNK_SIZE))
            self:updateBatchBar()
            return
        end
        if self.batchRemoveArmed ~= true then
            self.batchRemoveArmed = true
            self:updateBatchBar()
            return
        end
        self.batchRemoveArmed = false
        self:batchSendChunks("BatchRemoveManagedCatalogItems", rows)
    end

    -- 每条命令最多 50 条分片发送，回包驱动下一片
    function root:batchSendChunks(command, rows)
        local chunks = {}
        for index = 1, #rows, BATCH_CHUNK_SIZE do
            local chunk = {}
            for cursor = index, math.min(index + BATCH_CHUNK_SIZE - 1, #rows) do
                table.insert(chunk, rows[cursor])
            end
            table.insert(chunks, chunk)
        end
        self.batchPending = true
        self.batchCommand = command
        self.batchChunks = chunks
        self.batchChunkIndex = 0
        self.batchTotal = #rows
        self.batchDone = 0
        self.batchSaved = 0
        self.batchFailed = {}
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
        local sent = self.actions.Send(self.batchCommand, { rows = chunk })
        if sent ~= true then
            -- 发送失败：整片记为失败并直接收尾
            for _, row in ipairs(chunk) do
                table.insert(self.batchFailed, {
                    fullType = tostring(row.fullType or row.serviceId or ""),
                    errorKey = "CatalogAdmin_RefreshFailed",
                })
            end
            self:batchFinish()
            return
        end
        self.batchStatusText = label("BatchApplying", tostring(self.batchDone), tostring(self.batchTotal))
        self:updateBatchBar()
    end

    function root:onBatchChunkResult(args)
        if self.batchPending ~= true then
            return
        end
        args = type(args) == "table" and args or {}
        local chunk = self.batchChunks and self.batchChunks[self.batchChunkIndex] or {}
        self.batchDone = math.min(self.batchTotal, self.batchDone + #chunk)
        self.batchSaved = self.batchSaved + math.max(0, math.floor(tonumber(args.saved) or 0))
        for _, failed in ipairs(type(args.failed) == "table" and args.failed or {}) do
            if #self.batchFailed < 200 then
                table.insert(self.batchFailed, {
                    fullType = tostring(failed.fullType or ""),
                    errorKey = tostring(failed.errorKey or ""),
                })
            end
        end
        if self.batchChunks ~= nil and self.batchChunkIndex < #self.batchChunks then
            self:batchSendNextChunk()
        else
            self:batchFinish()
        end
    end

    -- 批量收尾清理：重置批量字段并清空勾选（正常完成与超时共用）
    function root:batchResetControls()
        self.batchPending = false
        self.batchCommand = nil
        self.batchChunks = nil
        self.batchStartedAt = nil
        self.batchChannelCombo:selectData("keep")
        self.batchRecycleCombo:selectData("keep")
        self.batchAlwaysCombo:selectData("keep")
        self.batchBasePriceEntry:setText("")
        self.batchBasePriceEntry:setError(false)
        self.batchDailyStockEntry:setText("")
        self.batchDailyStockEntry:setError(false)
        self.batchRecyclePriceEntry:setText("")
        self.batchRecyclePriceEntry:setError(false)
        BatchSelect.Clear(self.batchSelection)
    end

    function root:batchFinish()
        local failedCount = #self.batchFailed
        local summary = label("BatchSummary", tostring(self.batchSaved), tostring(failedCount))
        if failedCount > 0 then
            -- 批量失败通常同一原因，只带第一条，避免长文被状态区截断
            local first = self.batchFailed[1]
            local reason = first.errorKey ~= "" and self.text(first.errorKey) or tostring(first.fullType)
            summary = summary .. " " .. label("BatchSummaryFailed", tostring(reason))
        end
        self.batchStatusText = summary
        -- 与导入导出一致：批量结果通过电台频道通知本人（状态栏文字可能被截断）
        if YeseMarket.ShowRadioNotice then
            YeseMarket.ShowRadioNotice(context.player, summary)
        end
        self:batchResetControls()
        self:updateBatchBar()
    end

    function root:closeImportConfirmation()
        if self.importConfirmModal ~= nil then
            context.modalLayer.Close(self.importConfirmModal)
            self.importConfirmModal = nil
        end
    end

    function root:resetTransferSession()
        self:closeImportConfirmation()
        self.importConfirmSubmitting = false
        if self.active == true then
            self.store.BeginManagedCatalogTransferSession()
            local state = self.store.ManagedCatalogTransferState()
            self.transferVersion = tonumber(state.version) or self.transferVersion
        else
            self.store.EndManagedCatalogTransferSession()
        end
        self:updateTransferControls()
    end

    function root:showTransferNotice(key)
        local errorKey = tostring(key or "")
        if errorKey == "" then
            return
        end
        if YeseMarket.ShowRadioNotice ~= nil then
            YeseMarket.ShowRadioNotice(context.player, self.text(errorKey))
        end
    end

    function root:updateTransferControls()
        local state = self.store.ManagedCatalogTransferState()
        local pending = state.pending == true
        local locked = pending or self.requestPending == true
        self.exportButton:setEnable(not locked)
        self.importButton:setEnable(not locked)
        self.refreshButton:setEnable(not locked)
    end

    function root:openImportConfirmation()
        self:closeImportConfirmation()
        self.importConfirmSubmitting = false
        local state = self.store.ManagedCatalogTransferState()
        if state.previewToken == nil or tostring(state.previewToken) == "" then
            return
        end
        local core = getCore and getCore() or nil
        local screenWidth = core and core:getScreenWidth() or 1100
        local screenHeight = core and core:getScreenHeight() or 720
        local Metrics = context.theme.Metrics
        local prunedCount = math.floor(tonumber(state.prunedCount) or 0)
        local bodyLines = prunedCount > 0 and 6 or 3
        local width = math.max(1, math.min(460, screenWidth - 40))
        local height = math.max(1, math.min(math.max(210,
            Metrics.ModalHeaderHeight + Metrics.SmallFontHeight * bodyLines + Metrics.ControlHeight + 52), screenHeight - 40))
        local modal = context.primitives.CreateModal(
            math.floor((screenWidth - width) / 2),
            math.floor((screenHeight - height) / 2),
            width,
            height,
            { title = label("ConfirmImportTitle") }
        )
        modal:initialise()
        modal:instantiate()
        modal.ownerPage = self
        local bodyY = Metrics.ModalHeaderHeight + 10
        local buttonY = math.max(0, height - Metrics.ControlHeight - 20)
        local body = ISRichTextPanel:new(24, bodyY, math.max(1, width - 48), math.max(1, buttonY - bodyY - 10))
        body:initialise()
        body:instantiate()
        body.background = false
        body.border = false
        body.autosetheight = false
        body.clip = true
        body.defaultFont = UIFont.Small
        body:setMargins(0, 0, 8, 0)
        local bodyText = label("ConfirmImportBody")
        local transfer = self.store.ManagedCatalogView and self.store.ManagedCatalogView().transfer or nil
        if transfer and transfer.counts then
            bodyText = bodyText .. " <LINE> <LINE> " .. self.text("CatalogAdmin_ImportMarketCounts",
                tostring(transfer.counts.goods or 0), tostring(transfer.counts.mew or 0), tostring(transfer.counts.none or 0))
        end
        if prunedCount > 0 then
            bodyText = bodyText .. " <LINE> <LINE> " .. label("ImportPrunedPreview", tostring(prunedCount))
        end
        body:setText(bodyText)
        body.textDirty = true
        modal:addChild(body)
        local confirmWidth = math.max(1, math.floor((width - 72) / 2))
        local confirm = context.primitives.CreateButton(24, buttonY, confirmWidth, Metrics.ControlHeight, label("ConfirmImportAction"), self, function(target)
            if target.importConfirmSubmitting == true then
                return
            end
            local transferState = target.store.ManagedCatalogTransferState()
            if transferState.pending == true then
                return
            end
            target.importConfirmSubmitting = true
            local activeModal = target.importConfirmModal
            if activeModal ~= nil and activeModal.confirmButton ~= nil then
                activeModal.confirmButton:setEnable(false)
            end
            target:closeImportConfirmation()
            target.store.ConfirmManagedCatalogImport()
            target:handleTransferState()
        end, "danger")
        confirm:initialise()
        confirm:instantiate()
        modal.confirmButton = confirm
        modal:addChild(confirm)
        local cancel = context.primitives.CreateButton(48 + confirmWidth, buttonY, confirmWidth, Metrics.ControlHeight, label("No"), self, function(target)
            target:resetTransferSession()
        end, "muted")
        cancel:initialise()
        cancel:instantiate()
        modal:addChild(cancel)
        self.importConfirmModal = modal
        context.modalLayer.Open(modal, self)
    end

    function root:handleTransferState()
        local state = self.store.ManagedCatalogTransferState()
        local version = tonumber(state.version) or 0
        self:updateTransferControls()
        if version == self.transferVersion then
            return
        end
        self.transferVersion = version
        if state.phase ~= "result" or state.pending == true then
            return
        end
        if state.ok ~= true then
            self:closeImportConfirmation()
            self:showTransferNotice(state.errorKey)
            return
        end
        if state.operation == "preview" then
            self:openImportConfirmation()
        elseif state.operation == "export" then
            self:showTransferNotice(TRANSLATION_KEYS.ExportSuccess)
        elseif state.operation == "import" then
            self:closeImportConfirmation()
            self:clearSelection()
            local prunedCount = math.floor(tonumber(state.prunedCount) or 0)
            if prunedCount > 0 and YeseMarket.ShowRadioNotice ~= nil then
                YeseMarket.ShowRadioNotice(context.player, label("ImportPrunedDone", tostring(prunedCount)))
            else
                self:showTransferNotice(TRANSLATION_KEYS.ImportSuccess)
            end
            self:requestCatalogPage(true)
        end
    end

    function root:updateValidationLabels()
        local mew = self.editPriceCurrency == "mew"
        setEditorLabelText(self.basePriceLabel, mew and self.text("CatalogAdmin_MewPriceLabel")
            or (label("BasePriceLabel") .. " / " .. label("BasePriceUnit")))
        setEditorLabelText(self.dailyStockLabel, label("DailyStockLabel") .. " / " .. label("DailyStockUnit"))
        local recycleByWeight = false
        local catalog = YeseMarket.ManagedCatalog
        if catalog ~= nil and catalog.RecycleByItemWeight ~= nil then
            recycleByWeight = catalog.RecycleByItemWeight() == true
        end
        local recycleLabel = label("RecyclePriceLabel")
        local recycleUnit = label("RecyclePriceUnit")
        if recycleByWeight == true then
            recycleLabel = label("RecyclePriceLabelByWeight")
            recycleUnit = label("RecyclePriceUnitByWeight")
        end
        setEditorLabelText(self.recyclePriceLabel, recycleLabel .. " / " .. recycleUnit)
        setEditorLabelText(self.basePriceErrorLabel, self.fieldErrors.basePrice and self.text(self.fieldErrors.basePrice) or "")
        setEditorLabelText(self.rotationGroupsLabel, self.text("CatalogAdmin_RotationGroupsLabel"))
        setEditorLabelText(self.dailyStockErrorLabel, self.fieldErrors.dailyStock and self.text(self.fieldErrors.dailyStock) or "")
        setEditorLabelText(self.rotationGroupsErrorLabel, self.fieldErrors.rotationGroups and self.text(self.fieldErrors.rotationGroups) or "")
        setEditorLabelText(self.recyclePriceErrorLabel, self.fieldErrors.recyclePrice and self.text(self.fieldErrors.recyclePrice) or "")
        self.basePriceEntry:setError(self.fieldErrors.basePrice ~= nil)
        self.dailyStockEntry:setError(self.fieldErrors.dailyStock ~= nil)
        self.rotationGroupsEntry:setError(self.fieldErrors.rotationGroups ~= nil)
        self.recyclePriceEntry:setError(self.fieldErrors.recyclePrice ~= nil)
    end

    function root:updateEditorEnabledState()
        local selected = self.selected
        local isService = isExtraLifeServiceRow(selected)
        local isEmote = isEmoteRow(selected)
        local service = isService or isEmote
        local queueLocked = self.commitQueue ~= nil
        local quarantined = selected ~= nil and self.quarantinedIdentity == rowIdentity(selected)
        local waiting = self.requestPending == true
        local editable = not waiting and selected ~= nil and (service or selected.scriptAvailable ~= false)
        local sales = editable and self.editChannel ~= "none"
        local recycle = editable and not service and self.editRecycleEnabled == true
        local priceDraft = false
        if self.basePriceEntry ~= nil and self.basePriceEntry.getText ~= nil then
            priceDraft = tostring(self.basePriceEntry:getText() or "") ~= ""
        end
        self.channelCombo:setVisible(not isEmote)
        self.channelCombo:setThemeEnabled(editable and not isEmote)
        self.recycleToggle:setThemeEnabled(editable and not service)
        self.alwaysAvailableToggle:setThemeEnabled(editable and not service)
        self.basePriceEntry:setThemeEnabled(editable)
        self.dailyStockEntry:setThemeEnabled(sales and not service)
        self.rotationGroupsEntry:setThemeEnabled(editable and isEmote)
        self.recyclePriceEntry:setThemeEnabled(recycle)
        self.saveButton:setEnable(not queueLocked and not waiting and not quarantined and editable and (sales or recycle or priceDraft or service))
        self.removeButton:setEnable(not isService and not waiting and not quarantined and not queueLocked and selected ~= nil and (selected.configured == true or isEmote))
        self.dailyStockLabel:setVisible(not service)
        self.dailyStockEntry:setVisible(not service)
        self.dailyStockErrorLabel:setVisible(not service)
        self.rotationGroupsLabel:setVisible(isEmote)
        self.rotationGroupsEntry:setVisible(isEmote)
        self.rotationGroupsErrorLabel:setVisible(isEmote)
        self.recyclePriceLabel:setVisible(not service)
        self.recyclePriceEntry:setVisible(not service)
        self.recyclePriceErrorLabel:setVisible(not service)
        self.recycleEnabledLabel:setVisible(not service)
        self.recycleToggle:setVisible(not service)
        self.alwaysAvailableLabel:setVisible(not service)
        self.alwaysAvailableToggle:setVisible(not service)
        self.recycleEnabledLabel.a = editable and 1 or 0.42
        self.alwaysAvailableLabel.a = editable and 1 or 0.42
        if self.relayoutEditorFields ~= nil then
            self:relayoutEditorFields()
        end
        local reason = ""
        if self.editorErrorKey == "CatalogAdmin_RequestTimeout" then
            reason = self.text(self.editorErrorKey)
        elseif selected == nil then
            reason = label("SelectFirst")
        elseif editable ~= true then
            reason = label("UnavailableScript")
        elseif isService then
            reason = self.text("CatalogAdmin_ServiceInfo")
        elseif isEmote then
            reason = self.text("CatalogAdmin_EmoteInfo")
        elseif not sales and not recycle and not priceDraft then
            reason = label("NoEnabledPurpose")
        elseif sales and recycle then
            reason = self.text("ManagedCatalogRecycleConflict")
        elseif not sales then
            reason = label("SalesDisabled")
        elseif not recycle then
            reason = label("RecycleDisabled")
        end
        setEditorLabelText(self.editorReasonLabel, reason)
        self.editorReasonLabel.tooltip=reason
        self:updateValidationLabels()
    end

    function root:updateEditorLabels()
        local selected = self.selected
        self.nameCard.options.title = selected and rowName(selected) or label("Empty")
        local saveTitle = label("Save")
        if self.requestPending == true and self.pendingCommand == "SaveManagedCatalogItem" then
            saveTitle = label("Saving")
        end
        self.saveButton:setTitle(saveTitle)
        local removeTitle = label("Remove")
        if self.pendingRemoveIdentity ~= nil and selected ~= nil and not isExtraLifeServiceRow(selected) then
            if rowUnavailable(selected) then
                removeTitle = label("ConfirmRemoveUnavailable", tostring(selected.fullType or ""))
            else
                removeTitle = label("ConfirmRemove", rowName(selected))
            end
        end
        if self.requestPending == true and self.pendingCommand == "RemoveManagedCatalogItem" then
            removeTitle = label("Removing")
        end
        self.removeButton:setTitle(removeTitle)
        self:updateEditorEnabledState()
    end

    function root:setSelection(row)
        self.selected = row
        self.pendingRemoveIdentity = nil
        local isEmote = isEmoteRow(row)
        local service = isMewOnlyRow(row)
        self.editChannel = row and tostring(row.marketChannel or "none") or "none"
        self.editPriceCurrency = row and row.priceCurrency or (service and "mew" or "coins")
        self.editRecycleEnabled = not service and row and row.recycleEnabled == true or false
        self.editAlwaysAvailable = not service and row and row.alwaysAvailable == true or false
        self.channelCombo:selectData(self.editChannel)
        self.editChannel = selectedChannel(self)
        self.recycleToggle:setValue(self.editRecycleEnabled, false)
        self.alwaysAvailableToggle:setValue(self.editAlwaysAvailable, false)
        self.basePriceEntry:setText(fieldText(row, "basePrice"))
        self.dailyStockEntry:setText(service and "" or fieldText(row, "dailyStock"))
        self.rotationGroupsEntry:setText(isEmote and tostring(row and (row.rotationGroupsText or ManagedCatalog.FormatRotationGroups(row.rotationGroups)) or "") or "")
        self.recyclePriceEntry:setText(service and "" or fieldText(row, "recyclePrice"))
        self.fieldErrors = {}
        if row ~= nil and self.quarantinedIdentity == rowIdentity(row) then
            self.editorErrorKey = "CatalogAdmin_RequestTimeout"
        else
            self.editorErrorKey = nil
        end
        self:updateEditorLabels()
    end

    function root:clearSelection()
        self.selected = nil
        self.list.selected = 0
        self.pendingRemoveIdentity = nil
        self.editChannel = "none"
        self.editPriceCurrency = "coins"
        self.editRecycleEnabled = false
        self.editAlwaysAvailable = false
        self.channelCombo:selectData("none")
        self.recycleToggle:setValue(false, false)
        self.alwaysAvailableToggle:setValue(false, false)
        self.basePriceEntry:setText("")
        self.dailyStockEntry:setText("")
        self.rotationGroupsEntry:setText("")
        self.recyclePriceEntry:setText("")
        self.fieldErrors = {}
        self.editorErrorKey = nil
        self:updateEditorLabels()
    end

    function root:validateEditor()
        self.fieldErrors = {}
        if self.selected == nil then
            self.editorErrorKey = "CatalogAdmin_SelectFirst"
            return nil, self.editorErrorKey
        end
        if isExtraLifeServiceRow(self.selected) then
            local normalized, errorKey = ManagedCatalog.NormalizeExtraLifeServiceRecord(self.selected.serviceId, {
                basePrice = tostring(self.basePriceEntry:getText() or "") ~= "" and tonumber(self.basePriceEntry:getText()) or nil,
                marketChannel = selectedChannel(self),
                priceCurrency = self.editPriceCurrency,
            })
            if normalized == nil then
                self.fieldErrors.basePrice = errorKey
                self.editorErrorKey = errorKey
                return nil, errorKey
            end
            self.editorErrorKey = nil
            return {
                serviceId = self.selected.serviceId,
                basePrice = normalized.basePrice,
                marketChannel = selectedChannel(self),
                priceCurrency = normalized.priceCurrency,
            }, nil
        end
        if isEmoteRow(self.selected) then
            -- Emote listing status is determined solely by rotationGroups (non-empty => mew, empty => delisted).
            local rawPrice = tostring(self.basePriceEntry:getText() or "")
            local rawGroups = tostring(self.rotationGroupsEntry:getText() or "")
            local normalized, errorKey = ManagedCatalog.NormalizeEmoteRecord(self.selected.fullType, {
                basePrice = rawPrice ~= "" and tonumber(rawPrice) or nil,
                rotationGroups = rawGroups,
                priceCurrency = "mew",
            })
            if errorKey ~= nil then
                if errorKey == "ManagedCatalogInvalidRotationGroups" then
                    self.fieldErrors.rotationGroups = errorKey
                else
                    self.fieldErrors.basePrice = errorKey
                end
                self.editorErrorKey = errorKey
                return nil, errorKey
            end
            self.editorErrorKey = nil
            return {
                fullType = self.selected.fullType,
                basePrice = normalized and normalized.basePrice or nil,
                marketChannel = normalized and normalized.marketChannel or "none",
                rotationGroups = normalized and normalized.rotationGroups or {},
                priceCurrency = "mew",
            }, nil
        end
        self.editChannel = selectedChannel(self)
        self.editRecycleEnabled = self.recycleToggle:getValue()
        self.editAlwaysAvailable = self.alwaysAvailableToggle:getValue()
        local sales = self.editChannel ~= "none"
        local recycle = self.editRecycleEnabled == true
        if sales and recycle then
            self.editorErrorKey = "ManagedCatalogRecycleConflict"
            return nil, self.editorErrorKey
        end
        local payload = {
            fullType = self.selected.fullType,
            marketChannel = sales and self.editChannel or nil,
            priceCurrency = self.editPriceCurrency,
            recycleEnabled = recycle,
            alwaysAvailable = self.editAlwaysAvailable == true,
        }
        local errorKey = nil
        local priceText = tostring(self.basePriceEntry:getText() or "")
        if sales then
            payload.basePrice, errorKey = parseInteger(priceText, 1, 999999, "ManagedCatalogInvalidBasePrice")
            if errorKey ~= nil then
                self.fieldErrors.basePrice = errorKey
                self.editorErrorKey = errorKey
                return nil, errorKey
            end
            payload.dailyStock, errorKey = parseInteger(self.dailyStockEntry:getText(), 1, 100000, "ManagedCatalogInvalidDailyStock")
            if errorKey ~= nil then
                self.fieldErrors.dailyStock = errorKey
                self.editorErrorKey = errorKey
                return nil, errorKey
            end
        elseif priceText ~= "" then
            payload.basePrice, errorKey = parseInteger(priceText, 1, 999999, "ManagedCatalogInvalidBasePrice")
            if errorKey ~= nil then
                self.fieldErrors.basePrice = errorKey
                self.editorErrorKey = errorKey
                return nil, errorKey
            end
        end
        if recycle then
            payload.recyclePrice, errorKey = parseInteger(self.recyclePriceEntry:getText(), 1, 999999, "ManagedCatalogInvalidRecyclePrice")
            if errorKey ~= nil then
                self.fieldErrors.recyclePrice = errorKey
                self.editorErrorKey = errorKey
                return nil, errorKey
            end
        end
        if not sales and not recycle and payload.basePrice == nil then
            self.editorErrorKey = "CatalogAdmin_NoEnabledPurpose"
            return nil, self.editorErrorKey
        end
        self.editorErrorKey = nil
        return payload, nil
    end

    function root:updateScanStatus()
        local view = self.scanView or {}
        self.scanStatusText = ""
        if view.scanState == "scanning" or view.scanState == "finalizing" then
            self.scanStatusText = label("ScanProgress", tostring(view.processed or 0), tostring(view.total or 0))
        elseif view.scanState == "failed" and view.hasReady == true then
            self.scanStatusText = label("RefreshFailed")
        elseif view.scanState == "failed" then
            self.scanStatusText = label("ScanFailed")
        end
    end

    function root:cancelCommitQueue()
        self.commitQueue = nil
        if self.saveButton ~= nil then
            self:updateEditorLabels()
        end
    end

    function root:refreshCategoryOptions(view)
        view = view or self.store.ManagedCatalogView()
        if self.categoryOptionsGeneration == view.generation and self.categoryOptionsRowsVersion == view.rowsVersion and self.categoryOptionsMutationVersion == view.mutationVersion then
            return
        end
        local previous = self.categoryFilter or "all"
        local rawByValue = {}
        local categorySource = view.pageCategories or {}
        for _, row in ipairs(categorySource or {}) do
            local value = normalizedCategory(type(row) == "table" and row.category or row)
            if rawByValue[value] == nil then
                local raw = type(row) == "table" and tostring(row.category or "") or tostring(row or "")
                if string.gsub(raw, "%s", "") == "" then
                    raw = "other"
                end
                rawByValue[value] = raw
            end
        end
        for _, row in ipairs(view.unavailableRows or {}) do
            local value = normalizedCategory(row and row.category)
            if rawByValue[value] == nil then
                rawByValue[value] = tostring(row and row.category or "other")
            end
        end
        local values = {}
        for value, _ in pairs(rawByValue) do
            table.insert(values, value)
        end
        table.sort(values)
        self.categoryCombo:clear()
        self.categoryCombo:addOptionWithData(label("CategoryAll"), "all")
        local previousExists = previous == "all"
        for _, value in ipairs(values) do
            self.categoryCombo:addOptionWithData(categoryLabel(rawByValue[value]), value)
            if value == previous then
                previousExists = true
            end
        end
        self.categoryFilter = previousExists and previous or "all"
        self.categoryCombo:selectData(self.categoryFilter)
        self.categoryOptionsGeneration = view.generation
        self.categoryOptionsRowsVersion = view.rowsVersion
        self.categoryOptionsMutationVersion = view.mutationVersion
    end

    function root:findManagedListIndex(identity)
        local expected = tostring(identity or "")
        for index, item in ipairs(self.list.items or {}) do
            if rowIdentity(item and item.item) == expected then
                return index
            end
        end
        return nil
    end

    function root:managedRowMatches(row)
        if row == nil then
            return false, true
        end
        if type(self.store.MatchManagedCatalogRow) == "function" then
            local ok, matches = pcall(self.store.MatchManagedCatalogRow, row, self.query, self.channelFilter, self.categoryFilter, self.recycleFilter)
            if not ok then
                return false, false
            end
            return matches == true, true
        end
        if tostring(self.query or "") ~= "" then
            return false, true
        end
        local channel = tostring(self.channelFilter or "all")
        if channel ~= "all" and tostring(row.marketChannel or "none") ~= channel then
            return false, true
        end
        if self.categoryFilter ~= "all" and normalizedCategory(row.category) ~= self.categoryFilter then
            return false, true
        end
        if self.recycleFilter == "enabled" and row.recycleEnabled ~= true then
            return false, true
        end
        if self.recycleFilter == "disabled" and row.recycleEnabled == true then
            return false, true
        end
        return true, true
    end

    function root:managedRowRank(row, view)
        if row == nil then
            return nil, true
        end
        if type(self.store.ManagedCatalogRowRank) == "function" then
            local ok, rank = pcall(self.store.ManagedCatalogRowRank, row)
            if not ok then
                return nil, false
            end
            return tonumber(rank), true
        end
        local identity = rowIdentity(row)
        local rank = 0
        for _, candidate in ipairs(view.readyRows or {}) do
            rank = rank + 1
            if rowIdentity(candidate) == identity then
                return rank, true
            end
        end
        for _, candidate in ipairs(view.unavailableRows or {}) do
            rank = rank + 1
            if rowIdentity(candidate) == identity then
                return rank, true
            end
        end
        return nil, true
    end

    function root:managedInsertIndex(row, view, ignoredIdentity)
        if isExtraLifeServiceRow(row) then
            return 1, true
        end
        local targetRank, targetRankOk = self:managedRowRank(row, view)
        if not targetRankOk then
            return nil, false
        end
        local insertIndex = 1
        if targetRank == nil then
            for _, item in ipairs(self.list.items or {}) do
                if rowIdentity(item and item.item) ~= ignoredIdentity then
                    insertIndex = insertIndex + 1
                end
            end
            return insertIndex, true
        end
        for _, item in ipairs(self.list.items or {}) do
            if rowIdentity(item and item.item) ~= ignoredIdentity then
                if isExtraLifeServiceRow(item and item.item) then
                    insertIndex = insertIndex + 1
                else
                    local rank, rankOk = self:managedRowRank(item and item.item, view)
                    if not rankOk then
                        return nil, false
                    end
                    if rank ~= nil and rank > targetRank then
                        return insertIndex, true
                    end
                    insertIndex = insertIndex + 1
                end
            end
        end
        return insertIndex, true
    end

    function root:reindexManagedList()
        for index, item in ipairs(self.list.items or {}) do
            item.index = index
            item.itemindex = index
        end
    end

    function root:updatePagerState()
        local page = tonumber(self.listPage) or 1
        local totalPages = tonumber(self.listTotalPages) or 1
        if page < 1 then
            page = 1
        end
        if totalPages < 1 then
            totalPages = 1
        end
        if self.pagePrevButton ~= nil then
            self.pagePrevButton:setEnable(page > 1)
        end
        if self.pageNextButton ~= nil then
            self.pageNextButton:setEnable(page < totalPages)
        end
    end

    function root:sliceFilteredPage()
        if self.serverPageReady == true then return self.filteredRows or {} end
        local rows = self.filteredRows or {}
        local total = #rows
        self.listVisibleCount = total
        local pageSize = LIST_PAGE_SIZE
        local totalPages = 1
        if total > 0 then
            totalPages = math.floor((total + pageSize - 1) / pageSize)
            if totalPages < 1 then
                totalPages = 1
            end
        end
        local page = tonumber(self.listPage) or 1
        page = math.floor(page)
        if page < 1 then
            page = 1
        end
        if page > totalPages then
            page = totalPages
        end
        self.listPage = page
        self.listTotalPages = totalPages
        local startIndex = (page - 1) * pageSize + 1
        local lastIndex = startIndex + pageSize - 1
        if lastIndex > total then
            lastIndex = total
        end
        local slice = {}
        if startIndex <= lastIndex then
            for index = startIndex, lastIndex do
                table.insert(slice, rows[index])
            end
        end
        return slice
    end

    function root:beginPageCommit(preserveScroll)
        if self.active ~= true then
            return
        end
        self:clearSelection()
        local previousScroll = 0
        if preserveScroll == true then
            previousScroll = math.min(0, tonumber(self.list:getYScroll()) or 0)
        end
        local pageRows = self:sliceFilteredPage()
        self.commitQueue = {
            page = self,
            generation = self.displayedGeneration,
            rowsVersion = self.displayedRowsVersion,
            mutationVersion = self.displayedMutationVersion,
            queryKey = self.activeQueryKey,
            nextIndex = 1,
            rows = pageRows,
            previousScroll = previousScroll,
        }
        self.list:clear()
        if self.list.setScrollHeight ~= nil then
            self.list:setScrollHeight(0)
        end
        self.list.selected = 0
        self.list.smoothScrollTargetY = nil
        self.list.smoothScrollY = nil
        self.list:setYScroll(previousScroll)
        self:updatePagerState()
        self:updateEditorLabels()
    end

    function root:goToListPage(page)
        local totalPages = tonumber(self.listTotalPages) or 1
        if totalPages < 1 then
            totalPages = 1
        end
        page = tonumber(page) or 1
        page = math.floor(page)
        if page < 1 then
            page = 1
        end
        if page > totalPages then
            page = totalPages
        end
        if page == self.listPage then
            self:updatePagerState()
            return
        end
        self.listPage = page
        self:cancelCommitQueue()
        if self.serverPageReady == true then self:requestCatalogPage(false) else self:beginPageCommit(false) end
    end

    function root:requestCatalogPage(resetPage)
        if resetPage == true then self.listPage = 1 end
        local recycle = tostring(self.recycleFilter or "all")
        if recycle == "enabled" then recycle = "on" end
        if recycle == "disabled" then recycle = "off" end
        return self.actions.Send("RequestManagedCatalogPage", {
            page = math.max(1, math.floor(tonumber(self.listPage) or 1)), pageSize = LIST_PAGE_SIZE,
            query = tostring(self.query or ""), channel = tostring(self.channelFilter or "all"),
            category = tostring(self.categoryFilter or "all"), recycle = recycle,
            localizedFullTypes = self.store.LocalizedManagedCatalogSearchFullTypes(self.query),
        })
    end

    function root:applyManagedCatalogItem(view)
        view = view or self.store.ManagedCatalogView()
        local mutationVersion = tonumber(view.mutationVersion) or 0
        local displayedVersion = tonumber(self.displayedMutationVersion)
        if displayedVersion ~= nil and mutationVersion == displayedVersion then
            return true
        end
        self:cancelCommitQueue()
        self:startCommitQueue(true)
        return true
    end

    function root:startCommitQueue(preserveScroll, resetPage)
        if self.active ~= true then
            return
        end
        if resetPage == true then
            self.listPage = 1
        end
        local view = self.store.ManagedCatalogView()
        self:refreshCategoryOptions(view)
        if view.pageReady == true then
            self.serverPageReady = true
            self.filteredRows = view.pageRows or {}
            self.listVisibleCount = math.max(0, tonumber(view.pageTotal) or 0)
            self.listCatalogCount = self.listVisibleCount
            self.listViewerTotal = self.listVisibleCount
            self.listPage = math.max(1, tonumber(view.page) or 1)
            self.listTotalPages = math.max(1, tonumber(view.totalPages) or 1)
            self.activeQueryKey = tostring(view.pageQuery or "")
            self.displayedGeneration = view.generation
            self.displayedRowsVersion = view.rowsVersion
            self.displayedMutationVersion = tonumber(view.mutationVersion) or 0
            self.requiresFullRebuild = false
            self:beginPageCommit(preserveScroll)
            return
        end
        self.serverPageReady = false
        local result = self.store.QueryManagedCatalog(self.query, self.channelFilter)
        local rows = {}
        local serviceRow = nil
        for _, row in ipairs(result.rows or {}) do
            local matches = self.store.MatchManagedCatalogRow(row, self.query, self.channelFilter, self.categoryFilter, self.recycleFilter)
            if matches == true then
                if isExtraLifeServiceRow(row) then
                    serviceRow = row
                else
                    table.insert(rows, row)
                end
            end
        end
        if serviceRow ~= nil then
            table.insert(rows, 1, serviceRow)
        end
        self.filteredRows = rows
        self.listVisibleCount = #rows
        self.listCatalogCount = #(view.readyRows or {}) + #(view.unavailableRows or {})
        self.listViewerTotal = tonumber(view.viewerTotal) or 0
        self.activeQueryKey = tostring(result.queryKey or "")
            .. "|category=" .. tostring(self.categoryFilter)
            .. "|recycle=" .. tostring(self.recycleFilter)
        self.displayedGeneration = result.generation
        self.displayedRowsVersion = result.rowsVersion
        self.displayedMutationVersion = tonumber(view.mutationVersion) or 0
        self.requiresFullRebuild = false
        self:beginPageCommit(preserveScroll)
    end

    function root:commitRowsForFrame(limit)
        local queue = self.commitQueue
        local view = self.store.ManagedCatalogView()
        if queue == nil or queue.page ~= self or self.active ~= true or queue.generation ~= view.generation or queue.rowsVersion ~= view.rowsVersion or queue.mutationVersion ~= (tonumber(view.mutationVersion) or 0) or queue.queryKey ~= self.activeQueryKey then
            local mutationChanged = queue ~= nil and queue.mutationVersion ~= (tonumber(view.mutationVersion) or 0)
            self:cancelCommitQueue()
            if mutationChanged == true then
                self:startCommitQueue(true)
            end
            return
        end
        local count = math.max(1, tonumber(limit) or LIST_PAGE_SIZE)
        local last = math.min(#queue.rows, queue.nextIndex + count - 1)
        for index = queue.nextIndex, last do
            local row = queue.rows[index]
            self.list:addItem(rowName(row), row)
        end
        queue.nextIndex = last + 1
        if queue.nextIndex > #queue.rows then
            local previousScroll = math.min(0, tonumber(queue.previousScroll) or 0)
            if previousScroll < 0 then
                local contentHeight = 0
                for _, item in ipairs(self.list.items or {}) do
                    contentHeight = contentHeight + (tonumber(item and item.height) or tonumber(self.list.itemheight) or 0)
                end
                local minimumScroll = math.min(0, self.list.height - contentHeight)
                self.list:setYScroll(math.max(minimumScroll, previousScroll))
            end
            self:cancelCommitQueue()
        end
    end

    function root:refresh(domains)
        domains = domains or {}
        if domains.managedCatalogTransfer then
            self:handleTransferState()
        end
        if domains.managedCatalogItem then
            self:resetTransferSession()
            self:clearSelection()
            if self.active == true then
                local ok = pcall(function()
                    self:applyManagedCatalogItem(self.store.ManagedCatalogView())
                end)
                if not ok then
                    self.requiresFullRebuild = true
                end
            else
                self.requiresFullRebuild = true
            end
            return
        end
        if domains.managedCatalogResult then
            local view = self.store.ManagedCatalogView()
            local lastResult = type(view.lastResult) == "table" and view.lastResult or {}
            if lastResult.ok == true then
                self:resetTransferSession()
                self:clearSelection()
                if view.generation ~= self.displayedGeneration or view.rowsVersion ~= self.displayedRowsVersion then
                    self:cancelCommitQueue()
                    self:startCommitQueue(true)
                else
                    self:updateEditorLabels()
                end
            else
                self:updateEditorLabels()
            end
            return
        end
        if domains.managedCatalogScan then
            self.scanView = self.store.ManagedCatalogView()
            self:updateScanStatus()
            if self.scanView.generation == self.displayedGeneration and self.scanView.rowsVersion == self.displayedRowsVersion then
                return
            end
        end
        if domains.managedCatalog or domains.managedCatalogScan or domains.full or domains.list then
            if domains.managedCatalog then
                self:resetTransferSession()
                self:clearSelection()
            end
            local view = self.store.ManagedCatalogView()
            if view.generation ~= self.displayedGeneration or view.rowsVersion ~= self.displayedRowsVersion then
                self:cancelCommitQueue()
                self:startCommitQueue(true)
            end
        end
    end

    local originalPrerender = root.prerender
    function root:prerender()
        if originalPrerender then
            originalPrerender(self)
        end
        if self.requestPending == true and self.pendingStartedAt ~= nil and nowMilliseconds() - self.pendingStartedAt >= REQUEST_TIMEOUT_MS then
            self.quarantinedIdentity = self.pendingIdentity
            self.editorErrorKey = "CatalogAdmin_RequestTimeout"
            self:setRequestPending(false, nil)
        end
        -- 批量分片超时：终止本次批量并提示，收尾清理与正常完成一致
        if self.batchPending == true and self.batchStartedAt ~= nil and nowMilliseconds() - self.batchStartedAt >= REQUEST_TIMEOUT_MS then
            self.batchStatusText = label("RequestTimeout")
            if YeseMarket.ShowRadioNotice then
                YeseMarket.ShowRadioNotice(context.player, self.batchStatusText)
            end
            self:batchResetControls()
            self:updateBatchBar()
        end
        local query = lower(self.searchEntry:getText())
        if query ~= self.query then
            self.query = query
            self:cancelCommitQueue()
            self.searchDirty = true
            self.searchDirtyAt = nowMilliseconds()
        end
        if self.searchDirty == true and nowMilliseconds() - self.searchDirtyAt >= 250 then
            self.searchDirty = false
            self:requestCatalogPage(true)
        end
        self:commitRowsForFrame(LIST_PAGE_SIZE)
        self:handleTransferState()
    end

    local originalRender = root.render
    function root:render()
        if originalRender then
            originalRender(self)
        end
        local theme = context.theme
        local colors = context.theme.Colors
        theme.DrawPageHeading(self,label("Title"))
        theme.DrawPageNote(self,label("SearchHint"))
        if self.batchBarVisible == true and self.batchBarRect ~= nil then
            theme.DrawRoundedSurface(self, 0, self.batchBarRect.y, self.batchBarRect.w, self.batchBarRect.h, {
                fill = colors.Panel,
                alpha = 0.72,
                border = colors.BorderSoft,
                borderAlpha = 0.62,
                radius = 6,
            })
            local countText = label("BatchSelected", tostring(BatchSelect.Count(self.batchSelection)))
            self:drawText(countText, 8, context.theme.CenterTextY(self.batchBarRect.y, Metrics.FormControlHeight, UIFont.Small), colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
            if self.batchStatusRect ~= nil and tostring(self.batchStatusText or "") ~= "" then
                local fitted = context.primitives.FitText(self.batchStatusText, UIFont.Small, math.max(0, self.batchStatusRect.w))
                self:drawText(fitted, self.batchStatusRect.x, self.batchStatusRect.y,
                    colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
        if self.listHeaderY ~= nil and self.listWidth ~= nil then
            theme.DrawRoundedSurface(self, 0, self.listHeaderY, self.listWidth, self.listHeaderHeight or Metrics.TableHeaderHeight, {
                fill = colors.PanelRaised,
                alpha = 0.92,
                border = colors.Border,
                radius = 6,
            })
            local tableLayout = self.listTableLayout
            local columns = tableLayout and tableLayout.byKey or {}
            local itemCell = columns.item
            local channelCell = columns.channel
            local priceCell = columns.price
            local stockCell = columns.stock
            local recyclePriceCell = columns.recyclePrice
            local alwaysAvailableCell = columns.alwaysAvailable
            if itemCell ~= nil and channelCell ~= nil and priceCell ~= nil and stockCell ~= nil
                    and recyclePriceCell ~= nil and alwaysAvailableCell ~= nil then
                local headerOriginX = self.list:getX()
                local headerTextY = context.primitives.TableContentY(self.listHeaderY, self.listHeaderHeight or Metrics.TableHeaderHeight, fontHeight(TABLE_FONT))
                local itemHeaderX = itemCell.contentLeft + TABLE_ICON_SIZE + TABLE_ICON_GAP
                local itemHeader = context.primitives.FitText(label("ListItem"), TABLE_FONT, math.max(0, itemCell.contentRight - itemHeaderX))
                self:drawText(itemHeader, headerOriginX + itemHeaderX, headerTextY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, TABLE_FONT)
                local channelHeader = context.primitives.FitText(label("Channel"), TABLE_FONT, channelCell.contentRight - channelCell.contentLeft)
                local channelHeaderX = context.primitives.TableContentX(channelCell, measureText(channelHeader, TABLE_FONT), "center")
                self:drawText(channelHeader, headerOriginX + channelHeaderX, headerTextY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, TABLE_FONT)
                local priceHeader = context.primitives.FitText(label("ListPrice"), TABLE_FONT, priceCell.contentRight - priceCell.contentLeft)
                local priceHeaderX = context.primitives.TableContentX(priceCell, measureText(priceHeader, TABLE_FONT), "center")
                self:drawText(priceHeader, headerOriginX + priceHeaderX, headerTextY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, TABLE_FONT)
                local stockHeader = context.primitives.FitText(label("ListStock"), TABLE_FONT, stockCell.contentRight - stockCell.contentLeft)
                local stockHeaderX = context.primitives.TableContentX(stockCell, measureText(stockHeader, TABLE_FONT), "center")
                self:drawText(stockHeader, headerOriginX + stockHeaderX, headerTextY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, TABLE_FONT)
                local recycleHeader = context.primitives.FitText(label("ListRecyclePrice"), TABLE_FONT, recyclePriceCell.contentRight - recyclePriceCell.contentLeft)
                local recycleHeaderX = context.primitives.TableContentX(recyclePriceCell, measureText(recycleHeader, TABLE_FONT), "center")
                self:drawText(recycleHeader, headerOriginX + recycleHeaderX, headerTextY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, TABLE_FONT)
                local alwaysHeader = context.primitives.FitText(label("ListAlwaysAvailable"), TABLE_FONT,
                    alwaysAvailableCell.contentRight - alwaysAvailableCell.contentLeft)
                local alwaysHeaderX = context.primitives.TableContentX(alwaysAvailableCell,
                    measureText(alwaysHeader, TABLE_FONT), "center")
                self:drawText(alwaysHeader, headerOriginX + alwaysHeaderX, headerTextY,
                    colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, TABLE_FONT)
            end
        end
        if self.selected and (self.selected.scriptAvailable == false or self.selected.unavailable == true) then
            self:drawText(rowName(self.selected), self.editorX + 12,
                self.editorY + Metrics.TableHeaderHeight + 8,
                colors.Danger.r, colors.Danger.g, colors.Danger.b, 1, UIFont.Small)
        end
        if #self.list.items == 0 then
            local emptyY = context.primitives.TableContentY(self.listY, Metrics.RowHeight, Metrics.SmallFontHeight)
            self:drawText(label("Empty"), 16, emptyY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
        if self.listPagerY ~= nil and self.pagePrevButton ~= nil then
            local page = tonumber(self.listPage) or 1
            local totalPages = tonumber(self.listTotalPages) or 1
            if page < 1 then
                page = 1
            end
            if totalPages < 1 then
                totalPages = 1
            end
            local status = label("PageStatus", page, totalPages, tonumber(self.listVisibleCount) or 0)
            local statusText = context.primitives.FitText(status, UIFont.Small, math.max(0, self.listPagerTextW or 0))
            local statusY = context.theme.CenterTextY(self.listPagerY, self.listPagerH or Metrics.FormControlHeight, UIFont.Small)
            local statusWidth = measureText(statusText, UIFont.Small)
            local statusX = (self.listPagerTextX or 0) + math.max(0, math.floor(((self.listPagerTextW or 0) - statusWidth) / 2))
            self:drawText(statusText, statusX, statusY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end
    end

    function root:activate(params)
        self.active = true
        self:clearSelection()
        self:setVisible(true)
        self.store.BeginManagedCatalogTransferSession()
        local transferState = self.store.ManagedCatalogTransferState()
        self.transferVersion = tonumber(transferState.version) or 0
        self:updateTransferControls()
        self:installManagedCatalogResponseObserver()
        self.scanView = self.store.ManagedCatalogView()
        self:updateScanStatus()
        local mutationVersion = tonumber(self.scanView.mutationVersion) or 0
        if self.requiresFullRebuild == true or self.displayedGeneration == nil or self.displayedRowsVersion == nil or self.displayedMutationVersion == nil or self.scanView.generation ~= self.displayedGeneration or self.scanView.rowsVersion ~= self.displayedRowsVersion or mutationVersion ~= tonumber(self.displayedMutationVersion) then
            self:cancelCommitQueue()
            self:startCommitQueue()
        end
        self:updateBatchBar()
        self:requestCatalogPage(true)
    end

    function root:deactivate()
        self:clearSelection()
        self:closeImportConfirmation()
        self.store.EndManagedCatalogTransferSession()
        self.active = false
        self:removeManagedCatalogResponseObserver()
        self.pendingRemoveIdentity = nil
        self.requestPending = false
        self.pendingCommand = nil
        self.pendingIdentity = nil
        self.pendingStartedAt = nil
        self.batchPending = false
        self.batchCommand = nil
        self.batchChunks = nil
        self.batchStartedAt = nil
        self.batchRemoveArmed = false
        self:cancelCommitQueue()
        self:setVisible(false)
    end

    function root:relayoutEditorFields()
        local innerWidth = math.max(0, self.editorViewport:getWidth())
        local contentWidth = math.max(0, innerWidth - 12)
        local service = isMewOnlyRow(self.selected)
        local labelHeight = Metrics.SmallFontHeight
        local controlHeight = Metrics.FormControlHeight
        local fieldGap = 8
        local y = 0
        local nameY = y; y = y + controlHeight + fieldGap
        local channelY = y; y = y + controlHeight + fieldGap
        local baseLabelY = y; y = y + labelHeight + 4
        local baseEntryY = y; y = y + controlHeight + 2
        local baseErrorY = y; y = y + labelHeight + fieldGap
        local dailyLabelY = y; y = y + labelHeight + 4
        local dailyEntryY = y; y = y + controlHeight + 2
        local dailyErrorY = y; y = y + labelHeight + fieldGap
        local recycleLabelY = y; y = y + labelHeight + 4
        local recycleEntryY = y; y = y + controlHeight + 2
        local recycleErrorY = y; y = y + labelHeight + fieldGap
        local recycleToggleY = y; y = y + controlHeight + fieldGap
        local alwaysToggleY = y; y = y + controlHeight + fieldGap
        local entityStatusY = y
        local serviceStatusY = baseErrorY + labelHeight + fieldGap
        local contentHeight = (service and serviceStatusY or entityStatusY) + labelHeight + 8
        self.editorViewport:setScrollHeight(contentHeight)
        local overflow = math.max(0, contentHeight - self.editorViewport:getHeight())
        self.editorViewport:setYScroll(math.max(-overflow, math.min(0, self.editorViewport:getYScroll())))
        setBounds(self.nameCard, 0, nameY, contentWidth, controlHeight, innerWidth, contentHeight)
        setBounds(self.channelCombo, 0, channelY, contentWidth, controlHeight, innerWidth, contentHeight)
        setBounds(self.basePriceLabel, 0, baseLabelY, contentWidth, labelHeight, innerWidth, contentHeight)
        setBounds(self.basePriceEntry, 0, baseEntryY, contentWidth, controlHeight, innerWidth, contentHeight)
        setBounds(self.basePriceErrorLabel, 0, baseErrorY, contentWidth, labelHeight, innerWidth, contentHeight)
        setBounds(self.dailyStockLabel, 0, dailyLabelY, contentWidth, labelHeight, innerWidth, contentHeight)
        setBounds(self.dailyStockEntry, 0, dailyEntryY, contentWidth, controlHeight, innerWidth, contentHeight)
        setBounds(self.dailyStockErrorLabel, 0, dailyErrorY, contentWidth, labelHeight, innerWidth, contentHeight)
        setBounds(self.rotationGroupsLabel, 0, dailyLabelY, contentWidth, labelHeight, innerWidth, contentHeight)
        setBounds(self.rotationGroupsEntry, 0, dailyEntryY, contentWidth, controlHeight, innerWidth, contentHeight)
        setBounds(self.rotationGroupsErrorLabel, 0, dailyErrorY, contentWidth, labelHeight, innerWidth, contentHeight)
        setBounds(self.recyclePriceLabel, 0, recycleLabelY, contentWidth, labelHeight, innerWidth, contentHeight)
        setBounds(self.recyclePriceEntry, 0, recycleEntryY, contentWidth, controlHeight, innerWidth, contentHeight)
        setBounds(self.recyclePriceErrorLabel, 0, recycleErrorY, contentWidth, labelHeight, innerWidth, contentHeight)
        local recycleToggleWidth = math.min(56, contentWidth)
        setBounds(self.recycleEnabledLabel, 0, recycleToggleY, math.max(0, contentWidth - recycleToggleWidth - 8), labelHeight, innerWidth, contentHeight)
        setBounds(self.recycleToggle, math.max(0, contentWidth - recycleToggleWidth), recycleToggleY, recycleToggleWidth, controlHeight, innerWidth, contentHeight)
        local alwaysToggleWidth = math.min(56, contentWidth)
        setBounds(self.alwaysAvailableLabel, 0, alwaysToggleY, math.max(0, contentWidth - alwaysToggleWidth - 8), labelHeight, innerWidth, contentHeight)
        setBounds(self.alwaysAvailableToggle, math.max(0, contentWidth - alwaysToggleWidth), alwaysToggleY, alwaysToggleWidth, controlHeight, innerWidth, contentHeight)
        local statusY = service and serviceStatusY or entityStatusY
        setBounds(self.editorStatusCard, 0, statusY, contentWidth, labelHeight + 4, innerWidth, contentHeight)
        setBounds(self.editorReasonLabel, 8, 2, math.max(0, contentWidth - 16), labelHeight, contentWidth, labelHeight + 4)
        if self.editorScrollBar ~= nil then
            self.editorScrollBar:refresh()
        end
    end

    function root:relayout(rect)
        rect = rect or { x = 0, y = 0, width = 1, height = 1 }
        self:setX(rect.x or 0)
        self:setY(rect.y or 0)
        self:setWidth(math.max(1, rect.width or 1))
        self:setHeight(math.max(1, rect.height or 1))
        local gap = 12
        local toolbarY = Metrics.PageTitleHeight
        local controlHeight = Metrics.FormControlHeight
        local rowGap = 8
        local stacked = self.width < 542
        local listWidth = self.width
        local toolbarRows = 2
        -- 批量操作条（有勾选时显示）把状态行与列表整体下移
        local batchBarHeight = self.batchBarVisible == true and (controlHeight * 2 + rowGap * 2) or 0
        local listHeaderY = toolbarY + toolbarRows * controlHeight + (toolbarRows - 1) * rowGap + 6 + batchBarHeight
        local listHeaderHeight = Metrics.TableHeaderHeight
        local listY = listHeaderY + listHeaderHeight + 4
        local pagerH = controlHeight
        local pagerGap = 8
        local listHeight = math.max(0, self.height - listY - pagerGap - pagerH)
        local editorX = 0
        local editorY = toolbarY
        local editorWidth = self.width
        local editorHeight = math.max(0, self.height - editorY)
        if stacked then
            local availableHeight = math.max(0, self.height - listY - pagerGap - pagerH - gap)
            listHeight = math.min(220, math.max(0, math.floor(availableHeight * 0.30)))
            editorX = 0
            editorY = listY + listHeight + pagerGap + pagerH + gap
            editorWidth = self.width
            editorHeight = math.max(0, self.height - editorY)
        else
            editorWidth = math.floor(self.width * 0.31)
            listWidth = math.max(0, self.width - editorWidth - gap)
            listHeight = math.max(0, self.height - listY - pagerGap - pagerH)
            editorX = listWidth + gap
            editorY = toolbarY
            editorHeight = math.max(0, self.height - editorY)
        end
        self.editorX = editorX
        self.editorY = editorY
        self.listY = listY
        self.listWidth = listWidth
        self.listStatusY = nil
        self.listHeaderY = listHeaderY
        self.listHeaderHeight = listHeaderHeight
        self.listTableLayout = resolveTableColumns(context, listWidth)

        local toolbarGap = math.min(8, math.max(2, math.floor(listWidth * 0.012)))
        local searchWidth = math.min(240, math.max(0, math.floor(listWidth * 0.40)))
        local actionWidth = math.max(0, math.floor((listWidth - searchWidth - toolbarGap * 3) / 3))
        local refreshX = searchWidth + toolbarGap
        local exportX = refreshX + actionWidth + toolbarGap
        local importX = exportX + actionWidth + toolbarGap
        setBounds(self.searchEntry, 0, toolbarY, searchWidth, controlHeight, self.width, self.height)
        setBounds(self.refreshButton, refreshX, toolbarY, actionWidth, controlHeight, self.width, self.height)
        setBounds(self.exportButton, exportX, toolbarY, actionWidth, controlHeight, self.width, self.height)
        setBounds(self.importButton, importX, toolbarY, math.max(0, listWidth - importX), controlHeight, self.width, self.height)

        local comboWidth = math.max(0, math.floor((listWidth - toolbarGap * 2) / 3))
        local categoryX = comboWidth + toolbarGap
        local recycleX = categoryX + comboWidth + toolbarGap
        local filterY = toolbarY + controlHeight + rowGap
        setBounds(self.filterCombo, 0, filterY, comboWidth, controlHeight, self.width, self.height)
        setBounds(self.categoryCombo, categoryX, filterY, comboWidth, controlHeight, self.width, self.height)
        setBounds(self.recycleFilterCombo, recycleX, filterY, math.max(0, listWidth - recycleX), controlHeight, self.width, self.height)

        -- 批量操作条：第一行 已选N/全选/清除/状态/应用/批量删除，第二行批量字段
        local batchBarTop = filterY + controlHeight + rowGap
        self.batchBarRect = { y = batchBarTop, w = listWidth, h = math.max(0, batchBarHeight - 8) }
        self.batchStatusRect = nil
        if self.batchBarVisible == true and self.batchSelectAllButton ~= nil then
            local selectAllWidth = 118
            local clearWidth = 96
            local applyWidth = 90
            local removeWidth = 132
            local countTextWidth = 68
            local selectAllX = countTextWidth + 8
            local clearX = selectAllX + selectAllWidth + 8
            local removeX = math.max(0, listWidth - removeWidth)
            local applyX = math.max(clearX + clearWidth + 8, removeX - 8 - applyWidth)
            setBounds(self.batchSelectAllButton, selectAllX, batchBarTop, selectAllWidth, controlHeight, self.width, self.height)
            setBounds(self.batchClearButton, clearX, batchBarTop, clearWidth, controlHeight, self.width, self.height)
            setBounds(self.batchApplyButton, applyX, batchBarTop, applyWidth, controlHeight, self.width, self.height)
            setBounds(self.batchRemoveButton, removeX, batchBarTop, removeWidth, controlHeight, self.width, self.height)
            self.batchStatusRect = {
                x = clearX + clearWidth + 12,
                y = context.theme.CenterTextY(batchBarTop, controlHeight, UIFont.Small),
                w = math.max(0, applyX - (clearX + clearWidth + 12) - 8),
            }
            local fieldY = batchBarTop + controlHeight + rowGap
            local fieldGap = 6
            local fieldWidth = math.max(1, math.floor((listWidth - fieldGap * 5) / 6))
            setBounds(self.batchChannelCombo, 0, fieldY, fieldWidth, controlHeight, self.width, self.height)
            setBounds(self.batchBasePriceEntry, fieldWidth + fieldGap, fieldY, fieldWidth, controlHeight, self.width, self.height)
            setBounds(self.batchDailyStockEntry, (fieldWidth + fieldGap) * 2, fieldY, fieldWidth, controlHeight, self.width, self.height)
            setBounds(self.batchRecycleCombo, (fieldWidth + fieldGap) * 3, fieldY, fieldWidth, controlHeight, self.width, self.height)
            setBounds(self.batchRecyclePriceEntry, (fieldWidth + fieldGap) * 4, fieldY, fieldWidth, controlHeight, self.width, self.height)
            setBounds(self.batchAlwaysCombo, (fieldWidth + fieldGap) * 5, fieldY, math.max(1, listWidth - (fieldWidth + fieldGap) * 5), controlHeight, self.width, self.height)
        end
        setBounds(self.list, 0, listY, listWidth, listHeight, self.width, self.height)
        local pagerY = listY + listHeight + pagerGap
        self.listPagerY = pagerY
        self.listPagerH = pagerH
        local pagerButtonW = math.min(110, math.max(72, math.floor(listWidth * 0.18)))
        if self.pagePrevButton ~= nil then
            setBounds(self.pagePrevButton, 0, pagerY, pagerButtonW, pagerH, self.width, self.height)
        end
        if self.pageNextButton ~= nil then
            setBounds(self.pageNextButton, math.max(0, listWidth - pagerButtonW), pagerY, pagerButtonW, pagerH, self.width, self.height)
        end
        self.listPagerTextX = pagerButtonW + 8
        self.listPagerTextW = math.max(0, listWidth - pagerButtonW * 2 - 16)
        self:updatePagerState()
        setBounds(self.editorCard, editorX, editorY, editorWidth, editorHeight, self.width, self.height)

        local innerX = editorX + 12
        local innerWidth = math.max(0, editorWidth - 24)
        local removeY = editorY + math.max(0, editorHeight - Metrics.ControlHeight)
        local saveY = math.max(editorY, removeY - Metrics.ControlHeight - 8)
        local viewportY = editorY + Metrics.TableHeaderHeight + 8
        local viewportHeight = math.max(0, saveY - viewportY - 8)
        setBounds(self.editorViewport, innerX, viewportY, innerWidth, viewportHeight, self.width, self.height)
        self:relayoutEditorFields()
        setBounds(self.saveButton, innerX, saveY, innerWidth, Metrics.ControlHeight, self.width, self.height)
        setBounds(self.removeButton, innerX, removeY, innerWidth, Metrics.ControlHeight, self.width, self.height)
        if self.editorScrollBar ~= nil then
            self.editorScrollBar:refresh()
        end
    end

    function root:destroy()
        self:deactivate()
        if self.editorScrollBar ~= nil then
            self.editorScrollBar.scrolling = false
            self.editorScrollBar:setCapture(false)
        end
        self.selected = nil
        self:clearChildren()
    end

    root.filterCombo:selectData(root.channelFilter)
    root.categoryCombo:selectData(root.categoryFilter)
    root.recycleFilterCombo:selectData(root.recycleFilter)
    root:updateEditorLabels()
    return root
end

Registry.Register("marketManage", createPage)

return createPage
