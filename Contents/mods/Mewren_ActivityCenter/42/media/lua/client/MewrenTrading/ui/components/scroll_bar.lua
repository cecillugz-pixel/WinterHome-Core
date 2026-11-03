require "ISUI/ISUIElement"
require "MewrenTrading/ui/theme"

YeseMarket = YeseMarket or {}
local Theme = YeseMarket.UITheme
local YeseMarketUIScrollBar = ISUIElement:derive("YeseMarketUIScrollBar")

function YeseMarketUIScrollBar:new(parent, options)
    local o = ISUIElement.new(self, 0, 0, Theme.Metrics.ScrollBarWidth, parent and parent:getHeight() or 1)
    o.parent = parent
    o.options = options or {}
    o.vertical = true
    o.pos = 0
    o.scrolling = false
    o.barx = 0
    o.bary = 0
    o.barwidth = 0
    o.barheight = 0
    o.dragMouseY = 0
    o.dragOffset = 0
    o.anchorLeft = false
    o.anchorRight = true
    o.anchorTop = true
    o.anchorBottom = true
    return o
end

function YeseMarketUIScrollBar:initialise()
    ISUIElement.initialise(self)
end

function YeseMarketUIScrollBar:instantiate()
    self.javaObject = UIElement.new(self)
    self:resizeToParent()
    self.javaObject:setAnchorLeft(false)
    self.javaObject:setAnchorRight(true)
    self.javaObject:setAnchorTop(true)
    self.javaObject:setAnchorBottom(true)
    self.javaObject:setScrollWithParent(false)
end

function YeseMarketUIScrollBar:resizeToParent()
    local parent = self.parent
    if parent == nil then return end
    self.x = math.max(0, parent:getWidth() - Theme.Metrics.ScrollBarWidth)
    self.y = 0
    self.width = Theme.Metrics.ScrollBarWidth
    self.height = math.max(1, parent:getHeight())
    if self.javaObject ~= nil then
        self.javaObject:setX(self.x)
        self.javaObject:setY(self.y)
        self.javaObject:setWidth(self.width)
        self.javaObject:setHeight(self.height)
    end
end

local function optionValue(self, name, fallback)
    local callback = self.options[name]
    if type(callback) == "function" then
        local ok, value = pcall(callback, self.parent)
        if ok and value ~= nil then
            return tonumber(value) or fallback
        end
    end
    return fallback
end

function YeseMarketUIScrollBar:getContentHeight()
    return optionValue(self, "getContentHeight", self.parent and self.parent:getScrollHeight() or 0)
end

function YeseMarketUIScrollBar:getViewportHeight()
    return optionValue(self, "getViewportHeight", self.parent and self.parent:getScrollAreaHeight() or self.height)
end

function YeseMarketUIScrollBar:getOffset()
    return optionValue(self, "getOffset", self.parent and -self.parent:getYScroll() or 0)
end

function YeseMarketUIScrollBar:setOffset(value)
    local overflow = math.max(0, self:getContentHeight() - self:getViewportHeight())
    local clamped = math.max(0, math.min(overflow, tonumber(value) or 0))
    if type(self.options.setOffset) == "function" then
        self.options.setOffset(self.parent, clamped)
    elseif self.parent ~= nil then
        self.parent:setYScroll(-clamped)
    end
end

function YeseMarketUIScrollBar:updatePos()
    self:resizeToParent()
    local content = math.max(0, self:getContentHeight())
    local viewport = math.max(1, self:getViewportHeight())
    local overflow = math.max(0, content - viewport)
    if overflow == 0 then
        self.pos = 0
        self.barx = 0
        self.bary = 0
        self.barwidth = 0
        self.barheight = 0
        self.scrolling = false
        self:setCapture(false)
        self:setVisible(false)
        return
    end
    self:setVisible(true)
    local offset = math.max(0, math.min(overflow, self:getOffset()))
    local trackHeight = self.height
    self.barheight = math.min(trackHeight, math.max(Theme.Metrics.ScrollThumbMinHeight, math.floor(viewport / content * trackHeight)))
    local travel = math.max(0, trackHeight - self.barheight)
    self.pos = math.max(0, math.min(1, offset / overflow))
    self.barx = math.floor((self.width - 5) / 2)
    self.bary = math.floor(travel * self.pos)
    self.barwidth = 5
end

function YeseMarketUIScrollBar:refresh()
    self:updatePos()
end

function YeseMarketUIScrollBar:isPointOverThumb(x, y)
    return self.barheight > 0 and x >= self.barx and x <= self.barx + self.barwidth and y >= self.bary and y <= self.bary + self.barheight
end

function YeseMarketUIScrollBar:render()
    self:updatePos()
    if self.barheight == 0 then return end
    local track = Theme.Colors.ScrollTrack
    local thumb = Theme.Colors.ScrollThumb
    if self.scrolling then
        thumb = Theme.Colors.ScrollThumbActive
    elseif self:isMouseOver() and self:isPointOverThumb(self:getMouseX(), self:getMouseY()) then
        thumb = Theme.Colors.ScrollThumbHover
    end
    local trackX = math.floor((self.width - Theme.Metrics.ScrollTrackWidth) / 2)
    self:drawRect(trackX, 0, Theme.Metrics.ScrollTrackWidth, self.height, track.a, track.r, track.g, track.b)
    self:drawRect(self.barx, self.bary, self.barwidth, self.barheight, thumb.a, thumb.r, thumb.g, thumb.b)
    self:drawRect(self.barx,self.bary,self.barwidth,1,.74,.70,.67,.58)
    self:drawRect(self.barx,self.bary,1,self.barheight,.40,.76,.69,.54)
end

function YeseMarketUIScrollBar:onMouseDown(x, y)
    self:updatePos()
    if self.barheight == 0 then return false end
    if self:isPointOverThumb(x, y) then
        self.scrolling = true
        self.dragMouseY = y
        self.dragOffset = self:getOffset()
        self:setCapture(true)
    else
        local direction = y < self.bary and -1 or 1
        self:setOffset(self:getOffset() + direction * self:getViewportHeight() * 0.9)
        self:updatePos()
    end
    return true
end

function YeseMarketUIScrollBar:onMouseDoubleClick(x, y)
    return self:onMouseDown(x, y)
end

function YeseMarketUIScrollBar:onMouseMove(dx, dy)
    if not self.scrolling then return end
    local overflow = math.max(0, self:getContentHeight() - self:getViewportHeight())
    local travel = math.max(1, self.height - self.barheight)
    self:setOffset(self.dragOffset + (self:getMouseY() - self.dragMouseY) / travel * overflow)
    self:updatePos()
end

function YeseMarketUIScrollBar:onMouseMoveOutside(dx, dy)
    self:onMouseMove(dx, dy)
end

function YeseMarketUIScrollBar:onMouseUp(x, y)
    self.scrolling = false
    self:setCapture(false)
    return true
end

function YeseMarketUIScrollBar:onMouseUpOutside(x, y)
    self.scrolling = false
    self:setCapture(false)
end

function YeseMarketUIScrollBar:onResize()
    self:resizeToParent()
    self:refresh()
end

YeseMarket.UIScrollBar = YeseMarketUIScrollBar
return YeseMarketUIScrollBar
