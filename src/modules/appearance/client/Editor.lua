-- WinterHome Appearance Design Center: client editor UI & voice sync receiver.
-- Reuses vanilla CharacterCreationAvatar with a strictly isolated preview SurvivorDesc.
-- Never mutates the live IsoPlayer until the server confirms payment and applies changes.
if isServer() then return end

require "OptionScreens/CharacterCreationAvatar"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISComboBox"
require "ISUI/ISColorPicker"
require "ISUI/ISTextEntryBox"
require "RadioCom/ISUIRadio/ISSliderPanel"

local N = require "MewrenBandit/API"
local M = require "WinterHomeAppearance/Appearance"
local L = require "WinterHomeAppearance/Localization"
local Profile = require "MewrenCharacterPanel/MCP_ProfileData"

WinterHomeAppearanceClient = WinterHomeAppearanceClient or {}
local C = WinterHomeAppearanceClient

local P = ISPanel:derive("WinterHomeAppearanceEditor")
local active = nil

-- Two fixed spacious layout presets by screen height (no dynamic font scaling).
local PRESET_STANDARD = {
    maxW = 1180, maxH = 780, margin = 40,
    pad = 24, headerH = 88, titleY = 14, subY = 52, balY = 30, closeSize = 36,
    tabY = 104, tabH = 38, contentY = 160, labelOffset = 30, ctrlH = 38, skinH = 40,
    rowStep = 90, adminStep = 62, summaryH = 116, sumL1 = 14, sumL2 = 46, sumL3 = 82,
    footerBtnH = 40, footerPad = 18,
}
local PRESET_COMPACT = {
    maxW = 1120, maxH = 680, margin = 32,
    pad = 20, headerH = 78, titleY = 10, subY = 46, balY = 26, closeSize = 32,
    tabY = 90, tabH = 34, contentY = 138, labelOffset = 26, ctrlH = 34, skinH = 36,
    rowStep = 76, adminStep = 54, summaryH = 104, sumL1 = 10, sumL2 = 40, sumL3 = 72,
    footerBtnH = 36, footerPad = 14,
}

local function fieldLabel(field)
    return L.text("IGUI_WHAppearance_Field_" .. tostring(field))
end

local function styleDisplayName(field, style)
    if style == "" then
        return L.text("IGUI_WHAppearance_None")
    end
    local key = (field == "hairModel" and "IGUI_Hair_" or "IGUI_Beard_") .. style
    local text = getText and getText(key) or key
    if text == key then return style end
    return text
end

local function colorListWithBase(colors, baseColor)
    local out = {}
    local hasBase = false
    for _, c in ipairs(colors or {}) do
        out[#out + 1] = { r = c.r, g = c.g, b = c.b }
        if baseColor and M.same(c, baseColor) then
            hasBase = true
        end
    end
    if baseColor and not hasBase then
        table.insert(out, 1, { r = baseColor.r, g = baseColor.g, b = baseColor.b })
    end
    return out
end

local function sendToServer(player, cmd, args)
    if isClient() then
        sendClientCommand(player, M.MODULE, cmd, args or {})
    elseif WinterHomeAppearanceServer and WinterHomeAppearanceServer.Receive then
        WinterHomeAppearanceServer.Receive(M.MODULE, cmd, player, args or {})
    end
end

function P:send(cmd, extra)
    self.seq = self.seq + 1
    local args = extra or {}
    args.session = self.session
    args.npcID = self.context.npcID
    args.actionID = self.context.actionID
    args.ticket = self.context.ticket
    args.request = self.seq
    sendToServer(self.context.player, cmd, args)
    return self.seq
end

function P:closePicker()
    if self.picker then
        self.picker:setVisible(false)
        self.picker:removeFromUIManager()
        self.picker = nil
    end
end

function P:stopPreviewSound()
    if self.previewUISoundRef and self.previewUISoundRef ~= 0 then
        local sm = getSoundManager and getSoundManager()
        if sm and sm.stopUISound then
            pcall(sm.stopUISound, sm, self.previewUISoundRef)
        end
        self.previewUISoundRef = nil
    end
end

function P:cleanup(sendCancel)
    if self.cleaned then return end
    self.cleaned = true
    self.closed = true
    self:closePicker()
    self:stopPreviewSound()
    if sendCancel and not self.completed and self.context and self.context.valid then
        pcall(function() self:send("cancel") end)
    end
    if active == self then active = nil end
end

function P:removeFromUIManager()
    self:cleanup(true)
    ISPanel.removeFromUIManager(self)
end

function P:close(skipCancel)
    if self.closed then return end
    self:cleanup(not skipCancel)
    self:setVisible(false)
    ISPanel.removeFromUIManager(self)
    if self.context and self.context.finish then
        self.context.finish(self)
    end
end

function P:update()
    ISPanel.update(self)
    if self.closed then return end
    local player = self.context and self.context.player
    if not player or player:isDead() or not self.context.valid then
        self:close()
    end
end

function P:setTab(tabId)
    self.activeTab = tabId
    self:closePicker()
    for id, widgets in pairs(self.tabWidgets) do
        local vis = (id == tabId)
        for _, w in ipairs(widgets) do
            w:setVisible(vis)
        end
    end
    for id, btn in pairs(self.tabButtons) do
        if id == tabId then
            btn.backgroundColor = { r = 0.28, g = 0.23, b = 0.13, a = 0.98 }
            btn.borderColor = { r = 0.85, g = 0.70, b = 0.35, a = 1 }
        else
            btn.backgroundColor = { r = 0.12, g = 0.13, b = 0.15, a = 0.92 }
            btn.borderColor = { r = 0.28, g = 0.30, b = 0.33, a = 1 }
        end
    end
    if tabId == "body" then
        self:setZoom(false)
    elseif tabId == "hair" then
        self:setZoom(true)
    end
end

function P:setZoom(faceZoom)
    self.faceZoom = faceZoom == true
    if self.avatar and self.avatar.setFacePreview then
        self.avatar:setFacePreview(self.faceZoom)
    end
    if self.zoomButton then
        self.zoomButton:setTitle(self.faceZoom and L.text("IGUI_WHAppearance_FullBody") or L.text("IGUI_WHAppearance_FaceZoom"))
    end
end

function P:toggleZoom()
    self:setZoom(not self.faceZoom)
end

function P:syncControlsFromTarget()
    if self.hairCombo then
        for i, opt in ipairs(self.hairCombo.options) do
            if opt.data == self.target.hairModel then self.hairCombo.selected = i; break end
        end
    end
    if self.beardCombo then
        for i, opt in ipairs(self.beardCombo.options) do
            if opt.data == self.target.beardModel then self.beardCombo.selected = i; break end
        end
    end
    if self.hairColorBtn then
        local c = self.target.hairColor
        self.hairColorBtn.backgroundColor = { r = c.r, g = c.g, b = c.b, a = 1 }
    end
    if self.beardColorBtn then
        local hasBeard = (not self.base.female) and self.target.beardModel ~= ""
        local c = self.target.beardColor
        self.beardColorBtn:setEnable(hasBeard and not self.submitting)
        self.beardColorBtn:setTitle(hasBeard and L.text("IGUI_WHAppearance_PickColor") or L.text("IGUI_WHAppearance_ColorDisabled"))
        if hasBeard then
            self.beardColorBtn.backgroundColor = { r = c.r, g = c.g, b = c.b, a = 1 }
        else
            self.beardColorBtn.backgroundColor = { r = 0.18, g = 0.18, b = 0.19, a = 0.8 }
        end
    end
    if self.skinButtons then
        for idx, btn in pairs(self.skinButtons) do
            if idx == self.target.skinIndex then
                btn.borderColor = { r = 0.96, g = 0.80, b = 0.35, a = 1 }
            else
                btn.borderColor = { r = 0.30, g = 0.32, b = 0.35, a = 1 }
            end
        end
    end
    if self.bodyHairBtn then
        local on = self.target.bodyHair == 0
        self.bodyHairBtn:setTitle(on and L.text("IGUI_WHAppearance_Enabled") or L.text("IGUI_WHAppearance_Disabled"))
        self.bodyHairBtn.backgroundColor = on and { r = 0.24, g = 0.34, b = 0.22, a = 0.95 } or { r = 0.16, g = 0.17, b = 0.19, a = 0.95 }
    end
    if self.hairStubbleBtn then
        local on = self.target.hairStubble == true
        self.hairStubbleBtn:setTitle(on and L.text("IGUI_WHAppearance_Enabled") or L.text("IGUI_WHAppearance_Disabled"))
        self.hairStubbleBtn.backgroundColor = on and { r = 0.24, g = 0.34, b = 0.22, a = 0.95 } or { r = 0.16, g = 0.17, b = 0.19, a = 0.95 }
    end
    if self.beardStubbleBtn then
        local on = self.target.beardStubble == true
        self.beardStubbleBtn:setTitle(on and L.text("IGUI_WHAppearance_Enabled") or L.text("IGUI_WHAppearance_Disabled"))
        self.beardStubbleBtn.backgroundColor = on and { r = 0.24, g = 0.34, b = 0.22, a = 0.95 } or { r = 0.16, g = 0.17, b = 0.19, a = 0.95 }
    end
    if self.voiceCombo then
        for i, opt in ipairs(self.voiceCombo.options) do
            if opt.data and opt.data.prefix == self.target.voiceStyle.prefix and opt.data.type == self.target.voiceStyle.type then
                self.voiceCombo.selected = i
                break
            end
        end
    end
    if self.voicePitchSlider and self.voicePitchSlider.setCurrentValue then
        self.updatingSlider = true
        self.voicePitchSlider:setCurrentValue(self.target.voicePitch, true)
        self.updatingSlider = false
    end
end

function P:refresh()
    if self.submitting then return end
    self.confirmId = nil
    M.preview(self.descriptor, self.target, self.base, self.customSkinTextureName)
    self.avatar:setSurvivorDesc(self.descriptor)
    self:syncControlsFromTarget()

    local delta = M.delta(self.base, self.target)
    local q, err = M.quote(self.base, delta, self.catalog, self.prices)
    self.currentQuote = q
    self.estimate = q and q.total or nil
    self.changedMap = q and q.changes or {}
    self.hasAnyChange = q ~= nil and M.hasChanges(q.changes)

    if err then
        self.message = L.errorText(err)
        self.messageIsError = true
    elseif self.hasAnyChange and self.estimate and self.balance < self.estimate then
        self.message = L.errorText("insufficient")
        self.messageIsError = true
    else
        self.message = nil
        self.messageIsError = false
    end

    local canConfirm = self.hasAnyChange and self.estimate ~= nil and self.balance >= self.estimate and not self.submitting
    if self.confirmButton then
        self.confirmButton:setEnable(canConfirm)
        if self.estimate and self.estimate > 0 then
            self.confirmButton:setTitle(L.text("IGUI_WHAppearance_ConfirmPay") .. " (" .. tostring(self.estimate) .. ")")
        else
            self.confirmButton:setTitle(L.text("IGUI_WHAppearance_ConfirmFree"))
        end
    end
    if self.resetButton then
        self.resetButton:setEnable(self.hasAnyChange and not self.submitting)
    end
end

function P:onStyleChanged(combo)
    if self.submitting then self:syncControlsFromTarget(); return end
    local val = combo:getOptionData(combo.selected)
    self.target[combo.field] = val
    if combo.field == "beardModel" and val == "" then
        self.target.beardColor = M.color(self.base.beardColor)
    end
    self:refresh()
end

function P:onPickColor(button)
    if self.submitting then return end
    self:closePicker()
    local field = button.field
    if field == "beardColor" and (self.base.female or self.target.beardModel == "") then return end
    local colors = colorListWithBase(self.catalog.colors, self.base[field])
    if #colors == 0 then return end

    local picker = ISColorPicker:new(button:getAbsoluteX(), button:getAbsoluteY() + button.height, nil)
    picker:initialise()
    picker.keepOnScreen = true
    picker.pickedTarget = self
    picker:setColors(colors, math.min(10, #colors), math.ceil(#colors / 10))
    picker:setPickedFunc(function(owner, color)
        if owner.closed or owner.submitting then return end
        local c = M.color({ r = color.r, g = color.g, b = color.b })
        if not c then return end
        owner.target[field] = c
        owner:refresh()
    end)
    local cur = self.target[field]
    picker:setInitialColor(ColorInfo.new(cur.r, cur.g, cur.b, 1))
    self.picker = picker
    picker:addToUIManager()
    picker:setVisible(true)
    picker:setCapture(true)
end

function P:onSkinPicked(button)
    if self.submitting then return end
    self.target.skinIndex = button.skinIndex
    self:refresh()
end

function P:onToggleBodyHair()
    if self.submitting or self.base.female then return end
    self.target.bodyHair = (self.target.bodyHair == 0) and -1 or 0
    self:refresh()
end

function P:onToggleHairStubble()
    if self.submitting then return end
    self.target.hairStubble = not (self.target.hairStubble == true)
    self:refresh()
end

function P:onToggleBeardStubble()
    if self.submitting or self.base.female then return end
    self.target.beardStubble = not (self.target.beardStubble == true)
    self:refresh()
end

function P:onVoiceStyleChanged(combo)
    if self.submitting then self:syncControlsFromTarget(); return end
    local data = combo:getOptionData(combo.selected)
    if data then
        self.target.voiceStyle = { prefix = data.prefix, type = data.type }
        self:refresh()
    end
end

function P:onVoicePitchChanged(value)
    if self.updatingSlider then return end
    if self.submitting then self:syncControlsFromTarget(); return end
    local p = M.pitch(value)
    if p == nil then return end
    if p < M.MIN_VOICE_PITCH then p = M.MIN_VOICE_PITCH end
    if p > M.MAX_VOICE_PITCH then p = M.MAX_VOICE_PITCH end
    self.target.voicePitch = p
    self:refresh()
end

-- Uses SoundManager's built-in UI emitter (playUISound + getUIEmitter:setParameterValueByName
-- + stopUISound): 100% local (zero MP world-sound broadcast) and zero emitter allocation/leak.
function P:onTestVoice()
    self:stopPreviewSound()
    local sm = getSoundManager and getSoundManager()
    if not sm or not sm.playUISound then return end
    local vs = self.target.voiceStyle or {}
    local prefix = vs.prefix or (self.base.female and "VoiceFemale" or "VoiceMale")
    local vtype = tonumber(vs.type) or 0
    local vpitch = tonumber(self.target.voicePitch) or 0
    local soundName = prefix .. "Shout"

    local ok, ref = pcall(sm.playUISound, sm, soundName)
    if ok and ref and ref ~= 0 then
        self.previewUISoundRef = ref
        if sm.getUIEmitter then
            pcall(function()
                local uiEmitter = sm:getUIEmitter()
                if uiEmitter and uiEmitter.setParameterValueByName then
                    uiEmitter:setParameterValueByName(ref, "CharacterVoiceType", vtype)
                    uiEmitter:setParameterValueByName(ref, "CharacterVoicePitch", vpitch)
                end
            end)
        end
    end
end

function P:onReset()
    if self.submitting then return end
    self:closePicker()
    self.target = M.copy(self.base)
    self:refresh()
end

function P:onConfirm()
    if self.submitting or not self.hasAnyChange or not self.currentQuote then return end
    if self.balance < (self.estimate or 0) then
        self.message = L.errorText("insufficient")
        self.messageIsError = true
        return
    end
    self:closePicker()
    self.submitting = true
    self.confirmId = self.confirmId or (getRandomUUID and getRandomUUID() or tostring(getTimestampMs and getTimestampMs() or 1))
    self.confirmButton:setEnable(false)
    self.resetButton:setEnable(false)
    if self.beardColorBtn then self.beardColorBtn:setEnable(false) end
    self.message = L.text("IGUI_WHAppearance_Submitting")
    self.messageIsError = false

    self:send("confirm", {
        delta = M.delta(self.base, self.target),
        expectedTotal = self.estimate,
        confirmId = self.confirmId,
    })
end

function P:onAdminSavePrices()
    if self.submitting then return end
    local raw = {}
    for _, field in ipairs(M.fields) do
        local box = self.adminPriceInputs and self.adminPriceInputs[field]
        if box then
            local n = tonumber(box:getText())
            if not n or n ~= math.floor(n) or n < 0 or n > M.MAX_PRICE then
                self.message = L.errorText("invalid_price")
                self.messageIsError = true
                return
            end
            raw[field] = n
        end
    end
    self:send("setPrices", { prices = raw })
end

function P:onAdminResetPrices()
    if self.submitting then return end
    self:send("resetPrices", {})
end

function P:registerTabWidget(tabId, widget)
    self.tabWidgets[tabId] = self.tabWidgets[tabId] or {}
    self.tabWidgets[tabId][#self.tabWidgets[tabId] + 1] = widget
    self:addChild(widget)
end

function P:createChildren()
    ISPanel.createChildren(self)
    local G = self.preset or PRESET_STANDARD
    local w, h = self.width, self.height
    local leftW = math.floor(w * 0.40)
    local rx = leftW + G.pad
    local rw = w - rx - G.pad
    local footerY = h - G.footerBtnH - G.footerPad
    local summaryY = footerY - G.summaryH - 14

    self.rightX = rx
    self.rightW = rw
    self.summaryY = summaryY

    -- Top-right Close ("X") button
    self.closeButton = ISButton:new(w - G.closeSize - 16, math.floor((G.headerH - G.closeSize) / 2), G.closeSize, G.closeSize, "X", self, function(owner) owner:close() end)
    self.closeButton:initialise()
    self.closeButton.backgroundColor = { r = 0.22, g = 0.12, b = 0.12, a = 0.92 }
    self.closeButton.backgroundColorMouseOver = { r = 0.45, g = 0.16, b = 0.16, a = 0.98 }
    self.closeButton.borderColor = { r = 0.55, g = 0.28, b = 0.28, a = 1 }
    self:addChild(self.closeButton)

    -- Left 3D Avatar Preview Panel
    local avatarW = leftW - G.pad - 8
    local zoomBtnY = footerY - G.ctrlH - 14
    local avatarH = zoomBtnY - G.tabY - 12

    self.avatar = CharacterCreationAvatar:new(G.pad, G.tabY, avatarW, avatarH)
    self.avatar:initialise()
    self:addChild(self.avatar)
    self.avatar:setSurvivorDesc(self.descriptor)
    self:setZoom(true)

    self.zoomButton = ISButton:new(G.pad, zoomBtnY, avatarW, G.ctrlH, L.text("IGUI_WHAppearance_FullBody"), self, P.toggleZoom)
    self.zoomButton:initialise()
    self.zoomButton.backgroundColor = { r = 0.14, g = 0.16, b = 0.19, a = 0.95 }
    self.zoomButton.borderColor = { r = 0.36, g = 0.40, b = 0.44, a = 1 }
    self:addChild(self.zoomButton)

    -- Right Category Tabs
    self.tabWidgets = {}
    self.tabButtons = {}
    self.tabRows = { hair = {}, body = {}, voice = {}, admin = {} }
    local tabs = {
        { id = "hair", label = L.text("IGUI_WHAppearance_Section_Hair") },
        { id = "body", label = L.text("IGUI_WHAppearance_Section_Body") },
        { id = "voice", label = L.text("IGUI_WHAppearance_Section_Voice") },
    }
    if self.isAdmin then
        tabs[#tabs + 1] = { id = "admin", label = L.text("IGUI_WHAppearance_AdminPricing") }
    end

    local tabGap = 10
    local tabW = math.floor((rw - tabGap * (#tabs - 1)) / #tabs)
    for i, tab in ipairs(tabs) do
        local tx = rx + (i - 1) * (tabW + tabGap)
        local btn = ISButton:new(tx, G.tabY, tabW, G.tabH, tab.label, self, function(owner) owner:setTab(tab.id) end)
        btn:initialise()
        self:addChild(btn)
        self.tabButtons[tab.id] = btn
    end

    -- TAB 1: Hair & Beard
    local y = G.contentY
    do
        local combo = ISComboBox:new(rx, y + G.labelOffset, rw, G.ctrlH, self, P.onStyleChanged)
        combo.field = "hairModel"
        combo:initialise()
        local found = false
        for _, style in ipairs(self.catalog.hairModel) do
            combo:addOptionWithData(styleDisplayName("hairModel", style), style)
            if style == self.base.hairModel then combo.selected = #combo.options; found = true end
        end
        if not found then
            combo:addOptionWithData(L.text("IGUI_WHAppearance_KeepCurrent"), self.base.hairModel)
            combo.selected = #combo.options
        end
        self.hairCombo = combo
        self:registerTabWidget("hair", combo)
        self.tabRows.hair[#self.tabRows.hair + 1] = { field = "hairModel", x = rx, y = y }
        y = y + G.rowStep

        local btn = ISButton:new(rx, y + G.labelOffset, rw, G.ctrlH, L.text("IGUI_WHAppearance_PickColor"), self, P.onPickColor)
        btn.field = "hairColor"
        btn:initialise()
        self.hairColorBtn = btn
        self:registerTabWidget("hair", btn)
        self.tabRows.hair[#self.tabRows.hair + 1] = { field = "hairColor", x = rx, y = y }
        y = y + G.rowStep

        if not self.base.female then
            local bCombo = ISComboBox:new(rx, y + G.labelOffset, rw, G.ctrlH, self, P.onStyleChanged)
            bCombo.field = "beardModel"
            bCombo:initialise()
            local bFound = false
            for _, style in ipairs(self.catalog.beardModel) do
                bCombo:addOptionWithData(styleDisplayName("beardModel", style), style)
                if style == self.base.beardModel then bCombo.selected = #bCombo.options; bFound = true end
            end
            if not bFound then
                bCombo:addOptionWithData(L.text("IGUI_WHAppearance_KeepCurrent"), self.base.beardModel)
                bCombo.selected = #bCombo.options
            end
            self.beardCombo = bCombo
            self:registerTabWidget("hair", bCombo)
            self.tabRows.hair[#self.tabRows.hair + 1] = { field = "beardModel", x = rx, y = y }
            y = y + G.rowStep

            local bBtn = ISButton:new(rx, y + G.labelOffset, rw, G.ctrlH, L.text("IGUI_WHAppearance_PickColor"), self, P.onPickColor)
            bBtn.field = "beardColor"
            bBtn:initialise()
            self.beardColorBtn = bBtn
            self:registerTabWidget("hair", bBtn)
            self.tabRows.hair[#self.tabRows.hair + 1] = { field = "beardColor", x = rx, y = y }
        end
    end

    -- TAB 2: Skin & Details
    y = G.contentY
    do
        self.skinButtons = {}
        local swatchCount = M.MAX_SKIN_INDEX - M.MIN_SKIN_INDEX + 1
        local swGap = 10
        local swW = math.floor((rw - swGap * (swatchCount - 1)) / swatchCount)
        for idx = M.MIN_SKIN_INDEX, M.MAX_SKIN_INDEX do
            local sx = rx + (idx - M.MIN_SKIN_INDEX) * (swW + swGap)
            local sw = M.SKIN_SWATCHES[idx] or { r = 0.8, g = 0.7, b = 0.6 }
            local sBtn = ISButton:new(sx, y + G.labelOffset, swW, G.skinH, tostring(idx + 1), self, P.onSkinPicked)
            sBtn.skinIndex = idx
            sBtn:initialise()
            sBtn.backgroundColor = { r = sw.r, g = sw.g, b = sw.b, a = 1 }
            sBtn.textColor = { r = 0.1, g = 0.1, b = 0.1, a = 1 }
            self.skinButtons[idx] = sBtn
            self:registerTabWidget("body", sBtn)
        end
        self.tabRows.body[#self.tabRows.body + 1] = { field = "skinIndex", x = rx, y = y }
        y = y + G.rowStep

        local toggleW = 200
        local hsBtn = ISButton:new(rx, y + G.labelOffset, toggleW, G.ctrlH, "", self, P.onToggleHairStubble)
        hsBtn:initialise()
        self.hairStubbleBtn = hsBtn
        self:registerTabWidget("body", hsBtn)
        self.tabRows.body[#self.tabRows.body + 1] = { field = "hairStubble", x = rx, y = y }
        y = y + G.rowStep

        if not self.base.female then
            local bsBtn = ISButton:new(rx, y + G.labelOffset, toggleW, G.ctrlH, "", self, P.onToggleBeardStubble)
            bsBtn:initialise()
            self.beardStubbleBtn = bsBtn
            self:registerTabWidget("body", bsBtn)
            self.tabRows.body[#self.tabRows.body + 1] = { field = "beardStubble", x = rx, y = y }
            y = y + G.rowStep

            local bhBtn = ISButton:new(rx, y + G.labelOffset, toggleW, G.ctrlH, "", self, P.onToggleBodyHair)
            bhBtn:initialise()
            self.bodyHairBtn = bhBtn
            self:registerTabWidget("body", bhBtn)
            self.tabRows.body[#self.tabRows.body + 1] = { field = "bodyHair", x = rx, y = y }
        end
    end

    -- TAB 3: Character Voice
    y = G.contentY
    do
        local vCombo = ISComboBox:new(rx, y + G.labelOffset, rw, G.ctrlH, self, P.onVoiceStyleChanged)
        vCombo:initialise()
        local vFound = false
        for _, vs in ipairs(self.catalog.voiceStyle or {}) do
            vCombo:addOptionWithData(vs.name, { prefix = vs.prefix, type = vs.type })
            if vs.prefix == self.base.voiceStyle.prefix and vs.type == self.base.voiceStyle.type then
                vCombo.selected = #vCombo.options
                vFound = true
            end
        end
        if not vFound then
            vCombo:addOptionWithData(L.text("IGUI_WHAppearance_KeepCurrent"), M.voiceStyle(self.base.voiceStyle))
            vCombo.selected = #vCombo.options
        end
        self.voiceCombo = vCombo
        self:registerTabWidget("voice", vCombo)
        self.tabRows.voice[#self.tabRows.voice + 1] = { field = "voiceStyle", x = rx, y = y }
        y = y + G.rowStep

        local slider = ISSliderPanel:new(rx, y + G.labelOffset + 4, rw - 96, 26, self, P.onVoicePitchChanged)
        slider:initialise()
        slider:setValues(M.MIN_VOICE_PITCH, M.MAX_VOICE_PITCH, 0.05, 0.2, true)
        slider:setCurrentValue(self.target.voicePitch, true)
        self.voicePitchSlider = slider
        self:registerTabWidget("voice", slider)
        self.tabRows.voice[#self.tabRows.voice + 1] = { field = "voicePitch", x = rx, y = y }
        y = y + G.rowStep

        local testBtn = ISButton:new(rx, y, 200, G.ctrlH, L.text("IGUI_WHAppearance_PreviewVoice"), self, P.onTestVoice)
        testBtn:initialise()
        testBtn.backgroundColor = { r = 0.16, g = 0.22, b = 0.28, a = 0.95 }
        testBtn.borderColor = { r = 0.40, g = 0.56, b = 0.72, a = 1 }
        self:registerTabWidget("voice", testBtn)
    end

    -- TAB 4: Admin Pricing (only for admins)
    if self.isAdmin then
        self.adminPriceInputs = {}
        local colGap = 24
        local colW = math.floor((rw - colGap) / 2)
        for i, field in ipairs(M.fields) do
            local col = (i - 1) % 2
            local row = math.floor((i - 1) / 2)
            local ax = rx + col * (colW + colGap)
            local ay = G.contentY + row * G.adminStep
            local entry = ISTextEntryBox:new(tostring(self.prices[field] or 0), ax + colW - 104, ay, 100, 30)
            entry:initialise()
            entry:instantiate()
            entry:setOnlyNumbers(true)
            self.adminPriceInputs[field] = entry
            self:registerTabWidget("admin", entry)
            self.tabRows.admin[#self.tabRows.admin + 1] = { field = field, x = ax, y = ay + 5 }
        end
        local btnY = G.contentY + math.ceil(#M.fields / 2) * G.adminStep + 10
        local saveBtn = ISButton:new(rx, btnY, 170, G.ctrlH, L.text("IGUI_WHAppearance_AdminSavePrices"), self, P.onAdminSavePrices)
        saveBtn:initialise()
        saveBtn.backgroundColor = { r = 0.22, g = 0.36, b = 0.20, a = 0.95 }
        self:registerTabWidget("admin", saveBtn)

        local defBtn = ISButton:new(rx + 186, btnY, 150, G.ctrlH, L.text("IGUI_WHAppearance_AdminResetPrices"), self, P.onAdminResetPrices)
        defBtn:initialise()
        self:registerTabWidget("admin", defBtn)
    end

    -- Bottom Action Buttons (Reset bottom-left, Confirm bottom-right; Close "X" in top-right)
    self.resetButton = ISButton:new(G.pad, footerY, 148, G.footerBtnH, L.text("IGUI_WHAppearance_Reset"), self, P.onReset)
    self.resetButton:initialise()
    self:addChild(self.resetButton)

    self.confirmButton = ISButton:new(w - 270 - G.pad, footerY, 270, G.footerBtnH, L.text("IGUI_WHAppearance_ConfirmPay"), self, P.onConfirm)
    self.confirmButton:initialise()
    self.confirmButton.backgroundColor = { r = 0.42, g = 0.31, b = 0.12, a = 0.98 }
    self.confirmButton.borderColor = { r = 0.92, g = 0.76, b = 0.36, a = 1 }
    self:addChild(self.confirmButton)

    self:setTab("hair")
    self:refresh()
end

function P:prerender()
    ISPanel.prerender(self)
    local G = self.preset or PRESET_STANDARD
    local w = self.width

    -- Header bar
    self:drawRect(1, 1, w - 2, G.headerH - 1, 0.95, 0.10, 0.11, 0.13)
    self:drawRect(1, G.headerH, w - 2, 1, 1, 0.42, 0.36, 0.22)
    self:drawText(L.text("IGUI_WHAppearance_Title"), G.pad, G.titleY, 1, 0.90, 0.64, 1, UIFont.Large)
    self:drawText(L.text("IGUI_WHAppearance_Subtitle"), G.pad, G.subY, 0.72, 0.75, 0.78, 1, UIFont.Small)

    self:drawTextRight(
        L.text("IGUI_WHAppearance_Balance") .. ": " .. tostring(self.balance) .. " " .. L.text("IGUI_WHAppearance_CoinsUnit"),
        w - G.closeSize - 34, G.balY, 1, 0.88, 0.48, 1, UIFont.Medium
    )

    -- Active tab field labels (clean labels only; highlight in gold when modified)
    local rows = self.tabRows[self.activeTab] or {}
    for _, row in ipairs(rows) do
        local f = row.field
        if self.activeTab == "admin" then
            self:drawText(fieldLabel(f), row.x, row.y, 0.90, 0.90, 0.92, 1, UIFont.Small)
        else
            local changed = self.changedMap and self.changedMap[f] ~= nil
            if changed then
                self:drawText(fieldLabel(f), row.x, row.y, 1, 0.86, 0.42, 1, UIFont.Small)
            else
                self:drawText(fieldLabel(f), row.x, row.y, 0.86, 0.88, 0.90, 1, UIFont.Small)
            end
            if f == "voicePitch" then
                self:drawTextRight(string.format("%+.2f", self.target.voicePitch or 0), w - G.pad - 4, row.y + G.labelOffset + 6, 0.95, 0.88, 0.65, 1, UIFont.Small)
            end
        end
    end

    -- Bottom Checkout Summary Box
    local boxX = self.rightX
    local boxY = self.summaryY
    local boxW = self.rightW
    self:drawRect(boxX, boxY, boxW, G.summaryH, 0.85, 0.10, 0.11, 0.13)
    self:drawRectBorder(boxX, boxY, boxW, G.summaryH, 0.9, 0.34, 0.30, 0.20)

    -- Compact changed-items summary (capped at 4 names + total count to prevent horizontal overflow)
    local names = {}
    for _, f in ipairs(M.fields) do
        if self.changedMap and self.changedMap[f] ~= nil then
            names[#names + 1] = fieldLabel(f)
        end
    end
    local summary
    if #names == 0 then
        summary = L.text("IGUI_WHAppearance_NoChangesYet")
    elseif #names <= 4 then
        summary = L.text("IGUI_WHAppearance_ChangedItems") .. " (" .. tostring(#names) .. "): " .. table.concat(names, " / ")
    else
        summary = L.text("IGUI_WHAppearance_ChangedItems") .. " (" .. tostring(#names) .. "): "
            .. names[1] .. " / " .. names[2] .. " / " .. names[3] .. " / " .. names[4] .. " ..."
    end

    self:drawText(summary, boxX + 16, boxY + G.sumL1, 0.88, 0.89, 0.90, 1, UIFont.Small)

    local costVal = self.estimate or 0
    local insufficient = self.hasAnyChange and self.balance < costVal
    local cr, cg, cb = 1, 0.88, 0.48
    if insufficient then cr, cg, cb = 1, 0.38, 0.36 end
    self:drawText(
        L.text("IGUI_WHAppearance_TotalCost") .. ": " .. tostring(costVal) .. " " .. L.text("IGUI_WHAppearance_CoinsUnit"),
        boxX + 16, boxY + G.sumL2, cr, cg, cb, 1, UIFont.Medium
    )

    if self.message then
        local mr, mg, mb = 0.86, 0.82, 0.65
        if self.messageIsError then mr, mg, mb = 1, 0.46, 0.42 end
        self:drawText(self.message, boxX + 16, boxY + G.sumL3, mr, mg, mb, 1, UIFont.Small)
    end
end

local function openEditor(ctx, data)
    if active or not ctx or not ctx.valid or not ctx.player or ctx.player:isDead() then return nil end
    local snapshot = Profile.capture(ctx.player)
    local subject = snapshot and Profile.preview(snapshot)
    local desc = subject and subject.previewDescriptor
    if not desc or desc == ctx.player:getDescriptor() or desc:getHumanVisual() == ctx.player:getHumanVisual() then
        return nil
    end

    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local preset = (sh >= 840) and PRESET_STANDARD or PRESET_COMPACT
    local w = math.min(preset.maxW, sw - preset.margin)
    local h = math.min(preset.maxH, sh - preset.margin)
    if w < 760 or h < 600 then return nil end

    local rawSkin = snapshot and snapshot.human and snapshot.human.values and snapshot.human.values.SkinTextureName or nil
    local customSkin = (type(rawSkin) == "string" and not M.isStandardSkinTexture(rawSkin)) and rawSkin or nil

    local panel = P:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h)
    panel.preset = preset
    panel.context = ctx
    panel.session = data.session
    panel.base = M.copy(data.base)
    panel.target = M.copy(data.base)
    panel.prices = data.prices or {}
    panel.balance = tonumber(data.balance) or 0
    panel.isAdmin = data.isAdmin == true
    panel.descriptor = desc
    panel.customSkinTextureName = customSkin
    panel.catalog = M.catalog(panel.base.female, desc)
    panel.seq = 0
    panel.moveWithMouse = true
    panel.backgroundColor = { r = 0.075, g = 0.082, b = 0.095, a = 0.97 }
    panel.borderColor = { r = 0.42, g = 0.36, b = 0.22, a = 1 }

    local ok, err = pcall(function()
        M.preview(desc, panel.target, panel.base, panel.customSkinTextureName)
        panel:initialise()
        panel:addToUIManager()
        panel:setVisible(true)
    end)
    if not ok then
        panel:close(true)
        print("[WinterHomeAppearance] editor open failed: " .. tostring(err))
        return nil
    end
    active = panel
    return panel
end

local function applyVoiceSync(args)
    if type(args) ~= "table" then return end
    local target = nil
    if getOnlinePlayers then
        local players = getOnlinePlayers()
        if players then
            for i = 0, players:size() - 1 do
                local p = players:get(i)
                if p and ((args.onlineID and args.onlineID >= 0 and p.getOnlineID and p:getOnlineID() == args.onlineID)
                    or (args.username and args.username ~= "" and p.getUsername and p:getUsername() == args.username)) then
                    target = p
                    break
                end
            end
        end
    end
    if not target and getSpecificPlayer then
        local localP = getSpecificPlayer(0)
        if localP and ((args.onlineID and args.onlineID >= 0 and localP.getOnlineID and localP:getOnlineID() == args.onlineID)
            or (args.username and args.username ~= "" and localP.getUsername and localP:getUsername() == args.username)) then
            target = localP
        end
    end
    if not target then return end
    local desc = target:getDescriptor()
    if desc and desc.setVoicePrefix and type(args.prefix) == "string" and args.prefix ~= "" then
        desc:setVoicePrefix(args.prefix)
    end
    if type(args.type) == "number" then
        if target.setVoiceType then target:setVoiceType(args.type)
        elseif desc and desc.setVoiceType then desc:setVoiceType(args.type) end
    end
    if type(args.pitch) == "number" then
        if target.setVoicePitch then target:setVoicePitch(args.pitch)
        elseif desc and desc.setVoicePitch then desc:setVoicePitch(args.pitch) end
    end
end

function C.Receive(cmd, args)
    if type(args) ~= "table" then return end

    if cmd == "syncVoice" then
        applyVoiceSync(args)
        return
    end

    local p = active

    if cmd == "adminResult" then
        if not p or p.closed then return end
        if args.ok and type(args.prices) == "table" then
            p.prices = args.prices
            if p.adminPriceInputs then
                for field, box in pairs(p.adminPriceInputs) do
                    box:setText(tostring(p.prices[field] or 0))
                end
            end
            p:refresh()
            p.message = L.text("IGUI_WHAppearance_AdminPriceSaved")
            p.messageIsError = false
        else
            p.message = L.errorText(args.error)
            p.messageIsError = true
        end
        return
    end

    if cmd ~= "result" then return end

    -- Always apply confirmed transaction side effects (client growth timers + toast)
    -- even if the player closed the panel or walked away while the server was replying.
    if args.cmd == "confirm" and args.ok and type(args.data) == "table" then
        local player = (p and p.context and p.context.player) or (getSpecificPlayer and getSpecificPlayer(0))
        if player then
            local changes = args.data.changes or {}
            if changes.hairModel ~= nil and player.resetHairGrowingTime then
                pcall(player.resetHairGrowingTime, player)
            end
            if changes.beardModel ~= nil and player.resetBeardGrowingTime then
                pcall(player.resetBeardGrowingTime, player)
            end
            if triggerEvent then
                pcall(triggerEvent, "OnClothingUpdated", player)
            end
            if player.setHaloNote then
                local paid = tonumber(args.data.paid) or 0
                local note = paid > 0
                    and L.text("IGUI_WHAppearance_SuccessPaid", paid)
                    or L.text("IGUI_WHAppearance_SuccessFree")
                player:setHaloNote(note, 240, 215, 130, 300)
            end
        end
        if p and not p.closed and args.session == p.session then
            p.submitting = false
            p.completed = true
            p:close(true)
        end
        return
    end

    if not p or p.closed or args.session ~= p.session or args.request ~= p.seq then return end

    p.submitting = false

    if args.ok and type(args.data) == "table" then
        p.balance = tonumber(args.data.balance) or p.balance
        if type(args.data.prices) == "table" then p.prices = args.data.prices end
        p:refresh()
    else
        if type(args.extra) == "table" then
            if type(args.extra.prices) == "table" then p.prices = args.extra.prices end
            if type(args.extra.balance) == "number" then p.balance = args.extra.balance end
        end
        p:refresh()
        p.message = L.errorText(args.error)
        p.messageIsError = true
    end
end

Events.OnGameStart.Add(function()
    if active then active:close(true) end
    if type(N) == "table" and type(N.RegisterView) == "function" then
        N.RegisterView(M.VIEW, openEditor)
    end
end)

Events.OnServerCommand.Add(function(module, cmd, args)
    if module == M.MODULE then
        C.Receive(cmd, args)
    end
end)

return P
