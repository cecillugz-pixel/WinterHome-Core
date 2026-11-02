require "MewrenTrading/ui/theme"
local Theme = YeseMarket.UITheme
function Theme.fontScale() return math.max(1,Theme.FontHeight(UIFont.Small,15)/15) end
function Theme.fitWindow(baseW,baseH,playerIndex,maxScale)
    local scale=Theme.fontScale()
    if maxScale then scale=math.min(scale,maxScale) end
    local sw,sh=getPlayerScreenWidth(playerIndex or 0),getPlayerScreenHeight(playerIndex or 0)
    local margin=math.max(16,math.floor(24*math.min(scale,2)))
    local w,h=baseW*scale,baseH*scale
    local fit=math.min(1,math.max(1,sw-margin)/w,math.max(1,sh-margin)/h)
    return math.floor(w*fit),math.floor(h*fit)
end
function Theme.setBounds(child,x,y,w,h)
    child:setX(x); child:setY(y); child:setWidth(math.max(1,w)); child:setHeight(math.max(1,h))
    if child.vscroll then
        child.vscroll:setX(math.max(0,w-child.vscroll:getWidth()))
        child.vscroll:setHeight(h)
    end
end
function Theme.scrollGutter(list)
    if #list.items*list.itemheight<=list:getHeight() then return 0 end
    return list.vscroll and list.vscroll:getWidth() or 13
end
function Theme.layoutFor(ui)
    local scale=math.min(2,Theme.fontScale())
    local pad=math.max(10,math.floor(20*math.min(scale,ui.width/900)))
    return {pad=pad,gap=math.max(8,math.floor(12*scale)),buttonH=Theme.FontHeight(UIFont.Small,15)+12,
        headingH=Theme.FontHeight(UIFont.Medium,23)+12}
end

