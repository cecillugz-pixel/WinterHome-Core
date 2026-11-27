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
    GetScriptItem = function(item) if item == "Base.Katana" then return {} end end,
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
assert(#delivered == 2 and delivered[1] == old1 and delivered[2] == old2)
assert(#data.returns == 1 and data.returns[1].snapshots[2] == fresh2)
failSnapshot = nil
server.ClaimPendingItems(nil, { id = 1, amount = 1 })
assert(delivered[3] == fresh1 and data.returns[1].snapshots[1] == fresh2)
server.ClaimAllPendingItems(nil, {})
server.ClaimAllPendingItems(nil, {})
assert(#data.returns == 0 and #delivered == 4 and delivered[4] == fresh2)

-- Production pagination must filter by account id before counting and slicing.
local function order(id, owner, kind)
    return {id=id, item="Base.Katana", price=20, amount=2, remaining=2, expiresAt=2000,
        sellerKey=kind=="listing" and owner or nil, buyerKey=kind=="buyOrder" and owner or nil}
end
local buckets = {trades={list={order(1,"other","listing"),order(2,"buyer","listing"),order(3,"buyer","listing")}},
    orders={list={order(4,"other","buyOrder"),order(5,"buyer","buyOrder")}}}
server.DataBucket = function(key) return buckets[key] end
server.SafeString = server.SafeTrimmedString
server.PlayerKey = function(player) return player end
server.SortRowsByTextKey = function(rows, key)
    table.sort(rows,function(a,b) return key(a)<key(b) end)
end
YeseMarket.TradeDisplayCategory = function() return "melee" end
local serverPage
server.SendTradeState = function(_, payload) serverPage=payload end
server.RequestTradePage("buyer",{mineOnly=true,filter="listing",category="melee",page=1,pageSize=1})
assert(serverPage.mineOnly and serverPage.total==2 and serverPage.totalPages==2 and serverPage.pageRows[1].row.isMine)
server.RequestTradePage("other",{mineOnly=true,filter="buyOrder",page=1,pageSize=1})
assert(serverPage.total==1 and serverPage.pageRows[1].row.id==4 and serverPage.pageRows[1].row.isMine)
server.RequestTradePage("buyer",{mineOnly=false,filter="listing",page=1,pageSize=1})
assert(serverPage.total==3 and not serverPage.mineOnly)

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
function Control:addChild(child) child.parent=self end
function Control:removeChild(child) assert(child.parent==self); child.parent=nil end
function Control:getY() return self.y end
function Control:getRight() return self.x+self.width end
function Control:getBottom() return self.y+self.height end
function Control:setVisible(value) self.visible = value end
function Control:setEnable(value) self.enabled = value end
function Control:setEditable(value) self.editable = value end
function Control:setTitle(value) self.title = value end
function Control:setText(value)
    self.text = value
    if self.onTextChangeFunction then self.onTextChangeFunction(self.target,self) end
end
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
local theme = {Metrics = {ScrollBarWidth = 9, ScrollThumbMinHeight = 14, ControlHeight=34,
    SmallFontHeight=16, MediumFontHeight=20, TableHeaderHeight=35, RowHeight=34},
    Colors = {Text = {r=1,g=1,b=1}, TextWeak = {r=.6,g=.6,b=.6}}}
UIFont = {Small = "Small"}
YeseMarket.UITheme = theme
local scrollBar = dofile("src/modules/market/client/ui/components/scroll_bar.lua")
require = function(module)
    if module == "MewrenTrading/ui/components/scroll_bar" then return scrollBar end
end
YeseMarket.PlayerData = function() return {} end
local root, outgoing, respondImmediately
local primitives = {}
function primitives.CreateButton(x, y, w, h, title, _, callback)
    local button = Control:new(x, y, w, h)
    button.title = title
    button.callback = callback
    return button
end
function primitives.FitText(text) return text end
function primitives.CreateList() return Control:new() end
function primitives.CreateTextEntry(x,y,w,default)
    local control = Control:new(x,y,w,1)
    control:setText(default)
    return control
end
function primitives.ResolveTableColumns() return {valid=true} end
function primitives.CreateModal() error("The player market may not open a modal") end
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

-- Exercise the actual footer buttons and page layout, not a substitute composer.
root.marketCategory = "all"
local inventoryRows = {
    {selectionKey="katana",itemId=10,fullType="Base.Katana",count=4,name="Katana",searchKeys={"katana"}},
    {selectionKey="hammer",itemId=11,fullType="Base.Hammer",count=2,name="Hammer",searchKeys={"hammer"}},
}
root.loadSaleCandidates = function(self) self.saleCandidates=inventoryRows; return false end
root.buyCandidates = {
    {selectionKey="knife",fullType="Base.Knife",name="Knife",searchKeys={"knife"}},
}
local function click(button) button.callback(root,button) end
root:relayout({x=0,y=0,w=1450,h=730})
assert(root.categoryButtons[1].height>=42 and root.categoryButtons[15].height==root.categoryButtons[1].height)
assert(root.categoryRail.width>=158 and root.mineToggle.visible and root.mineToggle.y>root.categoryRail:getY())
local mineToggle = root.mineToggle
local fills, borders, label = 0, 0, nil
mineToggle.drawRect = function(_, x, y, w, h)
    assert(x >= 0 and y >= 0 and x+w <= mineToggle.width and y+h <= mineToggle.height)
    fills = fills + 1
end
mineToggle.drawRectBorder = function() borders = borders + 1 end
mineToggle.drawText = function(_, text) label = text end
mineToggle:render()
assert(fills == 1 and borders == 1 and label == "TradeMineOnly")
click(mineToggle)
assert(root:pageArgs().mineOnly and root.marketPage == 1)
fills, borders = 0, 0
mineToggle:render()
assert(fills > 1 and borders == 1)
click(mineToggle)
assert(not root:pageArgs().mineOnly)
click(root.publishSell)
local composer = root.composerPanel
assert(composer.parent==root and root.composerListPanel.parent==root and root.candidateList.parent==root.composerListPanel)
assert(root.composerListPanel.x < composer.x and root.composerListPanel:getRight() < composer.x)
assert(not root.marketList.visible and not root.mineToggle.visible)
for _, dimensions in ipairs({{980, 495},{1450,730},{1612,780}}) do
    root:relayout({x=0,y=0,w=dimensions[1],h=dimensions[2]})
    assert(root.composerListPanel:getRight()<composer.x and composer:getRight()<=dimensions[1])
    assert(root.candidateList:getBottom()<=root.composerListPanel.height)
    assert(root.composerAmount:getRight()<root.composerPlus.x and root.composerMax:getRight()<=composer.width)
    assert(root.composerPrice:getBottom()<root.composerStatusY and root.submitButton:getBottom()<composer.height)
    assert(root.categoryButtons[1].height>=42 and root.categoryButtons[1].height==root.categoryButtons[15].height)
end
assert(root.selectedCandidate.itemId==10 and root.candidateList.selected==1 and not root.submitButton.enabled)
click(root.composerMax)
assert(root.composerAmount:getText()=="4")
click(root.composerMinus)
assert(root.composerAmount:getText()=="3")
root.composerPrice:setText("100")
click(root.submitButton)
assert(root.pendingTrade and outgoing.command=="ListItem" and outgoing.request.confirmRestock)
local publishRequest = outgoing.request.tradeRequestId
root:refresh({player=true,trades=true})
assert(root.pendingTrade and root.composerPrice:getText()=="100" and root.composerAmount:getText()=="3")
root:onTradeResult({action="ListItem",tradeRequestId=publishRequest,key="NoMoney"})
assert(root.composerPanel==composer and root.composerPrice:getText()=="100")
respondImmediately = "ListedWithFee"
click(root.submitButton)
table.remove(inventoryRows,1)
root:update()
assert(root.composerPanel==composer and root.selectedCandidate.itemId==11 and root.candidateList.selected==1)
assert(root.composerPrice:getText()=="" and not root.submitButton.enabled)
root.composerPrice:setText("75")
click(root.submitButton)
root:update()
assert(root.composerPanel==composer and outgoing.command=="ListItem" and outgoing.request.itemId==11)
click(root.publishBuy)
assert(root.mode=="buy" and root.selectedCandidate.fullType=="Base.Knife")
root.composerSearch:setText("no matching item")
assert(root.selectedCandidate==nil and not root.submitButton.enabled)
root.composerSearch:setText("knife")
assert(root.candidateList.selected==1)
respondImmediately = "BuyOrderCreated"
root.composerPrice:setText("40")
click(root.submitButton)
root:update()
assert(root.mode=="buy" and root.selectedCandidate.fullType=="Base.Knife" and outgoing.command=="CreateBuyOrder")
respondImmediately = nil
click(root.marketButtons[2])
assert(root.marketFilter=="buyOrder" and root.marketList.visible and root.mineToggle.visible)
click(root.mineToggle)
assert(root:pageArgs().mineOnly)
local wrongScope=page(21)
wrongScope.mineOnly=false
assert(not root:pageMatches(wrongScope,root:pageArgs()))
root.pageInFlight=nil
root.pageQueued=nil
local ownOrders=page()
ownOrders.pageRows = {{kind="buyOrder",row={
    id=32,item="Base.Katana",remaining=2,price=20,isMine=true,expiresAt=2000
}}}
YeseMarket.ClientTrades=ownOrders
root:refresh({trades=true})
assert(root.selectedMarketRow.kind=="buyOrder" and root.detailConfirm.visible and not root.detailSellOwn.visible)
click(root.detailConfirm)
assert(outgoing.command=="CancelBuyOrder" and outgoing.request.id==32)
root:onTradeResult({action="CancelBuyOrder",tradeRequestId=outgoing.request.tradeRequestId,key="BuyOrderCancelled"})
YeseMarket.ClientTrades=page()
root:refresh({trades=true})
assert(root.selectedMarketRow==nil and root.marketList.selected==0 and not root.detailConfirm.visible)
click(root.marketButtons[1])
root.selectedMarketRow = {kind="listing",isMine=true,fullType="Base.Hammer",price=75,amount=2,expiresAt=2000,ref={id="own-listing"}}
click(root.detailSellOwn)
assert(root.restockListing.ref.id=="own-listing" and root.composerPrice:getText()=="75" and not root.composerPrice.editable)
click(root.submitButton)
assert(outgoing.request.existingListingId=="own-listing" and outgoing.request.amount==1)

-- A stale listing must never spill into a new listing or another existing one.
local inventoryItem = {
    getID = function() return 11 end,
    getFullType = function() return "Base.Katana" end,
}
local player = {getInventory=function() return {} end}
server.PlayerKey = function() return "buyer" end
server.CurrentDay = function() return 1 end
server.TradeFeeRate = function() return 0 end
server.FindTradeInventoryItems = function() return {inventoryItem} end
server.IsEquippedItem = function() return false end
server.IsRotten = function() return false end
server.ExpireTradeListings = function() end
local realReply = server.Reply
local finalReply
server.Reply = function(_, key) finalReply=key end
server.ListItem(player,{existingListingId="missing",itemId=11,amount=1,price=20,confirmRestock=true})
assert(finalReply=="TradeExistingListingChanged" and #buckets.trades.list==3)
server.ListItem(player,{existingListingId="1",itemId=11,amount=1,price=20,confirmRestock=true})
assert(finalReply=="TradeExistingListingChanged" and #buckets.trades.list==3)
server.Reply = realReply
