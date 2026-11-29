-- B42 inventory/loot name coloring. Reads the real item tier directly from pane.items.
require "ISUI/ISInventoryPane"
local Q = require "WinterHomeItemQuality/ItemQuality"
local T = {installed = false}

local function namesOf(item, pane)
    if not item then return nil, nil end
    local getName = item.getName
    if not getName then return nil, nil end
    local ok0, name0 = pcall(getName, item)
    local plain = ok0 and type(name0) == "string" and name0 ~= "" and name0 or nil
    local playerName = nil
    if pane and getSpecificPlayer and pane.player ~= nil then
        local pok, player = pcall(getSpecificPlayer, pane.player)
        if pok and player then
            local ok1, name1 = pcall(getName, item, player)
            if ok1 and type(name1) == "string" and name1 ~= "" and name1 ~= plain then
                playerName = name1
            end
        end
    end
    return plain, playerName
end

local function rowTier(row)
    if not row then return nil end
    if type(row) ~= "table" or type(row.items) ~= "table" then
        local tier = Q.getTier(row)
        if not tier or tier == 1 then return nil end
        return tier, row, false, nil
    end
    local items = row.items
    local first = items[1]
    if not first then return nil end
    local tier = Q.getTier(first)
    if not tier or tier == 1 then return nil end
    -- A mixed stack has no single truthful quality; keep its group header native.
    for i = 2, #items do
        if Q.getTier(items[i]) ~= tier then return nil end
    end
    local grouped = (type(row.count) == "number" and row.count > 2) or #items > 2
    return tier, first, grouped, row
end

local function matchesExpectedName(shown, expected, grouped, group)
    if type(expected) ~= "string" or expected == "" then return false end
    if grouped and group and type(group.count) == "number" and group.count > 2 then
        local counted = expected .. " (" .. (group.count - 1) .. ")"
        if shown == counted then return true end
        if #shown >= 4 and shown:sub(-3) == "..." and counted:sub(1, #shown - 3) == shown:sub(1, -4) then
            return true
        end
    end
    if shown == expected then return true end
    local len = #expected
    if #shown > len and shown:sub(1, len) == expected then
        local nextChar = shown:sub(len + 1, len + 1)
        if nextChar == " " or nextChar == "(" or nextChar == "[" then return true end
    end
    if #shown >= 4 and shown:sub(-3) == "..." and expected:sub(1, #shown - 3) == shown:sub(1, -4) then
        return true
    end
    return false
end

function T.colorForRow(pane, shown, x, y)
    if not pane or pane._whInDetails then return nil end
    if type(shown) ~= "string" or shown == "" or type(pane.items) ~= "table"
        or type(x) ~= "number" or type(y) ~= "number" then return nil end
    local col2, h, header = pane.column2, pane.itemHgt, pane.headerHgt
    if type(col2) ~= "number" or type(h) ~= "number" or h <= 0
        or type(header) ~= "number" then return nil end
    -- Stay strictly inside the name column (covers both collapsed headers and indented expanded rows,
    -- while excluding icons to the left and category/detail columns at column3+).
    if x < col2 then return nil end
    local col3 = pane.column3
    if type(col3) == "number" and col3 > col2 then
        if x >= col3 then return nil end
    elseif x > col2 + 48 then
        return nil
    end
    if y < header then return nil end
    local rowIndex = math.floor((y - header) / h)
    if rowIndex < 0 then return nil end
    local row = pane.items[rowIndex + 1]
    local tier, item, grouped, group = rowTier(row)
    if not tier or tier == 1 or not item then return nil end
    local rowName = group and type(group.name) == "string" and group.name or nil
    local plainName, playerName = namesOf(item, pane)
    if matchesExpectedName(shown, plainName, grouped, group)
        or (playerName and matchesExpectedName(shown, playerName, grouped, group))
        or (rowName and rowName ~= plainName and rowName ~= playerName
            and matchesExpectedName(shown, rowName, grouped, group)) then
        return Q.getColor(tier)
    end
    return nil
end

function T.install()
    if T.installed or not ISInventoryPane or type(ISInventoryPane.renderdetails) ~= "function" then return end
    if type(ISInventoryPane.drawItemDetails) == "function" then
        local originalDetails = ISInventoryPane.drawItemDetails
        ISInventoryPane.drawItemDetails = function(self, ...)
            if not self then return originalDetails(self, ...) end
            local prev = self._whInDetails
            self._whInDetails = true
            local result = {pcall(originalDetails, self, ...)}
            self._whInDetails = prev
            if not result[1] then error(result[2], 0) end
            return unpack(result, 2)
        end
    end
    local original = ISInventoryPane.renderdetails
    ISInventoryPane.renderdetails = function(self, doDragged, ...)
        if not self or doDragged ~= false or type(self.drawText) ~= "function" then
            return original(self, doDragged, ...)
        end
        local saved = rawget(self, "drawText")
        local delegate = self.drawText
        self.drawText = function(ui, shown, x, y, r, g, b, a, font, ...)
            local color = ui == self and T.colorForRow(self, shown, x, y) or nil
            if color then r, g, b = color[1], color[2], color[3] end
            return delegate(ui, shown, x, y, r, g, b, a, font, ...)
        end
        local result = {pcall(original, self, doDragged, ...)}
        self.drawText = saved
        if not result[1] then error(result[2], 0) end
        return unpack(result, 2)
    end
    T.installed = true
end

if Events and Events.OnGameStart then Events.OnGameStart.Add(T.install) end
return T
