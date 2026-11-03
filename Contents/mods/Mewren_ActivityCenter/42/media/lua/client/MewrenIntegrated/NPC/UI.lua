require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"
require "ISUI/ISTickBox"
require "ISUI/ISScrollingListBox"
local T=require "MewrenActivity/Mainline/MML_JournalStyle"
local C=T.Colors
local U={}
U.Theme=T
function U.Text(key)return getText("IGUI_MewrenBandit_"..key)end
-- Use byte-indexed UTF-8 scanning rather than gmatch ranges: B42's
-- Kahlua pattern behaviour differs from stock Lua for non-ASCII bytes.
local function eachUTF8(value, callback)
    local i=1
    while i<=#value do
        local b=value:byte(i)
        local size=(b and b>=240 and b<=244) and 4
            or ((b and b>=224 and b<=239) and 3
            or ((b and b>=194 and b<=223) and 2 or 1))
        if size>1 then
            if i+size-1>#value then size=1 else
                for j=i+1,i+size-1 do
                    local continuation=value:byte(j)
                    if not continuation or continuation<128 or continuation>191 then size=1;break end
                end
            end
        end
        callback(value:sub(i,i+size-1))
        i=i+size
    end
end
function U.Clip(value,width,font)
    local text=tostring(value or "");font=font or UIFont.Small
    local tm=getTextManager()
    if tm:MeasureStringX(font,text)<=width then return text end
    local out="";local clipped=false
    eachUTF8(text,function(c)
        if clipped then return end
        if tm:MeasureStringX(font,out..c.."...")>width then clipped=true
        else out=out..c end
    end)
    return out.."..."
end
function U.Wrap(value,width,font)
    local lines={};local line="";font=font or UIFont.Small
    local tm=getTextManager()
    -- Explicit newline is preserved, including empty lines and Chinese punctuation.
    eachUTF8(tostring(value or "").."\n",function(c)
        if c=="\n" then
            lines[#lines+1]=line;line=""
        elseif c~="\r" then
            if line~="" and tm:MeasureStringX(font,line..c)>width then
                lines[#lines+1]=line;line=""
            end
            line=line..c
        end
    end)
    return lines
end
function U.Style(panel)
    panel.background=false
    panel.backgroundColor=C.Shell
    panel.borderColor={r=0,g=0,b=0,a=0}
end
function U.Button(panel,x,y,w,h,label,fn)
    local button=ISButton:new(x,y,w,h,label,panel,fn)
    button:initialise();button:instantiate()
    button:setDisplayBackground(false)
    button.prerender=function(b) T.DrawButton(b) end
    button.render=function(b)
        local c=T.ButtonTextColor(b)
        b:drawTextCentre(U.Clip(b.title,b.width-12),b.width/2,
            math.floor((b.height-getTextManager():getFontHeight(UIFont.Small))/2),c.r,c.g,c.b,c.a,UIFont.Small)
    end
    panel:addChild(button);return button
end
function U.Entry(panel,x,y,w,h,value)
    local entry=ISTextEntryBox:new(value or "",x,y,w,h)
    entry:initialise();entry:instantiate()
    entry.backgroundColor=C.ControlFill;entry.borderColor=C.Border;entry.textColor=C.Text
    panel:addChild(entry);return entry
end
function U.Combo(panel,x,y,w,h,fn)
    local combo=ISComboBox:new(x,y,w,h,panel,fn)
    combo:initialise();combo:instantiate()
    combo.backgroundColor=C.ControlFill;combo.backgroundColorMouseOver=C.Panel
    combo.borderColor=C.Border;combo.textColor=C.Text
    panel:addChild(combo);return combo
end
-- ISComboBox reuses one SharedPopup across every window. Vanilla showPopup
-- only reattaches it; setting it invisible here breaks all subsequent combos.
-- Close through the owning combo so its editable filter/focus is cleared too.
function U.ClosePopups(root)
    local function close(node)
        if node.isCombobox then
            node.expanded=false;node.sawMouseDown=false
            if node.popup and node.popup.parentCombo==node then node:hidePopup() end
        end
        for _,child in pairs(node:getChildren() or {}) do close(child) end
    end
    close(root)
end
function U.List(panel,x,y,w,h)
    local list=ISScrollingListBox:new(x,y,w,h)
    list:initialise();list:instantiate();list.font=UIFont.Small
    list.backgroundColor=C.Black;list.borderColor=C.Border
    list.itemheight=math.max(30,getTextManager():getFontHeight(UIFont.Small)+12)
    panel:addChild(list);return list
end
return U

