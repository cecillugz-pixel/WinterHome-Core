require "ISUI/ISPanel"
require "MewrenTrading/ui/primitives"
require "MewrenTrading/ui/modal_layer"

YeseMarket = YeseMarket or {}

local Dialog = {}
YeseMarket.DialogAlert = Dialog

local function screenSize()
    local core = getCore and getCore() or nil
    local width = core and tonumber(core:getScreenWidth()) or 1100
    local height = core and tonumber(core:getScreenHeight()) or 720
    return math.max(1, math.floor(width)), math.max(1, math.floor(height))
end

function Dialog.Create(context, owner, message, onClosed)
    if context == nil or context.primitives == nil or context.modalLayer == nil then
        return nil
    end
    local screenWidth, screenHeight = screenSize()
    local metrics = context.theme.Metrics
    local horizontalMargin = math.min(20, math.floor(screenWidth / 10))
    local verticalMargin = math.min(20, math.floor(screenHeight / 10))
    local width = math.max(1, math.min(460, screenWidth - horizontalMargin * 2))
    local requiredHeight = metrics.ModalHeaderHeight + metrics.SmallFontHeight + metrics.ControlHeight + 56
    local height = math.max(1, math.min(math.max(190, requiredHeight), screenHeight - verticalMargin * 2))
    local modal = context.primitives.CreateModal(
        math.floor((screenWidth - width) / 2),
        math.floor((screenHeight - height) / 2),
        width,
        height,
        { title = context.text("BrandName") }
    )
    modal.context = context
    modal.owner = owner
    modal.message = tostring(message or "")
    modal.onClosed = onClosed

    function modal:close()
        if self.ymAlertClosed == true then
            return
        end
        self.ymAlertClosed = true
        local callback = self.onClosed
        self.onClosed = nil
        self.context.modalLayer.Close(self)
        if callback ~= nil then
            pcall(callback, self)
        end
    end

    function modal:initialise()
        ISPanel.initialise(self)
        self:instantiate()
        local buttonWidth = math.max(1, math.min(160, self.width - 48))
        local buttonX = math.floor((self.width - buttonWidth) / 2)
        local buttonY = math.max(0, self.height - metrics.ControlHeight - 20)
        local function closeAlert(target)
            target:close()
        end
        self.closeButton = self.context.primitives.CreateButton(
            buttonX,
            buttonY,
            buttonWidth,
            math.min(metrics.ControlHeight, self.height),
            self.context.text("Action_Cancel"),
            self,
            closeAlert,
            "danger"
        )
        self.closeButton:initialise()
        self.closeButton:instantiate()
        self:addChild(self.closeButton)
    end

    local renderFrame = modal.render
    function modal:render()
        renderFrame(self)
        local colors = self.context.theme.Colors
        local textX = math.min(24, math.floor(self.width / 10))
        local textY = math.min(self.height - metrics.ControlHeight - 28, metrics.ModalHeaderHeight + 16)
        local textWidth = math.max(0, self.width - textX * 2)
        local textHeight = math.max(0, self.closeButton.y - textY - 8)
        if textWidth <= 0 or textHeight <= 0 then
            return
        end
        self:setStencilRect(textX, textY, textWidth, textHeight)
        self:drawText(self.message, textX, textY, colors.Danger.r, colors.Danger.g, colors.Danger.b, 1, UIFont.Small)
        self:clearStencilRect()
    end

    modal:initialise()
    return modal
end

function Dialog.Open(context, owner, message, onClosed)
    local modal = Dialog.Create(context, owner, message, onClosed)
    if modal == nil then
        return nil
    end
    context.modalLayer.Open(modal, owner)
    return modal
end

return Dialog
