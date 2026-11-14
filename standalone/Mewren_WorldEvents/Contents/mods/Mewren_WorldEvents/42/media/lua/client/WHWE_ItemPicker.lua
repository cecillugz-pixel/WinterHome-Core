-- The actual Project Zomboid admin Items List Viewer is the selector.
-- Use its own tabs/search; never run its inventory-spawn action in airdrop mode.
require "ISUI/ISButton"
WHWE_ItemPicker=WHWE_ItemPicker or {}
local P=WHWE_ItemPicker
local function tr(key) return getText("IGUI_WHWE_"..key) end

function P.choose(viewer,item)
    if not viewer or viewer.whweClosed or not item then return end
    local ok,full=pcall(function() return item:getFullName() end)
    if not ok or type(full)~="string" or not full:find(".",1,true) then
        if viewer.whweOwner then viewer.whweOwner.status=tr("PickerSelectFirst") end
        return
    end
    local owner=viewer.whweOwner
    if owner and owner.onPickedItem then owner:onPickedItem(viewer.whweField,full) end
    viewer:close()
end

function P.onDoublePick(tab,item)
    P.choose(tab and tab.viewer,item)
end
function P.onChooseButton(viewer)
    local view=viewer.panel and viewer.panel:getActiveView()
    local datas=view and view.datas
    local selected=datas and tonumber(datas.selected)
    local row=selected and datas.items and datas.items[selected]
    if not row then
        if viewer.whweOwner then viewer.whweOwner.status=tr("PickerSelectFirst") end
        return
    end
    P.choose(viewer,row.item)
end

local function attach(tab)
    -- A vanilla double-click captures its callback on creation; override only
    -- this tab instance, never the globally shared ISItemsListTable class.
    tab.addItem=function(self,item) P.choose(self.viewer,item) end
    tab.datas:setOnMouseDoubleClick(tab,P.onDoublePick)
    for _,key in ipairs({"buttonAdd1","buttonAdd2","buttonAdd5","buttonAddMultiple"}) do
        if tab[key] then tab[key]:setVisible(false) end
    end
end

function P.open(owner,field)
    if owner.itemPicker then owner.itemPicker:close() end
    local okTable=pcall(require,"ISUI/AdminPanel/ISItemsListTable")
    local okViewer=pcall(require,"ISUI/AdminPanel/ISItemsListViewer")
    local Native=ISItemsListViewer
    if not okTable or not okViewer or not Native or not Native.new then
        print("[MewrenWorldEvents] native Items List Viewer unavailable")
        return nil
    end
    local previous=Native.instance
    local previousVisible=previous and previous.isVisible and previous:isVisible() or false
    if previousVisible then previous:setVisible(false) end
    local viewer
    local ok,err=pcall(function()
        local core=getCore()
        local fontSize=core.getOptionFontSizeReal and core:getOptionFontSizeReal() or 0
        local w=math.min(1150+fontSize*100,core:getScreenWidth()-42)
        local h=math.min(650+fontSize*50,core:getScreenHeight()-58)
        viewer=Native:new(0,0,w,h)
        viewer.whweOwner=owner
        viewer.whweField=field
        viewer.whwePrevious=previous
        local nativeClose=viewer.close
        viewer.close=function(self)
            if self.whweClosed then return end
            self.whweClosed=true
            if self.whweOwner and self.whweOwner.itemPicker==self then
                self.whweOwner.itemPicker=nil
            end
            if nativeClose then nativeClose(self) end
            if Native.instance==self then Native.instance=self.whwePrevious end
            if previousVisible and previous then previous:setVisible(true) end
        end
        viewer:initialise()
        if not viewer.panel or not viewer.panel.viewList or not viewer.ok then
            error("Native viewer layout missing")
        end
        for _,tabInfo in ipairs(viewer.panel.viewList) do
            local tab=tabInfo.view
            if not tab or not tab.datas then error("Native tab data list missing") end
            attach(tab)
        end
        local b=ISButton:new(viewer.ok:getRight()+12,viewer.ok.y,220,viewer.ok.height,
            tr(field=="bag" and "PickerChooseBag" or "PickerChoose"),viewer,P.onChooseButton)
        b:initialise();b:instantiate();viewer:addChild(b)
        viewer.whweChooseButton=b
        if viewer.playerSelect then viewer.playerSelect:setVisible(false) end
        viewer:addToUIManager()
    end)
    if not ok then
        if viewer then viewer:setVisible(false);viewer:removeFromUIManager() end
        if Native.instance==viewer then Native.instance=previous end
        if previousVisible and previous then previous:setVisible(true) end
        print("[MewrenWorldEvents] native picker init failed: "..tostring(err))
        return nil
    end
    owner.itemPicker=viewer
    return viewer
end
return P
