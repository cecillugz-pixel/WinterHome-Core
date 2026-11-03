require "MewrenTrading/ui/theme"

YeseMarket = YeseMarket or {}

-- 批量选择共用组件：选择集操作 + 主题化复选框绘制 + 行内命中区域辅助。
-- 命中检测模式与 animal_management.lua 行内按钮一致：绘制时把矩形记录在行上
-- （_checkLeft/Right/Top/Bottom），点击时拿列表的 getMouseX/Y 直接比较。
local BatchSelect = {}
YeseMarket.UIBatchSelect = BatchSelect

local Theme = YeseMarket.UITheme

function BatchSelect.New()
    return { values = {} }
end

local function normalizedKey(key)
    local value = tostring(key or "")
    if value == "" then
        return nil
    end
    return value
end

local function values(set)
    if type(set) ~= "table" then
        return {}
    end
    set.values = type(set.values) == "table" and set.values or {}
    return set.values
end

function BatchSelect.Toggle(set, key)
    key = normalizedKey(key)
    if set == nil or key == nil then
        return false
    end
    local selected = values(set)
    if selected[key] == true then
        selected[key] = nil
        return false
    end
    selected[key] = true
    return true
end

function BatchSelect.Clear(set)
    if type(set) ~= "table" then
        return
    end
    set.values = {}
end

function BatchSelect.Count(set)
    local count = 0
    for _, checked in pairs(values(set)) do
        if checked == true then
            count = count + 1
        end
    end
    return count
end

function BatchSelect.IsChecked(set, key)
    key = normalizedKey(key)
    if set == nil or key == nil then
        return false
    end
    return values(set)[key] == true
end

-- 把列表中所有能取出 key 的行加入选择集（不清除已有选择）。
-- keyOf(row) 返回行标识，返回空串/nil 的行跳过。
function BatchSelect.SelectAllFromList(set, list, keyOf)
    if set == nil or type(keyOf) ~= "function" then
        return 0
    end
    local added = 0
    for _, row in ipairs(type(list) == "table" and list or {}) do
        local key = normalizedKey(keyOf(row))
        if key ~= nil and values(set)[key] ~= true then
            values(set)[key] = true
            added = added + 1
        end
    end
    return added
end

-- 主题化复选框：选中态用 Action 填充 + 浅色内块，禁用态整体降透明度。
function BatchSelect.DrawCheckbox(host, x, y, size, checked, enabled)
    if host == nil then
        return
    end
    local colors = Theme.Colors
    size = math.max(10, math.floor(tonumber(size) or 18))
    local disabled = enabled == false
    local alpha = disabled and 0.45 or 1
    Theme.DrawRoundedSurface(host, x, y, size, size, {
        fill = checked and colors.Action or colors.ControlFill,
        alpha = alpha,
        border = checked and colors.Action or colors.BorderSoft,
        borderAlpha = disabled and 0.4 or 0.8,
        radius = 4,
    })
    if checked then
        local inner = math.max(4, size - 10)
        local offset = math.floor((size - inner) / 2)
        Theme.DrawRoundedSurface(host, x + offset, y + offset, inner, inner, {
            fill = colors.Text,
            alpha = alpha,
            borderVisible = false,
            radius = 2,
        })
    end
end

function BatchSelect.RecordHitRect(row, x, y, size)
    if type(row) ~= "table" then
        return
    end
    size = tonumber(size) or 0
    row._checkLeft = tonumber(x) or 0
    row._checkRight = (tonumber(x) or 0) + size
    row._checkTop = tonumber(y) or 0
    row._checkBottom = (tonumber(y) or 0) + size
end

function BatchSelect.HitTest(row, mouseX, mouseY)
    if type(row) ~= "table" then
        return false
    end
    mouseX = tonumber(mouseX) or -1
    mouseY = tonumber(mouseY) or -1
    return mouseX >= tonumber(row._checkLeft or math.huge) and mouseX < tonumber(row._checkRight or -1)
        and mouseY >= tonumber(row._checkTop or math.huge) and mouseY < tonumber(row._checkBottom or -1)
end

return BatchSelect
