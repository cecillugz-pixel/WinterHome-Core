-- Optional MMORPGChat author links. This file belongs to CharacterPanel.
-- Do not require MMORPGChat: either mod may be absent or loaded first.
local MCP = require "MewrenCharacterPanel/MCP_Core"
local D = require "MewrenCharacterPanel/MCP_ProfileData"
local B = {}
MCP.ChatBridge = B

local function option(mmo, key, fallback)
    local value = mmo.options and mmo.options[key]
    if not value then return fallback end
    if value.getValue then return value:getValue() end
    if value.value ~= nil then return value.value end
    return fallback
end

local function aiming()
    if isMouseButtonDown and isMouseButtonDown(1) then return true end
    local player = getPlayer and getPlayer()
    return player and player.isAiming and player:isAiming() or false
end

local function canLink()
    return not aiming() and not (ISMouseDrag and ISMouseDrag.dragging)
end

local function escaped(value)
    local text = tostring(value or ""):gsub("<", "&lt;"):gsub(">", "&gt;")
    return text
end

local function visible(value)
    -- gsub also returns a replacement count. Java methods require the exact
    -- argument count, so never forward the second value to MeasureStringX.
    local text = tostring(value or ""):gsub("&lt;", "<"):gsub("&gt;", ">")
    return text
end

local function trimmed(value)
    return tostring(value or ""):match("^%s*(.-)%s*$")
end

-- Use the original renderer's coordinates, fonts and alignment. No second
-- estimate of wrapping, channel labels, faction tags or message filtering.
function B.layout(panel)
    local links, fontAt, xAt = {}, {}, {}
    local tm = getTextManager()
    local font, orient = panel.defaultFont, "left"
    local i = 1
    while i <= #panel.lines do
        font = panel.fonts[i] or font
        orient = panel.orient[i] or orient
        fontAt[i] = font
        local value = trimmed(panel.lines[i])
        if value ~= "" and orient == "centre" then
            local j, width = i, 0
            while j <= #panel.lines and panel.lineY[j] == panel.lineY[i] do
                width = width + tm:MeasureStringX(panel.fonts[j] or font, trimmed(panel.lines[j]))
                j = j + 1
            end
            local base = panel.marginLeft
                + (panel:getWidth() - panel.marginLeft - panel.marginRight - width) / 2
            while i < j do
                font = panel.fonts[i] or font
                orient = panel.orient[i] or orient
                fontAt[i], xAt[i] = font, base + panel.lineX[i]
                i = i + 1
            end
        else
            xAt[i] = panel.lineX[i] + panel.marginLeft
            if orient == "right" then
                xAt[i] = xAt[i] - tm:MeasureStringX(font, value)
            end
            i = i + 1
        end
    end
    for _, run in ipairs(panel._mcpRuns or {}) do
        local parts, last = {}, nil
        for n = run.first, run.last do
            local value = trimmed(panel.lines[n])
            if value ~= "" then parts[#parts + 1] = value; last = n end
        end
        -- A clipped-away header (maxLines) must never borrow another name's
        -- geometry. The account always comes from the chat record, not its body.
        local joined = table.concat(parts)
        if run.username then joined = joined:gsub(":%s*$", "") end
        if last and joined:gsub("%s", "") == visible(run.label or run.username):gsub("%s", "") then
            for n = run.first, last do
                local value = trimmed(panel.lines[n])
                if n == last and run.username then value = value:gsub(":%s*$", "") end
                if value ~= "" then
                    links[#links + 1] = {username = run.username, token = run.token,
                        slot = run.slot, color = run.color,
                        x = xAt[n], y = panel.lineY[n] + panel.marginTop,
                        width = tm:MeasureStringX(fontAt[n], visible(value)),
                        height = tm:getFontHeight(fontAt[n])}
                end
            end
        end
    end
    panel._mcpLinks = links
end

function B.hit(window, screenX, screenY)
    local panel = window.messagePanel
    if not panel or not window:getIsVisible() or not panel:getIsVisible() then return nil end
    local x, y = screenX - panel:getAbsoluteX(), screenY - panel:getAbsoluteY()
    local right = panel:getWidth()
    if panel.vscroll and panel.vscroll:getIsVisible() then right = panel.vscroll:getX() end
    if x < 0 or y < 0 or x >= right or y >= panel:getHeight() then return nil end
    y = y - panel:getYScroll()
    for _, link in ipairs(panel._mcpLinks or {}) do
        if x >= link.x and x < link.x + link.width
                and y >= link.y and y < link.y + link.height then return link end
    end
end

local function mouseHit(window)
    if not canLink() then return nil end
    return B.hit(window, getMouseX(), getMouseY())
end

local function uiContains(ui, x, y)
    if not ui then return false end
    local ok, hit = pcall(function()
        local ux = ui.getAbsoluteX and ui:getAbsoluteX() or ui:getX()
        local uy = ui.getAbsoluteY and ui:getAbsoluteY() or ui:getY()
        local uw = ui:getWidth()
        local uh = ui:getHeight()
        return ux and uy and uw and uh
            and x >= ux and x < ux + uw and y >= uy and y < uy + uh
    end)
    return ok and hit == true
end

local function isOccludedAbove(window, panel, screenX, screenY)
    if not UIManager or not UIManager.getUI then return false end
    local ok, list = pcall(UIManager.getUI)
    if not ok or not list or not list.size then return false end
    local winJava, panelJava = window.javaObject, panel.javaObject
    for i = list:size() - 1, 0, -1 do
        local ui = list:get(i)
        if ui == window or ui == panel or (winJava and ui == winJava) or (panelJava and ui == panelJava) then
            return false
        end
        local isOwnTooltip = WinterHomeItemLinksClient
            and WinterHomeItemLinksClient.isTooltipElement
            and WinterHomeItemLinksClient.isTooltipElement(ui)
        if not isOwnTooltip then
            local visOk, visible = pcall(function()
                if ui.isVisible then return ui:isVisible() end
                if ui.getIsVisible then return ui:getIsVisible() end
                return true
            end)
            if visOk and visible and uiContains(ui, screenX, screenY) then
                local consOk, consumes = pcall(function()
                    if ui.isConsumeMouseEvents then return ui:isConsumeMouseEvents() end
                    return true
                end)
                if not consOk or consumes ~= false then return true end
            end
        end
    end
    return false
end

local function canHoverPanel(window, panel, screenX, screenY)
    if panel:isMouseOver() then return true end
    -- When the item link's own ISToolTipInv clamps over the cursor (common near
    -- the bottom-left chat edge), UIManager clears panel:isMouseOver(). Keep the
    -- hover active unless another interactive UI window is occluding the panel.
    if WinterHomeItemLinksClient and WinterHomeItemLinksClient.isTooltipBlocking
            and WinterHomeItemLinksClient.isTooltipBlocking(window, screenX, screenY) then
        return not isOccludedAbove(window, panel, screenX, screenY)
    end
    return false
end

function B.sync(window)
    -- MMORPGChat owns its mouse policy.
    if window.updateMouseEvents then window:updateMouseEvents() end
end

local function press(window)
    local link = mouseHit(window)
    if not link then return false end
    window._mcpPressed = {username = link.username, x = getMouseX(), y = getMouseY()}
    window:setCapture(true)
    B.sync(window)
    return true
end

local function release(window, cancel)
    local down = window._mcpPressed
    if not down then return false end
    local link = not cancel and mouseHit(window)
    window._mcpPressed = nil
    window:setCapture(false)
    B.sync(window)
    if down.username and link and link.username == down.username
            and math.abs(getMouseX() - down.x) <= 4 and math.abs(getMouseY() - down.y) <= 4 then
        -- Always use the existing read-only profile entry, including self links.
        if window.unfocusInput then window:unfocusInput() end
        MCP.openProfile(down.username)
    end
    return true
end

local function call(original, self, ...)
    if original then return original(self, ...) end
    return false
end

local function installInput(window, control)
    local oldDown, oldUp = control.onMouseDown, control.onMouseUp
    local oldOutside = control.onMouseUpOutside
    control.onMouseDown = function(self, x, y)
        if press(window) then return true end
        return call(oldDown, self, x, y)
    end
    control.onMouseUp = function(self, x, y)
        if release(window) then return true end
        return call(oldUp, self, x, y)
    end
    control.onMouseUpOutside = function(self, x, y)
        if release(window, true) then return true end
        return call(oldOutside, self, x, y)
    end
    local oldDouble = control.onMouseDoubleClick
    control.onMouseDoubleClick = function(self, x, y)
        if press(window) then return true end
        return call(oldDouble or oldDown, self, x, y)
    end
end

local function installWindow(mmo, window)
    local panel = window.messagePanel
    if not panel or window._mcpChatInstalled then return end
    window._mcpChatInstalled = true
    local oldTarget = window.onPassiveMouseTarget
    window.onPassiveMouseTarget = function(self)
        return self._mcpPressed ~= nil or mouseHit(self) ~= nil
            or (oldTarget and oldTarget(self)) or false
    end
    installInput(window, window)
    installInput(window, panel)

    local oldCommand, oldPaginate, oldRender = panel.processCommand, panel.paginate, panel.render
    panel.processCommand = function(self, command, x, y, imageHeight, lineHeight)
        local meta = self._mcpMarkers and self._mcpMarkers[command]
        if meta then
            if meta.token then
                self._mcpItemRun = {token = meta.token, slot = meta.slot, label = meta.label,
                    color = meta.color, first = self.currentLine}
            elseif meta.itemEnd then
                local item = self._mcpItemRun
                if item then
                    item.last = self.currentLine - 1
                    self._mcpRuns[#self._mcpRuns + 1] = item
                    self._mcpItemRun = nil
                end
            elseif meta.body then
                if meta.username and self._mcpPreviousRGB and self._mcpLastRGB then
                    self._mcpRuns[#self._mcpRuns + 1] = {username = meta.username,
                        first = self._mcpPreviousRGB, last = self._mcpLastRGB - 1}
                end
            else
                self._mcpPreviousRGB, self._mcpLastRGB = nil, nil
            end
            -- Private layout markers are zero-width and never reach the vanilla
            -- command handler (whose commands include substring matches).
            return x, y, imageHeight
        end
        if command:sub(1, 4) == "RGB:" then
            self._mcpPreviousRGB, self._mcpLastRGB = self._mcpLastRGB, self.currentLine
        end
        return oldCommand(self, command, x, y, imageHeight, lineHeight)
    end
    panel.paginate = function(self, ...)
        self._mcpRuns = {}
        self._mcpItemRun = nil
        self._mcpPreviousRGB, self._mcpLastRGB = nil, nil
        local result = oldPaginate(self, ...)
        B.layout(self)
        return result
    end
    panel.render = function(self, ...)
        local result = oldRender(self, ...)
        local hover = nil
        if canLink() then
            local mx, my = getMouseX(), getMouseY()
            local candidate = B.hit(window, mx, my)
            if candidate and canHoverPanel(window, self, mx, my) then
                hover = candidate
            end
        end
        self:setStencilRect(0, 0, self:getWidth(), self:getHeight())
        for _, link in ipairs(self._mcpLinks or {}) do
            local y = link.y + link.height - 1
            if y + self:getYScroll() >= 0 and y + self:getYScroll() < self:getHeight() then
                local r, g, b = 0.94, 0.69, 0.34
                if link.color then r, g, b = link.color[1], link.color[2], link.color[3] end
                self:drawRect(link.x, y, link.width, 1,
                    (self.contentTransparency or 1) * (hover == link and 0.95 or 0.50), r, g, b)
            end
        end
        self:clearStencilRect()
        if self.doRepaintStencil then self:repaintStencilRect(0, 0, self:getWidth(), self:getHeight()) end
        if WinterHomeItemLinksClient then WinterHomeItemLinksClient.hover(window, hover) end
        B.sync(window)
        return result
    end
    mmo.needsRebuild = true
    B.sync(window)
end

local markerSerial = 0
local function installRebuild(mmo)
    local original = mmo.rebuild
    mmo.rebuild = function(...)
        local window = mmo.window
        if not window or not window.messagePanel or not window._mcpChatInstalled then return original(...) end
        local panel, source, copies, markers = window.messagePanel, mmo.messages, {}, {}
        markerSerial = markerSerial + 1
        -- A private token prevents player-provided rich text from impersonating
        -- an author boundary. Only synthetic copies receive these markers.
        local token = tostring({}):gsub("[^%w]", "") .. tostring(markerSerial)
        for index, record in ipairs(source) do
            local copy = {}
            for key, value in pairs(record) do copy[key] = value end
            local first, last = "MCPBEGIN" .. token .. ":" .. index, "MCPEND" .. token .. ":" .. index
            local name = not record.isServer and D.validName(record.author)
                and option(mmo, "showAuthor", true) and record.author or nil
            markers[first], markers[last] = {body = true, username = name}, {}
            local body = record.bodyIsRichText and record.body or escaped(record.body)
            if WinterHomeItemLinksClient then
                body = WinterHomeItemLinksClient.body(record, body, escaped, function(id, slot, label, color)
                    local stem = "MCPITEM" .. token .. ":" .. index .. ":" .. slot
                    markers[stem] = {token = id, slot = slot, label = label, color = color}
                    markers[stem .. "END"] = {itemEnd = true}
                    return "<" .. stem .. ">", "<" .. stem .. "END>"
                end)
            end
            copy.body = "<" .. first .. ">" .. tostring(body or "") .. "<" .. last .. ">"
            copy.bodyIsRichText = true
            copies[index] = copy
        end
        panel._mcpMarkers = markers
        mmo.messages = copies
        local ok, result = pcall(original, ...)
        mmo.messages = source
        if not ok then
            panel._mcpLinks = {}
            error(result)
        end
        return result
    end
end

function B.tick()
    local mmo = MMORPGChat
    if not mmo or type(mmo.rebuild) ~= "function" then return end
    if not mmo._mcpBridgeInstalled then
        mmo._mcpBridgeInstalled = true
        installRebuild(mmo)
    end
    if mmo.window and mmo.window.messagePanel then
        installWindow(mmo, mmo.window)
        if WinterHomeItemLinksClient and not mmo.window._whItemLinks then
            WinterHomeItemLinksClient.install(mmo, mmo.window)
        end
        if not mmo.window:getIsVisible() and mmo.window._mcpPressed then release(mmo.window, true) end
        B.sync(mmo.window)
    end
    if WinterHomeItemLinksClient and (not mmo.window or not mmo.window:getIsVisible()
            or not mmo.window.messagePanel or not mmo.window.messagePanel:getIsVisible()) then
        WinterHomeItemLinksClient.hover(nil, nil)
    end
end

if Events.OnTick then Events.OnTick.Add(B.tick) end
if Events.OnGameStart then Events.OnGameStart.Add(B.tick) end
return B
