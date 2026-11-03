require "ISUI/ISPanel"
require "MewrenTrading/ui/theme"
require "MewrenTrading/ui/primitives"
YeseMarket = YeseMarket or {}
local E = {}
YeseMarket.MarketExtensionUI = E
function E.Add(parent, child)
    child:initialise(); child:instantiate(); parent:addChild(child); return child
end
function E.Bounds(control, x, y, width, height)
    control:setX(math.floor(x)); control:setY(math.floor(y))
    control:setWidth(math.max(1, math.floor(width))); control:setHeight(math.max(1, math.floor(height)))
end
function E.Label(host, value, x, y, width, color, font)
    color = color or YeseMarket.UITheme.Colors.Text
    font = font or UIFont.Small
    host:drawText(YeseMarket.UIPrimitives.FitText(tostring(value or ""), font, math.max(1, width)),
        x, y, color.r, color.g, color.b, 1, font)
end
function E.ItemName(fullType)
    return YeseMarket.ItemDisplayName and YeseMarket.ItemDisplayName(fullType, fullType) or fullType
end
function E.ItemIcon(host, fullType, x, y, size)
    local script = YeseMarket.GetScriptItem and YeseMarket.GetScriptItem(fullType)
    local texture = YeseMarket.SafeInvoke(script, "getNormalTexture")
    if texture then host:drawTextureScaledAspect(texture, x, y, size, size, 1, 1, 1, 1) end
end
function E.CanManage(player)
    if YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() then return true end
    return YeseMarket.IsFullAdmin and YeseMarket.IsFullAdmin(player) == true
end
function E.Now() return getTimestampMs and getTimestampMs() or 0 end
function E.Integer(value, low, high)
    return type(value) == "number" and value == value and value % 1 == 0 and value >= low and value <= high
end
function E.ScrollBody(parent)
    local viewport = E.Add(parent, ISPanel:new(0, 0, 1, 1))
    viewport.background = false; viewport:setScrollChildren(true)
    local body = E.Add(viewport, ISPanel:new(0, 0, 1, 1)); body.background = false
    viewport.prerender = function(panel) panel:setStencilRect(0, 0, panel.width, panel.height) end
    viewport.render = function(panel) panel:clearStencilRect() end
    viewport.onMouseWheel = function(panel, delta)
        local limit = math.max(0, body.height - panel.height)
        panel:setYScroll(math.max(-limit, math.min(0, panel:getYScroll() - delta * 40)))
        return true
    end
    body.onMouseWheel = function(_, delta) return viewport:onMouseWheel(delta) end
    local scrollbar = YeseMarket.UIPrimitives.AttachVerticalScroll(viewport, {})
    return viewport, body, scrollbar
end
return E
