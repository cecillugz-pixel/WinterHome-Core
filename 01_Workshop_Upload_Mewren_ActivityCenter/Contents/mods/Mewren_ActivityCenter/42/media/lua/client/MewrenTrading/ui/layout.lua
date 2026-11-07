require "MewrenTrading/ui/theme"

YeseMarket = YeseMarket or {}

local Layout = {}
YeseMarket.UILayout = Layout
local Theme = YeseMarket.UITheme

Layout.TARGET_WIDTH = 1240
Layout.TARGET_HEIGHT = 710
-- Keep the design dimensions above; enlarge the fixed window and its contents.
Layout.WINDOW_SCALE = 1.3
Layout.COMPACT_WIDTH = 920
Layout.COMPACT_HEIGHT = 620

local function numberOr(value, fallback)
    local converted = tonumber(value)
    if converted == nil then
        return fallback
    end
    return converted
end

function Layout.Rect(x, y, width, height)
    local result = {
        x = math.floor(numberOr(x, 0)),
        y = math.floor(numberOr(y, 0)),
        w = math.max(0, math.floor(numberOr(width, 0))),
        h = math.max(0, math.floor(numberOr(height, 0))),
    }
    result.width = result.w
    result.height = result.h
    result.right = result.x + result.w
    result.bottom = result.y + result.h
    return result
end

local function screenArea(screenW, screenH)
    local width = math.max(1, math.floor(numberOr(screenW, Layout.TARGET_WIDTH)))
    local height = math.max(1, math.floor(numberOr(screenH, Layout.TARGET_HEIGHT)))
    return math.max(1, width - 24), math.max(1, height - 24)
end

function Layout.MinimumWindowSize(screenW, screenH)
    local w, h = screenArea(screenW, screenH)
    -- Four columns need a useful minimum width; shrink only for a smaller screen.
    return math.min(w, 1000), math.min(h, 640)
end

function Layout.WindowSize(screenW, screenH)
    -- 1612x923 is THIS window's 2K-approved size; not the task or guild size.
    local R = require "MewrenUI/ResolutionScale"
    return R.window(Layout.TARGET_WIDTH*Layout.WINDOW_SCALE,
        Layout.TARGET_HEIGHT*Layout.WINDOW_SCALE,screenW,screenH)
end

function Layout.ComputeShell(width, height, showNavigation)
    local metrics = Theme.RefreshMetrics()
    width = math.max(1, math.floor(numberOr(width, Layout.TARGET_WIDTH)))
    height = math.max(1, math.floor(numberOr(height, Layout.TARGET_HEIGHT)))
    local scale = math.min(Layout.WINDOW_SCALE * require("MewrenUI/ResolutionScale").HighResolutionCap,
        width/Layout.TARGET_WIDTH,height/Layout.TARGET_HEIGHT)
    local function px(v) return math.floor(v*scale+.5) end
    -- The title/header and its utility controls retain their original size.
    local headerScale = scale / Layout.WINDOW_SCALE
    local function headerPx(v) return math.floor(v*headerScale+.5) end
    local compact = scale < .9
    local inset, bodyY, bottom = px(26), headerPx(135), math.max(px(21), (metrics.SmallFontHeight or 18) + 14)
    local navigationWidth = showNavigation == false and 0 or math.min(px(180), math.max(1,width-px(500)))
    local navigation = Layout.Rect(inset,bodyY,navigationWidth,height-bodyY-bottom)
    local contentX = showNavigation == false and inset or navigation.right+px(13)
    local body = Layout.Rect(contentX,bodyY,width-contentX-px(19),height-bodyY-bottom)
    local padding = math.max(10,px(14))
    local content = Layout.Rect(body.x+padding,body.y+padding,body.w-padding*2,body.h-padding*2)
    return { compact=compact, scale=scale, headerScale=headerScale, spacing=px(12), window=Layout.Rect(0,0,width,height),
        body=body, bodyPadding=padding, sidebarVisible=showNavigation~=false,
        topBar=Layout.Rect(0,0,width,headerPx(77)),mainNav=Layout.Rect(headerPx(26),headerPx(77),width-headerPx(52),headerPx(45)),
        navigation=navigation,content=content }
end

function Layout.ComputeContent(contentRect, options)
    contentRect = contentRect or Layout.Rect(0, 0, 0, 0)
    options = options or {}
    local compact = options.compact == true
    local padding = math.max(0, math.floor(numberOr(options.padding, compact and 8 or 12)))
    local gap = math.max(0, math.floor(numberOr(options.gap, compact and 8 or 12)))
    return {
        compact = compact,
        spacing = gap,
        padding = padding,
        rect = Layout.Rect(
            numberOr(contentRect.x, 0) + padding,
            numberOr(contentRect.y, 0) + padding,
            numberOr(contentRect.w or contentRect.width, 0) - padding * 2,
            numberOr(contentRect.h or contentRect.height, 0) - padding * 2
        ),
    }
end

return Layout
