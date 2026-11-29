if not isClient() then return end

require "ISUI/ISToolTipInv"
local L = require "MewrenCharacterPanel/MCP_ItemLinks"
local Transport = require "MewrenActivity/MAC_Transport"
local Quality = require "WinterHomeItemQuality/ItemQuality"
local C = {}
WinterHomeItemLinksClient = C

local snapshots, order = {}, {}
-- Retain only verified RGB metadata for as long as the original chat record lives.
-- Weak keys allow chat history eviction to release it without a second TTL.
local recordColors = setmetatable({}, {__mode = "k"})
local tooltip, activeItem, activePlayer, activeOwner
local sendFunctions = {world = "processGeneralMessage", nearby = "processSayMessage", private = "proceedPM"}
local neutral = {0.90, 0.91, 0.94}
-- Ordinary links retain the existing chat's neutral appearance.
local function color(item)
    return Quality.getItemColor(item) or neutral
end

local function live(token)
    local snapshot = snapshots[token]
    if snapshot and getTimestamp() < snapshot.expires then return snapshot end
end

local function receive(module, command, args)
    if module ~= L.MODULE or command ~= "snapshot" or type(args) ~= "table"
            or not L.validToken(args.token) or snapshots[args.token]
            or type(args.entries) ~= "table" or #args.entries > L.MAX_LINKS then return end
    local items = {}
    for _, entry in ipairs(args.entries) do
        local item = entry.item
        if item and instanceof(item, "InventoryItem") and not item:getContainer() and not item:getWorldItem() then
            local ok, restored = pcall(L.restoreWeaponState, item, entry.weapon)
            if ok and restored then
                -- Preview objects never go into an inventory or the world.
                item:setID(-1)
                items[entry.slot] = {item = item, color = color(item)}
            end
        end
    end
    snapshots[args.token] = {items = items, author = args.author, body = args.body,
        chatType = args.chatType, expires = getTimestamp() + L.TTL}
    order[#order + 1] = args.token
    while #order > 96 or (#order > 0 and not live(order[1])) do
        snapshots[table.remove(order, 1)] = nil
    end
    if MMORPGChat then MMORPGChat.needsRebuild = true end
end

function C.body(record, body, escape, mark)
    if record.isServer then return body end
    local text, token = L.splitWire(body)
    if not token then return body end
    local snapshot = live(token)
    if snapshot and (record.author ~= snapshot.author or record.chatType ~= snapshot.chatType
            or escape(snapshot.body) ~= text) then return text end
    local retained = recordColors[record]
    if retained and (retained.token ~= token or retained.author ~= record.author
            or retained.chatType ~= record.chatType or retained.text ~= text) then retained = nil end
    if snapshot and not retained then
        local colors = {}
        for slot, link in pairs(snapshot.items) do
            colors[slot] = link.color
        end
        retained = {token = token, author = record.author, chatType = record.chatType,
            text = text, colors = colors}
        recordColors[record] = retained
    end
    if not retained then return text end
    local parts, pos = {}, 1
    for slot, span in ipairs(L.brackets(text)) do
        local c = retained.colors[slot]
        if c then
            parts[#parts + 1] = text:sub(pos, span.first - 1)
            local label = text:sub(span.first, span.last)
            local first, last = "", ""
            -- Expired snapshots no longer produce interactive hit targets.
            if snapshot and snapshot.items[slot] then first, last = mark(token, slot, label, c) end
            parts[#parts + 1] = string.format("<PUSHRGB:%.4f,%.4f,%.4f>%s%s%s<POPRGB>",
                c[1], c[2], c[3], first, label, last)
            pos = span.last + 1
        end
    end
    parts[#parts + 1] = text:sub(pos)
    return table.concat(parts)
end

function C.isTooltipElement(ui)
    return tooltip ~= nil and ui ~= nil and (ui == tooltip or ui == tooltip.javaObject)
end

function C.isTooltipBlocking(window, screenX, screenY)
    if not tooltip or activeItem == nil or not tooltip:getIsVisible() then return false end
    if window and activeOwner ~= window then return false end
    if tooltip.isMouseOver and tooltip:isMouseOver() then return true end
    local x = tooltip.getAbsoluteX and tooltip:getAbsoluteX() or tooltip:getX()
    local y = tooltip.getAbsoluteY and tooltip:getAbsoluteY() or tooltip:getY()
    local w, h = tooltip:getWidth(), tooltip:getHeight()
    return x and y and w and h
        and screenX >= x and screenX < x + w and screenY >= y and screenY < y + h
end

function C.hover(window, link)
    local snapshot = link and link.token and live(link.token)
    local item = snapshot and snapshot.items[link.slot]
    if item and not (ISContextMenu and ISContextMenu.instance and ISContextMenu.instance.visibleCheck) then
        if not tooltip then
            tooltip = ISToolTipInv:new(nil)
            tooltip:initialise()
            tooltip:instantiate()
            tooltip:setAlwaysOnTop(true)
            if tooltip.setWantMouseEvents then tooltip:setWantMouseEvents(false) end
            if tooltip.javaObject and tooltip.javaObject.setConsumeMouseEvents then
                tooltip.javaObject:setConsumeMouseEvents(false)
            end
        end
        local player = getSpecificPlayer and getSpecificPlayer(0) or nil
        local showing = activeItem ~= nil and tooltip:getIsVisible()
        if activePlayer ~= player then
            tooltip:setCharacter(player)
            activePlayer = player
        end
        if activeItem ~= item.item then
            tooltip:setItem(item.item)
            activeItem = item.item
        end
        if not showing then
            tooltip:setOwner(window)
            activeOwner = window
            tooltip:addToUIManager()
            tooltip:setVisible(true)
        elseif activeOwner ~= window then
            tooltip:setOwner(window)
            activeOwner = window
        end
    elseif tooltip and (activeItem ~= nil or tooltip.item ~= nil or tooltip:getIsVisible()) then
        tooltip:setVisible(false)
        tooltip:removeFromUIManager()
        tooltip:setItem(nil)
        tooltip:setOwner(nil)
        activeItem = nil
        activePlayer = nil
        activeOwner = nil
    end
end

-- Rebase intact ranges over one text edit. The independent prefix/suffix
-- lengths detect ambiguous deletions across adjacent identical labels.
local function sync(entry, useCaret)
    local draft = entry._whItemDraft
    local text = entry:getText()
    if text == draft.text or #draft.links == 0 then
        draft.text = text
        return draft
    end
    local old, prefix, suffix = draft.text, 0, 0
    local limit = math.min(#old, #text)
    while prefix < limit and old:sub(prefix + 1, prefix + 1) == text:sub(prefix + 1, prefix + 1) do
        prefix = prefix + 1
    end
    while suffix < limit and old:sub(#old - suffix, #old - suffix) == text:sub(#text - suffix, #text - suffix) do
        suffix = suffix + 1
    end
    local delta, links = #text - #old, {}
    local left = math.min(prefix, limit - suffix)
    local right = math.max(prefix, limit - suffix) + math.max(0, -delta)
    if useCaret and delta ~= 0 and prefix + suffix >= limit then
        -- The post-edit caret resolves which repeated occurrence was edited.
        local start = entry:getCursorPos() - math.max(delta, 0)
        local finish = start + math.max(-delta, 0)
        if start >= 0 and start <= prefix and #old - finish <= suffix then
            left, right = start, finish
        end
    end
    for _, link in ipairs(draft.links) do
        if link.last <= left then
            links[#links + 1] = link
        elseif link.first > right then
            link.first, link.last = link.first + delta, link.last + delta
            links[#links + 1] = link
        end
    end
    draft.text, draft.links = text, links
    return draft
end

local function selectedLinks(draft, prefixLength, body)
    local leading = #body - #body:gsub("^%s+", "")
    local base = prefixLength + leading
    local positions, links = {}, {}
    for _, link in ipairs(draft.links) do positions[link.first - base] = link end
    for slot, span in ipairs(L.brackets(L.trim(body))) do
        local link = positions[span.first]
        if link and link.last == span.last + base then
            links[#links + 1] = {slot = slot, id = link.id}
        end
    end
    return links
end

function C.install(mmo, window)
    local entry = window.textEntry
    if not entry or window._whItemLinks or type(window.sendCurrentMessage) ~= "function" then return end
    window._whItemLinks = true
    entry._whItemDraft = {text = entry:getText(), links = {}}
    local oldChange, oldSet = entry.onTextChange, entry.setText
    entry.onTextChange = function(self, ...)
        sync(self, true)
        if oldChange then return oldChange(self, ...) end
    end
    entry.setText = function(self, text, ...)
        self._whItemDraft.links = {}
        local result = oldSet(self, text, ...)
        self._whItemDraft.text = self:getText()
        return result
    end

    local send = window.sendCurrentMessage
    window.sendCurrentMessage = function(self, ...)
        local draft, mode = sync(entry), mmo.sendMode
        local name = sendFunctions[mode]
        local nativeSend = name and _G[name]
        if #draft.links == 0 or type(nativeSend) ~= "function" then return send(self, ...) end
        local safeText = draft.text:gsub("[\n\r]", " ")
        local text = L.trim(safeText)
        local prefixLength = #safeText - #safeText:gsub("^%s+", "")
        local body, to, recipient = L.splitDraft(mode, text)
        local links = body and selectedLinks(draft, prefixLength + #to, body)
        if not links or #links == 0 then return send(self, ...) end
        body = L.trim(body)
        if #body + #to + L.wireLength > getServerOptions():getInteger("ChatMessageCharacterLimit") then
            if HaloTextHelper then HaloTextHelper.addText(getSpecificPlayer(0), getText("UI_MCP_ItemLinkTooLong")) end
            return false
        end
        local token = getRandomUUID():gsub("%-", "")
        local dispatched
        -- Only the selected native send call sees the suffix. MMORPGChat still
        -- owns validation, slow mode, history, drafts and every normal send.
        _G[name] = function(message)
            local result = nativeSend(message .. L.suffix(token))
            dispatched = true
            return result
        end
        local ok, result = pcall(send, self, ...)
        _G[name] = nativeSend
        if not ok then error(result) end
        if result and dispatched then
            Transport.send(getSpecificPlayer(0), L.MODULE, "share",
                {token = token, mode = mode, body = body, recipient = recipient, links = links})
        end
        return result
    end
end

local function addLink(window, player, item)
    local draft, entry = sync(window.textEntry), window.textEntry
    if #draft.links >= L.MAX_LINKS then return end
    window:focusInput()
    draft = sync(entry)
    local text = draft.text
    local pos = math.max(0, math.min(entry:getCursorPos(), #text))
    if MMORPGChat.sendMode == "private" then
        local _, prefix = L.splitDraft("private", (text:gsub("^%s+", "")))
        if not prefix then
            if HaloTextHelper then HaloTextHelper.addText(player, getText("UI_MCP_ItemLinkRecipient")) end
            return
        end
        pos = math.max(pos, #prefix + (#text - #text:gsub("^%s+", "")))
    end
    local name = item:getName():gsub("[%c]", " "):gsub("%[", "［"):gsub("%]", "］")
    local label = "[" .. name .. "]"
    local output = text:sub(1, pos) .. label .. text:sub(pos + 1)
    if #output + L.wireLength > getServerOptions():getInteger("ChatMessageCharacterLimit") then
        if HaloTextHelper then HaloTextHelper.addText(player, getText("UI_MCP_ItemLinkTooLong")) end
        return
    end
    local edited = {}
    for _, link in ipairs(draft.links) do
        if link.last <= pos then
            edited[#edited + 1] = link
        elseif link.first > pos then
            link.first, link.last = link.first + #label, link.last + #label
            edited[#edited + 1] = link
        end
    end
    edited[#edited + 1] = {first = pos + 1, last = pos + #label, id = item:getID()}
    entry:setText(output)
    entry:setCursorPos(pos + #label)
    draft.links = edited
end

Events.OnFillInventoryObjectContextMenu.Add(function(playerNum, context, items)
    local mmo = MMORPGChat
    local window = mmo and mmo.window
    local player = playerNum == 0 and getSpecificPlayer(playerNum)
    if not player or not window or not window._whItemLinks or not sendFunctions[mmo.sendMode] then return end
    local selected = items[1]
    local item = selected and (instanceof(selected, "InventoryItem") and selected
        or (type(selected) == "table" and selected.items and selected.items[1]))
    if not item or item:getOutermostContainer() ~= player:getInventory() then return end
    local option = context:addOption(getText("UI_MCP_ItemLinkShare"), window, addLink, player, item)
    option.notAvailable = #sync(window.textEntry).links >= L.MAX_LINKS
end)

Events.OnServerCommand.Add(receive)
Events.OnGameStart.Add(function()
    C.hover(nil, nil)
    snapshots, order = {}, {}
    recordColors = setmetatable({}, {__mode = "k"})
end)
