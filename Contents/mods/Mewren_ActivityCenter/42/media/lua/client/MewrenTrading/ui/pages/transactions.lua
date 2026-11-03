require "ISUI/ISPanel"
require "MewrenTrading/ui/page_registry"
local Pager = require "MewrenTrading/ui/components/pager"
local Flow = require "MewrenTrading/ui/flow_format"

local Page = {}
local function integer(v) return math.max(0, math.floor(tonumber(v) or 0)) end
local function localNow()
    if getTimestamp then return tonumber(getTimestamp()) or 0 end
    return 0
end
local function add(parent, child)
    child:initialise(); child:instantiate(); parent:addChild(child); return child
end
local function nameOf(item, fallback)
    if YeseMarket.ItemDisplayName then return tostring(YeseMarket.ItemDisplayName(item, fallback or item)) end
    return tostring(fallback or item or "")
end

function Page.Create(context, kind)
    local root = ISPanel:new(0, 0, 1, 1)
    root:initialise(); root:instantiate()
    root.context, root.kind = context, kind
    root.background, root.border, root.active = false, false, false
    root.rows, root.playerState = {}, {}
    local text, primitives = context.text, context.primitives
    local titleKeys = { pending = "Market_Pending", history = "Market_History", myListings = "Market_MyListings", myBuyOrders = "Market_MyBuyOrders" }
    root.list = add(root, primitives.CreateList(0, 0, 1, 1))
    root.list.itemheight = context.theme.Metrics.SmallFontHeight * 3 + 16
    root.pager = Pager.New(root, context, kind == "myBuyOrders" and 20 or 6, function()
        if kind == "myBuyOrders" then root:requestOrders() else root:rebuild() end
    end)
    root.claim = add(root, primitives.CreateButton(0, 0, 1, 1, text("LotteryClaimAll"), root,
        function(target) target:claimAll() end, "success"))
    root.claim:setVisible(kind == "pending")
    function root:serverNow()
        local state = self.playerState
        if tonumber(state.serverTimeOffset) then return localNow() + tonumber(state.serverTimeOffset) end
        return math.max(tonumber(state.serverNow) or 0, localNow())
    end
    function root:ready(row) return row.kind ~= "pending" or (tonumber(row.raw.availableAt) or 0) <= self:serverNow() end
    function root:claimAll()
        if self.waiting then return end
        local items = false
        for _, row in ipairs(self.rows) do
            if row.kind == "pending" and self:ready(row) then items = true end
        end
        if not items then return end
        self.waiting = true
        local sent = false
        if items then sent = context.actions.Send("ClaimAllPendingItems", {}) == true or sent end
        self.waiting = sent
    end
    function root:act(row)
        if not self.active or self.waiting or not row or not self:ready(row) then return end
        local command, args
        if row.kind == "pending" then command, args = "ClaimPendingItems", { id = row.raw.id, amount = row.raw.amount }
        elseif row.kind == "listing" and row.raw.isMine == true then command, args = "CancelTrade", { id = row.raw.id }
        elseif row.kind == "buyOrder" and row.raw.isMine == true then command, args = "CancelBuyOrder", { id = row.raw.id } end
        if command then self.waiting = context.actions.Send(command, args) == true end
    end
    root.list:setOnMouseDownFunction(root, function(target, row) target:act(row) end)
    function root.list:doDrawItem(y, entry)
        local row, c = entry.item, context.theme.Colors
        local w, fh = self.width - (context.theme.Metrics.ScrollBarWidth or 12) - 16, context.theme.Metrics.SmallFontHeight
        local function line(value, top, color)
            color = color or c.Text
            self:drawText(primitives.FitText(value, UIFont.Small, w), 8, y + top, color.r, color.g, color.b, 1, UIFont.Small)
        end
        self:drawRectBorder(0, y, self.width, self.itemheight, .5, c.BorderSoft.r, c.BorderSoft.g, c.BorderSoft.b)
        if row.kind == "flow" then
            line(Flow.typeText(row.raw) .. "  " .. (row.raw.direction == "in" and "+" or "-") .. tostring(row.raw.coins or 0), 6, c.Currency)
            line(Flow.detail(row.raw), 6 + fh, c.TextMuted)
            line(Flow.parties(row.raw), 6 + fh * 2, c.TextMuted)
        else
            line(row.name .. getText("IGUI_WinterHome0844_4d4655d116f7") .. tostring(row.kind == "buyOrder" and row.raw.remaining or row.raw.amount or 1), 6)
            if row.kind == "pending" and not root:ready(row) then
                local seconds = math.max(0, math.ceil((tonumber(row.raw.availableAt) or 0) - root:serverNow()))
                line(text("Market_Wait", tostring(math.floor(seconds / 60)), string.format("%02d", seconds % 60)), 6 + fh, c.TextMuted)
            elseif row.kind == "listing" or row.kind == "buyOrder" then
                line(text("Market_OrderPrice", tostring(row.raw.price or 0)), 6 + fh, c.Currency)
                line(text("Market_CancelOrder"), 6 + fh * 2, c.Action)
            else
                line(text(root.waiting and "Market_RequestPending" or "Market_ClickClaim"), 6 + fh, c.Success)
            end
        end
        entry.tooltip = row.name
        return y + self.itemheight
    end
    function root:requestOrders()
        local player = context.player
        self.ownerName = player and player.getUsername and tostring(player:getUsername() or "") or ""
        if self.ownerName == "" then return false end
        -- Native paged search is reused; only server-confirmed isMine rows can be acted on.
        local size = integer((YeseMarket.Config and YeseMarket.Config.TRADE_PAGE_SIZE) or (YeseMarket.Const and YeseMarket.Const.TRADE_PAGE_SIZE) or 20)
        return context.actions.Send("RequestTradePage", { page = self.pager.page, pageSize = math.max(10, size),
            filter = "buyOrder", sort = "newest", query = self.ownerName })
    end
    function root:rebuild()
        self.list:clear(); self.list.selected = 0; self.list:setYScroll(0)
        local visible
        if kind == "myBuyOrders" then
            visible = self.rows
            self.pager.previous:setEnable(self.pager.page > 1)
            self.pager.next:setEnable(self.pager.page < self.pager.pages)
        else visible = self.pager:Slice(self.rows) end
        for _, row in ipairs(visible) do self.list:addItem(row.name, row) end
    end
    function root:refresh(domains)
        if domains == nil or domains.full or domains.player or domains.trades then self.waiting = false end
        self.playerState = context.store.Snapshot(context.player).player or {}
        self.rows = {}
        if kind == "pending" then
            for _, row in ipairs(self.playerState.pendingDeliveries or {}) do
                if integer(row.amount) > 0 then self.rows[#self.rows + 1] = { kind = "pending", raw = row, name = nameOf(row.item) } end
            end

        elseif kind == "history" then
            for i, row in ipairs(self.playerState.recentAccountFlows or {}) do
                if i > 10 then break end
                self.rows[#self.rows + 1] = { kind = "flow", raw = row, name = Flow.typeText(row) }
            end
        else
            local state = YeseMarket.ClientTrades or {}
            if kind == "myListings" then
                for _, row in ipairs(state.mineListings or {}) do
                    if row.isMine == true then self.rows[#self.rows + 1] = { kind = "listing", raw = row, name = nameOf(row.item) } end
                end
            elseif state.pageReady == true and state.filter == "buyOrder" and state.query == self.ownerName then
                self.pager.page = math.max(1, integer(state.page))
                self.pager.pages = math.max(1, integer(state.totalPages))
                for _, entry in ipairs(state.pageRows or {}) do
                    if entry.kind == "buyOrder" and entry.row and entry.row.isMine == true then
                        self.rows[#self.rows + 1] = { kind = "buyOrder", raw = entry.row, name = nameOf(entry.row.item) }
                    end
                end
            end
        end
        self:rebuild()
    end
    function root:update()
        if not self.active or kind ~= "pending" then return end
        local ready = false
        for _, row in ipairs(self.rows) do if self:ready(row) then ready = true; break end end
        self.claim:setEnable(ready and not self.waiting)
    end
    function root:activate()
        self.active = true; self:setVisible(true); self.waiting = false
        if kind == "myBuyOrders" then self:requestOrders()
        elseif kind == "myListings" then context.actions.Send("RequestTradePage", { page = 1, filter = "listing", sort = "newest" }) end
        self:refresh({ full = true })
    end
    function root:deactivate() self.active = false; self:setVisible(false) end
    function root:destroy() self:deactivate() end
    function root:relayout(rect)
        self:setX(rect.x); self:setY(rect.y); self:setWidth(rect.w or rect.width); self:setHeight(rect.h or rect.height)
        local m, pad = context.theme.Metrics, 12
        local top, footer = m.PageTitleHeight + m.SmallFontHeight + 8, self.height - m.ControlHeight - pad
        self.list:setX(pad); self.list:setY(top); self.list:setWidth(math.max(1, self.width - pad * 2)); self.list:setHeight(math.max(1, footer - top - 8))
        self.pager:Layout(pad, footer, self.width - pad * 2, m.ControlHeight)
        self.claim:setX(math.max(pad, self.width - 150)); self.claim:setY(6); self.claim:setWidth(138); self.claim:setHeight(m.ControlHeight)
    end
    function root:render()
        local c, m = context.theme.Colors, context.theme.Metrics
        context.theme.DrawPageHeading(self,text(titleKeys[kind]))
        local hint = kind == "history" and "Market_RecentHistoryHint" or (kind == "myBuyOrders" and "Market_OwnOrderHint" or (kind == "myListings" and "Market_OwnListingsHint" or "Market_TransactionsHint"))
        self:drawText(primitives.FitText(text(hint), UIFont.Small, self.width - 24), 12, m.PageTitleHeight, c.TextMuted.r, c.TextMuted.g, c.TextMuted.b, 1, UIFont.Small)
        if #self.rows == 0 then self:drawText(text("Market_Empty"), 20, self.list.y + 10, c.TextMuted.r, c.TextMuted.g, c.TextMuted.b, 1, UIFont.Small) end
        self.pager:Render()
    end
    root:setVisible(false)
    return root
end
for _, kind in ipairs({ "pending", "history", "myListings", "myBuyOrders" }) do
    local id = kind
    YeseMarket.UIPageRegistry.Register(id, function(context) return Page.Create(context, id) end)
end
return Page
