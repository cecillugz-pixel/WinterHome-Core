-- WinterHome client-only resolution adaptation. No native-font-option dependency.
-- Each window supplies its own approved 2560x1440 design dimensions.
-- From 1080p through 1440p keep size unchanged; above 1440p
-- interpolate smoothly up to 130% at 3840x2160. Shrink only to fit.
local R = {}
R.ReferenceWidth, R.ReferenceHeight = 2560, 1440
R.HighResolutionCap = 1.30
R.Margin = 24

function R.screen()
    local core = getCore and getCore() or nil
    local w = core and core:getScreenWidth() or R.ReferenceWidth
    local h = core and core:getScreenHeight() or R.ReferenceHeight
    return math.max(1, tonumber(w) or R.ReferenceWidth),
        math.max(1, tonumber(h) or R.ReferenceHeight)
end

function R.preferred(screenW,screenH)
    local actualW,actualH=R.screen()
    screenW=tonumber(screenW) or actualW
    screenH=tonumber(screenH) or actualH
    local relative = math.min(screenW/R.ReferenceWidth,screenH/R.ReferenceHeight)
    return math.min(R.HighResolutionCap, 1 + math.max(0,relative-1)*0.60)
end

function R.fit(baseW,baseH,screenW,screenH,margin)
    if not screenW or not screenH then screenW,screenH=R.screen() end
    baseW=math.max(1,tonumber(baseW) or 1)
    baseH=math.max(1,tonumber(baseH) or 1)
    margin=tonumber(margin) or R.Margin
    local availableW=math.max(1,screenW-margin)
    local availableH=math.max(1,screenH-margin)
    return math.min(R.preferred(screenW,screenH),availableW/baseW,availableH/baseH)
end

function R.window(baseW,baseH,screenW,screenH,margin)
    if not screenW or not screenH then screenW,screenH=R.screen() end
    local scale=R.fit(baseW,baseH,screenW,screenH,margin)
    return math.max(1,math.floor(baseW*scale+0.5)),
        math.max(1,math.floor(baseH*scale+0.5)),scale
end

return R
