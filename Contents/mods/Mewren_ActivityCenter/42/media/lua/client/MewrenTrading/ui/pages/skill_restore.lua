require "ISUI/ISPanel"
require "MewrenTrading/ui/page_registry"
require "MewrenTrading/ui/modal_layer"

YeseMarket = YeseMarket or {}

local Page = {}

local KEYS = {
    title = "UI_YeseMarket_SkillRestore_Title",
    skills = "UI_YeseMarket_SkillRestore_Skills",
    storedXp = "UI_YeseMarket_SkillRestore_StoredXP",
    recoverableXp = "UI_YeseMarket_SkillRestore_RecoverableXP",
    storedRecipes = "UI_YeseMarket_SkillRestore_StoredRecipes",
    recoverableRecipes = "UI_YeseMarket_SkillRestore_RecoverableRecipes",
    store = "UI_YeseMarket_SkillRestore_Store",
    storeConfirmTitle = "UI_YeseMarket_SkillRestore_StoreConfirmTitle",
    storeConfirmBody = "UI_YeseMarket_SkillRestore_StoreConfirmBody",
    storeConfirmAction = "UI_YeseMarket_SkillRestore_StoreConfirmAction",
    restore = "UI_YeseMarket_SkillRestore_Restore",
    serverPrice = "UI_YeseMarket_SkillRestore_ServerPrice",
    listSkill = "UI_YeseMarket_SkillRestore_ListSkill",
    listLevel = "UI_YeseMarket_SkillRestore_ListLevel",
    listTotalXp = "UI_YeseMarket_SkillRestore_ListTotalXP",
    listRecoverableXp = "UI_YeseMarket_SkillRestore_ListRecoverableXP",
}

local function text(root, key, ...)
    local context = root.context or {}
    local translator = context.text
    local suffix = string.gsub(tostring(key or ""), "^UI_YeseMarket_", "")
    if translator then
        local ok, value = pcall(translator, suffix, ...)
        value = ok and tostring(value or "") or ""
        if value ~= "" and value ~= suffix and value ~= "IGUI_YeseMarket_" .. suffix then
            return value
        end
        if suffix ~= "State_ContentUnavailable" then
            local fallbackOk, fallback = pcall(translator, "State_ContentUnavailable")
            fallback = fallbackOk and tostring(fallback or "") or ""
            if fallback ~= "" and fallback ~= "State_ContentUnavailable" and fallback ~= "IGUI_YeseMarket_State_ContentUnavailable" then
                return fallback
            end
        end
    end
    return ""
end

local function number(value)
    local parsed = tonumber(value)
    if parsed == nil then
        return 0
    end
    return math.max(0, math.floor(parsed + 0.5))
end

local function restorePrice()
    local constants = YeseMarket.Const or {}
    return number(constants.SKILL_RESTORE_COST)
end

local function addChild(parent, child)
    child:initialise()
    child:instantiate()
    parent:addChild(child)
    return child
end

local function currentLevel(root, row)
    local player = root.context and root.context.player or nil
    if player == nil or Perks == nil or Perks.FromString == nil then
        return number(row.level)
    end
    local id = tostring(row.id or "")
    local perk = Perks.FromString(id)
    if perk == nil then
        return number(row.level)
    end
    local beyondTen = BeyondTen
    if type(beyondTen) == "table" and type(beyondTen.GetEffectiveLevel) == "function" then
        local ok, level = pcall(function()
            return beyondTen.GetEffectiveLevel(player, perk)
        end)
        if ok and tonumber(level) ~= nil then
            return math.max(0, math.floor(tonumber(level) or 0))
        end
    end
    if player.getPerkLevel == nil then
        return number(row.level)
    end
    local ok, level = pcall(function()
        return player:getPerkLevel(perk)
    end)
    if ok then
        return number(level)
    end
    return number(row.level)
end

local function skillDisplayName(root, row)
    row = type(row) == "table" and row or {}
    local id = tostring(row.id or "")
    local perk = nil
    if id ~= "" and Perks ~= nil and Perks.FromString ~= nil then
        local ok, value = pcall(function()
            return Perks.FromString(id)
        end)
        if ok then
            perk = value
        end
    end
    if perk ~= nil and PerkFactory ~= nil then
        local perkDef = nil
        if PerkFactory.getPerk ~= nil then
            local ok, value = pcall(function()
                return PerkFactory.getPerk(perk)
            end)
            if ok then
                perkDef = value
            end
        end
        if perkDef ~= nil and perkDef.getName ~= nil then
            local ok, value = pcall(function()
                return perkDef:getName()
            end)
            if ok and value ~= nil and tostring(value) ~= "" then
                return tostring(value)
            end
        end
        if PerkFactory.getPerkName ~= nil then
            local ok, value = pcall(function()
                return PerkFactory.getPerkName(perk)
            end)
            if ok and value ~= nil and tostring(value) ~= "" then
                return tostring(value)
            end
        end
    end
    return text(root, "SkillRestore_UnknownSkill")
end

local SKILL_TABLE_SPECS = {
    { key = "skill", minWidth = 112, weight = 34, leftPadding = 0 },
    { key = "level", minWidth = 60, weight = 18 },
    { key = "totalXp", minWidth = 78, weight = 24 },
    { key = "recoverableXp", minWidth = 78, weight = 24 },
}

local function drawSkillRow(list, y, item, alt)
    local row = item.item or {}
    local theme = list.page.context.theme
    local colors = theme.Colors
    local primitives = list.page.context.primitives
    local layout = list.tableColumns
    if layout == nil or layout.valid ~= true then
        return y + list.itemheight
    end
    local columns = layout.byKey
    if list.selected == item.index then
        theme.DrawRoundedSurface(list, 2, y + 2, math.max(0, list.width - 4), math.max(0, list.itemheight - 4), {
            fill = colors.Selection,
            border = colors.Action,
            radius = 6,
        })
    else
        list:drawRect(8, y + list.itemheight - 1, math.max(0, list.width - 16), 1, 0.28, colors.BorderSoft.r, colors.BorderSoft.g, colors.BorderSoft.b)
    end
    local font = UIFont.Small
    local textManager = getTextManager()
    local fontHeight = textManager:getFontHeight(font)
    local textY = primitives.TableContentY(y, list.itemheight, fontHeight)
    local skillCell = columns.skill
    local skillWidth = math.max(0, skillCell.contentRight - skillCell.contentLeft)
    local skillFullName = row.displayName or text(list.page, "SkillRestore_UnknownSkill")
    local skillText = primitives.FitText(skillFullName, font, skillWidth)
    primitives.SetRowTooltip(item, skillFullName, skillText)
    local skillTextWidth = textManager:MeasureStringX(font, skillText)
    local skillTextX = primitives.TableContentX(skillCell, skillTextWidth, "left")
    list:drawText(skillText, skillTextX, textY, colors.Text.r, colors.Text.g, colors.Text.b, 1, font)

    local values = {
        { key = "level", value = row.currentLevel or 0, color = colors.TextMuted },
        { key = "totalXp", value = number(row.totalXp), color = colors.Success },
        { key = "recoverableXp", value = number(row.remainingXp), color = colors.Action },
    }
    for _, content in ipairs(values) do
        local cell = columns[content.key]
        local cellWidth = math.max(0, cell.contentRight - cell.contentLeft)
        local displayValue = primitives.FitText(content.value, font, cellWidth)
        local valueWidth = textManager:MeasureStringX(font, displayValue)
        local valueX = primitives.TableContentX(cell, valueWidth, "center")
        list:drawText(displayValue, valueX, textY, content.color.r, content.color.g, content.color.b, 1, font)
    end
    return y + list.itemheight
end

-- 存储/恢复按钮防抖：点击即锁一小段时间（大于服务端 200ms 命令节流），
-- 锁内两个按钮都禁用，防止连点重复发命令；锁到期在 prerender 里恢复。
local ACTION_LOCK_MS = 1000

local function actionLockRemaining(target)
    local lockUntil = tonumber(target and target.actionLockUntilMs) or 0
    if lockUntil <= 0 then
        return 0
    end
    local now = getTimestampMs and getTimestampMs() or 0
    return math.max(0, lockUntil - now)
end

local function lockActionButtons(target)
    if not target then
        return
    end
    local now = getTimestampMs and getTimestampMs() or 0
    target.actionLockUntilMs = now + ACTION_LOCK_MS
    if target.controls then
        if target.controls.storeButton then
            target.controls.storeButton:setEnable(false)
        end
        if target.controls.restoreButton then
            target.controls.restoreButton:setEnable(false)
        end
    end
end

local function onStore(target)
    if actionLockRemaining(target) > 0 then
        return
    end
    if target and target.openStoreConfirmModal then
        target:openStoreConfirmModal()
    end
end

local function onRestore(target)
    if actionLockRemaining(target) > 0 then
        return
    end
    lockActionButtons(target)
    local actions = target.context and target.context.actions or nil
    if actions and actions.Send then
        actions.Send("RestoreSkillPool", {})
    end
end

function Page.Create(context)
    local root = ISPanel:new(0, 0, 1, 1)
    root.context = context
    root.controls = {}
    root.rootContainer = root
    root.active = false
    root.snapshot = {}
    root.skillRestore = {}
    root.storeConfirmModal = nil
    root.background = false
    root.border = false

    function root:createChildren()
        local primitives = self.context.primitives
        local skillsCard = primitives.CreateCard(0, 0, 1, 1, { title = text(self, KEYS.skills) })
        skillsCard.page = self
        skillsCard.foundationRender = skillsCard.render
        function skillsCard:render()
            self.foundationRender(self)
            local page = self.page
            local list = page and page.controls and page.controls.skillList or nil
            if page == nil or list == nil then
                return
            end
            local theme = page.context.theme
            local colors = theme.Colors
            local layout = list.tableColumns
            if layout == nil or layout.valid ~= true then
                return
            end
            local columns = layout.byKey
            local x = list.x
            local headerY = theme.Metrics.TableHeaderHeight + 8
            local headerHeight = theme.Metrics.TableHeaderHeight
            theme.DrawRoundedSurface(self, x, headerY, list.width, headerHeight, {
                fill = colors.PanelRaised,
                alpha = 0.62,
                border = colors.BorderSoft,
                borderAlpha = 0.68,
                radius = 6,
            })
            local font = UIFont.Small
            local textManager = getTextManager()
            local textY = primitives.TableContentY(headerY, headerHeight, textManager:getFontHeight(font))
            local headers = {
                { key = "skill", value = text(page, KEYS.listSkill), align = "left" },
                { key = "level", value = text(page, KEYS.listLevel), align = "right" },
                { key = "totalXp", value = text(page, KEYS.listTotalXp), align = "right" },
                { key = "recoverableXp", value = text(page, KEYS.listRecoverableXp), align = "right" },
            }
            for _, header in ipairs(headers) do
                local cell = columns[header.key]
                local cellWidth = math.max(0, cell.contentRight - cell.contentLeft)
                local headerText = primitives.FitText(header.value, font, cellWidth)
                local textWidth = textManager:MeasureStringX(font, headerText)
                local textX = primitives.TableContentX(cell, textWidth, header.align)
                self:drawText(headerText, x + textX, textY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, font)
            end
        end
        self.controls.skillsCard = addChild(self, skillsCard)
        self.controls.skillList = addChild(self.controls.skillsCard, primitives.CreateList(10, 62, 1, 1))
        self.controls.skillList.page = self
        self.controls.skillList.itemheight = self.context.theme.Metrics.RowHeight
        self.controls.skillList.doDrawItem = drawSkillRow
        self.controls.skillList.selected = 0
        self.controls.skillList.foundationOnMouseDown = self.controls.skillList.onMouseDown
        function self.controls.skillList:onMouseDown(x, y)
            local handled = self.foundationOnMouseDown(self, x, y)
            self.selected = 0
            return handled
        end

        local priceLabel = text(self, KEYS.serverPrice, "")
        local summaryCard = primitives.CreateCard(0, 0, 1, 1, {})
        summaryCard.page = self
        summaryCard.priceLabel = priceLabel
        summaryCard.foundationRender = summaryCard.render
        function summaryCard:render()
            self.foundationRender(self)
            local page = self.page
            if page == nil then
                return
            end
            local theme = page.context.theme
            local colors = theme.Colors
            local x = 14
            local metrics = page.context.theme.Metrics
            local y = metrics.TableHeaderHeight + 12
            local width = math.max(1, self.width - 28)
            local priceLabelWidth = getTextManager():MeasureStringX(UIFont.Small, self.priceLabel)
            self:drawText(self.priceLabel, 12, 10, colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
            primitives.DrawCurrencyValue(self, restorePrice(), 16 + priceLabelWidth, 10, {
                font = UIFont.Small,
                color = colors.Currency,
                iconSize = 14,
                gap = 3,
            })
            local rows = {
                { text(page, KEYS.storedXp), number(page.skillRestore.totalSkillXp), colors.Success },
                { text(page, KEYS.recoverableXp), number(page.skillRestore.remainingSkillXp), colors.Action },
                { text(page, KEYS.storedRecipes), number(page.skillRestore.totalRecipes), colors.Currency },
                { text(page, KEYS.recoverableRecipes), number(page.skillRestore.remainingRecipes), colors.Currency },
            }
            for index, summary in ipairs(rows) do
                local rowHeight = math.max(40, metrics.MediumFontHeight + 10)
                local rowY = y + (index - 1) * (rowHeight + 8)
                theme.DrawRoundedSurface(self, x, rowY, width, rowHeight, {
                    fill = colors.PanelRaised,
                    alpha = 0.78,
                    border = colors.BorderSoft,
                    borderAlpha = 0.68,
                    radius = 6,
                })
                self:drawText(summary[1], x + 10, theme.CenterTextY(rowY, rowHeight, UIFont.Small), colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
                local value = tostring(summary[2])
                local valueWidth = getTextManager():MeasureStringX(UIFont.Medium, value)
                self:drawText(value, x + width - valueWidth - 10, theme.CenterTextY(rowY, rowHeight, UIFont.Medium), summary[3].r, summary[3].g, summary[3].b, 1, UIFont.Medium)
            end
        end
        self.controls.summaryCard = addChild(self, summaryCard)
        self.controls.storeButton = addChild(self.controls.summaryCard, primitives.CreateButton(12, 1, 1, 34, text(self, KEYS.store), self, onStore, "action"))
        self.controls.restoreButton = addChild(self.controls.summaryCard, primitives.CreateButton(12, 1, 1, 34, text(self, KEYS.restore), self, onRestore, "purchase"))
    end

    function root:prerender()
        ISPanel.prerender(self)
        local colors = self.context.theme.Colors
        if (tonumber(self.actionLockUntilMs) or 0) > 0 and actionLockRemaining(self) <= 0 then
            self.actionLockUntilMs = nil
            self:refresh({ player = true })
        end
    end

    function root:activate(params)
        self.active = true
        self:setVisible(true)
        self:refresh({ full = true })
    end

    function root:deactivate()
        self.active = false
        self:closeStoreConfirmModal()
        self:setVisible(false)
    end

    function root:closeStoreConfirmModal()
        if self.storeConfirmModal ~= nil and self.context and self.context.modalLayer then
            self.context.modalLayer.Close(self.storeConfirmModal)
        end
        self.storeConfirmModal = nil
    end

    function root:sendStoreSkillRestorePool()
        if actionLockRemaining(self) > 0 then
            return
        end
        lockActionButtons(self)
        local actions = self.context and self.context.actions or nil
        if actions and actions.Send then
            actions.Send("StoreSkillRestorePool", {})
        end
    end

    function root:openStoreConfirmModal()
        if self.storeConfirmModal ~= nil or self.context == nil or self.context.modalLayer == nil then
            return
        end
        local core = getCore and getCore() or nil
        local screenWidth = core and tonumber(core:getScreenWidth()) or 1100
        local screenHeight = core and tonumber(core:getScreenHeight()) or 720
        local metrics = self.context.theme.Metrics
        local width = math.max(1, math.min(430, screenWidth - 40))
        local height = math.max(1, math.min(screenHeight - 40,
            metrics.ModalHeaderHeight + metrics.SmallFontHeight * 4 + metrics.ControlHeight + 48))
        local modal = self.context.primitives.CreateModal(
            math.floor((screenWidth - width) / 2),
            math.floor((screenHeight - height) / 2),
            width,
            height,
            { title = text(self, KEYS.storeConfirmTitle) }
        )
        modal.context = self.context
        modal.ownerPage = self
        modal.message = text(self, KEYS.storeConfirmBody)

        function modal:close()
            self.context.modalLayer.Close(self)
            if self.ownerPage.storeConfirmModal == self then
                self.ownerPage.storeConfirmModal = nil
            end
        end

        function modal:confirm()
            local owner = self.ownerPage
            self:close()
            if owner and owner.active == true then
                owner:sendStoreSkillRestorePool()
            end
        end

        modal:initialise()
        modal:instantiate()
        local buttonWidth = math.max(1, math.floor((width - 72) / 2))
        local buttonY = height - metrics.ControlHeight - 18
        modal.confirmButton = addChild(modal, self.context.primitives.CreateButton(
            24,
            buttonY,
            buttonWidth,
            metrics.ControlHeight,
            text(self, KEYS.storeConfirmAction),
            modal,
            function(target) target:confirm() end,
            "action"
        ))
        modal.cancelButton = addChild(modal, self.context.primitives.CreateButton(
            48 + buttonWidth,
            buttonY,
            buttonWidth,
            metrics.ControlHeight,
            text(self, "UI_YeseMarket_Action_Cancel"),
            modal,
            function(target) target:close() end,
            "muted"
        ))
        local originalRender = modal.render
        function modal:render()
            originalRender(self)
            local colors = self.context.theme.Colors
            local lineY = metrics.ModalHeaderHeight + 8
            local lineHeight = getTextManager():getFontHeight(UIFont.Small) + 4
            for line in string.gmatch(tostring(self.message or ""), "[^\r\n]+") do
                self:drawText(self.context.primitives.FitText(line, UIFont.Small, self.width - 48), 24, lineY,
                    colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Small)
                lineY = lineY + lineHeight
            end
        end
        self.storeConfirmModal = modal
        if self.context.modalLayer.Open(modal, self) ~= true then
            self.storeConfirmModal = nil
        end
    end

    function root:refresh(domains)
        domains = domains or {}
        if domains.full ~= true and domains.player ~= true then
            return
        end
        local store = self.context and self.context.store or nil
        if store == nil or store.Snapshot == nil then
            self.snapshot = {}
        else
            self.snapshot = store.Snapshot(self.context.player) or {}
        end
        local playerState = self.snapshot.player or {}
        self.skillRestore = playerState.skillRestore or {}
        self.autoRecipes = number(self.skillRestore.autoRecipes)
        local skills = self.skillRestore.skills or {}
        local list = self.controls.skillList
        if list ~= nil then
            list:clear()
            list.selected = 0
            list.smoothScrollTargetY = 0
            list.smoothScrollY = 0
            list:setYScroll(0)
            for _, source in ipairs(skills) do
                local row = {
                    id = source.id,
                    name = source.name,
                    displayName = skillDisplayName(self, source),
                    level = source.level,
                    currentLevel = currentLevel(self, source),
                    totalXp = source.totalXp,
                    remainingXp = source.remainingXp,
                }
                if row.displayName ~= "" then
                    list:addItem(row.displayName, row)
                end
            end
        end
        local recoverableXp = number(self.skillRestore.remainingSkillXp)
        local recoverableRecipes = number(self.skillRestore.remainingRecipes)
        local balance = number(playerState.coins)
        local price = restorePrice()
        if actionLockRemaining(self) <= 0 then
            self.controls.storeButton:setEnable(true)
            self.controls.restoreButton:setEnable(
                (recoverableXp > 0 or recoverableRecipes > 0)
                    and price > 0
                    and balance >= price
            )
        end
    end

    function root:relayout(rect)
        rect = rect or {}
        self:setX(number(rect.x))
        self:setY(number(rect.y))
        self:setWidth(math.max(1, number(rect.w or rect.width)))
        self:setHeight(math.max(1, number(rect.h or rect.height)))

        local gap = self.context.theme.Metrics.Gap or 12
        local Metrics = self.context.theme.Metrics
        local headerHeight = 8
        local availableHeight = math.max(1, self.height - headerHeight)
        local compact = self.width < 720
        local leftWidth = compact and self.width or math.floor((self.width - gap) * 0.66)
        local rightX = compact and 0 or leftWidth + gap
        local rightWidth = compact and self.width or self.width - rightX
        local skillsHeight = compact and math.floor((availableHeight - gap) * 0.54) or availableHeight
        self.controls.skillsCard:setX(0)
        self.controls.skillsCard:setY(headerHeight)
        self.controls.skillsCard:setWidth(leftWidth)
        self.controls.skillsCard:setHeight(skillsHeight)
        self.controls.skillList:setX(10)
        local skillHeaderY = Metrics.TableHeaderHeight + 8
        local skillListY = skillHeaderY + Metrics.TableHeaderHeight + 4
        self.controls.skillList:setY(skillListY)
        self.controls.skillList:setWidth(math.max(1, leftWidth - 20))
        self.controls.skillList:setHeight(math.max(1, skillsHeight - skillListY - 10))
        local scrollBarWidth = tonumber(self.context.theme.Metrics.ScrollBarWidth) or 10
        self.controls.skillList.tableColumns = self.context.primitives.ResolveTableColumns(
            self.controls.skillList.width,
            SKILL_TABLE_SPECS,
            { leftInset = 12, rightInset = scrollBarWidth + 8, gap = 8, cellPadding = 4 }
        )

        local summaryY = compact and headerHeight + skillsHeight + gap or headerHeight
        local summaryHeight = compact and math.max(1, availableHeight - skillsHeight - gap) or availableHeight
        self.controls.summaryCard:setX(rightX)
        self.controls.summaryCard:setY(summaryY)
        self.controls.summaryCard:setWidth(rightWidth)
        self.controls.summaryCard:setHeight(summaryHeight)
        local buttonWidth = math.max(1, rightWidth - 24)
        local summaryRowHeight = math.max(40, Metrics.MediumFontHeight + 10)
        local summaryRowsBottom = Metrics.TableHeaderHeight + 12 + summaryRowHeight * 4 + 8 * 3
        local buttonY = math.max(summaryRowsBottom + 10,
            summaryHeight - Metrics.ControlHeight * 2 - 8 - 12)
        self.controls.storeButton:setX(12)
        self.controls.storeButton:setY(buttonY)
        self.controls.storeButton:setWidth(buttonWidth)
        self.controls.storeButton:setHeight(Metrics.ControlHeight)
        self.controls.restoreButton:setX(12)
        self.controls.restoreButton:setY(buttonY + Metrics.ControlHeight + 8)
        self.controls.restoreButton:setWidth(buttonWidth)
        self.controls.restoreButton:setHeight(Metrics.ControlHeight)
    end

    function root:destroy()
        self:deactivate()
        self:clearChildren()
        self.controls = {}
        self.context = nil
    end

    root:initialise()
    root:instantiate()
    root:setVisible(false)
    return root
end

YeseMarket.UIPageRegistry.Register("skillRestore", Page.Create)

return Page
