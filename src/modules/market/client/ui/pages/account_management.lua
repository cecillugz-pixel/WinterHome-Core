require "ISUI/ISPanel"
require "MewrenTrading/ui/page_registry"

YeseMarket = YeseMarket or {}

local Registry = YeseMarket.UIPageRegistry
local BaseFlow = require "MewrenTrading/ui/flow_format"
require "MewrenTrading/ui/account_theme"
local PAGE_ID = "accountManage"
local MAX_DELTA = 2147483647
local GROWTH_CURRENCY = {
    recipePages = "AccountAdmin_RecipePages",
    researchData = "AccountAdmin_ResearchData",
}
local GROWTH_TEXT = {
    AccountAdmin_Title = "GrowthAccountTitle",
    AccountAdmin_Balance = "GrowthAccountBalance",
    AccountAdmin_Adjust = "GrowthAccountAdjust",
    AccountAdmin_ConfirmAdjust = "GrowthAccountConfirm",
    AccountAdmin_Export = "GrowthAccountExport",
}
local TABLE_CARD_PADDING = 8
local CURRENCY_ICON_SIZE = 18
local CURRENCY_GAP = 4
local DIRECTORY_WAIT_INTERVAL_MS = 200
local DIRECTORY_WAIT_TIMEOUT_MS = 5000
local ACTION_BUTTON_GAP = 6
local ACTION_BUTTON_HEIGHT = 30
local ACCOUNT_COLUMN_SPECS = {
    { key = "player", minWidth = 68, weight = 22 },
    { key = "steamId", minWidth = 102, weight = 28 },
    { key = "balance", minWidth = 82, weight = 18 },
    { key = "status", minWidth = 54, weight = 14 },
    { key = "action", minWidth = 174, weight = 22 },
}

local function normalizedText(value)
    return string.lower(tostring(value or ""))
end

local function measureText(font, value)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then
        return 0
    end
    return manager:MeasureStringX(font, tostring(value or ""))
end

local function fontHeight(font)
    local theme = YeseMarket.UITheme
    if theme ~= nil and theme.FontHeight ~= nil then
        return theme.FontHeight(font or UIFont.Small, 16)
    end
    return 16
end

local function drawTableText(Primitives, host, value, cell, rowY, rowHeight, font, color, align, xOffset)
    if cell == nil then
        return
    end
    local available = math.max(0, cell.contentRight - cell.contentLeft)
    local fitted = Primitives.FitText(value, font, available)
    local x = Primitives.TableContentX(cell, measureText(font, fitted), align) + (xOffset or 0)
    local y = Primitives.TableContentY(rowY, rowHeight, fontHeight(font))
    host:drawText(fitted, x, y, color.r, color.g, color.b, color.a or 1, font)
    return fitted
end

local function safeMethod(object, methodName)
    if object == nil then
        return nil
    end
    local method = object[methodName]
    if method == nil then
        return nil
    end
    local ok, value = pcall(function() return method(object) end)
    if not ok then
        return nil
    end
    return value
end

local function isStrictAdmin(player)
    local accessLevel = safeMethod(player, "getAccessLevel")
    return normalizedText(accessLevel) == "admin"
end

local function isMultiplayerClient()
    if isClient == nil then
        return false
    end
    local ok, value = pcall(isClient)
    return ok and value == true
end

local function accountRows(snapshot)
    local state = type(snapshot) == "table" and snapshot.adminAccounts or nil
    if type(state) ~= "table" then
        return {}
    end
    if type(state.rows) == "table" then
        return state.rows
    end
    if type(state.accounts) == "table" then
        return state.accounts
    end
    return state
end

local function officialDirectory()
    local directory = {}
    local signatureParts = {}
    if getUsers == nil then
        return directory, ""
    end
    local ok, users = pcall(getUsers)
    if not ok or users == nil or users.size == nil or users.get == nil then
        return directory, ""
    end
    for index = 0, users:size() - 1 do
        local user = users:get(index)
        local playerName = tostring(safeMethod(user, "getUsername") or "")
        if playerName ~= "" then
            local steamId = tostring(safeMethod(user, "getSteamid") or "")
            local online = safeMethod(user, "isOnline") == true
            directory[normalizedText(playerName)] = {
                steamId = steamId,
                online = online,
            }
            table.insert(signatureParts, normalizedText(playerName) .. "\31" .. steamId .. "\31" .. (online and "1" or "0"))
        end
    end
    table.sort(signatureParts)
    return directory, table.concat(signatureParts, "\30")
end

local function currentTimeMilliseconds()
    if getTimestampMs == nil then
        return nil
    end
    local ok, value = pcall(getTimestampMs)
    if not ok then
        return nil
    end
    return tonumber(value)
end

local function actionButtonBounds(Primitives, column, rowY, rowHeight)
    if column == nil then
        return nil
    end
    local left = math.floor(tonumber(column.contentLeft) or 0)
    local right = math.floor(tonumber(column.contentRight) or left)
    local available = math.max(0, right - left)
    local gap = math.min(ACTION_BUTTON_GAP, math.max(0, math.floor((available - 3) / 2)))
    local width = math.max(0, math.floor((available - gap * 2) / 3))
    local height = math.min(math.max(ACTION_BUTTON_HEIGHT, fontHeight(UIFont.Small) + 12), math.max(0, rowHeight - 4))
    local y = Primitives.TableContentY(rowY, rowHeight, height)
    local decreaseX = left + width + gap
    local flowX = decreaseX + width + gap
    return left, y, width, height, decreaseX, y, width, height, flowX, y, width, height
end

local function createPage(context, currency)
    local Primitives = context.primitives
    local Theme = context.theme
    local Colors = context.theme.Colors
    local Metrics = context.theme.Metrics
    local isMew = currency == "mew"
    local currencyColor = isMew and Colors.MewCurrency or Colors.Currency
    local rawText = context.text
    local selectedCurrency=isMew and "mew" or "winter"
    local function text(key, ...)
        local growthLabel=GROWTH_CURRENCY[selectedCurrency]
        if growthLabel then
            if key=="AccountAdmin_ListBalance" then return rawText(growthLabel) end
            if GROWTH_TEXT[key] then return rawText(GROWTH_TEXT[key],rawText(growthLabel)) end
        end
        if isMew and (key:match("^AccountAdmin_") or key:match("^IndexFlow_admin_balance")) then
            return rawText("MewAccount_" .. key, ...)
        end
        return rawText(key, ...)
    end
    local Flow = { detail = BaseFlow.detail, parties = BaseFlow.parties,
        text = function(key, ...)
            return rawText(isMew and ("MewAccount_" .. key) or key, ...)
        end }
    local function normalizeReason(value)
        local reason=tostring(value or ""):gsub("%c", " "):match("^%s*(.-)%s*$")
        if #reason>480 then return nil end
        return reason
    end
    local accountColumnOptions = {
        leftInset = 0,
        rightInset = context.theme.Metrics.ScrollBarWidth + 8,
        gap = 0,
        cellPadding = 6,
    }
    local root = ISPanel:new(0, 0, 1, 1)
    root.currency = selectedCurrency
    root.background = false
    root.border = false
    root.context = context
    root.active = false
    root.authorized = false
    root.multiplayer = false
    root.snapshot = {}
    root.sourceRows = {}
    root.directory = {}
    root.directorySignature = ""
    root.directoryWaitActive = false
    root.directoryWaitDeadline = 0
    root.directoryWaitNextCheck = 0
    root.adjustmentModal = nil
    root.adjustmentRequestPending = false
    root.accountFlowModal = nil
    root.onlineOnly = false
    root.lastSearchText = ""
    root.accountColumns = nil

    function root:initializeControl(control)
        control:initialise()
        control:instantiate()
        self:addChild(control)
        return control
    end

    function root:buildControls()
        self.searchBox = self:initializeControl(Primitives.CreateTextEntry(0, 0, 140, ""))
        self.searchBox:setClearButton(true)

        self.onlineButton = self:initializeControl(Primitives.CreateButton(0, 0, 100, 30, text("AccountAdmin_Online"), self, function(target)
            target.onlineOnly = target.onlineOnly ~= true
            target:rebuildList()
        end, "muted"))
        if not isMew then
            self.currencyButtons={}
            for _,id in ipairs({"winter","recipePages","researchData"}) do
                self.currencyButtons[#self.currencyButtons+1]=self:initializeControl(Primitives.CreateButton(
                    0,0,86,30,rawText(GROWTH_CURRENCY[id] or "AccountAdmin_ListBalance"),self,
                    function(target) target:selectCurrency(id) end,"muted"))
            end
        end
        self.refreshButton = self:initializeControl(Primitives.CreateButton(0, 0, 92, 30, text("AdminAccountRefresh"), self, function(target)
            target:requestRefresh()
        end, "action"))
        self.exportButton = self:initializeControl(Primitives.CreateButton(0, 0, 120, 30, text("AccountAdmin_Export"), self, function(target)
            target:requestExport()
        end, "muted"))
        self.marketFlowButton = self:initializeControl(Primitives.CreateButton(0, 0, 140, 30, Flow.text("MarketFlowTitle"), self, function(target)
            target:openAccountFlowModal({ accountKey = "*", scope = "market" })
        end, "muted"))

        self.listCard = self:initializeControl(Primitives.CreateCard(0, 0, 1, 1, { title = text("AccountAdmin_Player") }))
        local listCardRender = self.listCard.render
        self.listCard.render = function(card)
            if listCardRender ~= nil then
                listCardRender(card)
            end
            local listX = self.accountList.x
            local listWidth = self.accountList.width
            Theme.DrawRoundedSurface(card, listX, self.tableHeaderY, listWidth, self.tableHeaderHeight, {
                fill = Colors.PanelRaised,
                alpha = 0.78,
                border = Colors.BorderSoft,
                borderAlpha = 0.54,
                radius = 6,
            })
            local columns = self.accountColumns
            if columns == nil or columns.valid ~= true then
                return
            end
            drawTableText(Primitives, card, text("AccountAdmin_ListPlayer"), columns.byKey.player, self.tableHeaderY, self.tableHeaderHeight, UIFont.Small, Colors.TextMuted, "left", listX)
            drawTableText(Primitives, card, text("AccountAdmin_ListSteamId"), columns.byKey.steamId, self.tableHeaderY, self.tableHeaderHeight, UIFont.Small, Colors.TextMuted, "center", listX)
            drawTableText(Primitives, card, text("AccountAdmin_ListBalance"), columns.byKey.balance, self.tableHeaderY, self.tableHeaderHeight, UIFont.Small, currencyColor, "center", listX)
            drawTableText(Primitives, card, text("AccountAdmin_ListStatus"), columns.byKey.status, self.tableHeaderY, self.tableHeaderHeight, UIFont.Small, Colors.TextMuted, "center", listX)
            drawTableText(Primitives, card, text("TradeFieldAction"), columns.byKey.action, self.tableHeaderY, self.tableHeaderHeight, UIFont.Small, Colors.TextMuted, "center", listX)
        end
        self.tableHeaderY = Metrics.TableHeaderHeight
        self.tableHeaderHeight = Metrics.TableHeaderHeight
        self.tableListY = self.tableHeaderY + self.tableHeaderHeight
        self.accountList = Primitives.CreateList(0, self.tableListY, 1, 1)
        self.accountList:initialise()
        self.accountList:instantiate()
        self.accountList.itemheight = Metrics.InteractiveRowHeight
        self.accountList.target = self
        self.accountList.onmousedown = function(target, row)
            target:onAccountRowClicked(row)
        end
        self.accountList.doDrawItem = function(list, y, item, alternate)
            return self:drawAccountRow(list, y, item, alternate)
        end
        local originalMouseDown = self.accountList.onMouseDown
        self.accountList.onMouseDown = function(list, x, y)
            list.ymAdjustmentOperation = self:adjustmentOperationAtX(x)
            local handled = originalMouseDown(list, x, y)
            list.ymAdjustmentOperation = nil
            return handled
        end
        self.listCard:addChild(self.accountList)
    end

    function root:drawAccountRow(list, y, item, alternate)
        local rowHeight = tonumber(item and item.height) or tonumber(list.itemheight) or 0
        local scrollY = tonumber(list:getYScroll()) or 0
        if rowHeight <= 0 then
            return y + rowHeight
        end
        if (y + scrollY + rowHeight < 0) or (y + scrollY >= list.height) then
            return y + rowHeight
        end
        local row = item and item.item or {}
        local selected = list.selected == item.index
        if selected then
            Theme.DrawRoundedSurface(list, 2, y + 1, math.max(1, list.width - 4), math.max(1, rowHeight - 2), {
                fill = Colors.Selection,
                border = Colors.Action,
                borderAlpha = 0.42,
                radius = 6,
            })
        elseif alternate then
            Theme.DrawRoundedSurface(list, 2, y + 1, math.max(1, list.width - 4), math.max(1, rowHeight - 2), {
                fill = Colors.PanelRaised,
                alpha = 0.18,
                borderVisible = false,
                radius = 6,
            })
        end
        local statusColor = row.online == true and Colors.Success or Colors.TextMuted
        local statusText = row.online == true and text("AccountAdmin_Online") or text("AccountAdmin_Offline")
        local columns = self.accountColumns
        if columns == nil or columns.valid ~= true then
            return y + rowHeight
        end
        local playerCellText = drawTableText(Primitives, list, row.playerName or "", columns.byKey.player, y, rowHeight, UIFont.Small, Colors.Text, "left", 0)
        if playerCellText ~= nil then
            Primitives.SetRowTooltip(item, row.playerName or "", playerCellText)
        end
        drawTableText(Primitives, list, row.steamId or "", columns.byKey.steamId, y, rowHeight, UIFont.Small, Colors.TextMuted, "center", 0)
        local balanceCell = columns.byKey.balance
        local contentY = Primitives.TableContentY(y, rowHeight, fontHeight(UIFont.Small))
        if GROWTH_CURRENCY[selectedCurrency] then
            drawTableText(Primitives,list,row.balance or "--",balanceCell,y,rowHeight,UIFont.Small,currencyColor,"center",0)
        else
            local balanceAvailable = math.max(0, balanceCell.contentRight - balanceCell.contentLeft - CURRENCY_ICON_SIZE - CURRENCY_GAP)
            local balanceText = Primitives.FitText(row.balance or 0, UIFont.Small, balanceAvailable)
            local balanceWidth = CURRENCY_ICON_SIZE + CURRENCY_GAP + measureText(UIFont.Small, balanceText)
            local balanceX = Primitives.TableContentX(balanceCell, balanceWidth, "center")
            Primitives.DrawCurrencyValue(list, balanceText, balanceX, contentY, {
                currency = root.currency, color = currencyColor,
                font = UIFont.Small,
                iconSize = CURRENCY_ICON_SIZE,
                gap = CURRENCY_GAP,
            })
        end
        drawTableText(Primitives, list, statusText, columns.byKey.status, y, rowHeight, UIFont.Small, statusColor, "center", 0)

        local actionColumn = columns.byKey.action
        local addX, addY, addWidth, addHeight, subtractX, subtractY, subtractWidth, subtractHeight, flowX, flowY, flowWidth, flowHeight = actionButtonBounds(Primitives, actionColumn, y, rowHeight)
        if addX ~= nil and addWidth > 0 and addHeight > 0 then
            local enabled = self:isAdjustmentAvailable(row)
            local flowEnabled = self:isAccountFlowAvailable(row)
            local addColor = enabled and Colors.Success or Colors.TextMuted
            local subtractColor = enabled and Colors.Danger or Colors.TextMuted
            local flowColor = flowEnabled and Colors.Action or Colors.TextMuted
            local surfaceAlpha = enabled and 0.75 or 0.42
            local borderAlpha = enabled and 0.52 or 0.24
            Theme.DrawRoundedSurface(list, addX, addY, addWidth, addHeight, {
                fill = Colors.PanelRaised,
                alpha = surfaceAlpha,
                border = addColor,
                borderAlpha = borderAlpha,
                radius = 6,
            })
            Theme.DrawRoundedSurface(list, subtractX, subtractY, subtractWidth, subtractHeight, {
                fill = Colors.PanelRaised,
                alpha = surfaceAlpha,
                border = subtractColor,
                borderAlpha = borderAlpha,
                radius = 6,
            })
            Theme.DrawRoundedSurface(list, flowX, flowY, flowWidth, flowHeight, {
                fill = Colors.PanelRaised,
                alpha = flowEnabled and 0.75 or 0.42,
                border = flowColor,
                borderAlpha = flowEnabled and 0.52 or 0.24,
                radius = 6,
            })
            local addText = Primitives.FitText(text("AccountAdmin_Increase"), UIFont.Small, addWidth)
            local subtractText = Primitives.FitText(text("AccountAdmin_Decrease"), UIFont.Small, subtractWidth)
            local flowText = Primitives.FitText(text("AccountAdmin_Transactions"), UIFont.Small, flowWidth)
            local addTextX = addX + math.floor((addWidth - measureText(UIFont.Small, addText)) / 2)
            local subtractTextX = subtractX + math.floor((subtractWidth - measureText(UIFont.Small, subtractText)) / 2)
            local flowTextX = flowX + math.floor((flowWidth - measureText(UIFont.Small, flowText)) / 2)
            list:drawText(addText, addTextX, contentY, addColor.r, addColor.g, addColor.b, addColor.a or 1, UIFont.Small)
            list:drawText(subtractText, subtractTextX, contentY, subtractColor.r, subtractColor.g, subtractColor.b, subtractColor.a or 1, UIFont.Small)
            list:drawText(flowText, flowTextX, contentY, flowColor.r, flowColor.g, flowColor.b, flowColor.a or 1, UIFont.Small)
        end
        return y + rowHeight
    end

    function root:cancelDirectoryWait()
        self.directoryWaitActive = false
        self.directoryWaitDeadline = 0
        self.directoryWaitNextCheck = 0
    end

    function root:refreshDirectory()
        local directory, signature = officialDirectory()
        local changed = tostring(signature or "") ~= tostring(self.directorySignature or "")
        self.directory = directory
        self.directorySignature = tostring(signature or "")
        return changed
    end

    function root:requestOfficialDirectory()
        self:refreshDirectory()
        if requestUsers == nil then
            self:cancelDirectoryWait()
            return
        end
        pcall(requestUsers)
        local now = currentTimeMilliseconds()
        if now == nil then
            self:cancelDirectoryWait()
            return
        end
        self.directoryWaitActive = true
        self.directoryWaitNextCheck = now + DIRECTORY_WAIT_INTERVAL_MS
        self.directoryWaitDeadline = now + DIRECTORY_WAIT_TIMEOUT_MS
    end

    function root:pollDirectoryWait()
        if self.active ~= true or self.directoryWaitActive ~= true then
            return
        end
        local now = currentTimeMilliseconds()
        if now == nil or now >= self.directoryWaitDeadline then
            self:cancelDirectoryWait()
            return
        end
        if now < self.directoryWaitNextCheck then
            return
        end
        self.directoryWaitNextCheck = now + DIRECTORY_WAIT_INTERVAL_MS
        local directory, signature = officialDirectory()
        signature = tostring(signature or "")
        if signature == tostring(self.directorySignature or "") then
            return
        end
        self.directory = directory
        self.directorySignature = signature
        self:cancelDirectoryWait()
        self:rebuildList(true)
    end

    function root:selectCurrency(id)
        if self.authorized~=true or self.multiplayer~=true or self.adjustmentRequestPending
                or self.adjustmentModal or self.accountFlowModal or id==selectedCurrency then return end
        selectedCurrency=id
        self.currency=id
        self.exportButton:setTitle(text("AccountAdmin_Export"))
        self:rebuildList()
    end

    function root:rebuildList(preserveView)
        local balanceField=GROWTH_CURRENCY[selectedCurrency] and selectedCurrency or (isMew and "mewCoins" or "balance")
        local query = normalizedText(self.searchBox and self.searchBox:getText() or "")
        local previousScroll = 0
        local selectedKey = ""
        if preserveView == true then
            previousScroll = tonumber(self.accountList:getYScroll()) or 0
            local selectedEntry = self.accountList.items and self.accountList.items[self.accountList.selected] or nil
            selectedKey = tostring(selectedEntry and selectedEntry.item and selectedEntry.item.accountKey or "")
        end
        self.accountList:clear()
        self.accountList.smoothScrollTargetY = nil
        self.accountList.smoothScrollY = nil
        local restoredSelection = -1
        local orderedRows = {}
        for _, source in ipairs(self.sourceRows) do
            orderedRows[#orderedRows + 1] = source
        end
        table.sort(orderedRows, function(a, b)
            local balanceA = math.max(0, math.floor(tonumber(a and a[balanceField]) or 0))
            local balanceB = math.max(0, math.floor(tonumber(b and b[balanceField]) or 0))
            if balanceA ~= balanceB then
                return balanceA > balanceB
            end
            return normalizedText(a and a.playerName) < normalizedText(b and b.playerName)
        end)
        for _, source in ipairs(orderedRows) do
            local playerName = tostring(source.playerName or "")
            local entry = self.directory[normalizedText(playerName)] or {}
            local row = {
                accountKey = tostring(source.accountKey or ""),
                playerName = playerName,
                balance = tonumber(source[balanceField]),
                gunsmithRevision = source.gunsmithRevision,
                steamId = tostring(entry.steamId or ""),
                online = entry.online == true,
            }
            local matchesSearch = query == "" or string.find(normalizedText(row.playerName), query, 1, true) ~= nil
                or string.find(normalizedText(row.steamId), query, 1, true) ~= nil
            if matchesSearch and (self.onlineOnly ~= true or row.online == true) then
                self.accountList:addItem(row.playerName, row)
                if selectedKey ~= "" and selectedKey == row.accountKey then
                    restoredSelection = #self.accountList.items
                end
            end
        end
        self.accountList.selected = restoredSelection
        local contentHeight = #self.accountList.items * self.accountList.itemheight
        local minimumScroll = math.min(0, self.accountList.height - contentHeight)
        local restoredScroll = math.max(minimumScroll, math.min(0, previousScroll))
        self.accountList:setYScroll(preserveView == true and restoredScroll or 0)
    end

    function root:isAdjustmentAvailable(row)
        if GROWTH_CURRENCY[selectedCurrency] and (not row or row.balance==nil or row.gunsmithRevision==nil) then
            return false
        end
        return self.active == true
            and self.authorized == true
            and self.multiplayer == true
            and row ~= nil
            and tostring(row.accountKey or "") ~= ""
            and self.adjustmentModal == nil
            and self.accountFlowModal == nil
            and self.adjustmentRequestPending ~= true
    end

    function root:isAccountFlowAvailable(row)
        return self.active == true
            and self.authorized == true
            and self.multiplayer == true
            and row ~= nil
            and tostring(row.accountKey or "") ~= ""
            and self.adjustmentModal == nil
            and self.accountFlowModal == nil
            and self.adjustmentRequestPending ~= true
    end

    function root:adjustmentOperationAtX(x)
        local actionColumn = self.accountColumns and self.accountColumns.byKey and self.accountColumns.byKey.action or nil
        local addX, _, addWidth, _, subtractX, _, subtractWidth, _, flowX, _, flowWidth = actionButtonBounds(Primitives, actionColumn, 0, self.accountList.itemheight)
        if addX == nil then
            return nil
        end
        if x >= addX and x < addX + addWidth then
            return "add"
        end
        if x >= subtractX and x < subtractX + subtractWidth then
            return "subtract"
        end
        if x >= flowX and x < flowX + flowWidth then
            return "flow"
        end
        return nil
    end

    function root:onAccountRowClicked(row)
        local operation = self.accountList.ymAdjustmentOperation
        if operation == "add" or operation == "subtract" then
            self:openAdjustmentModal(row, operation)
            self.accountList.selected = -1
        elseif operation == "flow" then
            self:openAccountFlowModal(row)
            self.accountList.selected = -1
        end
    end

    function root:requestRefresh()
        if self.authorized ~= true or self.multiplayer ~= true then
            return
        end
        self.accountList.selected = -1
        self:requestOfficialDirectory()
        context.actions.Send("RequestAdminAccounts", {})
    end

    function root:requestExport()
        if self.authorized ~= true or self.multiplayer ~= true then
            return
        end
        context.actions.Send("ExportAdminAccounts", {currency=self.currency})
    end

    function root:accountFlowDateText(day)
        local value = tostring(math.floor(tonumber(day) or 0))
        if string.len(value) == 8 then
            return string.sub(value, 5, 6) .. "-" .. string.sub(value, 7, 8)
        end
        return "--"
    end

    function root:accountFlowTypeText(row)
        local kind = tostring(row and row.kind or "")
        local direction = tostring(row and row.direction or "out") == "in" and "in" or "out"
        local key = "IndexFlow_" .. kind .. "_" .. direction
        local value = tostring(text(key) or "")
        if value ~= "" and value ~= "IGUI_YeseMarket_" .. key then
            return value
        end
        return text("IndexFlow_Other")
    end

    function root:accountFlowDetailText(row)
        return Flow.detail(row)
    end

    function root:closeAccountFlowModal()
        if self.accountFlowModal ~= nil then
            context.modalLayer.Close(self.accountFlowModal)
            self.accountFlowModal = nil
        end
    end

    function root:updateAccountFlowPager(modal)
        if modal == nil then
            return
        end
        local page = math.max(1, math.floor(tonumber(modal.page) or 1))
        local totalPages = math.max(1, math.floor(tonumber(modal.totalPages) or 1))
        local pending = modal.requestPending == true
        modal.previousButton:setEnable(pending ~= true and page > 1)
        modal.nextButton:setEnable(pending ~= true and page < totalPages)
    end

    function root:requestAccountFlowPage(modal, page)
        if modal == nil or self.accountFlowModal ~= modal or self.active ~= true
                or self.authorized ~= true or self.multiplayer ~= true or modal.requestPending == true then
            return
        end
        modal.requestPending = true
        self:updateAccountFlowPager(modal)
        local args={accountKey=modal.accountKey,scope=modal.scope,
            page=math.max(1,math.floor(tonumber(page) or 1)),pageSize=20}
        if GROWTH_CURRENCY[selectedCurrency] then args.currency=selectedCurrency end
        if isMew then
            args.scope=modal.scope=="market" and "global" or "account"
            args.requestTag=YeseMarket.NewMarketRequestToken()
            modal.requestTag=args.requestTag
        end
        local sent=context.actions.Send(isMew and "RequestMewLedgerPage" or "RequestAdminAccountFlowPage",args)
        if sent == false then
            modal.requestPending = false
            self:updateAccountFlowPager(modal)
        end
    end

    function root:applyAccountFlowPage(payload)
        local modal = self.accountFlowModal
        payload = type(payload) == "table" and payload or nil
        if isMew and payload and modal then
            if payload.requestTag~=modal.requestTag then return end
            local converted={scope=payload.scope=="global" and "market" or "account",
                accountKey=payload.scope=="global" and "*" or payload.accountKey,
                playerName=payload.playerName,page=payload.page,total=payload.total,totalPages=payload.totalPages,rows={}}
            for _,entry in ipairs(payload.rows or {}) do
                local row={}
                for key,value in pairs(entry) do row[key]=value end
                row.mewLedger=true; row.date=tostring(entry.time or ""):sub(1,10)
                row.time=tostring(entry.time or ""):sub(12)
                row.coins=math.abs(entry.delta or 0)
                row.direction=(entry.delta or 0)>0 and "in" or "out"
                row.kind=(entry.delta or 0)>0 and "admin_balance_add" or "admin_balance_subtract"
                converted.rows[#converted.rows+1]=row
            end
            payload=converted
        end
        local expectedCurrency=GROWTH_CURRENCY[selectedCurrency] and selectedCurrency or nil
        if modal == nil or payload == nil or payload.currency~=expectedCurrency
                or tostring(payload.accountKey or "") ~= modal.accountKey
                or (payload.scope or "account") ~= modal.scope then
            return
        end
        modal.requestPending = false
        modal.playerName = tostring(payload.playerName or modal.playerName)
        modal.day = math.max(0, math.floor(tonumber(payload.day) or 0))
        modal.page = math.max(1, math.floor(tonumber(payload.page) or 1))
        modal.total = math.max(0, math.floor(tonumber(payload.total) or 0))
        modal.totalPages = math.max(1, math.floor(tonumber(payload.totalPages) or 1))
        modal.flowList:clear()
        for index, row in ipairs(type(payload.rows) == "table" and payload.rows or {}) do
            modal.flowList:addItem(tostring(index), row)
        end
        modal.flowList:setYScroll(0)
        self:updateAccountFlowPager(modal)
    end

    function root:openAccountFlowModal(row)
        if self:isAccountFlowAvailable(row) ~= true then
            return false
        end
        local playerIndex = context.shell and context.shell.playerIndex or 0
        local width, height = Theme.fitWindow(900, 560, playerIndex, 2.25)
        local x = getPlayerScreenLeft(playerIndex) + math.floor((getPlayerScreenWidth(playerIndex) - width) / 2)
        local y = getPlayerScreenTop(playerIndex) + math.floor((getPlayerScreenHeight(playerIndex) - height) / 2)
        local pad = Theme.layoutFor({ width = width }).pad
        local headerY = Metrics.ModalHeaderHeight + 8
        local playerY = headerY
        local listY = playerY + Metrics.SmallFontHeight * 2 + 16
        local pagerY = height - pad - Metrics.ControlHeight
        local hintY = pagerY - Metrics.SmallFontHeight - 8
        local modal = Primitives.CreateModal(x, y, width, height, {
            title = row.scope == "market" and Flow.text("MarketFlowTitle") or text("AccountAdmin_FlowTitle") })
        modal.ownerPage = self
        modal.scope = row.scope == "market" and "market" or "account"
        modal.accountKey = tostring(row.accountKey or "")
        modal.playerName = tostring(row.playerName or "")
        modal.day = 0
        modal.page = 1
        modal.total = 0
        modal.totalPages = 1
        modal.amountWidth = measureText(UIFont.Small, "-2147483647") + 16
        modal.timeWidth = measureText(UIFont.Small, "00:00:00") + 16
        modal.typeWidth = math.min(math.floor(width * 0.22), measureText(UIFont.Small, text("IndexFlow_zombie_kill_reward_in")) + 16)
        modal.requestPending = false
        modal.headerY = headerY
        modal.playerY = playerY
        modal.listY = listY
        modal.pagerY = pagerY
        modal.hintY = hintY

        function modal:close()
            self.ownerPage:closeAccountFlowModal()
        end

        modal:initialise()
        modal:instantiate()
        modal.flowList = Primitives.CreateList(pad, listY, width - pad * 2, math.max(1, hintY - listY - 8))
        modal.flowList:initialise()
        modal.flowList:instantiate()
        modal.flowList.itemheight = Metrics.SmallFontHeight * 2 + 14
        modal.flowList.doDrawItem = function(list, itemY, item, alternate)
            local entry = type(item) == "table" and item.item or {}
            if alternate == true then
                list:drawRect(2, itemY + 1, math.max(1, list.width - 4), math.max(1, list.itemheight - 2), 0.16, Colors.PanelRaised.r, Colors.PanelRaised.g, Colors.PanelRaised.b)
            end
            local timeWidth = modal.timeWidth
            local typeWidth = modal.typeWidth
            local amountWidth = modal.amountWidth
            local rowY = itemY + 5
            local timeText = tostring(entry.time or "")
            if timeText == "" then timeText = "--:--:--" end
            local typeText = Primitives.FitText(modal.ownerPage:accountFlowTypeText(entry), UIFont.Small, typeWidth - 6)
            local amount = math.max(0, math.floor(tonumber(entry.coins) or 0))
            local signedAmount = tostring(entry.direction or "out") == "in" and amount or -amount
            local amountText = Primitives.FitText(tostring(signedAmount), UIFont.Small, amountWidth - 4)
            local detailX = timeWidth + typeWidth
            local right = list.width - Theme.scrollGutter(list)
            local amountX = right - amountWidth
            local detailWidth = math.max(1, right - detailX - amountWidth - 8)
            local detailText = modal.ownerPage:accountFlowDetailText(entry)
            local fittedDetail = Primitives.FitText(detailText, UIFont.Small, detailWidth)
            local parties = Flow.parties(entry)
            local secondary = parties
            if modal.scope == "market" then
                secondary = text("AccountAdmin_Player") .. ": " .. tostring(entry.playerName or "--") .. "  " .. parties
            end
            local fittedSecondary = Primitives.FitText(secondary, UIFont.Small, right - timeWidth - 8)
            item.tooltip = detailText .. (secondary ~= "" and "\n" .. secondary or "")
            local amountColor = currencyColor
            list:drawText(timeText, 4, rowY, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            list:drawText(typeText, timeWidth, rowY, Colors.Text.r, Colors.Text.g, Colors.Text.b, 1, UIFont.Small)
            list:drawText(fittedDetail, detailX, rowY, Colors.Text.r, Colors.Text.g, Colors.Text.b, 1, UIFont.Small)
            list:drawTextCentre(amountText, amountX + math.floor(amountWidth / 2), rowY, amountColor.r, amountColor.g, amountColor.b, 1, UIFont.Small)
            list:drawText((entry.date or modal.ownerPage:accountFlowDateText(modal.day)), 4, rowY + Metrics.SmallFontHeight + 3, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            list:drawText(fittedSecondary, timeWidth, rowY + Metrics.SmallFontHeight + 3, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            return itemY + list.itemheight
        end
        modal:addChild(modal.flowList)
        local gap = 10
        local buttonWidth = math.floor((width - pad * 2 - gap * 2) / 3)
        local closeSize = Metrics.ControlHeight
        modal.previousButton = Primitives.CreateButton(pad, pagerY, buttonWidth, Metrics.ControlHeight, text("CatalogAdmin_PagePrev"), modal, function(target)
            target.ownerPage:requestAccountFlowPage(target, target.page - 1)
        end, "muted")
        modal.previousButton:initialise(); modal.previousButton:instantiate(); modal:addChild(modal.previousButton)
        modal.closeButton = Primitives.CreateButton(width - pad - closeSize, 6, closeSize, closeSize, "X", modal, function(target)
            target:close()
        end, "muted")
        modal.closeButton:initialise(); modal.closeButton:instantiate(); modal:addChild(modal.closeButton)
        modal.nextButton = Primitives.CreateButton(pad + (buttonWidth + gap) * 2, pagerY, buttonWidth, Metrics.ControlHeight, text("CatalogAdmin_PageNext"), modal, function(target)
            target.ownerPage:requestAccountFlowPage(target, target.page + 1)
        end, "muted")
        modal.nextButton:initialise(); modal.nextButton:instantiate(); modal:addChild(modal.nextButton)
        local originalRender = modal.render
        modal.render = function(panel)
            if originalRender ~= nil then
                originalRender(panel)
            end
            local title = text("AccountAdmin_Player") .. ": " .. panel.playerName
            if panel.scope == "market" then title = Flow.text("MarketFlowToday") end
            panel:drawText(Primitives.FitText(title, UIFont.Small, panel.width - pad * 2), pad, panel.playerY, Colors.Text.r, Colors.Text.g, Colors.Text.b, 1, UIFont.Small)
            local status = text("CatalogAdmin_PageStatus", panel.page, panel.totalPages, panel.total)
            panel:drawTextCentre(Primitives.FitText(status, UIFont.Small, buttonWidth), math.floor(panel.width / 2), Theme.CenterTextY(panel.pagerY, Metrics.ControlHeight, UIFont.Small), Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            panel:drawText(text("AccountAdmin_FlowTime"), pad + 4, panel.listY - Metrics.SmallFontHeight - 3, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            panel:drawText(text("AccountAdmin_FlowType"), pad + panel.timeWidth, panel.listY - Metrics.SmallFontHeight - 3, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            panel:drawText(text("AccountAdmin_FlowDetail"), pad + panel.timeWidth + panel.typeWidth, panel.listY - Metrics.SmallFontHeight - 3, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            panel:drawTextCentre(text("AccountAdmin_FlowAmount"), panel.width - pad - Theme.scrollGutter(panel.flowList) - math.floor(panel.amountWidth / 2), panel.listY - Metrics.SmallFontHeight - 3, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            panel:drawText(Primitives.FitText(text("AccountAdmin_FlowLogHint"), UIFont.Small, panel.width - pad * 2), pad, panel.hintY, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
        end
        self.accountFlowModal = modal
        context.modalLayer.Open(modal, self)
        self:updateAccountFlowPager(modal)
        self:requestAccountFlowPage(modal, 1)
        return true
    end

    function root:closeAdjustmentModal()
        if self.adjustmentModal ~= nil then
            context.modalLayer.Close(self.adjustmentModal)
            self.adjustmentModal = nil
        end
    end

    function root:openAdjustmentModal(row, operation)
        if (operation ~= "add" and operation ~= "subtract") or self:isAdjustmentAvailable(row) ~= true then
            return false
        end
        local playerIndex = context.shell and context.shell.playerIndex or 0
        local screenWidth, screenHeight = getPlayerScreenWidth(playerIndex), getPlayerScreenHeight(playerIndex)
        local width = Theme.fitWindow(480, 380, playerIndex, 2.25)
        local layout = Theme.layoutFor({width=width})
        local pad = layout.pad
        local playerY = Metrics.ModalHeaderHeight + 8
        local balanceY = playerY + Metrics.SmallFontHeight + 6
        local amountLabelY = balanceY + Metrics.SmallFontHeight + 10
        local amountEntryY = amountLabelY + Metrics.SmallFontHeight + 4
        local reasonLabelY = amountEntryY + Metrics.FormControlHeight + layout.gap
        local reasonEntryY = reasonLabelY + Metrics.SmallFontHeight + 4
        local errorY = reasonEntryY + Metrics.FormControlHeight + 4
        local buttonY = errorY + Metrics.SmallFontHeight + 10
        local height = math.min(math.max(1, screenHeight - 40), buttonY + Metrics.ControlHeight + pad)
        local x = getPlayerScreenLeft(playerIndex) + math.floor((screenWidth - width) / 2)
        local y = getPlayerScreenTop(playerIndex) + math.floor((screenHeight - height) / 2)
        local modal = Primitives.CreateModal(x, y, width, height, { title = text("AccountAdmin_ConfirmAdjust") })
        modal.ownerPage = self
        modal.accountKey = tostring(row.accountKey or "")
        modal.operation = operation
        modal.playerName = tostring(row.playerName or "")
        modal.expectedBalance = math.max(0, math.floor(tonumber(row.balance) or 0))
        modal.expectedRevision = row.gunsmithRevision

        modal.invalidAmount = false
        modal.submitting = false

        function modal:close()
            self.ownerPage:closeAdjustmentModal()
        end

        function modal:readAmount()
            local raw = tostring(self.amountEntry and self.amountEntry:getText() or "")
            local amount = tonumber(raw)
            local valid = string.match(raw, "^%d+$") ~= nil
                and amount ~= nil
                and amount >= 1
                and amount <= MAX_DELTA
                and amount == math.floor(amount)
            if valid ~= true then
                self.invalidAmount = true
                self.amountEntry:setError(true)
                return nil
            end
            self.invalidAmount = false
            self.amountEntry:setError(false)
            return math.floor(amount)
        end

        function modal:submit()
            if self.submitting == true or self.ownerPage.adjustmentModal ~= self then
                return
            end
            local amount = self:readAmount()
            local reason = normalizeReason(self.reasonEntry:getText())
            self.invalidReason = reason == nil
            self.reasonEntry:setError(self.invalidReason)
            local page = self.ownerPage
            local canSubmit = page.active == true
                and page.authorized == true
                and page.multiplayer == true
                and page.adjustmentRequestPending ~= true
                and self.accountKey ~= ""
                and (self.operation == "add" or self.operation == "subtract")
            if amount == nil or reason == nil or canSubmit ~= true then
                return
            end
            self.submitting = true
            page.adjustmentRequestPending = true
            local payload = {
                accountKey = self.accountKey,
                operation = self.operation,
                amount = amount,
                expectedBalance = self.expectedBalance,

                reason = reason,
            }
            if GROWTH_CURRENCY[selectedCurrency] then
                payload.currency=selectedCurrency
                payload.expectedRevision=self.expectedRevision
            end
            page:closeAdjustmentModal()
            if isMew then
                payload.token=YeseMarket.NewMarketRequestToken()
                page.adjustmentToken=payload.token
            end
            local sent=context.actions.Send(isMew and "AdjustAdminMewCoins" or "AdjustAdminBalance", payload)
            if sent==false then page.adjustmentRequestPending=false end
        end

        modal:initialise()
        modal:instantiate()
        modal.amountEntry = Primitives.CreateTextEntry(pad, amountEntryY, width - pad * 2, "", {})
        modal.amountEntry:initialise()
        modal.amountEntry:instantiate()
        modal.amountEntry:setOnlyNumbers(true)
        modal.amountEntry.target = modal
        modal.amountEntry.onTextChangeFunction = function(target)
            target.invalidAmount = false
            target.amountEntry:setError(false)
        end
        modal:addChild(modal.amountEntry)
        modal.reasonEntry = Primitives.CreateTextEntry(pad, reasonEntryY, width - pad * 2, "", {})
        modal.reasonEntry:initialise()
        modal.reasonEntry:instantiate()
        modal.reasonEntry.target = modal
        modal.reasonEntry.onTextChangeFunction = function(target)
            target.invalidReason = false
            target.reasonEntry:setError(false)
        end
        modal:addChild(modal.reasonEntry)
        local buttonGap = 12
        local buttonWidth = math.floor((width - pad * 2 - buttonGap) / 2)
        modal.cancelButton = Primitives.CreateButton(pad, buttonY, buttonWidth, Metrics.ControlHeight, text("Action_Cancel"), modal, function(target)
            target:close()
        end, "muted")
        modal.cancelButton:initialise()
        modal.cancelButton:instantiate()
        modal:addChild(modal.cancelButton)
        modal.confirmButton = Primitives.CreateButton(pad + buttonWidth + buttonGap, buttonY, buttonWidth, Metrics.ControlHeight,
            text(operation == "add" and "AccountAdmin_Increase" or "AccountAdmin_Decrease"), modal, function(target)
                target:submit()
            end, operation == "add" and "success" or "danger")
        modal.confirmButton:initialise()
        modal.confirmButton:instantiate()
        modal:addChild(modal.confirmButton)
        modal.playerY = playerY
        modal.balanceY = balanceY
        modal.amountLabelY = amountLabelY
        modal.reasonLabelY = reasonLabelY
        modal.errorY = errorY
        local originalRender = modal.render
        modal.render = function(panel)
            if originalRender ~= nil then
                originalRender(panel)
            end
            panel:drawText(Primitives.FitText(text("AccountAdmin_Player") .. ": " .. panel.playerName, UIFont.Small, panel.width - 48),
                pad, panel.playerY, Colors.Text.r, Colors.Text.g, Colors.Text.b, 1, UIFont.Small)
            local balanceLabel = text("AccountAdmin_Balance") .. ":"
            panel:drawText(balanceLabel, pad, panel.balanceY, currencyColor.r, currencyColor.g, currencyColor.b, 1, UIFont.Small)
            local balanceValueX=pad+measureText(UIFont.Small,balanceLabel)+6
            if GROWTH_CURRENCY[selectedCurrency] then
                panel:drawText(tostring(panel.expectedBalance),balanceValueX,panel.balanceY,
                    currencyColor.r,currencyColor.g,currencyColor.b,1,UIFont.Small)
            else
                Primitives.DrawCurrencyValue(panel,panel.expectedBalance,balanceValueX,panel.balanceY,{
                    currency=root.currency,color=currencyColor,font=UIFont.Small,
                })
            end
            panel:drawText(text("AccountAdmin_Adjust"), pad, panel.amountLabelY, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            panel:drawText(Primitives.FitText(text("AccountAdmin_Reason"), UIFont.Small, panel.width-pad*2),
                pad, panel.reasonLabelY, Colors.TextMuted.r, Colors.TextMuted.g, Colors.TextMuted.b, 1, UIFont.Small)
            if panel.invalidAmount == true then
                panel:drawText(Primitives.FitText(text("AdminBalanceInvalid"), UIFont.Small, panel.width - 48),
                    pad, panel.errorY, Colors.Danger.r, Colors.Danger.g, Colors.Danger.b, 1, UIFont.Small)
            elseif panel.invalidReason == true then
                panel:drawText(Primitives.FitText(text("AdminReasonInvalid"), UIFont.Small, panel.width-pad*2),
                    pad, panel.errorY, Colors.Danger.r, Colors.Danger.g, Colors.Danger.b, 1, UIFont.Small)
            end
        end
        self.adjustmentModal = modal
        context.modalLayer.Open(modal, self)
        return true
    end

    function root:activate(params)
        self.active = true
        self.authorized = isStrictAdmin(context.player)
        self.multiplayer = isMultiplayerClient()
        self.adjustmentRequestPending = false
        self.accountList.selected = -1
        self:setVisible(true)
        self.refreshButton:setEnable(self.authorized == true and self.multiplayer == true)
        self.exportButton:setEnable(self.authorized == true and self.multiplayer == true)
        self.marketFlowButton:setEnable(self.authorized == true and self.multiplayer == true)
        self:requestOfficialDirectory()
        if self.authorized and self.multiplayer then
            context.actions.Send("RequestAdminAccounts", {})
        end
        self:refresh({ full = true })
    end

    function root:deactivate()
        self.active = false
        self:cancelDirectoryWait()
        self:closeAdjustmentModal()
        self:closeAccountFlowModal()
        self:setVisible(false)
    end

    function root:refresh(domains)
        if type(domains) == "table" and domains.adminAccounts == true then
            self.adjustmentRequestPending = false
        end
        if type(domains)=="table" and domains[isMew and "mewLedger" or "adminAccountFlow"]==true then
            self:applyAccountFlowPage(isMew and YeseMarket.MewLedgerPage or YeseMarket.AdminAccountFlowPage)
        end
        if isMew then
            local result=YeseMarket.MewCurrencyResult
            if result and result.token==self.adjustmentToken then
                self.adjustmentRequestPending=false;self.adjustmentToken=nil
                self.adjustmentStatus=rawText(result.key or "MewInvalid")
            end
        end
        self.snapshot = context.store.Snapshot(context.player)
        self.sourceRows = accountRows(self.snapshot)
        local directoryChanged = self:refreshDirectory()
        if directoryChanged == true and self.directoryWaitActive == true then
            self:cancelDirectoryWait()
        end
        self:rebuildList()
    end

    function root:relayout(rect)
        rect = rect or { x = 0, y = 0, w = self.width, h = self.height }
        self:setX(rect.x)
        self:setY(rect.y)
        self:setWidth(math.max(1, rect.w))
        self:setHeight(math.max(1, rect.h))
        local gap = 12
        local top = Metrics.PageTitleHeight + Metrics.SmallFontHeight + 8
        local toolbarHeight = Metrics.FormControlHeight
        local toolbarWidth = self.width
        local bodyY = top + toolbarHeight * 2 + gap * 2
        local secondRowY=top+toolbarHeight+gap
        local flowWidth=math.min(toolbarWidth,measureText(UIFont.Small,Flow.text("MarketFlowTitle"))+28)
        local flowX=0
        if self.currencyButtons then
            flowX=toolbarWidth-flowWidth
            local width=math.max(1,math.floor((flowX-3*gap)/3))
            width=math.min(126,width)
            for index,button in ipairs(self.currencyButtons) do
                Theme.setBounds(button,(index-1)*(width+gap),secondRowY,width,toolbarHeight)
            end
        end
        Theme.setBounds(self.marketFlowButton,flowX,secondRowY,flowWidth,toolbarHeight)
        local refreshWidth = math.min(92, math.max(48, math.floor(toolbarWidth * 0.18)))
        local onlineWidth = math.min(92, math.max(48, math.floor(toolbarWidth * 0.18)))
        local exportWidth = 120
        local searchWidth = math.max(1, toolbarWidth - exportWidth - onlineWidth - refreshWidth - gap * 3)
        self.searchBox:setX(0)
        self.searchBox:setY(top)
        self.searchBox:setWidth(searchWidth)
        self.searchBox:setHeight(toolbarHeight)
        self.onlineButton:setX(searchWidth + gap)
        self.onlineButton:setY(top)
        self.onlineButton:setWidth(onlineWidth)
        self.onlineButton:setHeight(toolbarHeight)
        self.exportButton:setX(searchWidth + gap + onlineWidth + gap)
        self.exportButton:setY(top)
        self.exportButton:setWidth(exportWidth)
        self.exportButton:setHeight(toolbarHeight)
        self.refreshButton:setX(toolbarWidth - refreshWidth)
        self.refreshButton:setY(top)
        self.refreshButton:setWidth(refreshWidth)
        self.refreshButton:setHeight(toolbarHeight)

        self.listCard:setX(0)
        self.listCard:setY(bodyY)
        self.listCard:setWidth(self.width)
        self.listCard:setHeight(math.max(1, self.height - bodyY))

        self.accountList:setX(TABLE_CARD_PADDING)
        self.accountList:setY(self.tableListY)
        self.accountList:setWidth(math.max(1, self.listCard.width - TABLE_CARD_PADDING * 2))
        self.accountList:setHeight(math.max(1, self.listCard.height - self.tableListY - TABLE_CARD_PADDING))
        self.accountColumns = Primitives.ResolveTableColumns(self.accountList.width, ACCOUNT_COLUMN_SPECS, accountColumnOptions)
    end

    function root:destroy()
        self:deactivate()
        context.modalLayer.CloseOwner(self)
        self:clearChildren()
        self.sourceRows = {}
        self.directory = {}
        self.directorySignature = ""
    end

    function root:prerender()
        self:pollDirectoryWait()
        local currentSearch = tostring(self.searchBox and self.searchBox:getText() or "")
        if currentSearch ~= tostring(self.lastSearchText or "") then
            self.lastSearchText = currentSearch
            self:rebuildList()
        end
        if self.background then
            ISPanel.prerender(self)
        end
    end

    function root:render()
        local titleY = Metrics.PageHeadingY
        local subtitleY = Metrics.PageNoteY
        local statusY = subtitleY + Metrics.SmallFontHeight + 2
        self.context.theme.DrawPageHeading(self,text("AccountAdmin_Title"),{color=currencyColor})
        self.context.theme.DrawPageNote(self,text("AccountAdmin_SearchHint"))
        if self.authorized ~= true then
            self:drawText(text("AdminOnly"), 0, statusY, Colors.Danger.r, Colors.Danger.g, Colors.Danger.b, 1, UIFont.Small)
            return
        end
        if self.multiplayer ~= true then
            self:drawText(text("AccountAdmin_UnavailableSP"), 0, statusY, Colors.Danger.r, Colors.Danger.g, Colors.Danger.b, 1, UIFont.Small)
        elseif self.adjustmentStatus then
            self:drawText(Primitives.FitText(self.adjustmentStatus,UIFont.Small,self.width),0,statusY,Colors.Action.r,Colors.Action.g,Colors.Action.b,1,UIFont.Small)
        end
    end

    root:buildControls()
    return root
end

Registry.Register(PAGE_ID, function(context) return createPage(context,"winter") end)
Registry.Register("mewManage", function(context) return createPage(context,"mew") end)

return createPage
