if not isServer() then return end

local L = require "MewrenCharacterPanel/MCP_ItemLinks"
local Transport = require "MewrenActivity/MAC_Transport"
local lastSend = setmetatable({}, {__mode = "k"})
local deliveryCredits, creditAt = 8, 0
local streams = {world = "all", nearby = "s", private = "w"}

local function streamEnabled(mode, options)
    local code = streams[mode]
    if not code or (mode == "world" and options:getBoolean("GlobalChat") ~= true) then return false end
    local enabled = "," .. tostring(options:getOption("ChatStreams") or ""):gsub('"', "") .. ","
    return enabled:find("," .. code .. ",", 1, true) ~= nil
end

local function inSayRange(sender, viewer)
    -- B42.22.2's default SayChat uses 2D Euclidean distance < 30 tiles.
    local dx, dy = sender:getX() - viewer:getX(), sender:getY() - viewer:getY()
    return dx * dx + dy * dy < 900
end

-- Native item serialization includes a bag's nested items and custom mod data.
-- Bound the work before entering the Java packet writer.
local function budgetValue(value, budget, depth)
    budget.left = budget.left - (type(value) == "string" and (#value * 4 + 4) or 16)
    if budget.left < 0 then return false end
    if type(value) ~= "table" then return true end
    if depth >= 8 then return false end
    for key, entry in pairs(value) do
        if not budgetValue(key, budget, depth + 1)
                or not budgetValue(entry, budget, depth + 1) then return false end
    end
    return true
end

local function budgetItem(item, budget, depth)
    budget.left = budget.left - 1024
    if budget.left < 0 or depth > 5 then return false end
    -- B42.23 may not expose getByteData to Lua.
    if item.getByteData and item:getByteData() then return false end
    if item:hasModData() and not budgetValue(item:getModData(), budget, 0) then return false end
    if item:IsInventoryContainer() then
        local list = item:getItemContainer():getItems()
        for i = 0, list:size() - 1 do
            if not budgetItem(list:get(i), budget, depth + 1) then return false end
        end
    elseif item:IsWeapon() then
        local parts = item:getAllWeaponParts()
        for i = 0, parts:size() - 1 do
            if not budgetItem(parts:get(i), budget, depth + 1) then return false end
        end
    end
    return true
end

local function share(player, args)
    if not player or player:isDead() or player:isAllChatMuted() or type(args) ~= "table"
            or not L.validToken(args.token) or type(args.body) ~= "string"
            or type(args.links) ~= "table" or #args.links < 1 or #args.links > L.MAX_LINKS then return end
    local options = getServerOptions()
    local mode = args.mode
    if not streamEnabled(mode, options) or #args.body == 0
            or #args.body + L.wireLength > options:getInteger("ChatMessageCharacterLimit") then return end
    local now = getTimestampMs()
    if now < (lastSend[player] or 0) then return end
    deliveryCredits = math.min(8, deliveryCredits + math.max(0, now - creditAt) / 250)
    creditAt = now
    if deliveryCredits < 1 then return end

    local author, online = player:getUsername(), Transport.players()
    local recipient
    if mode == "private" then
        if type(args.recipient) ~= "string" or #args.recipient > 100 then return end
        local name = args.recipient:lower()
        for i = 0, online:size() - 1 do
            local candidate = online:get(i)
            if candidate and candidate:getUsername():lower() == name then
                recipient = candidate
                break
            end
        end
        if not recipient or recipient == player then return end
    end
    lastSend[player] = now + math.max(3000, options:getInteger("ChatMessageSlowModeTime") * 1000)

    local spans = L.brackets(args.body)
    local inventory, items, used = player:getInventory(), {}, {}
    local budget = {left = 24 * 1024}
    for _, link in ipairs(args.links) do
        if type(link) ~= "table" or type(link.slot) ~= "number"
                or not spans[link.slot] or used[link.slot] or type(link.id) ~= "number"
                or link.id % 1 ~= 0 or link.id < -2147483648 or link.id > 2147483647 then return end
        local item = inventory:getItemWithIDRecursiv(link.id)
        if not item or not budgetItem(item, budget, 0) then return end
        used[link.slot] = true
        items[#items + 1] = {slot = link.slot, item = item, weapon = L.weaponState(item)}
    end

    -- The command codec synchronously serializes the server's real item into
    -- each targeted packet. No inventory mutation, clone ID, public lookup
    -- endpoint or later read of the live item is required.
    deliveryCredits = deliveryCredits - 1
    local payload = {token = args.token, author = author, chatType = L.channels[mode],
        body = args.body, entries = items}
    Transport.reply(player, L.MODULE, "snapshot", payload)
    if recipient then
        Transport.reply(recipient, L.MODULE, "snapshot", payload)
        return
    end
    for i = 0, online:size() - 1 do
        local viewer = online:get(i)
        if viewer and viewer ~= player and (mode == "world" or inSayRange(player, viewer)) then
            Transport.reply(viewer, L.MODULE, "snapshot", payload)
        end
    end
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module == L.MODULE and command == "share" then share(player, args) end
end)
