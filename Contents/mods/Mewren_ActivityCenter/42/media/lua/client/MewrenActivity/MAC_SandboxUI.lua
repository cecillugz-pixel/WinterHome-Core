-- Presentation only: use the game's controls, keys, validation and save path.
require "ISUI/ISLabel"
require "OptionScreens/ServerSettingsScreen"
require "OptionScreens/SandboxOptions"
require "ISUI/AdminPanel/ISServerSandboxOptionsUI"
MAC_SandboxUI=MAC_SandboxUI or {}
local S=MAC_SandboxUI
if S.loaded then return S end
S.loaded=true
local sections={
    {key="General",names={"MewrenActivityCenter.UseSteamID"}},
    {key="Tasks",names={"MewrenActivityCenter.TaskConfigCheckMinutes"}},
    {key="Activities",names={"MewrenActivityCenter.ActivityConfigCheckMinutes","MewrenActivityCenter.EventRefreshMinutes"}},
    {key="Notices",names={"MewrenNotice.AutoRefresh","MewrenNotice.RefreshIntervalMinutes","MewrenNotice.ShowUnreadIndicators"}},
}
local rank,group={},{}
local index=0
for _,section in ipairs(sections) do for _,name in ipairs(section.names) do
    index=index+1;rank[name]=index;group[name]=section.key
end end
local function owns(page)
    for _,setting in ipairs(page and page.settings or {}) do if rank[setting.name] then return true end end
    return false
end
local function prepare(page)
    if not owns(page) then return false end
    -- A stable partition leaves any unrelated setting at its original relative order.
    local own,other={},{}
    for _,setting in ipairs(page.settings) do
        if rank[setting.name] then own[#own+1]=setting else other[#other+1]=setting end
    end
    table.sort(own,function(a,b) return rank[a.name]<rank[b.name] end)
    local sorted={};for _,setting in ipairs(own) do sorted[#sorted+1]=setting end
    for _,setting in ipairs(other) do sorted[#sorted+1]=setting end
    page.settings=sorted
    return true
end
local function decorate(panel,page)
    if not panel or panel.macSectionHeadings or not owns(page) then return panel end
    if not panel.labels or not panel.controls then return panel end
    prepare(page)
    local names={}
    for _,setting in ipairs(page.settings) do
        if panel.labels[setting.name] and panel.controls[setting.name] then names[#names+1]=setting.name end
    end
    panel.settingNames=names
    local first
    for _,name in ipairs(panel.settingNames or {}) do
        if rank[name] and panel.labels[name] and panel.controls[name] then first=panel.labels[name];break end
    end
    if not first then return panel end
    local y=first:getY()
    local gap=10
    local titleHeight=getTextManager():getFontHeight(UIFont.Medium)+6
    local lastGroup=nil
    panel.titles=panel.titles or {}
    for _,name in ipairs(panel.settingNames or {}) do
        local label,control=panel.labels[name],panel.controls[name]
        if label and control then
            if group[name] and group[name]~=lastGroup then
                if lastGroup then y=y+gap end
                local text=getText("Sandbox_MewrenActivityCenter_Section"..group[name])
                local heading=ISLabel:new(0,y,titleHeight,text,1,1,1,1,UIFont.Medium,true)
                heading:initialise();heading:instantiate();panel:addChild(heading)
                heading:setX(math.max(11,(panel:getWidth()-heading:getWidth())/2))
                panel.titles[#panel.titles+1]=heading
                y=y+titleHeight+gap;lastGroup=group[name]
            end
            label:setY(y);control:setY(y)
            y=y+math.max(label:getHeight(),control:getHeight())+gap
        end
    end
    panel:setScrollHeight(y+11)
    panel.macSectionHeadings=true
    return panel
end
local function wrapPanel(class,host)
    if not class or class.macSectionsWrapped or type(class.createPanel)~="function" then return end
    local original=class.createPanel
    if host then
        class.createPanel=function(self,category,page,...)
            prepare(page)
            return decorate(original(self,category,page,...),page)
        end
    else
        class.createPanel=function(self,page,...)
            prepare(page)
            return decorate(original(self,page,...),page)
        end
    end
    class.macSectionsWrapped=true
end
wrapPanel(SandboxOptionsScreen,false)
wrapPanel(ISServerSandboxOptionsUI,false)
local function attachHost(screen)
    local edit=screen and screen.pageEdit
    if not edit then return end
    wrapPanel(getmetatable(edit) or edit,true)
    -- The host's Page3 class is local to the vanilla file. Decorate the panels
    -- created by its first create(), then wrap that class for subsequent builds.
    for _,item in ipairs(edit.listbox and edit.listbox.items or {}) do
        local row=item.item
        if row and row.page and row.panel then decorate(row.panel,row.page) end
    end
end
if ServerSettingsScreen and not ServerSettingsScreen.macSectionsWrapped then
    local original=ServerSettingsScreen.create
    ServerSettingsScreen.create=function(self,...)
        local result=original(self,...);attachHost(self);return result
    end
    ServerSettingsScreen.macSectionsWrapped=true
end
attachHost(ServerSettingsScreen and ServerSettingsScreen.instance)
return S
