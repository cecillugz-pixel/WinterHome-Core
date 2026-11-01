if isServer() then return end
require "OptionScreens/CharacterCreationMain"
require "OptionScreens/CharacterCreationAvatar"
require "ISUI/ISRect"
require "ISUI/ISLabel"
require "ISUI/ISTickBox"
require "ISUI/ISColorPicker"
require "ISUI/ISColorPickerHSB"
require "RadioCom/ISUIRadio/ISSliderPanel"
require "Definitions/ClothingSelectionDefinitions"
require "Definitions/TraitClothingSelectionDefinitions"
local N=require "MewrenBandit/API"
local R=require "MewrenBandit/NativeAppearance"
local U=require "MewrenIntegrated/NPC/UI"
local E={};N.AppearanceEditor=E
local Panel=CharacterCreationMain:derive("MewrenNPCNativeAppearanceEditor")
-- Native callbacks use MainScreen.instance.desc. Borrow only menu preview fields,
-- and restore them on every close/error path. Never assign the live player's desc.
local function professionCall(fn,...)
    local previous=CharacterCreationProfession.instance
    CharacterCreationProfession.instance={listboxTraitSelected={items={}},changeClothes=function()end}
    local ok,value=pcall(fn,...)
    CharacterCreationProfession.instance=previous
    if not ok then error(value) end
    return value
end
function Panel:shouldShowAllOutfits()return true end
function Panel:setVisible(value)
    -- Vanilla setVisible randomises the outfit. Reopening an NPC must not do that.
    ISPanelJoypad.setVisible(self,value)
end
function Panel:createAvatar()
    -- A plain descriptor is enough for the original 3D viewer. No IsoSurvivor or
    -- zombie is allocated merely to edit clothes; vanilla only needs a female flag.
    self.previewAvatar={setFemale=function()end}
    MainScreen.instance.avatar=self.previewAvatar
    self:setAvatarFromUI()
end
function Panel:randomGenericOutfit()
    return professionCall(CharacterCreationMain.randomGenericOutfit,self)
end
function Panel:OnGender(combo)
    local name=self.owner.nameField:getText()
    professionCall(CharacterCreationMain.onGenderSelected,self,combo)
    -- Vanilla randomises the name after a gender change; restore the name
    -- from the only editable field, using original SurvivorDesc methods.
    self.descriptor:setForename(name);self.descriptor:setSurname("")
    self.forenameEntry:setText(name);self.surnameEntry:setText("")
    self:disableBtn()
end
function Panel:showColorPicker(picker)
    -- Keep all native colour pickers owned by this editor, including cleanup.
    self:removeChild(picker);self:addChild(picker)
    picker:setX(math.max(0,math.min(self.width-picker.width,picker.x-self:getAbsoluteX())))
    picker:setY(math.max(0,math.min(self.height-picker.height,picker.y-self:getAbsoluteY())))
    picker:setCapture(true);picker:setVisible(true)
end
function Panel:onOptionMouseDown(button,x,y)
    local action=button.internal
    if action=="BACK" then self:Close();return end
    if action=="NEXT" then
        -- The admin form is the only editable name field. This native
        -- descriptor merely carries the same name during appearance editing.
        local name=N.ValidName(self.owner.nameField:getText())
        if not name then self.message=U.Text("invalid_name");return end
        CharacterCreationMain.initPlayer(self)
        local data=R.Read(self.descriptor)
        data.forename=name;data.surname=""
        self:Close()
        self.onSave(data)
        return
    end
    -- Reuse vanilla randomisation and voice preview. Never call its NEXT branch,
    -- account update, loading queue, player spawn or world creation.
    if action=="RANDOM" or action=="PLAYDEMOVOICE" then
        CharacterCreationMain.onOptionMouseDown(self,button,x,y)
    end
end
function Panel:Close()
    if self.closed then return end
    self.closed=true
    if self.soundPlayer and self.soundRef and self.soundRef~=0 then self.soundPlayer:stopSound(self.soundRef) end
    for _,picker in pairs({self.colorPicker,self.colorPickerHair,self.colorPickerSkin}) do
        if picker then picker:setVisible(false);picker:removeFromUIManager() end
    end
    U.ClosePopups(self)
    self:setVisible(false);self:removeFromUIManager()
    if self.context and self.context.desc==self.descriptor then
        self.context.desc=self.previous.desc;self.context.avatar=self.previous.avatar
    end
    if CharacterCreationMain.instance==self then
        CharacterCreationMain.instance=self.previous.editor
        CharacterCreationMain.forceUpdateCombo=self.previous.forceUpdate
    end
    if E.current==self then E.current=nil end
    if self.owner and N.AdminUI and self.owner==N.AdminUI.current then
        if N.Admin(self.player) and not self.player:isDead() and isIngameState()
            and not (CoopCharacterCreation and CoopCharacterCreation.instance) then self.owner:setVisible(true)
        else self.owner:setVisible(false) end
    end
end
function Panel:update()
    if self.closed then return end
    if not N.Admin(self.player) or self.player:isDead() or not isIngameState()
        or (CoopCharacterCreation and CoopCharacterCreation.instance) then self:Close();return end
    local sw,sh=getCore():getScreenWidth(),getCore():getScreenHeight()
    if self.width~=sw or self.height~=sh then
        local oldw,oldh=self.width,self.height;self:setWidth(sw);self:setHeight(sh)
        self:onResolutionChange(oldw,oldh,sw,sh)
    end
    CharacterCreationMain.update(self)
end
function Panel:prerender()
    -- Same native preview update; replace only the player-creation heading.
    CharacterCreationMain.instance=self
    ISPanel.prerender(self)
    self.avatarPanel:setFacePreview(self.hairTypeCombo.expanded or self.beardTypeCombo.expanded)
    self:drawTextCentre(U.Clip(U.Text("AppearanceTitle"),self.width-24),self.width/2,11,1,.9,.65,1,UIFont.Medium)
    if self.message then self:drawTextCentre(self.message,self.width/2,self.height-70,1,.65,.4,1,UIFont.Small) end
end
local function legacyDescriptor(desc,outfit)
    desc:setFemale(false)
    desc:setForename("");desc:setSurname("")
    local hv=desc:getHumanVisual();hv:setSkinTextureIndex(0);hv:setBodyHairIndex(-1)
    hv:setHairModel(MCBandit.GetHairStyle(false,1) or "");hv:setBeardModel(MCBandit.GetBeardStyle(false,1) or "")
    local c=MCBandit.GetHairColor(1);local color=ImmutableColor.new(c.r,c.g,c.b,1)
    hv:setHairColor(color);hv:setBeardColor(color)
    desc:getWornItems():clear()
    for _,loc in ipairs(MCBanditCompatibility.GetBodyLocationsOrdered()) do
        local kind=outfit.clothing and outfit.clothing[loc]
        local item=kind and instanceItem(kind)
        if item and item:getClothingItem() then
            if outfit.tint and outfit.tint[loc] then
                local tint=MCBanditUtils.dec2rgb(outfit.tint[loc]);item:getVisual():setTint(ImmutableColor.new(tint.r,tint.g,tint.b,1))
            end
            desc:setWornItem(item:getBodyLocation() or item:canBeEquipped(),item)
        end
    end
end
function E.Open(owner,appearance,name,onSave)
    local player=owner.player
    if not N.Admin(player) then return nil,"admin_required" end
    if E.current then return nil,"editor_busy" end
    if not MainScreen or not MainScreen.instance or not CharacterCreationProfession
        or (CoopCharacterCreation and CoopCharacterCreation.instance) then return nil,"editor_busy" end
    local sw,sh=getCore():getScreenWidth(),getCore():getScreenHeight()
    -- Use the game's native full-screen layout and scroll panels.
    local previous={desc=MainScreen.instance.desc,avatar=MainScreen.instance.avatar,
        editor=CharacterCreationMain.instance,forceUpdate=CharacterCreationMain.forceUpdateCombo}
    local panel=Panel:new(0,0,sw,sh)
    panel.owner=owner;panel.player=player;panel.onSave=onSave
    local npcName=N.ValidName(name)
    if not npcName then return nil,"invalid_name" end
    panel.context=MainScreen.instance;panel.previous=previous
    E.current=panel
    local ok,why=pcall(function()
        panel.descriptor=SurvivorFactory.CreateSurvivor()
        if appearance and appearance.schema==2 then R.LoadDescriptor(panel.descriptor,appearance)
        else legacyDescriptor(panel.descriptor,appearance or require("MewrenBandit/Appearance").Default()) end
        local desc=panel.descriptor
        desc:setForename(npcName);desc:setSurname("")
        panel.context.desc=desc;panel.context.avatar=nil
        panel:initialise();panel:instantiate();panel:create()
        panel.forenameEntry:setText(desc:getForename())
        panel.surnameEntry:setText("")
        -- Keep native CharacterCreation widgets alive, but prevent a second
        -- independent name edit in the appearance editor.
        if panel.forenameEntry.javaObject then panel.forenameEntry.javaObject:setEditable(false) end
        if panel.surnameEntry.javaObject then panel.surnameEntry.javaObject:setEditable(false) end
        panel.genderCombo:setOnChange(panel,panel.OnGender)
        panel:checkAllClothingOptions()
        -- createVoiceTypeBtn chooses a random voice. Restore the saved one afterwards.
        if appearance and appearance.schema==2 then
            local v=appearance.voice
            for i,option in ipairs(panel.voiceTypeCombo.options) do
                local style=option.data
                if style and style:getPrefix()==v.prefix and style:getVoiceType()==v.type then panel.voiceTypeCombo.selected=i;break end
            end
            panel.voicePitchSlider:setCurrentValue(v.pitch,true)
        end
        panel:onVoiceTypeSelected()
        panel:disableBtn();panel:onResolutionChange(sw,sh,sw,sh)
        panel.playButton:setTitle(U.Text("SaveNPC"))
        panel.backButton:setTitle(U.Text("CancelAppearance"))
        -- Keep the original preset controls, but do not edit the admin's preset file.
        panel.presetPanel:setVisible(false)
        U.ClosePopups(owner)
        panel:setVisible(true);panel:addToUIManager();owner:setVisible(false)
    end)
    if not ok then
        panel:Close();print("[MewrenBandit] native appearance editor: "..tostring(why))
        return nil,"editor_unavailable"
    end
    return panel
end
Events.OnGameStart.Add(function()if E.current then E.current:Close() end end)
return E
