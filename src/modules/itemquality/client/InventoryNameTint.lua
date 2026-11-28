-- B42 inventory/loot name coloring. Only intercept the actual native row.
require "ISUI/ISInventoryPane"
local Q = require "WinterHomeItemQuality/ItemQuality"
local T = {installed = false}
local function nameOf(item, pane)
    if not item or not item.getName then return nil end
    local ok, name = pcall(item.getName, item, getSpecificPlayer(pane.player))
    if ok then return name end
end
local function rowTier(row)
    if type(row) ~= "table" or type(row.items) ~= "table" then
        return Q.getTier(row), row, false
    end
    local first = row.items[1]
    if not first then return nil end
    local tier = Q.getTier(first)
    if not tier or tier == 1 then return nil end
    -- A mixed stack has no single truthful quality; don't tint its header.
    for i = 2, #row.items do
        if Q.getTier(row.items[i]) ~= tier then return nil end
    end
    return tier, first, row.count and row.count > 2
end
function T.colorForRow(pane, shown, x, y)
    if type(shown) ~= "string" or type(pane.items) ~= "table"
        or type(x) ~= "number" or type(y) ~= "number" then return nil end
    local col, h, header, font = pane.column2, pane.itemHgt, pane.headerHgt, pane.fontHgt
    if type(col) ~= "number" or type(h) ~= "number" or h <= 0
        or type(header) ~= "number" or type(font) ~= "number" then return nil end
    -- Native name column uses column2+8 and row baseline below the header.
    if math.abs(x - col - 8) > 0.5 then return nil end
    local index = (y - header - (h - font) / 2) / h
    local rowIndex = math.floor(index + 0.5)
    if rowIndex < 0 or math.abs(index - rowIndex) > 0.03 then return nil end
    local tier, item, grouped = rowTier(pane.items[rowIndex + 1])
    if not tier or tier == 1 or not item then return nil end
    local name = nameOf(item, pane)
    if type(name) ~= "string" then return nil end
    if grouped then
        local group = pane.items[rowIndex + 1]
        if shown ~= name .. " (" .. (group.count - 1) .. ")" then return nil end
    elseif shown ~= name then
        return nil
    end
    return Q.getColor(tier)
end
function T.install()
    if T.installed or not ISInventoryPane or type(ISInventoryPane.renderdetails) ~= "function" then return end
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
