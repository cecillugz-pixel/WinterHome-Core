-- Exercise the market's Lua entry points. UI/transport doubles stand in for a running game.
local clock, serverNow = 10000, 1000
getTimestampMs = function() return clock end
getTimestamp = function() return serverNow end
require = function() return nil end

local server = {
    Const = { TRADE_KEY = "trades", BUY_ORDER_KEY = "orders" },
    CommandArgs = function(args) return type(args) == "table" and args or {} end,
    SafeInt = function(value, fallback, minimum, maximum)
        return math.max(minimum or -2147483647, math.min(maximum or 2147483647, math.floor(tonumber(value) or fallback or 0)))
    end,
    SafeTrimmedString = function(value, length)
        return string.sub(tostring(value or ""), 1, length)
    end,
    GetScriptItem = function(item) return item == "Base.Katana" end,
    PlayerKey = function() return "buyer" end,
    RealTimeSeconds = getTimestamp,
    Transmit = function() end,
}
YeseMarketServer = server
YeseMarket = { TRADE_CATEGORIES = {}, UIPageRegistry = { Register = function() end } }
for _, id in ipairs({"all", "firearm", "ammo", "melee", "vehicle", "equipment", "medical",
        "food", "material", "tool", "farming", "electronics", "book", "growth", "other"}) do
    table.insert(YeseMarket.TRADE_CATEGORIES, {id, id})
end

local data, delivered, replies = {returns = {}}, {}, {}
local failSnapshot
server.DataBucket = function(key)
    assert(key == "buyer")
    return data
end
server.PlayerData = function() return data end
server.SendToPlayer = function(_, command, payload)
    assert(command == "Message")
    replies[#replies + 1] = payload
end
server.SendPlayerState = function() end

dofile("src/modules/market/server/state_sync.lua")
-- Keep the real Reply and avoid requiring game-player fields in this fixture.
server.SendPlayerState = function() end
dofile("src/modules/market/server/trade_service.lua")
server.AddInventoryItemFromSnapshot = function(_, snapshot)
    if snapshot == failSnapshot then return nil end
    delivered[#delivered + 1] = snapshot
    return snapshot
end
server.RemoveInventoryItem = function(_, snapshot)
    assert(delivered[#delivered] == snapshot)
    table.remove(delivered)
end

server.CreateBuyOrder(nil, { tradeRequestId = 23, price = 0 })
assert(replies[#replies].action == "CreateBuyOrder" and replies[#replies].tradeRequestId == 23)
assert(replies[#replies].key == "NeedTradePrice")
server.CreateBuyOrder(nil, { price = 0 })
assert(replies[#replies].tradeRequestId == nil)

local function snapshot(serial) return {serial = serial} end
local old1, old2, fresh1, fresh2 = snapshot(1), snapshot(2), snapshot(3), snapshot(4)
data.returns[1] = { item = "Base.Katana", amount = 2, source = "purchased_listing",
    availableAt = 1100, delayTradeId = "old", snapshots = {old1, old2} }
assert(server.QueueReturnedItems("buyer", "Base.Katana", 2, {fresh1, fresh2}, nil, "buy_order"))
assert(data.returns[2].availableAt == nil)
assert(server.FindDelayedTrade == nil and server.AdminInterceptDelayedTrade == nil)
failSnapshot = fresh2
server.ClaimAllPendingItems(nil, {})
assert(#delivered == 0 and #data.returns == 2 and data.returns[1].delayTradeId == "old")
failSnapshot = nil
server.ClaimAllPendingItems(nil, {})
assert(#delivered == 2 and delivered[1] == fresh1 and delivered[2] == fresh2)
assert(#data.returns == 1 and data.returns[1].snapshots[1] == old1)
serverNow = 1100
server.ClaimPendingItems(nil, { id = 1, amount = 1 })
assert(delivered[3] == old1 and data.returns[1].snapshots[1] == old2)
server.ClaimAllPendingItems(nil, {})
server.ClaimAllPendingItems(nil, {})
assert(#data.returns == 0 and #delivered == 4 and delivered[4] == old2)

local Control = {}
function Control:derive()
    local class = {}
    class.__index = class
    return setmetatable(class, {__index = self})
end
function Control:new(x, y, width, height)
    return setmetatable({
        items = {}, text = "", scroll = 0, x = x or 0, y = y or 0,
        width = width or 1, height = height or 1,
    }, {__index = self})
end
function Control:initialise() end
function Control:instantiate() end
function Control:addChild() end
function Control:setVisible(value) self.visible = value end
function Control:setEnable(value) self.enabled = value end
function Control:setEditable(value) self.editable = value end
function Control:setTitle(value) self.title = value end
function Control:setText(value) self.text = value end
function Control:getText() return self.text end
function Control:setClearButton() end
function Control:setOnlyNumbers() end
function Control:setTooltip() end
function Control:clear() self.items = {} end
function Control:addItem(name, item) self.items[#self.items + 1] = {text = name, item = item} end
function Control:setScrollHeight() end
function Control:setYScroll(value) self.scroll = value end
function Control:getYScroll() return self.scroll end
function Control:setX(value) self.x = value end
function Control:setY(value) self.y = value end
function Control:setWidth(value) self.width = value end
function Control:setHeight(value) self.height = value end
function Control:getWidth() return self.width end
function Control:getHeight() return self.height end
function Control:getScrollHeight() return self.height end
function Control:getScrollAreaHeight() return self.height end
function Control:setCapture(value) self.captured = value end
function Control:setAnchorLeft() end
function Control:setAnchorRight() end
function Control:setAnchorTop() end
function Control:setAnchorBottom() end
function Control:setScrollWithParent() end

ISPanel = Control
ISUIElement = Control
UIElement = {new = function() return Control:new() end}
local theme = {Metrics = {ScrollBarWidth = 9, ScrollThumbMinHeight = 14}}
YeseMarket.UITheme = theme
local scrollBar = dofile("src/modules/market/client/ui/components/scroll_bar.lua")
require = function(module)
    if module == "MewrenTrading/ui/components/scroll_bar" then return scrollBar end
end
YeseMarket.PlayerData = function() return {} end
local root, outgoing, respondImmediately
local primitives = {}
function primitives.CreateButton(x, y, w, h, _, _, callback)
    local button = Control:new(x, y, w, h)
    button.callback = callback
    return button
end
function primitives.CreateList() return Control:new() end
function primitives.CreateTextEntry() return Control:new() end
local context = {
    primitives = primitives,
    theme = theme,
    text = function(key) return key end,
    actions = {Send = function(command, request)
        outgoing = { command = command, request = request }
        if respondImmediately then
            root:onTradeResult({action = command, tradeRequestId = request.tradeRequestId, key = respondImmediately})
        end
        return true
    end},
}
root = dofile("src/modules/market/client/ui/pages/trade.lua").Create(context)

local function page(first, second)
    local args = root:pageArgs()
    args.pageReady = true
    args.totalPages = 1
    args.pageRows = {}
    for _, id in ipairs({first, second}) do
        args.pageRows[#args.pageRows + 1] = { kind = "listing",
            row = { id = id, item = "Base.Katana", amount = 3, price = 100, isMine = true, expiresAt = 2000 } }
    end
    return args
end

root:activate()
YeseMarket.ClientTrades = page(1, 2)
root:refresh({trades = true})
assert(root.selectedMarketRow.ref.id == 1 and root.marketList.selected == 1)
root:onMarketRowClicked(root.marketRows[2])
root.detailAmount:setText("2")
YeseMarket.ClientTrades = page(1, 2)
root:refresh({trades = true})
assert(root.selectedMarketRow.ref.id == 2 and root.detailAmount:getText() == "2")
root:confirmDetail()
assert(outgoing.command == "CancelTrade" and outgoing.request.id == 2)
local cancelRequest = outgoing.request.tradeRequestId
root:onTradeResult({action = "CancelTrade", tradeRequestId = cancelRequest + 1, key = "TradeCancelled"})
assert(root.pendingTrade ~= nil)
root:onTradeResult({action = "CancelTrade", tradeRequestId = cancelRequest, key = "TradeCancelled"})
YeseMarket.ClientTrades = page(1)
root:refresh({trades = true})
assert(root.pendingTrade == nil and root.selectedMarketRow.ref.id == 1)
local rail = root.categoryRail
rail:setWidth(155)
rail:setHeight(270)
root:layoutCategoryRail()
assert(#root.categoryButtons == 15 and rail.vscroll.visible and not root.categoryButtons[15].visible)
assert(rail:onMouseWheel(30) and rail.scrollOffset == rail.contentHeight - rail.height)
assert(root.categoryButtons[15].visible and rail.vscroll.pos == 1)
clock = clock + 300
root.categoryButtons[15].callback(root, root.categoryButtons[15])
assert(root.marketCategory == "other" and outgoing.request.category == "other")
local stalePage = page(99)
stalePage.category = "all"
YeseMarket.ClientTrades = stalePage
root:refresh({trades = true})
assert(root.selectedMarketRow == nil)
YeseMarket.ClientTrades = page()
root:refresh({trades = true})
assert(root.selectedMarketRow == nil and root.marketList.selected == 0)

-- Install the composer controls and replace only inventory enumeration.
local composer = {}
root.composerModal = composer
root.composerSearch, root.candidateList = Control:new(), Control:new()
root.composerAmount, root.composerPrice, root.submitButton = Control:new(), Control:new(), Control:new()
root.saleCandidates = {
    { itemId = 10, fullType = "Base.Katana", count = 4, name = "Katana" },
    { itemId = 11, fullType = "Base.Hammer", count = 2, name = "Hammer" },
}
root.loadSaleCandidates = function() return false end
root:rebuildCandidateList(true)
assert(root.selectedCandidate.itemId == 10 and root.candidateList.selected == 1)
root.composerPrice:setText("100")
root:submitComposer()
assert(root.composerModal == composer and root.pendingTrade ~= nil)
local publishRequest = outgoing.request.tradeRequestId
root:refresh({trades = true})
assert(root.pendingTrade ~= nil and root.composerPrice:getText() == "100")
root:onTradeResult({action = "ListItem", tradeRequestId = publishRequest, key = "TradeRestockNeedsConfirm"})
assert(root.submitButton.title == "TradeRestockConfirmYes" and root.composerPrice:getText() == "100")
respondImmediately = "TradeRestockedWithFee"
root:submitComposer()
assert(outgoing.request.confirmRestock == true)
assert(root.pendingTrade == nil and root.composerModal == composer and not root.submitButton.enabled)
table.remove(root.saleCandidates, 1)
root:update()
assert(root.composerModal == composer and root.candidateList.selected == 1 and root.selectedCandidate.itemId == 11)
assert(root.composerPrice:getText() == "" and root.submitButton.enabled)
