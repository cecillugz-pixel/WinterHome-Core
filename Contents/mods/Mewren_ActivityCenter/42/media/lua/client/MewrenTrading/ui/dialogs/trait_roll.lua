require "ISUI/ISPanel"
require "ISUI/ISLabel"
require "ISUI/ISImage"
require "ISUI/ISRichTextPanel"
require "MewrenTrading/trait_rules"

YeseMarket = YeseMarket or {}

local Dialog = {}
YeseMarket.DialogTraitRoll = Dialog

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

local function definitionValue(definition, getter)
    if definition == nil then return nil end
    local ok, value = pcall(getter, definition)
    if ok then return value end
    return nil
end

local function usableDisplayText(value, id)
    value = tostring(value or "")
    return value ~= "" and value ~= id
        and string.sub(value, 1, 3) ~= "UI_"
        and string.sub(value, 1, 5) ~= "IGUI_"
end

local function localizedTrait(context, row)
    local unknownName = tx(context, "TraitUnknownName")
    local unavailableDescription = tx(context, "TraitDescriptionUnavailable")
    if type(row) ~= "table" then
        return { displayName = unknownName, name = unknownName, description = unavailableDescription, texture = nil, definition = nil }
    end
    local id = tostring(row.id or "")
    local definition = nil
    local traits = YeseMarket.Traits
    if id ~= "" and traits ~= nil and traits.ResolveTrait ~= nil then
        local ok, value = pcall(traits.ResolveTrait, id)
        if ok then definition = value end
    end
    local name = definitionValue(definition, function(value) return value:getLabel() end)
    if not usableDisplayText(name, id) then
        name = definitionValue(definition, function(value) return value:getUIName() end)
    end
    if not usableDisplayText(name, id) then name = row.displayName end
    if not usableDisplayText(name, id) then name = row.name end
    if not usableDisplayText(name, id) then name = row.label end
    name = usableDisplayText(name, id) and tostring(name) or unknownName
    local description = definitionValue(definition, function(value) return value:getDescription() end)
    if not usableDisplayText(description, id) then description = row.description end
    if not usableDisplayText(description, id) then description = row.desc end
    description = usableDisplayText(description, id) and tostring(description) or unavailableDescription
    local texture = definitionValue(definition, function(value) return value:getTexture() end)
    local result = {}
    for key, value in pairs(row) do result[key] = value end
    result.displayName = name
    result.name = name
    result.description = description
    result.definition = definition
    result.texture = texture
    return result
end

Dialog.ResolveTraitDisplay = localizedTrait

local function escapeRichText(value)
    local text = tostring(value or "")
    text = string.gsub(text, "<", "&lt;")
    text = string.gsub(text, ">", "&gt;")
    return text
end

local function textWidth(font, value)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return 0 end
    return manager:MeasureStringX(font or UIFont.Small, tostring(value or ""))
end

local TraitRollModal = ISPanel:derive("YeseMarketDialogTraitRoll")

function TraitRollModal:new(context, owner, payload)
    local metrics = context.theme.Metrics
    local width = 420
    local height = math.max(300,
        metrics.ModalHeaderHeight + math.max(42, metrics.MediumFontHeight) + metrics.SmallFontHeight
            + metrics.ControlHeight + 158)
    local x, y = 80, 80
    if getCore ~= nil and getCore() ~= nil then
        x = math.max(0, math.floor((getCore():getScreenWidth() - width) / 2))
        y = math.max(0, math.floor((getCore():getScreenHeight() - height) / 2))
    end
    local o = ISPanel.new(self, x, y, width, height)
    o.context = context
    o.ownerPage = owner
    o.payload = payload or {}
    o.nonce = tostring(o.payload.nonce or "")
    o.price = math.max(0, math.floor(tonumber(o.payload.price) or 0))
    o.handled = false
    o.traitDisplay = localizedTrait(context, o.payload.trait)
    o.controls = {}
    o.background = false
    o.border = false
    return o
end

function TraitRollModal:initialise()
    ISPanel.initialise(self)
    self:instantiate()
    local primitives = self.context and self.context.primitives
    if primitives == nil then return end
    local metrics = self.context.theme.Metrics
    self.controls.shell = primitives.CreateModal(0, 0, self.width, self.height, { title = tx(self.context, "Trait_ResultPending") })
    self.controls.shell:initialise(); self:addChild(self.controls.shell)
    local buttonY = self.height - metrics.ControlHeight - 20
    local buttonGap = 7
    local buttonWidth = math.floor((self.width - 44 - buttonGap * 2) / 3)
    self.controls.confirm = primitives.CreateButton(22, buttonY, buttonWidth, metrics.ControlHeight, tx(self.context, "Trait_Confirm"), self, self.confirm, "primary")
    self.controls.confirm:initialise(); self:addChild(self.controls.confirm)
    self.controls.reroll = primitives.CreateButton(22 + buttonWidth + buttonGap, buttonY, buttonWidth, metrics.ControlHeight, tx(self.context, "Trait_Reroll"), self, self.reroll, "action")
    self.controls.reroll:initialise(); self:addChild(self.controls.reroll)
    local cancelX = 22 + (buttonWidth + buttonGap) * 2
    self.controls.cancel = primitives.CreateButton(cancelX, buttonY, self.width - 22 - cancelX, metrics.ControlHeight, tx(self.context, "Common_Cancel"), self, self.cancel, "danger")
    self.controls.cancel:initialise(); self:addChild(self.controls.cancel)
    local trait = self.traitDisplay
    local name = tostring(trait.displayName or tx(self.context, "TraitUnknownName"))
    local description = escapeRichText(trait.description or tx(self.context, "TraitDescriptionUnavailable"))
    local iconY = metrics.ModalHeaderHeight + 16
    local nameX = 28
    if trait.texture ~= nil then
        self.controls.icon = ISImage:new(28, iconY, 42, 42, trait.texture)
        self.controls.icon.autoScale = true
        self.controls.icon:initialise(); self:addChild(self.controls.icon)
        nameX = 82
    end
    local nameY = iconY + math.max(0, math.floor((42 - metrics.MediumFontHeight) / 2))
    self.controls.name = ISLabel:new(nameX, nameY, metrics.MediumFontHeight, name, 0.9, 0.94, 0.99, 1, UIFont.Medium, true)
    self.controls.name:initialise(); self:addChild(self.controls.name)
    self.costX = 28
    self.costY = iconY + math.max(42, metrics.MediumFontHeight) + 8
    local descriptionY = self.costY + metrics.SmallFontHeight + 12
    self.controls.description = ISRichTextPanel:new(28, descriptionY, self.width - 56,
        math.max(1, buttonY - descriptionY - 12))
    self.controls.description:initialise()
    self.controls.description:instantiate()
    self.controls.description.background = false
    self.controls.description.border = false
    self.controls.description.autosetheight = false
    self.controls.description.clip = true
    self.controls.description.defaultFont = UIFont.Small
    self.controls.description:setMargins(0, 0, 12, 0)
    self.controls.description:addScrollBars()
    self.controls.description:setText(description)
    self.controls.description:paginate()
    self.controls.description:setYScroll(0)
    self:addChild(self.controls.description)
    local enabled = self.nonce ~= ""
    self.controls.confirm:setEnable(enabled); self.controls.reroll:setEnable(enabled)
end

function TraitRollModal:render()
    ISPanel.render(self)
    local primitives = self.context and self.context.primitives
    if self.price > 0 and primitives ~= nil and primitives.DrawCurrencyValue ~= nil then
        local colors = self.context.theme.Colors
        local label = tx(self.context, "Trait_RollCost", "")
        local x = self.costX or 28
        local y = self.costY or 105
        self:drawText(label, x, y, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, colors.TextMuted.a or 1, UIFont.Small)
        primitives.DrawCurrencyValue(self, self.price, x + textWidth(UIFont.Small, label) + 4, y, {
            font = UIFont.Small,
            color = colors.Currency,
            iconSize = 14,
            gap = 3,
        })
    end
end

function TraitRollModal:send(command)
    if self.nonce == "" then return false end
    local actions = self.context and self.context.actions
    if actions == nil then return false end
    return actions.Send(command, { nonce = self.nonce }) == true
end

function TraitRollModal:setActionsEnabled(enabled)
    if self.controls.confirm ~= nil then self.controls.confirm:setEnable(enabled == true) end
    if self.controls.reroll ~= nil then self.controls.reroll:setEnable(enabled == true) end
    if self.controls.cancel ~= nil then self.controls.cancel:setEnable(enabled == true) end
end

function TraitRollModal:releaseOwnerReference()
    if self.ownerPage ~= nil and self.ownerPage.activeTraitRollModal == self then
        self.ownerPage.activeTraitRollModal = nil
    end
end

function TraitRollModal:finish()
    self.handled = true
    self:setActionsEnabled(false)
    self:releaseOwnerReference()
    if self.context ~= nil and self.context.modalLayer ~= nil then self.context.modalLayer.Close(self) end
end

function TraitRollModal:confirm()
    if self.handled then return end
    self.handled = true
    self:setActionsEnabled(false)
    if self:send("ConfirmTraitRoll") then
        self:finish()
    else
        self.handled = false
        self:setActionsEnabled(self.nonce ~= "")
    end
end

function TraitRollModal:reroll()
    if self.handled then return end
    self.handled = true
    self:setActionsEnabled(false)
    if self:send("RerollRandomTrait") then
        self:finish()
    else
        self.handled = false
        self:setActionsEnabled(self.nonce ~= "")
    end
end

function TraitRollModal:cancel()
    if self.handled then return end
    self.handled = true
    self:setActionsEnabled(false)
    self:send("CancelTraitRoll")
    self:finish()
end

function TraitRollModal:onMouseDownOutside(x, y)
    return true
end

function Dialog.Create(context, ownerPage, payload)
    local modal = TraitRollModal:new(context, ownerPage, payload)
    modal:initialise()
    return modal
end

function YeseMarket.HandleTraitRollResult(player, payload)
    local page = YeseMarket.ActiveTraitPage
    if page ~= nil and page.openRollDialog ~= nil then page:openRollDialog(payload or {}) end
end

return Dialog
