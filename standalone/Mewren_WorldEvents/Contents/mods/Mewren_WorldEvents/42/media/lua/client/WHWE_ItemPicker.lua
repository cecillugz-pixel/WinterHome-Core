-- A picker for the exact live script registry used by PZ's admin Items List Viewer.
-- Intentionally does NOT run the vanilla viewer's /additem action on the player.
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"

WHWE_ItemPicker = WHWE_ItemPicker or ISCollapsableWindow:derive("WHWE_ItemPicker")
local P = WHWE_ItemPicker

local function tr(key)
    return getText("IGUI_WHWE_" .. key)
end
local function newButton(self, x, y, w, h, key, callback)
    local b=ISButton:new(x,y,w,h,tr(key),self,callback)
    b:initialise(); b:instantiate(); self:addChild(b)
    return b
end
local function lower(v) return string.lower(tostring(v or "")) end

-- Display-only naming: use the active game's localized item name. The full
-- script type stays in rec.id for server commands and survives language changes.
local function localizedName(fullType, script)
    if getItemNameFromFullType then
        local ok, name=pcall(getItemNameFromFullType,fullType)
        if ok and name and tostring(name)~="" and tostring(name)~=fullType then
            return tostring(name)
        end
    end
    if script and script.getDisplayName then
        local ok, name=pcall(function() return script:getDisplayName() end)
        if ok and name and tostring(name)~="" then return tostring(name) end
    end
    return fullType
end

function P:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.search=ISTextEntryBox:new("",24,95,self.width-365,36)
    self.search:initialise();self.search:instantiate();self:addChild(self.search)
    self.search.whwePicker=self
    self.search.onTextChange=P.onSearchChanged

    self.moduleFilter=ISComboBox:new(self.width-320,95,296,36,self,P.onModuleChanged)
    self.moduleFilter:initialise();self.moduleFilter:instantiate();self:addChild(self.moduleFilter)
    self.moduleFilter:addOption(tr("PickerAllModules"))

    self.list=ISScrollingListBox:new(24,169,self.width-48,self.height-283)
    self.list:initialise();self.list:instantiate();self.list.itemheight=32
    self.list:setOnMouseDoubleClick(self,P.onDoublePick)
    self:addChild(self.list)

    self.pick=newButton(self,self.width-310,self.height-65,168,37,"PickerChoose",P.onConfirm)
    self.cancel=newButton(self,self.width-130,self.height-65,106,37,"PickerCancel",P.onCancel)
    self.status=tr("PickerLoading")
    self:loadItems()
end

function P:loadItems()
    self.records={}
    if not getAllItems then
        self.status=tr("PickerUnavailable")
        return
    end
    local all=getAllItems()
    if not all or not all.size then
        self.status=tr("PickerUnavailable")
        return
    end
    local modules={}
    for i=0,all:size()-1 do
        local script=all:get(i)
        -- Some third-party item scripts have malformed optional metadata;
        -- one broken record must not break the whole administrator picker.
        local ok,rec=pcall(function()
            if script:getObsolete() or script:isHidden() then return nil end
            local full=tostring(script:getFullName())
            local name=localizedName(full,script)
            local sourceName=tostring(script:getDisplayName() or "")
            local module=tostring(script:getModuleName() or "")
            if not full:find(".",1,true) then return nil end
            return {id=full,name=name,module=module,
                search=lower(name.." "..sourceName.." "..full),label=name}
        end)
        if ok and rec then
            self.records[#self.records+1]=rec
            modules[rec.module]=true
        end
    end
    local names={}
    for name in pairs(modules) do names[#names+1]=name end
    table.sort(names)
    self.moduleNames={""}
    for _,name in ipairs(names) do
        self.moduleFilter:addOption(name)
        self.moduleNames[#self.moduleNames+1]=name
    end
    table.sort(self.records,function(a,b) return a.search<b.search end)
    self:refreshResults()
end

function P:refreshResults()
    if not self.list then return end
    local search=lower(self.search:getText())
    search=search:match("^%s*(.-)%s*$") or ""
    local idx=self.moduleFilter.selected or 1
    local mod=self.moduleNames and self.moduleNames[idx] or ""
    self.list:clear()
    local matched=0
    for _,rec in ipairs(self.records or {}) do
        if (mod=="" or rec.module==mod)
            and (search=="" or rec.search:find(search,1,true)) then
            matched=matched+1
            if matched<=400 then self.list:addItem(rec.label,rec) end
        end
    end
    self.status=string.format(tr("PickerResults"),math.min(matched,400),matched)
end
function P.onSearchChanged(entry)
    if entry.whwePicker then entry.whwePicker:refreshResults() end
end
function P:onModuleChanged() self:refreshResults() end
function P:onDoublePick(rec) self:choose(rec) end
function P:choose(rec)
    if not rec then self.status=tr("PickerSelectFirst");return end
    if self.owner and self.owner.onPickedItem then
        self.owner:onPickedItem(self.targetField,rec.id)
    end
    self:close()
end
function P:onConfirm()
    local index=tonumber(self.list and self.list.selected)
    local row=index and self.list.items and self.list.items[index]
    self:choose(row and row.item)
end
function P:onCancel() self:close() end
function P:render()
    ISCollapsableWindow.render(self)
    local function txt(key,x,y)
        self:drawText(tr(key),x,y,.83,.87,.94,1,UIFont.Small)
    end
    self:drawText(self.targetField=="bag" and tr("PickerBagHint") or tr("PickerLootHint"),24,54,.8,.88,.91,1,UIFont.Small)
    txt("PickerSearch",24,72)
    txt("PickerModule",self.width-320,72)
    txt("PickerItems",24,143)
    self:drawText(self.status or "",24,self.height-91,.64,.86,.69,1,UIFont.Small)
end
function P:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if self.owner and self.owner.itemPicker==self then self.owner.itemPicker=nil end
end
function P:new(owner,targetField)
    local core=getCore()
    local w=math.min(980,core:getScreenWidth()-42)
    local h=math.min(730,core:getScreenHeight()-62)
    local x=math.floor((core:getScreenWidth()-w)/2)
    local y=math.floor((core:getScreenHeight()-h)/2)
    local o=ISCollapsableWindow:new(x,y,w,h)
    setmetatable(o,self);self.__index=self
    o.title=tr("PickerTitle")
    o.owner=owner
    o.targetField=targetField
    o:setResizable(false)
    return o
end
function P.open(owner,field)
    if owner.itemPicker then owner.itemPicker:close() end
    local p=P:new(owner,field)
    p:initialise();p:addToUIManager()
    owner.itemPicker=p
    return p
end
return P
