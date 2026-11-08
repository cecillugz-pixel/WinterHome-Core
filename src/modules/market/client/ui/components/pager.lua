require "MewrenTrading/ui/primitives"

-- Client presentation only: never changes the native server page size or storage.
local Pager = {}

function Pager.New(owner, context, pageSize, onChanged)
    local p = { owner = owner, context = context, pageSize = pageSize, page = 1, total = 0, pages = 1 }
    local function change(_, button)
        local nextPage = math.max(1, math.min(p.pages, p.page + button.pageDelta))
        if nextPage ~= p.page then p.page = nextPage; onChanged() end
    end
    p.previous = context.primitives.CreateButton(0, 0, 1, 1, context.text("Market_Previous"), owner, change, "muted")
    p.next = context.primitives.CreateButton(0, 0, 1, 1, context.text("Market_Next"), owner, change, "muted")
    p.previous.pageDelta = -1; p.next.pageDelta = 1
    for _, button in ipairs({ p.previous, p.next }) do
        button:initialise(); button:instantiate(); owner:addChild(button)
    end
    return setmetatable(p, { __index = Pager })
end

function Pager:Slice(rows)
    self.total = #rows
    self.pages = math.max(1, math.ceil(self.total / self.pageSize))
    self.page = math.max(1, math.min(self.pages, self.page))
    self.previous:setEnable(self.page > 1); self.next:setEnable(self.page < self.pages)
    local result = {}
    local start = (self.page - 1) * self.pageSize + 1
    for i = start, math.min(#rows, start + self.pageSize - 1) do result[#result + 1] = rows[i] end
    return result
end

function Pager:Layout(x, y, width, height)
    local buttonWidth = math.min(100, math.max(1, math.floor((width - 90) / 2)))
    self.x, self.y, self.width, self.height = x, y, width, height
    self.previous:setX(x); self.previous:setY(y); self.previous:setWidth(buttonWidth); self.previous:setHeight(height)
    self.next:setX(x + width - buttonWidth); self.next:setY(y); self.next:setWidth(buttonWidth); self.next:setHeight(height)
end

function Pager:Render()
    if self.x == nil then return end
    local c = self.context.theme.Colors.TextMuted
    self.owner:drawTextCentre(tostring(self.page) .. " / " .. tostring(self.pages), self.x + self.width / 2,
        self.y + math.max(0, math.floor((self.height - self.context.theme.Metrics.SmallFontHeight) / 2)),
        c.r, c.g, c.b, 1, UIFont.Small)
end

return Pager
