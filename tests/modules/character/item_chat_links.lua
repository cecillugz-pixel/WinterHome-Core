local function source(side, file)
    return dofile(ROOT .. "/src/modules/character/" .. side .. "/MCP_" .. file .. ".lua")
end

next = nil
local L = source("shared", "ItemLinks")
local token = "0123456789abcdef0123456789abcdef"
local suffix = L.suffix(token)
assert(#suffix == L.wireLength)
local body, decoded = L.splitWire("中文 [壶]" .. suffix)
assert(body == "中文 [壶]" and decoded == token)
assert(select(2, L.splitWire("普通手写 [壶]")) == nil)
assert(#L.brackets("手写[壶] [A][A]") == 3)

local function event()
    local e = {}
    e.Add = function(callback) e.call = callback end
    return e
end

Events = {OnClientCommand = event(), OnServerCommand = event(),
    OnFillInventoryObjectContextMenu = event(), OnGameStart = event()}
local server = true
isServer = function() return server end
isClient = function() return not server end
local millis = 1000
getTimestampMs = function() return millis end
getTimestamp = function() return math.floor(millis / 1000) end
getRandomUUID = function() return "01234567-89ab-cdef-0123-456789abcdef" end
local options = {}
function options:getInteger(key) return key == "ChatMessageCharacterLimit" and 300 or 0 end
function options:getOption() return "s,r,w,all" end
function options:getBoolean() return true end
getServerOptions = function() return options end
getText = function(key) return key end

local function list(items)
    return {size = function() return #items end, get = function(_, i) return items[i + 1] end}
end

local function newItem(id, container)
    return {id = id, getName = function() return "Water" end,
        getFullType = function(self) return self.fullType or "Base.Water" end,
        getID = function(self) return self.id end, setID = function(self, value) self.id = value end,
        getContainer = function() return container end, getOutermostContainer = function() return container end,
        hasModData = function() return false end, IsWeapon = function() return false end,
        IsInventoryContainer = function() return false end, getByteData = function() end,
        getWorldItem = function() end}
end

local function player(name, x)
    local inventory = {items = {}}
    function inventory:getItemWithIDRecursiv(id) return self.items[id] end
    local p = {}
    function p:getInventory() return inventory end
    function p:getUsername() return name end
    function p:isDead() return false end
    function p:isAllChatMuted() return self.muted == true end
    function p:getX() return x end
    function p:getY() return 0 end
    return p
end
local alice, bob, distant = player("Alice", 0), player("Bob", 20), player("Far", 30)
local inventory = alice:getInventory()
inventory.items[101], inventory.items[102] = newItem(101, inventory), newItem(102, inventory)
distant:getInventory().items[999] = newItem(999, distant:getInventory())
local delivered, updates = {}, {}
local transport = {
    players = function() return list({alice, bob, distant}) end,
    reply = function(viewer, module, command, args)
        -- The engine materializes detached items on the receiver. This stand-in
        -- checks the Lua boundary; the target JAR is probed separately.
        local entries = {}
        for _, e in ipairs(args.entries) do
            entries[#entries + 1] = {item = newItem(e.item:getID()), slot = e.slot}
        end
        delivered[#delivered + 1] = {viewer = viewer, body = args.body, token = args.token,
            entries = entries, author = args.author, chatType = args.chatType}
    end,
    send = function(p, module, command, args) updates[#updates + 1] = args end,
}
local Quality = dofile(ROOT .. "/src/core/items/shared/WH_ItemMeta.lua")
Quality.registerItem("WinterHomeGrowth.Plywood", 2)
Quality.registerResolver("test.gun", function(item, fullType)
    if fullType == "Base.GrowthTestGun" and item:hasModData() then
        return item:getModData().WinterHomeGun.star + 1
    end
end)
require = function(path)
    if path == "MewrenCharacterPanel/MCP_ItemLinks" then return L end
    if path == "MewrenActivity/MAC_Transport" then return transport end
    if path == "Core/WH_ItemMeta" then return Quality end
end

source("server", "ItemLinksServer")
local function send(mode, links, recipient)
    Events.OnClientCommand.call(L.MODULE, "share", alice,
        {mode = mode, links = links, recipient = recipient, body = "[Water] [Water] [Water]", token = token})
end
send("nearby", {{slot = 1, id = 999}})
assert(#delivered == 0, "another player's item must be ignored")
millis = 6000
send("nearby", {{slot = 2, id = 101}, {slot = 3, id = 102}})
assert(#delivered == 2 and delivered[1].viewer == alice and delivered[2].viewer == bob)
assert(delivered[1].entries[1].item:getID() == 101 and delivered[1].entries[2].item:getID() == 102)
assert(inventory.items[101]:getID() == 101)
send("world", {{slot = 2, id = 101}})
assert(#delivered == 2, "repeated publish must be rate limited")
millis = 12000
send("private", {{slot = 2, id = 101}}, "Bob")
assert(#delivered == 4 and delivered[4].viewer == bob and delivered[4].chatType == "whisper")
millis = 18000
alice.muted = true
send("world", {{slot = 2, id = 101}})
assert(#delivered == 4)
alice.muted = false

server = false
instanceof = function(obj, name) return type(obj) == "table" and obj.getID ~= nil end
getSpecificPlayer = function() return alice end
ISContextMenu = {}
local history, sent = {}, {}
processSayMessage = function(text) sent[#sent + 1] = text end
proceedPM = processSayMessage
local entry = {text = "", caret = 0}
function entry:getText() return self.text end
function entry:setText(text) self.text, self.caret = text, #text end
function entry:getCursorPos() return self.caret end
function entry:setCursorPos(value) self.caret = value end
local window = {textEntry = entry}
function window:focusInput() end
function window:sendCurrentMessage()
    if self.slow then return false end
    local text = entry:getText()
    history[#history + 1] = text
    local send = MMORPGChat.sendMode == "private" and proceedPM or processSayMessage
    send(L.trim(text))
    entry:setText("")
    return true
end
MMORPGChat = {window = window, sendMode = "nearby"}
source("client", "ItemLinksClient")
local C = WinterHomeItemLinksClient
C.install(MMORPGChat, window)
local context = {}
function context:addOption(_, target, click, p, item)
    click(target, p, item)
    return {}
end
local function insert(item)
    Events.OnFillInventoryObjectContextMenu.call(0, context, {item})
end
entry:setText("中文 [Water] ")
insert(inventory.items[101])
insert(inventory.items[102])
assert(entry:getText() == "中文 [Water] [Water][Water]")
entry.text = entry.text .. " 今晚"
entry.caret = #entry.text
entry:onTextChange()
window.slow = true
assert(not window:sendCurrentMessage() and #sent == 0 and #updates == 0)
window.slow = false
assert(window:sendCurrentMessage())
assert(history[1] == "中文 [Water] [Water][Water] 今晚")
assert(sent[1] == history[1] .. suffix and #updates == 1)
assert(updates[1].links[1].slot == 2 and updates[1].links[2].slot == 3)
assert(updates[1].links[1].id == 101 and updates[1].links[2].id == 102)

entry:setText("")
insert(inventory.items[101])
insert(inventory.items[102])
entry.text, entry.caret = "[Water]", 0 -- Delete the first identical link.
entry:onTextChange()
assert(window:sendCurrentMessage() and updates[2].links[1].id == 102)
entry:setText("[Water]")
assert(window:sendCurrentMessage() and sent[3] == "[Water]" and #updates == 2)
MMORPGChat.sendMode = "private"
entry:setText("Bob ")
insert(inventory.items[101])
assert(window:sendCurrentMessage() and updates[3].body == "[Water]" and updates[3].recipient == "Bob")

local preview = delivered[2]
preview.chatType = "general"
preview.entries[1].item.fullType = "WinterHomeGrowth.Plywood"
local gun = preview.entries[2].item
gun.fullType = "Base.GrowthTestGun"
gun.hasModData = function() return true end
gun.getModData = function() return {WinterHomeGun = {fullType = gun.fullType, star = 1}} end
local function escape(s) return (s:gsub("<", "&lt;"):gsub(">", "&gt;")) end
local function mark(_, slot) return "<start" .. slot .. ">", "<end" .. slot .. ">" end
local record = {author = "Alice", chatType = "general"}
assert(C.body(record, preview.body .. suffix, escape, mark) == preview.body, "chat can arrive before snapshot")
Events.OnServerCommand.call(L.MODULE, "snapshot", preview)
local colored = C.body(record, preview.body .. suffix, escape, mark)
assert(colored:find("<start2>", 1, true) and colored:find("<start3>", 1, true))
assert(not colored:find("<start1>", 1, true))
assert(colored:find("<PUSHRGB:0.5800,0.7600,0.3600><start2>", 1, true))
assert(colored:find("<PUSHRGB:0.5800,0.7600,0.3600><start3>", 1, true))
assert(C.body({author = "Bob", chatType = "general"}, preview.body .. suffix, escape, mark) == preview.body)
assert(C.body({author = "Alice", chatType = "whisper"}, preview.body .. suffix, escape, mark) == preview.body)
assert(C.body(record, "modified " .. preview.body .. suffix, escape, mark) == "modified " .. preview.body)
assert(preview.entries[1].item:getID() == -1 and inventory.items[101]:getID() == 101)

local tool, consumes
ISToolTipInv = {new = function()
    tool = {initialise = function() end, setAlwaysOnTop = function() end,
        setCharacter = function() end, setItem = function(self, item) self.item = item end,
        instantiate = function(self)
            self.javaObject = {setConsumeMouseEvents = function(_, value) consumes = value end}
        end,
        setVisible = function(self, visible) self.visible = visible end,
        getIsVisible = function(self) return self.visible == true end,
        addToUIManager = function(self) assert(self.item, "item must be bound before showing") end,
        removeFromUIManager = function() end,
        setOwner = function() end}
    return tool
end}
C.hover(window, {token = token, slot = 2})
assert(tool.visible and tool.item == preview.entries[1].item and consumes == false)
C.hover(window, nil)
assert(not tool.visible and not tool.item)

local bridgeRequire = require
local mcp = {openProfile = function() error("item click opened a profile") end}
require = function(path)
    if path == "MewrenCharacterPanel/MCP_Core" then return mcp end
    if path == "MewrenCharacterPanel/MCP_ProfileData" then return {} end
    return bridgeRequire(path)
end
getMouseX = function() return 10 end
getMouseY = function() return 10 end
local function yes() return true end
local function zero() return 0 end
local function size() return 100 end
local function fallthrough() error("item click reached the underlying chat control") end
local panel = {getIsVisible = yes, getAbsoluteX = zero, getAbsoluteY = zero, getYScroll = zero,
    getWidth = size, getHeight = size, onMouseDown = fallthrough, onMouseUp = fallthrough,
    onMouseDoubleClick = fallthrough, onMouseUpOutside = fallthrough,
    _mcpLinks = {{token = token, slot = 2, x = 5, y = 5, width = 20, height = 20}}}
window.messagePanel, window.getIsVisible = panel, yes
window.setCapture = function(self, captured) self.captured = captured end
MMORPGChat.rebuild = function() end
source("client", "ChatBridge").tick()
assert(panel:onMouseDown(10, 10) and window.captured)
assert(panel:onMouseUp(10, 10) and not window.captured)
assert(panel:onMouseDoubleClick(10, 10) and window.captured)
assert(panel:onMouseUpOutside(10, 10) and not window.captured)

millis = millis + (L.TTL + 1) * 1000
local expired = C.body(record, preview.body .. suffix, escape, mark)
assert(expired:find("<PUSHRGB:0.5800,0.7600,0.3600>[Water]<POPRGB>", 1, true))
assert(not expired:find("<start", 1, true), "expired detail must not be clickable")
assert(C.body({author = "Alice", chatType = "general"}, preview.body .. suffix, escape, mark) == preview.body)
assert(C.body(record, "modified " .. preview.body .. suffix, escape, mark) == "modified " .. preview.body)
record.author = "Bob"
assert(C.body(record, preview.body .. suffix, escape, mark) == preview.body)
record.author = "Alice"
C.hover(window, {token = token, slot = 2})
assert(not tool.visible and not tool.item)
print("Item chat links: drafts, authority, range, private scope and persistent color passed")
