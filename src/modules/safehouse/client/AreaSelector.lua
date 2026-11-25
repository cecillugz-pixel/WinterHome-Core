require "ISUI/ISPanel"
require "ISUI/ISButton"
require "MewrenSafehouse/SpawnPoints"
require "MewrenSafehouse/LegacySelectorAPI"
local YeseMarket=MewrenSafehouse.ClientAPI

YeseMarket = YeseMarket or {}

local Dialog = {}
local PREVIEW_TIMEOUT_MS = 5000
local unpackArgs = unpack or (table and table.unpack) or function() return nil end

local function number(value, fallback)
    local result = tonumber(value)
    if result == nil then
        return fallback or 0
    end
    return math.floor(result)
end

local function translated(context, key, args)
    if context ~= nil and context.text ~= nil then
        local ok
        local value
        if type(args) == "table" then
            ok, value = pcall(context.text, key, unpackArgs(args))
        else
            ok, value = pcall(context.text, key)
        end
        value = ok and tostring(value or "") or ""
        local fullKey = "IGUI_YeseMarket_" .. tostring(key or "")
        if value ~= "" and value ~= tostring(key or "") and value ~= fullKey then
            return value
        end
        if key ~= "State_ContentUnavailable" then
            local fallbackOk, fallback = pcall(context.text, "State_ContentUnavailable")
            fallback = fallbackOk and tostring(fallback or "") or ""
            if fallback ~= "" and fallback ~= "State_ContentUnavailable" and fallback ~= "IGUI_YeseMarket_State_ContentUnavailable" then
                return fallback
            end
        end
    end
    return ""
end

local function nowMs()
    if getTimestampMs == nil then return 0 end
    local ok, value = pcall(getTimestampMs)
    if not ok or tonumber(value) == nil then return 0 end
    return math.floor(tonumber(value))
end

local function playerTileSignature(player)
    if player == nil then return "none" end
    local okX, x = pcall(function() return player:getX() end)
    local okY, y = pcall(function() return player:getY() end)
    local okZ, z = pcall(function() return player:getZ() end)
    if not okX or not okY or not okZ then return "none" end
    return tostring(number(x, 0)) .. ":" .. tostring(number(y, 0)) .. ":" .. tostring(number(z, 0))
end

local function purchasePreviewSignature(player, bounds, reason)
    local suffix = tostring(reason or "")
    if bounds ~= nil then
        suffix = tostring(bounds.x) .. ":" .. tostring(bounds.y) .. ":"
            .. tostring(bounds.w) .. ":" .. tostring(bounds.h) .. ":" .. suffix
    end
    return playerTileSignature(player) .. ":" .. suffix
end

local function playerNumber(player)
    if player ~= nil and player.getPlayerNum ~= nil then
        local ok, value = pcall(function() return player:getPlayerNum() end)
        if ok and tonumber(value) ~= nil then
            return number(value, 0)
        end
    end
    return 0
end

local function playerLevel(player)
    if player ~= nil and player.getZ ~= nil then
        local ok, value = pcall(function() return player:getZ() end)
        if ok and tonumber(value) ~= nil then
            return number(value, 0)
        end
    end
    return 0
end

local function screenTile(player, sx, sy)
    if screenToIsoX == nil or screenToIsoY == nil then
        return nil, nil
    end
    local index = playerNumber(player)
    local level = playerLevel(player)
    local okX, x = pcall(function() return screenToIsoX(index, sx, sy, level) end)
    local okY, y = pcall(function() return screenToIsoY(index, sx, sy, level) end)
    if not okX or not okY or tonumber(x) == nil or tonumber(y) == nil then
        return nil, nil
    end
    return number(x, 0), number(y, 0)
end

local function setEnabled(button, enabled)
    if button == nil then return end
    button.enable = enabled == true
    if button.setEnable ~= nil then
        button:setEnable(enabled == true)
    end
end

local Selector = ISPanel:derive("MewrenSafehouseAreaSelector")

function Selector:new(context, owner, mode, oldBounds, tilePrice)
    local width = getCore() ~= nil and getCore():getScreenWidth() or 1024
    local height = getCore() ~= nil and getCore():getScreenHeight() or 768
    local o = ISPanel.new(self, 0, 0, width, height)
    o.context = context
    o.ownerPage = owner
    o.mode = (mode == "expand" or mode == "redraw" or mode == "shrink") and mode or "buy"
    o.oldBounds = oldBounds
    o.tilePrice = math.max(1, number(tilePrice, 1))
    o.startX = nil
    o.startY = nil
    o.endX = nil
    o.endY = nil
    o.dragging = false
    o.buildingBounds = nil
    o.buyBlockReason = nil
    o.buyBlockArgs = nil
    o.previewSignature = nil
    o.previewRequestId = nil
    o.previewRequestedAt = 0
    o.previewResolved = false
    o.previewOk = false
    o.previewCost = nil
    o.background = false
    o.moveWithMouse = false
    return o
end

function Selector:initialise()
    ISPanel.initialise(self)
    local primitives = self.context.primitives
    local metrics = self.context.theme.Metrics
    local buttonHeight = metrics.ControlHeight
    local buttonWidth = 148
    local buttonGap = 12
    local buttonY = self.height - buttonHeight - 30
    self.actionAreaHeight = buttonHeight + 40
    self.confirmButton = primitives.CreateButton(self.width - 28 - buttonWidth * 2 - buttonGap, buttonY, buttonWidth, buttonHeight,
        translated(self.context, self.mode == "shrink" and "Safehouse_Shrink" or (self.mode == "redraw" and "Safehouse_Redraw" or (self.mode == "expand" and "Safehouse_Expand" or "Safehouse_Buy"))),
        self, Selector.confirm, "purchase")
    self.confirmButton:initialise()
    self:addChild(self.confirmButton)
    self.cancelButton = primitives.CreateButton(self.width - 28 - buttonWidth, buttonY, buttonWidth, buttonHeight,
        translated(self.context, "Action_Cancel"), self, Selector.close, "muted")
    self.cancelButton:initialise()
    self:addChild(self.cancelButton)
end

function Selector:dragRect()
    if self.startX == nil or self.startY == nil or self.endX == nil or self.endY == nil then
        return nil
    end
    local x1 = math.min(self.startX, self.endX)
    local y1 = math.min(self.startY, self.endY)
    local x2 = math.max(self.startX, self.endX)
    local y2 = math.max(self.startY, self.endY)
    return { x = x1, y = y1, w = x2 - x1 + 1, h = y2 - y1 + 1, z = playerLevel(self.context.player) }
end

function Selector:selection()
    if self.mode == "buy" then
        -- 手动框选模式（建筑无法自动识别时）返回拖出的矩形。
        if self.manualSelect == true then
            return self:dragRect()
        end
        return self.buildingBounds
    end
    local selected = self:dragRect()
    if self.mode == "redraw" or self.mode == "shrink" then return selected end
    local old = self.oldBounds
    if selected == nil or old == nil then
        return selected
    end
    local x1 = math.min(selected.x, old.x)
    local y1 = math.min(selected.y, old.y)
    local x2 = math.max(selected.x + selected.w, old.x + old.w)
    local y2 = math.max(selected.y + selected.h, old.y + old.h)
    return { x = x1, y = y1, w = x2 - x1, h = y2 - y1, z = selected.z }
end

function Selector:finalContainsOld(selected)
    local old = self.oldBounds
    if old == nil or selected == nil then
        return false
    end
    if not (selected.x <= old.x and selected.y <= old.y
        and selected.x + selected.w >= old.x + old.w
        and selected.y + selected.h >= old.y + old.h) then
        return false
    end
    return selected.w * selected.h > old.w * old.h
end

function Selector:isValid()
    if self.submitting or self.closed then return false end
    local selected = self:selection()
    if selected == nil then return false end
    if self.mode == "expand" then
        return self:finalContainsOld(selected)
    elseif self.mode == "shrink" then
        local o=self.oldBounds
        local c=MewrenSafehouse.Config
        return o~=nil and selected.x>=o.x and selected.y>=o.y and selected.x+selected.w<=o.x+o.w and selected.y+selected.h<=o.y+o.h
            and selected.w*selected.h<o.w*o.h and selected.w>=c.SAFEHOUSE_MIN_WIDTH and selected.h>=c.SAFEHOUSE_MIN_HEIGHT
    elseif self.mode == "redraw" then
        return selected.w>0 and selected.h>0
    end
    return self.previewOk == true and self.buyBlockReason == nil and selected.w > 0 and selected.h > 0
end

function Selector:clearPurchasePreview()
    if self.previewRequestId ~= nil and YeseMarket.ClearSafehousePurchasePreview ~= nil then
        YeseMarket.ClearSafehousePurchasePreview(self.previewRequestId)
    end
    self.previewRequestId = nil
end

function Selector:refreshPurchasePreview()
    if self.mode ~= "buy" or self.submitting then return end

    local bounds = nil
    local reason = "SafehouseUnavailable"
    if not self.manualRequested and YeseMarket.PlayerBuildingPurchase ~= nil then
        bounds, reason = YeseMarket.PlayerBuildingPurchase(self.context.player)
    end
    -- 大面积自建房引擎不生成 BuildingDef（SafehouseNotInsideBuilding）：
    -- 退化为手动框选，区域仍由服务器预览/购买时逐格校验。
    self.manualSelect = self.manualRequested == true or bounds == nil
    if self.manualSelect then
        if self.dragging then return end
        bounds = self:dragRect()
        reason = bounds == nil and "SafehouseNoDrag" or nil
    end
    local signature = purchasePreviewSignature(self.context.player, bounds, reason)
    if signature ~= self.previewSignature then
        self:clearPurchasePreview()
        self.previewSignature = signature
        self.previewResolved = false
        self.previewOk = false
        self.previewCost = nil
        self.buyBlockArgs = nil
        self.buildingBounds = bounds
        if reason == "SafehouseNoDrag" then
            -- 等待玩家框选：不视为错误，仅提示尚未选择区域。
            self.previewResolved = true
            self.buyBlockReason = nil
            return
        end
        if reason ~= nil or bounds == nil then
            self.previewResolved = true
            self.buyBlockReason = reason or "SafehouseUnavailable"
            return
        end

        self.buyBlockReason = "SafehouseCheckingEligibility"
        if YeseMarket.RequestSafehousePurchasePreview ~= nil then
            self.previewRequestId = YeseMarket.RequestSafehousePurchasePreview(bounds)
        end
        if self.previewRequestId == nil then
            self.previewResolved = true
            self.buyBlockReason = "SafehouseUnavailable"
            return
        end
        self.previewRequestedAt = nowMs()
    end

    if self.previewResolved or self.previewRequestId == nil then return end
    local result = YeseMarket.SafehousePurchasePreview ~= nil
        and YeseMarket.SafehousePurchasePreview(self.previewRequestId) or nil
    if result ~= nil and result.status == "ready" then
        self.previewResolved = true
        self.previewOk = result.ok == true
        if self.previewOk and result.bounds ~= nil then
            self.buildingBounds = result.bounds
            self.previewCost = result.cost
            self.buyBlockReason = nil
            self.buyBlockArgs = nil
        else
            self.buyBlockReason = tostring(result.errorKey or "SafehouseUnavailable")
            self.buyBlockArgs = result.errorArgs
        end
        return
    end

    local currentTime = nowMs()
    if self.previewRequestedAt > 0 and currentTime > 0
            and currentTime - self.previewRequestedAt >= PREVIEW_TIMEOUT_MS then
        self:clearPurchasePreview()
        self.previewResolved = true
        self.buyBlockReason = "SafehouseUnavailable"
    end
end

function Selector:drawWorldArea(bounds, r, g, b, a)
    if bounds == nil then return end
    if addAreaHighlightForPlayer ~= nil then
        pcall(function()
            addAreaHighlightForPlayer(playerNumber(self.context.player), bounds.x, bounds.y,
                bounds.x + bounds.w, bounds.y + bounds.h, bounds.z or playerLevel(self.context.player), r, g, b, a)
        end)
    elseif addAreaHighlight ~= nil then
        pcall(function()
            addAreaHighlight(bounds.x, bounds.y, bounds.x + bounds.w, bounds.y + bounds.h,
                bounds.z or playerLevel(self.context.player), r, g, b, a)
        end)
    end
end

function Selector:prerender()
    local overlay = self.context.theme.Colors.Overlay
    self:drawRect(0, 0, self.width, self.height, 0.22, overlay.r, overlay.g, overlay.b)
    if self.submitting and not self.submitTimedOut and nowMs()-self.submitAt>=10000 then
        self.submitTimedOut=true;self.submitMessage=translated(self.context,"SafehouseOperationTimeout")
    end
    self:refreshPurchasePreview()
    local selected = self:selection()
    -- The service validates overlap, spawn points and public buildings on submit.
    -- Do not repeat land scans from prerender; historical land may contain an old restriction.
    if self.oldBounds ~= nil then
        self:drawWorldArea(self.oldBounds, 0.25, 0.58, 0.95, 0.30)
    end
    self:drawWorldArea(selected, self:isValid() and 0.20 or 0.95, self:isValid() and 0.82 or 0.35, 0.36, 0.45)
    local colors = self.context.theme.Colors
    local metrics = self.context.theme.Metrics
    local boxX = 24
    local boxY = 24
    local boxW = math.min(math.max(430, math.floor(self.width * 0.36)), math.max(1, self.width - 48))
    local titleY = boxY + 12
    local lineY = titleY + metrics.MediumFontHeight + 8
    local costY = lineY + metrics.SmallFontHeight + 8
    local hintY = costY + metrics.SmallFontHeight + 8
    local boxH = hintY - boxY + metrics.SmallFontHeight + 16
    self.context.theme.DrawRoundedSurface(self, boxX, boxY, boxW, boxH, {
        fill = colors.Panel,
        border = colors.Border,
        borderAlpha = 0.92,
        radius = (self.context.theme.Metrics or {}).Radius or 8,
    })
    local actionAreaHeight = self.actionAreaHeight or (metrics.ControlHeight + 40)
    self.context.theme.DrawRoundedSurface(self, self.width - 336, self.height - actionAreaHeight, 308, actionAreaHeight - 10, {
        fill = colors.Panel,
        alpha = 0.94,
        border = colors.Border,
        borderAlpha = 0.72,
        radius = (self.context.theme.Metrics or {}).Radius or 8,
    })
    local title = self.context.primitives.FitText(
        translated(self.context, self.mode == "shrink" and "Safehouse_Shrink" or (self.mode == "redraw" and "Safehouse_Redraw" or (self.mode == "expand" and "Safehouse_Expand" or "Safehouse_Buy"))),
        UIFont.Medium, boxW - 32)
    self:drawText(title, boxX + 16, titleY,
        colors.Text.r, colors.Text.g, colors.Text.b, 1, UIFont.Medium)
    local line = translated(self.context, "Safehouse_NoSelection")
    local selectedCost = nil
    if self.mode == "buy" and self.buyBlockReason ~= nil then
        line = translated(self.context, self.buyBlockReason, self.buyBlockArgs)
    elseif self.mode == "shrink" and selected ~= nil and not self:isValid() and not self.submitting then
        line=translated(self.context,"SafehouseShrinkMustBeInside")
    elseif self.mode == "expand" and selected ~= nil and not self:finalContainsOld(selected) then
        line = translated(self.context, "SafehouseExpandMustContain")
    elseif selected ~= nil then
        local area = selected.w * selected.h
        if self.mode == "redraw" and self.oldBounds ~= nil then
            local oldArea=self.oldBounds.w*self.oldBounds.h
            line=tostring(selected.x)..", "..tostring(selected.y).."  "..tostring(selected.w).." x "..tostring(selected.h)
                .."  "..translated(self.context,"Safehouse_RelocationAreas",{tostring(oldArea),tostring(area)})
            area=math.max(0,area-oldArea)
        else
            if self.mode == "expand" and self.oldBounds ~= nil then
                area = math.max(0,area-self.oldBounds.w*self.oldBounds.h)
            end
            line = tostring(selected.x) .. ", " .. tostring(selected.y) .. "  " .. tostring(selected.w) .. " x " .. tostring(selected.h) .. "  " .. tostring(area)
        end
        if self.mode == "buy" and self.previewCost ~= nil then
            selectedCost = self.previewCost
        else
            selectedCost = self.mode=="shrink" and 0 or area * self.tilePrice
        end
    end
    line = self.context.primitives.FitText(line, UIFont.Small, boxW - 32)
    self:drawText(line, boxX + 16, lineY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
    if selectedCost ~= nil then
        local costLabel = translated(self.context, "Safehouse_EstimatedCost") .. ":"
        local costX = boxX + 16
        self:drawText(costLabel, costX, costY, colors.Currency.r, colors.Currency.g, colors.Currency.b, 1, UIFont.Small)
        local manager = getTextManager ~= nil and getTextManager() or nil
        local labelWidth = manager ~= nil and manager:MeasureStringX(UIFont.Small, costLabel) or 120
        self.context.primitives.DrawCurrencyValue(self, selectedCost, costX + labelWidth + 6, costY, {
            font = UIFont.Small,
            color = colors.Currency,
            iconSize = 16,
        })
    end
    local hintKey = "Safehouse_BuildingHint"
    if self.mode == "shrink" then
        hintKey="Safehouse_ShrinkSelectionHint"
    elseif self.mode == "redraw" then
        hintKey = "Safehouse_RedrawSelectionHint"
    elseif self.mode == "expand" then
        hintKey = "Safehouse_ExpandSelectionHint"
    elseif self.mode == "buy" then
        hintKey = "Safehouse_ManualSelectHint"
    end
    local hint = self.context.primitives.FitText(
        self.submitMessage or translated(self.context, hintKey),
        UIFont.Small, boxW - 32)
    self:drawText(hint, boxX + 16, hintY, colors.TextMuted.r, colors.TextMuted.g, colors.TextMuted.b, 1, UIFont.Small)
    setEnabled(self.confirmButton, self:isValid() and not self.dragging)
end

function Selector:onMouseDown(x, y)
    if self.submitting then return true end
    if y >= self.height - (self.actionAreaHeight or 82) then
        return ISPanel.onMouseDown(self, x, y)
    end
    local tx, ty = screenTile(self.context.player, x, y)
    if tx ~= nil and ty ~= nil then
        self.submitMessage = nil
        if self.mode=="buy" then self.manualRequested=true;self.manualSelect=true;self.previewOk=false;self:clearPurchasePreview();self.previewSignature=nil end
        self.startX = tx
        self.startY = ty
        self.endX = tx
        self.endY = ty
        self.dragging = true
    end
    return true
end

function Selector:onMouseMove(dx, dy)
    if self.dragging then
        local tx, ty = screenTile(self.context.player, getMouseX(), getMouseY())
        if tx ~= nil and ty ~= nil then
            self.endX = tx
            self.endY = ty
        end
    end
    return true
end

function Selector:onMouseUp(x, y)
    if self.dragging then
        local tx, ty = screenTile(self.context.player, x, y)
        if tx ~= nil and ty ~= nil then
            self.endX = tx
            self.endY = ty
        end
        self.dragging = false
        return true
    end
    return ISPanel.onMouseUp(self, x, y)
end

function Selector:onMouseUpOutside(x, y)
    return self:onMouseUp(x, y)
end

function Selector:onRightMouseDown(x, y)
    self:close()
    return true
end

function Selector:confirm()
    if not self:isValid() or self.dragging then return end
    local selected=self:selection()
    if not selected then return end
    local command=({buy="BuySafehouse",expand="ExpandSafehouse",shrink="ShrinkSafehouse",redraw="RedrawSafehouse"})[self.mode]
    local success=({buy="SafehouseBought",expand="SafehouseExpanded",shrink="SafehouseShrunk",redraw="SafehouseRedrawn"})[self.mode]
    self.submitting=true;self.submitTimedOut=false;self.submitAt=nowMs();self.submitMessage=translated(self.context,"SafehouseCheckingEligibility")
    local sent=self.context.actions.Send(command,{x=selected.x,y=selected.y,w=selected.w,h=selected.h},function(key,message)
        if self.closed then return end
        self.submitting=false
        if key==success then self:close() else
            self.submitMessage=message
            self.previewSignature=nil
        end
    end)
    if sent==false and not self.closed then self.submitting=false;self.submitMessage=translated(self.context,"SafehouseUnavailable") end
end

function Selector:close()
    self.closed=true
    self.dragging = false
    self:clearPurchasePreview()
    if self.context ~= nil and self.context.modalLayer ~= nil then
        self.context.modalLayer.Close(self)
    end
    if self.reopenPlayerNum ~= nil then
        local playerNum = self.reopenPlayerNum
        self.reopenPlayerNum = nil
        pcall(function()
            MewrenSafehouseClient.open(playerNum)
            local window = MewrenSafehouseClient.window
            if window ~= nil and window.setPage ~= nil then
                window:setPage("home")
            end
        end)
    end
end

function Dialog.Open(context, ownerPage, mode, oldBounds, tilePrice)
    if context == nil or context.modalLayer == nil or context.primitives == nil then return false end
    local selector = Selector:new(context, ownerPage, mode, oldBounds, tilePrice)
    selector:initialise()
    local window = MewrenSafehouseClient.window
    local closedWindow = false
    if window ~= nil and window.close ~= nil then
        selector.reopenPlayerNum = playerNumber(context.player)
        closedWindow = pcall(function() window:close() end) == true
    end
    context.modalLayer.Open(selector, closedWindow and nil or ownerPage)
    return true
end

return Dialog
