-- Shared launcher visuals only. Icons and the active rule are prepared PNGs;
-- names use the native font, with no caption textures or per-frame image work.
require "ISUI/ISPanel"
require "ISUI/ISButton"
MewrenHUDEntryStyle = MewrenHUDEntryStyle or {}
local D = MewrenHUDEntryStyle
if (tonumber(D.API_VERSION) or 0) >= 2 then return D end
D.API_VERSION = 2
D.textures = D.textures or {}
D.NAME_FONT = UIFont.Small
D.ACTIVE_LINE = "media/textures/MewrenHUD/Entry_ActiveLine.png"
local dark = {.105, .118, .114}
local light = {.97, .94, .86}
local outlineOffsets = {{-1,-1},{0,-1},{1,-1},{-1,0},{1,0},{-1,1},{0,1},{1,1}}
local edgeOffsets = {{2,0},{0,2}}
local function texture(path)
    if not path then return nil end
    if D.textures[path] == nil then D.textures[path] = getTexture(path) or false end
    return D.textures[path] or nil
end
local function hover(button)
    return button.enable ~= false and not button.dragMoved
        and (button:isMouseOver() or button.joypadFocused == true)
end
local function clamp(value, lo, hi) return math.max(lo, math.min(value, hi)) end
-- Kahlua strings use UTF-16 units; offline tooling uses UTF-8 bytes.
local wideCharacters = pcall(string.char, 256)
local function characterEnd(text, at)
    local first = text:byte(at)
    if wideCharacters then
        if first and first >= 55296 and first <= 56319 then
            local second = text:byte(at+1)
            if second and second >= 56320 and second <= 57343 then return at+1 end
        end
    elseif first and first >= 194 and first <= 244 then
        local length = first < 224 and 2 or (first < 240 and 3 or 4)
        for offset=1,length-1 do
            local byte = text:byte(at+offset)
            if not byte or byte < 128 or byte > 191 then return at end
        end
        return at+length-1
    end
    return at
end
local function wrapName(manager, font, title, available)
    local lines, line, at = {}, "", 1
    while at <= #title do
        local last = characterEnd(title, at)
        local part = title:sub(at, last)
        if part == "\n" then
            lines[#lines+1] = line; line = ""
        elseif line ~= "" and manager:MeasureStringX(font, line..part) > available then
            -- Prefer a word boundary, but never discard or truncate characters.
            local before, word = line:match("^(.*)%s+([^%s]+)$")
            if before and before ~= "" and manager:MeasureStringX(font, word..part) <= available then
                lines[#lines+1] = before; line = word..part
            else lines[#lines+1] = line; line = part end
        else line = line..part end
        at = last+1
    end
    lines[#lines+1] = line
    return lines
end
function D.measureName(button, screenWidth)
    local title = tostring(button.entryTitle or "")
    local manager, font = getTextManager(), D.NAME_FONT
    local fontHeight = manager:getFontHeight(font)
    local fontFace = manager:getFontFromEnum(font)
    local available = math.max(1, screenWidth-10)
    local cached = button.entryNameMetrics
    if cached and cached.title == title and cached.font == font and cached.manager == manager
        and cached.fontFace == fontFace and cached.fontHeight == fontHeight
        and cached.available == available then return cached end
    local textWidth = manager:MeasureStringX(font, title)
    local lines = {title}
    if textWidth > available or title:find("\n",1,true) then
        lines = wrapName(manager, font, title, available)
        textWidth = 0
        for _,line in ipairs(lines) do textWidth = math.max(textWidth, manager:MeasureStringX(font,line)) end
    end
    cached = {title=title,font=font,fontFace=fontFace,manager=manager,fontHeight=fontHeight,available=available,
        lines=lines,width=math.ceil(textWidth)+6,height=#lines*fontHeight+(#lines-1)+6}
    button.entryNameMetrics = cached
    return cached
end

MewrenHUDHoverName = ISPanel:derive("MewrenHUDHoverName")
local Name = MewrenHUDHoverName
function Name:new()
    local o = ISPanel.new(self, 0, 0, 1, 1)
    o.background = false; o.border = false
    o.moveWithMouse = false
    return o
end
function Name:prerender() end
function Name:render()
    local button, metrics = self.owner, self.metrics
    if not button or not button:isReallyVisible() or not hover(button) or button.pressed or not metrics then
        self:setVisible(false)
        return
    end
    for index,line in ipairs(metrics.lines) do
        local x, y = self.width/2, 3+(index-1)*(metrics.fontHeight+1)
        -- Two very faint outer offsets, a one-pixel dark glyph contour, then
        -- one native-font face. Only this single visible panel draws text.
        for _,offset in ipairs(edgeOffsets) do
            self:drawTextCentre(line,x+offset[1],y+offset[2],light[1],light[2],light[3],.12,metrics.font)
        end
        for _,offset in ipairs(outlineOffsets) do
            self:drawTextCentre(line,x+offset[1],y+offset[2],dark[1],dark[2],dark[3],.92,metrics.font)
        end
        self:drawTextCentre(line,x,y,light[1],light[2],light[3],1,metrics.font)
    end
end
function D.forget(button)
    if D.name and D.name.owner == button then
        D.name.owner = nil; D.name.metrics = nil
        D.name:setVisible(false)
    end
    if button.tooltipUI then button.tooltipUI:removeFromUIManager(); button.tooltipUI = nil end
end
function D.showName(button)
    if not button:isReallyVisible() or not hover(button) or button.pressed then D.forget(button); return end
    if not D.name then
        D.name = Name:new()
        D.name:initialise(); D.name:instantiate()
        D.name:setWantMouseEvents(false)
        D.name:setAlwaysOnTop(true)
        D.name:setVisible(false); D.name:addToUIManager()
    end
    local name, playerNum = D.name, button.entryPlayerNum or 0
    local left, top = getPlayerScreenLeft(playerNum), getPlayerScreenTop(playerNum)
    local width, height = getPlayerScreenWidth(playerNum), getPlayerScreenHeight(playerNum)
    local metrics = D.measureName(button, width)
    local w, h = metrics.width, metrics.height
    local x = math.floor(button:getAbsoluteX()+button.width/2-w/2)
    local y = math.floor(button:getAbsoluteY()-h-5)
    if y < top+2 then y = button:getAbsoluteY()+button.height+4 end
    x = clamp(x,left+2,left+math.max(2,width-w-2))
    y = clamp(y,top+2,top+math.max(2,height-h-2))
    if name.width ~= w then name:setWidth(w) end
    if name.height ~= h then name:setHeight(h) end
    if name.x ~= x then name:setX(x) end
    if name.y ~= y then name:setY(y) end
    local newlyShown = name.owner ~= button or not name:getIsVisible()
    name.owner, name.metrics = button, metrics
    if not name:getIsVisible() then name:setVisible(true) end
    if newlyShown then name:bringToTop() end
end
function D.prerender(button)
    if not button.entryAppearance then return ISButton.prerender(button) end
    D.showName(button)
end
function D.render(button)
    if not button.entryAppearance then return ISButton.render(button) end
    local warm = button.entryActive or hover(button)
    local icon = warm and button.entryWarm or button.entryNormal
    icon = icon or button.entryNormal or button.image
    local size = math.min(48,button.width,button.height)
    local x,y = math.floor((button.width-size)/2),math.floor((button.height-size)/2)
    local alpha = button.enable == false and .55 or (button.pressed and .88 or 1)
    if icon then button:drawTextureScaled(icon,x,y,size,size,alpha,1,1,1) end
    if button.entryActive then
        -- The original gold face stays 18x2 at 48px; two subpixel contour
        -- layers occupy one additional pixel per side, within the same button.
        local width = math.floor(size*.375+.5)
        local px,py = math.floor((button.width-width)/2),y+math.floor(size*45/48)
        local line = texture(D.ACTIVE_LINE)
        if line then button:drawTextureScaled(line,px-1,py-1,width+2,4,alpha,1,1,1)
        else
            -- Keep the indicator usable even if a client installation lacks the asset.
            button:drawRect(px-1,py-1,width+2,4,alpha*.65,.91,.88,.81)
            button:drawRect(px-.5,py-.5,width+1,3,alpha*.96,dark[1],dark[2],dark[3])
            button:drawRect(px,py,width,2,alpha,1,.91,.68)
        end
    end
end
function D.sync(button,spec,active,title,playerNum)
    local appearance = spec.appearance
    if appearance ~= button.entryAppearance or title ~= button.entryTitle then
        button.entryAppearance, button.entryTitle = appearance, title
        button.entryNameMetrics = nil
        if appearance then
            button.entryNormal,button.entryWarm = texture(appearance.normal),texture(appearance.warm)
        end
    end
    -- Old name PNGs may remain in other packages; this renderer never loads them.
    button.entryCaption,button.entryCaptionWidth,button.entryCaptionHeight = nil,nil,nil
    button.entryPlayerNum,button.entryActive = playerNum or 0,active == true
    if appearance then
        button.tooltip = nil
        if button.tooltipUI then button.tooltipUI:removeFromUIManager(); button.tooltipUI = nil end
    end
    if button.entryStyleVersion ~= D.API_VERSION or button.entryStyleRenderer ~= D.render then
        button.entryStyleBound,button.entryStyleVersion = true,D.API_VERSION
        button.entryStyleRenderer = D.render
        button.prerender,button.render = D.prerender,D.render
    end
end
if D.name then
    D.name.render = Name.render; D.name.prerender = Name.prerender
    D.name.owner, D.name.metrics = nil,nil; D.name:setVisible(false)
end
return D
