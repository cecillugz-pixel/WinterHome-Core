-- World-events administrator panel. Layout and item picker use native PZ ISUI.
-- Only the authoritative server saves presets, coordinates and event state.
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
WHWE_AdminUI=WHWE_AdminUI or ISCollapsableWindow:derive("WHWE_AdminUI")
local U=WHWE_AdminUI
U.instance=U.instance or nil

local function tr(key)
    local name="IGUI_WHWE_"..key
    return getText and getText(name) or name
end
-- Names are for UI only; all saved settings and network commands keep fullType.
local function itemDisplayName(fullType)
    fullType=tostring(fullType or "")
    if getItemNameFromFullType then
        local ok,name=pcall(getItemNameFromFullType,fullType)
        if ok and name and tostring(name)~="" and tostring(name)~=fullType then
            return tostring(name)
        end
    end
    if getScriptManager then
        local manager=getScriptManager()
        if manager and manager.FindItem then
            local ok,item=pcall(function() return manager:FindItem(fullType) end)
            if ok and item and item.getDisplayName then
                local okName,name=pcall(function() return item:getDisplayName() end)
                if okName and name and tostring(name)~="" then return tostring(name) end
            end
        end
    end
    return fullType
end
local function send(command,args)
    if WHWE_Client and WHWE_Client.sendAdmin then WHWE_Client.sendAdmin(command,args or {}) end
end
local function selectedIndex(o)
    local n=o and tonumber(o.selected)
    if n and n>=1 and n<=#(o.items or {}) then return math.floor(n) end
end
local function pageButton(self,page,x,y,w,h,key,fn)
    local b=ISButton:new(x,y,w,h,tr(key),self,fn)
    b:initialise();b:instantiate();self:addChild(b)
    if page then self.pages[page][#self.pages[page]+1]=b end
    return b
end
local function pageEntry(self,page,x,y,w,h,value)
    local e=ISTextEntryBox:new(tostring(value or ""),x,y,w,h)
    e:initialise();e:instantiate();self:addChild(e)
    self.pages[page][#self.pages[page]+1]=e
    return e
end
local function pageList(self,page,x,y,w,h)
    local o=ISScrollingListBox:new(x,y,w,h)
    o:initialise();o:instantiate();o.itemheight=32;self:addChild(o)
    self.pages[page][#self.pages[page]+1]=o
    return o
end
function U:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.pages={sites={},loot={},test={}}
    self.page="sites";self.selectedKind="airdrop";self.testPresetMode="random"
    local k=self.uiScale or 1
    local function a(v) return math.floor(v*k+0.5) end
    local function b(page,x,y,w,h,key,fn)
        return pageButton(self,page,a(x),a(y),a(w),a(h),key,fn)
    end
    local function e(page,x,y,w,h,value)
        return pageEntry(self,page,a(x),a(y),a(w),a(h),value)
    end
    local function l(page,x,y,w,h)
        return pageList(self,page,a(x),a(y),a(w),a(h))
    end

    -- Tab bar and feedback live above all page content.
    self.sitesTab=b(nil,24,46,228,39,"TabSites",U.onSitesTab)
    self.lootTab=b(nil,266,46,228,39,"TabLoot",U.onLootTab)
    self.testTab=b(nil,508,46,228,39,"TabTest",U.onTestTab)

    -- Page 1: schedule and fixed coordinate pool.
    self.toggle=b("sites",24,198,172,38,"Disabled",U.onToggle)
    self.interval=e("sites",220,198,135,38,"120")
    self.lifetime=e("sites",404,198,135,38,"30")
    self.saveSettings=b("sites",575,198,208,38,"SaveSettings",U.onSave)
    self.pointsList=l("sites",24,281,1072,330)
    self.entryX=e("sites",24,662,108,38,"")
    self.entryY=e("sites",148,662,108,38,"")
    self.entryZ=e("sites",272,662,93,38,"0")
    self.pointName=e("sites",404,662,692,38,"")
    self.addPoint=b("sites",24,722,230,40,"AddPoint",U.onAddPoint)
    self.addHere=b("sites",272,722,230,40,"AddCurrent",U.onAddCurrent)
    self.removePoint=b("sites",520,722,230,40,"RemovePoint",U.onRemovePoint)

    -- Page 2: left = named plans; right = their fixed contents.
    self.presetList=l("loot",24,188,325,373)
    self.lootList=l("loot",377,188,719,373)
    self.lootList:setOnMouseDownFunction(self,U.onLootRowSelected)
    self.presetList:setOnMouseDownFunction(self,U.onPresetRowSelected)
    self.presetName=e("loot",24,611,325,39,"")
    self.createPreset=b("loot",24,678,104,40,"CreatePreset",U.onCreatePreset)
    self.renamePreset=b("loot",141,678,104,40,"RenamePreset",U.onRenamePreset)
    self.removePreset=b("loot",258,678,103,40,"RemovePreset",U.onRemovePreset)

    self.itemId=e("loot",377,611,475,39,"")
    self.pickItem=b("loot",870,611,226,39,"ChooseLootItem",U.onChooseLootItem)
    self.count=e("loot",377,694,106,39,"1")
    self.addLoot=b("loot",499,694,200,39,"AddLoot",U.onAddLoot)
    self.removeLoot=b("loot",716,694,204,39,"RemoveLoot",U.onRemoveLoot)
    self.bagId=e("loot",377,786,399,39,"Base.Bag_DuffelBag")
    self.pickBag=b("loot",790,786,142,39,"ChooseBagItem",U.onChooseBagItem)
    self.saveBag=b("loot",946,786,150,39,"SaveBag",U.onSave)

    -- Page 3: administrator test tools, keeping Boss an adapter only.
    self.kindAirdrop=b("test",24,190,230,39,"TypeAirdrop",U.onSelectAirdrop)
    self.kindBoss=b("test",270,190,292,39,"TypeBoss",U.onSelectBoss)
    self.testPointList=l("test",24,282,496,345)
    self.testPresetList=l("test",544,282,552,345)
    self.testMode=b("test",544,654,552,38,"TestRandomPreset",U.onTestMode)
    self.forceHere=b("test",24,717,335,39,"ForceHere",U.onForceHere)
    self.forceRandom=b("test",372,717,335,39,"ForceRandom",U.onForceRandom)
    self.forceSelected=b("test",720,717,376,39,"ForceSelected",U.onForceSelected)
    self.stopEvent=b("test",24,777,270,39,"StopAirdrop",U.onStop)
    self.refresh=b("test",310,777,270,39,"Refresh",U.onRefresh)

    self.enabled=false;self.status=tr("Waiting")
    self:updateToggle();self:updateKind();self:showPage("sites")
end
function U:showPage(page)
    self.page=page
    for name,children in pairs(self.pages) do
        for _,child in ipairs(children) do child:setVisible(name==page) end
    end
    self.sitesTab:setTitle(tr(page=="sites" and "SelectedSites" or "TabSites"))
    self.lootTab:setTitle(tr(page=="loot" and "SelectedLoot" or "TabLoot"))
    self.testTab:setTitle(tr(page=="test" and "SelectedTest" or "TabTest"))
end
function U:onSitesTab() self:showPage("sites") end
function U:onLootTab() self:showPage("loot") end
function U:onTestTab() self:showPage("test") end
function U:render()
    ISCollapsableWindow.render(self)
    local k=self.uiScale or 1
    local function a(v) return math.floor(v*k+0.5) end
    local function label(key,x,y)
        self:drawText(tr(key),a(x),a(y),.8,.85,.91,1,UIFont.Small)
    end
    -- Text is always smaller than the control height; labels have their own row.
    self:drawText(self.status or "",a(24),a(107),.56,.91,.65,1,UIFont.Small)
    self:drawRect(a(24),a(140),a(1072),1,.55,.33,.42,.52)
    if self.page=="sites" then
        label("AutoSchedule",24,169)
        label("IntervalMinutes",220,169)
        label("LifetimeMinutes",404,169)
        label("PoolHeader",24,253)
        label("Coordinates",24,634)
        label("PointName",404,634)
        local d=self.data
        if d then
            local elapsed=self.receivedClientAt and getTimestampMs and math.max(0,getTimestampMs()-self.receivedClientAt) or 0
            local remaining=math.max(0,math.ceil(((d.nextAt or 0)-(d.serverNow or 0)-elapsed)/60000))
            self:drawText(tr("NextTime")..": "..remaining.." "..tr("MinutesShort"),a(24),a(795),.7,.8,.92,1,UIFont.Small)
        end
    elseif self.page=="loot" then
        self:syncSelectedPreset()
        label("PresetsHeader",24,160)
        label("LootHeader",377,160)
        label("PresetName",24,583)
        label("ItemID",377,583)
        label("Quantity",377,665)
        label("BagItemID",377,756)
        label("ChooseItemHint",24,750)
    elseif self.page=="test" then
        label("ManualEvent",24,162)
        label("PoolHeader",24,254)
        label("TestPresetHeader",544,254)
        label("TestLocationHint",24,659)
        local event
        if self.data then
            if self.selectedKind=="boss" then event=self.data.boss else event=self.data.airdrop end
        end
        local phase=event and tr(event.phase=="spawned" and "PhaseSpawned" or "PhasePending") or "-"
        self:drawText(tr("Active")..": "..(event and (event.name.." ("..phase..")") or "-"),a(605),a(788),.7,.8,.92,1,UIFont.Small)
        if event and event.spawnError then
            self:drawText(tr("SpawnError")..": "..tostring(event.spawnError):sub(1,80),a(605),a(817),1,.55,.5,1,UIFont.Small)
        end
    end
end
function U:updateToggle()
    if self.toggle then self.toggle:setTitle(tr(self.enabled and "Enabled" or "Disabled")) end
end
function U:updateKind()
    if self.kindAirdrop then self.kindAirdrop:setTitle(tr(self.selectedKind=="airdrop" and "SelectedAirdrop" or "TypeAirdrop")) end
    if self.kindBoss then self.kindBoss:setTitle(tr(self.selectedKind=="boss" and "SelectedBoss" or "TypeBoss")) end
end
function U:updateTestPoints()
    if not self.testPointList then return end
    self.testPointList:clear()
    local data=self.data or {}
    local points
    if self.selectedKind=="boss" then points=data.bossPoints else points=data.points end
    for i,point in ipairs(points or {}) do
        local text=tostring(i)..". "..tostring(point.name).." ["..point.x..","..point.y..","..point.z.."]"
        self.testPointList:addItem(text,point)
    end
end
function U:onSelectAirdrop() self.selectedKind="airdrop";self:updateKind();self:updateTestPoints() end
function U:onSelectBoss()
    self.selectedKind="boss";self:updateKind();self:updateTestPoints()
    if not (self.data and self.data.bossAdapterReady) then self.status=tr("Reason_no_boss_adapter") end
end
function U:updateTestMode()
    self.testMode:setTitle(tr(self.testPresetMode=="random" and "TestRandomPreset" or "TestSelectedPreset"))
end
function U:onTestMode()
    self.testPresetMode=self.testPresetMode=="random" and "selected" or "random"
    self:updateTestMode()
end
function U:selectedPreset()
    self:syncSelectedPreset()
    local i=selectedIndex(self.presetList)
    return i and self.data and self.data.presets and self.data.presets[i] or nil
end
function U:syncSelectedPreset()
    local i=selectedIndex(self.presetList)
    local p=i and self.data and self.data.presets and self.data.presets[i] or nil
    if not p then return end
    if p.id==self.displayedPresetId then return end
    self.displayedPresetId=p.id
    self.presetName:setText(tostring(p.name or ""))
    self.lootList:clear()
    for j,item in ipairs(p.loot or {}) do
        self.lootList:addItem(tostring(j)..". "..itemDisplayName(item.item).." x"..tostring(item.count),item)
    end
end
function U:onPresetRowSelected() self:syncSelectedPreset() end
-- Keep the selected fullType separately; the input displays the translated name.
-- If an admin edits the input manually, it is treated as a raw ID instead.
function U:setNamedItemField(field,fullType)
    fullType=tostring(fullType or "")
    local name=itemDisplayName(fullType)
    if field=="bag" then
        self.bagFullType=fullType
        self.bagShownName=name
        self.bagId:setText(name)
    else
        self.lootFullType=fullType
        self.lootShownName=name
        self.itemId:setText(name)
    end
end
function U:resolvedItemField(field)
    if field=="bag" then
        local typed=self.bagId:getText()
        if typed==self.bagShownName then return self.bagFullType end
        return typed
    end
    local typed=self.itemId:getText()
    if typed==self.lootShownName then return self.lootFullType end
    return typed
end
function U:onLootRowSelected(item)
    if item then
        self:setNamedItemField("loot",item.item)
        self.count:setText(tostring(item.count or 1))
    end
end
function U:onChooseLootItem() self:openPicker("loot") end
function U:onChooseBagItem() self:openPicker("bag") end
function U:openPicker(field)
    local ok,P=pcall(require,"WHWE_ItemPicker")
    if not ok or not P or not P.open then
        self.status=tr("PickerUnavailable")
        print("[MewrenWorldEvents] item picker load failed: "..tostring(P))
        return
    end
    P.open(self,field)
end
function U:onPickedItem(field,fullType)
    if field=="bag" then
        self:setNamedItemField("bag",fullType)
        self.status=tr("PickerBagChosen")
    elseif field=="loot" then
        self:setNamedItemField("loot",fullType)
        self:onAddLoot() -- item selection adds directly to the selected loot preset
    end
end
function U:updateFromServer(data)
    data=data or {};self.data=data
    self.receivedClientAt=getTimestampMs and getTimestampMs() or nil
    self.enabled=data.enabled==true;self:updateToggle()
    self.interval:setText(tostring(data.intervalMinutes or 120))
    self.lifetime:setText(tostring(data.lifetimeMinutes or 30))
    self:setNamedItemField("bag",data.bagItem or "Base.Bag_DuffelBag")
    local oldId=self.displayedPresetId
    local currentIndex=selectedIndex(self.presetList)
    if currentIndex and self.dataBefore and self.dataBefore.presets then
        local previous=self.dataBefore.presets[currentIndex]
        if previous then oldId=previous.id end
    end
    if self.selectNewest and data.presets and #data.presets>0 then oldId=data.presets[#data.presets].id end
    self.selectNewest=nil
    self.pointsList:clear()
    for i,p in ipairs(data.points or {}) do
        local text=tostring(i)..". "..tostring(p.name).." ["..p.x..","..p.y..","..p.z.."]"
        self.pointsList:addItem(text,p)
    end
    self:updateTestPoints()
    self.presetList:clear();self.testPresetList:clear()
    local selected=1
    for i,p in ipairs(data.presets or {}) do
        self.presetList:addItem(tostring(i)..". "..tostring(p.name),p)
        self.testPresetList:addItem(tostring(i)..". "..tostring(p.name),p)
        if p.id==oldId then selected=i end
    end
    if data.presets and #data.presets>0 then
        self.presetList.selected=selected
        self.testPresetList.selected=selected
    end
    self.displayedPresetId=nil;self.lootList:clear()
    self:syncSelectedPreset();self:updateTestMode()
    self.status=tr("ConfigLoaded")
    self.dataBefore=data
end
function U:feedback(info)
    if not info.ok then self.selectNewest=nil end
    self.status=tr(info.ok and "Ok" or "Failed")..": "..tr("Reason_"..tostring(info.reason or "unknown"))
end
function U:onToggle() self.enabled=not self.enabled;self:updateToggle() end
function U:onSave()
    send("SaveSettings",{enabled=self.enabled,intervalMinutes=self.interval:getText(),
        lifetimeMinutes=self.lifetime:getText(),bagItem=self:resolvedItemField("bag")})
end
function U:onAddPoint()
    send("AddPoint",{x=self.entryX:getText(),y=self.entryY:getText(),z=self.entryZ:getText(),name=self.pointName:getText()})
end
function U:onAddCurrent()
    local p=WHWE_Client and WHWE_Client.player and WHWE_Client.player()
    if p then send("AddPoint",{x=p:getX(),y=p:getY(),z=p:getZ(),name=self.pointName:getText()}) end
end
function U:onRemovePoint()
    local i=selectedIndex(self.pointsList)
    if i then send("RemovePoint",{index=i}) else self.status=tr("Reason_invalid_selection") end
end
function U:onCreatePreset()
    self.selectNewest=true
    send("CreatePreset",{name=self.presetName:getText()})
end
function U:onRenamePreset()
    local p=self:selectedPreset()
    if p then send("RenamePreset",{presetId=p.id,name=self.presetName:getText()})
    else self.status=tr("Reason_invalid_selection") end
end
function U:onRemovePreset()
    local p=self:selectedPreset()
    if p then self.displayedPresetId=nil;send("RemovePreset",{presetId=p.id})
    else self.status=tr("Reason_invalid_selection") end
end
function U:onAddLoot()
    local p=self:selectedPreset()
    if p then send("AddLoot",{presetId=p.id,item=self:resolvedItemField("loot"),count=self.count:getText()})
    else self.status=tr("Reason_invalid_selection") end
end
function U:onRemoveLoot()
    local p=self:selectedPreset()
    local i=selectedIndex(self.lootList)
    if p and i then send("RemoveLoot",{presetId=p.id,index=i})
    else self.status=tr("Reason_invalid_selection") end
end
function U:manualArgs(mode)
    local args={kind=self.selectedKind,mode=mode}
    if mode=="selected" then
        local i=selectedIndex(self.testPointList)
        if not i then self.status=tr("Reason_invalid_selection");return nil end
        args.index=i
    end
    if self.selectedKind=="airdrop" and self.testPresetMode=="selected" then
        local i=selectedIndex(self.testPresetList)
        local p=i and self.data and self.data.presets and self.data.presets[i]
        if not p then self.status=tr("Reason_invalid_selection");return nil end
        args.presetId=p.id
    end
    return args
end
function U:onForceHere() local args=self:manualArgs("here");if args then send("ForceEvent",args) end end
function U:onForceRandom() local args=self:manualArgs("random");if args then send("ForceEvent",args) end end
function U:onForceSelected() local args=self:manualArgs("selected");if args then send("ForceEvent",args) end end
function U:onStop() send("StopEvent",{kind=self.selectedKind}) end
function U:onRefresh() send("AdminRequest",{}) end
function U:close()
    if self.itemPicker then self.itemPicker:close() end
    self:setVisible(false);self:removeFromUIManager()
    if U.instance==self then U.instance=nil end
end
function U:new(x,y,width,height)
    local o=ISCollapsableWindow:new(x,y,width,height)
    setmetatable(o,self);self.__index=self;o.title=tr("AdminTitle")
    o.uiScale=math.min(1,width/1120,height/852)
    o:setResizable(false)
    return o
end
function U.open()
    if U.instance then
        U.instance:setVisible(true);U.instance:bringToTop();send("AdminRequest",{})
        return U.instance
    end
    local core=getCore()
    local w=math.min(1120,core:getScreenWidth()-42)
    local h=math.min(852,core:getScreenHeight()-58)
    local ui=U:new(math.floor((core:getScreenWidth()-w)/2),math.floor((core:getScreenHeight()-h)/2),w,h)
    ui:initialise();ui:addToUIManager();U.instance=ui
    send("AdminRequest",{})
    return ui
end
return U
