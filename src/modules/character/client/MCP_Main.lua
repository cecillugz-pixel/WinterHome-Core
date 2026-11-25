-- Mewren Character Panel: B42 equipment foundation
-- Three pages only. No original character window replacement.
require "ISUI/ISPanel"
require "ISUI/ISButton"
local BonusClient=require "MewrenCharacterPanel/MCP_BonusClient"
local BonusPane=require "MewrenCharacterPanel/MCP_BonusPane"
local Resolution=require "MewrenUI/ResolutionScale"
local Honor=require "WinterHome/WH_HonorClient"
local ProfileData=require "MewrenCharacterPanel/MCP_ProfileData"
local Native=require "MewrenCharacterPanel/MCP_NativeUI"
local Profile=require "MewrenCharacterPanel/MCP_Profile"
local Pages=require "MewrenCharacterPanel/MCP_ProfilePages"
require "MewrenCharacterPanel/MCP_EquipmentPanel"
local Theme = require "MewrenCharacterPanel/MCP_Theme"
local Colors = Theme.colors

MewrenCharacterPanel = MewrenCharacterPanel or {}
local MCP = MewrenCharacterPanel
MCP.MOD_ID = "Mewren_CharacterPanel"
MCP.VERSION = "0.9.13"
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
    o.skillDirty=nil;o.levelDirty=false;o.favouriteDirty=false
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
    local labels = {{tr("Overview",getText("IGUI_WinterHome0844_a33db5730556")),"overview"},{tr("Skills",getText("IGUI_YeseMarket_SkillRestore_ListSkill")),"skills"},{tr("Traits",getText("IGUI_WinterHome0844_28d364dc4653")),"traits"}}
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
    local u=self.width/1400
    local leftW=math.floor(476*u)
    local gap=math.floor(16*u)
    local bonusW=math.floor(300*u)
    self.rightX=18+leftW+gap
    self.rightW=self.width-self.rightX-18-gap-bonusW
    self.bonusX=self.rightX+self.rightW+gap
    self.equipment = MCP.EquipmentPanel:new(18,self.bodyTop,leftW,self.bodyHeight,self)
    self.equipment:initialise(); self.equipment:instantiate(); self:addChild(self.equipment)
    self.profilePane=ISPanel:new(self.rightX,self.bodyTop,self.rightW,self.bodyHeight)
    local pane=self.profilePane;pane:initialise();pane:instantiate();pane.background=false;pane.scrollY=0
    pane.prerender=function(p)self:renderOverview(p)end
    pane.onMouseWheel=function(p,delta)Native.hideTooltip(p);p.scrollY=math.max(0,math.min(p.maxScroll or 0,p.scrollY-delta*32));return true end
    self:addChild(pane)
    self.bonusPane=BonusPane:new(self.bonusX,self.bodyTop,bonusW,self.bodyHeight,self)
    self.bonusPane:initialise();self.bonusPane:instantiate();self:addChild(self.bonusPane)
    self.titleSelect=ISButton:new(0,0,100,34,'',self,function(window)
        if not window.readOnly then Honor.titleMenu(window.titleSelect) end
    end)
    self.titleSelect:initialise();self.titleSelect:instantiate();pane:addChild(self.titleSelect)
    Theme.button(self.titleSelect,'',false,true)
    self.removeTitle=ISButton:new(0,0,112,26,'',self,function(window)
        local p=playerNow()
        if p then Honor.adminTitleMenu(window.removeTitle,window.readOnly and window.targetName or p:getUsername()) end
    end)
    self.removeTitle:initialise();self.removeTitle:instantiate();pane:addChild(self.removeTitle)
    Theme.button(self.removeTitle,getText('IGUI_WH_removeTitle'),false,true)
    self.removeTitle:setVisible(false)
    self.addTitle=ISButton:new(0,0,112,26,'',self,function(window)
        local p=playerNow()
        if p then Honor.adminTitleMenu(window.addTitle,window.readOnly and window.targetName or p:getUsername(),'add') end
    end)
    self.addTitle:initialise();self.addTitle:instantiate();pane:addChild(self.addTitle)
    Theme.button(self.addTitle,getText('IGUI_WH_addTitle'),false,true)
    self.addTitle:setVisible(false)
    self:selectPageById("overview",true)
end

function Window:getSubject()
    if self.readOnly then return self.viewPlayer end
    return playerNow()
end
function Window:resetTarget(readOnly,username)
    Native.hideTooltip(self.profilePane)
    if self.skills.hideTooltip then self.skills:hideTooltip() end
    Native.hideTooltip(self.bonusPane)
    BonusClient.invalidate()
    self.bonusSnapshot=nil;self.bonusReceivedAt=nil;self.bonusOffline=false
    self.bonusPane.scrollY=0
    self.readOnly=readOnly==true;self.targetName=username
    self.viewPlayer=nil;self.loadingProfile=false;self.profileStatus=nil;self.profileDetail=nil
    self.overviewCache={level=0,traits=0,profession="-"}
    self.equipment:deactivate();self.equipment.snapshot=nil;self.equipment.presentation={}
    self.equipment.modelReady=false;self.equipment.avatar:setVisible(false)
    self.equipment.needsRefresh=false
    self.skillDirty=nil;self.levelDirty=false;self.favouriteDirty=false
    self.skills.groups={};self.skills.cards={};self.traits.rows={}
    self.traits.selectedId=nil;self.skills.scrollY=0;self.traits.scrollY=0
end
function Window:refreshOverview()
    local player = self:getSubject()
    if not player then return end
    local level = Profile.totalLevel(player)
    local traits = Profile.traitCount(player)
    local name,texture=Profile.profession(player)
    self.overviewCache = {level=level,traits=traits,profession=name,professionTexture=texture,
        favouriteWeapon=self.readOnly and player._mcpProfile and player._mcpProfile.favouriteWeapon or ProfileData.favouriteWeapon(player)}
    self.levelDirty=false;self.favouriteDirty=false
end

function Window:selectPage(button)
    self:selectPageById(button.internal)
end

function Window:selectPageById(page,layoutOnly)
    if page~="overview" then Native.hideTooltip(self.profilePane) end
    self.current = page
    local ready=not self.readOnly or self.viewPlayer~=nil
    self.equipment:setVisible((page == "overview") and ready)
    if page == "overview" and ready and not layoutOnly then
        self.equipment:refreshNow(true)
    else self.equipment:deactivate() end
    self.profilePane:setVisible(page=='overview' and ready)
    self.bonusPane:setVisible(page=='overview' and ready)
    if page~='overview' then Native.hideTooltip(self.bonusPane);BonusClient.cancel() end
    if page=='overview' and not self.readOnly and not layoutOnly then BonusClient.request() end
    self.skills:setVisible(page == "skills" and ready)
    self.traits:setVisible(page == "traits" and ready)
    for _,b in ipairs(self.tabs) do
        b.mcpActive=b.internal==page
    end
    if not ready or layoutOnly then return end
    if page == "overview" then self:refreshOverview() end
    if page == "skills" then self:refreshSkills() end
    if page == "traits" then self:refreshTraits() end
end

function Window:refreshSkills()
    self.skills:refresh(self:getSubject());self.skillDirty=nil
end
function Window:refreshTraits()
    self.traits:refresh(self:getSubject())
end

function Window:update()
    ISPanel.update(self)
    if not self:getIsVisible() or self.readOnly then return end
    if self.current=="overview" then
        if self.levelDirty then
            self.overviewCache.level=Profile.totalLevel(self:getSubject());self.levelDirty=false
        end
        if self.favouriteDirty then
            self.overviewCache.favouriteWeapon=ProfileData.favouriteWeapon(self:getSubject())
            self.favouriteDirty=false
        end
        BonusClient.flush()
    elseif self.current=="skills" and self.skillDirty then
        local dirty=self.skillDirty;self.skillDirty=nil
        self.skills:refreshChanged(dirty)
    end
end

-- Multiple native changes in the same UI update are coalesced.
local function localWindow(player)
    local w=MCP.window
    if w and w:getIsVisible() and not w.readOnly and player==playerNow() then return w end
end
local function markSkill(w,perk)
    w.skillDirty=w.skillDirty or {}
    w.skillDirty[Profile.skillId(perk)]=true
end
local function xpChanged(player,perk)
    local w=localWindow(player)
    if w and w.current=="skills" then markSkill(w,perk) end
end
local function levelChanged(player,perk)
    local w=localWindow(player)
    if not w then return end
    if w.current=="skills" then markSkill(w,perk)
    elseif w.current=="overview" then w.levelDirty=true end
end
local function favouriteChanged(player)
    local w=localWindow(player)
    if w and w.current=="overview" then w.favouriteDirty=true end
end
if Events.AddXP then Events.AddXP.Add(xpChanged) end
if Events.LevelPerk then Events.LevelPerk.Add(levelChanged) end
if Events.OnWeaponHitCharacter then Events.OnWeaponHitCharacter.Add(favouriteChanged) end
-- Trait mods lack a universal mutation callback. Only the displayed traits
-- are refreshed on the existing game-minute event, never equipment.
if Events.EveryOneMinute then Events.EveryOneMinute.Add(function()
    local w=localWindow(playerNow())
    if not w then return end
    if w.current=="traits" then w:refreshTraits()
    elseif w.current=="overview" then
        w.overviewCache.traits=Profile.traitCount(w:getSubject())
    end
end) end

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
end

local medalTextures={}
local function medal(name)
 if medalTextures[name]==nil then medalTextures[name]=getTexture('media/textures/WinterHome/Honors/'..name..'.png') or false end
 return medalTextures[name]
end
function Window:renderOverview(pane)
    local player=self:getSubject();if not player then return end
    local contentH=math.max(pane.height,664)
    pane.maxScroll=math.max(0,contentH-pane.height);pane.scrollY=math.min(pane.scrollY or 0,pane.maxScroll)
    local x,y,w=0,-pane.scrollY,pane.width
    Theme.panel(pane,0,0,w,pane.height)
    pane:setStencilRect(1,1,w-2,pane.height-2)
    local sx,sw=20,w-40
    Theme.write(pane,tr('CharInfo',getText('IGUI_WinterHome0844_d09365a73af4')),sx,y+16,24,Colors.text,nil,UIFont.Medium)
    Theme.rect(pane,sx,y+48,28,2,Colors.action,.85)
    local hp=tonumber(try(function()return player:getBodyDamage():getHealth()end))
    hp=hp and math.max(0,math.min(100,math.floor(hp+.5)))
    gauge(pane,sx,y+63,sw,vanillaText('IGUI_XP_Health',getText('IGUI_WinterHome0844_aa18b6dcd893')),hp,Colors.health)
    gauge(pane,sx,y+114,sw,vanillaText('IGUI_StatsAndBody_Endurance',getText('IGUI_WinterHome0844_1eb7b22d6585')),getEndurance(player),Colors.endurance)
    local weight=try(function()return player:getNutrition():getWeight()end)
    local faction=not self.readOnly and try(function()return Faction.getPlayerFaction(player)end)
    local guild=self.readOnly and player._mcpProfile and player._mcpProfile.guild or faction and try(function()return faction:getName()end)
    local weapon=self.overviewCache.favouriteWeapon
    local rows={
      {tr('Account','ID'),username(player)},
      {tr('Guild',getText('IGUI_MewrenGuild_V021_7db8305de448')),guild or '-'},
      {tr('SurvivalTime',getText('IGUI_WinterHome0844_b194d285c3dd')),formatDuration(try(function()return player:getHoursSurvived()end,0))},
      {tr('ZombieKills',getText('IGUI_WinterHome0844_6b97c2473cee')),tostring(try(function()return player:getZombieKills()end,'-'))},
      {getText('IGUI_WH_favouriteWeapon'),weapon or '-'},
      {tr('TraitCount',getText('IGUI_WinterHome0844_7cbf5e3a8523')),tostring(self.overviewCache.traits or '-')},
      {tr('BodyWeight',getText('IGUI_WinterHome0844_38f7c7e22faf')),weight and string.format('%.1f',weight) or '-'},
    }
    local diameter=math.min(124,math.floor(sw/3)-18)
    local rowH=math.max(30,math.min(48,math.floor((contentH-176-16-(125+diameter))/#rows)))
    local py=y+176
    for _,row in ipairs(rows) do propertyRow(pane,sx,py,sw,rowH,row[1],row[2],row[3]);py=py+rowH end
    local honor=self.readOnly and player._mcpProfile and player._mcpProfile.honor or not self.readOnly and Honor.honor
    local title=honor and Honor.equipped(honor)
    local hy=py+16
    Theme.rect(pane,1,hy-8,w-2,1,Colors.border,.6)
    Theme.write(pane,getText('IGUI_WH_honor'),sx,hy,23,Colors.text,nil,UIFont.Medium)
    local remove=self.removeTitle
    remove:setX(sx+sw-112);remove:setY(hy-2)
    remove:setVisible(Honor.isTitleAdmin() and hy>=2 and hy+26<=pane.height)
    remove:setEnable(Honor.isTitleAdmin())
    local add=self.addTitle
    add:setX(sx+sw-232);add:setY(hy-2)
    add:setVisible(Honor.isTitleAdmin() and hy>=2 and hy+26<=pane.height)
    add:setEnable(Honor.isTitleAdmin())
    Theme.rect(pane,sx,hy+30,28,2,Colors.action,.85)
    Theme.write(pane,getText('IGUI_WH_equipTitle'),sx,hy+44,19,Colors.muted)
    local label=title and Honor.titleName(title) or getText('IGUI_WH_notEquipped')
    local button=self.titleSelect
    button:setX(sx+102);button:setY(hy+37);button:setWidth(sw-102);button:setHeight(34)
    button.mcpTextColor=title and Honor.titleColor(title) or nil
    button.mcpLabel=label..(self.readOnly and '' or '  ▾');button:setEnable(not self.readOnly)
    button:setVisible(not self.readOnly and hy+37>=0 and hy+71<=pane.height)
    if self.readOnly then Theme.write(pane,Theme.fit(label,sw-102,UIFont.Medium,19),sx+sw,hy+44,19,title and Honor.titleColor(title) or Colors.text,'right',UIFont.Medium) end
    local badges=honor and honor.badges or {}
    local my=hy+82
    local hoverBadge
    local mx,myMouse=pane:getMouseX(),pane:getMouseY()
    for i,spec in ipairs({{'gold_eagle','personalTop3'},{'silver_wolf','personalTop10'},{'bronze_castle','guildTop3'}}) do
      local count=tonumber(badges[spec[2]]) or 0
      if count>0 then
       local cx=sx+sw*(i-.5)/3;local texture=medal(spec[1])
       if texture then pane:drawTextureScaled(texture,cx-diameter/2,my,diameter,diameter,1,1,1,1) end
       Theme.write(pane,'×'..tostring(count),cx,my+diameter+8,19,Colors.text,'center')
       local dx,dy=mx-cx,myMouse-(my+diameter/2)
       if pane:isMouseOver() and myMouse>=0 and myMouse<pane.height and dx*dx+dy*dy<=(diameter/2)^2 then
        hoverBadge={label=getText('IGUI_WH_'..spec[2]),count=count}
       end
      end
    end
    pane:clearStencilRect()
    if hoverBadge then
     Native.showTooltip(pane,hoverBadge.label,getText('IGUI_WH_badgeCount',tostring(hoverBadge.count)),getMouseX()+16,getMouseY()+18)
    else Native.hideTooltip(pane) end
    if pane.maxScroll>0 then
      local thumb=math.max(24,pane.height*pane.height/contentH)
      Theme.rect(pane,w-4,1+(pane.height-thumb-2)*pane.scrollY/pane.maxScroll,3,thumb,Colors.action,.7)
    end
end

function Window:close()
    Native.hideTooltip(self.bonusPane)
    Native.hideTooltip(self.profilePane)
    if self.skills.hideTooltip then self.skills:hideTooltip() end
    if self.equipment then self.equipment:deactivate() end
    BonusClient.cancel()
    self:setVisible(false)
end

function MCP.open()
    if not playerNow() then return end
    if not MCP.window then
        local sw = getCore():getScreenWidth()
        local sh = getCore():getScreenHeight()
        local width,height = Resolution.window(1400,884,sw,sh,36)
        MCP.window = Window:new(math.max(10,math.floor((sw-width)/2)),math.max(10,math.floor((sh-height)/2)),width,height)
        MCP.window:initialise()
        MCP.window:instantiate()
        MCP.window:addToUIManager()
    end
    if MCP.window.readOnly then MCP.window:resetTarget(false) end
    Honor.send("status")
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
        Native.hideTooltip(MCP.window.profilePane)
        Native.hideTooltip(MCP.window.bonusPane)
        if MCP.window.skills.hideTooltip then MCP.window.skills:hideTooltip() end
        if MCP.window.equipment then MCP.window.equipment:dispose() end
        MCP.window:setVisible(false)
        MCP.window:removeFromUIManager()
        MCP.window = nil
    end
end
if Events.OnResolutionChange then Events.OnResolutionChange.Add(onResolutionChanged) end
