require "ISUI/ISPanel"
require "MewrenTrading/settings"
require "MewrenTrading/client_api"
require "MewrenTrading/ui/page_registry"

YeseMarket = YeseMarket or {}

local Page = {}

local function integer(value, fallback)
    return math.max(0, math.floor(tonumber(value) or tonumber(fallback) or 0))
end

local function positiveInteger(value, fallback, maximum)
    local number = math.max(1, math.floor(tonumber(value) or tonumber(fallback) or 1))
    if maximum ~= nil then
        number = math.min(number, math.max(1, math.floor(tonumber(maximum) or 1)))
    end
    return number
end

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function nowTimestamp()
    if getTimestamp ~= nil then
        local ok, value = pcall(function() return getTimestamp() end)
        value = tonumber(ok and value or nil)
        if value ~= nil and value > 0 then return math.floor(value) end
    end
    if os ~= nil and os.time ~= nil then
        local ok, value = pcall(function() return os.time() end)
        value = tonumber(ok and value or nil)
        if value ~= nil and value > 0 then return math.floor(value) end
    end
    return 0
end

local function scriptItem(fullType)
    if YeseMarket.GetScriptItem ~= nil then
        return YeseMarket.GetScriptItem(tostring(fullType or ""))
    end
    local manager = getScriptManager and getScriptManager() or nil
    if manager == nil then return nil end
    local ok, item = pcall(function() return manager:getItem(tostring(fullType or "")) end)
    return ok and item or nil
end

local function displayName(fullType, fallback)
    if YeseMarket.ItemDisplayName ~= nil then
        return tostring(YeseMarket.ItemDisplayName(fullType, fallback or fullType) or fallback or fullType or "")
    end
    local definition = scriptItem(fullType)
    if definition ~= nil and definition.getDisplayName ~= nil then
        local ok, name = pcall(function() return definition:getDisplayName() end)
        if ok and name ~= nil and tostring(name) ~= "" then return tostring(name) end
    end
    return tostring(fallback or fullType or "")
end

local function inventoryItemName(item)
    if item ~= nil and item.getDisplayName ~= nil then
        local ok, name = pcall(function() return item:getDisplayName() end)
        if ok and name ~= nil and tostring(name) ~= "" then return tostring(name) end
    end
    local fullType = item ~= nil and item.getFullType ~= nil and item:getFullType() or ""
    return displayName(fullType, fullType)
end

local function measureText(font, value)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return 0 end
    return manager:MeasureStringX(font, tostring(value or ""))
end

local AUCTION_COLUMN_SPECS = {
    { key = "item", weight = 26, minWidth = 130 },
    { key = "amount", weight = 8, minWidth = 40 },
    { key = "startPrice", weight = 12, minWidth = 60 },
    { key = "currentBid", weight = 12, minWidth = 60 },
    { key = "bidder", weight = 16, minWidth = 80 },
    { key = "remaining", weight = 16, minWidth = 96 },
}

local CANDIDATE_COLUMN_SPECS = {
    { key = "item", weight = 76, minWidth = 152 },
    { key = "amount", weight = 24, minWidth = 48 },
}

local LOT_ITEM_COLUMN_SPECS = {
    { key = "item", weight = 76, minWidth = 152 },
    { key = "amount", weight = 24, minWidth = 48 },
}

local function clearList(list)
    if list == nil then return end
    list:clear()
    list.selected = 0
    list.smoothScrollTargetY = nil
    list.smoothScrollY = nil
    list:setYScroll(0)
end

local function initialiseChild(root, child)
    child:initialise()
    child:instantiate()
    root:addChild(child)
    return child
end

local function drawItemIcon(list, fullType, x, y, size)
    local definition = scriptItem(fullType)
    if definition == nil then return end
    pcall(function() list:drawScriptItemIcon(definition, x, y, 1, size, size) end)
end

local function formatRemaining(seconds, text)
    seconds = tonumber(seconds) or 0
    if seconds <= 0 then return text("AuctionTimeExpired") end
    local minutes = math.max(1, math.ceil(seconds / 60))
    return string.format(text("AuctionTimeMinutes"), minutes)
end

local function auctionState()
    return type(YeseMarket.ClientAuctions) == "table" and YeseMarket.ClientAuctions or {}
end

local function clientServerNow()
    local state = auctionState()
    local offset = tonumber(state.serverTimeOffset)
    if offset ~= nil then return nowTimestamp() + offset end
    return integer(state.serverNow, nowTimestamp())
end

local function inventoryStamp(player)
    local inventory = player and player.getInventory and player:getInventory() or nil
    local items = inventory and inventory.getItems and inventory:getItems() or nil
    if items == nil then return "0" end
    local size = items:size()
    if size <= 0 then return "0" end
    local first = items:get(0)
    local last = items:get(size - 1)
    local firstId = first ~= nil and first.getID ~= nil and tostring(first:getID() or "") or ""
    local lastId = last ~= nil and last.getID ~= nil and tostring(last:getID() or "") or ""
    return tostring(size) .. ":" .. firstId .. ":" .. lastId
end

local function isAdminPlayer(player)
    if YeseMarket.IsAdmin == nil then return false end
    local ok, value = pcall(function() return YeseMarket.IsAdmin(player) end)
    if ok ~= true then return false end
    return value == true
end

local function canListInventoryItem(player, item)
    if item == nil or item.getFullType == nil then return false end
    local constants = YeseMarket.Config or {}
    local fullType = tostring(item:getFullType() or "")
    if fullType == "" or fullType == tostring(constants.MONEY_TYPE or "") or fullType == tostring(constants.TICKET_TYPE or "") then
        return false
    end
    if YeseMarket.IsInMainInventory ~= nil and YeseMarket.IsInMainInventory(player, item) ~= true then return false end
    if YeseMarket.IsEquippedItem ~= nil and YeseMarket.IsEquippedItem(player, item) == true then return false end
    if YeseMarket.IsFullCondition ~= nil and YeseMarket.IsFullCondition(item) ~= true then return false end
    if YeseMarket.IsRotten ~= nil and YeseMarket.IsRotten(item) == true then return false end
    if YeseMarket.IsNonEmptyItemContainer ~= nil and YeseMarket.IsNonEmptyItemContainer(item) == true then return false end
    return true
end

local function buildSaleCandidates(player)
    local grouped = {}
    local inventory = player and player.getInventory and player:getInventory() or nil
    local items = inventory and inventory.getItems and inventory:getItems() or nil
    if items == nil then return {} end
    for index = 0, items:size() - 1 do
        local item = items:get(index)
        if canListInventoryItem(player, item) then
            local fullType = tostring(item:getFullType() or "")
            local name = inventoryItemName(item)
            local key = fullType .. "|" .. name
            local row = grouped[key]
            if row == nil then
                row = {
                    item = item,
                    itemId = integer(item:getID()),
                    fullType = fullType,
                    name = name,
                    count = 0,
                }
                grouped[key] = row
            end
            row.count = row.count + 1
        end
    end
    local rows = {}
    for _, row in pairs(grouped) do table.insert(rows, row) end
    table.sort(rows, function(a, b) return lower(a.name) < lower(b.name) end)
    return rows
end

local function durationOptions()
    local constants = YeseMarket.Const or {}
    if type(constants.AUCTION_DURATION_OPTIONS) == "table" then
        return constants.AUCTION_DURATION_OPTIONS
    end
    return { 2, 4, 6, 12, 24, 48, 72 }
end

local function maxStartPrice()
    local constants = YeseMarket.Const or {}
    return math.max(1, math.floor(tonumber(constants.AUCTION_MAX_START_PRICE) or 999999))
end

local function maxLotTypes()
    local constants = YeseMarket.Const or {}
    return math.max(1, math.floor(tonumber(constants.AUCTION_MAX_LOT_TYPES) or 16))
end

local function lotKey(row)
    return tostring(row and row.fullType or "") .. "|" .. tostring(row and row.name or "")
end

local function auctionItemsFromRef(ref)
    local items = {}
    if type(ref and ref.items) == "table" and #ref.items > 0 then
        for _, entry in ipairs(ref.items) do
            local fullType = tostring(entry and entry.item or "")
            local amount = integer(entry and entry.amount)
            if fullType ~= "" and amount > 0 then
                table.insert(items, {
                    fullType = fullType,
                    name = displayName(fullType, fullType),
                    amount = amount,
                })
            end
        end
    end
    if #items <= 0 then
        local fullType = tostring(ref and ref.item or "")
        table.insert(items, {
            fullType = fullType,
            name = displayName(fullType, fullType),
            amount = integer(ref and ref.amount),
        })
    end
    return items
end

local function lotTitle(items, text)
    if type(items) ~= "table" or #items <= 0 then
        return ""
    end
    if #items == 1 then
        return tostring(items[1].name or "")
    end
    return string.format(text("AuctionLotNameMore"), tostring(items[1].name or ""), #items - 1)
end

local function lotTotalAmount(items)
    local total = 0
    for _, entry in ipairs(items or {}) do
        total = total + integer(entry and entry.amount)
    end
    return total
end

local function rowFromAuction(ref, text)
    local items = auctionItemsFromRef(ref)
    local fullType = tostring((items[1] and items[1].fullType) or (ref and ref.item) or "")
    return {
        ref = ref,
        id = integer(ref and ref.id),
        fullType = fullType,
        items = items,
        name = lotTitle(items, text),
        amount = lotTotalAmount(items),
        startPrice = integer(ref and ref.startPrice),
        currentBid = integer(ref and ref.currentBid),
        currentBidder = tostring(ref and ref.currentBidder or ""),
        bidCount = integer(ref and ref.bidCount),
        createdBy = tostring(ref and ref.createdBy or ""),
        expiresAt = integer(ref and ref.expiresAt),
        minBid = integer(ref and ref.minBid, 1),
        isHighBidder = ref ~= nil and ref.isHighBidder == true,
        canCancel = ref ~= nil and ref.canCancel == true,
    }
end

function Page.Create(context)
    local root = ISPanel:new(0, 0, 1, 1)
    root.context = context
    root.background = false
    root.border = false
    root.active = false
    root.mode = "detail"
    root.auctionRows = {}
    root.selectedAuctionRow = nil
    root.selectedAuctionId = nil
    root.saleCandidates = {}
    root.selectedCandidate = nil
    root.lotByKey = {}
    root.lotLimitReached = false
    root.saleInventoryStamp = nil
    root.lastSecond = -1
    root.pendingActionKey = nil
    root.pendingActionAt = 0
    root.confirmModal = nil
    local function text(key)
        return context.text(key)
    end

    function root:buildControls()
        if self.controlsBuilt == true then return end
        self.controlsBuilt = true

        local function rowClicked(target, row) target:onAuctionRowClicked(row) end
        local function bidClicked(target) target:onBidClicked() end
        local function cancelClicked(target) target:onCancelClicked() end
        local function candidateClicked(target, row) target:onCandidateSelected(row) end
        local function createClicked(target) target:onCreateClicked() end
        local function entryChanged(target) target:updateDetailState() end
        local function createAmountChanged(target) target:onCreateAmountChanged() end
        local function durationChanged(target) end
        local function setDetailTab(target) target:setPanelMode("detail") end
        local function setCreateTab(target) target:setPanelMode("create") end

        self.detailTabButton = initialiseChild(self, context.primitives.CreateButton(0, 0, 1, 1, text("AuctionTabDetail"), self, setDetailTab, "action"))
        self.createTabButton = initialiseChild(self, context.primitives.CreateButton(0, 0, 1, 1, text("AuctionTabCreate"), self, setCreateTab, "muted"))

        self.auctionList = initialiseChild(self, context.primitives.CreateList(0, 0, 1, 1))
        self.auctionList.itemheight = context.theme.Metrics.RowHeight
        self.auctionList.target = self
        self.auctionList.onmousedown = rowClicked
        self.auctionList.doDrawItem = function(list, y, entry, alt) return self:drawAuctionRow(list, y, entry, alt) end

        self.bidEntry = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "", {}))
        self.bidEntry:setOnlyNumbers(true)
        self.bidEntry.target = self
        self.bidEntry.onTextChangeFunction = entryChanged
        self.bidButton = initialiseChild(self, context.primitives.CreateButton(0, 0, 1, 1, text("AuctionBidButton"), self, bidClicked, "action"))
        self.bidButton:setEnable(false)
        self.cancelButton = initialiseChild(self, context.primitives.CreateButton(0, 0, 1, 1, text("AuctionCancelButton"), self, cancelClicked, "danger"))
        self.cancelButton:setVisible(false)

        self.detailLotList = initialiseChild(self, context.primitives.CreateList(0, 0, 1, 1))
        self.detailLotList.itemheight = context.theme.Metrics.RowHeight
        self.detailLotList.doDrawItem = function(list, y, entry, alt) return self:drawLotItemRow(list, y, entry, alt) end
        self.detailLotList:setVisible(false)

        self.candidateList = initialiseChild(self, context.primitives.CreateList(0, 0, 1, 1))
        self.candidateList.itemheight = context.theme.Metrics.RowHeight
        self.candidateList.target = self
        self.candidateList.onmousedown = candidateClicked
        self.candidateList.doDrawItem = function(list, y, entry, alt) return self:drawCandidateRow(list, y, entry, alt) end

        self.createAmount = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "1", {}))
        self.createAmount:setOnlyNumbers(true)
        self.createAmount.target = self
        self.createAmount.onTextChangeFunction = createAmountChanged
        self.createPrice = initialiseChild(self, context.primitives.CreateTextEntry(0, 0, 1, "", {}))
        self.createPrice:setOnlyNumbers(true)
        self.durationCombo = initialiseChild(self, context.primitives.CreateComboBox(0, 0, 1, self, durationChanged, {}))
        for _, hours in ipairs(durationOptions()) do
            local optionHours = math.max(1, math.floor(tonumber(hours) or 0))
            self.durationCombo:addOptionWithData(string.format(text("AuctionDurationHours"), optionHours), optionHours)
        end
        self.createButton = initialiseChild(self, context.primitives.CreateButton(0, 0, 1, 1, text("AuctionCreateSubmit"), self, createClicked, "action"))
        self.createButton:setEnable(false)
    end

    function root:serverNow()
        return clientServerNow()
    end

    function root:setPanelMode(mode)
        local admin = isAdminPlayer(self.context.player)
        if mode ~= "create" or admin ~= true then
            mode = "detail"
        end
        local changed = self.mode ~= mode
        self.mode = mode
        self.detailTabButton.variant = mode == "detail" and "action" or "muted"
        self.createTabButton.variant = mode == "create" and "action" or "muted"
        self:updatePanelVisibility()
        if changed == true and mode == "create" then
            self:rebuildCandidateList()
        end
    end

    function root:updatePanelVisibility()
        local admin = isAdminPlayer(self.context.player)
        local showTabs = admin == true
        local showDetail = self.mode ~= "create" or showTabs ~= true
        local showCreate = self.mode == "create" and showTabs == true
        self.detailVisible = showDetail
        self.createVisible = showCreate
        self.detailTabButton:setVisible(showTabs)
        self.createTabButton:setVisible(showTabs)
        self.bidEntry:setVisible(showDetail)
        self.bidButton:setVisible(showDetail)
        local showLotList = showDetail == true and self.selectedAuctionRow ~= nil
        self.detailLotList:setVisible(showLotList)
        self.candidateList:setVisible(showCreate)
        self.createAmount:setVisible(showCreate)
        self.createPrice:setVisible(showCreate)
        self.durationCombo:setVisible(showCreate)
        self.createButton:setVisible(showCreate)
        self:updateDetailState()
        self:updateCreateState()
    end

    function root:isRowExpired(row)
        if row == nil then return false end
        return integer(row.expiresAt) - self:serverNow() <= 0
    end

    function root:selectedDurationHours()
        if self.durationCombo == nil then return 0 end
        local selected = tonumber(self.durationCombo.selected) or 1
        local value = tonumber(self.durationCombo:getOptionData(selected))
        if value == nil then
            local options = durationOptions()
            value = tonumber(options[1])
        end
        return math.max(0, math.floor(value or 0))
    end

    function root:loadSaleCandidates(force)
        local stamp = inventoryStamp(self.context.player)
        if force == true or self.saleInventoryStamp ~= stamp then
            self.saleInventoryStamp = stamp
            self.saleCandidates = buildSaleCandidates(self.context.player)
        end
    end

    function root:lotEntryCount()
        local count = 0
        if type(self.lotByKey) ~= "table" then
            return 0
        end
        for key, entry in pairs(self.lotByKey) do
            if key ~= nil and entry ~= nil then
                count = count + 1
            end
        end
        return count
    end

    function root:lotEntries()
        local entries = {}
        for _, row in ipairs(self.saleCandidates or {}) do
            local key = lotKey(row)
            local entry = self.lotByKey and self.lotByKey[key] or nil
            if entry ~= nil and integer(entry.itemId) > 0 and integer(entry.amount) > 0 then
                table.insert(entries, {
                    itemId = integer(entry.itemId),
                    amount = integer(entry.amount),
                    name = tostring(row.name or entry.name or ""),
                    fullType = tostring(row.fullType or entry.fullType or ""),
                    count = integer(row.count),
                })
            end
        end
        return entries
    end

    function root:syncLotWithCandidates()
        local previous = type(self.lotByKey) == "table" and self.lotByKey or {}
        local nextLot = {}
        for _, row in ipairs(self.saleCandidates or {}) do
            local key = lotKey(row)
            local prior = previous[key]
            if prior ~= nil and integer(row.count) > 0 and integer(row.itemId) > 0 then
                local amount = integer(prior.amount, 1)
                if amount < 1 then amount = 1 end
                if amount > integer(row.count) then amount = integer(row.count) end
                nextLot[key] = {
                    fullType = row.fullType,
                    itemId = integer(row.itemId),
                    name = row.name,
                    amount = amount,
                    count = integer(row.count),
                }
            end
        end
        self.lotByKey = nextLot
    end

    function root:rebuildDetailLotList()
        if self.detailLotList == nil then return end
        clearList(self.detailLotList)
        local row = self.selectedAuctionRow
        if row == nil then
            self.detailLotList:setVisible(false)
            return
        end
        for _, item in ipairs(row.items or {}) do
            self.detailLotList:addItem(item.name, item)
        end
        self.detailLotList:setVisible(self.detailVisible == true)
    end

    function root:rebuildCandidateList()
        local wantedKey = self.selectedCandidate ~= nil and lotKey(self.selectedCandidate) or nil
        clearList(self.candidateList)
        self:loadSaleCandidates(false)
        self:syncLotWithCandidates()
        local restoredIndex = 0
        local restoredRow = nil
        for _, row in ipairs(self.saleCandidates or {}) do
            self.candidateList:addItem(row.name, row)
            if wantedKey ~= nil and lotKey(row) == wantedKey then
                restoredIndex = #self.candidateList.items
                restoredRow = row
            end
        end
        if restoredRow ~= nil and self.lotByKey[lotKey(restoredRow)] ~= nil then
            self.candidateList.selected = restoredIndex
            self.selectedCandidate = restoredRow
            self.createAmount:setText(tostring(integer(self.lotByKey[lotKey(restoredRow)].amount, 1)))
        else
            self.candidateList.selected = 0
            self.selectedCandidate = nil
        end
        self:updateCreateState()
    end

    function root:onCandidateSelected(row)
        if row == nil then return end
        local key = lotKey(row)
        local existing = self.lotByKey and self.lotByKey[key] or nil
        self.lotLimitReached = false
        if existing ~= nil and self.selectedCandidate ~= nil and lotKey(self.selectedCandidate) == key then
            self.lotByKey[key] = nil
            self.selectedCandidate = nil
            self.candidateList.selected = 0
            self.createAmount:setText("1")
        elseif existing ~= nil then
            self.selectedCandidate = row
            self.createAmount:setText(tostring(integer(existing.amount, 1)))
        else
            if self:lotEntryCount() >= maxLotTypes() then
                self.lotLimitReached = true
                self.selectedCandidate = nil
                self.candidateList.selected = 0
                self:updateCreateState()
                return
            end
            self.lotByKey[key] = {
                fullType = row.fullType,
                itemId = integer(row.itemId),
                name = row.name,
                amount = 1,
                count = integer(row.count),
            }
            self.selectedCandidate = row
            self.createAmount:setText("1")
        end
        self:updateCreateState()
    end

    function root:onCreateAmountChanged()
        local candidate = self.selectedCandidate
        if candidate == nil then return end
        local key = lotKey(candidate)
        local entry = self.lotByKey and self.lotByKey[key] or nil
        if entry == nil then return end
        local amount = positiveInteger(self.createAmount:getText(), 1, candidate.count)
        entry.amount = amount
        entry.itemId = integer(candidate.itemId)
        entry.count = integer(candidate.count)
        self:updateCreateState()
    end

    function root:updateCreateState()
        local entries = self:lotEntries()
        local focused = self.selectedCandidate ~= nil and self.lotByKey[lotKey(self.selectedCandidate)] ~= nil
        self.createAmount:setEditable(focused)
        self.createPrice:setEditable(#entries > 0)
        self.createButton:setEnable(#entries > 0)
    end

    function root:rebuildAuctionList()
        local wantedId = self.selectedAuctionId
        clearList(self.auctionList)
        local rows = {}
        for _, ref in ipairs(type(auctionState().list) == "table" and auctionState().list or {}) do
            table.insert(rows, rowFromAuction(ref, text))
        end
        table.sort(rows, function(a, b)
            local expiryA = integer(a and a.expiresAt)
            local expiryB = integer(b and b.expiresAt)
            if expiryA ~= expiryB then return expiryA < expiryB end
            return integer(a and a.id) < integer(b and b.id)
        end)
        self.auctionRows = rows
        local restoredIndex = 0
        local restoredRow = nil
        for _, row in ipairs(rows) do
            self.auctionList:addItem(row.name, row)
            if wantedId ~= nil and row.id == wantedId then
                restoredIndex = #self.auctionList.items
                restoredRow = row
            end
        end
        if restoredRow ~= nil then
            self.auctionList.selected = restoredIndex
            self.selectedAuctionRow = restoredRow
        else
            self.auctionList.selected = 0
            self.selectedAuctionRow = nil
            self.selectedAuctionId = nil
        end
        self:rebuildDetailLotList()
        self:updateDetailState()
    end

    function root:onAuctionRowClicked(row)
        if row == nil then return end
        local changed = self.selectedAuctionId ~= row.id
        self.selectedAuctionId = row.id
        self.selectedAuctionRow = row
        if changed == true then
            self.bidEntry:setText(tostring(integer(row.minBid, 1)))
            self.bidEntry:setError(false)
        end
        self:rebuildDetailLotList()
        self:updateDetailState()
    end

    function root:readBidAmount(row)
        local amount = tonumber(self.bidEntry and self.bidEntry:getText() or "")
        if amount == nil or amount ~= amount or amount == math.huge or amount == -math.huge then return nil end
        if amount ~= math.floor(amount) then return nil end
        if amount < 1 or amount > 2147483647 then return nil end
        if row ~= nil and amount < integer(row.minBid, 1) then return nil end
        return amount
    end

    function root:updateDetailState()
        local row = self.selectedAuctionRow
        local canBid = false
        if row ~= nil and self:isRowExpired(row) ~= true then
            canBid = true
        end
        local amount = self:readBidAmount(row)
        self.bidEntry:setEditable(canBid)
        self.bidButton:setEnable(canBid and amount ~= nil)
        local showCancel = false
        if row ~= nil and row.canCancel == true and self:isRowExpired(row) ~= true and self.detailVisible == true then
            showCancel = true
        end
        self.cancelButton:setVisible(showCancel)
        local showLotList = self.detailVisible == true and row ~= nil
        if self.detailLotList ~= nil then
            self.detailLotList:setVisible(showLotList)
        end
    end

    function root:closeConfirmModal()
        if self.confirmModal ~= nil then
            self.context.modalLayer.Close(self.confirmModal)
            self.confirmModal = nil
        end
    end

    function root:openConfirmModal(title, body, confirmLabel, onConfirm)
        self:closeConfirmModal()
        local core = getCore and getCore() or nil
        local screenW = core and tonumber(core:getScreenWidth()) or 1100
        local screenH = core and tonumber(core:getScreenHeight()) or 720
        local width = math.min(430, math.max(320, screenW - 40))
        local metrics = self.context.theme.Metrics
        local height = math.min(screenH - 40, metrics.ModalHeaderHeight + metrics.SmallFontHeight * 3 + metrics.ControlHeight + 48)
        local modal = self.context.primitives.CreateModal(
            math.floor((screenW - width) / 2),
            math.floor((screenH - height) / 2),
            width,
            height,
            { title = title }
        )
        modal.context = self.context
        modal.ownerPage = self
        modal.message = tostring(body or "")
        modal.onConfirmAction = onConfirm

        function modal:close()
            self.context.modalLayer.Close(self)
            if self.ownerPage.confirmModal == self then self.ownerPage.confirmModal = nil end
        end

        function modal:confirm()
            local action = self.onConfirmAction
            self:close()
            if action ~= nil then action() end
        end

        modal:initialise()
        modal:instantiate()
        local buttonWidth = math.max(1, math.floor((width - 72) / 2))
        local buttonY = height - metrics.ControlHeight - 18
        local function confirm(target) target:confirm() end
        local function cancel(target) target:close() end
        modal.confirmButton = initialiseChild(modal, self.context.primitives.CreateButton(24, buttonY, buttonWidth, metrics.ControlHeight, confirmLabel, modal, confirm, "action"))
        modal.cancelButton = initialiseChild(modal, self.context.primitives.CreateButton(48 + buttonWidth, buttonY, buttonWidth, metrics.ControlHeight, text("Action_Cancel"), modal, cancel, "muted"))
        local originalRender = modal.render
        modal.render = function(target)
            originalRender(target)
            local colors = target.context.theme.Colors
            local lineY = metrics.ModalHeaderHeight + 8
            local lineHeight = getTextManager():getFontHeight(UIFont.Small) + 4
            for line in string.gmatch(tostring(target.message or ""), "[^\r\n]+") do
                target:drawText(target.context.primitives.FitText(line, UIFont.Small, target.width - 48), 24, lineY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
                lineY = lineY + lineHeight
            end
        end
        self.confirmModal = modal
        self.context.modalLayer.Open(modal, self)
    end

    function root:beginPendingAction(key)
        local actionNow = nowTimestamp()
        if self.pendingActionKey == key and actionNow - integer(self.pendingActionAt) < 2 then return false end
        self.pendingActionKey = key
        self.pendingActionAt = actionNow
        return true
    end

    function root:onBidClicked()
        local row = self.selectedAuctionRow
        if row == nil or self:isRowExpired(row) then return end
        local amount = self:readBidAmount(row)
        if amount == nil then
            self.bidEntry:setError(true)
            return
        end
        self.bidEntry:setError(false)
        local body = string.format(text("AuctionBidConfirmBody"), row.name, amount)
        self:openConfirmModal(text("AuctionBidConfirmTitle"), body, text("AuctionBidButton"), function()
            if self:beginPendingAction("bid:" .. tostring(row.id)) ~= true then return end
            self.context.actions.Send("BidAuction", { id = row.id, amount = amount })
        end)
    end

    function root:onCancelClicked()
        local row = self.selectedAuctionRow
        if row == nil or row.canCancel ~= true or self:isRowExpired(row) then return end
        local body = string.format(text("AuctionCancelConfirmBody"), row.name)
        self:openConfirmModal(text("AuctionCancelConfirmTitle"), body, text("AuctionCancelButton"), function()
            if self:beginPendingAction("cancel:" .. tostring(row.id)) ~= true then return end
            self.context.actions.Send("CancelAuction", { id = row.id })
        end)
    end

    function root:onCreateClicked()
        local entries = self:lotEntries()
        if #entries <= 0 then return end
        local totalAmount = 0
        local items = {}
        for _, entry in ipairs(entries) do
            totalAmount = totalAmount + entry.amount
            table.insert(items, { itemId = entry.itemId, amount = entry.amount })
        end
        local price = tonumber(self.createPrice:getText())
        if price == nil or price ~= math.floor(price) or price < 1 or price > maxStartPrice() then
            self.createPrice:setError(true)
            return
        end
        self.createPrice:setError(false)
        local hours = self:selectedDurationHours()
        if hours <= 0 then return end
        local body
        if #entries == 1 then
            body = string.format(text("AuctionCreateConfirmBody"), entries[1].name, entries[1].amount, math.floor(price), hours)
        else
            body = string.format(text("AuctionCreateConfirmBodyLot"), #entries, totalAmount, math.floor(price), hours)
        end
        self:openConfirmModal(text("AuctionCreateConfirmTitle"), body, text("AuctionCreateSubmit"), function()
            if self:beginPendingAction("create-lot") ~= true then return end
            local sent = self.context.actions.Send("CreateAuction", {
                items = items,
                startPrice = math.floor(price),
                durationHours = hours,
            })
            if sent == true then
                self.selectedCandidate = nil
                self.lotByKey = {}
                self.lotLimitReached = false
                self.createAmount:setText("1")
                self.createPrice:setText("")
                self.saleInventoryStamp = nil
                self:rebuildCandidateList()
            end
        end)
    end

    function root:drawAuctionRow(list, y, entry, alt)
        local colors = self.context.theme.Colors
        local row = entry.item
        local selected = list.selected == entry.index
        if selected then
            self.context.theme.DrawRoundedSurface(list, 2, y + 2, math.max(0, list.width - 4), entry.height - 4, {
                fill = colors.Selection, border = colors.Action, radius = 6,
            })
        else
            local alpha = alt and 0.22 or 0.12
            list:drawRect(4, y + 2, math.max(0, list.width - 8), entry.height - 4, alpha, colors.PanelRaised.r, colors.PanelRaised.g, colors.PanelRaised.b)
            list:drawRect(10, y + entry.height - 1, math.max(0, list.width - 20), 1, 0.25, colors.BorderSoft.r, colors.BorderSoft.g, colors.BorderSoft.b)
        end
        local columns = self.auctionColumns
        if columns == nil or columns.valid ~= true then return y + entry.height end
        local primitives = self.context.primitives
        local itemColumn = columns.byKey.item
        local amountColumn = columns.byKey.amount
        local startColumn = columns.byKey.startPrice
        local bidColumn = columns.byKey.currentBid
        local bidderColumn = columns.byKey.bidder
        local remainingColumn = columns.byKey.remaining
        if itemColumn == nil or amountColumn == nil or startColumn == nil
                or bidColumn == nil or bidderColumn == nil or remainingColumn == nil then
            return y + entry.height
        end
        local fontHeight = getTextManager():getFontHeight(UIFont.Small)
        local textY = primitives.TableContentY(y, entry.height, fontHeight)
        local iconSize = 30
        local iconGap = 8
        local itemAvailable = math.max(0, itemColumn.contentRight - itemColumn.contentLeft)
        local itemText = primitives.FitText(row.name, UIFont.Small, math.max(0, itemAvailable - iconSize - iconGap))
        primitives.SetRowTooltip(entry, row.name, itemText)
        local itemWidth = iconSize + iconGap + measureText(UIFont.Small, itemText)
        local itemX = primitives.TableContentX(itemColumn, itemWidth, "left")
        drawItemIcon(list, row.fullType, itemX, primitives.TableContentY(y, entry.height, iconSize), iconSize)
        list:drawText(itemText, itemX + iconSize + iconGap, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)

        local amountText = primitives.FitText(tostring(row.amount), UIFont.Small, math.max(0, amountColumn.contentRight - amountColumn.contentLeft))
        local amountX = primitives.TableContentX(amountColumn, measureText(UIFont.Small, amountText), "center")
        list:drawText(amountText, amountX, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)

        local startAvailable = math.max(0, startColumn.contentRight - startColumn.contentLeft)
        local startText = primitives.FitText(tostring(row.startPrice), UIFont.Small, math.max(0, startAvailable - 20))
        local startWidth = 20 + measureText(UIFont.Small, startText)
        local startX = primitives.TableContentX(startColumn, startWidth, "center")
        primitives.DrawCurrencyValue(list, startText, startX, textY, {
            align = "left", color = colors.Currency, font = UIFont.Small, iconSize = 16,
        })

        local bidAvailable = math.max(0, bidColumn.contentRight - bidColumn.contentLeft)
        local bidValue = row.currentBid
        if bidValue <= 0 then bidValue = row.startPrice end
        local bidText = primitives.FitText(tostring(bidValue), UIFont.Small, math.max(0, bidAvailable - 20))
        local bidWidth = 20 + measureText(UIFont.Small, bidText)
        local bidX = primitives.TableContentX(bidColumn, bidWidth, "center")
        primitives.DrawCurrencyValue(list, bidText, bidX, textY, {
            align = "left", color = colors.Currency, font = UIFont.Small, iconSize = 16,
        })

        local bidderText = text("AuctionNoBidder")
        if row.currentBidder ~= "" then bidderText = row.currentBidder end
        bidderText = primitives.FitText(bidderText, UIFont.Small, math.max(0, bidderColumn.contentRight - bidderColumn.contentLeft))
        local bidderX = primitives.TableContentX(bidderColumn, measureText(UIFont.Small, bidderText), "center")
        list:drawText(bidderText, bidderX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)

        local expired = self:isRowExpired(row)
        local remainingText = primitives.FitText(formatRemaining(row.expiresAt - self:serverNow(), text), UIFont.Small, math.max(0, remainingColumn.contentRight - remainingColumn.contentLeft))
        local remainingX = primitives.TableContentX(remainingColumn, measureText(UIFont.Small, remainingText), "center")
        local remainingColor = expired and colors.Danger or colors.TextMuted
        list:drawText(remainingText, remainingX, textY, remainingColor.r, remainingColor.g, remainingColor.b, 1, UIFont.Small)
        return y + entry.height
    end

    function root:drawCandidateRow(list, y, entry, alt)
        local colors = self.context.theme.Colors
        local row = entry.item
        local inLot = self.lotByKey ~= nil and self.lotByKey[lotKey(row)] ~= nil
        if list.selected == entry.index then
            self.context.theme.DrawRoundedSurface(list, 2, y + 2, math.max(0, list.width - 4), entry.height - 4, {
                fill = colors.Selection, border = colors.Action, radius = 6,
            })
        elseif inLot == true then
            self.context.theme.DrawRoundedSurface(list, 2, y + 2, math.max(0, list.width - 4), entry.height - 4, {
                fill = colors.Selection, border = colors.BorderSoft, radius = 6,
            })
        else
            list:drawRect(8, y + entry.height - 1, math.max(0, list.width - 16), 1, 0.28, colors.BorderSoft.r, colors.BorderSoft.g, colors.BorderSoft.b)
        end
        local columns = self.candidateColumns
        local itemColumn = columns and columns.byKey and columns.byKey.item or nil
        local amountColumn = columns and columns.byKey and columns.byKey.amount or nil
        if itemColumn == nil or amountColumn == nil then return y + entry.height end
        local primitives = self.context.primitives
        local fontHeight = getTextManager():getFontHeight(UIFont.Small)
        local textY = primitives.TableContentY(y, entry.height, fontHeight)
        local iconSize = 28
        local iconGap = 8
        local itemAvailable = math.max(0, itemColumn.contentRight - itemColumn.contentLeft)
        local itemText = primitives.FitText(row.name, UIFont.Small, math.max(0, itemAvailable - iconSize - iconGap))
        primitives.SetRowTooltip(entry, row.name, itemText)
        local itemWidth = iconSize + iconGap + measureText(UIFont.Small, itemText)
        local itemX = primitives.TableContentX(itemColumn, itemWidth, "left")
        drawItemIcon(list, row.fullType, itemX, primitives.TableContentY(y, entry.height, iconSize), iconSize)
        list:drawText(itemText, itemX + iconSize + iconGap, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
        local countLabel = "x" .. tostring(integer(row.count))
        if inLot == true then
            local lotAmount = integer(self.lotByKey[lotKey(row)].amount, 1)
            countLabel = tostring(lotAmount) .. "/" .. tostring(integer(row.count))
        end
        local countText = primitives.FitText(countLabel, UIFont.Small, math.max(0, amountColumn.contentRight - amountColumn.contentLeft))
        local countX = primitives.TableContentX(amountColumn, measureText(UIFont.Small, countText), "center")
        local countColor = inLot == true and colors.Action or colors.TextMuted
        list:drawText(countText, countX, textY, countColor.r, countColor.g, countColor.b, 1, UIFont.Small)
        return y + entry.height
    end

    function root:drawLotItemRow(list, y, entry, alt)
        local colors = self.context.theme.Colors
        local row = entry.item
        if alt then
            list:drawRect(4, y + 2, math.max(0, list.width - 8), entry.height - 4, 0.12, colors.PanelRaised.r, colors.PanelRaised.g, colors.PanelRaised.b)
        end
        list:drawRect(8, y + entry.height - 1, math.max(0, list.width - 16), 1, 0.28, colors.BorderSoft.r, colors.BorderSoft.g, colors.BorderSoft.b)
        local columns = self.detailLotColumns
        local itemColumn = columns and columns.byKey and columns.byKey.item or nil
        local amountColumn = columns and columns.byKey and columns.byKey.amount or nil
        if itemColumn == nil or amountColumn == nil then return y + entry.height end
        local primitives = self.context.primitives
        local fontHeight = getTextManager():getFontHeight(UIFont.Small)
        local textY = primitives.TableContentY(y, entry.height, fontHeight)
        local iconSize = 24
        local iconGap = 6
        local itemAvailable = math.max(0, itemColumn.contentRight - itemColumn.contentLeft)
        local itemText = primitives.FitText(row.name, UIFont.Small, math.max(0, itemAvailable - iconSize - iconGap))
        primitives.SetRowTooltip(entry, row.name, itemText)
        local itemWidth = iconSize + iconGap + measureText(UIFont.Small, itemText)
        local itemX = primitives.TableContentX(itemColumn, itemWidth, "left")
        drawItemIcon(list, row.fullType, itemX, primitives.TableContentY(y, entry.height, iconSize), iconSize)
        list:drawText(itemText, itemX + iconSize + iconGap, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
        local countText = primitives.FitText("x" .. tostring(integer(row.amount)), UIFont.Small, math.max(0, amountColumn.contentRight - amountColumn.contentLeft))
        local countX = primitives.TableContentX(amountColumn, measureText(UIFont.Small, countText), "center")
        list:drawText(countText, countX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        return y + entry.height
    end

    function root:refresh(domains)
        domains = domains or { full = true }
        if domains.full ~= true and domains.auction ~= true and domains.player ~= true then return end
        self:buildControls()
        if domains.full == true then
            self.pendingActionKey = nil
            self.pendingActionAt = 0
            self.saleInventoryStamp = nil
            self:loadSaleCandidates(true)
            self:rebuildAuctionList()
            self:rebuildCandidateList()
            return
        end
        if domains.auction == true then
            self.pendingActionKey = nil
            self.pendingActionAt = 0
            self:rebuildAuctionList()
        end
        if domains.player == true then
            self.saleInventoryStamp = nil
            self:loadSaleCandidates(true)
            self:rebuildCandidateList()
        end
    end

    function root:activate(params)
        self.active = true
        self:setVisible(true)
        self:buildControls()
        self.selectedAuctionRow = nil
        self.selectedAuctionId = nil
        self.selectedCandidate = nil
        self.lotByKey = {}
        self.lotLimitReached = false
        self.context.actions.Send("RequestState", {})
        self:refresh({ full = true })
    end

    function root:deactivate()
        self.active = false
        self:closeConfirmModal()
        self.selectedAuctionRow = nil
        self.selectedAuctionId = nil
        self.selectedCandidate = nil
        self.lotByKey = {}
        self.lotLimitReached = false
        self:setVisible(false)
    end

    function root:destroy()
        self:deactivate()
        for index = #self.children, 1, -1 do
            local child = self.children[index]
            if child ~= nil then self:removeChild(child) end
        end
        self.auctionRows = {}
        self.saleCandidates = {}
        self.lotByKey = {}
    end

    function root:relayout(rect)
        if rect == nil then return end
        self:setX(rect.x)
        self:setY(rect.y)
        self:setWidth(rect.w)
        self:setHeight(rect.h)
        self:buildControls()
        local pad = self.context.theme.Metrics.Padding or 12
        local gap = self.context.theme.Metrics.Gap or 12
        local controlH = self.context.theme.Metrics.ControlHeight or 32
        local metrics = self.context.theme.Metrics
        local titleH = metrics.PageTitleHeight
        local available = math.max(0, self.width - pad * 2)
        local panelW = math.min(math.max(300, math.floor(available * 0.34)), math.max(0, available - gap))
        local listW = math.max(0, available - panelW - gap)
        local listX = pad
        local panelX = listX + listW + gap

        self.listHeaderX = listX
        self.listHeaderY = titleH
        self.listHeaderW = listW
        self.listHeaderH = metrics.TableHeaderHeight
        local listY = self.listHeaderY + self.listHeaderH + 4
        self.auctionList:setX(listX)
        self.auctionList:setY(listY)
        self.auctionList:setWidth(listW)
        self.auctionList:setHeight(math.max(0, self.height - pad - listY))
        self.auctionColumns = self.context.primitives.ResolveTableColumns(listW, AUCTION_COLUMN_SPECS, {
            leftInset = 8, rightInset = (self.context.theme.Metrics.ScrollBarWidth or 0) + 8, cellPadding = 4,
        })

        local innerX = panelX + 12
        local innerW = math.max(0, panelW - 24)
        local admin = isAdminPlayer(self.context.player)
        local showTabs = admin == true
        local cardY = titleH
        if showTabs == true then
            local tabGap = 6
            local tabHalf = math.max(0, math.floor((panelW - tabGap) / 2))
            self.detailTabButton:setX(panelX)
            self.detailTabButton:setY(titleH)
            self.detailTabButton:setWidth(tabHalf)
            self.detailTabButton:setHeight(controlH)
            self.createTabButton:setX(panelX + tabHalf + tabGap)
            self.createTabButton:setY(titleH)
            self.createTabButton:setWidth(math.max(0, panelW - tabHalf - tabGap))
            self.createTabButton:setHeight(controlH)
            cardY = titleH + controlH + tabGap
        end
        self.panelX = panelX
        self.panelW = panelW
        self.cardY = cardY
        self.cardH = math.max(0, self.height - pad - cardY)

        -- 详情卡：拍品列表在标题下，字段与出价控件锚定卡底
        self.detailNameY = cardY + 10
        self.detailLineH = metrics.SmallFontHeight + 4
        local cancelY = cardY + self.cardH - 12 - controlH
        local bidButtonY = cancelY - 6 - controlH
        local bidY = bidButtonY - 6 - controlH
        self.bidLabelY = bidY - metrics.SmallFontHeight - 2
        self.detailHintY = self.bidLabelY - 2 - self.detailLineH
        local lotTop = self.detailNameY + metrics.MediumFontHeight + 8
        local fieldsH = self.detailLineH * 6
        local lotBottom = self.detailHintY - 8 - fieldsH
        local maxLotH = math.max(0, lotBottom - lotTop)
        local rowH = metrics.RowHeight or 32
        local lotH = math.min(maxLotH, rowH * 5)
        if lotH < rowH then
            lotH = 0
        end
        self.detailLotList:setX(innerX)
        self.detailLotList:setY(lotTop)
        self.detailLotList:setWidth(innerW)
        self.detailLotList:setHeight(lotH)
        self.detailLotColumns = self.context.primitives.ResolveTableColumns(innerW, LOT_ITEM_COLUMN_SPECS, {
            leftInset = 8, rightInset = (self.context.theme.Metrics.ScrollBarWidth or 0) + 8, cellPadding = 4,
        })
        if lotH > 0 then
            self.detailFieldY = lotTop + lotH + 6
        else
            self.detailFieldY = lotTop
        end
        self.bidEntry:setX(innerX)
        self.bidEntry:setY(bidY)
        self.bidEntry:setWidth(innerW)
        self.bidEntry:setHeight(controlH)
        self.bidButton:setX(innerX)
        self.bidButton:setY(bidButtonY)
        self.bidButton:setWidth(innerW)
        self.bidButton:setHeight(controlH)
        self.cancelButton:setX(innerX)
        self.cancelButton:setY(cancelY)
        self.cancelButton:setWidth(innerW)
        self.cancelButton:setHeight(controlH)

        -- 发起卡：候选列表自顶向下，其余控件锚定卡底，每段留足行高避免文字重叠
        local submitY = cardY + self.cardH - 12 - controlH
        local durationY = submitY - 8 - controlH
        self.adminDurationLabelY = durationY - metrics.SmallFontHeight - 2
        local fieldY = self.adminDurationLabelY - 8 - controlH
        self.adminFieldLabelY = fieldY - metrics.SmallFontHeight - 2
        self.adminSummaryY = self.adminFieldLabelY - metrics.SmallFontHeight - 6
        local candidateY = cardY + 12
        local candidateH = math.max(0, self.adminSummaryY - 6 - candidateY)
        self.candidateList:setX(innerX)
        self.candidateList:setY(candidateY)
        self.candidateList:setWidth(innerW)
        self.candidateList:setHeight(candidateH)
        self.candidateColumns = self.context.primitives.ResolveTableColumns(innerW, CANDIDATE_COLUMN_SPECS, {
            leftInset = 8, rightInset = (self.context.theme.Metrics.ScrollBarWidth or 0) + 8, cellPadding = 4,
        })
        local fieldHalf = math.max(0, math.floor((innerW - gap) / 2))
        self.createAmount:setX(innerX)
        self.createAmount:setY(fieldY)
        self.createAmount:setWidth(fieldHalf)
        self.createAmount:setHeight(controlH)
        self.createPrice:setX(innerX + fieldHalf + gap)
        self.createPrice:setY(fieldY)
        self.createPrice:setWidth(math.max(0, innerW - fieldHalf - gap))
        self.createPrice:setHeight(controlH)
        self.durationCombo:setX(innerX)
        self.durationCombo:setY(durationY)
        self.durationCombo:setWidth(innerW)
        self.durationCombo:setHeight(controlH)
        self.createButton:setX(innerX)
        self.createButton:setY(submitY)
        self.createButton:setWidth(innerW)
        self.createButton:setHeight(controlH)

        self:setPanelMode(self.mode)
    end

    function root:prerender()
        local colors = self.context.theme.Colors
        self:drawRect(0, 0, self.width, self.height, colors.Shell.a, colors.Shell.r, colors.Shell.g, colors.Shell.b)
        if self.listHeaderY ~= nil then
            self.context.theme.DrawRoundedSurface(self, self.listHeaderX, self.listHeaderY, self.listHeaderW, self.listHeaderH, {
                fill = colors.PanelRaised, border = colors.BorderSoft, radius = 6,
            })
        end
        if self.panelX ~= nil and self.cardY ~= nil then
            self.context.theme.DrawRoundedSurface(self, self.panelX, self.cardY, self.panelW, self.cardH, {
                fill = colors.Panel, border = colors.BorderSoft, radius = self.context.theme.Metrics.Radius,
            })
        end
    end

    function root:render()
        local colors = self.context.theme.Colors
        local primitives = self.context.primitives
        local headerW = math.max(0, self.width - 24)
        self.context.theme.DrawPageHeading(self,text("NavAuction"),{width=headerW})
        self.context.theme.DrawPageNote(self,text("AuctionPageSubtitle"),{width=headerW})

        if self.listHeaderY ~= nil and self.auctionColumns ~= nil and self.auctionColumns.valid == true then
            local columns = self.auctionColumns
            local y = primitives.TableContentY(self.listHeaderY, self.listHeaderH, getTextManager():getFontHeight(UIFont.Small))
            local headers = {
                { key = "item", value = text("AuctionColItem"), align = "left" },
                { key = "amount", value = text("AuctionColAmount"), align = "center" },
                { key = "startPrice", value = text("AuctionColStartPrice"), align = "center" },
                { key = "currentBid", value = text("AuctionColCurrentBid"), align = "center" },
                { key = "bidder", value = text("AuctionColBidder"), align = "center" },
                { key = "remaining", value = text("AuctionColRemaining"), align = "center" },
            }
            for _, header in ipairs(headers) do
                local column = columns.byKey[header.key]
                local headerText = primitives.FitText(header.value, UIFont.Small, math.max(0, column.contentRight - column.contentLeft))
                local headerX = self.listHeaderX + primitives.TableContentX(column, measureText(UIFont.Small, headerText), header.align)
                self:drawText(headerText, headerX, y, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            end
        end
        if self.auctionList ~= nil and #self.auctionList.items == 0 then
            local emptyX = self.auctionList:getX() + 16
            local emptyY = self.auctionList:getY() + 18
            self:drawText(text("AuctionEmptyTitle"), emptyX, emptyY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
            self:drawText(text("AuctionEmptyHint"), emptyX,
                emptyY + self.context.theme.Metrics.MediumFontHeight + 4,
                colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end

        if self.panelX == nil then return end
        local innerX = self.panelX + 12
        local innerW = math.max(0, self.panelW - 24)
        if self.detailVisible == true then
            local row = self.selectedAuctionRow
            if row == nil then
                self:drawText(primitives.FitText(text("AuctionDetailEmpty"), UIFont.Small, innerW), innerX, self.detailNameY + 4, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            else
                self:drawText(primitives.FitText(row.name, UIFont.Medium, innerW), innerX, self.detailNameY, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
                local valueX = innerX + math.min(120, math.floor(innerW / 2))
                local valueW = math.max(0, innerX + innerW - valueX)
                local lineY = self.detailFieldY
                local function fieldLine(label, value, isCurrency, valueColor)
                    self:drawText(primitives.FitText(label, UIFont.Small, math.max(0, valueX - innerX - 8)), innerX, lineY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
                    if isCurrency == true then
                        primitives.DrawCurrencyValue(self, value, valueX, lineY, {
                            align = "left", color = valueColor or colors.Currency, font = UIFont.Small, iconSize = 14,
                        })
                    else
                        local color = valueColor or colors.Text
                        self:drawText(primitives.FitText(value, UIFont.Small, valueW), valueX, lineY, color.r, color.g, color.b, 1, UIFont.Small)
                    end
                    lineY = lineY + self.detailLineH
                end
                fieldLine(text("AuctionFieldAmount"), tostring(integer(row.amount)), false)
                fieldLine(text("AuctionFieldStartPrice"), integer(row.startPrice), true)
                local bidValue = integer(row.currentBid)
                if bidValue <= 0 then bidValue = integer(row.startPrice) end
                fieldLine(text("AuctionFieldCurrentBid"), bidValue, true)
                local bidderText = text("AuctionNoBidder")
                if row.currentBidder ~= "" then bidderText = row.currentBidder end
                fieldLine(text("AuctionFieldBidder"), bidderText, false)
                fieldLine(text("AuctionFieldRemaining"), formatRemaining(row.expiresAt - self:serverNow(), text), false)
                fieldLine(text("AuctionFieldMinBid"), integer(row.minBid, 1), true, colors.Action)
                if row.isHighBidder == true then
                    self:drawText(primitives.FitText(text("AuctionYouLead"), UIFont.Small, innerW), innerX, self.detailHintY, colors.Success.r, colors.Success.g, colors.Success.b, 1, UIFont.Small)
                end
            end
            self:drawText(text("AuctionFieldBidAmount"), self.bidEntry:getX(), self.bidLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
        end

        if self.createVisible == true then
            self:drawText(text("AuctionCreateAmount"), self.createAmount:getX(), self.adminFieldLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            self:drawText(text("AuctionCreatePrice"), self.createPrice:getX(), self.adminFieldLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            self:drawText(text("AuctionCreateDuration"), self.durationCombo:getX(), self.adminDurationLabelY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
            local entries = self:lotEntries()
            local summary
            local summaryColor = colors.TextMuted
            if self.lotLimitReached == true then
                summary = string.format(text("AuctionLotTooMany"), maxLotTypes())
                summaryColor = colors.Danger
            elseif #entries > 0 then
                local totalAmount = 0
                for _, entry in ipairs(entries) do
                    totalAmount = totalAmount + integer(entry.amount)
                end
                summary = string.format(text("AuctionCreateLotSummary"), #entries, totalAmount)
            else
                summary = text("AuctionCreateSelectHint")
            end
            self:drawText(primitives.FitText(summary, UIFont.Small, innerW), innerX, self.adminSummaryY, summaryColor.r, summaryColor.g, summaryColor.b, 1, UIFont.Small)
        end
    end

    function root:update()
        if self.active ~= true then return end
        local second = self:serverNow()
        if second ~= self.lastSecond then
            self.lastSecond = second
            self:updateDetailState()
        end
        if self.createVisible == true then
            local stamp = inventoryStamp(self.context.player)
            if stamp ~= self.saleInventoryStamp then
                self:loadSaleCandidates(true)
                self:rebuildCandidateList()
            end
        end
    end

    root:buildControls()
    root:setPanelMode("detail")
    root:setVisible(false)
    return root
end

YeseMarket.UIPageRegistry.Register("auction", Page.Create)
return Page
