-- Mewren Character Panel: B42 equipment foundation
-- Three pages only. No original character window replacement.
require "ISUI/ISPanel"
require "ISUI/ISButton"
local Profile=require "MewrenCharacterPanel/MCP_Profile"
local Pages=require "MewrenCharacterPanel/MCP_ProfilePages"
require "MewrenCharacterPanel/MCP_EquipmentPanel"
local Theme = require "MewrenCharacterPanel/MCP_Theme"
local Colors = Theme.colors

MewrenCharacterPanel = MewrenCharacterPanel or {}
local MCP = MewrenCharacterPanel
MCP.MOD_ID = "Mewren_CharacterPanel"
MCP.VERSION = "0.8.57"
MCP.window = MCP.window or nil

local function try(fn, fallback)
    local ok, v = pcall(fn)
    if ok and v ~= nil then return v end
    return fallback
end

local function playerNow()
    return getPlayer and getPlayer() or nil
end

-- Version-specific translated strings. B42.15+ uses UI.json files.
local function tr(key, fallback, ...)
    if not getText then return fallback end
    local name = "UI_MCP_" .. key
    local value = getText(name, ...)
    if value and value ~= name then return value end
    return fallback
end

MCP.readSkills = Profile.skills
MCP.readTraits = Profile.traits

local function username(player)
    return tostring(try(function()
        local name = player:getUsername()
        if name and name ~= "" then return name end
    end, tr("SinglePlayer",getText("IGUI_WinterHome0844_1d50e314d893"))))
end

local function getEndurance(player)
    local v = try(function() return player:getStats():get(CharacterStat.ENDURANCE) end)
    if type(v) ~= "number" then return nil end
    return math.max(0,math.min(100,math.floor(v * 100 + 0.5)))
end

local function formatDuration(hours)
    hours = math.max(0,math.floor(tonumber(hours) or 0))
    return tostring(math.floor(hours/24))..tr("DayUnit",getText("IGUI_MewrenLeaderboard_Unit_Day")).." "..tostring(hours%24)..tr("HourUnit",getText("IGUI_MewrenLeaderboard_Unit_Hour"))
end

local Window = ISPanel:derive("MCPWindow")

function Window:new(x,y,w,h)
    local o = ISPanel.new(self,x,y,w,h)
    o.title = tr("WindowTitle",getText("IGUI_WinterHome0844_f16c85e4b33b"))
    o.resizable = false
    o.background = false
    o.current = "overview"
    o.overviewCache = {level="-",traits="-",profession=tr("UnknownProfession",getText("IGUI_WinterHome0844_c9ddb0d5465d"))}
    o.frameCounter = 0
    return o
end

function Window:createChildren()
    ISPanel.createChildren(self)
    self.dragHeader=ISPanel:new(6,6,self.width-70,44)
    self.dragHeader:initialise();self.dragHeader:instantiate()
    self.dragHeader.background=false
    self.dragHeader.onMouseDown=function(header)
        header.mcpDragging=true;header:setCapture(true);return true
    end
    self.dragHeader.onMouseMove=function(header,dx,dy)
        if header.mcpDragging then
            self:setX(self.x+dx);self:setY(self.y+dy);return true
        end
    end
    local function endDrag(header)
        header.mcpDragging=false;header:setCapture(false)
        local core=getCore()
        self:setX(math.max(0,math.min(self.x,core:getScreenWidth()-self.width)))
        self:setY(math.max(0,math.min(self.y,core:getScreenHeight()-self.height)))
        return true
    end
    self.dragHeader.onMouseUp=endDrag;self.dragHeader.onMouseUpOutside=endDrag
    self:addChild(self.dragHeader)
    self.tabs = {}
    local labels = {{tr('Overview',getText('IGUI_WinterHome0844_a33db5730556')),'overview'},{getText('IGUI_WH_equipment'),'equipment'},{tr('Skills',getText('IGUI_YeseMarket_SkillRestore_ListSkill')),'skills'},{getText('IGUI_WH_protection'),'protection'},{getText('IGUI_WH_status'),'status'}}
    self.headerBottom=98
    local tabW=self.width<900 and 112 or 138
    local tabX=24
    for i,entry in ipairs(labels) do
        local b = ISButton:new(tabX+(i-1)*(tabW+10),self.headerBottom-40,tabW,40,"",self,Window.selectPage)
        b.internal = entry[2]
        b:initialise(); b:instantiate(); self:addChild(b)
        Theme.button(b,entry[1],entry[2]=="overview")
        self.tabs[#self.tabs+1] = b
    end
    local close = ISButton:new(self.width-53,13,40,40,"",self,Window.close)
    close:initialise(); close:instantiate(); self:addChild(close)
    close.tooltip=tr("Close",getText("IGUI_YeseMarket_CatalogAdmin_BatchOff"));self.closeButton=close;Theme.closeButton(close)

    self.bodyTop=114;self.bodyHeight=self.height-self.bodyTop-18
    self.skills = Pages.Skills:new(18,self.bodyTop,self.width-36,self.bodyHeight)
    self.skills:initialise(); self.skills:instantiate(); self:addChild(self.skills)
    self.traits = Pages.Traits:new(18,self.bodyTop,self.width-36,self.bodyHeight)
    self.traits:initialise(); self.traits:instantiate(); self:addChild(self.traits)
    self.protection=Pages.Protection:new(18,self.bodyTop,self.width-36,self.bodyHeight)
    self.protection:initialise();self.protection:instantiate();self:addChild(self.protection)
    local preferred=MCP.EquipmentPanel.preferredWidth(self.bodyHeight)
    local leftW=math.min(preferred,self.width-52-300)
    self.rightX=18+leftW+16
    self.rightW=self.width-self.rightX-18
    self.equipment = MCP.EquipmentPanel:new(18,self.bodyTop,leftW,self.bodyHeight,self)
    self.equipment:initialise(); self.equipment:instantiate(); self:addChild(self.equipment)
    self:selectPageById("overview")
end

function Window:getSubject()
    if self.readOnly then return self.viewPlayer end
    return playerNow()
end
function Window:resetTarget(readOnly,username)
    self.readOnly=readOnly==true;self.targetName=username
    self.viewPlayer=nil;self.loadingProfile=false;self.profileStatus=nil;self.profileDetail=nil
    self.overviewCache={level=0,traits=0,profession="-"}
    self.equipment:deactivate();self.equipment.snapshot=nil;self.equipment.presentation={}
    self.equipment.modelReady=false;self.equipment.avatar:setVisible(false)
    self.equipment.needsRefresh=true
    self.skills.groups={};self.skills.cards={};self.traits.rows={}
    self.traits.selectedId=nil;self.skills.scrollY=0;self.traits.scrollY=0
end
function Window:refreshOverview()
    local player = self:getSubject()
    if not player then return end
    local _, level = Profile.skills(player)
    local traits = Profile.traits(player)
    local name,texture=Profile.profession(player)
    self.overviewCache = {level=level,traits=#traits,profession=name,professionTexture=texture}
end

function Window:selectPage(button)
    self:selectPageById(button.internal)
end

function Window:selectPageById(page)
    self.current = page
    local ready=not self.readOnly or self.viewPlayer~=nil
    self.equipment:setVisible((page == "overview" or page == "equipment") and ready)
    if page == "overview" or page == "equipment" then self.equipment.needsRefresh = true
    else self.equipment:deactivate() end
    self.protection:setVisible(page=='protection' and ready)
    if page=='protection' and ready then self.protection:refresh(self:getSubject()) end
    self.skills:setVisible(page == "skills" and ready)
    self.traits:setVisible(page == "status" and ready)
    for _,b in ipairs(self.tabs) do
        b.mcpActive=b.internal==page
    end
    if page == "overview" or page == "equipment" then self:refreshOverview() end
    if page == "skills" then self:refreshSkills() end
    if page == "status" then self:refreshTraits() end
end

function Window:refreshSkills()
    self.skills:refresh(self:getSubject())
end
function Window:refreshTraits()
    self.traits:refresh(self:getSubject())
end

function Window:update()
    ISPanel.update(self)
    if self:getIsVisible() then
        self.frameCounter = self.frameCounter + 1
        if self.frameCounter >= 120 then
            self.frameCounter = 0
            if self.current == "overview" then self:refreshOverview()
            elseif self.current == "skills" then self:refreshSkills()
            elseif self.current == "status" then self:refreshTraits() end
        end
    end

end

local function propertyRow(self, x, y, w, height, label, value, accent)
    local labelW=math.min(w*.38,138)
    Theme.write(self,Theme.fit(label,labelW,UIFont.Small,20),x,y+(height-20)/2,20,Colors.muted)
    Theme.write(self,Theme.fit(value,w-labelW-12,UIFont.Medium,23),x+w,
        y+(height-23)/2,23,accent and Colors.action or Colors.text,"right",UIFont.Medium)
    Theme.rect(self,x,y+height-1,w,1,Colors.border,.28)
end

local function gauge(self,x,y,w,label,v,c)
    Theme.write(self,label,x,y,21,Colors.text)
    Theme.write(self,v and tostring(v).."/100" or getText("IGUI_WinterHome0844_bda050585a00"),x+w,y,22,c,"right",UIFont.Medium)
    Theme.rect(self,x,y+32,w,7,Colors.shell)
    if v then Theme.rect(self,x,y+32,math.floor(w*math.max(0,math.min(1,v/100))),7,c,.92) end
end

local function vanillaText(key,fallback)
    local value=getText and getText(key)
    if value and value~=key then return value end
    return fallback
end

function Window:prerender()
    Theme.frame(self,0,0,self.width,self.height)
    Theme.header(self)
    local title=self.readOnly and tostring(self.targetName or "") or tr("WindowTitle",getText("IGUI_WinterHome0844_f16c85e4b33b"))
    Theme.write(self,Theme.fit(title,self.width-200,UIFont.Medium,27),104,16,27,Colors.action,nil,UIFont.Medium)
    if self.readOnly and not self.viewPlayer then
        Theme.panel(self,18,self.bodyTop,self.width-36,self.bodyHeight)
        Theme.write(self,self.loadingProfile and tr("ProfileLoading","") or (self.profileStatus or tr("ProfileMissing","")),
            self.width/2,self.bodyTop+70,22,Colors.muted,"center",UIFont.Medium)
        if not self.loadingProfile and self.profileDetail then
            local lines=Theme.wrap(self.profileDetail,self.width-100,20,UIFont.Small)
            for i,line in ipairs(lines) do
                Theme.write(self,line,self.width/2,self.bodyTop+108+(i-1)*28,20,Colors.muted,"center")
            end
        end
        return
    end
    if self.current ~= "overview" and self.current ~= "equipment" then return end
    local player = self:getSubject()
    if not player then return end
    local y,rightX,rightW=self.bodyTop,self.rightX,self.rightW
    Theme.panel(self,rightX,y,rightW,self.bodyHeight)
    local cached = self.overviewCache or {}
    local infoTitle=self.readOnly and (self.profileStatus or tr("CharInfo",getText("IGUI_WinterHome0844_d09365a73af4"))) or tr("CharInfo",getText("IGUI_WinterHome0844_d09365a73af4"))
    Theme.write(self,Theme.fit(infoTitle,rightW-44,UIFont.Medium,25),rightX+22,y+17,25,Colors.text,nil,UIFont.Medium)
    Theme.rect(self,rightX+22,y+51,28,2,Colors.action,.85)
    local sx,sw = rightX+22,rightW-44
    local hp = tonumber(try(function() return player:getBodyDamage():getHealth() end))
    if hp then hp=math.max(0,math.min(100,math.floor(hp+0.5))) end
    gauge(self,sx,y+76,sw,vanillaText("IGUI_XP_Health",tr("Health",getText("IGUI_WinterHome0844_aa18b6dcd893"))),hp,Colors.health)
    gauge(self,sx,y+137,sw,vanillaText("IGUI_StatsAndBody_Endurance",tr("Endurance",getText("IGUI_WinterHome0844_1eb7b22d6585"))),getEndurance(player),Colors.endurance)
    local weight = try(function() return player:getNutrition():getWeight() end)
    local inventoryWeight = try(function() return player:getInventory():getCapacityWeight() end)
    local maxWeight = try(function() return player:getMaxWeight() end)
    local strength = try(function() return player:getPerkLevel(Perks.Strength) end,"-")
    local fitness = try(function() return player:getPerkLevel(Perks.Fitness) end,"-")
    local invLabel = inventoryWeight and maxWeight
        and string.format("%.1f / %.1f",inventoryWeight,maxWeight) or "-"
    local rows = {
        {tr("Account","ID"),username(player)},
        {tr("SurvivalTime",getText("IGUI_WinterHome0844_b194d285c3dd")),formatDuration(try(function() return player:getHoursSurvived() end,0))},
        {tr("ZombieKills",getText("IGUI_WinterHome0844_6b97c2473cee")),tostring(try(function() return player:getZombieKills() end,"-"))},
        {tr("TraitCount",getText("IGUI_WinterHome0844_7cbf5e3a8523")),tostring(cached.traits or "-")},
        {tr("BodyWeight",getText("IGUI_WinterHome0844_38f7c7e22faf")),weight and string.format("%.1f",weight) or "-"},
        {tr("CarryWeight",getText("IGUI_WinterHome0844_26594e5a6385")),invLabel},
        {tr("Strength",getText("IGUI_WinterHome0844_16b7568de479")),tostring(strength).."/10",true},
        {tr("Fitness",getText("IGUI_WinterHome0844_3dc7ac2ded05")),tostring(fitness).."/10",true},
    }
    -- The reference's faction field is shown only with actual faction data.
    local factionName
    if self.readOnly then factionName=player._mcpProfile and player._mcpProfile.guild
    else
        local faction=try(function() return Faction.getPlayerFaction(player) end)
        factionName=faction and try(function() return faction:getName() end)
    end
    if factionName then table.insert(rows,2,{tr("Guild",getText("IGUI_MewrenGuild_V021_7db8305de448")),tostring(factionName)}) end
    local descriptor=player:getDescriptor()
    table.insert(rows,2,{getText('IGUI_WH_characterName'),tostring(try(function()return descriptor:getForename()..' '..descriptor:getSurname()end,'-'))})
    local honor=player._mcpProfile and player._mcpProfile.honor or (WinterHomeHonorClient and WinterHomeHonorClient.honor)
    if honor then
        local b=honor.badges or {}
        rows[#rows+1]={getText('IGUI_WH_badges'),string.format('%d / %d / %d',b.personalTop3 or 0,b.personalTop10 or 0,b.guildTop3 or 0)}
        for _,category in ipairs({'personal','guild'}) do
            local key=honor.equipped and honor.equipped[category]
            local t=key and honor.titles and honor.titles[key]
            rows[#rows+1]={getText('IGUI_WH_'..category),t and getText('IGUI_WH_title_'..t.board..t.rank) or '-'}
        end
    end
    local py=y+211
    local rowH=math.min(58,math.floor((self.bodyHeight-225)/#rows))
    for _,row in ipairs(rows) do
        propertyRow(self,sx,py,sw,rowH,row[1],row[2],row[3]);py=py+rowH
    end
end

function Window:close()
    if self.equipment then self.equipment:deactivate() end
    self:setVisible(false)
end

function MCP.open()
    if not playerNow() then return end
    if not MCP.window then
        local sw = getCore():getScreenWidth()
        local sh = getCore():getScreenHeight()
        local width,height = math.min(1064,sw-32),math.min(884,sh-36)
        MCP.window = Window:new(math.max(10,math.floor((sw-width)/2)),math.max(10,math.floor((sh-height)/2)),width,height)
        MCP.window:initialise()
        MCP.window:instantiate()
        MCP.window:addToUIManager()
    end
    if MCP.window.readOnly then MCP.window:resetTarget(false) end
    MCP.window:setVisible(true)
    MCP.window:bringToTop()
    MCP.window:selectPageById(MCP.window.current or "overview")
end

require "MewrenCharacterPanel/MCP_ProfileClient"
function MCP.openProfile(username)
    local D=require "MewrenCharacterPanel/MCP_ProfileData"
    if not D.validName(username) then return false end
    MCP.open()
    local window=MCP.window
    if not window then return false end
    window:resetTarget(true,username);window.loadingProfile=true
    window:selectPageById("overview")
    MCP.requestProfile(username)
    return true
end
function MCP.toggle()
    if MCP.window and MCP.window:getIsVisible() and not MCP.window.readOnly then MCP.window:close()
    else MCP.open() end
end

require "MewrenCharacterPanel/MCP_ChatBridge"

-- Launcher creation, dragging and ownership are handled by the shared HUD layer.
require "MewrenCharacterPanel/MCP_HUDEntry"

local function onResolutionChanged()
    if MCP.window then
        if MCP.window.equipment then MCP.window.equipment:dispose() end
        MCP.window:setVisible(false)
        MCP.window:removeFromUIManager()
        MCP.window = nil
    end
end
if Events.OnResolutionChange then Events.OnResolutionChange.Add(onResolutionChanged) end
